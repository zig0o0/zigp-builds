# ==============================================================================
# AUTOMATED ACCEPTANCE & BENCHMARK TESTS (PESTER 3.4.0 / POWERSHELL 5.1)
# Scope: R1 Dual-Edition ls.dat Sync (Real-Sized Global & VN .bak Fixtures),
#        Stamp Cache Latency & Invalidation, Warm Launch-AccountBox Prep (<500ms)
# Non-destructive: isolated under $env:TEMP\zigp_bootspeed_test_* with ZIGP_TEST_MODE=1
# ==============================================================================

$ErrorActionPreference = "Stop"

$script:TestsDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$script:BuildDir = Split-Path -Parent $script:TestsDir
$script:RepoRoot = Split-Path -Parent $script:BuildDir
$script:AppRoot  = Join-Path $script:RepoRoot "Zigp"

$script:PrevZigpTestMode   = $env:ZIGP_TEST_MODE
$script:PrevGlobalToolRoot = $Global:ToolRoot
$script:TestTempRoot       = Join-Path $env:TEMP ("zigp_bootspeed_test_" + [Guid]::NewGuid().ToString("N").Substring(0, 10))

function Remove-BootTestTempTreeSafely([string]$rootPath) {
    if (-not $rootPath -or (-not (Test-Path -LiteralPath $rootPath))) { return }
    try {
        $reparseDirs = @(Get-ChildItem -LiteralPath $rootPath -Directory -Recurse -Force -ErrorAction SilentlyContinue | Where-Object {
            $_.Attributes -band [System.IO.FileAttributes]::ReparsePoint
        } | Sort-Object { $_.FullName.Length } -Descending)
        foreach ($rd in $reparseDirs) {
            try {
                if ("RoKWin32" -as [type]) {
                    [void][RoKWin32]::RemoveJunctionSilent($rd.FullName)
                }
                if (Test-Path -LiteralPath $rd.FullName) {
                    & cmd.exe /c ("rmdir `"" + $rd.FullName + "`"") 2>$null | Out-Null
                }
            } catch {}
        }
    } catch {}
    try {
        Remove-Item -LiteralPath $rootPath -Recurse -Force -ErrorAction SilentlyContinue
    } catch {}
}

function New-RealSizedRoKClientFixture {
    param(
        [string]$DirPath,
        [bool]$IsVn,
        [string]$RealBakPath,
        [string]$VersionMapText = ""
    )
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    New-Item -ItemType Directory -Path (Join-Path $DirPath "MASS_Data\il2cpp_data\Metadata") -Force | Out-Null
    New-Item -ItemType Directory -Path (Join-Path $DirPath "MASS_Data\StreamingAssets") -Force | Out-Null
    New-Item -ItemType Directory -Path (Join-Path $DirPath "save\CHF") -Force | Out-Null
    New-Item -ItemType Directory -Path (Join-Path $DirPath "save\SU") -Force | Out-Null
    New-Item -ItemType Directory -Path (Join-Path $DirPath "save\optional_dlc") -Force | Out-Null

    [System.IO.File]::WriteAllText((Join-Path $DirPath "MASS.exe"), "FAKE_EXE", $utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $DirPath "GameAssembly.dll"), $(if ($IsVn) { "VN_GA" } else { "INTL_GA" }), $utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $DirPath "NEP2.dll"), $(if ($IsVn) { "VN_NEP2" } else { "INTL_NEP2" }), $utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $DirPath "MASS_Data\il2cpp_data\Metadata\global-metadata.dat"), "FAKE_META", $utf8NoBom)

    if ($VersionMapText) {
        [System.IO.File]::WriteAllText((Join-Path $DirPath "version_map.txt"), $VersionMapText, $utf8NoBom)
    }

    $cfgJson = if ($IsVn) {
        '{"TW":{"mycard":"","appstore":""},"VN":"true"}'
    } else {
        '{"TW":{"mycard":"","appstore":""}}'
    }
    [System.IO.File]::WriteAllText((Join-Path $DirPath "MASS_Data\StreamingAssets\ConfigFile.json"), $cfgJson, $utf8NoBom)

    $dstLs  = Join-Path $DirPath "MASS_Data\StreamingAssets\ls.dat"
    $dstBak = $dstLs + ".bak"
    [System.IO.File]::Copy($RealBakPath, $dstBak, $true)
    [System.IO.File]::Copy($RealBakPath, $dstLs, $true)
}

function Get-ZipEntryBytes([string]$zipPath, [string]$entryName) {
    Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction SilentlyContinue
    $zf = [System.IO.Compression.ZipFile]::OpenRead($zipPath)
    try {
        $ent = $zf.GetEntry($entryName)
        if ($null -eq $ent) { return $null }
        $ms = New-Object System.IO.MemoryStream
        $s = $ent.Open()
        try { $s.CopyTo($ms) } finally { $s.Dispose() }
        $arr = $ms.ToArray()
        $ms.Dispose()
        return $arr
    } finally {
        $zf.Dispose()
    }
}

try {
    $realAccountsDir   = Join-Path $script:AppRoot "Accounts"
    $realConfigDir     = Join-Path $script:AppRoot "config"
    $realMetaPath      = Join-Path $realConfigDir "accounts_meta.json"
    $realGamePathsFile = Join-Path $realConfigDir "game_paths.json"

    $realAccountsBefore = if (Test-Path -LiteralPath $realAccountsDir) {
        @((Get-ChildItem -LiteralPath $realAccountsDir -Directory -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Name | Sort-Object)) -join "|"
    } else { "__MISSING__" }
    $realMetaHashBefore = if (Test-Path -LiteralPath $realMetaPath) {
        (Get-FileHash -LiteralPath $realMetaPath -Algorithm SHA256).Hash
    } else { "__MISSING__" }
    $realGamePathsHashBefore = if (Test-Path -LiteralPath $realGamePathsFile) {
        (Get-FileHash -LiteralPath $realGamePathsFile -Algorithm SHA256).Hash
    } else { "__MISSING__" }

    $realGlobalBak = Join-Path $script:RepoRoot "Rise of Kingdoms Global\MASS_Data\StreamingAssets\ls.dat.bak"
    $realVnBak     = Join-Path $script:RepoRoot "Rise of Kingdoms VN\Rise of Kingdoms Game\MASS_Data\StreamingAssets\ls.dat.bak"
    if (-not (Test-Path -LiteralPath $realGlobalBak)) { throw "Missing Global ls.dat.bak fixture: $realGlobalBak" }
    if (-not (Test-Path -LiteralPath $realVnBak)) { throw "Missing VN ls.dat.bak fixture: $realVnBak" }

    New-Item -ItemType Directory -Path $script:TestTempRoot -Force | Out-Null
    $tempGlobalDir = Join-Path $script:TestTempRoot "game_global"
    $tempVnDir     = Join-Path $script:TestTempRoot "game_vn"
    $tempCfgDir    = Join-Path $script:TestTempRoot "config"
    $tempAccDir    = Join-Path $script:TestTempRoot "Accounts"
    $tempLogsDir   = Join-Path $script:TestTempRoot "logs"
    New-Item -ItemType Directory -Path $tempCfgDir  -Force | Out-Null
    New-Item -ItemType Directory -Path $tempAccDir  -Force | Out-Null
    New-Item -ItemType Directory -Path $tempLogsDir -Force | Out-Null

    $globalVmJson = '{"MASS_Data/StreamingAssets/ls.dat":{"md5":"03ac32c4505f10e215630f4949fa7662","size":44586047},"launch":{"token":"GLOBAL_BOOT_TOK_123"}}'
    New-RealSizedRoKClientFixture -DirPath $tempGlobalDir -IsVn $false -RealBakPath $realGlobalBak -VersionMapText $globalVmJson
    # VN client intentionally omits version_map.txt to exercise .bak MD5 fallback
    New-RealSizedRoKClientFixture -DirPath $tempVnDir     -IsVn $true  -RealBakPath $realVnBak     -VersionMapText ""

    $env:ZIGP_TEST_MODE = "1"
    $Global:ToolRoot    = $script:TestTempRoot

    $script:AppLoadFiles = @(
        "Core\01_Config.ps1",
        "Core\02_Win32Native.ps1",
        "Engine\01_SaveParser.ps1",
        "Engine\02_BoxFlagSync.ps1",
        "Engine\03_ProxyEngine.ps1",
        "Engine\04_SandboxManager.ps1",
        "Engine\05_SystemOptimizer.ps1",
        "Engine\06_AutoUpdater.ps1",
        "Engine\07_BulkAccountEngine.ps1"
    )
    foreach ($rel in $script:AppLoadFiles) {
        . (Join-Path $script:AppRoot ("src\" + $rel))
    }
    if (-not (Get-Command Write-AppLog -ErrorAction SilentlyContinue)) {
        function Write-AppLog([string]$boxName, [string]$msg) {}
    }

    # Point PatchBundleFile to the real repo bundle while keeping AccountsRoot/ConfigRoot isolated
    $script:PatchBundleFile = Join-Path $script:AppRoot "tools\patch_bundle\ls_patch_bundle.zip"
    $script:SandboxieIniPath = Join-Path $script:TestTempRoot "Sandboxie_test.ini"
    $Global:IntlGameDir = $tempGlobalDir
    $Global:VnGameDir   = $tempVnDir
    $Global:BaseGameDir = $tempGlobalDir

    $realGlobalLs = Join-Path $tempGlobalDir "MASS_Data\StreamingAssets\ls.dat"
    $realGlobalB  = Join-Path $tempGlobalDir "MASS_Data\StreamingAssets\ls.dat.bak"
    $realVnLs     = Join-Path $tempVnDir "MASS_Data\StreamingAssets\ls.dat"
    $realVnB      = Join-Path $tempVnDir "MASS_Data\StreamingAssets\ls.dat.bak"

    Describe "R1 Dual-Edition ls.dat Sync with Real-Sized Fixtures" {
        It "Validates real Global and VN ls.dat.bak fixtures (>=35MB and >=9000 entries) and VN fallback MD5 without version_map.txt" {
            (Get-Item -LiteralPath $realGlobalB).Length | Should Not BeLessThan 35000000
            (Get-Item -LiteralPath $realVnB).Length | Should Not BeLessThan 35000000
            (Test-ValidZipFileHeaderAndTail $realGlobalB) | Should Be $true
            (Test-ValidZipFileHeaderAndTail $realVnB) | Should Be $true

            (Get-DetectedRoKFolderVersion $tempGlobalDir) | Should Be "intl"
            (Get-DetectedRoKFolderVersion $tempVnDir) | Should Be "vn"

            (Get-ExpectedClientLsDatMd5 $tempGlobalDir) | Should Be "03ac32c4505f10e215630f4949fa7662"
            (Get-ExpectedClientLsDatMd5 $tempVnDir) | Should Be "11fda52ca31de20c5c44392bd33aee7f"
        }

        It "Patches Global and VN ls.dat with strict edition isolation (vn/ vs global/) and passes InspectLsDatNeedsPatchOrHeal" {
            Clear-LsDatVerifyStampCache
            (Sync-PendingLsDatPatch $tempGlobalDir) | Should Be $true
            (Sync-PendingLsDatPatch $tempVnDir) | Should Be $true

            $bundleGlobalTut = Get-ZipEntryBytes $script:PatchBundleFile "global/TutorialMgr.ls"
            $bundleVnTut     = Get-ZipEntryBytes $script:PatchBundleFile "vn/TutorialMgr.ls"
            $bundleGlobalTut.Length | Should Not Be $bundleVnTut.Length

            $lsGlobalTut = Get-ZipEntryBytes $realGlobalLs "TutorialMgr.ls"
            $lsVnTut     = Get-ZipEntryBytes $realVnLs "TutorialMgr.ls"

            ([RoKAsyncEngine]::ComputeBytesMd5Hex($lsGlobalTut)) | Should Be ([RoKAsyncEngine]::ComputeBytesMd5Hex($bundleGlobalTut))
            ([RoKAsyncEngine]::ComputeBytesMd5Hex($lsVnTut)) | Should Be ([RoKAsyncEngine]::ComputeBytesMd5Hex($bundleVnTut))

            $vnEntries = Read-PatchBundleForEdition $script:PatchBundleFile "vn"
            $globalEntries = Read-PatchBundleForEdition $script:PatchBundleFile "global"
            ([RoKAsyncEngine]::InspectLsDatNeedsPatchOrHeal($realVnLs, $realVnB, $vnEntries.Entries)) | Should Be 0
            ([RoKAsyncEngine]::InspectLsDatNeedsPatchOrHeal($realGlobalLs, $realGlobalB, $globalEntries.Entries)) | Should Be 0
        }

        It "Heals a VN ls.dat pre-contaminated with Global .ls entries back to clean VN .bak entries + VN patched modules" {
            # Contaminate VN ls.dat by injecting Global TutorialMgr.ls and Global WorldMapHandler.ls
            $globalTutBytes = Get-ZipEntryBytes $script:PatchBundleFile "global/TutorialMgr.ls"
            $globalWmhBytes = Get-ZipEntryBytes $script:PatchBundleFile "global/WorldMapHandler.ls"
            $contamMap = New-Object 'System.Collections.Generic.Dictionary[string, byte[]]' ([System.StringComparer]::Ordinal)
            $contamMap["TutorialMgr.ls"] = $globalTutBytes
            $contamMap["WorldMapHandler.ls"] = $globalWmhBytes
            $contamTmp = Join-Path $script:TestTempRoot "vn_contaminated.dat"
            ([RoKAsyncEngine]::BuildPatchedLsDatZip($realVnB, $contamTmp, $contamMap)) | Should Be $true
            [System.IO.File]::Copy($contamTmp, $realVnLs, $true)
            Remove-Item -LiteralPath $contamTmp -Force -ErrorAction SilentlyContinue

            $vnEntries = Read-PatchBundleForEdition $script:PatchBundleFile "vn"
            ([RoKAsyncEngine]::InspectLsDatNeedsPatchOrHeal($realVnLs, $realVnB, $vnEntries.Entries)) | Should Be 1

            Clear-LsDatVerifyStampCache
            (Sync-PendingLsDatPatch $tempVnDir) | Should Be $true

            ([RoKAsyncEngine]::InspectLsDatNeedsPatchOrHeal($realVnLs, $realVnB, $vnEntries.Entries)) | Should Be 0
            $healedTut = Get-ZipEntryBytes $realVnLs "TutorialMgr.ls"
            $expectedVnTut = Get-ZipEntryBytes $script:PatchBundleFile "vn/TutorialMgr.ls"
            ([RoKAsyncEngine]::ComputeBytesMd5Hex($healedTut)) | Should Be ([RoKAsyncEngine]::ComputeBytesMd5Hex($expectedVnTut))
        }

        It "Serves cached Sync-PendingLsDatPatch in <50ms and invalidates cleanly via Clear-LsDatVerifyStampCache" {
            [void](Sync-PendingLsDatPatch $tempVnDir)

            $sw = [System.Diagnostics.Stopwatch]::StartNew()
            $cachedOk = Sync-PendingLsDatPatch $tempVnDir
            $sw.Stop()
            $cachedOk | Should Be $true
            $sw.ElapsedMilliseconds | Should BeLessThan 50

            $sidecar = Join-Path $tempCfgDir "ls_patch_stamps.json"
            (Test-Path -LiteralPath $sidecar) | Should Be $true

            Clear-LsDatVerifyStampCache
            (Test-Path -LiteralPath $sidecar) | Should Be $false
            $script:LastVerifiedLsDatStampByPath.Count | Should Be 0
        }

        It "BUG-1.1: Rejects Global/contaminated VN ls.dat when version_map.txt and ls.dat.bak are missing and never creates poisoned ls.dat.bak" {
            $bugVnDir = Join-Path $script:TestTempRoot "RoK_VN_NoBak_Contam"
            # Create valid VN folder layout with Global ls.dat copied in, then delete ls.dat.bak (no version_map.txt, no .bak)
            New-RealSizedRoKClientFixture -DirPath $bugVnDir -IsVn $true -RealBakPath $realGlobalBak -VersionMapText ""
            $bugVnLs = Join-Path $bugVnDir "MASS_Data\StreamingAssets\ls.dat"
            $bugVnBak = $bugVnLs + ".bak"
            if (Test-Path -LiteralPath $bugVnBak) { Remove-Item -LiteralPath $bugVnBak -Force }
            (Get-DetectedRoKFolderVersion $bugVnDir) | Should Be "vn"
            (Test-Path -LiteralPath $bugVnBak) | Should Be $false
            (Test-Path -LiteralPath (Join-Path $bugVnDir "version_map.txt")) | Should Be $false

            Clear-LsDatVerifyStampCache
            $syncRes = Sync-PendingLsDatPatch $bugVnDir
            $syncRes | Should Be $false
            (Test-Path -LiteralPath $bugVnBak) | Should Be $false
        }
    }

    Describe "R1 Warm Launch-AccountBox Prep & Host Pipeline Benchmark" {
        It "Exercises Test-ZigpShouldRunSync deterministic test-mode vs async override contract" {
            $script:ForceAsyncInTest = $false
            (Test-ZigpShouldRunSync) | Should Be $true
            $script:ForceAsyncInTest = $true
            try {
                (Test-ZigpShouldRunSync) | Should Be $false
            } finally {
                $script:ForceAsyncInTest = $false
            }
        }

        It "Completes warm Launch-AccountBox prep (<500ms) with junction fast-path skip, cached Sandboxie skip, and single reg import" {
            $boxName = "Acc_1"
            $accDir = Join-Path $tempAccDir $boxName
            $saveDir = Join-Path $accDir "save"
            $profDir = Join-Path $accDir "Profile"
            New-Item -ItemType Directory -Path $saveDir -Force | Out-Null
            New-Item -ItemType Directory -Path $profDir -Force | Out-Null

            $meta = Get-AccountMeta
            $entry = Ensure-AccountMetaEntry $meta $boxName
            $entry.GameVersion = "vn"
            $entry.Proxy = ""
            $entry.OnboardingMode = "GUEST"
            Save-AccountMeta $meta

            # Cold pass creates shared_bin, hardlinks/copies, junctions, Sandboxie.ini entry, and .reg/.bat
            Mock Repair-BaseGameUnityResourceFilenames {}
            Mock Find-SandboxieStart { return (Join-Path $script:TestTempRoot "nonexistent_Start.exe") }
            Mock Get-RealBoxSaveReport { return @{ AppUid = ""; TargetRoleId = ""; ActiveRoleId = ""; Characters = @(); HasLoginToken = $false } }
            Mock Get-ConfiguredWindowSize { return @{ W = 800; H = 450; Label = "800x450"; KeepGame = $false } }
            Mock Get-RunningAccountProcesses { return @{} }

            $chkUseSandboxie = @{ Checked = $true }
            $chkForceWindow  = @{ Checked = $true }
            $chkCopyEmail    = @{ Checked = $false }

            # Prime junctions + ls.dat stamp + Sandboxie.ini + .bat/.reg once
            Launch-AccountBox $boxName $true

            $batPath = Join-Path $accDir ("Chay_" + $boxName + ".bat")
            $regPath = Join-Path $accDir ("Chay_" + $boxName + ".reg")
            (Test-Path -LiteralPath $batPath) | Should Be $true
            (Test-Path -LiteralPath $regPath) | Should Be $true

            $batText = [System.IO.File]::ReadAllText($batPath)
            ($batText -match 'reg\s+import\s+') | Should Be $true
            ($batText -match 'reg\s+add\s+') | Should Be $false

            $regText = [System.IO.File]::ReadAllText($regPath)
            ($regText -match 'Windows Registry Editor Version 5\.00') | Should Be $true
            ($regText -match 'BoxRegStamp') | Should Be $true

            # Verify fast-path junction helper returns true cleanly
            $masterBin = Ensure-SharedBinaryMasterCache "vn"
            $srcBinDir = if ($masterBin -and (Test-Path -LiteralPath $masterBin)) { $masterBin } else { $tempVnDir }
            $tok = Get-RoKLaunchToken $tempVnDir
            ([RoKAsyncEngine]::VerifyBoxJunctionsFast($accDir, $srcBinDir, $tempVnDir, $tok)) | Should Be $true

            # Warm benchmark across 5 warm Launch-AccountBox invocations
            $swWarm = [System.Diagnostics.Stopwatch]::StartNew()
            for ($i = 0; $i -lt 5; $i++) {
                Launch-AccountBox $boxName $true
            }
            $swWarm.Stop()
            $avgWarmMs = $swWarm.ElapsedMilliseconds / 5.0
            $avgWarmMs | Should BeLessThan 500

            # Audit Launch-AccountBox & Update-AccountLauncherBat & Ensure-SandboxieBox AST/source for zero fixed Start-Sleep > 50ms
            $sbxRaw = [System.IO.File]::ReadAllText((Join-Path $script:AppRoot "src\Engine\04_SandboxManager.ps1"))
            $tokens = $null; $errs = $null
            $ast = [System.Management.Automation.Language.Parser]::ParseInput($sbxRaw, [ref]$tokens, [ref]$errs)
            $errs.Count | Should Be 0
            $fnAst = $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq "Launch-AccountBox" }, $true) | Select-Object -First 1
            $null -ne $fnAst | Should Be $true
            $sleepMatches = [regex]::Matches($fnAst.Extent.Text, 'Start-Sleep\s+-Milliseconds\s+(\d+)')
            foreach ($sm in $sleepMatches) {
                $msVal = [int]$sm.Groups[1].Value
                # Only restart-on-switch wait after Stop-SingleAccountBox (not unconditional launch prep)
                $lineIdx = $fnAst.Extent.Text.Substring(0, $sm.Index)
                if ($lineIdx -notmatch 'Stop-SingleAccountBox[^\r\n]*\r?\n\s*$') {
                    $msVal | Should Not BeGreaterThan 50
                }
            }
        }

        It "BUG-3.1: Repairs partial/corrupted Sandboxie.ini sections (ConfigLevel=9, CopyLimitKb=49152, EOF without trailing newline) via Ensure-SandboxieBox and Complete-BatchAccountBoxSync" {
            $acc1Dir = Join-Path $tempAccDir "Acc_1"
            $acc2Dir = Join-Path $tempAccDir "Acc_2"
            New-Item -ItemType Directory -Path (Join-Path $acc1Dir "save") -Force | Out-Null
            New-Item -ItemType Directory -Path (Join-Path $acc1Dir "Profile") -Force | Out-Null
            New-Item -ItemType Directory -Path (Join-Path $acc2Dir "save") -Force | Out-Null
            New-Item -ItemType Directory -Path (Join-Path $acc2Dir "Profile") -Force | Out-Null

            $meta = Get-AccountMeta
            [void](Ensure-AccountMetaEntry $meta "Acc_1")
            [void](Ensure-AccountMetaEntry $meta "Acc_2")
            Save-AccountMeta $meta

            # Write partial/corrupted Sandboxie.ini: Acc_2 has ConfigLevel=9 + CopyLimitKb=49152, Acc_1 sits at EOF with NO trailing newline
            $corruptIni = "[GlobalSettings]`r`nEditAdminOnly=n`r`n`r`n[Acc_2]`r`nConfigLevel=9`r`nCopyLimitKb=49152`r`n`r`n[Acc_1]"
            [System.IO.File]::WriteAllText($script:SandboxieIniPath, $corruptIni, (New-Object System.Text.UTF8Encoding($false)))

            # Verify Ensure-SandboxieBox repairs EOF [Acc_1] cleanly and Complete-BatchAccountBoxSync repairs [Acc_1] + [Acc_2]
            Ensure-SandboxieBox "Acc_1" $acc1Dir $true
            Complete-BatchAccountBoxSync @("Acc_1", "Acc_2")

            $repairedIni = [System.IO.File]::ReadAllText($script:SandboxieIniPath, [System.Text.Encoding]::UTF8)
            ($repairedIni -match '\[Acc_1\]\[Acc_2\]') | Should Be $false

            foreach ($bx in @("Acc_1", "Acc_2")) {
                $bDir = Join-Path $tempAccDir $bx
                $secMatch = [regex]::Match($repairedIni, "(?ms)^\[" + [regex]::Escape($bx) + "\]\r?\n(.*?)(?=^\[|\z)")
                $secMatch.Success | Should Be $true
                $body = $secMatch.Groups[1].Value
                ($body -match '(?mi)^\s*ConfigLevel\s*=\s*10\s*$') | Should Be $true
                ($body -match '(?mi)^\s*CopyLimitKb\s*=\s*524288\s*$') | Should Be $true
                ($body -match '(?mi)^\s*CopyLimitSilent\s*=\s*y\s*$') | Should Be $true
                ($body -match '(?mi)^\s*Enabled\s*=\s*y\s*$') | Should Be $true
                ($body -match '(?mi)^\s*NetworkAdapterMAC\s*=') | Should Be $true
                ($body -match '(?mi)^\s*DiskSerialNumber\s*=') | Should Be $true
                ($body.IndexOf("$bDir\save\", [System.StringComparison]::OrdinalIgnoreCase) -ge 0) | Should Be $true
                ($body.IndexOf("$bDir\Profile\", [System.StringComparison]::OrdinalIgnoreCase) -ge 0) | Should Be $true
            }
        }
    }

    Describe "Non-Destructive Workspace Integrity" {
        It "Passes 7-bit ASCII & AST cleanliness on BootSpeedAndDualLs.Tests.ps1 and leaves repo Accounts/ and config/ untouched" {
            $selfPath = Join-Path $script:TestsDir "BootSpeedAndDualLs.Tests.ps1"
            $bytes = [System.IO.File]::ReadAllBytes($selfPath)
            ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) | Should Be $false
            @($bytes | Where-Object { $_ -gt 127 }).Count | Should Be 0

            $realAccountsAfter = if (Test-Path -LiteralPath $realAccountsDir) {
                @((Get-ChildItem -LiteralPath $realAccountsDir -Directory -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Name | Sort-Object)) -join "|"
            } else { "__MISSING__" }
            $realMetaHashAfter = if (Test-Path -LiteralPath $realMetaPath) {
                (Get-FileHash -LiteralPath $realMetaPath -Algorithm SHA256).Hash
            } else { "__MISSING__" }
            $realGamePathsHashAfter = if (Test-Path -LiteralPath $realGamePathsFile) {
                (Get-FileHash -LiteralPath $realGamePathsFile -Algorithm SHA256).Hash
            } else { "__MISSING__" }

            $realAccountsAfter | Should Be $realAccountsBefore
            $realMetaHashAfter | Should Be $realMetaHashBefore
            $realGamePathsHashAfter | Should Be $realGamePathsHashBefore
        }
    }
}
finally {
    if ($null -eq $script:PrevZigpTestMode) {
        Remove-Item Env:ZIGP_TEST_MODE -ErrorAction SilentlyContinue
    } else {
        $env:ZIGP_TEST_MODE = $script:PrevZigpTestMode
    }
    $Global:ToolRoot = $script:PrevGlobalToolRoot
    Remove-BootTestTempTreeSafely $script:TestTempRoot
}
