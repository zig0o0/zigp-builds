# ==============================================================================
# ENGINE 04: SANDBOXIE ISOLATION, NTFS JUNCTIONS & MULTI-UID SDK MANAGER
# ==============================================================================
$script:CachedSbieStart = $null
$script:CachedSbieChecked = $false
$script:CachedSbieIni = $null
$script:CachedIniChecked = $false
$script:SandboxieIniPath = "C:\Windows\Sandboxie.ini"
$script:AccountMetaCache = $null
$script:AccountMetaJsonLast = ""
$script:RunningProcsCache = @{}
$script:RunningProcsTime = [DateTime]::MinValue
$script:ProcHwndCache = @{}
$script:SdkBackupStampCache = @{}
$script:BoxLoginRuntime = @{}
$script:LastCredentialSubmitUtc = [DateTime]::MinValue

function Write-SandboxLogSafe([string]$boxName, [string]$msg) {
    if (Get-Command Write-AppLog -ErrorAction SilentlyContinue) {
        Write-AppLog $boxName $msg
    }
}

function Get-SandboxieServiceDir {
    try {
        $img = (Get-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Services\SbieSvc" -Name "ImagePath" -ErrorAction SilentlyContinue).ImagePath
        if ($img) {
            $clean = ($img -replace '^"', '' -replace '".*$', '').Trim()
            if (Test-Path $clean) { return (Split-Path -Parent $clean) }
        }
    } catch {}
    return ""
}

function Find-SandboxieStart {
    if ($script:CachedSbieChecked) { return $script:CachedSbieStart }
    $candidates = @(
        "C:\Program Files\Sandboxie-Plus\Start.exe",
        "C:\Program Files\Sandboxie\Start.exe",
        "C:\Program Files (x86)\Sandboxie-Plus\Start.exe",
        "C:\Program Files (x86)\Sandboxie\Start.exe"
    )
    $svcDir = Get-SandboxieServiceDir
    if ($svcDir) { $candidates = @((Join-Path $svcDir "Start.exe")) + $candidates }
    foreach ($p in $candidates) {
        if (Test-Path $p) {
            $script:CachedSbieStart = $p
            $script:CachedSbieChecked = $true
            return $p
        }
    }
    $script:CachedSbieChecked = $true
    return $null
}

function Find-SbieIni {
    if ($script:CachedIniChecked) { return $script:CachedSbieIni }
    $candidates = @(
        "C:\Program Files\Sandboxie-Plus\SbieIni.exe",
        "C:\Program Files\Sandboxie\SbieIni.exe",
        "C:\Program Files (x86)\Sandboxie-Plus\SbieIni.exe",
        "C:\Program Files (x86)\Sandboxie\SbieIni.exe"
    )
    $st = Find-SandboxieStart
    if ($st) { $candidates = @((Join-Path (Split-Path -Parent $st) "SbieIni.exe")) + $candidates }
    $svcDir = Get-SandboxieServiceDir
    if ($svcDir) { $candidates = @((Join-Path $svcDir "SbieIni.exe")) + $candidates }
    foreach ($p in $candidates) {
        if (Test-Path $p) {
            $script:CachedSbieIni = $p
            $script:CachedIniChecked = $true
            return $p
        }
    }
    $script:CachedIniChecked = $true
    return $null
}

$script:SandManNotifSuppressedUtc = [DateTime]::MinValue
$script:SbieGlobalHideApplied = $false
$script:VerifiedSandboxieBoxSig = @{}
if (-not (Test-Path variable:script:LastProxiFyreSyncStamp)) { $script:LastProxiFyreSyncStamp = "" }

# Sandboxie Start.exe shows a blocking "Invalid box name parameter" popup when /box:X targets a box
# that is not defined + Enabled=y in Sandboxie.ini AND loaded in SbieDrv.sys. Always verify both!
function Test-SandboxieBoxDefined([string]$boxName, [bool]$requireDriverLoaded = $true) {
    if (-not $boxName) { return $false }
    $iniPath = if ($script:SandboxieIniPath) { $script:SandboxieIniPath } else { "C:\Windows\Sandboxie.ini" }
    if (-not [System.IO.File]::Exists($iniPath)) { return $false }
    try {
        $secBody = [RoKAsyncEngine]::ReadIniSection($iniPath, $boxName)
        if (-not $secBody) { return $false }
        if (-not ($secBody -match '(?mi)^\s*Enabled\s*=\s*y\s*$')) {
            return $false
        }
        if ($requireDriverLoaded -and ($env:ZIGP_TEST_MODE -ne "1")) {
            $sbieStart = Find-SandboxieStart
            if (-not [RoKAsyncEngine]::IsSandboxieBoxDriverReady($sbieStart, $boxName, $true)) {
                return $false
            }
        }
        return $true
    }
    catch { return $false }
}

function Suppress-SandboxiePlusNotifications([bool]$forceCheck = $false) {
    $nowUtc = [DateTime]::UtcNow
    if ((-not $forceCheck) -and (($nowUtc - $script:SandManNotifSuppressedUtc).TotalSeconds -lt 12.0)) {
        return
    }
    $script:SandManNotifSuppressedUtc = $nowUtc

    # 1. Silently close any open "Messages from Sandboxie" / "Sandboxie-Plus Notifications" popup window
    try {
        [void][RoKWin32]::EnumWindows({
            param([IntPtr]$hWnd, [IntPtr]$lParam)
            if ([RoKWin32]::IsWindowVisible($hWnd)) {
                $sb = New-Object System.Text.StringBuilder 256
                [void][RoKWin32]::GetWindowText($hWnd, $sb, 256)
                $t = $sb.ToString()
                if ($t -match 'Sandboxie-Plus Notifications|Sandboxie Messages|Messages from Sandboxie') {
                    [void][RoKWin32]::PostMessage($hWnd, 0x0010, [IntPtr]::Zero, [IntPtr]::Zero)
                }
            }
            return $true
        }, [IntPtr]::Zero)
    }
    catch {}

    # 2. Ensure Sandboxie-Plus.ini has DisableMessages=true so SandMan.exe never pops up SBIE2205
    try {
        $spIni = Join-Path $env:LOCALAPPDATA "Xanasoft\Sandboxie-Plus\Sandboxie-Plus.ini"
        if (Test-Path $spIni) {
            $rawSp = [System.IO.File]::ReadAllText($spIni, [System.Text.Encoding]::UTF8)
            if ($rawSp -match '(?m)^DisableMessages=false\s*$') {
                $sandManProcs = @(Get-Process -Name "SandMan" -ErrorAction SilentlyContinue)
                $sandManExe = "C:\Program Files\Sandboxie-Plus\SandMan.exe"
                foreach ($smp in $sandManProcs) {
                    try { if ($smp.MainModule.FileName) { $sandManExe = $smp.MainModule.FileName } } catch {}
                    Stop-Process -Id $smp.Id -Force -ErrorAction SilentlyContinue
                }
                Start-Sleep -Milliseconds 150
                $newSp = [regex]::Replace($rawSp, '(?m)^DisableMessages=false\s*$', 'DisableMessages=true')
                [System.IO.File]::WriteAllText($spIni, $newSp, (New-Object System.Text.UTF8Encoding($false)))
                if ($sandManProcs.Count -gt 0 -and (Test-Path $sandManExe)) {
                    Start-Process -FilePath $sandManExe -ArgumentList "-autorun" -WindowStyle Hidden -ErrorAction SilentlyContinue
                }
            }
        }
    }
    catch {}
}

function Repair-BaseGameUnityResourceFilenames([string]$targetGameDir = "") {
    $dirs = @()
    if ($targetGameDir) {
        if (Test-Path -LiteralPath $targetGameDir) { $dirs += $targetGameDir }
    } else {
        $dirs = @($Global:IntlGameDir, $Global:VnGameDir, $BaseGameDir) | Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Select-Object -Unique
    }
    if (-not $dirs -or $dirs.Count -eq 0) { return }
    $pairs = @(
        @{ Src = "MASS_Data\Resources\unity_default_resources"; Dst = "MASS_Data\Resources\unity default resources" },
        @{ Src = "MASS_Data\Plugins\x86_64\VuplexWebViewChromium\Vuplex_WebView.vuplex"; Dst = "MASS_Data\Plugins\x86_64\VuplexWebViewChromium\Vuplex WebView.vuplex" }
    )
    foreach ($gDir in $dirs) {
        foreach ($pr in $pairs) {
            $srcP = Join-Path $gDir $pr.Src
            $dstP = Join-Path $gDir $pr.Dst
            if ((-not (Test-Path -LiteralPath $dstP)) -and (Test-Path -LiteralPath $srcP)) {
                try { Copy-Item -LiteralPath $srcP -Destination $dstP -Force -ErrorAction SilentlyContinue } catch {}
            }
        }
    }
}

function Reload-SandboxieConfiguration {
    if ($env:ZIGP_TEST_MODE -eq "1") { return }
    $sbieStartRel = Find-SandboxieStart
    if ($sbieStartRel) {
        [void][RoKWin32]::RunProcessHidden($sbieStartRel, "/reload", 4000)
    }
}

function Get-DeterministicBoxHardwareProfile([string]$accName, [string]$idfa = "") {
    $seed = if ($idfa) { "$accName|$idfa" } else { "$accName" }
    $sha = [System.Security.Cryptography.SHA256]::Create()
    $bytes = $sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($seed))
    $sha.Dispose()
    # Locally administered unicast MAC (02-XX-XX-XX-XX-XX)
    $mac = ("02-{0:X2}-{1:X2}-{2:X2}-{3:X2}-{4:X2}" -f $bytes[0], $bytes[1], $bytes[2], $bytes[3], $bytes[4])
    $disk = ("{0:X2}{1:X2}{2:X2}{3:X2}" -f $bytes[5], $bytes[6], $bytes[7], $bytes[8])
    $pcHex = ("{0:X2}{1:X2}{2:X2}{3:X2}" -f $bytes[9], $bytes[10], $bytes[11], $bytes[12]).Substring(0, 7)
    return @{
        Mac          = $mac
        DiskSerial   = $disk
        ComputerName = "DESKTOP-$pcHex"
    }
}

function Ensure-SandboxieBox($accName, $accDir, [bool]$deferReload = $false, [hashtable]$preloadedSections = $null) {
    if (-not $deferReload) {
        Repair-BaseGameUnityResourceFilenames
    }
    $boxName = $accName -replace '[^a-zA-Z0-9_]', '_'
    $saveDir = "$accDir\save\"
    $profDir = "$accDir\Profile\"
    $hostLimpc = "$env:USERPROFILE\.limpc\"

    $bindIp = ""
    $boxIdfa = ""
    try {
        $meta = Get-AccountMeta
        if ($meta.ContainsKey($accName)) {
            $boxIdfa = [string]$meta[$accName].Idfa
            if ($meta[$accName].Proxy) {
                $pSpec = Parse-BoxProxySpec $meta[$accName].Proxy
                if ($pSpec.Mode -eq "BIND") { $bindIp = $pSpec.BindIp }
            }
        }
    }
    catch {}
    $hwProf = Get-DeterministicBoxHardwareProfile $accName $boxIdfa
    $hwMac = $hwProf.Mac
    $hwDisk = $hwProf.DiskSerial

    $iniPath = if ($script:SandboxieIniPath) { $script:SandboxieIniPath } else { "C:\Windows\Sandboxie.ini" }
    if ($env:ZIGP_TEST_MODE -eq "1") {
        if ($iniPath -ieq "C:\Windows\Sandboxie.ini") { return }
        try {
            $iniDir = Split-Path -Parent $iniPath
            if ($iniDir -and (-not (Test-Path $iniDir))) {
                New-Item -ItemType Directory -Path $iniDir -Force | Out-Null
            }
            $curIni = if (Test-Path $iniPath) { [System.IO.File]::ReadAllText($iniPath) } else { "" }
            $secLines = @(
                "[$boxName]",
                "ConfigLevel=10",
                "Enabled=y",
                "BorderColor=#00FFFF,ttl",
                "BoxNameTitle=y",
                "NotifyService=n",
                "CopyLimitKb=524288",
                "CopyLimitSilent=y",
                "OpenFilePath=$saveDir",
                "OpenFilePath=$profDir",
                "ClosedFilePath=$hostLimpc",
                "ClosedFilePath=*\nslookup.exe",
                "HideNetworkAdapterMAC=y",
                "NetworkAdapterMAC=0,$hwMac",
                "HideDiskSerialNumber=y",
                "DiskSerialNumber=$hwDisk",
                "HideFirmwareInfo=y",
                "RandomRegUID=y",
                "HideHostProcess=y",
                "HideOtherBoxes=y"
            )
            if ($bindIp) { $secLines += "BindAdapterIP=$bindIp" }
            $newSec = ($secLines -join "`r`n") + "`r`n"
            $pat = "(?msi)^\[" + [regex]::Escape($boxName) + "\](?:\r?\n.*?(?=^\[|\z)|$)"
            $updatedIni = if ($curIni -match $pat) {
                [regex]::Replace($curIni, $pat, $newSec)
            } else {
                ($curIni.TrimEnd() + $(if ($curIni.Trim()) { "`r`n`r`n" } else { "" }) + $newSec)
            }
            [System.IO.File]::WriteAllText($iniPath, $updatedIni, (New-Object System.Text.UTF8Encoding($false)))
        } catch {}
        return
    }

    Suppress-SandboxiePlusNotifications $false
    $sbieIni = Find-SbieIni
    if (-not $sbieIni) { return }

    # Never wipe the entire sandbox (RegHive / AppData / CEF & Unity session cache) on normal launches!
    # Only prune a stale virtualized copy of ls.dat inside the sandbox if one ever got shadowed.
    $sbRoot = "C:\Sandbox\$env:USERNAME\$boxName"
    if ([System.IO.Directory]::Exists($sbRoot)) {
        [RoKAsyncEngine]::PruneStaleSandboxedLsDat($sbRoot, $accName, $ToolRoot, $env:USERPROFILE)
    }

    $cfgSig = "$saveDir|$profDir|$hostLimpc|$hwMac|$hwDisk|$bindIp"
    $sbieStartChk = Find-SandboxieStart
    if ($script:VerifiedSandboxieBoxSig.ContainsKey($boxName) -and $script:VerifiedSandboxieBoxSig[$boxName] -eq $cfgSig) {
        if (-not $deferReload) {
            if (-not [RoKAsyncEngine]::IsSandboxieBoxDriverReady($sbieStartChk, $boxName, $true)) {
                Reload-SandboxieConfiguration
            }
        }
        return
    }

    $existingSecBody = ""
    if ($null -ne $preloadedSections -and $preloadedSections.ContainsKey($boxName)) {
        $existingSecBody = [string]$preloadedSections[$boxName]
    } else {
        $existingSecBody = [RoKAsyncEngine]::ReadIniSection($iniPath, $boxName)
    }

    $ic = [System.StringComparison]::OrdinalIgnoreCase
    if ($existingSecBody) {
        $hasEnabled = ($existingSecBody -match '(?mi)^\s*Enabled\s*=\s*y\s*$')
        $hasPaths = $hasEnabled -and
            ($existingSecBody.IndexOf("OpenFilePath=$saveDir", $ic) -ge 0) -and
            ($existingSecBody.IndexOf("OpenFilePath=$profDir", $ic) -ge 0) -and
            ($existingSecBody.IndexOf("ClosedFilePath=$hostLimpc", $ic) -ge 0) -and
            ($existingSecBody.IndexOf("nslookup.exe", $ic) -ge 0) -and
            ($existingSecBody.IndexOf("BoxNameTitle=y", $ic) -ge 0) -and
            ($existingSecBody.IndexOf("NotifyService=n", $ic) -ge 0) -and
            ($existingSecBody.IndexOf("HideNetworkAdapterMAC=y", $ic) -ge 0) -and
            ($existingSecBody.IndexOf("NetworkAdapterMAC=0,$hwMac", $ic) -ge 0) -and
            ($existingSecBody.IndexOf("HideDiskSerialNumber=y", $ic) -ge 0) -and
            ($existingSecBody.IndexOf("DiskSerialNumber=$hwDisk", $ic) -ge 0) -and
            ($existingSecBody.IndexOf("HideFirmwareInfo=y", $ic) -ge 0) -and
            ($existingSecBody.IndexOf("RandomRegUID=y", $ic) -ge 0) -and
            ($existingSecBody.IndexOf("HideHostProcess=y", $ic) -ge 0) -and
            ($existingSecBody.IndexOf("HideOtherBoxes=y", $ic) -ge 0) -and
            ($existingSecBody -match '(?mi)^\s*ConfigLevel\s*=\s*10\s*$') -and
            ($existingSecBody -match '(?mi)^\s*CopyLimitKb\s*=\s*524288\s*$') -and
            ($existingSecBody -match '(?mi)^\s*CopyLimitSilent\s*=\s*y\s*$') -and
            ($existingSecBody -match '(?mi)^\s*BorderColor\s*=\s*#00FFFF,ttl\s*$') -and
            ($existingSecBody.IndexOf("Template=", $ic) -lt 0) -and
            ($existingSecBody.IndexOf("BlockNetworkFiles=", $ic) -lt 0) -and
            ($existingSecBody.IndexOf("RecoverFolder=", $ic) -lt 0)
        $curBind = if ($existingSecBody -match '(?mi)^\s*BindAdapterIP\s*=\s*(\S+)') { $matches[1].Trim() } else { "" }
        if ($hasPaths -and ($curBind -eq $bindIp)) {
            $script:VerifiedSandboxieBoxSig[$boxName] = $cfgSig
            if (-not $deferReload) {
                if (-not [RoKAsyncEngine]::IsSandboxieBoxDriverReady($sbieStartChk, $boxName, $true)) {
                    Reload-SandboxieConfiguration
                }
            }
            return
        }
    }

    $cmds = New-Object System.Collections.Generic.List[string]
    if (-not $script:SbieGlobalHideApplied) {
        [void]$cmds.Add("set GlobalSettings HideMessage `"*`"")
        $script:SbieGlobalHideApplied = $true
    }
    $isNewSec = [string]::IsNullOrEmpty($existingSecBody)
    # Write ConfigLevel=10 and Enabled=y FIRST so SandMan.exe never treats a new section as uninitialized
    if ($isNewSec -or ($existingSecBody.IndexOf("ConfigLevel=10", $ic) -lt 0)) {
        [void]$cmds.Add("set $boxName ConfigLevel 10")
    }
    if ($isNewSec -or (-not ($existingSecBody -match '(?mi)^\s*Enabled\s*=\s*y\s*$'))) {
        [void]$cmds.Add("set $boxName Enabled y")
    }
    if ($existingSecBody -and $existingSecBody.IndexOf("Template=", $ic) -ge 0) {
        [void]$cmds.Add("set $boxName Template `"`"")
    }
    if ($existingSecBody -and $existingSecBody.IndexOf("RecoverFolder=", $ic) -ge 0) {
        [void]$cmds.Add("set $boxName RecoverFolder `"`"")
    }
    if ($existingSecBody -and $existingSecBody.IndexOf("BlockNetworkFiles=", $ic) -ge 0) {
        [void]$cmds.Add("set $boxName BlockNetworkFiles `"`"")
    }
    if ($isNewSec -or ($existingSecBody.IndexOf("BorderColor=#00FFFF,ttl", $ic) -lt 0)) {
        [void]$cmds.Add("set $boxName BorderColor `"#00FFFF,ttl`"")
    }
    if ($isNewSec -or ($existingSecBody.IndexOf("BoxNameTitle=y", $ic) -lt 0)) {
        [void]$cmds.Add("set $boxName BoxNameTitle y")
    }
    if ($isNewSec -or ($existingSecBody.IndexOf("NotifyService=n", $ic) -lt 0)) {
        [void]$cmds.Add("set $boxName NotifyService n")
    }
    if ($isNewSec -or ($existingSecBody.IndexOf("CopyLimitKb=524288", $ic) -lt 0)) {
        [void]$cmds.Add("set $boxName CopyLimitKb 524288")
    }
    if ($isNewSec -or ($existingSecBody.IndexOf("CopyLimitSilent=y", $ic) -lt 0)) {
        [void]$cmds.Add("set $boxName CopyLimitSilent y")
    }
    if ($isNewSec -or ($existingSecBody.IndexOf("OpenFilePath=$saveDir", $ic) -lt 0) -or ($existingSecBody.IndexOf("OpenFilePath=$profDir", $ic) -lt 0)) {
        [void]$cmds.Add("set $boxName OpenFilePath `"$saveDir`"")
        [void]$cmds.Add("append $boxName OpenFilePath `"$profDir`"")
    }
    if ($isNewSec -or ($existingSecBody.IndexOf("ClosedFilePath=$hostLimpc", $ic) -lt 0) -or ($existingSecBody.IndexOf("nslookup.exe", $ic) -lt 0)) {
        [void]$cmds.Add("set $boxName ClosedFilePath `"$hostLimpc`"")
        [void]$cmds.Add("append $boxName ClosedFilePath `"*\nslookup.exe`"")
    }
    if ($isNewSec -or ($existingSecBody.IndexOf("HideNetworkAdapterMAC=y", $ic) -lt 0)) {
        [void]$cmds.Add("set $boxName HideNetworkAdapterMAC y")
    }
    if ($isNewSec -or ($existingSecBody.IndexOf("NetworkAdapterMAC=0,$hwMac", $ic) -lt 0)) {
        [void]$cmds.Add("set $boxName NetworkAdapterMAC `"0,$hwMac`"")
    }
    if ($isNewSec -or ($existingSecBody.IndexOf("HideDiskSerialNumber=y", $ic) -lt 0)) {
        [void]$cmds.Add("set $boxName HideDiskSerialNumber y")
    }
    if ($isNewSec -or ($existingSecBody.IndexOf("DiskSerialNumber=$hwDisk", $ic) -lt 0)) {
        [void]$cmds.Add("set $boxName DiskSerialNumber `"$hwDisk`"")
    }
    if ($isNewSec -or ($existingSecBody.IndexOf("HideFirmwareInfo=y", $ic) -lt 0)) {
        [void]$cmds.Add("set $boxName HideFirmwareInfo y")
    }
    if ($isNewSec -or ($existingSecBody.IndexOf("RandomRegUID=y", $ic) -lt 0)) {
        [void]$cmds.Add("set $boxName RandomRegUID y")
    }
    if ($isNewSec -or ($existingSecBody.IndexOf("HideHostProcess=y", $ic) -lt 0)) {
        [void]$cmds.Add("set $boxName HideHostProcess y")
    }
    if ($isNewSec -or ($existingSecBody.IndexOf("HideOtherBoxes=y", $ic) -lt 0)) {
        [void]$cmds.Add("set $boxName HideOtherBoxes y")
    }
    $curBind2 = if ($existingSecBody -match '(?mi)^\s*BindAdapterIP\s*=\s*(\S+)') { $matches[1].Trim() } else { "" }
    if ($curBind2 -ne $bindIp) {
        [void]$cmds.Add("set $boxName BindAdapterIP `"$bindIp`"")
    }
    if ($cmds.Count -gt 0) {
        [void][RoKAsyncEngine]::RunProcessBatchHidden($sbieIni, $cmds.ToArray(), 4000)
    }
    $script:VerifiedSandboxieBoxSig[$boxName] = $cfgSig
    if (-not $deferReload) {
        Reload-SandboxieConfiguration
    }
}

function Complete-BatchAccountBoxSync([string[]]$createdBoxes) {
    try { Repair-BaseGameUnityResourceFilenames } catch {}
    $metaNow = Get-AccountMeta
    Save-AccountMeta $metaNow

    $iniPath = if ($script:SandboxieIniPath) { $script:SandboxieIniPath } else { "C:\Windows\Sandboxie.ini" }
    $iniSections = $null
    if ($env:ZIGP_TEST_MODE -ne "1" -and [System.IO.File]::Exists($iniPath)) {
        $rawMap = [RoKAsyncEngine]::ReadIniAllSections($iniPath)
        $iniSections = @{}
        foreach ($kv in $rawMap.GetEnumerator()) {
            $iniSections[$kv.Key] = $kv.Value
        }
    }

    $anyProxy = $false
    foreach ($bn in @($createdBoxes)) {
        if (-not $bn) { continue }
        $bDir = Join-Path $AccountsRoot $bn
        $boxClean = $bn -replace '[^a-zA-Z0-9_]', '_'
        $needEnsure = $true
        if ($null -ne $iniSections -and $iniSections.ContainsKey($boxClean)) {
            $secBody = [string]$iniSections[$boxClean]
            $icBatch = [System.StringComparison]::OrdinalIgnoreCase
            if (($secBody -match '(?mi)^\s*Enabled\s*=\s*y\s*$') -and
                ($secBody.IndexOf("$bDir\save\", $icBatch) -ge 0) -and
                ($secBody.IndexOf("$bDir\Profile\", $icBatch) -ge 0) -and
                ($secBody.IndexOf(".limpc", $icBatch) -ge 0) -and
                ($secBody -match '(?mi)^\s*NetworkAdapterMAC\s*=') -and
                ($secBody -match '(?mi)^\s*DiskSerialNumber\s*=') -and
                ($secBody -match '(?mi)^\s*ConfigLevel\s*=\s*10\s*$') -and
                ($secBody -match '(?mi)^\s*CopyLimitKb\s*=\s*524288\s*$') -and
                ($secBody -match '(?mi)^\s*CopyLimitSilent\s*=\s*y\s*$')) {
                $needEnsure = $false
            }
        }
        if ($needEnsure -or $env:ZIGP_TEST_MODE -eq "1") {
            Ensure-SandboxieBox $bn $bDir $true $iniSections
        }
        if ($metaNow.ContainsKey($bn) -and $metaNow[$bn].Proxy) {
            $anyProxy = $true
        }
    }

    Reload-SandboxieConfiguration
    # Verify kernel driver loaded the batch (retry reload once if SandMan/SbieSvc was busy)
    $sbieStartChk = if ($env:ZIGP_TEST_MODE -ne "1") { Find-SandboxieStart } else { $null }
    if ($sbieStartChk -and $createdBoxes -and $createdBoxes.Count -gt 0) {
        $sampleBox = ($createdBoxes[-1] -replace '[^a-zA-Z0-9_]', '_')
        for ($w = 0; $w -lt 4; $w++) {
            if ([RoKAsyncEngine]::IsSandboxieBoxDriverReady($sbieStartChk, $sampleBox, $true)) { break }
            if ($w -eq 1) { Reload-SandboxieConfiguration }
            [System.Threading.Thread]::Sleep(100)
        }
        foreach ($bn2 in @($createdBoxes)) {
            if (-not $bn2) { continue }
            $bc2 = $bn2 -replace '[^a-zA-Z0-9_]', '_'
            if (-not [RoKAsyncEngine]::IsSandboxieBoxDriverReady($sbieStartChk, $bc2, $true)) {
                Ensure-SandboxieBox $bn2 (Join-Path $AccountsRoot $bn2) $true $iniSections
            }
        }
        if (-not [RoKAsyncEngine]::IsSandboxieBoxDriverReady($sbieStartChk, $sampleBox, $true)) {
            Reload-SandboxieConfiguration
        }
    }

    if ($anyProxy) {
        try {
            [void](Export-BoxesProxifierProfile (Join-Path $ConfigRoot "RoK_PerBox_Proxies.ppx"))
            [void](Export-BoxesProxiFyreConfig (Join-Path $ConfigRoot "app-config.json"))
        } catch {}
    }
}

$script:LastMetaPruneUtc = [DateTime]::MinValue

function Get-AccountMeta {
    $diskTicks = if ($MetaFile -and [System.IO.File]::Exists($MetaFile)) { try { [System.IO.File]::GetLastWriteTimeUtc($MetaFile).Ticks } catch { 0L } } else { 0L }
    if ($null -ne $script:AccountMetaCache -and ($script:AccountMetaDiskTicks -eq $diskTicks -or $diskTicks -eq 0)) {
        $nowMeta = [DateTime]::UtcNow
        if (($nowMeta - $script:LastMetaPruneUtc).TotalSeconds -ge 5.0) {
            $script:LastMetaPruneUtc = $nowMeta
            $prunedCached = $false
            if ($AccountsRoot -and [System.IO.Directory]::Exists($AccountsRoot)) {
                foreach ($ck in @($script:AccountMetaCache.Keys)) {
                    if (-not [System.IO.Directory]::Exists((Join-Path $AccountsRoot $ck))) {
                        [void]$script:AccountMetaCache.Remove($ck)
                        $prunedCached = $true
                    }
                }
            }
            if ($prunedCached) { Save-AccountMeta $script:AccountMetaCache }
        }
        return $script:AccountMetaCache
    }
    $meta = @{}
    $prunedDisk = $false
    if (Test-Path $MetaFile) {
        try {
            $raw = Get-Content $MetaFile -Raw -Encoding UTF8
            if ($raw -and $raw.Trim().Length -gt 2) {
                $json = $raw | ConvertFrom-Json
                foreach ($prop in $json.PSObject.Properties) {
                    $val = $prop.Value
                    $accName = $prop.Name
                    if ($AccountsRoot -and (Test-Path $AccountsRoot) -and (-not (Test-Path (Join-Path $AccountsRoot $accName)))) {
                        $prunedDisk = $true
                        continue
                    }
                    if ($val -is [string]) {
                        $meta[$accName] = @{
                            Label             = $val
                            Username          = ""
                            Password          = ""
                            BoundUsername     = ""
                            Phone             = ""
                            PhoneVerified     = $false
                            LastOtp           = ""
                            Proxy             = ""
                            Idfa              = (New-AccountDeviceId)
                            Gid               = (New-AccountGid)
                            InstallId         = (New-AccountInstallId)
                            SelectedRoleId    = ""
                            SelectedServerId  = ""
                            OnboardingMode    = "GUEST"
                            StarterCivId      = 0
                            TargetKingdom     = ""
                            TargetZone        = 0
                            GameVersion       = ""
                            LoginStatus       = ""
                            LoginStatusReason = ""
                            LastLoginUtc      = ""
                            NoRun             = $false
                            TasksPaused       = $false
                            SecondPasswordSet = $false
                        }
                    }
                    else {
                        $gvRaw = if ($val.GameVersion -and ([string]$val.GameVersion).Trim() -ne "") { Normalize-RoKGameVersion ([string]$val.GameVersion) } else { "" }
                        $meta[$accName] = @{
                            Label             = if ($val.Label) { [string]$val.Label } else { (U "TK Kh\u00e1ch") }
                            Username          = if ($val.Username) { [string]$val.Username } else { "" }
                            Password          = if ($val.Password) { [string]$val.Password } else { "" }
                            BoundUsername     = if ($val.BoundUsername) { [string]$val.BoundUsername } else { "" }
                            Phone             = if ($val.Phone) { [string]$val.Phone } else { "" }
                            PhoneVerified     = if ($null -ne $val.PhoneVerified) { [bool]$val.PhoneVerified } else { $false }
                            LastOtp           = if ($val.LastOtp) { [string]$val.LastOtp } else { "" }
                            Proxy             = if ($val.Proxy) { [string]$val.Proxy } else { "" }
                            Idfa              = if ($val.Idfa) { [string]$val.Idfa } else { (New-AccountDeviceId) }
                            Gid               = if ($val.Gid) { [string]$val.Gid } else { (New-AccountGid) }
                            InstallId         = if ($val.InstallId) { [string]$val.InstallId } else { (New-AccountInstallId) }
                            SelectedRoleId    = if ($val.SelectedRoleId) { [string]$val.SelectedRoleId } else { "" }
                            SelectedServerId  = if ($val.SelectedServerId) { [string]$val.SelectedServerId } else { "" }
                            OnboardingMode    = if ($val.OnboardingMode) { [string]$val.OnboardingMode } else { "GUEST" }
                            StarterCivId      = if ($null -ne $val.StarterCivId) { [int]$val.StarterCivId } else { 0 }
                            TargetKingdom     = if ($null -ne $val.TargetKingdom) { [string]$val.TargetKingdom } else { "" }
                            TargetZone        = if ($null -ne $val.TargetZone) { [int]$val.TargetZone } else { 0 }
                            GameVersion       = $gvRaw
                            LoginStatus       = if ($val.LoginStatus) { [string]$val.LoginStatus } else { "" }
                            LoginStatusReason = if ($val.LoginStatusReason) { [string]$val.LoginStatusReason } else { "" }
                            LastLoginUtc      = if ($val.LastLoginUtc) { [string]$val.LastLoginUtc } else { "" }
                            NoRun             = if ($null -ne $val.NoRun) { [bool]$val.NoRun } else { $false }
                            TasksPaused       = if ($null -ne $val.TasksPaused) { [bool]$val.TasksPaused } else { $false }
                            SecondPasswordSet = if ($null -ne $val.SecondPasswordSet) { [bool]$val.SecondPasswordSet } else { $false }
                        }
                    }
                }
            }
        }
        catch {}
    }
    $script:AccountMetaCache = $meta
    $script:AccountMetaDiskTicks = $diskTicks
    try { $script:AccountMetaJsonLast = ($meta | ConvertTo-Json -Depth 5 -Compress) } catch {}
    if ($prunedDisk) {
        $script:AccountMetaJsonLast = ""
        Save-AccountMeta $meta
    }
    return $meta
}

function Save-AccountMeta($meta) {
    $script:AccountMetaCache = $meta
    try {
        $parentDir = Split-Path -Parent $MetaFile
        if ($parentDir -and (-not (Test-Path $parentDir))) {
            New-Item -ItemType Directory -Path $parentDir -Force | Out-Null
        }
        $compact = ($meta | ConvertTo-Json -Depth 5 -Compress)
        if ($compact -eq $script:AccountMetaJsonLast -and (Test-Path $MetaFile)) {
            return
        }
        $script:AccountMetaJsonLast = $compact
        $meta | ConvertTo-Json -Depth 5 | Set-Content -Path $MetaFile -Encoding UTF8
        $script:AccountMetaDiskTicks = (Get-Item $MetaFile).LastWriteTimeUtc.Ticks
    }
    catch {}
}

function Ensure-AccountMetaEntry($meta, $accName) {
    if (-not $meta.ContainsKey($accName)) {
        $accDir = Join-Path $AccountsRoot $accName
        $rep = Get-RealBoxSaveReport $accName $accDir
        $meta[$accName] = @{
            Label             = (U "TK Kh\u00e1ch")
            Username          = ""
            Password          = ""
            BoundUsername     = ""
            Phone             = ""
            PhoneVerified     = $false
            LastOtp           = ""
            Proxy             = ""
            Idfa              = if ($rep.IdfaOnDisk) { $rep.IdfaOnDisk }      else { (New-AccountDeviceId) }
            Gid               = if ($rep.GidOnDisk) { $rep.GidOnDisk }       else { (New-AccountGid) }
            InstallId         = if ($rep.InstallIdOnDisk) { $rep.InstallIdOnDisk } else { (New-AccountInstallId) }
            SelectedRoleId    = ""
            SelectedServerId  = ""
            OnboardingMode    = "GUEST"
            StarterCivId      = 0
            TargetKingdom     = ""
            TargetZone        = 0
            GameVersion       = ""
            LoginStatus       = ""
            LoginStatusReason = ""
            LastLoginUtc      = ""
            NoRun             = $false
            TasksPaused       = $false
            SecondPasswordSet = $false
        }
    }
    else {
        if (-not $meta[$accName].InstallId) {
            $accDir = Join-Path $AccountsRoot $accName
            $rep = Get-RealBoxSaveReport $accName $accDir
            $meta[$accName].InstallId = if ($rep.InstallIdOnDisk) { $rep.InstallIdOnDisk } else { (New-AccountInstallId) }
        }
        if (-not $meta[$accName].ContainsKey("BoundUsername")) { $meta[$accName]["BoundUsername"] = "" }
        if (-not $meta[$accName].ContainsKey("Phone")) { $meta[$accName]["Phone"] = "" }
        if (-not $meta[$accName].ContainsKey("PhoneVerified")) { $meta[$accName]["PhoneVerified"] = $false }
        if (-not $meta[$accName].ContainsKey("LastOtp")) { $meta[$accName]["LastOtp"] = "" }
        if (-not $meta[$accName].ContainsKey("SelectedRoleId")) { $meta[$accName]["SelectedRoleId"] = "" }
        if (-not $meta[$accName].ContainsKey("SelectedServerId")) { $meta[$accName]["SelectedServerId"] = "" }
        if (-not $meta[$accName].ContainsKey("OnboardingMode")) { $meta[$accName]["OnboardingMode"] = "GUEST" }
        if (-not $meta[$accName].ContainsKey("StarterCivId")) { $meta[$accName]["StarterCivId"] = 0 }
        if (-not $meta[$accName].ContainsKey("TargetKingdom")) { $meta[$accName]["TargetKingdom"] = "" }
        if (-not $meta[$accName].ContainsKey("TargetZone")) { $meta[$accName]["TargetZone"] = 0 }
        if (-not $meta[$accName].ContainsKey("GameVersion")) { $meta[$accName]["GameVersion"] = "" }
        if (-not $meta[$accName].ContainsKey("LoginStatus")) { $meta[$accName]["LoginStatus"] = "" }
        if (-not $meta[$accName].ContainsKey("LoginStatusReason")) { $meta[$accName]["LoginStatusReason"] = "" }
        if (-not $meta[$accName].ContainsKey("LastLoginUtc")) { $meta[$accName]["LastLoginUtc"] = "" }
        if (-not $meta[$accName].ContainsKey("NoRun")) { $meta[$accName]["NoRun"] = $false }
        if (-not $meta[$accName].ContainsKey("TasksPaused")) { $meta[$accName]["TasksPaused"] = $false }
        if (-not $meta[$accName].ContainsKey("SecondPasswordSet")) { $meta[$accName]["SecondPasswordSet"] = $false }
    }
    return $meta[$accName]
}

function Resolve-BoxGameVersion([string]$accName) {
    if (-not $accName) { return "intl" }
    $meta = Get-AccountMeta
    if ($meta.ContainsKey($accName) -and $meta[$accName].GameVersion -and ([string]$meta[$accName].GameVersion).Trim() -ne "") {
        return (Normalize-RoKGameVersion ([string]$meta[$accName].GameVersion))
    }
    $resolvedVer = ""
    if ($AccountsRoot) {
        $accDir = Join-Path $AccountsRoot $accName
        $mdPath = Join-Path $accDir "MASS_Data"
        if (Test-Path -LiteralPath $mdPath) {
            try {
                $it = Get-Item -LiteralPath $mdPath -Force -ErrorAction SilentlyContinue
                if ($it -and ($it.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -and $it.Target) {
                    $tgtRaw = [string](@($it.Target)[0])
                    $tgtClean = ($tgtRaw -replace '^\\\\\?\\', '').TrimEnd('\')
                    if ($tgtClean) {
                        $gameRoot = Split-Path -Parent $tgtClean
                        $det = Get-DetectedRoKFolderVersion $gameRoot
                        if ($det) { $resolvedVer = $det }
                    }
                }
            } catch {}
        }
    }
    if (-not $resolvedVer) { $resolvedVer = "intl" }
    if ($meta.ContainsKey($accName)) {
        $meta[$accName]["GameVersion"] = $resolvedVer
    }
    return $resolvedVer
}

function Get-BoxGameDir([string]$accName) {
    $ver = Resolve-BoxGameVersion $accName
    return (Get-RoKGameDirForVersion $ver)
}

function Get-BoxSdkIds([string]$accName) {
    $ver = Resolve-BoxGameVersion $accName
    if ($ver -eq "vn") {
        return @{
            GameVersion = "vn"
            AppId       = "6626468"
            ParkEnvId   = "prodf98f4160e6f3f744828e5b57dfa1"
            EulaId      = "gamota_gl_vietnamese"
            EulaVer     = 0L
        }
    }
    return @{
        GameVersion = "intl"
        AppId       = "2104267"
        ParkEnvId   = "prod95fa8d9f035da4e7f4ca8317b3e5"
        EulaId      = "lilith_gl_en"
        EulaVer     = 2022031101L
    }
}

$script:SharedBinaryMasterDir   = Join-Path $ConfigRoot "shared_bin"
$script:SharedBinSyncedUtcByVer = @{}

function Ensure-SharedBinaryMasterCache([string]$gameVersion = "intl", [bool]$force = $false) {
    $effVer = Normalize-RoKGameVersion $gameVersion
    $baseBinRoot = Join-Path $ConfigRoot "shared_bin"
    $verBinDir = Join-Path $baseBinRoot $effVer

    if ((-not $force) -and $script:SharedBinSyncedUtcByVer.ContainsKey($effVer)) {
        $lastSync = $script:SharedBinSyncedUtcByVer[$effVer]
        if ($lastSync -ne [DateTime]::MinValue -and
            (([DateTime]::UtcNow - $lastSync).TotalSeconds -lt 300) -and
            (Test-Path -LiteralPath $verBinDir)) {
            return $verBinDir
        }
    }

    $srcGameDir = Get-RoKGameDirForVersion $effVer
    if (-not $srcGameDir -or (-not (Test-Path -LiteralPath $srcGameDir))) {
        return $null
    }
    if (-not (Test-Path -LiteralPath $verBinDir)) {
        New-Item -ItemType Directory -Path $verBinDir -Force | Out-Null
    }
    # Clean legacy flat DLLs directly inside shared_bin\ root and legacy save_cfg
    if (Test-Path -LiteralPath $baseBinRoot) {
        Get-ChildItem -LiteralPath $baseBinRoot -File -ErrorAction SilentlyContinue | ForEach-Object {
            Remove-Item -LiteralPath $_.FullName -Force -ErrorAction SilentlyContinue
        }
        $legacySaveCfg = Join-Path $baseBinRoot "save_cfg"
        if (Test-Path -LiteralPath $legacySaveCfg) {
            Remove-Item -LiteralPath $legacySaveCfg -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    $baseRootMap = @{}
    Get-ChildItem -LiteralPath $srcGameDir -File -ErrorAction SilentlyContinue | ForEach-Object {
        $baseRootMap[$_.Name.ToLowerInvariant()] = $true
        $dst = Join-Path $verBinDir $_.Name
        $needUpdate = $true
        if (Test-Path -LiteralPath $dst) {
            try {
                $dstItem = Get-Item -LiteralPath $dst -ErrorAction SilentlyContinue
                if ($dstItem -and $dstItem.Length -eq $_.Length -and $dstItem.LastWriteTimeUtc -eq $_.LastWriteTimeUtc) {
                    $needUpdate = $false
                }
            } catch {}
        }
        if ($needUpdate) {
            try {
                if (Test-Path -LiteralPath $dst) { Remove-Item -LiteralPath $dst -Force -ErrorAction SilentlyContinue }
                if (-not [RoKWin32]::CreateHardLink($dst, $_.FullName, [IntPtr]::Zero)) {
                    Copy-Item -LiteralPath $_.FullName -Destination $dst -Force -ErrorAction SilentlyContinue
                }
            }
            catch {
                Copy-Item -LiteralPath $_.FullName -Destination $dst -Force -ErrorAction SilentlyContinue
            }
        }
    }
    Get-ChildItem -LiteralPath $verBinDir -File -ErrorAction SilentlyContinue | ForEach-Object {
        if (-not $baseRootMap.ContainsKey($_.Name.ToLowerInvariant())) {
            Remove-Item -LiteralPath $_.FullName -Force -ErrorAction SilentlyContinue
        }
    }
    $script:SharedBinSyncedUtcByVer[$effVer] = [DateTime]::UtcNow
    return $verBinDir
}

function Sync-BoxSaveForClientVersion([string]$accName, [string]$accDir, [string]$targetGameDir = "") {
    if (-not $accDir -or (-not (Test-Path -LiteralPath $accDir))) { return }
    $effGameDir = if ($targetGameDir) { $targetGameDir } elseif ($accName) { Get-BoxGameDir $accName } else { $BaseGameDir }
    if (-not $effGameDir -or (-not (Test-Path -LiteralPath $effGameDir))) { return }
    $accSave = Join-Path $accDir "save"
    if (-not (Test-Path -LiteralPath $accSave)) { return }

    $curToken = Get-RoKLaunchToken $effGameDir
    if (-not $curToken) { return }

    $markerFile = Join-Path $accSave "rok_client_token.txt"
    $prevToken = ""
    if (Test-Path -LiteralPath $markerFile) {
        try { $prevToken = ([System.IO.File]::ReadAllText($markerFile, [System.Text.Encoding]::ASCII)).Trim() } catch {}
    }

    if ($prevToken -ne $curToken) {
        $staleFiles = @(
            "chf.dat", "CHFInfo.txt", "SUInfo.txt", "SUInfo_new.txt", "su_ui_loading.lb",
            "SilenceLoading.ls", "SFList.ls", "operational.dat", "lc_operational.dat",
            "operationalstreaming.lb", "operationalstreaming_bundle_dict.lb",
            "VersionControll", "ShaderWarmupData", "switchverifyhost", "firstsavelanguage",
            "GameSetting_device", "IsGraphicSettingV2", "musicvolume",
            "PCShortCutTrackV3", "PCShortCutV3", "PlaySplashVideo", "Setting_FastFight"
        )
        foreach ($sf in $staleFiles) {
            $sp = Join-Path $accSave $sf
            if (Test-Path -LiteralPath $sp) {
                Remove-Item -LiteralPath $sp -Force -ErrorAction SilentlyContinue
            }
        }
        foreach ($subName in @("CHF", "SU", "optional_dlc")) {
            $baseSub = Join-Path $effGameDir ("save\" + $subName)
            $boxSub = Join-Path $accSave $subName
            if ((-not (Test-Path -LiteralPath $baseSub)) -and (Test-Path -LiteralPath $boxSub)) {
                $it = Get-Item -LiteralPath $boxSub -Force -ErrorAction SilentlyContinue
                if ($it -and ($it.Attributes -band [System.IO.FileAttributes]::ReparsePoint)) {
                    [void][RoKWin32]::RemoveJunctionSilent($boxSub)
                }
                else {
                    Remove-Item -LiteralPath $boxSub -Recurse -Force -ErrorAction SilentlyContinue
                }
            }
        }
        if ($accName) {
            $boxName = $accName -replace '[^a-zA-Z0-9_]', '_'
            $runningNow = Get-RunningAccountProcesses
            if (-not $runningNow.ContainsKey($accName)) {
                $sbBase = "C:\Sandbox\$env:USERNAME\$boxName"
                $sbCleanPaths = @(
                    (Join-Path $sbBase "user\current\Downloads\tool\Zigp\Accounts\$accName"),
                    (Join-Path $sbBase "user\current\Downloads\tool\Rise of Kingdoms VN"),
                    (Join-Path $sbBase "user\current\Downloads\tool\Rise of Kingdoms Global"),
                    (Join-Path $sbBase "user\current\Downloads\tool\Accounts\$accName"),
                    (Join-Path $sbBase "user\current\Downloads\tool\Rise of Kingdoms"),
                    (Join-Path $sbBase "drive\C\Zigp\Accounts\$accName")
                )
                if ($ToolRoot -and $env:USERPROFILE -and $ToolRoot.StartsWith($env:USERPROFILE, [System.StringComparison]::OrdinalIgnoreCase)) {
                    $relTool = $ToolRoot.Substring($env:USERPROFILE.Length).TrimStart('\')
                    if ($relTool) {
                        $sbCleanPaths += (Join-Path $sbBase "user\current\$relTool\Accounts\$accName")
                    }
                }
                foreach ($sbP in ($sbCleanPaths | Select-Object -Unique)) {
                    if (Test-Path -LiteralPath $sbP) {
                        Remove-Item -LiteralPath $sbP -Recurse -Force -ErrorAction SilentlyContinue
                    }
                }
            }
        }
        try {
            [System.IO.File]::WriteAllText($markerFile, $curToken, [System.Text.Encoding]::ASCII)
        } catch {}
    }
}

function Link-OrCopySharedFile([string]$srcFile, [string]$dstFile) {
    if (-not (Test-Path $srcFile)) { return }
    try {
        if (Test-Path $dstFile) {
            try {
                $sIt = Get-Item -LiteralPath $srcFile -ErrorAction SilentlyContinue
                $dIt = Get-Item -LiteralPath $dstFile -ErrorAction SilentlyContinue
                if ($sIt -and $dIt -and $sIt.Length -eq $dIt.Length -and $sIt.LastWriteTimeUtc -eq $dIt.LastWriteTimeUtc) {
                    return
                }
            } catch {}
            Remove-Item -Path $dstFile -Force -ErrorAction SilentlyContinue
        }
        if (-not (Test-Path $dstFile)) {
            if (-not [RoKWin32]::CreateHardLink($dstFile, $srcFile, [IntPtr]::Zero)) {
                Copy-Item -Path $srcFile -Destination $dstFile -Force -ErrorAction SilentlyContinue
            }
        }
    }
    catch {
        try { Copy-Item -Path $srcFile -Destination $dstFile -Force -ErrorAction SilentlyContinue } catch {}
    }
}

function Test-JunctionPointsToTarget([string]$junctionPath, [string]$expectedTarget) {
    if (-not $junctionPath -or (-not $expectedTarget)) { return $false }
    if (-not (Test-Path -LiteralPath $junctionPath)) { return $false }
    try {
        $it = Get-Item -LiteralPath $junctionPath -Force -ErrorAction Stop
        if (-not ($it.Attributes -band [System.IO.FileAttributes]::ReparsePoint)) { return $false }
        if (-not $it.Target) { return $false }
        $rawTgt = [string](@($it.Target)[0])
        $normActual = [System.IO.Path]::GetFullPath(($rawTgt -replace '^\\\\\?\\', '')).TrimEnd('\')
        $normExp    = [System.IO.Path]::GetFullPath(($expectedTarget -replace '^\\\\\?\\', '')).TrimEnd('\')
        return ($normActual -ieq $normExp)
    } catch {
        return $false
    }
}

function Repair-AccountJunctions($accDir, [string]$gameVersion = "") {
    if (-not $accDir -or (-not (Test-Path -LiteralPath $accDir))) { return $false }
    $accNameFromDir = Split-Path -Leaf $accDir
    $effVer = if ($gameVersion -and $gameVersion.Trim()) { Normalize-RoKGameVersion $gameVersion } else { Resolve-BoxGameVersion $accNameFromDir }
    $targetGameDir = Get-RoKGameDirForVersion $effVer
    if (-not $targetGameDir -or (-not (Test-Path -LiteralPath $targetGameDir))) {
        Write-SandboxLogSafe $accNameFromDir ((U "Thi\u1ebfu th\u01b0 m\u1ee5c Game cho phi\u00ean b\u1ea3n [") + (Get-RoKGameVersionLabel $effVer $false) + "]!")
        return $false
    }

    # 1. Deduplicate Root Game Binaries (~122 MB) into zero-byte NTFS Hardlinks via shared_bin\<effVer>
    $masterBin = Ensure-SharedBinaryMasterCache $effVer
    $srcBinDir = if ($masterBin -and (Test-Path -LiteralPath $masterBin)) { $masterBin } else { $targetGameDir }
    $expectedToken = Get-RoKLaunchToken $targetGameDir
    if ([RoKAsyncEngine]::VerifyBoxJunctionsFast($accDir, $srcBinDir, $targetGameDir, $expectedToken)) {
        return $true
    }
    $validBinNames = @{}
    if ($srcBinDir -and (Test-Path -LiteralPath $srcBinDir)) {
        Get-ChildItem -LiteralPath $srcBinDir -File -ErrorAction SilentlyContinue | ForEach-Object {
            $validBinNames[$_.Name.ToLowerInvariant()] = $true
            $dstBin = Join-Path $accDir $_.Name
            Link-OrCopySharedFile $_.FullName $dstBin
        }
        Get-ChildItem -LiteralPath $accDir -File -ErrorAction SilentlyContinue | ForEach-Object {
            $nmLow = $_.Name.ToLowerInvariant()
            if ((-not $validBinNames.ContainsKey($nmLow)) -and (-not $nmLow.StartsWith("chay_")) -and (-not $nmLow.EndsWith(".reg"))) {
                Remove-Item -LiteralPath $_.FullName -Force -ErrorAction SilentlyContinue
            }
        }
    }

    # 2. Convert MASS_Data (~5.3 GB) into a single zero-byte NTFS Directory Junction to targetGameDir\MASS_Data
    $baseMassData = Join-Path $targetGameDir "MASS_Data"
    $accMassData  = Join-Path $accDir "MASS_Data"
    if (Test-Path -LiteralPath $baseMassData) {
        $isHealthyJunction = $false
        if (Test-Path -LiteralPath $accMassData) {
            $mdItem = Get-Item -LiteralPath $accMassData -Force -ErrorAction SilentlyContinue
            if ($mdItem -and ($mdItem.Attributes -band [System.IO.FileAttributes]::ReparsePoint)) {
                if ((Test-JunctionPointsToTarget $accMassData $baseMassData) -and (Test-Path -LiteralPath (Join-Path $accMassData "il2cpp_data\Metadata\global-metadata.dat"))) {
                    $isHealthyJunction = $true
                }
                else {
                    [void][RoKWin32]::RemoveJunctionSilent($accMassData)
                }
            }
            else {
                Get-ChildItem -LiteralPath $accMassData -Force -ErrorAction SilentlyContinue | Where-Object {
                    $_.Attributes -band [System.IO.FileAttributes]::ReparsePoint
                } | ForEach-Object {
                    [void][RoKWin32]::RemoveJunctionSilent($_.FullName)
                }
                Remove-Item -LiteralPath $accMassData -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
        if (-not $isHealthyJunction) {
            [void][RoKWin32]::CreateJunctionSilent($accMassData, $baseMassData)
        }
    }

    # 3. Ensure save\CHF, save\SU, save\optional_dlc junctions match targetGameDir\save and purge stale hotfixes on client update
    $baseSave = Join-Path $targetGameDir "save"
    $accSave  = Join-Path $accDir "save"
    if ((Test-Path -LiteralPath $baseSave) -and (Test-Path -LiteralPath $accSave)) {
        foreach ($folder in @("CHF", "SU", "optional_dlc")) {
            $srcFolder = Join-Path $baseSave $folder
            $dstFolder = Join-Path $accSave $folder
            if (Test-Path -LiteralPath $srcFolder) {
                $okSubJ = $false
                if (Test-Path -LiteralPath $dstFolder) {
                    if (Test-JunctionPointsToTarget $dstFolder $srcFolder) {
                        try {
                            $null = Get-ChildItem -LiteralPath $dstFolder -ErrorAction Stop | Select-Object -First 1
                            $okSubJ = $true
                        } catch {
                            [void][RoKWin32]::RemoveJunctionSilent($dstFolder)
                        }
                    } else {
                        $dstItMismatch = Get-Item -LiteralPath $dstFolder -Force -ErrorAction SilentlyContinue
                        if ($dstItMismatch -and ($dstItMismatch.Attributes -band [System.IO.FileAttributes]::ReparsePoint)) {
                            [void][RoKWin32]::RemoveJunctionSilent($dstFolder)
                        } else {
                            Remove-Item -LiteralPath $dstFolder -Recurse -Force -ErrorAction SilentlyContinue
                        }
                    }
                }
                if (-not $okSubJ) {
                    [void][RoKWin32]::CreateJunctionSilent($dstFolder, $srcFolder)
                }
            }
            elseif (Test-Path -LiteralPath $dstFolder) {
                $dstIt = Get-Item -LiteralPath $dstFolder -Force -ErrorAction SilentlyContinue
                if ($dstIt -and ($dstIt.Attributes -band [System.IO.FileAttributes]::ReparsePoint)) {
                    [void][RoKWin32]::RemoveJunctionSilent($dstFolder)
                }
            }
        }
        Sync-BoxSaveForClientVersion $accNameFromDir $accDir $targetGameDir
    }
    return $true
}

function Update-AccountLauncherBat($accName, $accEntry, $resW = -1, $resH = -1, $forceWindowed = $true, $allowProxy = $true, [bool]$SkipDuplicatePreSync = $false) {
    $accDir = Join-Path $AccountsRoot $accName
    if (-not (Test-Path $accDir)) { return }
    if ($resW -lt 0 -or $resH -lt 0) {
        if (Get-Command Get-ConfiguredWindowSize -ErrorAction SilentlyContinue) {
            $cfgSz = Get-ConfiguredWindowSize
            $resW = [int]$cfgSz.W
            $resH = [int]$cfgSz.H
        } else {
            $resW = 0; $resH = 0
        }
    }

    $entryVer = if ($accEntry -and $accEntry.GameVersion -and ([string]$accEntry.GameVersion).Trim()) { Normalize-RoKGameVersion ([string]$accEntry.GameVersion) } else { Resolve-BoxGameVersion $accName }
    if (-not $SkipDuplicatePreSync) {
        [void](Repair-AccountJunctions $accDir $entryVer)
    }

    $idfa = if ($accEntry.Idfa) { ([string]$accEntry.Idfa).Trim() } else { New-AccountDeviceId }
    $gid = if ($accEntry.Gid) { ([string]$accEntry.Gid).Trim() } else { New-AccountGid }
    $installId = if ($accEntry.InstallId) { $accEntry.InstallId } else { (New-AccountInstallId) }
    $hwBat = Get-DeterministicBoxHardwareProfile $accName $idfa
    $hwPcName = $hwBat.ComputerName

    $saveDir = Join-Path $accDir "save"
    if (Test-Path $saveDir) {
        $gidPath = Join-Path $saveDir "gid.txt"
        $curGidTxt = if (Test-Path $gidPath) { try { ([System.IO.File]::ReadAllText($gidPath, [System.Text.Encoding]::ASCII)).Trim() } catch { "" } } else { "" }
        if ($curGidTxt -ne $gid) {
            Set-Content -Path $gidPath -Value $gid -NoNewline -Encoding ASCII -ErrorAction SilentlyContinue
        }
        $instPath = Join-Path $saveDir "install.json"
        $installJson = "{`"install_id`":`"$installId`",`"idfa`":`"$idfa`"}"
        $curInstTxt = if (Test-Path $instPath) { try { ([System.IO.File]::ReadAllText($instPath, [System.Text.Encoding]::ASCII)).Trim() } catch { "" } } else { "" }
        if ($curInstTxt -ne $installJson) {
            [System.IO.File]::WriteAllText($instPath, $installJson, [System.Text.Encoding]::ASCII)
        }
        Sanitize-RoKSaveLogs $saveDir
        try {
            if (-not $SkipDuplicatePreSync) {
                if (Get-Command Sync-BoxFpsCapFile -ErrorAction SilentlyContinue) {
                    Sync-BoxFpsCapFile $accName
                }
            }
            $isPureManualBat = (Get-Command Test-IsBoxPureManualMode -ErrorAction SilentlyContinue) -and (Test-IsBoxPureManualMode $accName)
            if ($isPureManualBat) {
                if (-not $SkipDuplicatePreSync -and (Get-Command Disable-BoxAllPureManualAutomationFlags -ErrorAction SilentlyContinue)) {
                    Disable-BoxAllPureManualAutomationFlags $accName
                }
            } else {
                if (-not $SkipDuplicatePreSync) {
                    [void](Enable-BoxDirectAutoTutorialSave $accName)
                }
                if (Get-Command Enable-BoxAutoServerSave -ErrorAction SilentlyContinue) {
                    [void](Enable-BoxAutoServerSave $accName ([string]$accEntry.TargetKingdom) ([int]$accEntry.TargetZone))
                }
                if (-not $SkipDuplicatePreSync -and (Get-Command Sync-BoxAllAutomationFlags -ErrorAction SilentlyContinue)) {
                    Sync-BoxAllAutomationFlags $accName $null $false $false
                }
            }
        }
        catch {}
    }

    $proxyBatLines = @"

REM --- Clear Proxy Env Vars so ProxiFyre NDIS handles transparent TCP routing cleanly ---
set "ALL_PROXY="
set "HTTP_PROXY="
set "HTTPS_PROXY="
"@

    $winModeDword = if ($forceWindowed) { 3 } else { 1 }
    $winModeHex = $winModeDword.ToString("x8")
    $regLines = New-Object System.Collections.Generic.List[string]
    [void]$regLines.Add("Windows Registry Editor Version 5.00")
    [void]$regLines.Add("")
    [void]$regLines.Add("[HKEY_CURRENT_USER\Software\Microsoft\lilith]")
    [void]$regLines.Add("`"InstallGuid`"=`"$idfa`"")
    [void]$regLines.Add("")
    [void]$regLines.Add("[HKEY_CURRENT_USER\Software\Microsoft\lilith\6626468]")
    [void]$regLines.Add("`"InstallGuid`"=`"$idfa`"")
    [void]$regLines.Add("")
    [void]$regLines.Add("[HKEY_CURRENT_USER\Software\Microsoft\lilith\2104267]")
    [void]$regLines.Add("`"InstallGuid`"=`"$idfa`"")
    [void]$regLines.Add("")
    [void]$regLines.Add("[HKEY_CURRENT_USER\Software\Microsoft\lilith\prodf98f4160e6f3f744828e5b57dfa1]")
    [void]$regLines.Add("`"gid`"=`"$gid`"")
    [void]$regLines.Add("")
    [void]$regLines.Add("[HKEY_CURRENT_USER\Software\Microsoft\lilith\prod95fa8d9f035da4e7f4ca8317b3e5]")
    [void]$regLines.Add("`"gid`"=`"$gid`"")
    [void]$regLines.Add("")
    [void]$regLines.Add("[HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Control\ComputerName\ComputerName]")
    [void]$regLines.Add("`"ComputerName`"=`"$hwPcName`"")
    [void]$regLines.Add("")
    [void]$regLines.Add("[HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Control\ComputerName\ActiveComputerName]")
    [void]$regLines.Add("`"ComputerName`"=`"$hwPcName`"")
    [void]$regLines.Add("")
    [void]$regLines.Add("[HKEY_CURRENT_USER\Software\LegouTech\Rise of Kingdoms]")
    [void]$regLines.Add("`"Screenmanager Fullscreen mode_h3630240806`"=dword:$winModeHex")
    if ($resW -gt 0 -and $resH -gt 0) {
        $wHex = ([int]$resW).ToString("x8")
        $hHex = ([int]$resH).ToString("x8")
        [void]$regLines.Add("`"Screenmanager Resolution Use Native_h1405027254`"=dword:00000000")
        [void]$regLines.Add("`"Screenmanager Resolution Width_h182942802`"=dword:$wHex")
        [void]$regLines.Add("`"Screenmanager Resolution Window Width_h2524650974`"=dword:$wHex")
        [void]$regLines.Add("`"Screenmanager Resolution Height_h2627697771`"=dword:$hHex")
        [void]$regLines.Add("`"Screenmanager Resolution Window Height_h1684712807`"=dword:$hHex")
    }
    if ($script:SysOptConfig -and $script:SysOptConfig.Enabled -and $script:SysOptConfig.LowGpuPreset) {
        [void]$regLines.Add("`"UnityGraphicsQuality_h1669003810`"=dword:00000000")
    }
    $regBodyCore = ($regLines -join "`r`n") + "`r`n"
    $regHash = [RoKAsyncEngine]::ComputeBytesMd5Hex([System.Text.Encoding]::ASCII.GetBytes($regBodyCore))
    $regContent = $regBodyCore + "`r`n[HKEY_CURRENT_USER\Software\Zigp]`r`n`"BoxRegStamp`"=`"$regHash`"`r`n"
    $regPath = Join-Path $accDir "Chay_$accName.reg"
    $writeReg = $true
    if ([System.IO.File]::Exists($regPath)) {
        try {
            $oldReg = [System.IO.File]::ReadAllText($regPath, [System.Text.Encoding]::ASCII)
            if ($oldReg -eq $regContent) { $writeReg = $false }
        } catch {}
    }
    if ($writeReg) {
        [System.IO.File]::WriteAllText($regPath, $regContent, [System.Text.Encoding]::ASCII)
    }

    # Condition single reg import on Sandboxie RegHive presence/mtime or hive stamp
    $needRegImport = $true
    $boxNameReg = $accName -replace '[^a-zA-Z0-9_]', '_'
    $regHivePath = "C:\Sandbox\$env:USERNAME\$boxNameReg\RegHive"
    $hiveStampFile = Join-Path $saveDir ".reg_applied_stamp.txt"
    if (-not $script:LastLauncherRegInfoByBox) { $script:LastLauncherRegInfoByBox = @{} }
    $script:LastLauncherRegInfoByBox[$accName] = @{
        RegHash   = $regHash
        HivePath  = $regHivePath
        StampFile = $hiveStampFile
    }
    if ($env:ZIGP_TEST_MODE -ne "1" -and [System.IO.File]::Exists($regHivePath) -and [System.IO.File]::Exists($hiveStampFile)) {
        try {
            $savedHiveStamp = ([System.IO.File]::ReadAllText($hiveStampFile, [System.Text.Encoding]::ASCII)).Trim()
            $curHiveStamp = [RoKWin32]::GetFileStampFast($regHivePath)
            $lastLaunchUtc = if ($script:BoxLastLaunchUtc -and $script:BoxLastLaunchUtc.ContainsKey($accName)) { [DateTime]$script:BoxLastLaunchUtc[$accName] } else { [DateTime]::MinValue }
            $hiveMtimeUtc = [System.IO.File]::GetLastWriteTimeUtc($regHivePath)
            if ($savedHiveStamp -eq "$regHash|$curHiveStamp" -and $lastLaunchUtc -eq [DateTime]::MinValue -and $hiveMtimeUtc -gt [DateTime]::MinValue) {
                $needRegImport = $false
            }
        } catch {}
    }
    $regImportCmd = if ($needRegImport) {
        "reg import `"%ACC_DIR%\Chay_$accName.reg`" >nul 2>&1"
    } else {
        "reg query `"HKCU\Software\Zigp`" /v `"BoxRegStamp`" 2>nul | findstr /C:`"$regHash`" >nul || reg import `"%ACC_DIR%\Chay_$accName.reg`" >nul 2>&1"
    }

    $boxGameDirForTok = Get-RoKGameDirForVersion $entryVer
    $tokSourceDir = if (Test-Path -LiteralPath (Join-Path $accDir "version_map.txt")) { $accDir } elseif ($boxGameDirForTok) { $boxGameDirForTok } else { $accDir }
    $boxLaunchToken = Get-RoKLaunchToken $tokSourceDir
    $batPath = Join-Path $accDir "Chay_$accName.bat"
    $batContent = @"
@echo off
chcp 65001 >nul
set "ACC_DIR=%~dp0"
if "%ACC_DIR:~-1%"=="\" set "ACC_DIR=%ACC_DIR:~0,-1%"
set "USERPROFILE=%ACC_DIR%\Profile"
set "APPDATA=%ACC_DIR%\Profile\AppData\Roaming"
set "LOCALAPPDATA=%ACC_DIR%\Profile\AppData\Local"
set "COMPUTERNAME=$hwPcName"$proxyBatLines

REM --- Isolated Device ID, GID & Window Settings ($accName) ---
$regImportCmd

cd /d "%ACC_DIR%"
start "" "%ACC_DIR%\MASS.exe" $boxLaunchToken
"@
    $writeBat = $true
    if ([System.IO.File]::Exists($batPath)) {
        try {
            $oldBat = [System.IO.File]::ReadAllText($batPath, [System.Text.Encoding]::ASCII)
            if ($oldBat -eq $batContent) { $writeBat = $false }
        } catch {}
    }
    if ($writeBat) {
        [System.IO.File]::WriteAllText($batPath, $batContent, [System.Text.Encoding]::ASCII)
    }
}

function Get-HostMachineGuid {
    if ($script:CachedHostMachineGuid) { return $script:CachedHostMachineGuid }
    try {
        $regView64 = [Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::LocalMachine, [Microsoft.Win32.RegistryView]::Registry64)
        $subKey = $regView64.OpenSubKey("SOFTWARE\Microsoft\Cryptography")
        if ($subKey) {
            $mg = [string]$subKey.GetValue("MachineGuid")
            $subKey.Close()
            if ($mg -and $mg.Trim().Length -gt 8) {
                $script:CachedHostMachineGuid = $mg.Trim()
                return $script:CachedHostMachineGuid
            }
        }
    } catch {}
    try {
        $mg2 = (Get-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Cryptography" -Name "MachineGuid" -ErrorAction SilentlyContinue).MachineGuid
        if ($mg2 -and ([string]$mg2).Trim().Length -gt 8) {
            $script:CachedHostMachineGuid = ([string]$mg2).Trim()
            return $script:CachedHostMachineGuid
        }
    } catch {}
    return ""
}

function ConvertFrom-LimpcAcifBytes([byte[]]$rawBytes) {
    if (-not $rawBytes -or $rawBytes.Length -lt 32) { return "" }
    try {
        $b64Txt = ([System.Text.Encoding]::ASCII.GetString($rawBytes) -replace '\s+', '').TrimEnd('=')
        $rem = $b64Txt.Length % 4
        if ($rem -eq 1) { $b64Txt = $b64Txt.Substring(0, $b64Txt.Length - 1) }
        elseif ($rem -gt 1) { $b64Txt = $b64Txt + ("=" * (4 - $rem)) }
        $cipherBytes = [Convert]::FromBase64String($b64Txt)
        $aes = [System.Security.Cryptography.Aes]::Create()
        $aes.Mode = [System.Security.Cryptography.CipherMode]::CBC
        $aes.Padding = [System.Security.Cryptography.PaddingMode]::None
        $aes.Key = [System.Text.Encoding]::ASCII.GetBytes("mnopaefghijnopqr")
        $aes.IV  = [System.Text.Encoding]::ASCII.GetBytes("12aaFDSAkamfdsa1")
        $dec = $aes.CreateDecryptor()
        $plainBytes = $dec.TransformFinalBlock($cipherBytes, 0, $cipherBytes.Length)
        $dec.Dispose()
        $aes.Dispose()
        $json = [System.Text.Encoding]::UTF8.GetString($plainBytes).TrimEnd([char]0)
        return $json
    } catch {
        return ""
    }
}

function ConvertTo-LimpcAcifBytes([string]$jsonText) {
    if (-not $jsonText) { return $null }
    try {
        $utf8Bytes = [System.Text.Encoding]::UTF8.GetBytes($jsonText)
        $rem = $utf8Bytes.Length % 16
        $padLen = if ($rem -eq 0) { 0 } else { 16 - $rem }
        $padded = New-Object byte[] ($utf8Bytes.Length + $padLen)
        [Array]::Copy($utf8Bytes, 0, $padded, 0, $utf8Bytes.Length)
        $aes = [System.Security.Cryptography.Aes]::Create()
        $aes.Mode = [System.Security.Cryptography.CipherMode]::CBC
        $aes.Padding = [System.Security.Cryptography.PaddingMode]::None
        $aes.Key = [System.Text.Encoding]::ASCII.GetBytes("mnopaefghijnopqr")
        $aes.IV  = [System.Text.Encoding]::ASCII.GetBytes("12aaFDSAkamfdsa1")
        $enc = $aes.CreateEncryptor()
        $cipherBytes = $enc.TransformFinalBlock($padded, 0, $padded.Length)
        $enc.Dispose()
        $aes.Dispose()
        $b64 = [Convert]::ToBase64String($cipherBytes)
        if ($b64.Length -gt 72) {
            $b64 = $b64.Substring(0, 72) + "`r`n" + $b64.Substring(72)
        }
        return [System.Text.Encoding]::ASCII.GetBytes($b64)
    } catch {
        return $null
    }
}

function Repair-LimpcSessionJson([string]$decJson, [string]$boxDeviceId, [string]$reqEulaId, [int64]$eulaVer) {
    if (-not $decJson) { return $null }
    try {
        $obj = $decJson | ConvertFrom-Json
        if (-not $obj) { return $null }
        $changed = $false
        $curAuto = if ($null -ne $obj.PSObject.Properties["auto_login"]) { [int]$obj.auto_login } else { 0 }
        if ($curAuto -ne 1) {
            $obj | Add-Member -NotePropertyName "auto_login" -NotePropertyValue 1 -Force
            $changed = $true
        }
        $curDev = if ($null -ne $obj.PSObject.Properties["device_id"]) { [string]$obj.device_id } else { "" }
        $hasExistingTokPre = $false
        if ($null -ne $obj.PSObject.Properties["last_account"] -and $null -ne $obj.last_account -and $obj.last_account.app_token -and ([string]$obj.last_account.app_token).Length -gt 4) {
            $hasExistingTokPre = $true
        }
        elseif ($null -ne $obj.PSObject.Properties["historical_acc"] -and $obj.historical_acc) {
            foreach ($haChk in @($obj.historical_acc)) {
                if ($haChk -and $haChk.app_token -and ([string]$haChk.app_token).Length -gt 4) {
                    $hasExistingTokPre = $true
                    break
                }
            }
        }
        # Preserve device_id on already-valid token-bearing sessions so Lilith server does not invalidate app_token or re-trigger Captcha.
        if ([string]::IsNullOrWhiteSpace($curDev) -or ((-not $hasExistingTokPre) -and ($curDev -ne $boxDeviceId))) {
            $obj | Add-Member -NotePropertyName "device_id" -NotePropertyValue $boxDeviceId -Force
            $changed = $true
        }
        $eulaItem = '{"eula_id":"' + $reqEulaId + '","eula_version":' + $eulaVer + '}'
        $hasEula = $false
        if ($null -ne $obj.PSObject.Properties["confirmed_eula"] -and $obj.confirmed_eula) {
            foreach ($eu in @($obj.confirmed_eula)) {
                if ([string]$eu -match [regex]::Escape($reqEulaId)) { $hasEula = $true; break }
            }
        }
        if (-not $hasEula) {
            $obj | Add-Member -NotePropertyName "confirmed_eula" -NotePropertyValue @($eulaItem) -Force
            $changed = $true
        }

        # Auto-heal last_account from historical_acc so limpc auto-logs straight into existing Guest/Character without opening limSelectAccount or Guest Login!
        $hasLastProp = ($null -ne $obj.PSObject.Properties["last_account"] -and $null -ne $obj.last_account)
        $lastUid = if ($hasLastProp -and $null -ne $obj.last_account.app_uid) { [int64]$obj.last_account.app_uid } else { 0L }
        $lastTok = if ($hasLastProp -and $obj.last_account.app_token) { [string]$obj.last_account.app_token } else { "" }
        if (($lastUid -le 0L -or (-not $lastTok)) -and $null -ne $obj.PSObject.Properties["historical_acc"] -and $obj.historical_acc) {
            foreach ($ha in @($obj.historical_acc)) {
                $hUid = if ($ha -and $null -ne $ha.app_uid) { [int64]$ha.app_uid } else { 0L }
                $hTok = if ($ha -and $ha.app_token) { [string]$ha.app_token } else { "" }
                if ($hUid -gt 0L -and $hTok) {
                    $newLastAcc = [PSCustomObject]@{
                        account        = if ($ha.account) { [string]$ha.account } else { "Player" }
                        app_token      = $hTok
                        app_uid        = $hUid
                        lilith_account = if ($ha.lilith_account) { [string]$ha.lilith_account } else { "" }
                        lilith_type    = if ($null -ne $ha.lilith_type) { [int]$ha.lilith_type } else { -1 }
                        login_type     = if ($null -ne $ha.login_type) { [int]$ha.login_type } else { 0 }
                        open_id        = if ($ha.open_id) { [string]$ha.open_id } else { "" }
                        qr_auto_login  = 0
                        qr_mode        = 0
                    }
                    $obj | Add-Member -NotePropertyName "last_account" -NotePropertyValue $newLastAcc -Force
                    $changed = $true
                    break
                }
            }
        }

        $finalUid = if ($obj.last_account -and $null -ne $obj.last_account.app_uid) { [int64]$obj.last_account.app_uid } else { 0L }
        $finalTok = if ($obj.last_account -and $obj.last_account.app_token) { [string]$obj.last_account.app_token } else { "" }
        return @{
            Changed  = $changed
            HasToken = ($finalUid -gt 0L -and $finalTok.Length -gt 4)
            Json     = if ($changed) { ($obj | ConvertTo-Json -Depth 6 -Compress) } else { $decJson }
        }
    } catch {
        return $null
    }
}

function Test-SingleAcifIdentityField([string]$rawVal, [string]$expectedNorm) {
    if (-not $rawVal) { return "EMPTY" }
    $v = $rawVal.Trim()
    if (-not $v -or $v -ieq "Player" -or $v -ieq "Guest") { return "EMPTY" }
    $vl = $v.ToLowerInvariant()
    if ($vl -eq $expectedNorm) { return "MATCH" }
    if ($vl.Contains("*")) {
        $rx = "^" + ([regex]::Escape($vl) -replace '(\\\*)+', '.*') + "$"
        if ($vl.Contains("@")) {
            if ($expectedNorm -match $rx) { return "MATCH" }
            return "MISMATCH"
        }
        if ($expectedNorm -match $rx) { return "MATCH" }
        return "NEUTRAL"
    }
    if ($vl.Contains("@")) {
        return "MISMATCH"
    }
    return "NEUTRAL"
}

function Test-AcifAccountObjectMatchesExpected($la, [string]$expectedNorm, [string]$boundNorm = "") {
    if ($null -eq $la -or (-not $expectedNorm)) { return $false }
    $laTok = if ($la.app_token) { [string]$la.app_token } else { "" }
    if ($laTok.Length -lt 6) { return $false }
    $laAcc = if ($la.account) { ([string]$la.account).Trim() } else { "" }
    $laLil = if ($la.lilith_account) { ([string]$la.lilith_account).Trim() } else { "" }
    $laType = if ($null -ne $la.login_type) { [int]$la.login_type } else { -1 }

    # Reject Guest sessions (login_type == 0 with empty/Player account and no lilith_account)
    if ($laType -eq 0 -and (-not $laLil) -and ((-not $laAcc) -or ($laAcc -ieq "Player") -or ($laAcc -ieq "Guest"))) {
        return $false
    }
    if (($laAcc -ieq "Player" -or $laAcc -ieq "Guest") -and (-not $laLil)) {
        return $false
    }
    if ($boundNorm -and $boundNorm -ne $expectedNorm) {
        return $false
    }

    $stLil = Test-SingleAcifIdentityField $laLil $expectedNorm
    $stAcc = Test-SingleAcifIdentityField $laAcc $expectedNorm
    if ($stLil -eq "MISMATCH" -or $stAcc -eq "MISMATCH") { return $false }
    if ($stLil -eq "MATCH" -or $stAcc -eq "MATCH") { return $true }

    # Non-email display nickname / numeric Lilith UID / empty account field on a real non-Guest session:
    if ($boundNorm -eq $expectedNorm) { return $true }
    if ((-not $boundNorm) -and $laType -gt 0) { return $true }
    return $false
}

function Test-AcifJsonMatchesUsername([string]$decJson, [string]$expectedNorm, [string]$boundNorm = "") {
    if (-not $decJson -or (-not $expectedNorm)) { return $false }
    try {
        $obj = $decJson | ConvertFrom-Json
        if (-not $obj) { return $false }
        if ($obj.last_account -and $obj.last_account.app_token -and ([string]$obj.last_account.app_token).Length -ge 6) {
            return (Test-AcifAccountObjectMatchesExpected $obj.last_account $expectedNorm $boundNorm)
        }
        if ($null -ne $obj.PSObject.Properties["historical_acc"] -and $obj.historical_acc) {
            foreach ($ha in @($obj.historical_acc)) {
                if ($ha -and $ha.app_token -and ([string]$ha.app_token).Length -ge 6) {
                    if (Test-AcifAccountObjectMatchesExpected $ha $expectedNorm $boundNorm) {
                        return $true
                    }
                }
            }
        }
        return $false
    } catch {
        return $false
    }
}

function Ensure-BoxEulaAgreedCache([string]$accName, [bool]$skipSdkBackupRestore = $false) {
    if (-not $accName) { return }
    $meta = Get-AccountMeta
    $entry = Ensure-AccountMetaEntry $meta $accName
    $boxDeviceId = if ($entry -and $entry.Idfa) { ([string]$entry.Idfa).Trim() } else { "" }
    if (-not $boxDeviceId) {
        $boxDeviceId = New-AccountDeviceId
        $entry.Idfa = $boxDeviceId
        $meta[$accName] = $entry
        Save-AccountMeta $meta
    }
    $isExistingMode = ($null -ne $entry) -and (-not (Test-IsBoxGuestAutoAccount $entry))
    $expNorm = if ($isExistingMode -and (-not [string]::IsNullOrWhiteSpace([string]$entry.Username))) { ([string]$entry.Username).Trim().ToLowerInvariant() } else { "" }
    $boundNorm = if ($isExistingMode -and (-not [string]::IsNullOrWhiteSpace([string]$entry.BoundUsername))) { ([string]$entry.BoundUsername).Trim().ToLowerInvariant() } else { "" }

    $cleanJson6626 = '{"auto_login":1,"confirmed_eula":["{\"eula_id\":\"gamota_gl_vietnamese\",\"eula_version\":0}"],"device_id":"' + $boxDeviceId + '","historical_acc":[],"last_account":{"account":"","app_token":"","app_uid":0,"lilith_account":"","lilith_type":-1,"login_type":0,"open_id":"","qr_auto_login":0,"qr_mode":0},"ver":1}'
    $cleanJson2104 = '{"auto_login":1,"confirmed_eula":["{\"eula_id\":\"lilith_gl_en\",\"eula_version\":2022031101}"],"device_id":"' + $boxDeviceId + '","historical_acc":[],"last_account":{"account":"","app_token":"","app_uid":0,"lilith_account":"","lilith_type":-1,"login_type":0,"open_id":"","qr_auto_login":0,"qr_mode":0},"ver":1}'

    $eulaBytes6626 = ConvertTo-LimpcAcifBytes $cleanJson6626
    $eulaBytes2104 = ConvertTo-LimpcAcifBytes $cleanJson2104
    if (-not $eulaBytes6626) { return }
    if (-not $eulaBytes2104) { return }

    $accDir = Join-Path $AccountsRoot $accName
    if (-not (Test-Path $accDir)) { return }
    $saveDir = Join-Path $accDir "save"

    $sdkInfoBox = Get-BoxSdkIds $accName
    $activeSdkAppId = $sdkInfoBox.AppId

    $syncAppAcifGroup = {
        param([string[]]$prodDirs, [byte[]]$defaultBytes, [string]$reqEulaId, [int64]$eulaVer, [bool]$checkSdkBackups, [string]$groupSdkAppId, [bool]$forceCleanEulaOnly = $false)
        try {
            $bestBytes = $null
            $bestHasToken = $false

            if (-not $forceCleanEulaOnly) {
                $candPaths = @()
                foreach ($pd in $prodDirs) {
                    $candPaths += (Join-Path $pd "acif.dat")
                }
                if ($checkSdkBackups -and (-not $skipSdkBackupRestore)) {
                    $sdkRoot = Join-Path $saveDir "sdk_sessions"
                    if (Test-Path $sdkRoot) {
                        Get-ChildItem -Path $sdkRoot -Filter "acif.dat" -Recurse -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTimeUtc -Descending | ForEach-Object {
                            $sessFolder = Split-Path -Parent $_.FullName
                            $appIdTagFile = Join-Path $sessFolder "sdk_app_id.txt"
                            $tagMatched = $true
                            if (Test-Path -LiteralPath $appIdTagFile) {
                                try {
                                    $tagVal = ([System.IO.File]::ReadAllText($appIdTagFile, [System.Text.Encoding]::ASCII)).Trim()
                                    if ($tagVal -and ($tagVal -ne $groupSdkAppId)) { $tagMatched = $false }
                                } catch {}
                            } elseif ($groupSdkAppId -eq "6626468") {
                                # Legacy untagged sdk_sessions belong to Global 2104267 unless tagged for VN 6626468
                                $tagMatched = $false
                            }
                            if ($tagMatched) {
                                $candPaths += $_.FullName
                            }
                        }
                    }
                }

                foreach ($cp in $candPaths) {
                    if (-not (Test-Path $cp)) { continue }
                    $rawB = [System.IO.File]::ReadAllBytes($cp)
                    if (-not $rawB -or $rawB.Length -lt 32) { continue }
                    $decJ = ConvertFrom-LimpcAcifBytes $rawB
                    if (-not $decJ) {
                        # Never overwrite an existing non-empty acif.dat if format is unrecognized
                        if ((-not $isExistingMode) -and (-not $skipSdkBackupRestore) -and (-not $bestBytes) -and $rawB.Length -gt 64) {
                            $bestBytes = $rawB
                        }
                        continue
                    }
                    $repInfo = Repair-LimpcSessionJson $decJ $boxDeviceId $reqEulaId $eulaVer
                    $evalJson = if ($repInfo -and $repInfo.Json) { $repInfo.Json } else { $decJ }
                    if ($isExistingMode) {
                        if ($skipSdkBackupRestore -or (-not $expNorm) -or (-not (Test-AcifJsonMatchesUsername $evalJson $expNorm $boundNorm))) {
                            continue
                        }
                    }
                    if ($repInfo -and $repInfo.HasToken) {
                        $bestHasToken = $true
                        if ($repInfo.Changed) {
                            $encB = ConvertTo-LimpcAcifBytes $repInfo.Json
                            $bestBytes = if ($encB) { $encB } else { $rawB }
                        }
                        else {
                            $bestBytes = $rawB
                        }
                        break
                    }
                    elseif ((-not $isExistingMode) -and (-not $bestBytes) -and $repInfo -and (-not $repInfo.Changed) -and ($decJ.IndexOf('\\"', [System.StringComparison]::Ordinal) -lt 0)) {
                        $bestBytes = $rawB
                    }
                }
            }

            $targetBytes = if ($bestBytes) { $bestBytes } else { $defaultBytes }
            foreach ($pd in $prodDirs) {
                if (-not (Test-Path $pd)) {
                    New-Item -ItemType Directory -Path $pd -Force | Out-Null
                }
                $dstAcif = Join-Path $pd "acif.dat"
                $writeIt = $true
                if (Test-Path $dstAcif) {
                    $curB = [System.IO.File]::ReadAllBytes($dstAcif)
                    if ($curB.Length -eq $targetBytes.Length -and ([System.Convert]::ToBase64String($curB) -eq [System.Convert]::ToBase64String($targetBytes))) {
                        $writeIt = $false
                    }
                    # Extra safety: never overwrite a valid matching session file for the ACTIVE SDK with a tokenless file
                    if ($writeIt -and (-not $forceCleanEulaOnly) -and (-not $bestHasToken) -and (-not $skipSdkBackupRestore) -and $curB.Length -gt 400) {
                        $curDec = ConvertFrom-LimpcAcifBytes $curB
                        if ($curDec -match '"app_uid"\s*:\s*[1-9]\d*') {
                            if ((-not $isExistingMode) -or ($expNorm -and (Test-AcifJsonMatchesUsername $curDec $expNorm $boundNorm))) {
                                $writeIt = $false
                            }
                        }
                    }
                }
                if ($writeIt) {
                    [System.IO.File]::WriteAllBytes($dstAcif, $targetBytes)
                }
            }
        }
        catch {}
    }

    & $syncAppAcifGroup @(
        (Join-Path $accDir "Profile\.limpc\6626468\prod"),
        (Join-Path $saveDir "limpc\6626468\prod")
    ) $eulaBytes6626 "gamota_gl_vietnamese" 0L ($activeSdkAppId -eq "6626468") "6626468" ($activeSdkAppId -ne "6626468")

    & $syncAppAcifGroup @(
        (Join-Path $accDir "Profile\.limpc\2104267\prod"),
        (Join-Path $saveDir "limpc\2104267\prod")
    ) $eulaBytes2104 "lilith_gl_en" 2022031101L ($activeSdkAppId -eq "2104267") "2104267" ($activeSdkAppId -ne "2104267")
}

function Clear-AccountLoginSession($accName) {
    $accDir = Join-Path $AccountsRoot $accName
    $saveDir = Join-Path $accDir "save"
    $profLim = Join-Path $accDir "Profile\.limpc"
    $profAli = Join-Path $accDir "Profile\AppData\Roaming\.alinetworkdiagnosis"
    $profLocLim = Join-Path $accDir "Profile\AppData\Local\limpc"
    $profLegou = Join-Path $accDir "Profile\LocalLow\LegouTech\Rise of Kingdoms"
    $saveLim = Join-Path $saveDir "limpc"
    $sdkRoot = Join-Path $saveDir "sdk_sessions"

    foreach ($wipeDir in @($profLim, $profAli, $profLocLim, $profLegou, $saveLim, $sdkRoot)) {
        if (Test-Path $wipeDir) { Remove-Item -Path $wipeDir -Recurse -Force -ErrorAction SilentlyContinue }
    }
    New-Item -ItemType Directory -Path $profLegou -Force -ErrorAction SilentlyContinue | Out-Null

    $keepSaveFiles = @{
        "rok_client_token.txt"                = $true
        "chf.dat"                             = $true
        "chfinfo.txt"                         = $true
        "sflist.ls"                           = $true
        "lc_operational.dat"                  = $true
        "operational.dat"                     = $true
        "operationalstreaming.lb"             = $true
        "operationalstreaming_bundle_dict.lb" = $true
        "shaderwarmupdata"                    = $true
        "fps_cap.txt"                         = $true
        "autociv.cfg"                         = $true
        "autoserver.cfg"                      = $true
        "autotut.on"                          = $true
    }
    if (Test-Path $saveDir) {
        Get-ChildItem -Path $saveDir -File -Force -ErrorAction SilentlyContinue | ForEach-Object {
            $nmLow = $_.Name.ToLowerInvariant()
            if ((-not $keepSaveFiles.ContainsKey($nmLow)) -and (-not ($nmLow.StartsWith("auto") -and $nmLow.EndsWith(".on")))) {
                Remove-Item -LiteralPath $_.FullName -Force -ErrorAction SilentlyContinue
            }
        }
    }
    if (Get-Command Clear-BoxAccountOpFlags -ErrorAction SilentlyContinue) {
        Clear-BoxAccountOpFlags $accName
    }

    $mailDir = Join-Path $saveDir "mailcache"
    if (Test-Path $mailDir) {
        Get-ChildItem -Path $mailDir -File -Force -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
    }

    $meta = Get-AccountMeta
    if ($meta.ContainsKey($accName)) {
        $entryClr = Ensure-AccountMetaEntry $meta $accName
        $entryClr.SelectedRoleId = ""
        $entryClr.SelectedServerId = ""
        $entryClr.Username = ""
        $entryClr.Password = ""
        $entryClr.BoundUsername = ""
        $entryClr.OnboardingMode = "GUEST"
        $entryClr.LoginStatus = ""
        $entryClr.LoginStatusReason = ""
        $entryClr.TasksPaused = $false
        $entryClr.SecondPasswordSet = $false
        $meta[$accName] = $entryClr
        Save-AccountMeta $meta
    }
    if ($script:AccountOpLogOffsets -and $script:AccountOpLogOffsets.ContainsKey($accName)) { [void]$script:AccountOpLogOffsets.Remove($accName) }
    if ($script:BoxReportCache) { [void]$script:BoxReportCache.Remove($accName) }
    if ($script:BoxStaticCache) { [void]$script:BoxStaticCache.Remove($accName) }
    if ($script:SdkReadmeCheckedStamp) { [void]$script:SdkReadmeCheckedStamp.Remove($accName) }
    if ($script:AutoTutSyncedByBox) { [void]$script:AutoTutSyncedByBox.Remove($accName) }
    if ($script:SessionLockedInRun) { [void]$script:SessionLockedInRun.Remove($accName) }
    if ($script:EulaCacheCheckedByBox) { [void]$script:EulaCacheCheckedByBox.Remove($accName) }
    if ($script:LimpcTokenCache) {
        foreach ($tk in @($script:LimpcTokenCache.Keys)) {
            if ($tk -eq $accName -or $tk.StartsWith("$accName|", [System.StringComparison]::OrdinalIgnoreCase)) {
                [void]$script:LimpcTokenCache.Remove($tk)
            }
        }
    }
    if ($script:LimpcStateCache) { [void]$script:LimpcStateCache.Remove($accName) }

    if ($env:ZIGP_TEST_MODE -ne "1") {
        $sbieStart = Find-SandboxieStart
        $boxName = $accName -replace '[^a-zA-Z0-9_]', '_'
        if ($sbieStart -and (Test-SandboxieBoxDefined $boxName)) {
            [void][RoKWin32]::RunProcessHidden($sbieStart, "/box:$boxName /terminate", 4000)
            [void][RoKWin32]::RunProcessHidden($sbieStart, "/box:$boxName delete_sandbox_silent", 5000)
        }
        try {
            $sbBoxPath = "C:\Sandbox\$env:USERNAME\$boxName"
            if (Test-Path $sbBoxPath) {
                Remove-Item -LiteralPath $sbBoxPath -Recurse -Force -ErrorAction SilentlyContinue
            }
        } catch {}
    }
    Ensure-BoxEulaAgreedCache $accName
}

function Reset-BoxToFreshGuestIdentity([string]$accName, [bool]$deferReload = $false) {
    if (-not $accName) { return $null }
    $running = Get-RunningAccountProcesses $true
    if ($running.ContainsKey($accName)) {
        Stop-Process -Id $running[$accName].PID -Force -ErrorAction SilentlyContinue
    }
    $meta = Get-AccountMeta
    $entry = Ensure-AccountMetaEntry $meta $accName
    $entry.Username = ""
    $entry.Password = ""
    $entry.BoundUsername = ""
    $entry.Phone = ""
    $entry.PhoneVerified = $false
    $entry.LastOtp = ""
    $entry.SelectedRoleId = ""
    $entry.SelectedServerId = ""
    $entry.OnboardingMode = "GUEST"
    $entry.LoginStatus = ""
    $entry.LoginStatusReason = ""
    $entry.TasksPaused = $false
    $entry.SecondPasswordSet = $false
    $entry.Idfa = New-AccountDeviceId
    $entry.Gid = New-AccountGid
    $entry.InstallId = New-AccountInstallId
    if ([int]$entry.StarterCivId -le 0) {
        $entry.StarterCivId = [int]$script:CreateAccountConfig.StarterCivId
    }
    $meta[$accName] = $entry
    Save-AccountMeta $meta

    if (Get-Command Clear-BoxPureManualMode -ErrorAction SilentlyContinue) {
        Clear-BoxPureManualMode $accName
    }
    if (Get-Command Disable-BoxAllPureManualAutomationFlags -ErrorAction SilentlyContinue) {
        Disable-BoxAllPureManualAutomationFlags $accName
    } else {
        if (Get-Command Disable-BoxDirectAutoClanSave -ErrorAction SilentlyContinue) { Disable-BoxDirectAutoClanSave $accName }
        if (Get-Command Disable-BoxDirectAutoEventSave -ErrorAction SilentlyContinue) { Disable-BoxDirectAutoEventSave $accName }
        if (Get-Command Disable-BoxDirectAutoRotateSave -ErrorAction SilentlyContinue) { Disable-BoxDirectAutoRotateSave $accName }
        if (Get-Command Disable-BoxDirectAutoTutorialSave -ErrorAction SilentlyContinue) { Disable-BoxDirectAutoTutorialSave $accName }
    }
    Clear-AccountLoginSession $accName
    if (Get-Command Clear-BoxAccountOpFlags -ErrorAction SilentlyContinue) {
        Clear-BoxAccountOpFlags $accName
    }
    Update-AccountLauncherBat $accName $entry
    Ensure-SandboxieBox $accName (Join-Path $AccountsRoot $accName) $deferReload
    Ensure-BoxEulaAgreedCache $accName
    try {
        [void](Enable-BoxDirectAutoTutorialSave $accName)
        $wantRotLaunch = [bool](($chkRotateChars -and $chkRotateChars.Checked) -or ($script:SysOptConfig -and $script:SysOptConfig.RotateCharacters))
        if ($wantRotLaunch) {
            [void](Enable-BoxDirectAutoRotateSave $accName)
        } else {
            Disable-BoxDirectAutoRotateSave $accName
        }
        if ((Test-IsBoxGuestAutoAccount $entry) -or ([int]$entry.StarterCivId -gt 0)) {
            [void](Enable-BoxAutoCivilizationSave $accName ([int]$entry.StarterCivId))
        }
        [void](Enable-BoxAutoServerSave $accName ([string]$entry.TargetKingdom) ([int]$entry.TargetZone))
    } catch {}
    if ($script:BoxReportCache) { [void]$script:BoxReportCache.Remove($accName) }
    if ($script:BoxStaticCache) { [void]$script:BoxStaticCache.Remove($accName) }
    return $entry
}

function Remove-CharacterFromBoxSave([string]$accName, [string]$roleId) {
    if (-not $accName -or $roleId -notmatch '^[1-9]\d+$') { return @{ Ok = $false; KeptCount = 0 } }
    $accDir = Join-Path $AccountsRoot $accName
    $saveDir = Join-Path $accDir "save"
    if (-not (Test-Path $saveDir)) { return @{ Ok = $false; KeptCount = 0 } }

    $rep = Get-RealBoxSaveReport $accName $accDir
    $delChar = $null
    $keepChars = @()
    foreach ($c in @($rep.Characters)) {
        if ([string]$c.RoleId -eq [string]$roleId) {
            $delChar = $c
        }
        else {
            $keepChars += $c
        }
    }
    $delUid = if ($delChar -and $delChar.OwnerAppUid) { [string]$delChar.OwnerAppUid } else { "" }

    Get-ChildItem -Path $saveDir -File -ErrorAction SilentlyContinue | Where-Object {
        $_.Name.Contains($roleId)
    } | ForEach-Object {
        Remove-Item -Path $_.FullName -Force -ErrorAction SilentlyContinue
    }

    Get-ChildItem -Path $saveDir -Filter "account_roles*.txt" -File -ErrorAction SilentlyContinue | ForEach-Object {
        try {
            $lines = @([System.IO.File]::ReadAllLines($_.FullName, [System.Text.Encoding]::UTF8))
            $keptL = @()
            foreach ($ln in $lines) {
                if (-not $ln.Trim().StartsWith("$roleId|")) { $keptL += $ln }
            }
            if ($keptL.Count -le 1) {
                Remove-Item -Path $_.FullName -Force -ErrorAction SilentlyContinue
            }
            elseif ($keptL.Count -ne $lines.Count) {
                [System.IO.File]::WriteAllLines($_.FullName, $keptL, (New-Object System.Text.UTF8Encoding($false)))
            }
        }
        catch {}
    }

    foreach ($auxFn in @("active_role.txt", "target_role.txt", "rok_char_snapshot.txt")) {
        $auxPath = Join-Path $saveDir $auxFn
        if (Test-Path $auxPath) {
            try {
                $rawAux = [System.IO.File]::ReadAllText($auxPath, [System.Text.Encoding]::UTF8)
                if ($rawAux.Contains($roleId)) {
                    Remove-Item -Path $auxPath -Force -ErrorAction SilentlyContinue
                }
            }
            catch {}
        }
    }

    $logFile = Join-Path $saveDir "log.txt"
    if (Test-Path $logFile) {
        Remove-Item -Path $logFile -Force -ErrorAction SilentlyContinue
    }

    $uidStillNeeded = $false
    if ($delUid) {
        foreach ($kc in $keepChars) {
            if ([string]$kc.OwnerAppUid -eq $delUid) { $uidStillNeeded = $true; break }
        }
    }

    $wipedActiveSdk = $false
    if ($delUid -and (-not $uidStillNeeded)) {
        $sessDel = Join-Path $saveDir ("sdk_sessions\" + $delUid)
        if (Test-Path $sessDel) {
            Remove-Item -Path $sessDel -Recurse -Force -ErrorAction SilentlyContinue
        }
        $arDel = Join-Path $saveDir ("account_roles_" + $delUid + ".txt")
        if (Test-Path $arDel) {
            Remove-Item -Path $arDel -Force -ErrorAction SilentlyContinue
        }
        if ([string]$rep.AppUid -eq $delUid) {
            $wipedActiveSdk = $true
            $profLim = Join-Path $accDir "Profile\.limpc"
            $saveLim = Join-Path $saveDir "limpc"
            if (Test-Path $profLim) { Remove-Item -Path $profLim -Recurse -Force -ErrorAction SilentlyContinue }
            if (Test-Path $saveLim) { Remove-Item -Path $saveLim -Recurse -Force -ErrorAction SilentlyContinue }
            foreach ($fn in @("LoginData", "playAppUid", "SwitchCharacter", "PRE_USER_REGION_AND_SERVER", "limpc.log", "limpc-prev.log", "account_roles.txt")) {
                $fp = Join-Path $saveDir $fn
                if (Test-Path $fp) { Remove-Item -Path $fp -Force -ErrorAction SilentlyContinue }
            }
            $sbieStart = Find-SandboxieStart
            if ($sbieStart) {
                $boxName = $accName -replace '[^a-zA-Z0-9_]', '_'
                if (Test-SandboxieBoxDefined $boxName) {
                    Start-Process -FilePath $sbieStart -ArgumentList "/box:$boxName /terminate" -WindowStyle Hidden -Wait -ErrorAction SilentlyContinue
                    Start-Process -FilePath $sbieStart -ArgumentList "/box:$boxName delete_sandbox_silent" -WindowStyle Hidden -Wait -ErrorAction SilentlyContinue
                }
            }
        }
    }
    else {
        foreach ($profLogs in @(
                (Join-Path $accDir "Profile\.limpc\prod95fa8d9f035da4e7f4ca8317b3e5\log"),
                (Join-Path $accDir "Profile\.limpc\prodf98f4160e6f3f744828e5b57dfa1\log")
            )) {
            if (Test-Path $profLogs) {
                Get-ChildItem -Path $profLogs -Filter "log-*.txt" -File -ErrorAction SilentlyContinue | ForEach-Object {
                    try {
                        $txt = [System.IO.File]::ReadAllText($_.FullName, [System.Text.Encoding]::UTF8)
                        if ($txt.Contains($roleId)) {
                            $fLines = @($txt -split "\r?\n" | Where-Object { -not $_.Contains($roleId) })
                            [System.IO.File]::WriteAllLines($_.FullName, $fLines, (New-Object System.Text.UTF8Encoding($false)))
                        }
                    }
                    catch {}
                }
            }
        }
    }

    $meta = Get-AccountMeta
    $entry = Ensure-AccountMetaEntry $meta $accName
    if ($keepChars.Count -gt 0) {
        $nextChar = $keepChars[0]
        $nextSrv = if ($nextChar.RawServerId) { [string]$nextChar.RawServerId } else { Convert-RoKKingdomCodeToRealServer ([string]$nextChar.Server) }
        $entry.SelectedRoleId = [string]$nextChar.RoleId
        $entry.SelectedServerId = $nextSrv
        $meta[$accName] = $entry
        Save-AccountMeta $meta
        if ($wipedActiveSdk -and $nextChar.OwnerAppUid) {
            [void](Restore-BoxSdkSession $accName ([string]$nextChar.OwnerAppUid))
        }
        [void](Set-BoxTargetCharacter $accName $nextChar "LOCKED")
    }
    else {
        $entry.SelectedRoleId = ""
        $entry.SelectedServerId = ""
        $meta[$accName] = $entry
        Save-AccountMeta $meta
    }

    [void]$script:BoxReportCache.Remove($accName)
    [void]$script:BoxStaticCache.Remove($accName)
    return @{
        Ok             = $true
        KeptCount      = $keepChars.Count
        WipedActiveSdk = $wipedActiveSdk
    }
}

function New-AccountFolder(
    $accName,
    $label,
    $username,
    $password,
    $copyBaseSession = $false,
    [bool]$batchDeferSync = $false,
    [string]$explicitProxy = "__AUTO__",
    [bool]$autoAssignProxy = $true,
    [string[]]$extraUsedProxies = @(),
    [bool]$roundRobinFallback = $false,
    [string]$gameVersion = ""
) {
    $effVer = if ($gameVersion -and $gameVersion.Trim()) {
        Normalize-RoKGameVersion $gameVersion
    } elseif ($script:CreateAccountConfig -and $script:CreateAccountConfig.GameVersion) {
        Normalize-RoKGameVersion ([string]$script:CreateAccountConfig.GameVersion)
    } else {
        "intl"
    }
    $targetGameDir = Get-RoKGameDirForVersion $effVer
    if (-not $targetGameDir -or (-not (Test-Path -LiteralPath $targetGameDir))) {
        Write-SandboxLogSafe $accName ((U "Kh\u00f4ng th\u1ec3 t\u1ea1o Box: ch\u01b0a c\u1ea5u h\u00ecnh th\u01b0 m\u1ee5c Game cho phi\u00ean b\u1ea3n [") + (Get-RoKGameVersionLabel $effVer $false) + "].")
        return $null
    }

    $accDir = Join-Path $AccountsRoot $accName
    $isBrandNewBox = (-not (Test-Path $accDir))
    if ($isBrandNewBox) {
        if ($env:ZIGP_TEST_MODE -ne "1") {
            $sbieStartNew = Find-SandboxieStart
            $boxNameNew = $accName -replace '[^a-zA-Z0-9_]', '_'
            $sbPathNew = "C:\Sandbox\$env:USERNAME\$boxNameNew"
            $runningNow = Get-RunningAccountProcesses $false
            $needsSbieCleanup = ($runningNow.ContainsKey($accName) -or (Test-Path $sbPathNew))
            if ($needsSbieCleanup -and $sbieStartNew -and (Test-SandboxieBoxDefined $boxNameNew $true)) {
                [void][RoKWin32]::RunProcessHidden($sbieStartNew, "/box:$boxNameNew /terminate", 4000)
                [void][RoKWin32]::RunProcessHidden($sbieStartNew, "/box:$boxNameNew delete_sandbox_silent", 5000)
            }
            try {
                if (Test-Path $sbPathNew) {
                    Remove-Item -Path $sbPathNew -Recurse -Force -ErrorAction SilentlyContinue
                }
            } catch {}
        }

        # Purge any stale metadata / caches for this Box name BEFORE creating the directory so old IDFA/GID/RoleID can never be inherited
        $metaPre = Get-AccountMeta
        if ($metaPre.ContainsKey($accName)) {
            [void]$metaPre.Remove($accName)
            if (-not $batchDeferSync) { Save-AccountMeta $metaPre }
        }
        if ($script:BoxReportCache) { [void]$script:BoxReportCache.Remove($accName) }
        if ($script:BoxStaticCache) { [void]$script:BoxStaticCache.Remove($accName) }
        if ($script:SdkReadmeCheckedStamp) { [void]$script:SdkReadmeCheckedStamp.Remove($accName) }
        if ($script:AutoTutSyncedByBox) { [void]$script:AutoTutSyncedByBox.Remove($accName) }
        if ($script:LimpcTokenCache) {
            foreach ($tk in @($script:LimpcTokenCache.Keys)) {
                if ($tk -eq $accName -or $tk.StartsWith("$accName|", [System.StringComparison]::OrdinalIgnoreCase)) {
                    [void]$script:LimpcTokenCache.Remove($tk)
                }
            }
        }
        if ($script:LimpcStateCache) { [void]$script:LimpcStateCache.Remove($accName) }

        New-Item -ItemType Directory -Path $accDir -Force | Out-Null
        $accSave = Join-Path $accDir "save"
        New-Item -ItemType Directory -Path $accSave -Force | Out-Null
        New-Item -ItemType Directory -Path (Join-Path $accSave "mailcache") -Force | Out-Null
        New-Item -ItemType Directory -Path (Join-Path $accDir "Profile\AppData\Roaming") -Force | Out-Null
        New-Item -ItemType Directory -Path (Join-Path $accDir "Profile\AppData\Local") -Force | Out-Null
        New-Item -ItemType Directory -Path (Join-Path $accDir "Profile\LocalLow\LegouTech\Rise of Kingdoms") -Force | Out-Null

        [void](Repair-AccountJunctions $accDir $effVer)
    }

    $meta = Get-AccountMeta
    $entry = Ensure-AccountMetaEntry $meta $accName
    if ($isBrandNewBox -or ($gameVersion -and $gameVersion.Trim())) {
        $entry.GameVersion = $effVer
    } elseif (-not $entry.GameVersion) {
        $entry.GameVersion = $effVer
    }
    if ($isBrandNewBox) {
        $entry.Idfa = New-AccountDeviceId
        $entry.Gid = New-AccountGid
        $entry.InstallId = New-AccountInstallId
        $entry.SelectedRoleId = ""
        $entry.SelectedServerId = ""
        $entry.BoundUsername = ""
        $entry.OnboardingMode = if ((-not [string]::IsNullOrWhiteSpace([string]$username)) -and (-not [string]::IsNullOrWhiteSpace([string]$password))) { "EXISTING" } else { "GUEST" }
        $entry.LoginStatus = if ($entry.OnboardingMode -eq "EXISTING") { "PENDING" } else { "" }
        $entry.LoginStatusReason = ""
        $entry.LastLoginUtc = ""
    }
    if ($label) { $entry.Label = $label }
    if ($username) { $entry.Username = $username }
    if ($password) { $entry.Password = $password }
    if ($explicitProxy -ne "__AUTO__") {
        $entry.Proxy = if ($explicitProxy) { $explicitProxy.Trim() } else { "" }
    } elseif (-not $entry.Proxy) {
        if ($autoAssignProxy) {
            $autoPx = Get-NextUnusedPoolProxy $meta $extraUsedProxies $roundRobinFallback
            if ($autoPx) { $entry.Proxy = $autoPx }
        }
    }
    $meta[$accName] = $entry
    if (-not $batchDeferSync) {
        Save-AccountMeta $meta
    }

    Update-AccountLauncherBat $accName $entry
    Ensure-SandboxieBox $accName $accDir $batchDeferSync
    Ensure-BoxEulaAgreedCache $accName
    try {
        if ($isBrandNewBox) {
            $oldRrCnt = Join-Path $ConfigRoot ("reroll_cnt_" + $accName + ".txt")
            if (Test-Path $oldRrCnt) { Remove-Item -LiteralPath $oldRrCnt -Force -ErrorAction SilentlyContinue }
        }
        [void](Enable-BoxDirectAutoTutorialSave $accName)
        if ($entry.OnboardingMode -ne "EXISTING" -or [int]$entry.StarterCivId -gt 0) {
            [void](Enable-BoxAutoCivilizationSave $accName ([int]$entry.StarterCivId))
        }
        if ($entry.OnboardingMode -ne "EXISTING" -or ([string]$entry.TargetKingdom)) {
            [void](Enable-BoxAutoServerSave $accName ([string]$entry.TargetKingdom) ([int]$entry.TargetZone))
        }
    } catch {}
    if ((-not $batchDeferSync) -and $entry.Proxy) {
        [void](Export-BoxesProxifierProfile (Join-Path $ConfigRoot "RoK_PerBox_Proxies.ppx"))
        [void](Export-BoxesProxiFyreConfig (Join-Path $ConfigRoot "app-config.json"))
    }
    return $accDir
}

function Remove-AccountFolderSafely($accName) {
    $running = Get-RunningAccountProcesses $true
    if ($running.ContainsKey($accName)) {
        Stop-Process -Id $running[$accName].PID -Force -ErrorAction SilentlyContinue
    }

    if ($env:ZIGP_TEST_MODE -ne "1") {
        $sbieStart = Find-SandboxieStart
        $boxName = $accName -replace '[^a-zA-Z0-9_]', '_'
        $sbBoxPath = "C:\Sandbox\$env:USERNAME\$boxName"
        if ($sbieStart -and ($running.ContainsKey($accName) -or (Test-Path $sbBoxPath)) -and (Test-SandboxieBoxDefined $boxName $true)) {
            [void][RoKWin32]::RunProcessHidden($sbieStart, "/box:$boxName /terminate", 4000)
            [void][RoKWin32]::RunProcessHidden($sbieStart, "/box:$boxName delete_sandbox_silent", 5000)
        }
        try {
            if (Test-Path $sbBoxPath) {
                Remove-Item -LiteralPath $sbBoxPath -Recurse -Force -ErrorAction SilentlyContinue
            }
        } catch {}
    }
    # Note: Keep [$boxName] definition intact in Sandboxie.ini (with Enabled=y and zero disk usage because
    # C:\Sandbox\...\boxName was wiped above). Clearing Enabled="" previously left orphaned disabled [$boxName]
    # headers in Sandboxie.ini that caused Start.exe "Invalid box name parameter" popups and 1,000+ SbieIni calls
    # whenever boxes were deleted and re-created in bulk!

    $accDir = Join-Path $AccountsRoot $accName
    if (Test-Path $accDir) {
        foreach ($topJp in @(
                (Join-Path $accDir "MASS_Data"),
                (Join-Path $accDir "save\CHF"),
                (Join-Path $accDir "save\SU"),
                (Join-Path $accDir "save\optional_dlc")
            )) {
            if (Test-Path $topJp) {
                [void][RoKWin32]::RemoveJunctionSilent($topJp)
            }
        }
        Get-ChildItem -Path $accDir -Force -ErrorAction SilentlyContinue | Where-Object {
            $_.Attributes -band [System.IO.FileAttributes]::ReparsePoint
        } | ForEach-Object {
            [void][RoKWin32]::RemoveJunctionSilent($_.FullName)
        }
        Remove-Item -Path $accDir -Recurse -Force -ErrorAction SilentlyContinue
    }

    if ($script:BoxReportCache) { [void]$script:BoxReportCache.Remove($accName) }
    if ($script:BoxStaticCache) { [void]$script:BoxStaticCache.Remove($accName) }
    if ($script:SdkReadmeCheckedStamp) { [void]$script:SdkReadmeCheckedStamp.Remove($accName) }
    if ($script:AutoTutSyncedByBox) { [void]$script:AutoTutSyncedByBox.Remove($accName) }
    if ($script:SessionLockedInRun) { [void]$script:SessionLockedInRun.Remove($accName) }
    if ($script:EulaCacheCheckedByBox) { [void]$script:EulaCacheCheckedByBox.Remove($accName) }

    $meta = Get-AccountMeta
    if ($meta.ContainsKey($accName)) {
        [void]$meta.Remove($accName)
        Save-AccountMeta $meta
    }
}

function Get-RunningAccountProcesses([bool]$forceRefresh = $false) {
    $nowUtc = [DateTime]::UtcNow
    $snap = [RoKAsyncEngine]::GetSnapshot()
    if ($null -eq $snap -or $snap.CapturedUtc -eq [DateTime]::MinValue) {
        $snap = [RoKAsyncEngine]::RefreshNowSync()
    }
    elseif ($forceRefresh -and ($nowUtc - $snap.CapturedUtc).TotalMilliseconds -ge 350) {
        [RoKAsyncEngine]::RequestRefresh()
    }
    $map = @{}
    if ($null -ne $snap -and $null -ne $snap.Boxes) {
        foreach ($kv in $snap.Boxes.GetEnumerator()) {
            $bi = $kv.Value
            $map[$kv.Key] = @{
                PID            = $bi.PID
                Handle         = $bi.Handle
                RamMB          = $bi.RamMB
                StartTimeLocal = $bi.StartTimeLocal
                Proc           = $null
            }
        }
    }
    $script:RunningProcsCache = $map
    $script:RunningProcsTime = $nowUtc
    return $map
}

$script:LastLsDatAdminPromptStampByPath = @{}
$script:LastVerifiedLsDatStampByPath    = @{}
$script:LsDatSyncRanInSession            = $false

function Get-LsDatStampSidecarPath {
    if (-not $ConfigRoot) { return "" }
    return (Join-Path $ConfigRoot "ls_patch_stamps.json")
}

function Clear-LsDatVerifyStampCache {
    if ($script:LastVerifiedLsDatStampByPath) { $script:LastVerifiedLsDatStampByPath.Clear() }
    $script:LsDatSyncRanInSession = $false
    $scPath = Get-LsDatStampSidecarPath
    if ($scPath -and [System.IO.File]::Exists($scPath)) {
        try { Remove-Item -LiteralPath $scPath -Force -ErrorAction SilentlyContinue } catch {}
    }
}

function Get-KnownEditionCleanLsMd5s([string]$editionKey) {
    if ($editionKey -eq "vn") {
        return @("a8fcfeab3552fc032d90a7f8e9a4f2d8", "11fda52ca31de20c5c44392bd33aee7f", "5405e5f833f0a5b5bb3171b9f7b6a4ab")
    }
    return @("03ac32c4505f10e215630f4949fa7662")
}

function Read-PatchBundleForEdition([string]$bundleZipPath, [string]$editionKey) {
    $res = @{
        Prefix            = ""
        AllowedSourceMd5s = (New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase))
        Entries           = (New-Object 'System.Collections.Generic.Dictionary[string, byte[]]' ([System.StringComparer]::Ordinal))
        UsedManifest      = $false
    }
    if (-not $bundleZipPath -or (-not [System.IO.File]::Exists($bundleZipPath))) { return $res }

    $zb = [System.IO.Compression.ZipFile]::OpenRead($bundleZipPath)
    try {
        $manifestEnt = $zb.GetEntry("_manifest.json")
        if ($null -ne $manifestEnt) {
            $res.UsedManifest = $true
            $msM = New-Object System.IO.MemoryStream
            $sM = $manifestEnt.Open()
            try { $sM.CopyTo($msM) } finally { $sM.Dispose() }
            $manifestTxt = [System.Text.Encoding]::UTF8.GetString($msM.ToArray())
            $msM.Dispose()
            $mObj = $manifestTxt | ConvertFrom-Json
            if ($mObj -and $mObj.editions) {
                $edProp = $mObj.editions.PSObject.Properties[$editionKey]
                if ($null -ne $edProp -and $null -ne $edProp.Value) {
                    $edObj = $edProp.Value
                    if ($edObj.prefix) {
                        $pfx = [string]$edObj.prefix
                        if ($pfx -and (-not $pfx.EndsWith("/"))) { $pfx += "/" }
                        $res.Prefix = $pfx
                    }
                    if ($edObj.source_md5s) {
                        foreach ($sm in @($edObj.source_md5s)) {
                            $sc = ([string]$sm).Trim().ToLowerInvariant()
                            if ($sc) { [void]$res.AllowedSourceMd5s.Add($sc) }
                        }
                    }
                }
            }
            if (-not $res.Prefix) { $res.Prefix = "$editionKey/" }
            foreach ($knownM in (Get-KnownEditionCleanLsMd5s $editionKey)) {
                [void]$res.AllowedSourceMd5s.Add($knownM)
            }
            foreach ($be in $zb.Entries) {
                if ([string]::IsNullOrEmpty($be.Name)) { continue }
                if ($be.FullName.StartsWith($res.Prefix, [System.StringComparison]::OrdinalIgnoreCase)) {
                    $relName = $be.FullName.Substring($res.Prefix.Length)
                    if ($relName -and (-not $relName.StartsWith("_"))) {
                        $ms = New-Object System.IO.MemoryStream
                        $s = $be.Open()
                        try { $s.CopyTo($ms) } finally { $s.Dispose() }
                        $res.Entries[$relName] = $ms.ToArray()
                        $ms.Dispose()
                    }
                }
            }
            return $res
        }

        # No _manifest.json: check if edition-prefixed entries exist, else legacy flat bundle fallback
        $edPfx = "$editionKey/"
        $hasPrefixed = $false
        foreach ($be in $zb.Entries) {
            if ($be.FullName.StartsWith("global/", [System.StringComparison]::OrdinalIgnoreCase) -or
                $be.FullName.StartsWith("vn/", [System.StringComparison]::OrdinalIgnoreCase)) {
                $hasPrefixed = $true
                break
            }
        }
        foreach ($be in $zb.Entries) {
            if ([string]::IsNullOrEmpty($be.Name)) { continue }
            if ($be.FullName -eq "_source_ls_md5.txt") {
                $ms = New-Object System.IO.MemoryStream
                $s = $be.Open()
                try { $s.CopyTo($ms) } finally { $s.Dispose() }
                $mSingle = ([System.Text.Encoding]::ASCII.GetString($ms.ToArray())).Trim().ToLowerInvariant()
                $ms.Dispose()
                if ($mSingle) { [void]$res.AllowedSourceMd5s.Add($mSingle) }
            }
            elseif ($be.FullName -eq "_source_ls_md5s.txt") {
                $ms = New-Object System.IO.MemoryStream
                $s = $be.Open()
                try { $s.CopyTo($ms) } finally { $s.Dispose() }
                $mMulti = [System.Text.Encoding]::ASCII.GetString($ms.ToArray())
                $ms.Dispose()
                foreach ($tok in ($mMulti -split '[\r\n,;|\s]+')) {
                    $tClean = $tok.Trim().ToLowerInvariant()
                    if ($tClean) { [void]$res.AllowedSourceMd5s.Add($tClean) }
                }
            }
            elseif ($hasPrefixed) {
                if ($be.FullName.StartsWith($edPfx, [System.StringComparison]::OrdinalIgnoreCase)) {
                    $rel = $be.FullName.Substring($edPfx.Length)
                    if ($rel -and (-not $rel.StartsWith("_"))) {
                        $ms = New-Object System.IO.MemoryStream
                        $s = $be.Open()
                        try { $s.CopyTo($ms) } finally { $s.Dispose() }
                        $res.Entries[$rel] = $ms.ToArray()
                        $ms.Dispose()
                    }
                }
            }
            elseif (-not $be.FullName.StartsWith("_")) {
                $ms = New-Object System.IO.MemoryStream
                $s = $be.Open()
                try { $s.CopyTo($ms) } finally { $s.Dispose() }
                $res.Entries[$be.FullName] = $ms.ToArray()
                $ms.Dispose()
            }
        }
        if ($res.AllowedSourceMd5s.Contains("03ac32c4505f10e215630f4949fa7662") -and $editionKey -eq "vn") {
            [void]$res.AllowedSourceMd5s.Add("5405e5f833f0a5b5bb3171b9f7b6a4ab")
        }
        if ($hasPrefixed) {
            foreach ($knownM in (Get-KnownEditionCleanLsMd5s $editionKey)) {
                [void]$res.AllowedSourceMd5s.Add($knownM)
            }
        }
    }
    finally {
        $zb.Dispose()
    }
    return $res
}

function Test-ValidZipFileHeaderAndTail([string]$filePath) {
    if (-not $filePath -or (-not [System.IO.File]::Exists($filePath))) { return $false }
    try {
        $fs = [System.IO.File]::Open($filePath, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
        try {
            if ($fs.Length -lt 35000000L) { return $false }
            $hdr = New-Object byte[] 4
            if ($fs.Read($hdr, 0, 4) -lt 4) { return $false }
            if ($hdr[0] -ne 0x50 -or $hdr[1] -ne 0x4B -or $hdr[2] -ne 0x03 -or $hdr[3] -ne 0x04) { return $false }
            $tailLen = [int][Math]::Min(1024L, $fs.Length)
            [void]$fs.Seek(-$tailLen, [System.IO.SeekOrigin]::End)
            $tail = New-Object byte[] $tailLen
            $rTail = $fs.Read($tail, 0, $tailLen)
            for ($i = $rTail - 22; $i -ge 0; $i--) {
                if ($tail[$i] -eq 0x50 -and $tail[$i + 1] -eq 0x4B -and $tail[$i + 2] -eq 0x05 -and $tail[$i + 3] -eq 0x06) {
                    $totalEntries = [BitConverter]::ToUInt16($tail, $i + 10)
                    return ($totalEntries -ge 9000)
                }
            }
            return $false
        }
        finally {
            $fs.Dispose()
        }
    }
    catch {
        return $false
    }
}

function Repair-CorruptedOfficialLsDat([string]$lsPath) {
    if (-not $lsPath) { return $false }
    try {
        $runningMass = @(Get-Process -Name "MASS" -ErrorAction SilentlyContinue)
        if ($runningMass.Count -gt 0) { return $false }
        $bakLocal = $lsPath + ".bak"
        if ((Test-Path $bakLocal) -and (Test-ValidZipFileHeaderAndTail $bakLocal)) {
            [System.IO.File]::Copy($bakLocal, $lsPath, $true)
            $script:LastVerifiedLsDatStampByPath[$lsPath] = ""
            Write-AppLog "SYSTEM" (U "\u0110\u00e3 kh\u00f4i ph\u1ee5c ngay ls.dat nguy\u00ean b\u1ea3n t\u1eeb b\u1ea3n sao l\u01b0u ls.dat.bak!")
            return $true
        }
        $saDirChk = Split-Path -Parent $lsPath
        $mdDirChk = if ($saDirChk) { Split-Path -Parent $saDirChk } else { "" }
        $gameDirChk = if ($mdDirChk) { Split-Path -Parent $mdDirChk } else { "" }
        if ($gameDirChk -and ((Get-DetectedRoKFolderVersion $gameDirChk) -eq "vn")) {
            Write-AppLog "SYSTEM" (U "Kh\u00f4ng th\u1ec3 t\u1ea3i kh\u00f4i ph\u1ee5c ls.dat b\u1ea3n Vi\u1ec7t Nam t\u1eeb CDN Qu\u1ed1c t\u1ebf (thi\u1ebfu ls.dat.bak).")
            return $false
        }
        Write-AppLog "SYSTEM" (U "Ph\u00e1t hi\u1ec7n file ls.dat b\u1ecb l\u1ed7i sau khi c\u1eadp nh\u1eadt Game -> \u0110ang t\u1ef1 \u0111\u1ed9ng t\u1ea3i b\u1ea3n s\u1ea1ch t\u1eeb CDN ch\u00ednh th\u1ee9c Lilith...")
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $wc = New-Object System.Net.WebClient
        $wc.Headers.Add("User-Agent", "libcurl-agent/1.0")
        $dirJson = $wc.DownloadString("https://rocdirglobal.lilithgame.com/get/urls?key=WIN10_") | ConvertFrom-Json
        $cdnBase = ""
        foreach ($u in @($dirJson.DlcAddr)) {
            if ($u -and ([string]$u).StartsWith("https://")) { $cdnBase = [string]$u; break }
        }
        if (-not $cdnBase -and $dirJson.DlcAddr -and $dirJson.DlcAddr.Count -gt 0) {
            $cdnBase = [string]$dirJson.DlcAddr[0]
        }
        if (-not $cdnBase) { return $false }
        if (-not $cdnBase.EndsWith("/")) { $cdnBase += "/" }
        $tmpDl = Join-Path $ConfigRoot "ls_cdn_repair.dat"
        if (Test-Path $tmpDl) { Remove-Item -LiteralPath $tmpDl -Force -ErrorAction SilentlyContinue }
        $wc.DownloadFile($cdnBase + "MASS_Data/StreamingAssets/ls.dat", $tmpDl)
        if (-not (Test-ValidZipFileHeaderAndTail $tmpDl)) {
            Remove-Item -LiteralPath $tmpDl -Force -ErrorAction SilentlyContinue
            return $false
        }
        try {
            [System.IO.File]::Copy($tmpDl, $lsPath, $true)
            try { [System.IO.File]::Copy($tmpDl, ($lsPath + ".bak"), $true) } catch {}
        }
        catch {
            $saDir = Split-Path -Parent $lsPath
            $cmdArgs = "/c icacls `"$saDir`" /grant `"${env:USERNAME}:(OI)(CI)M`" /T /C /Q >nul 2>&1 & copy /Y `"$tmpDl`" `"$lsPath`" >nul 2>&1 & copy /Y `"$tmpDl`" `"$lsPath.bak`" >nul 2>&1"
            Start-Process -FilePath "cmd.exe" -ArgumentList $cmdArgs -Verb RunAs -WindowStyle Hidden -Wait -ErrorAction Stop
        }
        Remove-Item -LiteralPath $tmpDl -Force -ErrorAction SilentlyContinue
        $script:LastVerifiedLsDatStampByPath[$lsPath] = ""
        Write-AppLog "SYSTEM" (U "\u0110\u00e3 kh\u00f4i ph\u1ee5c th\u00e0nh c\u00f4ng ls.dat nguy\u00ean b\u1ea3n t\u1eeb CDN Lilith!")
        return $true
    }
    catch {
        return $false
    }
}

function Get-ExpectedClientLsDatMd5([string]$gameDir, [string[]]$knownCleanMd5s = @()) {
    if (-not $gameDir) { return "" }
    $vmFile = Join-Path $gameDir "version_map.txt"
    if ([System.IO.File]::Exists($vmFile)) {
        try {
            $rawVm = [System.IO.File]::ReadAllText($vmFile, [System.Text.Encoding]::UTF8)
            if ($rawVm -match '"MASS_Data/StreamingAssets/ls\.dat"\s*:\s*\{[^}]*"md5"\s*:\s*"([0-9a-fA-F]{32})"') {
                return $matches[1].ToLowerInvariant()
            }
        } catch {}
    }

    # Fallback when version_map.txt is absent (as in VN): verify ls.dat.bak (or clean ls.dat) against known edition clean MD5s
    $detVer = Get-DetectedRoKFolderVersion $gameDir
    $edKey = if ($detVer -eq "vn") { "vn" } else { "global" }
    $knownSet = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
    if ($knownCleanMd5s -and $knownCleanMd5s.Count -gt 0) {
        foreach ($km in $knownCleanMd5s) {
            $kc = ([string]$km).Trim().ToLowerInvariant()
            if ($kc) { [void]$knownSet.Add($kc) }
        }
    } else {
        foreach ($km in (Get-KnownEditionCleanLsMd5s $edKey)) {
            [void]$knownSet.Add($km)
        }
        if ($PatchBundleFile -and [System.IO.File]::Exists($PatchBundleFile)) {
            try {
                $zbM = [System.IO.Compression.ZipFile]::OpenRead($PatchBundleFile)
                try {
                    $mEnt = $zbM.GetEntry("_manifest.json")
                    if ($null -ne $mEnt) {
                        $ms = New-Object System.IO.MemoryStream
                        $s = $mEnt.Open()
                        try { $s.CopyTo($ms) } finally { $s.Dispose() }
                        $mObj = ([System.Text.Encoding]::UTF8.GetString($ms.ToArray())) | ConvertFrom-Json
                        $ms.Dispose()
                        $edProp = if ($mObj -and $mObj.editions) { $mObj.editions.PSObject.Properties[$edKey] } else { $null }
                        if ($null -ne $edProp -and $edProp.Value -and $edProp.Value.source_md5s) {
                            foreach ($sm in @($edProp.Value.source_md5s)) {
                                $sc = ([string]$sm).Trim().ToLowerInvariant()
                                if ($sc) { [void]$knownSet.Add($sc) }
                            }
                        }
                    }
                } finally {
                    $zbM.Dispose()
                }
            } catch {}
        }
    }

    $lsPath = Join-Path $gameDir "MASS_Data\StreamingAssets\ls.dat"
    $bakPath = $lsPath + ".bak"
    if ([System.IO.File]::Exists($bakPath) -and (Test-ValidZipFileHeaderAndTail $bakPath)) {
        $bakMd5 = [RoKAsyncEngine]::ComputeMd5Hex($bakPath)
        if ($bakMd5 -and $knownSet.Contains($bakMd5)) {
            return $bakMd5
        }
    }
    if ([System.IO.File]::Exists($lsPath) -and (Test-ValidZipFileHeaderAndTail $lsPath)) {
        $lsMd5 = [RoKAsyncEngine]::ComputeMd5Hex($lsPath)
        if ($lsMd5 -and $knownSet.Contains($lsMd5)) {
            return $lsMd5
        }
    }
    return ""
}

function Sync-PendingLsDatPatch([string]$targetGameDir = "") {
    $dirsToSync = New-Object System.Collections.Generic.List[string]
    $seenSyncDirs = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
    if ($targetGameDir) {
        if ([System.IO.Directory]::Exists($targetGameDir)) {
            $normT = $targetGameDir.TrimEnd('\')
            if ($seenSyncDirs.Add($normT)) { [void]$dirsToSync.Add($normT) }
        }
    } else {
        if ((-not $Global:IntlGameDir -or (-not [System.IO.Directory]::Exists($Global:IntlGameDir))) -and
            (-not $Global:VnGameDir -or (-not [System.IO.Directory]::Exists($Global:VnGameDir)))) {
            [void](Resolve-AllRoKGameFolders $false)
        }
        foreach ($candDir in @($Global:IntlGameDir, $Global:VnGameDir, $BaseGameDir)) {
            if ($candDir -and [System.IO.Directory]::Exists($candDir)) {
                $normC = $candDir.TrimEnd('\')
                if ($seenSyncDirs.Add($normC)) { [void]$dirsToSync.Add($normC) }
            }
        }
    }
    if ($dirsToSync.Count -eq 0) { return $true }

    $sidecarPath = Get-LsDatStampSidecarPath
    if ($script:LsDatSyncRanInSession -and $script:LastVerifiedLsDatStampByPath.Count -eq 0 -and $sidecarPath -and [System.IO.File]::Exists($sidecarPath)) {
        try { Remove-Item -LiteralPath $sidecarPath -Force -ErrorAction SilentlyContinue } catch {}
    }
    $script:LsDatSyncRanInSession = $true

    $diskStamps = @{}
    if ($sidecarPath -and [System.IO.File]::Exists($sidecarPath)) {
        try {
            $rawSc = [System.IO.File]::ReadAllText($sidecarPath, [System.Text.Encoding]::UTF8)
            if ($rawSc -and $rawSc.Trim().Length -gt 2) {
                $scObj = $rawSc | ConvertFrom-Json
                foreach ($p in $scObj.PSObject.Properties) {
                    $diskStamps[$p.Name] = [string]$p.Value
                }
            }
        } catch {}
    }
    $diskStampsDirty = $false
    $bundleSha = ""
    $bundleDataByEdition = @{}

    $allOk = $true
    foreach ($gDir in $dirsToSync) {
        $lsPath = Join-Path $gDir "MASS_Data\StreamingAssets\ls.dat"
        $newLs = $lsPath + ".new"
        if ([System.IO.File]::Exists($newLs)) {
            if (-not (Test-ValidZipFileHeaderAndTail $newLs)) {
                Remove-Item -Path $newLs -Force -ErrorAction SilentlyContinue
            }
            else {
                try {
                    [System.IO.File]::Copy($newLs, $lsPath, $true)
                    Remove-Item -Path $newLs -Force -ErrorAction SilentlyContinue
                    $script:LastVerifiedLsDatStampByPath[$lsPath] = ""
                }
                catch {
                    $allOk = $false
                    continue
                }
            }
        }

        if ([System.IO.File]::Exists($lsPath) -and (-not (Test-ValidZipFileHeaderAndTail $lsPath))) {
            [void](Repair-CorruptedOfficialLsDat $lsPath)
        }

        # Zero-Python Self-Patching: Verify ls.dat against dual-edition tools\patch_bundle\ls_patch_bundle.zip
        if ($PatchBundleFile -and [System.IO.File]::Exists($PatchBundleFile) -and [System.IO.File]::Exists($lsPath)) {
            $lsStampNow = ""
            try {
                $detVer = Get-DetectedRoKFolderVersion $gDir
                $edKey = if ($detVer -eq "vn") { "vn" } else { "global" }
                $lsStampNow = [RoKWin32]::GetFileStampFast($lsPath) + "|" + [RoKWin32]::GetFileStampFast($PatchBundleFile) + "|" + $edKey
                if ($script:LastVerifiedLsDatStampByPath.ContainsKey($lsPath) -and $script:LastVerifiedLsDatStampByPath[$lsPath] -eq $lsStampNow) {
                    continue
                }
                if (-not $bundleSha) {
                    $bundleSha = [RoKAsyncEngine]::ComputeSha256Hex($PatchBundleFile)
                }
                $diskStampFull = "$lsStampNow|$bundleSha"
                if ($diskStamps.ContainsKey($lsPath) -and $diskStamps[$lsPath] -eq $diskStampFull) {
                    $script:LastVerifiedLsDatStampByPath[$lsPath] = $lsStampNow
                    continue
                }
                if (-not (Test-ValidZipFileHeaderAndTail $lsPath)) {
                    $script:LastVerifiedLsDatStampByPath[$lsPath] = $lsStampNow
                    continue
                }

                if (-not $bundleDataByEdition.ContainsKey($edKey)) {
                    $bundleDataByEdition[$edKey] = Read-PatchBundleForEdition $PatchBundleFile $edKey
                }
                $edBundle = $bundleDataByEdition[$edKey]
                $allowedSourceMd5s = $edBundle.AllowedSourceMd5s
                $bundleDict = $edBundle.Entries

                $expectedClientLsMd5 = Get-ExpectedClientLsDatMd5 $gDir @($allowedSourceMd5s)
                if ($allowedSourceMd5s.Count -gt 0 -and $expectedClientLsMd5 -and (-not $allowedSourceMd5s.Contains($expectedClientLsMd5))) {
                    # Client updated to a newer version than ls_patch_bundle.zip -> keep clean official ls.dat so game never crashes!
                    $script:LastVerifiedLsDatStampByPath[$lsPath] = $lsStampNow
                    $diskStamps[$lsPath] = $diskStampFull
                    $diskStampsDirty = $true
                    continue
                }

                if ($bundleDict.Count -gt 0) {
                    $bakPath = $lsPath + ".bak"
                    $hasCleanBak = $false
                    if ([System.IO.File]::Exists($bakPath) -and (Test-ValidZipFileHeaderAndTail $bakPath)) {
                        $bakMd5 = [RoKAsyncEngine]::ComputeMd5Hex($bakPath)
                        if ($allowedSourceMd5s.Count -eq 0 -or $allowedSourceMd5s.Contains($bakMd5)) {
                            $hasCleanBak = $true
                        }
                    }

                    if (-not $hasCleanBak) {
                        $curLsMd5 = [RoKAsyncEngine]::ComputeMd5Hex($lsPath)
                        $lsIsClean = ($allowedSourceMd5s.Count -eq 0) -or ($curLsMd5 -and $allowedSourceMd5s.Contains($curLsMd5))
                        if (-not $lsIsClean) {
                            Write-SandboxLogSafe "SYSTEM" ("[LS_PATCH] Blocked ls.dat patch: missing valid .bak and ls.dat MD5 (" + $curLsMd5 + ") does not match edition=" + $edKey + " -> " + $lsPath)
                            $allOk = $false
                            continue
                        }
                        try {
                            [System.IO.File]::Copy($lsPath, $bakPath, $true)
                            if (Test-ValidZipFileHeaderAndTail $bakPath) {
                                $bakMd5New = [RoKAsyncEngine]::ComputeMd5Hex($bakPath)
                                if ($allowedSourceMd5s.Count -eq 0 -or $allowedSourceMd5s.Contains($bakMd5New)) {
                                    $hasCleanBak = $true
                                }
                            }
                        } catch {}
                    }

                    $inspectCode = [RoKAsyncEngine]::InspectLsDatNeedsPatchOrHeal($lsPath, $(if ($hasCleanBak) { $bakPath } else { "" }), $bundleDict)
                    if ($inspectCode -eq 0) {
                        $script:LastVerifiedLsDatStampByPath[$lsPath] = $lsStampNow
                        $diskStamps[$lsPath] = $diskStampFull
                        $diskStampsDirty = $true
                        continue
                    }

                    if ($inspectCode -eq 1) {
                        # Do NOT attempt to overwrite ls.dat while any MASS.exe is currently running (file is locked by Unity!)
                        $runningMass = @(Get-Process -Name "MASS" -ErrorAction SilentlyContinue)
                        if ($runningMass.Count -gt 0) {
                            $allOk = $false
                            continue
                        }

                        $sourceZipForPatch = if ($hasCleanBak) { $bakPath } else { $lsPath }
                        $tmpZip = Join-Path $ConfigRoot ("ls_patched_tmp_" + $edKey + ".dat")
                        if (-not [RoKAsyncEngine]::BuildPatchedLsDatZip($sourceZipForPatch, $tmpZip, $bundleDict)) {
                            $allOk = $false
                            continue
                        }

                        try {
                            [System.IO.File]::Copy($tmpZip, $lsPath, $true)
                            Remove-Item -Path $tmpZip -Force -ErrorAction SilentlyContinue
                            $newStamp = [RoKWin32]::GetFileStampFast($lsPath) + "|" + [RoKWin32]::GetFileStampFast($PatchBundleFile) + "|" + $edKey
                            $script:LastVerifiedLsDatStampByPath[$lsPath] = $newStamp
                            $diskStamps[$lsPath] = "$newStamp|$bundleSha"
                            $diskStampsDirty = $true
                        }
                        catch {
                            $curLsStamp = "$((Get-Item $lsPath).Length)|$((Get-Item $PatchBundleFile).Length)"
                            if ($script:LastLsDatAdminPromptStampByPath.ContainsKey($lsPath) -and $script:LastLsDatAdminPromptStampByPath[$lsPath] -eq $curLsStamp) {
                                Remove-Item -Path $tmpZip -Force -ErrorAction SilentlyContinue
                                $script:LastVerifiedLsDatStampByPath[$lsPath] = $lsStampNow
                                $allOk = $false
                                continue
                            }
                            $script:LastLsDatAdminPromptStampByPath[$lsPath] = $curLsStamp
                            try {
                                # Grant current user Modify permission on StreamingAssets once so future updates never ask UAC again
                                $saDir = Split-Path -Parent $lsPath
                                $bakCreateArg = if (-not $hasCleanBak -and -not [System.IO.File]::Exists($bakPath)) { "if not exist `"$bakPath`" copy /Y `"$lsPath`" `"$bakPath`" >nul 2>&1 & " } else { "" }
                                $cmdArgs = "/c icacls `"$saDir`" /grant `"${env:USERNAME}:(OI)(CI)M`" /T /C /Q >nul 2>&1 & " + $bakCreateArg + "copy /Y `"$tmpZip`" `"$lsPath`" >nul 2>&1"
                                $uacProc = Start-Process -FilePath "cmd.exe" -ArgumentList $cmdArgs -Verb RunAs -WindowStyle Hidden -Wait -PassThru -ErrorAction Stop
                                Remove-Item -Path $tmpZip -Force -ErrorAction SilentlyContinue
                                $bakChkPath = if ($hasCleanBak) { $bakPath } elseif ([System.IO.File]::Exists($bakPath) -and (Test-ValidZipFileHeaderAndTail $bakPath)) { $bakPath } else { "" }
                                $postCode = if ($uacProc -and $uacProc.ExitCode -eq 0) { [RoKAsyncEngine]::InspectLsDatNeedsPatchOrHeal($lsPath, $bakChkPath, $bundleDict) } else { -1 }
                                if ($postCode -eq 0) {
                                    $newStamp = [RoKWin32]::GetFileStampFast($lsPath) + "|" + [RoKWin32]::GetFileStampFast($PatchBundleFile) + "|" + $edKey
                                    $script:LastVerifiedLsDatStampByPath[$lsPath] = $newStamp
                                    $diskStamps[$lsPath] = "$newStamp|$bundleSha"
                                    $diskStampsDirty = $true
                                } else {
                                    $allOk = $false
                                    continue
                                }
                            }
                            catch {
                                try { [System.IO.File]::Copy($tmpZip, $newLs, $true) } catch {}
                                Remove-Item -Path $tmpZip -Force -ErrorAction SilentlyContinue
                                $allOk = $false
                                continue
                            }
                        }
                    }
                }
            }
            catch {
                if ($lsStampNow) { $script:LastVerifiedLsDatStampByPath[$lsPath] = $lsStampNow }
            }
        }
    }
    if ($diskStampsDirty -and $sidecarPath) {
        try {
            $parentSc = Split-Path -Parent $sidecarPath
            if ($parentSc -and (-not [System.IO.Directory]::Exists($parentSc))) {
                New-Item -ItemType Directory -Path $parentSc -Force | Out-Null
            }
            $scJson = $diskStamps | ConvertTo-Json -Depth 3
            [System.IO.File]::WriteAllText($sidecarPath, $scJson, (New-Object System.Text.UTF8Encoding($false)))
        } catch {}
    }
    return $allOk
}

function Test-HasPendingLsDatPatch([string]$targetGameDir = "") {
    $dirs = @()
    if ($targetGameDir) {
        $dirs += $targetGameDir
    } else {
        $dirs = @($Global:IntlGameDir, $Global:VnGameDir, $BaseGameDir) | Where-Object { $_ } | Select-Object -Unique
    }
    foreach ($gd in $dirs) {
        if ($gd -and (Test-Path -LiteralPath $gd)) {
            $newLs = Join-Path $gd "MASS_Data\StreamingAssets\ls.dat.new"
            if (Test-Path -LiteralPath $newLs) { return $true }
        }
    }
    return $false
}

function Backup-BoxSdkSession([string]$accName, [string]$appUid) {
    if (-not $accName -or $appUid -notmatch '^[1-9]\d+$') { return $false }
    $accDir = Join-Path $AccountsRoot $accName
    $saveDir = Join-Path $accDir "save"
    if (-not (Test-Path $saveDir)) { return $false }

    $sdkInfo = Get-BoxSdkIds $accName
    $sdkAppId = $sdkInfo.AppId
    $srcAcif = ""
    $bestAcifTicks = -1L
    foreach ($candAcif in @(
            (Join-Path $accDir "Profile\.limpc\$sdkAppId\prod\acif.dat"),
            (Join-Path $saveDir "limpc\$sdkAppId\prod\acif.dat")
        )) {
        if (-not (Test-Path $candAcif)) { continue }
        try {
            $fi = Get-Item $candAcif -ErrorAction SilentlyContinue
            if (-not $fi -or $fi.Length -le 100) { continue }
            $decChk = ConvertFrom-LimpcAcifBytes ([System.IO.File]::ReadAllBytes($candAcif))
            $hasTokCand = ($decChk -and ($decChk -match '"app_token"\s*:\s*"[^"]{6,}"'))
            if ($hasTokCand -or $fi.Length -gt 500) {
                $tTicks = $fi.LastWriteTimeUtc.Ticks
                if ($hasTokCand) { $tTicks += 1000000000000L }
                if ($tTicks -gt $bestAcifTicks) {
                    $bestAcifTicks = $tTicks
                    $srcAcif = $candAcif
                }
            }
        } catch {}
    }
    if (-not $srcAcif) { return $false }

    try {
        $acifInfo = Get-Item $srcAcif
        $stamp = "$sdkAppId|$($acifInfo.Length)|$($acifInfo.LastWriteTimeUtc.Ticks)"
        $cacheKey = "$accName|$appUid"
        $sessDir = Join-Path $saveDir ("sdk_sessions\" + $appUid)
        $dstAcif = Join-Path $sessDir "acif.dat"
        if ($script:SdkBackupStampCache.ContainsKey($cacheKey) -and $script:SdkBackupStampCache[$cacheKey] -eq $stamp -and (Test-Path $dstAcif)) {
            return $true
        }
        if (-not (Test-Path $sessDir)) {
            New-Item -ItemType Directory -Path $sessDir -Force | Out-Null
        }
        Copy-Item -Path $srcAcif -Destination $dstAcif -Force -ErrorAction SilentlyContinue
        [System.IO.File]::WriteAllText((Join-Path $sessDir "sdk_app_id.txt"), $sdkAppId, [System.Text.Encoding]::ASCII)
        foreach ($fn in @("LoginData", "playAppUid", "PRE_USER_REGION_AND_SERVER")) {
            $sFile = Join-Path $saveDir $fn
            if (Test-Path $sFile) {
                Copy-Item -Path $sFile -Destination (Join-Path $sessDir $fn) -Force -ErrorAction SilentlyContinue
            }
        }
        $script:SdkBackupStampCache[$cacheKey] = $stamp
        return $true
    }
    catch {
        return $false
    }
}

function Restore-BoxSdkSession([string]$accName, [string]$targetAppUid) {
    if (-not $accName -or $targetAppUid -notmatch '^[1-9]\d+$') { return $false }
    $running = Get-RunningAccountProcesses
    if ($running.ContainsKey($accName)) { return $false }

    $accDir = Join-Path $AccountsRoot $accName
    $saveDir = Join-Path $accDir "save"
    $sessDir = Join-Path $saveDir ("sdk_sessions\" + $targetAppUid)
    $srcAcif = Join-Path $sessDir "acif.dat"
    if ((-not (Test-Path $srcAcif)) -or ((Get-Item $srcAcif).Length -le 100)) {
        return $false
    }

    $sdkInfo = Get-BoxSdkIds $accName
    $sdkAppId = $sdkInfo.AppId
    $tagFile = Join-Path $sessDir "sdk_app_id.txt"
    if (Test-Path -LiteralPath $tagFile) {
        try {
            $tagVal = ([System.IO.File]::ReadAllText($tagFile, [System.Text.Encoding]::ASCII)).Trim()
            if ($tagVal -and ($tagVal -ne $sdkAppId)) { return $false }
        } catch {}
    } elseif ($sdkAppId -eq "6626468") {
        return $false
    }

    try {
        $curRep = Get-RealBoxSaveReport $accName $accDir
        if ($curRep.AppUid -and $curRep.AppUid -ne $targetAppUid) {
            [void](Backup-BoxSdkSession $accName $curRep.AppUid)
        }

        $dstProfDir = Join-Path $accDir "Profile\.limpc\$sdkAppId\prod"
        if (-not (Test-Path $dstProfDir)) {
            New-Item -ItemType Directory -Path $dstProfDir -Force | Out-Null
        }
        Copy-Item -Path $srcAcif -Destination (Join-Path $dstProfDir "acif.dat") -Force -ErrorAction SilentlyContinue

        $dstSaveLim = Join-Path $saveDir "limpc\$sdkAppId\prod"
        if (Test-Path $dstSaveLim) {
            Copy-Item -Path $srcAcif -Destination (Join-Path $dstSaveLim "acif.dat") -Force -ErrorAction SilentlyContinue
        }

        foreach ($fn in @("LoginData", "playAppUid", "PRE_USER_REGION_AND_SERVER")) {
            $sFile = Join-Path $sessDir $fn
            if (Test-Path $sFile) {
                Copy-Item -Path $sFile -Destination (Join-Path $saveDir $fn) -Force -ErrorAction SilentlyContinue
            }
        }
        foreach ($staleFn in @("SwitchCharacter", "account_roles.txt", "active_role.txt", "limpc.log", "limpc-prev.log")) {
            $stalePath = Join-Path $saveDir $staleFn
            if (Test-Path $stalePath) {
                Remove-Item -Path $stalePath -Force -ErrorAction SilentlyContinue
            }
        }
        # Never run delete_sandbox_silent here: Profile\.limpc & save\ are OpenFilePath on host disk,
        # and keeping RegHive preserves the Box's stable MachineGuid so Lilith does not re-trigger Captcha.
        [void]$script:BoxReportCache.Remove($accName)
        [void]$script:BoxStaticCache.Remove($accName)
        Ensure-BoxEulaAgreedCache $accName
        return $true
    }
    catch {
        return $false
    }
}

function Clear-BoxActiveSdkForRelogin([string]$accName) {
    if (-not $accName) { return $false }
    $running = Get-RunningAccountProcesses
    if ($running.ContainsKey($accName)) { return $false }

    $accDir = Join-Path $AccountsRoot $accName
    $saveDir = Join-Path $accDir "save"
    if (-not (Test-Path $saveDir)) { return $false }

    try {
        $curRep = Get-RealBoxSaveReport $accName $accDir
        if ($curRep.AppUid -match '^[1-9]\d+$') {
            [void](Backup-BoxSdkSession $accName $curRep.AppUid)
        }

        foreach ($sdkAppId in @("2104267", "6626468")) {
            $acifProf = Join-Path $accDir "Profile\.limpc\$sdkAppId\prod\acif.dat"
            $acifSave = Join-Path $saveDir "limpc\$sdkAppId\prod\acif.dat"
            if (Test-Path $acifProf) { Remove-Item -Path $acifProf -Force -ErrorAction SilentlyContinue }
            if (Test-Path $acifSave) { Remove-Item -Path $acifSave -Force -ErrorAction SilentlyContinue }
        }

        foreach ($lDir in @(
                (Join-Path $accDir "Profile\.limpc\prod95fa8d9f035da4e7f4ca8317b3e5\log"),
                (Join-Path $saveDir "limpc\prod95fa8d9f035da4e7f4ca8317b3e5\log"),
                (Join-Path $accDir "Profile\.limpc\prodf98f4160e6f3f744828e5b57dfa1\log"),
                (Join-Path $saveDir "limpc\prodf98f4160e6f3f744828e5b57dfa1\log")
            )) {
            if (Test-Path $lDir) {
                Get-ChildItem -Path $lDir -Filter "log-*.txt" -File -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
            }
        }

        foreach ($fn in @("LoginData", "playAppUid", "SwitchCharacter", "PRE_USER_REGION_AND_SERVER", "account_roles.txt", "active_role.txt", "limpc.log", "limpc-prev.log")) {
            $fp = Join-Path $saveDir $fn
            if (Test-Path $fp) { Remove-Item -Path $fp -Force -ErrorAction SilentlyContinue }
        }

        if ($env:ZIGP_TEST_MODE -ne "1") {
            $sbieStart = Find-SandboxieStart
            if ($sbieStart) {
                $boxName = $accName -replace '[^a-zA-Z0-9_]', '_'
                if (Test-SandboxieBoxDefined $boxName) { Start-Process -FilePath $sbieStart -ArgumentList "/box:$boxName delete_sandbox_silent" -WindowStyle Hidden -Wait -ErrorAction SilentlyContinue }
            }
        }

        if ($script:BoxReportCache) { [void]$script:BoxReportCache.Remove($accName) }
        if ($script:BoxStaticCache) { [void]$script:BoxStaticCache.Remove($accName) }
        if ($script:LimpcTokenCache) {
        foreach ($tk in @($script:LimpcTokenCache.Keys)) {
            if ($tk -eq $accName -or $tk.StartsWith("$accName|", [System.StringComparison]::OrdinalIgnoreCase)) {
                [void]$script:LimpcTokenCache.Remove($tk)
            }
        }
    }
        if ($script:LimpcStateCache) { [void]$script:LimpcStateCache.Remove($accName) }
        Ensure-BoxEulaAgreedCache $accName $true
        return $true
    }
    catch {
        return $false
    }
}

function Clear-BoxStaleOrMismatchedSession([string]$accName) {
    if (-not $accName) { return $false }
    $running = Get-RunningAccountProcesses $true
    if ($running.ContainsKey($accName)) {
        Stop-SingleAccountBox $accName $true
        if ($env:ZIGP_TEST_MODE -ne "1") {
            for ($w = 0; $w -lt 10; $w++) {
                Start-Sleep -Milliseconds 150
                $chk = Get-RunningAccountProcesses $true
                if (-not $chk.ContainsKey($accName)) { break }
            }
        }
    }
    $res = Clear-BoxActiveSdkForRelogin $accName
    if ($script:LimpcTokenCache) {
        foreach ($tk in @($script:LimpcTokenCache.Keys)) {
            if ($tk -eq $accName -or $tk.StartsWith("$accName|", [System.StringComparison]::OrdinalIgnoreCase)) {
                [void]$script:LimpcTokenCache.Remove($tk)
            }
        }
    }
    if ($script:LimpcStateCache) { [void]$script:LimpcStateCache.Remove($accName) }
    return $res
}

function Set-BoxTargetCharacter([string]$accName, $charObj, [string]$reasonToken = "UI") {
    if (-not $accName -or (-not $charObj) -or (-not $charObj.RoleId)) { return @{ RestoredSdk = $false; SignedOutForLogin = $false; CrossSdk = $false } }
    $accDir = Join-Path $AccountsRoot $accName
    $saveDir = Join-Path $accDir "save"
    if (-not (Test-Path $saveDir)) { return @{ RestoredSdk = $false; SignedOutForLogin = $false; CrossSdk = $false } }

    $roleId = [string]$charObj.RoleId
    $cleanSrv = if ($charObj.RawServerId) { [string]$charObj.RawServerId } else { Convert-RoKKingdomCodeToRealServer ([string]$charObj.Server) }
    if ($cleanSrv -eq "--") { $cleanSrv = "" }

    $meta = Get-AccountMeta
    $entry = Ensure-AccountMetaEntry $meta $accName
    $entry.SelectedRoleId = $roleId
    $entry.SelectedServerId = $cleanSrv
    $meta[$accName] = $entry
    Save-AccountMeta $meta

    $rep = Get-RealBoxSaveReport $accName $accDir
    if ($rep.AppUid) {
        [void](Backup-BoxSdkSession $accName $rep.AppUid)
    }

    $running = Get-RunningAccountProcesses
    $isRunning = $running.ContainsKey($accName)
    $restoredSdk = $false
    $signedOutForLogin = $false
    $ownerUid = if ($charObj.OwnerAppUid) { [string]$charObj.OwnerAppUid } else { "" }
    $knownOtherUid = ($charObj.KnownNotOwnedByActiveUid -eq $true)
    $crossSdk = ($ownerUid -match '^[1-9]\d+$' -and $rep.AppUid -match '^[1-9]\d+$' -and $ownerUid -ne $rep.AppUid) -or $knownOtherUid

    if (-not $isRunning) {
        if ($ownerUid -match '^[1-9]\d+$' -and ($crossSdk -or (-not $rep.HasLoginToken))) {
            if (Restore-BoxSdkSession $accName $ownerUid) {
                $restoredSdk = $true
                $crossSdk = $false
            }
        }
        if ($crossSdk -and (-not $restoredSdk) -and ($reasonToken -eq "MANUAL_SWITCH_ACCOUNT")) {
            if (Clear-BoxActiveSdkForRelogin $accName) {
                $signedOutForLogin = $true
            }
        }
    }

    $tsTok = "${reasonToken}_$([DateTimeOffset]::UtcNow.ToUnixTimeSeconds())"
    $trPath = Join-Path $saveDir "target_role.txt"
    $ackPath = Join-Path $saveDir "target_role_sdk_ack.txt"
    try {
        if (Test-Path $ackPath) {
            Remove-Item -Path $ackPath -Force -ErrorAction SilentlyContinue
        }
        [System.IO.File]::WriteAllText($trPath, "$roleId|$cleanSrv|1|$tsTok`n", [System.Text.Encoding]::ASCII)
    }
    catch {}

    [void]$script:BoxReportCache.Remove($accName)
    return @{
        RestoredSdk       = $restoredSdk
        SignedOutForLogin = $signedOutForLogin
        CrossSdk          = $crossSdk
        OwnerAppUid       = $ownerUid
    }
}

function Get-CanonicalCharacterServerKey($charObj) {
    if ($null -eq $charObj) { return "" }
    $rawSid = if ($charObj.RawServerId) { ([string]$charObj.RawServerId).Trim() } else { "" }
    if ($rawSid -and $rawSid -ne "--" -and $rawSid -match '^[1-9]\d*$') {
        $kd = Convert-RoKRealServerToKingdomCode $rawSid
        if ($kd) { return $kd }
        return $rawSid
    }
    $srvDisp = if ($charObj.Server) { ([string]$charObj.Server).Trim() } else { "" }
    if ($srvDisp -and $srvDisp -ne "--" -and $srvDisp -match '([1-9]\d{2,})') {
        return $matches[1]
    }
    return ""
}

function Test-IsPlayedRoKCharacter($charObj) {
    if ($null -eq $charObj) { return $false }
    if ([int]$charObj.CityHall -ge 3) { return $true }
    if ([long]$charObj.Power -ge 2500L) { return $true }
    return $false
}

function Format-RotationCharBrief($charObj) {
    if ($null -eq $charObj -or (-not $charObj.RoleId)) { return "--" }
    $starPfx = if ($charObj.IsStarred -eq $true) { U "\u2605 " } else { "" }
    $gov = if ($charObj.GovernorName -and ([string]$charObj.GovernorName).Trim() -ne "") { ([string]$charObj.GovernorName).Trim() } else { "ID " + [string]$charObj.RoleId }
    $parts = @()
    if ([int]$charObj.CityHall -gt 0) { $parts += ("CH" + [int]$charObj.CityHall) }
    if ([long]$charObj.Power -gt 0L) { $parts += (Format-RoKNumber ([long]$charObj.Power)) }
    if ($parts.Count -gt 0) {
        return ($starPfx + $gov + " (" + ($parts -join " - ") + ")")
    }
    return ($starPfx + $gov)
}

function Get-BoxCharacterRotationPlan([string]$accName, $cachedRep = $null) {
    $emptyPlan = @{
        AccName           = $accName
        HasAnyChar        = $false
        HasMultiRotation  = $false
        HasSameServerPair = $false
        RotationChars     = @()
        RotationCount     = 0
        StarredCount      = 0
        AutoStarTargets   = @()
        AutoStarCount     = 0
        StarSource        = "NONE"
        PrimaryChar       = $null
        SecondaryChar     = $null
        ServerKey         = ""
        ServerDisplay     = "--"
        EligibleCount     = 0
        UnstarredSkipped  = 0
        NewCharSkipped    = 0
    }
    if (-not $accName) { return $emptyPlan }
    $accDir = Join-Path $AccountsRoot $accName
    if (-not (Test-Path $accDir)) { return $emptyPlan }

    $rep = if ($null -ne $cachedRep) { $cachedRep } else { Get-RealBoxSaveReport $accName $accDir }
    if (-not $rep -or (-not $rep.Characters) -or @($rep.Characters).Count -eq 0) {
        return $emptyPlan
    }

    $allChars = @($rep.Characters | Where-Object { $_ -and $_.RoleId -match '^[1-9]\d+$' -and ($_.KnownNotOwnedByActiveUid -ne $true) })
    if ($allChars.Count -eq 0) { return $emptyPlan }

    $activeUid = if ($rep.AppUid -and ([string]$rep.AppUid) -match '^[1-9]\d+$') { [string]$rep.AppUid } else { "" }
    $eligible = @()
    if ($activeUid) {
        $sameOrUnk = @($allChars | Where-Object { (-not $_.OwnerAppUid) -or ([string]$_.OwnerAppUid -eq $activeUid) })
        $eligible = if ($sameOrUnk.Count -gt 0) { $sameOrUnk } else { $allChars }
    } else {
        $eligible = $allChars
    }
    if ($eligible.Count -eq 0) { return $emptyPlan }

    # Sort strictly highest progression first: CityHall DESC -> Power DESC -> RoleId ASC (deterministic)
    $sorted = @($eligible | Sort-Object `
        @{ Expression = { -[int]($_.CityHall) } }, `
        @{ Expression = { -[long]($_.Power) } }, `
        @{ Expression = { try { [long]($_.RoleId) } catch { 0L } } }
    )

    # If AppUid was unknown and characters belong to different explicit OwnerAppUids, keep only the highest character's OwnerAppUid
    $topOwnerUid = if ($sorted[0].OwnerAppUid -and ([string]$sorted[0].OwnerAppUid) -match '^[1-9]\d+$') { [string]$sorted[0].OwnerAppUid } else { "" }
    if ((-not $activeUid) -and $topOwnerUid) {
        $sorted = @($sorted | Where-Object { (-not $_.OwnerAppUid) -or ([string]$_.OwnerAppUid -eq $topOwnerUid) })
    }

    # Deduplicate by RoleId preserving highest-progression order
    $seenIds = @{}
    $dedupSorted = @()
    foreach ($cItem in $sorted) {
        $ridKey = [string]$cItem.RoleId
        if (-not $seenIds.ContainsKey($ridKey)) {
            $seenIds[$ridKey] = $true
            $dedupSorted += $cItem
        }
    }
    $sorted = $dedupSorted
    if ($sorted.Count -eq 0) { return $emptyPlan }

    # Rule 1: If account has >= 1 Starred (MarkTime > 0) character -> ONLY run the Starred characters!
    $starred = @($sorted | Where-Object { $_.IsStarred -eq $true })
    $autoStar = @()
    $rotChars = @()
    $starSource = "NONE"
    $newSkipped = 0

    if ($starred.Count -gt 0) {
        $rotChars = $starred
        $starSource = "STARRED"
    } else {
        # Rule 2: 0 stars -> Auto-star up to top 2 ALREADY-PLAYED characters (CityHall >= 3 or Power >= 2500; skip newly created characters!)
        $played = @()
        foreach ($cand in $sorted) {
            if (Test-IsPlayedRoKCharacter $cand) {
                $played += $cand
            } else {
                $newSkipped++
            }
        }
        $autoStar = @($played | Select-Object -First 2)
        if ($autoStar.Count -gt 0) {
            $rotChars = $autoStar
            $starSource = "AUTO_STAR"
        } else {
            # Brand-new account where even NV1 has not been played past CH2 yet: open NV1 without starring it
            $rotChars = @($sorted[0])
            $starSource = "UNPLAYED_SINGLE"
        }
    }

    $primary = $rotChars[0]
    $secondary = if ($rotChars.Count -ge 2) { $rotChars[1] } else { $null }
    $primarySrvKey = Get-CanonicalCharacterServerKey $primary

    $srvList = @()
    foreach ($rc in $rotChars) {
        $sd = if ($rc.Server -and [string]$rc.Server -ne "--") {
            [string]$rc.Server
        } else {
            $sk = Get-CanonicalCharacterServerKey $rc
            if ($sk) { "#" + $sk } else { "" }
        }
        if ($sd -and ($srvList -notcontains $sd)) {
            $srvList += $sd
        }
    }
    $srvDisp = if ($srvList.Count -gt 0) { ($srvList -join ", ") } else { "--" }

    return @{
        AccName           = $accName
        HasAnyChar        = $true
        HasMultiRotation  = ($rotChars.Count -ge 2)
        HasSameServerPair = ($rotChars.Count -ge 2)
        RotationChars     = $rotChars
        RotationCount     = $rotChars.Count
        StarredCount      = $starred.Count
        AutoStarTargets   = $autoStar
        AutoStarCount     = $autoStar.Count
        StarSource        = $starSource
        PrimaryChar       = $primary
        SecondaryChar     = $secondary
        ServerKey         = $primarySrvKey
        ServerDisplay     = $srvDisp
        EligibleCount     = $sorted.Count
        UnstarredSkipped  = [Math]::Max(0, ($sorted.Count - $rotChars.Count))
        NewCharSkipped    = $newSkipped
    }
}

function Reset-BoxBotSessionTrackers([string]$accName) {
    if (-not $accName) { return }
    foreach ($dict in @(
        $script:BoxReportCache,
        $script:ScoutStateFileCache,
        $script:ScoutMailReportCache,
        $script:ScoutBoxState,
        $script:CaveBoxState,
        $script:FarmBoxState,
        $script:BarbBoxState,
        $script:HarvestBoxState,
        $script:TrainBoxState,
        $script:BuildBoxState,
        $script:ResearchBoxState,
        $script:GiftBoxState,
        $script:AllianceBoxState,
        $script:EventBoxState,
        $script:ClanBoxState,
        $script:AutoUseBoxState,
        $script:CommanderBoxState,
        $script:RiftBoxState,
        $script:MarketBoxState,
        $script:AutoFogAppliedBoxes,
        $script:AutoCommanderAppliedBoxes
    )) {
        if ($null -ne $dict -and ($dict -is [System.Collections.IDictionary]) -and $dict.ContainsKey($accName)) {
            [void]$dict.Remove($accName)
        }
    }
}

function Apply-BoxCharacterForRotationPass([string]$accName, [int]$charPass = 1) {
    if (-not $accName) { return @{ Ready = $false; Pass = $charPass; TotalPasses = 0; CharObj = $null; Plan = $null } }
    if ($script:BoxReportCache) {
        [void]$script:BoxReportCache.Remove($accName)
    }
    $plan = Get-BoxCharacterRotationPlan $accName
    $totPasses = if ($plan -and $plan.RotationCount) { [int]$plan.RotationCount } else { 0 }

    if ($plan.HasAnyChar -and $plan.RotationChars -and $charPass -ge 1 -and $charPass -le $plan.RotationChars.Count) {
        $targetCh = $plan.RotationChars[$charPass - 1]
        Reset-BoxBotSessionTrackers $accName
        [void](Set-BoxTargetCharacter $accName $targetCh ("ROTATE_NV" + $charPass))
        return @{ Ready = $true; Pass = $charPass; TotalPasses = $totPasses; CharObj = $targetCh; Plan = $plan }
    }
    if ($charPass -gt 1) {
        return @{ Ready = $false; Pass = $charPass; TotalPasses = $totPasses; CharObj = $null; Plan = $plan }
    }

    # Unlogged / 0-character box on Pass 1: remove non-manual stale target_role.txt so first login runs naturally
    $trFile = Join-Path $AccountsRoot "$accName\save\target_role.txt"
    if (Test-Path $trFile) {
        try {
            $trRaw = [System.IO.File]::ReadAllText($trFile, [System.Text.Encoding]::UTF8)
            if ($trRaw -notmatch '\|MANUAL\s*$') {
                Remove-Item -LiteralPath $trFile -Force -ErrorAction SilentlyContinue
            }
        } catch {}
    }
    return @{ Ready = $true; Pass = 1; TotalPasses = 1; CharObj = $null; Plan = $plan }
}

function Launch-AccountBox($accName, [bool]$NoClipboardCopy = $false) {
    if (-not $accName) { return }
    $accDir = Join-Path $AccountsRoot $accName
    if (-not (Test-Path $accDir)) { return }

    $boxVer = Resolve-BoxGameVersion $accName
    $boxGameDir = Get-BoxGameDir $accName
    if (-not $boxGameDir -or (-not (Test-Path -LiteralPath $boxGameDir))) {
        Write-AppLog $accName ((U "\u26a0 Kh\u00f4ng th\u1ec3 m\u1edf Box: ch\u01b0a c\u1ea5u h\u00ecnh th\u01b0 m\u1ee5c Game cho phi\u00ean b\u1ea3n [") + (Get-RoKGameVersionLabel $boxVer $false) + "].")
        return
    }
    [void](Repair-AccountJunctions $accDir $boxVer)
    [void](Sync-PendingLsDatPatch $boxGameDir)
    $boxSdk = Get-BoxSdkIds $accName
    $boxSdkAppId = $boxSdk.AppId

    $metaPre = Get-AccountMeta
    $entryPre = Ensure-AccountMetaEntry $metaPre $accName
    $isExistingModePre = (-not (Test-IsBoxGuestAutoAccount $entryPre))
    $runningPre = Get-RunningAccountProcesses $true
    $eulaSyncedPre = $false
    if (-not $runningPre.ContainsKey($accName)) {
        if ($script:SessionLockedInRun -and $script:SessionLockedInRun.ContainsKey($accName)) {
            [void]$script:SessionLockedInRun.Remove($accName)
        }
        if ($script:LimpcTokenCache) { $script:LimpcTokenCache.Clear() }
        if ($isExistingModePre -and (-not [string]::IsNullOrWhiteSpace([string]$entryPre.Username))) {
            $hasMatchingTok = Test-BoxHasSavedLimpcToken $accName ([string]$entryPre.Username)
            if (-not $hasMatchingTok) {
                # Strict no-auto-logout policy: ONLY clear acif.dat on launch if it is a stale Guest token
                # (login_type == 0 with Player/Guest/empty account and no lilith_account) hijacking an EXISTING box.
                # NEVER auto-wipe a real non-Guest saved login token on launch!
                foreach ($acCand in @(
                    (Join-Path $accDir "Profile\.limpc\$boxSdkAppId\prod\acif.dat"),
                    (Join-Path $accDir "save\limpc\$boxSdkAppId\prod\acif.dat")
                )) {
                    if (Test-Path $acCand) {
                        try {
                            $decChk = ConvertFrom-LimpcAcifBytes ([System.IO.File]::ReadAllBytes($acCand))
                            if ($decChk -and (($decChk -match '"app_token"\s*:\s*"[^"]+"') -or ($decChk -match '"app_uid"\s*:\s*[1-9]'))) {
                                $isGuestHijack = $false
                                try {
                                    $objChk = $decChk | ConvertFrom-Json
                                    $candsObj = @()
                                    if ($objChk -and $objChk.last_account -and $objChk.last_account.app_token) { $candsObj += $objChk.last_account }
                                    if ($objChk -and $objChk.historical_acc) { $candsObj += @($objChk.historical_acc) }
                                    $hasNonGuestTok = $false
                                    foreach ($co in $candsObj) {
                                        if (-not $co -or (-not $co.app_token)) { continue }
                                        $coType = if ($null -ne $co.login_type) { [int]$co.login_type } else { -1 }
                                        $coAcc  = if ($co.account) { ([string]$co.account).Trim() } else { "" }
                                        $coLil  = if ($co.lilith_account) { ([string]$co.lilith_account).Trim() } else { "" }
                                        $isCoGuest = ($coType -eq 0 -and (-not $coLil) -and ((-not $coAcc) -or ($coAcc -ieq "Player") -or ($coAcc -ieq "Guest")))
                                        if (-not $isCoGuest) { $hasNonGuestTok = $true }
                                        else { $isGuestHijack = $true }
                                    }
                                    if ($hasNonGuestTok) { $isGuestHijack = $false }
                                } catch {}
                                if ($isGuestHijack) {
                                    [void](Clear-BoxActiveSdkForRelogin $accName)
                                    $entryPre.BoundUsername = ""
                                    Save-AccountMeta $metaPre
                                    break
                                }
                            }
                        } catch {}
                    }
                }
                if (-not (Test-BoxHasSavedLimpcToken $accName)) {
                    [void](Update-BoxLoginStatus $accName "LAUNCHING" "" $true)
                }
            }
        }
        Ensure-BoxEulaAgreedCache $accName
        $eulaSyncedPre = $true
        if ($script:BoxReportCache) { [void]$script:BoxReportCache.Remove($accName) }
    }

    $meta = Get-AccountMeta
    $entry = Ensure-AccountMetaEntry $meta $accName
    $rep = Get-RealBoxSaveReport $accName $accDir $false
    if ($rep.AppUid) {
        [void](Backup-BoxSdkSession $accName $rep.AppUid)
    }

    $targetRoleId = if ($entry.SelectedRoleId) { [string]$entry.SelectedRoleId } elseif ($rep.TargetRoleId) { [string]$rep.TargetRoleId } else { "" }
    $targetChar = $null
    if ($targetRoleId -and $rep.Characters) {
        foreach ($ch in $rep.Characters) {
            if ([string]$ch.RoleId -eq $targetRoleId) {
                $targetChar = $ch
                break
            }
        }
    }

    $running = $runningPre
    if ($running.ContainsKey($accName)) {
        $needSwitchRunning = ($null -ne $targetChar -and $rep.ActiveRoleId -and [string]$targetChar.RoleId -ne [string]$rep.ActiveRoleId)
        if ($needSwitchRunning) {
            $pendingLs = Test-HasPendingLsDatPatch $boxGameDir
            $needHardRelog = ($targetChar.KnownNotOwnedByActiveUid -eq $true) -or ($targetChar.OwnerAppUid -and $rep.AppUid -and $targetChar.OwnerAppUid -ne $rep.AppUid)
            if ($pendingLs -or $needHardRelog) {
                Write-AppLog $accName ((U "\u0110ang kh\u1edfi \u0111\u1ed9ng l\u1ea1i Box \u0111\u1ec3 chuy\u1ec3n sang nh\u00e2n v\u1eadt ID [") + $targetChar.RoleId + "] (" + $targetChar.Server + ")...")
                Stop-SingleAccountBox $accName $true
                Start-Sleep -Milliseconds 450
                [void](Sync-PendingLsDatPatch $boxGameDir)
            }
            else {
                $swRes = Set-BoxTargetCharacter $accName $targetChar "LAUNCH"
                $hwnd = $running[$accName].Handle
                if ($hwnd -ne [IntPtr]::Zero) {
                    [RoKWin32]::ShowWindow($hwnd, 9) | Out-Null
                    [RoKWin32]::SetForegroundWindow($hwnd) | Out-Null
                }
                if ($swRes.CrossSdk) {
                    Write-AppLog $accName ((U "NV [") + $targetChar.RoleId + (U "] thu\u1ed9c TK Lilith UID ") + $swRes.OwnerAppUid + (U " -> \u0110\u00e3 m\u1edf b\u1ea3ng \u0110\u1ed5i T\u00e0i Kho\u1ea3n trong Game (ch\u1ecdn 1 l\u1ea7n, t\u1eeb l\u1ea7n sau Tool t\u1ef1 \u0111\u1ed5i 100%)."))
                }
                else {
                    Write-AppLog $accName ((U "\u0110ang t\u1ef1 \u0111\u1ed9ng chuy\u1ec3n sang nh\u00e2n v\u1eadt ID [") + $targetChar.RoleId + "] (" + $targetChar.Server + ") ngay trong Game...")
                }
                return
            }
        }
        else {
            $hwnd = $running[$accName].Handle
            if ($hwnd -ne [IntPtr]::Zero) {
                [RoKWin32]::ShowWindow($hwnd, 9) | Out-Null
                [RoKWin32]::SetForegroundWindow($hwnd) | Out-Null
            }
            Write-AppLog $accName (U "C\u1eeda s\u1ed5 Game \u0111ang ch\u1ea1y s\u1eb5n -> \u0110\u00e3 \u0111\u01b0a l\u00ean tr\u01b0\u1edbc.")
            return
        }
    }

    if ($null -ne $targetChar) {
        $swLaunch = Set-BoxTargetCharacter $accName $targetChar "LAUNCH"
        if ($swLaunch.RestoredSdk) {
            Write-AppLog $accName ((U "\u0110\u00e3 t\u1ef1 \u0111\u1ed9ng n\u1ea1p phi\u00ean TK Lilith UID [") + $swLaunch.OwnerAppUid + (U "] cho nh\u00e2n v\u1eadt ID [") + $targetChar.RoleId + "].")
        }
        elseif ($swLaunch.SignedOutForLogin) {
            Write-AppLog $accName ((U "NV [") + $targetChar.RoleId + "] (" + $targetChar.Server + (U ") thu\u1ed9c t\u00e0i kho\u1ea3n Lilith kh\u00e1c -> \u0110\u00e3 c\u1ea5t an to\u00e0n phi\u00ean c\u0169 & m\u1edf th\u1eb3ng M\u00e0n h\u00ecnh \u0110\u0103ng nh\u1eadp (\u0111\u0103ng nh\u1eadp 1 l\u1ea7n \u0111\u1ec3 Tool nh\u1edb v\u0129nh vi\u1ec5n)."))
        }
    }
    Save-AccountMeta $meta

    $cfgSzLaunch = if (Get-Command Get-ConfiguredWindowSize -ErrorAction SilentlyContinue) {
        Get-ConfiguredWindowSize
    } else {
        @{ W = 0; H = 0; Label = "" }
    }
    $resW = [int]$cfgSzLaunch.W; $resH = [int]$cfgSzLaunch.H

    $allowProxyLaunch = $true
    if ($entry.Proxy) {
        $launchPxSpec = Parse-BoxProxySpec $entry.Proxy
        if ($launchPxSpec.Mode -eq "PROXY") {
            $isOrchActivePx = [bool]($script:Orch -and $script:Orch.Active)
            $isTempDisPx = [bool]((Get-Command Test-IsBoxProxyTemporarilyDisabled -ErrorAction SilentlyContinue) -and (Test-IsBoxProxyTemporarilyDisabled $accName))
            $sameRawDisPx = [bool]($isTempDisPx -and $script:DisabledProxyRawByBox -and $script:DisabledProxyRawByBox.ContainsKey($accName) -and ($script:DisabledProxyRawByBox[$accName] -eq [string]$entry.Proxy))
            if ($isTempDisPx -and ($isOrchActivePx -or $sameRawDisPx)) {
                $allowProxyLaunch = $false
            } else {
                if ($script:DisabledProxyBoxes -and $script:DisabledProxyBoxes.ContainsKey($accName)) {
                    [void]$script:DisabledProxyBoxes.Remove($accName)
                }
                if ($script:DisabledProxyRawByBox -and $script:DisabledProxyRawByBox.ContainsKey($accName)) {
                    [void]$script:DisabledProxyRawByBox.Remove($accName)
                }
                $pxLive = Test-BoxProxyQuickCached $entry.Proxy 120
                if (-not $pxLive.Ok) {
                    $oldDisp = $launchPxSpec.DisplayShort
                    $swapRes = Switch-BoxToHealthySpareProxy $accName $pxLive.Message
                    if ($swapRes -and $swapRes.Swapped) {
                        $metaReload = Get-AccountMeta
                        $entry = Ensure-AccountMetaEntry $metaReload $accName
                        $allowProxyLaunch = $true
                        if ($script:DisabledProxyRawByBox -and $script:DisabledProxyRawByBox.ContainsKey($accName)) {
                            [void]$script:DisabledProxyRawByBox.Remove($accName)
                        }
                        Write-AppLog $accName ((U "\u26a0 Proxy c\u0169 [") + $oldDisp + (U "] l\u1ed7i (") + $pxLive.Message + (U ") -> \u0110\u00e3 t\u1ef1 \u0111\u1ed5i sang Proxy d\u1ef1 ph\u00f2ng [") + $swapRes.DisplayShort + "]!")
                    } else {
                        $allowProxyLaunch = $false
                        if (-not $script:DisabledProxyBoxes) { $script:DisabledProxyBoxes = @{} }
                        $script:DisabledProxyBoxes[$accName] = [DateTime]::UtcNow
                        if (-not $script:DisabledProxyRawByBox) { $script:DisabledProxyRawByBox = @{} }
                        $script:DisabledProxyRawByBox[$accName] = [string]$entry.Proxy
                        Write-AppLog $accName ((U "\u26a0 Proxy [") + $oldDisp + (U "] b\u1ecb l\u1ed7i (") + $pxLive.Message + (U ") & h\u1ebft Proxy d\u1ef1 ph\u00f2ng -> T\u1ea1m m\u1edf Box n\u00e0y b\u1eb1ng m\u1ea1ng g\u1ed1c \u0111\u1ec3 tr\u00e1nh Error 2[-1]!"))
                        if ($env:ZIGP_TEST_MODE -ne "1") {
                            Write-AppLog $accName (U "\u26d4 CH\u1eb6N M\u1ede GAME (CH\u1ed0NG L\u1ed8 IP TH\u1eacT): Proxy l\u1ed7i & h\u1ebft Proxy d\u1ef1 ph\u00f2ng -> Tuy\u1ec7t \u0111\u1ed1i kh\u00f4ng m\u1edf Box b\u1eb1ng m\u1ea1ng g\u1ed1c!")
                            return
                        }
                    }
                }
            }
        }
    }

    Update-AccountLauncherBat $accName $entry $resW $resH ($chkForceWindow -and $chkForceWindow.Checked) $allowProxyLaunch $true
    if (Get-Command Sync-BoxFpsCapFile -ErrorAction SilentlyContinue) { Sync-BoxFpsCapFile $accName }
    if ((-not $eulaSyncedPre) -or ($swLaunch -and ($swLaunch.SignedOutForLogin -or $swLaunch.RestoredSdk))) {
        Ensure-BoxEulaAgreedCache $accName
    }
    $isPureManualLaunch = (Get-Command Test-IsBoxPureManualMode -ErrorAction SilentlyContinue) -and (Test-IsBoxPureManualMode $accName)
    try {
        if ($isPureManualLaunch) {
            if (Get-Command Disable-BoxAllPureManualAutomationFlags -ErrorAction SilentlyContinue) {
                Disable-BoxAllPureManualAutomationFlags $accName
            }
        } else {
            [void](Enable-BoxDirectAutoTutorialSave $accName)
            if ((Test-IsBoxGuestAutoAccount $entry) -or ([int]$entry.StarterCivId -gt 0)) {
                [void](Enable-BoxAutoCivilizationSave $accName ([int]$entry.StarterCivId))
            }
            if (Get-Command Sync-BoxAllAutomationFlags -ErrorAction SilentlyContinue) {
                Sync-BoxAllAutomationFlags $accName $null $true $true
            }
        }
    }
    catch {}
    $batPath = Join-Path $accDir "Chay_$accName.bat"

    $isOrchActive = ($script:Orch -and $script:Orch.Active)
    if ((-not $NoClipboardCopy) -and (-not $isOrchActive) -and $chkCopyEmail -and $chkCopyEmail.Checked -and $entry.Username -and (-not (Test-IsBoxGuestAutoAccount $entry))) {
        try { [System.Windows.Forms.Clipboard]::SetText($entry.Username) } catch {}
    }

    if ($allowProxyLaunch -and $entry.Proxy) {
        $launchPxSpec = Parse-BoxProxySpec $entry.Proxy
        if ($launchPxSpec.Mode -eq "PROXY") {
            $nowPf = [DateTime]::UtcNow
            $pfCfgPathChk = if ($ConfigRoot) { Join-Path $ConfigRoot "app-config.json" } else { "" }
            $pfStampNow = if ($env:ZIGP_TEST_MODE -ne "1" -and $pfCfgPathChk -and [System.IO.File]::Exists($pfCfgPathChk)) {
                $mStampPf = if ($MetaFile -and [System.IO.File]::Exists($MetaFile)) { [RoKWin32]::GetFileStampFast($MetaFile) } else { "0" }
                ([RoKWin32]::GetFileStampFast($pfCfgPathChk) + "|" + $mStampPf)
            } else { "" }
            $pfStampSynced = ($env:ZIGP_TEST_MODE -ne "1") -and $pfStampNow -and $script:LastProxiFyreSyncStamp -and ($script:LastProxiFyreSyncStamp -eq $pfStampNow) -and ($script:VerifiedProxiFyreLivePid -gt 0)
            $pfRecentlySynced = $pfStampSynced -or ($script:LastPfLaunchSyncUtc -and ($script:LastPfLaunchSyncUtc -gt [DateTime]::MinValue) -and (($nowPf - $script:LastPfLaunchSyncUtc).TotalSeconds -lt 15.0) -and $script:LastProxiFyreSyncMsg -and ($script:VerifiedProxiFyreLivePid -gt 0 -or ($script:LastBatchProxySyncedBoxes -and $script:LastBatchProxySyncedBoxes.ContainsKey($accName))))
            if ($pfRecentlySynced) {
                $okDispMsg = if ($script:LastProxiFyreSyncMsg) { $script:LastProxiFyreSyncMsg } else { "OK" }
                Write-AppLog $accName ((U "\u0110\u1ecbnh tuy\u1ebfn Proxy [") + $launchPxSpec.DisplayShort + "] OK (" + $okDispMsg + ")")
            } else {
                $syncRes = Install-OrSyncProxiFyreService $false
                if ($syncRes -and $syncRes.Ok) {
                    $script:LastPfLaunchSyncUtc = $nowPf
                    if ($env:ZIGP_TEST_MODE -ne "1" -and $pfCfgPathChk -and [System.IO.File]::Exists($pfCfgPathChk)) {
                        $mStampAfter = if ($MetaFile -and [System.IO.File]::Exists($MetaFile)) { [RoKWin32]::GetFileStampFast($MetaFile) } else { "0" }
                        $script:LastProxiFyreSyncStamp = [RoKWin32]::GetFileStampFast($pfCfgPathChk) + "|" + $mStampAfter
                    }
                    Write-AppLog $accName ((U "\u0110\u1ecbnh tuy\u1ebfn Proxy [") + $launchPxSpec.DisplayShort + "] OK (" + $syncRes.Message + ")")
                }
                elseif ($syncRes -and (-not $syncRes.NoProxyBoxes)) {
                    Write-AppLog $accName ((U "\u26a0 C\u1ea3nh b\u00e1o Proxy: ") + $syncRes.Message)
                    if ($env:ZIGP_TEST_MODE -ne "1") {
                        Write-AppLog $accName (U "\u26d4 CH\u1eb6N M\u1ede GAME (CH\u1ed0NG L\u1ed8 IP TH\u1eacT): ProxiFyre ch\u01b0a ch\u1ea1y / ch\u01b0a \u0111\u1ecbnh tuy\u1ebfn \u0111\u01b0\u1ee3c -> Kh\u00f4ng cho m\u1edf Game!")
                        return
                    }
                }
            }
            if ($env:ZIGP_TEST_MODE -ne "1") {
                if ($script:LastProxiFyreIpLeakUtc -and (($nowPf - [DateTime]$script:LastProxiFyreIpLeakUtc).TotalSeconds -lt 60.0)) {
                    Write-AppLog $accName (U "\u26d4 CH\u1eb6N M\u1ede GAME (CH\u1ed0NG L\u1ed8 IP TH\u1eacT): Ph\u00e1t hi\u1ec7n l\u1ed9 IP m\u00e1y th\u1eadt (IP_LEAK) -> Tuy\u1ec7t \u0111\u1ed1i kh\u00f4ng m\u1edf Box!")
                    return
                }
                $pfLiveNow = (@(Get-ProxiFyreProcessList).Count -gt 0)
                if (-not $pfLiveNow) {
                    $pfSvcLive = Get-ProxiFyreServiceObj
                    $pfLiveNow = ($null -ne $pfSvcLive -and $pfSvcLive.Status -eq "Running")
                }
                if (-not $pfLiveNow) {
                    Write-AppLog $accName (U "\u26d4 CH\u1eb6N M\u1ede GAME (CH\u1ed0NG L\u1ed8 IP TH\u1eacT): Kh\u00f4ng t\u00ecm th\u1ea5y ti\u1ebfn tr\u00ecnh ProxiFyre \u0111ang ch\u1ea1y -> Tuy\u1ec7t \u0111\u1ed1i kh\u00f4ng m\u1edf Box b\u1eb1ng IP m\u1ea1ng th\u1eadt!")
                    return
                }
            }
        }
    }
    elseif (-not $allowProxyLaunch) {
        if (-not $script:DisabledProxyBoxes) { $script:DisabledProxyBoxes = @{} }
        if (-not $script:DisabledProxyBoxes.ContainsKey($accName)) { $script:DisabledProxyBoxes[$accName] = [DateTime]::UtcNow }
        if ($entry.Proxy) {
            if (-not $script:DisabledProxyRawByBox) { $script:DisabledProxyRawByBox = @{} }
            $script:DisabledProxyRawByBox[$accName] = [string]$entry.Proxy
        }
        $ruleIdClean = "box_" + ($accName -replace '[^a-zA-Z0-9_]', '_')
        $pfCfgClean = if ($ConfigRoot) { Join-Path $ConfigRoot "app-config.json" } else { "" }
        $hasStalePfRule = $false
        if ($pfCfgClean -and [System.IO.File]::Exists($pfCfgClean)) {
            try {
                $pfCfgText = [System.IO.File]::ReadAllText($pfCfgClean, [System.Text.Encoding]::UTF8)
                if ($pfCfgText -and ($pfCfgText.IndexOf("`"$ruleIdClean`"", [System.StringComparison]::OrdinalIgnoreCase) -ge 0)) {
                    $hasStalePfRule = $true
                }
            } catch {}
        } elseif ($script:LastProxiFyreSyncOkUtc -and ($script:LastProxiFyreSyncOkUtc -gt [DateTime]::MinValue) -and (-not ($script:LastBatchProxySyncedBoxes -and $script:LastBatchProxySyncedBoxes.ContainsKey($accName)))) {
            $hasStalePfRule = $true
        }
        if ($hasStalePfRule) {
            $syncCleanRes = Install-OrSyncProxiFyreService $false
            if ($syncCleanRes -and (-not $syncCleanRes.Ok) -and (-not $syncCleanRes.NoProxyBoxes) -and $syncCleanRes.Message) {
                Write-AppLog $accName ((U "\u26a0 C\u1ea3nh b\u00e1o Proxy: ") + $syncCleanRes.Message)
            }
        }
    }

    $roleSuffix = if ($null -ne $targetChar) { " -> NV [" + $targetChar.RoleId + " " + $targetChar.Server + "]" } else { "" }
    $sbieStart = Find-SandboxieStart
    if ($chkUseSandboxie -and $chkUseSandboxie.Checked -and (-not $sbieStart) -and $InstallersRoot) {
        $sbSetup = Join-Path $InstallersRoot "CaiDat_Sandboxie.exe"
        if (Test-Path $sbSetup) {
            Write-AppLog "SYSTEM" (U "\u0110ang t\u1ef1 \u0111\u1ed9ng c\u00e0i \u0111\u1eb7t Sandboxie-Plus ng\u1ea7m l\u1ea7n \u0111\u1ea7u...")
            try {
                Start-Process -FilePath $sbSetup -ArgumentList "/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /SP-" -Verb RunAs -Wait -ErrorAction Stop
                $script:CachedSbieChecked = $false
                $script:CachedIniChecked = $false
                $sbieStart = Find-SandboxieStart
            }
            catch {}
        }
    }
    # Clear stale save\log.txt & save\limpc.log from previous session before launching MASS.exe so old Error 2[-1]
    # ("errororororororo" / "StateShowErrorDialog:OnFocusGain" / "NetworkError2") lines never trigger false reconnect
    # clicks or instant 1-second kills while Unity unpacks il2cpp.
    try {
        if (-not $script:BoxLastLaunchUtc) { $script:BoxLastLaunchUtc = @{} }
        $script:BoxLastLaunchUtc[$accName] = [DateTime]::UtcNow
        if ($script:Err2HitCountByBox) { [void]$script:Err2HitCountByBox.Remove($accName) }
        if ($script:BoxLogHealthCache) { [void]$script:BoxLogHealthCache.Remove($accName) }
        if ($script:TapToStartClickState) {
            [void]$script:TapToStartClickState.Remove("ERR2_$accName")
            [void]$script:TapToStartClickState.Remove("DISC_$accName")
        }
        $utf8Empty = New-Object System.Text.UTF8Encoding($false)
        foreach ($staleRel in @("save\log.txt", "save\limpc.log")) {
            $oldLogPath = Join-Path $accDir $staleRel
            if ([System.IO.File]::Exists($oldLogPath)) {
                [System.IO.File]::WriteAllText($oldLogPath, "", $utf8Empty)
            }
        }
    } catch {}

    if ($isPureManualLaunch) {
        try {
            if (Get-Command Disable-BoxAllPureManualAutomationFlags -ErrorAction SilentlyContinue) {
                Disable-BoxAllPureManualAutomationFlags $accName
            }
            if (Get-Command Reset-BoxPureManualSeenState -ErrorAction SilentlyContinue) {
                Reset-BoxPureManualSeenState $accName
            }
        } catch {}
    }

    $szDisp = if ($cfgSzLaunch -and $cfgSzLaunch.Label) { $cfgSzLaunch.Label } elseif ($resW -gt 0) { "${resW}x${resH}" } else { (U "Gi\u1eef c\u1ee1 Game") }
    if ($chkUseSandboxie -and $chkUseSandboxie.Checked -and $sbieStart) {
        Ensure-SandboxieBox $accName $accDir $false
        $boxName = $accName -replace '[^a-zA-Z0-9_]', '_'
        if (-not (Test-SandboxieBoxDefined $boxName $true)) {
            $script:CachedIniChecked = $false
            if ($script:VerifiedSandboxieBoxSig) { [void]$script:VerifiedSandboxieBoxSig.Remove($boxName) }
            Ensure-SandboxieBox $accName $accDir $false
            Reload-SandboxieConfiguration
        }
        if (-not (Test-SandboxieBoxDefined $boxName $true)) {
            Write-AppLog $accName ((U "\u26a0 Ch\u01b0a t\u1ea1o \u0111\u01b0\u1ee3c Sandbox [") + $boxName + (U "] trong Sandboxie - b\u1ecf qua l\u01b0\u1ee3t m\u1edf n\u00e0y, s\u1ebd th\u1eed l\u1ea1i sau."))
            return
        }
        if ($env:ZIGP_TEST_MODE -ne "1" -and $script:LastLauncherRegInfoByBox -and $script:LastLauncherRegInfoByBox.ContainsKey($accName)) {
            $ri = $script:LastLauncherRegInfoByBox[$accName]
            if ($ri -and $ri.HivePath -and $ri.StampFile -and [System.IO.File]::Exists($ri.HivePath)) {
                try {
                    $curHStamp = [RoKWin32]::GetFileStampFast($ri.HivePath)
                    [System.IO.File]::WriteAllText($ri.StampFile, "$($ri.RegHash)|$curHStamp", [System.Text.Encoding]::ASCII)
                } catch {}
            }
        }
        [RoKAsyncEngine]::LaunchHiddenAsync($sbieStart, "/box:$boxName /hide_window cmd.exe /c `"$batPath`"", $accDir)
        Write-AppLog $accName ((U "Kh\u1edfi \u0111\u1ed9ng trong Sandboxie [") + $boxName + "] (" + $szDisp + ")" + $roleSuffix)
    }
    else {
        [RoKAsyncEngine]::LaunchHiddenAsync("cmd.exe", "/c `"$batPath`"", $accDir)
        Write-AppLog $accName ((U "Kh\u1edfi \u0111\u1ed9ng tr\u1ef1c ti\u1ebfp (") + $szDisp + ")" + $roleSuffix + ".")
    }
    [RoKAsyncEngine]::RequestRefresh()
    $script:RunningProcsTime = [DateTime]::MinValue
}

function Stop-SingleAccountBox([string]$accName, [bool]$keepAutoFlags = $false) {
    if (-not $accName) { return }
    # Persist any newly acquired login session (BoundUsername + sdk_sessions backup) BEFORE terminating Sandboxie box
    try {
        $metaStop = Get-AccountMeta
        if ($metaStop.ContainsKey($accName)) {
            $enStop = Ensure-AccountMetaEntry $metaStop $accName
            $isGuestStop = Test-IsBoxGuestAutoAccount $enStop
            if ((-not $isGuestStop) -and (-not [string]::IsNullOrWhiteSpace([string]$enStop.Username))) {
                if (Test-BoxHasSavedLimpcToken $accName ([string]$enStop.Username)) {
                    $needSaveStop = $false
                    if ([string]$enStop.BoundUsername -ine [string]$enStop.Username) {
                        $enStop.BoundUsername = [string]$enStop.Username
                        $needSaveStop = $true
                    }
                    if ([string]$enStop.LoginStatus -ne "LOGGED_IN") {
                        $enStop.LoginStatus = "LOGGED_IN"
                        $enStop.LoginStatusReason = ""
                        $needSaveStop = $true
                    }
                    if ($needSaveStop) {
                        $metaStop[$accName] = $enStop
                        Save-AccountMeta $metaStop
                    }
                }
            }
            $accDirStop = Join-Path $AccountsRoot $accName
            $repStop = Get-RealBoxSaveReport $accName $accDirStop $false
            if ($repStop -and $repStop.AppUid -match '^[1-9]\d+$') {
                [void](Backup-BoxSdkSession $accName ([string]$repStop.AppUid))
            }
        }
    } catch {}
    $running = Get-RunningAccountProcesses $false
    $killPid = if ($running.ContainsKey($accName)) { [int]$running[$accName].PID } else { 0 }
    $sbieStart = Find-SandboxieStart
    $boxName = $accName -replace '[^a-zA-Z0-9_]', '_'
    if (-not (Test-SandboxieBoxDefined $boxName)) { $sbieStart = "" }
    [RoKAsyncEngine]::KillPidAndTerminateBoxAsync($killPid, $sbieStart, $boxName)
    if (-not $keepAutoFlags) {
        if (Get-Command Clear-BoxPureManualMode -ErrorAction SilentlyContinue) {
            Clear-BoxPureManualMode $accName
        }
        Disable-BoxDirectAutoFogSave $accName
        Disable-BoxDirectAutoCaveSave $accName
        Disable-BoxDirectAutoFarmSave $accName
        Disable-BoxDirectAutoBarbSave $accName
        Disable-BoxDirectAutoHarvestSave $accName
        Disable-BoxDirectAutoTrainSave $accName
        Disable-BoxDirectAutoBuildSave $accName
        Disable-BoxDirectAutoResearchSave $accName
        Disable-BoxDirectAutoCommanderSave $accName
        Disable-BoxDirectAutoRiftSave $accName
        Disable-BoxDirectAutoGiftSave $accName
        Disable-BoxDirectAutoAllianceSave $accName
        if (Get-Command Disable-BoxDirectAutoClanSave -ErrorAction SilentlyContinue) { Disable-BoxDirectAutoClanSave $accName }
        Disable-BoxDirectAutoMarketSave $accName
        if (Get-Command Disable-BoxDirectAutoOrderSave -ErrorAction SilentlyContinue) {
            Disable-BoxDirectAutoOrderSave $accName
        } else {
            foreach ($ofn in @("autoorder.on", "autoorder_cfg.txt")) {
                $ofp = Join-Path $AccountsRoot "$accName\save\$ofn"
                try { if (Test-Path $ofp) { Remove-Item -LiteralPath $ofp -Force -ErrorAction SilentlyContinue } } catch {}
            }
        }
        Disable-BoxDirectAutoUseSave $accName
        if (Get-Command Disable-BoxDirectAutoEventSave -ErrorAction SilentlyContinue) { Disable-BoxDirectAutoEventSave $accName }
        if (Get-Command Disable-BoxDirectAutoRotateSave -ErrorAction SilentlyContinue) { Disable-BoxDirectAutoRotateSave $accName }
        if (Get-Command Disable-BoxDirectAutoTutorialSave -ErrorAction SilentlyContinue) {
            Disable-BoxDirectAutoTutorialSave $accName
        } else {
            $tutFlagStop = Join-Path $AccountsRoot "$accName\save\autotut.on"
            try { if (Test-Path $tutFlagStop) { Remove-Item -LiteralPath $tutFlagStop -Force -ErrorAction SilentlyContinue } } catch {}
        }
    }
    $stopGameDir = Get-BoxGameDir $accName
    [void](Sync-PendingLsDatPatch $stopGameDir)
    $script:RunningProcsTime = [DateTime]::MinValue
}

function Invoke-ReloadGameBox([string[]]$accName) {
    $targets = @($accName | Where-Object { $_ -and $_.Trim() })
    if ($targets.Count -eq 0) { return $false }
    $reloadedAny = $false
    foreach ($bn in $targets) {
        $accDir = Join-Path $AccountsRoot $bn
        if (-not (Test-Path $accDir)) { continue }

        Write-SandboxLogSafe $bn (U "[RELOAD] \u0110ang t\u1ea3i l\u1ea1i game (gi\u1eef nguy\u00ean c\u1edd Auto)...")
        Stop-SingleAccountBox $bn $true

        for ($w = 0; $w -lt 17; $w++) {
            $runChk = Get-RunningAccountProcesses $true
            if (-not $runChk.ContainsKey($bn)) { break }
            Start-Sleep -Milliseconds 150
        }

        $rldGameDir = Get-BoxGameDir $bn
        [void](Sync-PendingLsDatPatch $rldGameDir)
        $isPureReload = (Get-Command Test-IsBoxPureManualMode -ErrorAction SilentlyContinue) -and (Test-IsBoxPureManualMode $bn)
        if ($isPureReload) {
            if (Get-Command Disable-BoxAllPureManualAutomationFlags -ErrorAction SilentlyContinue) {
                Disable-BoxAllPureManualAutomationFlags $bn
            }
            if (Get-Command Reset-BoxPureManualSeenState -ErrorAction SilentlyContinue) {
                Reset-BoxPureManualSeenState $bn
            }
        } elseif (Get-Command Sync-BoxAllAutomationFlags -ErrorAction SilentlyContinue) {
            Sync-BoxAllAutomationFlags $bn
        }
        Launch-AccountBox $bn

        if ($script:Orch -and $script:Orch.Active -and $script:Orch.ActiveBoxes -and $script:Orch.ActiveBoxes.ContainsKey($bn)) {
            $nowRld = [DateTime]::UtcNow
            $bSt = $script:Orch.ActiveBoxes[$bn]
            $bSt.LaunchUtc    = $nowRld
            $bSt.Entered      = $false
            $bSt.EnteredUtc   = [DateTime]::MinValue
            $bSt.WasRunning   = $false
            $bSt.LastLogUtc   = $nowRld
            $bSt.MissingTicks = 0
            $bSt.DiscSinceUtc = [DateTime]::MinValue
        }
        $reloadedAny = $true
    }
    return $reloadedAny
}

function Test-IsBoxGuestAutoAccount($entry) {
    if (-not $entry) { return $true }
    if (([string]$entry.OnboardingMode).Trim().ToUpperInvariant() -eq "EXISTING") { return $false }
    if ((-not [string]::IsNullOrWhiteSpace([string]$entry.Username)) -and (-not [string]::IsNullOrWhiteSpace([string]$entry.Password))) { return $false }
    return $true
}

function Test-SdkLogLineInCurrentRun([string]$line, [DateTime]$minLocal, [ref]$dtOut) {
    $dtOut.Value = [DateTime]::MinValue
    if (-not $line) { return $true }
    if ($line -match '^\[?(\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}(?:\.\d+)?)') {
        $rawTs = $matches[1]
        $parsed = [DateTime]::MinValue
        if ([DateTime]::TryParse($rawTs, [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::None, [ref]$parsed)) {
            $dtOut.Value = $parsed
            if ($minLocal -gt [DateTime]::MinValue -and $parsed -lt $minLocal) {
                return $false
            }
        }
    }
    return $true
}
$script:SdkReadmeCheckedStamp = @{}
$script:SdkCaptchaNoticeStamp = @{}

$script:LimpcStateCache = @{}
$script:ProcStartTimeByPid = @{}

function Get-BoxCurrentLimpcState([string]$accName, [bool]$forceRefresh = $false) {
    $nowUtc = [DateTime]::UtcNow
    if ((-not $forceRefresh) -and $accName -and $script:LimpcStateCache.ContainsKey($accName)) {
        $ce = $script:LimpcStateCache[$accName]
        if (($nowUtc - $ce.At).TotalMilliseconds -lt 2800) {
            return $ce.State
        }
    }
    $state = @{
        Page                    = ""
        MainReady               = $false
        HasLiveWindow           = $false
        LoginAttemptedInSession = $false
        LastLoginSubmitAgeSec   = 9999.0
        LastLoginMode           = 0
        LastClickStartType      = 0
        LoginInitStamp          = ""
        ModalSignature          = ""
        HasCaptcha              = $false
        CaptchaStamp            = ""
        NeedsManualAuth         = $false
        ManualAuthKind          = ""
        LoginSucceeded          = $false
        AuthErrorCode           = ""
        AuthErrorMsg            = ""
        CefHwnd                 = [IntPtr]::Zero
        GameHwnd                = [IntPtr]::Zero
    }
    if (-not $accName) { return $state }
    $running = Get-RunningAccountProcesses
    $liveGameHwnd = [IntPtr]::Zero
    $procStartLocal = [DateTime]::MinValue
    if ($running.ContainsKey($accName)) {
        $liveGameHwnd = $running[$accName].Handle
        $pidCur = [int]$running[$accName].PID
        if ($running[$accName].ContainsKey("StartTimeLocal") -and $running[$accName].StartTimeLocal -is [DateTime] -and $running[$accName].StartTimeLocal -gt [DateTime]::MinValue) {
            $procStartLocal = $running[$accName].StartTimeLocal
        } elseif ($script:ProcStartTimeByPid.ContainsKey($pidCur)) {
            $procStartLocal = $script:ProcStartTimeByPid[$pidCur]
        } else {
            try {
                $mp = Get-Process -Id $pidCur -ErrorAction SilentlyContinue
                if ($mp) {
                    $procStartLocal = $mp.StartTime.AddSeconds(-3)
                    $script:ProcStartTimeByPid[$pidCur] = $procStartLocal
                }
            }
            catch {}
        }
    } else {
        $script:LimpcStateCache[$accName] = @{ At = $nowUtc; State = $state }
        return $state
    }

    $accDir = Join-Path $AccountsRoot $accName

    # 1. Primary fast lifecycle check from save\limpc.log (truncated fresh on every MASS.exe launch)
    $limSaveLog = Join-Path $accDir "save\limpc.log"
    if (Test-Path $limSaveLog) {
        try {
            $limTail = [RoKWin32]::ReadFileTailLinesShared($limSaveLog, 80)
            for ($li = $limTail.Count - 1; $li -ge 0; $li--) {
                $ll = $limTail[$li]
                $lnDt = [DateTime]::MinValue
                if (-not (Test-SdkLogLineInCurrentRun $ll $procStartLocal ([ref]$lnDt))) { break }
                if ($ll -match '"evt_code"\s*:\s*204109') {
                    if (-not $state.Page) {
                        $state.Page = "CLOSED"
                        $state.MainReady = $false
                    }
                    continue
                }
                if ($ll -match 'LIMPCLoginResult|game_state_taptostart|P33_StateEnterGame|P54_LoginOK|game_enter_city|https://lim-pc\.lilithgame\.com/#/loginSuccessToast') {
                    if ($state.Page -and $state.Page -ne "CLOSED") { break }
                    if ($state.NeedsManualAuth) { break }
                    $state.Page = "CLOSED"
                    $state.MainReady = $false
                    if ($ll -match 'LIMPCLoginResult|P54_LoginOK|game_enter_city|loginSuccessToast') {
                        $hasLimpcErr = ($ll -match 'LIMPCLoginResult' -and $ll -match '"code"\s*:\s*-?[1-9]\d*')
                        if (-not $hasLimpcErr) {
                            $state.LoginSucceeded = $true
                        }
                    }
                    break
                }
                if ($ll -match 'LimPCEventResult' -and $ll -match '"evt_code"\s*:\s*204110' -and $ll -match 'https://lim-pc\.lilithgame\.com/#/([a-zA-Z0-9_\-]+)') {
                    $evtPage = $matches[1]
                    if ($state.Page -eq "CLOSED") {
                        break
                    }
                    $state.Page = $evtPage
                    if ($evtPage -eq "main") {
                        $ageSec = if ($lnDt -gt [DateTime]::MinValue) { ([DateTime]::Now - $lnDt).TotalSeconds } else { 3.0 }
                        $stampTxt = if ($lnDt -gt [DateTime]::MinValue) { $lnDt.ToString("yyyy-MM-dd HH:mm:ss") } else { "READY" }
                        $state.LoginInitStamp = "LIMPC|$stampTxt"
                        if ($ageSec -ge 1.8) { $state.MainReady = $true }
                    } elseif ($evtPage -match '^(verify|secondary|security|risk|twoFactor|emailVerify|phoneVerify)$') {
                        $state.NeedsManualAuth = $true
                        $state.ManualAuthKind = if ($evtPage -ieq "phoneVerify") { "PHONE_VERIFY" } else { "2FA_CODE" }
                    }
                    break
                }
                if ($ll -match 'LIMPCInit\s') { break }
            }
        }
        catch {}
    }

    # 2. Detailed SDK bridge & CEF console logs strictly for the Box's active SDK (selected by Name -Descending to avoid NTFS open-handle LastWriteTimeUtc freeze)
    $boxSdkLog = Get-BoxSdkIds $accName
    $parkId = $boxSdkLog.ParkEnvId
    $logDirs = @(
        (Join-Path $accDir "Profile\.limpc\$parkId\log"),
        (Join-Path $accDir "save\limpc\$parkId\log")
    )
    $latestLog = $null
    $latestLogName = ""
    $latestBrowserLog = $null
    $latestBrowserName = ""
    foreach ($ld in $logDirs) {
        if (-not [System.IO.Directory]::Exists($ld)) { continue }
        try {
            $files = [System.IO.Directory]::GetFiles($ld, "log-*.txt")
            foreach ($fp in $files) {
                $fn = [System.IO.Path]::GetFileName($fp)
                if ($fn.StartsWith("log-browser-")) {
                    if ($fn -gt $latestBrowserName) {
                        $latestBrowserName = $fn
                        $latestBrowserLog = $fp
                    }
                } else {
                    if ($fn -gt $latestLogName) {
                        $latestLogName = $fn
                        $latestLog = $fp
                    }
                }
            }
        } catch {}
    }

    $sawLoginInitInDetail = $false
    $sawHistOut = $false
    $detailCaptchaDt = [DateTime]::MinValue
    $sawNewLoginSubmitInDetail = $false
    if ($latestLog) {
        try {
            $tail = [RoKWin32]::ReadFileTailLinesShared($latestLog, 350)
            $sawClosedInDetail = $false
            $sawCaptchaDoneInDetail = $false
            $sawNewLoginSubmit = $false
            $detailPage = ""
            for ($i = $tail.Count - 1; $i -ge 0; $i--) {
                $ln = $tail[$i]
                $lnDt = [DateTime]::MinValue
                if (-not (Test-SdkLogLineInCurrentRun $ln $procStartLocal ([ref]$lnDt))) { break }

                if (($state.CefHwnd -eq [IntPtr]::Zero) -and ($ln -match '"handle"\s*:\s*([1-9]\d*)')) {
                    try { $state.CefHwnd = [IntPtr]([int64]$matches[1]) } catch {}
                }
                if (($state.GameHwnd -eq [IntPtr]::Zero) -and ($ln -match 'Find game hwnd\(([1-9]\d*)\)')) {
                    try { $state.GameHwnd = [IntPtr]([int64]$matches[1]) } catch {}
                }
                if ($ln -match 'browser destroyed') {
                    $hasNewerDetailActivity = ($sawNewLoginSubmit -or [bool]$state.AuthErrorCode -or $state.NeedsManualAuth -or $sawHistOut -or ($detailPage -in @("main", "limSelectAccount", "userAgreement", "TERMS_MODAL")))
                    if ((-not $hasNewerDetailActivity) -and (-not $state.Page)) {
                        $state.Page = "CLOSED"
                        $state.MainReady = $false
                    }
                    continue
                }
                if ($ln -match 'close window succ|OnLoginEnd|LoginSucc|ShowLoginSuccToast|\[OUT\]before \[/park/v1/login/LoginStart\]\s*\{"code":0|https://lim-pc\.lilithgame\.com/#/loginSuccessToast') {
                    $isToastOrAutoLogin = ($ln -match 'ShowLoginSuccToast|\[OUT\]before \[/park/v1/login/LoginStart\]\s*\{"code":0|https://lim-pc\.lilithgame\.com/#/loginSuccessToast')
                    $hasNewerAuthActivity = ($sawNewLoginSubmit -or [bool]$state.AuthErrorCode -or $state.NeedsManualAuth -or ((-not $isToastOrAutoLogin) -and $sawHistOut) -or ($detailPage -in @("main", "limSelectAccount", "userAgreement", "TERMS_MODAL")))
                    if ($hasNewerAuthActivity) {
                        break
                    }
                    $sawClosedInDetail = $true
                    $state.Page = "CLOSED"
                    $state.MainReady = $false
                    $state.LoginSucceeded = $true
                    $state.HasCaptcha = $false
                    $state.NeedsManualAuth = $false
                    $state.ManualAuthKind = ""
                    $state.CaptchaStamp = ""
                    break
                }
                if ($ln -match 'captchaCallback|captcha_result.*"result"\s*:\s*"1"|captcha_success|verify_success|captcha_pass') {
                    $sawCaptchaDoneInDetail = $true
                    $subAgeC = if ($lnDt -gt [DateTime]::MinValue) { [Math]::Max(0.0, ([DateTime]::Now - $lnDt).TotalSeconds) } else { 1.0 }
                    if ($subAgeC -lt [double]$state.LastLoginSubmitAgeSec) { $state.LastLoginSubmitAgeSec = $subAgeC }
                }
                if ($ln -match '\[IN\]\s*\[LoginRequest\]|/v2/api/sdk/login') {
                    $state.LoginAttemptedInSession = $true
                    $sawNewLoginSubmit = $true
                    $sawNewLoginSubmitInDetail = $true
                    $subAgeR = if ($lnDt -gt [DateTime]::MinValue) { [Math]::Max(0.0, ([DateTime]::Now - $lnDt).TotalSeconds) } else { 1.0 }
                    if ($subAgeR -lt [double]$state.LastLoginSubmitAgeSec) { $state.LastLoginSubmitAgeSec = $subAgeR }
                    if (($state.LastLoginMode -eq 0) -and ($ln -match '\[IN\]\s*\[LoginRequest\]') -and ($ln -match '(?:\\"|")login_mode(?:\\"|")\s*:\s*(\d+)')) {
                        try { $state.LastLoginMode = [int]$matches[1] } catch {}
                    }
                }
                if (($state.LastClickStartType -eq 0) -and ($ln -match '(?:\\"|")event_name(?:\\"|")\s*:\s*(?:\\"|")clickStart(?:\\"|")') -and ($ln -match '(?:\\"|")type(?:\\"|")\s*:\s*(\d+)')) {
                    try { $state.LastClickStartType = [int]$matches[1] } catch {}
                }
                if ($ln -match '\bLoginInit\b') {
                    $sawLoginInitInDetail = $true
                }
                if ($ln -match '\[OUT\]after \[GetHistoricalAccount\]') {
                    $ageSec = if ($lnDt -gt [DateTime]::MinValue) { ([DateTime]::Now - $lnDt).TotalSeconds } else { 2.0 }
                    $tsStr = if ($lnDt -gt [DateTime]::MinValue) { $lnDt.ToString("yyyy-MM-dd HH:mm:ss.fff") } else { "READY" }
                    $state.LoginInitStamp = "$latestLog|$tsStr"
                    if ($state.Page -ne "CLOSED") {
                        $state.MainReady = ($ageSec -ge 1.0)
                    }
                    $sawHistOut = $true
                }
                if ((-not $sawClosedInDetail) -and (-not $sawCaptchaDoneInDetail) -and (-not $sawNewLoginSubmit) -and (-not $state.HasCaptcha) -and (
                    $ln -match '\[IN\]\s*\[(ShowCaptcha|OpenCaptcha|TCaptcha)\]|captcha_show' -or
                    $ln -match '"event_name"\s*:\s*"captcha_funnel".*show_captcha_page|show_captcha_page.*"event_name"\s*:\s*"captcha_funnel"' -or
                    $ln -match '(?:LoginRequest|\[NEWHTTP\]\s*RES\s*=>).*"code"\s*:\s*(?:135|11027)\b|"msg"\s*:\s*"need_captcha"'
                )) {
                    $capAgeDet = if ($lnDt -gt [DateTime]::MinValue) { ([DateTime]::Now - $lnDt).TotalSeconds } else { 5.0 }
                    if ($capAgeDet -le 960.0) {
                        $state.HasCaptcha = $true
                        $state.NeedsManualAuth = $true
                        if (-not $state.ManualAuthKind) { $state.ManualAuthKind = "CAPTCHA" }
                        $state.CaptchaStamp = "$latestLog|$ln"
                        $detailCaptchaDt = $lnDt
                    }
                }
                if ((-not $sawClosedInDetail) -and ($ln -match '(?:LoginRequest|\[NEWHTTP\]\s*RES\s*=>).*"code"\s*:\s*11030\b|"msg"\s*:\s*"userCanceling"')) {
                    $state.NeedsManualAuth = $true
                    if (-not $state.ManualAuthKind) { $state.ManualAuthKind = "ACCOUNT_CANCELING" }
                }
                if ((-not $sawClosedInDetail) -and (
                    $ln -match '(?:evt_code["\s:]*204110|OnNavigateState|CreateBrowser).*https://lim-pc\.lilithgame\.com/#/(verify|secondary|security|risk|twoFactor|emailVerify|phoneVerify)\b' -or
                    $ln -match '"(?:func|method)"\s*:\s*"[^"]*(?:SecondaryVerify|EmailVerify|SmsVerify|PhoneVerify|RiskVerify)[^"]*"' -or
                    ($ln -match '"event_name"\s*:\s*"verifycode_funnel"' -and $ln -match '(?i)(?:secondary|risk|twoFactor|emailVerify|phoneVerify|SecondaryVerify|EmailVerify|SmsVerify|PhoneVerify|RiskVerify)')
                )) {
                    $state.NeedsManualAuth = $true
                    if (-not $state.ManualAuthKind) {
                        $state.ManualAuthKind = if ($ln -match '(?i)phoneVerify|SmsVerify|PhoneVerify') { "PHONE_VERIFY" } else { "2FA_CODE" }
                    }
                }
                if ((-not $sawClosedInDetail) -and (-not $sawNewLoginSubmit) -and (-not $state.AuthErrorCode) -and (
                    $ln -match '(?:\[OUT\]before \[LoginRequest\]|\[NEWHTTP\]\s*RES\s*=>|"func"\s*:\s*"LoginRequest").*"result"\s*:\s*(\{[^}]+\})'
                )) {
                    $resJsonBody = $matches[1]
                    $eCode = ""
                    $eMsg = ""
                    if ($resJsonBody -match '"code"\s*:\s*(\d+)') { $eCode = $matches[1] }
                    if ($resJsonBody -match '"msg"\s*:\s*"([^"]*)"') { $eMsg = $matches[1] }
                    if ($eCode -and ($eCode -notin @("0", "135", "11027", "11030"))) {
                        $mappedErr = switch ($eCode) {
                            { $_ -in @("11025", "11401", "11402") } { "INVALID_CREDENTIALS"; break }
                            "11404" { "TOKEN_EXPIRED"; break }
                            "11012" { "INVALID_EMAIL_FORMAT"; break }
                            "11013" { "ACCOUNT_NOT_REGISTERED"; break }
                            "11006" { "ACCOUNT_BANNED"; break }
                            "12017" { "ACCOUNT_STATUS_ERROR"; break }
                            { $_ -in @("11202", "11203", "11204") } { "CANNOT_LOGIN"; break }
                            "11009" { "RATE_LIMITED"; break }
                            default { "AUTH_ERROR_$eCode" }
                        }
                        $state.AuthErrorCode = $mappedErr
                        $state.AuthErrorMsg  = if ($eMsg) { "$eMsg ($eCode)" } else { "SDK Error $eCode" }
                    }
                }
                if ((-not $detailPage) -and ($ln -match 'showUserServicePage|showPrivacyPolicyPage')) {
                    $detailPage = "TERMS_MODAL"
                    $state.ModalSignature = "$latestLog|$ln"
                }
                if ((-not $detailPage) -and ($ln -match 'https://lim-pc\.lilithgame\.com/#/([a-zA-Z0-9_\-]+)')) {
                    $detailPage = $matches[1]
                }
                if ((-not $detailPage) -and ($ln -match 'OnEulaConfirm')) {
                    $detailPage = "main"
                }
                if ($ln -match '\[lifecycle\] park init limpc ver =') {
                    break
                }
            }
            if ((-not $detailPage) -and $sawHistOut) {
                $detailPage = "main"
            }
            if ($sawLoginInitInDetail -and (-not $sawHistOut) -and (-not $sawClosedInDetail) -and $state.Page -ne "CLOSED") {
                $state.MainReady = $false
            }
            if (-not $sawClosedInDetail -and $state.Page -ne "CLOSED" -and $detailPage) {
                if ($detailPage -eq "TERMS_MODAL" -or $detailPage -eq "limSelectAccount" -or (-not $state.Page)) {
                    $state.Page = $detailPage
                }
            }
        }
        catch {}
    }

    if ($state.Page -ne "CLOSED" -and $latestBrowserLog) {
        try {
            $bTail = [RoKWin32]::ReadFileTailLinesShared($latestBrowserLog, 100)
            $sawCaptchaDone = $false
            for ($bi = $bTail.Count - 1; $bi -ge 0; $bi--) {
                $bln = $bTail[$bi]
                $bDt = [DateTime]::MinValue
                if (-not (Test-SdkLogLineInCurrentRun $bln $procStartLocal ([ref]$bDt))) { break }
                if ($bln -match 'LoginSucc|close window succ|OnLoginEnd|https://lim-pc\.lilithgame\.com/#/loginSuccessToast') {
                    $isNewerThanDetailCaptcha = ($state.HasCaptcha -and ($detailCaptchaDt -gt [DateTime]::MinValue) -and ($bDt -ge $detailCaptchaDt) -and (-not $state.AuthErrorCode) -and (-not $sawNewLoginSubmitInDetail))
                    $hasNewerBrowserAuth = ([bool]$state.AuthErrorCode -or (($state.NeedsManualAuth) -and (-not $isNewerThanDetailCaptcha)) -or $state.MainReady -or ($state.Page -in @("main", "limSelectAccount", "userAgreement", "TERMS_MODAL")))
                    if ($hasNewerBrowserAuth) {
                        break
                    }
                    $sawCaptchaDone = $true
                    $state.LoginSucceeded = $true
                    $state.HasCaptcha = $false
                    $state.NeedsManualAuth = $false
                    $state.ManualAuthKind = ""
                    $state.CaptchaStamp = ""
                    $state.Page = "CLOSED"
                    $state.MainReady = $false
                    break
                }
                if ($bln -match 'captchaCallback|captcha_result.*"result"\s*:\s*"1"|captcha_success|verify_success|captcha_pass') {
                    $sawCaptchaDone = $true
                    $subAgeB = if ($bDt -gt [DateTime]::MinValue) { [Math]::Max(0.0, ([DateTime]::Now - $bDt).TotalSeconds) } else { 1.0 }
                    if ($subAgeB -lt [double]$state.LastLoginSubmitAgeSec) { $state.LastLoginSubmitAgeSec = $subAgeB }
                }
                elseif ((-not $sawCaptchaDone) -and (-not $state.HasCaptcha) -and (
                    $bln -match 'turing\.captcha\.gtimg\.com|drag_ele\.html|TCaptcha|geetest|captcha_show' -or
                    $bln -match '"event_name"\s*:\s*"captcha_funnel".*show_captcha_page|show_captcha_page.*"event_name"\s*:\s*"captcha_funnel"'
                )) {
                    $capAge = if ($bDt -gt [DateTime]::MinValue) { ([DateTime]::Now - $bDt).TotalSeconds } else { 5.0 }
                    if ($capAge -le 960.0) {
                        $state.HasCaptcha = $true
                        $state.NeedsManualAuth = $true
                        if (-not $state.ManualAuthKind) { $state.ManualAuthKind = "CAPTCHA" }
                        $state.CaptchaStamp = "$latestBrowserLog|$bln"
                    }
                }
                if ($bln -match '(?:OnNavigateState|CreateBrowser).*https://lim-pc\.lilithgame\.com/#/(verify|secondary|security|risk|twoFactor|emailVerify|phoneVerify)\b') {
                    $state.NeedsManualAuth = $true
                    if (-not $state.ManualAuthKind) {
                        $state.ManualAuthKind = if ($bln -match '(?i)phoneVerify') { "PHONE_VERIFY" } else { "2FA_CODE" }
                    }
                }
                if ((-not $state.Page) -and ($bln -match 'https://lim-pc\.lilithgame\.com/#/([a-zA-Z0-9_\-]+)')) {
                    $state.Page = $matches[1]
                }
                if ((-not $state.MainReady) -and (-not ($sawLoginInitInDetail -and (-not $sawHistOut))) -and ($bln -match 'GetHistoricalAccount')) {
                    $ageSec = if ($bDt -gt [DateTime]::MinValue) { ([DateTime]::Now - $bDt).TotalSeconds } else { 2.0 }
                    if (-not $state.Page) { $state.Page = "main" }
                    if ($ageSec -ge 1.0) {
                        $state.MainReady = $true
                        if (-not $state.LoginInitStamp) {
                            $tsB = if ($bDt -gt [DateTime]::MinValue) { $bDt.ToString("yyyy-MM-dd HH:mm:ss.fff") } else { "READY" }
                            $state.LoginInitStamp = "$latestBrowserLog|$tsB"
                        }
                    }
                }
                if ($bln -match 'OnCreateBrowser') { break }
            }
        }
        catch {}
    }

    if ($liveGameHwnd -ne [IntPtr]::Zero -and $state.Page -ne "CLOSED") {
        $cefOverlayVis = [RoKWin32]::HasVisibleCefOverlay($liveGameHwnd, $state.CefHwnd)
        $state.HasLiveWindow = [bool]($state.MainReady -or $cefOverlayVis -or $state.Page -eq "userAgreement" -or $state.Page -eq "TERMS_MODAL" -or $state.Page -eq "limSelectAccount")
        if ($state.HasLiveWindow -and (-not $state.Page) -and $state.MainReady) {
            $state.Page = "main"
        }
    }
    $script:LimpcStateCache[$accName] = @{ At = [DateTime]::UtcNow; State = $state }
    return $state
}

$script:LimpcTokenCache = @{}

function Test-BoxHasSavedLimpcToken([string]$accName, [string]$expectedUsername = "") {
    if (-not $accName) { return $false }
    $expNorm = if ($expectedUsername) { $expectedUsername.Trim().ToLowerInvariant() } else { "" }
    $boundNorm = ""
    if ($expNorm) {
        try {
            $meta = Get-AccountMeta
            if ($meta.ContainsKey($accName) -and $meta[$accName].BoundUsername) {
                $boundNorm = ([string]$meta[$accName].BoundUsername).Trim().ToLowerInvariant()
                if ($boundNorm -and $boundNorm -ne $expNorm) {
                    return $false
                }
            }
        } catch {}
    }
    $sdkInfo = Get-BoxSdkIds $accName
    $sdkAppId = $sdkInfo.AppId
    $accDir = Join-Path $AccountsRoot $accName
    $paths = @(
        (Join-Path $accDir "Profile\.limpc\$sdkAppId\prod\acif.dat"),
        (Join-Path $accDir "save\limpc\$sdkAppId\prod\acif.dat")
    )
    $stamp = ""
    foreach ($fp in $paths) { $stamp += ([RoKWin32]::GetFileStampFast($fp) + "|") }
    $cacheKey = "$accName|$sdkAppId|$expNorm|$boundNorm"
    if ($script:LimpcTokenCache.ContainsKey($cacheKey)) {
        $ce = $script:LimpcTokenCache[$cacheKey]
        if ($ce.Stamp -eq $stamp) { return [bool]$ce.HasTok }
    }
    $found = $false
    foreach ($fp in $paths) {
        if ([System.IO.File]::Exists($fp)) {
            try {
                $rawB = [System.IO.File]::ReadAllBytes($fp)
                $dec = ConvertFrom-LimpcAcifBytes $rawB
                if ($dec -and $dec -match '"app_token"\s*:\s*"[^"]{6,}"') {
                    if (-not $expNorm) {
                        $found = $true
                        break
                    }
                    if (Test-AcifJsonMatchesUsername $dec $expNorm $boundNorm) {
                        $found = $true
                        break
                    }
                }
            }
            catch {}
        }
    }
    $script:LimpcTokenCache[$cacheKey] = @{ Stamp = $stamp; HasTok = $found }
    return $found
}

function Get-BoxCurrentLimpcBrowserUrl([string]$accName) {
    $st = Get-BoxCurrentLimpcState $accName
    return [string]$st.Page
}

function Invoke-ClickNormalizedForeground([IntPtr]$hwnd, [double]$nx, [double]$ny, [IntPtr]$cefHwnd = [IntPtr]::Zero) {
    if ($hwnd -eq [IntPtr]::Zero -and $cefHwnd -eq [IntPtr]::Zero) { return $false }
    return [RoKWin32]::ClickCefNormalizedPoint($hwnd, $cefHwnd, $nx, $ny)
}

function Invoke-ClickLoginCardPixel([IntPtr]$hwnd, [int]$dxFromCenter, [int]$yFromTop, [IntPtr]$cefHwnd = [IntPtr]::Zero) {
    if ($hwnd -eq [IntPtr]::Zero -and $cefHwnd -eq [IntPtr]::Zero) { return $false }
    return [RoKWin32]::ClickCardPixel($hwnd, $cefHwnd, $dxFromCenter, $yFromTop)
}

function Lock-BoxImmediateSessionBackup([string]$accName) {
    if (-not $accName) { return $false }
    if (-not $script:SessionLockedInRun) { $script:SessionLockedInRun = @{} }
    $sdkIdPre = (Get-BoxSdkIds $accName).AppId
    $accDirPre = Join-Path $AccountsRoot $accName
    $pAcifPre = Join-Path $accDirPre "Profile\.limpc\$sdkIdPre\prod\acif.dat"
    $sAcifPre = Join-Path $accDirPre "save\limpc\$sdkIdPre\prod\acif.dat"
    $curAcifStamp = ([RoKWin32]::GetFileStampFast($pAcifPre) + "|" + [RoKWin32]::GetFileStampFast($sAcifPre))
    if ($script:SessionLockedInRun.ContainsKey($accName) -and ($script:SessionLockedInRun[$accName] -eq $curAcifStamp)) { return $true }
    try {
        # Stamp BoundUsername FIRST before inspecting/backing up acif.dat, and NEVER overwrite live acif.dat with empty EULA defaults while running!
        $metaLock = Get-AccountMeta
        $enLock = Ensure-AccountMetaEntry $metaLock $accName
        $isGuestLock = Test-IsBoxGuestAutoAccount $enLock
        if ((-not $isGuestLock) -and (-not [string]::IsNullOrWhiteSpace([string]$enLock.Username)) -and ([string]$enLock.BoundUsername -ine [string]$enLock.Username)) {
            $enLock.BoundUsername = [string]$enLock.Username
            $metaLock[$accName] = $enLock
            Save-AccountMeta $metaLock
            if ($script:LimpcTokenCache) { $script:LimpcTokenCache.Clear() }
        }
        if (-not (Test-BoxHasSavedLimpcToken $accName $(if (-not $isGuestLock) { [string]$enLock.Username } else { "" }))) {
            return $false
        }
        $accDir = Join-Path $AccountsRoot $accName
        # Mirror live token-bearing acif.dat between Profile\.limpc and save\limpc strictly for the Box's active SDK (newest valid token wins)
        $sdkId = (Get-BoxSdkIds $accName).AppId
        $pAcif = Join-Path $accDir "Profile\.limpc\$sdkId\prod\acif.dat"
        $sAcif = Join-Path $accDir "save\limpc\$sdkId\prod\acif.dat"
        $pHasTok = $false; $pTicks = -1L; $pDec = ""
        $sHasTok = $false; $sTicks = -1L; $sDec = ""
        if ([System.IO.File]::Exists($pAcif)) {
            try {
                $pDec = ConvertFrom-LimpcAcifBytes ([System.IO.File]::ReadAllBytes($pAcif))
                $pHasTok = [bool]($pDec -and ($pDec -match '"app_token"\s*:\s*"[^"]{6,}"'))
                $pTicks = (Get-Item $pAcif).LastWriteTimeUtc.Ticks
            } catch {}
        }
        if ([System.IO.File]::Exists($sAcif)) {
            try {
                $sDec = ConvertFrom-LimpcAcifBytes ([System.IO.File]::ReadAllBytes($sAcif))
                $sHasTok = [bool]($sDec -and ($sDec -match '"app_token"\s*:\s*"[^"]{6,}"'))
                $sTicks = (Get-Item $sAcif).LastWriteTimeUtc.Ticks
            } catch {}
        }
        $bestDec = ""
        if ($pHasTok -and ((-not $sHasTok) -or ($pTicks -ge $sTicks))) {
            $bestDec = $pDec
            $sDir = Split-Path -Parent $sAcif
            if (-not [System.IO.Directory]::Exists($sDir)) { [void](New-Item -ItemType Directory -Path $sDir -Force) }
            Copy-Item -LiteralPath $pAcif -Destination $sAcif -Force -ErrorAction SilentlyContinue
        } elseif ($sHasTok) {
            $bestDec = $sDec
            $pDir = Split-Path -Parent $pAcif
            if (-not [System.IO.Directory]::Exists($pDir)) { [void](New-Item -ItemType Directory -Path $pDir -Force) }
            Copy-Item -LiteralPath $sAcif -Destination $pAcif -Force -ErrorAction SilentlyContinue
        }
        $rep = Get-RealBoxSaveReport $accName $accDir $true
        $lockAppUid = if ($rep -and $rep.AppUid -match '^[1-9]\d+$') { [string]$rep.AppUid } else { "" }
        if ((-not $lockAppUid) -and $bestDec -and ($bestDec -match '"app_uid"\s*:\s*([1-9]\d+)')) {
            $lockAppUid = $matches[1]
        }
        if ($lockAppUid) {
            [void](Backup-BoxSdkSession $accName $lockAppUid)
        }
        $newAcifStamp = ([RoKWin32]::GetFileStampFast($pAcif) + "|" + [RoKWin32]::GetFileStampFast($sAcif))
        $script:SessionLockedInRun[$accName] = $newAcifStamp
        Write-AppLog $accName (U "[SDK] \u0110\u00e3 l\u01b0u c\u1ed1 \u0111\u1ecbnh phi\u00ean \u0111\u0103ng nh\u1eadp v\u0129nh vi\u1ec5n -> T\u1eeb l\u1ea7n m\u1edf sau v\u00e0o th\u1eb3ng Game kh\u00f4ng c\u1ea7n x\u00e1c minh l\u1ea1i.")
        return $true
    }
    catch {}
    return $false
}

function Invoke-GuestQuickLoginForBox([string]$accName) {
    if (-not $accName) { return $false }
    $running = Get-RunningAccountProcesses $true
    if (-not $running.ContainsKey($accName)) { return $false }
    $hwnd = $running[$accName].Handle
    if ($hwnd -eq [IntPtr]::Zero) { return $false }

    $sdkSt = Get-BoxCurrentLimpcState $accName $true
    if ($sdkSt.HasCaptcha) {
        if ($script:SdkCaptchaNoticeStamp[$accName] -ne $sdkSt.CaptchaStamp) {
            $script:SdkCaptchaNoticeStamp[$accName] = $sdkSt.CaptchaStamp
            Write-AppLog $accName (U "[SDK] C\u1eeda s\u1ed5 Game \u0111ang hi\u1ec3n th\u1ecb Captcha -> T\u1ea1m d\u1eebng click ng\u1ea7m \u0111\u1ec3 b\u1ea1n k\u00e9o tr\u1ef1c ti\u1ebfp.")
        }
        return $false
    }
    if ($sdkSt.NeedsManualAuth -or $sdkSt.AuthErrorCode -or $sdkSt.LoginSucceeded) {
        return $false
    }
    if ($sdkSt.LoginAttemptedInSession -and ($null -ne $sdkSt.LastLoginSubmitAgeSec) -and ([double]$sdkSt.LastLoginSubmitAgeSec -lt 25.0)) {
        return $false
    }

    if ([RoKWin32]::IsIconic($hwnd)) {
        [RoKWin32]::ShowWindow($hwnd, 4) | Out-Null
        Start-Sleep -Milliseconds 150
    }

    if (-not $sdkSt.HasLiveWindow) {
        return $false
    }

    if ($sdkSt.Page -eq "limSelectAccount") {
        [void](Invoke-ClickNormalizedForeground $hwnd 0.50 0.58 $sdkSt.CefHwnd)
        Write-AppLog $accName (U "[T\u1ef1 \u0110\u1ed9ng SDK] Box \u0111\u00e3 c\u00f3 t\u00e0i kho\u1ea3n l\u01b0u s\u1eb5n -> B\u1ea5m v\u00e0o th\u1eb3ng t\u00e0i kho\u1ea3n c\u0169 (kh\u00f4ng ch\u1ecdn l\u1ea1i TK Kh\u00e1ch).")
        return $true
    }

    if ($sdkSt.Page -eq "userAgreement") {
        [void](Invoke-ClickNormalizedForeground $hwnd 0.50 0.57 $sdkSt.CefHwnd)
        Start-Sleep -Milliseconds 1150
        $sdkSt = Get-BoxCurrentLimpcState $accName $true
        if ($sdkSt.HasCaptcha -or $sdkSt.NeedsManualAuth -or $sdkSt.AuthErrorCode -or $sdkSt.LoginSucceeded) {
            return $false
        }
    }
    elseif ($sdkSt.Page -eq "TERMS_MODAL") {
        [void](Invoke-ClickNormalizedForeground $hwnd 0.82 0.06 $sdkSt.CefHwnd)
        Start-Sleep -Milliseconds 300
        $sdkSt = Get-BoxCurrentLimpcState $accName $true
    }

    $cefHwnd = [RoKWin32]::ResolveCefInputWindow($hwnd, $sdkSt.CefHwnd)
    if ($cefHwnd -eq [IntPtr]::Zero -or (-not [RoKWin32]::IsWindow($cefHwnd))) { $cefHwnd = $hwnd }
    $rcCef = New-Object RoKWin32+RECT
    [void][RoKWin32]::GetClientRect($cefHwnd, [ref]$rcCef)
    $cefH = $rcCef.Bottom - $rcCef.Top
    $cefW = $rcCef.Right - $rcCef.Left
    if ($cefH -le 20 -or $cefW -le 20) {
        [void][RoKWin32]::GetClientRect($hwnd, [ref]$rcCef)
        $cefH = $rcCef.Bottom - $rcCef.Top
        $cefW = $rcCef.Right - $rcCef.Left
    }
    $initKey = if ($sdkSt.LoginInitStamp) { $sdkSt.LoginInitStamp } else { "LIVE_$accName" }
    try { [void](Enable-BoxAutoCivilizationSave $accName) } catch {}

    # Scroll .cardContent to its bottom stop so both the ( ) agreement circle and [Guest Login] sit at exact bottom-anchored Y positions across all resolutions
    [void][RoKWin32]::ScrollCardAtCenter($hwnd, $cefHwnd, -1440)
    Start-Sleep -Milliseconds 340

    $visGuest = $null
    try {
        $rawVisG = Invoke-InspectLoginCardState $hwnd $sdkSt.CefHwnd
        $visGuest = Parse-LoginCardVisualState $rawVisG
    } catch {}

    $cardBottom = if ($cefH -le 625) { $cefH } else { [int](($cefH + 625) / 2) }
    $guestAgrOff = if ($script:LoginCardLayout.ContainsKey("GuestAgreementBottomOff")) { [int]$script:LoginCardLayout.GuestAgreementBottomOff } else { 339 }
    $agrDx = [int]$script:LoginCardLayout.AgreementDx
    $circleY = [Math]::Max(24, $cardBottom - $guestAgrOff)
    $guestY  = [Math]::Max(60, $cardBottom - 182)
    if ($visGuest -and $visGuest.CardDetected -and [int]$visGuest.SubmitY -gt 40) {
        $gScale = if (([int]$visGuest.CardRight - [int]$visGuest.CardLeft) -gt 100) { ([double]([int]$visGuest.CardRight - [int]$visGuest.CardLeft)) / 460.0 } else { 1.0 }
        $agrDx   = [int][Math]::Round([double]$script:LoginCardLayout.AgreementDx * $gScale)
        $circleY = [Math]::Max(24, [int]$visGuest.SubmitY - [int][Math]::Round(100.0 * $gScale))
        $guestY  = [Math]::Min([Math]::Max(60, $cefH - 24), [int]$visGuest.SubmitY + [int][Math]::Round(58.0 * $gScale))
    }

    # Check ( ) agreement circle if not yet checked in this LoginInit, OR if no LoginRequest has ever fired yet (proving agreeReadMe was still unchecked)
    if (($script:SdkReadmeCheckedStamp[$accName] -ne $initKey) -or (-not $sdkSt.LoginAttemptedInSession)) {
        [void](Invoke-ClickLoginCardPixel $hwnd $agrDx $circleY $cefHwnd)
        $script:SdkReadmeCheckedStamp[$accName] = $initKey
        Start-Sleep -Milliseconds 240
        $postAgreeGuest = Get-BoxCurrentLimpcState $accName $true
        if ($postAgreeGuest.Page -eq "TERMS_MODAL") {
            [void](Invoke-ClickNormalizedForeground $hwnd 0.82 0.06 $cefHwnd)
            $script:SdkReadmeCheckedStamp[$accName] = ""
            Write-AppLog $accName (U "[TK Kh\u00e1ch] M\u1edf nh\u1ea7m b\u1ea3ng \u0110i\u1ec1u kho\u1ea3n (TERMS_MODAL) -> \u0110\u00e3 \u0111\u00f3ng [X] & h\u1ee7y l\u01b0\u1ee3t click n\u00e0y.")
            return $false
        }
    }
    [void](Invoke-ClickLoginCardPixel $hwnd 0 $guestY $cefHwnd)
    Write-AppLog $accName (U "[TK Kh\u00e1ch] \u0110\u00e3 t\u1ef1 cu\u1ed9n ng\u1ea7m, t\u00edch \u0110\u1ed3ng \u00fd & b\u1ea5m [Guest Login] v\u00e0o TK Kh\u00e1ch c\u1ee7a Box.")
    return $true
}

$script:LoginCardLayout = @{
    AgreementDx             = -183
    AgreementBottomOff      = 353
    GuestAgreementBottomOff = 339
    PassTabDx               = 95
    PassTabTopY             = 176
    UserDx                  = 0
    UserTopY                = 231
    PassDx                  = -30
    PassTopY                = 299
    SubmitDx                = 0
    SubmitBottomOffset      = 256
}

function Parse-LoginCardVisualState([string]$raw) {
    $res = @{
        CardDetected = $false
        ActiveTab    = "UNKNOWN"
        CardLeft     = 0
        CardTop      = 0
        CardRight    = 0
        CardBottom   = 0
        PassTabDx    = 0
        PassTabY     = 0
        SubmitY      = 0
        W            = 0
        H            = 0
    }
    if ([string]::IsNullOrWhiteSpace($raw)) { return $res }
    $parts = $raw.Trim().Split('|')
    if ($parts.Count -lt 11) { return $res }
    $status = $parts[0].Trim().ToUpperInvariant()
    $tab = $parts[1].Trim().ToUpperInvariant()
    if ($tab -in @("CODE_LOGIN", "PASS_LOGIN", "UNKNOWN")) {
        $res.ActiveTab = $tab
    }
    $n = 0
    if ([int]::TryParse($parts[2], [ref]$n)) { $res.CardLeft = $n }
    if ([int]::TryParse($parts[3], [ref]$n)) { $res.CardTop = $n }
    if ([int]::TryParse($parts[4], [ref]$n)) { $res.CardRight = $n }
    if ([int]::TryParse($parts[5], [ref]$n)) { $res.CardBottom = $n }
    if ([int]::TryParse($parts[6], [ref]$n)) { $res.PassTabDx = $n }
    if ([int]::TryParse($parts[7], [ref]$n)) { $res.PassTabY = $n }
    if ([int]::TryParse($parts[8], [ref]$n)) { $res.SubmitY = $n }
    if ([int]::TryParse($parts[9], [ref]$n)) { $res.W = $n }
    if ([int]::TryParse($parts[10], [ref]$n)) { $res.H = $n }
    $res.CardDetected = ($status -eq "DETECTED")
    return $res
}

function Get-LoginCardClickPlan([int]$cefW, [int]$cefH, [hashtable]$visualInfo = $null, [int]$overridePassTabY = -1) {
    $hasVis = ($null -ne $visualInfo -and ($visualInfo.CardDetected -eq $true))
    $scale = 1.0
    if ($hasVis -and ([int]$visualInfo.CardRight - [int]$visualInfo.CardLeft) -gt 100) {
        $scale = ([double]([int]$visualInfo.CardRight - [int]$visualInfo.CardLeft)) / 460.0
    } elseif ($cefW -le 0 -or $cefW -ge 460) {
        $scale = 1.0
    } elseif ($cefW -ge 371) {
        $scale = ([double]$cefW * 0.95) / 460.0
    } elseif ($cefW -ge 316) {
        $scale = 0.9
    } elseif ($cefW -ge 291) {
        $scale = 0.8
    } elseif ($cefW -ge 251) {
        $scale = 0.7
    } elseif ($cefW -ge 236) {
        $scale = 0.66
    } else {
        $scale = 0.56
    }

    if ($hasVis -and ([int]$visualInfo.CardBottom -gt [int]$visualInfo.CardTop)) {
        $cardTop = [int]$visualInfo.CardTop
        $cardBottom = [int]$visualInfo.CardBottom
    } else {
        $cardTop = if ($cefH -le 660) { 0 } else { [int](($cefH - 660) / 2) }
        $cardBottom = if ($cefH -le 660) { $cefH } else { [int](($cefH + 660) / 2) }
    }

    $defaultPassTabY = $cardTop + [int][Math]::Round([double]$script:LoginCardLayout.PassTabTopY * $scale)
    $passTabDx = if ($hasVis -and [int]$visualInfo.PassTabDx -gt 0) {
        [int]$visualInfo.PassTabDx
    } else {
        [int][Math]::Round([double]$script:LoginCardLayout.PassTabDx * $scale)
    }
    $passTabY = if ($overridePassTabY -gt 0) {
        [int]$overridePassTabY
    } elseif ($hasVis -and [int]$visualInfo.PassTabY -gt 0) {
        [int]$visualInfo.PassTabY
    } else {
        $defaultPassTabY
    }

    $probeCandidates = @(
        $passTabY,
        ($cardTop + [int][Math]::Round(158.0 * $scale)),
        ($cardTop + [int][Math]::Round(192.0 * $scale)),
        $defaultPassTabY
    )
    $probeYs = New-Object System.Collections.Generic.List[int]
    foreach ($py in $probeCandidates) {
        $iy = [int]$py
        if ($iy -gt 0 -and (-not $probeYs.Contains($iy))) {
            [void]$probeYs.Add($iy)
        }
    }

    $deltaY = $passTabY - $defaultPassTabY
    $userY = $cardTop + [int][Math]::Round([double]$script:LoginCardLayout.UserTopY * $scale) + $deltaY
    $passY = $cardTop + [int][Math]::Round([double]$script:LoginCardLayout.PassTopY * $scale) + $deltaY
    $agreementDx = [int][Math]::Round([double]$script:LoginCardLayout.AgreementDx * $scale)
    $agreementY = [Math]::Max(24, $cardBottom - [int][Math]::Round([double]$script:LoginCardLayout.AgreementBottomOff * $scale))
    $userDx = [int][Math]::Round([double]$script:LoginCardLayout.UserDx * $scale)
    $passDx = [int][Math]::Round([double]$script:LoginCardLayout.PassDx * $scale)
    $submitDx = [int][Math]::Round([double]$script:LoginCardLayout.SubmitDx * $scale)
    $submitY = if ($hasVis -and [int]$visualInfo.SubmitY -gt 0) {
        [int]$visualInfo.SubmitY
    } else {
        [Math]::Max(60, $cardBottom - [int][Math]::Round([double]$script:LoginCardLayout.SubmitBottomOffset * $scale))
    }

    return @{
        Scale           = $scale
        CardTop         = $cardTop
        CardBottom      = $cardBottom
        DefaultPassTabY = $defaultPassTabY
        DeltaY          = $deltaY
        PassTabDx       = $passTabDx
        PassTabY        = $passTabY
        PassTabProbeYs  = @($probeYs.ToArray())
        UserDx          = $userDx
        UserY           = $userY
        PassDx          = $passDx
        PassY           = $passY
        AgreementDx     = $agreementDx
        AgreementY      = $agreementY
        SubmitDx        = $submitDx
        SubmitY         = $submitY
    }
}

function Invoke-InspectLoginCardState([IntPtr]$hwnd, [IntPtr]$cefHwnd = [IntPtr]::Zero) {
    try {
        if (("RoKWin32" -as [type]) -and ([RoKWin32].GetMethod("InspectLoginCardState"))) {
            return [string]([RoKWin32]::InspectLoginCardState($hwnd, $cefHwnd))
        }
    } catch {}
    return "UNAVAILABLE|UNKNOWN|0|0|0|0|0|0|0|0|0"
}

function Invoke-EnsurePassLoginTabForBox([string]$accName, [IntPtr]$hwnd, [IntPtr]$cefHwnd, [int]$cefW, [int]$cefH, [int]$probeIndex = 0) {
    $raw = Invoke-InspectLoginCardState $hwnd $cefHwnd
    $vis = Parse-LoginCardVisualState $raw
    $plan = Get-LoginCardClickPlan $cefW $cefH $vis
    if ($vis.ActiveTab -eq "PASS_LOGIN") {
        return @{
            Ok        = $true
            ActiveTab = "PASS_LOGIN"
            Visual    = $vis
            Plan      = $plan
        }
    }

    $candidates = @($plan.PassTabProbeYs)
    if ($candidates.Count -eq 0) {
        $candidates = @([int]$plan.PassTabY)
    }

    $chosenY = if ($vis.CardDetected) {
        [int]$plan.PassTabY
    } else {
        $idx = [Math]::Abs([int]$probeIndex) % $candidates.Count
        [int]$candidates[$idx]
    }
    $plan = Get-LoginCardClickPlan $cefW $cefH $vis $chosenY

    [void](Invoke-ClickLoginCardPixel $hwnd ([int]$plan.PassTabDx) $chosenY $cefHwnd)
    Start-Sleep -Milliseconds 180

    $rawAfter = Invoke-InspectLoginCardState $hwnd $cefHwnd
    $visAfter = Parse-LoginCardVisualState $rawAfter
    if ($visAfter.ActiveTab -eq "PASS_LOGIN") {
        $plan = Get-LoginCardClickPlan $cefW $cefH $visAfter $chosenY
        return @{
            Ok        = $true
            ActiveTab = "PASS_LOGIN"
            Visual    = $visAfter
            Plan      = $plan
        }
    }

    $winningY = $chosenY
    if ($visAfter.CardDetected -and $visAfter.ActiveTab -eq "CODE_LOGIN") {
        $probeClicks = 0
        foreach ($candY in $candidates) {
            if ([int]$candY -eq $chosenY) { continue }
            if ($probeClicks -ge 3) { break }
            $probeClicks++
            $winningY = [int]$candY
            [void](Invoke-ClickLoginCardPixel $hwnd ([int]$plan.PassTabDx) $winningY $cefHwnd)
            Start-Sleep -Milliseconds 180
            $rawAfter = Invoke-InspectLoginCardState $hwnd $cefHwnd
            $visAfter = Parse-LoginCardVisualState $rawAfter
            if ($visAfter.ActiveTab -eq "PASS_LOGIN") {
                $plan = Get-LoginCardClickPlan $cefW $cefH $visAfter $winningY
                return @{
                    Ok        = $true
                    ActiveTab = "PASS_LOGIN"
                    Visual    = $visAfter
                    Plan      = $plan
                }
            }
            if (-not $visAfter.CardDetected -or $visAfter.ActiveTab -ne "CODE_LOGIN") {
                break
            }
        }
    }

    if ($visAfter.CardDetected -and $visAfter.ActiveTab -eq "CODE_LOGIN") {
        return @{
            Ok        = $false
            ActiveTab = "CODE_LOGIN"
            Reason    = "PASS_TAB_NOT_ACTIVE"
            Visual    = $visAfter
            Plan      = $plan
        }
    }

    $plan = Get-LoginCardClickPlan $cefW $cefH $visAfter $winningY
    return @{
        Ok        = $true
        ActiveTab = if ($visAfter.ActiveTab) { [string]$visAfter.ActiveTab } else { "UNKNOWN" }
        Visual    = $visAfter
        Plan      = $plan
    }
}

function Update-BoxLoginStatus([string]$accName, [string]$status, [string]$reason = "", [bool]$saveToDisk = $true) {
    $allowed = @("", "PENDING", "LAUNCHING", "LOGGING_IN", "MANUAL_AUTH", "LOGGED_IN", "FAILED")
    if ($allowed -notcontains $status) {
        throw "Invalid LoginStatus: $status"
    }
    if (-not $accName) { return $null }
    $meta = Get-AccountMeta
    $entry = Ensure-AccountMetaEntry $meta $accName
    $entry.LoginStatus = $status
    $entry.LoginStatusReason = if ($null -ne $reason) { [string]$reason } else { "" }
    if ($status -in @("LOGGED_IN", "FAILED")) {
        $entry.LastLoginUtc = [DateTime]::UtcNow.ToString("o")
    }
    if ($status -eq "LOGGED_IN" -and (-not (Test-IsBoxGuestAutoAccount $entry)) -and (-not [string]::IsNullOrWhiteSpace([string]$entry.Username))) {
        $entry.BoundUsername = ([string]$entry.Username).Trim()
    }
    $meta[$accName] = $entry
    if (-not $script:BoxLoginRuntime) { $script:BoxLoginRuntime = @{} }
    $rtCur = if ($script:BoxLoginRuntime.ContainsKey($accName)) { $script:BoxLoginRuntime[$accName] } else { @{ Attempts = 0; TabSwitchFailures = 0; LastAttemptUtc = [DateTime]::MinValue; LoginInitStamp = ""; NoticeKey = "" } }
    if ($status -eq "PENDING") {
        $rtCur["Attempts"] = 0
        $rtCur["TabSwitchFailures"] = 0
        $rtCur["LastAttemptUtc"] = [DateTime]::MinValue
        $rtCur["LoginInitStamp"] = ""
        $rtCur["NoticeKey"] = ""
        [void]$rtCur.Remove("LastLoginStamp")
        [void]$rtCur.Remove("LastAuthError")
    }
    $rtCur["Status"] = $status
    $rtCur["Reason"] = $entry.LoginStatusReason
    $rtCur["UpdatedUtc"] = [DateTime]::UtcNow
    $script:BoxLoginRuntime[$accName] = $rtCur
    if ($saveToDisk) {
        Save-AccountMeta $meta
    }
    return $entry
}

function Invoke-CredentialLoginForBox([string]$accName) {
    if (-not $accName) {
        return @{ Ok = $false; State = "FAILED"; Reason = "MISSING_BOX" }
    }
    $meta = Get-AccountMeta
    $entry = Ensure-AccountMetaEntry $meta $accName
    if ([string]::IsNullOrWhiteSpace([string]$entry.Username) -or [string]::IsNullOrWhiteSpace([string]$entry.Password)) {
        [void](Update-BoxLoginStatus $accName "FAILED" "MISSING_CREDENTIALS" $true)
        return @{ Ok = $false; State = "FAILED"; Reason = "MISSING_CREDENTIALS" }
    }

    $running = Get-RunningAccountProcesses $true
    if (-not $running.ContainsKey($accName)) {
        return @{ Ok = $false; State = "PENDING"; Reason = "BOX_NOT_RUNNING" }
    }
    $hwnd = $running[$accName].Handle
    if ($hwnd -eq [IntPtr]::Zero -or (-not [RoKWin32]::IsWindow($hwnd))) {
        return @{ Ok = $false; State = "LAUNCHING"; Reason = "NO_GAME_WINDOW" }
    }

    $sdkSt = Get-BoxCurrentLimpcState $accName $true
    if ($sdkSt.HasCaptcha) {
        [void](Update-BoxLoginStatus $accName "FAILED" "CAPTCHA" $true)
        $noticeKey = if ($sdkSt.CaptchaStamp) { $sdkSt.CaptchaStamp } else { "CAPTCHA" }
        if ($script:SdkCaptchaNoticeStamp[$accName] -ne $noticeKey) {
            $script:SdkCaptchaNoticeStamp[$accName] = $noticeKey
            Write-SandboxLogSafe $accName (U "[SDK] G\u1eb7p Captcha -> B\u1ecf qua (kh\u00f4ng ch\u1edd h\u1ed7 tr\u1ee3).")
        }
        return @{ Ok = $false; State = "FAILED"; Reason = "CAPTCHA" }
    }

    if ($sdkSt.AuthErrorCode) {
        $errReason = if ($sdkSt.AuthErrorMsg) { "$($sdkSt.AuthErrorCode): $($sdkSt.AuthErrorMsg)" } else { [string]$sdkSt.AuthErrorCode }
        [void](Update-BoxLoginStatus $accName "FAILED" $errReason $true)
        Write-SandboxLogSafe $accName ((U "[\u0110\u0103ng nh\u1eadp TK] L\u1ed7i x\u00e1c th\u1ef1c: ") + $errReason)
        return @{ Ok = $false; State = "FAILED"; Reason = [string]$sdkSt.AuthErrorCode }
    }

    if ($sdkSt.NeedsManualAuth) {
        $kind = if ($sdkSt.ManualAuthKind) { [string]$sdkSt.ManualAuthKind } else { "2FA_CODE" }
        [void](Update-BoxLoginStatus $accName "FAILED" $kind $true)
        return @{ Ok = $false; State = "FAILED"; Reason = $kind }
    }

    if ($sdkSt.LoginSucceeded) {
        [void](Update-BoxLoginStatus $accName "LOGGED_IN" "" $true)
        [void](Lock-BoxImmediateSessionBackup $accName)
        return @{ Ok = $true; State = "LOGGED_IN"; Reason = "" }
    }

    $hasValidToken = Test-BoxHasSavedLimpcToken $accName ([string]$entry.Username)
    if ($hasValidToken) {
        if ($sdkSt.Page -eq "limSelectAccount" -and $sdkSt.HasLiveWindow) {
            [void](Invoke-ClickNormalizedForeground $hwnd 0.50 0.58 $sdkSt.CefHwnd)
            [void](Update-BoxLoginStatus $accName "LOGGING_IN" "SELECT_SAVED_ACCOUNT" $true)
            Write-SandboxLogSafe $accName (U "[T\u1ef1 \u0110\u1ed9ng SDK] Ph\u00e1t hi\u1ec7n phi\u00ean \u0111\u00e3 l\u01b0u kh\u1edbp TK -> B\u1ea5m ch\u1ecdn t\u00e0i kho\u1ea3n \u0111\u00e3 l\u01b0u.")
            return @{ Ok = $true; State = "LOGGING_IN"; Reason = "SELECT_SAVED_ACCOUNT" }
        }
        return @{ Ok = $true; State = "LAUNCHING"; Reason = "AUTO_LOGIN_TOKEN" }
    }

    if ($sdkSt.Page -eq "limSelectAccount") {
        # Strict no-auto-logout policy: NEVER auto-kill or wipe acif.dat on limSelectAccount;
        # click the saved account directly so the Box stays logged in without re-triggering Captcha!
        if ($sdkSt.HasLiveWindow) {
            [void](Invoke-ClickNormalizedForeground $hwnd 0.50 0.58 $sdkSt.CefHwnd)
            [void](Update-BoxLoginStatus $accName "LOGGING_IN" "SELECT_SAVED_ACCOUNT" $true)
            Write-SandboxLogSafe $accName (U "[T\u1ef1 \u0110\u1ed9ng SDK] Gi\u1eef nguy\u00ean phi\u00ean \u0111\u00e3 l\u01b0u (kh\u00f4ng \u0111\u0103ng xu\u1ea5t) -> B\u1ea5m ch\u1ecdn t\u00e0i kho\u1ea3n \u0111\u00e3 l\u01b0u.")
            return @{ Ok = $true; State = "LOGGING_IN"; Reason = "SELECT_SAVED_ACCOUNT" }
        }
        return @{ Ok = $false; State = "LAUNCHING"; Reason = "WAIT_SELECT_ACCOUNT" }
    }

    if ([RoKWin32]::IsIconic($hwnd)) {
        [void][RoKWin32]::ShowWindow($hwnd, 4)
        Start-Sleep -Milliseconds 150
    }

    if ($sdkSt.Page -eq "userAgreement") {
        [void](Invoke-ClickNormalizedForeground $hwnd 0.50 0.57 $sdkSt.CefHwnd)
        Start-Sleep -Milliseconds 950
        $sdkSt = Get-BoxCurrentLimpcState $accName $true
        if ($sdkSt.HasCaptcha -or $sdkSt.NeedsManualAuth) {
            $kind2 = if ($sdkSt.ManualAuthKind) { [string]$sdkSt.ManualAuthKind } else { "CAPTCHA" }
            [void](Update-BoxLoginStatus $accName "FAILED" $kind2 $true)
            return @{ Ok = $false; State = "FAILED"; Reason = $kind2 }
        }
    }
    elseif ($sdkSt.Page -eq "TERMS_MODAL") {
        [void](Invoke-ClickNormalizedForeground $hwnd 0.82 0.06 $sdkSt.CefHwnd)
        Start-Sleep -Milliseconds 300
        $sdkSt = Get-BoxCurrentLimpcState $accName $true
    }

    if (-not $sdkSt.HasLiveWindow) {
        return @{ Ok = $false; State = "LAUNCHING"; Reason = "WAIT_SDK_WINDOW" }
    }

    if (-not $script:BoxLoginRuntime) { $script:BoxLoginRuntime = @{} }
    $initKey = if ($sdkSt.LoginInitStamp) { $sdkSt.LoginInitStamp } else { "LIVE_$accName" }
    $rt = if ($script:BoxLoginRuntime.ContainsKey($accName)) { $script:BoxLoginRuntime[$accName] } else { @{ Attempts = 0; TabSwitchFailures = 0; LastAttemptUtc = [DateTime]::MinValue; LoginInitStamp = $initKey } }
    if (-not $rt.ContainsKey("TabSwitchFailures")) { $rt["TabSwitchFailures"] = 0 }
    if ($rt.LoginInitStamp -ne $initKey) {
        $rt.Attempts = 0
        $rt.TabSwitchFailures = 0
        $rt.LoginInitStamp = $initKey
    }

    $nowUtc = [DateTime]::UtcNow
    if ([int]$rt.Attempts -ge 2) {
        [void](Update-BoxLoginStatus $accName "FAILED" "MAX_LOGIN_ATTEMPTS" $true)
        return @{ Ok = $false; State = "FAILED"; Reason = "MAX_LOGIN_ATTEMPTS" }
    }
    if ($sdkSt.LoginAttemptedInSession -and ((($nowUtc - $rt.LastAttemptUtc).TotalSeconds -lt 8.0) -or (($null -ne $sdkSt.LastLoginSubmitAgeSec) -and ([double]$sdkSt.LastLoginSubmitAgeSec -lt 25.0)))) {
        return @{ Ok = $false; State = "LOGGING_IN"; Reason = "IN_FLIGHT" }
    }
    if (($nowUtc - $rt.LastAttemptUtc).TotalSeconds -lt 8.0 -or ($nowUtc - $script:LastCredentialSubmitUtc).TotalSeconds -lt 2.5) {
        return @{ Ok = $false; State = "LAUNCHING"; Reason = "COOLDOWN" }
    }

    $cefHwnd = [RoKWin32]::ResolveCefInputWindow($hwnd, $sdkSt.CefHwnd)
    if ($cefHwnd -eq [IntPtr]::Zero -or (-not [RoKWin32]::IsWindow($cefHwnd))) {
        return @{ Ok = $false; State = "LAUNCHING"; Reason = "INVALID_CEF_WINDOW" }
    }
    $rcCef = New-Object RoKWin32+RECT
    if (-not [RoKWin32]::GetClientRect($cefHwnd, [ref]$rcCef)) {
        return @{ Ok = $false; State = "LAUNCHING"; Reason = "INVALID_CEF_RECT" }
    }
    $cefW = $rcCef.Right - $rcCef.Left
    $cefH = $rcCef.Bottom - $rcCef.Top
    if ($cefW -lt 200 -or $cefH -lt 200) {
        return @{ Ok = $false; State = "LAUNCHING"; Reason = "CEF_RECT_TOO_SMALL" }
    }

    # Always scroll UP first so scrollTop = 0 before probing/switching to PassLogin
    [void][RoKWin32]::ScrollCardAtCenter($hwnd, $cefHwnd, 1440)
    Start-Sleep -Milliseconds 220

    $probeIdx = if ($sdkSt.LoginAttemptedInSession -and ($sdkSt.LastLoginMode -eq 1 -or $sdkSt.LastClickStartType -eq 1)) { [int]$rt.Attempts } else { 0 }

    # Step 1: Ensure PassLogin tab is active before anything else
    $tabRes = Invoke-EnsurePassLoginTabForBox $accName $hwnd $cefHwnd $cefW $cefH $probeIdx
    if (-not $tabRes.Ok) {
        $rt.TabSwitchFailures = [int]$rt.TabSwitchFailures + 1
        $script:BoxLoginRuntime[$accName] = $rt
        Write-SandboxLogSafe $accName ((U "[\u0110\u0103ng nh\u1eadp TK] Ch\u01b0a chuy\u1ec3n \u0111\u01b0\u1ee3c sang tab T\u00e0i kho\u1ea3n & M\u1eadt kh\u1ea9u (PASS_TAB_NOT_ACTIVE, l\u1ea7n ") + [string]$rt.TabSwitchFailures + ").")
        if ([int]$rt.TabSwitchFailures -ge 3) {
            [void](Update-BoxLoginStatus $accName "FAILED" "PASS_TAB_SWITCH_FAILED" $true)
            return @{ Ok = $false; State = "FAILED"; Reason = "PASS_TAB_SWITCH_FAILED" }
        }
        return @{ Ok = $false; State = "LAUNCHING"; Reason = "PASS_TAB_NOT_ACTIVE" }
    }
    $plan = $tabRes.Plan

    # Step 2: Scroll to bottom & check agreement circle only once per LoginInit (never toggle agreeReadMe OFF on retry)
    if ($script:SdkReadmeCheckedStamp[$accName] -ne $initKey) {
        [void][RoKWin32]::ScrollCardAtCenter($hwnd, $cefHwnd, -1440)
        Start-Sleep -Milliseconds 280
        [void](Invoke-ClickLoginCardPixel $hwnd ([int]$plan.AgreementDx) ([int]$plan.AgreementY) $cefHwnd)
        Start-Sleep -Milliseconds 220
        $postAgree = Get-BoxCurrentLimpcState $accName $true
        if ($postAgree.Page -eq "TERMS_MODAL") {
            [void](Invoke-ClickNormalizedForeground $hwnd 0.82 0.06 $cefHwnd)
            Start-Sleep -Milliseconds 250
            $script:SdkReadmeCheckedStamp[$accName] = ""
            Write-SandboxLogSafe $accName (U "[\u0110\u0103ng nh\u1eadp TK] M\u1edf nh\u1ea7m b\u1ea3ng \u0110i\u1ec1u kho\u1ea3n (TERMS_MODAL) -> \u0110\u00e3 \u0111\u00f3ng [X] & h\u1ee7y l\u01b0\u1ee3t \u0111i\u1ec1n n\u00e0y.")
            return @{ Ok = $false; State = "LAUNCHING"; Reason = "TERMS_MODAL_ABORT" }
        }
        $script:SdkReadmeCheckedStamp[$accName] = $initKey

        # Step 3: Scroll back to top, verify no TERMS_MODAL, and re-verify PassLogin tab before typing credentials
        [void][RoKWin32]::ScrollCardAtCenter($hwnd, $cefHwnd, 1440)
        Start-Sleep -Milliseconds 280
        $postScrollUp = Get-BoxCurrentLimpcState $accName $true
        if ($postScrollUp.Page -eq "TERMS_MODAL") {
            [void](Invoke-ClickNormalizedForeground $hwnd 0.82 0.06 $cefHwnd)
            Start-Sleep -Milliseconds 250
            Write-SandboxLogSafe $accName (U "[\u0110\u0103ng nh\u1eadp TK] M\u1edf nh\u1ea7m b\u1ea3ng \u0110i\u1ec1u kho\u1ea3n (TERMS_MODAL) khi cu\u1ed9n l\u00ean -> \u0110\u00e3 \u0111\u00f3ng [X] & h\u1ee7y l\u01b0\u1ee3t \u0111i\u1ec1n n\u00e0y.")
            return @{ Ok = $false; State = "LAUNCHING"; Reason = "TERMS_MODAL_ABORT" }
        }
        $tabRes2 = Invoke-EnsurePassLoginTabForBox $accName $hwnd $cefHwnd $cefW $cefH $probeIdx
        if (-not $tabRes2.Ok) {
            $rt.TabSwitchFailures = [int]$rt.TabSwitchFailures + 1
            $script:BoxLoginRuntime[$accName] = $rt
            Write-SandboxLogSafe $accName ((U "[\u0110\u0103ng nh\u1eadp TK] M\u1ea5t tr\u1ea1ng th\u00e1i tab T\u00e0i kho\u1ea3n & M\u1eadt kh\u1ea9u sau khi t\u00edch \u0110\u1ed3ng \u00fd (PASS_TAB_NOT_ACTIVE, l\u1ea7n ") + [string]$rt.TabSwitchFailures + ").")
            if ([int]$rt.TabSwitchFailures -ge 3) {
                [void](Update-BoxLoginStatus $accName "FAILED" "PASS_TAB_SWITCH_FAILED" $true)
                return @{ Ok = $false; State = "FAILED"; Reason = "PASS_TAB_SWITCH_FAILED" }
            }
            return @{ Ok = $false; State = "LAUNCHING"; Reason = "PASS_TAB_NOT_ACTIVE" }
        }
        $plan = $tabRes2.Plan
    }

    # Step 4: Enter Username / Email
    [void](Invoke-ClickLoginCardPixel $hwnd ([int]$plan.UserDx) ([int]$plan.UserY) $cefHwnd)
    Start-Sleep -Milliseconds 120
    [RoKWin32]::SendTextToWindow($hwnd, $cefHwnd, [string]$entry.Username)

    # Step 5: Enter Password (never log password!)
    [void](Invoke-ClickLoginCardPixel $hwnd ([int]$plan.PassDx) ([int]$plan.PassY) $cefHwnd)
    Start-Sleep -Milliseconds 120
    [RoKWin32]::SendTextToWindow($hwnd, $cefHwnd, [string]$entry.Password)

    # Step 6: Submit via VK_RETURN, wait 600ms, re-check Get-BoxCurrentLimpcState
    [RoKWin32]::SendCefVirtualKey($cefHwnd, 0x0D)
    Start-Sleep -Milliseconds 600
    $postSubmit = Get-BoxCurrentLimpcState $accName $true
    if ((-not $postSubmit.LoginAttemptedInSession) -and (-not $postSubmit.HasCaptcha) -and (-not $postSubmit.NeedsManualAuth) -and (-not $postSubmit.AuthErrorCode)) {
        [void][RoKWin32]::ScrollCardAtCenter($hwnd, $cefHwnd, -1440)
        Start-Sleep -Milliseconds 280
        [void](Invoke-ClickLoginCardPixel $hwnd ([int]$plan.SubmitDx) ([int]$plan.SubmitY) $cefHwnd)
    }
    Start-Sleep -Milliseconds 500

    $rt.TabSwitchFailures = 0
    $rt.Attempts = [int]$rt.Attempts + 1
    $rt.LastAttemptUtc = [DateTime]::UtcNow
    $script:BoxLoginRuntime[$accName] = $rt
    $script:LastCredentialSubmitUtc = [DateTime]::UtcNow
    [void](Update-BoxLoginStatus $accName "LOGGING_IN" "" $true)
    Write-SandboxLogSafe $accName ((U "[\u0110\u0103ng nh\u1eadp TK] \u0110\u00e3 g\u1eedi th\u00f4ng tin \u0111\u0103ng nh\u1eadp ng\u1ea7m cho ") + $accName + (U " (\u1ea9n m\u1eadt kh\u1ea9u)."))
    return @{ Ok = $true; State = "LOGGING_IN"; Reason = "SUBMITTED" }
}

function Send-CredentialsToGame($accName, [string]$loginMode = "AUTO") {
    if (-not $accName) { return $false }
    $meta = Get-AccountMeta
    $entry = Ensure-AccountMetaEntry $meta $accName
    if ((Test-IsBoxGuestAutoAccount $entry) -and ($loginMode -ne "EXISTING")) {
        return (Invoke-GuestQuickLoginForBox $accName)
    }
    return (Invoke-CredentialLoginForBox $accName)
}

$script:CreateAccountConfigFile = Join-Path $ConfigRoot "create_account_config.json"
$script:CreateAccountConfig = @{
    Enabled             = $false
    BatchCount          = 10
    LoginEntryMode      = "GUEST"
    GameVersion         = "intl"
    StarterCivId        = 6
    TargetKingdom       = "4121"
    TargetZone          = 3
    AutoAssignProxy     = $true
    AutoSelectNewBatch  = $true
    UserPrefix          = "zigp"
    UserSuffixDigits    = 5
    EmailDomain         = "@gmail.com"
    UsePhoneAsAccount   = $false
    PassMode            = "FIXED"
    FixedPassword       = "Zigp@2026"
    RandomPassLen       = 10
    AutoResetIdfaOnNew  = $true
    AutoCopyToClipboard = $false
}

function Enable-BoxAutoCivilizationSave([string]$accName, [int]$civId = 0) {
    if (-not $accName) { return $false }
    if ((Get-Command Test-IsBoxPureManualMode -ErrorAction SilentlyContinue) -and (Test-IsBoxPureManualMode $accName)) {
        $civCfgRm = Join-Path $AccountsRoot "$accName\save\autociv.cfg"
        try { if (Test-Path $civCfgRm) { Remove-Item -LiteralPath $civCfgRm -Force -ErrorAction SilentlyContinue } } catch {}
        return $false
    }
    $saveDir = Join-Path $AccountsRoot "$accName\save"
    if (-not (Test-Path $saveDir)) {
        New-Item -ItemType Directory -Path $saveDir -Force | Out-Null
    }
    $effCiv = if ($civId -gt 0) { $civId } elseif ($script:CreateAccountConfig.StarterCivId -gt 0) { [int]$script:CreateAccountConfig.StarterCivId } else { 6 }
    try {
        [System.IO.File]::WriteAllText((Join-Path $saveDir "autociv.cfg"), "$effCiv`n", (New-Object System.Text.UTF8Encoding($false)))
        return $true
    }
    catch {
        return $false
    }
}

function Enable-BoxAutoServerSave([string]$accName, [string]$targetKingdom = "", [int]$targetZone = 0) {
    if (-not $accName) { return $false }
    if ((Get-Command Test-IsBoxPureManualMode -ErrorAction SilentlyContinue) -and (Test-IsBoxPureManualMode $accName)) {
        $srvCfgRm = Join-Path $AccountsRoot "$accName\save\autoserver.cfg"
        try { if (Test-Path $srvCfgRm) { Remove-Item -LiteralPath $srvCfgRm -Force -ErrorAction SilentlyContinue } } catch {}
        return $false
    }
    $saveDir = Join-Path $AccountsRoot "$accName\save"
    if (-not (Test-Path $saveDir)) {
        New-Item -ItemType Directory -Path $saveDir -Force | Out-Null
    }
    $cfgPath = Join-Path $saveDir "autoserver.cfg"
    $cleanKd = if ($targetKingdom) { ($targetKingdom -replace '[^0-9]', '').Trim() } else { "" }
    if (-not $cleanKd) {
        if (Test-Path $cfgPath) {
            Remove-Item -LiteralPath $cfgPath -Force -ErrorAction SilentlyContinue
        }
        return $true
    }
    $realSid = Convert-RoKKingdomCodeToRealServer $cleanKd
    if (-not $realSid) { return $false }
    $dispKd = if ([int]$cleanKd -lt 1000) { [string]([int]$cleanKd + 1000) } else { $cleanKd }
    $effZone = if ($targetZone -ge 1 -and $targetZone -le 6) { $targetZone } else { 0 }
    try {
        $line = "$realSid|$effZone|$dispKd`n"
        $curTxt = if (Test-Path $cfgPath) { try { [System.IO.File]::ReadAllText($cfgPath, [System.Text.Encoding]::ASCII) } catch { "" } } else { "" }
        if ($curTxt -ne $line) {
            [System.IO.File]::WriteAllText($cfgPath, $line, [System.Text.Encoding]::ASCII)
            $donePath = Join-Path $saveDir "autoserver_done.txt"
            if (Test-Path $donePath) { Remove-Item -LiteralPath $donePath -Force -ErrorAction SilentlyContinue }
        }
        return $true
    }
    catch {
        return $false
    }
}

function Load-CreateAccountConfigFromDisk {
    if (-not (Test-Path $script:CreateAccountConfigFile)) { return }
    try {
        $raw = Get-Content $script:CreateAccountConfigFile -Raw -Encoding UTF8
        if ($raw -and $raw.Trim().Length -gt 2) {
            $j = $raw | ConvertFrom-Json
            if ($null -ne $j.Enabled) { $script:CreateAccountConfig.Enabled = [bool]$j.Enabled }
            if ($null -ne $j.BatchCount) { $script:CreateAccountConfig.BatchCount = [Math]::Max(1, [Math]::Min(200, [int]$j.BatchCount)) }
            if ($null -ne $j.LoginEntryMode -and ([string]$j.LoginEntryMode -in @("GUEST", "EXISTING"))) { $script:CreateAccountConfig.LoginEntryMode = [string]$j.LoginEntryMode }
            if ($null -ne $j.GameVersion -and ([string]$j.GameVersion).Trim() -ne "") { $script:CreateAccountConfig.GameVersion = Normalize-RoKGameVersion ([string]$j.GameVersion) }
            if ($null -ne $j.StarterCivId -and [int]$j.StarterCivId -ge 1) { $script:CreateAccountConfig.StarterCivId = [int]$j.StarterCivId }
            if ($null -ne $j.TargetKingdom) { $script:CreateAccountConfig.TargetKingdom = ([string]$j.TargetKingdom -replace '[^0-9]', '').Trim() }
            if ($null -ne $j.TargetZone) { $script:CreateAccountConfig.TargetZone = [Math]::Max(0, [Math]::Min(6, [int]$j.TargetZone)) }
            if ($null -ne $j.AutoAssignProxy) { $script:CreateAccountConfig.AutoAssignProxy = [bool]$j.AutoAssignProxy }
            if ($null -ne $j.AutoSelectNewBatch) { $script:CreateAccountConfig.AutoSelectNewBatch = [bool]$j.AutoSelectNewBatch }
            if ($null -ne $j.UserPrefix) { $script:CreateAccountConfig.UserPrefix = [string]$j.UserPrefix }
            if ($null -ne $j.UserSuffixDigits) { $script:CreateAccountConfig.UserSuffixDigits = [Math]::Max(3, [Math]::Min(10, [int]$j.UserSuffixDigits)) }
            if ($null -ne $j.EmailDomain) { $script:CreateAccountConfig.EmailDomain = [string]$j.EmailDomain }
            if ($null -ne $j.UsePhoneAsAccount) { $script:CreateAccountConfig.UsePhoneAsAccount = [bool]$j.UsePhoneAsAccount }
            if ($null -ne $j.PassMode) { $script:CreateAccountConfig.PassMode = [string]$j.PassMode }
            if ($null -ne $j.FixedPassword) { $script:CreateAccountConfig.FixedPassword = [string]$j.FixedPassword }
            if ($null -ne $j.RandomPassLen) { $script:CreateAccountConfig.RandomPassLen = [Math]::Max(8, [Math]::Min(20, [int]$j.RandomPassLen)) }
            if ($null -ne $j.AutoResetIdfaOnNew) { $script:CreateAccountConfig.AutoResetIdfaOnNew = [bool]$j.AutoResetIdfaOnNew }
            if ($null -ne $j.AutoCopyToClipboard) { $script:CreateAccountConfig.AutoCopyToClipboard = [bool]$j.AutoCopyToClipboard }
            if ($null -ne $j.LoginCardLayout) {
                foreach ($lk in @($script:LoginCardLayout.Keys)) {
                    if ($null -ne $j.LoginCardLayout.$lk) {
                        $script:LoginCardLayout[$lk] = [int]$j.LoginCardLayout.$lk
                    }
                }
            }
        }
    }
    catch {}
}

function Save-CreateAccountConfigToDisk {
    try {
        $parentDir = Split-Path -Parent $script:CreateAccountConfigFile
        if ($parentDir -and (-not (Test-Path $parentDir))) {
            New-Item -ItemType Directory -Path $parentDir -Force | Out-Null
        }
        $script:CreateAccountConfig | ConvertTo-Json -Depth 4 | Set-Content -Path $script:CreateAccountConfigFile -Encoding UTF8
    }
    catch {}
}

function Get-CreateAccountConfigSummaryText {
    $dirs = @(Get-ChildItem -Path $AccountsRoot -Directory -ErrorAction SilentlyContinue)
    $verTag = Get-RoKGameVersionLabel $script:CreateAccountConfig.GameVersion $true
    $civTxt = Get-RoKCivilizationName ([int]$script:CreateAccountConfig.StarterCivId)
    $kdClean = if ($script:CreateAccountConfig.TargetKingdom) { ($script:CreateAccountConfig.TargetKingdom -replace '[^0-9]', '').Trim() } else { "" }
    $srvTxt = if ($kdClean) {
        $z = [int]$script:CreateAccountConfig.TargetZone
        "#$kdClean" + $(if ($z -ge 1 -and $z -le 6) { " (Khu $z)" } else { "" })
    } else {
        (U "SV m\u1edbi nh\u1ea5t")
    }
    return (U "TK Kh\u00e1ch | ") + "$verTag | $srvTxt | $civTxt | $($dirs.Count) Box"
}

function Get-NextNewAccountBoxName {
    $existing = @(Get-ChildItem -Path $AccountsRoot -Directory -ErrorAction SilentlyContinue | ForEach-Object {
            if ($_.Name -match '(\d+)$') { [int]$matches[1] }
        })
    $nextNum = if ($existing -and $existing.Count -gt 0) { ($existing | Measure-Object -Maximum).Maximum + 1 } else { 1 }
    return "Acc_$nextNum"
}

function New-AccountBoxWithCredentials(
    [string]$username,
    [string]$password,
    [string]$phone = "",
    [string]$label = "",
    [string]$otpCode = "",
    [bool]$phoneVerified = $false,
    [string]$onboardingMode = "",
    [int]$starterCivId = 0,
    [string]$targetKingdom = "__DEFAULT__",
    [int]$targetZone = -1,
    [bool]$batchDeferSync = $false,
    [string]$explicitProxy = "__AUTO__",
    [bool]$autoAssignProxy = $true,
    [string[]]$extraUsedProxies = @(),
    [bool]$roundRobinFallback = $false,
    [string]$boxNameOverride = "",
    [string]$gameVersion = ""
) {
    $newAccName = if ($boxNameOverride) { $boxNameOverride } else { Get-NextNewAccountBoxName }
    $effVer = if ($gameVersion -and $gameVersion.Trim()) {
        Normalize-RoKGameVersion $gameVersion
    } elseif ($script:CreateAccountConfig -and $script:CreateAccountConfig.GameVersion) {
        Normalize-RoKGameVersion ([string]$script:CreateAccountConfig.GameVersion)
    } else {
        "intl"
    }
    $effMode = if ($onboardingMode) { $onboardingMode } elseif ((-not [string]::IsNullOrWhiteSpace([string]$username)) -and (-not [string]::IsNullOrWhiteSpace([string]$password))) { "EXISTING" } else { [string]$script:CreateAccountConfig.LoginEntryMode }
    $effAutoAssign = if ($PSBoundParameters.ContainsKey("autoAssignProxy")) { [bool]$autoAssignProxy } else { [bool]$script:CreateAccountConfig.AutoAssignProxy }
    $effLabel = if ($label -and $label.Trim()) {
        $label.Trim()
    } elseif ($effMode -eq "EXISTING" -and $username) {
        if (Get-Command Get-MaskedUsernameDisplay -ErrorAction SilentlyContinue) {
            Get-MaskedUsernameDisplay $username
        } else {
            $username.Trim()
        }
    } else {
        (U "TK Kh\u00e1ch")
    }

    $createdDir = New-AccountFolder $newAccName $effLabel $username $password $false $batchDeferSync $explicitProxy $effAutoAssign $extraUsedProxies $roundRobinFallback $effVer
    if (-not $createdDir) { return $null }

    $meta = Get-AccountMeta
    $en = Ensure-AccountMetaEntry $meta $newAccName
    $en.GameVersion = $effVer
    if ($username) { $en.Username = $username.Trim() }
    if ($password) { $en.Password = $password }
    if ($phone) { $en.Phone = $phone.Trim() }
    if ($otpCode) { $en.LastOtp = $otpCode.Trim() }
    $en.PhoneVerified = [bool]$phoneVerified
    $en.OnboardingMode = $effMode
    $en.BoundUsername = ""
    $en.LoginStatus = if ($effMode -eq "EXISTING") { "PENDING" } else { "" }
    $en.LoginStatusReason = ""
    $en.LastLoginUtc = ""
    if ($effMode -eq "EXISTING") {
        $en.StarterCivId = if ($starterCivId -gt 0) { $starterCivId } else { 0 }
        $en.TargetKingdom = if ($targetKingdom -ne "__DEFAULT__" -and $targetKingdom) { ($targetKingdom -replace '[^0-9]', '').Trim() } else { "" }
        $en.TargetZone = if ($targetZone -ge 0) { $targetZone } else { 0 }
    } else {
        $en.StarterCivId = if ($starterCivId -gt 0) { $starterCivId } else { [int]$script:CreateAccountConfig.StarterCivId }
        $en.TargetKingdom = if ($targetKingdom -ne "__DEFAULT__") { ($targetKingdom -replace '[^0-9]', '').Trim() } else { ([string]$script:CreateAccountConfig.TargetKingdom -replace '[^0-9]', '').Trim() }
        $en.TargetZone = if ($targetZone -ge 0) { $targetZone } else { [int]$script:CreateAccountConfig.TargetZone }
    }
    $meta[$newAccName] = $en
    if (-not $batchDeferSync) {
        Save-AccountMeta $meta
    }
    Update-AccountLauncherBat $newAccName $en
    if ($effMode -ne "EXISTING" -or [int]$en.StarterCivId -gt 0) {
        [void](Enable-BoxAutoCivilizationSave $newAccName ([int]$en.StarterCivId))
    }
    if ($effMode -ne "EXISTING" -or $en.TargetKingdom) {
        [void](Enable-BoxAutoServerSave $newAccName ([string]$en.TargetKingdom) ([int]$en.TargetZone))
    }
    return $newAccName
}

function New-GeneratedAccountCredential([string]$accName = "", [string]$phoneOverride = "") {
    $rng = New-Object System.Random ([int]([DateTime]::UtcNow.Ticks -band 0x7FFFFFFF) -bxor ([Guid]::NewGuid().GetHashCode()))
    $prefix = if ($script:CreateAccountConfig.UserPrefix -and $script:CreateAccountConfig.UserPrefix.Trim()) {
        ($script:CreateAccountConfig.UserPrefix.Trim() -replace '\s+', '')
    }
    else { "zigp" }

    $digits = [Math]::Max(3, [Math]::Min(10, [int]$script:CreateAccountConfig.UserSuffixDigits))
    $numPart = ""
    for ($i = 0; $i -lt $digits; $i++) {
        $numPart += [string]$rng.Next(0, 10)
    }
    $boxTag = if ($accName -match '(\d+)$') { $matches[1] } else { "" }
    $domain = if ($null -ne $script:CreateAccountConfig.EmailDomain) { $script:CreateAccountConfig.EmailDomain.Trim() } else { "" }
    if ($domain -and (-not $domain.StartsWith("@")) -and $domain.Contains(".")) {
        $domain = "@" + $domain
    }

    $userVal = if ($script:CreateAccountConfig.UsePhoneAsAccount -and $phoneOverride -and $phoneOverride.Trim()) {
        $phoneOverride.Trim()
    }
    else {
        "${prefix}${boxTag}_${numPart}${domain}"
    }

    $passVal = ""
    if ($script:CreateAccountConfig.PassMode -eq "FIXED" -and $script:CreateAccountConfig.FixedPassword) {
        $passVal = [string]$script:CreateAccountConfig.FixedPassword
    }
    else {
        $len = [Math]::Max(8, [Math]::Min(20, [int]$script:CreateAccountConfig.RandomPassLen))
        $upChars = "ABCDEFGHJKLMNPQRSTUVWXYZ"
        $loChars = "abcdefghijkmnopqrstuvwxyz"
        $numChars = "23456789"
        $spChars = "@#$"
        $allChars = $upChars + $loChars + $numChars
        $chars = @(
            $upChars[$rng.Next(0, $upChars.Length)],
            $loChars[$rng.Next(0, $loChars.Length)],
            $numChars[$rng.Next(0, $numChars.Length)],
            $spChars[$rng.Next(0, $spChars.Length)]
        )
        for ($i = $chars.Count; $i -lt $len; $i++) {
            $chars += $allChars[$rng.Next(0, $allChars.Length)]
        }
        $passVal = -join ($chars | Sort-Object { $rng.Next() })
    }

    return @{
        Username = $userVal
        Password = $passVal
    }
}

function Send-SingleFieldToGameWindow([string]$accName, [string]$fieldValue, [string]$fieldLabel, [bool]$pressEnter = $false, [string]$fieldRole = "") {
    if (-not $fieldValue) {
        [System.Windows.Forms.MessageBox]::Show(
            (U "Ch\u01b0a c\u00f3 d\u1eef li\u1ec7u [") + $fieldLabel + (U "] \u0111\u1ec3 \u0111i\u1ec1n!"),
            (U "Thi\u1ebfu th\u00f4ng tin")
        )
        return $false
    }
    try { [System.Windows.Forms.Clipboard]::SetText($fieldValue) } catch {}
    $running = Get-RunningAccountProcesses $true
    if (-not $accName -or (-not $running.ContainsKey($accName))) {
        Write-AppLog $(if ($accName) { $accName } else { "TAO_TK" }) ((U "\u0110\u00e3 sao ch\u00e9p [") + $fieldLabel + (U "] v\u00e0o Clipboard (Box ch\u01b0a m\u1edf Game)."))
        return $false
    }
    $hwnd = $running[$accName].Handle
    if ($hwnd -ne [IntPtr]::Zero) {
        [RoKWin32]::ShowWindow($hwnd, 9) | Out-Null
        [RoKWin32]::SetForegroundWindow($hwnd) | Out-Null
        Start-Sleep -Milliseconds 300
    }

    $curPage = Get-BoxCurrentLimpcBrowserUrl $accName
    if ($curPage -eq "userAgreement" -and $hwnd -ne [IntPtr]::Zero) {
        [void](Invoke-ClickNormalizedForeground $hwnd 0.50 0.57)
        Write-AppLog $accName (U "[T\u1ef1 \u0111\u1ed9ng Ch\u1ea5p nh\u1eadn Th\u1ecfa thu\u1eadn Quy\u1ec1n ri\u00eang t\u01b0] \u0110\u00e3 b\u1ea5m [Ch\u1ea5p nh\u1eadn & ti\u1ebfp t\u1ee5c]...")
        Start-Sleep -Milliseconds 1300
    }
    elseif ($curPage -eq "TERMS_MODAL" -and $hwnd -ne [IntPtr]::Zero) {
        [void](Invoke-ClickNormalizedForeground $hwnd 0.82 0.06)
        Start-Sleep -Milliseconds 350
    }

    $cefHwnd = [IntPtr]::Zero
    $plan = $null
    if ($hwnd -ne [IntPtr]::Zero -and $fieldRole) {
        $cefHwnd = [RoKWin32]::ResolveCefInputWindow($hwnd, [IntPtr]::Zero)
        if ($cefHwnd -eq [IntPtr]::Zero -or (-not [RoKWin32]::IsWindow($cefHwnd))) { $cefHwnd = $hwnd }
        $rcCef = New-Object RoKWin32+RECT
        $cefW = 0; $cefH = 0
        if ([RoKWin32]::GetClientRect($cefHwnd, [ref]$rcCef)) {
            $cefW = $rcCef.Right - $rcCef.Left
            $cefH = $rcCef.Bottom - $rcCef.Top
        }
        if (($cefW -le 20 -or $cefH -le 20) -and ($hwnd -ne $cefHwnd)) {
            if ([RoKWin32]::GetClientRect($hwnd, [ref]$rcCef)) {
                $cefW = $rcCef.Right - $rcCef.Left
                $cefH = $rcCef.Bottom - $rcCef.Top
            }
        }
        if ($cefW -le 20 -or $cefH -le 20) {
            $cefW = 1040
            $cefH = 660
        }
        $plan = Get-LoginCardClickPlan $cefW $cefH
        [void][RoKWin32]::ScrollCardAtCenter($hwnd, $cefHwnd, 1440)
        Start-Sleep -Milliseconds 180

        if ($fieldRole -in @("USER", "PHONE")) {
            [void](Invoke-ClickLoginCardPixel $hwnd ([int]$plan.UserDx) ([int]$plan.UserY) $cefHwnd)
            Start-Sleep -Milliseconds 140
        }
        elseif ($fieldRole -eq "PASS") {
            $tabRes = Invoke-EnsurePassLoginTabForBox $accName $hwnd $cefHwnd $cefW $cefH
            if (-not $tabRes.Ok) {
                Write-AppLog $accName (U "[\u0110i\u1ec1n M\u1eadt kh\u1ea9u] Ch\u01b0a chuy\u1ec3n \u0111\u01b0\u1ee3c sang tab T\u00e0i kho\u1ea3n & M\u1eadt kh\u1ea9u (PASS_TAB_NOT_ACTIVE).")
                return $false
            }
            $plan = $tabRes.Plan
            [void](Invoke-ClickLoginCardPixel $hwnd ([int]$plan.PassDx) ([int]$plan.PassY) $cefHwnd)
            Start-Sleep -Milliseconds 140
        }
        elseif ($fieldRole -eq "OTP") {
            [void](Invoke-ClickLoginCardPixel $hwnd ([int]$plan.PassDx) ([int]$plan.PassY) $cefHwnd)
            Start-Sleep -Milliseconds 140
        }
    }

    [System.Windows.Forms.SendKeys]::SendWait("^a{BACKSPACE}")
    Start-Sleep -Milliseconds 80
    [System.Windows.Forms.SendKeys]::SendWait("^v")

    if ($hwnd -ne [IntPtr]::Zero -and $fieldRole -eq "OTP" -and $pressEnter -and $null -ne $plan) {
        Start-Sleep -Milliseconds 160
        [void][RoKWin32]::ScrollCardAtCenter($hwnd, $cefHwnd, -1440)
        Start-Sleep -Milliseconds 220
        [void](Invoke-ClickLoginCardPixel $hwnd ([int]$plan.SubmitDx) ([int]$plan.SubmitY) $cefHwnd)
    }
    elseif ($pressEnter) {
        Start-Sleep -Milliseconds 120
        [System.Windows.Forms.SendKeys]::SendWait("{ENTER}")
    }
    Write-AppLog $accName ((U "\u0110\u00e3 \u0111i\u1ec1n [") + $fieldLabel + (U "] tr\u1ef1c ti\u1ebfp v\u00e0o c\u1eeda s\u1ed5 Game."))
    return $true
}

if ($env:ZIGP_TEST_MODE -ne "1") {
    Load-CreateAccountConfigFromDisk
    # Auto-prune any orphaned metadata entries whose Box folder no longer exists on disk
    [void](Get-AccountMeta)
}

