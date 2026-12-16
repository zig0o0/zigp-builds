# ==============================================================================
# AUTOMATED ACCEPTANCE & REGRESSION TESTS (PESTER 3.4.0 / POWERSHELL 5.1)
# Scope: Dual Game Versions (VN & Intl), Minimalist <Tao> UI, Sua Box & R3 Layout
# Non-destructive: isolated under $env:TEMP\zigp_dualver_test_* with ZIGP_TEST_MODE=1
# ==============================================================================

$ErrorActionPreference = "Stop"

$script:TestsDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$script:BuildDir = Split-Path -Parent $script:TestsDir
$script:RepoRoot = Split-Path -Parent $script:BuildDir
$script:AppRoot  = Join-Path $script:RepoRoot "Zigp"

$script:PrevZigpTestMode   = $env:ZIGP_TEST_MODE
$script:PrevGlobalToolRoot = $Global:ToolRoot
$script:TestTempRoot       = Join-Path $env:TEMP ("zigp_dualver_test_" + [Guid]::NewGuid().ToString("N").Substring(0, 10))

function Remove-DualVerTestTempTreeSafely([string]$rootPath) {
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

function New-FakeRoKGameClientDir([string]$dirPath, [bool]$isVn, [string]$versionMapText, [string]$gaContent) {
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    New-Item -ItemType Directory -Path (Join-Path $dirPath "MASS_Data\il2cpp_data\Metadata") -Force | Out-Null
    New-Item -ItemType Directory -Path (Join-Path $dirPath "MASS_Data\StreamingAssets") -Force | Out-Null
    New-Item -ItemType Directory -Path (Join-Path $dirPath "save\CHF") -Force | Out-Null
    New-Item -ItemType Directory -Path (Join-Path $dirPath "save\SU") -Force | Out-Null
    New-Item -ItemType Directory -Path (Join-Path $dirPath "save\optional_dlc") -Force | Out-Null

    [System.IO.File]::WriteAllText((Join-Path $dirPath "MASS.exe"), "FAKE_EXE", $utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $dirPath "GameAssembly.dll"), $gaContent, $utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $dirPath "NEP2.dll"), $(if ($isVn) { "VN_NEP2" } else { "INTL_NEP2" }), $utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $dirPath "version_map.txt"), $versionMapText, $utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $dirPath "MASS_Data\il2cpp_data\Metadata\global-metadata.dat"), "FAKE_META", $utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $dirPath "MASS_Data\StreamingAssets\ls.dat"), "FAKE_LS", $utf8NoBom)

    $cfgJson = if ($isVn) {
        '{"TW":{"mycard":"","appstore":""},"VN":"true"}'
    } else {
        '{"TW":{"mycard":"","appstore":""}}'
    }
    [System.IO.File]::WriteAllText((Join-Path $dirPath "MASS_Data\StreamingAssets\ConfigFile.json"), $cfgJson, $utf8NoBom)
}

function Write-DualVerAcifFile {
    param(
        [string]$BoxName,
        [string]$SdkAppId,
        [string]$AccountName,
        [string]$AppToken = "tok_test_1234567890abcdef_0123456789abcdef0123456789abcdef",
        [int64]$AppUid = 987654321,
        [int]$LoginType = 1,
        [bool]$MirrorSaveLimpc = $false
    )
    $accDir = Join-Path $AccountsRoot $BoxName
    $profDir = Join-Path $accDir ("Profile\.limpc\" + $SdkAppId + "\prod")
    if (-not (Test-Path -LiteralPath $profDir)) {
        New-Item -ItemType Directory -Path $profDir -Force | Out-Null
    }
    $eulaId = if ($SdkAppId -eq "6626468") { "gamota_gl_vietnamese" } else { "lilith_gl_en" }
    $eulaVer = if ($SdkAppId -eq "6626468") { 0 } else { 2022031101 }
    $payloadObj = @{
        auto_login = 1
        confirmed_eula = @(('{"eula_id":"' + $eulaId + '","eula_version":' + $eulaVer + '}'))
        device_id = "dualver-test-device-id-0001-abcdef1234567890"
        historical_acc = @()
        last_account = @{
            app_uid       = $AppUid
            app_token     = $AppToken
            account       = $AccountName
            lilith_account = $AccountName
            lilith_type   = 1
            login_type    = $LoginType
            open_id       = ("1001-" + $AppUid + "-00000000000000000000000000000000")
            qr_auto_login = 0
            qr_mode       = 0
        }
        ver = 1
    }
    $payload = $payloadObj | ConvertTo-Json -Depth 5 -Compress
    $bytes = ConvertTo-LimpcAcifBytes $payload
    $acifPath = Join-Path $profDir "acif.dat"
    [System.IO.File]::WriteAllBytes($acifPath, $bytes)
    if ($MirrorSaveLimpc) {
        $saveLimDir = Join-Path $accDir ("save\limpc\" + $SdkAppId + "\prod")
        if (-not (Test-Path -LiteralPath $saveLimDir)) {
            New-Item -ItemType Directory -Path $saveLimDir -Force | Out-Null
        }
        [System.IO.File]::WriteAllBytes((Join-Path $saveLimDir "acif.dat"), $bytes)
    }
    return $acifPath
}

function Get-ControlSelfVisibleFlag([System.Windows.Forms.Control]$ctrl) {
    if ($null -eq $ctrl) { return $false }
    $flags = [System.Reflection.BindingFlags]::Instance -bor [System.Reflection.BindingFlags]::NonPublic
    $mGetState = [System.Windows.Forms.Control].GetMethod("GetState", $flags)
    if ($null -ne $mGetState) {
        return [bool]$mGetState.Invoke($ctrl, [object[]]@(2))
    }
    return [bool]$ctrl.Visible
}

function Assert-VisibleDialogLayoutClean($rootCtrl, [string]$dialogLabel = "Dialog") {
    if ($null -eq $rootCtrl) { throw "$dialogLabel root control is null" }
    $cw = [int]$rootCtrl.ClientSize.Width
    $ch = [int]$rootCtrl.ClientSize.Height
    $visCtrls = @()
    foreach ($c in $rootCtrl.Controls) {
        if ($null -eq $c) { continue }
        if (-not (Get-ControlSelfVisibleFlag $c)) { continue }
        $c.Left   | Should Not BeLessThan 0
        $c.Top    | Should Not BeLessThan 0
        $c.Width  | Should BeGreaterThan 0
        $c.Height | Should BeGreaterThan 0
        $c.Right  | Should Not BeGreaterThan $cw
        $c.Bottom | Should Not BeGreaterThan $ch
        $visCtrls += $c
        if ($c -is [System.Windows.Forms.Panel] -and $c.Controls.Count -gt 0) {
            Assert-VisibleDialogLayoutClean $c ($dialogLabel + "." + $c.Name)
        }
    }
    for ($i = 0; $i -lt $visCtrls.Count; $i++) {
        $a = $visCtrls[$i]
        for ($j = ($i + 1); $j -lt $visCtrls.Count; $j++) {
            $b = $visCtrls[$j]
            $inter = [System.Drawing.Rectangle]::Intersect($a.Bounds, $b.Bounds)
            if ($inter.Width -gt 0 -and $inter.Height -gt 0) {
                throw ("Overlapping visible sibling controls in " + $dialogLabel + ": " + $a.GetType().Name + " " + $a.Bounds + " vs " + $b.GetType().Name + " " + $b.Bounds)
            }
        }
    }
}

function Get-AllDialogControlsRecursive($parent) {
    $out = New-Object System.Collections.ArrayList
    if ($null -eq $parent) { return $out }
    foreach ($c in $parent.Controls) {
        [void]$out.Add($c)
        if ($c.Controls -and $c.Controls.Count -gt 0) {
            foreach ($sub in (Get-AllDialogControlsRecursive $c)) {
                [void]$out.Add($sub)
            }
        }
    }
    return $out
}

function Assert-MinimalistDialogAudit($dlg, [string]$dialogLabel) {
    $allCtrls = @(Get-AllDialogControlsRecursive $dlg)
    $headerBars = @($allCtrls | Where-Object { $_.GetType().FullName -eq "RoKMinimalUi.RoKHeaderBar" })
    $headerBars.Count | Should Be 0

    $chips = @($allCtrls | Where-Object { $_.GetType().FullName -eq "RoKMinimalUi.RoKChip" })
    $chips.Count | Should Be 0

    foreach ($c in $allCtrls) {
        $tName = $c.GetType().FullName
        if ($tName -eq "RoKMinimalUi.RoKCheckRow") {
            $c.Boxed | Should Be $false
            ([string]$c.Subtitle) | Should Be ""
            ([string]$c.Title).Length | Should BeGreaterThan 0
            ([string]$c.Title).Length | Should Not BeGreaterThan 48
            ([string]$c.Title).Contains("`n") | Should Be $false
        }
        if ($c -is [System.Windows.Forms.Button]) {
            $bc = $c.BackColor
            # Reject flashy bright-blue mode buttons (24,54,108) or bright cyan/green badges
            (($bc.R -eq 24 -and $bc.G -eq 54 -and $bc.B -eq 108)) | Should Be $false
            (($bc.R -eq 16 -and $bc.G -eq 185 -and $bc.B -eq 129)) | Should Be $false
        }
        if ($c -is [System.Windows.Forms.Label]) {
            $bc = $c.BackColor
            (($bc.R -eq 16 -and $bc.G -eq 30 -and $bc.B -eq 52)) | Should Be $false
            (($bc.R -eq 13 -and $bc.G -eq 20 -and $bc.B -eq 33)) | Should Be $false
        }
    }
    Assert-VisibleDialogLayoutClean $dlg $dialogLabel
}

try {
    # Snapshot real workspace Zigp\Accounts\ and Zigp\config\ before tests
    $realAccountsDir   = Join-Path $script:AppRoot "Accounts"
    $realConfigDir     = Join-Path $script:AppRoot "config"
    $realMetaPath      = Join-Path $realConfigDir "accounts_meta.json"
    $realGamePathsFile = Join-Path $realConfigDir "game_paths.json"
    $realGamePathTxt   = Join-Path $realConfigDir "game_path.txt"
    $realCreateCfgFile = Join-Path $realConfigDir "create_account_config.json"

    $realAccountsBefore = if (Test-Path -LiteralPath $realAccountsDir) {
        @((Get-ChildItem -LiteralPath $realAccountsDir -Directory -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Name | Sort-Object)) -join "|"
    } else { "__MISSING__" }
    $realMetaHashBefore = if (Test-Path -LiteralPath $realMetaPath) {
        (Get-FileHash -LiteralPath $realMetaPath -Algorithm SHA256).Hash
    } else { "__MISSING__" }
    $realGamePathsHashBefore = if (Test-Path -LiteralPath $realGamePathsFile) {
        (Get-FileHash -LiteralPath $realGamePathsFile -Algorithm SHA256).Hash
    } else { "__MISSING__" }
    $realGameTxtHashBefore = if (Test-Path -LiteralPath $realGamePathTxt) {
        (Get-FileHash -LiteralPath $realGamePathTxt -Algorithm SHA256).Hash
    } else { "__MISSING__" }
    $realCreateCfgHashBefore = if (Test-Path -LiteralPath $realCreateCfgFile) {
        (Get-FileHash -LiteralPath $realCreateCfgFile -Algorithm SHA256).Hash
    } else { "__MISSING__" }
    $realConfigCountBefore = if (Test-Path -LiteralPath $realConfigDir) {
        @(Get-ChildItem -LiteralPath $realConfigDir -File -ErrorAction SilentlyContinue).Count
    } else { -1 }

    # Create isolated temp workspace with independent VN & Intl fake clients
    New-Item -ItemType Directory -Path $script:TestTempRoot -Force | Out-Null
    $fakeVnDir   = Join-Path $script:TestTempRoot "game_vn"
    $fakeIntlDir = Join-Path $script:TestTempRoot "game_intl"
    $fakeCfgDir  = Join-Path $script:TestTempRoot "config"
    $fakeAccDir  = Join-Path $script:TestTempRoot "Accounts"
    $fakeLogsDir = Join-Path $script:TestTempRoot "logs"

    New-FakeRoKGameClientDir $fakeVnDir   $true  "VN_TOKEN_111"   "VN_GAME_ASSEMBLY_BIN"
    New-FakeRoKGameClientDir $fakeIntlDir $false "INTL_TOKEN_222" "INTL_GAME_ASSEMBLY_BIN"
    New-Item -ItemType Directory -Path $fakeCfgDir -Force | Out-Null
    New-Item -ItemType Directory -Path $fakeAccDir -Force | Out-Null
    New-Item -ItemType Directory -Path $fakeLogsDir -Force | Out-Null

    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText((Join-Path $fakeCfgDir "accounts_meta.json"), "{}", $utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $fakeCfgDir "proxy_pool.txt"), "10.20.1.1:8001:u1:p1`r`n10.20.1.2:8002:u2:p2`r`n", $utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $script:TestTempRoot "Sandboxie.ini"), "[GlobalSettings]`r`n", $utf8NoBom)
    $initGamePathsJson = ([ordered]@{
        VnGameDir          = $fakeVnDir
        IntlGameDir        = $fakeIntlDir
        DefaultGameVersion = "intl"
    } | ConvertTo-Json -Depth 3)
    [System.IO.File]::WriteAllText((Join-Path $fakeCfgDir "game_paths.json"), $initGamePathsJson, $utf8NoBom)

    $env:ZIGP_TEST_MODE = "1"
    $Global:ToolRoot = $script:TestTempRoot

    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing

    $layeredModules = @(
        "src\Core\01_Config.ps1",
        "src\Core\02_Win32Native.ps1",
        "src\Engine\01_SaveParser.ps1",
        "src\Engine\02_BoxFlagSync.ps1",
        "src\Engine\03_ProxyEngine.ps1",
        "src\Engine\04_SandboxManager.ps1",
        "src\Engine\07_BulkAccountEngine.ps1",
        "src\Engine\05_SystemOptimizer.ps1",
        "src\Engine\06_AutoUpdater.ps1",
        "src\Bots\01_TelemetryState.ps1",
        "src\Bots\02_WorldBot.ps1",
        "src\Bots\03_CityEconomyBot.ps1",
        "src\Bots\04_RewardAllianceBot.ps1",
        "src\Bots\05_CommanderRiftBot.ps1",
        "src\Bots\06_VisualTreesData.ps1",
        "src\Bots\07_AutoMarketBot.ps1",
        "src\Bots\08_AccountOpsBot.ps1",
        "src\UI\01_UiComponents.ps1",
        "src\UI\02_AccountDialogs.ps1",
        "src\UI\03_FeatureDialogs.ps1",
        "src\UI\04_StrategyDialogs.ps1",
        "src\UI\07_OrderDialogs.ps1",
        "src\UI\08_BoxContextDialogs.ps1",
        "src\UI\05_MainForm.ps1",
        "src\UI\06_Orchestrator.ps1"
    )
    foreach ($relMod in $layeredModules) {
        $modFull = Join-Path $script:AppRoot $relMod
        if (-not (Test-Path -LiteralPath $modFull)) {
            throw "Required module missing for tests: $modFull"
        }
        . $modFull
    }

    # Re-pin isolated paths defensively after dot-sourcing
    $ToolRoot = $script:TestTempRoot
    $ConfigRoot = $fakeCfgDir
    $AccountsRoot = $fakeAccDir
    $LogsRoot = $fakeLogsDir
    $MetaFile = Join-Path $ConfigRoot "accounts_meta.json"
    $script:SandboxieIniPath = Join-Path $script:TestTempRoot "Sandboxie.ini"
    $script:CreateAccountConfigFile = Join-Path $ConfigRoot "create_account_config.json"
    $script:BotLogFile = Join-Path $LogsRoot "bot_activity.log"
    if ("RoKAsyncEngine" -as [type]) {
        [RoKAsyncEngine]::StopBackgroundMonitor()
    }
    if ("RoKWin32" -as [type]) {
        try { [RoKWin32]::SyncAutoArranger($false, "HORIZONTAL", 0, 0, $true, "", $false) } catch {}
    }

    function Reset-DualVerPathsToTestDirs {
        $Global:VnGameDir = ""
        $Global:IntlGameDir = ""
        [void](Set-RoKGameDirForVersion "vn" $fakeVnDir)
        [void](Set-RoKGameDirForVersion "intl" $fakeIntlDir)
    }

    function Compute-TestMd5Hex([string]$filePath) {
        $md5 = [System.Security.Cryptography.MD5]::Create()
        $fs = [System.IO.File]::OpenRead($filePath)
        try {
            $hb = $md5.ComputeHash($fs)
            return (-join ($hb | ForEach-Object { $_.ToString("X2") }))
        } finally {
            $fs.Dispose()
            $md5.Dispose()
        }
    }

    Describe "R1: Independent VN & International Game Paths (01_Config.ps1)" {
        It "Detects VN vs Intl folders via ConfigFile.json and normalizes aliases" {
            Get-DetectedRoKFolderVersion $fakeVnDir   | Should Be "vn"
            Get-DetectedRoKFolderVersion $fakeIntlDir | Should Be "intl"

            Normalize-RoKGameVersion "vietnam" | Should Be "vn"
            Normalize-RoKGameVersion "6626468" | Should Be "vn"
            Normalize-RoKGameVersion "global"  | Should Be "intl"
            Normalize-RoKGameVersion "2104267" | Should Be "intl"
            Get-RoKGameVersionLabel "vn" $true   | Should Be "VN"
            Get-RoKGameVersionLabel "intl" $true | Should Be "QT"
        }

        It "Stores VN and Intl paths independently in game_paths.json without mutual overwrite and survives reload" {
            $Global:VnGameDir = ""
            $Global:IntlGameDir = ""
            $resVn = Set-RoKGameDirForVersion "vn" $fakeVnDir
            $resVn | Should Be $fakeVnDir
            $Global:VnGameDir | Should Be $fakeVnDir

            $resIn = Set-RoKGameDirForVersion "intl" $fakeIntlDir
            $resIn | Should Be $fakeIntlDir
            $Global:VnGameDir   | Should Be $fakeVnDir
            $Global:IntlGameDir | Should Be $fakeIntlDir

            $gpFile = Join-Path $ConfigRoot "game_paths.json"
            $gpFile | Should Exist
            $gpObj = [System.IO.File]::ReadAllText($gpFile, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
            $gpObj.VnGameDir   | Should Be $fakeVnDir
            $gpObj.IntlGameDir | Should Be $fakeIntlDir

            # Reset in-memory globals and reload from disk
            $Global:VnGameDir = ""
            $Global:IntlGameDir = ""
            $Global:BaseGameDir = ""
            Load-GamePathsConfigFromDisk
            (Get-RoKGameDirForVersion "vn")   | Should Be $fakeVnDir
            (Get-RoKGameDirForVersion "intl") | Should Be $fakeIntlDir
        }

        It "Rejects incomplete game folders and preserves existing valid config" {
            Reset-DualVerPathsToTestDirs
            $badDir = Join-Path $script:TestTempRoot "bad_incomplete_game"
            New-Item -ItemType Directory -Path $badDir -Force | Out-Null
            [System.IO.File]::WriteAllText((Join-Path $badDir "MASS.exe"), "FAKE", $utf8NoBom)

            $badRes = Set-RoKGameDirForVersion "vn" $badDir
            $badRes | Should BeNullOrEmpty
            (Get-RoKGameDirForVersion "vn")   | Should Be $fakeVnDir
            (Get-RoKGameDirForVersion "intl") | Should Be $fakeIntlDir
        }

        It "Returns exact version_map.txt MD5 launch token per target directory first" {
            Reset-DualVerPathsToTestDirs
            $expVnTok   = Compute-TestMd5Hex (Join-Path $fakeVnDir "version_map.txt")
            $expIntlTok = Compute-TestMd5Hex (Join-Path $fakeIntlDir "version_map.txt")
            $expVnTok | Should Not Be $expIntlTok

            $gotVn   = Get-RoKLaunchToken $fakeVnDir
            $gotIntl = Get-RoKLaunchToken $fakeIntlDir
            $gotVn   | Should Be $expVnTok
            $gotIntl | Should Be $expIntlTok

            # Querying VN again after Intl must not leak Intl cached token
            (Get-RoKLaunchToken $fakeVnDir) | Should Be $expVnTok
        }

        It "Startup succeeds whenever at least one version (VN only or Intl only) is valid" {
            $oneOnlyRoot = Join-Path $script:TestTempRoot "one_ver_startup"
            $oneCfg = Join-Path $oneOnlyRoot "config"
            New-Item -ItemType Directory -Path $oneCfg -Force | Out-Null
            $oneJson = ([ordered]@{
                VnGameDir          = $fakeVnDir
                IntlGameDir        = ""
                DefaultGameVersion = "vn"
            } | ConvertTo-Json -Depth 3)
            [System.IO.File]::WriteAllText((Join-Path $oneCfg "game_paths.json"), $oneJson, $utf8NoBom)

            $psOne = [powershell]::Create()
            try {
                [void]$psOne.AddScript(@"
`$ErrorActionPreference = 'Stop'
`$env:ZIGP_TEST_MODE = '1'
`$Global:ToolRoot = '$oneOnlyRoot'
. '$($script:AppRoot)\src\Core\01_Config.ps1'
@{
    Vn   = `$Global:VnGameDir
    Intl = `$Global:IntlGameDir
    Base = `$Global:BaseGameDir
}
"@)
                $outOne = $psOne.Invoke()
                $psOne.HadErrors | Should Be $false
                $outOne[0].Vn   | Should Be $fakeVnDir
                $outOne[0].Intl | Should Be ""
                $outOne[0].Base | Should Be $fakeVnDir
            } finally {
                $psOne.Dispose()
            }

            $cfgSrc = [System.IO.File]::ReadAllText((Join-Path $script:AppRoot "src\Core\01_Config.ps1"), [System.Text.Encoding]::UTF8)
            ($cfgSrc -match '\(-not \$Global:VnGameDir\)\s*-and\s*\(-not \$Global:IntlGameDir\)') | Should Be $true
        }
    }

    Describe "R1: Per-Box Version Creation, Junctions, Shared Binaries & Strict SDK Isolation" {
        It "Creates VN Guest Box and Intl TK/MK Box with distinct junctions, shared_bin, tokens, and accounts_meta GameVersion" {
            Reset-DualVerPathsToTestDirs
            $script:SharedBinSyncedUtcByVer = @{}

            $guestVn = New-AccountBoxWithCredentials "" "" "" "Guest VN" "" $false "GUEST" 6 "" 0 $false "" $false @() $false "Acc_1" "vn"
            $guestVn | Should Be "Acc_1"

            $credIntl = New-AccountBoxWithCredentials "intl_u@example.com" "PassIntl123" "" "Intl Acc" "" $false "EXISTING" 0 "" 0 $false "" $false @() $false "Acc_2" "intl"
            $credIntl | Should Be "Acc_2"

            $bulkRes = Import-BulkAccountsAndCreateBoxes -RawText "vn_u1@example.com|PassVn1`r`nintl_u2@example.com|PassIntl2" -DuplicatePolicy "SKIP" -DefaultLabel "BulkTest" -AutoAssignProxy $false -GameVersion "vn"
            @($bulkRes.CreatedBoxes).Count | Should Be 2
            $bulkBox1 = $bulkRes.CreatedBoxes[0]
            $bulkBox1 | Should Be "Acc_3"

            $meta = Get-AccountMeta
            $meta["Acc_1"].GameVersion | Should Be "vn"
            $meta["Acc_2"].GameVersion | Should Be "intl"
            $meta["Acc_3"].GameVersion | Should Be "vn"

            (Test-JunctionPointsToTarget (Join-Path $AccountsRoot "Acc_1\MASS_Data") (Join-Path $fakeVnDir "MASS_Data"))   | Should Be $true
            (Test-JunctionPointsToTarget (Join-Path $AccountsRoot "Acc_2\MASS_Data") (Join-Path $fakeIntlDir "MASS_Data")) | Should Be $true
            (Test-JunctionPointsToTarget (Join-Path $AccountsRoot "Acc_3\MASS_Data") (Join-Path $fakeVnDir "MASS_Data"))   | Should Be $true

            # Verify separated shared_bin\vn and shared_bin\intl and matching Box binaries
            (Join-Path $ConfigRoot "shared_bin\vn\GameAssembly.dll")   | Should Exist
            (Join-Path $ConfigRoot "shared_bin\intl\GameAssembly.dll") | Should Exist
            [System.IO.File]::ReadAllText((Join-Path $AccountsRoot "Acc_1\GameAssembly.dll")) | Should Be "VN_GAME_ASSEMBLY_BIN"
            [System.IO.File]::ReadAllText((Join-Path $AccountsRoot "Acc_2\GameAssembly.dll")) | Should Be "INTL_GAME_ASSEMBLY_BIN"

            # Verify rok_client_token.txt per Box matches version_map.txt MD5
            $tokVn   = Get-RoKLaunchToken $fakeVnDir
            $tokIntl = Get-RoKLaunchToken $fakeIntlDir
            [System.IO.File]::ReadAllText((Join-Path $AccountsRoot "Acc_1\save\rok_client_token.txt")).Trim() | Should Be $tokVn
            [System.IO.File]::ReadAllText((Join-Path $AccountsRoot "Acc_2\save\rok_client_token.txt")).Trim() | Should Be $tokIntl

            # Verify Chay_Acc_X.bat passes the matching token
            $bat1 = [System.IO.File]::ReadAllText((Join-Path $AccountsRoot "Acc_1\Chay_Acc_1.bat"))
            $bat2 = [System.IO.File]::ReadAllText((Join-Path $AccountsRoot "Acc_2\Chay_Acc_2.bat"))
            $bat1.Contains($tokVn)   | Should Be $true
            $bat2.Contains($tokIntl) | Should Be $true
        }

        It "Aborts New-AccountFolder cleanly without orphan Acc_X or fallback when selected version dir is missing" {
            Reset-DualVerPathsToTestDirs
            $Global:VnGameDir = ""
            Sync-ComputedBaseGameDir

            $orphanDir = Join-Path $AccountsRoot "Acc_99"
            $failRes = New-AccountFolder "Acc_99" "ShouldFail" "vn_missing@example.com" "Pass123" $false $false "" $false @() $false "vn"
            $failRes | Should BeNullOrEmpty
            (Test-Path -LiteralPath $orphanDir) | Should Be $false

            Reset-DualVerPathsToTestDirs
        }

        It "Enforces strict 6626468 (VN) vs 2104267 (Intl) SDK filtering in token checks, save parser, backup, restore & EULA cache" {
            Reset-DualVerPathsToTestDirs
            $script:LimpcTokenCache.Clear()
            $script:BoxReportCache.Clear()

            # Acc_3 is a VN box (vn_u1@example.com). Wipe EULA/acif and seed ONLY Global 2104267 acif.dat
            $acc3Dir = Join-Path $AccountsRoot "Acc_3"
            Remove-Item -LiteralPath (Join-Path $acc3Dir "Profile\.limpc") -Recurse -Force -ErrorAction SilentlyContinue
            Remove-Item -LiteralPath (Join-Path $acc3Dir "save\limpc") -Recurse -Force -ErrorAction SilentlyContinue
            [void](Write-DualVerAcifFile -BoxName "Acc_3" -SdkAppId "2104267" -AccountName "vn_u1@example.com" -AppToken "tok_wrong_intl_sdk" -AppUid 21040001 -MirrorSaveLimpc $true)

            (Test-BoxHasSavedLimpcToken "Acc_3" "vn_u1@example.com") | Should Be $false
            $repWrong = Get-RealBoxSaveReport "Acc_3" $acc3Dir $true
            $repWrong.HasLoginToken | Should Be $false

            # Now seed VN 6626468 acif.dat
            $script:LimpcTokenCache.Clear()
            $script:BoxReportCache.Clear()
            [void](Write-DualVerAcifFile -BoxName "Acc_3" -SdkAppId "6626468" -AccountName "vn_u1@example.com" -AppToken "tok_valid_vn_sdk_123" -AppUid 66260001 -MirrorSaveLimpc $true)

            (Test-BoxHasSavedLimpcToken "Acc_3" "vn_u1@example.com") | Should Be $true
            $repRight = Get-RealBoxSaveReport "Acc_3" $acc3Dir $true
            $repRight.HasLoginToken | Should Be $true

            # Backup VN SDK session -> sdk_app_id.txt must be 6626468
            (Backup-BoxSdkSession "Acc_3" "66260001") | Should Be $true
            $tagPath = Join-Path $acc3Dir "save\sdk_sessions\66260001\sdk_app_id.txt"
            $tagPath | Should Exist
            ([System.IO.File]::ReadAllText($tagPath)).Trim() | Should Be "6626468"

            # Cross-SDK restore MUST be refused: create an Intl session backup folder inside Acc_3 and try restoring while Acc_3 is VN
            $intlSessDir = Join-Path $acc3Dir "save\sdk_sessions\21049999"
            New-Item -ItemType Directory -Path $intlSessDir -Force | Out-Null
            Copy-Item -LiteralPath (Join-Path $acc3Dir "Profile\.limpc\2104267\prod\acif.dat") -Destination (Join-Path $intlSessDir "acif.dat") -Force
            [System.IO.File]::WriteAllText((Join-Path $intlSessDir "sdk_app_id.txt"), "2104267", [System.Text.Encoding]::ASCII)
            (Restore-BoxSdkSession "Acc_3" "21049999") | Should Be $false

            # Same-SDK restore on VN succeeds
            (Restore-BoxSdkSession "Acc_3" "66260001") | Should Be $true

            # Ensure-BoxEulaAgreedCache preserves VN 6626468 token while forcing 2104267 to clean EULA-only
            Ensure-BoxEulaAgreedCache "Acc_3"
            $vnAcifDec = ConvertFrom-LimpcAcifBytes ([System.IO.File]::ReadAllBytes((Join-Path $acc3Dir "Profile\.limpc\6626468\prod\acif.dat")))
            $inAcifDec = ConvertFrom-LimpcAcifBytes ([System.IO.File]::ReadAllBytes((Join-Path $acc3Dir "Profile\.limpc\2104267\prod\acif.dat")))
            ($vnAcifDec -match '"app_token"\s*:\s*"tok_valid_vn_sdk_123"') | Should Be $true
            ($vnAcifDec -match 'gamota_gl_vietnamese') | Should Be $true
            ($inAcifDec -match 'lilith_gl_en') | Should Be $true
            ($inAcifDec -match '"app_token"\s*:\s*""') | Should Be $true
        }

        It "Enforces Import-BulkAccountsAndCreateBoxes UPDATE policy: preserves omitted version, switches when stopped, blocks switch when running" {
            Reset-DualVerPathsToTestDirs

            # 1. Omitting GameVersion on UPDATE preserves Acc_3 as "vn"
            $upKeep = Import-BulkAccountsAndCreateBoxes -RawText "vn_u1@example.com|PassVn1|UpdatedNote" -DuplicatePolicy "UPDATE" -AutoAssignProxy $false -GameVersion ""
            (@($upKeep.UpdatedBoxes) -contains "Acc_3") | Should Be $true
            (Resolve-BoxGameVersion "Acc_3") | Should Be "vn"

            # 2. Switching when running is blocked
            Mock Get-RunningAccountProcesses { return @{ "Acc_3" = @{ PID = 55555; Handle = [IntPtr]::Zero; RamMB = 100 } } }
            $upRun = Import-BulkAccountsAndCreateBoxes -RawText "vn_u1@example.com|PassVn1" -DuplicatePolicy "UPDATE" -AutoAssignProxy $false -GameVersion "intl"
            (@($upRun.UpdatedBoxes) -contains "Acc_3") | Should Be $true
            (Resolve-BoxGameVersion "Acc_3") | Should Be "vn"
            (Test-JunctionPointsToTarget (Join-Path $AccountsRoot "Acc_3\MASS_Data") (Join-Path $fakeVnDir "MASS_Data")) | Should Be $true

            # 3. Switching when stopped re-points junctions to Intl
            Mock Get-RunningAccountProcesses { return @{} }
            $upStop = Import-BulkAccountsAndCreateBoxes -RawText "vn_u1@example.com|PassVn1" -DuplicatePolicy "UPDATE" -AutoAssignProxy $false -GameVersion "intl"
            (@($upStop.UpdatedBoxes) -contains "Acc_3") | Should Be $true
            (Resolve-BoxGameVersion "Acc_3") | Should Be "intl"
            (Test-JunctionPointsToTarget (Join-Path $AccountsRoot "Acc_3\MASS_Data") (Join-Path $fakeIntlDir "MASS_Data")) | Should Be $true
        }

        It "Refuses Repair-CorruptedOfficialLsDat on VN client when .bak is missing" {
            Reset-DualVerPathsToTestDirs
            $vnLs = Join-Path $fakeVnDir "MASS_Data\StreamingAssets\ls.dat"
            $vnBak = $vnLs + ".bak"
            if (Test-Path -LiteralPath $vnBak) { Remove-Item -LiteralPath $vnBak -Force }
            [System.IO.File]::WriteAllText($vnLs, "CORRUPT_VN_LS_CONTENT", $utf8NoBom)

            Mock Get-Process { return @() } -ParameterFilter { $Name -eq "MASS" }
            $repLs = Repair-CorruptedOfficialLsDat $vnLs
            $repLs | Should Be $false
            [System.IO.File]::ReadAllText($vnLs, $utf8NoBom) | Should Be "CORRUPT_VN_LS_CONTENT"
        }
    }

    Describe "R2: Sua Box Version Switching & Minimalist <Tao> WinForms Audit" {
        It "Blocks version switch in Show-EditAccountDialog when Box is running and allows switch when stopped" {
            Reset-DualVerPathsToTestDirs
            # Acc_3 is currently "intl"; verify running guard blocks switching to "vn"
            Mock Get-RunningAccountProcesses { return @{ "Acc_3" = @{ PID = 66666; Handle = [IntPtr]::Zero; RamMB = 120 } } }
            $edRun = Show-EditAccountDialog "Acc_3" -TestNoShow
            try {
                $edRun.Controls.VerVnRadio.Enabled   | Should Be $false
                $edRun.Controls.VerIntlRadio.Enabled | Should Be $false
                # Force radio state to simulate attempted change and invoke save
                $edRun.Controls.VerVnRadio.Checked = $true
                $okRun = Invoke-EditAccountSave $edRun.Dialog.Tag
                $okRun | Should Be $false
                $edRun.State.LastGuardError | Should Be "RUNNING_BOX_GUARD"
                (Resolve-BoxGameVersion "Acc_3") | Should Be "intl"
            } finally {
                if ($edRun -and $edRun.Dialog) { $edRun.Dialog.Dispose() }
            }

            # Now stopped: switch Acc_3 from "intl" -> "vn"
            Mock Get-RunningAccountProcesses { return @{} }
            # Set BoundUsername to verify reset when new SDK lacks token
            $mPre = Get-AccountMeta
            $mPre["Acc_3"].BoundUsername = "vn_u1@example.com"
            $mPre["Acc_3"].LoginStatus = "LOGGED_IN"
            Save-AccountMeta $mPre
            # Clear VN 6626468 acif so new SDK lacks token
            Remove-Item -LiteralPath (Join-Path $AccountsRoot "Acc_3\Profile\.limpc\6626468") -Recurse -Force -ErrorAction SilentlyContinue
            Remove-Item -LiteralPath (Join-Path $AccountsRoot "Acc_3\save\limpc\6626468") -Recurse -Force -ErrorAction SilentlyContinue
            Remove-Item -LiteralPath (Join-Path $AccountsRoot "Acc_3\save\sdk_sessions\66260001") -Recurse -Force -ErrorAction SilentlyContinue
            $script:LimpcTokenCache.Clear()

            $edStop = Show-EditAccountDialog "Acc_3" -TestNoShow
            try {
                $edStop.Controls.VerVnRadio.Enabled | Should Be $true
                $edStop.Controls.VerVnRadio.Checked = $true
                $okStop = Invoke-EditAccountSave $edStop.Dialog.Tag
                $okStop | Should Be $true
            } finally {
                if ($edStop -and $edStop.Dialog) { $edStop.Dialog.Dispose() }
            }

            $mPost = Get-AccountMeta
            $mPost["Acc_3"].GameVersion   | Should Be "vn"
            $mPost["Acc_3"].BoundUsername | Should Be ""
            $mPost["Acc_3"].LoginStatus   | Should Be "PENDING"
            (Test-JunctionPointsToTarget (Join-Path $AccountsRoot "Acc_3\MASS_Data") (Join-Path $fakeVnDir "MASS_Data")) | Should Be $true
        }

        It "Passes minimalist WinForms audit (0 banners/chips/badges, unboxed short-label RoKCheckRow, bounds & 0 overlaps) on all 5 dialogs" {
            Reset-DualVerPathsToTestDirs
            Mock Get-RunningAccountProcesses { return @{} }

            $d1 = Show-BatchCreateBoxDialog -TestNoShow
            try { Assert-MinimalistDialogAudit $d1.Dialog "Show-BatchCreateBoxDialog" } finally { $d1.Dialog.Dispose() }

            $d2 = Show-BulkPasteAccountsDialog "" -TestNoShow
            try { Assert-MinimalistDialogAudit $d2.Dialog "Show-BulkPasteAccountsDialog" } finally { $d2.Dialog.Dispose() }

            $d3 = Show-CreateAccountPhoneDialog "" -TestNoShow
            try { Assert-MinimalistDialogAudit $d3.Dialog "Show-CreateAccountPhoneDialog" } finally { $d3.Dialog.Dispose() }

            $d4 = Show-GamePathsConfigDialog -TestNoShow
            try { Assert-MinimalistDialogAudit $d4.Dialog "Show-GamePathsConfigDialog" } finally { $d4.Dialog.Dispose() }

            # Audit Edit dialog in both GUEST (Acc_1) and EXISTING (Acc_2) modes
            $d5g = Show-EditAccountDialog "Acc_1" -TestNoShow
            try { Assert-MinimalistDialogAudit $d5g.Dialog "Show-EditAccountDialog(GUEST)" } finally { $d5g.Dialog.Dispose() }

            $d5e = Show-EditAccountDialog "Acc_2" -TestNoShow
            try { Assert-MinimalistDialogAudit $d5e.Dialog "Show-EditAccountDialog(EXISTING)" } finally { $d5e.Dialog.Dispose() }
        }

        It "Propagates GameVersion from Show-BatchCreateBoxDialog to Mode A & Mode B and syncs chkCreateAccPhone bidirectionally" {
            Reset-DualVerPathsToTestDirs

            $dChoose = Show-BatchCreateBoxDialog -TestNoShow
            try {
                $dChoose.Controls.VerVnRadio.Checked = $true
                $dChoose.Controls.GuestModeRadio.Checked = $true
                Invoke-BatchCreateContinue $dChoose.Dialog.Tag
                $dChoose.State.Val | Should Be "GUEST"
                $dChoose.State.GameVersion | Should Be "vn"
            } finally {
                $dChoose.Dialog.Dispose()
            }

            $dBulk = Show-BulkPasteAccountsDialog "" -TestNoShow
            try {
                $dBulk.Controls.VerVnRadio.Checked   | Should Be $true
                $dBulk.Controls.VerIntlRadio.Checked | Should Be $false
            } finally {
                $dBulk.Dialog.Dispose()
            }

            $script:SyncingChecks = $true
            try { $chkCreateAccPhone.SetCheckedSilent($false) } finally { $script:SyncingChecks = $false }
            $dGuest = Show-CreateAccountPhoneDialog "" -TestNoShow
            try {
                $dGuest.Controls.VerVnRadio.Checked   | Should Be $true
                $dGuest.Controls.VerIntlRadio.Checked | Should Be $false

                $dGuest.Controls.EnableBatchCheck.Checked = $true
                $chkCreateAccPhone.Checked | Should Be $true
                $dGuest.Controls.EnableBatchCheck.Checked = $false
                $chkCreateAccPhone.Checked | Should Be $false
            } finally {
                $dGuest.Dialog.Dispose()
            }
        }

        It "Exposes 7th column GameVer in dgvBox and Phien ban Game row after row 29 in dgvInfo without shifting icon rows" {
            Reset-DualVerPathsToTestDirs
            Mock Get-RunningAccountProcesses { return @{} }

            $dgvBox.Columns.Count | Should Be 7
            $dgvBox.Columns[6].Name | Should Be "GameVer"
            Refresh-AllBoxesGrid

            $verByBox = @{}
            for ($ri = 0; $ri -lt $dgvBox.Rows.Count; $ri++) {
                $bn = [string]$dgvBox.Rows[$ri].Cells[0].Value
                $bv = [string]$dgvBox.Rows[$ri].Cells[6].Value
                $verByBox[$bn] = $bv
            }
            $verByBox["Acc_1"] | Should Be "VN"
            $verByBox["Acc_2"] | Should Be "QT"
            $verByBox["Acc_3"] | Should Be "VN"

            # Verify Show-EmptyCharacterDetails includes Phien ban Game at row 2 (after Trang thai Box)
            $repEmpty = Get-RealBoxSaveReport "Acc_1" (Join-Path $AccountsRoot "Acc_1") $true
            $enEmpty  = Ensure-AccountMetaEntry (Get-AccountMeta) "Acc_1"
            Show-EmptyCharacterDetails "Acc_1" $repEmpty $enEmpty $null
            ([string]$dgvInfo.Rows[1].Cells[0].Value) | Should Match 'Tr.*Box'
            ([string]$dgvInfo.Rows[2].Cells[0].Value) | Should Match 'Phi.*Game'
            ([string]$dgvInfo.Rows[2].Cells[1].Value) | Should Be (Get-RoKGameVersionLabel "vn" $false)

            # Verify Show-RealCharacterDetails keeps rows 10..29 intact and appends Phien ban Game after row 29
            $fakeChar = @{
                RoleId = "1001"
                GovernorName = "GovTest"
                Server = "#4121"
                CityHallText = "CH 25"
                Power = 1234567
                VipLevel = 10
                ApCurrent = 900
                ApMax = 1000
                AllianceName = "ALLY"
                CivilizationId = 6
                Food = 1000; Wood = 2000; Stone = 3000; Gold = 4000; Gem = 500
                HeroCount = 1; HeroIds = @(1)
                HasSnapshot = $true
                SaveTime = "2026-12-14 10:00"
            }
            $repReal = Get-RealBoxSaveReport "Acc_1" (Join-Path $AccountsRoot "Acc_1") $true
            $repReal.Characters = @($fakeChar)
            Show-RealCharacterDetails "Acc_1" $fakeChar $repReal $enEmpty $null

            $script:InfoRowIconMap[10] | Should Be "food"
            $script:InfoRowIconMap[14] | Should Be "gem"
            $script:InfoRowIconMap[19] | Should Be "gift"
            $script:InfoRowIconMap[20] | Should Be "scout"
            $script:InfoRowIconMap[25] | Should Be "infantry"
            $script:InfoRowIconMap[29] | Should Be "alliance"

            $gameVerRowIdx = -1
            for ($k = 0; $k -lt $dgvInfo.Rows.Count; $k++) {
                if ([string]$dgvInfo.Rows[$k].Cells[0].Value -match 'Phi.*n b.*n Game') {
                    $gameVerRowIdx = $k
                    break
                }
            }
            $gameVerRowIdx | Should BeGreaterThan 29
            ([string]$dgvInfo.Rows[$gameVerRowIdx].Cells[1].Value) | Should Be (Get-RoKGameVersionLabel "vn" $false)
        }
    }

    Describe "R1/R3: VN lang=vi CEF Compatibility & Clean Root Directory Layout" {
        It "Uses language-independent CEF card geometry & URL event codes compatible with VN lang=vi" {
            $nativeSrc = [System.IO.File]::ReadAllText((Join-Path $script:AppRoot "src\Core\02_Win32Native.ps1"), [System.Text.Encoding]::UTF8)
            $sbSrc     = [System.IO.File]::ReadAllText((Join-Path $script:AppRoot "src\Engine\04_SandboxManager.ps1"), [System.Text.Encoding]::UTF8)

            # InspectLoginCardState inspects white card & #d32f2f red pixels (no English DOM text dependency)
            ($nativeSrc -match 'InspectLoginCardState') | Should Be $true
            ($nativeSrc -match 'Sign in with|Log in with|Email or Phone|Forgot Password') | Should Be $false

            # Get-BoxCurrentLimpcState matches evt_code 204110 and #/main (works with ?lang=vi)
            ($sbSrc -match ([regex]::Escape('https://lim-pc\.lilithgame\.com/#/([a-zA-Z0-9_\-]+)'))) | Should Be $true

            # Get-LoginCardClickPlan calculates coordinates cleanly from visualInfo / cefW / cefH
            $visPass = Parse-LoginCardVisualState "DETECTED|CODE_LOGIN|170|15|630|435|95|166|310|800|450"
            $visPass.CardDetected | Should Be $true
            $visPass.ActiveTab    | Should Be "CODE_LOGIN"
            $plan = Get-LoginCardClickPlan 800 450 $visPass
            $plan.PassTabDx | Should Be 95
            $plan.PassTabY  | Should Be 166
            $plan.SubmitY   | Should Be 310
            $plan.UserY     | Should BeGreaterThan $plan.PassTabY
            $plan.PassY     | Should BeGreaterThan $plan.UserY
            $plan.PassTabProbeYs.Count | Should BeGreaterThan 0
        }

        It "Verifies clean R3 directory structure at repo root and valid live Zigp\Accounts junctions" {
            foreach ($reqDir in @("Rise of Kingdoms VN", "Rise of Kingdoms Global", "Zigp", "Build", "Installer")) {
                (Test-Path -LiteralPath (Join-Path $script:RepoRoot $reqDir)) | Should Be $true
            }
            # No obsolete Rise of Kingdoms junction at root or inside Zigp\
            (Test-Path -LiteralPath (Join-Path $script:RepoRoot "Rise of Kingdoms")) | Should Be $false
            (Test-Path -LiteralPath (Join-Path $script:AppRoot "Rise of Kingdoms"))  | Should Be $false

            # All live Zigp\Accounts\Acc_* junctions point to valid existing MASS_Data targets
            $liveAccDirs = @(Get-ChildItem -LiteralPath $realAccountsDir -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^Acc_\d+$' })
            foreach ($ad in $liveAccDirs) {
                $md = Join-Path $ad.FullName "MASS_Data"
                (Test-Path -LiteralPath $md) | Should Be $true
                $it = Get-Item -LiteralPath $md -Force -ErrorAction Stop
                [bool]($it.Attributes -band [System.IO.FileAttributes]::ReparsePoint) | Should Be $true
                $tgt = [string](@($it.Target)[0])
                ($tgt -match 'Rise of Kingdoms (Global|VN)') | Should Be $true
                (Test-Path -LiteralPath $tgt) | Should Be $true
            }
        }
    }

    Describe "Gate 2 Regression Guards: SDK Isolation, Round-Trip, ls.dat Check & Updater Cache" {
        It "Rejects untagged legacy sdk_sessions on VN boxes and avoids Start.exe hang in ZIGP_TEST_MODE" {
            Reset-DualVerPathsToTestDirs
            $vnBox = New-AccountBoxWithCredentials "" "" "" "Gate2 VN Guard" "" $false "GUEST" 6 "" 0 $false "" $false @() $false "Acc_10" "vn"
            $vnBox | Should Be "Acc_10"

            $acc10Dir = Join-Path $AccountsRoot "Acc_10"
            $vnAcifPath = Join-Path $acc10Dir "Profile\.limpc\6626468\prod\acif.dat"
            # Seed untagged legacy sdk_sessions\77711122\acif.dat (NO sdk_app_id.txt)
            $untaggedSess = Join-Path $acc10Dir "save\sdk_sessions\77711122"
            New-Item -ItemType Directory -Path $untaggedSess -Force | Out-Null
            $untaggedJson = (@{
                auto_login = 1
                device_id = "legacy-dev-777"
                last_account = @{
                    app_uid    = 77711122
                    app_token  = "tok_untagged_legacy_777_0123456789abcdef0123456789abcdef"
                    account    = "legacy_intl@example.com"
                    login_type = 1
                }
            } | ConvertTo-Json -Depth 4 -Compress)
            [System.IO.File]::WriteAllBytes((Join-Path $untaggedSess "acif.dat"), (ConvertTo-LimpcAcifBytes $untaggedJson))

            # Even if Sandboxie.ini exists, ZIGP_TEST_MODE=1 must never invoke Find-SandboxieStart / Start.exe
            Mock Find-SandboxieStart { throw "Find-SandboxieStart must not execute in ZIGP_TEST_MODE=1" }

            $resUntagged = Restore-BoxSdkSession "Acc_10" "77711122"
            $resUntagged | Should Be $false

            $curVnDec = ConvertFrom-LimpcAcifBytes ([System.IO.File]::ReadAllBytes($vnAcifPath))
            ($curVnDec -match 'tok_untagged_legacy_777') | Should Be $false

            # Now verify tagged matching VN session restores cleanly without invoking Find-SandboxieStart in ZIGP_TEST_MODE=1
            [void](Write-DualVerAcifFile -BoxName "Acc_10" -SdkAppId "6626468" -AccountName "vn_tag@example.com" -AppToken "tok_tagged_vn_888_0123456789abcdef0123456789abcdef" -AppUid 66268888 -MirrorSaveLimpc $true)
            (Backup-BoxSdkSession "Acc_10" "66268888") | Should Be $true
            { Restore-BoxSdkSession "Acc_10" "66268888" } | Should Not Throw
            (Restore-BoxSdkSession "Acc_10" "66268888") | Should Be $true
        }

        It "Treats EULA-only VN acif.dat + stale LoginData as HasLoginToken=false and preserves 2104267 session across intl->vn->intl round-trip" {
            Reset-DualVerPathsToTestDirs
            Mock Get-RunningAccountProcesses { return @{} }

            # Part A: VN box with EULA-only 6626468 acif.dat AND leftover save\LoginData (>40 bytes) -> HasLoginToken MUST be $false
            $acc1Dir = Join-Path $AccountsRoot "Acc_1"
            Ensure-BoxEulaAgreedCache "Acc_1" $true
            $staleLd = Join-Path $acc1Dir "save\LoginData"
            [System.IO.File]::WriteAllText($staleLd, ("app_uid=123456789;region=US;ip=1.2.3.4;" + ("x" * 64)), $utf8NoBom)
            [void]$script:BoxReportCache.Remove("Acc_1")
            $repEulaPlusLd = Get-RealBoxSaveReport "Acc_1" $acc1Dir $true
            $repEulaPlusLd.HasLoginToken | Should Be $false
            Remove-Item -LiteralPath $staleLd -Force -ErrorAction SilentlyContinue

            # Part B: Show-EditAccountDialog intl -> vn -> intl round-trip
            $editBox = New-AccountBoxWithCredentials "rt_edit@example.com" "PassRt1" "" "RT Edit" "" $false "EXISTING" 0 "" 0 $false "" $false @() $false "Acc_11" "intl"
            $editBox | Should Be "Acc_11"
            $acc11Dir = Join-Path $AccountsRoot "Acc_11"
            [void](Write-DualVerAcifFile -BoxName "Acc_11" -SdkAppId "2104267" -AccountName "rt_edit@example.com" -AppToken "tok_intl_rt_edit_0123456789abcdef0123456789abcdef" -AppUid 21047701 -MirrorSaveLimpc $true)
            [System.IO.File]::WriteAllText((Join-Path $acc11Dir "save\LoginData"), ("app_uid=21047701;region=GL;" + ("y" * 64)), $utf8NoBom)
            [System.IO.File]::WriteAllText((Join-Path $acc11Dir "save\playAppUid"), "21047701", [System.Text.Encoding]::ASCII)
            $script:LimpcTokenCache.Clear()
            $script:BoxReportCache.Clear()
            (Test-BoxHasSavedLimpcToken "Acc_11" "rt_edit@example.com") | Should Be $true

            # Switch intl -> vn via Show-EditAccountDialog
            $edToVn = Show-EditAccountDialog "Acc_11" -TestNoShow
            try {
                $edToVn.Controls.VerVnRadio.Checked = $true
                (Invoke-EditAccountSave $edToVn.Dialog.Tag) | Should Be $true
            } finally {
                $edToVn.Dialog.Dispose()
            }
            (Resolve-BoxGameVersion "Acc_11") | Should Be "vn"
            (Join-Path $acc11Dir "save\sdk_sessions\21047701\acif.dat") | Should Exist
            ([System.IO.File]::ReadAllText((Join-Path $acc11Dir "save\sdk_sessions\21047701\sdk_app_id.txt"))).Trim() | Should Be "2104267"
            (Join-Path $acc11Dir "save\LoginData")  | Should Not Exist
            (Join-Path $acc11Dir "save\playAppUid") | Should Not Exist
            $script:LimpcTokenCache.Clear()
            (Test-BoxHasSavedLimpcToken "Acc_11" "rt_edit@example.com") | Should Be $false

            # Switch vn -> intl via Show-EditAccountDialog -> 2104267 token MUST be restored
            $edToIntl = Show-EditAccountDialog "Acc_11" -TestNoShow
            try {
                $edToIntl.Controls.VerIntlRadio.Checked = $true
                (Invoke-EditAccountSave $edToIntl.Dialog.Tag) | Should Be $true
            } finally {
                $edToIntl.Dialog.Dispose()
            }
            (Resolve-BoxGameVersion "Acc_11") | Should Be "intl"
            $script:LimpcTokenCache.Clear()
            (Test-BoxHasSavedLimpcToken "Acc_11" "rt_edit@example.com") | Should Be $true

            # Part C: Import-BulkAccountsAndCreateBoxes UPDATE intl -> vn -> intl round-trip
            $bulkBox = New-AccountBoxWithCredentials "rt_bulk@example.com" "PassBulk1" "" "RT Bulk" "" $false "EXISTING" 0 "" 0 $false "" $false @() $false "Acc_12" "intl"
            $bulkBox | Should Be "Acc_12"
            $acc12Dir = Join-Path $AccountsRoot "Acc_12"
            [void](Write-DualVerAcifFile -BoxName "Acc_12" -SdkAppId "2104267" -AccountName "rt_bulk@example.com" -AppToken "tok_intl_rt_bulk_0123456789abcdef0123456789abcdef" -AppUid 21047702 -MirrorSaveLimpc $true)
            [System.IO.File]::WriteAllText((Join-Path $acc12Dir "save\LoginData"), ("app_uid=21047702;region=GL;" + ("z" * 64)), $utf8NoBom)
            [System.IO.File]::WriteAllText((Join-Path $acc12Dir "save\playAppUid"), "21047702", [System.Text.Encoding]::ASCII)
            $script:LimpcTokenCache.Clear()
            $script:BoxReportCache.Clear()

            $swBulkVn = Import-BulkAccountsAndCreateBoxes -RawText "rt_bulk@example.com|PassBulk1" -DuplicatePolicy "UPDATE" -AutoAssignProxy $false -GameVersion "vn"
            (@($swBulkVn.UpdatedBoxes) -contains "Acc_12") | Should Be $true
            (Resolve-BoxGameVersion "Acc_12") | Should Be "vn"
            (Join-Path $acc12Dir "save\sdk_sessions\21047702\acif.dat") | Should Exist
            (Join-Path $acc12Dir "save\LoginData")  | Should Not Exist
            (Join-Path $acc12Dir "save\playAppUid") | Should Not Exist
            $script:LimpcTokenCache.Clear()
            (Test-BoxHasSavedLimpcToken "Acc_12" "rt_bulk@example.com") | Should Be $false

            $swBulkIntl = Import-BulkAccountsAndCreateBoxes -RawText "rt_bulk@example.com|PassBulk1" -DuplicatePolicy "UPDATE" -AutoAssignProxy $false -GameVersion "intl"
            (@($swBulkIntl.UpdatedBoxes) -contains "Acc_12") | Should Be $true
            (Resolve-BoxGameVersion "Acc_12") | Should Be "intl"
            $script:LimpcTokenCache.Clear()
            (Test-BoxHasSavedLimpcToken "Acc_12" "rt_bulk@example.com") | Should Be $true
        }

        It "Preserves acif.dat-only session across Show-EditAccountDialog intl->vn->intl without playAppUid/LoginData and restores BoundUsername + LOGGED_IN" {
            Reset-DualVerPathsToTestDirs
            Mock Get-RunningAccountProcesses { return @{} }

            $acifOnlyBox = New-AccountBoxWithCredentials "acif_only@example.com" "PassAcif1" "" "AcifOnly" "" $false "EXISTING" 0 "" 0 $false "" $false @() $false "Acc_13" "intl"
            $acifOnlyBox | Should Be "Acc_13"
            $acc13Dir = Join-Path $AccountsRoot "Acc_13"
            Remove-Item -LiteralPath (Join-Path $acc13Dir "save\LoginData") -Force -ErrorAction SilentlyContinue
            Remove-Item -LiteralPath (Join-Path $acc13Dir "save\playAppUid") -Force -ErrorAction SilentlyContinue
            [void](Write-DualVerAcifFile -BoxName "Acc_13" -SdkAppId "2104267" -AccountName "acif_only@example.com" -AppToken "tok_acif_only_0123456789abcdef0123456789abcdef" -AppUid 21047703 -MirrorSaveLimpc $false)
            (Join-Path $acc13Dir "save\LoginData")  | Should Not Exist
            (Join-Path $acc13Dir "save\playAppUid") | Should Not Exist
            $script:LimpcTokenCache.Clear()
            $script:BoxReportCache.Clear()
            (Test-BoxHasSavedLimpcToken "Acc_13" "acif_only@example.com") | Should Be $true

            # Switch intl -> vn: must extract app_uid from acif.dat and back up into sdk_sessions\21047703
            $ed1 = Show-EditAccountDialog "Acc_13" -TestNoShow
            try {
                $ed1.Controls.VerVnRadio.Checked = $true
                (Invoke-EditAccountSave $ed1.Dialog.Tag) | Should Be $true
            } finally {
                $ed1.Dialog.Dispose()
            }
            (Resolve-BoxGameVersion "Acc_13") | Should Be "vn"
            (Join-Path $acc13Dir "save\sdk_sessions\21047703\acif.dat") | Should Exist
            ([System.IO.File]::ReadAllText((Join-Path $acc13Dir "save\sdk_sessions\21047703\sdk_app_id.txt"))).Trim() | Should Be "2104267"
            $mMid = Get-AccountMeta
            $mMid["Acc_13"].BoundUsername | Should Be ""
            $mMid["Acc_13"].LoginStatus   | Should Be "PENDING"

            # Switch vn -> intl: must restore 2104267 token AND set BoundUsername + LoginStatus = LOGGED_IN
            $ed2 = Show-EditAccountDialog "Acc_13" -TestNoShow
            try {
                $ed2.Controls.VerIntlRadio.Checked = $true
                (Invoke-EditAccountSave $ed2.Dialog.Tag) | Should Be $true
            } finally {
                $ed2.Dialog.Dispose()
            }
            (Resolve-BoxGameVersion "Acc_13") | Should Be "intl"
            $script:LimpcTokenCache.Clear()
            (Test-BoxHasSavedLimpcToken "Acc_13" "acif_only@example.com") | Should Be $true
            $mBack = Get-AccountMeta
            $mBack["Acc_13"].BoundUsername | Should Be "acif_only@example.com"
            $mBack["Acc_13"].LoginStatus   | Should Be "LOGGED_IN"
        }

        It "Rejects incomplete game folders missing MASS_Data\StreamingAssets\ls.dat in Test-ValidRoKGameFolder" {
            $noLsDir = Join-Path $script:TestTempRoot "incomplete_no_ls"
            New-Item -ItemType Directory -Path (Join-Path $noLsDir "MASS_Data\il2cpp_data\Metadata") -Force | Out-Null
            New-Item -ItemType Directory -Path (Join-Path $noLsDir "MASS_Data\StreamingAssets") -Force | Out-Null
            [System.IO.File]::WriteAllText((Join-Path $noLsDir "MASS.exe"), "FAKE_EXE", $utf8NoBom)
            [System.IO.File]::WriteAllText((Join-Path $noLsDir "GameAssembly.dll"), "FAKE_DLL", $utf8NoBom)
            [System.IO.File]::WriteAllText((Join-Path $noLsDir "MASS_Data\il2cpp_data\Metadata\global-metadata.dat"), "FAKE_META", $utf8NoBom)

            [bool](Test-ValidRoKGameFolder $noLsDir) | Should Be $false

            # Also test nested Rise of Kingdoms Game subfolder missing ls.dat
            $nestedParent = Join-Path $script:TestTempRoot "incomplete_nested"
            $nestedSub = Join-Path $nestedParent "Rise of Kingdoms Game"
            New-Item -ItemType Directory -Path (Join-Path $nestedSub "MASS_Data\il2cpp_data\Metadata") -Force | Out-Null
            [System.IO.File]::WriteAllText((Join-Path $nestedSub "MASS.exe"), "FAKE_EXE", $utf8NoBom)
            [System.IO.File]::WriteAllText((Join-Path $nestedSub "GameAssembly.dll"), "FAKE_DLL", $utf8NoBom)
            [System.IO.File]::WriteAllText((Join-Path $nestedSub "MASS_Data\il2cpp_data\Metadata\global-metadata.dat"), "FAKE_META", $utf8NoBom)

            [bool](Test-ValidRoKGameFolder $nestedParent) | Should Be $false
        }

        It "Clears LastVerifiedLsDatStampByPath cache in Invoke-ApplyLanUpdate before Sync-PendingLsDatPatch" {
            $updSrcDir = Join-Path $script:TestTempRoot "upd_src"
            $updDstRoot = Join-Path $script:TestTempRoot "upd_dst"
            New-Item -ItemType Directory -Path $updSrcDir -Force | Out-Null
            New-Item -ItemType Directory -Path (Join-Path $updDstRoot "config") -Force | Out-Null

            $zipPath = Join-Path $updSrcDir "zigp_update.zip"
            $fsZ = New-Object System.IO.FileStream($zipPath, [System.IO.FileMode]::Create, [System.IO.FileAccess]::Write)
            $zaZ = New-Object System.IO.Compression.ZipArchive($fsZ, [System.IO.Compression.ZipArchiveMode]::Create, $false)
            try {
                $ent = $zaZ.CreateEntry("src/dummy_marker.txt")
                $swE = New-Object System.IO.StreamWriter($ent.Open(), $utf8NoBom)
                $swE.Write("ok")
                $swE.Dispose()
            } finally {
                $zaZ.Dispose()
                $fsZ.Dispose()
            }
            $zipSha = (Get-FileHash -LiteralPath $zipPath -Algorithm SHA256).Hash.ToUpper()
            $verJson = ([ordered]@{
                Version   = "0.0.2"
                BuildId   = "20261214-999999"
                BuildTime = "2026-12-14 18:00:00"
                Sha256    = $zipSha
                SizeBytes = (Get-Item -LiteralPath $zipPath).Length
            } | ConvertTo-Json -Depth 3)
            [System.IO.File]::WriteAllText((Join-Path $updSrcDir "version.json"), $verJson, $utf8NoBom)

            $prevProj = $ProjectRoot
            $prevInstFile = $script:InstalledBuildFile
            $script:SyncObservedEmptyCache = $false
            try {
                $ProjectRoot = $updDstRoot
                $script:InstalledBuildFile = Join-Path $updDstRoot "config\installed_build.json"
                $script:LastVerifiedLsDatStampByPath = @{ "C:\fake\ls.dat" = "stale_stamp_123" }

                Mock Test-RemoteUpdateAvailable {
                    return @{
                        Ok              = $true
                        HasUpdate       = $true
                        RemoteVersion   = "0.0.2"
                        RemoteBuildId   = "20261214-999999"
                        RemoteBuildTime = "2026-12-14 18:00:00"
                        RemoteSha256    = $zipSha
                    }
                }
                Mock Sync-PendingLsDatPatch {
                    $script:SyncObservedEmptyCache = ($script:LastVerifiedLsDatStampByPath.Count -eq 0)
                    return $true
                }

                $updRes = Invoke-ApplyLanUpdate $updSrcDir $false
                $updRes.Ok | Should Be $true
                $script:SyncObservedEmptyCache | Should Be $true
                Assert-MockCalled Sync-PendingLsDatPatch -Times 1
            } finally {
                $ProjectRoot = $prevProj
                $script:InstalledBuildFile = $prevInstFile
            }

            $updSrc = [System.IO.File]::ReadAllText((Join-Path $script:AppRoot "src\Engine\06_AutoUpdater.ps1"), [System.Text.Encoding]::UTF8)
            ($updSrc -match '(?s)\$script:LastVerifiedLsDatStampByPath\.Clear\(\).*?Sync-PendingLsDatPatch') | Should Be $true
        }
    }

    Describe "Non-Destructive Workspace Integrity" {
        It "Leaves real repo Zigp\Accounts\ and Zigp\config\ files completely untouched" {
            $realAccountsAfter = if (Test-Path -LiteralPath $realAccountsDir) {
                @((Get-ChildItem -LiteralPath $realAccountsDir -Directory -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Name | Sort-Object)) -join "|"
            } else { "__MISSING__" }
            $realMetaHashAfter = if (Test-Path -LiteralPath $realMetaPath) {
                (Get-FileHash -LiteralPath $realMetaPath -Algorithm SHA256).Hash
            } else { "__MISSING__" }
            $realGamePathsHashAfter = if (Test-Path -LiteralPath $realGamePathsFile) {
                (Get-FileHash -LiteralPath $realGamePathsFile -Algorithm SHA256).Hash
            } else { "__MISSING__" }
            $realGameTxtHashAfter = if (Test-Path -LiteralPath $realGamePathTxt) {
                (Get-FileHash -LiteralPath $realGamePathTxt -Algorithm SHA256).Hash
            } else { "__MISSING__" }
            $realCreateCfgHashAfter = if (Test-Path -LiteralPath $realCreateCfgFile) {
                (Get-FileHash -LiteralPath $realCreateCfgFile -Algorithm SHA256).Hash
            } else { "__MISSING__" }
            $realConfigCountAfter = if (Test-Path -LiteralPath $realConfigDir) {
                @(Get-ChildItem -LiteralPath $realConfigDir -File -ErrorAction SilentlyContinue).Count
            } else { -1 }

            $realAccountsAfter       | Should Be $realAccountsBefore
            $realMetaHashAfter       | Should Be $realMetaHashBefore
            $realGamePathsHashAfter  | Should Be $realGamePathsHashBefore
            $realGameTxtHashAfter    | Should Be $realGameTxtHashBefore
            $realCreateCfgHashAfter  | Should Be $realCreateCfgHashBefore
            $realConfigCountAfter    | Should Be $realConfigCountBefore
        }
    }
}
finally {
    try {
        if ("RoKWin32" -as [type]) {
            [RoKWin32]::SyncAutoArranger($false, "HORIZONTAL", 0, 0, $true, "", $false)
        }
    } catch {}
    try {
        if ("RoKAsyncEngine" -as [type]) {
            [RoKAsyncEngine]::StopBackgroundMonitor()
        }
    } catch {}
    try {
        if ($form -is [System.Windows.Forms.Form]) {
            $form.Dispose()
        }
    } catch {}
    $env:ZIGP_TEST_MODE = $script:PrevZigpTestMode
    $Global:ToolRoot = $script:PrevGlobalToolRoot
    Remove-DualVerTestTempTreeSafely $script:TestTempRoot
}
