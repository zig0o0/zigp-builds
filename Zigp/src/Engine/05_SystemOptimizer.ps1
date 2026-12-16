# ==============================================================================
# ENGINE 05: WINDOW GRID TILING, RAM WORKING-SET TRIMMER & ECO-QOS
# ==============================================================================
$script:SysOptConfigFile = Join-Path $ConfigRoot "sysopt_cfg.json"
$script:SysOptConfig = @{
    ConfigSchemaVer = 12
    Enabled         = $true
    EcoCpuMode      = $true
    AutoTrimRam     = $false
    TrimIntervalSec = 180
    RamCeilingMB    = 2200
    LowGpuPreset    = $true
    TargetFps       = 10
    KillCrashHelper = $true
    AutoArrangeNew  = $true
    LayoutMode      = "HORIZONTAL"
    RunModeIdx      = 2
    ConcurrencyIdx  = 0
    BatchSize       = 10
    HoldTimeIdx      = 3
    WinSizeIdx       = 0
    CycleRestSec     = 4
    RotateCharacters = $false
}
$script:SysOptLock          = New-Object object
$script:AppliedEcoByPid     = @{}
$script:LastOptPassUtc      = [DateTime]::MinValue
$script:LastAutoRamTrimUtc  = [DateTime]::MinValue
$script:LastSysMetricUtc    = [DateTime]::MinValue
$script:LastProcCpuMap      = @{}
$script:CachedSysMetrics    = @{ Count = 0; RamMB = 0; CpuPct = 0.0 }
$script:LastAutoArrangedCnt = 0
$script:AutoArrangeSig      = ""
$script:AutoArrangeSettleLeft = 0
$script:LastAutoArrangeUtc  = [DateTime]::MinValue
$script:AutoArrangeTargets  = @{}

function Sync-BoxFpsCapFile([string]$accName) {
    if (-not $accName) { return }
    $saveDir = Join-Path $AccountsRoot "$accName\save"
    if (-not (Test-Path $saveDir)) { return }
    $fpsFile = Join-Path $saveDir "fps_cap.txt"
    try {
        $newFpsTxt = if ($script:SysOptConfig.Enabled -and $script:SysOptConfig.TargetFps -ge 4 -and $script:SysOptConfig.TargetFps -le 240) { "$($script:SysOptConfig.TargetFps)`n" } else { "" }
        if ($newFpsTxt) {
            $curFpsTxt = if ([System.IO.File]::Exists($fpsFile)) { try { [System.IO.File]::ReadAllText($fpsFile, [System.Text.Encoding]::ASCII) } catch { "" } } else { "" }
            if ($curFpsTxt -ne $newFpsTxt) {
                [System.IO.File]::WriteAllText($fpsFile, $newFpsTxt, [System.Text.Encoding]::ASCII)
            }
        }
        else {
            if ([System.IO.File]::Exists($fpsFile)) { Remove-Item -Path $fpsFile -Force -ErrorAction SilentlyContinue }
        }
    }
    catch {}
    $lockFile = Join-Path $saveDir "win_size_lock.txt"
    try {
        $cfgSz = Get-ConfiguredWindowSize
        $newLockTxt = if ((-not $cfgSz.KeepGame) -and [int]$cfgSz.W -ge 320 -and [int]$cfgSz.H -ge 180) { "$($cfgSz.W)|$($cfgSz.H)`n" } else { "" }
        if ($newLockTxt) {
            $curLockTxt = if ([System.IO.File]::Exists($lockFile)) { try { [System.IO.File]::ReadAllText($lockFile, [System.Text.Encoding]::ASCII) } catch { "" } } else { "" }
            if ($curLockTxt -ne $newLockTxt) {
                [System.IO.File]::WriteAllText($lockFile, $newLockTxt, [System.Text.Encoding]::ASCII)
            }
        }
        else {
            if ([System.IO.File]::Exists($lockFile)) { Remove-Item -Path $lockFile -Force -ErrorAction SilentlyContinue }
        }
    }
    catch {}
}

function Sync-AllBoxesFpsCap {
    Get-ChildItem -Path $AccountsRoot -Directory -ErrorAction SilentlyContinue | ForEach-Object {
        Sync-BoxFpsCapFile $_.Name
    }
}

function Load-SystemOptConfigFromDisk {
    if (-not (Test-Path $script:SysOptConfigFile)) { return }
    try {
        $raw = [System.IO.File]::ReadAllText($script:SysOptConfigFile, [System.Text.Encoding]::UTF8)
        if (-not $raw -or $raw.Trim().Length -lt 4) { return }
        $j = $raw | ConvertFrom-Json
        if ($null -ne $j.Enabled)         { $script:SysOptConfig.Enabled         = [bool]$j.Enabled }
        if ($null -ne $j.EcoCpuMode)      { $script:SysOptConfig.EcoCpuMode      = [bool]$j.EcoCpuMode }
        if ($null -ne $j.AutoTrimRam)     { $script:SysOptConfig.AutoTrimRam     = [bool]$j.AutoTrimRam }
        if ($null -ne $j.TrimIntervalSec) { $script:SysOptConfig.TrimIntervalSec = [Math]::Max(10, [Math]::Min(600, [int]$j.TrimIntervalSec)) }
        if ($null -ne $j.RamCeilingMB)    { $script:SysOptConfig.RamCeilingMB    = [Math]::Max(0, [Math]::Min(8192, [int]$j.RamCeilingMB)) }
        if ($null -ne $j.LowGpuPreset)    { $script:SysOptConfig.LowGpuPreset    = [bool]$j.LowGpuPreset }
        if ($null -ne $j.TargetFps)       { $script:SysOptConfig.TargetFps       = [Math]::Max(0, [Math]::Min(240, [int]$j.TargetFps)) }
        if ($null -ne $j.KillCrashHelper) { $script:SysOptConfig.KillCrashHelper = [bool]$j.KillCrashHelper }
        if ($null -ne $j.AutoArrangeNew)  { $script:SysOptConfig.AutoArrangeNew  = [bool]$j.AutoArrangeNew }
        if ($j.LayoutMode)                { $script:SysOptConfig.LayoutMode      = [string]$j.LayoutMode }
        if ($null -ne $j.RunModeIdx)      { $script:SysOptConfig.RunModeIdx      = [Math]::Max(0, [Math]::Min(2, [int]$j.RunModeIdx)) }
        if ($null -ne $j.ConcurrencyIdx)  { $script:SysOptConfig.ConcurrencyIdx  = [Math]::Max(0, [Math]::Min(10, [int]$j.ConcurrencyIdx)) }
        if ($null -ne $j.BatchSize)       { $script:SysOptConfig.BatchSize       = [Math]::Max(1, [Math]::Min(50, [int]$j.BatchSize)) }
        if ($null -ne $j.HoldTimeIdx)     { $script:SysOptConfig.HoldTimeIdx     = [Math]::Max(0, [Math]::Min(7, [int]$j.HoldTimeIdx)) }
        if ($null -ne $j.WinSizeIdx)      { $script:SysOptConfig.WinSizeIdx      = [Math]::Max(0, [Math]::Min(5, [int]$j.WinSizeIdx)) }
        if ($null -ne $j.CycleRestSec)    { $script:SysOptConfig.CycleRestSec    = [Math]::Max(0, [Math]::Min(3600, [int]$j.CycleRestSec)) }
        if ($null -ne $j.RotateCharacters) { $script:SysOptConfig.RotateCharacters = [bool]$j.RotateCharacters }
        # One-time migration from legacy heavy defaults (30 FPS + EcoCpu off + AutoTrim off) -> smooth multi-box defaults
        $loadedVer = if ($null -ne $j.ConfigSchemaVer) { [int]$j.ConfigSchemaVer } else { 1 }
        $needMigSave = $false
        if ($loadedVer -lt 2) {
            if ($script:SysOptConfig.TargetFps -ge 25 -and (-not $script:SysOptConfig.EcoCpuMode) -and (-not $script:SysOptConfig.AutoTrimRam)) {
                $script:SysOptConfig.TargetFps       = 12
                $script:SysOptConfig.EcoCpuMode      = $true
                $script:SysOptConfig.AutoTrimRam     = $true
                $script:SysOptConfig.TrimIntervalSec = 90
                $script:SysOptConfig.RamCeilingMB    = 1100
            }
            $needMigSave = $true
        }
        if ($loadedVer -lt 5) {
            if ($script:SysOptConfig.LayoutMode -ne "CASCADE") {
                $script:SysOptConfig.LayoutMode = "HORIZONTAL"
            }
            $script:SysOptConfig.ConfigSchemaVer = 5
            $needMigSave = $true
        }
        if ($loadedVer -lt 6) {
            # Turn off aggressive AutoTrimRam to prevent Windows hard page-fault stuttering on live Unity processes
            $script:SysOptConfig.AutoTrimRam     = $false
            $script:SysOptConfig.TrimIntervalSec = 180
            $script:SysOptConfig.RamCeilingMB    = 2200
            $script:SysOptConfig.ConfigSchemaVer = 6
            $needMigSave = $true
        }
        if ($loadedVer -lt 7) {
            # Ensure AutoArrangeNew is automatically ON by default so newly opened / reconnected boxes never stay stuck in center screen
            $script:SysOptConfig.AutoArrangeNew  = $true
            if ($script:SysOptConfig.LayoutMode -ne "CASCADE") {
                $script:SysOptConfig.LayoutMode = "HORIZONTAL"
            }
            $script:SysOptConfig.ConfigSchemaVer = 7
            $needMigSave = $true
        }
        if ($loadedVer -lt 8) {
            if ($script:SysOptConfig.TargetFps -ge 12) { $script:SysOptConfig.TargetFps = 10 }
            $script:SysOptConfig.ConfigSchemaVer = 8
            $needMigSave = $true
        }
        if ($loadedVer -lt 9) {
            $script:SysOptConfig.AutoArrangeNew = $true
            if ($script:SysOptConfig.LayoutMode -ne "CASCADE") {
                $script:SysOptConfig.LayoutMode = "HORIZONTAL"
            }
            $script:SysOptConfig.ConfigSchemaVer = 9
            $needMigSave = $true
        }
        if ($loadedVer -lt 10) {
            # Standardize default window frame to native 816x489 outer (800x450 client) so game engine never fights window size
            $script:SysOptConfig.WinSizeIdx      = 0
            $script:SysOptConfig.AutoArrangeNew  = $true
            if ($script:SysOptConfig.LayoutMode -ne "CASCADE") {
                $script:SysOptConfig.LayoutMode = "HORIZONTAL"
            }
            $script:SysOptConfig.ConfigSchemaVer = 10
            $needMigSave = $true
        }
        if ($loadedVer -lt 11) {
            # Standard FPS lock for every game window: 25 FPS (smooth enough, low CPU/GPU)
            $script:SysOptConfig.Enabled         = $true
            $script:SysOptConfig.TargetFps       = 25
            $script:SysOptConfig.ConfigSchemaVer = 11
            $needMigSave = $true
        }
        if ($loadedVer -lt 12) {
            # Multi-box heavy load: 25 FPS bypassed the background power saver. Lock to 10 FPS
            # (focused window 20 FPS, background 5 FPS, Rift battle 30 FPS) + force Low GPU preset.
            if ($script:SysOptConfig.TargetFps -gt 12) { $script:SysOptConfig.TargetFps = 10 }
            $script:SysOptConfig.LowGpuPreset    = $true
            $script:SysOptConfig.ConfigSchemaVer = 12
            $needMigSave = $true
        }
        if ($needMigSave) {
            Save-SystemOptConfigToDisk
        }
    } catch {}
}

# ------------------------------------------------------------------------------
# Hardware-based safe concurrency cap: each MASS.exe needs ~900 MB RAM + ~0.5 CPU thread.
# Running more boxes than this at the same time causes paging (freeze/lag/crash),
# so extra boxes are rotated through the Smart Pool instead of opened all at once.
# ------------------------------------------------------------------------------
$script:SafeBoxCapCache = 0
function Get-SafeMaxConcurrentBoxes {
    if ($script:SafeBoxCapCache -gt 0) { return $script:SafeBoxCapCache }
    $totalMB = 8192
    $threads = 4
    try {
        if ("RoKAsyncEngine" -as [type]) {
            $totalMB = [RoKAsyncEngine]::GetSystemMemoryMB()
            $threads = [Math]::Max(1, [Environment]::ProcessorCount)
        } else {
            $cs = Get-CimInstance Win32_ComputerSystem -ErrorAction Stop
            $totalMB = [int]([double]$cs.TotalPhysicalMemory / 1MB)
            if ($cs.NumberOfLogicalProcessors) { $threads = [int]$cs.NumberOfLogicalProcessors }
        }
    } catch {}
    $byRam = [int][Math]::Floor(($totalMB - 2500) / 900)
    $byCpu = [int]($threads * 2)
    $cap = [Math]::Max(1, [Math]::Min($byRam, $byCpu))
    $script:SafeBoxCapCache = $cap
    return $cap
}

function Get-ConfiguredWindowSize {
    if ($cmbRunCfg -and $cmbRunCfg.SelectedItem) {
        $selTxt = [string]$cmbRunCfg.SelectedItem
        if ($selTxt -match '816x489') {
            return @{ W = 800; H = 450; Label = "816x489"; KeepGame = $false }
        }
        if ($selTxt -match '(\d+)x(\d+)') {
            $sw = [int]$matches[1]; $sh = [int]$matches[2]
            return @{ W = $sw; H = $sh; Label = "${sw}x${sh}"; KeepGame = $false }
        }
        return @{ W = 0; H = 0; Label = (U "Gi\u1eef c\u1ee1 Game"); KeepGame = $true }
    }
    $idx = if ($script:SysOptConfig -and $null -ne $script:SysOptConfig.WinSizeIdx) { [int]$script:SysOptConfig.WinSizeIdx } else { 0 }
    switch ($idx) {
        0 { return @{ W = 800;  H = 450; Label = "816x489"; KeepGame = $false } }
        1 { return @{ W = 960;  H = 540; Label = "960x540"; KeepGame = $false } }
        2 { return @{ W = 1280; H = 720; Label = "1280x720"; KeepGame = $false } }
        3 { return @{ W = 0;    H = 0;   Label = (U "Gi\u1eef c\u1ee1 Game"); KeepGame = $true } }
        4 { return @{ W = 640;  H = 360; Label = "640x360"; KeepGame = $false } }
        5 { return @{ W = 480;  H = 270; Label = "480x270"; KeepGame = $false } }
        default { return @{ W = 800; H = 450; Label = "816x489"; KeepGame = $false } }
    }
}

function Sync-NativeAutoArranger([bool]$forceNow = $false) {
    try {
        $enabled = [bool]($script:SysOptConfig -and $script:SysOptConfig.AutoArrangeNew)
        $rawMode = if ($script:SysOptConfig -and $script:SysOptConfig.LayoutMode) { $script:SysOptConfig.LayoutMode.ToUpper() } else { "HORIZONTAL" }
        $effMode = if ($rawMode -eq "CASCADE") { "CASCADE" } else { "HORIZONTAL" }
        $cfgSz   = Get-ConfiguredWindowSize
        $skipCsv = ""
        [RoKWin32]::SyncAutoArranger($enabled, $effMode, [int]$cfgSz.W, [int]$cfgSz.H, [bool]$cfgSz.KeepGame, $skipCsv, $forceNow)
    } catch {}
}

function Save-SystemOptConfigToDisk {
    try {
        if (-not (Test-Path $AccountsRoot)) { New-Item -ItemType Directory -Path $AccountsRoot -Force | Out-Null }
        $json = $script:SysOptConfig | ConvertTo-Json -Depth 3
        [System.IO.File]::WriteAllText($script:SysOptConfigFile, $json, (New-Object System.Text.UTF8Encoding($false)))
        Sync-AllBoxesFpsCap
        Sync-NativeAutoArranger $true
    } catch {}
}

Load-SystemOptConfigFromDisk
Sync-AllBoxesFpsCap
Sync-NativeAutoArranger $true

function Get-LiveGameSystemMetrics([bool]$force = $false) {
    $snap = [RoKAsyncEngine]::GetSnapshot()
    if ($null -eq $snap -or $snap.CapturedUtc -eq [DateTime]::MinValue) {
        $snap = [RoKAsyncEngine]::RefreshNowSync()
    }
    $script:CachedSysMetrics = @{
        Count  = if ($snap) { [int]$snap.TotalCount } else { 0 }
        RamMB  = if ($snap) { [int]$snap.TotalRamMB } else { 0 }
        CpuPct = if ($snap) { [double]$snap.TotalCpuPct } else { 0.0 }
    }
    return $script:CachedSysMetrics
}

function Invoke-SystemOptimizationPass([bool]$forceTrim = $false, [bool]$logResult = $false) {
    $lockTaken = [System.Threading.Monitor]::TryEnter($script:SysOptLock)
    if (-not $lockTaken) {
        return @{ SavedMB = 0; AfterMB = 0 }
    }
    try {
        $nowEntry = [DateTime]::UtcNow
        if ((-not $forceTrim) -and (-not $logResult) -and (($nowEntry - $script:LastOptPassUtc).TotalSeconds -lt 3.5)) {
            return @{ SavedMB = 0; AfterMB = 0 }
        }
        $script:LastOptPassUtc = $nowEntry

        $wantEco = [bool]($script:SysOptConfig.Enabled -and $script:SysOptConfig.EcoCpuMode)
        $killCrash = [bool]($script:SysOptConfig.Enabled -and $script:SysOptConfig.KillCrashHelper)
        $isUi = (Get-Command Test-ZigpIsUiThread -ErrorAction SilentlyContinue) -and (Test-ZigpIsUiThread)

        $passRes = [RoKAsyncEngine]::RunSystemOptimizationPassFast($wantEco, $killCrash, $forceTrim)
        if ($passRes.ProcCount -eq 0) {
            $script:AppliedEcoByPid.Clear()
            $script:LastAutoArrangedCnt = 0
            $script:AutoArrangeSig = ""
            $script:AutoArrangeSettleLeft = 0
            $script:AutoArrangeTargets.Clear()
            if ($logResult) {
                $noProcMsg = U "Kh\u00f4ng c\u00f3 ti\u1ebfn tr\u00ecnh Game n\u00e0o \u0111ang ch\u1ea1y."
                if ($isUi) {
                    Write-AppLog "SYSTEM" $noProcMsg
                } else {
                    [RoKAsyncEngine]::PostToUi($null, [System.Action]{ Write-AppLog "SYSTEM" (U "Kh\u00f4ng c\u00f3 ti\u1ebfn tr\u00ecnh Game n\u00e0o \u0111ang ch\u1ea1y.") })
                }
            }
            return @{ SavedMB = 0; AfterMB = 0 }
        }

        Invoke-WindowAutoArrangeTick

        if (-not $forceTrim) {
            $now = [DateTime]::UtcNow
            $elapsedTrim = ($now - $script:LastAutoRamTrimUtc).TotalSeconds
            $safeInterval = [Math]::Max(60, [int]$script:SysOptConfig.TrimIntervalSec)
            $overCeiling = ($script:SysOptConfig.RamCeilingMB -ge 900 -and $passRes.MaxSingleRamMB -ge $script:SysOptConfig.RamCeilingMB -and $elapsedTrim -ge 60)
            $duePeriodic = ($script:SysOptConfig.Enabled -and $script:SysOptConfig.AutoTrimRam -and ($elapsedTrim -ge $safeInterval -or $overCeiling))
            if (-not $duePeriodic) {
                return @{ SavedMB = 0; AfterMB = 0 }
            }
            $passRes = [RoKAsyncEngine]::RunSystemOptimizationPassFast($wantEco, $false, $true)
        }

        $script:LastAutoRamTrimUtc = [DateTime]::UtcNow
        $saved = [int]$passRes.SavedMB
        $beforeMB = [int]$passRes.BeforeMB
        $afterMB = [int]$passRes.AfterMB

        if ($logResult) {
            $ramMsg = (U "\u0110\u00e3 d\u1ecdn RAM Game: thu h\u1ed3i ") + $saved + " MB (" + $beforeMB + " MB -> " + $afterMB + " MB)."
            if ($isUi) {
                Write-AppLog "RAM" $ramMsg
                Refresh-AllBoxesGrid
            } else {
                [RoKAsyncEngine]::EnqueueLog("[" + (Get-Date).ToString("HH:mm:ss") + "] [RAM] " + $ramMsg)
                [RoKAsyncEngine]::PostToUi($null, [System.Action]{ Refresh-AllBoxesGrid })
            }
        }
        return @{ SavedMB = $saved; BeforeMB = $beforeMB; AfterMB = $afterMB }
    } finally {
        [System.Threading.Monitor]::Exit($script:SysOptLock)
    }
}

function Optimize-GameRam {
    [void](Invoke-SystemOptimizationPass $true $true)
}

function Get-VisibleGameWindowMap {
    $wMap = @{}
    try {
        $rawArr = [RoKWin32]::FindAllVisibleGameWindows()
        if ($rawArr) {
            foreach ($line in $rawArr) {
                $parts = $line.Split('|')
                if ($parts.Count -ge 3) {
                    $acc = $parts[0]
                    $hVal = [Int64]$parts[1]
                    $pId  = [int]$parts[2]
                    if ($acc -and $hVal -ne 0) {
                        $wMap[$acc] = @{
                            Handle = [IntPtr]$hVal
                            PID    = $pId
                        }
                    }
                }
            }
        }
    } catch {}
    if ($wMap.Count -eq 0) {
        $runFallback = Get-RunningAccountProcesses
        foreach ($rk in $runFallback.Keys) {
            $h = $runFallback[$rk].Handle
            if ($h -ne [IntPtr]::Zero -and [RoKWin32]::IsWindow($h)) {
                $wMap[$rk] = @{ Handle = $h; PID = $runFallback[$rk].PID }
            }
        }
    }
    return $wMap
}

function Invoke-WindowAutoArrangeTick {
    Sync-NativeAutoArranger $false
}

function Get-DwmWindowChrome([IntPtr]$sampleHwnd) {
    $padL = 7; $padT = 0; $padR = 7; $padB = 7
    $visChromeW = 2; $visChromeH = 32
    if ($sampleHwnd -ne [IntPtr]::Zero) {
        $ext = [RoKWin32]::GetExtendedWindowMetrics($sampleHwnd)
        if ($ext) {
            $ep = $ext.Split('|')
            if ($ep.Count -ge 16) {
                $pl = [int]$ep[10]; $pt = [int]$ep[11]; $pr = [int]$ep[12]; $pb = [int]$ep[13]
                $vcw = [int]$ep[14]; $vch = [int]$ep[15]
                if ($pl -ge 0 -and $pl -le 24) { $padL = $pl }
                if ($pt -ge 0 -and $pt -le 16) { $padT = $pt }
                if ($pr -ge 0 -and $pr -le 24) { $padR = $pr }
                if ($pb -ge 0 -and $pb -le 24) { $padB = $pb }
                if ($vcw -ge 0 -and $vcw -le 24) { $visChromeW = $vcw }
                if ($vch -ge 18 -and $vch -le 64) { $visChromeH = $vch }
            }
        }
    }
    return @{
        PadL       = $padL
        PadT       = $padT
        PadR       = $padR
        PadB       = $padB
        VisChromeW = $visChromeW
        VisChromeH = $visChromeH
    }
}

function Arrange-AllWindows([string]$mode = "", [bool]$silent = $false) {
    $running = Get-VisibleGameWindowMap
    $keys = @()
    foreach ($k in ($running.Keys | Sort-Object { if ($_ -match '(\d+)$') { [int]$matches[1] } else { 9999 } })) {
        $h = $running[$k].Handle
        if ($h -ne [IntPtr]::Zero -and [RoKWin32]::IsWindow($h)) {
            $keys += $k
        }
    }
    if ($keys.Count -eq 0) {
        if (-not $silent) {
            Write-AppLog "WINDOW" (U "Kh\u00f4ng c\u00f3 c\u1eeda s\u1ed5 Game n\u00e0o \u0111ang m\u1edf \u0111\u1ec3 s\u1eafp x\u1ebfp.")
        }
        return
    }

    $rawMode = if ($mode) { $mode.ToUpper() } elseif ($script:SysOptConfig -and $script:SysOptConfig.LayoutMode) { $script:SysOptConfig.LayoutMode.ToUpper() } else { "HORIZONTAL" }
    $effMode = if ($rawMode -eq "CASCADE") { "CASCADE" } else { "HORIZONTAL" }

    $screen = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
    $count  = $keys.Count
    $chrome = Get-DwmWindowChrome $running[$keys[0]].Handle
    $cfgSz  = Get-ConfiguredWindowSize
    $keepOnly = [bool]$cfgSz.KeepGame

    $winMetrics = @()
    $maxVisW = 240; $maxVisH = 160
    foreach ($acc in $keys) {
        $hwnd = $running[$acc].Handle
        $pl = $chrome.PadL; $pt = $chrome.PadT; $pr = $chrome.PadR; $pb = $chrome.PadB
        $vcw = $chrome.VisChromeW; $vch = $chrome.VisChromeH
        $ow = 816; $oh = 489; $vw = 802; $vh = 482
        $ext = [RoKWin32]::GetExtendedWindowMetrics($hwnd)
        if ($ext) {
            $ep = $ext.Split('|')
            if ($ep.Count -ge 16 -and [int]$ep[6] -ge 160 -and [int]$ep[7] -ge 100) {
                $ow = [int]$ep[2]; $oh = [int]$ep[3]
                $vw = [int]$ep[6]; $vh = [int]$ep[7]
                $pl = [int]$ep[10]; $pt = [int]$ep[11]; $pr = [int]$ep[12]; $pb = [int]$ep[13]
                if ([int]$ep[14] -ge 0 -and [int]$ep[14] -le 24) { $vcw = [int]$ep[14] }
                if ([int]$ep[15] -ge 18 -and [int]$ep[15] -le 64) { $vch = [int]$ep[15] }
            }
        }
        if (-not $keepOnly -and [int]$cfgSz.W -ge 320 -and [int]$cfgSz.H -ge 180) {
            $vw = [int]$cfgSz.W + $vcw
            $vh = [int]$cfgSz.H + $vch
            $ow = $vw + $pl + $pr
            $oh = $vh + $pt + $pb
        }
        if ($vw -gt $maxVisW) { $maxVisW = $vw }
        if ($vh -gt $maxVisH) { $maxVisH = $vh }
        $winMetrics += @{ Acc = $acc; Hwnd = $hwnd; Ow = $ow; Oh = $oh; Vw = $vw; Vh = $vh; PadL = $pl; PadT = $pt }
    }

    $script:AutoArrangeTargets.Clear()
    $plan = @()
    $hasOverlap = $false
    $summaryTag = ""

    if ($effMode -eq "CASCADE") {
        # Mode 2: Xep Tang (Cascade) - steps diagonally/vertically exposing every [Acc_X] titlebar
        $hasOverlap = ($count -gt 1)
        $stepX = 26
        $stepY = 32
        $availDrop = [Math]::Max(0, [int]($screen.Height - $maxVisH))
        $perCol    = [Math]::Max(1, ([int][Math]::Floor($availDrop / [double]$stepY) + 1))
        $colStride = [Math]::Max(220, [int]($maxVisW + 12))

        for ($i = 0; $i -lt $count; $i++) {
            $wm = $winMetrics[$i]
            $colIdx   = [int][Math]::Floor($i / $perCol)
            $rowInCol = $i % $perCol
            $baseX    = [int]($screen.X + ($colIdx * $colStride) + ($rowInCol * $stepX))
            $maxAllowedX = [Math]::Max([int]$screen.X, [int]($screen.Right - $wm.Vw))
            $visX = if ($baseX -le $maxAllowedX) { $baseX } else { [int]($screen.X + (($baseX - $screen.X) % [Math]::Max(1, ($maxAllowedX - $screen.X + 1)))) }
            $visY = [Math]::Min([int]($screen.Bottom - $wm.Vh), [int]($screen.Y + ($rowInCol * $stepY)))

            $plan += @{
                Acc  = $wm.Acc
                Hwnd = $wm.Hwnd
                WinX = [int]($visX - $wm.PadL)
                WinY = [int]($visY - $wm.PadT)
                WinW = [int]$wm.Ow
                WinH = [int]$wm.Oh
            }
        }
        $summaryTag = if ($keepOnly) { "X\u1ebfp t\u1ea7ng" } else { "X\u1ebfp t\u1ea7ng $($cfgSz.Label)" }
    } else {
        # Mode 1: Xep Ngang (Horizontal Row-by-Row) - tiles left-to-right then wraps to next row
        # Allow +12px border tolerance so 4x480 (=1928px visible) or 3x640 (=1926px visible) fit cleanly on one 1920px row!
        $maxCols = [Math]::Max(1, [int][Math]::Floor(($screen.Width + 12) / [double]$maxVisW))
        $cols    = [Math]::Min($count, $maxCols)
        $rows    = [int][Math]::Ceiling($count / [double]$cols)

        $hGap = if ($cols -gt 1 -and (($cols * $maxVisW) + (($cols - 1) * 2)) -le $screen.Width) { 2 } else { 0 }
        $vGap = if ($rows -gt 1 -and (($rows * $maxVisH) + (($rows - 1) * 2)) -le $screen.Height) { 2 } else { 0 }

        $overlapX = (($cols * $maxVisW) -gt $screen.Width)
        $overlapY = (($rows * $maxVisH) -gt $screen.Height)
        $hasOverlap = ($overlapX -or $overlapY)

        for ($i = 0; $i -lt $count; $i++) {
            $wm = $winMetrics[$i]
            $r = [int][Math]::Floor($i / $cols)
            $c = $i % $cols

            $visX = if ($cols -le 1) {
                [int]$screen.X
            } elseif (-not $overlapX) {
                [int]($screen.X + ($c * ($maxVisW + $hGap)))
            } else {
                [int][Math]::Round($screen.X + ($c * (($screen.Width - $wm.Vw) / [double]($cols - 1))))
            }

            $visY = if ($rows -le 1) {
                [int]$screen.Y
            } elseif (-not $overlapY) {
                [int]($screen.Y + ($r * ($maxVisH + $vGap)))
            } else {
                [int][Math]::Round($screen.Y + ($r * (($screen.Height - $wm.Vh) / [double]($rows - 1))))
            }

            $plan += @{
                Acc  = $wm.Acc
                Hwnd = $wm.Hwnd
                WinX = [int]($visX - $wm.PadL)
                WinY = [int]($visY - $wm.PadT)
                WinW = [int]$wm.Ow
                WinH = [int]$wm.Oh
            }
        }
        $summaryTag = if ($keepOnly) { "X\u1ebfp ngang ${cols}x${rows}" } else { "X\u1ebfp ngang ${cols}x${rows} | $($cfgSz.Label)" }
    }

    $movedOk = 0
    $failedCnt = 0
    $lastErr = ""

    if ($hasOverlap -and $plan.Count -gt 1) {
        for ($i = ($plan.Count - 1); $i -ge 0; $i--) {
            $p = $plan[$i]
            $res = [RoKWin32]::PositionGameWindowZ($p.Hwnd, [IntPtr]1, $p.WinX, $p.WinY, $p.WinW, $p.WinH, $keepOnly, $true)
            $script:AutoArrangeTargets[$p.Acc] = @{ X = $p.WinX; Y = $p.WinY; W = $p.WinW; H = $p.WinH; KeepSize = $keepOnly }
            if ($res.StartsWith("OK|") -or $res.StartsWith("MOVED_ONLY|")) { $movedOk++ }
            else { $failedCnt++; $lastErr = $res }
        }
    } else {
        foreach ($p in $plan) {
            $res = [RoKWin32]::PositionGameWindow($p.Hwnd, $p.WinX, $p.WinY, $p.WinW, $p.WinH, $keepOnly)
            $script:AutoArrangeTargets[$p.Acc] = @{ X = $p.WinX; Y = $p.WinY; W = $p.WinW; H = $p.WinH; KeepSize = $keepOnly }
            if ($res.StartsWith("OK|") -or $res.StartsWith("MOVED_ONLY|")) { $movedOk++ }
            else { $failedCnt++; $lastErr = $res }
        }
    }

    if (-not $silent) {
        if ($failedCnt -gt 0 -and $movedOk -eq 0) {
            Write-AppLog "WINDOW" ((U "L\u1ed7i s\u1eafp x\u1ebfp c\u1eeda s\u1ed5 (") + $lastErr + (U ") - Th\u1eed ch\u1ea1y Tool b\u1eb1ng quy\u1ec1n Administrator."))
        } else {
            Write-AppLog "WINDOW" ((U "\u0110\u00e3 s\u1eafp x\u1ebfp ") + $movedOk + (U " c\u1eeda s\u1ed5 Game (") + (U $summaryTag) + ").")
        }
    }
    Sync-NativeAutoArranger $true
}

function Clear-StoppedSandboxieCache {
    $sbieStart = Find-SandboxieStart
    if (-not $sbieStart) {
        Write-AppLog "SYSTEM" (U "Kh\u00f4ng t\u00ecm th\u1ea5y Sandboxie Start.exe.")
        return 0
    }
    $running = Get-RunningAccountProcesses $true
    $cleaned = 0
    $skippedLogged = 0
    Get-ChildItem -Path $AccountsRoot -Directory -ErrorAction SilentlyContinue | ForEach-Object {
        $acc = $_.Name
        if ((-not $running.ContainsKey($acc)) -and (Test-SandboxieBoxDefined ($acc -replace '[^a-zA-Z0-9_]', '_'))) {
            # Protect logged-in Boxes: never delete Sandboxie RegHive (MachineGuid) if Box has a saved login token!
            if ((Get-Command Test-BoxHasSavedLimpcToken -ErrorAction SilentlyContinue) -and (Test-BoxHasSavedLimpcToken $acc)) {
                $skippedLogged++
                return
            }
            $boxName = $acc -replace '[^a-zA-Z0-9_]', '_'
            Start-Process -FilePath $sbieStart -ArgumentList "/box:$boxName delete_sandbox_silent" -WindowStyle Hidden -Wait -ErrorAction SilentlyContinue
            $cleaned++
        }
    }
    Write-AppLog "SYSTEM" ((U "\u0110\u00e3 d\u1ecdn s\u1ea1ch Cache t\u1ea1m Sandboxie cho ") + $cleaned + (U " Box ch\u01b0a \u0111\u0103ng nh\u1eadp (Gi\u1eef nguy\u00ean phi\u00ean & RegHive cho ") + $skippedLogged + (U " Box \u0111\u00e3 l\u01b0u \u0111\u0103ng nh\u1eadp)."))
    return $cleaned
}
