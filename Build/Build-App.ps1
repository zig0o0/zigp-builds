# ==============================================================================
# BUILD & PACKAGING PIPELINE:
#   1. Validates PowerShell AST & 100% 7-bit ASCII across all layers
#   2. Ensures standalone Lua 5.1 patch bundle (ls_patch_bundle.zip) is ready
#   3. Compiles local host executable (Zigp\Zigp-0.0.1.exe)
#   4. Compiles ALL-IN-ONE Single-File Customer Installer (Installer\Zigp-0.0.1.exe)
#      bundling App + Sandboxie-Plus + WinpkFilter NDIS + ProxiFyre + 15 Lua Patches!
# ==============================================================================
$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

$BuildDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$RepoRoot = Split-Path -Parent $BuildDir
$AppRoot  = Join-Path $RepoRoot "Zigp"
$SrcDir   = Join-Path $AppRoot "src"
$DistDir  = Join-Path $RepoRoot "Installer"

if (-not (Test-Path $DistDir)) {
    New-Item -ItemType Directory -Path $DistDir -Force | Out-Null
}

# 1. Validate PowerShell AST syntax & 7-bit ASCII compliance across all modules
Write-Host "=== [1/4] Validating Modular PowerShell AST & 7-bit ASCII Compliance ===" -ForegroundColor Cyan
$psFiles = Get-ChildItem -Path @($SrcDir, $BuildDir, (Join-Path $AppRoot "tools")) -Filter "*.ps1" -Recurse -ErrorAction SilentlyContinue | Where-Object {
    $_.FullName -notmatch '\\(\.agents|docs|dist|Installer|archive)\\'
}

foreach ($f in $psFiles) {
    $tokens = $null
    $errors = $null
    [void][System.Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$tokens, [ref]$errors)
    if ($errors.Count -gt 0) {
        Write-Error "Syntax error in $($f.FullName): $($errors[0].Message)"
    }
    $bytes = [System.IO.File]::ReadAllBytes($f.FullName)
    if ($bytes.Length -ge 3 -and $bytes[0] -eq 239 -and $bytes[1] -eq 187 -and $bytes[2] -eq 191) {
        $bytes = $bytes[3..($bytes.Length - 1)]
        [System.IO.File]::WriteAllBytes($f.FullName, $bytes)
    }
    $nonAscii = @($bytes | Where-Object { $_ -gt 127 }).Count
    if ($nonAscii -gt 0) {
        Write-Error "Non-ASCII bytes ($nonAscii) detected in $($f.FullName)!"
    }
    Write-Host "  [OK] $($f.FullName.Substring($RepoRoot.Length + 1)) (0 parse errors, 100% ASCII)" -ForegroundColor Green
}

# 1b. Verify Embedded C# Controls (02_Win32Native.ps1 & 01_UiComponents.ps1) Compile Cleanly
Write-Host "`n=== [1b/4] Verifying Embedded C# Controls Compilation ===" -ForegroundColor Cyan
$psIso = [powershell]::Create()
try {
    [void]$psIso.AddScript(@"
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
`$ErrorActionPreference = 'Stop'
`$env:ZIGP_TEST_MODE = '1'
`$ScriptRoot = '$SrcDir'
. '$($SrcDir)\Core\01_Config.ps1'
. '$($SrcDir)\Core\02_Win32Native.ps1'
. '$($SrcDir)\UI\01_UiComponents.ps1'
if (-not ('RoKWin32' -as [type]) -or (-not ('RoKTechTreeView' -as [type])) -or (-not ('RoKRadialTalentTreeView' -as [type])) -or (-not ('RoKMinimalUi.Theme' -as [type])) -or (-not ('RoKMinimalUi.RoKDarkScrollBar' -as [type])) -or (-not ('RoKMinimalUi.RoKFuncGearButton' -as [type]))) {
    throw 'Missing compiled C# type!'
}
"@)
    [void]$psIso.Invoke()
    if ($psIso.HadErrors) {
        $errMsg = ($psIso.Streams.Error | ForEach-Object { $_.ToString() }) -join "`n"
        Write-Error "Embedded C# control compilation failed:`n$errMsg"
    }
    Write-Host "  [OK] RoKWin32, RoKTechTreeView, RoKRadialTalentTreeView, RoKMinimalUi compiled cleanly" -ForegroundColor Green
} finally {
    $psIso.Dispose()
}

# 2. Always verify / recompile Lua 5.1 patch bundle for 0-Python customer install
Write-Host "`n=== [2/4] Verifying Pre-Compiled Lua Bytecode Bundle ===" -ForegroundColor Cyan
$bundleZip = Join-Path $AppRoot "tools\patch_bundle\ls_patch_bundle.zip"
$patchPy   = Join-Path $BuildDir "patch_ls.py"
$needBundleRebuild = (-not (Test-Path $bundleZip))
if (-not $needBundleRebuild) {
    $bundleMtime = (Get-Item $bundleZip).LastWriteTimeUtc
    $depFiles = @(Get-Item $patchPy -ErrorAction SilentlyContinue) +
        @(Get-ChildItem -Path (Join-Path $BuildDir "lua_patches") -Filter "*.py" -ErrorAction SilentlyContinue) +
        @(Get-Item (Join-Path $RepoRoot "Rise of Kingdoms Global\MASS_Data\StreamingAssets\ls.dat.bak") -ErrorAction SilentlyContinue) +
        @(Get-Item (Join-Path $RepoRoot "Rise of Kingdoms VN\Rise of Kingdoms Game\MASS_Data\StreamingAssets\ls.dat.bak") -ErrorAction SilentlyContinue)
    foreach ($pf in $depFiles) {
        if ($pf -and $pf.LastWriteTimeUtc -gt $bundleMtime) {
            $needBundleRebuild = $true
            break
        }
    }
}
if ($needBundleRebuild) {
    Write-Host "  [..] Recompiling Lua 5.1 patch bundle from updated lua_patches..." -ForegroundColor Yellow
    & python -B $patchPy
    if ($LASTEXITCODE -ne 0 -or (-not (Test-Path $bundleZip))) {
        Write-Error "Failed to build Zigp\tools\patch_bundle\ls_patch_bundle.zip!"
    }
}
Write-Host "  [OK] Customer Lua patch bundle ready ($([Math]::Round((Get-Item $bundleZip).Length / 1KB, 1)) KB)" -ForegroundColor Green

# 3. Compile Native Windows GUI Host Executable (Zigp\Zigp-0.0.1.exe)
Write-Host "`n=== [3/4] Compiling App Host Executable (Zigp\Zigp-0.0.1.exe) ===" -ForegroundColor Cyan
$cscCandidates = @(
    "C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe",
    "C:\Windows\Microsoft.NET\Framework\v4.0.30319\csc.exe"
)
$cscPath = $cscCandidates | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $cscPath) {
    Write-Error "Cannot find Microsoft .NET Framework csc.exe compiler!"
}

$csHost   = Join-Path $SrcDir "LauncherHost.cs"
$iconCandidates = @(
    (Join-Path $AppRoot "assets\app.ico"),
    (Join-Path $RepoRoot "Rise of Kingdoms Global\MASS_Data\StreamingAssets\TrayIcon\setup.ico"),
    (Join-Path $RepoRoot "Rise of Kingdoms VN\Rise of Kingdoms Game\MASS_Data\StreamingAssets\TrayIcon\setup.ico"),
    (Join-Path $RepoRoot "Rise of Kingdoms Global\MASS_Data\StreamingAssets\TrayIcon\default.ico"),
    (Join-Path $RepoRoot "Rise of Kingdoms VN\Rise of Kingdoms Game\MASS_Data\StreamingAssets\TrayIcon\default.ico"),
    (Join-Path $RepoRoot "game_1\MASS_Data\StreamingAssets\TrayIcon\setup.ico"),
    (Join-Path $RepoRoot "game_1\MASS_Data\StreamingAssets\TrayIcon\default.ico")
)
$iconPath = $iconCandidates | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
if ($iconPath) {
    Write-Host "  [OK] App Icon: $iconPath" -ForegroundColor Green
} else {
    Write-Warning "No .ico file found for /win32icon!"
}

$stageRoot = Join-Path $env:TEMP ("rok_pkg_stage_" + [Guid]::NewGuid().ToString("N").Substring(0, 8))
New-Item -ItemType Directory -Path $stageRoot -Force | Out-Null
$stagedHostExe = Join-Path $stageRoot "Zigp-0.0.1.exe"

$hostManifest = Join-Path $SrcDir "SetupInstaller.manifest"
$hostArgs = @(
    "/nologo",
    "/target:winexe",
    "/optimize+",
    "/r:System.dll",
    "/r:System.Windows.Forms.dll",
    "/out:$stagedHostExe"
)
if (Test-Path $iconPath) {
    $hostArgs += "/win32icon:$iconPath"
}
if (Test-Path $hostManifest) {
    $hostArgs += "/win32manifest:$hostManifest"
}
$hostArgs += $csHost

& $cscPath @hostArgs
if ($LASTEXITCODE -ne 0 -or (-not (Test-Path $stagedHostExe))) {
    Remove-Item -Path $stageRoot -Recurse -Force -ErrorAction SilentlyContinue
    Write-Error "LauncherHost.cs compilation failed!"
}

foreach ($legacyRootExe in @("RoKMultiManager.exe", "RoKMultiManager.exe.old")) {
    $lp = Join-Path $AppRoot $legacyRootExe
    if (Test-Path $lp) {
        try { Remove-Item -Path $lp -Force -ErrorAction Stop } catch {}
    }
}

$rootExe    = Join-Path $AppRoot "Zigp-0.0.1.exe"
$oldRootExe = "$rootExe.old"
if (Test-Path $oldRootExe) {
    Remove-Item -Path $oldRootExe -Force -ErrorAction SilentlyContinue
}
try {
    Copy-Item -Path $stagedHostExe -Destination $rootExe -Force -ErrorAction Stop
} catch {
    if (Test-Path $rootExe) {
        Move-Item -Path $rootExe -Destination $oldRootExe -Force
    }
    Copy-Item -Path $stagedHostExe -Destination $rootExe -Force
}
Write-Host "  [OK] Built $rootExe ($([Math]::Round((Get-Item $rootExe).Length / 1KB, 1)) KB)" -ForegroundColor Green

# 4. Assemble Clean Customer Payload & Compile Single-File All-in-One Setup .EXE
Write-Host "`n=== [4/4] Building Single-File All-in-One Customer Installer (.EXE) ===" -ForegroundColor Cyan
try {
    # 4a. Copy clean modular runtime (0 personal accounts/saves/proxies/logs!)
    $stageSrc = Join-Path $stageRoot "src"
    New-Item -ItemType Directory -Path $stageSrc -Force | Out-Null
    Copy-Item -Path (Join-Path $SrcDir "Main.ps1") -Destination (Join-Path $stageSrc "Main.ps1") -Force
    foreach ($subLayer in @("Core", "Engine", "Bots", "UI")) {
        Copy-Item -Path (Join-Path $SrcDir $subLayer) -Destination (Join-Path $stageSrc $subLayer) -Recurse -Force
    }

    $assetsDir = Join-Path $AppRoot "assets"
    if (Test-Path $assetsDir) {
        Copy-Item -Path $assetsDir -Destination (Join-Path $stageRoot "assets") -Recurse -Force
    }

    # 4b. Copy ProxiFyre runtime (excluding personal app-config.json, proxy bridges & logs/pcaps)
    $stagePx = Join-Path $stageRoot "tools\proxifyre"
    New-Item -ItemType Directory -Path $stagePx -Force | Out-Null
    Get-ChildItem -Path (Join-Path $AppRoot "tools\proxifyre") -File | Where-Object {
        $_.Name -notin @("app-config.json", "app-config.sample.json", "http_bridges.txt", "proxifyre_log.pcap") -and
        $_.Extension -notin @(".log", ".pcap")
    } | ForEach-Object {
        Copy-Item -Path $_.FullName -Destination (Join-Path $stagePx $_.Name) -Force
    }

    # 4c. Copy Lua 5.1 bytecode patch bundle + silent drivers (Sandboxie-Plus + WinpkFilter NDIS)
    $stageBundle = Join-Path $stageRoot "tools\patch_bundle"
    New-Item -ItemType Directory -Path $stageBundle -Force | Out-Null
    Copy-Item -Path $bundleZip -Destination (Join-Path $stageBundle "ls_patch_bundle.zip") -Force

    # 4c2. Build lightweight LAN Delta Update package (Installer\update\zigp_update.zip + version.json)
    $buildId   = (Get-Date).ToString("yyyyMMdd-HHmmss")
    $buildTime = (Get-Date).ToString("yyyy-MM-dd HH:mm:ss")
    $updStage  = Join-Path $env:TEMP ("rok_upd_zip_" + [Guid]::NewGuid().ToString("N").Substring(0, 8) + ".zip")
    $fsUpd = New-Object System.IO.FileStream($updStage, [System.IO.FileMode]::Create, [System.IO.FileAccess]::Write)
    $zaUpd = New-Object System.IO.Compression.ZipArchive($fsUpd, [System.IO.Compression.ZipArchiveMode]::Create, $false)
    try {
        [void][System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zaUpd, $stagedHostExe, "Zigp-0.0.1.exe", [System.IO.Compression.CompressionLevel]::Optimal)
        foreach ($sf in @(Get-ChildItem -Path $stageSrc -Recurse -File)) {
            $rel = "src/" + $sf.FullName.Substring($stageSrc.Length + 1).Replace('\', '/')
            [void][System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zaUpd, $sf.FullName, $rel, [System.IO.Compression.CompressionLevel]::Optimal)
        }
        [void][System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zaUpd, $bundleZip, "tools/patch_bundle/ls_patch_bundle.zip", [System.IO.Compression.CompressionLevel]::NoCompression)
        foreach ($vcDll in @("msvcp140.dll", "msvcp140_atomic_wait.dll", "vcruntime140.dll", "vcruntime140_1.dll")) {
            $vcPath = Join-Path $stagePx $vcDll
            if (Test-Path -LiteralPath $vcPath) {
                [void][System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zaUpd, $vcPath, ("tools/proxifyre/" + $vcDll), [System.IO.Compression.CompressionLevel]::Optimal)
            }
        }
        $stageAssets = Join-Path $stageRoot "assets"
        if (Test-Path $stageAssets) {
            foreach ($af in @(Get-ChildItem -Path $stageAssets -Recurse -File)) {
                $rel = "assets/" + $af.FullName.Substring($stageAssets.Length + 1).Replace('\', '/')
                [void][System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zaUpd, $af.FullName, $rel, [System.IO.Compression.CompressionLevel]::NoCompression)
            }
        }
    } finally {
        $zaUpd.Dispose()
        $fsUpd.Dispose()
    }
    $updSha256 = (Get-FileHash -Path $updStage -Algorithm SHA256).Hash.ToUpper()
    $updSize   = (Get-Item $updStage).Length
    $verObj = [ordered]@{
        Version   = "0.0.1"
        BuildId   = $buildId
        BuildTime = $buildTime
        Sha256    = $updSha256
        SizeBytes = $updSize
    }
    $verJson = $verObj | ConvertTo-Json -Depth 3

    # Pre-populate default GitHub Releases repo & installed_build.json inside the customer setup payload (NEVER includes PAT!)
    $stageCfg = Join-Path $stageRoot "config"
    New-Item -ItemType Directory -Path $stageCfg -Force | Out-Null
    [System.IO.File]::WriteAllText((Join-Path $stageCfg "default_update_url.txt"), "zig0o0/zigp-updates", (New-Object System.Text.UTF8Encoding($false)))
    [System.IO.File]::WriteAllText((Join-Path $stageCfg "installed_build.json"), $verJson, (New-Object System.Text.UTF8Encoding($false)))
    [System.IO.File]::WriteAllText((Join-Path $AppRoot "config\installed_build.json"), $verJson, (New-Object System.Text.UTF8Encoding($false)))

    $stageInst = Join-Path $stageRoot "tools\installers"
    New-Item -ItemType Directory -Path $stageInst -Force | Out-Null
    foreach ($instName in @("CaiDat_Sandboxie.exe", "Windows.Packet.Filter.3.6.2.1.x64.msi")) {
        $srcInst = Join-Path $AppRoot ("tools\installers\" + $instName)
        if (Test-Path $srcInst) {
            Copy-Item -Path $srcInst -Destination (Join-Path $stageInst $instName) -Force
        }
    }

    # 4d. Compress staged tree into payload zip (Store already-compressed .exe/.msi/.zip fast, Optimal for code/icons)
    $payloadZip = Join-Path $env:TEMP ("rok_payload_" + [Guid]::NewGuid().ToString("N").Substring(0, 8) + ".zip")
    $fsZip = New-Object System.IO.FileStream($payloadZip, [System.IO.FileMode]::Create, [System.IO.FileAccess]::Write)
    $arch  = New-Object System.IO.Compression.ZipArchive($fsZip, [System.IO.Compression.ZipArchiveMode]::Create, $false)
    try {
        $allStaged = Get-ChildItem -Path $stageRoot -Recurse -File
        foreach ($sf in $allStaged) {
            $relEntry = $sf.FullName.Substring($stageRoot.Length + 1).Replace('\', '/')
            $compLv   = if ($sf.Extension -in @(".zip", ".msi", ".png") -or $sf.Name -eq "CaiDat_Sandboxie.exe") {
                [System.IO.Compression.CompressionLevel]::NoCompression
            } else {
                [System.IO.Compression.CompressionLevel]::Optimal
            }
            [void][System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile($arch, $sf.FullName, $relEntry, $compLv)
        }
    } finally {
        $arch.Dispose()
        $fsZip.Dispose()
    }

    # Clean Installer\ then write single-file Setup .exe + LAN delta update package (Installer\update\) + Full Rebuild package (Installer\build\)
    Get-ChildItem -Path $DistDir -Force -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
    $distUpdDir = Join-Path $DistDir "update"
    New-Item -ItemType Directory -Path $distUpdDir -Force | Out-Null
    Move-Item -Path $updStage -Destination (Join-Path $distUpdDir "zigp_update.zip") -Force
    [System.IO.File]::WriteAllText((Join-Path $distUpdDir "version.json"), $verJson, (New-Object System.Text.UTF8Encoding($false)))
    Write-Host "  [OK] Built Delta Update Package: Installer\update\zigp_update.zip ($([Math]::Round($updSize / 1KB, 1)) KB, Build $buildId)" -ForegroundColor Green

    $distBldDir = Join-Path $DistDir "build"
    New-Item -ItemType Directory -Path $distBldDir -Force | Out-Null
    $fullBldZip = Join-Path $distBldDir "zigp_full_build.zip"
    $fsBld = New-Object System.IO.FileStream($fullBldZip, [System.IO.FileMode]::Create, [System.IO.FileAccess]::Write)
    $zaBld = New-Object System.IO.Compression.ZipArchive($fsBld, [System.IO.Compression.ZipArchiveMode]::Create, $false)
    try {
        foreach ($bf in @(Get-ChildItem -Path $stageRoot -Recurse -File)) {
            $relB = $bf.FullName.Substring($stageRoot.Length + 1).Replace('\', '/')
            if ($relB -like "tools/installers/*") { continue }
            $compB = if ($bf.Extension -in @(".zip", ".png")) { [System.IO.Compression.CompressionLevel]::NoCompression } else { [System.IO.Compression.CompressionLevel]::Optimal }
            [void][System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zaBld, $bf.FullName, $relB, $compB)
        }
    } finally {
        $zaBld.Dispose()
        $fsBld.Dispose()
    }
    $bldSha256 = (Get-FileHash -Path $fullBldZip -Algorithm SHA256).Hash.ToUpper()
    $bldSize   = (Get-Item $fullBldZip).Length
    $bldVerObj = [ordered]@{
        Version     = "0.0.1"
        BuildId     = $buildId
        BuildTime   = $buildTime
        Sha256      = $bldSha256
        SizeBytes   = $bldSize
        PackageFile = "zigp_full_build.zip"
    }
    [System.IO.File]::WriteAllText((Join-Path $distBldDir "version.json"), ($bldVerObj | ConvertTo-Json -Depth 3), (New-Object System.Text.UTF8Encoding($false)))
    Write-Host "  [OK] Built Full Clean Build Package: Installer\build\zigp_full_build.zip ($([Math]::Round($bldSize / 1KB, 1)) KB, Build $buildId)" -ForegroundColor Green

    $setupExe      = Join-Path $DistDir "Zigp-0.0.1.exe"
    $csSetup       = Join-Path $SrcDir "SetupInstaller.cs"
    $setupManifest = Join-Path $SrcDir "SetupInstaller.manifest"

    $setupArgs = @(
        "/nologo",
        "/target:winexe",
        "/optimize+",
        "/r:System.dll",
        "/r:System.Drawing.dll",
        "/r:System.Windows.Forms.dll",
        "/r:System.ServiceProcess.dll",
        "/r:System.IO.Compression.dll",
        "/r:System.IO.Compression.FileSystem.dll",
        "/win32manifest:$setupManifest",
        "/resource:$payloadZip,RoKSetup.Payload.zip",
        "/out:$setupExe"
    )
    if (Test-Path $iconPath) {
        $setupArgs += "/win32icon:$iconPath"
    }
    $setupArgs += $csSetup

    & $cscPath @setupArgs
    Remove-Item -Path $payloadZip -Force -ErrorAction SilentlyContinue

    if ($LASTEXITCODE -ne 0 -or (-not (Test-Path $setupExe))) {
        Write-Error "SetupInstaller.cs compilation failed!"
    }

    $sizeMB = [Math]::Round((Get-Item $setupExe).Length / 1MB, 2)
    Write-Host "  [OK] Built Single-File Customer Installer: $setupExe ($sizeMB MB)" -ForegroundColor Green
} finally {
    Remove-Item -Path $stageRoot -Recurse -Force -ErrorAction SilentlyContinue
}

# Notify Windows Explorer to refresh .exe icon cache immediately
try {
    if (-not ("ZigpShellNotify" -as [type])) {
        Add-Type -TypeDefinition 'using System; using System.Runtime.InteropServices; public static class ZigpShellNotify { [DllImport("shell32.dll")] public static extern void SHChangeNotify(int wEventId, uint uFlags, IntPtr dwItem1, IntPtr dwItem2); }' -IgnoreWarnings
    }
    [ZigpShellNotify]::SHChangeNotify(0x08000000, 0x0000, [IntPtr]::Zero, [IntPtr]::Zero)
} catch {}

Write-Host "`nBuild succeeded! Ready to deliver single file: Installer\Zigp-0.0.1.exe" -ForegroundColor Green
