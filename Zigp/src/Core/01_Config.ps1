# ==============================================================================
# CORE 01: PROJECT PATHS, AUTO-DISCOVERY, AUTO-MIGRATION & DARK UI PALETTE
# ==============================================================================
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
[System.Windows.Forms.Application]::EnableVisualStyles()

function U([string]$s) {
    return [System.Text.RegularExpressions.Regex]::Unescape($s)
}

if (-not $Global:ToolRoot -or (-not (Test-Path $Global:ToolRoot))) {
    $candidateRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    if ($candidateRoot -and (Test-Path $candidateRoot)) {
        $Global:ToolRoot = $candidateRoot
    } else {
        $Global:ToolRoot = (Get-Location).Path
    }
}

$ToolRoot        = $Global:ToolRoot
$ConfigRoot      = Join-Path $ToolRoot "config"
$LogsRoot        = Join-Path $ToolRoot "logs"
$InstallersRoot  = Join-Path $ToolRoot "tools\installers"
$PatchBundleFile = Join-Path $ToolRoot "tools\patch_bundle\ls_patch_bundle.zip"
$AccountsRoot    = Join-Path $ToolRoot "Accounts"

foreach ($reqDir in @($ConfigRoot, $LogsRoot, $AccountsRoot)) {
    if (-not (Test-Path $reqDir)) {
        New-Item -ItemType Directory -Path $reqDir -Force | Out-Null
    }
}

# Auto-migrate any legacy config files from Accounts\ -> config\ seamlessly
foreach ($legacyCfg in @(
    "accounts_meta.json", "automation_config.json", "build_config.json",
    "research_config.json", "commander_config.json", "rift_config.json",
    "gift_config.json", "alliance_config.json", "alliance_build_config.json", "sysopt_cfg.json",
    "app-config.json", "proxy_pool.txt", "RoK_PerBox_Proxies.ppx"
)) {
    $oldP = Join-Path $AccountsRoot $legacyCfg
    $newP = Join-Path $ConfigRoot $legacyCfg
    if ((Test-Path $oldP) -and (-not (Test-Path $newP))) {
        try { Move-Item -LiteralPath $oldP -Destination $newP -Force } catch {}
    }
}

function Test-ValidRoKGameFolder([string]$dirPath) {
    if (-not $dirPath) { return $null }
    $cleanPath = $dirPath.Trim().Trim('"').TrimEnd('\')
    if (-not $cleanPath -or (-not (Test-Path -LiteralPath $cleanPath))) { return $null }
    if ((Test-Path -LiteralPath (Join-Path $cleanPath "MASS.exe")) -and
        (Test-Path -LiteralPath (Join-Path $cleanPath "GameAssembly.dll")) -and
        (Test-Path -LiteralPath (Join-Path $cleanPath "MASS_Data\il2cpp_data\Metadata\global-metadata.dat")) -and
        (Test-Path -LiteralPath (Join-Path $cleanPath "MASS_Data\StreamingAssets\ls.dat"))) {
        return $cleanPath
    }
    foreach ($subName in @("Rise of Kingdoms Game", "Rise of Kingdoms", "game")) {
        $sub = Join-Path $cleanPath $subName
        if ((Test-Path -LiteralPath (Join-Path $sub "MASS.exe")) -and
            (Test-Path -LiteralPath (Join-Path $sub "GameAssembly.dll")) -and
            (Test-Path -LiteralPath (Join-Path $sub "MASS_Data\il2cpp_data\Metadata\global-metadata.dat")) -and
            (Test-Path -LiteralPath (Join-Path $sub "MASS_Data\StreamingAssets\ls.dat"))) {
            return $sub
        }
    }
    return $null
}

function Normalize-RoKGameVersion([string]$ver) {
    if ([string]::IsNullOrWhiteSpace($ver)) { return "intl" }
    $v = $ver.Trim().ToLowerInvariant()
    if ($v -in @("vn", "vietnam", "viet_nam", "gamota", "6626468", "prodf98f4160e6f3f744828e5b57dfa1") -or
        ($v -match '^(vn|viet\s*nam|gamota)$')) {
        return "vn"
    }
    return "intl"
}

function Get-RoKGameVersionLabel([string]$ver, [bool]$short = $false) {
    $nv = Normalize-RoKGameVersion $ver
    if ($short) {
        if ($nv -eq "vn") { return "VN" }
        return "QT"
    }
    if ($nv -eq "vn") { return (U "Vi\u1ec7t Nam") }
    return (U "Qu\u1ed1c t\u1ebf")
}

function Get-DetectedRoKFolderVersion([string]$dirPath) {
    $validDir = Test-ValidRoKGameFolder $dirPath
    if (-not $validDir) { return $null }
    $cfgFile = Join-Path $validDir "MASS_Data\StreamingAssets\ConfigFile.json"
    if ([System.IO.File]::Exists($cfgFile)) {
        try {
            $raw = [System.IO.File]::ReadAllText($cfgFile, [System.Text.Encoding]::UTF8)
            if ($raw -match '(?i)"VN"\s*:\s*(?:"true"|true)') {
                return "vn"
            }
        } catch {}
    }
    return "intl"
}

function Find-AllSystemInstalledRoKGameFolders {
    $found = New-Object System.Collections.Generic.List[string]
    $seen  = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
    $addIfValid = {
        param([string]$cand)
        $v = Test-ValidRoKGameFolder $cand
        if ($v) {
            $norm = $v.TrimEnd('\')
            if ($seen.Add($norm)) { [void]$found.Add($norm) }
        }
    }

    # 1. Check any currently running MASS.exe processes
    try {
        $runMassList = @(Get-Process -Name "MASS" -ErrorAction SilentlyContinue)
        foreach ($runMass in $runMassList) {
            try {
                if ($runMass -and $runMass.MainModule -and $runMass.MainModule.FileName) {
                    $pDir = Split-Path -Parent $runMass.MainModule.FileName
                    if ($pDir -notmatch '\\Accounts\\Acc_') {
                        & $addIfValid $pDir
                    }
                }
            } catch {}
        }
    } catch {}

    # 2. Check Windows Uninstall Registry keys
    $regRoots = @(
        "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*",
        "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*",
        "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*"
    )
    foreach ($rk in $regRoots) {
        try {
            $items = Get-ItemProperty -Path $rk -ErrorAction SilentlyContinue | Where-Object {
                $_.DisplayName -match 'Rise of Kingdoms'
            }
            foreach ($it in $items) {
                foreach ($cand in @($it.InstallLocation, (Split-Path -Parent ([string]$it.DisplayIcon -replace '"', '')))) {
                    & $addIfValid $cand
                }
            }
        } catch {}
    }

    # 3. Scan standard installation folders across all fixed drives
    $relCandidates = @(
        "Rise of Kingdoms VN\Rise of Kingdoms Game",
        "Rise of Kingdoms VN",
        "Rise of Kingdoms Global",
        "Rise of Kingdoms\Rise of Kingdoms Game",
        "Rise of Kingdoms",
        "Games\Rise of Kingdoms VN\Rise of Kingdoms Game",
        "Games\Rise of Kingdoms Global",
        "Games\Rise of Kingdoms\Rise of Kingdoms Game",
        "Games\Rise of Kingdoms",
        "Program Files\Rise of Kingdoms\Rise of Kingdoms Game",
        "Program Files\Rise of Kingdoms",
        "Program Files (x86)\Rise of Kingdoms\Rise of Kingdoms Game",
        "Program Files (x86)\Rise of Kingdoms"
    )
    try {
        $drives = [System.IO.DriveInfo]::GetDrives() | Where-Object { $_.DriveType -eq [System.IO.DriveType]::Fixed -and $_.IsReady }
        foreach ($drv in $drives) {
            foreach ($rel in $relCandidates) {
                & $addIfValid (Join-Path $drv.RootDirectory.FullName $rel)
            }
        }
    } catch {}

    foreach ($envCand in @(
        (Join-Path $env:LOCALAPPDATA "Programs\Rise of Kingdoms"),
        (Join-Path $env:USERPROFILE "Downloads\Rise of Kingdoms"),
        (Join-Path $env:USERPROFILE "Downloads\Rise of Kingdoms VN"),
        (Join-Path $env:USERPROFILE "Downloads\Rise of Kingdoms Global")
    )) {
        & $addIfValid $envCand
    }
    return @($found.ToArray())
}

function Find-SystemInstalledRoKGameFolder {
    $all = Find-AllSystemInstalledRoKGameFolders
    if ($all -and $all.Count -gt 0) { return [string]$all[0] }
    return $null
}

$Global:VnGameDir          = ""
$Global:IntlGameDir        = ""
$Global:DefaultGameVersion = "intl"
$Global:BaseGameDir        = ""

function Sync-ComputedBaseGameDir {
    $validIntl = Test-ValidRoKGameFolder $Global:IntlGameDir
    $validVn   = Test-ValidRoKGameFolder $Global:VnGameDir
    $Global:IntlGameDir = if ($validIntl) { $validIntl } else { "" }
    $Global:VnGameDir   = if ($validVn)   { $validVn }   else { "" }
    $effBase = if ($Global:IntlGameDir) { $Global:IntlGameDir } elseif ($Global:VnGameDir) { $Global:VnGameDir } else { "" }
    $Global:BaseGameDir = $effBase
    $script:BaseGameDir = $effBase
}

function Load-GamePathsConfigFromDisk {
    $Global:VnGameDir          = ""
    $Global:IntlGameDir        = ""
    $Global:DefaultGameVersion = "intl"
    $Global:BaseGameDir        = ""
    $script:BaseGameDir        = ""

    $jsonFile   = Join-Path $ConfigRoot "game_paths.json"
    $legacyFile = Join-Path $ConfigRoot "game_path.txt"

    if (Test-Path -LiteralPath $jsonFile) {
        try {
            $raw = [System.IO.File]::ReadAllText($jsonFile, [System.Text.Encoding]::UTF8)
            if ($raw -and $raw.Trim().Length -gt 2) {
                $j = $raw | ConvertFrom-Json
                if ($j.VnGameDir) {
                    $vVn = Test-ValidRoKGameFolder ([string]$j.VnGameDir)
                    if ($vVn) { $Global:VnGameDir = $vVn }
                }
                if ($j.IntlGameDir) {
                    $vIntl = Test-ValidRoKGameFolder ([string]$j.IntlGameDir)
                    if ($vIntl) { $Global:IntlGameDir = $vIntl }
                }
                if ($j.DefaultGameVersion) {
                    $Global:DefaultGameVersion = Normalize-RoKGameVersion ([string]$j.DefaultGameVersion)
                }
            }
        } catch {}
    }

    if (Test-Path -LiteralPath $legacyFile) {
        try {
            $savedGp = ([System.IO.File]::ReadAllText($legacyFile, [System.Text.Encoding]::UTF8)).Trim()
            $vLegacy = Test-ValidRoKGameFolder $savedGp
            if ($vLegacy) {
                $detVer = Get-DetectedRoKFolderVersion $vLegacy
                if ($detVer -eq "vn") {
                    if (-not $Global:VnGameDir) { $Global:VnGameDir = $vLegacy }
                } else {
                    if (-not $Global:IntlGameDir) { $Global:IntlGameDir = $vLegacy }
                }
            }
        } catch {}
    }

    Sync-ComputedBaseGameDir
}

function Save-GamePathsConfigToDisk {
    try {
        if (-not (Test-Path -LiteralPath $ConfigRoot)) {
            New-Item -ItemType Directory -Path $ConfigRoot -Force | Out-Null
        }
        $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
        $vnVal   = if ($Global:VnGameDir)   { [string]$Global:VnGameDir }   else { "" }
        $intlVal = if ($Global:IntlGameDir) { [string]$Global:IntlGameDir } else { "" }
        $defVal  = Normalize-RoKGameVersion ([string]$Global:DefaultGameVersion)

        $obj = [ordered]@{
            VnGameDir          = $vnVal
            IntlGameDir        = $intlVal
            DefaultGameVersion = $defVal
        }
        $jsonText = $obj | ConvertTo-Json -Depth 3
        [System.IO.File]::WriteAllText((Join-Path $ConfigRoot "game_paths.json"), $jsonText, $utf8NoBom)

        $compatBase = if ($intlVal) { $intlVal } elseif ($vnVal) { $vnVal } else { "" }
        if ($compatBase) {
            [System.IO.File]::WriteAllText((Join-Path $ConfigRoot "game_path.txt"), $compatBase, $utf8NoBom)
        }
    } catch {}
}

function Get-RoKGameDirForVersion([string]$gameVersion) {
    $ver = Normalize-RoKGameVersion $gameVersion
    $cand = if ($ver -eq "vn") { $Global:VnGameDir } else { $Global:IntlGameDir }
    return (Test-ValidRoKGameFolder $cand)
}

function Set-RoKGameDirForVersion([string]$gameVersion, [string]$dirPath) {
    $ver = Normalize-RoKGameVersion $gameVersion
    $valid = Test-ValidRoKGameFolder $dirPath
    if (-not $valid) { return $null }
    if ($ver -eq "vn") {
        $Global:VnGameDir = $valid
    } else {
        $Global:IntlGameDir = $valid
    }
    Sync-ComputedBaseGameDir
    Save-GamePathsConfigToDisk
    return $valid
}

function Resolve-AllRoKGameFolders([bool]$allowInteractive = $false) {
    Load-GamePathsConfigFromDisk

    $parentRoot = if ($ToolRoot) { Split-Path -Parent $ToolRoot } else { "" }
    $localRelNames = @(
        "Rise of Kingdoms VN",
        "Rise of Kingdoms VN\Rise of Kingdoms Game",
        "Rise of Kingdoms Global",
        "Rise of Kingdoms Game",
        "Rise of Kingdoms",
        "game_1"
    )

    $allCands = New-Object System.Collections.Generic.List[string]
    $seenCands = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
    $addCand = {
        param([string]$p)
        $v = Test-ValidRoKGameFolder $p
        if ($v) {
            $norm = $v.TrimEnd('\')
            if ($seenCands.Add($norm)) { [void]$allCands.Add($norm) }
        }
    }

    if ($env:ZIGP_TEST_MODE -eq "1") {
        foreach ($rel in $localRelNames) {
            if ($ToolRoot) { & $addCand (Join-Path $ToolRoot $rel) }
        }
        foreach ($c in $allCands) {
            $dv = Get-DetectedRoKFolderVersion $c
            if ($dv -eq "vn") {
                if (-not $Global:VnGameDir) { $Global:VnGameDir = $c }
            } else {
                if (-not $Global:IntlGameDir) { $Global:IntlGameDir = $c }
            }
        }
        Sync-ComputedBaseGameDir
        return @{
            VnGameDir   = $Global:VnGameDir
            IntlGameDir = $Global:IntlGameDir
            BaseGameDir = $Global:BaseGameDir
        }
    }

    if ($Global:VnGameDir)   { & $addCand $Global:VnGameDir }
    if ($Global:IntlGameDir) { & $addCand $Global:IntlGameDir }
    foreach ($baseRoot in @($parentRoot, $ToolRoot)) {
        if ($baseRoot -and (Test-Path -LiteralPath $baseRoot)) {
            foreach ($rel in $localRelNames) {
                & $addCand (Join-Path $baseRoot $rel)
            }
        }
    }
    foreach ($sysCand in (Find-AllSystemInstalledRoKGameFolders)) {
        & $addCand $sysCand
    }

    $vnCands   = New-Object System.Collections.Generic.List[string]
    $intlCands = New-Object System.Collections.Generic.List[string]
    foreach ($c in $allCands) {
        $dv = Get-DetectedRoKFolderVersion $c
        if ($dv -eq "vn") { [void]$vnCands.Add($c) }
        else { [void]$intlCands.Add($c) }
    }

    $pickBestCand = {
        param([System.Collections.Generic.List[string]]$list)
        $best = $null
        $bestTicks = -1L
        $legacyLink = Join-Path $ToolRoot "Rise of Kingdoms"
        foreach ($c in $list) {
            try {
                $gaItem = Get-Item -LiteralPath (Join-Path $c "GameAssembly.dll") -ErrorAction SilentlyContinue
                $t = if ($gaItem) { $gaItem.LastWriteTimeUtc.Ticks } else { 0L }
                $isPreferredLocal = (
                    ($parentRoot -and $c.StartsWith($parentRoot, [System.StringComparison]::OrdinalIgnoreCase)) -or
                    ($ToolRoot -and $c.StartsWith($ToolRoot, [System.StringComparison]::OrdinalIgnoreCase))
                ) -and ($c -ine $legacyLink)
                if ((-not $best) -or ($t -gt $bestTicks) -or ($t -eq $bestTicks -and $isPreferredLocal)) {
                    $best = $c
                    $bestTicks = $t
                }
            } catch {}
        }
        return $best
    }

    if (-not $Global:VnGameDir -and $vnCands.Count -gt 0) {
        $Global:VnGameDir = & $pickBestCand $vnCands
    }
    if (-not $Global:IntlGameDir -and $intlCands.Count -gt 0) {
        $Global:IntlGameDir = & $pickBestCand $intlCands
    }

    if ((-not $Global:VnGameDir) -and (-not $Global:IntlGameDir) -and $allowInteractive) {
        $fbd = New-Object System.Windows.Forms.FolderBrowserDialog
        $fbd.Description = U "Ch\u1ecdn th\u01b0 m\u1ee5c c\u00e0i \u0111\u1eb7t game Rise of Kingdoms PC (ch\u1ee9a file MASS.exe):"
        $fbd.ShowNewFolderButton = $false
        if ($fbd.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
            $picked = Test-ValidRoKGameFolder $fbd.SelectedPath
            if ($picked) {
                $pickedVer = Get-DetectedRoKFolderVersion $picked
                if ($pickedVer -eq "vn") { $Global:VnGameDir = $picked }
                else { $Global:IntlGameDir = $picked }
            }
        }
    }

    Sync-ComputedBaseGameDir
    if ($Global:VnGameDir -or $Global:IntlGameDir) {
        Save-GamePathsConfigToDisk
    }
    return @{
        VnGameDir   = $Global:VnGameDir
        IntlGameDir = $Global:IntlGameDir
        BaseGameDir = $Global:BaseGameDir
    }
}

function Resolve-LiveBaseGameFolder([bool]$allowInteractive = $false) {
    $res = Resolve-AllRoKGameFolders $allowInteractive
    if ($res -and $res.BaseGameDir) { return [string]$res.BaseGameDir }
    return $null
}

$BaseGameDir  = Join-Path $ToolRoot "Rise of Kingdoms"
$AltGameDir   = Join-Path $ToolRoot "game_1"
$GamePathConf = Join-Path $ConfigRoot "game_path.txt"

if ($env:ZIGP_TEST_MODE -eq "1") {
    $resolvedGame = Resolve-LiveBaseGameFolder $false
    if ($resolvedGame) {
        $BaseGameDir = $resolvedGame
    } else {
        $Global:BaseGameDir = $BaseGameDir
        $script:BaseGameDir = $BaseGameDir
    }
} else {
    $resolvedDirs = Resolve-AllRoKGameFolders $true
    if ((-not $Global:VnGameDir) -and (-not $Global:IntlGameDir)) {
        [System.Windows.Forms.MessageBox]::Show(
            (U "Kh\u00f4ng t\u00ecm th\u1ea5y b\u1ed9 c\u00e0i game Rise of Kingdoms PC (MASS.exe) tr\u00ean m\u00e1y!`nVui l\u00f2ng t\u1ea3i game Rise of Kingdoms PC tr\u01b0\u1edbc ho\u1eb7c ch\u1ecdn \u0111\u00fang th\u01b0 m\u1ee5c ch\u1ee9a MASS.exe."),
            (U "Ch\u01b0a t\u00ecm th\u1ea5y Game Rise of Kingdoms PC"),
            [System.Windows.Forms.MessageBoxButtons]::OK,
            [System.Windows.Forms.MessageBoxIcon]::Warning
        ) | Out-Null
        exit
    }
    $BaseGameDir = $Global:BaseGameDir
}

$MetaFile = Join-Path $ConfigRoot "accounts_meta.json"
$script:LaunchTokenCache = @{ Path = ""; Length = -1L; Ticks = 0L; Hash = "" }
function Get-RoKLaunchToken([string]$targetGameDir = "") {
    $candPaths = @()
    if ($targetGameDir) { $candPaths += (Join-Path $targetGameDir "version_map.txt") }
    if ($BaseGameDir -and ($BaseGameDir -ine $targetGameDir)) { $candPaths += (Join-Path $BaseGameDir "version_map.txt") }
    foreach ($vp in $candPaths) {
        if (Test-Path -LiteralPath $vp) {
            try {
                $fi = Get-Item -LiteralPath $vp -ErrorAction Stop
                if ($script:LaunchTokenCache.Path -eq $fi.FullName -and
                    $script:LaunchTokenCache.Length -eq $fi.Length -and
                    $script:LaunchTokenCache.Ticks -eq $fi.LastWriteTimeUtc.Ticks -and
                    $script:LaunchTokenCache.Hash) {
                    return $script:LaunchTokenCache.Hash
                }
                $md5 = [System.Security.Cryptography.MD5]::Create()
                $fs = [System.IO.File]::Open($fi.FullName, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
                try {
                    $hashBytes = $md5.ComputeHash($fs)
                }
                finally {
                    $fs.Dispose()
                    $md5.Dispose()
                }
                $hex = -join ($hashBytes | ForEach-Object { $_.ToString("X2") })
                if ($hex.Length -eq 32) {
                    $script:LaunchTokenCache = @{
                        Path   = $fi.FullName
                        Length = $fi.Length
                        Ticks  = $fi.LastWriteTimeUtc.Ticks
                        Hash   = $hex
                    }
                    $script:LaunchToken = $hex
                    return $hex
                }
            }
            catch {}
        }
    }
    return "1041C44F56EF7376294D8632CE9E7FA9"
}
$LaunchToken = Get-RoKLaunchToken $BaseGameDir

# --- DARK MODE UI PALETTE (DEEP OBSIDIAN / MIDNIGHT SLATE) ---
$BgMain       = [System.Drawing.Color]::FromArgb(11, 15, 23)
$BgDark       = $BgMain
$BgPanel      = [System.Drawing.Color]::FromArgb(17, 22, 33)
$BgHeader     = [System.Drawing.Color]::FromArgb(8, 11, 18)
$BgGrid       = [System.Drawing.Color]::FromArgb(21, 27, 40)
$BgGridAlt    = [System.Drawing.Color]::FromArgb(26, 33, 49)
$BgRowSelect  = [System.Drawing.Color]::FromArgb(30, 78, 175)
$BgLog        = [System.Drawing.Color]::FromArgb(9, 12, 19)
$FgWhite      = [System.Drawing.Color]::FromArgb(241, 245, 249)
$FgMuted      = [System.Drawing.Color]::FromArgb(148, 163, 184)
$FgBlueHeader = [System.Drawing.Color]::FromArgb(56, 189, 248)
$FgCyan       = [System.Drawing.Color]::FromArgb(34, 211, 238)
$FgGreen      = [System.Drawing.Color]::FromArgb(74, 222, 128)
$FgGold       = [System.Drawing.Color]::FromArgb(250, 204, 21)
$StatusGreen  = [System.Drawing.Color]::FromArgb(16, 78, 52)
$StatusWait   = [System.Drawing.Color]::FromArgb(30, 41, 59)
$StatusYellow = [System.Drawing.Color]::FromArgb(250, 204, 21)
$BgBtnGreen   = [System.Drawing.Color]::FromArgb(21, 128, 61)
$BorderDark   = [System.Drawing.Color]::FromArgb(40, 51, 71)

# --- ASYNC DISPATCHER & TEST-MODE DETERMINISM FLAGS ---
$script:UiThreadId = [System.Threading.Thread]::CurrentThread.ManagedThreadId
if (-not (Test-Path variable:script:ForceAsyncInTest)) {
    $script:ForceAsyncInTest = $false
}

function Test-ZigpIsUiThread {
    return ([System.Threading.Thread]::CurrentThread.ManagedThreadId -eq $script:UiThreadId)
}

function Test-ZigpShouldRunSync {
    return ($env:ZIGP_TEST_MODE -eq "1" -and (-not $script:ForceAsyncInTest))
}
