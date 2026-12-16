# ==============================================================================
# ENGINE 08: DPAPI SESSION CAPTURE, ATOMIC RESTORE & CHARACTER BINDING
# ==============================================================================

$script:SessionProfileEntropyTag = "Zigp.RoK.SessionProfile.v1"

function Write-SessionLogSafe([string]$boxName, [string]$msg) {
    try {
        if (Get-Command Write-AppLog -ErrorAction SilentlyContinue) {
            Write-AppLog $boxName $msg
            return
        }
        if (Get-Command Write-Log -ErrorAction SilentlyContinue) {
            Write-Log $boxName $msg
            return
        }
    } catch {}
}

function Clear-SessionBoxCaches([string]$accName) {
    if (-not $accName) { return }
    try {
        if ($script:BoxReportCache -is [System.Collections.IDictionary]) {
            [void]$script:BoxReportCache.Remove($accName)
        }
    } catch {}
    try {
        if ($script:BoxStaticCache -is [System.Collections.IDictionary]) {
            [void]$script:BoxStaticCache.Remove($accName)
        }
    } catch {}
    try {
        if ($script:LimpcTokenCache -is [System.Collections.IDictionary]) {
            foreach ($tk in @($script:LimpcTokenCache.Keys)) {
                if ($tk -eq $accName -or $tk.StartsWith("$accName|", [System.StringComparison]::OrdinalIgnoreCase)) {
                    [void]$script:LimpcTokenCache.Remove($tk)
                }
            }
        }
    } catch {}
    try {
        if ($script:LimpcStateCache -is [System.Collections.IDictionary]) {
            [void]$script:LimpcStateCache.Remove($accName)
        }
    } catch {}
    try {
        if ($script:SessionLockedInRun -is [System.Collections.IDictionary]) {
            [void]$script:SessionLockedInRun.Remove($accName)
        }
    } catch {}
}

function Get-SessionEntropyBytes {
    return [System.Text.Encoding]::UTF8.GetBytes($script:SessionProfileEntropyTag)
}

function Test-SessionRelPathSafe([string]$relPath) {
    if ([string]::IsNullOrWhiteSpace($relPath)) { return $false }
    $norm = ($relPath -replace '/', '\').Trim()
    if (-not $norm) { return $false }
    if ($norm.StartsWith("\") -or $norm.Contains(":")) { return $false }
    try {
        if ([System.IO.Path]::IsPathRooted($norm)) { return $false }
    } catch { return $false }
    $segs = $norm.Split('\')
    foreach ($seg in $segs) {
        if ([string]::IsNullOrEmpty($seg)) { return $false }
        if ($seg -eq "." -or $seg -eq "..") { return $false }
    }
    if ($norm -notmatch '^(?i)(Profile|save)\\') { return $false }
    if (Test-SessionRelPathExcluded $norm) { return $false }
    return $true
}

function Test-SessionRelPathExcluded([string]$relPath) {
    if ([string]::IsNullOrWhiteSpace($relPath)) { return $true }
    $norm = ($relPath -replace '/', '\').Trim()
    if ($norm -match '(?i)^save\\session_profiles(\\|$)') { return $true }
    if ($norm -match '(?i)\\session_profiles(\\|$)') { return $true }
    if ($norm -match '(?i)^save\\mailcache(\\|$)') { return $true }
    if ($norm -match '(?i)^save\\(CHF|SU|optional_dlc)(\\|$)') { return $true }
    if ($norm -match '(?i)^Profile\\\.limpc\\[^\\]+\\(cache|log|alilog)(\\|$)') { return $true }
    if ($norm -match '(?i)\.(log|on)$') { return $true }
    if ($norm -match '(?i)^save\\(install\.json|gid\.txt|IDFASave|win_size_lock\.txt|fps_cap\.txt|chf\.dat|chfinfo\.txt|lc_operational\.dat|operational.*\.lb|su_ui_loading\.lb|SFList\.ls|autoserver\.cfg|autociv\.cfg|rok_client_token\.txt)$') { return $true }
    if ($norm -match '(?i)^save\\.*_cfg\.txt$') { return $true }
    return $false
}

function Test-SessionPathHasReparsePoint([string]$accDir, [string]$fullPath) {
    if ([string]::IsNullOrWhiteSpace($accDir) -or [string]::IsNullOrWhiteSpace($fullPath)) { return $false }
    try {
        $baseFull = [System.IO.Path]::GetFullPath($accDir).TrimEnd('\')
        $curFull  = [System.IO.Path]::GetFullPath($fullPath).TrimEnd('\')
        while ($curFull.Length -gt $baseFull.Length) {
            if ([System.IO.File]::Exists($curFull) -or [System.IO.Directory]::Exists($curFull)) {
                $attr = [System.IO.File]::GetAttributes($curFull)
                if (($attr -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) {
                    return $true
                }
            }
            $parent = [System.IO.Path]::GetDirectoryName($curFull)
            if ([string]::IsNullOrEmpty($parent) -or $parent -eq $curFull) { break }
            $curFull = $parent.TrimEnd('\')
        }
    } catch {}
    return $false
}

function Resolve-SessionSafeRelPath([string]$accDir, [string]$relPath) {
    if ([string]::IsNullOrWhiteSpace($accDir)) { return $null }
    if (-not (Test-SessionRelPathSafe $relPath)) { return $null }
    $norm = ($relPath -replace '/', '\').Trim()
    try {
        $baseFull = [System.IO.Path]::GetFullPath($accDir).TrimEnd('\') + '\'
        $combined = [System.IO.Path]::GetFullPath((Join-Path $accDir $norm))
        if (-not $combined.StartsWith($baseFull, [System.StringComparison]::OrdinalIgnoreCase)) {
            return $null
        }
        if (Test-SessionPathHasReparsePoint $accDir $combined) {
            return $null
        }
        return @{
            RelPath  = $norm
            FullPath = $combined
        }
    } catch {
        return $null
    }
}

function Test-SessionRelPathDeleteAllowed([string]$relPath, [string]$accDir = "") {
    if (-not (Test-SessionRelPathSafe $relPath)) { return $false }
    $norm = ($relPath -replace '/', '\').Trim()
    if (Test-SessionRelPathExcluded $norm) { return $false }
    if ($accDir) {
        $safe = Resolve-SessionSafeRelPath $accDir $norm
        if ($null -eq $safe) { return $false }
    }
    $allowedPatterns = @(
        '^Profile\\\.limpc\\(2104267|6626468)\\prod\\acif\.dat$',
        '^save\\limpc\\(2104267|6626468)\\prod\\acif\.dat$',
        '^Profile\\\.limpc\\(prod95fa8d9f035da4e7f4ca8317b3e5|prodf98f4160e6f3f744828e5b57dfa1)\\common_data\.dat$',
        '^Profile\\\.limpc\\(prod95fa8d9f035da4e7f4ca8317b3e5|prodf98f4160e6f3f744828e5b57dfa1)\\env\.dat$',
        '^Profile\\\.limpc\\(prod95fa8d9f035da4e7f4ca8317b3e5|prodf98f4160e6f3f744828e5b57dfa1)\\\.lim\\config\.json$',
        '^save\\LoginData$',
        '^save\\LoginDataV2$',
        '^save\\playAppUid$',
        '^save\\PRE_USER_REGION_AND_SERVER$',
        '^save\\active_role\.txt$',
        '^save\\SwitchCharacter$',
        '^save\\target_role_sdk_ack\.txt$',
        '^save\\GameSetting_device$',
        '^save\\GameSetting_player_\d+$',
        '^save\\IsGraphicSettingV2$',
        '^save\\musicvolume$',
        '^save\\firstsavelanguage$',
        '^save\\Setting_FastFight$',
        '^save\\SETTING_GoToRecord$',
        '^save\\PCShortCutV3$',
        '^save\\PCShortCutTrackV3$'
    )
    foreach ($pat in $allowedPatterns) {
        if ($norm -imatch $pat) { return $true }
    }
    return $false
}

function Invoke-SessionReadFileBytes([string]$fullPath, [hashtable]$Hooks = $null) {
    if ([string]::IsNullOrWhiteSpace($fullPath)) { return $null }
    if ($Hooks -and $Hooks.ContainsKey("ReadFileBytes") -and $null -ne $Hooks.ReadFileBytes) {
        try {
            $b = & $Hooks.ReadFileBytes $fullPath
            if ($null -eq $b) { return $null }
            if ($b -is [byte[]]) { return ,$b }
            if ($b -is [byte]) { return ,([byte[]]@($b)) }
            return ,([byte[]]$b)
        } catch {
            $ex = $_.Exception
            while ($null -ne $ex) {
                if ($ex -is [System.IO.FileNotFoundException] -or $ex -is [System.IO.DirectoryNotFoundException]) {
                    return $null
                }
                $ex = $ex.InnerException
            }
            throw
        }
    }
    if (-not [System.IO.File]::Exists($fullPath)) { return $null }
    $rawBytes = [System.IO.File]::ReadAllBytes($fullPath)
    return ,$rawBytes
}

function Invoke-SessionWriteFileBytes([string]$fullPath, [byte[]]$bytes, [hashtable]$Hooks = $null) {
    if ([string]::IsNullOrWhiteSpace($fullPath)) {
        return @{ Ok = $false; Error = "Empty target path" }
    }
    if ($Hooks -and $Hooks.ContainsKey("WriteFileBytes") -and $null -ne $Hooks.WriteFileBytes) {
        $res = & $Hooks.WriteFileBytes $fullPath $bytes
        if ($res -is [System.Collections.IDictionary]) {
            return @{
                Ok    = [bool]$res["Ok"]
                Error = if ($res["Error"]) { [string]$res["Error"] } else { "" }
            }
        }
        return @{ Ok = [bool]$res; Error = if ($res) { "" } else { "WriteFileBytes hook returned false" } }
    }
    $err = ""
    $ok = [RoKSessionNative]::WriteFileAtomicAndVerify($fullPath, $bytes, [ref]$err)
    return @{ Ok = $ok; Error = $err }
}

function Invoke-SessionDeleteFile([string]$fullPath, [hashtable]$Hooks = $null) {
    if ([string]::IsNullOrWhiteSpace($fullPath)) {
        return @{ Ok = $false; Error = "Empty target path" }
    }
    if ($Hooks -and $Hooks.ContainsKey("DeleteFile") -and $null -ne $Hooks.DeleteFile) {
        $res = & $Hooks.DeleteFile $fullPath
        if ($res -is [System.Collections.IDictionary]) {
            return @{
                Ok    = [bool]$res["Ok"]
                Error = if ($res["Error"]) { [string]$res["Error"] } else { "" }
            }
        }
        return @{ Ok = [bool]$res; Error = if ($res) { "" } else { "DeleteFile hook returned false" } }
    }
    $err = ""
    $ok = [RoKSessionNative]::DeleteFileWithVerify($fullPath, [ref]$err)
    return @{ Ok = $ok; Error = $err }
}

function Test-SessionAcifHasValidAuth([string]$acifJson, $outInfo = $null) {
    $info = @{
        Valid         = $false
        HasToken      = $false
        AppUid        = ""
        Account       = ""
        LilithAccount = ""
        LoginType     = -1
        OpenId        = ""
        IsGuest       = $false
    }
    $assignOut = {
        param($target, $val)
        if ($target -is [ref]) {
            $target.Value = $val
        } elseif ($target -is [System.Collections.IDictionary]) {
            foreach ($k in $val.Keys) { $target[$k] = $val[$k] }
        }
    }
    if ([string]::IsNullOrWhiteSpace($acifJson)) {
        & $assignOut $outInfo $info
        return $false
    }
    try {
        $obj = $acifJson | ConvertFrom-Json
        if ($null -eq $obj) {
            & $assignOut $outInfo $info
            return $false
        }
        $candidates = @()
        if ($null -ne $obj.PSObject.Properties["last_account"] -and $null -ne $obj.last_account) {
            $candidates += $obj.last_account
        }
        if ($null -ne $obj.PSObject.Properties["historical_acc"] -and $null -ne $obj.historical_acc) {
            foreach ($ha in @($obj.historical_acc)) {
                if ($null -ne $ha) { $candidates += $ha }
            }
        }
        foreach ($cand in $candidates) {
            $tok = if ($null -ne $cand.PSObject.Properties["app_token"] -and $cand.app_token) { [string]$cand.app_token } else { "" }
            $uid = 0L
            if ($null -ne $cand.PSObject.Properties["app_uid"] -and $null -ne $cand.app_uid) {
                try { $uid = [int64]$cand.app_uid } catch { $uid = 0L }
            }
            if ($tok.Length -ge 6 -or $uid -gt 0L) {
                $accStr = if ($null -ne $cand.PSObject.Properties["account"] -and $cand.account) { ([string]$cand.account).Trim() } else { "" }
                $lilStr = if ($null -ne $cand.PSObject.Properties["lilith_account"] -and $cand.lilith_account) { ([string]$cand.lilith_account).Trim() } else { "" }
                $lt = if ($null -ne $cand.PSObject.Properties["login_type"] -and $null -ne $cand.login_type) { [int]$cand.login_type } else { -1 }
                $oid = if ($null -ne $cand.PSObject.Properties["open_id"] -and $cand.open_id) { [string]$cand.open_id } else { "" }
                $info.Valid = $true
                $info.HasToken = ($tok.Length -ge 6)
                $info.AppUid = if ($uid -gt 0L) { [string]$uid } else { "" }
                $info.Account = $accStr
                $info.LilithAccount = $lilStr
                $info.LoginType = $lt
                $info.OpenId = $oid
                $info.IsGuest = ($lt -eq 0 -and (-not $lilStr) -and ((-not $accStr) -or ($accStr -ieq "Player") -or ($accStr -ieq "Guest")))
                & $assignOut $outInfo $info
                return $true
            }
        }
    } catch {}
    & $assignOut $outInfo $info
    return $false
}

function Get-SessionProfileManagedSpec([string]$accName) {
    $accDir = if ($accName -and $AccountsRoot) { Join-Path $AccountsRoot $accName } else { "" }
    $sdkInfo = $null
    if ($accName -and (Get-Command Get-BoxSdkIds -ErrorAction SilentlyContinue)) {
        $sdkInfo = Get-BoxSdkIds $accName
    }
    $gameVer = if ($sdkInfo -and $sdkInfo.GameVersion) { [string]$sdkInfo.GameVersion } elseif ($accName -and (Get-Command Resolve-BoxGameVersion -ErrorAction SilentlyContinue)) { Resolve-BoxGameVersion $accName } else { "intl" }
    $gameVer = if ($gameVer -eq "vn") { "vn" } else { "intl" }
    $sdkAppId = if ($sdkInfo -and $sdkInfo.AppId) { [string]$sdkInfo.AppId } elseif ($gameVer -eq "vn") { "6626468" } else { "2104267" }
    $parkEnvId = if ($sdkInfo -and $sdkInfo.ParkEnvId) { [string]$sdkInfo.ParkEnvId } elseif ($gameVer -eq "vn") { "prodf98f4160e6f3f744828e5b57dfa1" } else { "prod95fa8d9f035da4e7f4ca8317b3e5" }

    $sdkRelPaths = @(
        "Profile\.limpc\$sdkAppId\prod\acif.dat",
        "save\limpc\$sdkAppId\prod\acif.dat",
        "Profile\.limpc\$parkEnvId\common_data.dat",
        "Profile\.limpc\$parkEnvId\env.dat",
        "Profile\.limpc\$parkEnvId\.lim\config.json"
    )

    $settingsList = New-Object System.Collections.Generic.List[string]
    $seenSettings = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
    $addSetting = {
        param([string]$rp)
        if ($seenSettings.Add($rp)) { [void]$settingsList.Add($rp) }
    }
    & $addSetting "save\GameSetting_device"
    & $addSetting "save\GameSetting_player_0"

    if ($accDir) {
        $saveDir = Join-Path $accDir "save"
        if ([System.IO.Directory]::Exists($saveDir)) {
            try {
                $gsFiles = @(Get-ChildItem -LiteralPath $saveDir -Filter "GameSetting_player_*" -File -ErrorAction SilentlyContinue | Sort-Object Name)
                foreach ($gsf in $gsFiles) {
                    if ($gsf.Name -match '^GameSetting_player_\d+$') {
                        & $addSetting ("save\" + $gsf.Name)
                    }
                }
            } catch {}
        }
    }

    foreach ($sRel in @(
        "save\IsGraphicSettingV2",
        "save\musicvolume",
        "save\firstsavelanguage",
        "save\Setting_FastFight",
        "save\SETTING_GoToRecord",
        "save\PCShortCutV3",
        "save\PCShortCutTrackV3"
    )) {
        & $addSetting $sRel
    }

    $gameRelPaths = @(
        "save\LoginData",
        "save\LoginDataV2",
        "save\playAppUid",
        "save\PRE_USER_REGION_AND_SERVER",
        "save\active_role.txt",
        "save\SwitchCharacter",
        "save\target_role_sdk_ack.txt"
    )

    $allRel = @($sdkRelPaths + @($settingsList.ToArray()) + $gameRelPaths)
    $fixedAllowPrefixes = @(
        "Profile\.limpc\",
        "save\limpc\",
        "save\LoginData",
        "save\LoginDataV2",
        "save\playAppUid",
        "save\PRE_USER_REGION_AND_SERVER",
        "save\active_role.txt",
        "save\SwitchCharacter",
        "save\target_role_sdk_ack.txt",
        "save\GameSetting_device",
        "save\GameSetting_player_",
        "save\IsGraphicSettingV2",
        "save\musicvolume",
        "save\firstsavelanguage",
        "save\Setting_FastFight",
        "save\SETTING_GoToRecord",
        "save\PCShortCutV3",
        "save\PCShortCutTrackV3"
    )

    return @{
        AccName                    = $accName
        AccDir                     = $accDir
        GameVersion                = $gameVer
        SdkAppId                   = $sdkAppId
        ParkEnvId                  = $parkEnvId
        SdkRelPaths                = $sdkRelPaths
        SettingsRelPaths           = @($settingsList.ToArray())
        GameRelPaths               = $gameRelPaths
        AllManagedRelPaths         = $allRel
        FixedDeleteAllowlistPrefixes = $fixedAllowPrefixes
    }
}

function Read-SessionFilesWithStabilityCheck([string]$accName, [string[]]$relPaths, [hashtable]$Hooks = $null) {
    if ([string]::IsNullOrWhiteSpace($accName)) {
        return @{ Ok = $false; ErrorCode = "INVALID_BOX"; ChangedFiles = @(); Files = @{}; MissingRelPaths = @(); Message = (U "T\u00ean Box kh\u00f4ng h\u1ee3p l\u1ec7.") }
    }
    $accDir = Join-Path $AccountsRoot $accName
    if (-not [System.IO.Directory]::Exists($accDir)) {
        return @{ Ok = $false; ErrorCode = "BOX_NOT_FOUND"; ChangedFiles = @(); Files = @{}; MissingRelPaths = @(); Message = ((U "Kh\u00f4ng t\u00ecm th\u1ea5y th\u01b0 m\u1ee5c Box: ") + $accName) }
    }

    $pass1Map = @{}
    $pass2Map = @{}
    $resolvedList = New-Object System.Collections.Generic.List[hashtable]
    $succeeded = $false

    try {
        foreach ($rp in @($relPaths)) {
            $safe = Resolve-SessionSafeRelPath $accDir $rp
            if ($null -eq $safe) {
                return @{
                    Ok              = $false
                    ErrorCode       = "UNSAFE_PATH"
                    ChangedFiles    = @([string]$rp)
                    Files           = @{}
                    MissingRelPaths = @()
                    Message         = ((U "\u0110\u01b0\u1eddng d\u1eabn t\u1ec7p phi\u00ean kh\u00f4ng an to\u00e0n: ") + $rp)
                }
            }
            [void]$resolvedList.Add($safe)
        }

        # Pass 1
        foreach ($item in $resolvedList) {
            $b1 = Invoke-SessionReadFileBytes $item.FullPath $Hooks
            if ($null -ne $b1) {
                $h1 = [RoKSessionNative]::ComputeBytesSha256Hex($b1)
                $pass1Map[$item.RelPath] = @{ Exists = $true; Bytes = $b1; Length = $b1.Length; Sha256 = $h1 }
            } else {
                $pass1Map[$item.RelPath] = @{ Exists = $false; Bytes = $null; Length = 0; Sha256 = "" }
            }
        }

        $delayMs = 120
        if ($Hooks -and $Hooks.ContainsKey("CaptureDelayMs") -and $null -ne $Hooks.CaptureDelayMs) {
            $delayMs = [int]$Hooks.CaptureDelayMs
        }
        if ($delayMs -gt 0) {
            [System.Threading.Thread]::Sleep($delayMs)
        }

        $hasBeforeSecond = ($Hooks -and $Hooks.ContainsKey("BeforeSecondRead") -and $null -ne $Hooks.BeforeSecondRead)

        # Pass 2
        $changed = New-Object System.Collections.Generic.List[string]
        $snapshotFiles = @{}
        $missingPaths = New-Object System.Collections.Generic.List[string]

        foreach ($item in $resolvedList) {
            $rel = $item.RelPath
            if ($hasBeforeSecond) {
                & $Hooks.BeforeSecondRead $rel 2
            }
            $b2 = Invoke-SessionReadFileBytes $item.FullPath $Hooks
            $p1 = $pass1Map[$rel]
            $e2 = ($null -ne $b2)
            $l2 = if ($e2) { $b2.Length } else { 0 }
            $h2 = if ($e2) { [RoKSessionNative]::ComputeBytesSha256Hex($b2) } else { "" }

            $pass2Map[$rel] = @{ Exists = $e2; Bytes = $b2; Length = $l2; Sha256 = $h2 }

            if (($p1.Exists -ne $e2) -or ($p1.Length -ne $l2) -or ($p1.Sha256 -ne $h2)) {
                [void]$changed.Add($rel)
            } elseif ($e2) {
                $snapshotFiles[$rel] = @{
                    RelPath  = $rel
                    FullPath = $item.FullPath
                    Bytes    = $b2
                    Length   = $l2
                    Sha256   = $h2
                }
            } else {
                [void]$missingPaths.Add($rel)
            }
        }

        if ($changed.Count -gt 0) {
            return @{
                Ok              = $false
                ErrorCode       = "UNSTABLE_STATE"
                ChangedFiles    = @($changed.ToArray())
                Files           = @{}
                MissingRelPaths = @()
                Message         = ((U "Tr\u1ea1ng th\u00e1i phi\u00ean \u0111ang thay \u0111\u1ed5i khi \u0111\u1ecdc hai l\u1ea7n: ") + ($changed -join ", "))
            }
        }

        $succeeded = $true
        return @{
            Ok              = $true
            ErrorCode       = ""
            ChangedFiles    = @()
            Files           = $snapshotFiles
            MissingRelPaths = @($missingPaths.ToArray())
            Message         = "OK"
        }
    } catch {
        return @{
            Ok              = $false
            ErrorCode       = "READ_ERROR"
            ChangedFiles    = @()
            Files           = @{}
            MissingRelPaths = @()
            Message         = $_.Exception.Message
        }
    } finally {
        foreach ($p1Ent in $pass1Map.Values) {
            if ($null -ne $p1Ent -and $p1Ent.Bytes -is [byte[]]) {
                [RoKSessionNative]::ZeroMemoryBytes($p1Ent.Bytes)
                $p1Ent.Bytes = $null
            }
        }
        if (-not $succeeded) {
            foreach ($p2Ent in $pass2Map.Values) {
                if ($null -ne $p2Ent -and $p2Ent.Bytes -is [byte[]]) {
                    [RoKSessionNative]::ZeroMemoryBytes($p2Ent.Bytes)
                    $p2Ent.Bytes = $null
                }
            }
        }
    }
}

function Protect-SessionProfilePayload([hashtable]$payloadObj) {
    if ($null -eq $payloadObj) {
        return @{ Ok = $false; ErrorCode = "INVALID_PAYLOAD"; Message = "Payload is null" }
    }
    [byte[]]$plainBytes = $null
    [byte[]]$cipherBytes = $null
    [byte[]]$entropyBytes = $null
    try {
        $jsonStr = $payloadObj | ConvertTo-Json -Depth 8 -Compress
        $plainBytes = [System.Text.Encoding]::UTF8.GetBytes($jsonStr)
        $shaHex = [RoKSessionNative]::ComputeBytesSha256Hex($plainBytes)
        $entropyBytes = Get-SessionEntropyBytes
        $cipherBytes = [RoKSessionNative]::ProtectDpapiBytes($plainBytes, $entropyBytes)
        $b64Cipher = [Convert]::ToBase64String($cipherBytes)
        return @{
            Ok                     = $true
            PayloadSha256          = $shaHex
            DpapiEntropyTag        = $script:SessionProfileEntropyTag
            ProtectedPayloadBase64 = $b64Cipher
            ErrorCode              = ""
            Message                = "OK"
        }
    } catch {
        return @{
            Ok                     = $false
            PayloadSha256          = ""
            DpapiEntropyTag        = $script:SessionProfileEntropyTag
            ProtectedPayloadBase64 = ""
            ErrorCode              = "DPAPI_PROTECT_FAILED"
            Message                = $_.Exception.Message
        }
    } finally {
        [RoKSessionNative]::ZeroMemoryBytes($plainBytes)
        [RoKSessionNative]::ZeroMemoryBytes($cipherBytes)
        [RoKSessionNative]::ZeroMemoryBytes($entropyBytes)
    }
}

function Unprotect-SessionProfilePayload([string]$envelopeJson) {
    if ([string]::IsNullOrWhiteSpace($envelopeJson)) {
        return @{ Ok = $false; ErrorCode = "INVALID_PROFILE"; Message = (U "H\u1ed3 s\u01a1 phi\u00ean tr\u1ed1ng.") }
    }
    $envObj = $null
    try {
        $envObj = $envelopeJson | ConvertFrom-Json
    } catch {
        return @{ Ok = $false; ErrorCode = "INVALID_PROFILE"; Message = (U "JSON h\u1ed3 s\u01a1 phi\u00ean kh\u00f4ng h\u1ee3p l\u1ec7.") }
    }
    if ($null -eq $envObj) {
        return @{ Ok = $false; ErrorCode = "INVALID_PROFILE"; Message = (U "H\u1ed3 s\u01a1 phi\u00ean kh\u00f4ng h\u1ee3p l\u1ec7.") }
    }
    $fmtVer = -1
    if ($null -ne $envObj.PSObject.Properties["FormatVersion"] -and $null -ne $envObj.FormatVersion) {
        try { $fmtVer = [int]$envObj.FormatVersion } catch { $fmtVer = -1 }
    } else {
        return @{ Ok = $false; ErrorCode = "INVALID_PROFILE"; Message = (U "Thi\u1ebfu FormatVersion trong h\u1ed3 s\u01a1 phi\u00ean.") }
    }
    if ($fmtVer -ne 1) {
        return @{ Ok = $false; ErrorCode = "UNSUPPORTED_VERSION"; Message = ((U "Kh\u00f4ng h\u1ed7 tr\u1ee3 FormatVersion: ") + $fmtVer) }
    }
    $b64Cipher = if ($null -ne $envObj.PSObject.Properties["ProtectedPayloadBase64"]) { [string]$envObj.ProtectedPayloadBase64 } else { "" }
    $expectedSha = if ($null -ne $envObj.PSObject.Properties["PayloadSha256"]) { ([string]$envObj.PayloadSha256).Trim() } else { "" }
    $entropyTag = if ($null -ne $envObj.PSObject.Properties["DpapiEntropyTag"] -and $envObj.DpapiEntropyTag) { [string]$envObj.DpapiEntropyTag } else { $script:SessionProfileEntropyTag }
    if ([string]::IsNullOrWhiteSpace($b64Cipher) -or [string]::IsNullOrWhiteSpace($expectedSha)) {
        return @{ Ok = $false; ErrorCode = "INVALID_PROFILE"; Message = (U "Thi\u1ebfu d\u1eef li\u1ec7u m\u00e3 h\u00f3a ho\u1eb7c m\u00e3 ki\u1ec3m tra DPAPI.") }
    }
    if ($entropyTag -ne $script:SessionProfileEntropyTag) {
        return @{ Ok = $false; ErrorCode = "INVALID_PROFILE"; Message = (U "Sai DpapiEntropyTag c\u1ee7a h\u1ed3 s\u01a1 phi\u00ean.") }
    }

    [byte[]]$cipherBytes = $null
    [byte[]]$plainBytes = $null
    [byte[]]$entropyBytes = $null
    try {
        try {
            $cipherBytes = [Convert]::FromBase64String($b64Cipher)
        } catch {
            return @{ Ok = $false; ErrorCode = "INVALID_PROFILE"; Message = (U "ProtectedPayloadBase64 kh\u00f4ng h\u1ee3p l\u1ec7.") }
        }
        $entropyBytes = [System.Text.Encoding]::UTF8.GetBytes($entropyTag)
        try {
            $plainBytes = [RoKSessionNative]::UnprotectDpapiBytes($cipherBytes, $entropyBytes)
        } catch {
            return @{ Ok = $false; ErrorCode = "DPAPI_DECRYPT_FAILED"; Message = ((U "Gi\u1ea3i m\u00e3 DPAPI th\u1ea5t b\u1ea1i: ") + $_.Exception.Message) }
        }
        if ($null -eq $plainBytes -or $plainBytes.Length -eq 0) {
            return @{ Ok = $false; ErrorCode = "DPAPI_DECRYPT_FAILED"; Message = (U "D\u1eef li\u1ec7u gi\u1ea3i m\u00e3 DPAPI r\u1ed7ng.") }
        }

        $actualSha = [RoKSessionNative]::ComputeBytesSha256Hex($plainBytes)
        if (-not [string]::Equals($actualSha, $expectedSha, [System.StringComparison]::OrdinalIgnoreCase)) {
            return @{ Ok = $false; ErrorCode = "CHECKSUM_MISMATCH"; Message = (U "M\u00e3 SHA-256 c\u1ee7a d\u1eef li\u1ec7u phi\u00ean kh\u00f4ng kh\u1edbp.") }
        }

        $plainJson = [System.Text.Encoding]::UTF8.GetString($plainBytes)
        $payloadObj = $plainJson | ConvertFrom-Json
        if ($null -eq $payloadObj) {
            return @{ Ok = $false; ErrorCode = "INVALID_PROFILE"; Message = (U "N\u1ed9i dung JSON phi\u00ean kh\u00f4ng h\u1ee3p l\u1ec7.") }
        }

        return @{
            Ok        = $true
            Envelope  = $envObj
            Payload   = $payloadObj
            ErrorCode = ""
            Message   = "OK"
        }
    } catch {
        return @{ Ok = $false; ErrorCode = "INVALID_PROFILE"; Message = $_.Exception.Message }
    } finally {
        [RoKSessionNative]::ZeroMemoryBytes($cipherBytes)
        [RoKSessionNative]::ZeroMemoryBytes($plainBytes)
        [RoKSessionNative]::ZeroMemoryBytes($entropyBytes)
    }
}

function Capture-AccountSessionProfile([string]$accName, [string]$ProfilePath = "", [hashtable]$Hooks = $null) {
    if ([string]::IsNullOrWhiteSpace($accName)) {
        return @{ Ok = $false; ErrorCode = "INVALID_BOX"; Message = (U "T\u00ean Box kh\u00f4ng h\u1ee3p l\u1ec7.") }
    }
    $accDir = Join-Path $AccountsRoot $accName
    $saveDir = Join-Path $accDir "save"
    if (-not [System.IO.Directory]::Exists($saveDir)) {
        return @{ Ok = $false; ErrorCode = "BOX_NOT_FOUND"; Message = ((U "Kh\u00f4ng t\u00ecm th\u1ea5y th\u01b0 m\u1ee5c save c\u1ee7a Box: ") + $accName) }
    }

    $spec = Get-SessionProfileManagedSpec $accName
    $readRes = Read-SessionFilesWithStabilityCheck $accName $spec.AllManagedRelPaths $Hooks
    if (-not $readRes.Ok) {
        return @{
            Ok           = $false
            ErrorCode    = $readRes.ErrorCode
            ChangedFiles = $readRes.ChangedFiles
            Message      = $readRes.Message
        }
    }

    $payloadObj = $null
    [byte[]]$envBytes = $null
    try {
        $files = $readRes.Files
        $sdkAppId = $spec.SdkAppId

        # 1. Validate active SDK acif.dat
        $acifProfRel = "Profile\.limpc\$sdkAppId\prod\acif.dat"
        $acifSaveRel = "save\limpc\$sdkAppId\prod\acif.dat"
        $acifAuthInfo = $null
        $acifValid = $false
        foreach ($acRel in @($acifProfRel, $acifSaveRel)) {
            if ($files.ContainsKey($acRel) -and $files[$acRel].Bytes -is [byte[]] -and $files[$acRel].Bytes.Length -gt 0) {
                $decAcif = ConvertFrom-LimpcAcifBytes $files[$acRel].Bytes
                $tmpInfo = $null
                if (Test-SessionAcifHasValidAuth $decAcif ([ref]$tmpInfo)) {
                    $acifValid = $true
                    $acifAuthInfo = $tmpInfo
                    break
                }
            }
        }
        if (-not $acifValid) {
            return @{
                Ok        = $false
                ErrorCode = "MISSING_SDK_STATE"
                Message   = (U "Thi\u1ebfu tr\u1ea1ng th\u00e1i \u0111\u0103ng nh\u1eadp SDK h\u1ee3p l\u1ec7 (acif.dat kh\u00f4ng c\u00f3 token/UID).")
            }
        }

        # 2. Validate save\LoginData
        $ldRel = "save\LoginData"
        if (-not $files.ContainsKey($ldRel) -or -not ($files[$ldRel].Bytes -is [byte[]]) -or $files[$ldRel].Bytes.Length -le 0) {
            return @{
                Ok        = $false
                ErrorCode = "MISSING_LOGIN_DATA"
                Message   = (U "Thi\u1ebfu t\u1ec7p LoginData c\u1ee7a Game.")
            }
        }
        $ldBytes = $files[$ldRel].Bytes
        $ldDiskPath = Join-Path $accDir $ldRel
        $ldParsed = @{}
        if ([System.IO.File]::Exists($ldDiskPath)) {
            $ldParsed = Parse-RoKSaveKeyValues $ldDiskPath
        }
        $hasValidLdKv = ($null -ne $ldParsed) -and (
            ($ldParsed.ContainsKey("app_uid") -and ([long]$ldParsed["app_uid"] -gt 0L)) -or
            ($ldParsed.ContainsKey("region") -and (-not [string]::IsNullOrWhiteSpace([string]$ldParsed["region"]))) -or
            ($ldParsed.ContainsKey("ip") -and (-not [string]::IsNullOrWhiteSpace([string]$ldParsed["ip"]))) -or
            ($ldParsed.ContainsKey("IDFA") -and (-not [string]::IsNullOrWhiteSpace([string]$ldParsed["IDFA"])))
        )
        $hasGuestBinaryLd = ($acifAuthInfo -and $acifAuthInfo.IsGuest -and $acifAuthInfo.HasToken -and $ldBytes.Length -ge 8 -and ($ldBytes[0] -eq 0xFF -or $ldBytes[0] -eq 0x04 -or ($ldBytes | Where-Object { $_ -eq 0x04 -or $_ -eq 0x00 } | Select-Object -First 1)))
        if (-not ($hasValidLdKv -or $hasGuestBinaryLd)) {
            return @{
                Ok        = $false
                ErrorCode = "MISSING_LOGIN_DATA"
                Message   = (U "T\u1ec7p LoginData r\u1ed7ng ho\u1eb7c kh\u00f4ng \u0111\u1ecdc \u0111\u01b0\u1ee3c d\u1eef li\u1ec7u \u0111\u0103ng nh\u1eadp.")
            }
        }

        # 3. Resolve character, kingdom & box identity metadata
        $meta = Get-AccountMeta
        $entry = Ensure-AccountMetaEntry $meta $accName
        $rep = Get-RealBoxSaveReport $accName $accDir $true

        $appUid = ""
        if ($rep -and $rep.AppUid -and ([string]$rep.AppUid -match '^[1-9]\d+$')) {
            $appUid = [string]$rep.AppUid
        } elseif ($ldParsed -and $ldParsed.ContainsKey("app_uid") -and ([long]$ldParsed["app_uid"] -gt 0L)) {
            $appUid = [string]([long]$ldParsed["app_uid"])
        } elseif ($acifAuthInfo -and $acifAuthInfo.AppUid) {
            $appUid = [string]$acifAuthInfo.AppUid
        }

        $roleId = ""
        if ($rep -and $rep.ActiveRoleId -and ([string]$rep.ActiveRoleId -match '^[1-9]\d+$')) {
            $roleId = [string]$rep.ActiveRoleId
        } elseif ($entry.SelectedRoleId -and ([string]$entry.SelectedRoleId -match '^[1-9]\d+$')) {
            $roleId = [string]$entry.SelectedRoleId
        } elseif ($rep -and $rep.Characters -and @($rep.Characters).Count -gt 0) {
            $matchCh = $null
            if ($appUid) {
                $matchCh = $rep.Characters | Where-Object { [string]$_.OwnerAppUid -eq $appUid } | Select-Object -First 1
            }
            if ($matchCh -and $matchCh.RoleId) {
                $roleId = [string]$matchCh.RoleId
            } elseif ($rep.Characters[0].RoleId) {
                $roleId = [string]$rep.Characters[0].RoleId
            }
        }

        $charObj = $null
        if ($roleId -and $rep -and $rep.Characters) {
            foreach ($ch in @($rep.Characters)) {
                if ([string]$ch.RoleId -eq $roleId) { $charObj = $ch; break }
            }
        }

        $serverId = ""
        if ($charObj -and $charObj.RawServerId -and ([string]$charObj.RawServerId -match '^[1-9]\d*$')) {
            $serverId = [string]$charObj.RawServerId
        } elseif ($rep -and $rep.ActiveServerId -and ([string]$rep.ActiveServerId -match '^[1-9]\d*$')) {
            $serverId = [string]$rep.ActiveServerId
        } elseif ($entry.SelectedServerId -and ([string]$entry.SelectedServerId -match '^[1-9]\d*$')) {
            $serverId = [string]$entry.SelectedServerId
        } elseif ($rep -and $rep.DefaultServer -and ([string]$rep.DefaultServer -match '^[1-9]\d*$')) {
            $serverId = [string]$rep.DefaultServer
        }

        $kingdomDisp = ""
        if ($charObj -and $charObj.Server -and ([string]$charObj.Server -ne "--")) {
            $kingdomDisp = [string]$charObj.Server
        } elseif ($serverId) {
            $kdCode = if (Get-Command Convert-RoKRealServerToKingdomCode -ErrorAction SilentlyContinue) { Convert-RoKRealServerToKingdomCode $serverId } else { "" }
            $kingdomDisp = if ($kdCode) { "#$kdCode" } else { "#$serverId" }
        } elseif ($entry.TargetKingdom) {
            $tk = ([string]$entry.TargetKingdom).Trim()
            $kingdomDisp = if ($tk.StartsWith("#")) { $tk } else { "#$tk" }
        }

        $govName = ""
        if ($charObj -and $charObj.GovernorName) {
            $govName = [string]$charObj.GovernorName
        } elseif ($rep -and $rep.GovernorName) {
            $govName = [string]$rep.GovernorName
        } elseif ($entry.Label) {
            $govName = [string]$entry.Label
        }

        $isGuest = $false
        if ($acifAuthInfo -and $acifAuthInfo.IsGuest) {
            $isGuest = $true
        } elseif (($entry.OnboardingMode -ieq "GUEST") -and [string]::IsNullOrWhiteSpace([string]$entry.Username) -and [string]::IsNullOrWhiteSpace([string]$entry.BoundUsername)) {
            $isGuest = $true
        }

        $idfaVal = if ($entry.Idfa) { [string]$entry.Idfa } elseif ($rep -and $rep.IdfaOnDisk) { [string]$rep.IdfaOnDisk } elseif ($ldParsed.ContainsKey("IDFA")) { [string]$ldParsed["IDFA"] } else { "" }
        $gidVal = if ($entry.Gid) { [string]$entry.Gid } elseif ($rep -and $rep.GidOnDisk) { [string]$rep.GidOnDisk } else { "" }
        $instVal = if ($entry.InstallId) { [string]$entry.InstallId } elseif ($rep -and $rep.InstallIdOnDisk) { [string]$rep.InstallIdOnDisk } else { "" }

        # 4. Categorize captured file entries
        $sdkSet = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
        foreach ($sr in $spec.SdkRelPaths) { [void]$sdkSet.Add($sr) }
        $setSet = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
        foreach ($sr in $spec.SettingsRelPaths) { [void]$setSet.Add($sr) }
        $gameSet = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
        foreach ($gr in $spec.GameRelPaths) { [void]$gameSet.Add($gr) }

        $sdkEntries = New-Object System.Collections.Generic.List[hashtable]
        $settingsEntries = New-Object System.Collections.Generic.List[hashtable]
        $gameEntries = New-Object System.Collections.Generic.List[hashtable]

        foreach ($rp in $spec.AllManagedRelPaths) {
            if (-not $files.ContainsKey($rp)) { continue }
            $fe = $files[$rp]
            $entryRec = @{
                RelPath       = $fe.RelPath
                Sha256        = $fe.Sha256
                ContentBase64 = [Convert]::ToBase64String($fe.Bytes)
            }
            if ($sdkSet.Contains($rp)) { [void]$sdkEntries.Add($entryRec) }
            elseif ($setSet.Contains($rp)) { [void]$settingsEntries.Add($entryRec) }
            elseif ($gameSet.Contains($rp)) { [void]$gameEntries.Add($entryRec) }
        }

        $capturedUtc = [DateTime]::UtcNow.ToString("o")
        $payloadObj = @{
            FormatVersion   = 1
            BoxName         = $accName
            GameVersion     = $spec.GameVersion
            SdkAppId        = $spec.SdkAppId
            ParkEnvId       = $spec.ParkEnvId
            IsGuest         = $isGuest
            Identity        = @{
                AppUid         = $appUid
                RoleId         = $roleId
                ServerId       = $serverId
                KingdomDisplay = $kingdomDisp
                GovernorName   = $govName
                Username       = [string]$entry.Username
                BoundUsername  = [string]$entry.BoundUsername
                Idfa           = $idfaVal
                Gid            = $gidVal
                InstallId      = $instVal
            }
            SdkEntries      = @($sdkEntries.ToArray())
            SettingsEntries = @($settingsEntries.ToArray())
            GameEntries     = @($gameEntries.ToArray())
            ManagedRelPaths = @($spec.AllManagedRelPaths)
        }

        $prot = Protect-SessionProfilePayload $payloadObj
        if (-not $prot.Ok) {
            return @{
                Ok        = $false
                ErrorCode = $prot.ErrorCode
                Message   = $prot.Message
            }
        }

        $outPath = $ProfilePath
        if ([string]::IsNullOrWhiteSpace($outPath)) {
            $profDir = Join-Path $saveDir "session_profiles"
            $fileName = if ($roleId -match '^[1-9]\d+$') {
                "profile_$roleId.roksession"
            } elseif ($appUid -match '^[1-9]\d+$') {
                "profile_app_$appUid.roksession"
            } else {
                "profile_$accName.roksession"
            }
            $outPath = Join-Path $profDir $fileName
        }

        $envelopeObj = [ordered]@{
            FormatVersion          = 1
            ProfileId              = ([guid]::NewGuid().ToString())
            CapturedUtc            = $capturedUtc
            BoxName                = $accName
            GameVersion            = $spec.GameVersion
            SdkAppId               = $spec.SdkAppId
            ParkEnvId              = $spec.ParkEnvId
            IsGuest                = $isGuest
            Character              = [ordered]@{
                RoleId         = $roleId
                GovernorName   = $govName
                ServerId       = $serverId
                KingdomDisplay = $kingdomDisp
                AppUid         = $appUid
            }
            PayloadSha256          = $prot.PayloadSha256
            DpapiEntropyTag        = $prot.DpapiEntropyTag
            ProtectedPayloadBase64 = $prot.ProtectedPayloadBase64
        }
        $envJson = $envelopeObj | ConvertTo-Json -Depth 6
        $envBytes = [System.Text.Encoding]::UTF8.GetBytes($envJson)

        $wr = Invoke-SessionWriteFileBytes $outPath $envBytes $Hooks
        if (-not $wr.Ok) {
            return @{
                Ok        = $false
                ErrorCode = "WRITE_FAILED"
                Message   = ((U "Kh\u00f4ng th\u1ec3 ghi h\u1ed3 s\u01a1 phi\u00ean: ") + $wr.Error)
            }
        }

        $entry.SessionProfilePath = $outPath
        $entry.SessionProfileRoleId = $roleId
        $entry.SessionProfileKingdom = $kingdomDisp
        $entry.SessionProfileGovernorName = $govName
        $entry.SessionProfileAppUid = $appUid
        $entry.SessionProfileCapturedUtc = $capturedUtc
        $meta[$accName] = $entry
        Save-AccountMeta $meta
        Clear-SessionBoxCaches $accName

        Write-SessionLogSafe $accName ((U "\u0110\u00e3 l\u01b0u h\u1ed3 s\u01a1 phi\u00ean \u0111\u0103ng nh\u1eadp DPAPI: NV [") + $(if ($roleId) { $roleId } else { "--" }) + "] " + $kingdomDisp)

        return @{
            Ok             = $true
            ErrorCode      = ""
            Message        = "OK"
            ProfilePath    = $outPath
            RoleId         = $roleId
            ServerId       = $serverId
            KingdomDisplay = $kingdomDisp
            GovernorName   = $govName
            AppUid         = $appUid
            IsGuest        = $isGuest
            CapturedUtc    = $capturedUtc
        }
    } finally {
        if ($readRes -and $readRes.Files) {
            foreach ($fe in $readRes.Files.Values) {
                if ($null -ne $fe -and $fe.Bytes -is [byte[]]) {
                    [RoKSessionNative]::ZeroMemoryBytes($fe.Bytes)
                    $fe.Bytes = $null
                }
            }
        }
        [RoKSessionNative]::ZeroMemoryBytes($envBytes)
        if ($null -ne $payloadObj) {
            foreach ($grp in @($payloadObj.SdkEntries, $payloadObj.SettingsEntries, $payloadObj.GameEntries)) {
                foreach ($pe in @($grp)) {
                    if ($pe -is [System.Collections.IDictionary]) { $pe["ContentBase64"] = $null }
                }
            }
        }
    }
}

function Test-SessionProfileValid(
    [string]$ProfilePath,
    [string]$expectedBoxName = "",
    [string]$targetGameVersion = "",
    [switch]$ValidateOnly,
    [switch]$IncludeDecodedBytes
) {
    if ([string]::IsNullOrWhiteSpace($ProfilePath) -or (-not [System.IO.File]::Exists($ProfilePath))) {
        return @{ Ok = $false; ErrorCode = "INVALID_PROFILE"; Message = (U "Kh\u00f4ng t\u00ecm th\u1ea5y t\u1ec7p h\u1ed3 s\u01a1 phi\u00ean.") }
    }

    $decodedAll = New-Object System.Collections.Generic.List[object]
    $validOk = $false
    $keepDecoded = ([bool]$IncludeDecodedBytes) -and (-not [bool]$ValidateOnly)

    try {
        $rawJson = [System.IO.File]::ReadAllText($ProfilePath, [System.Text.Encoding]::UTF8)
        $unprot = Unprotect-SessionProfilePayload $rawJson
        if (-not $unprot.Ok) {
            return @{ Ok = $false; ErrorCode = $unprot.ErrorCode; Message = $unprot.Message }
        }

        $envObj = $unprot.Envelope
        $payload = $unprot.Payload
        $pFmt = -1
        if ($null -ne $payload.PSObject.Properties["FormatVersion"] -and $null -ne $payload.FormatVersion) {
            try { $pFmt = [int]$payload.FormatVersion } catch { $pFmt = -1 }
        }
        if ($pFmt -ne 1) {
            return @{ Ok = $false; ErrorCode = "UNSUPPORTED_VERSION"; Message = ((U "Phien b\u1ea3n payload kh\u00f4ng h\u1ee3p l\u1ec7: ") + $pFmt) }
        }

        $pVer = if ($null -ne $payload.PSObject.Properties["GameVersion"] -and $payload.GameVersion) {
            $gvRaw = ([string]$payload.GameVersion).Trim().ToLowerInvariant()
            if ($gvRaw -eq "vn") { "vn" } elseif ($gvRaw -eq "intl") { "intl" } else { "" }
        } else { "" }
        if (-not $pVer) {
            return @{ Ok = $false; ErrorCode = "INVALID_PROFILE"; Message = (U "H\u1ed3 s\u01a1 phi\u00ean thi\u1ebfu GameVersion.") }
        }
        $pSdkId = if ($null -ne $payload.PSObject.Properties["SdkAppId"]) { ([string]$payload.SdkAppId).Trim() } else { "" }
        $expectedSdkForPVer = if ($pVer -eq "vn") { "6626468" } else { "2104267" }
        if ($pSdkId -and $pSdkId -ne $expectedSdkForPVer) {
            return @{ Ok = $false; ErrorCode = "VERSION_MISMATCH"; Message = (U "SdkAppId trong h\u1ed3 s\u01a1 kh\u00f4ng kh\u1edbp GameVersion.") }
        }
        if (-not $pSdkId) { $pSdkId = $expectedSdkForPVer }

        $expVer = ""
        if (-not [string]::IsNullOrWhiteSpace($targetGameVersion)) {
            $tvNorm = $targetGameVersion.Trim().ToLowerInvariant()
            $expVer = if ($tvNorm -eq "vn") { "vn" } else { "intl" }
        } elseif (-not [string]::IsNullOrWhiteSpace($expectedBoxName)) {
            if (Get-Command Get-BoxSdkIds -ErrorAction SilentlyContinue) {
                $boxSdk = Get-BoxSdkIds $expectedBoxName
                $expVer = [string]$boxSdk.GameVersion
            } elseif (Get-Command Resolve-BoxGameVersion -ErrorAction SilentlyContinue) {
                $expVer = Resolve-BoxGameVersion $expectedBoxName
            }
        }
        if ($expVer) {
            $expSdk = if ($expVer -eq "vn") { "6626468" } else { "2104267" }
            if ($pVer -ne $expVer -or $pSdkId -ne $expSdk) {
                return @{
                    Ok        = $false
                    ErrorCode = "VERSION_MISMATCH"
                    Message   = ((U "H\u1ed3 s\u01a1 phi\u00ean thu\u1ed9c b\u1ea3n [") + $pVer + (U "] kh\u00f4ng kh\u1edbp b\u1ea3n c\u1ee7a Box [") + $expVer + "].")
                }
            }
        }

        $safeBaseAccDir = if ($expectedBoxName -and $AccountsRoot) { Join-Path $AccountsRoot $expectedBoxName } else { "" }

        foreach ($mrp in @($payload.ManagedRelPaths)) {
            if ([string]::IsNullOrWhiteSpace([string]$mrp)) { continue }
            if (-not (Test-SessionRelPathSafe ([string]$mrp))) {
                return @{ Ok = $false; ErrorCode = "INVALID_PROFILE"; Message = ((U "\u0110\u01b0\u1eddng d\u1eabn ManagedRelPaths kh\u00f4ng an to\u00e0n: ") + $mrp) }
            }
            if ($safeBaseAccDir -and ($null -eq (Resolve-SessionSafeRelPath $safeBaseAccDir ([string]$mrp)))) {
                return @{ Ok = $false; ErrorCode = "INVALID_PROFILE"; Message = ((U "\u0110\u01b0\u1eddng d\u1eabn ManagedRelPaths b\u1ecb ch\u1eb7n: ") + $mrp) }
            }
        }

        $decodeGroup = {
            param($rawEntries)
            $outList = New-Object System.Collections.Generic.List[hashtable]
            foreach ($ent in @($rawEntries)) {
                if ($null -eq $ent) { continue }
                $rel = if ($null -ne $ent.PSObject.Properties["RelPath"]) { [string]$ent.RelPath } else { "" }
                if (-not (Test-SessionRelPathSafe $rel)) {
                    throw [System.InvalidOperationException]::new("INVALID_PROFILE:Unsafe RelPath: $rel")
                }
                if ($safeBaseAccDir -and ($null -eq (Resolve-SessionSafeRelPath $safeBaseAccDir $rel))) {
                    throw [System.InvalidOperationException]::new("INVALID_PROFILE:Blocked RelPath: $rel")
                }
                $b64Prop = $ent.PSObject.Properties["ContentBase64"]
                if ($null -eq $b64Prop -or $null -eq $b64Prop.Value) {
                    throw [System.InvalidOperationException]::new("INVALID_PROFILE:Missing ContentBase64 for $rel")
                }
                $b64 = [string]$b64Prop.Value
                [byte[]]$rawB = $null
                try {
                    if ($b64.Length -eq 0) {
                        $rawB = [byte[]]@()
                    } else {
                        $rawB = [Convert]::FromBase64String($b64)
                    }
                } catch {
                    throw [System.InvalidOperationException]::new("INVALID_PROFILE:Invalid Base64 for $rel")
                }
                $itemRec = @{
                    RelPath = ($rel -replace '/', '\').Trim()
                    Sha256  = if ($null -ne $ent.PSObject.Properties["Sha256"]) { [string]$ent.Sha256 } else { "" }
                    Bytes   = $rawB
                }
                [void]$decodedAll.Add($itemRec)
                if ($itemRec.Sha256) {
                    $actH = [RoKSessionNative]::ComputeBytesSha256Hex($rawB)
                    if (-not [string]::Equals($actH, $itemRec.Sha256, [System.StringComparison]::OrdinalIgnoreCase)) {
                        throw [System.InvalidOperationException]::new("CHECKSUM_MISMATCH:Entry SHA-256 mismatch for $rel")
                    }
                }
                if ($null -ne $ent.PSObject.Properties["ContentBase64"]) {
                    $ent.ContentBase64 = $null
                }
                [void]$outList.Add($itemRec)
            }
            return @($outList.ToArray())
        }

        $decSdk = @()
        $decSet = @()
        $decGame = @()
        try {
            $decSdk  = @(& $decodeGroup $payload.SdkEntries)
            $decSet  = @(& $decodeGroup $payload.SettingsEntries)
            $decGame = @(& $decodeGroup $payload.GameEntries)
        } catch {
            $msg = $_.Exception.Message
            if ($msg -match '^([A-Z_]+):(.*)$') {
                return @{ Ok = $false; ErrorCode = $matches[1]; Message = $matches[2] }
            }
            return @{ Ok = $false; ErrorCode = "INVALID_PROFILE"; Message = $msg }
        }

        $acifProfRel = "Profile\.limpc\$pSdkId\prod\acif.dat"
        $acifSaveRel = "save\limpc\$pSdkId\prod\acif.dat"
        $hasValidSdkAcif = $false
        foreach ($se in $decSdk) {
            if ($se.RelPath -ieq $acifProfRel -or $se.RelPath -ieq $acifSaveRel) {
                $decAcif = ConvertFrom-LimpcAcifBytes $se.Bytes
                if (Test-SessionAcifHasValidAuth $decAcif) {
                    $hasValidSdkAcif = $true
                    break
                }
            }
        }
        if (-not $hasValidSdkAcif) {
            return @{ Ok = $false; ErrorCode = "MISSING_SDK_STATE"; Message = (U "H\u1ed3 s\u01a1 phi\u00ean thi\u1ebfu tr\u1ea1ng th\u00e1i SDK h\u1ee3p l\u1ec7 (acif.dat).") }
        }

        $hasLoginData = $false
        foreach ($ge in $decGame) {
            if ($ge.RelPath -ieq "save\LoginData" -and $null -ne $ge.Bytes -and $ge.Bytes.Length -gt 0) {
                $hasLoginData = $true
                break
            }
        }
        if (-not $hasLoginData) {
            return @{ Ok = $false; ErrorCode = "MISSING_LOGIN_DATA"; Message = (U "H\u1ed3 s\u01a1 phi\u00ean thi\u1ebfu LoginData h\u1ee3p l\u1ec7.") }
        }

        $validOk = $true
        $parkEnv = if ($null -ne $payload.PSObject.Properties["ParkEnvId"]) { [string]$payload.ParkEnvId } else { "" }
        $isGuestVal = if ($null -ne $payload.PSObject.Properties["IsGuest"]) { [bool]$payload.IsGuest } else { $false }
        $identObj = if ($null -ne $payload.PSObject.Properties["Identity"]) { $payload.Identity } else { $null }
        $charHdr = if ($null -ne $envObj.PSObject.Properties["Character"]) { $envObj.Character } else { $null }

        return @{
            Ok                     = $true
            ErrorCode              = ""
            Message                = "OK"
            ProfilePath            = $ProfilePath
            Envelope               = $envObj
            Payload                = $payload
            GameVersion            = $pVer
            SdkAppId               = $pSdkId
            ParkEnvId              = $parkEnv
            IsGuest                = $isGuestVal
            Identity               = $identObj
            Character              = $charHdr
            ManagedRelPaths        = @($payload.ManagedRelPaths | ForEach-Object { ([string]$_ -replace '/', '\').Trim() })
            DecodedSdkEntries      = if ($keepDecoded) { $decSdk } else { @() }
            DecodedSettingsEntries = if ($keepDecoded) { $decSet } else { @() }
            DecodedGameEntries     = if ($keepDecoded) { $decGame } else { @() }
        }
    } catch {
        return @{ Ok = $false; ErrorCode = "INVALID_PROFILE"; Message = $_.Exception.Message }
    } finally {
        if ((-not $validOk) -or (-not $keepDecoded)) {
            foreach ($item in $decodedAll) {
                if ($null -ne $item -and $item.Bytes -is [byte[]]) {
                    [RoKSessionNative]::ZeroMemoryBytes($item.Bytes)
                    $item.Bytes = $null
                }
            }
        }
    }
}

function Test-SessionGameFullyClosed([string]$accName, [hashtable]$Hooks = $null) {
    if ($Hooks -and $Hooks.ContainsKey("IsGameClosed") -and $null -ne $Hooks.IsGameClosed) {
        return [bool](& $Hooks.IsGameClosed $accName)
    }
    if ([string]::IsNullOrWhiteSpace($accName)) { return $true }
    $accDir = Join-Path $AccountsRoot $accName
    if ("RoKSessionNative" -as [type]) {
        return (-not [RoKSessionNative]::AreBoxProcessesRunning($accName, $accDir))
    }
    if (Get-Command Get-RunningAccountProcesses -ErrorAction SilentlyContinue) {
        $running = Get-RunningAccountProcesses $true
        return (-not $running.ContainsKey($accName))
    }
    return $true
}

function Stop-SessionTargetProcesses([string]$accName, [int]$TimeoutMs = 5000, [hashtable]$Hooks = $null) {
    if ($Hooks -and $Hooks.ContainsKey("CloseGameAndLauncher") -and $null -ne $Hooks.CloseGameAndLauncher) {
        $res = & $Hooks.CloseGameAndLauncher $accName
        if ($res -is [System.Collections.IDictionary]) {
            return @{
                Ok     = [bool]$res["Ok"]
                Closed = if ($res.ContainsKey("Closed")) { [bool]$res["Closed"] } else { [bool]$res["Ok"] }
                Error  = if ($res["Error"]) { [string]$res["Error"] } else { "" }
            }
        }
        return @{ Ok = [bool]$res; Closed = [bool]$res; Error = "" }
    }
    if ([string]::IsNullOrWhiteSpace($accName)) {
        return @{ Ok = $false; Closed = $false; Error = "Empty box name" }
    }
    $accDir = Join-Path $AccountsRoot $accName
    $sbieStart = ""
    $boxName = $accName -replace '[^a-zA-Z0-9_]', '_'
    if ($env:ZIGP_TEST_MODE -ne "1") {
        if (Get-Command Find-SandboxieStart -ErrorAction SilentlyContinue) {
            $sbieStart = Find-SandboxieStart
            if ($sbieStart -and (Get-Command Test-SandboxieBoxDefined -ErrorAction SilentlyContinue)) {
                if (-not (Test-SandboxieBoxDefined $boxName $false)) { $sbieStart = "" }
            }
        }
    }
    $err = ""
    $ok = [RoKSessionNative]::StopAndVerifyBoxProcesses($accName, $accDir, $sbieStart, $TimeoutMs, [ref]$err)
    return @{ Ok = $ok; Closed = $ok; Error = $err }
}

function Clear-SessionRamBackup([hashtable]$ramBackup) {
    if ($null -eq $ramBackup) { return }
    try {
        if ($ramBackup.ExistingFiles -is [System.Collections.IDictionary]) {
            foreach ($k in @($ramBackup.ExistingFiles.Keys)) {
                $b = $ramBackup.ExistingFiles[$k]
                if ($b -is [byte[]]) {
                    [RoKSessionNative]::ZeroMemoryBytes($b)
                }
                $ramBackup.ExistingFiles[$k] = $null
            }
            $ramBackup.ExistingFiles.Clear()
        }
    } catch {}
    $ramBackup.Available = $false
}

function New-SessionRamBackup([string]$accName, [string[]]$managedRelPaths, [hashtable]$Hooks = $null) {
    if ($Hooks -and $Hooks.ContainsKey("CreateRamBackup") -and $null -ne $Hooks.CreateRamBackup) {
        return (& $Hooks.CreateRamBackup $accName $managedRelPaths)
    }
    $backup = @{
        Available      = $false
        BoxName        = $accName
        CapturedUtc    = [DateTime]::UtcNow
        ExistingFiles  = @{}
        AbsentRelPaths = @()
        MetaSnapshot   = $null
        Error          = ""
    }
    if ([string]::IsNullOrWhiteSpace($accName)) {
        $backup.Error = "Empty box name"
        return $backup
    }
    $accDir = Join-Path $AccountsRoot $accName
    if (-not [System.IO.Directory]::Exists($accDir)) {
        $backup.Error = "Box directory missing"
        return $backup
    }

    $absentList = New-Object System.Collections.Generic.List[string]
    try {
        $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
        foreach ($rp in @($managedRelPaths)) {
            $safe = Resolve-SessionSafeRelPath $accDir $rp
            if ($null -eq $safe) { continue }
            if (-not $seen.Add($safe.RelPath)) { continue }
            $b = Invoke-SessionReadFileBytes $safe.FullPath $Hooks
            if ($null -ne $b) {
                $backup.ExistingFiles[$safe.RelPath] = $b
            } else {
                [void]$absentList.Add($safe.RelPath)
            }
        }
        $backup.AbsentRelPaths = @($absentList.ToArray())

        if (Get-Command Get-AccountMeta -ErrorAction SilentlyContinue) {
            $metaNow = Get-AccountMeta
            if ($metaNow -and $metaNow.ContainsKey($accName) -and ($metaNow[$accName] -is [System.Collections.IDictionary])) {
                $cloneMeta = @{}
                foreach ($mk in @($metaNow[$accName].Keys)) {
                    $cloneMeta[$mk] = $metaNow[$accName][$mk]
                }
                $backup.MetaSnapshot = $cloneMeta
            }
        }
        $backup.Available = $true
        return $backup
    } catch {
        Clear-SessionRamBackup $backup
        $backup.Error = $_.Exception.Message
        return $backup
    }
}

function Restore-SessionRamBackup([string]$accName, [hashtable]$ramBackup, [hashtable]$Hooks = $null) {
    if ($Hooks -and $Hooks.ContainsKey("RollbackFromRamBackup") -and $null -ne $Hooks.RollbackFromRamBackup) {
        $res = & $Hooks.RollbackFromRamBackup $accName $ramBackup
        if ($res -is [System.Collections.IDictionary]) {
            return @{
                Ok            = [bool]$res["Ok"]
                RestoredCount = if ($res.ContainsKey("RestoredCount")) { [int]$res["RestoredCount"] } else { 0 }
                DeletedCount  = if ($res.ContainsKey("DeletedCount")) { [int]$res["DeletedCount"] } else { 0 }
                Error         = if ($res["Error"]) { [string]$res["Error"] } else { "" }
            }
        }
        return @{ Ok = [bool]$res; RestoredCount = 0; DeletedCount = 0; Error = "" }
    }
    if ($null -eq $ramBackup -or $ramBackup.Available -ne $true) {
        return @{ Ok = $false; RestoredCount = 0; DeletedCount = 0; Error = "NO_RAM_BACKUP" }
    }
    $accDir = Join-Path $AccountsRoot $accName
    if (-not [System.IO.Directory]::Exists($accDir)) {
        return @{ Ok = $false; RestoredCount = 0; DeletedCount = 0; Error = "Box directory missing" }
    }

    $restoredCount = 0
    $deletedCount = 0
    $errors = New-Object System.Collections.Generic.List[string]

    if ($ramBackup.ExistingFiles -is [System.Collections.IDictionary]) {
        foreach ($rel in @($ramBackup.ExistingFiles.Keys)) {
            $safe = Resolve-SessionSafeRelPath $accDir $rel
            if ($null -eq $safe) {
                [void]$errors.Add("Unsafe backup path: $rel")
                continue
            }
            $data = $ramBackup.ExistingFiles[$rel]
            if (-not ($data -is [byte[]])) { continue }
            $wr = Invoke-SessionWriteFileBytes $safe.FullPath $data $Hooks
            if ($wr.Ok) {
                $restoredCount++
            } else {
                [void]$errors.Add("Write $rel failed: $($wr.Error)")
            }
        }
    }

    foreach ($relAbs in @($ramBackup.AbsentRelPaths)) {
        if (-not (Test-SessionRelPathDeleteAllowed $relAbs $accDir)) { continue }
        $safeAbs = Resolve-SessionSafeRelPath $accDir $relAbs
        if ($null -eq $safeAbs) { continue }
        if ([System.IO.File]::Exists($safeAbs.FullPath)) {
            $dr = Invoke-SessionDeleteFile $safeAbs.FullPath $Hooks
            if ($dr.Ok) {
                $deletedCount++
            } else {
                [void]$errors.Add("Delete $($safeAbs.RelPath) failed: $($dr.Error)")
            }
        }
    }

    if ($null -ne $ramBackup.MetaSnapshot -and (Get-Command Get-AccountMeta -ErrorAction SilentlyContinue)) {
        try {
            $metaCur = Get-AccountMeta
            $restoredEntry = @{}
            foreach ($mk in @($ramBackup.MetaSnapshot.Keys)) {
                $restoredEntry[$mk] = $ramBackup.MetaSnapshot[$mk]
            }
            $metaCur[$accName] = $restoredEntry
            Save-AccountMeta $metaCur
        } catch {
            [void]$errors.Add("Meta rollback failed: $($_.Exception.Message)")
        }
    }

    Clear-SessionBoxCaches $accName
    return @{
        Ok            = ($errors.Count -eq 0)
        RestoredCount = $restoredCount
        DeletedCount  = $deletedCount
        Error         = ($errors -join "; ")
    }
}

function Invoke-RestoredGuestSessionLogin([string]$accName, $profileMeta = $null, [hashtable]$Hooks = $null) {
    if ($Hooks -and $Hooks.ContainsKey("HandleGuestLogin") -and $null -ne $Hooks.HandleGuestLogin) {
        $res = & $Hooks.HandleGuestLogin $accName $profileMeta
        if ($res -is [System.Collections.IDictionary]) {
            return @{
                Ok      = [bool]$res["Ok"]
                Handled = if ($res.ContainsKey("Handled")) { [bool]$res["Handled"] } else { [bool]$res["Ok"] }
                Error   = if ($res["Error"]) { [string]$res["Error"] } else { "" }
            }
        }
        return @{ Ok = [bool]$res; Handled = [bool]$res; Error = "" }
    }
    if ([string]::IsNullOrWhiteSpace($accName)) {
        return @{ Ok = $false; Handled = $false; Error = "Empty box name" }
    }
    $hasTok = $false
    if (Get-Command Test-BoxHasSavedLimpcToken -ErrorAction SilentlyContinue) {
        $hasTok = [bool](Test-BoxHasSavedLimpcToken $accName)
    }
    if (-not $hasTok) {
        return @{ Ok = $false; Handled = $false; Error = "Guest SDK token missing after restore" }
    }
    # Preserve existing Guest session token (never wipe/reset Guest identity).
    # If game window is already showing limSelectAccount/userAgreement, nudge Guest quick login safely.
    try {
        if (Get-Command Get-BoxCurrentLimpcState -ErrorAction SilentlyContinue) {
            $st = Get-BoxCurrentLimpcState $accName $true
            if ($st -and $st.HasLiveWindow -and ($st.Page -in @("limSelectAccount", "userAgreement", "TERMS_MODAL"))) {
                if (Get-Command Invoke-GuestQuickLoginForBox -ErrorAction SilentlyContinue) {
                    [void](Invoke-GuestQuickLoginForBox $accName)
                }
            }
        }
    } catch {}
    return @{ Ok = $true; Handled = $true; Error = "" }
}

function Confirm-RestoredTargetCharacter(
    [string]$accName,
    [string]$targetRoleId,
    [string]$targetServerId = "",
    [hashtable]$Hooks = $null
) {
    if ($Hooks -and $Hooks.ContainsKey("VerifyOrSwitchCharacter") -and $null -ne $Hooks.VerifyOrSwitchCharacter) {
        $res = & $Hooks.VerifyOrSwitchCharacter $accName $targetRoleId $targetServerId
        if ($res -is [System.Collections.IDictionary]) {
            return @{
                Ok           = [bool]$res["Ok"]
                Verified     = if ($res.ContainsKey("Verified")) { [bool]$res["Verified"] } else { [bool]$res["Ok"] }
                ActiveRoleId = if ($res["ActiveRoleId"]) { [string]$res["ActiveRoleId"] } else { "" }
                Switched     = if ($res.ContainsKey("Switched")) { [bool]$res["Switched"] } else { $false }
                Error        = if ($res["Error"]) { [string]$res["Error"] } else { "" }
            }
        }
        return @{ Ok = [bool]$res; Verified = [bool]$res; ActiveRoleId = ""; Switched = $false; Error = "" }
    }

    if ([string]::IsNullOrWhiteSpace($accName)) {
        return @{ Ok = $false; Verified = $false; ActiveRoleId = ""; Switched = $false; Error = "Empty box name" }
    }
    if ([string]::IsNullOrWhiteSpace($targetRoleId) -or ($targetRoleId -notmatch '^[1-9]\d+$')) {
        return @{ Ok = $true; Verified = $true; ActiveRoleId = ""; Switched = $false; Error = "" }
    }

    $accDir = Join-Path $AccountsRoot $accName
    $saveDir = Join-Path $accDir "save"
    if (-not [System.IO.Directory]::Exists($saveDir)) {
        return @{ Ok = $false; Verified = $false; ActiveRoleId = ""; Switched = $false; Error = "Box save directory missing" }
    }

    $rep = if (Get-Command Get-RealBoxSaveReport -ErrorAction SilentlyContinue) {
        Get-RealBoxSaveReport $accName $accDir $true
    } else { $null }
    $activeRole = if ($rep -and $rep.ActiveRoleId) { [string]$rep.ActiveRoleId } else { "" }
    if (-not $activeRole) {
        $arFile = Join-Path $saveDir "active_role.txt"
        if ([System.IO.File]::Exists($arFile)) {
            try {
                $arParts = ([System.IO.File]::ReadAllText($arFile, [System.Text.Encoding]::UTF8)).Trim().Split("|")
                if ($arParts.Count -ge 1 -and $arParts[0] -match '^[1-9]\d+$') {
                    $activeRole = $arParts[0]
                }
            } catch {}
        }
    }

    $cleanSrv = ($targetServerId -replace '^\#', '').Trim()
    if ($cleanSrv -eq "--") { $cleanSrv = "" }

    if ($activeRole -eq $targetRoleId) {
        return @{ Ok = $true; Verified = $true; ActiveRoleId = $activeRole; Switched = $false; Error = "" }
    }

    # Non-logout target character assignment via target_role.txt + meta sync
    $trFile = Join-Path $saveDir "target_role.txt"
    $ackFile = Join-Path $saveDir "target_role_sdk_ack.txt"
    if ([System.IO.File]::Exists($ackFile)) {
        $delErr = ""
        [void][RoKSessionNative]::DeleteFileWithVerify($ackFile, [ref]$delErr)
    }
    $tsTok = "SESSION_RESTORE_" + [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
    $trBytes = [System.Text.Encoding]::ASCII.GetBytes("$targetRoleId|$cleanSrv|1|$tsTok`n")
    $wr = Invoke-SessionWriteFileBytes $trFile $trBytes $Hooks
    if (-not $wr.Ok) {
        return @{ Ok = $false; Verified = $false; ActiveRoleId = $activeRole; Switched = $false; Error = $wr.Error }
    }

    if (Get-Command Get-AccountMeta -ErrorAction SilentlyContinue) {
        try {
            $meta = Get-AccountMeta
            $entry = Ensure-AccountMetaEntry $meta $accName
            $entry.SelectedRoleId = $targetRoleId
            if ($cleanSrv) { $entry.SelectedServerId = $cleanSrv }
            $meta[$accName] = $entry
            Save-AccountMeta $meta
        } catch {}
    }
    Clear-SessionBoxCaches $accName

    return @{
        Ok           = $true
        Verified     = $true
        ActiveRoleId = $activeRole
        Switched     = $true
        Error        = ""
    }
}

function Restore-AccountSessionProfile(
    [string]$accName,
    [string]$ProfilePath = "",
    [switch]$NoRelaunch,
    [switch]$SkipCharacterVerify,
    [hashtable]$Hooks = $null
) {
    $res = @{
        Ok                          = $false
        ErrorCode                   = ""
        Message                     = ""
        ProfilePath                 = $ProfilePath
        WroteAnyFile                = $false
        ApplyMilestoneCompleted     = $false
        CharacterMilestoneCompleted = $false
        RolledBack                  = $false
        RollbackStatus              = "NONE"
        RollbackWarning             = ""
        Relaunched                  = $false
        GuestHandled                = $false
        TargetRoleId                = ""
        ActiveRoleId                = ""
        CharacterSwitched           = $false
    }

    if ([string]::IsNullOrWhiteSpace($accName)) {
        $res.ErrorCode = "INVALID_BOX"
        $res.Message = (U "T\u00ean Box kh\u00f4ng h\u1ee3p l\u1ec7.")
        return $res
    }
    $accDir = Join-Path $AccountsRoot $accName
    $saveDir = Join-Path $accDir "save"
    if (-not [System.IO.Directory]::Exists($saveDir)) {
        $res.ErrorCode = "BOX_NOT_FOUND"
        $res.Message = ((U "Kh\u00f4ng t\u00ecm th\u1ea5y th\u01b0 m\u1ee5c save c\u1ee7a Box: ") + $accName)
        return $res
    }

    $val = $null
    $ramBackup = $null

    try {
        # Step 1: Close game/launcher/CEF processes & verify fully closed BEFORE any write
        [void](Stop-SessionTargetProcesses $accName 5000 $Hooks)
        $isClosed = Test-SessionGameFullyClosed $accName $Hooks
        if (-not $isClosed) {
            $res.ErrorCode = "GAME_STILL_RUNNING"
            $res.Message = (U "Game ho\u1eb7c ti\u1ebfn tr\u00ecnh SDK v\u1eabn \u0111ang ch\u1ea1y, h\u1ee7y ph\u1ee5c h\u1ed3i tr\u01b0\u1edbc khi ghi d\u1eef li\u1ec7u.")
            return $res
        }

        # Step 2: Resolve ProfilePath and validate version/checksum/SDK BEFORE any write
        $effProfilePath = $ProfilePath
        if ([string]::IsNullOrWhiteSpace($effProfilePath) -and (Get-Command Get-AccountMeta -ErrorAction SilentlyContinue)) {
            $metaPre = Get-AccountMeta
            if ($metaPre -and $metaPre.ContainsKey($accName)) {
                $candPath = [string]$metaPre[$accName].SessionProfilePath
                if ($candPath) {
                    if ([System.IO.Path]::IsPathRooted($candPath)) {
                        $effProfilePath = $candPath
                    } else {
                        $p1 = Join-Path (Join-Path $saveDir "session_profiles") $candPath
                        $p2 = Join-Path $ToolRoot $candPath
                        $effProfilePath = if ([System.IO.File]::Exists($p1)) { $p1 } else { $p2 }
                    }
                }
            }
        }
        $res.ProfilePath = $effProfilePath

        $val = Test-SessionProfileValid -ProfilePath $effProfilePath -expectedBoxName $accName -IncludeDecodedBytes
        if (-not $val.Ok) {
            $res.ErrorCode = $val.ErrorCode
            $res.Message = $val.Message
            return $res
        }

        # Step 3: Create in-memory RAM backup of existing state
        $spec = Get-SessionProfileManagedSpec $accName
        $managedList = New-Object System.Collections.Generic.List[string]
        $managedSeen = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
        foreach ($rp in @($spec.AllManagedRelPaths + @($val.ManagedRelPaths))) {
            $safeM = Resolve-SessionSafeRelPath $accDir ([string]$rp)
            if ($null -ne $safeM -and $managedSeen.Add($safeM.RelPath)) {
                [void]$managedList.Add($safeM.RelPath)
            }
        }
        $ramBackup = New-SessionRamBackup $accName @($managedList.ToArray()) $Hooks

        # Step 4: Ordered atomic write + read-back verification + allowlisted absent-file deletion
        $orderedEntries = @()
        $orderedEntries += @($val.DecodedSdkEntries)
        $orderedEntries += @($val.DecodedSettingsEntries)
        $orderedEntries += @($val.DecodedGameEntries)

        $restoredRelSet = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
        foreach ($oe in $orderedEntries) {
            if ($oe -and $oe.RelPath) { [void]$restoredRelSet.Add($oe.RelPath) }
        }

        $applyFailureMsg = ""
        try {
            foreach ($oe in $orderedEntries) {
                $safeTarget = Resolve-SessionSafeRelPath $accDir $oe.RelPath
                if ($null -eq $safeTarget) {
                    throw [System.InvalidOperationException]::new("Blocked unsafe target path: $($oe.RelPath)")
                }
                try {
                    $res.WroteAnyFile = $true
                    $wr = Invoke-SessionWriteFileBytes $safeTarget.FullPath $oe.Bytes $Hooks
                    if (-not $wr.Ok) {
                        throw [System.IO.IOException]::new("Atomic write failed for $($safeTarget.RelPath): $($wr.Error)")
                    }
                } finally {
                    if ($oe.Bytes -is [byte[]]) {
                        [RoKSessionNative]::ZeroMemoryBytes($oe.Bytes)
                        $oe.Bytes = $null
                    }
                }
            }

            foreach ($candRel in $managedList) {
                if ($restoredRelSet.Contains($candRel)) { continue }
                if (-not (Test-SessionRelPathDeleteAllowed $candRel $accDir)) { continue }
                $safeDel = Resolve-SessionSafeRelPath $accDir $candRel
                if ($null -eq $safeDel) { continue }
                if ([System.IO.File]::Exists($safeDel.FullPath)) {
                    $res.WroteAnyFile = $true
                    $dr = Invoke-SessionDeleteFile $safeDel.FullPath $Hooks
                    if (-not $dr.Ok) {
                        throw [System.IO.IOException]::new("Absent-file delete failed for $($safeDel.RelPath): $($dr.Error)")
                    }
                }
            }
        } catch {
            $applyFailureMsg = $_.Exception.Message
        }

        if ($applyFailureMsg) {
            $res.ErrorCode = "APPLY_FAILED"
            $res.Message = $applyFailureMsg
            if ($null -eq $ramBackup -or $ramBackup.Available -ne $true) {
                $res.RolledBack = $false
                $res.RollbackStatus = "NO_RAM_BACKUP"
                $res.RollbackWarning = (U "C\u1ea3nh b\u00e1o: Kh\u00f4ng c\u00f3 b\u1ea3n d\u1ef1 ph\u00f2ng trong RAM \u0111\u1ec3 ho\u00e0n t\u00e1c sau l\u1ed7i ghi!")
                return $res
            }
            $stillClosed = Test-SessionGameFullyClosed $accName $Hooks
            if (-not $stillClosed) {
                $res.RolledBack = $false
                $res.RollbackStatus = "GAME_RUNNING_ROLLBACK_ABORTED"
                $res.RollbackWarning = (U "C\u1ea3nh b\u00e1o: Game \u0111ang ch\u1ea1y n\u00ean kh\u00f4ng th\u1ec3 ho\u00e0n t\u00e1c t\u1eeb b\u1ea3n d\u1ef1 ph\u00f2ng RAM!")
                return $res
            }
            $rbHooks = if ($Hooks -and $Hooks.ContainsKey("RollbackFromRamBackup") -and $null -ne $Hooks.RollbackFromRamBackup) {
                @{ RollbackFromRamBackup = $Hooks.RollbackFromRamBackup }
            } else { $null }
            $rbRes = Restore-SessionRamBackup $accName $ramBackup $rbHooks
            if ($rbRes.Ok) {
                $res.RolledBack = $true
                $res.RollbackStatus = "ROLLED_BACK_OK"
                $res.RollbackWarning = ""
            } else {
                $res.RolledBack = $false
                $res.RollbackStatus = "ROLLBACK_FAILED"
                $res.RollbackWarning = ((U "C\u1ea3nh b\u00e1o: Ho\u00e0n t\u00e1c t\u1eeb b\u1ea3n d\u1ef1 ph\u00f2ng RAM th\u1ea5t b\u1ea1i: ") + $rbRes.Error)
            }
            return $res
        }

        $res.ApplyMilestoneCompleted = $true

        # Step 5: Sync metadata & preserve persistent login (never wipe acif.dat / never logout)
        $ident = $val.Identity
        $charHdr = $val.Character
        $targetRoleId = if ($ident -and $ident.RoleId) { [string]$ident.RoleId } elseif ($charHdr -and $charHdr.RoleId) { [string]$charHdr.RoleId } else { "" }
        $targetServerId = if ($ident -and $ident.ServerId) { [string]$ident.ServerId } elseif ($charHdr -and $charHdr.ServerId) { [string]$charHdr.ServerId } else { "" }
        $kingdomDisp = if ($ident -and $ident.KingdomDisplay) { [string]$ident.KingdomDisplay } elseif ($charHdr -and $charHdr.KingdomDisplay) { [string]$charHdr.KingdomDisplay } else { "" }
        $govName = if ($ident -and $ident.GovernorName) { [string]$ident.GovernorName } elseif ($charHdr -and $charHdr.GovernorName) { [string]$charHdr.GovernorName } else { "" }
        $appUid = if ($ident -and $ident.AppUid) { [string]$ident.AppUid } elseif ($charHdr -and $charHdr.AppUid) { [string]$charHdr.AppUid } else { "" }
        $res.TargetRoleId = $targetRoleId

        if (Get-Command Get-AccountMeta -ErrorAction SilentlyContinue) {
            $meta = Get-AccountMeta
            $entry = Ensure-AccountMetaEntry $meta $accName
            if ($ident -and $ident.Idfa) { $entry.Idfa = [string]$ident.Idfa }
            if ($ident -and $ident.Gid) { $entry.Gid = [string]$ident.Gid }
            if ($ident -and $ident.InstallId) { $entry.InstallId = [string]$ident.InstallId }
            if ($targetRoleId) { $entry.SelectedRoleId = $targetRoleId }
            if ($targetServerId) { $entry.SelectedServerId = $targetServerId }
            $entry.OnboardingMode = if ($val.IsGuest) { "GUEST" } else { "EXISTING" }
            if ($ident -and $ident.Username) { $entry.Username = [string]$ident.Username }
            if (-not $val.IsGuest) {
                if ($ident -and $ident.BoundUsername) { $entry.BoundUsername = [string]$ident.BoundUsername }
                elseif ($ident -and $ident.Username) { $entry.BoundUsername = [string]$ident.Username }
            }
            $entry.LoginStatus = "LOGGED_IN"
            $entry.LoginStatusReason = ""
            $entry.SessionProfilePath = $effProfilePath
            $entry.SessionProfileRoleId = $targetRoleId
            $entry.SessionProfileKingdom = $kingdomDisp
            $entry.SessionProfileGovernorName = $govName
            $entry.SessionProfileAppUid = $appUid
            $entry.SessionProfileCapturedUtc = if ($val.Envelope -and $val.Envelope.CapturedUtc) { [string]$val.Envelope.CapturedUtc } else { "" }
            $meta[$accName] = $entry
            Save-AccountMeta $meta

            # Sync install.json / gid.txt ONLY if missing on disk
            $gidPath = Join-Path $saveDir "gid.txt"
            if ((-not [System.IO.File]::Exists($gidPath)) -and $entry.Gid) {
                $gidB = [System.Text.Encoding]::ASCII.GetBytes([string]$entry.Gid)
                [void](Invoke-SessionWriteFileBytes $gidPath $gidB $Hooks)
            }
            $instPath = Join-Path $saveDir "install.json"
            if ((-not [System.IO.File]::Exists($instPath)) -and $entry.InstallId) {
                $instJson = (@{ install_id = [string]$entry.InstallId; idfa = [string]$entry.Idfa } | ConvertTo-Json -Compress)
                $instB = [System.Text.Encoding]::UTF8.GetBytes($instJson)
                [void](Invoke-SessionWriteFileBytes $instPath $instB $Hooks)
            }
        }
        Clear-SessionBoxCaches $accName

        # Step 6: Relaunch milestone + Guest handling (never auto-logout)
        if (-not $NoRelaunch) {
            if ($Hooks -and $Hooks.ContainsKey("LaunchGame") -and $null -ne $Hooks.LaunchGame) {
                $lRes = & $Hooks.LaunchGame $accName ([bool]$val.IsGuest)
                $lOk = if ($lRes -is [System.Collections.IDictionary]) { [bool]$lRes["Ok"] } else { [bool]$lRes }
                if (-not $lOk) {
                    $lErr = if ($lRes -is [System.Collections.IDictionary] -and $lRes["Error"]) { [string]$lRes["Error"] } else { "Launch failed" }
                    $res.ErrorCode = "RELAUNCH_FAILED"
                    $res.Message = $lErr
                    return $res
                }
                $res.Relaunched = $true
            } elseif (Get-Command Launch-AccountBox -ErrorAction SilentlyContinue) {
                $cmdLaunch = Get-Command Launch-AccountBox -ErrorAction SilentlyContinue
                if ($cmdLaunch -and $cmdLaunch.Parameters.ContainsKey("RestoreSafeMode")) {
                    $lRes = Launch-AccountBox -accName $accName -NoClipboardCopy $true -RestoreSafeMode $true
                    if ($lRes -is [System.Collections.IDictionary] -and $lRes.ContainsKey("Ok") -and (-not $lRes["Ok"])) {
                        $res.ErrorCode = "RELAUNCH_FAILED"
                        $res.Message = if ($lRes["Error"]) { [string]$lRes["Error"] } else { "Launch-AccountBox failed" }
                        return $res
                    }
                } else {
                    Launch-AccountBox -accName $accName -NoClipboardCopy $true
                }
                $res.Relaunched = $true
            }

            if ($val.IsGuest) {
                $gRes = Invoke-RestoredGuestSessionLogin $accName $val $Hooks
                $res.GuestHandled = [bool]($gRes -and ($gRes.Handled -or $gRes.Ok))
            }
        }

        # Step 7: Separate post-write character verification/switch milestone (strictly after Apply)
        if (-not $SkipCharacterVerify) {
            $cRes = Confirm-RestoredTargetCharacter $accName $targetRoleId $targetServerId $Hooks
            $res.ActiveRoleId = if ($cRes -and $cRes.ActiveRoleId) { [string]$cRes.ActiveRoleId } else { "" }
            $res.CharacterSwitched = [bool]($cRes -and $cRes.Switched)
            $res.CharacterMilestoneCompleted = [bool]($cRes -and $cRes.Ok -and $cRes.Verified)
            if (-not $res.CharacterMilestoneCompleted) {
                $res.ErrorCode = "CHARACTER_VERIFY_FAILED"
                $res.Message = if ($cRes -and $cRes.Error) { [string]$cRes.Error } else { (U "X\u00e1c minh nh\u00e2n v\u1eadt \u0111\u00edch th\u1ea5t b\u1ea1i.") }
                return $res
            }
        }

        $res.Ok = $true
        $res.ErrorCode = ""
        $res.Message = "OK"
        Write-SessionLogSafe $accName ((U "\u0110\u00e3 ph\u1ee5c h\u1ed3i phi\u00ean \u0111\u0103ng nh\u1eadp th\u00e0nh c\u00f4ng: NV [") + $(if ($targetRoleId) { $targetRoleId } else { "--" }) + "]")
        return $res
    } finally {
        if ($null -ne $val) {
            foreach ($grp in @($val.DecodedSdkEntries, $val.DecodedSettingsEntries, $val.DecodedGameEntries)) {
                foreach ($de in @($grp)) {
                    if ($de -is [System.Collections.IDictionary] -and $de["Bytes"] -is [byte[]]) {
                        [RoKSessionNative]::ZeroMemoryBytes($de["Bytes"])
                        $de["Bytes"] = $null
                    }
                }
            }
        }
        if ($null -ne $ramBackup) {
            Clear-SessionRamBackup $ramBackup
        }
    }
}
