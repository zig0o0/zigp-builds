# ==============================================================================
# BOTS 02: WORLD EXPLORATION (AUTO FOG, AUTO CAVE/VILLAGE & AUTO FARM)
# ==============================================================================
$script:ScoutConfig = @{
    Enabled                = $true
    MaximizeAllScouts      = $true
    MaxScoutsInCamp        = 1
    WaitReportCompletion   = $true
    FallbackRecheckSeconds = 180
}
$script:ScoutBoxState        = @{}
if (-not $script:ScoutStateFileCache)  { $script:ScoutStateFileCache  = [hashtable]::Synchronized((New-Object System.Collections.Hashtable ([System.StringComparer]::OrdinalIgnoreCase))) }
if (-not $script:ScoutMailReportCache) { $script:ScoutMailReportCache = [hashtable]::Synchronized((New-Object System.Collections.Hashtable ([System.StringComparer]::OrdinalIgnoreCase))) }

function Get-ScoutConfigSummaryText {
    $maxAll = if ($script:ScoutConfig -and $null -ne $script:ScoutConfig.MaximizeAllScouts) { [bool]$script:ScoutConfig.MaximizeAllScouts } else { $true }
    $maxSc  = if ($script:ScoutConfig -and $null -ne $script:ScoutConfig.MaxScoutsInCamp -and [int]$script:ScoutConfig.MaxScoutsInCamp -gt 0) { [int]$script:ScoutConfig.MaxScoutsInCamp } else { 1 }
    $fbSec  = if ($script:ScoutConfig -and $null -ne $script:ScoutConfig.FallbackRecheckSeconds -and [int]$script:ScoutConfig.FallbackRecheckSeconds -gt 0) { [int]$script:ScoutConfig.FallbackRecheckSeconds } else { 180 }
    $scTxt  = if ($maxAll) { U "T\u1ed1i \u0111a l\u00ednh" } else { "$maxSc " + (U "l\u00ednh") }
    $bgTxt  = if ([RoKWin32]::UseBackgroundInput) { U "Ch\u1ea1y n\u1ec1n" } else { U "Thao t\u00e1c tr\u1ef1c ti\u1ebfp" }
    return "$scTxt | ${fbSec}s | $bgTxt"
}

function Get-ScoutCaveConfigSummaryText {
    $fogEn  = if ($script:ScoutConfig -and $null -ne $script:ScoutConfig.Enabled) { [bool]$script:ScoutConfig.Enabled } else { $true }
    $caveEn = if ($script:CaveConfig  -and $null -ne $script:CaveConfig.Enabled)  { [bool]$script:CaveConfig.Enabled }  else { $true }
    if ((-not $fogEn) -and (-not $caveEn)) { $fogEn = $true }
    $parts = @()
    if ($fogEn)  { $parts += ((U "S\u01b0\u01a1ng: ") + (Get-ScoutConfigSummaryText)) }
    if ($caveEn) { $parts += ((U "Hang: ") + (Get-CaveConfigSummaryText)) }
    return ($parts -join " + ")
}

function Invoke-ScoutFogCaveStepForBox([string]$accName, [bool]$forceImmediate = $false) {
    if ((Get-Command Test-IsBoxPureManualMode -ErrorAction SilentlyContinue) -and (Test-IsBoxPureManualMode $accName)) { return }
    $fogEn  = if ($script:ScoutConfig -and $null -ne $script:ScoutConfig.Enabled) { [bool]$script:ScoutConfig.Enabled } else { $true }
    $caveEn = if ($script:CaveConfig  -and $null -ne $script:CaveConfig.Enabled)  { [bool]$script:CaveConfig.Enabled }  else { $true }
    if ((-not $fogEn) -and (-not $caveEn)) { $fogEn = $true }
    if ($fogEn)  { Invoke-ScoutFogStepForBox $accName $forceImmediate }
    if ($caveEn) { Invoke-ExploreCaveStepForBox $accName $forceImmediate }
}


function Initialize-BoxScoutState([string]$accName) {
    if ((Get-Command Test-IsBoxPureManualMode -ErrorAction SilentlyContinue) -and (Test-IsBoxPureManualMode $accName)) { return $null }
    [void](Enable-BoxDirectAutoFogSave $accName)
    $sv = Get-BoxScoutSaveState $accName
    $script:ScoutConfig.MaxScoutsInCamp = $sv.RealScoutLimit
    $script:ScoutBoxState[$accName] = @{
        Phase              = "AUTO_BACKGROUND"
        TotalScouts        = $sv.RealScoutLimit
        ActiveScouts       = $sv.ActiveScouts
        IdleScouts         = $sv.IdleScouts
        MaxRemainingSec    = $sv.MaxRemainingSec
        ScoutDetails       = $sv.ScoutDetails
        LastExplorePct     = $sv.LastExplorePct
        LastTargetPos      = $sv.LastTargetPos
        DispatchedTrips    = $sv.FogClicks
        CompletedTrips     = $sv.CompletedNtf
        LastDispatchTime   = (Get-Date)
        LastFinishTime     = $null
        StepIdx            = 0
        LastFogClicks      = $sv.FogClicks
        LastScoutUpdateNtf = $sv.ScoutUpdateNtf
        LastCompletedNtf   = $sv.CompletedNtf
        LastReportStamp    = $sv.ReportStamp
        LastScoutFinds     = $sv.ScoutFinds
        LastReportMails    = $sv.ReportMailCount
        LastDiscoverVal    = $sv.ScoutDiscoverReport
        LastLoggedRemBucket = -1
        AnnouncedActive    = $false
    }
    return $script:ScoutBoxState[$accName]
}

function Invoke-ScoutFogStepForBox([string]$accName, [bool]$forceImmediate = $false) {
    if ((Get-Command Test-IsBoxPureManualMode -ErrorAction SilentlyContinue) -and (Test-IsBoxPureManualMode $accName)) { return }
    $running = Get-RunningAccountProcesses
    if (-not $running.ContainsKey($accName)) {
        if ($forceImmediate) {
            Write-AppLog $accName (U "[D\u00f2 S\u01b0\u01a1ng Ng\u1ea7m] Box ch\u01b0a m\u1edf Game. H\u00e3y b\u1ea5m [\u25b6 M\u1edf Box] tr\u01b0\u1edbc!")
        }
        return
    }

    if (-not $script:ScoutBoxState.ContainsKey($accName)) {
        [void](Initialize-BoxScoutState $accName)
    } else {
        [void](Enable-BoxDirectAutoFogSave $accName)
    }
    $st = $script:ScoutBoxState[$accName]
    $sv = Get-BoxScoutSaveState $accName

    # Always sync real scout count, state, and remaining time from game memory/log
    $st.TotalScouts     = $sv.RealScoutLimit
    $st.ActiveScouts    = $sv.ActiveScouts
    $st.IdleScouts      = $sv.IdleScouts
    $st.MaxRemainingSec = $sv.MaxRemainingSec
    $st.ScoutDetails    = $sv.ScoutDetails
    $st.LastExplorePct  = $sv.LastExplorePct
    $st.LastTargetPos   = $sv.LastTargetPos
    $script:ScoutConfig.MaxScoutsInCamp = $sv.RealScoutLimit

    $s0 = if ($sv.ScoutDetails.Count -gt 0) { $sv.ScoutDetails[0] } else { $null }
    $remText = if ($s0 -and $s0.RemainingSec -gt 0) { (U " | C\u00f2n: ") + $s0.RemainingSec + "s" } else { "" }
    $stName  = if ($s0) { $s0.StateText } else { (U "\u0110ang ki\u1ec3m tra") }
    $posStr  = if ($s0 -and $s0.Pos -ne "") { " @ " + $s0.Pos } else { "" }
    $pctStr  = if ($sv.LastExplorePct -ne "") { (U " | S\u01b0\u01a1ng: ") + $sv.LastExplorePct } else { "" }

    if ($forceImmediate -or (-not $st.AnnouncedActive)) {
        $st.AnnouncedActive = $true
        Write-AppLog $accName ((U "[D\u00f2 S\u01b0\u01a1ng Ng\u1ea7m] S\u1ed1 l\u00ednh d\u00f2 th\u1ef1c t\u1ebf: ") + $st.ActiveScouts + "/" + $st.TotalScouts + (U " l\u00ednh (") + $stName + $posStr + $remText + $pctStr + ")")
    }

    # Handle log reset on game restart
    if ($sv.FogClicks -lt $st.LastFogClicks) {
        $st.LastFogClicks      = 0
        $st.LastScoutUpdateNtf = 0
        $st.LastCompletedNtf   = 0
    }

    # 1. Detect new automatic fog dispatches performed silently by ScoutHandler.ls
    if ($sv.FogClicks -gt $st.LastFogClicks) {
        $delta = $sv.FogClicks - $st.LastFogClicks
        $st.DispatchedTrips   += $delta
        $st.LastFogClicks      = $sv.FogClicks
        $st.LastDispatchTime   = Get-Date
        $st.Phase              = "EXPLORING_BACKGROUND"
        $st.LastLoggedRemBucket = -1

        $targetInfo = if ($sv.LastTargetPos -ne "") { " -> " + $sv.LastTargetPos } else { "" }
        Write-AppLog $accName ((U "[D\u00f2 S\u01b0\u01a1ng Ng\u1ea7m] L\u00ednh #1/") + $st.TotalScouts + (U " \u0111\u00e3 xu\u1ea5t ph\u00e1t m\u1edf s\u01b0\u01a1ng (L\u01b0\u1ee3t #") + $st.DispatchedTrips + $targetInfo + $remText + $pctStr + ")")
    }

    # 2. Log periodic countdown updates when scout is marching/returning
    if ($s0 -and ($s0.StateCode -eq 2 -or $s0.StateCode -eq 4) -and $s0.RemainingSec -gt 0) {
        $bucket = [int][Math]::Floor($s0.RemainingSec / 10.0)
        if ($bucket -ne $st.LastLoggedRemBucket -and ($s0.RemainingSec -le 45)) {
            $st.LastLoggedRemBucket = $bucket
            $tgt = if ($sv.LastTargetPos -ne "") { " -> " + $sv.LastTargetPos } else { "" }
            Write-AppLog $accName ((U "[D\u00f2 S\u01b0\u01a1ng Ng\u1ea7m] L\u00ednh #1/") + $st.TotalScouts + ": " + $s0.StateText + $posStr + $tgt + (U " | Th\u1eddi gian c\u00f2n: ") + $s0.RemainingSec + "s" + $pctStr)
        }
    }

    # 3. Detect completed fog explorations & discovery reports
    $hasNewCompletedNtf   = ($sv.CompletedNtf -gt $st.LastCompletedNtf)
    $hasNewDiscoverReport = ($sv.ScoutDiscoverReport -ne "" -and $sv.ScoutDiscoverReport -ne $st.LastDiscoverVal)
    $hasNewReportMail     = ($sv.ReportMailCount -gt $st.LastReportMails)
    $hasNewScoutFind      = ($sv.ScoutFinds -gt $st.LastScoutFinds)

    if ($hasNewCompletedNtf -or $hasNewDiscoverReport -or $hasNewReportMail -or $hasNewScoutFind) {
        $st.CompletedTrips++
        $st.LastFinishTime     = Get-Date
        $st.LastCompletedNtf   = $sv.CompletedNtf
        $st.LastReportStamp    = $sv.ReportStamp
        $st.LastDiscoverVal    = $sv.ScoutDiscoverReport
        $st.LastReportMails    = $sv.ReportMailCount
        $st.LastScoutFinds     = $sv.ScoutFinds
        $st.LastScoutUpdateNtf = $sv.ScoutUpdateNtf
        $st.LastLoggedRemBucket = -1

        Write-AppLog $accName ((U "[D\u00f2 S\u01b0\u01a1ng Ng\u1ea7m] L\u00ednh #1/") + $st.TotalScouts + (U " \u0111\u00e3 m\u1edf xong v\u00f9ng s\u01b0\u01a1ng #") + $st.CompletedTrips + $posStr + $pctStr + (U " -> T\u1ef1 \u0111\u1ed9ng d\u00f2 ti\u1ebfp!"))
    } elseif ($sv.ScoutUpdateNtf -gt $st.LastScoutUpdateNtf) {
        $st.LastScoutUpdateNtf = $sv.ScoutUpdateNtf
    }
}

$script:CaveConfig = @{
    Enabled    = $true
    CaveHigh   = $true
    CaveMed    = $true
    CaveLow    = $true
    ClaimVil   = $true   # Tu dong nhan qua Lang bo lac (gom 1 the & tham le)
    ClaimMail  = $true   # Tu dong nhan thu Ruong hang dong & tham hiem
    MaxScouts  = 0       # 0 = Toi da (Tat ca trinh sat da mo), 1..3 = Gioi han so linh do hang
}
$script:CaveBoxState = @{}

function Get-CaveConfigSummaryText {
    $cNames = @()
    if ($script:CaveConfig.CaveHigh) { $cNames += (U "Cao") }
    if ($script:CaveConfig.CaveMed)  { $cNames += (U "V\u1eeba") }
    if ($script:CaveConfig.CaveLow)  { $cNames += (U "Th\u1ea5p") }

    $claimVil  = if ($null -ne $script:CaveConfig.ClaimVil)  { [bool]$script:CaveConfig.ClaimVil }  else { $true }
    $claimMail = if ($null -ne $script:CaveConfig.ClaimMail) { [bool]$script:CaveConfig.ClaimMail } else { $true }
    $maxSc     = if ($null -ne $script:CaveConfig.MaxScouts) { [int]$script:CaveConfig.MaxScouts }  else { 0 }

    $parts = @()
    if ($cNames.Count -gt 0) {
        $scTxt = if ($maxSc -ge 1 -and $maxSc -le 3) { "$maxSc " + (U "l\u00ednh") } else { U "T\u1ed1i \u0111a l\u00ednh" }
        $parts += $scTxt
        if ($cNames.Count -eq 3) {
            $parts += (U "T\u1ea5t c\u1ea3 Hang")
        } else {
            $parts += ((U "Hang ") + ($cNames -join "/"))
        }
    }

    $extras = @()
    if ($claimVil)  { $extras += (U "Qu\u00e0 L\u00e0ng") }
    if ($claimMail) { $extras += (U "Th\u01b0 R\u01b0\u01a1ng") }
    if ($extras.Count -gt 0) {
        if ($parts.Count -gt 0) {
            $parts[-1] = $parts[-1] + " + " + ($extras -join " + ")
        } else {
            $parts += ((U "Ch\u1ec9 ") + ($extras -join " + "))
        }
    }

    if ($parts.Count -gt 0) {
        return ($parts -join " | ")
    }
    return (U "Ch\u01b0a ch\u1ecdn")
}

function Invoke-ExploreCaveStepForBox([string]$accName, [bool]$forceImmediate = $false) {
    if ((Get-Command Test-IsBoxPureManualMode -ErrorAction SilentlyContinue) -and (Test-IsBoxPureManualMode $accName)) { return }
    $running = Get-RunningAccountProcesses
    if (-not $running.ContainsKey($accName)) {
        if ($forceImmediate) {
            Write-AppLog $accName (U "[D\u00f2 Hang & Qu\u00e0 L\u00e0ng] Box ch\u01b0a m\u1edf Game. H\u00e3y b\u1ea5m [\u25b6 B\u1eaft \u0111\u1ea7u Ch\u1ea1y] tr\u01b0\u1edbc!")
        }
        return
    }

    [void](Enable-BoxDirectAutoCaveSave $accName)
    $sv = Get-BoxScoutSaveState $accName

    if (-not $script:CaveBoxState.ContainsKey($accName)) {
        $script:CaveBoxState[$accName] = @{
            LastDispatches = $sv.CaveDispatches
            LastInvCnt     = $sv.CaveInvestigated
            LastVilClaimed = $sv.VilClaimed
            LastMailClaim  = $sv.MailClaimed
            TotalCaveTrips = $sv.CaveDispatches
            AnnouncedCave  = $false
        }
    }
    $cst = $script:CaveBoxState[$accName]

    if ($sv.CaveDispatches -lt $cst.LastDispatches) { $cst.LastDispatches = 0 }
    if ($sv.CaveInvestigated -lt $cst.LastInvCnt)   { $cst.LastInvCnt     = 0 }
    if ($sv.VilClaimed -lt $cst.LastVilClaimed)     { $cst.LastVilClaimed = 0 }
    if ($sv.MailClaimed -lt $cst.LastMailClaim)     { $cst.LastMailClaim  = 0 }

    $cfgSum = Get-CaveConfigSummaryText
    $effCap = if ($sv.CaveScoutLimit -gt 0) { $sv.CaveScoutLimit } elseif ($script:CaveConfig.MaxScouts -gt 0) { [Math]::Min([int]$script:CaveConfig.MaxScouts, [int]$sv.RealScoutLimit) } else { $sv.RealScoutLimit }

    if ($forceImmediate -or (-not $cst.AnnouncedCave)) {
        $cst.AnnouncedCave = $true
        $progStr = if ($sv.CaveDiscovered -gt 0 -or $sv.VilDiscovered -gt 0 -or $sv.CaveTotalMap -gt 0) {
            (U " | L\u00ednh Hang: ") + "$($sv.CaveActiveScouts)/$effCap | Hang: $($sv.CaveInvestigated)/$($sv.CaveDiscovered) " + (U "(Ch\u1edd: ") + "$($sv.CavePending)) | " + (U "L\u00e0ng: ") + "$($sv.VilVisited)/$($sv.VilDiscovered)"
        } else {
            (U " | \u0110ang \u0111\u1ed3ng b\u1ed9 Hang & L\u00e0ng b\u1ed9 l\u1ea1c...")
        }
        Write-AppLog $accName ((U "[D\u00f2 Hang & Qu\u00e0 L\u00e0ng] [") + $cfgSum + "]" + $progStr)
    }

    if ($sv.VilClaimed -gt $cst.LastVilClaimed) {
        $vDelta = $sv.VilClaimed - $cst.LastVilClaimed
        $cst.LastVilClaimed = $sv.VilClaimed
        Write-AppLog $accName ((U "[D\u00f2 Hang & Qu\u00e0 L\u00e0ng] \u0110\u00e3 nh\u1eadn qu\u00e0 ") + "$vDelta " + (U "L\u00e0ng b\u1ed9 l\u1ea1c! Ti\u1ebfn \u0111\u1ed9 L\u00e0ng: ") + "$($sv.VilVisited)/$($sv.VilDiscovered)" + (U " (C\u00f2n ch\u1edd: ") + "$($sv.VilPending))")
    }

    if ($sv.MailClaimed -gt $cst.LastMailClaim) {
        $mDelta = $sv.MailClaimed - $cst.LastMailClaim
        $cst.LastMailClaim = $sv.MailClaimed
        Write-AppLog $accName ((U "[D\u00f2 Hang & Qu\u00e0 L\u00e0ng] \u0110\u00e3 nh\u1eadn ") + "$mDelta " + (U "th\u01b0 qu\u00e0 th\u00e1m hi\u1ec3m / R\u01b0\u01a1ng hang \u0111\u1ed9ng v\u00e0o T\u00fai \u0111\u1ed3!"))
    }

    if ($sv.CaveDispatches -gt $cst.LastDispatches) {
        $delta = $sv.CaveDispatches - $cst.LastDispatches
        $cst.TotalCaveTrips += $delta
        $cst.LastDispatches  = $sv.CaveDispatches
        $descC = if ($sv.LastCaveDesc -ne "") { $sv.LastCaveDesc } else { (U "Hang b\u00ed \u1ea9n g\u1ea7n nh\u1ea5t") }
        Write-AppLog $accName ((U "[D\u00f2 Hang & Qu\u00e0 L\u00e0ng] \u0110\u00e3 \u0111i\u1ec1u trinh s\u00e1t (") + "$($sv.CaveActiveScouts)/$effCap" + (U ") d\u00f2 hang (L\u01b0\u1ee3t #") + $cst.TotalCaveTrips + "): " + $descC + (U " | C\u00f2n ch\u1edd: ") + "$($sv.CavePending)")
    }

    if ($sv.CaveInvestigated -gt $cst.LastInvCnt -and $cst.LastInvCnt -gt 0) {
        $cst.LastInvCnt = $sv.CaveInvestigated
        Write-AppLog $accName ((U "[D\u00f2 Hang & Qu\u00e0 L\u00e0ng] \u0110\u00e3 th\u00e1m hi\u1ec3m xong Hang! Ti\u1ebfn \u0111\u1ed9: ") + "$($sv.CaveInvestigated)/$($sv.CaveDiscovered)" + (U " hang (T\u1ed5ng b\u1ea3n \u0111\u1ed3: ") + "$($sv.CaveTotalMap))")
    } elseif ($cst.LastInvCnt -eq 0 -and $sv.CaveInvestigated -gt 0) {
        $cst.LastInvCnt = $sv.CaveInvestigated
    }
}

$script:FarmConfig = @{
    Enabled         = $true
    FarmFood        = $true
    FarmWood        = $true
    FarmStone       = $true
    FarmGold        = $true
    FarmAllianceRss = $true
    TerritoryMode   = 1   # 1 = Farm tu do (Gan nhat), 2 = Khong farm lanh tho LM khac (LM/Clan minh + bai trong)
    MaxDistKm       = 50  # Gioi han pham vi toi da (km, mac dinh 50km)
    MinRssRemain    = 100 # Gioi han tai nguyen con lai toi thieu (mac dinh 100, duoi muc nay bo qua)
}
$script:FarmBoxState = @{}

function Resolve-AutoFarmResourceKind($resourceType) {
    if ($null -eq $resourceType) { return 0 }
    if ($resourceType -is [int] -or $resourceType -is [long] -or $resourceType -is [double]) {
        $iv = [int]$resourceType
        if ($iv -ge 1 -and $iv -le 4) { return $iv }
    }
    $s = ([string]$resourceType).Trim().ToLowerInvariant()
    switch -Regex ($s) {
        '^1$|^food$|^alliancefoodmine$'   { return 1 }
        '^2$|^wood$|^alliancewoodmine$'   { return 2 }
        '^3$|^stone$|^alliancestonemine$' { return 3 }
        '^4$|^gold$|^alliancegoldmine$'   { return 4 }
        default { return 0 }
    }
}

function Test-AutoFarmResourceEnabled([int]$resKind, $cfg) {
    switch ($resKind) {
        1 { return $(if ($null -ne $cfg.FarmFood)  { [bool]$cfg.FarmFood }  else { $true }) }
        2 { return $(if ($null -ne $cfg.FarmWood)  { [bool]$cfg.FarmWood }  else { $true }) }
        3 { return $(if ($null -ne $cfg.FarmStone) { [bool]$cfg.FarmStone } else { $true }) }
        4 { return $(if ($null -ne $cfg.FarmGold)  { [bool]$cfg.FarmGold }  else { $true }) }
        default { return $false }
    }
}

function Get-AutoFarmNodeField($node, [string[]]$names, $default = $null) {
    if ($null -eq $node) { return $default }
    if ($node -is [System.Collections.IDictionary]) {
        foreach ($n in $names) {
            if ($node.Contains($n)) { return $node[$n] }
        }
        foreach ($k in $node.Keys) {
            foreach ($n in $names) {
                if ([string]$k -ieq $n) { return $node[$k] }
            }
        }
        return $default
    }
    foreach ($n in $names) {
        $p = $node.PSObject.Properties[$n]
        if ($null -ne $p) { return $p.Value }
    }
    return $default
}

function Select-BestAutoFarmTarget {
    param(
        $AllianceNodes = @(),
        $NormalNodes = @(),
        $CityPos = $null,
        $Config = $null,
        [long]$MyAllianceId = 0,
        $BusyCharIds = @(),
        $BadCharIds = @(),
        $AlliBuildClaimedCharIds = @()
    )

    $cfg = if ($null -ne $Config) { $Config } elseif ($script:FarmConfig) { $script:FarmConfig } else { @{} }
    $farmAlly = if ($null -ne (Get-AutoFarmNodeField $cfg @("FarmAllianceRss"))) { [bool](Get-AutoFarmNodeField $cfg @("FarmAllianceRss")) } else { $true }
    $terrRaw  = Get-AutoFarmNodeField $cfg @("TerritoryMode") 1
    $terrMode = if ([int]$terrRaw -eq 2) { 2 } else { 1 }
    $maxKmRaw = Get-AutoFarmNodeField $cfg @("MaxDistKm") 50
    $maxKm    = if ([double]$maxKmRaw -gt 0) { [double]$maxKmRaw } else { 50.0 }
    $minRssRaw = Get-AutoFarmNodeField $cfg @("MinRssRemain") 100
    $minRss   = if ([double]$minRssRaw -ge 0) { [double]$minRssRaw } else { 100.0 }

    $cx = [double](Get-AutoFarmNodeField $CityPos @("X", "x") 0)
    $cy = [double](Get-AutoFarmNodeField $CityPos @("Y", "y") 0)
    $maxDistSq = $maxKm * $maxKm

    $busySet = New-Object 'System.Collections.Generic.HashSet[long]'
    foreach ($id in @($BusyCharIds)) {
        if ($null -ne $id -and "$id" -ne "") { try { [void]$busySet.Add([long]$id) } catch {} }
    }
    $badSet = New-Object 'System.Collections.Generic.HashSet[long]'
    foreach ($id in @($BadCharIds)) {
        if ($null -ne $id -and "$id" -ne "") { try { [void]$badSet.Add([long]$id) } catch {} }
    }
    $claimSet = New-Object 'System.Collections.Generic.HashSet[long]'
    foreach ($id in @($AlliBuildClaimedCharIds)) {
        if ($null -ne $id -and "$id" -ne "") { try { [void]$claimSet.Add([long]$id) } catch {} }
    }

    $isBetterCandidate = {
        param($cand, $best)
        if ($null -eq $best) { return $true }
        if ($cand.DistSq -ne $best.DistSq) { return ($cand.DistSq -lt $best.DistSq) }
        if ($cand.Remain -ne $best.Remain) { return ($cand.Remain -gt $best.Remain) }
        if ($cand.Lv -ne $best.Lv)         { return ($cand.Lv -gt $best.Lv) }
        return ($cand.CharId -lt $best.CharId)
    }

    # 1. R1: Prefer nearest eligible own-alliance mine when FarmAllianceRss is enabled and MyAllianceId > 0
    if ($farmAlly -and $MyAllianceId -gt 0 -and $null -ne $AllianceNodes) {
        $bestAlly = $null
        foreach ($node in @($AllianceNodes)) {
            if ($null -eq $node) { continue }
            $cidRaw = Get-AutoFarmNodeField $node @("CharId", "charId") 0
            $cid = 0L
            try { $cid = [long]$cidRaw } catch { $cid = 0L }
            if ($cid -le 0) { continue }
            if ($busySet.Contains($cid) -or $badSet.Contains($cid) -or $claimSet.Contains($cid)) { continue }

            $destroyed = Get-AutoFarmNodeField $node @("Destroyed", "destroyed") $false
            if ([bool]$destroyed) { continue }
            $stateStr = [string](Get-AutoFarmNodeField $node @("State", "state", "DurabilityState", "durabilityState") "")
            if ($stateStr -ieq "Destroyed") { continue }

            $activeVal = Get-AutoFarmNodeField $node @("Active", "active") $null
            if ($null -ne $activeVal -and (-not [bool]$activeVal)) { continue }

            $isConstruct = Get-AutoFarmNodeField $node @("IsConstruct", "isConstruct") $false
            if ([bool]$isConstruct) { continue }

            $buildProg = Get-AutoFarmNodeField $node @("BuildProgress", "buildProgress") $null
            if ($null -ne $buildProg -and [double]$buildProg -lt 100.0) { continue }

            $aidRaw = Get-AutoFarmNodeField $node @("AllianceId", "allianceId") 0
            $aid = 0L
            try { $aid = [long]$aidRaw } catch { $aid = 0L }
            if ($aid -ne $MyAllianceId) { continue }

            $rRaw = Get-AutoFarmNodeField $node @("ResourceType", "resourceType", "RssType", "rssType", "Type", "type") $null
            $rKind = Resolve-AutoFarmResourceKind $rRaw
            if ($rKind -le 0 -or (-not (Test-AutoFarmResourceEnabled $rKind $cfg))) { continue }

            $remRaw = Get-AutoFarmNodeField $node @("Remain", "remain") 0
            $remain = [double]$remRaw
            if ($remain -le 0 -or $remain -lt $minRss) { continue }

            $nx = [double](Get-AutoFarmNodeField $node @("X", "x") 0)
            $ny = [double](Get-AutoFarmNodeField $node @("Y", "y") 0)
            $dx = $nx - $cx
            $dy = $ny - $cy
            $distSq = ($dx * $dx) + ($dy * $dy)
            if ($distSq -gt $maxDistSq) { continue }

            $lv = [int](Get-AutoFarmNodeField $node @("Lv", "lv", "Level", "level") 0)
            $cand = @{ Node = $node; DistSq = $distSq; Remain = $remain; Lv = $lv; CharId = $cid }
            if (& $isBetterCandidate $cand $bestAlly) {
                $bestAlly = $cand
            }
        }
        if ($null -ne $bestAlly) {
            return $bestAlly.Node
        }
    }

    # 2. R4 fallback: nearest eligible normal resource node across all enabled types
    if ($null -ne $NormalNodes) {
        $bestNorm = $null
        foreach ($node in @($NormalNodes)) {
            if ($null -eq $node) { continue }
            $cidRaw = Get-AutoFarmNodeField $node @("CharId", "charId") 0
            $cid = 0L
            try { $cid = [long]$cidRaw } catch { $cid = 0L }
            if ($cid -le 0) { continue }
            if ($busySet.Contains($cid) -or $badSet.Contains($cid) -or $claimSet.Contains($cid)) { continue }

            $destroyed = Get-AutoFarmNodeField $node @("Destroyed", "destroyed") $false
            if ([bool]$destroyed) { continue }
            $stateStr = [string](Get-AutoFarmNodeField $node @("State", "state", "DurabilityState", "durabilityState") "")
            if ($stateStr -ieq "Destroyed") { continue }

            $activeVal = Get-AutoFarmNodeField $node @("Active", "active") $null
            if ($null -ne $activeVal -and (-not [bool]$activeVal)) { continue }

            $rRaw = Get-AutoFarmNodeField $node @("ResourceType", "resourceType", "RssType", "rssType", "Type", "type") $null
            $rKind = Resolve-AutoFarmResourceKind $rRaw
            if ($rKind -le 0 -or (-not (Test-AutoFarmResourceEnabled $rKind $cfg))) { continue }

            if ($terrMode -eq 2) {
                $tAidRaw = Get-AutoFarmNodeField $node @("TerritoryAllianceId", "territoryAllianceId", "AllianceId", "allianceId") 0
                $tAid = 0L
                try { $tAid = [long]$tAidRaw } catch { $tAid = 0L }
                if ($tAid -ne 0 -and ($MyAllianceId -le 0 -or $tAid -ne $MyAllianceId)) { continue }
            }

            $remRaw = Get-AutoFarmNodeField $node @("Remain", "remain") 0
            $remain = [double]$remRaw
            if ($remain -le 0 -or $remain -lt $minRss) { continue }

            $nx = [double](Get-AutoFarmNodeField $node @("X", "x") 0)
            $ny = [double](Get-AutoFarmNodeField $node @("Y", "y") 0)
            $dx = $nx - $cx
            $dy = $ny - $cy
            $distSq = ($dx * $dx) + ($dy * $dy)
            if ($distSq -gt $maxDistSq) { continue }

            $lv = [int](Get-AutoFarmNodeField $node @("Lv", "lv", "Level", "level") 0)
            $cand = @{ Node = $node; DistSq = $distSq; Remain = $remain; Lv = $lv; CharId = $cid }
            if (& $isBetterCandidate $cand $bestNorm) {
                $bestNorm = $cand
            }
        }
        if ($null -ne $bestNorm) {
            return $bestNorm.Node
        }
    }

    return $null
}

function Get-OptimalFarmTroopAllocation {
    param(
        [double]$NodeRemain = 0,
        $ResourceType = 1,
        [int]$HeroCap = 0,
        [int]$OpenSlots = 1,
        $UnitStacks = @(),
        [double]$LoadRatio = 0,
        [double]$LoadBuff = 0.0
    )

    $totalIdle = 0L
    $validStacks = New-Object 'System.Collections.Generic.List[object]'
    foreach ($st in @($UnitStacks)) {
        if ($null -eq $st) { continue }
        $cnt = 0
        try { $cnt = [int](Get-AutoFarmNodeField $st @("UnitCount", "unitCount", "Count", "count") 0) } catch { $cnt = 0 }
        $uLoad = 0.0
        try { $uLoad = [double](Get-AutoFarmNodeField $st @("UnitLoad", "unitLoad", "Load", "load") 0) } catch { $uLoad = 0.0 }
        if ($cnt -gt 0 -and $uLoad -gt 0 -and (-not [double]::IsNaN($uLoad)) -and (-not [double]::IsInfinity($uLoad))) {
            $totalIdle += $cnt
            [void]$validStacks.Add($st)
        }
    }

    if ($HeroCap -le 0 -or $totalIdle -le 0 -or [double]::IsNaN($NodeRemain) -or [double]::IsInfinity($NodeRemain) -or $NodeRemain -le 0 -or $validStacks.Count -eq 0) {
        return @{
            Units         = @()
            TotalUnits    = 0
            EstimatedLoad = 0
            RequiredLoad  = 0
            SlotCap       = 0
        }
    }

    [void]$OpenSlots
    $slotCap = [int]$HeroCap

    $safeLoadBuff = if ([double]::IsNaN($LoadBuff) -or [double]::IsInfinity($LoadBuff)) { 0.0 } else { [double]$LoadBuff }
    $bufFactor = 1.0 + [math]::Max(0.0, $safeLoadBuff)
    if ($bufFactor -le 0) { $bufFactor = 1.0 }

    $effRatio = if ((-not [double]::IsNaN($LoadRatio)) -and (-not [double]::IsInfinity($LoadRatio)) -and ($LoadRatio -gt 0)) {
        [double]$LoadRatio
    } else {
        $rk = Resolve-AutoFarmResourceKind $ResourceType
        switch ($rk) {
            1 { 1.0 }
            2 { 1.0 }
            3 { 1.4 }
            4 { 2.0 }
            default { 1.0 }
        }
    }

    $rawReqLoad = 1.01 * [double]$NodeRemain * $effRatio
    $requiredLoad = if ([double]::IsNaN($rawReqLoad) -or $rawReqLoad -le 0) {
        0L
    } elseif ([double]::IsInfinity($rawReqLoad) -or $rawReqLoad -ge [double][long]::MaxValue) {
        [long]::MaxValue
    } else {
        [long][math]::Ceiling($rawReqLoad)
    }

    $sortableStacks = New-Object 'System.Collections.Generic.List[object]'
    $origIdx = 0
    foreach ($st in $validStacks) {
        $isSiegeVal = Get-AutoFarmNodeField $st @("IsSiege", "isSiege") $null
        $uTypeVal   = [string](Get-AutoFarmNodeField $st @("UnitType", "unitType") "")
        $isSiege    = if ($null -ne $isSiegeVal) { [bool]$isSiegeVal } else { ($uTypeVal -match '^Siege$') }
        $tierVal    = Get-AutoFarmNodeField $st @("Tier", "tier") $null
        $tierNum    = 1
        if ($null -ne $tierVal -and "$tierVal" -ne "") {
            try {
                $parsedTier = [int]$tierVal
                if ($parsedTier -gt 0) { $tierNum = $parsedTier }
            } catch { $tierNum = 1 }
        }
        $uIdRaw = Get-AutoFarmNodeField $st @("UnitId", "unitId", "Id", "id") 0
        $uIdNum = 0L
        if ($null -ne $uIdRaw -and "$uIdRaw" -ne "") {
            try { $uIdNum = [long]$uIdRaw } catch { $uIdNum = 0L }
        }
        [void]$sortableStacks.Add([pscustomobject]@{
            Stack     = $st
            SiegeRank = $(if ($isSiege) { 0 } else { 1 })
            Tier      = $tierNum
            UnitIdNum = $uIdNum
            OrigIdx   = $origIdx
        })
        $origIdx++
    }

    $orderedWrappers = @($sortableStacks | Sort-Object -Property SiegeRank, Tier, UnitIdNum, OrigIdx)

    $accUnits = 0
    $accLoad  = 0.0
    $unitsOut = New-Object 'System.Collections.Generic.List[hashtable]'

    foreach ($w in $orderedWrappers) {
        if ($accUnits -ge $slotCap) { break }
        $remLoad = [double]$requiredLoad - $accLoad
        if ($remLoad -le 0) { break }

        $st     = $w.Stack
        $uCount = [int](Get-AutoFarmNodeField $st @("UnitCount", "unitCount", "Count", "count") 0)
        $uLoad  = [double](Get-AutoFarmNodeField $st @("UnitLoad", "unitLoad", "Load", "load") 0)
        $effLoad = $uLoad * $bufFactor
        if ($uCount -le 0 -or $uLoad -le 0 -or $effLoad -le 0 -or [double]::IsNaN($effLoad) -or [double]::IsInfinity($effLoad)) { continue }

        $needUnits = [math]::Ceiling($remLoad / $effLoad)
        $capLeft   = [double]($slotCap - $accUnits)
        $take      = [int][math]::Min([double]$uCount, [math]::Min($capLeft, $needUnits))
        if ($take -gt 0) {
            $accUnits += $take
            $accLoad  += ($take * $effLoad)
            $uId       = Get-AutoFarmNodeField $st @("UnitId", "unitId", "Id", "id") 0
            $uType     = [string](Get-AutoFarmNodeField $st @("UnitType", "unitType") "")
            $isSiegeV  = Get-AutoFarmNodeField $st @("IsSiege", "isSiege") $null
            $isSiegeB  = if ($null -ne $isSiegeV) { [bool]$isSiegeV } else { ($uType -match '^Siege$') }
            [void]$unitsOut.Add(@{
                UnitId    = $uId
                UnitType  = $uType
                IsSiege   = $isSiegeB
                UnitCount = $take
                UnitLoad  = $uLoad
            })
        }
    }

    $estLoadVal = if ([double]::IsNaN($accLoad) -or $accLoad -le 0) {
        0L
    } elseif ([double]::IsInfinity($accLoad) -or $accLoad -ge [double][long]::MaxValue) {
        [long]::MaxValue
    } else {
        [long][math]::Round($accLoad)
    }

    return @{
        Units         = $unitsOut.ToArray()
        TotalUnits    = [int]$accUnits
        EstimatedLoad = $estLoadVal
        RequiredLoad  = $requiredLoad
        SlotCap       = [int]$slotCap
    }
}

function Get-FarmHarvestConfigSummaryText {
    $farmEn = if ($script:FarmConfig    -and $null -ne $script:FarmConfig.Enabled)    { [bool]$script:FarmConfig.Enabled }    else { $true }
    $harvEn = if ($script:HarvestConfig -and $null -ne $script:HarvestConfig.Enabled) { [bool]$script:HarvestConfig.Enabled } else { $true }
    if ((-not $farmEn) -and (-not $harvEn)) { $farmEn = $true }
    $parts = @()
    if ($farmEn) { $parts += ((U "Farm: ") + (Get-FarmConfigSummaryText)) }
    if ($harvEn) {
        $hSum = if (Get-Command Get-HarvestConfigSummaryText -ErrorAction SilentlyContinue) {
            Get-HarvestConfigSummaryText
        } else {
            U "T\u1ea5t c\u1ea3 (L\u00faa/G\u1ed7/\u0110\u00e1/V\u00e0ng)"
        }
        $parts += ((U "Thu ho\u1ea1ch: ") + $hSum)
    }
    return ($parts -join " + ")
}

function Invoke-AutoFarmHarvestStepForBox([string]$accName, [bool]$forceImmediate = $false) {
    if ((Get-Command Test-IsBoxPureManualMode -ErrorAction SilentlyContinue) -and (Test-IsBoxPureManualMode $accName)) { return }
    $farmEn = if ($script:FarmConfig    -and $null -ne $script:FarmConfig.Enabled)    { [bool]$script:FarmConfig.Enabled }    else { $true }
    $harvEn = if ($script:HarvestConfig -and $null -ne $script:HarvestConfig.Enabled) { [bool]$script:HarvestConfig.Enabled } else { $true }
    if ((-not $farmEn) -and (-not $harvEn)) { $farmEn = $true }
    if ($farmEn) { Invoke-AutoFarmStepForBox $accName $forceImmediate }
    if ($harvEn -and (Get-Command Invoke-AutoHarvestStepForBox -ErrorAction SilentlyContinue)) {
        Invoke-AutoHarvestStepForBox $accName $forceImmediate
    }
}

function Get-FarmConfigSummaryText {
    $resNames = @()
    if ($script:FarmConfig.FarmFood)  { $resNames += (U "L\u00faa") }
    if ($script:FarmConfig.FarmWood)  { $resNames += (U "G\u1ed7") }
    if ($script:FarmConfig.FarmStone) { $resNames += (U "\u0110\u00e1") }
    if ($script:FarmConfig.FarmGold)  { $resNames += (U "V\u00e0ng") }
    $resText = if ($resNames.Count -eq 4) {
        (U "\u01afu ti\u00ean g\u1ea7n nh\u1ea5t (L\u00faa/G\u1ed7/\u0110\u00e1/V\u00e0ng)")
    } elseif ($resNames.Count -gt 0) {
        (U "G\u1ea7n nh\u1ea5t (") + ($resNames -join "/") + ")"
    } else {
        (U "Ch\u01b0a ch\u1ecdn m\u1ecf")
    }
    $fAlly = if ($null -ne $script:FarmConfig.FarmAllianceRss) { [bool]$script:FarmConfig.FarmAllianceRss } else { $true }
    $modeText = if ($script:FarmConfig.TerritoryMode -eq 2) {
        (U "Tr\u00e1nh l\u00e3nh th\u1ed5 LM kh\u00e1c")
    } else {
        (U "Farm t\u1ef1 do")
    }
    $maxKm  = if ($null -ne $script:FarmConfig.MaxDistKm -and [int]$script:FarmConfig.MaxDistKm -gt 0) { [int]$script:FarmConfig.MaxDistKm } else { 50 }
    $minRss = if ($null -ne $script:FarmConfig.MinRssRemain -and [int]$script:FarmConfig.MinRssRemain -ge 0) { [int]$script:FarmConfig.MinRssRemain } else { 100 }
    $parts = @($resText)
    if ($fAlly) { $parts += "Farm RSS LM" }
    $parts += $modeText
    $parts += "<=${maxKm}km"
    $parts += ">=$minRss TN"
    return ($parts -join " | ")
}

function Invoke-AutoFarmStepForBox([string]$accName, [bool]$forceImmediate = $false) {
    if ((Get-Command Test-IsBoxPureManualMode -ErrorAction SilentlyContinue) -and (Test-IsBoxPureManualMode $accName)) { return }
    $running = Get-RunningAccountProcesses
    if (-not $running.ContainsKey($accName)) {
        if ($forceImmediate) {
            Write-AppLog $accName (U "[Farm T\u00e0i Nguy\u00ean Ng\u1ea7m] Box ch\u01b0a m\u1edf Game. H\u00e3y b\u1ea5m [\u25b6 M\u1edf Box] tr\u01b0\u1edbc!")
        }
        return
    }

    [void](Enable-BoxDirectAutoFarmSave $accName)
    $sv = Get-BoxScoutSaveState $accName

    if (-not $script:FarmBoxState.ContainsKey($accName)) {
        $script:FarmBoxState[$accName] = @{
            LastFarmDispatches = $sv.FarmDispatches
            TotalFarmTrips     = $sv.FarmDispatches
            AnnouncedFarm      = $false
        }
    }
    $fst = $script:FarmBoxState[$accName]

    if ($sv.FarmDispatches -lt $fst.LastFarmDispatches) {
        $fst.LastFarmDispatches = 0
    }

    $cfgSum = Get-FarmConfigSummaryText

    if ($forceImmediate -or (-not $fst.AnnouncedFarm)) {
        $fst.AnnouncedFarm = $true
        $descPart = if ($sv.LastFarmDesc -ne "") { (U " | M\u1ecf g\u1ea7n nh\u00e0 nh\u1ea5t: ") + $sv.LastFarmDesc } else { "" }
        Write-AppLog $accName ((U "[Farm T\u00e0i Nguy\u00ean Ng\u1ea7m] [") + $cfgSum + (U "] \u0110\u1ed9i qu\u00e2n: ") + $sv.FarmActiveMarches + "/" + $sv.FarmMaxMarches + (U " \u0111\u1ea1o | T\u01b0\u1edbng r\u1ea3nh: ") + $sv.FarmIdleHeroes + (U " | L\u00ednh r\u1ea3nh: ") + $sv.FarmIdleUnits + $descPart)
    }

    if ($sv.FarmDispatches -gt $fst.LastFarmDispatches) {
        $delta = $sv.FarmDispatches - $fst.LastFarmDispatches
        $fst.TotalFarmTrips    += $delta
        $fst.LastFarmDispatches = $sv.FarmDispatches
        $descPart = if ($sv.LastFarmDesc -ne "") { $sv.LastFarmDesc } else { (U "M\u1ecf t\u00e0i nguy\u00ean g\u1ea7n nh\u00e0 nh\u1ea5t") }
        Write-AppLog $accName ((U "[Farm T\u00e0i Nguy\u00ean Ng\u1ea7m] \u0110\u00e3 \u0111i\u1ec1u qu\u00e2n \u0111i thu th\u1eadp m\u1ecf g\u1ea7n nh\u00e0 nh\u1ea5t (L\u01b0\u1ee3t #") + $fst.TotalFarmTrips + "): " + $descPart + " [" + $cfgSum + "]" + (U " | \u0110ang ch\u1ea1y: ") + $sv.FarmActiveMarches + "/" + $sv.FarmMaxMarches + (U " \u0111\u1ea1o"))
    }
}

$script:BarbConfig = @{
    TargetLv    = 0      # 0 = Tu dong cap cao nhat da mo (PveHandler:GetBarLevel), 1..55 = Cap toi da tu chon
    MaxMarches  = 1      # So dao quan di san quai toi da (1..5, mac dinh 1 de nhuong cac dao khac di Farm)
    MaxDistKm   = 40     # Pham vi tim kiem quai toi da (km)
    SafetyPct   = 125    # He so dieu linh vua du (125% suc manh de xuat cua Game -> thang nhanh, it thuong vong, khong thua linh)
    StayAfter   = $true  # Dung lai ban do san tiep (giam the luc AP moi tran lien tiep)
    UseVice     = $true  # Kem Pho tuong khi du sao (>= 3 sao) de tang sat thuong & nhan EXP mien phi
    UseApItem   = $false # Tu dung binh The luc (AP) mien phi co san trong tui khi het AP (0 ton Gem)
    ClaimReward = $true  # Tu dong nhan qua Ha dau, Nhiem vu Quai/AP, Thu chien loi pham & Radar
}
$script:BarbBoxState = @{}

function Get-BarbConfigSummaryText {
    $lvTxt = if ($null -ne $script:BarbConfig.TargetLv -and [int]$script:BarbConfig.TargetLv -gt 0) {
        "Lv1.." + [int]$script:BarbConfig.TargetLv
    } else {
        (U "C\u1ea5p Max")
    }
    $maxM  = if ($null -ne $script:BarbConfig.MaxMarches -and [int]$script:BarbConfig.MaxMarches -ge 1) { [int]$script:BarbConfig.MaxMarches } else { 1 }
    $maxKm = if ($null -ne $script:BarbConfig.MaxDistKm  -and [int]$script:BarbConfig.MaxDistKm  -gt 0) { [int]$script:BarbConfig.MaxDistKm }  else { 40 }
    $sfPct = if ($null -ne $script:BarbConfig.SafetyPct  -and [int]$script:BarbConfig.SafetyPct  -ge 100) { [int]$script:BarbConfig.SafetyPct } else { 125 }
    $tags  = @($lvTxt, ("$maxM " + (U "\u0111\u1ea1o")), "<=${maxKm}km", (U "L\u00ednh v\u1eeba \u0111\u1ee7 ") + "${sfPct}%")
    if ($script:BarbConfig.StayAfter)   { $tags += (U "S\u0103n n\u1ed1i chu\u1ed7i") }
    if ($script:BarbConfig.UseApItem)   { $tags += (U "B\u00ecnh AP t\u00fai") }
    if ($script:BarbConfig.ClaimReward) { $tags += (U "Nh\u1eadn qu\u00e0") }
    return ($tags -join " | ")
}

function Invoke-AutoBarbStepForBox([string]$accName, [bool]$forceImmediate = $false) {
    if ((Get-Command Test-IsBoxPureManualMode -ErrorAction SilentlyContinue) -and (Test-IsBoxPureManualMode $accName)) { return }
    $running = Get-RunningAccountProcesses
    if (-not $running.ContainsKey($accName)) {
        if ($forceImmediate) {
            Write-AppLog $accName (U "[Auto \u0110\u00e1nh Qu\u00e1i] Box ch\u01b0a m\u1edf Game. H\u00e3y b\u1ea5m [\u25b6 B\u1eaft \u0110\u1ea7u] tr\u01b0\u1edbc!")
        }
        return
    }

    [void](Enable-BoxDirectAutoBarbSave $accName)
    $sv = Get-BoxScoutSaveState $accName

    if (-not $script:BarbBoxState.ContainsKey($accName)) {
        $script:BarbBoxState[$accName] = @{
            LastDispatches = [int]$sv.BarbDispatches
            LastRewards    = [int]$sv.BarbRewardCnt
            TotalTrips     = [int]$sv.BarbDispatches
            AnnouncedBarb  = $false
            LastLowApWarn  = [DateTime]::MinValue
        }
    }
    $bst = $script:BarbBoxState[$accName]

    if ([int]$sv.BarbDispatches -lt $bst.LastDispatches) { $bst.LastDispatches = 0 }
    if ([int]$sv.BarbRewardCnt  -lt $bst.LastRewards)    { $bst.LastRewards    = 0 }

    $cfgSum = Get-BarbConfigSummaryText

    if ($forceImmediate -or (-not $bst.AnnouncedBarb)) {
        $bst.AnnouncedBarb = $true
        $apPart = if ($sv.BarbMaxAp -gt 0) { " | AP: $($sv.BarbCurAp)/$($sv.BarbMaxAp)" } else { "" }
        $lvPart = if ($sv.BarbUnlockedLv -gt 0) { (U " | Qu\u00e1i m\u1edf: Lv") + $sv.BarbUnlockedLv } else { "" }
        Write-AppLog $accName ((U "[Auto \u0110\u00e1nh Qu\u00e1i] [") + $cfgSum + (U "] \u0110\u1ea1o s\u0103n: ") + $sv.BarbActiveMarches + "/" + $sv.BarbMaxMarches + $lvPart + $apPart)
    }

    if ([int]$sv.BarbDispatches -gt $bst.LastDispatches) {
        $delta = [int]$sv.BarbDispatches - $bst.LastDispatches
        $bst.TotalTrips     += $delta
        $bst.LastDispatches  = [int]$sv.BarbDispatches
        $descB = if ($sv.LastBarbDesc -ne "") { $sv.LastBarbDesc } else { (U "Qu\u00e1i man r\u1ee3 g\u1ea7n nh\u00e0") }
        Write-AppLog $accName ((U "[Auto \u0110\u00e1nh Qu\u00e1i] \u0110\u00e3 \u0111i\u1ec1u l\u00ednh v\u1eeba \u0111\u1ee7 \u0111\u00e1nh qu\u00e1i (Tr\u1eadn #") + $bst.TotalTrips + "): " + $descB + (U " | AP: ") + $sv.BarbCurAp + "/" + $sv.BarbMaxAp)
    }

    if ([int]$sv.BarbRewardCnt -gt $bst.LastRewards) {
        $rDelta = [int]$sv.BarbRewardCnt - $bst.LastRewards
        $bst.LastRewards = [int]$sv.BarbRewardCnt
        $rwDesc = if ($sv.LastBarbRewardDesc -ne "") { $sv.LastBarbRewardDesc } else { (U "Chi\u1ebfn l\u1ee3i ph\u1ea9m & Nhi\u1ec7m v\u1ee5 Qu\u00e1i") }
        Write-AppLog $accName ((U "[Auto \u0110\u00e1nh Qu\u00e1i] \u0110\u00e3 nh\u1eadn qu\u00e0 (+") + $rDelta + "): " + $rwDesc + (U " (T\u1ed5ng qu\u00e0: ") + $sv.BarbRewardCnt + ")")
    }
}
