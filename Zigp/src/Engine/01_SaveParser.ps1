# ==============================================================================
# ENGINE 01: BINARY SAVE DECODER, MULTI-UID ROLES & LIVE REPORT PARSER
# ==============================================================================
function New-AccountDeviceId {
    return "v2" + ([guid]::NewGuid().ToString().ToLower())
}

function New-AccountGid {
    return ([guid]::NewGuid().ToString("N").ToLower())
}

function New-AccountInstallId {
    $g = [guid]::NewGuid().ToString().ToUpper()
    $ts = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
    return "$g-$ts"
}

function Sanitize-RoKSaveLogs([string]$saveDir) {
    if (-not $saveDir -or (-not (Test-Path $saveDir))) { return }
    foreach ($lfName in @("limpc-prev.log", "limpc.log", "log.txt")) {
        $lf = Join-Path $saveDir $lfName
        if (Test-Path $lf) {
            try {
                $raw = [System.IO.File]::ReadAllText($lf, [System.Text.Encoding]::UTF8)
                $mod = $raw
                $mod = [regex]::Replace($mod, '("access_key_id"\s*:\s*")[^"]+(")', '${1}[REDACTED]${2}')
                $mod = [regex]::Replace($mod, '("access_key_secret"\s*:\s*")[^"]+(")', '${1}[REDACTED]${2}')
                $mod = [regex]::Replace($mod, '("secret_key"\s*:\s*")[^"]+(")', '${1}[REDACTED]${2}')
                $mod = [regex]::Replace($mod, '("app_token"\s*:\s*")[^"]+(")', '${1}[REDACTED]${2}')
                $mod = [regex]::Replace($mod, '(app_token=)[^&\s"]+', '${1}[REDACTED]')
                $mod = [regex]::Replace($mod, '(userInfo\.AppToken:)[^\r\n\s"]+', '${1}[REDACTED]')
                $mod = [regex]::Replace($mod, '("VersionToken"\s*:\s*")[^"]+(")', '${1}[REDACTED]${2}')
                $mod = [regex]::Replace($mod, '("mac_address"\s*:\s*")([0-9A-Fa-f]{2}[:-]){5}[0-9A-Fa-f]{2}(")', '${1}00-00-00-00-00-00${3}')
                $mod = [regex]::Replace($mod, '(device=)([0-9A-Fa-f]{2}[:-]){5}[0-9A-Fa-f]{2}', '${1}00-00-00-00-00-00')
                if ($mod -ne $raw) {
                    [System.IO.File]::WriteAllText($lf, $mod, (New-Object System.Text.UTF8Encoding($false)))
                }
            } catch {}
        }
    }
}

function Read-RoKBeDouble([byte[]]$bytes, [int]$offset) {
    if ($offset + 8 -gt $bytes.Length) { return 0.0 }
    $b = New-Object byte[] 8
    [Array]::Copy($bytes, $offset, $b, 0, 8)
    [Array]::Reverse($b)
    return [System.BitConverter]::ToDouble($b, 0)
}

function Parse-RoKSaveKeyValues([string]$filePath) {
    if ([string]::IsNullOrEmpty($filePath)) { return @{} }
    return [RoKWin32]::ParseSaveKeyValuesFast($filePath)
}

function Decode-RoKHeroIds([string]$filePath) {
    if ([string]::IsNullOrEmpty($filePath)) { return @() }
    return [RoKWin32]::DecodeHeroIdsFast($filePath)
}

function Format-RoKNumber([long]$val) {
    if ($val -le 0) { return "0" }
    if ($val -ge 1000000000L) { return ("{0:N2}B" -f ($val / 1000000000.0)) }
    if ($val -ge 1000000L)    { return ("{0:N2}M" -f ($val / 1000000.0)) }
    if ($val -ge 10000L)      { return ("{0:N1}K" -f ($val / 1000.0)) }
    return ("{0:N0}" -f $val)
}

function Format-RoKNumberFull([long]$val) {
    if ($val -le 0) { return "0" }
    if ($val -ge 10000L) {
        return ("{0:N0} ({1})" -f $val, (Format-RoKNumber $val))
    }
    return ("{0:N0}" -f $val)
}

# Official RoK International ServerId <-> Display Kingdom Mapping (Utils.RealServerId2DisplayServerId: +1000 for Home Kingdoms 1..9999)
function Convert-RoKRealServerToKingdomCode([string]$rawSrv) {
    if (-not $rawSrv) { return "" }
    $clean = ($rawSrv -replace '[^0-9]', '').Trim()
    $n = 0
    if ([int]::TryParse($clean, [ref]$n) -and $n -gt 0) {
        if ($n -lt 10000) { return ([string]($n + 1000)) }
        return ([string]$n)
    }
    return ""
}

function Convert-RoKKingdomCodeToRealServer([string]$dispKd) {
    if (-not $dispKd) { return "" }
    $clean = ($dispKd -replace '[^0-9]', '').Trim()
    $n = 0
    if ([int]::TryParse($clean, [ref]$n) -and $n -gt 0) {
        if ($n -gt 1000 -and $n -lt 10000) { return ([string]($n - 1000)) }
        return ([string]$n)
    }
    return ""
}

function Get-RoKCivilizationName([int]$civId) {
    switch ($civId) {
        1   { return U "La M\u00e3 (Rome)" }
        2   { return U "\u0110\u1ee9c (Germany)" }
        3   { return U "Anh (Britain)" }
        4   { return U "Ph\u00e1p (France)" }
        5   { return U "T\u00e2y Ban Nha (Spain)" }
        6   { return U "Trung Qu\u1ed1c (China)" }
        7   { return U "Nh\u1eadt B\u1ea3n (Japan)" }
        8   { return U "H\u00e0n Qu\u1ed1c (Korea)" }
        9   { return U "\u1ea2 R\u1eadp (Arabia)" }
        10  { return "Ottoman" }
        11  { return "Byzantium" }
        12  { return "Viking" }
        13  { return U "Ai C\u1eadp (Egypt)" }
        14  { return U "Hy L\u1ea1p (Greece)" }
        15  { return "Maya" }
        101 { return U "La M\u00e3 (Rome)" }
        102 { return U "\u0110\u1ee9c (Germany)" }
        103 { return U "Anh (Britain)" }
        104 { return U "Ph\u00e1p (France)" }
        105 { return U "T\u00e2y Ban Nha (Spain)" }
        106 { return U "Trung Qu\u1ed1c (China)" }
        107 { return U "Nh\u1eadt B\u1ea3n (Japan)" }
        108 { return U "H\u00e0n Qu\u1ed1c (Korea)" }
        default {
            if ($civId -gt 0) { return "Civ #$civId" }
            return "--"
        }
    }
}

if (-not (Test-Path variable:script:SaveParserLock) -or $null -eq $script:SaveParserLock) {
    $script:SaveParserLock = New-Object object
}
$script:BoxReportCache       = [hashtable]::Synchronized(@{})
$script:BoxStaticCache       = [hashtable]::Synchronized(@{})
$script:LimSdkLogFileCache   = [hashtable]::Synchronized(@{})
$script:LastWrittenSnapByBox = [hashtable]::Synchronized(@{})

function Copy-RoKReportCharactersArray($chars) {
    if (-not $chars) { return @() }
    $out = New-Object System.Collections.Generic.List[object]
    foreach ($c in @($chars)) {
        if ($c -is [System.Collections.IDictionary]) {
            $clone = @{}
            foreach ($ck in @($c.Keys)) { $clone[$ck] = $c[$ck] }
            [void]$out.Add($clone)
        } elseif ($null -ne $c) {
            [void]$out.Add($c)
        }
    }
    return @($out.ToArray())
}

function Copy-RoKOwnedRolesMap($ownedMap) {
    $out = @{}
    if (-not ($ownedMap -is [System.Collections.IDictionary])) { return $out }
    foreach ($uidKey in @($ownedMap.Keys)) {
        $inner = $ownedMap[$uidKey]
        $innerClone = @{}
        if ($inner -is [System.Collections.IDictionary]) {
            foreach ($rk in @($inner.Keys)) { $innerClone[$rk] = $inner[$rk] }
        }
        $out[$uidKey] = $innerClone
    }
    return $out
}

function Get-RealBoxSaveReport([string]$accName, [string]$accDir, [bool]$forceRefresh = $false) {
    $nowUtc = [DateTime]::UtcNow
    if (-not $forceRefresh) {
        $cachedHit = $null
        $spLock1 = $false
        try {
            [System.Threading.Monitor]::Enter($script:SaveParserLock, [ref]$spLock1)
            if ($script:BoxReportCache.ContainsKey($accName)) {
                $cEntry = $script:BoxReportCache[$accName]
                $runCacheSnap = $script:RunningProcsCache
                $runCnt = if ($runCacheSnap) { $runCacheSnap.Count } else { 0 }
                $isBoxRunning = ($null -ne $runCacheSnap -and $runCacheSnap.ContainsKey($accName))
                $ttlMs = if ($isBoxRunning) { if ($runCnt -ge 10) { 12000 } else { 5500 } } else { if ($runCnt -ge 10) { 30000 } else { 20000 } }
                if (($nowUtc - $cEntry.CheckedAt).TotalMilliseconds -lt $ttlMs) {
                    $cachedHit = $cEntry.Report
                }
            }
        } finally {
            if ($spLock1) { [System.Threading.Monitor]::Exit($script:SaveParserLock) }
        }
        if ($null -ne $cachedHit) {
            return $cachedHit
        }
    }

    $saveDir = "$accDir\save"
    if (-not [System.IO.Directory]::Exists($saveDir)) {
        return @{
            HasLoginToken   = $false; AppUid = ""; OpenId = ""; SdkAccount = ""; Region = ""
            IpAddress       = ""; ClientVersion = ""; WindowRes = ""; IdfaOnDisk = ""; GidOnDisk = ""
            InstallIdOnDisk = ""; TokenExpireStr = ""; DefaultServer = ""; LastGameAction = ""
            TutorialState   = ""; LuaMemoryKB = ""; SaveSizeMB = 0.0; MailCount = 0; UnreadMailCount = 0
            LatestMailSub   = ""; LatestMailTitle = ""; EquipFileKB = 0.0; QueueEntries = 0
            Food = 0L; Wood = 0L; Stone = 0L; Gold = 0L; Gem = 0L
            FarmedFood = 0L; FarmedWood = 0L; FarmedStone = 0L; FarmedGold = 0L; FarmedMailCount = 0
            GovernorName = ""; Power = 0L; VipLevel = 0; ApCurrent = 0; ApMax = 1000
            AllianceName = ""; CivilizationId = 0; CityPosStr = ""; GraphicLevel = 0
            ActiveRoleId = ""; ActiveServerId = ""; TargetRoleId = ""; TargetServerId = ""
            TargetRoleToken = ""; CharSwitchState = ""; OwnedRolesByUid = @{}
            Characters      = @(); RecentLogs = @()
        }
    }

    $logTxt         = "$saveDir\log.txt"
    $loginDataFile  = "$saveDir\LoginData"
    $limLogFile     = "$saveDir\limpc.log"
    $mailDir        = "$saveDir\mailcache"
    $snapFile       = "$saveDir\rok_char_snapshot.txt"
    $targetRoleFile = "$saveDir\target_role.txt"
    $activeRoleFile = "$saveDir\active_role.txt"
    $accRolesFile   = "$saveDir\account_roles.txt"
    $sdkSessRoot    = "$saveDir\sdk_sessions"

    $logStamp  = [RoKWin32]::GetFileStampFast($logTxt)
    $ldStamp   = [RoKWin32]::GetFileStampFast($loginDataFile)
    $limStamp  = [RoKWin32]::GetFileStampFast($limLogFile)
    $mlStamp   = [RoKWin32]::GetDirStampFast($mailDir)
    $snapStamp = [RoKWin32]::GetFileStampFast($snapFile)
    $trStamp   = [RoKWin32]::GetFileStampFast($targetRoleFile)
    $arStamp   = [RoKWin32]::GetFileStampFast($activeRoleFile)
    $rlStamp   = [RoKWin32]::GetFileStampFast($accRolesFile)
    $ssStamp   = [RoKWin32]::GetDirStampFast($sdkSessRoot)

    $boxVerForCache = if (Get-Command Resolve-BoxGameVersion -ErrorAction SilentlyContinue) { Resolve-BoxGameVersion $accName } else { "intl" }
    $fastStamp   = "$boxVerForCache|$logStamp|$ldStamp|$limStamp|$mlStamp|$snapStamp|$trStamp|$arStamp|$rlStamp|$ssStamp"
    $staticStamp = "$boxVerForCache|$ldStamp|$limStamp|$mlStamp|$snapStamp|$rlStamp|$ssStamp"

    if (-not $forceRefresh) {
        $stampHit = $null
        $spLock2 = $false
        try {
            [System.Threading.Monitor]::Enter($script:SaveParserLock, [ref]$spLock2)
            if ($script:BoxReportCache.ContainsKey($accName)) {
                $cEntry = $script:BoxReportCache[$accName]
                if ($cEntry.FastStamp -eq $fastStamp) {
                    $cEntry.CheckedAt = [DateTime]::UtcNow
                    $stampHit = $cEntry.Report
                }
            }
        } finally {
            if ($spLock2) { [System.Threading.Monitor]::Exit($script:SaveParserLock) }
        }
        if ($null -ne $stampHit) {
            return $stampHit
        }
    }

    $useStaticCache = $false
    $st = $null
    if (-not $forceRefresh) {
        $spLock3 = $false
        try {
            [System.Threading.Monitor]::Enter($script:SaveParserLock, [ref]$spLock3)
            if ($script:BoxStaticCache.ContainsKey($accName)) {
                $sEntry = $script:BoxStaticCache[$accName]
                if ($sEntry.StaticStamp -eq $staticStamp) {
                    $useStaticCache = $true
                    $st = $sEntry.Data
                }
            }
        } finally {
            if ($spLock3) { [System.Threading.Monitor]::Exit($script:SaveParserLock) }
        }
    }

    if ($useStaticCache -and $null -ne $st) {
        $report = @{
            HasLoginToken   = $st.HasLoginToken
            AppUid          = $st.AppUid
            OpenId          = $st.OpenId
            SdkAccount      = $st.SdkAccount
            Region          = $st.Region
            IpAddress       = $st.IpAddress
            ClientVersion   = $st.ClientVersion
            WindowRes       = $st.WindowRes
            IdfaOnDisk      = $st.IdfaOnDisk
            GidOnDisk       = $st.GidOnDisk
            InstallIdOnDisk = $st.InstallIdOnDisk
            TokenExpireStr  = $st.TokenExpireStr
            DefaultServer   = $st.DefaultServer
            LastGameAction  = $st.LastGameAction
            TutorialState   = $st.TutorialState
            LuaMemoryKB     = $st.LuaMemoryKB
            SaveSizeMB      = $st.SaveSizeMB
            MailCount       = $st.MailCount
            UnreadMailCount = $st.UnreadMailCount
            LatestMailSub   = $st.LatestMailSub
            LatestMailTitle = $st.LatestMailTitle
            EquipFileKB     = $st.EquipFileKB
            QueueEntries    = $st.QueueEntries
            Food            = $st.Food
            Wood            = $st.Wood
            Stone           = $st.Stone
            Gold            = $st.Gold
            Gem             = $st.Gem
            FarmedFood      = $st.FarmedFood
            FarmedWood      = $st.FarmedWood
            FarmedStone     = $st.FarmedStone
            FarmedGold      = $st.FarmedGold
            FarmedMailCount = $st.FarmedMailCount
            GovernorName    = $st.GovernorName
            Power           = $st.Power
            VipLevel        = $st.VipLevel
            ApCurrent       = $st.ApCurrent
            ApMax           = $st.ApMax
            AllianceName    = $st.AllianceName
            CivilizationId  = $st.CivilizationId
            CityPosStr      = $st.CityPosStr
            GraphicLevel    = $st.GraphicLevel
            ActiveRoleId    = $st.ActiveRoleId
            ActiveServerId  = $st.ActiveServerId
            OwnedRolesByUid = (Copy-RoKOwnedRolesMap $st.OwnedRolesByUid)
            TargetRoleId    = ""
            TargetServerId  = ""
            TargetRoleToken = ""
            CharSwitchState = ""
            Characters      = (Copy-RoKReportCharactersArray $st.Characters)
            RecentLogs      = @()
        }
        $roleServerMap = @{}
        if ($st.RoleServerMap -is [System.Collections.IDictionary]) {
            foreach ($k in @($st.RoleServerMap.Keys)) { $roleServerMap[$k] = $st.RoleServerMap[$k] }
        }
    } else {
        $report = @{
            HasLoginToken   = $false; AppUid = ""; OpenId = ""; SdkAccount = ""; Region = ""
            IpAddress       = ""; ClientVersion = ""; WindowRes = ""; IdfaOnDisk = ""; GidOnDisk = ""
            InstallIdOnDisk = ""; TokenExpireStr = ""; DefaultServer = ""; LastGameAction = ""
            TutorialState   = ""; LuaMemoryKB = ""; SaveSizeMB = 0.0; MailCount = 0; UnreadMailCount = 0
            LatestMailSub   = ""; LatestMailTitle = ""; EquipFileKB = 0.0; QueueEntries = 0
            Food = 0L; Wood = 0L; Stone = 0L; Gold = 0L; Gem = 0L
            FarmedFood = 0L; FarmedWood = 0L; FarmedStone = 0L; FarmedGold = 0L; FarmedMailCount = 0
            GovernorName = ""; Power = 0L; VipLevel = 0; ApCurrent = 0; ApMax = 1000
            AllianceName = ""; CivilizationId = 0; CityPosStr = ""; GraphicLevel = 0
            ActiveRoleId = ""; ActiveServerId = ""; TargetRoleId = ""; TargetServerId = ""
            TargetRoleToken = ""; CharSwitchState = ""; OwnedRolesByUid = @{}
            Characters      = @(); RecentLogs = @()
        }

        $saveFiles = @(Get-ChildItem -Path $saveDir -File -ErrorAction SilentlyContinue)

        # 1. Calculate real save size on disk from single directory listing
        try {
            $bytesSum = 0L
            foreach ($sf in $saveFiles) {
                if ($sf.Name -notin @("chf.dat", "lc_operational.dat", "operationalstreaming.lb", "SFList.ls")) {
                    $bytesSum += $sf.Length
                }
            }
            $report.SaveSizeMB = [math]::Round($bytesSum / 1MB, 2)
        } catch {}

        # 1b. Read persisted character snapshot if present
        if (Test-Path $snapFile) {
            try {
                $snapRaw = [System.IO.File]::ReadAllText($snapFile, [System.Text.Encoding]::UTF8)
                $sp = $snapRaw.Split("`n")
                if ($sp.Count -ge 3) {
                    $r1 = $sp[0].Trim().Split("|")
                    if ($r1.Count -ge 5) {
                        try { $report.Food  = [long][double]$r1[0] } catch {}
                        try { $report.Wood  = [long][double]$r1[1] } catch {}
                        try { $report.Stone = [long][double]$r1[2] } catch {}
                        try { $report.Gold  = [long][double]$r1[3] } catch {}
                        try { $report.Gem   = [long][double]$r1[4] } catch {}
                    }
                    $r2 = $sp[1].Trim().Split("|")
                    if ($r2.Count -ge 6) {
                        try { $report.Power          = [long][double]$r2[0] } catch {}
                        try { $report.VipLevel       = [int][double]$r2[2] } catch {}
                        try { $report.ApCurrent      = [int][double]$r2[3] } catch {}
                        try { $report.ApMax          = [int][double]$r2[4] } catch {}
                        try { $report.CivilizationId = [int][double]$r2[5] } catch {}
                    }
                    $r3 = $sp[2].Trim().Split("|")
                    if ($r3.Count -ge 4) {
                        if ($r3[2] -and $r3[2] -ne "nil") { $report.GovernorName = $r3[2] }
                        if ($r3[3] -and $r3[3] -ne "nil") { $report.AllianceName = $r3[3] }
                    }
                }
            } catch {}
        }

        # 2. Check Login Token files (acif.dat / LoginData) strictly for the Box's active SDK (VN 6626468 vs Global 2104267)
        $hasValidAcif = $false
        $hasAnyActiveAcif = $false
        $boxSdkAppIdList = if (Get-Command Resolve-BoxGameVersion -ErrorAction SilentlyContinue) {
            if ((Resolve-BoxGameVersion $accName) -eq "vn") { @("6626468") } else { @("2104267") }
        } else {
            @("2104267", "6626468")
        }
        foreach ($sdkAppId in $boxSdkAppIdList) {
            $acif1 = Join-Path $accDir "Profile\.limpc\$sdkAppId\prod\acif.dat"
            $acif2 = Join-Path $saveDir "limpc\$sdkAppId\prod\acif.dat"
            $e1 = Test-Path $acif1
            $e2 = Test-Path $acif2
            if ($e1 -or $e2) { $hasAnyActiveAcif = $true }
            if (($e1 -and ((Get-Item $acif1).Length -gt 500)) -or
                ($e2 -and ((Get-Item $acif2).Length -gt 500))) {
                $hasValidAcif = $true
                break
            }
        }
        if ($hasValidAcif -or ((-not $hasAnyActiveAcif) -and (Test-Path $loginDataFile) -and ((Get-Item $loginDataFile).Length -gt 40))) {
            $report.HasLoginToken = $true
        }

        # 3. Parse LoginData binary file
        if (Test-Path $loginDataFile) {
            $ld = Parse-RoKSaveKeyValues $loginDataFile
            if ($ld.ContainsKey("app_uid") -and $ld["app_uid"] -gt 0) {
                $report.AppUid = [string]([long]$ld["app_uid"])
            }
            if ($ld.ContainsKey("region") -and $ld["region"]) {
                $report.Region = [string]$ld["region"]
            }
            if ($ld.ContainsKey("ip") -and $ld["ip"]) {
                $report.IpAddress = [string]$ld["ip"]
            }
            if ($ld.ContainsKey("IDFA") -and $ld["IDFA"]) {
                $report.IdfaOnDisk = [string]$ld["IDFA"]
            }
        }

        # 3b. Parse GameSetting_device for Graphic level
        $gsDevFile = Join-Path $saveDir "GameSetting_device"
        if (Test-Path $gsDevFile) {
            $gsd = Parse-RoKSaveKeyValues $gsDevFile
            if ($gsd.ContainsKey("SETTING_Graphic")) {
                try { $report.GraphicLevel = [int]$gsd["SETTING_Graphic"] } catch {}
            }
        }

        # 4. Parse playAppUid & PRE_USER_REGION_AND_SERVER
        $playUidFile = Join-Path $saveDir "playAppUid"
        if (-not $report.AppUid -and (Test-Path $playUidFile)) {
            $pu = Parse-RoKSaveKeyValues $playUidFile
            if ($pu.ContainsKey("playAppUid")) { $report.AppUid = [string]$pu["playAppUid"] }
        }
        $preSrvFile = Join-Path $saveDir "PRE_USER_REGION_AND_SERVER"
        if (Test-Path $preSrvFile) {
            $ps = Parse-RoKSaveKeyValues $preSrvFile
            if ($ps.ContainsKey("server_id") -and $ps["server_id"] -gt 0) {
                $report.DefaultServer = [string]([int]$ps["server_id"])
            }
        }

        # 5. Read gid.txt & install.json
        $gidFile = Join-Path $saveDir "gid.txt"
        if (Test-Path $gidFile) {
            $report.GidOnDisk = (Get-Content $gidFile -Raw -ErrorAction SilentlyContinue).Trim()
        }
        $instFile = Join-Path $saveDir "install.json"
        if (Test-Path $instFile) {
            try {
                $ij = Get-Content $instFile -Raw -ErrorAction SilentlyContinue | ConvertFrom-Json
                if ($ij.install_id) { $report.InstallIdOnDisk = [string]$ij.install_id }
                if (-not $report.IdfaOnDisk -and $ij.idfa) { $report.IdfaOnDisk = [string]$ij.idfa }
            } catch {}
        }

        # 6. Parse tail of limpc.log and limpc-prev.log (fast C# tail read instead of full Select-String)
        $roleFromLimLog = ""
        $srvFromLimLog  = ""
        foreach ($lf in @($limLogFile, (Join-Path $saveDir "limpc-prev.log"))) {
            if (Test-Path $lf) {
                try {
                    $limTail = [RoKWin32]::ReadFileTailLinesShared($lf, 180)
                    foreach ($ln in $limTail) {
                        if ($ln.IndexOf('"', [System.StringComparison]::Ordinal) -lt 0) { continue }
                        if ($ln -match '"account"\s*:\s*"([^"]+)"') { if (-not $report.SdkAccount) { $report.SdkAccount = $matches[1] } }
                        if ($ln -match '"gm_openid"\s*:\s*"([^"]+)"') { if (-not $report.OpenId) { $report.OpenId = $matches[1] } }
                        if ($ln -match '"app_uid"\s*:\s*([0-9]+)') { if (-not $report.AppUid) { $report.AppUid = $matches[1] } }
                        if ($ln -match '"ip"\s*:\s*"([0-9\.]+)"') { if (-not $report.IpAddress) { $report.IpAddress = $matches[1] } }
                        if ($ln -match '"app_version"\s*:\s*"([^"]+)"') { if (-not $report.ClientVersion) { $report.ClientVersion = $matches[1] } }
                        if ($ln -match '"app_token_expire_at"\s*:\s*([0-9]+)') {
                            $expSec = [long]$matches[1]
                            if ($expSec -gt 1000000000 -and (-not $report.TokenExpireStr)) {
                                $dt = [DateTimeOffset]::FromUnixTimeSeconds($expSec).ToLocalTime().DateTime
                                $report.TokenExpireStr = $dt.ToString("dd/MM/yyyy HH:mm")
                            }
                        }
                        if ($ln -match '"role_id"\s*:\s*"([1-9][0-9]*)"') { $roleFromLimLog = $matches[1] }
                        if ($ln -match '"server_id"\s*:\s*"([1-9][0-9]*)"') {
                            if ($matches[1] -ne "1") { $srvFromLimLog = $matches[1] }
                        }
                    }
                } catch {}
            }
        }

        $roleServerMap = @{}
        $roleOwnerMap  = @{}
        $roleMetaMap   = @{}
        if ($roleFromLimLog) {
            $report.ActiveRoleId = $roleFromLimLog
            if ($srvFromLimLog) { $roleServerMap[$roleFromLimLog] = $srvFromLimLog }
            if ($report.AppUid) { $roleOwnerMap[$roleFromLimLog]  = $report.AppUid }
        }

        # 6b. Scan 2 newest .limpc SDK logs (cached per file stamp) strictly for the Box's active SDK to map RoleId -> OwnerAppUid & ServerId
        $limSdkLogDirs = if (Get-Command Resolve-BoxGameVersion -ErrorAction SilentlyContinue) {
            if ((Resolve-BoxGameVersion $accName) -eq "vn") {
                @(
                    (Join-Path $accDir "Profile\.limpc\prodf98f4160e6f3f744828e5b57dfa1\log"),
                    (Join-Path $saveDir "limpc\prodf98f4160e6f3f744828e5b57dfa1\log")
                )
            } else {
                @(
                    (Join-Path $accDir "Profile\.limpc\prod95fa8d9f035da4e7f4ca8317b3e5\log"),
                    (Join-Path $saveDir "limpc\prod95fa8d9f035da4e7f4ca8317b3e5\log")
                )
            }
        } else {
            @(
                (Join-Path $accDir "Profile\.limpc\prod95fa8d9f035da4e7f4ca8317b3e5\log"),
                (Join-Path $saveDir "limpc\prod95fa8d9f035da4e7f4ca8317b3e5\log"),
                (Join-Path $accDir "Profile\.limpc\prodf98f4160e6f3f744828e5b57dfa1\log"),
                (Join-Path $saveDir "limpc\prodf98f4160e6f3f744828e5b57dfa1\log")
            )
        }
        foreach ($lDir in $limSdkLogDirs) {
            if ([System.IO.Directory]::Exists($lDir)) {
                try {
                    $diObj = New-Object System.IO.DirectoryInfo($lDir)
                    $lFiles = @($diObj.GetFiles("log-*.txt") | Where-Object { $_.Name -match '^log-\d+\.txt$' } | Sort-Object LastWriteTimeUtc -Descending | Select-Object -First 2)
                    [array]::Reverse($lFiles)
                    $curScanUid = ""
                    foreach ($lfObj in $lFiles) {
                        $fKey = $lfObj.FullName
                        $fStamp = "$($lfObj.Length)|$($lfObj.LastWriteTimeUtc.Ticks)"
                        $parsedFile = $null
                        $spLockLim1 = $false
                        try {
                            [System.Threading.Monitor]::Enter($script:SaveParserLock, [ref]$spLockLim1)
                            if ($script:LimSdkLogFileCache.ContainsKey($fKey) -and $script:LimSdkLogFileCache[$fKey].Stamp -eq $fStamp) {
                                $parsedFile = $script:LimSdkLogFileCache[$fKey]
                            }
                        } finally {
                            if ($spLockLim1) { [System.Threading.Monitor]::Exit($script:SaveParserLock) }
                        }
                        if ($null -eq $parsedFile) {
                            $maxL = if ($lfObj -eq $lFiles[-1]) { 1200 } else { 400 }
                            $lines = [RoKWin32]::ReadFileTailLinesShared($fKey, $maxL)
                            $fRoleSrv = @{}
                            $fRoleOwn = @{}
                            $fActiveRole = ""; $fActiveSrv = ""; $fLastUid = ""
                            foreach ($ln in $lines) {
                                if ($ln.IndexOf("role_id") -lt 0 -and $ln.IndexOf("app_uid") -lt 0 -and $ln.IndexOf("open_id") -lt 0 -and $ln.IndexOf("Start auto login") -lt 0) { continue }
                                if ($ln -match 'Start auto login Player\s*-\s*([1-9]\d*)') {
                                    $fLastUid = $matches[1]
                                } elseif ($ln -match '\\?"app_uid\\?"\s*:\s*\\?"?([1-9]\d*)\\?"?') {
                                    $fLastUid = $matches[1]
                                } elseif ($ln -match '\\?"open_id\\?"\s*:\s*\\?"\d+-([1-9]\d*)\\?"') {
                                    $fLastUid = $matches[1]
                                }
                                if ($ln -match '\\?"role_id\\?"\s*:\s*\\?"([1-9]\d*)\\?"') {
                                    $rId = $matches[1]
                                    $fActiveRole = $rId
                                    if ($ln -match '\\?"open_id\\?"\s*:\s*\\?"\d+-([1-9]\d*)\\?"') {
                                        $fLastUid = $matches[1]
                                    }
                                    if ($fLastUid) { $fRoleOwn[$rId] = $fLastUid }
                                    if ($ln -match '\\?"server_id\\?"\s*:\s*\\?"([1-9]\d*)\\?"') {
                                        if ($matches[1] -ne "1") {
                                            $fRoleSrv[$rId] = $matches[1]
                                            $fActiveSrv = $matches[1]
                                        }
                                    }
                                }
                            }
                            $parsedFile = @{ Stamp = $fStamp; RoleSrv = $fRoleSrv; RoleOwn = $fRoleOwn; ActiveRole = $fActiveRole; ActiveSrv = $fActiveSrv; LastUid = $fLastUid }
                            $spLockLim2 = $false
                            try {
                                [System.Threading.Monitor]::Enter($script:SaveParserLock, [ref]$spLockLim2)
                                if ($script:LimSdkLogFileCache.Count -ge 512) {
                                    $script:LimSdkLogFileCache.Clear()
                                }
                                $script:LimSdkLogFileCache[$fKey] = $parsedFile
                            } finally {
                                if ($spLockLim2) { [System.Threading.Monitor]::Exit($script:SaveParserLock) }
                            }
                        }
                        if ($parsedFile.LastUid) { $curScanUid = $parsedFile.LastUid }
                        if ($parsedFile.ActiveRole) { $report.ActiveRoleId = $parsedFile.ActiveRole }
                        if ($parsedFile.ActiveSrv)  { $report.ActiveServerId = $parsedFile.ActiveSrv }
                        foreach ($rk in $parsedFile.RoleOwn.Keys) { $roleOwnerMap[$rk]  = $parsedFile.RoleOwn[$rk] }
                        foreach ($rk in $parsedFile.RoleSrv.Keys) { $roleServerMap[$rk] = $parsedFile.RoleSrv[$rk] }
                    }
                } catch {}
            }
        }

        # 6c. Parse account_roles*.txt written by ls.dat (exact RolesList per Lilith AppUid)
        $ownedRolesByUid = @{}
        foreach ($sf in $saveFiles) {
            if ($sf.Name -match '^account_roles(_\d+)?\.txt$') {
                try {
                    $arLines = [System.IO.File]::ReadAllLines($sf.FullName, [System.Text.Encoding]::UTF8)
                    $hdrUid = if ($arLines.Count -gt 0) { $arLines[0].Trim() } else { "" }
                    if ($hdrUid -match '^[1-9]\d+$' -and (-not $ownedRolesByUid.ContainsKey($hdrUid))) {
                        $ownedRolesByUid[$hdrUid] = @{}
                    }
                    for ($ai = 1; $ai -lt $arLines.Count; $ai++) {
                        $parts = $arLines[$ai].Trim().Split("|")
                        if ($parts.Count -ge 6 -and $parts[0] -match '^[1-9]\d+$') {
                            $rPid = $parts[0]
                            $rSid = $parts[1]
                            $rClv = 0; try { $rClv = [int][double]$parts[3] } catch {}
                            $rPwr = 0L; try { $rPwr = [long][double]$parts[4] } catch {}
                            $rNam = $parts[5]
                            $rUid = if ($parts.Count -ge 7 -and $parts[6] -match '^[1-9]\d+$') { $parts[6] } else { $hdrUid }
                            $rKdDisp = if ($parts.Count -ge 8 -and $parts[7]) { $parts[7].Trim() } else { "" }
                            $hasMarkCol = ($parts.Count -ge 9)
                            $rMark = 0L
                            if ($hasMarkCol -and $parts[8]) {
                                try { $rMark = [long][double]($parts[8].Trim()) } catch { $rMark = 0L }
                            }
                            if ($rSid -match '^[1-9]\d*$' -and $rSid -ne "1") { $roleServerMap[$rPid] = $rSid }
                            if ($rUid -match '^[1-9]\d+$') {
                                $roleOwnerMap[$rPid] = $rUid
                                if (-not $ownedRolesByUid.ContainsKey($rUid)) { $ownedRolesByUid[$rUid] = @{} }
                                $ownedRolesByUid[$rUid][$rPid] = $true
                            }
                            $prevMark = if ($roleMetaMap.ContainsKey($rPid) -and $roleMetaMap[$rPid].MarkTime) { [long]$roleMetaMap[$rPid].MarkTime } else { 0L }
                            $effMark = if ($hasMarkCol) { $rMark } else { $prevMark }
                            $roleMetaMap[$rPid] = @{
                                CityHall     = $rClv
                                Power        = $rPwr
                                GovernorName = $rNam
                                KingdomDisp  = $rKdDisp
                                MarkTime     = $effMark
                                IsStarred    = ($effMark -gt 0L)
                                HasStarData  = ($hasMarkCol -or ($roleMetaMap.ContainsKey($rPid) -and $roleMetaMap[$rPid].HasStarData -eq $true))
                            }
                        }
                    }
                } catch {}
            }
        }
        # Remove any stale log-inferred ownership contradicted by authoritative server account_roles_<uid>.txt
        foreach ($rk in @($roleOwnerMap.Keys)) {
            $ru = [string]$roleOwnerMap[$rk]
            if ($ru -and $ownedRolesByUid.ContainsKey($ru) -and $ownedRolesByUid[$ru].Count -gt 0 -and (-not $ownedRolesByUid[$ru].ContainsKey($rk))) {
                [void]$roleOwnerMap.Remove($rk)
            }
        }
        $report.OwnedRolesByUid = $ownedRolesByUid

        # 8. Parse MailCache (only scan top 30 newest mails, using DirectoryInfo)
        if ([System.IO.Directory]::Exists($mailDir)) {
            $mDi = New-Object System.IO.DirectoryInfo($mailDir)
            $mailFiles = @($mDi.GetFiles("Persistent.Mail.*") | Sort-Object LastWriteTimeUtc -Descending)
            $report.MailCount = $mailFiles.Count
            $maxScan = [Math]::Min(30, $mailFiles.Count)
            for ($mIdx = 0; $mIdx -lt $maxScan; $mIdx++) {
                $mf = $mailFiles[$mIdx]
                $mData = Parse-RoKSaveKeyValues $mf.FullName
                if ($mIdx -lt 12 -and $mData.ContainsKey("unread") -and $mData["unread"] -eq $true) {
                    $report.UnreadMailCount++
                }
                if (-not $report.LatestMailSub -and $mData.ContainsKey("subTitle") -and $mData["subTitle"]) {
                    $report.LatestMailSub = ([string]$mData["subTitle"] -replace '<[^>]+>', '')
                }
                if (-not $report.LatestMailTitle -and $mData.ContainsKey("title") -and $mData["title"]) {
                    $report.LatestMailTitle = ([string]$mData["title"] -replace '<[^>]+>', '')
                }
                if ($mData.ContainsKey("serverId") -and $mData["serverId"] -gt 0 -and (-not $report.DefaultServer)) {
                    $report.DefaultServer = [string]([int]$mData["serverId"])
                }
                if ($mData.ContainsKey("type") -and $mData["type"] -eq "Rss" -and $mData.ContainsKey("ResType") -and $mData.ContainsKey("ResValue")) {
                    $rt = [int]$mData["ResType"]
                    $rv = [long]$mData["ResValue"]
                    if ($rv -gt 0) {
                        $report.FarmedMailCount++
                        switch ($rt) {
                            1 { $report.FarmedFood  += $rv }
                            2 { $report.FarmedWood  += $rv }
                            3 { $report.FarmedStone += $rv }
                            4 { $report.FarmedGold  += $rv }
                        }
                    }
                }
            }
            if ($report.Food -le 0  -and $report.FarmedFood -gt 0)  { $report.Food  = $report.FarmedFood }
            if ($report.Wood -le 0  -and $report.FarmedWood -gt 0)  { $report.Wood  = $report.FarmedWood }
            if ($report.Stone -le 0 -and $report.FarmedStone -gt 0) { $report.Stone = $report.FarmedStone }
            if ($report.Gold -le 0  -and $report.FarmedGold -gt 0)  { $report.Gold  = $report.FarmedGold }
        }

        # 9. Check EquipSave & QueueManagement
        $eqFile = Join-Path $saveDir "EquipSave"
        if (Test-Path $eqFile) {
            $report.EquipFileKB = [math]::Round((Get-Item $eqFile).Length / 1KB, 1)
        }
        $qmFile = Join-Path $saveDir "QueueManagement"
        if (Test-Path $qmFile) {
            $report.QueueEntries = [RoKWin32]::CountQueueEntriesFast($qmFile)
        }

        # 10. Discover ALL REAL characters (RoleIds) from $saveFiles + account_roles
        $roleIds = New-Object System.Collections.Generic.HashSet[string]
        foreach ($k in $roleServerMap.Keys) { [void]$roleIds.Add($k) }
        foreach ($k in $roleMetaMap.Keys)   { [void]$roleIds.Add($k) }
        $scoutFindByRole = @{}

        foreach ($sf in $saveFiles) {
            $fn = $sf.Name
            if ($fn -match '^ScoutFind_([1-9]\d+)_(\d+)_') {
                $rId = $matches[1]
                $sId = $matches[2]
                [void]$roleIds.Add($rId)
                $roleServerMap[$rId] = $sId
                if ($sf.Length -gt 20) {
                    $sfMap = Parse-RoKSaveKeyValues $sf.FullName
                    $scoutFindByRole[$rId] = $sfMap.Count
                }
            } elseif ($fn -match '^mycitylvrecord([1-9]\d+)$') {
                [void]$roleIds.Add($matches[1])
            } elseif ($fn -match '^D_Info_([1-9]\d+)$') {
                [void]$roleIds.Add($matches[1])
            } elseif ($fn -match '^GameSetting_player_([1-9]\d+)$') {
                [void]$roleIds.Add($matches[1])
            } elseif ($fn -match '^Persistent\.DirectOwnHero_([1-9]\d+)$') {
                [void]$roleIds.Add($matches[1])
            }
        }

        $sortedRoleIds = @($roleIds | Sort-Object { try { [long]$_ } catch { 0L } })
        $charList = @()
        foreach ($rId in $sortedRoleIds) {
            $srv = if ($roleServerMap.ContainsKey($rId)) { $roleServerMap[$rId] } elseif ($report.DefaultServer) { $report.DefaultServer } else { "--" }
            $chLv = 0
            $lvFile = Join-Path $saveDir "mycitylvrecord$rId"
            if (Test-Path $lvFile) {
                $lvData = Parse-RoKSaveKeyValues $lvFile
                if ($lvData.ContainsKey("lv") -and $lvData["lv"] -ge 1) {
                    $chLv = [int]$lvData["lv"]
                }
            }
            if ($roleMetaMap.ContainsKey($rId) -and $roleMetaMap[$rId].CityHall -gt $chLv) {
                $chLv = [int]$roleMetaMap[$rId].CityHall
            }

            $saveTimeStr = "--"
            $dInfoFile = Join-Path $saveDir "D_Info_$rId"
            if (Test-Path $dInfoFile) {
                $di = Parse-RoKSaveKeyValues $dInfoFile
                if ($di.ContainsKey("version") -and $di["version"]) {
                    $report.ClientVersion = [string]$di["version"]
                }
                if ($di.ContainsKey("width") -and $di.ContainsKey("height")) {
                    $report.WindowRes = "$($di['width']) x $($di['height'])"
                }
                if ($di.ContainsKey("IDFA") -and $di["IDFA"]) {
                    $report.IdfaOnDisk = [string]$di["IDFA"]
                }
                if ($di.ContainsKey("saveTime") -and $di["saveTime"] -gt 1000000000000) {
                    $ms = [long]$di["saveTime"]
                    $dt = [DateTimeOffset]::FromUnixTimeMilliseconds($ms).ToLocalTime().DateTime
                    $saveTimeStr = $dt.ToString("dd/MM HH:mm:ss")
                } else {
                    $saveTimeStr = (Get-Item $dInfoFile).LastWriteTime.ToString("dd/MM HH:mm:ss")
                }
            } elseif (Test-Path $lvFile) {
                $saveTimeStr = (Get-Item $lvFile).LastWriteTime.ToString("dd/MM HH:mm:ss")
            }

            $heroFile = Join-Path $saveDir "Persistent.DirectOwnHero_$rId"
            $heroIds  = @(Decode-RoKHeroIds $heroFile)
            $cmdSnapRole = Join-Path $saveDir ("commander_snap_" + $rId + ".txt")
            if (Test-Path $cmdSnapRole) {
                try {
                    $csLines = [System.IO.File]::ReadAllLines($cmdSnapRole, [System.Text.Encoding]::UTF8)
                    $hSet = New-Object System.Collections.Generic.HashSet[int]
                    foreach ($existingHid in $heroIds) {
                        if ($existingHid -gt 0) { [void]$hSet.Add([int]$existingHid) }
                    }
                    for ($ci = 1; $ci -lt $csLines.Count; $ci++) {
                        if ($csLines[$ci] -match '^(\d+)\|') {
                            $shid = [int]$matches[1]
                            if ($shid -gt 0) { [void]$hSet.Add($shid) }
                        }
                    }
                    $heroIds = @($hSet | Sort-Object)
                } catch {}
            }
            $sfCnt    = if ($scoutFindByRole.ContainsKey($rId)) { [int]$scoutFindByRole[$rId] } else { 0 }

            $ownerUid = if ($roleOwnerMap.ContainsKey($rId)) { [string]$roleOwnerMap[$rId] } else { "" }
            $hasSavedSess = $false
            if ($ownerUid -match '^[1-9]\d+$') {
                $sessAcif = Join-Path $saveDir ("sdk_sessions\" + $ownerUid + "\acif.dat")
                if ((Test-Path $sessAcif) -and ((Get-Item $sessAcif).Length -gt 100)) {
                    $hasSavedSess = $true
                }
            }

            $cGovName = if ($roleMetaMap.ContainsKey($rId) -and $roleMetaMap[$rId].GovernorName) { [string]$roleMetaMap[$rId].GovernorName } else { "" }
            $cPower   = if ($roleMetaMap.ContainsKey($rId) -and $roleMetaMap[$rId].Power -gt 0) { [long]$roleMetaMap[$rId].Power } else { 0L }
            $cVip     = 0; $cApCur = 0; $cApMax = 1000; $cAlly = ""; $cCiv = 0
            $cFood    = 0L; $cWood = 0L; $cStone = 0L; $cGold = 0L; $cGem = 0L
            $cHasSnap = $false

            $roleSnapFile = Join-Path $saveDir ("rok_char_snapshot_" + $rId + ".txt")
            $snapCandidate = if (Test-Path $roleSnapFile) { $roleSnapFile } else { "" }
            if (-not $snapCandidate -and (Test-Path $snapFile)) {
                try {
                    $legacyLines = [System.IO.File]::ReadAllText($snapFile, [System.Text.Encoding]::UTF8).Split("`n")
                    if ($legacyLines.Count -ge 3 -and $legacyLines[2].Trim().StartsWith("$rId|")) {
                        $snapCandidate = $snapFile
                    }
                } catch {}
            }
            if ($snapCandidate) {
                try {
                    $rsLines = [System.IO.File]::ReadAllText($snapCandidate, [System.Text.Encoding]::UTF8).Split("`n")
                    if ($rsLines.Count -ge 3) {
                        $cHasSnap = $true
                        $sr1 = $rsLines[0].Trim().Split("|")
                        if ($sr1.Count -ge 5) {
                            try { $cFood  = [long][double]$sr1[0] } catch {}
                            try { $cWood  = [long][double]$sr1[1] } catch {}
                            try { $cStone = [long][double]$sr1[2] } catch {}
                            try { $cGold  = [long][double]$sr1[3] } catch {}
                            try { $cGem   = [long][double]$sr1[4] } catch {}
                        }
                        $sr2 = $rsLines[1].Trim().Split("|")
                        if ($sr2.Count -ge 6) {
                            try { if ([long][double]$sr2[0] -gt 0) { $cPower = [long][double]$sr2[0] } } catch {}
                            try { if ([int][double]$sr2[1] -gt $chLv) { $chLv = [int][double]$sr2[1] } } catch {}
                            try { $cVip   = [int][double]$sr2[2] } catch {}
                            try { $cApCur = [int][double]$sr2[3] } catch {}
                            try { $cApMax = [int][double]$sr2[4] } catch {}
                            try { $cCiv   = [int][double]$sr2[5] } catch {}
                        }
                        $sr3 = $rsLines[2].Trim().Split("|")
                        if ($sr3.Count -ge 4) {
                            if ($sr3[1] -match '^[1-9]\d*$' -and $sr3[1] -ne "1" -and $srv -eq "--") { $srv = $sr3[1] }
                            if ($sr3[2] -and $sr3[2] -ne "nil") { $cGovName = $sr3[2] }
                            if ($sr3[3] -and $sr3[3] -ne "nil") { $cAlly    = $sr3[3] }
                        }
                    }
                } catch {}
            }

            $dispKd = "--"
            if ($roleMetaMap.ContainsKey($rId) -and $roleMetaMap[$rId].KingdomDisp) {
                $kdRaw = [string]$roleMetaMap[$rId].KingdomDisp
                $dispKd = if ($kdRaw.StartsWith("#") -or $kdRaw -match '^[A-Za-z]') { $kdRaw } else { "#$kdRaw" }
            } elseif ($srv -ne "--") {
                $kdCode = Convert-RoKRealServerToKingdomCode $srv
                $dispKd = if ($kdCode) { "#$kdCode" } else { "#$srv" }
            }

            $cMarkTime = 0L
            $cIsStarred = $false
            $cHasStarData = $false
            if ($roleMetaMap.ContainsKey($rId)) {
                $rmStar = $roleMetaMap[$rId]
                if ($null -ne $rmStar.MarkTime) { $cMarkTime = [long]$rmStar.MarkTime }
                if ($rmStar.IsStarred -eq $true) { $cIsStarred = $true }
                if ($rmStar.HasStarData -eq $true) { $cHasStarData = $true }
            }

            $charList += @{
                RoleId             = $rId
                RawServerId        = if ($srv -ne "--") { [string]$srv } else { "" }
                Server             = $dispKd
                CityHall           = $chLv
                CityHallText       = if ($chLv -gt 0) { (U "C\u1ea5p ") + $chLv } else { (U "Ch\u01b0a r\u00f5") }
                MarkTime           = $cMarkTime
                IsStarred          = $cIsStarred
                HasStarData        = $cHasStarData
                SaveTime           = $saveTimeStr
                HeroIds            = $heroIds
                HeroCount          = $heroIds.Count
                ScoutFindCount     = $sfCnt
                OwnerAppUid        = $ownerUid
                HasSavedSdkSession = $hasSavedSess
                HasSnapshot        = $cHasSnap
                GovernorName       = $cGovName
                Power              = $cPower
                VipLevel           = $cVip
                ApCurrent          = $cApCur
                ApMax              = $cApMax
                AllianceName       = $cAlly
                CivilizationId     = $cCiv
                Food               = $cFood
                Wood               = $cWood
                Stone              = $cStone
                Gold               = $cGold
                Gem                = $cGem
            }
        }
        $report.Characters = $charList
    }

    # 6d. Read active_role.txt & target_role.txt (fast live state)
    if (Test-Path $activeRoleFile) {
        try {
            $arRaw = [System.IO.File]::ReadAllText($activeRoleFile, [System.Text.Encoding]::UTF8).Trim()
            if ($arRaw) {
                $ap = $arRaw.Split("|")
                if ($ap.Count -ge 1 -and $ap[0] -match '^[1-9]\d+$') { $report.ActiveRoleId = $ap[0] }
                if ($ap.Count -ge 2 -and $ap[1] -match '^[1-9]\d+$') { $report.AppUid       = $ap[1] }
                if ($ap.Count -ge 3 -and $ap[2] -match '^[1-9]\d*$') { $report.ActiveServerId = $ap[2] }
            }
        } catch {}
    }
    if (Test-Path $targetRoleFile) {
        try {
            $trRaw = [System.IO.File]::ReadAllText($targetRoleFile, [System.Text.Encoding]::UTF8).Trim()
            if ($trRaw) {
                $tp = $trRaw.Split("|")
                if ($tp.Count -ge 1 -and $tp[0] -match '^[1-9]\d+$') { $report.TargetRoleId   = $tp[0] }
                if ($tp.Count -ge 2) { $report.TargetServerId  = ($tp[1] -replace '^\#', '') }
                if ($tp.Count -ge 4) { $report.TargetRoleToken = $tp[3] }
            }
        } catch {}
    }

    if ($report.Characters -and $report.Characters.Count -gt 0) {
        foreach ($ch in $report.Characters) {
            $knownOther = $false
            $chOwner = if ($ch.OwnerAppUid) { [string]$ch.OwnerAppUid } else { "" }
            if ($chOwner -match '^[1-9]\d+$' -and $report.AppUid -match '^[1-9]\d+$' -and $chOwner -ne $report.AppUid) {
                $knownOther = $true
            } elseif ($report.AppUid -match '^[1-9]\d+$' -and $report.OwnedRolesByUid -and $report.OwnedRolesByUid.ContainsKey($report.AppUid)) {
                $uRoles = $report.OwnedRolesByUid[$report.AppUid]
                if ($uRoles -and $uRoles.Count -gt 0 -and (-not $uRoles.ContainsKey([string]$ch.RoleId))) {
                    $knownOther = $true
                }
            }
            $ch["KnownNotOwnedByActiveUid"] = $knownOther
        }
    }

    # 7. Parse tail of log.txt for real-time game events, AutoFogRss telemetry, tutorial step, and role_login
    if (Test-Path $logTxt) {
        try {
            $tailLines = [RoKWin32]::ReadFileTailLinesShared($logTxt, 140)
            $lastAction = ""
            $latestRssSnap = ""
            $latestRssSnapByRole = @{}
            foreach ($ln in $tailLines) {
                if ($ln.IndexOf('"E"') -lt 0 -and $ln.IndexOf('WebLoginPanel') -lt 0 -and $ln.IndexOf('sdk_login_success') -lt 0 -and $ln.IndexOf('game_state_taptostart') -lt 0 -and $ln.IndexOf('justFinishStepIndex') -lt 0) { continue }
                if ($ln -match 'WebLoginPanel') { $lastAction = U "M\u00e0n h\u00ecnh \u0110\u0103ng nh\u1eadp" }
                elseif ($ln -match 'sdk_login_success') { $lastAction = U "\u0110\u00e3 \u0111\u0103ng nh\u1eadp SDK" }
                elseif ($ln -match 'game_state_taptostart') { $lastAction = U "Ch\u1edd Nh\u1ea5n \u0111\u1ec3 b\u1eaft \u0111\u1ea7u" }
                elseif ($ln -match '"E"\s*:\s*"role_create"' -and $ln -match '"2"\s*:\s*"(\d+)"' ) {
                    $rId = $matches[1]
                    $report.ActiveRoleId = $rId
                    if ($ln -match '"1"\s*:\s*"(\d+)"') { $roleServerMap[$rId] = $matches[1] }
                    $lastAction = (U "T\u1ea1o nh\u00e2n v\u1eadt (") + $rId + ")"
                }
                elseif ($ln -match '"E"\s*:\s*"role_login"') {
                    if ($ln -match '"2"\s*:\s*"(\d+)"') {
                        $rId = $matches[1]
                        $report.ActiveRoleId = $rId
                        if ($ln -match '"1"\s*:\s*"(\d+)"') { $roleServerMap[$rId] = $matches[1] }
                    }
                    $lastAction = U "\u0110\u00e3 v\u00e0o Game"
                }
                elseif ($ln -match '"E"\s*:\s*"AutoFogChar"') {
                    $cAct = ""; $cArg2 = ""
                    if ($ln -match '"1"\s*:\s*"([^"]*)"') { $cAct  = $matches[1] }
                    if ($ln -match '"2"\s*:\s*"([^"]*)"') { $cArg2 = $matches[1] }
                    if ($cAct -eq "ACTIVE_ROLE" -and $cArg2 -match '^[1-9]\d+$') {
                        $report.ActiveRoleId = $cArg2
                        $report.CharSwitchState = ""
                    } elseif ($cAct -eq "SWITCHING") {
                        $report.CharSwitchState = "SWITCHING"
                        $lastAction = (U "\u0110ang chuy\u1ec3n nh\u00e2n v\u1eadt (") + $cArg2 + ")"
                    } elseif ($cAct -eq "NEED_SDK_SWITCH") {
                        $report.CharSwitchState = "NEED_SDK_SWITCH"
                        $dstRole = ($cArg2 -replace '^.*->', '')
                        $lastAction = (U "M\u1edf \u0110\u1ed5i TK Lilith cho NV ") + $dstRole
                    } elseif ($cAct -eq "MANUAL_SELECT" -and $cArg2 -match '^[1-9]\d+$') {
                        $report.TargetRoleId    = $cArg2
                        $report.TargetRoleToken = "MANUAL"
                        $lastAction = (U "\u0110\u1ed5i nh\u00e2n v\u1eadt th\u1ee7 c\u00f4ng -> ") + $cArg2
                    }
                }
                elseif ($ln -match '"E"\s*:\s*"AutoFogSrv"') {
                    $sAct = ""; $sArg3 = ""
                    if ($ln -match '"1"\s*:\s*"([^"]*)"') { $sAct  = $matches[1] }
                    if ($ln -match '"3"\s*:\s*"([^"]*)"') { $sArg3 = $matches[1] }
                    $sNice = (($sArg3 -replace '\|Khu_', ' - Khu ') -replace '->Khu_', ' -> Khu ')
                    switch ($sAct) {
                        "CREATE_TARGET_SRV"    { $lastAction = (U "\u0110ang t\u1ea1o NV m\u1edbi t\u1ea1i #") + $sNice + "..." }
                        "SWITCH_TARGET_SRV"    { $lastAction = (U "\u0110ang chuy\u1ec3n sang NV t\u1ea1i #") + $sNice + "..." }
                        "IMMIGRATE_TARGET_SRV" { $lastAction = (U "\u0110ang bay T\u00e2n th\u1ee7 t\u1edbi #") + $sNice + "..." }
                        "ROLL_CHAR_2"          { $lastAction = (U "\u0110ang t\u1ea1o NV #2 \u0111\u1ec3 v\u00e0o #") + $sNice + "..." }
                        "NEED_GUEST_REROLL"    { $lastAction = (U "\u0110\u1ed5i TK Kh\u00e1ch m\u1edbi \u0111\u1ec3 v\u00e0o #") + $sNice + "..." }
                        "RELOCATE_OK"          { $lastAction = (U "\u0110\u00e3 bay t\u1edbi #") + $sNice }
                        "ZONE_READY"           { $lastAction = (U "\u0110\u00e3 v\u00e0o \u0111\u00fang #") + $sNice }
                        "ZONE_LOCKED_KEEP"     { $lastAction = (U "\u0110\u00e3 v\u00e0o #") + $sNice }
                        "SERVER_OK"            { $lastAction = (U "\u0110\u00e3 v\u00e0o Server #") + $sNice }
                    }
                }
                elseif ($ln -match '"E"\s*:\s*"OnEnterCityClick"') { $lastAction = U "Trong Th\u00e0nh ph\u1ed1" }
                elseif ($ln -match '"E"\s*:\s*"OnEnterMapClick"')  { $lastAction = U "Ngo\u00e0i B\u1ea3n \u0111\u1ed3" }
                elseif ($ln -match '"E"\s*:\s*"ClickExploreFog"')  { $lastAction = U "D\u00f2 s\u01b0\u01a1ng m\u00f9" }
                elseif ($ln -match '"E"\s*:\s*"AutoFogUse"') {
                    $uAct = ""; $uCnt = ""
                    if ($ln -match '"1"\s*:\s*"([^"]*)"') { $uAct = $matches[1] }
                    if ($ln -match '"3"\s*:\s*"([^"]*)"') { $uCnt = $matches[1] }
                    switch ($uAct) {
                        "OPEN_CHEST"     { $lastAction = (U "M\u1edf ") + $uCnt + (U " H\u00f2m kho b\u00e1u") }
                        "OPEN_RES_CHEST" { $lastAction = (U "M\u1edf ") + $uCnt + (U " H\u00f2m nguy\u00ean li\u1ec7u") }
                        "USE_KEY_SILVER" { $lastAction = (U "D\u00f9ng ") + $uCnt + (U " Ch\u00eca B\u1ea1c") }
                        "USE_KEY_GOLD"   { $lastAction = (U "D\u00f9ng ") + $uCnt + (U " Ch\u00eca V\u00e0ng") }
                        "USE_RES"        { $lastAction = (U "D\u00f9ng ") + $uCnt + (U " g\u00f3i t\u00e0i nguy\u00ean") }
                    }
                }
                elseif ($ln -match '"E"\s*:\s*"AutoFogRss"') {
                    $p1 = ""; $p2 = ""; $p3 = ""
                    if ($ln -match '"1"\s*:\s*"([^"]*)"') { $p1 = $matches[1] }
                    if ($ln -match '"2"\s*:\s*"([^"]*)"') { $p2 = $matches[1] }
                    if ($ln -match '"3"\s*:\s*"([^"]*)"') { $p3 = $matches[1] }
                    $rssPid = ""
                    if ($p3) {
                        $a3 = $p3.Split("|")
                        if ($a3.Count -ge 1 -and $a3[0] -match '^[1-9]\d+$') {
                            $rssPid = $a3[0]
                            $report.ActiveRoleId = $rssPid
                        }
                        if ($a3.Count -ge 4) {
                            if ($a3[2] -and $a3[2] -ne "nil") { $report.GovernorName = $a3[2] }
                            if ($a3[3] -and $a3[3] -ne "nil") { $report.AllianceName = $a3[3] }
                        }
                    }
                    if ($p1) {
                        $a1 = $p1.Split("|")
                        if ($a1.Count -ge 5) {
                            try { $v = [long][double]$a1[0]; if ($v -ge 0) { $report.Food  = $v } } catch {}
                            try { $v = [long][double]$a1[1]; if ($v -ge 0) { $report.Wood  = $v } } catch {}
                            try { $v = [long][double]$a1[2]; if ($v -ge 0) { $report.Stone = $v } } catch {}
                            try { $v = [long][double]$a1[3]; if ($v -ge 0) { $report.Gold  = $v } } catch {}
                            try { $v = [long][double]$a1[4]; if ($v -ge 0) { $report.Gem   = $v } } catch {}
                        }
                    }
                    if ($p2) {
                        $a2 = $p2.Split("|")
                        if ($a2.Count -ge 6) {
                            try { $v = [long][double]$a2[0]; if ($v -gt 0) { $report.Power = $v } } catch {}
                            try { $v = [int][double]$a2[2];  if ($v -ge 0) { $report.VipLevel = $v } } catch {}
                            try { $v = [int][double]$a2[3];  if ($v -ge 0) { $report.ApCurrent = $v } } catch {}
                            try { $v = [int][double]$a2[4];  if ($v -gt 0) { $report.ApMax = $v } } catch {}
                            try { $v = [int][double]$a2[5];  if ($v -gt 0) { $report.CivilizationId = $v } } catch {}
                        }
                    }
                    if ($p1 -and $p2) {
                        $latestRssSnap = "$p1`n$p2`n$p3"
                        if ($rssPid) {
                            $latestRssSnapByRole[$rssPid] = $latestRssSnap
                            foreach ($ch in $report.Characters) {
                                if ($ch.RoleId -eq $rssPid) {
                                    $ch.HasSnapshot    = $true
                                    $ch.Food           = $report.Food
                                    $ch.Wood           = $report.Wood
                                    $ch.Stone          = $report.Stone
                                    $ch.Gold           = $report.Gold
                                    $ch.Gem            = $report.Gem
                                    $ch.Power          = $report.Power
                                    $ch.VipLevel       = $report.VipLevel
                                    $ch.ApCurrent      = $report.ApCurrent
                                    $ch.ApMax          = $report.ApMax
                                    $ch.CivilizationId = $report.CivilizationId
                                    if ($report.GovernorName) { $ch.GovernorName = $report.GovernorName }
                                    if ($report.AllianceName) { $ch.AllianceName = $report.AllianceName }
                                }
                            }
                        }
                    }
                }
                elseif ($ln -match '"E"\s*:\s*"AutoFogStat"') {
                    $sLim = 1
                    if ($ln -match '"1"\s*:\s*"(\d+)/(\d+)"') {
                        $sLim = [int]$matches[2]
                    }
                    if ($ln -match '"3"\s*:\s*"(\d+),(\d+)"') {
                        $cx = [int]([int]$matches[1] / 10)
                        $cy = [int]([int]$matches[2] / 10)
                        $report.CityPosStr = "X:$cx Y:$cy (Raw: $($matches[1]),$($matches[2]))"
                    }
                    if ($sLim -ge 1 -and ($ln -match '"2"\s*:\s*"(\d+)\|(-?\d+)\|([\d\.eE\-]+)"')) {
                        $stC = [int]$matches[1]
                        $remS = [Math]::Max(0, [int]$matches[2])
                        $rawRate = [double]$matches[3]
                        $pctVal = if ($rawRate -le 1.0) { $rawRate * 100.0 } else { $rawRate / 100.0 }
                        $pctV = ("{0:N1}%" -f $pctVal)
                        $stTxt = switch ($stC) {
                            1 { U "Trong tr\u1ea1i" }
                            2 { (U "\u0110ang m\u1edf s\u01b0\u01a1ng - C\u00f2n ") + $remS + "s" }
                            3 { (U "\u0110ang t\u1edbi hang - C\u00f2n ") + $remS + "s" }
                            4 { (U "\u0110ang v\u1ec1 - C\u00f2n ") + $remS + "s" }
                            5 { (U "\u0110ang d\u00f2 hang - C\u00f2n ") + $remS + "s" }
                            8 { U "\u0110\u00f3ng qu\u00e2n" }
                            default { "State $stC" }
                        }
                        if ($stC -eq 3 -or $stC -eq 5) {
                            $lastAction = (U "D\u00f2 hang (1/") + $sLim + (U " l\u00ednh: ") + $stTxt + ")"
                        } else {
                            $lastAction = (U "D\u00f2 s\u01b0\u01a1ng (1/") + $sLim + (U " l\u00ednh: ") + $stTxt + " | " + $pctV + ")"
                        }
                    }
                }
                elseif ($ln -match '"E"\s*:\s*"AutoFogCave"') {
                    if ($ln -match '"2"\s*:\s*"(\d+)\|(\d+)"') {
                        $rkNum = [int]$matches[2]
                        $rkTxt = switch ($rkNum) {
                            3 { U "Cao" }
                            2 { U "V\u1eeba" }
                            default { U "Th\u1ea5p" }
                        }
                        $lastAction = (U "\u0110ang d\u00f2 Hang ") + $rkTxt + " (#" + $matches[1] + ")"
                    }
                }
                elseif ($ln -match '"E"\s*:\s*"AutoFogFarm"') {
                    if ($ln -match '"1"\s*:\s*"(\d+)\|(\d+)"') {
                        $rT = [int]$matches[1]; $rLv = [int]$matches[2]
                        $rName = switch ($rT) {
                            1 { U "L\u00faa" }
                            2 { U "G\u1ed7" }
                            3 { U "\u0110\u00e1" }
                            4 { U "V\u00e0ng" }
                            default { "Rss#$rT" }
                        }
                        $lastAction = (U "\u0110ang Farm ") + $rName + " Lv" + $rLv
                    }
                }
                elseif ($ln -match '"E"\s*:\s*"AutoFogBarb"') {
                    $bLv = 1; $uSel = 0
                    if ($ln -match '"1"\s*:\s*"(?:DISPATCH|CHAIN)\|(\d+)"') { $bLv = [int]$matches[1] }
                    if ($ln -match '"2"\s*:\s*"[^"\|]+\|(\d+)') { $uSel = [int]$matches[1] }
                    $lastAction = (U "\u0110\u00e1nh Qu\u00e1i Lv") + $bLv + " (" + $uSel + (U " l\u00ednh)")
                }
                elseif ($ln -match '"E"\s*:\s*"AutoFogBarbReward"') {
                    $lastAction = (U "Nh\u1eadn qu\u00e0 \u0110\u00e1nh Qu\u00e1i")
                }
                elseif ($ln -match '"E"\s*:\s*"AutoFogReap"') {
                    if ($ln -match '"2"\s*:\s*"(\d+)\|(\d+)\|(\d+)\|(\d+)\|(\d+)"') {
                        $bCnt = [int]$matches[1]
                        $lastAction = (U "Thu ho\u1ea1ch s\u1ea3n xu\u1ea5t (") + $bCnt + (U " nh\u00e0)")
                    }
                }
                elseif ($ln -match '"E"\s*:\s*"AutoFogTrain"') {
                    $tAct = ""
                    if ($ln -match '"1"\s*:\s*"(COLLECT|TRAIN|HEAL_START|HEAL_COLLECT)"') { $tAct = $matches[1] }
                    if ($tAct -eq "HEAL_START") {
                        if ($ln -match '"2"\s*:\s*"(\d+)\|(\d+)"') {
                            $lastAction = (U "\u0110ang ch\u1eefa ") + $matches[1] + (U " l\u00ednh b\u1ecb th\u01b0\u01a1ng")
                        }
                    }
                    elseif ($tAct -eq "HEAL_COLLECT") {
                        if ($ln -match '"2"\s*:\s*"(\d+)"') {
                            $lastAction = (U "\u0110\u00e3 ch\u1eefa xong ") + $matches[1] + (U " l\u00ednh")
                        }
                    }
                    elseif ($ln -match '"2"\s*:\s*"(\d+)\|(\d+)\|(\d+)\|(\d+)"') {
                        $slotIdx = [int]$matches[1]; $uTier = [int]$matches[3]; $uCnt = [int]$matches[4]
                        $uName = switch ($slotIdx) {
                            1 { U "B\u1ed9 binh" }
                            2 { U "Cung th\u1ee7" }
                            3 { U "K\u1ef5 binh" }
                            4 { U "Xe c\u00f4ng" }
                            default { "Troop#$slotIdx" }
                        }
                        if ($tAct -eq "COLLECT") {
                            $lastAction = (U "\u0110\u00e3 nh\u1eadn ") + $uCnt + " " + $uName + " T" + $uTier
                        } else {
                            $lastAction = (U "\u0110ang luy\u1ec7n ") + $uCnt + " " + $uName + " T" + $uTier
                        }
                    }
                }
                elseif ($ln -match '"E"\s*:\s*"AutoFogBuild"') {
                    $bAct = ""
                    if ($ln -match '"1"\s*:\s*"(UPGRADE|BUILD_NEW|UNVEIL|HELP)"') { $bAct = $matches[1] }
                    if ($ln -match '"2"\s*:\s*"([^"\|]*)\|(\d+)\|(\d+)"') {
                        $bName = $matches[1]; $bLv = [int]$matches[2]
                        if (-not $bName) { $bName = U "C\u00f4ng tr\u00ecnh" }
                        switch ($bAct) {
                            "UPGRADE"   { $lastAction = (U "\u0110ang n\u00e2ng ") + $bName + " Lv" + $bLv }
                            "BUILD_NEW" { $lastAction = (U "\u0110ang x\u00e2y m\u1edbi ") + $bName + " Lv1" }
                            "UNVEIL"    { $lastAction = (U "Kh\u00e1nh th\u00e0nh ") + $bName }
                            "HELP"      { $lastAction = (U "Xin tr\u1ee3 gi\u00fap LM: ") + $bName + " Lv" + $bLv }
                        }
                    }
                }
                elseif ($ln -match '"E"\s*:\s*"AutoFogBuildStat"') {
                    if ($ln -match '"1"\s*:\s*"(\d+)/(\d+)"') {
                        $liveChLv = [int]$matches[1]
                        if ($liveChLv -gt 0 -and $report.ActiveRoleId -and $report.Characters -and $report.Characters.Count -gt 0) {
                            foreach ($ch in $report.Characters) {
                                if ($ch.RoleId -eq $report.ActiveRoleId -and [int]$ch.CityHall -lt $liveChLv) {
                                    $ch.CityHall     = $liveChLv
                                    $ch.CityHallText = (U "C\u1ea5p ") + $liveChLv
                                }
                            }
                        }
                    }
                    if ($ln -match '"3"\s*:\s*"UPGRADING\|([^"\|]*)\|(\d+)"') {
                        $upNm = if ($matches[1]) { $matches[1] } else { U "Nh\u00e0 Ch\u00ednh" }
                        $lastAction = (U "N\u00e2ng c\u1ea5p: ") + $upNm + " Lv" + $matches[2]
                    }
                }
                elseif ($ln -match '"E"\s*:\s*"AutoFogTech"') {
                    $rAct = ""
                    if ($ln -match '"1"\s*:\s*"(START|FINISH|HELP)"') { $rAct = $matches[1] }
                    if ($ln -match '"2"\s*:\s*"([^"\|]*)\|(\d+)\|(\d+)"') {
                        $rName = if ($matches[1]) { $matches[1] } else { U "C\u00f4ng ngh\u1ec7" }
                        $rLv   = [int]$matches[2]
                        switch ($rAct) {
                            "START"  { $lastAction = (U "\u0110ang nghi\u00ean c\u1ee9u ") + $rName + " Lv" + $rLv }
                            "FINISH" { $lastAction = (U "Ho\u00e0n t\u1ea5t NC: ") + $rName + " Lv" + $rLv }
                            "HELP"   { $lastAction = (U "Xin tr\u1ee3 gi\u00fap NC: ") + $rName + " Lv" + $rLv }
                        }
                    }
                }
                elseif ($ln -match '"E"\s*:\s*"AutoFogTechStat"') {
                    if ($ln -match '"3"\s*:\s*"RESEARCHING\|([^"\|]*)\|(\d+)"') {
                        $rtNm = if ($matches[1]) { $matches[1] } else { U "C\u00f4ng ngh\u1ec7" }
                        $lastAction = (U "Nghi\u00ean c\u1ee9u: ") + $rtNm + " Lv" + $matches[2]
                    }
                }
                elseif ($ln -match '"E"\s*:\s*"AutoFogCmd"') {
                    $cAct = ""; $cArg = ""
                    if ($ln -match '"1"\s*:\s*"([^"]*)"') { $cAct = $matches[1] }
                    if ($ln -match '"2"\s*:\s*"([^"]*)"') { $cArg = $matches[1] }
                    $cShort = ($cArg -split '\|')[0]
                    switch ($cAct) {
                        "RECRUIT_FREE" { $lastAction = (U "Tuy\u1ec3n d\u1ee5ng MP: ") + $cShort }
                        "SUMMON"       { $lastAction = (U "Tri\u1ec7u h\u1ed3i Ch\u1ec9 huy: ") + $cShort }
                        "SKILL_UP"     { $lastAction = (U "N\u00e2ng k\u1ef9 n\u0103ng: ") + $cShort }
                        "STAR_UP"      { $lastAction = (U "N\u00e2ng sao: ") + $cShort }
                        "LEVEL_UP"     { $lastAction = (U "N\u00e2ng c\u1ea5p t\u01b0\u1edbng: ") + $cShort }
                        "TALENT_UP"    { $lastAction = (U "C\u1ed9ng ti\u1ec1m n\u0103ng: ") + $cShort }
                    }
                }
                elseif ($ln -match '"E"\s*:\s*"AutoFogRift"') {
                    $rfAct = ""; $rfStg = ""
                    if ($ln -match '"1"\s*:\s*"([^"]*)"') { $rfAct = $matches[1] }
                    if ($ln -match '"2"\s*:\s*"([^"]*)"') { $rfStg = $matches[1] }
                    switch ($rfAct) {
                        "START"        { $lastAction = (U "V\u00e0o PB B\u00e1o Th\u00f9: M\u00e0n ") + $rfStg }
                        "BATTLE"       { $lastAction = (U "\u0110ang \u0111\u00e1nh B\u00e1o Th\u00f9: M\u00e0n ") + $rfStg }
                        "WIN"          { $lastAction = (U "Th\u1eafng PB B\u00e1o Th\u00f9: M\u00e0n ") + $rfStg }
                        "DEFEAT"       { $lastAction = (U "Thua PB B\u00e1o Th\u00f9: M\u00e0n ") + $rfStg }
                        "HANGUP"       { $lastAction = (U "Nh\u1eadn qu\u00e0 AFK B\u00e1o Th\u00f9 (M\u00e0n ") + $rfStg + ")" }
                        "STAGE_REWARD" { $lastAction = (U "Nh\u1eadn r\u01b0\u01a1ng m\u00e0n B\u00e1o Th\u00f9") }
                    }
                }
                elseif ($ln -match '"E"\s*:\s*"AutoFogRiftStat"') {
                    if ($ln -match '"3"\s*:\s*"(IN_BATTLE|DEPLOYING|NEXT_STAGE)\|(\d+)"') {
                        $lastAction = (U "PB B\u00e1o Th\u00f9: M\u00e0n ") + $matches[2]
                    }
                }
                elseif ($ln -match '"E"\s*:\s*"AutoFogGift"') {
                    $gCnt = ""
                    if ($ln -match '"3"\s*:\s*"(\d+)"') { $gCnt = $matches[1] }
                    $lastAction = if ($gCnt) { (U "\u0110\u00e3 nh\u1eadn qu\u00e0 mi\u1ec5n ph\u00ed (#") + $gCnt + ")" } else { U "\u0110\u00e3 nh\u1eadn qu\u00e0 mi\u1ec5n ph\u00ed" }
                }
                elseif ($ln -match '"E"\s*:\s*"AutoFogEvent"') {
                    $eCnt = ""; $eNm = ""
                    if ($ln -match '"2"\s*:\s*"([^"]*)"') { $eNm = $matches[1] }
                    if ($ln -match '"3"\s*:\s*"(\d+)"') { $eCnt = $matches[1] }
                    $lastAction = if ($eCnt) { (U "\u0110\u00e3 nh\u1eadn qu\u00e0 Event (#") + $eCnt + "): " + $eNm } else { U "\u0110\u00e3 nh\u1eadn qu\u00e0 Regular Events" }
                }
                elseif ($ln -match '"E"\s*:\s*"AutoFogAlliance"') {
                    $alAct = ""
                    if ($ln -match '"1"\s*:\s*"([^"]*)"') { $alAct = $matches[1] }
                    switch -Wildcard ($alAct) {
                        "HELP"        { $lastAction = U "\u0110\u00e3 tr\u1ee3 gi\u00fap Li\u00ean minh" }
                        "TECH_DONATE" { $lastAction = U "\u0110\u00e3 t\u1eb7ng C\u00f4ng ngh\u1ec7 LM" }
                        default       { $lastAction = U "\u0110\u00e3 nh\u1eadn qu\u00e0 Li\u00ean minh" }
                    }
                }
                elseif ($ln -match '"E"\s*:\s*"AutoFogTut"') {
                    $tAct = ""; $tNm = ""
                    if ($ln -match '"1"\s*:\s*"([^"]*)"') { $tAct = $matches[1] }
                    if ($ln -match '"2"\s*:\s*"([^"]*)"') { $tNm  = $matches[1] }
                    if ($tAct -eq "EXIT_RIFT") {
                        $report.TutorialState = (U "\u0110\u00e3 tho\u00e1t m\u00e0n Khe N\u1ee9t (#") + $tNm + ")"
                    } elseif ($tAct -eq "AUTO_CHOOSE_CIV") {
                        $cIdVal = 0
                        [void][int]::TryParse($tNm, [ref]$cIdVal)
                        $civLabel = if ($cIdVal -gt 0) { Get-RoKCivilizationName $cIdVal } else { $tNm }
                        $lastAction = (U "T\u1ef1 ch\u1ecdn V\u0103n minh: ") + $civLabel
                        $report.TutorialState = (U "\u0110ang t\u1ea1o nh\u00e2n v\u1eadt (") + $civLabel + ")"
                    } elseif ($tAct -eq "SKIP_CG_VIDEO") {
                        $lastAction = U "B\u1ecf qua Video T\u00e2n th\u1ee7"
                        $report.TutorialState = U "V\u00e0o Th\u00e0nh l\u1ea7n \u0111\u1ea7u..."
                    } elseif ($tNm) {
                        $report.TutorialState = (U "\u0110\u00e3 b\u1ecf qua H\u01b0\u1edbng d\u1eabn (") + $tNm + ")"
                    } else {
                        $report.TutorialState = U "\u0110\u00e3 g\u1ee1 k\u1eb9t H\u01b0\u1edbng d\u1eabn"
                    }
                }
                elseif ($ln -match '"E"\s*:\s*"SendTroopConfirm"') { $lastAction = U "\u0110ang \u0111i\u1ec1u qu\u00e2n" }
                elseif ($ln -match '"E"\s*:\s*"OnMissionBarClick"'){ $lastAction = U "L\u00e0m nhi\u1ec7m v\u1ee5" }
                elseif ($ln -match '"justFinishStepIndex"\s*:\s*(\d+)\s*,\s*"finishTutorial"\s*:\s*(true|false)') {
                    $stepNum = $matches[1]
                    $isDone  = ($matches[2] -eq "true")
                    $report.TutorialState = if ($isDone) { (U "\u0110\u00e3 xong T\u00e2n th\u1ee7 (B\u01b0\u1edbc ") + $stepNum + ")" } else { (U "\u0110ang h\u01b0\u1edbng d\u1eabn (B\u01b0\u1edbc ") + $stepNum + ")" }
                }
                elseif ($ln -match '"E"\s*:\s*"MemoryUse"' -and $ln -match '"1"\s*:\s*"([0-9\.]+)"') {
                    $report.LuaMemoryKB = $matches[1] + " KB"
                }
            }
            if ($lastAction) { $report.LastGameAction = $lastAction }
            if ($latestRssSnap) {
                $shouldWriteMainSnap = $false
                $spLockSnap1 = $false
                try {
                    [System.Threading.Monitor]::Enter($script:SaveParserLock, [ref]$spLockSnap1)
                    if ($script:LastWrittenSnapByBox[$accName] -ne $latestRssSnap) {
                        $script:LastWrittenSnapByBox[$accName] = $latestRssSnap
                        $shouldWriteMainSnap = $true
                    }
                } finally {
                    if ($spLockSnap1) { [System.Threading.Monitor]::Exit($script:SaveParserLock) }
                }
                if ($shouldWriteMainSnap) {
                    try { [System.IO.File]::WriteAllText($snapFile, $latestRssSnap, [System.Text.Encoding]::UTF8) } catch {}
                }
            }
            foreach ($rKey in @($latestRssSnapByRole.Keys)) {
                $rkCache = "${accName}_${rKey}"
                $rSnapVal = $latestRssSnapByRole[$rKey]
                $shouldWriteRoleSnap = $false
                $spLockSnap2 = $false
                try {
                    [System.Threading.Monitor]::Enter($script:SaveParserLock, [ref]$spLockSnap2)
                    if ($script:LastWrittenSnapByBox[$rkCache] -ne $rSnapVal) {
                        $script:LastWrittenSnapByBox[$rkCache] = $rSnapVal
                        $shouldWriteRoleSnap = $true
                    }
                } finally {
                    if ($spLockSnap2) { [System.Threading.Monitor]::Exit($script:SaveParserLock) }
                }
                if ($shouldWriteRoleSnap) {
                    $rSnapPath = Join-Path $saveDir ("rok_char_snapshot_" + $rKey + ".txt")
                    try { [System.IO.File]::WriteAllText($rSnapPath, $rSnapVal, [System.Text.Encoding]::UTF8) } catch {}
                }
            }
        } catch {}
    }

    $doneUtc = [DateTime]::UtcNow
    $spLockEnd = $false
    try {
        [System.Threading.Monitor]::Enter($script:SaveParserLock, [ref]$spLockEnd)
        if (-not $useStaticCache) {
            $stCopy = @{}
            foreach ($k in @($report.Keys)) { $stCopy[$k] = $report[$k] }
            $stCopy["Characters"] = Copy-RoKReportCharactersArray $report.Characters
            $stCopy["OwnedRolesByUid"] = Copy-RoKOwnedRolesMap $report.OwnedRolesByUid
            $stRoleMap = @{}
            foreach ($rk in @($roleServerMap.Keys)) { $stRoleMap[$rk] = $roleServerMap[$rk] }
            $stCopy["RoleServerMap"] = $stRoleMap
            $script:BoxStaticCache[$accName] = @{
                StaticStamp = $staticStamp
                CachedAt    = $doneUtc
                Data        = $stCopy
            }
        }

        $script:BoxReportCache[$accName] = @{
            FastStamp = $fastStamp
            CachedAt  = $doneUtc
            CheckedAt = $doneUtc
            Report    = $report
        }
    } finally {
        if ($spLockEnd) { [System.Threading.Monitor]::Exit($script:SaveParserLock) }
    }

    return $report
}

function Get-RealBoxSaveReportSnapshot([string]$accName, [string]$accDir, [bool]$forceRefresh = $false) {
    $rep = Get-RealBoxSaveReport $accName $accDir $forceRefresh
    if (-not ($rep -is [System.Collections.IDictionary])) { return $rep }
    $copy = @{}
    foreach ($k in @($rep.Keys)) {
        $copy[$k] = $rep[$k]
    }
    if ($rep.ContainsKey("Characters")) {
        $copy["Characters"] = Copy-RoKReportCharactersArray $rep["Characters"]
    }
    if ($rep.ContainsKey("OwnedRolesByUid")) {
        $copy["OwnedRolesByUid"] = Copy-RoKOwnedRolesMap $rep["OwnedRolesByUid"]
    }
    return $copy
}

