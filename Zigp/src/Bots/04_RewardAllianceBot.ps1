# ==============================================================================
# BOTS 04: 100% BACKGROUND AUTO FREE REWARDS (QUESTS/VIP) & AUTO ALLIANCE
# ==============================================================================
$script:GiftConfigFile = Join-Path $ConfigRoot "gift_config.json"
$script:GiftConfig = @{
    Enabled    = $true
    ClaimMain  = $true
    ClaimSide  = $true
    ClaimDaily = $true
    ClaimVip   = $true
}
$script:GiftBoxState = @{}

function Load-GiftConfigFromDisk {
    if (-not (Test-Path $script:GiftConfigFile)) { return }
    try {
        $raw = [System.IO.File]::ReadAllText($script:GiftConfigFile, [System.Text.Encoding]::UTF8)
        $obj = $raw | ConvertFrom-Json
        if ($null -eq $obj) { return }
        $script:GiftConfig.Enabled = if ($null -ne $obj.Enabled) { [bool]$obj.Enabled } else { $true }
        if ($null -ne $obj.ClaimMain -or $null -ne $obj.ClaimSide) {
            if ($null -ne $obj.ClaimMain)  { $script:GiftConfig.ClaimMain  = [bool]$obj.ClaimMain }
            if ($null -ne $obj.ClaimSide)  { $script:GiftConfig.ClaimSide  = [bool]$obj.ClaimSide }
            if ($null -ne $obj.ClaimDaily) { $script:GiftConfig.ClaimDaily = [bool]$obj.ClaimDaily }
            if ($null -ne $obj.ClaimVip)   {
                $script:GiftConfig.ClaimVip = [bool]$obj.ClaimVip
            } else {
                $script:GiftConfig.ClaimVip = $true
                Save-GiftConfigToDisk
            }
        } else {
            if ($null -ne $obj.ClaimQuests) {
                $script:GiftConfig.ClaimMain = [bool]$obj.ClaimQuests
                $script:GiftConfig.ClaimSide = [bool]$obj.ClaimQuests
            }
            if ($null -ne $obj.ClaimDaily) { $script:GiftConfig.ClaimDaily = [bool]$obj.ClaimDaily }
            if ($null -ne $obj.ClaimVip)   { $script:GiftConfig.ClaimVip   = [bool]$obj.ClaimVip }
            Save-GiftConfigToDisk
        }
    } catch {}
}

function Save-GiftConfigToDisk {
    try {
        $dir = Split-Path -Parent $script:GiftConfigFile
        if (-not (Test-Path $dir)) { [void](New-Item -ItemType Directory -Path $dir -Force) }
        $payload = [ordered]@{
            Enabled    = if ($null -ne $script:GiftConfig.Enabled) { [bool]$script:GiftConfig.Enabled } else { $true }
            ClaimMain  = [bool]$script:GiftConfig.ClaimMain
            ClaimSide  = [bool]$script:GiftConfig.ClaimSide
            ClaimDaily = [bool]$script:GiftConfig.ClaimDaily
            ClaimVip   = [bool]$script:GiftConfig.ClaimVip
        }
        $json = $payload | ConvertTo-Json -Depth 3
        [System.IO.File]::WriteAllText($script:GiftConfigFile, $json, [System.Text.Encoding]::UTF8)
    } catch {}
}

Load-GiftConfigFromDisk

function Get-GiftConfigSummaryText {
    $parts = @()
    if ($script:GiftConfig.ClaimMain)  { $parts += (U "NV Ch\u00ednh") }
    if ($script:GiftConfig.ClaimSide)  { $parts += (U "NV Ph\u1ee5") }
    if ($script:GiftConfig.ClaimDaily) { $parts += (U "NV H\u1eb1ng ng\u00e0y") }
    if ($script:GiftConfig.ClaimVip)   { $parts += (U "R\u01b0\u01a1ng VIP") }
    if ($parts.Count -eq 4) {
        return (U "NV Ch\u00ednh | NV Ph\u1ee5 | NV H\u1eb1ng ng\u00e0y | R\u01b0\u01a1ng VIP")
    } elseif ($parts.Count -gt 0) {
        return ($parts -join " | ")
    }
    return (U "Ch\u01b0a ch\u1ecdn m\u1ee5c nh\u1eadn qu\u00e0")
}

function Format-GiftActionItem([string]$catTag, [string]$rawDesc) {
    $label = switch ($catTag) {
        "QUEST_MAIN"         { U "Qu\u00e0 Nhi\u1ec7m v\u1ee5 Ch\u00ednh" }
        "QUEST_CHAPTER_TASK" { U "Qu\u00e0 Nhi\u1ec7m v\u1ee5 Ch\u01b0\u01a1ng" }
        "QUEST_CHAPTER_BOX"  { U "R\u01b0\u01a1ng Ho\u00e0n th\u00e0nh Ch\u01b0\u01a1ng" }
        "QUEST_SIDE"         { U "Qu\u00e0 Nhi\u1ec7m v\u1ee5 Ph\u1ee5" }
        "DAILY_QUEST"        { U "Qu\u00e0 Nhi\u1ec7m v\u1ee5 H\u1eb1ng ng\u00e0y" }
        "DAILY_CHEST"        { U "R\u01b0\u01a1ng n\u0103ng \u0111\u1ed9ng H\u1eb1ng ng\u00e0y" }
        "VIP_POINT"          { U "R\u01b0\u01a1ng \u0111i\u1ec3m VIP" }
        "VIP_BOX"            { U "R\u01b0\u01a1ng VIP m\u1ed7i ng\u00e0y" }
        default              { U "Qu\u00e0 Nhi\u1ec7m v\u1ee5 / VIP" }
    }
    if ($rawDesc) { return "$label ($rawDesc)" }
    return $label
}

function Format-GiftStatusSummary($sv) {
    if (-not $sv -or ($sv.GiftTotal -le 0 -and $sv.GiftClaimCnt -le 0)) {
        return "--"
    }
    $tot = [Math]::Max([int]$sv.GiftTotal, [int]$sv.GiftClaimCnt)
    $bParts = @()
    if ($sv.GiftC1 -gt 0) { $bParts += ((U "Ch\u00ednh:") + $sv.GiftC1) }
    if ($sv.GiftC2 -gt 0) { $bParts += ((U "Ph\u1ee5:") + $sv.GiftC2) }
    if ($sv.GiftC3 -gt 0) { $bParts += ((U "Ng\u00e0y:") + $sv.GiftC3) }
    if ($sv.GiftC4 -gt 0) { $bParts += ("VIP:" + $sv.GiftC4) }
    $detail = if ($bParts.Count -gt 0) { " (" + ($bParts -join " | ") + ")" } elseif ($sv.LastGiftDesc) { " (" + $sv.LastGiftDesc + ")" } else { "" }
    return ((U "\u0110\u00e3 nh\u1eadn ") + $tot + (U " m\u00f3n") + $detail)
}

function Invoke-AutoGiftStepForBox([string]$accName, [bool]$forceImmediate = $false) {
    if ((Get-Command Test-IsBoxPureManualMode -ErrorAction SilentlyContinue) -and (Test-IsBoxPureManualMode $accName)) { return }
    $running = Get-RunningAccountProcesses
    if (-not $running.ContainsKey($accName)) {
        if ($forceImmediate) {
            Write-AppLog $accName (U "[T\u1ef1 Nh\u1eadn Qu\u00e0 Mi\u1ec5n Ph\u00ed] Box ch\u01b0a m\u1edf Game. H\u00e3y b\u1ea5m [\u25b6 B\u1eaft \u0111\u1ea7u Ch\u1ea1y] tr\u01b0\u1edbc!")
        }
        return
    }

    [void](Enable-BoxDirectAutoGiftSave $accName)
    $sv = Get-BoxScoutSaveState $accName
    $curTot = [Math]::Max([int]$sv.GiftTotal, [int]$sv.GiftClaimCnt)

    if (-not $script:GiftBoxState.ContainsKey($accName)) {
        $script:GiftBoxState[$accName] = @{
            LastTotal     = $curTot
            SessionClaims = $curTot
            AnnouncedGift = $false
        }
    }
    $gst = $script:GiftBoxState[$accName]

    if ($curTot -lt $gst.LastTotal) { $gst.LastTotal = 0 }

    $cfgSum = Get-GiftConfigSummaryText
    if ($forceImmediate -or (-not $gst.AnnouncedGift)) {
        $gst.AnnouncedGift = $true
        $stTxt = if ($curTot -gt 0) { " | " + (Format-GiftStatusSummary $sv) } else { U " | \u0110ang qu\u00e9t qu\u00e0 mi\u1ec5n ph\u00ed h\u1ee3p l\u1ec7..." }
        Write-AppLog $accName ((U "[T\u1ef1 Nh\u1eadn Qu\u00e0 Mi\u1ec5n Ph\u00ed] [") + $cfgSum + (U "] Ch\u1ea1y ng\u1ea7m 100% (0 t\u1ed1n Gem)") + $stTxt)
    }

    if ($curTot -gt $gst.LastTotal) {
        $delta = $curTot - $gst.LastTotal
        $gst.SessionClaims += $delta
        $gst.LastTotal      = $curTot
        $itemStr = Format-GiftActionItem $sv.LastGiftCat $sv.LastGiftDesc
        $sumStr  = Format-GiftStatusSummary $sv
        if ($delta -gt 1) {
            Write-AppLog $accName ((U "[T\u1ef1 Nh\u1eadn Qu\u00e0 Mi\u1ec5n Ph\u00ed] V\u1eeba nh\u1eadn +") + $delta + (U " ph\u1ea7n qu\u00e0 (M\u1edbi nh\u1ea5t: ") + $itemStr + ") | " + $sumStr)
        } else {
            Write-AppLog $accName ((U "[T\u1ef1 Nh\u1eadn Qu\u00e0 Mi\u1ec5n Ph\u00ed] \u0110\u00e3 nh\u1eadn (#") + $gst.SessionClaims + "): " + $itemStr + " | " + $sumStr)
        }
    }
}

# ==============================================================================
# AUTO LIEN MINH (TRO GIUP / TANG CONG NGHE / NHAN QUA LIEN MINH)
# ==============================================================================
$script:AllianceConfigFile = Join-Path $ConfigRoot "alliance_config.json"
$script:AllianceConfig = @{
    AutoHelp       = $true
    AutoDonateTech = $true
    AutoClaimGifts = $true
}

function Load-AllianceConfigFromDisk {
    try {
        if (-not (Test-Path $script:AllianceConfigFile)) { return }
        $raw = [System.IO.File]::ReadAllText($script:AllianceConfigFile, [System.Text.Encoding]::UTF8)
        if (-not $raw) { return }
        $obj = $raw | ConvertFrom-Json
        if ($null -eq $obj) { return }
        if ($null -ne $obj.AutoHelp)       { $script:AllianceConfig.AutoHelp       = [bool]$obj.AutoHelp }
        if ($null -ne $obj.AutoDonateTech) { $script:AllianceConfig.AutoDonateTech = [bool]$obj.AutoDonateTech }
        if ($null -ne $obj.AutoClaimGifts) { $script:AllianceConfig.AutoClaimGifts = [bool]$obj.AutoClaimGifts }
    } catch {}
}

function Save-AllianceConfigToDisk {
    try {
        $dir = Split-Path -Parent $script:AllianceConfigFile
        if (-not (Test-Path $dir)) { [void](New-Item -ItemType Directory -Path $dir -Force) }
        $payload = [ordered]@{
            AutoHelp       = [bool]$script:AllianceConfig.AutoHelp
            AutoDonateTech = [bool]$script:AllianceConfig.AutoDonateTech
            AutoClaimGifts = [bool]$script:AllianceConfig.AutoClaimGifts
        }
        $json = $payload | ConvertTo-Json -Depth 3
        [System.IO.File]::WriteAllText($script:AllianceConfigFile, $json, (New-Object System.Text.UTF8Encoding($false)))
    } catch {}
}

Load-AllianceConfigFromDisk

$script:AllianceBoxState = @{}

function Get-AllianceConfigSummaryText {
    $parts = @()
    if ($script:AllianceConfig.AutoHelp)       { $parts += (U "Tr\u1ee3 gi\u00fap") }
    if ($script:AllianceConfig.AutoDonateTech) { $parts += (U "T\u1eb7ng CN") }
    if ($script:AllianceConfig.AutoClaimGifts) { $parts += (U "Nh\u1eadn qu\u00e0") }
    if ($parts.Count -eq 0) { return (U "Ch\u01b0a b\u1eadt m\u1ee5c n\u00e0o") }
    return ($parts -join " + ")
}

function Format-AllianceStatusSummary($sv) {
    if (-not $sv) { return "--" }
    if ($sv.AlliState -eq "NO_ALLIANCE") {
        return (U "Ch\u01b0a v\u00e0o LM")
    }
    if ($sv.AlliHelpCnt -gt 0 -or $sv.AlliTechCnt -gt 0 -or $sv.AlliGiftCnt -gt 0) {
        return ((U "Tr\u1ee3 gi\u00fap:") + $sv.AlliHelpCnt + (U " | CN:") + $sv.AlliTechCnt + (U " | Qu\u00e0:") + $sv.AlliGiftCnt)
    }
    if ($sv.AlliState -in @("IDLE", "ACTIVE")) {
        return (U "\u0110ang tr\u1ef1c LM")
    }
    return "--"
}

function Invoke-AutoAllianceStepForBox([string]$accName, [bool]$forceImmediate = $false) {
    if ((Get-Command Test-IsBoxPureManualMode -ErrorAction SilentlyContinue) -and (Test-IsBoxPureManualMode $accName)) { return }
    $running = Get-RunningAccountProcesses
    if (-not $running.ContainsKey($accName)) {
        if ($forceImmediate) {
            Write-AppLog $accName (U "[Auto Li\u00ean Minh] Box ch\u01b0a m\u1edf Game. H\u00e3y b\u1ea5m [\u25b6 B\u1eaft \u0111\u1ea7u Ch\u1ea1y] tr\u01b0\u1edbc!")
        }
        return
    }

    [void](Enable-BoxDirectAutoAllianceSave $accName)
    $sv = Get-BoxScoutSaveState $accName

    if (-not $script:AllianceBoxState.ContainsKey($accName)) {
        $script:AllianceBoxState[$accName] = @{
            LastActionCnt = $sv.AlliActionCnt
            TotalActs     = $sv.AlliActionCnt
            Announced     = $false
        }
    }
    $ast = $script:AllianceBoxState[$accName]
    if ($sv.AlliActionCnt -lt $ast.LastActionCnt) { $ast.LastActionCnt = 0 }

    if ($forceImmediate -or (-not $ast.Announced)) {
        $ast.Announced = $true
        $sumTxt = Get-AllianceConfigSummaryText
        Write-AppLog $accName ((U "[Auto Li\u00ean Minh] [") + $sumTxt + (U "] Ch\u1ea1y ng\u1ea7m 100% (0 Gem)"))
    }

    if ($sv.AlliActionCnt -gt $ast.LastActionCnt) {
        $delta = $sv.AlliActionCnt - $ast.LastActionCnt
        $ast.TotalActs     += $delta
        $ast.LastActionCnt  = $sv.AlliActionCnt
        $actVn = switch ($sv.LastAlliCat) {
            "HELP"          { U "\u0110\u00e3 tr\u1ee3 gi\u00fap \u0111\u1ed3ng \u0111\u1ed9i Li\u00ean minh" }
            "TECH_DONATE"   { U "\u0110\u00e3 t\u1eb7ng C\u00f4ng ngh\u1ec7 Li\u00ean minh (T\u00e0i nguy\u00ean)" }
            "GIFT_NORMAL"   { U "\u0110\u00e3 nh\u1eadn R\u01b0\u01a1ng Qu\u00e0 Li\u00ean minh" }
            "GIFT_TREASURE" { U "\u0110\u00e3 nh\u1eadn Kho b\u00e1u Pha l\u00ea Li\u00ean minh" }
            "GIFT_BIG"      { U "\u0110\u00e3 m\u1edf Qu\u00e0 L\u1edbn Li\u00ean minh" }
            "ALLIANCE_RSS"  { U "\u0110\u00e3 thu ho\u1ea1ch T\u00e0i nguy\u00ean L\u00e3nh th\u1ed5 Li\u00ean minh" }
            default         { $sv.LastAlliDesc }
        }
        Write-AppLog $accName ((U "[Auto Li\u00ean Minh] (#") + $ast.TotalActs + ") " + $actVn)
    }
}

# ==============================================================================
# AUTO EVENT (REGULAR EVENTS / CLAIM COMMANDERS / ALL REGULAR EVENT REWARDS)
# ==============================================================================
$script:EventBoxState = @{}

function Format-EventStatusSummary($sv) {
    if (-not $sv) { return "--" }
    $tot = [Math]::Max([int]$sv.EventTotal, [int]$sv.EventClaimCnt)
    if ($tot -gt 0) {
        $det = if ($sv.LastEventDesc -and $sv.LastEventDesc -ne "IDLE") { " (" + $sv.LastEventDesc + ")" } else { "" }
        return ((U "\u0110\u00e3 nh\u1eadn ") + $tot + (U " qu\u00e0 Event") + $det)
    }
    if ($sv.EventRegularCnt -gt 0) {
        return ((U "\u0110ang qu\u00e9t ") + $sv.EventRegularCnt + " Regular Events")
    }
    return "--"
}

function Invoke-AutoEventStepForBox([string]$accName, [bool]$forceImmediate = $false) {
    if ((Get-Command Test-IsBoxPureManualMode -ErrorAction SilentlyContinue) -and (Test-IsBoxPureManualMode $accName)) { return }
    $running = Get-RunningAccountProcesses
    if (-not $running.ContainsKey($accName)) {
        if ($forceImmediate) {
            Write-AppLog $accName (U "[Event - Nh\u1eadn qu\u00e0] Box ch\u01b0a m\u1edf Game. H\u00e3y b\u1ea5m [\u25b6 B\u1eaft \u0111\u1ea7u Ch\u1ea1y] tr\u01b0\u1edbc!")
        }
        return
    }

    [void](Enable-BoxDirectAutoEventSave $accName)
    $sv = Get-BoxScoutSaveState $accName
    $curTot = [Math]::Max([int]$sv.EventTotal, [int]$sv.EventClaimCnt)

    if (-not $script:EventBoxState.ContainsKey($accName)) {
        $script:EventBoxState[$accName] = @{
            LastTotal     = $curTot
            SessionClaims = $curTot
            Announced     = $false
        }
    }
    $est = $script:EventBoxState[$accName]
    if ($curTot -lt $est.LastTotal) { $est.LastTotal = 0 }

    if ($forceImmediate -or (-not $est.Announced)) {
        $est.Announced = $true
        $stTxt = if ($curTot -gt 0) { " | " + (Format-EventStatusSummary $sv) } else { U " | \u0110ang qu\u00e9t Regular Events & Claim Commanders..." }
        Write-AppLog $accName ((U "[Event - Nh\u1eadn qu\u00e0] Ch\u1ea1y ng\u1ea7m 100% (T\u1ef1 nh\u1eadn to\u00e0n b\u1ed9 Regular Events - 0 Gem)") + $stTxt)
    }

    if ($curTot -gt $est.LastTotal) {
        $delta = $curTot - $est.LastTotal
        $est.SessionClaims += $delta
        $est.LastTotal      = $curTot
        $evDesc = if ($sv.LastEventDesc -and $sv.LastEventDesc -ne "IDLE") { $sv.LastEventDesc } else { "Regular Events" }
        Write-AppLog $accName ((U "[Event - Nh\u1eadn qu\u00e0] \u0110\u00e3 nh\u1eadn (#") + $est.SessionClaims + "): " + $evDesc + " | " + (Format-EventStatusSummary $sv))
    }
}

# ==============================================================================
# LIEN MINH: TU DONG TAO LIEN MINH (BOX LAU NHAT) & MOI / GIA NHAP CUNG SERVER
# ==============================================================================
$script:ClanConfigFile = Join-Path $ConfigRoot "clan_config.json"
$script:ClanConfig = @{
    NamePrefix  = "Zigp Clan"
    AbbrPrefix  = "ZP"
    Desc        = "Auto Alliance"
    AutoCreate  = $true
    AutoInvite  = $true
    AutoAccept  = $true
    ServerClans = @{}
}
$script:ClanBoxState = @{}
$script:LastClanGroupScanUtc = [DateTime]::MinValue
$script:CachedClanGroups = @{}

function Load-ClanConfigFromDisk {
    try {
        if (-not (Test-Path $script:ClanConfigFile)) { return }
        $raw = [System.IO.File]::ReadAllText($script:ClanConfigFile, [System.Text.Encoding]::UTF8)
        if (-not $raw) { return }
        $obj = $raw | ConvertFrom-Json
        if ($null -eq $obj) { return }
        if ($obj.NamePrefix)              { $script:ClanConfig.NamePrefix = [string]$obj.NamePrefix }
        if ($obj.AbbrPrefix)              { $script:ClanConfig.AbbrPrefix = [string]$obj.AbbrPrefix }
        if ($null -ne $obj.Desc)          { $script:ClanConfig.Desc       = [string]$obj.Desc }
        if ($null -ne $obj.AutoCreate)    { $script:ClanConfig.AutoCreate = [bool]$obj.AutoCreate }
        if ($null -ne $obj.AutoInvite)    { $script:ClanConfig.AutoInvite = [bool]$obj.AutoInvite }
        if ($null -ne $obj.AutoAccept)    { $script:ClanConfig.AutoAccept = [bool]$obj.AutoAccept }
        $scMap = @{}
        if ($obj.ServerClans) {
            foreach ($p in $obj.ServerClans.PSObject.Properties) {
                $v = $p.Value
                if ($v) {
                    $scMap[$p.Name] = @{
                        LeaderBox  = if ($v.LeaderBox)  { [string]$v.LeaderBox } else { "" }
                        AllianceId = if ($v.AllianceId) { [long]$v.AllianceId } else { [long]0 }
                        Abbr       = if ($v.Abbr)       { [string]$v.Abbr } else { "" }
                        Name       = if ($v.Name)       { [string]$v.Name } else { "" }
                    }
                }
            }
        }
        $script:ClanConfig.ServerClans = $scMap
    } catch {}
}

function Save-ClanConfigToDisk {
    try {
        $dir = Split-Path -Parent $script:ClanConfigFile
        if (-not (Test-Path $dir)) { [void](New-Item -ItemType Directory -Path $dir -Force) }
        $scOut = [ordered]@{}
        foreach ($k in ($script:ClanConfig.ServerClans.Keys | Sort-Object)) {
            $v = $script:ClanConfig.ServerClans[$k]
            $scOut[$k] = [ordered]@{
                LeaderBox  = [string]$v.LeaderBox
                AllianceId = [long]$v.AllianceId
                Abbr       = [string]$v.Abbr
                Name       = [string]$v.Name
            }
        }
        $payload = [ordered]@{
            NamePrefix  = [string]$script:ClanConfig.NamePrefix
            AbbrPrefix  = [string]$script:ClanConfig.AbbrPrefix
            Desc        = [string]$script:ClanConfig.Desc
            AutoCreate  = [bool]$script:ClanConfig.AutoCreate
            AutoInvite  = [bool]$script:ClanConfig.AutoInvite
            AutoAccept  = [bool]$script:ClanConfig.AutoAccept
            ServerClans = $scOut
        }
        $json = $payload | ConvertTo-Json -Depth 5
        [System.IO.File]::WriteAllText($script:ClanConfigFile, $json, (New-Object System.Text.UTF8Encoding($false)))
    } catch {}
}

Load-ClanConfigFromDisk

function Get-ClanConfigSummaryText {
    $parts = @()
    if ($script:ClanConfig.AutoCreate) { $parts += (U "T\u1ea1o LM") }
    if ($script:ClanConfig.AutoInvite) { $parts += (U "M\u1eddi c\u00f9ng SV") }
    if ($script:ClanConfig.AutoAccept) { $parts += (U "T\u1ef1 v\u00e0o LM") }
    if ($parts.Count -eq 0) { return (U "Ch\u01b0a b\u1eadt m\u1ee5c n\u00e0o") }
    $tag = if ($script:ClanConfig.AbbrPrefix) { "[" + $script:ClanConfig.AbbrPrefix + "]" } else { "" }
    return (($parts -join " + ") + $(if ($tag) { " | $tag" } else { "" }))
}

function Get-BoxCreationTimestampUtc([string]$accDir) {
    $best = [DateTime]::MaxValue
    try {
        $di = New-Object System.IO.DirectoryInfo($accDir)
        if ($di.Exists -and $di.CreationTimeUtc -lt $best) { $best = $di.CreationTimeUtc }
        $saveDir = Join-Path $accDir "save"
        if ([System.IO.Directory]::Exists($saveDir)) {
            $sdi = New-Object System.IO.DirectoryInfo($saveDir)
            if ($sdi.CreationTimeUtc -lt $best) { $best = $sdi.CreationTimeUtc }
            foreach ($fn in @("LoginData.bin", "D_Info.bin", "log.txt")) {
                $fp = Join-Path $saveDir $fn
                if ([System.IO.File]::Exists($fp)) {
                    $fi = New-Object System.IO.FileInfo($fp)
                    if ($fi.CreationTimeUtc -lt $best) { $best = $fi.CreationTimeUtc }
                }
            }
        }
    } catch {}
    if ($best -eq [DateTime]::MaxValue) { return [DateTime]::UtcNow }
    return $best
}

function Normalize-ClanServerKey([string]$rawSrv) {
    if (-not $rawSrv) { return "" }
    $s = $rawSrv.Trim()
    # Strip English/Vietnamese kingdom prefixes so "Kingdom of Caersidi" == "Vuong quoc Caersidi"
    $vnPrefix = "^" + (U "V\u01b0\u01a1ng") + "\s+" + (U "qu\u1ed1c") + "\s+"
    $s = [regex]::Replace($s, $vnPrefix, "", [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
    $s = [regex]::Replace($s, '^(Kingdom\s+of\s+|Kingdom\s+|Server\s+)', "", [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
    return $s.Trim()
}

function Get-ClanServerGroups([bool]$forceRefresh = $false) {
    $now = [DateTime]::UtcNow
    if ((-not $forceRefresh) -and ($now - $script:LastClanGroupScanUtc).TotalSeconds -lt 3.0 -and $script:CachedClanGroups.Count -gt 0) {
        return $script:CachedClanGroups
    }

    $groups = @{}
    $configChanged = $false
    $dirPaths = if ($AccountsRoot -and [System.IO.Directory]::Exists($AccountsRoot)) {
        try { [System.IO.Directory]::GetDirectories($AccountsRoot) } catch { @() }
    } else { @() }
    foreach ($dirPath in $dirPaths) {
        $acc = [System.IO.Path]::GetFileName($dirPath)
        $rep = Get-RealBoxSaveReport $acc $dirPath $false
        $sv  = Get-BoxScoutSaveState $acc
        $srv = ""
        $roleId = [long]0
        $allyName = ""
        if ($rep) {
            if ($rep.ActiveRoleId -match '^\d+$') { $roleId = [long]$rep.ActiveRoleId }
            if ($rep.Server) { $srv = ([string]$rep.Server).Trim() }
            if ($rep.AllianceName) { $allyName = ([string]$rep.AllianceName).Trim() }
            if ($rep.Characters -and $rep.Characters.Count -gt 0) {
                $activeChar = $null
                foreach ($c in $rep.Characters) {
                    if ([string]$c.RoleId -eq [string]$rep.ActiveRoleId) { $activeChar = $c; break }
                }
                if (-not $activeChar) { $activeChar = $rep.Characters[0] }
                if (-not $srv -and $activeChar.Server) { $srv = ([string]$activeChar.Server).Trim() }
                if ($roleId -le 0 -and $activeChar.RoleId -match '^\d+$') { $roleId = [long]$activeChar.RoleId }
                if (-not $allyName -and $activeChar.AllianceName) { $allyName = ([string]$activeChar.AllianceName).Trim() }
            }
        }
        if (-not $srv -or $srv -eq "--" -or $srv -eq "?") { continue }
        $srvKey = Normalize-ClanServerKey $srv
        if (-not $srvKey) { continue }
        if (-not $groups.ContainsKey($srvKey)) { $groups[$srvKey] = @() }
        $boxNum = if ($acc -match '(\d+)$') { [int]$matches[1] } else { 99999 }
        $createdUtc = Get-BoxCreationTimestampUtc $dirPath
        $groups[$srvKey] += @{
            BoxName    = $acc
            BoxNum     = $boxNum
            Server     = $srvKey
            RoleId     = $roleId
            CreatedUtc = $createdUtc
            AllyName   = $allyName
            ClanAid    = if ($sv -and $sv.ClanAid) { [long]$sv.ClanAid } else { [long]0 }
            ClanAbbr   = if ($sv -and $sv.ClanAbbr) { [string]$sv.ClanAbbr } else { "" }
            ClanName   = if ($sv -and $sv.ClanName) { [string]$sv.ClanName } else { "" }
            ClanState  = if ($sv -and $sv.ClanState) { [string]$sv.ClanState } else { "" }
        }
    }

    $result = @{}
    foreach ($srv in $groups.Keys) {
        # Sort by oldest created box first, then smallest RoleId (oldest char), then Box number
        $sorted = @($groups[$srv] | Sort-Object `
            @{ Expression = { $_.CreatedUtc }; Ascending = $true }, `
            @{ Expression = { if ($_.RoleId -gt 0) { $_.RoleId } else { [long]::MaxValue } }; Ascending = $true }, `
            @{ Expression = { $_.BoxNum }; Ascending = $true })

        $saved = if ($script:ClanConfig.ServerClans.ContainsKey($srv)) { $script:ClanConfig.ServerClans[$srv] } else { $null }
        $leaderBox = ""
        $aid       = [long]0
        $abbr      = ""
        $cname     = ""
        if ($saved) {
            $leaderBox = [string]$saved.LeaderBox
            $aid       = [long]$saved.AllianceId
            $abbr      = [string]$saved.Abbr
            $cname     = [string]$saved.Name
        }

        # Verify leaderBox still exists in this server; otherwise pick the OLDEST box automatically
        $leaderObj = $null
        if ($leaderBox) {
            foreach ($b in $sorted) {
                if ($b.BoxName -eq $leaderBox) { $leaderObj = $b; break }
            }
        }
        if ($null -eq $leaderObj) {
            $leaderObj = $sorted[0]
            $leaderBox = $leaderObj.BoxName
            $configChanged = $true
        }

        # Propagate live AllianceId discovered from Leader box
        if ($leaderObj.ClanAid -gt 0 -and $leaderObj.ClanAid -ne $aid) {
            $aid = [long]$leaderObj.ClanAid
            if ($leaderObj.ClanAbbr) { $abbr = $leaderObj.ClanAbbr }
            if ($leaderObj.ClanName) { $cname = $leaderObj.ClanName }
            $configChanged = $true
        }

        $script:ClanConfig.ServerClans[$srv] = @{
            LeaderBox  = $leaderBox
            AllianceId = $aid
            Abbr       = $abbr
            Name       = $cname
        }

        $invPids = @()
        $joinedCnt = 0
        foreach ($b in $sorted) {
            if ($b.ClanAid -gt 0 -or $b.AllyName) { $joinedCnt++ }
            if ($b.BoxName -ne $leaderBox -and $b.RoleId -gt 0) {
                $invPids += ([string]$b.RoleId)
            }
        }

        $result[$srv] = @{
            Server        = $srv
            LeaderBox     = $leaderBox
            LeaderRoleId  = $leaderObj.RoleId
            LeaderCreated = $leaderObj.CreatedUtc
            AllianceId    = $aid
            Abbr          = $abbr
            Name          = $cname
            Boxes         = $sorted
            JoinedCount   = $joinedCnt
            InvitePidsCsv = ($invPids -join ",")
        }
    }

    if ($configChanged) { Save-ClanConfigToDisk }
    $script:CachedClanGroups = $result
    $script:LastClanGroupScanUtc = $now
    return $result
}

function Invoke-AutoClanStepForBox([string]$accName, [bool]$forceImmediate = $false) {
    if ((Get-Command Test-IsBoxPureManualMode -ErrorAction SilentlyContinue) -and (Test-IsBoxPureManualMode $accName)) { return }
    $running = Get-RunningAccountProcesses
    if (-not $running.ContainsKey($accName)) {
        if ($forceImmediate) {
            Write-AppLog $accName (U "[Li\u00ean Minh] Box ch\u01b0a m\u1edf Game. H\u00e3y b\u1ea5m [\u25b6 B\u1eaft \u0111\u1ea7u Ch\u1ea1y] tr\u01b0\u1edbc!")
        }
        return
    }

    $groups = Get-ClanServerGroups $forceImmediate
    $myGrp = $null
    foreach ($srv in $groups.Keys) {
        foreach ($b in $groups[$srv].Boxes) {
            if ($b.BoxName -eq $accName) { $myGrp = $groups[$srv]; break }
        }
        if ($myGrp) { break }
    }
    if (-not $myGrp) {
        if ($forceImmediate) {
            Write-AppLog $accName (U "[Li\u00ean Minh] Box ch\u01b0a x\u00e1c \u0111\u1ecbnh \u0111\u01b0\u1ee3c Server/Nh\u00e2n v\u1eadt (s\u1ebd t\u1ef1 \u0111\u1ed3ng b\u1ed9 ngay khi v\u00e0o Game).")
        }
        return
    }

    $isLeader = ($myGrp.LeaderBox -eq $accName)
    $roleStr  = if ($isLeader) { "LEADER" } else { "MEMBER" }
    $invCsv   = if ($isLeader) { $myGrp.InvitePidsCsv } else { "" }
    [void](Enable-BoxDirectAutoClanSave $accName $roleStr $myGrp.AllianceId $invCsv)

    $sv = Get-BoxScoutSaveState $accName
    if (-not $script:ClanBoxState.ContainsKey($accName)) {
        $script:ClanBoxState[$accName] = @{
            LastActionCnt = $sv.ClanActionCnt
            TotalActs     = $sv.ClanActionCnt
            Announced     = $false
            LastAid       = [long]$sv.ClanAid
        }
    }
    $cst = $script:ClanBoxState[$accName]
    if ($sv.ClanActionCnt -lt $cst.LastActionCnt) { $cst.LastActionCnt = 0 }

    if ($sv.ClanAid -gt 0 -and $isLeader -and $myGrp.AllianceId -ne $sv.ClanAid) {
        # Immediately refresh server groups so all same-server member boxes receive the new AllianceId!
        [void](Get-ClanServerGroups $true)
    }

    if ($forceImmediate -or (-not $cst.Announced)) {
        $cst.Announced = $true
        $roleVn = if ($isLeader) { U "Tr\u01b0\u1edfng LM (Box l\u00e2u nh\u1ea5t SV)" } else { U "Th\u00e0nh vi\u00ean (T\u1ef1 \u0111\u1ed3ng \u00fd v\u00e0o LM)" }
        $aidStr = if ($myGrp.AllianceId -gt 0) { " | LM ID: " + $myGrp.AllianceId } else { "" }
        Write-AppLog $accName ((U "[Li\u00ean Minh] [") + $myGrp.Server + "] " + $roleVn + $aidStr)
    }

    if ($sv.ClanActionCnt -gt $cst.LastActionCnt) {
        $delta = $sv.ClanActionCnt - $cst.LastActionCnt
        $cst.TotalActs     += $delta
        $cst.LastActionCnt  = $sv.ClanActionCnt
        $catVn = switch ($sv.LastClanCat) {
            "CREATE_REQ" { (U "\u0110ang g\u1eedi y\u00eau c\u1ea7u t\u1ea1o Li\u00ean minh m\u1edbi: ") + $sv.LastClanDesc }
            "CREATED"    { (U "\u0110\u00e3 t\u1ea1o Li\u00ean minh th\u00e0nh c\u00f4ng (") + $sv.LastClanDesc + (U ") -> T\u1ef1 \u0111\u1ed9ng m\u1eddi c\u00e1c Box c\u00f9ng Server!") }
            "INVITED"    { (U "\u0110\u00e3 t\u1ef1 \u0111\u1ed9ng m\u1eddi nh\u00e2n v\u1eadt c\u00f9ng Server v\u00e0o LM: ") + $sv.LastClanDesc }
            "APPROVED"   { (U "\u0110\u00e3 t\u1ef1 \u0111\u1ed9ng duy\u1ec7t \u0111\u01a1n gia nh\u1eadp LM: ") + $sv.LastClanDesc }
            "JOIN_REQ"   { (U "\u0110ang t\u1ef1 \u0111\u1ed9ng \u0111\u1ed3ng \u00fd gia nh\u1eadp Li\u00ean minh ID: ") + $sv.LastClanDesc }
            "JOINED"     { (U "\u0110\u00e3 gia nh\u1eadp Li\u00ean minh th\u00e0nh c\u00f4ng: ") + $sv.LastClanDesc }
            default      { $sv.LastClanDesc }
        }
        Write-AppLog $accName ((U "[Li\u00ean Minh] (#") + $cst.TotalActs + ") " + $catVn)
    }
}

# ==============================================================================
# AUTO USE BAG ITEMS ENGINE (RESOURCE PACKS + BUFF SCROLLS, 0 GEM, PER-TYPE)
# ==============================================================================
$script:AutoUseConfigFile = Join-Path $ConfigRoot "autouse_config.json"
$script:AutoUseConfig = @{
    Enabled         = $true
    UseChest        = $true
    UseSelectResBox = $true
    UseResPackBox   = $true
    UseResChest     = $true
    UseSilverKey    = $true
    UseGoldKey      = $true
    UseFood         = $true
    UseWood         = $true
    UseStone        = $true
    UseGold         = $true
    UseGem          = $true
    UseBuilder2     = $true
    UseVip          = $true
    BuffGather      = $true
    BuffProdFood    = $false
    BuffProdWood    = $false
    BuffProdStone   = $false
    BuffProdGold    = $false
    BuffShield      = $false
    BuffAttack      = $false
    BuffDefense     = $false
    BuffArmyCap     = $false
    BuffAntiScout   = $false
}
$script:AutoUseBoxState = @{}

function Load-AutoUseConfigFromDisk {
    if (-not (Test-Path $script:AutoUseConfigFile)) { return }
    try {
        $raw = [System.IO.File]::ReadAllText($script:AutoUseConfigFile, [System.Text.Encoding]::UTF8)
        if (-not $raw -or $raw.Trim().Length -lt 4) { return }
        $j = $raw | ConvertFrom-Json
        $script:AutoUseConfig.Enabled = if ($null -ne $j.Enabled) { [bool]$j.Enabled } else { $true }
        foreach ($k in @("Enabled","UseChest","UseSelectResBox","UseResPackBox","UseResChest","UseSilverKey","UseGoldKey","UseFood","UseWood","UseStone","UseGold","UseGem","UseBuilder2","UseVip","BuffGather","BuffProdFood","BuffProdWood","BuffProdStone","BuffProdGold","BuffShield","BuffAttack","BuffDefense","BuffArmyCap","BuffAntiScout")) {
            if ($null -ne $j.$k) { $script:AutoUseConfig[$k] = [bool]$j.$k }
        }
        # Migrate legacy autouse_config.json without UseSelectResBox / UseResPackBox from UseResChest
        if ($null -eq $j.UseSelectResBox -and $null -ne $j.UseResChest) {
            $script:AutoUseConfig.UseSelectResBox = [bool]$j.UseResChest
        }
        if ($null -eq $j.UseResPackBox -and $null -ne $j.UseResChest) {
            $script:AutoUseConfig.UseResPackBox = [bool]$j.UseResChest
        }
    } catch {}
}

function Save-AutoUseConfigToDisk {
    try {
        if (-not (Test-Path $ConfigRoot)) { [void](New-Item -ItemType Directory -Path $ConfigRoot -Force) }
        $json = $script:AutoUseConfig | ConvertTo-Json -Depth 3
        [System.IO.File]::WriteAllText($script:AutoUseConfigFile, $json, (New-Object System.Text.UTF8Encoding($false)))
    } catch {}
}

function Format-GatherBuffModeText([int]$mode) {
    switch ($mode) {
        1       { return (U "\u01afu ti\u00ean 24h -> 8h") }
        2       { return (U "Ch\u1ec9 d\u00f9ng 8h") }
        3       { return (U "Ch\u1ec9 d\u00f9ng 24h") }
        default { return (U "\u01afu ti\u00ean 8h -> 24h") }
    }
}

function Format-BuffDurationCountdown([long]$remSec) {
    if ($remSec -le 0) { return "00p" }
    $hrs  = [long][Math]::Floor($remSec / 3600.0)
    $mins = [long][Math]::Floor(($remSec % 3600) / 60.0)
    $secs = [long]($remSec % 60)
    if ($hrs -gt 0) {
        return ("{0:00}h {1:00}p" -f $hrs, $mins)
    }
    return ("{0:00}p {1:00}s" -f $mins, $secs)
}

function Get-CurrentUnixEpochSec {
    $epoch = New-Object System.DateTime(1970, 1, 1, 0, 0, 0, [System.DateTimeKind]::Utc)
    return [long][Math]::Floor(([System.DateTime]::UtcNow - $epoch).TotalSeconds)
}

if (-not $script:GatherTimerFileCache) {
    $script:GatherTimerFileCache = [hashtable]::Synchronized((New-Object System.Collections.Hashtable ([System.StringComparer]::OrdinalIgnoreCase)))
}

function Get-BoxGatherBuffLiveTimer([string]$accName, $sv = $null) {
    $nowSec = Get-CurrentUnixEpochSec
    if ($null -eq $sv -and $accName -and (Get-Command Get-BoxScoutSaveState -ErrorAction SilentlyContinue)) {
        $sv = Get-BoxScoutSaveState $accName
    }
    $state  = if ($sv -and $sv.GatherBuffState) { [string]$sv.GatherBuffState } else { "" }
    $itemId = if ($sv -and $null -ne $sv.GatherBuffItemId) { [int]$sv.GatherBuffItemId } else { 0 }
    $endSec = if ($sv -and $null -ne $sv.GatherBuffEndSec) { [long]$sv.GatherBuffEndSec } else { 0L }
    $bag8   = if ($sv -and $null -ne $sv.GatherBag8h)  { [int]$sv.GatherBag8h }  else { -1 }
    $bag24  = if ($sv -and $null -ne $sv.GatherBag24h) { [int]$sv.GatherBag24h } else { -1 }

    # Fallback: inspect persisted save\autouse_timers_<pid>.txt directly on disk (stamp-cached)
    if ($endSec -le 0 -and $accName) {
        $svDir = Join-Path $AccountsRoot "$accName\save"
        if ([System.IO.Directory]::Exists($svDir)) {
            $dirStamp = [RoKWin32]::GetDirStampFast($svDir)
            $hitGt = $null
            if ($script:GatherTimerFileCache.ContainsKey($accName)) {
                $ceGt = $script:GatherTimerFileCache[$accName]
                if ($null -ne $ceGt -and $ceGt.Stamp -eq $dirStamp) {
                    $hitGt = $ceGt
                }
            }
            if ($null -ne $hitGt) {
                $endSec = [long]$hitGt.EndSec
                if ($hitGt.ItemId -gt 0) { $itemId = [int]$hitGt.ItemId }
            } else {
                $diskEnd = 0L
                $diskIid = 0
                try {
                    $svDi = New-Object System.IO.DirectoryInfo($svDir)
                    $tmFiles = @($svDi.GetFiles("autouse_timers_*.txt") | Sort-Object LastWriteTimeUtc -Descending)
                    foreach ($tf in $tmFiles) {
                        try {
                            $lines = [System.IO.File]::ReadAllLines($tf.FullName)
                            foreach ($ln in $lines) {
                                if ($ln -match '^B_GATHER=(\d+)\|(\d+)\|(\d+)$') {
                                    $candEnd = [long]$matches[1]
                                    $candIid = [int]$matches[2]
                                    if ($candEnd -gt $diskEnd) {
                                        $diskEnd = $candEnd
                                        $diskIid = $candIid
                                    }
                                }
                            }
                        } catch {}
                        if ($diskEnd -gt 0) { break }
                    }
                } catch {}
                [System.Threading.Monitor]::Enter($script:GatherTimerFileCache.SyncRoot)
                try {
                    if (-not $script:GatherTimerFileCache.ContainsKey($accName) -and $script:GatherTimerFileCache.Count -ge 256) {
                        $script:GatherTimerFileCache.Clear()
                    }
                    $script:GatherTimerFileCache[$accName] = @{
                        Stamp  = $dirStamp
                        EndSec = $diskEnd
                        ItemId = $diskIid
                    }
                } finally {
                    [System.Threading.Monitor]::Exit($script:GatherTimerFileCache.SyncRoot)
                }
                if ($diskEnd -gt 0) {
                    $endSec = $diskEnd
                    $itemId = $diskIid
                }
            }
        }
    }

    $remSec = if ($endSec -gt $nowSec) { [long]($endSec - $nowSec) } else { 0L }
    $durTag = if ($itemId -eq 112) { "24h" } elseif ($itemId -eq 122) { "8h" } else { "+50%" }
    $bagTag = if ($bag8 -ge 0 -or $bag24 -ge 0) {
        $b8  = [Math]::Max(0, $bag8)
        $b24 = [Math]::Max(0, $bag24)
        (U " | Balo: ") + "${b8}x 8h, ${b24}x 24h"
    } else { "" }

    if ($remSec -gt 0) {
        $epoch = New-Object System.DateTime(1970, 1, 1, 0, 0, 0, [System.DateTimeKind]::Utc)
        $expLocal = $epoch.AddSeconds($endSec).ToLocalTime().ToString("HH:mm")
        $cdTxt = Format-BuffDurationCountdown $remSec
        $disp = (U "\u0110ang b\u1eadt (") + $durTag + (U "): c\u00f2n ") + $cdTxt + (U " (h\u1ebft ") + $expLocal + (U " t\u1ef1 b\u1eadt l\u1ea1i)") + $bagTag
        return @{
            IsActive    = $true
            State       = "ACTIVE"
            ItemId      = $itemId
            EndSec      = $endSec
            RemainSec   = $remSec
            Bag8h       = $bag8
            Bag24h      = $bag24
            DisplayText = $disp
        }
    }

    if ($state -eq "NO_SCROLL") {
        return @{
            IsActive    = $false
            State       = "NO_SCROLL"
            ItemId      = 0
            EndSec      = 0L
            RemainSec   = 0L
            Bag8h       = $bag8
            Bag24h      = $bag24
            DisplayText = (U "H\u1ebft b\u00f9a T\u0103ng c\u01b0\u1eddng thu th\u1eadp trong Balo") + $bagTag
        }
    }

    if ($endSec -gt 0 -and $remSec -le 0) {
        return @{
            IsActive    = $false
            State       = "EXPIRED"
            ItemId      = $itemId
            EndSec      = $endSec
            RemainSec   = 0L
            Bag8h       = $bag8
            Bag24h      = $bag24
            DisplayText = (U "\u0110\u00e3 h\u1ebft gi\u1edd -> S\u1ebd t\u1ef1 d\u00f9ng l\u1ea1i ngay") + $bagTag
        }
    }

    return @{
        IsActive    = $false
        State       = $(if ($state) { $state } else { "READY" })
        ItemId      = 0
        EndSec      = 0L
        RemainSec   = 0L
        Bag8h       = $bag8
        Bag24h      = $bag24
        DisplayText = (U "Ch\u1edd v\u00e0o Game t\u1ef1 k\u00edch ho\u1ea1t") + $bagTag
    }
}

function Get-AutoUseConfigSummaryText {
    $resCnt = 0
    foreach ($rk in @("UseFood","UseWood","UseStone","UseGold","UseGem","UseSelectResBox","UseResPackBox","UseResChest")) {
        if ($script:AutoUseConfig[$rk]) { $resCnt++ }
    }
    $buffCnt = 0
    foreach ($bk in @("BuffGather","BuffProdFood","BuffProdWood","BuffProdStone","BuffProdGold","BuffShield","BuffAttack","BuffDefense","BuffArmyCap","BuffAntiScout")) {
        if ($script:AutoUseConfig[$bk]) { $buffCnt++ }
    }
    $othCnt = 0
    foreach ($ok in @("UseChest","UseSilverKey","UseGoldKey","UseVip","UseBuilder2")) {
        if ($script:AutoUseConfig[$ok]) { $othCnt++ }
    }
    return ((U "T\u00e0i nguy\u00ean: ") + "$resCnt/8 | Buff: $buffCnt/10 | " + (U "Kh\u00e1c: ") + "$othCnt/5")
}

function Invoke-AutoUseStepForBox([string]$accName, [bool]$forceImmediate = $false) {
    if (-not $accName) { return }
    if ((Get-Command Test-IsBoxPureManualMode -ErrorAction SilentlyContinue) -and (Test-IsBoxPureManualMode $accName)) { return }
    [void](Enable-BoxDirectAutoUseSave $accName)
    $sv = Get-BoxScoutSaveState $accName
    if (-not $script:AutoUseBoxState.ContainsKey($accName)) {
        $script:AutoUseBoxState[$accName] = @{
            LastCnt   = [int]$sv.UseActionCnt
            TotalActs = [int]$sv.UseActionCnt
            Announced = $false
        }
    }
    $ust = $script:AutoUseBoxState[$accName]
    if ([int]$sv.UseActionCnt -lt $ust.LastCnt) { $ust.LastCnt = 0 }
    if ($forceImmediate -or (-not $ust.Announced)) {
        $ust.Announced = $true
        Write-AppLog $accName ((U "[Auto S\u1eed D\u1ee5ng] \u0110\u00e3 b\u1eadt (") + (Get-AutoUseConfigSummaryText) + (U ") - 0 t\u1ed1n Gem."))
    }
    if ([int]$sv.UseActionCnt -gt $ust.LastCnt) {
        $delta = [int]$sv.UseActionCnt - $ust.LastCnt
        $ust.TotalActs += $delta
        $ust.LastCnt    = [int]$sv.UseActionCnt
        Write-AppLog $accName ((U "[Auto S\u1eed D\u1ee5ng] (#") + $ust.TotalActs + ") " + $sv.LastUseDesc)
    }
}

function Get-AutoUseGiftConfigSummaryText {
    $useEn  = if ($script:AutoUseConfig -and $null -ne $script:AutoUseConfig.Enabled) { [bool]$script:AutoUseConfig.Enabled } else { $true }
    $giftEn = if ($script:GiftConfig    -and $null -ne $script:GiftConfig.Enabled)    { [bool]$script:GiftConfig.Enabled }    else { $true }
    if ((-not $useEn) -and (-not $giftEn)) { $useEn = $true }
    $parts = @()
    if ($useEn)  { $parts += ((U "S\u1eed d\u1ee5ng: ") + (Get-AutoUseConfigSummaryText)) }
    if ($giftEn) { $parts += ((U "Nh\u1eadn qu\u00e0: ") + (Get-GiftConfigSummaryText)) }
    return ($parts -join " + ")
}

function Invoke-AutoGiftUseStepForBox([string]$accName, [bool]$forceImmediate = $false) {
    if ((Get-Command Test-IsBoxPureManualMode -ErrorAction SilentlyContinue) -and (Test-IsBoxPureManualMode $accName)) { return }
    $useEn  = if ($script:AutoUseConfig -and $null -ne $script:AutoUseConfig.Enabled) { [bool]$script:AutoUseConfig.Enabled } else { $true }
    $giftEn = if ($script:GiftConfig    -and $null -ne $script:GiftConfig.Enabled)    { [bool]$script:GiftConfig.Enabled }    else { $true }
    if ((-not $useEn) -and (-not $giftEn)) { $useEn = $true }
    if ($giftEn) { Invoke-AutoGiftStepForBox $accName $forceImmediate }
    if ($useEn)  { Invoke-AutoUseStepForBox $accName $forceImmediate }
}

Load-AutoUseConfigFromDisk

# ==============================================================================
# AUTO XAY LIEN MINH (CO / PHAO DAI / BAI LIEN MINH & AUTO DAT BAI LIEN MINH)
# ==============================================================================
$script:AllianceBuildConfigPath = Join-Path $ConfigRoot "alliance_build_config.json"

function New-DefaultAllianceBuildProfile {
    return @{
        BuildFlag      = $true
        FlagTroops     = 0
        BuildFortress  = $true
        FortressTroops = 0
        BuildMine      = $true
        MineTroops     = 0
        AutoBuildMine  = $false
        MineType       = "Stone"
        TargetX        = 0
        TargetY        = 0
        UseSiegeOnly   = $true
        RadiusEnabled  = $true
        RadiusKm       = 50
        TroopSort      = "ASC"
    }
}

function Normalize-AllianceBuildProfile($src) {
    $out = New-DefaultAllianceBuildProfile
    if ($null -eq $src) { return $out }

    $isDict = ($src -is [System.Collections.IDictionary])
    $hasProp = {
        param([string]$k)
        if ($isDict) { return $src.Contains($k) }
        if ($src.PSObject -and $src.PSObject.Properties) {
            return ($null -ne $src.PSObject.Properties[$k])
        }
        return $false
    }
    $getProp = {
        param([string]$k)
        if ($isDict) { return $src[$k] }
        return $src.$k
    }
    $parseIntClamp = {
        param($rawVal, [int]$defVal, [int]$minVal, [int]$maxVal)
        $iv = $defVal
        if ($null -ne $rawVal) {
            try {
                if ($rawVal -is [double] -or $rawVal -is [float]) {
                    $dv = [double]$rawVal
                    if ([double]::IsNaN($dv) -or [double]::IsInfinity($dv)) {
                        return $defVal
                    }
                    $dv = [Math]::Round($dv)
                    if ($dv -lt [double]$minVal) { return $minVal }
                    if ($dv -gt [double]$maxVal) { return $maxVal }
                    return [int]$dv
                } elseif ($rawVal -is [int] -or $rawVal -is [long] -or $rawVal -is [decimal] -or $rawVal -is [int16] -or $rawVal -is [byte] -or $rawVal -is [uint32] -or $rawVal -is [uint64] -or $rawVal -is [sbyte] -or $rawVal -is [uint16]) {
                    $dec = [decimal]$rawVal
                    $dec = [Math]::Round($dec)
                    if ($dec -lt [decimal]$minVal) { return $minVal }
                    if ($dec -gt [decimal]$maxVal) { return $maxVal }
                    return [int]$dec
                } else {
                    $s = ([string]$rawVal).Trim()
                    if ($s) {
                        $decTmp = [decimal]0
                        $dblTmp = 0.0
                        if ([decimal]::TryParse($s, [System.Globalization.NumberStyles]::Number, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$decTmp)) {
                            $decTmp = [Math]::Round($decTmp)
                            if ($decTmp -lt [decimal]$minVal) { return $minVal }
                            if ($decTmp -gt [decimal]$maxVal) { return $maxVal }
                            return [int]$decTmp
                        } elseif ([double]::TryParse($s, [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$dblTmp)) {
                            if ([double]::IsNaN($dblTmp) -or [double]::IsInfinity($dblTmp)) {
                                return $defVal
                            }
                            $dblTmp = [Math]::Round($dblTmp)
                            if ($dblTmp -lt [double]$minVal) { return $minVal }
                            if ($dblTmp -gt [double]$maxVal) { return $maxVal }
                            return [int]$dblTmp
                        }
                    }
                }
            } catch {
                return $defVal
            }
        }
        if ($iv -lt $minVal) { $iv = $minVal }
        if ($iv -gt $maxVal) { $iv = $maxVal }
        return $iv
    }

    foreach ($bk in @("BuildFlag", "BuildFortress", "BuildMine", "AutoBuildMine", "UseSiegeOnly", "RadiusEnabled")) {
        if (& $hasProp $bk) {
            $bv = & $getProp $bk
            if ($null -ne $bv) { $out[$bk] = [bool]$bv }
        }
    }

    if (& $hasProp "FlagTroops")     { $out.FlagTroops     = & $parseIntClamp (& $getProp "FlagTroops")     0  0 1000000 }
    if (& $hasProp "FortressTroops") { $out.FortressTroops = & $parseIntClamp (& $getProp "FortressTroops") 0  0 1000000 }
    if (& $hasProp "MineTroops")     { $out.MineTroops     = & $parseIntClamp (& $getProp "MineTroops")     0  0 1000000 }
    if (& $hasProp "TargetX")        { $out.TargetX        = & $parseIntClamp (& $getProp "TargetX")        0  0 1200 }
    if (& $hasProp "TargetY")        { $out.TargetY        = & $parseIntClamp (& $getProp "TargetY")        0  0 1200 }
    if (& $hasProp "RadiusKm")       { $out.RadiusKm       = & $parseIntClamp (& $getProp "RadiusKm")       50 1 500 }

    if (& $hasProp "MineType") {
        $mtRaw = [string](& $getProp "MineType")
        if ($mtRaw) {
            switch ($mtRaw.Trim().ToLowerInvariant()) {
                "food"  { $out.MineType = "Food" }
                "wood"  { $out.MineType = "Wood" }
                "stone" { $out.MineType = "Stone" }
                "gold"  { $out.MineType = "Gold" }
                default { $out.MineType = "Stone" }
            }
        }
    }

    if (& $hasProp "TroopSort") {
        $tsRaw = [string](& $getProp "TroopSort")
        if ($tsRaw -and $tsRaw.Trim().ToUpperInvariant() -eq "DESC") {
            $out.TroopSort = "DESC"
        } else {
            $out.TroopSort = "ASC"
        }
    }

    return $out
}

function ConvertTo-OrderedAllianceBuildProfile($src) {
    $p = Normalize-AllianceBuildProfile $src
    return [ordered]@{
        BuildFlag      = [bool]$p.BuildFlag
        FlagTroops     = [int]$p.FlagTroops
        BuildFortress  = [bool]$p.BuildFortress
        FortressTroops = [int]$p.FortressTroops
        BuildMine      = [bool]$p.BuildMine
        MineTroops     = [int]$p.MineTroops
        AutoBuildMine  = [bool]$p.AutoBuildMine
        MineType       = [string]$p.MineType
        TargetX        = [int]$p.TargetX
        TargetY        = [int]$p.TargetY
        UseSiegeOnly   = [bool]$p.UseSiegeOnly
        RadiusEnabled  = [bool]$p.RadiusEnabled
        RadiusKm       = [int]$p.RadiusKm
        TroopSort      = [string]$p.TroopSort
    }
}

$script:AllianceBuildConfig = @{
    Default = (New-DefaultAllianceBuildProfile)
    Boxes   = @{}
}
$script:AllianceBuildBoxState = @{}

function Load-AllianceBuildConfigFromDisk {
    $def = New-DefaultAllianceBuildProfile
    $boxes = @{}
    try {
        if ($script:AllianceBuildConfigPath -and [System.IO.File]::Exists($script:AllianceBuildConfigPath)) {
            $raw = [System.IO.File]::ReadAllText($script:AllianceBuildConfigPath, [System.Text.Encoding]::UTF8)
            if ($raw -and $raw.Trim().Length -ge 2) {
                $obj = $raw | ConvertFrom-Json
                if ($null -ne $obj) {
                    if ($null -ne $obj.Default) {
                        $def = Normalize-AllianceBuildProfile $obj.Default
                    }
                    if ($null -ne $obj.Boxes) {
                        foreach ($p in $obj.Boxes.PSObject.Properties) {
                            $bn = [string]$p.Name
                            if ($bn -and $null -ne $p.Value) {
                                $boxes[$bn] = Normalize-AllianceBuildProfile $p.Value
                            }
                        }
                    }
                }
            }
        }
    } catch {}
    $script:AllianceBuildConfig = @{
        Default = $def
        Boxes   = $boxes
    }
}

function Save-AllianceBuildConfigToDisk {
    try {
        if (-not $script:AllianceBuildConfigPath) { return }
        $dir = Split-Path -Parent $script:AllianceBuildConfigPath
        if ($dir -and (-not [System.IO.Directory]::Exists($dir))) {
            [void](New-Item -ItemType Directory -Path $dir -Force)
        }
        $cfg = $script:AllianceBuildConfig
        $defOrdered = ConvertTo-OrderedAllianceBuildProfile $(if ($cfg) { $cfg.Default } else { $null })
        $boxesOrdered = [ordered]@{}
        if ($cfg -and $cfg.Boxes) {
            foreach ($bk in ($cfg.Boxes.Keys | Sort-Object)) {
                $cleanK = [string]$bk
                if ($cleanK) {
                    $boxesOrdered[$cleanK] = ConvertTo-OrderedAllianceBuildProfile $cfg.Boxes[$bk]
                }
            }
        }
        $payload = [ordered]@{
            Default = $defOrdered
            Boxes   = $boxesOrdered
        }
        $json = $payload | ConvertTo-Json -Depth 5
        [System.IO.File]::WriteAllText($script:AllianceBuildConfigPath, $json, (New-Object System.Text.UTF8Encoding($false)))
    } catch {}
}

function Get-EffectiveAllianceBuildConfigForBox([string]$accName) {
    $cfg = $script:AllianceBuildConfig
    if ($null -eq $cfg) { return (New-DefaultAllianceBuildProfile) }
    $src = $null
    if ($accName -and $cfg.Boxes) {
        if ($cfg.Boxes.ContainsKey($accName)) {
            $src = $cfg.Boxes[$accName]
        } else {
            foreach ($k in $cfg.Boxes.Keys) {
                if ([string]$k -ieq $accName) { $src = $cfg.Boxes[$k]; break }
            }
        }
    }
    if ($null -eq $src) { $src = $cfg.Default }
    return (Normalize-AllianceBuildProfile $src)
}

function Set-AllianceBuildConfigForScope([string]$scope, $profile) {
    $norm = Normalize-AllianceBuildProfile $profile
    if ($null -eq $script:AllianceBuildConfig) {
        $script:AllianceBuildConfig = @{
            Default = (New-DefaultAllianceBuildProfile)
            Boxes   = @{}
        }
    }
    if ([string]::IsNullOrWhiteSpace($scope) -or $scope.Trim().ToUpperInvariant() -eq "ALL") {
        $script:AllianceBuildConfig.Default = $norm
        $script:AllianceBuildConfig.Boxes   = @{}
    } else {
        $cleanScope = $scope.Trim()
        if (-not $script:AllianceBuildConfig.Boxes) {
            $script:AllianceBuildConfig.Boxes = @{}
        }
        foreach ($existingKey in @($script:AllianceBuildConfig.Boxes.Keys)) {
            if ([string]$existingKey -ieq $cleanScope -and [string]$existingKey -cne $cleanScope) {
                [void]$script:AllianceBuildConfig.Boxes.Remove($existingKey)
            }
        }
        $script:AllianceBuildConfig.Boxes[$cleanScope] = $norm
    }
    Save-AllianceBuildConfigToDisk
    return $norm
}

function Format-AllianceBuildConfigSummaryText([string]$accName = "") {
    $cfg = if ($accName) {
        Get-EffectiveAllianceBuildConfigForBox $accName
    } elseif ($script:AllianceBuildConfig) {
        Normalize-AllianceBuildProfile $script:AllianceBuildConfig.Default
    } else {
        New-DefaultAllianceBuildProfile
    }

    $bParts = @()
    if ($cfg.BuildFlag)     { $bParts += (U "C\u1edd") }
    if ($cfg.BuildFortress) { $bParts += (U "Ph\u00e1o \u0111\u00e0i") }
    if ($cfg.BuildMine)     { $bParts += (U "B\u00e3i LM") }
    if ($cfg.AutoBuildMine) {
        $resVn = switch ($cfg.MineType) {
            "Food"  { U "L\u00faa" }
            "Wood"  { U "G\u1ed7" }
            "Gold"  { U "V\u00e0ng" }
            default { U "\u0110\u00e1" }
        }
        $bParts += ((U "Auto \u0111\u1eb7t ") + $resVn + " (" + $cfg.TargetX + "," + $cfg.TargetY + ")")
    }
    if ($bParts.Count -eq 0) {
        return (U "Ch\u01b0a b\u1eadt m\u1ee5c x\u00e2y n\u00e0o")
    }

    $optParts = @()
    if ($cfg.UseSiegeOnly) {
        $optParts += (U "Ch\u1ec9 Xe")
    } else {
        $optParts += (U "M\u1ecdi qu\u00e2n")
    }
    if ($cfg.RadiusEnabled) {
        $optParts += ("<=" + $cfg.RadiusKm + "km")
    }
    if ($cfg.TroopSort -eq "DESC") {
        $optParts += (U "Lv Cao->Th\u1ea5p")
    } else {
        $optParts += (U "Lv Th\u1ea5p->Cao")
    }
    return (($bParts -join " + ") + " | " + ($optParts -join " | "))
}

function Resolve-AutoAllianceMineCreatorBox {
    param(
        [string[]]$BoxNames = $null
    )
    $allowMap = New-Object 'System.Collections.Hashtable' ([System.StringComparer]::OrdinalIgnoreCase)

    $boxList = New-Object System.Collections.Generic.List[string]
    $seenBox = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
    if ($BoxNames -and $BoxNames.Count -gt 0) {
        foreach ($bn in $BoxNames) {
            if ($bn -and $seenBox.Add($bn)) { [void]$boxList.Add($bn) }
        }
    } elseif (Get-Command Get-AllAccountBoxNamesFast -ErrorAction SilentlyContinue) {
        foreach ($bn in (Get-AllAccountBoxNamesFast)) {
            if ($bn -and $seenBox.Add($bn)) { [void]$boxList.Add($bn) }
        }
    } elseif ($AccountsRoot -and [System.IO.Directory]::Exists($AccountsRoot)) {
        try {
            foreach ($dp in [System.IO.Directory]::GetDirectories($AccountsRoot)) {
                $bn = [System.IO.Path]::GetFileName($dp)
                if ($bn -and $seenBox.Add($bn)) { [void]$boxList.Add($bn) }
            }
        } catch {}
    }
    if ($boxList.Count -eq 0 -and $script:AllianceBuildConfig -and $script:AllianceBuildConfig.Boxes) {
        foreach ($bk in ($script:AllianceBuildConfig.Boxes.Keys | Sort-Object)) {
            if ($bk -and $seenBox.Add([string]$bk)) { [void]$boxList.Add([string]$bk) }
        }
    }

    $runningMap = @{}
    if (Get-Command Get-RunningAccountProcesses -ErrorAction SilentlyContinue) {
        try {
            $rm = Get-RunningAccountProcesses $false
            if ($rm) { $runningMap = $rm }
        } catch {}
    }

    $groups = @{}
    foreach ($bn in $boxList) {
        $allowMap[$bn] = $false
        if ((Get-Command Test-IsBoxPureManualMode -ErrorAction SilentlyContinue) -and (Test-IsBoxPureManualMode $bn)) {
            continue
        }
        $cfg = Get-EffectiveAllianceBuildConfigForBox $bn
        if (-not $cfg.AutoBuildMine) { continue }
        if ($cfg.TargetX -le 0 -and $cfg.TargetY -le 0) { continue }

        $isRun = [bool]($runningMap.ContainsKey($bn))
        $sv = $null
        if (Get-Command Get-BoxScoutSaveState -ErrorAction SilentlyContinue) {
            try { $sv = Get-BoxScoutSaveState $bn } catch {}
        }
        if ($isRun -and $sv -and $sv.AlliBuildStatus -eq "NO_ALLIANCE") {
            continue
        }

        $canCreateLive = -1
        if ($sv -and $null -ne $sv.AlliBuildCanCreate) {
            $canCreateLive = [int]$sv.AlliBuildCanCreate
        }
        if ($script:AllianceBuildBoxState -and $script:AllianceBuildBoxState.ContainsKey($bn)) {
            $bState = $script:AllianceBuildBoxState[$bn]
            if ($null -ne $bState -and $null -ne $bState.BoxCanCreate) {
                if ($bState.BoxCanCreate -eq $false) {
                    $canCreateLive = 0
                } elseif ($bState.BoxCanCreate -eq $true -and $canCreateLive -lt 0) {
                    $canCreateLive = 1
                }
            }
        }
        if ($canCreateLive -eq 0) {
            continue
        }

        $rep = $null
        if (Get-Command Get-RealBoxSaveReport -ErrorAction SilentlyContinue) {
            try { $rep = Get-RealBoxSaveReport $bn (Join-Path $AccountsRoot $bn) $false } catch {}
        }
        $srv = ""
        $allyName = ""
        if ($rep) {
            if ($rep.Server) { $srv = ([string]$rep.Server).Trim() }
            if ($rep.AllianceName) { $allyName = ([string]$rep.AllianceName).Trim() }
            if ($rep.Characters -and $rep.Characters.Count -gt 0) {
                $actCh = $null
                foreach ($ch in $rep.Characters) {
                    if ([string]$ch.RoleId -eq [string]$rep.ActiveRoleId) { $actCh = $ch; break }
                }
                if (-not $actCh) { $actCh = $rep.Characters[0] }
                if (-not $srv -and $actCh.Server) { $srv = ([string]$actCh.Server).Trim() }
                if (-not $allyName -and $actCh.AllianceName) { $allyName = ([string]$actCh.AllianceName).Trim() }
            }
        }
        $srvKey = if ($srv -and $srv -ne "--" -and $srv -ne "?") {
            Normalize-ClanServerKey $srv
        } else { "" }

        $aid = if ($sv -and $null -ne $sv.AlliBuildAid) { [long]$sv.AlliBuildAid } else { [long]0 }
        $normSrv = if ($srvKey) { $srvKey.Trim().ToLowerInvariant() } else { "" }
        $normAlly = if ($allyName) { $allyName.Trim().ToLowerInvariant() } else { "" }

        $grpKey = if ($aid -gt 0) {
            "AID:$normSrv|$aid"
        } elseif ($normSrv -and $normAlly) {
            "NAME:$normSrv|$normAlly"
        } else {
            "__UNGROUPED__"
        }

        $withinRadius = if ($cfg.RadiusEnabled -and $sv -and $sv.AlliBuildStatus -eq "OUT_OF_RADIUS") { 0 } else { 1 }
        $grade = if ($sv -and $null -ne $sv.AlliBuildGrade) { [int]$sv.AlliBuildGrade } else { 0 }
        $boxNum = if ($bn -match '(\d+)$') { [int]$matches[1] } else { [int]::MaxValue }

        if (-not $groups.ContainsKey($grpKey)) {
            $groups[$grpKey] = New-Object System.Collections.ArrayList
        }
        [void]$groups[$grpKey].Add([pscustomobject]@{
            BoxName      = $bn
            IsRunning    = $(if ($isRun) { 1 } else { 0 })
            CanCreate    = $canCreateLive
            WithinRadius = $withinRadius
            Grade        = $grade
            BoxNum       = $boxNum
        })
    }

    foreach ($gk in $groups.Keys) {
        $cands = @($groups[$gk] | Sort-Object `
            @{ Expression = { $_.IsRunning };    Descending = $true }, `
            @{ Expression = { if ($_.CanCreate -gt 0) { 2 } elseif ($_.CanCreate -lt 0) { 1 } else { 0 } }; Descending = $true }, `
            @{ Expression = { $_.WithinRadius }; Descending = $true }, `
            @{ Expression = { $_.Grade };        Descending = $true }, `
            @{ Expression = { $_.BoxNum };       Ascending = $true }, `
            @{ Expression = { $_.BoxName };      Ascending = $true })
        if ($cands.Count -gt 0) {
            $allowMap[$cands[0].BoxName] = $true
        }
    }

    return $allowMap
}

function Invoke-AutoAllianceBuildStepForBox([string]$accName, [bool]$forceImmediate = $false) {
    if (-not $accName) { return }
    if ((Get-Command Test-IsBoxPureManualMode -ErrorAction SilentlyContinue) -and (Test-IsBoxPureManualMode $accName)) { return }
    $running = Get-RunningAccountProcesses
    if (-not $running.ContainsKey($accName)) {
        if ($forceImmediate) {
            Write-AppLog $accName (U "[X\u00e2y Li\u00ean Minh] Box ch\u01b0a m\u1edf Game. H\u00e3y b\u1ea5m [\u25b6 B\u1eaft \u0111\u1ea7u Ch\u1ea1y] tr\u01b0\u1edbc!")
        }
        return
    }

    $sv = Get-BoxScoutSaveState $accName
    if (-not $script:AllianceBuildBoxState.ContainsKey($accName)) {
        $script:AllianceBuildBoxState[$accName] = @{
            LastDispatchCnt = [int]$sv.AlliBuildDispatchCnt
            LastPlaceCnt    = [int]$sv.AlliBuildPlaceCnt
            LastStatus      = [string]$sv.AlliBuildStatus
            BoxCanCreate    = $null
            Announced       = $false
        }
    }
    $abst = $script:AllianceBuildBoxState[$accName]
    if ([int]$sv.AlliBuildDispatchCnt -lt [int]$abst.LastDispatchCnt) { $abst.LastDispatchCnt = 0 }
    if ([int]$sv.AlliBuildPlaceCnt    -lt [int]$abst.LastPlaceCnt)    { $abst.LastPlaceCnt    = 0 }

    $needResyncFailover = $false
    if ($sv.AlliBuildCanCreate -eq 0) {
        if ($abst.BoxCanCreate -ne $false) {
            $needResyncFailover = $true
        }
        $abst.BoxCanCreate = $false
    } elseif ($sv.AlliBuildCanCreate -eq 1) {
        $abst.BoxCanCreate = $true
    }

    if ($needResyncFailover -and (Get-Command Sync-AllBoxesAutoAllianceBuildSave -ErrorAction SilentlyContinue)) {
        [void](Sync-AllBoxesAutoAllianceBuildSave $true)
    } elseif (Get-Command Enable-BoxDirectAutoAllianceBuildSave -ErrorAction SilentlyContinue) {
        $allowMap = Resolve-AutoAllianceMineCreatorBox
        $allowCreate = [bool]($allowMap -and $allowMap.ContainsKey($accName) -and $allowMap[$accName])
        [void](Enable-BoxDirectAutoAllianceBuildSave $accName $allowCreate)
    }

    if ($forceImmediate -or (-not $abst.Announced)) {
        $abst.Announced = $true
        $sumTxt = Format-AllianceBuildConfigSummaryText $accName
        Write-AppLog $accName ((U "[X\u00e2y Li\u00ean Minh] [") + $sumTxt + (U "] Ch\u1ea1y ng\u1ea7m 100% (0 Gem)"))
    }

    if ([int]$sv.AlliBuildDispatchCnt -gt [int]$abst.LastDispatchCnt) {
        $abst.LastDispatchCnt = [int]$sv.AlliBuildDispatchCnt
        $desc = if ($sv.AlliBuildLastDesc) { $sv.AlliBuildLastDesc } else { U "\u0110\u00e3 \u0111i\u1ec1u qu\u00e2n x\u00e2y d\u1ef1ng c\u00f4ng tr\u00ecnh Li\u00ean minh" }
        Write-AppLog $accName ((U "[X\u00e2y Li\u00ean Minh] (#") + $abst.LastDispatchCnt + ") " + $desc)
    }
    if ([int]$sv.AlliBuildPlaceCnt -gt [int]$abst.LastPlaceCnt) {
        $abst.LastPlaceCnt = [int]$sv.AlliBuildPlaceCnt
        $pDesc = if ($sv.AlliBuildLastDesc) { $sv.AlliBuildLastDesc } else { U "\u0110\u00e3 \u0111\u1eb7t x\u00e2y B\u00e3i Li\u00ean Minh" }
        Write-AppLog $accName ((U "[X\u00e2y Li\u00ean Minh] ") + $pDesc)
    }

    if ($sv.AlliBuildStatus -and $sv.AlliBuildStatus -ne $abst.LastStatus) {
        $abst.LastStatus = [string]$sv.AlliBuildStatus
        $stMsg = switch ($sv.AlliBuildStatus) {
            "NO_ALLIANCE"     { U "Ch\u01b0a gia nh\u1eadp Li\u00ean minh" }
            "OUT_OF_RADIUS"   { U "Kh\u00f4ng c\u00f3 c\u00f4ng tr\u00ecnh LM n\u1eb1m trong b\u00e1n k\u00ednh ch\u1ec9 \u0111\u1ecbnh" }
            "NO_SIEGE_TROOPS" { U "Kh\u00f4ng c\u00f3 xe \u0111\u1ee5c th\u00e0nh r\u1ea3nh trong th\u00e0nh" }
            "NO_TROOPS"       { U "H\u1ebft l\u00ednh h\u1ee3p l\u1ec7 \u0111\u1ec3 \u0111i\u1ec1u qu\u00e2n x\u00e2y LM" }
            "NO_PRIVILEGE"    { U "Box ch\u01b0a \u0111\u1ee7 quy\u1ec1n R4/X\u00e2y d\u1ef1ng \u0111\u1ec3 \u0111\u1eb7t B\u00e3i LM" }
            default           { "" }
        }
        if ($stMsg) {
            Write-AppLog $accName ((U "[X\u00e2y Li\u00ean Minh] ") + $stMsg)
        }
    }
}

Load-AllianceBuildConfigFromDisk
