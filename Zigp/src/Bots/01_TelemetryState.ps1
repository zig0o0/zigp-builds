# ==============================================================================
# BOTS 01: REAL-TIME GAME LOG TELEMETRY & SESSION COMPLETION EVALUATOR
# ==============================================================================
function Format-ScoutStateName([int]$stCode) {
    switch ($stCode) {
        1 { return (U "Trong tr\u1ea1i") }
        2 { return (U "\u0110ang m\u1edf s\u01b0\u01a1ng") }
        3 { return (U "\u0110ang t\u1edbi hang") }
        4 { return (U "\u0110ang v\u1ec1 tr\u1ea1i") }
        5 { return (U "\u0110ang d\u00f2 hang") }
        8 { return (U "\u0110\u00f3ng qu\u00e2n") }
        default { return (U "Tr\u1ea1ng th\u00e1i #") + $stCode }
    }
}

function Format-TrainSlotName([int]$slot, [bool]$short = $false) {
    switch ($slot) {
        1 { if ($short) { return (U "B\u1ed9") }   else { return (U "B\u1ed9 binh") } }
        2 { if ($short) { return (U "Cung") } else { return (U "Cung th\u1ee7") } }
        3 { if ($short) { return (U "K\u1ef5") }   else { return (U "K\u1ef5 binh") } }
        4 { if ($short) { return "Xe" }            else { return (U "Xe c\u00f4ng th\u00e0nh") } }
        default { return ((U "Tr\u1ea1i #") + $slot) }
    }
}

function Format-TrainDetailSummary([string]$raw) {
    if (-not $raw) { return "" }
    $segs = $raw.Split("|")
    $out = @()
    foreach ($seg in $segs) {
        if (-not $seg) { continue }
        $p = $seg.Split(":")
        if ($p.Count -lt 3) { continue }
        $sl = 0
        [void][int]::TryParse($p[0], [ref]$sl)
        $sName = Format-TrainSlotName $sl $true
        $stKey = $p[1]
        $val   = 0
        [void][int]::TryParse($p[2], [ref]$val)
        if ($stKey -eq "NORSS") {
            $out += "$sName(" + (U "Thi\u1ebfu TN") + ")"
        } elseif ($stKey -eq "OFF") {
            $out += "$sName(" + (U "T\u1eaft") + ")"
        } elseif ($stKey -eq "QUEUE") {
            $out += "$sName(" + (U "\u0110ang \u0111\u1eb7t ") + $val + ")"
        } elseif ($stKey -eq "IDLE") {
            $out += "$sName(" + (U "Ch\u1edd luy\u1ec7n") + ")"
        } else {
            $tStr = if ($val -le 0) {
                (U "Xong")
            } elseif ($val -ge 60) {
                ([int][Math]::Ceiling($val / 60.0)).ToString() + "p"
            } else {
                "$($val)s"
            }
            $out += "$sName($stKey - $tStr)"
        }
    }
    return ($out -join " | ")
}

if (-not $script:ScoutStateFileCache)  { $script:ScoutStateFileCache  = [hashtable]::Synchronized((New-Object System.Collections.Hashtable ([System.StringComparer]::OrdinalIgnoreCase))) }
if (-not $script:ScoutMailReportCache) { $script:ScoutMailReportCache = [hashtable]::Synchronized((New-Object System.Collections.Hashtable ([System.StringComparer]::OrdinalIgnoreCase))) }
if (-not $script:LiveTelemetryCache)     { $script:LiveTelemetryCache     = [hashtable]::Synchronized((New-Object System.Collections.Hashtable ([System.StringComparer]::OrdinalIgnoreCase))) }
if (-not $script:PrefetchedLogDataCache) { $script:PrefetchedLogDataCache = [hashtable]::Synchronized((New-Object System.Collections.Hashtable ([System.StringComparer]::OrdinalIgnoreCase))) }

function Set-BoundedTelemetryCacheEntry($cacheMap, [string]$key, $value, [int]$maxEntries = 256) {
    if ($null -eq $cacheMap -or (-not $key)) { return }
    [System.Threading.Monitor]::Enter($cacheMap.SyncRoot)
    try {
        if (-not $cacheMap.ContainsKey($key) -and $cacheMap.Count -ge $maxEntries) {
            $dropCnt = [Math]::Max(1, [int]($maxEntries / 4))
            $keysCopy = @($cacheMap.Keys)
            for ($di = 0; $di -lt [Math]::Min($dropCnt, $keysCopy.Count); $di++) {
                [void]$cacheMap.Remove($keysCopy[$di])
            }
        }
        $cacheMap[$key] = $value
    } finally {
        [System.Threading.Monitor]::Exit($cacheMap.SyncRoot)
    }
}

function ConvertFrom-AutoFarmHeroIdCsv([string]$csv) {
    if ([string]::IsNullOrWhiteSpace($csv)) { return ,([int[]]@()) }
    $list = New-Object System.Collections.Generic.List[int]
    $seen = New-Object 'System.Collections.Generic.HashSet[int]'
    foreach ($tok in ($csv -split ',')) {
        if ([string]::IsNullOrWhiteSpace($tok)) { continue }
        $hid = 0
        if ([int]::TryParse($tok.Trim(), [ref]$hid) -and $hid -gt 0) {
            if ($seen.Add($hid)) {
                [void]$list.Add($hid)
            }
        }
    }
    return ,([int[]]$list.ToArray())
}

function Resolve-AutoFarmActiveHeroIds([bool]$hasCsvField, [int[]]$csvHeroIds, [int]$activeMarches, [int[]]$recentDispatchIds) {
    if ($hasCsvField) {
        if ($null -eq $csvHeroIds) { return ,([int[]]@()) }
        return ,([int[]]@($csvHeroIds))
    }
    if ($activeMarches -le 0 -or $null -eq $recentDispatchIds -or $recentDispatchIds.Count -eq 0) {
        return ,([int[]]@())
    }
    $pickedRev = New-Object System.Collections.Generic.List[int]
    $seen = New-Object 'System.Collections.Generic.HashSet[int]'
    for ($i = $recentDispatchIds.Count - 1; $i -ge 0; $i--) {
        $hid = [int]$recentDispatchIds[$i]
        if ($hid -le 0) { continue }
        if ($seen.Add($hid)) {
            [void]$pickedRev.Add($hid)
            if ($pickedRev.Count -ge $activeMarches) { break }
        }
    }
    if ($pickedRev.Count -eq 0) { return ,([int[]]@()) }
    $pickedRev.Reverse()
    return ,([int[]]$pickedRev.ToArray())
}

function Get-FarmGatheringCommanderDisplayModel($svScout) {
    $actMarches = 0
    $maxMarches = 0
    $rawIds = @()
    if ($null -ne $svScout) {
        if ($null -ne $svScout.FarmActiveMarches) { $actMarches = [int]$svScout.FarmActiveMarches }
        if ($null -ne $svScout.FarmMaxMarches)    { $maxMarches = [int]$svScout.FarmMaxMarches }
        if ($null -ne $svScout.FarmActiveHeroIds) { $rawIds = @($svScout.FarmActiveHeroIds) }
    }

    $rootForAssets = if ($Global:ToolRoot) { [string]$Global:ToolRoot } elseif ($ToolRoot) { [string]$ToolRoot } else { "" }
    $portraitsDir = if ($rootForAssets) {
        Join-Path $rootForAssets "assets\icons\portraits"
    } elseif (("RoKWin32" -as [type]) -and [RoKWin32]::IconsDir) {
        Join-Path ([RoKWin32]::IconsDir) "portraits"
    } else {
        "assets\icons\portraits"
    }

    $hasCatalogFn = [bool](Get-Command Get-CommanderCatalogInfo -ErrorAction SilentlyContinue)
    $cmds = New-Object System.Collections.Generic.List[object]
    $seen = New-Object 'System.Collections.Generic.HashSet[int]'
    foreach ($idRaw in $rawIds) {
        $hid = 0
        if (-not [int]::TryParse([string]$idRaw, [ref]$hid) -or $hid -le 0) { continue }
        if (-not $seen.Add($hid)) { continue }

        $hName = "Hero #$hid"
        if ($hasCatalogFn) {
            try {
                $ci = Get-CommanderCatalogInfo $hid
                if ($ci -and $ci.Name) { $hName = [string]$ci.Name }
            } catch {}
        }
        $pPath = Join-Path $portraitsDir ("hero_" + $hid + ".png")
        $hasFile = [System.IO.File]::Exists($pPath)
        [void]$cmds.Add(@{
            HeroId          = [int]$hid
            Name            = [string]$hName
            PortraitPath    = [string]$pPath
            HasPortraitFile = [bool]$hasFile
        })
    }

    return @{
        ActiveMarches = [int]$actMarches
        MaxMarches    = [int]$maxMarches
        Commanders    = @($cmds.ToArray())
    }
}

function Get-BoxScoutSaveState([string]$accName) {
    $nowUtc = [DateTime]::UtcNow
    if ($script:ScoutStateFileCache.ContainsKey($accName)) {
        $cEntry = $script:ScoutStateFileCache[$accName]
        if ($null -ne $cEntry -and ($nowUtc - $cEntry.CheckedAt).TotalMilliseconds -lt 3500) {
            return $cEntry.State
        }
    }

    $saveDir = "$AccountsRoot\$accName\save"
    $mailDir = "$saveDir\mailcache"
    $logTxt  = "$saveDir\log.txt"

    $prefEntry = $null
    if ($script:PrefetchedLogDataCache -and $script:PrefetchedLogDataCache.ContainsKey($accName)) {
        $pf = $script:PrefetchedLogDataCache[$accName]
        if ($null -ne $pf -and ($nowUtc - $pf.CapturedUtc).TotalMilliseconds -lt 4000) {
            $prefEntry = $pf
        }
    }

    $logStamp  = if ($prefEntry -and $prefEntry.LogStamp) { [string]$prefEntry.LogStamp } else { [RoKWin32]::GetFileStampFast($logTxt) }
    $mailStamp = if ($prefEntry -and $prefEntry.MailStamp) { [string]$prefEntry.MailStamp } else { [RoKWin32]::GetDirStampFast($mailDir) }
    $fullStamp = "$logStamp|$mailStamp"

    if ($script:ScoutStateFileCache.ContainsKey($accName)) {
        $cEntry = $script:ScoutStateFileCache[$accName]
        if ($null -ne $cEntry -and $cEntry.Stamp -eq $fullStamp) {
            $cEntry.CheckedAt = $nowUtc
            return $cEntry.State
        }
    }

    $fogDispatches  = 0
    $fogTries       = 0
    $scoutUpdateNtf = 0
    $completedNtf   = 0
    $lastTargetPos  = ""
    $lastExplorePct = ""
    $lastAckCode    = ""
    $inCity         = $false
    $isInGame       = $false
    $realScoutLimit = 0
    $scoutsByIdx    = @{}
    $farmActive     = 0
    $farmLimit      = 1
    $farmIdleHeros  = 0
    $farmIdleUnits  = 0
    $farmDispatches = 0
    $farmAcks       = 0
    $lastFarmDesc   = ""
    $farmStatHasHeroCsv = $false
    $farmActiveHeroIds  = [int[]]@()
    $farmRecentHeroIds  = New-Object System.Collections.Generic.List[int]
    $barbActive     = 0
    $barbLimit      = 1
    $barbUnlockedLv = 1
    $barbCurAp      = 0
    $barbMaxAp      = 1000
    $barbDispatches = 0
    $barbAcks       = 0
    $barbRewardCnt  = 0
    $barbStatus     = ""
    $lastBarbDesc   = ""
    $lastBarbRwDesc = ""
    $reapCount      = 0
    $reapTotalBld   = 0
    $reapReadyBld   = 0
    $reapFood       = 0L
    $reapWood       = 0L
    $reapStone      = 0L
    $reapGold       = 0L
    $lastReapDesc   = ""
    $trainActiveBld    = 0
    $trainTotalBld     = 0
    $trainReadyCollect = 0
    $trainIdlePending  = 0
    $trainNoRssBld     = 0
    $trainCollectCnt   = 0
    $trainStartCnt     = 0
    $trainDetailRaw    = ""
    $lastTrainDesc     = ""
    $healState         = ""
    $healActiveCnt     = 0
    $healWoundedCnt    = 0
    $healRemSec        = 0
    $healStartCnt      = 0
    $healCollectCnt    = 0
    $lastHealDesc      = ""
    $caveInvestigated  = 0
    $caveDiscovered    = 0
    $caveTotalMap      = 0
    $cavePending       = 0
    $caveActiveScouts  = 0
    $caveScoutLimit    = 0
    $caveDispatches    = 0
    $caveAcks          = 0
    $lastCaveDesc      = ""
    $vilVisited        = 0
    $vilDiscovered     = 0
    $vilPending        = 0
    $vilClaimed        = 0
    $mailClaimed       = 0
    $mailUnclaimed     = 0
    $buildChLv         = 0
    $buildTargetLv     = 25
    $buildBusyQueues   = 0
    $buildTotalQueues  = 1
    $buildMinRemSec    = 0
    $buildStatus       = ""
    $buildFocusName    = ""
    $buildFocusLv      = 0
    $buildFromLv       = -1
    $buildActionCnt    = 0
    $lastBuildDesc     = ""
    $buildErrMsg       = ""
    $buildQueueDetail  = ""
    $tutSkipCnt        = 0
    $lastTutDesc       = ""
    $giftClaimCnt      = 0
    $giftTotal         = 0
    $giftC1            = 0
    $giftC2            = 0
    $giftC3            = 0
    $giftC4            = 0
    $giftC5            = 0
    $giftC6            = 0
    $lastGiftCat       = ""
    $lastGiftDesc      = ""
    $techCampusLv      = 0
    $techDoneCnt       = 0
    $techTotalPlan     = 0
    $techActive        = 0
    $techSlotMax       = 1
    $techMinRemSec     = 0
    $techStatus        = ""
    $techFocusName     = ""
    $techFocusLv       = 0
    $techFromLv        = -1
    $techExtraLv       = 0
    $techActionCnt     = 0
    $lastTechDesc      = ""
    $cmdOwnedCnt       = 0
    $cmdPlanCnt        = 0
    $cmdDrawCnt        = 0
    $cmdUpgradeCnt     = 0
    $cmdActionCnt      = 0
    $cmdStatus         = ""
    $lastCmdDesc       = ""
    $riftCurStage      = 0
    $riftMaxStage      = 500
    $riftWins          = 0
    $riftHangupCnt     = 0
    $riftActionCnt     = 0
    $riftStatus        = ""
    $clanRole          = ""
    $clanAid           = [long]0
    $clanState         = ""
    $clanAbbr          = ""
    $clanName          = ""
    $clanActionCnt     = 0
    $lastClanCat       = ""
    $lastClanDesc      = ""
    $lastRiftDesc      = ""
    $alliHelpCnt       = 0
    $alliTechCnt       = 0
    $alliGiftCnt       = 0
    $alliActionCnt     = 0
    $alliState         = ""
    $lastAlliCat       = ""
    $lastAlliDesc      = ""
    $alliBuildAid         = [long]0
    $alliBuildCanCreate   = -1
    $alliBuildGrade       = 0
    $alliBuildStatus      = ""
    $alliBuildDispatchCnt = 0
    $alliBuildPlaceCnt    = 0
    $alliBuildLastDesc    = ""
    $marketStatus      = ""
    $marketLeftSec     = 0
    $marketFreeRef     = 0
    $marketMaxRef      = 0
    $marketBoughtRss   = 0
    $marketBoughtGem   = 0
    $marketRefreshes   = 0
    $marketActionCnt   = 0
    $lastMarketDesc    = ""
    $marketLiveGoods   = ""
    $speedupActionCnt  = 0
    $spdBuildCnt       = 0
    $spdTechCnt        = 0
    $spdTrainCnt       = 0
    $lastSpdBuildDesc  = ""
    $lastSpdTechDesc   = ""
    $lastSpdTrainDesc  = ""
    $lastSpeedupCat    = ""
    $lastSpeedupDesc   = ""
    $eventClaimCnt     = 0
    $eventTotal        = 0
    $eventRegularCnt   = 0
    $lastEventDesc     = ""
    $useActionCnt      = 0
    $lastUseDesc       = ""
    $gatherBuffState   = ""
    $gatherBuffItemId  = 0
    $gatherBuffEndSec  = 0L
    $gatherBuffRemSec  = 0L
    $gatherBag8h       = -1
    $gatherBag24h      = -1
    $activeBuffRaw     = ""
    $tasksPaused       = $false
    $accountOpCount    = 0
    $lastAccountOpCode = ""
    $lastAccountOpDetail = ""
    $lastAccountOpStatus = ""
    $lastAccountOpDesc = ""

    if (($prefEntry -and $null -ne $prefEntry.LogLines -and $prefEntry.LogLines.Length -gt 0) -or [System.IO.File]::Exists($logTxt)) {
        try {
            $lines = @()
            if ($prefEntry -and $null -ne $prefEntry.LogLines -and $prefEntry.LogStamp -eq $logStamp) {
                $lines = @($prefEntry.LogLines)
            } else {
                $lines = @([RoKWin32]::ReadFileTailLinesShared($logTxt, 400))
            }
            $lastActRoleIdx = -1
            for ($ri = $lines.Count - 1; $ri -ge 0; $ri--) {
                $rLn = $lines[$ri]
                if ($rLn.IndexOf("AutoFogChar", [System.StringComparison]::Ordinal) -ge 0 -and $rLn.IndexOf("ACTIVE_ROLE", [System.StringComparison]::Ordinal) -ge 0) {
                    $lastActRoleIdx = $ri
                    break
                }
            }
            if ($lastActRoleIdx -gt 0) {
                $lines = @($lines[$lastActRoleIdx..($lines.Count - 1)])
            }
            foreach ($ln in $lines) {
                # Fast Ordinal pre-filter: skips 95%+ of non-bot log lines with ZERO regex overhead
                if ($ln.IndexOf("AutoFog", [System.StringComparison]::Ordinal) -lt 0) {
                    if ($ln.IndexOf("OnEnterCityClick", [System.StringComparison]::Ordinal) -ge 0) { $inCity = $true; $isInGame = $true }
                    elseif ($ln.IndexOf("OnEnterMapClick", [System.StringComparison]::Ordinal) -ge 0) { $inCity = $false; $isInGame = $true }
                    elseif ($ln.IndexOf("role_login", [System.StringComparison]::Ordinal) -ge 0 -or $ln.IndexOf("MemoryUse", [System.StringComparison]::Ordinal) -ge 0) { $isInGame = $true }
                    continue
                }
                # 1. Parse AutoFogStat: {"1":"1/1","2":"2|24|0.652","3":"387,12753","E":"AutoFogStat"}
                if ($ln -match '"E"\s*:\s*"AutoFogStat"') {
                    $isInGame = $true
                    $sIdx = 1; $sLim = 1
                    $buildErrMsg = ""
                    if ($ln -match '"1"\s*:\s*"(\d+)/(\d+)"') {
                        $sIdx = [int]$matches[1]
                        $sLim = [int]$matches[2]
                        if ($sLim -ge 1) { $realScoutLimit = $sLim }
                    }
                    if ($sLim -ge 1 -and $sIdx -le $sLim) {
                        $stCode = 1; $remSec = 0; $rateVal = 0.0
                        if ($ln -match '"2"\s*:\s*"(\d+)\|(-?\d+)\|([\d\.eE\-]+)"') {
                            $stCode  = [int]$matches[1]
                            $remSec  = [Math]::Max(0, [int]$matches[2])
                            $rateVal = [double]$matches[3]
                            if ($rateVal -gt 0.0001) {
                                $pctVal = if ($rateVal -le 1.0) { $rateVal * 100.0 } else { $rateVal / 100.0 }
                                $lastExplorePct = ("{0:N1}%" -f $pctVal)
                            }
                        }
                        $posStr = ""
                        if ($ln -match '"3"\s*:\s*"(-?\d+),(-?\d+)"') {
                            $gx = [Math]::Round([double]$matches[1] / 9.0)
                            $gy = [Math]::Round([double]$matches[2] / 9.0)
                            $posStr = "X:$gx Y:$gy"
                        }
                        $prevTarget = if ($scoutsByIdx.ContainsKey($sIdx)) { $scoutsByIdx[$sIdx].TargetPos } else { $lastTargetPos }
                        $scoutsByIdx[$sIdx] = @{
                            Idx          = $sIdx
                            StateCode    = $stCode
                            StateText    = (Format-ScoutStateName $stCode)
                            RemainingSec = $remSec
                            Pos          = $posStr
                            TargetPos    = $prevTarget
                        }
                    }
                }
                # 2. Parse AutoFogTry: {"1":"1/1","2":"360,12708","3":"333,12717","E":"AutoFogTry"}
                elseif ($ln -match '"E"\s*:\s*"AutoFogTry"') {
                    $fogTries++
                    $isInGame = $true
                    $sIdx = 1
                    $buildErrMsg = ""
                    if ($ln -match '"1"\s*:\s*"(\d+)/(\d+)"') {
                        $sIdx = [int]$matches[1]
                        $sLim = [int]$matches[2]
                        if ($sLim -ge 1) { $realScoutLimit = $sLim }
                    }
                    if ($ln -match '"2"\s*:\s*"(-?\d+),(-?\d+)"') {
                        $tx = [Math]::Round([double]$matches[1] / 9.0)
                        $ty = [Math]::Round([double]$matches[2] / 9.0)
                        $lastTargetPos = "X:$tx Y:$ty"
                        if ($scoutsByIdx.ContainsKey($sIdx)) {
                            $scoutsByIdx[$sIdx].TargetPos = $lastTargetPos
                        }
                    }
                }
                # 3. Parse AutoFogAck: {"1":"1","2":"1","3":"","E":"AutoFogAck"} (error_pb.OK == 1)
                elseif ($ln -match '"E"\s*:\s*"AutoFogAck"') {
                    $isInGame = $true
                    if ($ln -match '"2"\s*:\s*"(\d+)"') {
                        $lastAckCode = $matches[1]
                        if ($lastAckCode -eq "1" -or $lastAckCode -eq "0") {
                            $fogDispatches++
                        }
                    }
                }
                # 4. Parse AutoFogNtf: {"1":"1/1","2":"8|0","3":"333,12717","E":"AutoFogNtf"}
                elseif ($ln -match '"E"\s*:\s*"AutoFogNtf"') {
                    $scoutUpdateNtf++
                    $isInGame = $true
                    $sIdx = 1; $sLim = 0
                    $buildErrMsg = ""
                    if ($ln -match '"1"\s*:\s*"(\d+)/(\d+)"') {
                        $sIdx = [int]$matches[1]
                        $sLim = [int]$matches[2]
                        if ($sLim -ge 1) { $realScoutLimit = $sLim }
                    }
                    if ($sLim -ge 1 -and $sIdx -le $sLim) {
                        $stCode = 1; $rateVal = 0.0
                        if ($ln -match '"2"\s*:\s*"(\d+)\|([\d\.eE\-]+)"') {
                            $stCode  = [int]$matches[1]
                            $rateVal = [double]$matches[2]
                            if ($rateVal -gt 0.0001) {
                                $pctVal = if ($rateVal -le 1.0) { $rateVal * 100.0 } else { $rateVal / 100.0 }
                                $lastExplorePct = ("{0:N1}%" -f $pctVal)
                            }
                            if ($stCode -eq 8 -or $stCode -eq 4) {
                                $completedNtf++
                            }
                        }
                        $posStr = ""
                        if ($ln -match '"3"\s*:\s*"(-?\d+),(-?\d+)"') {
                            $gx = [Math]::Round([double]$matches[1] / 9.0)
                            $gy = [Math]::Round([double]$matches[2] / 9.0)
                            $posStr = "X:$gx Y:$gy"
                        }
                        $prevRem = if ($scoutsByIdx.ContainsKey($sIdx) -and $stCode -eq 2) { $scoutsByIdx[$sIdx].RemainingSec } else { 0 }
                        $prevTgt = if ($scoutsByIdx.ContainsKey($sIdx)) { $scoutsByIdx[$sIdx].TargetPos } else { $lastTargetPos }
                        $scoutsByIdx[$sIdx] = @{
                            Idx          = $sIdx
                            StateCode    = $stCode
                            StateText    = (Format-ScoutStateName $stCode)
                            RemainingSec = $prevRem
                            Pos          = $posStr
                            TargetPos    = $prevTgt
                        }
                    }
                }
                elseif ($ln -match '"E"\s*:\s*"AutoFogFarmStat"') {
                    $isInGame = $true
                    $buildErrMsg = ""
                    $farmStatHasHeroCsv = $false
                    $farmActiveHeroIds  = [int[]]@()
                    if ($ln -match '"1"\s*:\s*"(\d+)/(\d+)"') {
                        $farmActive = [int]$matches[1]
                        $farmLimit  = [Math]::Max(1, [int]$matches[2])
                    }
                    if ($ln -match '"2"\s*:\s*"(\d+)\|(\d+)"') {
                        $farmIdleHeros = [int]$matches[1]
                        $farmIdleUnits = [int]$matches[2]
                    }
                    if ($ln -match '"3"\s*:\s*"([^"]*)"') {
                        $farmStatHasHeroCsv = $true
                        $farmActiveHeroIds  = ConvertFrom-AutoFarmHeroIdCsv $matches[1]
                    }
                }
                elseif ($ln -match '"E"\s*:\s*"AutoFogFarm"') {
                    $farmDispatches++
                    $isInGame = $true
                    $rName = "Rss"; $rLv = 1; $hId = 0; $uCnt = 0; $fPos = ""
                    if ($ln -match '"1"\s*:\s*"(\d+)\|(\d+)"') {
                        $rT  = [int]$matches[1]
                        $rLv = [int]$matches[2]
                        $rName = switch ($rT) {
                            1 { U "L\u00faa" }
                            2 { U "G\u1ed7" }
                            3 { U "\u0110\u00e1" }
                            4 { U "V\u00e0ng" }
                            default { "Rss#$rT" }
                        }
                    }
                    if ($ln -match '"2"\s*:\s*"(\d+)\|(\d+)"') {
                        $hId  = [int]$matches[1]
                        $uCnt = [int]$matches[2]
                        if ($hId -gt 0) {
                            [void]$farmRecentHeroIds.Add($hId)
                        }
                    }
                    $extraFarmInfo = ""
                    if ($ln -match '"3"\s*:\s*"(-?\d+),(-?\d+)\|([\d\.]+)\|(\d+)"') {
                        $fx = [Math]::Round([double]$matches[1] / 9.0)
                        $fy = [Math]::Round([double]$matches[2] / 9.0)
                        $fPos = "X:$fx Y:$fy"
                        $fKm  = [int][double]$matches[3]
                        $fRem = [long]$matches[4]
                        if ($fKm -gt 0 -or $fRem -gt 0) {
                            $extraFarmInfo = " | ${fKm}km | " + (U "C\u00f2n ") + ("{0:N0}" -f $fRem)
                        }
                    } elseif ($ln -match '"3"\s*:\s*"(-?\d+),(-?\d+)"') {
                        $fx = [Math]::Round([double]$matches[1] / 9.0)
                        $fy = [Math]::Round([double]$matches[2] / 9.0)
                        $fPos = "X:$fx Y:$fy"
                    }
                    $lastFarmDesc = "$rName Lv$rLv ($uCnt " + (U "l\u00ednh, T\u01b0\u1edbng #") + "$hId) @ $fPos$extraFarmInfo"
                }
                elseif ($ln -match '"E"\s*:\s*"AutoFogFarmAck"') {
                    if ($ln -match '"1"\s*:\s*"(\d+)"') {
                        if ($matches[1] -eq "1" -or $matches[1] -eq "0") {
                            $farmAcks++
                        }
                    }
                }
                elseif ($ln -match '"E"\s*:\s*"AutoFogBarbStat"') {
                    $isInGame = $true
                    if ($ln -match '"1"\s*:\s*"(\d+)/(\d+)\|(\d+)"') {
                        $barbActive     = [int]$matches[1]
                        $barbLimit      = [Math]::Max(1, [int]$matches[2])
                        $barbUnlockedLv = [Math]::Max(1, [int]$matches[3])
                    }
                    if ($ln -match '"2"\s*:\s*"(\d+)/(\d+)\|(\d+)\|(\d+)"') {
                        $barbCurAp = [int]$matches[1]
                        $barbMaxAp = [Math]::Max(1, [int]$matches[2])
                        $bdCnt     = [int]$matches[3]
                        $brCnt     = [int]$matches[4]
                        if ($bdCnt -gt $barbDispatches) { $barbDispatches = $bdCnt }
                        if ($brCnt -gt $barbRewardCnt)  { $barbRewardCnt  = $brCnt }
                    }
                    if ($ln -match '"3"\s*:\s*"([^"]*)"') {
                        $barbStatus = $matches[1]
                    }
                }
                elseif ($ln -match '"E"\s*:\s*"AutoFogBarb"') {
                    $barbDispatches++
                    $isInGame = $true
                    $bMode = "DISPATCH"; $bLv = 1; $hTag = ""; $uSel = 0; $uTot = 0; $bPos = ""; $bKm = 0
                    if ($ln -match '"1"\s*:\s*"(DISPATCH|CHAIN)\|(\d+)"') {
                        $bMode = $matches[1]
                        $bLv   = [int]$matches[2]
                    }
                    if ($ln -match '"2"\s*:\s*"([^"\|]+)\|(\d+)(?:\|(\d+))?"') {
                        $hTag = $matches[1]
                        $uSel = [int]$matches[2]
                        if ($matches[3]) { $uTot = [int]$matches[3] }
                    }
                    if ($ln -match '"3"\s*:\s*"(-?\d+),(-?\d+)\|([\d\.]+)\|(\d+)"') {
                        $bx = [Math]::Round([double]$matches[1] / 9.0)
                        $by = [Math]::Round([double]$matches[2] / 9.0)
                        $bPos = "X:$bx Y:$by"
                        $bKm  = [int][double]$matches[3]
                        $barbCurAp = [int]$matches[4]
                    }
                    $modeVn = if ($bMode -eq "CHAIN") { U "S\u0103n n\u1ed1i chu\u1ed7i Qu\u00e1i Lv" } else { U "Qu\u00e1i Lv" }
                    $troopRatio = if ($uTot -gt $uSel -and $bMode -eq "DISPATCH") { "$uSel/$uTot " + (U "l\u00ednh v\u1eeba \u0111\u1ee7") } else { "$uSel " + (U "l\u00ednh") }
                    $kmTag = if ($bKm -gt 0) { " | ${bKm}km" } else { "" }
                    $lastBarbDesc = "${modeVn}${bLv} ($troopRatio, " + (U "T\u01b0\u1edbng #") + "$hTag) @ $bPos$kmTag"
                }
                elseif ($ln -match '"E"\s*:\s*"AutoFogBarbAck"') {
                    $isInGame = $true
                    if ($ln -match '"2"\s*:\s*"1"') { $barbAcks++ }
                }
                elseif ($ln -match '"E"\s*:\s*"AutoFogBarbReward"') {
                    $isInGame = $true
                    $barbRewardCnt++
                    $rwCat = ""; $rwDetail = ""
                    if ($ln -match '"1"\s*:\s*"([^"]*)"') { $rwCat    = $matches[1] }
                    if ($ln -match '"2"\s*:\s*"([^"]*)"') { $rwDetail = $matches[1] }
                    if ($ln -match '"3"\s*:\s*"(\d+)"') {
                        $rt = [int]$matches[1]
                        if ($rt -gt $barbRewardCnt) { $barbRewardCnt = $rt }
                    }
                    $catVn = switch ($rwCat) {
                        "FIRST_KILL"  { U "Qu\u00e0 H\u1ea1 \u0111\u1ea7u Qu\u00e1i" }
                        "BARB_QUEST"  { U "Nhi\u1ec7m v\u1ee5 Qu\u00e1i" }
                        "DAILY_QUEST" { U "Nhi\u1ec7m v\u1ee5 H\u1eb1ng ng\u00e0y" }
                        "MAIN_QUEST"  { U "Nhi\u1ec7m v\u1ee5 Ch\u00ednh/Ch\u01b0\u01a1ng" }
                        "BARB_MAIL"   { U "Th\u01b0 Chi\u1ebfn l\u1ee3i ph\u1ea9m" }
                        "RADAR_TASK"  { U "Nhi\u1ec7m v\u1ee5 Radar" }
                        "RADAR_LEVEL" { U "R\u01b0\u01a1ng C\u1ea5p Radar" }
                        "AP_BOTTLE"   { U "D\u00f9ng b\u00ecnh Th\u1ec3 l\u1ef1c t\u00fai" }
                        default       { $rwCat }
                    }
                    $lastBarbRwDesc = "$catVn ($rwDetail)"
                }
                elseif ($ln -match '"E"\s*:\s*"AutoFogReapStat"') {
                    $isInGame = $true
                    $buildErrMsg = ""
                    if ($ln -match '"1"\s*:\s*"(\d+)/(\d+)"') {
                        $reapReadyBld = [int]$matches[1]
                        $reapTotalBld = [int]$matches[2]
                    }
                }
                elseif ($ln -match '"E"\s*:\s*"AutoFogReap"') {
                    $reapCount++
                    $isInGame = $true
                    if ($ln -match '"2"\s*:\s*"(\d+)\|(\d+)\|(\d+)\|(\d+)\|(\d+)"') {
                        $bCnt = [int]$matches[1]
                        $rf   = [long]$matches[2]
                        $rw   = [long]$matches[3]
                        $rs   = [long]$matches[4]
                        $rg   = [long]$matches[5]
                        $reapFood  += $rf
                        $reapWood  += $rw
                        $reapStone += $rs
                        $reapGold  += $rg
                        $parts = @()
                        if ($rf -gt 0) { $parts += ((U "L\u00faa +") + (Format-RoKNumber $rf)) }
                        if ($rw -gt 0) { $parts += ((U "G\u1ed7 +") + (Format-RoKNumber $rw)) }
                        if ($rs -gt 0) { $parts += ((U "\u0110\u00e1 +") + (Format-RoKNumber $rs)) }
                        if ($rg -gt 0) { $parts += ((U "V\u00e0ng +") + (Format-RoKNumber $rg)) }
                        $lastReapDesc = "$bCnt " + (U "nh\u00e0 (") + ($parts -join ", ") + ")"
                    }
                }
                elseif ($ln -match '"E"\s*:\s*"AutoFogTrainStat"') {
                    $isInGame = $true
                    $buildErrMsg = ""
                    if ($ln -match '"1"\s*:\s*"(\d+)/(\d+)"') {
                        $trainActiveBld = [int]$matches[1]
                        $trainTotalBld  = [int]$matches[2]
                    }
                    if ($ln -match '"2"\s*:\s*"(\d+)\|(\d+)\|(\d+)"') {
                        $trainReadyCollect = [int]$matches[1]
                        $trainIdlePending  = [int]$matches[2]
                        $trainNoRssBld     = [int]$matches[3]
                    }
                    if ($ln -match '"3"\s*:\s*"([^"]*)"') {
                        $trainDetailRaw = $matches[1]
                    }
                }
                elseif ($ln -match '"E"\s*:\s*"AutoFogHealStat"') {
                    $isInGame = $true
                    if ($ln -match '"1"\s*:\s*"([^"]*)"') { $healState = $matches[1] }
                    if ($ln -match '"2"\s*:\s*"(\d+)\|(\d+)"') {
                        $healActiveCnt  = [int]$matches[1]
                        $healWoundedCnt = [int]$matches[2]
                    }
                    if ($ln -match '"3"\s*:\s*"(\d+)"') { $healRemSec = [int]$matches[1] }
                }
                elseif ($ln -match '"E"\s*:\s*"AutoFogTrain"') {
                    $isInGame = $true
                    $tAct = "TRAIN"
                    if ($ln -match '"1"\s*:\s*"(COLLECT|TRAIN|HEAL_START|HEAL_COLLECT)"') {
                        $tAct = $matches[1]
                    }
                    if ($tAct -eq "HEAL_START") {
                        $healStartCnt++
                        $hPlan = 0; $hTotW = 0; $hSec = 0
                        if ($ln -match '"2"\s*:\s*"(\d+)\|(\d+)"') { $hPlan = [int]$matches[1]; $hTotW = [int]$matches[2] }
                        if ($ln -match '"3"\s*:\s*"(\d+)"') { $hSec = [int]$matches[1] }
                        $lastHealDesc = (U "\u0110\u1eb7t ch\u1eefa ") + "$hPlan/$hTotW " + (U "l\u00ednh b\u1ecb th\u01b0\u01a1ng") + $(if ($hSec -gt 0) { " (${hSec}s)" } else { "" })
                    }
                    elseif ($tAct -eq "HEAL_COLLECT") {
                        $healCollectCnt++
                        $hDone = 0
                        if ($ln -match '"2"\s*:\s*"(\d+)"') { $hDone = [int]$matches[1] }
                        $lastHealDesc = (U "\u0110\u00e3 ch\u1eefa xong & thu nh\u1eadn ") + "$hDone " + (U "l\u00ednh")
                    }
                    else {
                        if ($tAct -eq "COLLECT") { $trainCollectCnt++ } else { $trainStartCnt++ }
                        if ($ln -match '"2"\s*:\s*"(\d+)\|(\d+)\|(\d+)\|(\d+)"') {
                            $tSlot = [int]$matches[1]
                            $tTier = [int]$matches[3]
                            $tCnt  = [int]$matches[4]
                            $sName = Format-TrainSlotName $tSlot $false
                            $verb  = if ($tAct -eq "COLLECT") { (U "Nh\u1eadn ") } else { (U "Luy\u1ec7n ") }
                            $lastTrainDesc = $verb + "$tCnt $sName T$tTier"
                        }
                    }
                }
                elseif ($ln -match '"E"\s*:\s*"AutoFogCaveStat"') {
                    $isInGame = $true
                    if ($ln -match '"1"\s*:\s*"(\d+)/(\d+)\|(\d+)"') {
                        $caveInvestigated = [int]$matches[1]
                        $caveDiscovered   = [int]$matches[2]
                        $caveTotalMap     = [int]$matches[3]
                    }
                    if ($ln -match '"2"\s*:\s*"(\d+)\|(\d+)(?:\|(\d+))?"') {
                        $cavePending      = [int]$matches[1]
                        $caveActiveScouts = [int]$matches[2]
                        if ($matches[3]) { $caveScoutLimit = [int]$matches[3] }
                    }
                    if ($ln -match '"3"\s*:\s*"(\d+)/(\d+)\|(\d+)\|(\d+)\|(\d+)\|(\d+)"') {
                        $vilVisited    = [int]$matches[1]
                        $vilDiscovered = [int]$matches[2]
                        $vilPending    = [int]$matches[3]
                        $vilClaimed    = [int]$matches[4]
                        $mailClaimed   = [int]$matches[5]
                        $mailUnclaimed = [int]$matches[6]
                    }
                }
                elseif ($ln -match '"E"\s*:\s*"AutoFogVillage"') {
                    $isInGame = $true
                    if ($ln -match '"1"\s*:\s*"(?:BATCH|SINGLE)\|(\d+)\|(\d+)"') {
                        $vTot = [int]$matches[2]
                        if ($vTot -gt $vilClaimed) { $vilClaimed = $vTot }
                    }
                }
                elseif ($ln -match '"E"\s*:\s*"AutoFogCaveMail"') {
                    $isInGame = $true
                    if ($ln -match '"1"\s*:\s*"(\d+)\|(\d+)"') {
                        $mTot = [int]$matches[2]
                        if ($mTot -gt $mailClaimed) { $mailClaimed = $mTot }
                    }
                }
                elseif ($ln -match '"E"\s*:\s*"AutoFogCave"') {
                    $caveDispatches++
                    $isInGame = $true
                    $cId = 0; $rkNum = 1; $cPos = ""
                    if ($ln -match '"2"\s*:\s*"(\d+)\|(\d+)"') {
                        $cId   = [int]$matches[1]
                        $rkNum = [int]$matches[2]
                    }
                    if ($ln -match '"3"\s*:\s*"(-?\d+),(-?\d+)"') {
                        $cx = [Math]::Round([double]$matches[1] / 9.0)
                        $cy = [Math]::Round([double]$matches[2] / 9.0)
                        $cPos = "X:$cx Y:$cy"
                    }
                    $rkName = switch ($rkNum) {
                        3 { U "Cao" }
                        2 { U "V\u1eeba" }
                        default { U "Th\u1ea5p" }
                    }
                    $lastCaveDesc = (U "Hang ") + $rkName + " (#$cId) @ $cPos"
                }
                elseif ($ln -match '"E"\s*:\s*"AutoFogCaveAck"') {
                    $isInGame = $true
                    if ($ln -match '"2"\s*:\s*"(0|1)"') {
                        $caveAcks++
                    }
                }
                elseif ($ln -match '"E"\s*:\s*"AutoFogBuildStat"') {
                    $isInGame = $true
                    $buildErrMsg = ""
                    if ($ln -match '"1"\s*:\s*"(\d+)/(\d+)"') {
                        $buildChLv     = [int]$matches[1]
                        $buildTargetLv = [int]$matches[2]
                    }
                    if ($ln -match '"2"\s*:\s*"(\d+)/(\d+)\|(-?\d+)"') {
                        $buildBusyQueues  = [int]$matches[1]
                        $buildTotalQueues = [Math]::Max(1, [int]$matches[2])
                        $buildMinRemSec   = [Math]::Max(0, [int]$matches[3])
                    }
                    if ($ln -match '"3"\s*:\s*"([^"\|]*)\|([^"\|]*)\|(\d+)(?:\|(-?\d+))?"') {
                        $buildStatus    = $matches[1]
                        $buildFocusName = $matches[2]
                        $buildFocusLv   = [int]$matches[3]
                        $buildFromLv    = if ($null -ne $matches[4] -and $matches[4] -ne "") { [int]$matches[4] } else { [Math]::Max(0, $buildFocusLv - 1) }
                    }
                }
                elseif ($ln -match '"E"\s*:\s*"AutoFogBuild"') {
                    $isInGame = $true
                    $bAct = ""
                    if ($ln -match '"1"\s*:\s*"(UPGRADE|BUILD_NEW|UNVEIL|HELP|HIRE_B2_ITEM|HIRE_B2_GEM|HIRE_BUILDER2)"') {
                        $bAct = $matches[1]
                    }
                    if ($bAct -in @("UPGRADE", "BUILD_NEW", "UNVEIL", "HIRE_B2_ITEM", "HIRE_B2_GEM", "HIRE_BUILDER2")) {
                        $buildActionCnt++
                    }
                    $estSecB = 0
                    if ($ln -match '"3"\s*:\s*"(\d+)"') { $estSecB = [int]$matches[1] }
                    if ($bAct -eq "HIRE_BUILDER2") {
                        $lastBuildDesc = U "\u0110\u00e3 m\u1edf Th\u1ee3 X\u00e2y #2 b\u1eb1ng Th\u1ebb thu\u00ea 2 ng\u00e0y trong Balo"
                    }
                    elseif ($ln -match '"2"\s*:\s*"([^"\|]*)\|(\d+)\|(\d+)(?:\|(-?\d+))?"') {
                        $bNm   = if ($matches[1]) { $matches[1] } else { U "C\u00f4ng tr\u00ecnh" }
                        $bLv   = [int]$matches[2]
                        $bCh   = [int]$matches[3]
                        $bFrom = if ($null -ne $matches[4] -and $matches[4] -ne "") { [int]$matches[4] } else { [Math]::Max(0, $bLv - 1) }
                        $durTxt = if ($estSecB -gt 0) { " (" + [TimeSpan]::FromSeconds($estSecB).ToString("hh\:mm\:ss") + ")" } else { "" }
                        switch ($bAct) {
                            "UPGRADE"      { $lastBuildDesc = (U "N\u00e2ng ") + $bNm + ": Lv$bFrom -> Lv$bLv" + $durTxt + " [CH Lv$bCh]" }
                            "BUILD_NEW"    { $lastBuildDesc = (U "X\u00e2y m\u1edbi ") + $bNm + ": Lv0 -> Lv1" + $durTxt + " [CH Lv$bCh]" }
                            "UNVEIL"       { $lastBuildDesc = (U "M\u1edf b\u0103ng kh\u00e1nh th\u00e0nh ") + $bNm + " (Lv1) [CH Lv$bCh]" }
                            "HELP"         { $lastBuildDesc = (U "Xin tr\u1ee3 gi\u00fap LM: ") + $bNm + " (Lv$bFrom -> Lv$bLv)" }
                            "HIRE_B2_ITEM" { $lastBuildDesc = (U "\u0110\u00e3 m\u1edf/gia h\u1ea1n Th\u1ee3 X\u00e2y #2 b\u1eb1ng Th\u1ebb thu\u00ea 2 ng\u00e0y (x") + $bNm + ") [CH Lv$bLv]" }
                            "HIRE_B2_GEM"  { $lastBuildDesc = (U "\u0110\u00e3 mua/gia h\u1ea1n v\u00e9 Th\u1ee3 X\u00e2y #2 (2 ng\u00e0y x") + "$bCh) " + (U "b\u1eb1ng ") + $bNm + " Ruby [CH Lv$bLv]" }
                        }
                    }
                }
                elseif ($ln -match '"E"\s*:\s*"AutoFogBuildErr"') {
                    $isInGame = $true
                    if ($ln -match '"1"\s*:\s*"([^"]*)"') {
                        $buildErrMsg = $matches[1]
                    }
                }
                elseif ($ln -match '"E"\s*:\s*"AutoFogBuildQ"') {
                    $isInGame = $true
                    $q1S = if ($ln -match '"1"\s*:\s*"([^"]*)"') { $matches[1] } else { "--" }
                    $q2S = if ($ln -match '"2"\s*:\s*"([^"]*)"') { $matches[1] } else { "--" }
                    $q3S = if ($ln -match '"3"\s*:\s*"([^"]*)"') { $matches[1] } else { "" }
                    $buildQueueDetail = (U "Th\u1ee3 1: ") + $q1S + (U " | Th\u1ee3 2: ") + $q2S + $(if ($q3S) { " | " + $q3S } else { "" })
                }
                elseif ($ln -match '"E"\s*:\s*"AutoFogTut"') {
                    $isInGame = $true
                    $tutSkipCnt++
                    $tAct = ""; $tNm = ""
                    if ($ln -match '"1"\s*:\s*"([^"]*)"') { $tAct = $matches[1] }
                    if ($ln -match '"2"\s*:\s*"([^"]*)"') { $tNm  = $matches[1] }
                    switch ($tAct) {
                        "EXIT_RIFT"     { $lastTutDesc = (U "\u0110\u00e3 t\u1ef1 \u0111\u1ed9ng tho\u00e1t m\u00e0n h\u01b0\u1edbng d\u1eabn Khe N\u1ee9t (#") + $tNm + ")" }
                        "SKIP_FTE"      { $lastTutDesc = (U "\u0110\u00e3 g\u1ee1 k\u1eb9t h\u01b0\u1edbng d\u1eabn T\u00e2n th\u1ee7 (") + $tNm + ")" }
                        "BLOCK_FTE"     { $lastTutDesc = (U "\u0110\u00e3 ch\u1eb7n h\u01b0\u1edbng d\u1eabn T\u00e2n th\u1ee7 g\u00e2y k\u1eb9t (") + $tNm + ")" }
                        "SKIP_TRIGGER"  { $lastTutDesc = (U "\u0110\u00e3 b\u1ecf qua h\u01b0\u1edbng d\u1eabn \u00e9p bu\u1ed9c (") + $tNm + ")" }
                        "BLOCK_TRIGGER" { $lastTutDesc = (U "\u0110\u00e3 ch\u1eb7n h\u01b0\u1edbng d\u1eabn \u00e9p bu\u1ed9c (") + $tNm + ")" }
                        default         { $lastTutDesc = (U "\u0110\u00e3 g\u1ee1 k\u1eb9t h\u01b0\u1edbng d\u1eabn (") + $tNm + ")" }
                    }
                }
                elseif ($ln -match '"E"\s*:\s*"AutoFogGiftStat"') {
                    $isInGame = $true
                    if ($ln -match '"1"\s*:\s*"(\d+)\|(\d+)\|(\d+)"') {
                        $giftTotal = [int]$matches[1]
                        $giftC1    = [int]$matches[2]
                        $giftC2    = [int]$matches[3]
                    }
                    if ($ln -match '"2"\s*:\s*"(\d+)\|(\d+)\|(\d+)\|(\d+)"') {
                        $giftC3 = [int]$matches[1]
                        $giftC4 = [int]$matches[2]
                        $giftC5 = [int]$matches[3]
                        $giftC6 = [int]$matches[4]
                    }
                    if ($ln -match '"3"\s*:\s*"([^"]*)"') {
                        if ($matches[1] -ne "") { $lastGiftDesc = $matches[1] }
                    }
                }
                elseif ($ln -match '"E"\s*:\s*"AutoFogGift"') {
                    $isInGame = $true
                    $giftClaimCnt++
                    if ($ln -match '"1"\s*:\s*"([^"]*)"') { $lastGiftCat  = $matches[1] }
                    if ($ln -match '"2"\s*:\s*"([^"]*)"') { $lastGiftDesc = $matches[1] }
                    if ($ln -match '"3"\s*:\s*"(\d+)"') {
                        $gt = [int]$matches[1]
                        if ($gt -gt $giftTotal) { $giftTotal = $gt }
                    }
                }
                elseif ($ln -match '"E"\s*:\s*"AutoFogTechStat"') {
                    $isInGame = $true
                    if ($ln -match '"1"\s*:\s*"(\d+)\|(\d+)/(\d+)"') {
                        $techCampusLv  = [int]$matches[1]
                        $techDoneCnt   = [int]$matches[2]
                        $techTotalPlan = [int]$matches[3]
                    }
                    if ($ln -match '"2"\s*:\s*"(\d+)/(\d+)\|(-?\d+)"') {
                        $techActive    = [int]$matches[1]
                        $techSlotMax   = [Math]::Max(1, [int]$matches[2])
                        $techMinRemSec = [Math]::Max(0, [int]$matches[3])
                    }
                    if ($ln -match '"3"\s*:\s*"([^"\|]*)\|([^"\|]*)\|(\d+)(?:\|(-?\d+))?(?:\|(-?\d+))?"') {
                        $techStatus    = $matches[1]
                        $techFocusName = $matches[2]
                        $techFocusLv   = [int]$matches[3]
                        $techFromLv    = if ($null -ne $matches[4] -and $matches[4] -ne "") { [int]$matches[4] } else { [Math]::Max(0, $techFocusLv - 1) }
                        $techExtraLv   = if ($null -ne $matches[5] -and $matches[5] -ne "") { [int]$matches[5] } else { 0 }
                    }
                }
                elseif ($ln -match '"E"\s*:\s*"AutoFogTech"') {
                    $isInGame = $true
                    $rAct = ""
                    if ($ln -match '"1"\s*:\s*"(START|FINISH|HELP)"') {
                        $rAct = $matches[1]
                    }
                    if ($rAct -in @("START", "FINISH")) {
                        $techActionCnt++
                    }
                    $estSecR = 0
                    if ($ln -match '"3"\s*:\s*"(\d+)"') { $estSecR = [int]$matches[1] }
                    if ($ln -match '"2"\s*:\s*"([^"\|]*)\|(\d+)\|(\d+)(?:\|(-?\d+))?"') {
                        $rNm   = if ($matches[1]) { $matches[1] } else { U "C\u00f4ng ngh\u1ec7" }
                        $rLv   = [int]$matches[2]
                        $rCam  = [int]$matches[3]
                        $rFrom = if ($null -ne $matches[4] -and $matches[4] -ne "") { [int]$matches[4] } else { [Math]::Max(0, $rLv - 1) }
                        $durTxt = if ($estSecR -gt 0) { " (" + [TimeSpan]::FromSeconds($estSecR).ToString("hh\:mm\:ss") + ")" } else { "" }
                        switch ($rAct) {
                            "START"  { $lastTechDesc = (U "B\u1eaft \u0111\u1ea7u NC ") + $rNm + ": Lv$rFrom -> Lv$rLv" + $durTxt + " [HV Lv$rCam]" }
                            "FINISH" { $lastTechDesc = (U "Ho\u00e0n t\u1ea5t & Nh\u1eadn NC ") + $rNm + " (Lv$rLv) [HV Lv$rCam]" }
                            "HELP"   { $lastTechDesc = (U "Xin tr\u1ee3 gi\u00fap LM: ") + $rNm + " (Lv$rFrom -> Lv$rLv)" }
                        }
                    }
                }
                elseif ($ln -match '"E"\s*:\s*"AutoFogCmdStat"') {
                    $isInGame = $true
                    if ($ln -match '"1"\s*:\s*"(\d+)\|(\d+)"') {
                        $cmdOwnedCnt = [int]$matches[1]
                        $cmdPlanCnt  = [int]$matches[2]
                    }
                    if ($ln -match '"2"\s*:\s*"(\d+)\|(\d+)"') {
                        $cmdDrawCnt    = [int]$matches[1]
                        $cmdUpgradeCnt = [int]$matches[2]
                    }
                    if ($ln -match '"3"\s*:\s*"([^"]*)"') {
                        $cmdStatus = $matches[1]
                    }
                }
                elseif ($ln -match '"E"\s*:\s*"AutoFogCmd"') {
                    $isInGame = $true
                    $cmdActionCnt++
                    $cAct = ""; $cArg = ""; $cEx = ""
                    if ($ln -match '"1"\s*:\s*"([^"]*)"') { $cAct = $matches[1] }
                    if ($ln -match '"2"\s*:\s*"([^"]*)"') { $cArg = $matches[1] }
                    if ($ln -match '"3"\s*:\s*"([^"]*)"') { $cEx  = $matches[1] }
                    $cParts = $cArg -split '\|'
                    $cHead  = if ($cParts.Count -gt 0) { $cParts[0] } else { "" }
                    switch ($cAct) {
                        "RECRUIT_FREE" {
                            $pVn = switch ($cHead) {
                                "TavernSilverFree" { U "R\u01b0\u01a1ng B\u1ea1c Mi\u1ec5n Ph\u00ed" }
                                "TavernGoldFree"   { U "R\u01b0\u01a1ng V\u00e0ng Mi\u1ec5n Ph\u00ed" }
                                "TavernEquipFree"  { U "R\u01b0\u01a1ng Trang B\u1ecb Mi\u1ec5n Ph\u00ed" }
                                "TavernLegendFree" { U "R\u01b0\u01a1ng Ch\u00faa T\u1ec3 Mi\u1ec5n Ph\u00ed" }
                                default            { $cHead }
                            }
                            $lastCmdDesc = (U "Tuy\u1ec3n d\u1ee5ng Qu\u00e1n R\u01b0\u1ee3u: ") + $pVn
                        }
                        "SUMMON"    { $lastCmdDesc = (U "Tri\u1ec7u h\u1ed3i Ch\u1ec9 huy: ") + $cHead + " (" + $cEx + ")" }
                        "SKILL_UP"  { $lastCmdDesc = (U "N\u00e2ng k\u1ef9 n\u0103ng Ch\u1ec9 huy: ") + $cHead }
                        "STAR_UP"   { $lastCmdDesc = (U "N\u00e2ng sao Ch\u1ec9 huy: ") + $cHead + " (" + $(if ($cParts.Count -gt 1) { $cParts[1] + "*" } else { "" }) + ")" }
                        "LEVEL_UP"  { $lastCmdDesc = (U "N\u00e2ng c\u1ea5p Ch\u1ec9 huy: ") + ($cParts -join " ") + " (" + $cEx + ")" }
                        "TALENT_UP" { $lastCmdDesc = (U "C\u1ed9ng ti\u1ec1m n\u0103ng: ") + ($cParts -join " ") + " [" + $cEx + "]" }
                    }
                }
                elseif ($ln -match '"E"\s*:\s*"AutoFogRiftStat"') {
                    $isInGame = $true
                    if ($ln -match '"1"\s*:\s*"(\d+)\|(\d+)"') {
                        $riftCurStage = [int]$matches[1]
                        $riftMaxStage = [int]$matches[2]
                    }
                    if ($ln -match '"2"\s*:\s*"(\d+)\|(\d+)"') {
                        $riftWins      = [int]$matches[1]
                        $riftHangupCnt = [int]$matches[2]
                    }
                    if ($ln -match '"3"\s*:\s*"([^"]*)"') {
                        $riftStatus = $matches[1]
                    }
                }
                elseif ($ln -match '"E"\s*:\s*"AutoFogRift"') {
                    $isInGame = $true
                    $riftActionCnt++
                    $rfAct = ""; $rfStg = ""
                    if ($ln -match '"1"\s*:\s*"([^"]*)"') { $rfAct = $matches[1] }
                    if ($ln -match '"2"\s*:\s*"([^"]*)"') { $rfStg = $matches[1] }
                    switch ($rfAct) {
                        "START"        { $lastRiftDesc = (U "B\u1eaft \u0111\u1ea7u v\u00e0o Con \u0110\u01b0\u1eddng B\u00e1o Th\u00f9: M\u00e0n ") + $rfStg }
                        "BATTLE"       { $lastRiftDesc = (U "\u0110\u00e3 x\u1ebfp \u0111\u1ed9i h\u00ecnh & Kh\u1edfi chi\u1ebfn M\u00e0n ") + $rfStg + " (X2 + Auto Skill)" }
                        "WIN"          { $lastRiftDesc = (U "Chi\u1ebfn th\u1eafng M\u00e0n ") + $rfStg + (U " -> T\u1ef1 \u0111\u1ed9ng qua m\u00e0n ti\u1ebfp!") }
                        "DEFEAT"       { $lastRiftDesc = (U "Thua M\u00e0n ") + $rfStg + (U " -> T\u1ea1m ngh\u1ec9 ch\u1edd n\u00e2ng t\u01b0\u1edbng!") }
                        "HANGUP"       { $lastRiftDesc = (U "\u0110\u00e3 nh\u1eadn qu\u00e0 treo m\u00e1y (AFK) Con \u0110\u01b0\u1eddng B\u00e1o Th\u00f9 (M\u00e0n ") + $rfStg + ")" }
                        "STAGE_REWARD" { $lastRiftDesc = (U "\u0110\u00e3 nh\u1eadn R\u01b0\u01a1ng m\u00e0n Ph\u00f3 B\u1ea3n") }
                    }
                }
                elseif ($ln -match '"E"\s*:\s*"AutoFogAllianceStat"') {
                    $isInGame = $true
                    if ($ln -match '"1"\s*:\s*"(\d+)\|(\d+)\|(\d+)"') {
                        $alliHelpCnt = [int]$matches[1]
                        $alliTechCnt = [int]$matches[2]
                        $alliGiftCnt = [int]$matches[3]
                    }
                    if ($ln -match '"2"\s*:\s*"([^"]*)"') {
                        $alliState = $matches[1]
                    }
                }
                elseif ($ln -match '"E"\s*:\s*"AutoFogAlliance"') {
                    $isInGame = $true
                    $alliActionCnt++
                    if ($ln -match '"1"\s*:\s*"([^"]*)"') { $lastAlliCat  = $matches[1] }
                    if ($ln -match '"2"\s*:\s*"([^"]*)"') { $lastAlliDesc = $matches[1] }
                }
                elseif ($ln -match '"E"\s*:\s*"AutoFogAlliBuildStat"') {
                    $isInGame = $true
                    if ($ln -match '"1"\s*:\s*"(\d+)\|(-?\d+)\|(-?\d+)') {
                        $alliBuildAid       = [long]$matches[1]
                        $alliBuildCanCreate = [int]$matches[2]
                        $alliBuildGrade     = [int]$matches[3]
                    }
                    if ($ln -match '"3"\s*:\s*"([^"]*)"') {
                        $alliBuildStatus = $matches[1]
                    }
                }
                elseif ($ln -match '"E"\s*:\s*"AutoFogAlliBuild"') {
                    $isInGame = $true
                    $alliBuildDispatchCnt++
                    $abKind = ""; $abTroops = 0; $abPos = ""; $abKm = ""
                    if ($ln -match '"1"\s*:\s*"([^"]*)"') { $abKind = $matches[1] }
                    if ($ln -match '"2"\s*:\s*"[^"\|]*\|[^"\|]*\|(\d+)\|(\d+)"') {
                        $abTroops = [int]$matches[1]
                    }
                    if ($ln -match '"3"\s*:\s*"(-?\d+),(-?\d+)\|([^"]*)"') {
                        $abPos = "X:$($matches[1]) Y:$($matches[2])"
                        $abKm  = $matches[3]
                    }
                    $abKindVn = switch ($abKind) {
                        "FLAG"        { U "X\u00e2y C\u1edd LM" }
                        "FORT"        { U "X\u00e2y Ph\u00e1o \u0111\u00e0i LM" }
                        "MINE"        { U "X\u00e2y B\u00e3i LM (Farm ti\u1ebfp)" }
                        "MINE_GATHER" { U "Thu th\u1eadp B\u00e3i LM" }
                        default       { $abKind }
                    }
                    $posPart = if ($abPos) { " @ $abPos" } else { "" }
                    $kmPart  = if ($abKm) { " | ${abKm}km" } else { "" }
                    $alliBuildLastDesc = "$abKindVn ($abTroops " + (U "l\u00ednh") + ")$posPart$kmPart"
                }
                elseif ($ln -match '"E"\s*:\s*"AutoFogAlliBuildAck"') {
                    $isInGame = $true
                    if ($ln -match '"2"\s*:\s*"0"') {
                        $alliBuildStatus = "DISPATCH_ERR"
                    }
                }
                elseif ($ln -match '"E"\s*:\s*"AutoFogAlliBuildMineAck"') {
                    $isInGame = $true
                    $maOk = ""; $maType = ""; $maPos = ""
                    if ($ln -match '"2"\s*:\s*"([^"]*)"') { $maOk = $matches[1] }
                    if ($ln -match '"3"\s*:\s*"([^"\|]*)\|(-?\d+),(-?\d+)"') {
                        $maType = $matches[1]
                        $maPos  = "X:$($matches[2]) Y:$($matches[3])"
                    }
                    if ($maOk -eq "1") {
                        $alliBuildPlaceCnt++
                        $alliBuildLastDesc = (U "\u0110\u1eb7t B\u00e3i LM (") + $maType + ") @ $maPos"
                    }
                }
                elseif ($ln -match '"E"\s*:\s*"AutoFogClanStat"') {
                    $isInGame = $true
                    if ($ln -match '"1"\s*:\s*"([^"\|]+)\|(\d+)"') {
                        $clanRole = $matches[1]
                        $clanAid  = [long]$matches[2]
                    }
                    if ($ln -match '"2"\s*:\s*"([^"]*)"') {
                        $p2Val = $matches[1]
                        if ($clanAid -gt 0) { $clanAbbr = $p2Val; $clanState = "IN_CLAN" }
                        else { $clanState = $p2Val }
                    }
                    if ($ln -match '"3"\s*:\s*"([^"]*)"') {
                        if ($clanAid -gt 0) { $clanName = $matches[1] }
                        else { $lastClanDesc = $matches[1] }
                    }
                }
                elseif ($ln -match '"E"\s*:\s*"AutoFogClan"') {
                    $isInGame = $true
                    $clanActionCnt++
                    if ($ln -match '"1"\s*:\s*"([^"]*)"') { $lastClanCat  = $matches[1] }
                    if ($ln -match '"2"\s*:\s*"([^"]*)"') { $lastClanDesc = $matches[1] }
                }
                elseif ($ln -match '"E"\s*:\s*"AutoFogMarketStat"') {
                    $isInGame = $true
                    if ($ln -match '"1"\s*:\s*"([^"\|]+)\|(\d+)\|(\d+)\|(\d+)"') {
                        $marketStatus  = $matches[1]
                        $marketLeftSec = [int]$matches[2]
                        $marketFreeRef = [int]$matches[3]
                        $marketMaxRef  = [int]$matches[4]
                    }
                    if ($ln -match '"2"\s*:\s*"(\d+)\|(\d+)\|(\d+)\|(\d+)"') {
                        $marketBoughtRss = [int]$matches[1]
                        $marketBoughtGem = [int]$matches[2]
                        $marketRefreshes = [int]$matches[3]
                        $marketActionCnt = [int]$matches[4]
                    }
                    if ($ln -match '"3"\s*:\s*"([^"]*)"') {
                        $raw3 = $matches[1]
                        $hashIdx = $raw3.IndexOf('#')
                        if ($hashIdx -ge 0) {
                            $lastMarketDesc  = $raw3.Substring(0, $hashIdx)
                            $marketLiveGoods = $raw3.Substring($hashIdx + 1)
                        } else {
                            $lastMarketDesc  = $raw3
                        }
                    }
                }
                elseif ($ln -match '"E"\s*:\s*"AutoFogSpeedup"') {
                    $isInGame = $true
                    $speedupActionCnt++
                    if ($ln -match '"1"\s*:\s*"([^"]*)"') { $lastSpeedupCat = $matches[1] }
                    if ($ln -match '"2"\s*:\s*"([^"]*)"') {
                        $rawSpd = $matches[1]
                        $spParts = $rawSpd -split '\|'
                        $sName = if ($spParts.Count -ge 1) { $spParts[0] } else { $rawSpd }
                        $uSec  = if ($spParts.Count -ge 2) { [int]$spParts[1] } else { 0 }
                        $uCnt  = if ($spParts.Count -ge 3) { [int]$spParts[2] } else { 1 }
                        $catVn = switch ($lastSpeedupCat) {
                            "BUILD" { U "X\u00e2y d\u1ef1ng" }
                            "TECH"  { U "Nghi\u00ean c\u1ee9u" }
                            "TRAIN" { U "Luy\u1ec7n l\u00ednh" }
                            "HEAL"  { U "Ch\u1eefa th\u01b0\u01a1ng" }
                            default { $lastSpeedupCat }
                        }
                        $tsSpd = [TimeSpan]::FromSeconds([Math]::Max(0, $uSec))
                        $durTxt = if ($uSec -ge 3600) {
                            "{0}h{1:D2}m" -f [int][Math]::Floor($tsSpd.TotalHours), $tsSpd.Minutes
                        } elseif ($uSec -ge 60) {
                            "{0}m{1:D2}s" -f $tsSpd.Minutes, $tsSpd.Seconds
                        } else {
                            "${uSec}s"
                        }
                        $lastSpeedupDesc = (U "\u0110\u00e3 d\u00f9ng ") + "$uCnt " + (U "t\u0103ng t\u1ed1c [") + $catVn + "]: " + $sName + " (-" + $durTxt + ")"
                        switch ($lastSpeedupCat) {
                            "BUILD" { $spdBuildCnt++; $lastSpdBuildDesc = $lastSpeedupDesc }
                            "TECH"  { $spdTechCnt++;  $lastSpdTechDesc  = $lastSpeedupDesc }
                            default { $spdTrainCnt++; $lastSpdTrainDesc = $lastSpeedupDesc }
                        }
                    }
                }
                elseif ($ln -match '"E"\s*:\s*"AutoFogEventStat"') {
                    $isInGame = $true
                    if ($ln -match '"1"\s*:\s*"(\d+)\|(\d+)"') {
                        $eventTotal      = [int]$matches[1]
                        $eventRegularCnt = [int]$matches[2]
                    }
                    if ($ln -match '"2"\s*:\s*"([^"]*)"') {
                        if ($matches[1] -ne "" -and $matches[1] -ne "IDLE") { $lastEventDesc = $matches[1] }
                    }
                }
                elseif ($ln -match '"E"\s*:\s*"AutoFogUseStat"') {
                    $isInGame = $true
                    if ($ln -match '"1"\s*:\s*"([A-Z_]+)\|(\d+)\|(\d+)\|(\d+)"') {
                        $gatherBuffState  = $matches[1]
                        $gatherBuffItemId = [int]$matches[2]
                        $gatherBuffEndSec = [long]$matches[3]
                        $gatherBuffRemSec = [long]$matches[4]
                    }
                    if ($ln -match '"2"\s*:\s*"(\d+)\|(\d+)\|(\d+)"') {
                        $gatherBag8h  = [int]$matches[1]
                        $gatherBag24h = [int]$matches[2]
                    }
                    if ($ln -match '"3"\s*:\s*"([^"]*)"') {
                        $activeBuffRaw = $matches[1]
                    }
                }
                elseif ($ln -match '"E"\s*:\s*"AutoFogUse"') {
                    $isInGame = $true
                    $useActionCnt++
                    $uCat = ""; $uSub = ""; $uVal = ""
                    if ($ln -match '"1"\s*:\s*"([^"]*)"') { $uCat = $matches[1] }
                    if ($ln -match '"2"\s*:\s*"([^"]*)"') { $uSub = $matches[1] }
                    if ($ln -match '"3"\s*:\s*"([^"]*)"') { $uVal = $matches[1] }
                    switch ($uCat) {
                        "OPEN_CHEST"      { $lastUseDesc = (U "\u0110\u00e3 m\u1edf ") + $uVal + (U " H\u00f2m Kho B\u00e1u [") + $uSub + "]" }
                        "OPEN_RES_SELECT" { $lastUseDesc = (U "\u0110\u00e3 m\u1edf ") + $uVal + (U " R\u01b0\u01a1ng Ch\u1ecdn T\u00e0i Nguy\u00ean [") + $uSub + "]" }
                        "OPEN_RES_BOX"    { $lastUseDesc = (U "\u0110\u00e3 m\u1edf ") + $uVal + (U " H\u1ed9p T\u00e0i Nguy\u00ean [") + $uSub + "]" }
                        "OPEN_RES_CHEST"  { $lastUseDesc = (U "\u0110\u00e3 m\u1edf ") + $uVal + (U " H\u00f2m D\u1ef1 Tr\u1eef TN [") + $uSub + "]" }
                        "USE_KEY_SILVER" {
                            if ($uSub -eq "FreeSilver") { $lastUseDesc = U "\u0110\u00e3 m\u1edf 1 R\u01b0\u01a1ng B\u1ea1c Mi\u1ec5n Ph\u00ed (Qu\u00e1n R\u01b0\u1ee3u)" }
                            else { $lastUseDesc = (U "\u0110\u00e3 d\u00f9ng ") + $uVal + (U " Ch\u00eca Kh\u00f3a B\u1ea1c (Qu\u00e1n R\u01b0\u1ee3u)") }
                        }
                        "USE_KEY_GOLD"   {
                            if ($uSub -eq "FreeGold") { $lastUseDesc = U "\u0110\u00e3 m\u1edf 1 R\u01b0\u01a1ng V\u00e0ng Mi\u1ec5n Ph\u00ed (Qu\u00e1n R\u01b0\u1ee3u)" }
                            else { $lastUseDesc = (U "\u0110\u00e3 d\u00f9ng ") + $uVal + (U " Ch\u00eca Kh\u00f3a V\u00e0ng (Qu\u00e1n R\u01b0\u1ee3u)") }
                        }
                        "USE_RES"        { $lastUseDesc = (U "\u0110\u00e3 d\u00f9ng ") + $uVal + (U " g\u00f3i t\u00e0i nguy\u00ean trong t\u00fai (") + $uSub + ")" }
                        "USE_BUILDER2"   { $lastUseDesc = U "\u0110\u00e3 m\u1edf H\u00e0ng \u0111\u1ee3i Th\u1ee3 X\u00e2y #2 (Th\u1ebb 2 ng\u00e0y)" }
                        "USE_VIP"        { $lastUseDesc = (U "\u0110\u00e3 d\u00f9ng ") + $uVal + (U " v\u1eadt ph\u1ea9m \u0110i\u1ec3m VIP") }
                        "USE_GEM"        { $lastUseDesc = (U "\u0110\u00e3 m\u1edf ") + $uVal + (U " g\u00f3i Ruby trong t\u00fai") }
                        default {
                            $bParts = $uSub -split '\|'
                            $bCode  = $bParts[0]
                            if ($bCode -eq "B_GATHER") {
                                $gatherBuffState  = "ACTIVE"
                                $gatherBuffItemId = [int]$uVal
                                $lastUseDesc = U "\u0110\u00e3 b\u1eadt T\u0103ng c\u01b0\u1eddng thu th\u1eadp +50%"
                            } else {
                                $bNameVn = switch ($bCode) {
                                    "B_SHIELD"    { U "Khi\u00ean H\u00f2a B\u00ecnh" }
                                    "B_ATK"       { U "T\u0103ng c\u01b0\u1eddng T\u1ea5n c\u00f4ng" }
                                    "B_DEF"       { U "T\u0103ng c\u01b0\u1eddng Ph\u00f2ng th\u1ee7" }
                                    "B_CAP"       { U "M\u1edf r\u1ed9ng Qu\u00e2n \u0111\u1ed9i" }
                                    "B_ANTISCOUT" { U "Ch\u1ed1ng Do Th\u00e1m" }
                                    "B_PFOOD"     { U "T\u0103ng s\u1ea3n l\u01b0\u1ee3ng L\u00faa" }
                                    "B_PWOOD"     { U "T\u0103ng s\u1ea3n l\u01b0\u1ee3ng G\u1ed7" }
                                    "B_PSTONE"    { U "T\u0103ng s\u1ea3n l\u01b0\u1ee3ng \u0110\u00e1" }
                                    "B_PGOLD"     { U "T\u0103ng s\u1ea3n l\u01b0\u1ee3ng V\u00e0ng" }
                                    default       { $bCode }
                                }
                                $lastUseDesc = (U "\u0110\u00e3 b\u1eadt B\u00f9a [") + $bNameVn + "]"
                            }
                        }
                    }
                }
                elseif ($ln -match '"E"\s*:\s*"AutoFogEvent"') {
                    $isInGame = $true
                    $eventClaimCnt++
                    if ($ln -match '"2"\s*:\s*"([^"]*)"') { $lastEventDesc = $matches[1] }
                    if ($ln -match '"3"\s*:\s*"(\d+)"') {
                        $et = [int]$matches[1]
                        if ($et -gt $eventTotal) { $eventTotal = $et }
                    }
                }
                elseif ($ln -match '"E"\s*:\s*"AutoFogBotControl"') {
                    $isInGame = $true
                    if ($ln -match '"1"\s*:\s*"([^"]*)"') {
                        $ctrlState = $matches[1]
                        if ($ctrlState -eq "PAUSED") { $tasksPaused = $true }
                        elseif ($ctrlState -eq "RESUMED") { $tasksPaused = $false }
                    }
                }
                elseif ($ln -match '"E"\s*:\s*"AutoFogAccountOp"') {
                    $isInGame = $true
                    $accountOpCount++
                    $opC = ""; $opD = ""; $opS = ""
                    if ($ln -match '"1"\s*:\s*"([^"]*)"') { $opC = $matches[1] }
                    if ($ln -match '"2"\s*:\s*"([^"]*)"') { $opD = $matches[1] }
                    if ($ln -match '"3"\s*:\s*"([^"]*)"') { $opS = $matches[1] }
                    $lastAccountOpCode   = $opC
                    $lastAccountOpDetail = $opD
                    $lastAccountOpStatus = $opS
                    $lastAccountOpDesc   = if ($opD) { "${opC}: $opD" } else { $opC }
                }
                elseif ($ln -match 'OnEnterCityClick') { $inCity = $true; $isInGame = $true }
                elseif ($ln -match 'OnEnterMapClick')  { $inCity = $false; $isInGame = $true }
                elseif ($ln -match '"E"\s*:\s*"(role_login|MemoryUse)"') { $isInGame = $true }
            }
        } catch {}
    }

    $farmActiveHeroIds = Resolve-AutoFarmActiveHeroIds $farmStatHasHeroCsv $farmActiveHeroIds $farmActive ([int[]]$farmRecentHeroIds.ToArray())

    if ($realScoutLimit -le 0) {
        $realScoutLimit = [Math]::Max(1, $script:ScoutConfig.MaxScoutsInCamp)
    }

    $activeCount = 0
    $idleCount   = 0
    $maxRemSec   = 0
    $scoutDetails = @()

    for ($i = 1; $i -le $realScoutLimit; $i++) {
        if ($scoutsByIdx.ContainsKey($i)) {
            $sc = $scoutsByIdx[$i]
            if ($sc.StateCode -eq 1) {
                $idleCount++
            } else {
                $activeCount++
                if ($sc.RemainingSec -gt $maxRemSec) {
                    $maxRemSec = $sc.RemainingSec
                }
            }
            $scoutDetails += $sc
        } else {
            $idleCount++
            $scoutDetails += @{
                Idx          = $i
                StateCode    = 1
                StateText    = (Format-ScoutStateName 1)
                RemainingSec = 0
                Pos          = ""
                TargetPos    = ""
            }
        }
    }

    $useMailCache = $false
    if ($script:ScoutMailReportCache.ContainsKey($accName)) {
        $mEntry = $script:ScoutMailReportCache[$accName]
        if ($mEntry.MailStamp -eq $mailStamp -and (($nowUtc - $mEntry.CachedAt).TotalSeconds -lt 15)) {
            $useMailCache = $true
        }
    }

    if ($useMailCache) {
        $mc = $script:ScoutMailReportCache[$accName]
        $scoutDiscoverReport = $mc.ScoutDiscoverReport
        $reportMailCount     = $mc.ReportMailCount
        $scoutFinds          = $mc.ScoutFinds
        $latestReportTicks   = $mc.LatestReportTicks
    } else {
        $scoutDiscoverReport = ""
        $reportMailCount     = 0
        $latestReportTicks   = [long]0

        if ($prefEntry -and $prefEntry.HasMailScan -and $prefEntry.MailStamp -eq $mailStamp) {
            $scoutDiscoverReport = [string]$prefEntry.ScoutDiscoverReport
            $reportMailCount     = [int]$prefEntry.ReportMailCount
            $scoutFinds          = [int]$prefEntry.ScoutFinds
            $latestReportTicks   = [long]$prefEntry.LatestReportTicks
        } else {
            if ([System.IO.Directory]::Exists($mailDir)) {
                try {
                    $mailDi = New-Object System.IO.DirectoryInfo($mailDir)
                    $briefFiles = @($mailDi.GetFiles("Persistent.MailBriefInfo_*"))
                    if ($briefFiles.Count -gt 0) {
                        $latestBrief = $briefFiles[0]
                        for ($bi = 1; $bi -lt $briefFiles.Count; $bi++) {
                            if ($briefFiles[$bi].LastWriteTimeUtc.Ticks -gt $latestBrief.LastWriteTimeUtc.Ticks) {
                                $latestBrief = $briefFiles[$bi]
                            }
                        }
                        $bd = Parse-RoKSaveKeyValues $latestBrief.FullName
                        if ($bd.ContainsKey("ScoutDiscoverReport")) {
                            $scoutDiscoverReport = [string]$bd["ScoutDiscoverReport"]
                        }
                        if ($latestBrief.LastWriteTimeUtc.Ticks -gt $latestReportTicks) {
                            $latestReportTicks = $latestBrief.LastWriteTimeUtc.Ticks
                        }
                    }

                    $mailFiles = @($mailDi.GetFiles("Persistent.Mail.*"))
                    $reportMailCount = $mailFiles.Count
                    foreach ($mf in $mailFiles) {
                        if ($mf.LastWriteTimeUtc.Ticks -gt $latestReportTicks) {
                            $latestReportTicks = $mf.LastWriteTimeUtc.Ticks
                        }
                    }
                } catch {}
            }

            if ([System.IO.Directory]::Exists($saveDir)) {
                try {
                    $saveDi = New-Object System.IO.DirectoryInfo($saveDir)
                    $scoutFindFiles = @($saveDi.GetFiles("ScoutFind_*"))
                    $scoutFinds     = $scoutFindFiles.Count
                    foreach ($sf in $scoutFindFiles) {
                        if ($sf.LastWriteTimeUtc.Ticks -gt $latestReportTicks) {
                            $latestReportTicks = $sf.LastWriteTimeUtc.Ticks
                        }
                    }
                } catch {}
            }
        }

        Set-BoundedTelemetryCacheEntry $script:ScoutMailReportCache $accName @{
            MailStamp           = $mailStamp
            CachedAt            = $nowUtc
            ScoutDiscoverReport = $scoutDiscoverReport
            ReportMailCount     = $reportMailCount
            ScoutFinds          = $scoutFinds
            LatestReportTicks   = $latestReportTicks
        } 256
    }

    $reportStamp = "$scoutDiscoverReport|$reportMailCount|$scoutFinds|$latestReportTicks"

    $stateObj = @{
        RealScoutLimit      = $realScoutLimit
        ActiveScouts        = $activeCount
        IdleScouts          = $idleCount
        MaxRemainingSec     = $maxRemSec
        ScoutDetails        = $scoutDetails
        FogClicks           = $fogDispatches
        FogTries            = $fogTries
        LastAckCode         = $lastAckCode
        ScoutUpdateNtf      = $scoutUpdateNtf
        CompletedNtf        = $completedNtf
        LastTargetPos       = $lastTargetPos
        LastExplorePct      = $lastExplorePct
        InCity              = $inCity
        IsInGame            = $isInGame
        ScoutFinds          = $scoutFinds
        ReportMailCount     = $reportMailCount
        ScoutDiscoverReport = $scoutDiscoverReport
        LatestReportTicks   = $latestReportTicks
        ReportStamp         = $reportStamp
        FarmActiveMarches   = $farmActive
        FarmMaxMarches      = $farmLimit
        FarmIdleHeroes      = $farmIdleHeros
        FarmIdleUnits       = $farmIdleUnits
        FarmDispatches      = $farmDispatches
        FarmAcks            = $farmAcks
        LastFarmDesc        = $lastFarmDesc
        FarmActiveHeroIds   = $farmActiveHeroIds
        BarbActiveMarches   = $barbActive
        BarbMaxMarches      = $barbLimit
        BarbUnlockedLv      = $barbUnlockedLv
        BarbCurAp           = $barbCurAp
        BarbMaxAp           = $barbMaxAp
        BarbDispatches      = $barbDispatches
        BarbAcks            = $barbAcks
        BarbRewardCnt       = $barbRewardCnt
        BarbStatus          = $barbStatus
        LastBarbDesc        = $lastBarbDesc
        LastBarbRewardDesc  = $lastBarbRwDesc
        ReapCount           = $reapCount
        ReapTotalBld        = $reapTotalBld
        ReapReadyBld        = $reapReadyBld
        ReapFood            = $reapFood
        ReapWood            = $reapWood
        ReapStone           = $reapStone
        ReapGold            = $reapGold
        LastReapDesc        = $lastReapDesc
        TrainActiveBld      = $trainActiveBld
        TrainTotalBld       = $trainTotalBld
        TrainReadyCollect   = $trainReadyCollect
        TrainIdlePending    = $trainIdlePending
        TrainNoRssBld       = $trainNoRssBld
        TrainCollectCnt     = $trainCollectCnt
        TrainStartCnt       = $trainStartCnt
        TrainDetailRaw      = $trainDetailRaw
        TrainDetailSummary  = (Format-TrainDetailSummary $trainDetailRaw)
        LastTrainDesc       = $lastTrainDesc
        CaveInvestigated    = $caveInvestigated
        CaveDiscovered      = $caveDiscovered
        CaveTotalMap        = $caveTotalMap
        CavePending         = $cavePending
        CaveActiveScouts    = $caveActiveScouts
        CaveScoutLimit      = $caveScoutLimit
        CaveDispatches      = $caveDispatches
        CaveAcks            = $caveAcks
        LastCaveDesc        = $lastCaveDesc
        VilVisited          = $vilVisited
        VilDiscovered       = $vilDiscovered
        VilPending          = $vilPending
        VilClaimed          = $vilClaimed
        MailClaimed         = $mailClaimed
        MailUnclaimed       = $mailUnclaimed
        BuildChLv           = $buildChLv
        BuildTargetLv       = $buildTargetLv
        BuildBusyQueues     = $buildBusyQueues
        BuildTotalQueues    = $buildTotalQueues
        BuildMinRemSec      = $buildMinRemSec
        BuildStatus         = $buildStatus
        BuildFocusName      = $buildFocusName
        BuildFocusLv        = $buildFocusLv
        BuildFromLv         = $buildFromLv
        BuildActionCnt      = $buildActionCnt
        LastBuildDesc       = $lastBuildDesc
        BuildLastErr        = $buildErrMsg
        BuildQueueDetail    = $buildQueueDetail
        TutSkipCnt          = $tutSkipCnt
        LastTutDesc         = $lastTutDesc
        GiftClaimCnt        = $giftClaimCnt
        GiftTotal           = $giftTotal
        GiftC1              = $giftC1
        GiftC2              = $giftC2
        GiftC3              = $giftC3
        GiftC4              = $giftC4
        GiftC5              = $giftC5
        GiftC6              = $giftC6
        LastGiftCat         = $lastGiftCat
        LastGiftDesc        = $lastGiftDesc
        TechCampusLv        = $techCampusLv
        TechDoneCnt         = $techDoneCnt
        TechTotalPlan       = $techTotalPlan
        TechActive          = $techActive
        TechSlotMax         = $techSlotMax
        TechMinRemSec       = $techMinRemSec
        TechStatus          = $techStatus
        TechFocusName       = $techFocusName
        TechFocusLv         = $techFocusLv
        TechFromLv          = $techFromLv
        TechExtraLv         = $techExtraLv
        TechActionCnt       = $techActionCnt
        LastTechDesc        = $lastTechDesc
        CmdOwnedCnt         = $cmdOwnedCnt
        CmdPlanCnt          = $cmdPlanCnt
        CmdDrawCnt          = $cmdDrawCnt
        CmdUpgradeCnt       = $cmdUpgradeCnt
        CmdActionCnt        = $cmdActionCnt
        CmdStatus           = $cmdStatus
        LastCmdDesc         = $lastCmdDesc
        RiftCurStage        = $riftCurStage
        RiftMaxStage        = $riftMaxStage
        RiftWins            = $riftWins
        RiftHangupCnt       = $riftHangupCnt
        RiftActionCnt       = $riftActionCnt
        RiftStatus          = $riftStatus
        LastRiftDesc        = $lastRiftDesc
        AlliHelpCnt         = $alliHelpCnt
        AlliTechCnt         = $alliTechCnt
        AlliGiftCnt         = $alliGiftCnt
        AlliActionCnt       = $alliActionCnt
        AlliState           = $alliState
        LastAlliCat         = $lastAlliCat
        LastAlliDesc        = $lastAlliDesc
        AlliBuildAid         = $alliBuildAid
        AlliBuildCanCreate   = $alliBuildCanCreate
        AlliBuildGrade       = $alliBuildGrade
        AlliBuildStatus      = $alliBuildStatus
        AlliBuildDispatchCnt = $alliBuildDispatchCnt
        AlliBuildPlaceCnt    = $alliBuildPlaceCnt
        AlliBuildLastDesc    = $alliBuildLastDesc
        ClanRole            = $clanRole
        ClanAid             = $clanAid
        ClanState           = $clanState
        ClanAbbr            = $clanAbbr
        ClanName            = $clanName
        ClanActionCnt       = $clanActionCnt
        LastClanCat         = $lastClanCat
        LastClanDesc        = $lastClanDesc
        MarketStatus        = $marketStatus
        MarketLeftSec       = $marketLeftSec
        MarketFreeRef       = $marketFreeRef
        MarketMaxRef        = $marketMaxRef
        MarketBoughtRss     = $marketBoughtRss
        MarketBoughtGem     = $marketBoughtGem
        MarketRefreshes     = $marketRefreshes
        MarketActionCnt     = $marketActionCnt
        LastMarketDesc      = $lastMarketDesc
        MarketLiveGoods     = $marketLiveGoods
        SpeedupActionCnt    = $speedupActionCnt
        SpdBuildCnt         = $spdBuildCnt
        SpdTechCnt          = $spdTechCnt
        SpdTrainCnt         = $spdTrainCnt
        LastSpdBuildDesc    = $lastSpdBuildDesc
        LastSpdTechDesc     = $lastSpdTechDesc
        LastSpdTrainDesc    = $lastSpdTrainDesc
        LastSpeedupCat      = $lastSpeedupCat
        LastSpeedupDesc     = $lastSpeedupDesc
        EventClaimCnt       = $eventClaimCnt
        EventTotal          = $eventTotal
        EventRegularCnt     = $eventRegularCnt
        LastEventDesc       = $lastEventDesc
        UseActionCnt        = $useActionCnt
        LastUseDesc         = $lastUseDesc
        GatherBuffState     = $gatherBuffState
        GatherBuffItemId    = $gatherBuffItemId
        GatherBuffEndSec    = $gatherBuffEndSec
        GatherBuffRemSec    = $gatherBuffRemSec
        GatherBag8h         = $gatherBag8h
        GatherBag24h        = $gatherBag24h
        ActiveBuffRaw       = $activeBuffRaw
        HealState           = $healState
        HealActiveCnt       = $healActiveCnt
        HealWoundedCnt      = $healWoundedCnt
        HealRemSec          = $healRemSec
        HealStartCnt        = $healStartCnt
        HealCollectCnt      = $healCollectCnt
        LastHealDesc        = $lastHealDesc
        TasksPaused         = $tasksPaused
        AccountOpCount      = $accountOpCount
        LastAccountOpCode   = $lastAccountOpCode
        LastAccountOpDetail = $lastAccountOpDetail
        LastAccountOpStatus = $lastAccountOpStatus
        LastAccountOpDesc   = $lastAccountOpDesc
    }

    Set-BoundedTelemetryCacheEntry $script:ScoutStateFileCache $accName @{
        Stamp     = $fullStamp
        CachedAt  = $nowUtc
        CheckedAt = $nowUtc
        State     = $stateObj
    } 256

    return $stateObj
}

function Get-LiveSessionBoxTelemetry([string]$accName, [DateTime]$launchUtc, [bool]$wasAlreadyRunning = $false) {
    $res = @{
        LogFresh            = $false
        EnteredGame         = $false
        SwitchingRole       = $false
        ActiveRoleId        = ""
        CreatingChar        = $false
        HasAutoFogStat      = $false
        HasAutoFogFarmStat  = $false
        HasAutoFogBarbStat  = $false
        HasAutoFogReapStat  = $false
        HasAutoFogTrainStat = $false
        HasAutoFogCaveStat  = $false
        HasAutoFogBuildStat = $false
        HasAutoFogTechStat  = $false
        HasAutoFogCmdStat   = $false
        HasAutoFogRiftStat  = $false
        HasAutoFogGiftStat  = $false
        HasAutoFogAllianceStat = $false
        HasAutoFogAlliBuildStat = $false
        HasAutoFogMarketStat = $false
        HasAutoFogOrderStat  = $false
        HasAutoFogRss       = $false
        AccName             = $accName
        OrderId             = ""
        OrderState          = ""
        ActiveScouts        = 0
        MovingScouts        = 0
        RealScoutLimit      = 1
        FogClicks           = 0
        FogTries            = 0
        FogIdleSec          = 999.0
        FogExplorePct       = 0.0
        FogAllCleared       = $false
        CavePending         = 0
        CaveActiveScouts    = 0
        CaveScoutLimit      = 0
        CaveDispatches      = 0
        CaveInvestigated    = 0
        CaveDiscovered      = 0
        VilPending          = 0
        MailUnclaimed       = 0
        FarmActiveMarches   = 0
        FarmMaxMarches      = 1
        FarmIdleHeroes      = 0
        FarmIdleUnits       = 0
        FarmDispatches      = 0
        FarmActiveHeroIds   = [int[]]@()
        BarbActiveMarches   = 0
        BarbMaxMarches      = 1
        BarbDispatches      = 0
        BarbStatus          = ""
        ReapReadyBld        = 0
        ReapTotalBld        = 0
        ReapAcks            = 0
        TrainActiveBld      = 0
        TrainTotalBld       = 0
        TrainReadyCollect   = 0
        TrainIdlePending    = 0
        TrainNoRssBld       = 0
        TrainCollectAcks    = 0
        TrainStartAcks      = 0
        BuildChLv           = 0
        BuildTargetLv       = 25
        BuildBusyQueues     = 0
        BuildTotalQueues    = 1
        BuildMinRemSec      = 0
        BuildStatus         = ""
        BuildActionCnt      = 0
        TechCampusLv        = 0
        TechDoneCnt         = 0
        TechTotalPlan       = 0
        TechActive          = 0
        TechSlotMax         = 1
        TechMinRemSec       = 0
        TechStatus          = ""
        TechActionCnt       = 0
        CmdDraws            = 0
        CmdUps              = 0
        CmdIdleSec          = 999.0
        RiftCurStage        = 0
        RiftWins            = 0
        RiftHangup          = 0
        RiftStatus          = ""
        GiftTotal           = 0
        GiftIdleSec         = 999.0
        AlliTotal           = 0
        AlliState           = ""
        AlliIdleSec         = 999.0
        AlliBuildAid         = [long]0
        AlliBuildCanCreate   = -1
        AlliBuildGrade       = 0
        AlliBuildStatus      = ""
        AlliBuildDispatchCnt = 0
        AlliBuildPlaceCnt    = 0
        AlliBuildLastDesc    = ""
        MarketStatus        = ""
        MarketBoughtRss     = 0
        MarketBoughtGem     = 0
        MarketActs          = 0
        MarketIdleSec       = 999.0
        HasAutoFogHealStat  = $false
        HealState           = ""
        HealActiveCnt       = 0
        HealWoundedCnt      = 0
        HealRemSec          = 0
        HealStartAcks       = 0
        HealCollectAcks     = 0
        TasksPaused         = $false
        AccountOpCount      = 0
        LastAccountOpCode   = ""
        LastSummary         = ""
    }
    if (-not $accName) { return $res }
    $logTxt = Join-Path $AccountsRoot "$accName\save\log.txt"
    if (-not [System.IO.File]::Exists($logTxt)) { return $res }

    try {
        $fi = New-Object System.IO.FileInfo($logTxt)
        if (-not $fi.Exists -or $fi.LastWriteTimeUtc -lt $launchUtc.AddSeconds(-2)) {
            return $res
        }
        $saveDirBox = Join-Path $AccountsRoot "$accName\save"
        $trFileBox = Join-Path $saveDirBox "target_role.txt"
        $arFileBox = Join-Path $saveDirBox "active_role.txt"
        $logStampTel = $fi.LastWriteTimeUtc.Ticks.ToString() + "_" + $fi.Length.ToString()
        $trStampTel  = [RoKWin32]::GetFileStampFast($trFileBox)
        $arStampTel  = [RoKWin32]::GetFileStampFast($arFileBox)
        $telFullStamp = "$logStampTel|$trStampTel|$arStampTel"
        $telCacheKey  = "$accName|$($launchUtc.Ticks)|$(if ($wasAlreadyRunning) { 1 } else { 0 })"

        if ($script:LiveTelemetryCache -and $script:LiveTelemetryCache.ContainsKey($telCacheKey)) {
            $tHit = $script:LiveTelemetryCache[$telCacheKey]
            if ($null -ne $tHit -and $tHit.Stamp -eq $telFullStamp) {
                $cloned = $tHit.BaseResult.Clone()
                $cloned.FarmActiveHeroIds = if ($null -ne $tHit.BaseResult.FarmActiveHeroIds) { [int[]]@($tHit.BaseResult.FarmActiveHeroIds) } else { [int[]]@() }
                $nowLocHit = [DateTime]::Now
                if ($tHit.LastGiftLineLocal -gt [DateTime]::MinValue) {
                    $cloned.GiftIdleSec = [Math]::Max(0.0, ($nowLocHit - $tHit.LastGiftLineLocal).TotalSeconds)
                }
                if ($tHit.LastAlliLineLocal -gt [DateTime]::MinValue) {
                    $cloned.AlliIdleSec = [Math]::Max(0.0, ($nowLocHit - $tHit.LastAlliLineLocal).TotalSeconds)
                }
                if ($tHit.LastMktActLocal -gt [DateTime]::MinValue) {
                    $cloned.MarketIdleSec = [Math]::Max(0.0, ($nowLocHit - $tHit.LastMktActLocal).TotalSeconds)
                }
                if ($tHit.LastFogActLocal -gt [DateTime]::MinValue) {
                    $cloned.FogIdleSec = [Math]::Max(0.0, ($nowLocHit - $tHit.LastFogActLocal).TotalSeconds)
                }
                if ($tHit.LastCmdLineLocal -gt [DateTime]::MinValue) {
                    $cloned.CmdIdleSec = [Math]::Max(0.0, ($nowLocHit - $tHit.LastCmdLineLocal).TotalSeconds)
                }
                $cloned.FogAllCleared = ($cloned.FogExplorePct -ge 99.95) -or ($cloned.HasAutoFogStat -and $cloned.MovingScouts -eq 0 -and $cloned.CaveActiveScouts -eq 0 -and $cloned.CavePending -le 0 -and $cloned.FogIdleSec -ge 15.0)
                return $cloned
            }
        }

        $res.LogFresh = $true
        $minLocal = if ($wasAlreadyRunning) { $launchUtc.ToLocalTime().AddSeconds(-10) } else { $launchUtc.ToLocalTime().AddMilliseconds(-400) }
        $lines = $null
        if ($script:PrefetchedLogDataCache -and $script:PrefetchedLogDataCache.ContainsKey($accName)) {
            $pfTel = $script:PrefetchedLogDataCache[$accName]
            if ($null -ne $pfTel -and $pfTel.LogStamp -eq $logStampTel -and $null -ne $pfTel.LogLines -and @($pfTel.LogLines).Count -gt 0) {
                $lines = @($pfTel.LogLines)
            }
        }
        if ($null -eq $lines) {
            $lines = @([RoKWin32]::ReadFileTailLinesShared($logTxt, 420))
        }

        # Role-Switch Gate: when save\target_role.txt specifies a target character, wait until ACTIVE_ROLE matches
        # and slice away pre-switch lines emitted by the previous character so NV1 completion never closes NV2 early!
        $wantRolePid = ""
        if ([System.IO.File]::Exists($trFileBox)) {
            try {
                $trRawBox = ([System.IO.File]::ReadAllText($trFileBox, [System.Text.Encoding]::UTF8)).Trim()
                if ($trRawBox) {
                    $trParts = $trRawBox.Split("|")
                    if ($trParts.Count -ge 1 -and $trParts[0] -match '^[1-9]\d+$') {
                        $wantRolePid = $trParts[0]
                    }
                }
            } catch {}
        }
        $diskActivePid = ""
        $arFileBox = Join-Path $saveDirBox "active_role.txt"
        if (Test-Path -LiteralPath $arFileBox) {
            try {
                $arRawBox = ([System.IO.File]::ReadAllText($arFileBox, [System.Text.Encoding]::UTF8)).Trim()
                if ($arRawBox) {
                    $arParts = $arRawBox.Split("|")
                    if ($arParts.Count -ge 1 -and $arParts[0] -match '^[1-9]\d+$') {
                        $diskActivePid = $arParts[0]
                    }
                }
            } catch {}
        }
        $lastLogActivePid = ""
        $lastLogActiveIdx = -1
        $sawNeedSdkSwitch = $false
        $sawSwitchingLine = $false
        for ($li = 0; $li -lt $lines.Count; $li++) {
            $lnScan = $lines[$li]
            if ($lnScan.IndexOf("AutoFogChar", [System.StringComparison]::Ordinal) -lt 0) { continue }
            if ($lnScan -match '^\[(\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}(?:\.\d+)?)\]') {
                $dtScan = [DateTime]::MinValue
                if ([DateTime]::TryParse($matches[1], [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::None, [ref]$dtScan)) {
                    if ($dtScan -lt $minLocal) { continue }
                }
            }
            if ($lnScan -match '"1"\s*:\s*"ACTIVE_ROLE"' -and $lnScan -match '"2"\s*:\s*"([1-9]\d+)"') {
                $lastLogActivePid = $matches[1]
                $lastLogActiveIdx = $li
                $sawSwitchingLine = $false
            }
            elseif ($lnScan -match '"1"\s*:\s*"SWITCHING"') {
                $sawSwitchingLine = $true
            }
            elseif ($lnScan -match '"1"\s*:\s*"NEED_SDK_SWITCH"') {
                $sawNeedSdkSwitch = $true
            }
        }
        $res.ActiveRoleId = if ($lastLogActivePid) { $lastLogActivePid } else { $diskActivePid }
        if ($wantRolePid -and (-not $sawNeedSdkSwitch)) {
            if ($sawSwitchingLine -or ($lastLogActivePid -and $lastLogActivePid -ne $wantRolePid) -or ((-not $lastLogActivePid) -and $diskActivePid -and $diskActivePid -ne $wantRolePid)) {
                $res.SwitchingRole = $true
                return $res
            }
            if ($lastLogActivePid -eq $wantRolePid -and $lastLogActiveIdx -gt 0) {
                $lines = @($lines[$lastLogActiveIdx..($lines.Count - 1)])
            }
        }

        $scoutsMap = @{}
        $sLimit = 1
        $nowLocal = [DateTime]::Now
        $lastFogActLocal   = [DateTime]::MinValue
        $lastGiftLineLocal = [DateTime]::MinValue
        $lastAlliLineLocal = [DateTime]::MinValue
        $lastMktActLocal   = [DateTime]::MinValue
        $lastCmdLineLocal  = [DateTime]::MinValue
        $farmStatHasHeroCsvTel = $false
        $farmRecentHeroIdsTel  = New-Object System.Collections.Generic.List[int]
        foreach ($ln in $lines) {
            if (-not $ln) { continue }
            if ($ln.IndexOf("AutoFog", [System.StringComparison]::Ordinal) -lt 0 -and
                $ln.IndexOf("Civilization", [System.StringComparison]::Ordinal) -lt 0 -and
                $ln.IndexOf("PreTutorial_v1_Step_", [System.StringComparison]::Ordinal) -lt 0 -and
                $ln.IndexOf("role_login", [System.StringComparison]::Ordinal) -lt 0 -and
                $ln.IndexOf("MemoryUse", [System.StringComparison]::Ordinal) -lt 0 -and
                $ln.IndexOf("justFinishStepIndex", [System.StringComparison]::Ordinal) -lt 0 -and
                $ln.IndexOf("game_enter_city", [System.StringComparison]::Ordinal) -lt 0 -and
                $ln.IndexOf("P33_StateEnterGame", [System.StringComparison]::Ordinal) -lt 0 -and
                $ln.IndexOf("P54_LoginOK", [System.StringComparison]::Ordinal) -lt 0 -and
                $ln.IndexOf("OnEnterCityClick", [System.StringComparison]::Ordinal) -lt 0 -and
                $ln.IndexOf("OnEnterMapClick", [System.StringComparison]::Ordinal) -lt 0) {
                continue
            }
            $curLineLocal = [DateTime]::MinValue
            # Strict per-line timestamp filter so stale lines from previous runs in save\log.txt are never misread
            if ($ln -match '^\[(\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}(?:\.\d+)?)\]') {
                $dtLine = [DateTime]::MinValue
                if ([DateTime]::TryParse($matches[1], [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::None, [ref]$dtLine)) {
                    if ($dtLine -lt $minLocal) { continue }
                    $curLineLocal = $dtLine
                }
            }

            if ($ln -match '"E"\s*:\s*"AutoFogRss"') {
                $res.EnteredGame   = $true
                $res.HasAutoFogRss = $true
            }
            elseif ($ln -match '"E"\s*:\s*"AutoFogStat"') {
                $res.EnteredGame    = $true
                $res.HasAutoFogStat = $true
                $sIdx = 1
                if ($ln -match '"1"\s*:\s*"(\d+)/(\d+)"') {
                    $sIdx   = [int]$matches[1]
                    $sLimit = [Math]::Max(1, [int]$matches[2])
                }
                $stCodeNow = 1
                if ($ln -match '"2"\s*:\s*"(\d+)\|(-?\d+)\|([\d\.eE\-]+)"') {
                    $stCodeNow        = [int]$matches[1]
                    $scoutsMap[$sIdx] = $stCodeNow
                    $rVal = 0.0
                    if ([double]::TryParse($matches[3], [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$rVal)) {
                        if ($rVal -gt 0.0001) {
                            $res.FogExplorePct = if ($rVal -le 1.0) { $rVal * 100.0 } else { $rVal / 100.0 }
                        }
                    }
                }
                elseif ($ln -match '"2"\s*:\s*"(\d+)\|') {
                    $stCodeNow        = [int]$matches[1]
                    $scoutsMap[$sIdx] = $stCodeNow
                }
                if ($stCodeNow -in @(2, 3, 4, 5) -and $curLineLocal -gt $lastFogActLocal) {
                    $lastFogActLocal = $curLineLocal
                }
            }
            elseif ($ln -match '"E"\s*:\s*"AutoFogTry"') {
                $res.EnteredGame = $true
                $res.FogTries++
                if ($curLineLocal -gt $lastFogActLocal) { $lastFogActLocal = $curLineLocal }
            }
            elseif ($ln -match '"E"\s*:\s*"AutoFogAck"') {
                $res.EnteredGame = $true
                if ($ln -match '"2"\s*:\s*"(0|1)"') {
                    $res.FogClicks++
                    if ($curLineLocal -gt $lastFogActLocal) { $lastFogActLocal = $curLineLocal }
                }
            }
            elseif ($ln -match '"E"\s*:\s*"AutoFogNtf"') {
                $res.EnteredGame = $true
            }
            elseif ($ln -match '"E"\s*:\s*"AutoFogFarmStat"') {
                $res.EnteredGame         = $true
                $res.HasAutoFogFarmStat  = $true
                $farmStatHasHeroCsvTel   = $false
                $res.FarmActiveHeroIds   = [int[]]@()
                if ($ln -match '"1"\s*:\s*"(\d+)/(\d+)"') {
                    $res.FarmActiveMarches = [int]$matches[1]
                    $res.FarmMaxMarches    = [Math]::Max(1, [int]$matches[2])
                }
                if ($ln -match '"2"\s*:\s*"(\d+)\|(\d+)"') {
                    $res.FarmIdleHeroes = [int]$matches[1]
                    $res.FarmIdleUnits  = [int]$matches[2]
                }
                if ($ln -match '"3"\s*:\s*"([^"]*)"') {
                    $farmStatHasHeroCsvTel = $true
                    $res.FarmActiveHeroIds = ConvertFrom-AutoFarmHeroIdCsv $matches[1]
                }
            }
            elseif ($ln -match '"E"\s*:\s*"AutoFogFarm"') {
                $res.EnteredGame = $true
                $res.FarmDispatches++
                if ($ln -match '"2"\s*:\s*"(\d+)\|(\d+)"') {
                    $hIdTel = [int]$matches[1]
                    if ($hIdTel -gt 0) { [void]$farmRecentHeroIdsTel.Add($hIdTel) }
                }
            }
            elseif ($ln -match '"E"\s*:\s*"AutoFogReapStat"') {
                $res.EnteredGame        = $true
                $res.HasAutoFogReapStat = $true
                if ($ln -match '"1"\s*:\s*"(\d+)/(\d+)"') {
                    $res.ReapReadyBld = [int]$matches[1]
                    $res.ReapTotalBld = [int]$matches[2]
                }
            }
            elseif ($ln -match '"E"\s*:\s*"AutoFogReap"') {
                $res.EnteredGame = $true
                $res.ReapAcks++
            }
            elseif ($ln -match '"E"\s*:\s*"AutoFogTrainStat"') {
                $res.EnteredGame         = $true
                $res.HasAutoFogTrainStat = $true
                if ($ln -match '"1"\s*:\s*"(\d+)/(\d+)"') {
                    $res.TrainActiveBld = [int]$matches[1]
                    $res.TrainTotalBld  = [int]$matches[2]
                }
                if ($ln -match '"2"\s*:\s*"(\d+)\|(\d+)\|(\d+)"') {
                    $res.TrainReadyCollect = [int]$matches[1]
                    $res.TrainIdlePending  = [int]$matches[2]
                    $res.TrainNoRssBld     = [int]$matches[3]
                }
            }
            elseif ($ln -match '"E"\s*:\s*"AutoFogHealStat"') {
                $res.EnteredGame        = $true
                $res.HasAutoFogHealStat = $true
                if ($ln -match '"1"\s*:\s*"([^"]*)"') { $res.HealState = $matches[1] }
                if ($ln -match '"2"\s*:\s*"(\d+)\|(\d+)"') {
                    $res.HealActiveCnt  = [int]$matches[1]
                    $res.HealWoundedCnt = [int]$matches[2]
                }
                if ($ln -match '"3"\s*:\s*"(\d+)"') { $res.HealRemSec = [int]$matches[1] }
            }
            elseif ($ln -match '"E"\s*:\s*"AutoFogTrain"') {
                $res.EnteredGame = $true
                if ($ln -match '"1"\s*:\s*"HEAL_START"') {
                    $res.HealStartAcks++
                } elseif ($ln -match '"1"\s*:\s*"HEAL_COLLECT"') {
                    $res.HealCollectAcks++
                } elseif ($ln -match '"1"\s*:\s*"COLLECT"') {
                    $res.TrainCollectAcks++
                } else {
                    $res.TrainStartAcks++
                }
            }
            elseif ($ln -match '"E"\s*:\s*"AutoFogCaveStat"') {
                $res.EnteredGame        = $true
                $res.HasAutoFogCaveStat = $true
                if ($ln -match '"1"\s*:\s*"(\d+)/(\d+)\|(\d+)"') {
                    $res.CaveInvestigated = [int]$matches[1]
                    $res.CaveDiscovered   = [int]$matches[2]
                }
                if ($ln -match '"2"\s*:\s*"(\d+)\|(\d+)(?:\|(\d+))?"') {
                    $res.CavePending      = [int]$matches[1]
                    $res.CaveActiveScouts = [int]$matches[2]
                    if ($matches[3]) { $res.CaveScoutLimit = [int]$matches[3] }
                }
                if ($ln -match '"3"\s*:\s*"(\d+)/(\d+)\|(\d+)\|(\d+)\|(\d+)\|(\d+)"') {
                    $res.VilPending    = [int]$matches[3]
                    $res.MailUnclaimed = [int]$matches[6]
                }
            }
            elseif ($ln -match '"E"\s*:\s*"(AutoFogCave|AutoFogVillage|AutoFogCaveMail)"') {
                $res.EnteredGame = $true
                if ($matches[1] -eq "AutoFogCave") {
                    $res.CaveDispatches++
                    if ($curLineLocal -gt $lastFogActLocal) { $lastFogActLocal = $curLineLocal }
                }
            }
            elseif ($ln -match '"E"\s*:\s*"AutoFogBuildStat"') {
                $res.EnteredGame         = $true
                $res.HasAutoFogBuildStat = $true
                if ($ln -match '"1"\s*:\s*"(\d+)/(\d+)"') {
                    $res.BuildChLv     = [int]$matches[1]
                    $res.BuildTargetLv = [int]$matches[2]
                }
                if ($ln -match '"2"\s*:\s*"(\d+)/(\d+)\|(-?\d+)"') {
                    $res.BuildBusyQueues  = [int]$matches[1]
                    $res.BuildTotalQueues = [Math]::Max(1, [int]$matches[2])
                    $res.BuildMinRemSec   = [Math]::Max(0, [int]$matches[3])
                }
                if ($ln -match '"3"\s*:\s*"([^"\|]*)\|') {
                    $res.BuildStatus = $matches[1]
                }
            }
            elseif ($ln -match '"E"\s*:\s*"AutoFogBuild"') {
                $res.EnteredGame = $true
                $res.BuildActionCnt++
            }
            elseif ($ln -match '"E"\s*:\s*"AutoFogTechStat"') {
                $res.EnteredGame        = $true
                $res.HasAutoFogTechStat = $true
                if ($ln -match '"1"\s*:\s*"(\d+)\|(\d+)/(\d+)"') {
                    $res.TechCampusLv  = [int]$matches[1]
                    $res.TechDoneCnt   = [int]$matches[2]
                    $res.TechTotalPlan = [int]$matches[3]
                }
                if ($ln -match '"2"\s*:\s*"(\d+)/(\d+)\|(-?\d+)"') {
                    $res.TechActive    = [int]$matches[1]
                    $res.TechSlotMax   = [Math]::Max(1, [int]$matches[2])
                    $res.TechMinRemSec = [Math]::Max(0, [int]$matches[3])
                }
                if ($ln -match '"3"\s*:\s*"([^"\|]*)\|') {
                    $res.TechStatus = $matches[1]
                }
            }
            elseif ($ln -match '"E"\s*:\s*"AutoFogTech"') {
                $res.EnteredGame = $true
                $res.TechActionCnt++
            }
            elseif ($ln -match '"E"\s*:\s*"AutoFogCmdStat"') {
                $res.EnteredGame       = $true
                $res.HasAutoFogCmdStat = $true
                if ($ln -match '"2"\s*:\s*"(\d+)\|(\d+)"') {
                    $res.CmdDraws = [int]$matches[1]
                    $res.CmdUps   = [int]$matches[2]
                }
            }
            elseif ($ln -match '"E"\s*:\s*"AutoFogCmd"') {
                $res.EnteredGame = $true
                if ($curLineLocal -gt [DateTime]::MinValue) {
                    $lastCmdLineLocal = $curLineLocal
                    $res.CmdIdleSec = [Math]::Max(0.0, ($nowLocal - $curLineLocal).TotalSeconds)
                }
            }
            elseif ($ln -match '"E"\s*:\s*"AutoFogRiftStat"') {
                $res.EnteredGame        = $true
                $res.HasAutoFogRiftStat = $true
                if ($ln -match '"1"\s*:\s*"(\d+)\|') {
                    $res.RiftCurStage = [int]$matches[1]
                }
                if ($ln -match '"2"\s*:\s*"(\d+)\|(\d+)"') {
                    $res.RiftWins   = [int]$matches[1]
                    $res.RiftHangup = [int]$matches[2]
                }
                if ($ln -match '"3"\s*:\s*"([^"\|]+)') {
                    $res.RiftStatus = $matches[1]
                }
            }
            elseif ($ln -match '"E"\s*:\s*"AutoFogRift"') {
                $res.EnteredGame = $true
            }
            elseif ($ln -match '"E"\s*:\s*"AutoFogGiftStat"') {
                $res.EnteredGame        = $true
                $res.HasAutoFogGiftStat = $true
                if ($ln -match '"1"\s*:\s*"(\d+)\|') {
                    $gt = [int]$matches[1]
                    if ($gt -gt $res.GiftTotal) { $res.GiftTotal = $gt }
                }
            }
            elseif ($ln -match '"E"\s*:\s*"AutoFogGift"') {
                $res.EnteredGame = $true
                if ($curLineLocal -gt $lastGiftLineLocal) { $lastGiftLineLocal = $curLineLocal }
                if ($ln -match '"3"\s*:\s*"(\d+)"') {
                    $gt = [int]$matches[1]
                    if ($gt -gt $res.GiftTotal) { $res.GiftTotal = $gt }
                } else {
                    $res.GiftTotal++
                }
            }
            elseif ($ln -match '"E"\s*:\s*"AutoFogAllianceStat"') {
                $res.EnteredGame            = $true
                $res.HasAutoFogAllianceStat = $true
                if ($ln -match '"1"\s*:\s*"(\d+)\|(\d+)\|(\d+)"') {
                    $at = [int]$matches[1] + [int]$matches[2] + [int]$matches[3]
                    if ($at -gt $res.AlliTotal) { $res.AlliTotal = $at }
                }
                if ($ln -match '"2"\s*:\s*"([^"]*)"') {
                    $res.AlliState = $matches[1]
                }
            }
            elseif ($ln -match '"E"\s*:\s*"AutoFogAlliance"') {
                $res.EnteredGame = $true
                if ($curLineLocal -gt $lastAlliLineLocal) { $lastAlliLineLocal = $curLineLocal }
                if ($ln -match '"3"\s*:\s*"(\d+)"') {
                    $at = [int]$matches[1]
                    if ($at -gt $res.AlliTotal) { $res.AlliTotal = $at }
                } else {
                    $res.AlliTotal++
                }
            }
            elseif ($ln -match '"E"\s*:\s*"AutoFogAlliBuildStat"') {
                $res.EnteredGame             = $true
                $res.HasAutoFogAlliBuildStat = $true
                if ($ln -match '"1"\s*:\s*"(\d+)\|(-?\d+)\|(-?\d+)') {
                    $res.AlliBuildAid       = [long]$matches[1]
                    $res.AlliBuildCanCreate = [int]$matches[2]
                    $res.AlliBuildGrade     = [int]$matches[3]
                }
                if ($ln -match '"3"\s*:\s*"([^"]*)"') {
                    $res.AlliBuildStatus = $matches[1]
                }
            }
            elseif ($ln -match '"E"\s*:\s*"AutoFogAlliBuild"') {
                $res.EnteredGame = $true
                $res.AlliBuildDispatchCnt++
                $abKind = ""; $abTroops = 0; $abPos = ""; $abKm = ""
                if ($ln -match '"1"\s*:\s*"([^"]*)"') { $abKind = $matches[1] }
                if ($ln -match '"2"\s*:\s*"[^"\|]*\|[^"\|]*\|(\d+)\|(\d+)"') {
                    $abTroops = [int]$matches[1]
                }
                if ($ln -match '"3"\s*:\s*"(-?\d+),(-?\d+)\|([^"]*)"') {
                    $abPos = "X:$($matches[1]) Y:$($matches[2])"
                    $abKm  = $matches[3]
                }
                $abKindVn = switch ($abKind) {
                    "FLAG"        { U "X\u00e2y C\u1edd LM" }
                    "FORT"        { U "X\u00e2y Ph\u00e1o \u0111\u00e0i LM" }
                    "MINE"        { U "X\u00e2y B\u00e3i LM (Farm ti\u1ebfp)" }
                    "MINE_GATHER" { U "Thu th\u1eadp B\u00e3i LM" }
                    default       { $abKind }
                }
                $posPart = if ($abPos) { " @ $abPos" } else { "" }
                $kmPart  = if ($abKm) { " | ${abKm}km" } else { "" }
                $res.AlliBuildLastDesc = "$abKindVn ($abTroops " + (U "l\u00ednh") + ")$posPart$kmPart"
            }
            elseif ($ln -match '"E"\s*:\s*"AutoFogAlliBuildAck"') {
                $res.EnteredGame = $true
                if ($ln -match '"2"\s*:\s*"0"') {
                    $res.AlliBuildStatus = "DISPATCH_ERR"
                }
            }
            elseif ($ln -match '"E"\s*:\s*"AutoFogAlliBuildMineAck"') {
                $res.EnteredGame = $true
                $maOk = ""; $maType = ""; $maPos = ""
                if ($ln -match '"2"\s*:\s*"([^"]*)"') { $maOk = $matches[1] }
                if ($ln -match '"3"\s*:\s*"([^"\|]*)\|(-?\d+),(-?\d+)"') {
                    $maType = $matches[1]
                    $maPos  = "X:$($matches[2]) Y:$($matches[3])"
                }
                if ($maOk -eq "1") {
                    $res.AlliBuildPlaceCnt++
                    $res.AlliBuildLastDesc = (U "\u0110\u1eb7t B\u00e3i LM (") + $maType + ") @ $maPos"
                }
            }
            elseif ($ln -match '"E"\s*:\s*"AutoFogMarketStat"') {
                $res.EnteredGame          = $true
                $res.HasAutoFogMarketStat = $true
                if ($ln -match '"1"\s*:\s*"([^"\|]+)\|') {
                    $res.MarketStatus = $matches[1]
                }
                if ($ln -match '"2"\s*:\s*"(\d+)\|(\d+)\|(\d+)\|(\d+)"') {
                    $br = [int]$matches[1]; $bg = [int]$matches[2]; $ma = [int]$matches[4]
                    if ($ma -gt $res.MarketActs -and $curLineLocal -gt $lastMktActLocal) {
                        $lastMktActLocal = $curLineLocal
                    }
                    $res.MarketBoughtRss = $br
                    $res.MarketBoughtGem = $bg
                    $res.MarketActs      = $ma
                }
            }
            elseif ($ln -match '"E"\s*:\s*"AutoFogOrderStat"') {
                $res.EnteredGame = $true
                $res.HasAutoFogOrderStat = $true
                if ($ln -match '"1"\s*:\s*"([^"\|]*)\|([^"\|]*)\|([^"]*)"') {
                    $res.OrderId    = $matches[1]
                    $res.OrderState = $matches[3]
                }
            }
            elseif ($ln -match '"E"\s*:\s*"AutoFogOrderSend"') {
                $res.EnteredGame = $true
                $res.HasAutoFogOrderStat = $true
                if ($ln -match '"1"\s*:\s*"([^"\|]*)\|') {
                    $res.OrderId = $matches[1]
                }
                if ($ln -match '"3"\s*:\s*"[^"\|]*\|[^"\|]*\|[^"\|]*\|[^"\|]*\|[^"\|]*\|[^"\|]*\|([^"]*)"') {
                    $res.OrderState = $matches[1]
                }
            }
            elseif ($ln -match '"E"\s*:\s*"(AutoFogSpeedup|AutoFogSpeedupStat)"') {
                $res.EnteredGame = $true
            }
            elseif ($ln -match '"E"\s*:\s*"AutoFogBarbStat"') {
                $res.EnteredGame        = $true
                $res.HasAutoFogBarbStat = $true
                if ($ln -match '"1"\s*:\s*"(\d+)/(\d+)\|') {
                    $res.BarbActiveMarches = [int]$matches[1]
                    $res.BarbMaxMarches    = [Math]::Max(1, [int]$matches[2])
                }
                if ($ln -match '"3"\s*:\s*"([^"]*)"') {
                    $res.BarbStatus = $matches[1]
                }
            }
            elseif ($ln -match '"E"\s*:\s*"(AutoFogBarb|AutoFogBarbReward)"') {
                $res.EnteredGame = $true
                if ($ln -match '"E"\s*:\s*"AutoFogBarb"') { $res.BarbDispatches++ }
            }
            elseif ($ln -match '"E"\s*:\s*"AutoFogTut"') {
                if ($ln -match '"1"\s*:\s*"(AUTO_CHOOSE_CIV|SKIP_CG_VIDEO)"') {
                    $res.CreatingChar = $true
                }
                else {
                    $res.EnteredGame = $true
                }
            }
            elseif ($ln -match '"E"\s*:\s*"(OpenCivilization|ChooseCivilization)"' -or $ln -match 'PreTutorial_v1_Step_') {
                $res.CreatingChar = $true
            }
            elseif ($ln -match '"E"\s*:\s*"(role_login|MemoryUse)"' -or $ln -match '"justFinishStepIndex"\s*:' -or $ln -match 'game_enter_city|P33_StateEnterGame|P54_LoginOK') {
                $res.EnteredGame = $true
            }
            elseif ($ln -match '"E"\s*:\s*"(OnEnterCityClick|OnEnterMapClick)"') {
                $res.EnteredGame = $true
            }
            elseif ($ln -match '"E"\s*:\s*"AutoFogChar"' -and $ln -match '"1"\s*:\s*"ACTIVE_ROLE"') {
                $res.EnteredGame = $true
            }
            elseif ($ln -match '"E"\s*:\s*"AutoFogBotControl"') {
                $res.EnteredGame = $true
                if ($ln -match '"1"\s*:\s*"([^"]*)"') {
                    if ($matches[1] -eq "PAUSED") { $res.TasksPaused = $true }
                    elseif ($matches[1] -eq "RESUMED") { $res.TasksPaused = $false }
                }
            }
            elseif ($ln -match '"E"\s*:\s*"AutoFogAccountOp"') {
                $res.EnteredGame = $true
                $res.AccountOpCount++
                if ($ln -match '"1"\s*:\s*"([^"]*)"') { $res.LastAccountOpCode = $matches[1] }
            }
        }
        if ($lastGiftLineLocal -gt [DateTime]::MinValue) {
            $res.GiftIdleSec = [Math]::Max(0.0, ($nowLocal - $lastGiftLineLocal).TotalSeconds)
        }
        if ($lastAlliLineLocal -gt [DateTime]::MinValue) {
            $res.AlliIdleSec = [Math]::Max(0.0, ($nowLocal - $lastAlliLineLocal).TotalSeconds)
        }
        if ($lastMktActLocal -gt [DateTime]::MinValue) {
            $res.MarketIdleSec = [Math]::Max(0.0, ($nowLocal - $lastMktActLocal).TotalSeconds)
        }
        if ($lastFogActLocal -gt [DateTime]::MinValue) {
            $res.FogIdleSec = [Math]::Max(0.0, ($nowLocal - $lastFogActLocal).TotalSeconds)
        }
        $res.FarmActiveHeroIds = Resolve-AutoFarmActiveHeroIds $farmStatHasHeroCsvTel $res.FarmActiveHeroIds ([int]$res.FarmActiveMarches) ([int[]]$farmRecentHeroIdsTel.ToArray())
        $res.RealScoutLimit = $sLimit
        $actSc    = 0
        $movingSc = 0
        foreach ($k in $scoutsMap.Keys) {
            $stVal = [int]$scoutsMap[$k]
            if ($stVal -ne 1) { $actSc++ }
            if ($stVal -in @(2, 3, 4, 5)) { $movingSc++ }
        }
        $res.ActiveScouts  = $actSc
        $res.MovingScouts  = $movingSc
        $res.FogAllCleared = ($res.FogExplorePct -ge 99.95) -or ($res.HasAutoFogStat -and $movingSc -eq 0 -and $res.CaveActiveScouts -eq 0 -and $res.CavePending -le 0 -and $res.FogIdleSec -ge 15.0)
        Set-BoundedTelemetryCacheEntry $script:LiveTelemetryCache $telCacheKey @{
            Stamp             = $telFullStamp
            BaseResult        = $res.Clone()
            LastFogActLocal   = $lastFogActLocal
            LastGiftLineLocal = $lastGiftLineLocal
            LastAlliLineLocal = $lastAlliLineLocal
            LastMktActLocal   = $lastMktActLocal
            LastCmdLineLocal  = $lastCmdLineLocal
        } 256
    } catch {}
    return $res
}

function Test-BoxSessionTasksDone($tel, [double]$inGameSec, [bool]$wantFog, [bool]$wantFarm, [int]$holdModeSec, [bool]$wantHarvest = $false, [bool]$wantTrain = $false, [bool]$wantCave = $false, [int]$orchMode = 1, [int]$queueCount = 2, [bool]$wantBuild = $false, [bool]$wantGift = $false, [bool]$wantResearch = $false, [bool]$wantCmd = $false, [bool]$wantRift = $false, [bool]$wantAlliance = $false, [bool]$wantMarket = $false, [bool]$wantClan = $false, [bool]$wantEvent = $false, [bool]$wantUse = $false, [bool]$wantBarb = $false, [bool]$wantAllianceBuild = $false, [string]$accName = "") {
    if (-not $tel -or (-not $tel.EnteredGame)) {
        return @{ Done = $false; Reason = (U "\u0110ang v\u00e0o Game...") }
    }

    $effAcc = if ($accName) { $accName } elseif ($tel.ContainsKey("AccName") -and $tel.AccName) { [string]$tel.AccName } else { "" }
    $ordActive = $false
    $ordIdTag  = ""
    if ($effAcc) {
        $ordFlagPath = Join-Path $AccountsRoot "$effAcc\save\autoorder.on"
        if ([System.IO.File]::Exists($ordFlagPath)) {
            $ordActive = $true
            $ordCfgPath = Join-Path $AccountsRoot "$effAcc\save\autoorder_cfg.txt"
            if ([System.IO.File]::Exists($ordCfgPath)) {
                try {
                    $cfgRaw = [System.IO.File]::ReadAllText($ordCfgPath, [System.Text.Encoding]::UTF8)
                    if ($cfgRaw -match '(?m)^ORDER_ID=([^\r\n]+)') {
                        $ordIdTag = $matches[1].Trim()
                    }
                } catch {}
            }
        }
        if ((Get-Command Test-IsBoxAssignedToActiveOrder -ErrorAction SilentlyContinue) -and (Test-IsBoxAssignedToActiveOrder $effAcc)) {
            $ordActive = $true
            if (-not $ordIdTag -and (Get-Command Get-ActiveOrderForBox -ErrorAction SilentlyContinue)) {
                $actOrdTel = Get-ActiveOrderForBox $effAcc
                if ($actOrdTel -and $actOrdTel.Id) { $ordIdTag = [string]$actOrdTel.Id }
            }
        }
    } elseif ($tel.ContainsKey("HasAutoFogOrderStat") -and $tel.HasAutoFogOrderStat -and ($tel.OrderState -notin @("", "DONE", "CANCELLED", "REASSIGNED"))) {
        $ordActive = $true
        if ($tel.OrderId) { $ordIdTag = [string]$tel.OrderId }
    }
    if ($ordActive) {
        $idPart = if ($ordIdTag) { " [$ordIdTag]" } else { "" }
        return @{ Done = $false; Reason = ((U "\u0110ang giao RSS \u0111\u01a1n") + $idPart) }
    }

    # Sequential mode with only 1 Box in queue: keep running continuously without pointless close-reopen loops
    if ($orchMode -eq 0 -and $queueCount -le 1) {
        return @{ Done = $false; Reason = ((U "\u0110ang ch\u1ea1y li\u00ean t\u1ee5c 1 Box (") + [int]$inGameSec + "s)") }
    }

    # Pure Smart Auto-Completion Mode (no fixed duration timer): wait minimum 15s for handlers + AutoFogRss snapshot
    if ($inGameSec -lt 15) {
        $wRem = [int][Math]::Ceiling(15 - $inGameSec)
        return @{ Done = $false; Reason = ((U "\u0110ang \u0111\u1ed3ng b\u1ed9 & qu\u00e9t d\u1eef li\u1ec7u (") + $wRem + "s)") }
    }

    if ((-not $wantFog) -and (-not $wantCave) -and (-not $wantFarm) -and (-not $wantBarb) -and (-not $wantHarvest) -and (-not $wantTrain) -and (-not $wantBuild) -and (-not $wantGift) -and (-not $wantResearch) -and (-not $wantCmd) -and (-not $wantRift) -and (-not $wantAlliance) -and (-not $wantAllianceBuild) -and (-not $wantMarket) -and (-not $wantClan) -and (-not $wantEvent) -and (-not $wantUse)) {
        if ($inGameSec -ge 18 -or $tel.HasAutoFogRss) {
            return @{ Done = $true; Reason = (U "\u0110\u00e3 c\u1eadp nh\u1eadt d\u1eef li\u1ec7u Nh\u00e2n v\u1eadt") }
        }
        return @{ Done = $false; Reason = (U "\u0110ang \u0111\u1ecdc d\u1eef li\u1ec7u Nh\u00e2n v\u1eadt...") }
    }

    $fogDone = $true
    if ($wantFog) {
        $fogTrulyCleared = ($tel.FogAllCleared -and $inGameSec -ge 35)
        if ($orchMode -eq 0) {
            # Sequential rotation across multiple Boxes: run 3 minutes per Box turn (or rotate early if 100% cleared)
            $fogDone = ($fogTrulyCleared -or ($inGameSec -ge 180))
        } else {
            # Run-All mode: keep game open while scouts actively explore fog until 100% cleared
            $fogDone = $fogTrulyCleared
        }
    }

    $caveDone = $true
    if ($wantCave) {
        $allCavesCleared = ($tel.HasAutoFogCaveStat -and $tel.CavePending -le 0 -and $tel.CaveActiveScouts -le 0 -and $tel.VilPending -le 0 -and $tel.MailUnclaimed -le 0 -and $inGameSec -ge 24)
        if ($orchMode -eq 0) {
            $caveDone = ($allCavesCleared -or ($inGameSec -ge 180))
        } else {
            $caveDone = $allCavesCleared
        }
    }

    $farmDone = $true
    if ($wantFarm) {
        $marchesFull = ($tel.HasAutoFogFarmStat -and ($tel.FarmActiveMarches -ge $tel.FarmMaxMarches) -and $inGameSec -ge 18)
        $noIdleArmy  = ($tel.HasAutoFogFarmStat -and ($tel.FarmIdleHeroes -le 0 -or $tel.FarmIdleUnits -le 0) -and $inGameSec -ge 22)
        $farmTimeout = ($inGameSec -ge 65)
        $farmDone    = ($marchesFull -or $noIdleArmy -or $farmTimeout)
    }

    $harvestDone = $true
    if ($wantHarvest) {
        $reapedOrEmpty = ($tel.ReapAcks -ge 1 -and $inGameSec -ge 16) -or ($tel.HasAutoFogReapStat -and $tel.ReapReadyBld -le 0 -and $inGameSec -ge 16)
        $reapTimeout   = ($inGameSec -ge 30)
        $harvestDone   = ($reapedOrEmpty -or $reapTimeout)
    }

    $trainDone = $true
    if ($wantTrain) {
        $wantAutoHeal = ($null -eq $script:TrainConfig -or $null -eq $script:TrainConfig.AutoHeal -or [bool]$script:TrainConfig.AutoHeal)
        $healSoonBusy = ($wantAutoHeal -and $tel.HasAutoFogHealStat -and $tel.HealState -eq "HEALING" -and $tel.HealRemSec -le 18 -and $inGameSec -lt 45)
        $allQueuedOrBusy = ($tel.HasAutoFogTrainStat -and $tel.TrainReadyCollect -le 0 -and $tel.TrainIdlePending -le 0 -and (-not $healSoonBusy) -and $inGameSec -ge 20)
        $trainTimeout    = ($inGameSec -ge 50)
        $trainDone       = ($allQueuedOrBusy -or $trainTimeout)
    }

    $buildDone = $true
    if ($wantBuild) {
        $targetReached = ($tel.HasAutoFogBuildStat -and $tel.BuildStatus -eq "DONE" -and $inGameSec -ge 16)
        $queuesLongBusy = ($tel.HasAutoFogBuildStat -and $tel.BuildTotalQueues -gt 0 -and $tel.BuildBusyQueues -ge $tel.BuildTotalQueues -and $tel.BuildMinRemSec -gt 45 -and $inGameSec -ge 18)
        $blockedLong = ($tel.HasAutoFogBuildStat -and (
            (($tel.BuildStatus -in @("NO_RSS", "NO_ITEM", "NO_SPACE", "WAIT_PRE", "WAIT_NEW")) -and $inGameSec -ge 20) -or
            (($tel.BuildStatus -eq "NO_QUEUE_TIME") -and $inGameSec -ge 32)
        ) -and ($tel.BuildBusyQueues -le 0 -or $tel.BuildMinRemSec -gt 45))
        $waitUpgLong = ($tel.HasAutoFogBuildStat -and $tel.BuildStatus -eq "WAIT_UPG" -and $tel.BuildMinRemSec -gt 45 -and $inGameSec -ge 20)
        $noStatFallback = ((-not $tel.HasAutoFogBuildStat) -and $inGameSec -ge 55)
        $seqTurnCap = ($orchMode -eq 0 -and $inGameSec -ge 180)
        $buildDone = ($targetReached -or $queuesLongBusy -or $blockedLong -or $waitUpgLong -or $noStatFallback -or $seqTurnCap)
    }

    $researchDone = $true
    if ($wantResearch) {
        $rDoneAll    = ($tel.HasAutoFogTechStat -and $tel.TechStatus -eq "DONE" -and $inGameSec -ge 16)
        $rBusyLong   = ($tel.HasAutoFogTechStat -and $tel.TechSlotMax -gt 0 -and $tel.TechActive -ge $tel.TechSlotMax -and $tel.TechMinRemSec -gt 45 -and $inGameSec -ge 18)
        $rBlocked    = ($tel.HasAutoFogTechStat -and ($tel.TechStatus -in @("NO_CAMPUS", "CAMPUS_UPG", "WAIT_CAMPUS", "NO_RSS", "WAIT_PRE")) -and ($tel.TechActive -le 0 -or $tel.TechMinRemSec -gt 45) -and $inGameSec -ge 20)
        $rNoStat     = ((-not $tel.HasAutoFogTechStat) -and $inGameSec -ge 55)
        $rSeqCap     = ($orchMode -eq 0 -and $inGameSec -ge 180)
        $researchDone = ($rDoneAll -or $rBusyLong -or $rBlocked -or $rNoStat -or $rSeqCap)
    }

    $giftDone = $true
    if ($wantGift) {
        $giftSettled = ($tel.HasAutoFogGiftStat -and $tel.GiftIdleSec -ge 7.5 -and $inGameSec -ge 24)
        $giftTimeout = ($inGameSec -ge 50)
        $giftDone    = ($giftSettled -or $giftTimeout)
    }

    $cmdDone = $true
    if ($wantCmd) {
        $cmdSettled = ($tel.HasAutoFogCmdStat -and $tel.CmdIdleSec -ge 7.0 -and $inGameSec -ge 20)
        $cmdTimeout = ($inGameSec -ge 45)
        $cmdDone    = ($cmdSettled -or $cmdTimeout)
    }

    $riftDone = $true
    if ($wantRift) {
        $inBattleNow = ($tel.RiftStatus -in @("ENTERING", "LOADING_STAGE", "DEPLOYING", "IN_BATTLE", "NEXT_STAGE"))
        $riftSettled = ($tel.HasAutoFogRiftStat -and (-not $inBattleNow) -and ($tel.RiftStatus -in @("COOLDOWN", "WAIT_RETRY", "ALL_PASSED", "REACHED_MAX", "CLOSED", "AFK_ONLY")) -and $inGameSec -ge 22)
        $riftSeqCap  = ($orchMode -eq 0 -and (-not $inBattleNow) -and $inGameSec -ge 240)
        $riftNoStat  = ((-not $tel.HasAutoFogRiftStat) -and $inGameSec -ge 55)
        $riftDone    = ($riftSettled -or $riftSeqCap -or $riftNoStat)
    }

    $alliDone = $true
    if ($wantAlliance) {
        $alliNoMember = ($tel.HasAutoFogAllianceStat -and $tel.AlliState -eq "NO_ALLIANCE" -and $inGameSec -ge 16)
        $alliSettled  = ($tel.HasAutoFogAllianceStat -and $tel.AlliIdleSec -ge 7.0 -and $inGameSec -ge 22)
        $alliTimeout  = ($inGameSec -ge 45)
        $alliDone     = ($alliNoMember -or $alliSettled -or $alliTimeout)
    }

    $marketDone = $true
    if ($wantMarket) {
        $mktAbsent  = ($tel.HasAutoFogMarketStat -and ($tel.MarketStatus -in @("ABSENT", "NO_BLDG")) -and $inGameSec -ge 16)
        $mktSettled = ($tel.HasAutoFogMarketStat -and $tel.MarketIdleSec -ge 8.0 -and $inGameSec -ge 22)
        $mktTimeout = ($inGameSec -ge 45)
        $marketDone = ($mktAbsent -or $mktSettled -or $mktTimeout)
    }

    $clanDone = $true
    if ($wantClan) {
        $clanDone = ($inGameSec -ge 35)
    }

    $eventDone = $true
    if ($wantEvent) {
        $eventDone = ($inGameSec -ge 30)
    }

    $useDone = $true
    if ($wantUse) {
        $useDone = ($inGameSec -ge 26)
    }

    $barbDone = $true
    if ($wantBarb) {
        $barbOutAp   = ($tel.HasAutoFogBarbStat -and ($tel.BarbStatus -in @("LOW_AP", "NO_TROOPS", "NO_HERO")) -and $inGameSec -ge 20)
        $barbSeqTurn = ($orchMode -eq 0 -and $inGameSec -ge 180)
        $barbNoStat  = ((-not $tel.HasAutoFogBarbStat) -and $inGameSec -ge 60)
        $barbDone    = ($barbOutAp -or $barbSeqTurn -or $barbNoStat)
    }

    $alliBuildDone = $true
    if ($wantAllianceBuild) {
        $abTerminal = ($tel.HasAutoFogAlliBuildStat -and ($tel.AlliBuildStatus -in @("IDLE", "NO_ALLIANCE", "OUT_OF_RADIUS", "NO_SIEGE_TROOPS", "NO_TROOPS", "NO_HERO", "SLOTS_FULL", "NO_COORD", "NO_PRIVILEGE", "DISPATCHED", "PLACED_MINE")) -and $inGameSec -ge 30)
        $abActed    = (($tel.AlliBuildDispatchCnt -gt 0 -or $tel.AlliBuildPlaceCnt -gt 0) -and $inGameSec -ge 30)
        $abTimeout  = ($inGameSec -ge 55)
        $alliBuildDone = ($abTerminal -or $abActed -or $abTimeout)
    }

    if ($fogDone -and $caveDone -and $farmDone -and $barbDone -and $harvestDone -and $trainDone -and $buildDone -and $researchDone -and $cmdDone -and $riftDone -and $giftDone -and $alliDone -and $alliBuildDone -and $marketDone -and $clanDone -and $eventDone -and $useDone) {
        $parts = @()
        if ($wantFog)     { $parts += (U "D\u00f2 s\u01b0\u01a1ng (") + "$($tel.ActiveScouts)/$($tel.RealScoutLimit)" + ")" }
        if ($wantCave)    { $parts += (U "D\u00f2 hang (") + "$($tel.CaveInvestigated)/$($tel.CaveDiscovered)" + ")" }
        if ($wantFarm)    { $parts += (U "Farm (") + "$($tel.FarmActiveMarches)/$($tel.FarmMaxMarches) " + (U "\u0111\u1ea1o)") }
        if ($wantBarb)    { $parts += (U "\u0110\u00e1nh qu\u00e1i (") + "$($tel.BarbDispatches) " + (U "tr\u1eadn)") }
        if ($wantHarvest) { $parts += (U "Thu ho\u1ea1ch (") + "$($tel.ReapAcks)" + ")" }
        if ($wantTrain)   { $parts += (U "Luy\u1ec7n qu\u00e2n (") + "$($tel.TrainActiveBld)/$($tel.TrainTotalBld)" + ")" }
        if ($wantBuild) {
            $bTag = if ($tel.BuildTargetLv -gt 0) { "CH Lv$($tel.BuildChLv)/$($tel.BuildTargetLv)" } else { "CH Lv$($tel.BuildChLv)" }
            $parts += ((U "X\u00e2y d\u1ef1ng (") + $bTag + ")")
        }
        if ($wantResearch) {
            $rTag = if ($tel.TechTotalPlan -gt 0) { "$($tel.TechDoneCnt)/$($tel.TechTotalPlan)" } else { "HV Lv$($tel.TechCampusLv)" }
            $parts += ((U "Nghi\u00ean c\u1ee9u (") + $rTag + ")")
        }
        if ($wantCmd)      { $parts += (U "Ch\u1ec9 huy (+") + "$($tel.CmdDraws + $tel.CmdUps)" + ")" }
        if ($wantRift)     { $parts += (U "PB B\u00e1o Th\u00f9 (M\u00e0n ") + "$($tel.RiftCurStage)" + ")" }
        if ($wantGift)     { $parts += (U "Nh\u1eadn qu\u00e0 (") + "$($tel.GiftTotal)" + ")" }
        if ($wantAlliance)      { $parts += (U "Li\u00ean minh (") + "$($tel.AlliTotal)" + ")" }
        if ($wantAllianceBuild) { $parts += (U "X\u00e2y LM (") + "$($tel.AlliBuildDispatchCnt)" + ")" }
        if ($wantMarket)   { $parts += (U "Ch\u1ee3 (") + "$($tel.MarketBoughtRss + $tel.MarketBoughtGem)" + ")" }
        if ($wantClan)     { $parts += (U "T\u1ea1o/V\u00e0o LM") }
        if ($wantEvent)    { $parts += (U "Qu\u00e0 Event") }
        if ($wantUse)      { $parts += (U "Auto S\u1eed D\u1ee5ng") }
        return @{ Done = $true; Reason = ($parts -join " + ") }
    }

    $waitParts = @()
    if ($wantFog -and (-not $fogDone)) {
        if ($orchMode -eq 0) {
            $remF = [Math]::Max(0, [int](180 - $inGameSec))
            $waitParts += ((U "D\u00f2 s\u01b0\u01a1ng (C\u00f2n ") + $remF + "s)")
        } else {
            $waitParts += ((U "D\u00f2 s\u01b0\u01a1ng (") + "$($tel.ActiveScouts)/$($tel.RealScoutLimit)" + ")")
        }
    }
    if ($wantCave -and (-not $caveDone)) {
        $waitParts += ((U "D\u00f2 hang (C\u00f2n ") + "$($tel.CavePending)" + ")")
    }
    if ($wantFarm -and (-not $farmDone))         { $waitParts += (U "Qu\u00e9t m\u1ecf Farm") }
    if ($wantBarb -and (-not $barbDone))         { $waitParts += (U "\u0110\u00e1nh qu\u00e1i & Nh\u1eadn qu\u00e0") }
    if ($wantHarvest -and (-not $harvestDone))   { $waitParts += (U "Thu ho\u1ea1ch Th\u00e0nh") }
    if ($wantTrain -and (-not $trainDone))       { $waitParts += (U "Luy\u1ec7n & Nh\u1eadn l\u00ednh") }
    if ($wantBuild -and (-not $buildDone))       { $waitParts += (U "X\u00e2y & N\u00e2ng c\u00f4ng tr\u00ecnh") }
    if ($wantResearch -and (-not $researchDone)) { $waitParts += (U "Nghi\u00ean c\u1ee9u H\u1ecdc vi\u1ec7n") }
    if ($wantCmd -and (-not $cmdDone))           { $waitParts += (U "Tuy\u1ec3n & N\u00e2ng Ch\u1ec9 huy") }
    if ($wantRift -and (-not $riftDone))         { $waitParts += ((U "PB Con \u0110\u01b0\u1eddng B\u00e1o Th\u00f9 (M\u00e0n ") + "$($tel.RiftCurStage)" + ")") }
    if ($wantGift -and (-not $giftDone))         { $waitParts += (U "Nh\u1eadn qu\u00e0 mi\u1ec5n ph\u00ed") }
    if ($wantAlliance -and (-not $alliDone))           { $waitParts += (U "Auto Li\u00ean minh") }
    if ($wantAllianceBuild -and (-not $alliBuildDone)) { $waitParts += (U "X\u00e2y Li\u00ean Minh") }
    if ($wantMarket -and (-not $marketDone))     { $waitParts += (U "Auto Ch\u1ee3 (Th\u01b0\u01a1ng nh\u00e2n)") }
    return @{ Done = $false; Reason = (($waitParts -join " & ") + " (" + [int]$inGameSec + "s)") }
}

if (-not $script:BoxLogHealthCache) {
    $script:BoxLogHealthCache = [hashtable]::Synchronized((New-Object System.Collections.Hashtable ([System.StringComparer]::OrdinalIgnoreCase)))
}
function Get-BoxLogHealth([string]$accName) {
    $logTxt = "$AccountsRoot\$accName\save\log.txt"
    $nowUtc = [DateTime]::UtcNow
    $raw = [RoKAsyncEngine]::CheckBoxLogHealthFast($logTxt)
    $parts = $raw.Split('|', 4)
    $stamp   = if ($parts.Count -ge 1) { $parts[0] } else { "0" }
    $changed = ($parts.Count -ge 2 -and $parts[1] -eq "1")
    $disc    = ($parts.Count -ge 3 -and $parts[2] -eq "1")
    $discReason = if ($parts.Count -ge 4) { $parts[3] } else { "" }
    if ((-not $changed) -and $script:BoxLogHealthCache.ContainsKey($accName)) {
        $ce = $script:BoxLogHealthCache[$accName]
        return @{
            Stamp       = $stamp
            Changed     = $false
            LastChange  = $ce.LastChange
            Disconnect  = $ce.Disconnect
            Reason      = $ce.Reason
        }
    }
    if (-not $disc) {
        $limLog = "$AccountsRoot\$accName\save\limpc.log"
        $limStamp = [RoKWin32]::GetFileStampFast($limLog)
        if ($limStamp -ne "0") {
            try {
                $limFresh = $true
                if ($script:BoxLastLaunchUtc -and $script:BoxLastLaunchUtc.ContainsKey($accName)) {
                    $limInfo = New-Object System.IO.FileInfo($limLog)
                    if ((-not $limInfo.Exists) -or $limInfo.Length -le 8 -or $limInfo.LastWriteTimeUtc -lt ([DateTime]$script:BoxLastLaunchUtc[$accName]).AddSeconds(1)) {
                        $limFresh = $false
                    }
                }
                if ($limFresh) {
                    $lTail = $null
                    if ($script:PrefetchedLogDataCache -and $script:PrefetchedLogDataCache.ContainsKey($accName)) {
                        $pfH = $script:PrefetchedLogDataCache[$accName]
                        if ($null -ne $pfH -and $pfH.LimStamp -eq $limStamp -and $null -ne $pfH.LimLogTail) {
                            $lTail = @($pfH.LimLogTail)
                        }
                    }
                    if ($null -eq $lTail) {
                        $lTail = @([RoKWin32]::ReadFileTailLinesShared($limLog, 12))
                    }
                    for ($li = $lTail.Count - 1; $li -ge 0; $li--) {
                        $lln = $lTail[$li]
                        if ($lln -match '"action_type"\s*:\s*"(game_enter_city|game_start|game_state_preurl|game_state_presdk|game_state_starturl|sdk_init_start|sdk_login_start)"' -or $lln -match '"event_name"\s*:\s*"role_login"') { break }
                        if ($lln -match '"event_name"\s*:\s*"Error2"|SecureChannelFailure|HTTPCode-1_Error') {
                            $disc = $true
                            $discReason = "NetworkError2"
                            break
                        }
                    }
                }
            } catch {}
        }
    }

    Set-BoundedTelemetryCacheEntry $script:BoxLogHealthCache $accName @{
        Stamp      = $stamp
        LastChange = $nowUtc
        Disconnect = $disc
        Reason     = $discReason
    } 256
    return @{
        Stamp      = $stamp
        Changed    = $true
        LastChange = $nowUtc
        Disconnect = $disc
        Reason     = $discReason
    }
}

function Format-FriendlyAuthFailReason([string]$rawCode) {
    if (-not $rawCode) { return (U "L\u1ed7i \u0110N") }
    $c = $rawCode.Trim()
    switch -Regex ($c) {
        '^(11006|ACCOUNT_BANNED)$'            { return (U "B\u1ecb kh\u00f3a (11006)") }
        '^(11404|TOKEN_EXPIRED)$'             { return (U "Phi\u00ean h\u1ebft h\u1ea1n (11404)") }
        '^(12017|ACCOUNT_STATUS_ERROR)$'      { return (U "L\u1ed7i TK (12017)") }
        '^CANNOT_LOGIN$'                      { return (U "Kh\u00f4ng th\u1ec3 \u0110N") }
        '^(11025|INVALID_CREDENTIALS)$'       { return (U "L\u1ed7i \u0110N: Sai TK/MK") }
        '^(PASS_TAB_NOT_ACTIVE|PASS_TAB_SWITCH_FAILED)$' { return (U "L\u1ed7i \u0110N: K\u1eb9t Tab MK") }
        '^11401$'                             { return (U "L\u1ed7i \u0110N: Qu\u00e1 l\u01b0\u1ee3t (11401)") }
        '^(11027|CAPTCHA)$'                   { return (U "C\u1ea7n gi\u1ea3i CAPTCHA") }
        default                               { return ((U "L\u1ed7i \u0110N (") + $c + ")") }
    }
}

function Resolve-BoxUnifiedLiveStatus {
    param(
        [string]$AccName,
        $Entry,
        $Rep,
        [bool]$IsRunning = $false,
        $RunProcInfo = $null,
        $ProxyHealth = $null,
        $SdkStateOverride = $null,
        $ScoutStateOverride = $null,
        $LogHealthOverride = $null,
        [hashtable]$ActiveFeaturesOverride = $null
    )

    $nowUtc = [DateTime]::UtcNow
    $px = if ($null -ne $ProxyHealth) {
        $ProxyHealth
    } elseif (Get-Command Get-BoxProxyCachedHealthState -ErrorAction SilentlyContinue) {
        Get-BoxProxyCachedHealthState $AccName $(if ($Entry) { [string]$Entry.Proxy } else { "" }) $(if ($Rep) { [string]$Rep.IpAddress } else { "" }) $(if ($Rep) { [string]$Rep.Region } else { "" })
    } else {
        @{ State = "DIRECT"; HasProxy = $false; IsError = $false; IsWarning = $false; DisplayText = "--"; BadgeTag = "Direct"; DetailText = "--" }
    }

    $isExistingAcc = ($null -ne $Entry) -and (([string]$Entry.OnboardingMode -eq "EXISTING") -or (-not [string]::IsNullOrWhiteSpace([string]$Entry.Username)))
    $isNoRun       = ($null -ne $Entry) -and ($null -ne $Entry.NoRun) -and ([bool]$Entry.NoRun)
    $isTasksPaused = ($null -ne $Entry) -and ($null -ne $Entry.TasksPaused) -and ([bool]$Entry.TasksPaused)
    $loginSt       = if ($Entry -and $Entry.LoginStatus) { ([string]$Entry.LoginStatus).Trim().ToUpperInvariant() } else { "" }
    $loginReason   = if ($Entry -and $Entry.LoginStatusReason) { ([string]$Entry.LoginStatusReason).Trim() } else { "" }
    $chars         = if ($Rep -and $Rep.Characters) { @($Rep.Characters) } else { @() }

    $dispChar = if ($chars.Count -gt 0) { $chars[0] } else { $null }
    if ($chars.Count -gt 0) {
        $prefRid = if ($Rep -and $Rep.ActiveRoleId) { [string]$Rep.ActiveRoleId } elseif ($Entry -and $Entry.SelectedRoleId) { [string]$Entry.SelectedRoleId } else { "" }
        if ($prefRid) {
            foreach ($cIt in $chars) {
                if ([string]$cIt.RoleId -eq $prefRid) { $dispChar = $cIt; break }
            }
        }
    }
    $srvChShort = if ($null -ne $dispChar) {
        $sPart = if ($dispChar.Server) { [string]$dispChar.Server } else { "" }
        $cPart = if ($dispChar.CityHallText) { [string]$dispChar.CityHallText } else { "" }
        (($sPart + " " + $cPart).Trim())
    } else { "" }

    $bst = if ($script:Orch -and $script:Orch.ActiveBoxes -and $script:Orch.ActiveBoxes.ContainsKey($AccName)) {
        $script:Orch.ActiveBoxes[$AccName]
    } else { $null }

    $statusText   = ""
    $badgeMode    = 0
    $isAutoActive = $false
    $hasIssue     = $false
    $detailLines  = New-Object System.Collections.ArrayList

    [void]$detailLines.Add("Box: $AccName" + $(if ($Entry -and $Entry.Label) { " ($($Entry.Label))" } else { "" }))
    if ($srvChShort) {
        $govT = if ($dispChar -and $dispChar.GovernorName) { " - $($dispChar.GovernorName)" } else { "" }
        [void]$detailLines.Add((U "Nh\u00e2n v\u1eadt: ") + $srvChShort + $govT)
    }
    [void]$detailLines.Add("Proxy: " + $px.DetailText)

    # 1. Pending crash / timeout auto-restart countdown
    if ((-not $IsRunning) -and $null -ne $bst -and $bst.PendingRestart -eq $true) {
        $remWait = [Math]::Max(1, [int][Math]::Ceiling(([DateTime]$bst.NextRetryUtc - $nowUtc).TotalSeconds))
        $statusText = (U "V\u0103ng/M\u1ea5t m\u1ea1ng \u2022 M\u1edf l\u1ea1i ") + "${remWait}s (#$($bst.RetryCount))"
        $badgeMode  = if ([int]$bst.RetryCount -ge 3) { 4 } else { 3 }
        $hasIssue   = $true
        [void]$detailLines.Insert(1, ((U "Tr\u1ea1ng th\u00e1i: ") + $statusText))
        return @{
            StatusText   = $statusText
            BadgeMode    = $badgeMode
            ProxyState   = $px.State
            ProxyDisplay = $px.DisplayText
            ProxyDetail  = $px.DetailText
            IsRunning    = $false
            IsAutoActive = $false
            HasIssue     = $hasIssue
            ToolTip      = ($detailLines -join "`r`n")
        }
    }

    if ($IsRunning) {
        if ($RunProcInfo) {
            [void]$detailLines.Add((U "Ti\u1ebfn tr\u00ecnh: PID ") + "$($RunProcInfo.PID) | RAM $($RunProcInfo.RamMB) MB")
        }
        $sdkSt = if ($null -ne $SdkStateOverride) {
            $SdkStateOverride
        } else {
            try { Get-BoxCurrentLimpcState $AccName } catch { $null }
        }
        $lh = if ($null -ne $LogHealthOverride) {
            $LogHealthOverride
        } elseif (Get-Command Get-BoxLogHealth -ErrorAction SilentlyContinue) {
            try { Get-BoxLogHealth $AccName } catch { $null }
        } else { $null }

        $netAlert = if ($script:BoxNetErrorAlert -and $script:BoxNetErrorAlert.ContainsKey($AccName)) {
            $na = $script:BoxNetErrorAlert[$AccName]
            if ($na -and (($nowUtc - [DateTime]$na.AtUtc).TotalSeconds -lt 25)) { $na } else { $null }
        } else { $null }

        $sdkClosedOrDone = ($null -ne $sdkSt) -and ($sdkSt.Page -eq "CLOSED" -or $sdkSt.LoginSucceeded)
        $liveManualAuth  = ($null -ne $sdkSt) -and ($sdkSt.HasCaptcha -or $sdkSt.NeedsManualAuth)
        $metaManualAuth  = ($loginSt -eq "MANUAL_AUTH") -and (($loginReason -eq "OTP_MAIL") -or ((-not $sdkClosedOrDone) -and (-not ($Rep -and $Rep.HasLoginToken))))
        $liveAuthErr     = ($null -ne $sdkSt) -and (-not [string]::IsNullOrWhiteSpace([string]$sdkSt.AuthErrorCode))
        $limpcFormOpen   = ($null -ne $sdkSt) -and ($sdkSt.Page -in @("main", "userAgreement", "TERMS_MODAL", "limSelectAccount"))
        $inGameAlready   = $sdkClosedOrDone -or (($null -ne $Rep) -and ($null -ne $Rep.LastGameAction) -and ($Rep.LastGameAction -ne "") -and (-not $limpcFormOpen))
        $isLoggingInSt   = ($loginSt -in @("LAUNCHING", "LOGGING_IN", "PENDING")) -and (-not $inGameAlready)

        if ($null -ne $netAlert) {
            $statusText = (U "L\u1ed7i m\u1ea1ng ") + "$($netAlert.Code) (#$($netAlert.Hits)/4)"
            $badgeMode  = 4
            $hasIssue   = $true
        }
        elseif ($null -ne $lh -and $lh.Disconnect) {
            $rsn = if ($lh.Reason) { $lh.Reason } else { "Error 2[-1]" }
            $statusText = (U "M\u1ea5t k\u1ebft n\u1ed1i (") + $rsn + ")"
            $badgeMode  = 4
            $hasIssue   = $true
        }
        elseif ($liveManualAuth -or $metaManualAuth) {
            $mKind = if ($sdkSt -and $sdkSt.ManualAuthKind) { [string]$sdkSt.ManualAuthKind } elseif ($loginReason) { $loginReason } else { "CAPTCHA" }
            $statusText = switch ($mKind) {
                "2FA_CODE"          { U "C\u1ea7n nh\u1eadp m\u00e3 2FA" }
                "PHONE_VERIFY"      { U "C\u1ea7n x\u00e1c minh S\u0110T" }
                "OTP_MAIL"          { U "Ch\u1edd x\u00e1c th\u1ef1c (OTP Mail)" }
                "ACCOUNT_CANCELING" { U "TK \u0111ang ch\u1edd h\u1ee7y" }
                "TERMS"             { U "C\u1ea7n \u0111\u1ed3ng \u00fd \u0110K" }
                default             { U "C\u1ea7n gi\u1ea3i CAPTCHA" }
            }
            $badgeMode = 3
            $hasIssue  = $true
        }
        elseif ($loginSt -eq "FAILED" -or $liveAuthErr) {
            $errTag = if ($sdkSt -and $sdkSt.AuthErrorCode) { [string]$sdkSt.AuthErrorCode } else { $loginReason }
            $statusText = Format-FriendlyAuthFailReason $errTag
            $badgeMode  = 4
            $hasIssue   = $true
        }
        elseif (($isExistingAcc -and ($limpcFormOpen -or $isLoggingInSt)) -or ($loginSt -in @("LAUNCHING", "LOGGING_IN") -and (-not $sdkClosedOrDone))) {
            if ($px.IsError) {
                $statusText = U "L\u1ed7i Proxy \u2022 \u0110ang th\u1eed \u0110N..."
                $badgeMode  = 4
                $hasIssue   = $true
            } elseif ($sdkSt -and $sdkSt.Page -in @("userAgreement", "TERMS_MODAL")) {
                $statusText = U "\u0110\u0103ng nh\u1eadp: \u0110\u1ed3ng \u00fd \u0110K..."
                $badgeMode  = 1
            } elseif ($isExistingAcc -and $loginSt -eq "LOGGING_IN") {
                $statusText = U "\u0110\u0103ng nh\u1eadp: Nh\u1eadp TK/MK..."
                $badgeMode  = 1
            } elseif (-not $isExistingAcc) {
                $statusText = U "\u0110\u0103ng nh\u1eadp: V\u00e0o TK Kh\u00e1ch..."
                $badgeMode  = 1
            } else {
                $statusText = U "\u0110ang \u0111\u0103ng nh\u1eadp SDK..."
                $badgeMode  = 1
            }
        }
        elseif ($isTasksPaused -and (-not $px.IsError)) {
            $statusText = U "[T\u1ea1m d\u1eebng t\u00e1c v\u1ee5]"
            $badgeMode  = 3
        }
        else {
            $svRun = if ($null -ne $ScoutStateOverride) {
                $ScoutStateOverride
            } else {
                try { Get-BoxScoutSaveState $AccName } catch { $null }
            }

            $lastAct = if ($Rep -and $Rep.LastGameAction) { [string]$Rep.LastGameAction } else { "" }
            $inCityOrMap = ($null -ne $svRun -and ($svRun.IsInGame -or $svRun.InCity)) -or
                           ($null -ne $bst -and $bst.Entered) -or
                           ($lastAct -match 'Th\u00e0nh ph\u1ed1|B\u1ea3n \u0111\u1ed3|AutoFog|\u0110ang d\u00f2|\u0110ang Farm|Trong Game')

            if (-not $inCityOrMap) {
                if ($px.IsError) {
                    $statusText = U "L\u1ed7i Proxy \u2022 K\u1eb9t t\u1ea3i Game"
                    $badgeMode  = 4
                    $hasIssue   = $true
                } elseif ($lastAct -match 'V\u0103n minh|Civilization') {
                    $statusText = U "T\u1ea1o NV: Ch\u1ecdn V\u0103n minh..."
                    $badgeMode  = 1
                } elseif ($lastAct -match 'Nh\u1ea5n \u0111\u1ec3 b\u1eaft \u0111\u1ea7u|Click to Start|TapToStart') {
                    $statusText = U "\u0110\u0103ng nh\u1eadp: Nh\u1ea5n B\u1eaft \u0111\u1ea7u..."
                    $badgeMode  = 1
                } elseif ($lastAct -match 'M\u00e0n h\u00ecnh \u0110\u0103ng nh\u1eadp') {
                    $statusText = U "M\u00e0n h\u00ecnh \u0110\u0103ng nh\u1eadp..."
                    $badgeMode  = 1
                } else {
                    $statusText = U "\u0110ang v\u00e0o Game..."
                    $badgeMode  = 1
                }
            }
            else {
                $baseSt = if (Get-Command Get-ActiveAutomationFeatureState -ErrorAction SilentlyContinue) {
                    Get-ActiveAutomationFeatureState $ActiveFeaturesOverride
                } else {
                    $readUi = {
                        param([string]$varName)
                        $v = Get-Variable -Name $varName -ValueOnly -ErrorAction SilentlyContinue
                        return [bool]($null -ne $v -and $v.Checked)
                    }
                    $fUi  = if ($null -ne $ActiveFeaturesOverride -and $ActiveFeaturesOverride.ContainsKey("AutoFarm")) { [bool]$ActiveFeaturesOverride["AutoFarm"] } else { (& $readUi "chkAutoFarm") }
                    $uUi  = if ($null -ne $ActiveFeaturesOverride -and $ActiveFeaturesOverride.ContainsKey("AutoUse")) { [bool]$ActiveFeaturesOverride["AutoUse"] } else { (& $readUi "chkAutoUse") }
                    $fcUi = if ($null -ne $ActiveFeaturesOverride -and $ActiveFeaturesOverride.ContainsKey("ExploreFogCave")) { [bool]$ActiveFeaturesOverride["ExploreFogCave"] } else { (& $readUi "chkExploreFogCave") }

                    $fSub  = if ($script:FarmConfig    -and $null -ne $script:FarmConfig.Enabled)    { [bool]$script:FarmConfig.Enabled }    else { $true }
                    $hSub  = if ($script:HarvestConfig -and $null -ne $script:HarvestConfig.Enabled) { [bool]$script:HarvestConfig.Enabled } else { $true }
                    $uSub  = if ($script:AutoUseConfig -and $null -ne $script:AutoUseConfig.Enabled) { [bool]$script:AutoUseConfig.Enabled } else { $true }
                    $gSub  = if ($script:GiftConfig    -and $null -ne $script:GiftConfig.Enabled)    { [bool]$script:GiftConfig.Enabled }    else { $true }
                    $fgSub = if ($script:ScoutConfig   -and $null -ne $script:ScoutConfig.Enabled)   { [bool]$script:ScoutConfig.Enabled }   else { $true }
                    $cvSub = if ($script:CaveConfig    -and $null -ne $script:CaveConfig.Enabled)    { [bool]$script:CaveConfig.Enabled }    else { $true }

                    $efF  = ($fUi -and $fSub);   $efH  = ($fUi -and $hSub)
                    if ($fUi  -and (-not $fSub)  -and (-not $hSub))  { $efF  = $true }
                    $efU  = ($uUi -and $uSub);   $efG  = ($uUi -and $gSub)
                    if ($uUi  -and (-not $uSub)  -and (-not $gSub))  { $efU  = $true }
                    $efFg = ($fcUi -and $fgSub); $efCv = ($fcUi -and $cvSub)
                    if ($fcUi -and (-not $fgSub) -and (-not $cvSub)) { $efFg = $true }

                    @{
                        Rotate    = (& $readUi "chkRotateChars")
                        Farm      = $efF
                        Harvest   = $efH
                        Barb      = (& $readUi "chkAutoBarb")
                        Fog       = $efFg
                        Cave      = $efCv
                        Build     = (& $readUi "chkAutoBuild")
                        Research  = (& $readUi "chkAutoResearch")
                        Train     = (& $readUi "chkAutoTrain")
                        Market    = (& $readUi "chkAutoMarket")
                        Rift      = (& $readUi "chkAutoRift")
                        Gift          = $efG
                        Alliance      = (& $readUi "chkAutoAlliance")
                        AllianceBuild = (& $readUi "chkAutoAllianceBuild")
                        Use           = $efU
                        Event     = (& $readUi "chkAutoEvent")
                    }
                }

                $wantRotate  = [bool]$baseSt.Rotate
                $wantFarm    = [bool]$baseSt.Farm
                $wantHarvest = [bool]$baseSt.Harvest
                $wantBarb    = [bool]$baseSt.Barb
                $wantFog     = [bool]$baseSt.Fog
                $wantCave    = [bool]$baseSt.Cave
                $wantBuild   = [bool]$baseSt.Build
                $wantTech    = [bool]$baseSt.Research
                $wantTrain   = [bool]$baseSt.Train
                $wantMarket  = [bool]$baseSt.Market
                $wantRift    = [bool]$baseSt.Rift
                $wantGift    = [bool]$baseSt.Gift
                $wantAlli    = [bool]$baseSt.Alliance
                $wantAlliBuild = [bool]$baseSt.AllianceBuild
                $wantUse     = [bool]$baseSt.Use
                $wantEvent   = [bool]$baseSt.Event

                if ($null -ne $ActiveFeaturesOverride) {
                    if ($ActiveFeaturesOverride.ContainsKey("Rotate"))   { $wantRotate  = [bool]$ActiveFeaturesOverride["Rotate"] }
                    if ($ActiveFeaturesOverride.ContainsKey("Farm"))     { $wantFarm    = [bool]$ActiveFeaturesOverride["Farm"] }
                    if ($ActiveFeaturesOverride.ContainsKey("Harvest"))  { $wantHarvest = [bool]$ActiveFeaturesOverride["Harvest"] }
                    if ($ActiveFeaturesOverride.ContainsKey("Barb"))     { $wantBarb    = [bool]$ActiveFeaturesOverride["Barb"] }
                    if ($ActiveFeaturesOverride.ContainsKey("Fog"))      { $wantFog     = [bool]$ActiveFeaturesOverride["Fog"] }
                    if ($ActiveFeaturesOverride.ContainsKey("Cave"))     { $wantCave    = [bool]$ActiveFeaturesOverride["Cave"] }
                    if ($ActiveFeaturesOverride.ContainsKey("Build"))    { $wantBuild   = [bool]$ActiveFeaturesOverride["Build"] }
                    if ($ActiveFeaturesOverride.ContainsKey("Tech"))     { $wantTech    = [bool]$ActiveFeaturesOverride["Tech"] }
                    elseif ($ActiveFeaturesOverride.ContainsKey("Research")) { $wantTech = [bool]$ActiveFeaturesOverride["Research"] }
                    if ($ActiveFeaturesOverride.ContainsKey("Train"))    { $wantTrain   = [bool]$ActiveFeaturesOverride["Train"] }
                    if ($ActiveFeaturesOverride.ContainsKey("Market"))   { $wantMarket  = [bool]$ActiveFeaturesOverride["Market"] }
                    if ($ActiveFeaturesOverride.ContainsKey("Rift"))     { $wantRift    = [bool]$ActiveFeaturesOverride["Rift"] }
                    if ($ActiveFeaturesOverride.ContainsKey("Gift"))     { $wantGift    = [bool]$ActiveFeaturesOverride["Gift"] }
                    if ($ActiveFeaturesOverride.ContainsKey("Alli"))     { $wantAlli    = [bool]$ActiveFeaturesOverride["Alli"] }
                    elseif ($ActiveFeaturesOverride.ContainsKey("Alliance")) { $wantAlli = [bool]$ActiveFeaturesOverride["Alliance"] }
                    if ($ActiveFeaturesOverride.ContainsKey("AllianceBuild")) { $wantAlliBuild = [bool]$ActiveFeaturesOverride["AllianceBuild"] }
                    elseif ($ActiveFeaturesOverride.ContainsKey("AutoAllianceBuild")) { $wantAlliBuild = [bool]$ActiveFeaturesOverride["AutoAllianceBuild"] }
                    if ($ActiveFeaturesOverride.ContainsKey("Use"))      { $wantUse     = [bool]$ActiveFeaturesOverride["Use"] }
                    if ($ActiveFeaturesOverride.ContainsKey("Event"))    { $wantEvent   = [bool]$ActiveFeaturesOverride["Event"] }
                }

                $nvPrefix = ""
                if ($null -ne $bst -and [int]$bst.TotalCharPasses -ge 2) {
                    $cpIdx = if ([int]$bst.CharPass -ge 1) { [int]$bst.CharPass } else { 1 }
                    $nvPrefix = "[NV${cpIdx}" + (U "\u2605") + "] "
                } elseif ($wantRotate -and $dispChar -and $dispChar.IsStarred) {
                    $nvPrefix = "[" + (U "\u2605") + "] "
                }

                if ($Rep -and $Rep.TargetRoleId -and $Rep.ActiveRoleId -and ([string]$Rep.TargetRoleId -ne [string]$Rep.ActiveRoleId)) {
                    $statusText = $nvPrefix + (U "\u0110ang \u0111\u1ed5i Nh\u00e2n v\u1eadt...")
                    $badgeMode  = 1
                }
                else {
                    $actTags = New-Object System.Collections.ArrayList
                    $isFarmRunning = $false

                    if ($null -ne $svRun) {
                        # 1. Thu thap / Auto Di Farm
                        if ($wantFarm -or ([int]$svRun.FarmActiveMarches -gt 0)) {
                            $isFarmRunning = $true
                            if ([int]$svRun.FarmActiveMarches -gt 0) {
                                $fStr = (U "Thu th\u1eadp ") + "$($svRun.FarmActiveMarches)/$($svRun.FarmMaxMarches)"
                                [void]$actTags.Add($fStr)
                                [void]$detailLines.Add((U "\u2022 Farm: ") + "$fStr " + (U "\u0111\u1ea1o") + $(if ($svRun.LastFarmDesc) { " ($($svRun.LastFarmDesc))" } else { "" }))
                            } elseif ([int]$svRun.FarmDispatches -gt 0 -and [long]$svRun.FarmIdleUnits -le 0) {
                                [void]$actTags.Add((U "Farm: H\u1ebft l\u00ednh"))
                                [void]$detailLines.Add((U "\u2022 Farm: \u0110\u00e3 \u0111i\u1ec1u h\u1ebft l\u00ednh r\u1ea3nh"))
                            } else {
                                [void]$actTags.Add((U "Farm: Qu\u00e9t m\u1ecf"))
                                [void]$detailLines.Add((U "\u2022 Farm: \u0110ang qu\u00e9t m\u1ecf t\u00e0i nguy\u00ean g\u1ea7n Th\u00e0nh"))
                            }
                        }

                        # 2. Thu hoach Thanh
                        if ($wantHarvest -and [int]$svRun.ReapCount -gt 0) {
                            [void]$actTags.Add((U "Thu ho\u1ea1ch(") + "$($svRun.ReapCount))")
                            [void]$detailLines.Add((U "\u2022 Thu ho\u1ea1ch Th\u00e0nh: ") + "$($svRun.ReapCount)" + (U " l\u01b0\u1ee3t"))
                        }

                        # 3. Auto Danh Quai
                        if ($wantBarb) {
                            if ($svRun.BarbStatus -eq "LOW_AP") {
                                [void]$actTags.Add((U "Qu\u00e1i: H\u1ebft AP"))
                            } elseif ([int]$svRun.BarbActiveMarches -gt 0) {
                                [void]$actTags.Add((U "Qu\u00e1i ") + "$($svRun.BarbActiveMarches)/$($svRun.BarbMaxMarches)")
                            } elseif ([int]$svRun.BarbDispatches -gt 0) {
                                [void]$actTags.Add((U "Qu\u00e1i(") + "$($svRun.BarbDispatches))")
                            } else {
                                [void]$actTags.Add((U "Qu\u00e1i: D\u00f2"))
                            }
                            [void]$detailLines.Add((U "\u2022 \u0110\u00e1nh Qu\u00e1i: ") + "$($svRun.BarbDispatches)" + (U " tr\u1eadn | AP ") + "$($svRun.BarbCurAp)")
                        }

                        # 4. Do Suong & Do Hang
                        if ($wantFog -and $wantCave) {
                            $fgSc = [Math]::Max(0, [int]$svRun.ActiveScouts - [int]$svRun.CaveActiveScouts)
                            [void]$actTags.Add((U "S\u01b0\u01a1ng ") + "$fgSc/$($svRun.RealScoutLimit)" + (U " \u2022 Hang ") + "$($svRun.CaveInvestigated)/$($svRun.CaveDiscovered)")
                            [void]$detailLines.Add((U "\u2022 Trinh s\u00e1t: S\u01b0\u01a1ng ") + "$fgSc/$($svRun.RealScoutLimit) ($($svRun.LastExplorePct)) | Hang $($svRun.CaveInvestigated)/$($svRun.CaveDiscovered)")
                        } elseif ($wantFog) {
                            $pctF = if ($svRun.LastExplorePct) { " $($svRun.LastExplorePct)" } else { "" }
                            [void]$actTags.Add((U "S\u01b0\u01a1ng ") + "$($svRun.ActiveScouts)/$($svRun.RealScoutLimit)$pctF")
                            [void]$detailLines.Add((U "\u2022 D\u00f2 S\u01b0\u01a1ng: ") + "$($svRun.ActiveScouts)/$($svRun.RealScoutLimit)$pctF")
                        } elseif ($wantCave) {
                            [void]$actTags.Add((U "Hang ") + "$($svRun.CaveInvestigated)/$($svRun.CaveDiscovered)")
                            [void]$detailLines.Add((U "\u2022 D\u00f2 Hang: ") + "$($svRun.CaveInvestigated)/$($svRun.CaveDiscovered)" + (U " (Ch\u1edd: ") + "$($svRun.CavePending))")
                        }

                        # 5. Auto Xay & Nghien Cuu
                        if ($wantBuild) {
                            if ($svRun.BuildStatus -eq "NO_RSS") {
                                [void]$actTags.Add((U "X\u00e2y: Thi\u1ebfu TN"))
                            } elseif ([int]$svRun.BuildChLv -gt 0) {
                                [void]$actTags.Add((U "X\u00e2y ") + "$($svRun.BuildBusyQueues)/$($svRun.BuildTotalQueues) CH$($svRun.BuildChLv)")
                            } else {
                                [void]$actTags.Add((U "Auto X\u00e2y"))
                            }
                            [void]$detailLines.Add((U "\u2022 X\u00e2y d\u1ef1ng: Th\u1ee3 ") + "$($svRun.BuildBusyQueues)/$($svRun.BuildTotalQueues) | CH Lv$($svRun.BuildChLv)")
                        }
                        if ($wantTech) {
                            if ($svRun.TechStatus -eq "NO_RSS") {
                                [void]$actTags.Add((U "NC: Thi\u1ebfu TN"))
                            } elseif ([int]$svRun.TechActive -gt 0) {
                                [void]$actTags.Add((U "\u0110ang NC"))
                            } elseif ([int]$svRun.TechTotalPlan -gt 0) {
                                [void]$actTags.Add("NC $($svRun.TechDoneCnt)/$($svRun.TechTotalPlan)")
                            }
                        }

                        # 6. Auto Luyen Linh & Chua Linh
                        if ($wantTrain) {
                            if ([int]$svRun.HealActiveCnt -gt 0) {
                                [void]$actTags.Add((U "Ch\u1eefa l\u00ednh"))
                            } elseif ([int]$svRun.TrainNoRssBld -gt 0 -and [int]$svRun.TrainActiveBld -eq 0) {
                                [void]$actTags.Add((U "L\u00ednh: Thi\u1ebfu TN"))
                            } elseif ([int]$svRun.TrainTotalBld -gt 0) {
                                [void]$actTags.Add((U "L\u00ednh ") + "$($svRun.TrainActiveBld)/$($svRun.TrainTotalBld)")
                            }
                        }

                        # 7. Auto Cho / Bao Thu / Qua / LM / Event
                        if ($wantMarket) {
                            $mCnt = [int]$svRun.MarketBoughtRss + [int]$svRun.MarketBoughtGem
                            if ($mCnt -gt 0) {
                                [void]$actTags.Add((U "Ch\u1ee3(+") + "$mCnt)")
                                [void]$detailLines.Add((U "\u2022 Auto Ch\u1ee3: \u0110\u00e3 mua ") + "$mCnt" + (U " m\u00f3n"))
                            } elseif ($svRun.MarketStatus -notin @("", "ABSENT", "NO_BLDG")) {
                                [void]$actTags.Add((U "Auto Ch\u1ee3"))
                            }
                        }
                        if ($wantRift -and [int]$svRun.RiftCurStage -gt 0) {
                            [void]$actTags.Add((U "B\u00e1o Th\u00f9 M") + "$($svRun.RiftCurStage)")
                        }
                        if ($wantGift -and [int]$svRun.GiftTotal -gt 0) {
                            [void]$actTags.Add((U "Qu\u00e0(+") + "$($svRun.GiftTotal))")
                        }
                        if ($wantUse) {
                            if ([int]$svRun.UseActionCnt -gt 0) {
                                [void]$actTags.Add((U "D\u00f9ng(+") + "$($svRun.UseActionCnt))")
                            }
                            if ($null -ne $svRun.GatherBuffEndSec -and [long]$svRun.GatherBuffEndSec -gt 0 -and (Get-Command Get-BoxGatherBuffLiveTimer -ErrorAction SilentlyContinue)) {
                                $gtLive = Get-BoxGatherBuffLiveTimer $AccName $svRun
                                if ($gtLive -and $gtLive.IsActive) {
                                    [void]$detailLines.Add((U "\u2022 T\u0103ng c\u01b0\u1eddng thu th\u1eadp: ") + $gtLive.DisplayText)
                                }
                            }
                        }
                        $alliActs = [int]$svRun.AlliHelpCnt + [int]$svRun.AlliTechCnt + [int]$svRun.AlliGiftCnt
                        if ($wantAlli -and $alliActs -gt 0) {
                            [void]$actTags.Add("LM(+$alliActs)")
                        }
                        if ($wantAlliBuild) {
                            $abDis = [int]$svRun.AlliBuildDispatchCnt
                            if ($abDis -gt 0) {
                                [void]$actTags.Add((U "X\u00e2y LM(+") + "$abDis)")
                            } else {
                                [void]$actTags.Add((U "X\u00e2y LM"))
                            }
                        }
                        if ($wantEvent -and [int]$svRun.EventClaimCnt -gt 0) {
                            [void]$actTags.Add("Event(+$($svRun.EventClaimCnt))")
                        }
                    }

                    if ($actTags.Count -gt 0) {
                        $isAutoActive = $true
                        $topShow = if ($actTags.Count -le 2) {
                            $actTags -join (U " \u2022 ")
                        } else {
                            $actTags[0] + (U " \u2022 ") + $actTags[1] + " (+" + ($actTags.Count - 2) + ")"
                        }
                        $statusText = $nvPrefix + $topShow
                        $badgeMode  = if ($isFarmRunning) { 5 } else { 2 }
                    } else {
                        $tailInfo = if ($srvChShort) { $srvChShort } elseif ($lastAct) { $lastAct } elseif ($RunProcInfo) { "PID $($RunProcInfo.PID)" } else { "Online" }
                        $statusText = $nvPrefix + (U "Trong Game \u2022 ") + $tailInfo
                        $badgeMode  = 2
                    }

                    if ($px.IsError) {
                        $hasIssue = $true
                    }
                }
            }
        }
        if ($isTasksPaused) {
            [void]$detailLines.Add((U "T\u00e1c v\u1ee5: \u0110ang t\u1ea1m d\u1eebng"))
        }
        if ($isNoRun) {
            $noRunPrefix = U "[Kh\u00f4ng ch\u1ea1y] "
            if (-not $statusText.StartsWith($noRunPrefix)) {
                $statusText = $noRunPrefix + $statusText
            }
            [void]$detailLines.Add((U "Ch\u1ebf \u0111\u1ed9 ch\u1ea1y: Kh\u00f4ng ch\u1ea1y (NoRun)"))
        }
    }
    else {
        # Offline / Stopped States
        if ($loginSt -eq "FAILED") {
            $statusText = Format-FriendlyAuthFailReason $loginReason
            $badgeMode  = 4
            $hasIssue   = $true
        }
        elseif ($loginSt -eq "MANUAL_AUTH") {
            $mLbl = switch ($loginReason) {
                "2FA_CODE"     { "2FA" }
                "PHONE_VERIFY" { (U "S\u0110T") }
                "OTP_MAIL"     { "OTP Mail" }
                default        { $(if ($loginReason) { $loginReason } else { "CAPTCHA" }) }
            }
            $statusText = (U "Ch\u1edd x\u00e1c th\u1ef1c (") + $mLbl + ")"
            $badgeMode  = 3
            $hasIssue   = $true
        }
        elseif ($px.IsError) {
            $statusText = U "L\u1ed7i Proxy \u2022 \u0110ang t\u1eaft"
            $badgeMode  = 4
            $hasIssue   = $true
        }
        elseif ($isNoRun) {
            $statusText = U "Kh\u00f4ng ch\u1ea1y"
            $badgeMode  = 4
        }
        elseif (($Rep -and $Rep.HasLoginToken) -or $chars.Count -gt 0) {
            $needLoginOnce = (-not ($Rep -and $Rep.HasLoginToken)) -or ($null -ne $dispChar -and $dispChar.KnownNotOwnedByActiveUid -eq $true -and (-not $dispChar.HasSavedSdkSession))
            if ($needLoginOnce) {
                $statusText = (U "Ch\u1edd \u0110N") + $(if ($srvChShort) { " ($srvChShort)" } else { "" })
                $badgeMode  = 0
            }
            elseif ($script:Orch -and $script:Orch.Active -and $script:Orch.Queue -and ($script:Orch.Queue -contains $AccName)) {
                $qArr = @($script:Orch.Queue)
                $qPos = [array]::IndexOf($qArr, $AccName)
                if ($qPos -ge 0 -and $qPos -lt [int]$script:Orch.NextQueueIdx) {
                    $statusText = (U "\u2713 Xong l\u01b0\u1ee3t") + $(if ($srvChShort) { (U " \u2022 ") + $srvChShort } else { "" })
                } else {
                    $statusText = (U "Ch\u1edd l\u01b0\u1ee3t") + $(if ($srvChShort) { (U " \u2022 ") + $srvChShort } else { "" })
                }
                $badgeMode = 6
            }
            else {
                $statusText = (U "S\u1eb5n s\u00e0ng") + $(if ($srvChShort) { (U " \u2022 ") + $srvChShort } else { (U " (\u0110\u00e3 l\u01b0u)") })
                $badgeMode  = 6
            }
        }
        elseif ($isExistingAcc) {
            $statusText = U "Ch\u1edd \u0110N TK/MK"
            $badgeMode  = 0
        }
        else {
            $statusText = U "Box m\u1edbi (Ch\u01b0a \u0110N)"
            $badgeMode  = 0
        }
        if ($isNoRun) {
            [void]$detailLines.Add((U "Ch\u1ebf \u0111\u1ed9 ch\u1ea1y: Kh\u00f4ng ch\u1ea1y (NoRun)"))
        }
        if ($isTasksPaused) {
            [void]$detailLines.Add((U "T\u00e1c v\u1ee5: \u0110ang t\u1ea1m d\u1eebng"))
        }
    }

    if ($px.IsWarning) { $hasIssue = $true }
    [void]$detailLines.Insert(1, ((U "Tr\u1ea1ng th\u00e1i: ") + $statusText))

    return @{
        StatusText   = $statusText
        BadgeMode    = $badgeMode
        ProxyState   = $px.State
        ProxyDisplay = $px.DisplayText
        ProxyDetail  = $px.DetailText
        IsRunning    = $IsRunning
        IsAutoActive = $isAutoActive
        HasIssue     = $hasIssue
        ToolTip      = ($detailLines -join "`r`n")
    }
}

$script:TelemetryBgRunspace = $null
$script:TelemetryPrefetchInFlight = $false
$script:TelemetryPrefetchStartedUtc = [DateTime]::MinValue
$script:TelemetryPendingHandles = New-Object System.Collections.ArrayList
$script:PendingTelemetrySnapCallbacks = [System.Collections.Queue]::Synchronized((New-Object System.Collections.Queue))

function Invoke-DrainCompletedTelemetryHandles {
    if (-not $script:TelemetryPendingHandles -or $script:TelemetryPendingHandles.Count -eq 0) { return }
    for ($hi = $script:TelemetryPendingHandles.Count - 1; $hi -ge 0; $hi--) {
        $item = $script:TelemetryPendingHandles[$hi]
        if ($null -eq $item -or $item.Iar.IsCompleted) {
            try { if ($item -and $item.Ps) { $null = $item.Ps.EndInvoke($item.Iar); $item.Ps.Dispose() } } catch {}
            $script:TelemetryPendingHandles.RemoveAt($hi)
        }
    }
}

function Update-TelemetrySnapshotCache {
    param(
        [string[]]$BoxNames = $null,
        [switch]$ForceRefresh,
        [scriptblock]$OnComplete = $null,
        [System.Windows.Forms.Control]$Control = $null
    )

    Invoke-DrainCompletedTelemetryHandles

    $targets = New-Object System.Collections.Generic.List[string]
    $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
    if ($BoxNames -and $BoxNames.Count -gt 0) {
        foreach ($bn in $BoxNames) {
            if ($bn -and $bn.Trim() -and $seen.Add($bn.Trim())) { [void]$targets.Add($bn.Trim()) }
        }
    } else {
        if (Get-Command Get-RunningAccountProcesses -ErrorAction SilentlyContinue) {
            $runNow = Get-RunningAccountProcesses $false
            if ($runNow) {
                foreach ($rk in $runNow.Keys) {
                    if ($rk -and $seen.Add([string]$rk)) { [void]$targets.Add([string]$rk) }
                }
            }
        }
        if ($targets.Count -eq 0 -and $AccountsRoot -and [System.IO.Directory]::Exists($AccountsRoot)) {
            try {
                foreach ($dp in [System.IO.Directory]::GetDirectories($AccountsRoot)) {
                    $bn = [System.IO.Path]::GetFileName($dp)
                    if ($bn -and $seen.Add($bn)) { [void]$targets.Add($bn) }
                }
            } catch {}
        }
    }

    $targetArr = @($targets.ToArray())
    $runSync = (Get-Command Test-ZigpShouldRunSync -ErrorAction SilentlyContinue) -and (Test-ZigpShouldRunSync)
    if ($runSync) {
        $snapMap = @{}
        foreach ($acc in $targetArr) {
            if ($ForceRefresh) {
                if ($script:ScoutStateFileCache) { [void]$script:ScoutStateFileCache.Remove($acc) }
                if ($script:BoxLogHealthCache) { [void]$script:BoxLogHealthCache.Remove($acc) }
            }
            $sv = Get-BoxScoutSaveState $acc
            $lh = Get-BoxLogHealth $acc
            $snapMap[$acc] = @{
                ScoutState = $sv
                LogHealth  = $lh
                UpdatedUtc = [DateTime]::UtcNow
            }
        }
        if ("RoKAsyncEngine" -as [type]) {
            [RoKAsyncEngine]::SetSharedState("telemetry_snapshot", $snapMap)
        }
        if ($null -ne $OnComplete) {
            & $OnComplete $snapMap
        }
        return $snapMap
    }

    $nowUtc = [DateTime]::UtcNow
    if ($script:TelemetryPrefetchInFlight -and ($nowUtc - $script:TelemetryPrefetchStartedUtc).TotalSeconds -lt 12.0) {
        return $false
    }
    $script:TelemetryPrefetchInFlight = $true
    $script:TelemetryPrefetchStartedUtc = $nowUtc

    try {
        if ($null -eq $script:TelemetryBgRunspace -or
            $script:TelemetryBgRunspace.RunspaceStateInfo.State -ne [System.Management.Automation.Runspaces.RunspaceState]::Opened) {
            $rs = [System.Management.Automation.Runspaces.RunspaceFactory]::CreateRunspace()
            $rs.ApartmentState = [System.Threading.ApartmentState]::MTA
            $rs.ThreadOptions  = [System.Management.Automation.Runspaces.PSThreadOptions]::ReuseThread
            $rs.Open()
            $script:TelemetryBgRunspace = $rs
        }

        if ($script:PendingTelemetrySnapCallbacks.Count -ge 16) {
            try { [void]$script:PendingTelemetrySnapCallbacks.Dequeue() } catch {}
        }
        $snapJob = @{
            Targets    = $targetArr
            Force      = [bool]$ForceRefresh
            OnComplete = $OnComplete
        }
        $uiCallback = [System.Action]{
            $script:TelemetryPrefetchInFlight = $false
            Invoke-DrainCompletedTelemetryHandles
            $job = $null
            if ($script:PendingTelemetrySnapCallbacks -and $script:PendingTelemetrySnapCallbacks.Count -gt 0) {
                try { $job = $script:PendingTelemetrySnapCallbacks.Dequeue() } catch {}
            }
            $jobTargets = if ($job -and $job.Targets) { @($job.Targets) } else { @() }
            $jobForce   = if ($job) { [bool]$job.Force } else { $false }
            $jobCb      = if ($job) { $job.OnComplete } else { $null }
            $snapOut = @{}
            foreach ($acc in $jobTargets) {
                if ($jobForce -and $script:ScoutStateFileCache) {
                    [void]$script:ScoutStateFileCache.Remove($acc)
                }
                $snapOut[$acc] = @{
                    ScoutState = (Get-BoxScoutSaveState $acc)
                    LogHealth  = (Get-BoxLogHealth $acc)
                    UpdatedUtc = [DateTime]::UtcNow
                }
            }
            if ("RoKAsyncEngine" -as [type]) {
                [RoKAsyncEngine]::SetSharedState("telemetry_snapshot", $snapOut)
            }
            if ($null -ne $jobCb) {
                & $jobCb $snapOut
            }
        }

        $ps = [System.Management.Automation.PowerShell]::Create()
        $ps.Runspace = $script:TelemetryBgRunspace
        [void]$ps.AddScript({
            param($accList, $accRoot, $prefCache, $mailCache, $uiCtrl, $uiAct)
            try {
                $nowBg = [DateTime]::UtcNow
                foreach ($acc in $accList) {
                    if (-not $acc) { continue }
                    $saveDir = [System.IO.Path]::Combine($accRoot, $acc + "\save")
                    if (-not [System.IO.Directory]::Exists($saveDir)) { continue }
                    $logTxt  = [System.IO.Path]::Combine($saveDir, "log.txt")
                    $limLog  = [System.IO.Path]::Combine($saveDir, "limpc.log")
                    $mailDir = [System.IO.Path]::Combine($saveDir, "mailcache")

                    $logStamp  = [RoKWin32]::GetFileStampFast($logTxt)
                    $mailStamp = [RoKWin32]::GetDirStampFast($mailDir)
                    $limStamp  = [RoKWin32]::GetFileStampFast($limLog)
                    $logLines = @()
                    if ($logStamp -ne "0") { $logLines = @([RoKWin32]::ReadFileTailLinesShared($logTxt, 420)) }
                    $limTail = @()
                    if ($limStamp -ne "0") { $limTail = @([RoKWin32]::ReadFileTailLinesShared($limLog, 12)) }
                    [void][RoKAsyncEngine]::CheckBoxLogHealthFast($logTxt)

                    $hasMailScan = $false
                    $scoutDiscoverReport = ""
                    $reportMailCount = 0
                    $scoutFinds = 0
                    $latestReportTicks = 0L

                    $needMail = $true
                    if ($null -ne $mailCache -and $mailCache.ContainsKey($acc)) {
                        $mc = $mailCache[$acc]
                        if ($null -ne $mc -and $mc.MailStamp -eq $mailStamp -and ($nowBg - $mc.CachedAt).TotalSeconds -lt 15) {
                            $needMail = $false
                        }
                    }
                    if ($needMail) {
                        $hasMailScan = $true
                        if ([System.IO.Directory]::Exists($mailDir)) {
                            try {
                                $mailDi = New-Object System.IO.DirectoryInfo($mailDir)
                                $briefFiles = @($mailDi.GetFiles("Persistent.MailBriefInfo_*"))
                                if ($briefFiles.Count -gt 0) {
                                    $latestBrief = $briefFiles[0]
                                    for ($bi = 1; $bi -lt $briefFiles.Count; $bi++) {
                                        if ($briefFiles[$bi].LastWriteTimeUtc.Ticks -gt $latestBrief.LastWriteTimeUtc.Ticks) {
                                            $latestBrief = $briefFiles[$bi]
                                        }
                                    }
                                    $bd = [RoKWin32]::ParseSaveKeyValuesFast($latestBrief.FullName)
                                    if ($bd -and $bd.ContainsKey("ScoutDiscoverReport")) {
                                        $scoutDiscoverReport = [string]$bd["ScoutDiscoverReport"]
                                    }
                                    if ($latestBrief.LastWriteTimeUtc.Ticks -gt $latestReportTicks) {
                                        $latestReportTicks = $latestBrief.LastWriteTimeUtc.Ticks
                                    }
                                }
                                $mailFiles = @($mailDi.GetFiles("Persistent.Mail.*"))
                                $reportMailCount = $mailFiles.Count
                                foreach ($mf in $mailFiles) {
                                    if ($mf.LastWriteTimeUtc.Ticks -gt $latestReportTicks) {
                                        $latestReportTicks = $mf.LastWriteTimeUtc.Ticks
                                    }
                                }
                            } catch {}
                        }
                        try {
                            $saveDi = New-Object System.IO.DirectoryInfo($saveDir)
                            $sfFiles = @($saveDi.GetFiles("ScoutFind_*"))
                            $scoutFinds = $sfFiles.Count
                            foreach ($sf in $sfFiles) {
                                if ($sf.LastWriteTimeUtc.Ticks -gt $latestReportTicks) {
                                    $latestReportTicks = $sf.LastWriteTimeUtc.Ticks
                                }
                            }
                        } catch {}
                    }

                    [System.Threading.Monitor]::Enter($prefCache.SyncRoot)
                    try {
                        if (-not $prefCache.ContainsKey($acc) -and $prefCache.Count -ge 256) {
                            $kList = @($prefCache.Keys)
                            for ($di = 0; $di -lt [Math]::Min(64, $kList.Count); $di++) {
                                [void]$prefCache.Remove($kList[$di])
                            }
                        }
                        $prefCache[$acc] = @{
                            LogStamp            = $logStamp
                            MailStamp           = $mailStamp
                            LimStamp            = $limStamp
                            LogLines            = $logLines
                            LimLogTail          = $limTail
                            HasMailScan         = $hasMailScan
                            ScoutDiscoverReport = $scoutDiscoverReport
                            ReportMailCount     = $reportMailCount
                            ScoutFinds          = $scoutFinds
                            LatestReportTicks   = $latestReportTicks
                            CapturedUtc         = $nowBg
                        }
                    } finally {
                        [System.Threading.Monitor]::Exit($prefCache.SyncRoot)
                    }
                }
                [RoKAsyncEngine]::SetSharedState("telemetry_prefetch_utc", [DateTime]::UtcNow.ToString("o"))
            } catch {}
            if ($null -ne $uiAct) {
                [RoKAsyncEngine]::PostToUi($uiCtrl, $uiAct)
            }
        }).AddArgument($targetArr).AddArgument($AccountsRoot).AddArgument($script:PrefetchedLogDataCache).AddArgument($script:ScoutMailReportCache).AddArgument($Control).AddArgument($uiCallback)
        $script:PendingTelemetrySnapCallbacks.Enqueue($snapJob)
        $iar = $ps.BeginInvoke()
        [void]$script:TelemetryPendingHandles.Add(@{ Ps = $ps; Iar = $iar })
        return $true
    } catch {
        $script:TelemetryPrefetchInFlight = $false
        if ($script:PendingTelemetrySnapCallbacks -and $script:PendingTelemetrySnapCallbacks.Count -gt 0) {
            try { [void]$script:PendingTelemetrySnapCallbacks.Dequeue() } catch {}
        }
        return $false
    }
}
