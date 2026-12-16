# ==============================================================================
# BOTS 03: CITY HARVEST, TROOP TRAINING, 2-BUILDER CITY HALL & ACADEMY RESEARCH
# ==============================================================================
$script:HarvestConfig = @{
    Enabled      = $true
    HarvestFood  = $true
    HarvestWood  = $true
    HarvestStone = $true
    HarvestGold  = $true
}
$script:HarvestBoxState = @{}

function Get-HarvestConfigSummaryText {
    $resNames = @()
    if ($script:HarvestConfig.HarvestFood)  { $resNames += (U "L\u00faa") }
    if ($script:HarvestConfig.HarvestWood)  { $resNames += (U "G\u1ed7") }
    if ($script:HarvestConfig.HarvestStone) { $resNames += (U "\u0110\u00e1") }
    if ($script:HarvestConfig.HarvestGold)  { $resNames += (U "V\u00e0ng") }
    if ($resNames.Count -eq 4) {
        return (U "T\u1ea5t c\u1ea3 (L\u00faa/G\u1ed7/\u0110\u00e1/V\u00e0ng)")
    } elseif ($resNames.Count -gt 0) {
        return ($resNames -join "/")
    }
    return (U "Ch\u01b0a ch\u1ecdn")
}

function Invoke-AutoHarvestStepForBox([string]$accName, [bool]$forceImmediate = $false) {
    if ((Get-Command Test-IsBoxPureManualMode -ErrorAction SilentlyContinue) -and (Test-IsBoxPureManualMode $accName)) { return }
    $running = Get-RunningAccountProcesses
    if (-not $running.ContainsKey($accName)) {
        if ($forceImmediate) {
            Write-AppLog $accName (U "[Thu Ho\u1ea1ch S\u1ea3n Xu\u1ea5t] Box ch\u01b0a m\u1edf Game. H\u00e3y b\u1ea5m [\u25b6 B\u1eaft \u0111\u1ea7u Ch\u1ea1y] tr\u01b0\u1edbc!")
        }
        return
    }

    [void](Enable-BoxDirectAutoHarvestSave $accName)
    $sv = Get-BoxScoutSaveState $accName

    if (-not $script:HarvestBoxState.ContainsKey($accName)) {
        $script:HarvestBoxState[$accName] = @{
            LastReapCount    = $sv.ReapCount
            TotalReapBatches = $sv.ReapCount
            AnnouncedHarvest = $false
        }
    }
    $hst = $script:HarvestBoxState[$accName]

    if ($sv.ReapCount -lt $hst.LastReapCount) {
        $hst.LastReapCount = 0
    }

    $cfgSum = Get-HarvestConfigSummaryText

    if ($forceImmediate -or (-not $hst.AnnouncedHarvest)) {
        $hst.AnnouncedHarvest = $true
        $bldPart = if ($sv.ReapTotalBld -gt 0) { (U " | Nh\u00e0 s\u1ea3n xu\u1ea5t: ") + "$($sv.ReapTotalBld) " + (U "nh\u00e0") } else { "" }
        $lastPart = if ($sv.LastReapDesc -ne "") { (U " | V\u1eeba thu: ") + $sv.LastReapDesc } else { "" }
        Write-AppLog $accName ((U "[Thu Ho\u1ea1ch S\u1ea3n Xu\u1ea5t] [") + $cfgSum + (U "] T\u1ef1 \u0111\u1ed9ng thu ho\u1ea1ch ng\u1ea7m trong Th\u00e0nh") + $bldPart + $lastPart)
    }

    if ($sv.ReapCount -gt $hst.LastReapCount) {
        $delta = $sv.ReapCount - $hst.LastReapCount
        $hst.TotalReapBatches += $delta
        $hst.LastReapCount     = $sv.ReapCount
        $descPart = if ($sv.LastReapDesc -ne "") { $sv.LastReapDesc } else { (U "S\u1ea3n xu\u1ea5t trong Th\u00e0nh") }
        Write-AppLog $accName ((U "[Thu Ho\u1ea1ch S\u1ea3n Xu\u1ea5t] \u0110\u00e3 thu ho\u1ea1ch th\u00e0nh c\u00f4ng (L\u01b0\u1ee3t #") + $hst.TotalReapBatches + "): " + $descPart)
    }
}

$script:TrainConfig = @{
    TrainInfantry    = $true
    TrainArcher      = $true
    TrainCavalry     = $true
    TrainSiege       = $true
    PreferMaxTier    = $true # $true = Cap cao nhat (T5->T1), $false = Chi luyen T1
    AutoHeal         = $true
    HealBatchSize    = 0     # 0 = Chua het toi da du tai nguyen, >0 = Gioi han so linh moi me
    AutoSpeedup      = $false
    AutoSpeedupHeal  = $false
    SpeedupUniversal = $false
}
$script:TrainBoxState = @{}

function Get-TrainConfigSummaryText {
    $tNames = @()
    if ($script:TrainConfig.TrainInfantry) { $tNames += (U "B\u1ed9") }
    if ($script:TrainConfig.TrainArcher)   { $tNames += (U "Cung") }
    if ($script:TrainConfig.TrainCavalry)  { $tNames += (U "K\u1ef5") }
    if ($script:TrainConfig.TrainSiege)    { $tNames += "Xe" }
    $unitText = if ($tNames.Count -eq 4) {
        (U "T\u1ea5t c\u1ea3 (B\u1ed9/Cung/K\u1ef5/Xe)")
    } elseif ($tNames.Count -gt 0) {
        ($tNames -join "/")
    } else {
        (U "T\u1eaft luy\u1ec7n")
    }
    $tierText = if ($script:TrainConfig.PreferMaxTier) {
        (U "C\u1ea5p cao nh\u1ea5t")
    } else {
        (U "Ch\u1ec9 C\u1ea5p 1 (T1)")
    }
    $healTxt = ""
    if ($script:TrainConfig.AutoHeal) {
        $bSz = [int]$script:TrainConfig.HealBatchSize
        $healTxt = if ($bSz -gt 0) { (U " | Ch\u1eefa l\u00ednh (m\u1ebb ") + $bSz + ")" } else { U " | Auto Ch\u1eefa l\u00ednh" }
    }
    $spdParts = @()
    if ($script:TrainConfig.AutoSpeedup)     { $spdParts += (U "TT L\u00ednh") }
    if ($script:TrainConfig.AutoSpeedupHeal) { $spdParts += (U "TT Ch\u1eefa") }
    $spdTxt = if ($spdParts.Count -gt 0) {
        " | +" + ($spdParts -join "+") + ($(if ($script:TrainConfig.SpeedupUniversal) { U "(+Chung)" } else { "" }))
    } else { "" }
    return "$unitText | $tierText$healTxt$spdTxt"
}

function Invoke-AutoTrainStepForBox([string]$accName, [bool]$forceImmediate = $false) {
    if ((Get-Command Test-IsBoxPureManualMode -ErrorAction SilentlyContinue) -and (Test-IsBoxPureManualMode $accName)) { return }
    $running = Get-RunningAccountProcesses
    if (-not $running.ContainsKey($accName)) {
        if ($forceImmediate) {
            Write-AppLog $accName (U "[T\u1ef1 Luy\u1ec7n & Ch\u1eefa L\u00ednh] Box ch\u01b0a m\u1edf Game. H\u00e3y b\u1ea5m [\u25b6 B\u1eaft \u0111\u1ea7u Ch\u1ea1y] tr\u01b0\u1edbc!")
        }
        return
    }

    [void](Enable-BoxDirectAutoTrainSave $accName)
    $sv = Get-BoxScoutSaveState $accName

    if (-not $script:TrainBoxState.ContainsKey($accName)) {
        $script:TrainBoxState[$accName] = @{
            LastCollectCnt     = $sv.TrainCollectCnt
            LastStartCnt       = $sv.TrainStartCnt
            LastHealStartCnt   = $sv.HealStartCnt
            LastHealCollectCnt = $sv.HealCollectCnt
            LastSpdCnt         = $sv.SpdTrainCnt
            TotalCollected     = $sv.TrainCollectCnt
            TotalTrained       = $sv.TrainStartCnt
            TotalHealed        = $sv.HealCollectCnt
            AnnouncedTrain     = $false
        }
    }
    $tst = $script:TrainBoxState[$accName]

    if ($sv.TrainCollectCnt -lt $tst.LastCollectCnt)     { $tst.LastCollectCnt     = 0 }
    if ($sv.TrainStartCnt   -lt $tst.LastStartCnt)       { $tst.LastStartCnt       = 0 }
    if ($sv.HealStartCnt    -lt $tst.LastHealStartCnt)   { $tst.LastHealStartCnt   = 0 }
    if ($sv.HealCollectCnt  -lt $tst.LastHealCollectCnt) { $tst.LastHealCollectCnt = 0 }
    if ($sv.SpdTrainCnt     -lt $tst.LastSpdCnt)         { $tst.LastSpdCnt         = 0 }

    $cfgSum = Get-TrainConfigSummaryText

    if ($forceImmediate -or (-not $tst.AnnouncedTrain)) {
        $tst.AnnouncedTrain = $true
        $bldPart = if ($sv.TrainTotalBld -gt 0) {
            (U " | Nh\u00e0 l\u00ednh: ") + "$($sv.TrainActiveBld)/$($sv.TrainTotalBld)"
        } else { "" }
        $healPart = if ($sv.HealActiveCnt -gt 0 -or $sv.HealWoundedCnt -gt 0) {
            (U " | B\u1ec7nh vi\u1ec7n: \u0111ang ch\u1eefa ") + "$($sv.HealActiveCnt), " + (U "ch\u1edd ") + "$($sv.HealWoundedCnt)"
        } else { "" }
        $detPart = if ($sv.TrainDetailSummary -ne "") {
            " (" + $sv.TrainDetailSummary + ")"
        } else { "" }
        Write-AppLog $accName ((U "[T\u1ef1 Luy\u1ec7n & Ch\u1eefa L\u00ednh] [") + $cfgSum + (U "] Ch\u1ea1y ng\u1ea7m 100% (Kh\u00f4ng ti\u00eau Gem)") + $bldPart + $healPart + $detPart)
    }

    if ($sv.TrainCollectCnt -gt $tst.LastCollectCnt) {
        $dCol = $sv.TrainCollectCnt - $tst.LastCollectCnt
        $tst.TotalCollected += $dCol
        $tst.LastCollectCnt  = $sv.TrainCollectCnt
        $descCol = if ($sv.LastTrainDesc -ne "") { $sv.LastTrainDesc } else { (U "\u0110\u00e3 nh\u1eadn l\u00ednh xong") }
        Write-AppLog $accName ((U "[T\u1ef1 Luy\u1ec7n & Ch\u1eefa L\u00ednh] \u0110\u00e3 nh\u1eadn l\u00ednh hu\u1ea5n luy\u1ec7n xong (L\u01b0\u1ee3t #") + $tst.TotalCollected + "): " + $descCol)
    }

    if ($sv.TrainStartCnt -gt $tst.LastStartCnt) {
        $dTrn = $sv.TrainStartCnt - $tst.LastStartCnt
        $tst.TotalTrained += $dTrn
        $tst.LastStartCnt  = $sv.TrainStartCnt
        $descTrn = if ($sv.LastTrainDesc -ne "") { $sv.LastTrainDesc } else { (U "\u0110\u00e3 \u0111\u1eb7t hu\u1ea5n luy\u1ec7n l\u00ednh m\u1edbi") }
        Write-AppLog $accName ((U "[T\u1ef1 Luy\u1ec7n & Ch\u1eefa L\u00ednh] \u0110\u00e3 s\u1ea3n xu\u1ea5t \u0111\u1ee3t l\u00ednh m\u1edbi (L\u01b0\u1ee3t #") + $tst.TotalTrained + "): " + $descTrn)
    }

    if ($sv.HealStartCnt -gt $tst.LastHealStartCnt) {
        $tst.LastHealStartCnt = $sv.HealStartCnt
        $descHs = if ($sv.LastHealDesc -ne "") { $sv.LastHealDesc } else { (U "\u0110\u00e3 b\u1eaft \u0111\u1ea7u ch\u1eefa l\u00ednh b\u1ecb th\u01b0\u01a1ng") }
        Write-AppLog $accName ((U "[T\u1ef1 Luy\u1ec7n & Ch\u1eefa L\u00ednh] [B\u1ec7nh vi\u1ec7n] ") + $descHs)
    }

    if ($sv.HealCollectCnt -gt $tst.LastHealCollectCnt) {
        $dHl = $sv.HealCollectCnt - $tst.LastHealCollectCnt
        $tst.TotalHealed       += $dHl
        $tst.LastHealCollectCnt = $sv.HealCollectCnt
        $descHc = if ($sv.LastHealDesc -ne "") { $sv.LastHealDesc } else { (U "\u0110\u00e3 thu nh\u1eadn l\u00ednh ch\u1eefa xong") }
        Write-AppLog $accName ((U "[T\u1ef1 Luy\u1ec7n & Ch\u1eefa L\u00ednh] [B\u1ec7nh vi\u1ec7n] (L\u01b0\u1ee3t #") + $tst.TotalHealed + ") " + $descHc)
    }

    if ($sv.SpdTrainCnt -gt $tst.LastSpdCnt) {
        $tst.LastSpdCnt = $sv.SpdTrainCnt
        if ($sv.LastSpdTrainDesc) {
            Write-AppLog $accName ((U "[T\u1ef1 Luy\u1ec7n & Ch\u1eefa L\u00ednh] ") + $sv.LastSpdTrainDesc)
        }
    }
}

$script:AutomationCfgPath = Join-Path $ConfigRoot "automation_config.json"

function Save-AutomationConfigsToDisk {
    try {
        if ($script:FarmConfig) {
            if ($null -eq $script:FarmConfig.FarmAllianceRss) {
                $script:FarmConfig.FarmAllianceRss = $true
            } else {
                $script:FarmConfig.FarmAllianceRss = [bool]$script:FarmConfig.FarmAllianceRss
            }
            $script:FarmConfig.TerritoryMode = if ([int]$script:FarmConfig.TerritoryMode -eq 2) { 2 } else { 1 }
        }
        $payload = @{
            Scout   = $script:ScoutConfig
            Cave    = $script:CaveConfig
            Farm    = $script:FarmConfig
            Barb    = $script:BarbConfig
            Harvest = $script:HarvestConfig
            Train   = $script:TrainConfig
            UseBg   = [bool][RoKWin32]::UseBackgroundInput
        }
        $json = $payload | ConvertTo-Json -Depth 4
        [System.IO.File]::WriteAllText($script:AutomationCfgPath, $json, (New-Object System.Text.UTF8Encoding($false)))
    } catch {}
}

function Load-AutomationConfigsFromDisk {
    if (-not [System.IO.File]::Exists($script:AutomationCfgPath)) { return }
    try {
        $raw = [System.IO.File]::ReadAllText($script:AutomationCfgPath, [System.Text.Encoding]::UTF8)
        if (-not $raw) { return }
        $obj = $raw | ConvertFrom-Json
        if ($obj.Scout) {
            $script:ScoutConfig.Enabled = if ($null -ne $obj.Scout.Enabled) { [bool]$obj.Scout.Enabled } else { $true }
            if ($null -ne $obj.Scout.MaximizeAllScouts)      { $script:ScoutConfig.MaximizeAllScouts      = [bool]$obj.Scout.MaximizeAllScouts }
            if ($null -ne $obj.Scout.MaxScoutsInCamp)        { $script:ScoutConfig.MaxScoutsInCamp        = [int]$obj.Scout.MaxScoutsInCamp }
            if ($null -ne $obj.Scout.WaitReportCompletion)   { $script:ScoutConfig.WaitReportCompletion   = [bool]$obj.Scout.WaitReportCompletion }
            if ($null -ne $obj.Scout.FallbackRecheckSeconds) { $script:ScoutConfig.FallbackRecheckSeconds = [int]$obj.Scout.FallbackRecheckSeconds }
        }
        if ($obj.Cave) {
            $script:CaveConfig.Enabled = if ($null -ne $obj.Cave.Enabled) { [bool]$obj.Cave.Enabled } else { $true }
            if ($null -ne $obj.Cave.CaveHigh)  { $script:CaveConfig.CaveHigh  = [bool]$obj.Cave.CaveHigh }
            if ($null -ne $obj.Cave.CaveMed)   { $script:CaveConfig.CaveMed   = [bool]$obj.Cave.CaveMed }
            if ($null -ne $obj.Cave.CaveLow)   { $script:CaveConfig.CaveLow   = [bool]$obj.Cave.CaveLow }
            if ($null -ne $obj.Cave.ClaimVil)  { $script:CaveConfig.ClaimVil  = [bool]$obj.Cave.ClaimVil }
            if ($null -ne $obj.Cave.ClaimMail) { $script:CaveConfig.ClaimMail = [bool]$obj.Cave.ClaimMail }
            if ($null -ne $obj.Cave.MaxScouts) {
                $ms = [int]$obj.Cave.MaxScouts
                $script:CaveConfig.MaxScouts = if ($ms -ge 1 -and $ms -le 3) { $ms } else { 0 }
            }
        }
        if ($obj.Farm) {
            $script:FarmConfig.Enabled = if ($null -ne $obj.Farm.Enabled) { [bool]$obj.Farm.Enabled } else { $true }
            if ($null -ne $obj.Farm.FarmFood)      { $script:FarmConfig.FarmFood      = [bool]$obj.Farm.FarmFood }
            if ($null -ne $obj.Farm.FarmWood)      { $script:FarmConfig.FarmWood      = [bool]$obj.Farm.FarmWood }
            if ($null -ne $obj.Farm.FarmStone)     { $script:FarmConfig.FarmStone     = [bool]$obj.Farm.FarmStone }
            if ($null -ne $obj.Farm.FarmGold)      { $script:FarmConfig.FarmGold      = [bool]$obj.Farm.FarmGold }
            $script:FarmConfig.FarmAllianceRss = if ($null -ne $obj.Farm.FarmAllianceRss) { [bool]$obj.Farm.FarmAllianceRss } else { $true }
            if ($null -ne $obj.Farm.TerritoryMode) {
                $tm = 1
                try { $tm = [int]$obj.Farm.TerritoryMode } catch { $tm = 1 }
                $script:FarmConfig.TerritoryMode = if ($tm -eq 2) { 2 } else { 1 }
            } else {
                $script:FarmConfig.TerritoryMode = if ([int]$script:FarmConfig.TerritoryMode -eq 2) { 2 } else { 1 }
            }
            if ($null -ne $obj.Farm.MaxDistKm -and [int]$obj.Farm.MaxDistKm -gt 0) { $script:FarmConfig.MaxDistKm = [int]$obj.Farm.MaxDistKm }
            if ($null -ne $obj.Farm.MinRssRemain -and [int]$obj.Farm.MinRssRemain -ge 0) { $script:FarmConfig.MinRssRemain = [int]$obj.Farm.MinRssRemain }
        }
        if ($obj.Barb -and $script:BarbConfig) {
            if ($null -ne $obj.Barb.TargetLv)    { $script:BarbConfig.TargetLv    = [Math]::Max(0, [Math]::Min(55, [int]$obj.Barb.TargetLv)) }
            if ($null -ne $obj.Barb.MaxMarches)  { $script:BarbConfig.MaxMarches  = [Math]::Max(1, [Math]::Min(5,  [int]$obj.Barb.MaxMarches)) }
            if ($null -ne $obj.Barb.MaxDistKm)   { $script:BarbConfig.MaxDistKm   = [Math]::Max(5, [Math]::Min(200,[int]$obj.Barb.MaxDistKm)) }
            if ($null -ne $obj.Barb.SafetyPct)   { $script:BarbConfig.SafetyPct   = [Math]::Max(105,[Math]::Min(250,[int]$obj.Barb.SafetyPct)) }
            if ($null -ne $obj.Barb.StayAfter)   { $script:BarbConfig.StayAfter   = [bool]$obj.Barb.StayAfter }
            if ($null -ne $obj.Barb.UseVice)     { $script:BarbConfig.UseVice     = [bool]$obj.Barb.UseVice }
            if ($null -ne $obj.Barb.UseApItem)   { $script:BarbConfig.UseApItem   = [bool]$obj.Barb.UseApItem }
            if ($null -ne $obj.Barb.ClaimReward) { $script:BarbConfig.ClaimReward = [bool]$obj.Barb.ClaimReward }
        }
        if ($obj.Harvest) {
            $script:HarvestConfig.Enabled = if ($null -ne $obj.Harvest.Enabled) { [bool]$obj.Harvest.Enabled } else { $true }
            if ($null -ne $obj.Harvest.HarvestFood)  { $script:HarvestConfig.HarvestFood  = [bool]$obj.Harvest.HarvestFood }
            if ($null -ne $obj.Harvest.HarvestWood)  { $script:HarvestConfig.HarvestWood  = [bool]$obj.Harvest.HarvestWood }
            if ($null -ne $obj.Harvest.HarvestStone) { $script:HarvestConfig.HarvestStone = [bool]$obj.Harvest.HarvestStone }
            if ($null -ne $obj.Harvest.HarvestGold)  { $script:HarvestConfig.HarvestGold  = [bool]$obj.Harvest.HarvestGold }
        }
        if ($obj.Train) {
            if ($null -ne $obj.Train.TrainInfantry)    { $script:TrainConfig.TrainInfantry    = [bool]$obj.Train.TrainInfantry }
            if ($null -ne $obj.Train.TrainArcher)      { $script:TrainConfig.TrainArcher      = [bool]$obj.Train.TrainArcher }
            if ($null -ne $obj.Train.TrainCavalry)     { $script:TrainConfig.TrainCavalry     = [bool]$obj.Train.TrainCavalry }
            if ($null -ne $obj.Train.TrainSiege)       { $script:TrainConfig.TrainSiege       = [bool]$obj.Train.TrainSiege }
            if ($null -ne $obj.Train.PreferMaxTier)    { $script:TrainConfig.PreferMaxTier    = [bool]$obj.Train.PreferMaxTier }
            if ($null -ne $obj.Train.AutoHeal)         { $script:TrainConfig.AutoHeal         = [bool]$obj.Train.AutoHeal }
            if ($null -ne $obj.Train.HealBatchSize)    { $script:TrainConfig.HealBatchSize    = [Math]::Max(0, [Math]::Min(100000, [int]$obj.Train.HealBatchSize)) }
            if ($null -ne $obj.Train.AutoSpeedup)      { $script:TrainConfig.AutoSpeedup      = [bool]$obj.Train.AutoSpeedup }
            if ($null -ne $obj.Train.AutoSpeedupHeal)  { $script:TrainConfig.AutoSpeedupHeal  = [bool]$obj.Train.AutoSpeedupHeal }
            if ($null -ne $obj.Train.SpeedupUniversal) { $script:TrainConfig.SpeedupUniversal = [bool]$obj.Train.SpeedupUniversal }
        }
        if ($null -ne $obj.UseBg) {
            [RoKWin32]::UseBackgroundInput = [bool]$obj.UseBg
        }
    } catch {}
}

Load-AutomationConfigsFromDisk


$script:BuildingCatalog = @(
    @{ Key = "TownCenter";     Name = (U "T\u00f2a Th\u1ecb Ch\u00ednh");     Note = (U "Th\u1ee3 1 \u00b7 Nh\u00e0 Ch\u00ednh"); MaxLv = 25 },
    @{ Key = "Farm";           Name = (U "N\u00f4ng tr\u1ea1i");             Note = "x4";                      MaxLv = 25 },
    @{ Key = "Sawmill";        Name = (U "Nh\u00e0 m\u00e1y g\u1ed7");       Note = "x4";                      MaxLv = 25 },
    @{ Key = "Quarry";         Name = (U "M\u1ecf \u0111\u00e1");            Note = "x4";                      MaxLv = 25 },
    @{ Key = "SilverMine";     Name = (U "M\u1ecf v\u00e0ng");               Note = "x4";                      MaxLv = 25 },
    @{ Key = "Hospital";       Name = (U "B\u1ec7nh vi\u1ec7n");             Note = "x4";                      MaxLv = 25 },
    @{ Key = "Barracks";       Name = (U "Doanh tr\u1ea1i");                 Note = (U "B\u1ed9 binh");        MaxLv = 25 },
    @{ Key = "ArcheryRange";   Name = (U "Tr\u01b0\u1eddng b\u1eafn");       Note = (U "Cung th\u1ee7");       MaxLv = 25 },
    @{ Key = "Stable";         Name = (U "Chu\u1ed3ng ng\u1ef1a");           Note = (U "K\u1ef5 binh");        MaxLv = 25 },
    @{ Key = "SiegeWorkshop";  Name = (U "Nh\u00e0 V\u0169 Kh\u00ed Bao V\u00e2y"); Note = (U "Xe c\u00f4ng"); MaxLv = 25 },
    @{ Key = "CityWall";       Name = (U "T\u01b0\u1eddng th\u00e0nh");      Note = "";                        MaxLv = 25 },
    @{ Key = "GuardTower";     Name = (U "Th\u00e1p canh");                  Note = "";                        MaxLv = 25 },
    @{ Key = "Campus";         Name = (U "H\u1ecdc vi\u1ec7n");              Note = "";                        MaxLv = 25 },
    @{ Key = "AllianceCenter"; Name = (U "Trung t\u00e2m li\u00ean minh");   Note = "";                        MaxLv = 25 },
    @{ Key = "Tavern";         Name = (U "Nh\u00e0 K\u1ebft Giao");          Note = (U "Qu\u00e1n r\u01b0\u1ee3u"); MaxLv = 25 },
    @{ Key = "ScoutCamp";      Name = (U "Tr\u1ea1i trinh s\u00e1t");        Note = "";                        MaxLv = 25 },
    @{ Key = "Storage";        Name = (U "Nh\u00e0 kho");                    Note = "";                        MaxLv = 25 },
    @{ Key = "Market";         Name = (U "Ch\u1ee3 phi\u00ean");             Note = "";                        MaxLv = 25 },
    @{ Key = "BuildingCastle"; Name = (U "L\u00e2u \u0111\u00e0i");          Note = "";                        MaxLv = 25 },
    @{ Key = "BuilderHut";     Name = (U "L\u00e1n th\u1ee3 x\u00e2y");      Note = (U "T\u1ed1i \u0111a 1");  MaxLv = 1 },
    @{ Key = "Shop";           Name = (U "C\u1eeda h\u00e0ng");              Note = (U "T\u1ed1i \u0111a 1");  MaxLv = 1 },
    @{ Key = "CourierStation"; Name = (U "Tr\u1ea1m D\u1ecbch");             Note = (U "T\u1ed1i \u0111a 1");  MaxLv = 1 },
    @{ Key = "BulletinBoard";  Name = (U "B\u1ea3ng th\u00f4ng b\u00e1o");   Note = (U "T\u1ed1i \u0111a 1");  MaxLv = 1 },
    @{ Key = "Monument";       Name = (U "Bia K\u1ef7 Ni\u1ec7m");           Note = (U "T\u1ed1i \u0111a 1");  MaxLv = 1 },
    @{ Key = "Smithy";         Name = (U "L\u00f2 r\u00e8n");                Note = (U "T\u1ed1i \u0111a 1");  MaxLv = 1 },
    @{ Key = "Library";        Name = (U "V\u01b0\u1eddn Tr\u00ed Tu\u1ec7 Lyceum"); Note = (U "T\u1ed1i \u0111a 1"); MaxLv = 1 },
    @{ Key = "ExhibitionHall"; Name = (U "B\u1ea3o T\u00e0ng");              Note = (U "T\u1ed1i \u0111a 2");  MaxLv = 2 },
    @{ Key = "Formation";      Name = (U "Ch\u00ednh V\u1ee5 Vi\u1ec7n");    Note = (U "T\u1ed1i \u0111a 1");  MaxLv = 1 }
)

$script:BuildConfigFile = Join-Path $ConfigRoot "build_config.json"
$script:DefaultBuildEnabled = @{}
$script:DefaultBuildLevels  = @{}
$script:DefaultBuildTargets = @{}
foreach ($bItem in $script:BuildingCatalog) {
    $isTc = ($bItem.Key -eq "TownCenter")
    $script:DefaultBuildEnabled[$bItem.Key] = $isTc
    $script:DefaultBuildLevels[$bItem.Key]  = if ($isTc) { 25 } else { 1 }
    $script:DefaultBuildTargets[$bItem.Key] = if ($isTc) { 25 } else { 0 }
}

$script:BuildConfig = @{
    AutoFullNew               = $true
    AutoPreUpgrade            = $true
    AutoBuildNewPre           = $true
    AutoHelpAndUnveil         = $true
    AutoLayout                = $true
    AutoHireBuilder2Gem       = $true
    AutoUseRss                = $true
    EnableSideBuildings       = $true
    AutoSpeedup               = $false
    SpeedupHelpGate           = $true
    SpeedupHelpPct            = 100
    SpeedupUniversal          = $false
    SpeedupChThresholdEnabled = $false
    SpeedupChLevel            = 17
    SpeedupChItemSec          = 604800
    Enabled                   = $script:DefaultBuildEnabled.Clone()
    Levels                    = $script:DefaultBuildLevels.Clone()
    Targets                   = $script:DefaultBuildTargets.Clone()
}

function Sync-BuildTargetsFromEnabledAndLevels {
    foreach ($b in $script:BuildingCatalog) {
        $k = [string]$b.Key
        $maxL = [int]$b.MaxLv
        $en = if ($script:BuildConfig.Enabled.ContainsKey($k)) { [bool]$script:BuildConfig.Enabled[$k] } else { $false }
        $lv = if ($script:BuildConfig.Levels.ContainsKey($k))  { [int]$script:BuildConfig.Levels[$k] }   else { 1 }
        if ($lv -lt 1)     { $lv = 1 }
        if ($lv -gt $maxL) { $lv = $maxL }
        $script:BuildConfig.Enabled[$k] = $en
        $script:BuildConfig.Levels[$k]  = $lv
        $script:BuildConfig.Targets[$k] = if ($en) { $lv } else { 0 }
    }
}

function Load-BuildConfigFromDisk {
    if (-not (Test-Path $script:BuildConfigFile)) { return }
    try {
        $raw = [System.IO.File]::ReadAllText($script:BuildConfigFile, [System.Text.Encoding]::UTF8)
        $obj = $raw | ConvertFrom-Json
        if ($null -eq $obj) { return }
        if ($null -ne $obj.AutoFullNew)       { $script:BuildConfig.AutoFullNew       = [bool]$obj.AutoFullNew }
        if ($null -ne $obj.AutoPreUpgrade)    { $script:BuildConfig.AutoPreUpgrade    = [bool]$obj.AutoPreUpgrade }
        if ($null -ne $obj.AutoBuildNewPre)   { $script:BuildConfig.AutoBuildNewPre   = [bool]$obj.AutoBuildNewPre }
        if ($null -ne $obj.AutoHelpAndUnveil) { $script:BuildConfig.AutoHelpAndUnveil = [bool]$obj.AutoHelpAndUnveil }
        if ($null -ne $obj.AutoLayout)              { $script:BuildConfig.AutoLayout          = [bool]$obj.AutoLayout }
        if ($null -ne $obj.AutoHireBuilder2Gem)     { $script:BuildConfig.AutoHireBuilder2Gem = [bool]$obj.AutoHireBuilder2Gem }
        if ($null -ne $obj.AutoSpeedup)               { $script:BuildConfig.AutoSpeedup               = [bool]$obj.AutoSpeedup }
        if ($null -ne $obj.SpeedupUniversal)          { $script:BuildConfig.SpeedupUniversal          = [bool]$obj.SpeedupUniversal }
        if ($null -ne $obj.AutoUseRss)                { $script:BuildConfig.AutoUseRss                = [bool]$obj.AutoUseRss }
        if ($null -ne $obj.EnableSideBuildings)       { $script:BuildConfig.EnableSideBuildings       = [bool]$obj.EnableSideBuildings }
        if ($null -ne $obj.SpeedupHelpGate)           { $script:BuildConfig.SpeedupHelpGate           = [bool]$obj.SpeedupHelpGate }
        if ($null -ne $obj.SpeedupHelpPct)            {
            $hp = 100; try { $hp = [int]$obj.SpeedupHelpPct } catch { $hp = 100 }
            $script:BuildConfig.SpeedupHelpPct = [Math]::Max(0, [Math]::Min(100, $hp))
        }
        if ($null -ne $obj.SpeedupChThresholdEnabled) { $script:BuildConfig.SpeedupChThresholdEnabled = [bool]$obj.SpeedupChThresholdEnabled }
        if ($null -ne $obj.SpeedupChLevel)            {
            $cl = 17; try { $cl = [int]$obj.SpeedupChLevel } catch { $cl = 17 }
            $script:BuildConfig.SpeedupChLevel = [Math]::Max(1, [Math]::Min(25, $cl))
        }
        if ($null -ne $obj.SpeedupChItemSec)          {
            $cs = 604800; try { $cs = [int]$obj.SpeedupChItemSec } catch { $cs = 604800 }
            $script:BuildConfig.SpeedupChItemSec = [Math]::Max(60, $cs)
        }

        $hasExplicitEnabled = ($null -ne $obj.Enabled)
        foreach ($b in $script:BuildingCatalog) {
            $k = [string]$b.Key
            $maxL = [int]$b.MaxLv
            if ($hasExplicitEnabled) {
                $pEn = $obj.Enabled.PSObject.Properties[$k]
                if ($null -ne $pEn -and $null -ne $pEn.Value) {
                    $script:BuildConfig.Enabled[$k] = [bool]$pEn.Value
                }
                if ($null -ne $obj.Levels) {
                    $pLv = $obj.Levels.PSObject.Properties[$k]
                    if ($null -ne $pLv -and $null -ne $pLv.Value) {
                        $v = 1
                        try { $v = [int]$pLv.Value } catch { $v = 1 }
                        if ($v -lt 1)     { $v = 1 }
                        if ($v -gt $maxL) { $v = $maxL }
                        $script:BuildConfig.Levels[$k] = $v
                    }
                }
            } elseif ($null -ne $obj.Targets) {
                $prop = $obj.Targets.PSObject.Properties[$k]
                if ($null -ne $prop -and $null -ne $prop.Value) {
                    $v = 0
                    try { $v = [int]$prop.Value } catch { $v = 0 }
                    if ($v -gt 0) {
                        if ($v -gt $maxL) { $v = $maxL }
                        $script:BuildConfig.Enabled[$k] = $true
                        $script:BuildConfig.Levels[$k]  = $v
                    } else {
                        $script:BuildConfig.Enabled[$k] = $false
                    }
                }
            }
        }
        Sync-BuildTargetsFromEnabledAndLevels
    } catch {}
}

function Save-BuildConfigToDisk {
    try {
        Sync-BuildTargetsFromEnabledAndLevels
        $dir = Split-Path -Parent $script:BuildConfigFile
        if (-not (Test-Path $dir)) { [void](New-Item -ItemType Directory -Path $dir -Force) }
        $enOrdered = [ordered]@{}
        $lvOrdered = [ordered]@{}
        $tOrdered  = [ordered]@{}
        foreach ($b in $script:BuildingCatalog) {
            $k = [string]$b.Key
            $enOrdered[$k] = [bool]$script:BuildConfig.Enabled[$k]
            $lvOrdered[$k] = [int]$script:BuildConfig.Levels[$k]
            $tOrdered[$k]  = [int]$script:BuildConfig.Targets[$k]
        }
        $payload = [ordered]@{
            AutoFullNew               = [bool]$script:BuildConfig.AutoFullNew
            AutoPreUpgrade            = [bool]$script:BuildConfig.AutoPreUpgrade
            AutoBuildNewPre           = [bool]$script:BuildConfig.AutoBuildNewPre
            AutoHelpAndUnveil         = [bool]$script:BuildConfig.AutoHelpAndUnveil
            AutoLayout                = [bool]$script:BuildConfig.AutoLayout
            AutoHireBuilder2Gem       = $(if ($null -ne $script:BuildConfig.AutoHireBuilder2Gem) { [bool]$script:BuildConfig.AutoHireBuilder2Gem } else { $true })
            AutoUseRss                = $(if ($null -ne $script:BuildConfig.AutoUseRss) { [bool]$script:BuildConfig.AutoUseRss } else { $true })
            EnableSideBuildings       = $(if ($null -ne $script:BuildConfig.EnableSideBuildings) { [bool]$script:BuildConfig.EnableSideBuildings } else { $true })
            AutoSpeedup               = [bool]$script:BuildConfig.AutoSpeedup
            SpeedupHelpGate           = $(if ($null -ne $script:BuildConfig.SpeedupHelpGate) { [bool]$script:BuildConfig.SpeedupHelpGate } else { $true })
            SpeedupHelpPct            = $(if ($null -ne $script:BuildConfig.SpeedupHelpPct) { [int]$script:BuildConfig.SpeedupHelpPct } else { 100 })
            SpeedupUniversal          = [bool]$script:BuildConfig.SpeedupUniversal
            SpeedupChThresholdEnabled = [bool]$script:BuildConfig.SpeedupChThresholdEnabled
            SpeedupChLevel            = $(if ($null -ne $script:BuildConfig.SpeedupChLevel) { [int]$script:BuildConfig.SpeedupChLevel } else { 17 })
            SpeedupChItemSec          = $(if ($null -ne $script:BuildConfig.SpeedupChItemSec) { [int]$script:BuildConfig.SpeedupChItemSec } else { 604800 })
            Enabled                   = $enOrdered
            Levels                    = $lvOrdered
            Targets                   = $tOrdered
        }
        $json = $payload | ConvertTo-Json -Depth 4
        [System.IO.File]::WriteAllText($script:BuildConfigFile, $json, (New-Object System.Text.UTF8Encoding($false)))
    } catch {}
}

function Request-BoxAutoBuildLayoutNow([string]$accName) {
    if ((Get-Command Test-IsBoxPureManualMode -ErrorAction SilentlyContinue) -and (Test-IsBoxPureManualMode $accName)) { return $false }
    $saveDir = Join-Path $AccountsRoot "$accName\save"
    if (-not (Test-Path $saveDir)) { return $false }
    try {
        $reqFile = Join-Path $saveDir "autobuild_layout.req"
        [System.IO.File]::WriteAllText($reqFile, "1", [System.Text.Encoding]::ASCII)
        return $true
    } catch {
        return $false
    }
}

Load-BuildConfigFromDisk

$script:BuildBoxState = @{}
$script:TutBoxState   = @{}
$script:EulaClickState = @{}
$script:AutoLoginFillState = @{}
$script:TapToStartClickState = @{}

function Invoke-AutoAcceptSdkEulaForBox([string]$accName) {
    if (-not $accName) { return }
    try {
        if (-not $script:LastBridgeCheckUtc -or ([DateTime]::UtcNow - $script:LastBridgeCheckUtc).TotalSeconds -ge 30) {
            $script:LastBridgeCheckUtc = [DateTime]::UtcNow
            $brCfg = Join-Path (Split-Path -Parent $AccountsRoot) "tools\socks_bridge\http_bridges.txt"
            $brExeW = Join-Path (Split-Path -Parent $AccountsRoot) "tools\socks_bridge\RoKSocksBridgeDaemon.exe"
            $brExeNorm = [System.IO.Path]::GetFullPath($brExeW)
            $brRunning = @(Get-Process -Name "RoKSocksBridgeDaemon" -ErrorAction SilentlyContinue | Where-Object { $_.Path -and ([System.IO.Path]::GetFullPath($_.Path) -ieq $brExeNorm) })
            if ([System.IO.File]::Exists($brCfg) -and (Get-Item -LiteralPath $brCfg).Length -gt 0 -and $brRunning.Count -eq 0 -and $env:ZIGP_TEST_MODE -ne "1") {
                if ([System.IO.File]::Exists($brExeW)) {
                    [void](Start-Process -FilePath $brExeW -ArgumentList "`"$brCfg`"" -WorkingDirectory (Split-Path -Parent $brExeW) -WindowStyle Hidden -PassThru)
                } else {
                    [RoKSocksBridge]::LoadConfigFile($brCfg)
                }
            }
        }
    } catch {}
    $running = Get-RunningAccountProcesses
    if (-not $running.ContainsKey($accName)) { return }
    $hwnd = $running[$accName].Handle
    if ($hwnd -eq [IntPtr]::Zero) { return }

    $accDir = Join-Path $AccountsRoot $accName
    $saveDir = Join-Path $accDir "save"
    $nowUtc = [DateTime]::UtcNow

    # 1. Check SDK browser state across Global & VN via Get-BoxCurrentLimpcState
    try {
        $sdkSt = Get-BoxCurrentLimpcState $accName
        $metaBox = Get-AccountMeta
        $entryBox = Ensure-AccountMetaEntry $metaBox $accName
        $isGuestBox = if (Get-Command Test-IsBoxGuestAutoAccount -ErrorAction SilentlyContinue) {
            Test-IsBoxGuestAutoAccount $entryBox
        } else {
            ([string]$entryBox.OnboardingMode -ne "EXISTING") -and ([string]::IsNullOrWhiteSpace([string]$entryBox.Username) -or [string]::IsNullOrWhiteSpace([string]$entryBox.Password))
        }

        if ($sdkSt.HasCaptcha) {
            $manKey = if ($sdkSt.CaptchaStamp) { [string]$sdkSt.CaptchaStamp } else { "CAPTCHA|$($sdkSt.LoginInitStamp)" }
            if ($script:SdkCaptchaNoticeStamp[$accName] -ne $manKey) {
                $script:SdkCaptchaNoticeStamp[$accName] = $manKey
                Write-AppLog $accName (U "[SDK] G\u1eb7p Captcha -> B\u1ecf qua (kh\u00f4ng ch\u1edd h\u1ed7 tr\u1ee3).")
            }
            if ((-not $isGuestBox) -and ([string]$entryBox.LoginStatus -ne "FAILED") -and (Get-Command Update-BoxLoginStatus -ErrorAction SilentlyContinue)) {
                [void](Update-BoxLoginStatus $accName "FAILED" "CAPTCHA" $true)
            }
            return
        }
        if ($sdkSt.AuthErrorCode -and ($sdkSt.AuthErrorCode -ne "TOKEN_EXPIRED" -or $sdkSt.Page -ne "unauthorized") -and ((-not $isGuestBox) -or ($sdkSt.AuthErrorCode -in @("ACCOUNT_BANNED", "ACCOUNT_STATUS_ERROR", "CANNOT_LOGIN")))) {
            $errCodeStr = [string]$sdkSt.AuthErrorCode
            $errDetail = if ($sdkSt.AuthErrorMsg) { "$errCodeStr - $($sdkSt.AuthErrorMsg)" } else { $errCodeStr }
            if ([string]$entryBox.LoginStatus -ne "FAILED" -and (Get-Command Update-BoxLoginStatus -ErrorAction SilentlyContinue)) {
                [void](Update-BoxLoginStatus $accName "FAILED" $errCodeStr $true)
            }
            if (-not $script:SdkAuthErrNoticeStamp) { $script:SdkAuthErrNoticeStamp = @{} }
            $errLogKey = "$errCodeStr|$($sdkSt.LoginInitStamp)"
            if ($script:SdkAuthErrNoticeStamp[$accName] -ne $errLogKey) {
                $script:SdkAuthErrNoticeStamp[$accName] = $errLogKey
                $errHint = switch ($errCodeStr) {
                    "INVALID_CREDENTIALS"    { U "Sai Email ho\u1eb7c M\u1eadt kh\u1ea9u" }
                    "INVALID_EMAIL_FORMAT"   { U "\u0110\u1ecbnh d\u1ea1ng Email kh\u00f4ng h\u1ee3p l\u1ec7" }
                    "ACCOUNT_NOT_REGISTERED" { U "T\u00e0i kho\u1ea3n ch\u01b0a \u0111\u0103ng k\u00fd" }
                    "ACCOUNT_BANNED"         { U "T\u00e0i kho\u1ea3n b\u1ecb kh\u00f3a / c\u1ea5m \u0111\u0103ng nh\u1eadp (11006)" }
                    "ACCOUNT_STATUS_ERROR"   { U "T\u00e0i kho\u1ea3n b\u1ecb kh\u00f3a / l\u1ed7i tr\u1ea1ng th\u00e1i" }
                    "RATE_LIMITED"           { U "G\u1eedi y\u00eau c\u1ea7u qu\u00e1 nhanh (Rate Limit)" }
                    default                  { U "L\u1ed7i x\u00e1c th\u1ef1c SDK" }
                }
                Write-AppLog $accName ((U "[\u0110\u0103ng nh\u1eadp TK] Th\u1ea5t b\u1ea1i: ") + $errHint + " (" + $errDetail + ")")
            }
            return
        }
        elseif ($isGuestBox -and $sdkSt.AuthErrorCode -eq "INVALID_CREDENTIALS") {
            if (-not $script:SdkAuthErrNoticeStamp) { $script:SdkAuthErrNoticeStamp = @{} }
            $errGuestKey = "GUEST_11025|$($sdkSt.LoginInitStamp)"
            if ($script:SdkAuthErrNoticeStamp[$accName] -ne $errGuestKey) {
                $script:SdkAuthErrNoticeStamp[$accName] = $errGuestKey
                Write-AppLog $accName (U "[SDK] Phi\u00ean TK Kh\u00e1ch b\u1ecb t\u1eeb ch\u1ed1i (11025 validate_fail) - n\u1ebfu b\u1ecb ban (11006) c\u1ea7n g\u1eafn Proxy ri\u00eang + \u0111\u1ed5i IDFA m\u1edbi.")
            }
        }
        if ($sdkSt.NeedsManualAuth) {
            $manKey = if ($sdkSt.ManualAuthKind) { "$($sdkSt.ManualAuthKind)|$($sdkSt.LoginInitStamp)" } else { "MANUAL|$accName" }
            if ((-not $isGuestBox) -and ([string]$entryBox.LoginStatus -ne "FAILED") -and (Get-Command Update-BoxLoginStatus -ErrorAction SilentlyContinue)) {
                $manReason = if ($sdkSt.ManualAuthKind) { [string]$sdkSt.ManualAuthKind } else { "2FA_CODE" }
                [void](Update-BoxLoginStatus $accName "FAILED" $manReason $true)
            }
            return
        }
        if ($sdkSt.LoginSucceeded) {
            if ($script:SdkCaptchaNoticeStamp -and $script:SdkCaptchaNoticeStamp.ContainsKey($accName)) {
                [void]$script:SdkCaptchaNoticeStamp.Remove($accName)
            }
            if (-not $isGuestBox) {
                $curLoginSt = if ($entryBox.LoginStatus) { [string]$entryBox.LoginStatus } else { "" }
                $curLoginReason = if ($entryBox.LoginStatusReason) { [string]$entryBox.LoginStatusReason } else { "" }
                $isRecoverableManualFail = ($curLoginSt -eq "FAILED") -and ($curLoginReason -match '^(CAPTCHA|11027|2FA|2FA_CODE|PHONE_VERIFY|MANUAL_VERIFY)$')
                if (($curLoginSt -ne "LOGGED_IN" -and $curLoginSt -ne "FAILED") -or $isRecoverableManualFail) {
                    if ($entryBox.Username -and ([string]$entryBox.BoundUsername -ine [string]$entryBox.Username)) {
                        $entryBox.BoundUsername = [string]$entryBox.Username
                        $metaBox[$accName] = $entryBox
                        Save-AccountMeta $metaBox
                        if ($script:LimpcTokenCache) { $script:LimpcTokenCache.Clear() }
                    }
                    if (Get-Command Update-BoxLoginStatus -ErrorAction SilentlyContinue) {
                        [void](Update-BoxLoginStatus $accName "LOGGED_IN" "" $true)
                    }
                }
            }
            [void](Lock-BoxImmediateSessionBackup $accName)
        }
        $modalCooldownKey = "MODAL_UNTIL_$accName"
        if ($sdkSt.Page -eq "TERMS_MODAL") {
            $lastModal = if ($script:EulaClickState.ContainsKey("MODAL_$accName")) { $script:EulaClickState["MODAL_$accName"] } else { "" }
            if ($lastModal -ne $sdkSt.ModalSignature) {
                $script:EulaClickState["MODAL_$accName"] = $sdkSt.ModalSignature
                $script:EulaClickState[$modalCooldownKey] = $nowUtc.AddMilliseconds(350)
                [void](Invoke-ClickNormalizedForeground $hwnd 0.82 0.06 $sdkSt.CefHwnd)
                Write-AppLog $accName (U "[T\u1ef1 \u0110\u1ed9ng SDK] \u0110\u00e3 t\u1ef1 \u0111\u1ed9ng \u0111\u00f3ng b\u1ea3ng Terms of Service [X] \u0111\u1ec3 quay l\u1ea1i \u0110\u0103ng nh\u1eadp.")
                return
            }
            if ($script:EulaClickState.ContainsKey($modalCooldownKey) -and $nowUtc -lt [DateTime]$script:EulaClickState[$modalCooldownKey]) {
                return
            }
            $sdkSt.Page = "main"
            $sdkSt.MainReady = $true
        }
        elseif ($script:EulaClickState.ContainsKey($modalCooldownKey) -and $nowUtc -lt [DateTime]$script:EulaClickState[$modalCooldownKey]) {
            return
        }
        if ($sdkSt.Page -eq "unauthorized" -and $sdkSt.HasLiveWindow) {
            $lastReauth = if ($script:AutoLoginFillState.ContainsKey("REAUTH_$accName")) { $script:AutoLoginFillState["REAUTH_$accName"] } else { [DateTime]::MinValue }
            if (($nowUtc - $lastReauth).TotalSeconds -ge 6.0) {
                $script:AutoLoginFillState["REAUTH_$accName"] = $nowUtc
                [void](Invoke-ClickNormalizedForeground $hwnd 0.50 0.61 $sdkSt.CefHwnd)
                Write-AppLog $accName (U "[T\u1ef1 \u0110\u1ed9ng SDK] Phi\u00ean h\u1ebft h\u1ea1n (#/unauthorized) -> \u0110\u00e3 b\u1ea5m [Reauthorize] \u0111\u1ec3 \u0111\u0103ng nh\u1eadp l\u1ea1i.")
                return
            }
        }
        if ($sdkSt.Page -eq "userAgreement") {
            $lastClick = if ($script:EulaClickState.ContainsKey($accName)) { $script:EulaClickState[$accName] } else { [DateTime]::MinValue }
            if (($nowUtc - $lastClick).TotalSeconds -ge 3.0) {
                $script:EulaClickState[$accName] = $nowUtc
                [void](Invoke-ClickNormalizedForeground $hwnd 0.50 0.57 $sdkSt.CefHwnd)
                Write-AppLog $accName (U "[T\u1ef1 \u0110\u1ed9ng SDK] \u0110\u00e3 t\u1ef1 \u0111\u1ed9ng b\u1ea5m [Accept & Continue / Ch\u1ea5p nh\u1eadn] Th\u1ecfa Thu\u1eadn Quy\u1ec1n Ri\u00eang T\u01b0.")
                return
            }
        }
        elseif ($sdkSt.Page -eq "limSelectAccount" -and $sdkSt.HasLiveWindow) {
            $lastSel = if ($script:AutoLoginFillState.ContainsKey("SEL_$accName")) { $script:AutoLoginFillState["SEL_$accName"] } else { [DateTime]::MinValue }
            if (($nowUtc - $lastSel).TotalSeconds -ge 5.0) {
                $script:AutoLoginFillState["SEL_$accName"] = $nowUtc
                if (-not $isGuestBox) {
                    [void](Send-CredentialsToGame $accName)
                }
                else {
                    [void](Invoke-ClickNormalizedForeground $hwnd 0.50 0.58 $sdkSt.CefHwnd)
                    Write-AppLog $accName (U "[T\u1ef1 \u0110\u1ed9ng SDK] Box \u0111\u00e3 c\u00f3 t\u00e0i kho\u1ea3n l\u01b0u s\u1eb5n -> B\u1ea5m v\u00e0o th\u1eb3ng t\u00e0i kho\u1ea3n c\u0169 (kh\u00f4ng ch\u1ecdn l\u1ea1i TK Kh\u00e1ch).")
                }
                return
            }
        }
        elseif ($sdkSt.Page -eq "main" -and $sdkSt.MainReady -and $sdkSt.HasLiveWindow) {
            if (-not $isGuestBox) {
                if ([string]$entryBox.LoginStatus -eq "FAILED") {
                    return
                }
                $hasMatchingToken = [bool](Test-BoxHasSavedLimpcToken $accName ([string]$entryBox.Username))
                if ($hasMatchingToken) {
                    if (-not $script:SkipGuestNoticeByBox) { $script:SkipGuestNoticeByBox = @{} }
                    $stKey = if ($sdkSt.LoginInitStamp) { $sdkSt.LoginInitStamp } else { "SAVED_$accName" }
                    if ($script:SkipGuestNoticeByBox[$accName] -ne $stKey) {
                        $script:SkipGuestNoticeByBox[$accName] = $stKey
                        Write-AppLog $accName (U "[SDK] Box \u0111\u00e3 c\u00f3 Token \u0111\u0103ng nh\u1eadp kh\u1edbp t\u00e0i kho\u1ea3n -> Gi\u1eef nguy\u00ean phi\u00ean, kh\u00f4ng \u0111i\u1ec1n l\u1ea1i.")
                    }
                    return
                }
            }
            else {
                $repExisting = $null
                try { $repExisting = Get-RealBoxSaveReport $accName $accDir } catch {}
                $hasExistingChar = [bool]($repExisting -and (($repExisting.Characters -and $repExisting.Characters.Count -gt 0) -or $repExisting.GovernorId))
                $hasSavedToken   = [bool](Test-BoxHasSavedLimpcToken $accName)
                if ($hasExistingChar -or $hasSavedToken) {
                    if (-not $script:SkipGuestNoticeByBox) { $script:SkipGuestNoticeByBox = @{} }
                    $stKey = if ($sdkSt.LoginInitStamp) { $sdkSt.LoginInitStamp } else { "SAVED_$accName" }
                    if ($script:SkipGuestNoticeByBox[$accName] -ne $stKey) {
                        $script:SkipGuestNoticeByBox[$accName] = $stKey
                        Write-AppLog $accName (U "[SDK] Box \u0111\u00e3 c\u00f3 nh\u00e2n v\u1eadt / phi\u00ean l\u01b0u s\u1eb5n -> Gi\u1eef nguy\u00ean t\u00e0i kho\u1ea3n c\u0169, kh\u00f4ng b\u1ea5m l\u1ea1i [Guest Login].")
                    }
                    return
                }
            }
            if ($sdkSt.LoginAttemptedInSession -and ($null -ne $sdkSt.LastLoginSubmitAgeSec) -and ([double]$sdkSt.LastLoginSubmitAgeSec -lt 25.0)) {
                return
            }
            if (-not $script:LastAnyBoxAutoLoginUtc) { $script:LastAnyBoxAutoLoginUtc = [DateTime]::MinValue }
            $lastFill = if ($script:AutoLoginFillState.ContainsKey($accName)) { $script:AutoLoginFillState[$accName] } else { [DateTime]::MinValue }
            if (($nowUtc - $lastFill).TotalSeconds -ge 6.0 -and ($nowUtc - $script:LastAnyBoxAutoLoginUtc).TotalSeconds -ge 3.5) {
                $script:AutoLoginFillState[$accName] = $nowUtc
                $script:LastAnyBoxAutoLoginUtc = $nowUtc
                [void](Send-CredentialsToGame $accName)
                return
            }
        }
    }
    catch {}

    # 2. Fallback Auto-Click "Click to Start" / "Nhan de bat dau" if Box is waiting on StateTapToStart
    $limLog = Join-Path $saveDir "limpc.log"
    if (Test-Path $limLog) {
        try {
            $lTail = [RoKWin32]::ReadFileTailLinesShared($limLog, 35)
            $isTapToStart = $false
            for ($j = $lTail.Count - 1; $j -ge 0; $j--) {
                $ll = $lTail[$j]
                if ($ll -match 'P33_StateEnterGame|game_enter_city|game_loading_logingsuccess|P54_LoginOK') {
                    $isTapToStart = $false
                    break
                }
                if ($ll -match 'game_state_taptostart|FocusGainStateTapToStart') {
                    $isTapToStart = $true
                    break
                }
            }
            if ($isTapToStart) {
                $lastTap = if ($script:TapToStartClickState.ContainsKey($accName)) { $script:TapToStartClickState[$accName] } else { [DateTime]::MinValue }
                if (($nowUtc - $lastTap).TotalSeconds -ge 3.0) {
                    $script:TapToStartClickState[$accName] = $nowUtc
                    [void][RoKWin32]::ClickNormalizedClientPoint($hwnd, 0.50, 0.84)
                    Write-AppLog $accName (U "[T\u1ef1 \u0110\u1ed9ng V\u00e0o Game] \u0110\u00e3 t\u1ef1 \u0111\u1ed9ng b\u1ea5m [Click to Start / Nh\u1ea5n \u0111\u1ec3 b\u1eaft \u0111\u1ea7u].")
                }
            }
        }
        catch {}
    }

    # 3. Auto-Confirm transient Error 2[-1] ("StateShowErrorDialog:OnFocusGain") & PopupDisconnect ("NETWORK DISCONNECTED")
    try { Suppress-SandboxiePlusNotifications $false } catch {}
    if (-not $script:Err2HitCountByBox) { $script:Err2HitCountByBox = @{} }
    if (-not $script:BoxNetErrorAlert)  { $script:BoxNetErrorAlert  = @{} }
    $gameLog = Join-Path $saveDir "log.txt"
    if ([System.IO.File]::Exists($gameLog)) {
        try {
            $logInfo = New-Object System.IO.FileInfo($gameLog)
            $logFreshForSession = $logInfo.Exists -and ($logInfo.Length -gt 8)
            if ($logFreshForSession -and $script:BoxLastLaunchUtc -and $script:BoxLastLaunchUtc.ContainsKey($accName)) {
                $launchUtc = [DateTime]$script:BoxLastLaunchUtc[$accName]
                if ($logInfo.LastWriteTimeUtc -lt $launchUtc.AddMilliseconds(800)) {
                    $logFreshForSession = $false
                }
            }
            if (-not $logFreshForSession) {
                $gTail = @()
            } else {
                $gTail = [RoKWin32]::ReadFileTailLinesShared($gameLog, 45)
            }
            $inErrDlg = $false
            $inPopDisc = $false
            $realErrLabel = ""
            $luaAutoRetries = 0
            for ($gi = 0; $gi -lt $gTail.Count; $gi++) {
                $glScan = $gTail[$gi]
                if ($glScan -match 'ZIGP_ERR_DLG\|[^\|]*\|(.*)$') {
                    $em = $matches[1].Trim()
                    if ($em -match '(Error\s*\d+(?:\[[^\]]+\])?|Error\s+(?:Pre\s+)?SDK\s+Time\s*Out|ABM\s+[^\r\n]+)') {
                        $realErrLabel = $matches[1].Trim()
                    } elseif ($em.Length -gt 0) {
                        $realErrLabel = if ($em.Length -gt 48) { $em.Substring(0, 48) + "..." } else { $em }
                    }
                }
                if ($glScan -match 'AUTO_RETRY_ERROR_DIALOG\|(\d+)') {
                    $rv = [int]$matches[1]
                    if ($rv -gt $luaAutoRetries) { $luaAutoRetries = $rv }
                }
                if ($glScan -match 'StateTapToStart|FocusGainStateTapToStart|StateEnterGame|NetMessageMgr:OnConnectToServer|GameLoadingMgr:StartNextStep|"E"\s*:\s*"AutoFog') {
                    $luaAutoRetries = 0
                }
            }
            for ($gi = $gTail.Count - 1; $gi -ge 0; $gi--) {
                $gl = $gTail[$gi]
                if ($gl -match 'StateShowErrorDialog:OnFocusLost|ZIGP_AUTO_ACCEPT_DLC|AUTO_RETRY_ERROR_DIALOG|CallForRestartGame|StateGetStartUrl:OnFocusGain|StatePreUrl:OnFocusGain|resultpre:|in focus gain of StatePreSdk|StartHelper:PreloadUI|StateWaitingSDK|StateChooseGameMode|WebLoginPanel|sdk_login_start|StateCheckDLCFile|StateDownLoadDLCFile|StateDoLoadDLCFile|StateCheckServerFileList|StateDownLoadServerFileList|StateCheckLocalFiles|StateDownloadDiffCombineInfo|StateStartDownLoadFile|StateDoingDownLoadFile|StateDownLoadHackFile|StateTapToStart|FocusGainStateTapToStart|StateEnterGame|NetMessageMgr:OnConnectToServer|GameLoadingMgr:StartNextStep|"E"\s*:\s*"AutoFog') {
                    break
                }
                if ($gl -match 'StateShowErrorDialog:OnFocusGain|StateShowErrorDialog:WaitingRetry|errororororororo') {
                    $inErrDlg = $true
                    break
                }
                if ($gl -match 'PopupDisconnect_moveout|OnRestartGameClick|AUTO_RECONNECT_DISC') {
                    break
                }
                if ($gl -match 'PopupDisconnect_movein|PopupDisconnect\.lua.*SetErrorCode') {
                    $inPopDisc = $true
                    break
                }
            }
            $errCodeDisp = if ($realErrLabel) { $realErrLabel } else { "Error 2[-1]" }
            $needProxyFailover = ($luaAutoRetries -ge 4)
            if ($inErrDlg -or $needProxyFailover) {
                $errKey = "ERR2_$accName"
                $lastErrTap = if ($script:TapToStartClickState.ContainsKey($errKey)) { $script:TapToStartClickState[$errKey] } else { [DateTime]::MinValue }
                if (($nowUtc - $lastErrTap).TotalSeconds -ge 4.5) {
                    $script:TapToStartClickState[$errKey] = $nowUtc
                    $hits = $(if ($script:Err2HitCountByBox.ContainsKey($accName)) { [int]$script:Err2HitCountByBox[$accName] } else { 0 }) + 1
                    if ($luaAutoRetries -gt $hits) { $hits = $luaAutoRetries }
                    $script:Err2HitCountByBox[$accName] = $hits
                    $script:BoxNetErrorAlert[$accName] = @{
                        Code  = $errCodeDisp
                        Hits  = $hits
                        AtUtc = $nowUtc
                    }

                    $handledByProxySwap = $false
                    if (($hits -ge 4 -or $needProxyFailover) -and (Get-Command Switch-BoxToHealthySpareProxy -ErrorAction SilentlyContinue)) {
                        # Throttle ProxiFyre restarts to at most once every 15s (never deadlock up to #26/4 on sibling launches!)
                        $recentPfSwap = ($script:LastProxiFyreSwapUtc -and (($nowUtc - [DateTime]$script:LastProxiFyreSwapUtc).TotalSeconds -lt 15))
                        if (-not $recentPfSwap) {
                            $script:LastProxiFyreSwapUtc = $nowUtc
                            $script:Err2HitCountByBox[$accName] = 0
                            $metaCur = Get-AccountMeta
                            $enCur = Ensure-AccountMetaEntry $metaCur $accName
                            if ($enCur.Proxy) {
                                $oldPxDisp = (Parse-BoxProxySpec $enCur.Proxy).DisplayShort
                                $swRes = Switch-BoxToHealthySpareProxy $accName "$errCodeDisp x4"
                                if ($swRes -and $swRes.Swapped) {
                                    Write-AppLog $accName ((U "\u26a0 Proxy [") + $oldPxDisp + (U "] b\u1ecb k\u1eb9t ") + $errCodeDisp + (U " li\u00ean t\u1ee5c -> \u0110\u00e3 t\u1ef1 \u0111\u1ed5i sang Proxy d\u1ef1 ph\u00f2ng [") + $swRes.DisplayShort + (U "] & kh\u1edfi \u0111\u1ed9ng l\u1ea1i Box!"))
                                } else {
                                    if (-not $script:DisabledProxyBoxes) { $script:DisabledProxyBoxes = @{} }
                                    if (-not $script:DisabledProxyBoxes.ContainsKey($accName)) { $script:DisabledProxyBoxes[$accName] = [DateTime]::UtcNow }
                                    if (-not $script:DisabledProxyRawByBox) { $script:DisabledProxyRawByBox = @{} }
                                    $script:DisabledProxyRawByBox[$accName] = [string]$enCur.Proxy
                                    Write-AppLog $accName ((U "\u26a0 Proxy [") + $oldPxDisp + (U "] b\u1ecb k\u1eb9t ") + $errCodeDisp + (U " li\u00ean t\u1ee5c -> T\u1ea1m t\u00e1ch Proxy cho Box n\u00e0y & kh\u1edfi \u0111\u1ed9ng l\u1ea1i!"))
                                }
                                try { Stop-SingleAccountBox $accName $true } catch {}
                                $handledByProxySwap = $true
                            }
                        }
                    }

                    if ((-not $handledByProxySwap) -and $inErrDlg) {
                        [void][RoKWin32]::ClickNormalizedClientPoint($hwnd, 0.50, 0.57)
                        Write-AppLog $accName ((U "[T\u1ef1 K\u1ebft N\u1ed1i L\u1ea1i] Ph\u00e1t hi\u1ec7n h\u1ed9p tho\u1ea1i m\u1ea1ng ") + $errCodeDisp + (U " (L\u1ea7n #") + "$hits/4) -> " + (U "\u0110\u00e3 t\u1ef1 k\u1ebft n\u1ed1i l\u1ea1i."))
                    }
                }
            }
            else {
                if ($script:Err2HitCountByBox.ContainsKey($accName) -and $script:Err2HitCountByBox[$accName] -gt 0) {
                    $script:Err2HitCountByBox[$accName] = 0
                }
                if ((-not $inPopDisc) -and $script:BoxNetErrorAlert.ContainsKey($accName)) {
                    [void]$script:BoxNetErrorAlert.Remove($accName)
                }
                if ($inPopDisc) {
                    $script:BoxNetErrorAlert[$accName] = @{
                        Code  = (U "M\u1ea5t k\u1ebft n\u1ed1i")
                        Hits  = 1
                        AtUtc = $nowUtc
                    }
                    $pdKey = "PDISC_$accName"
                    $lastPdTap = if ($script:TapToStartClickState.ContainsKey($pdKey)) { $script:TapToStartClickState[$pdKey] } else { [DateTime]::MinValue }
                    if (($nowUtc - $lastPdTap).TotalSeconds -ge 4.5) {
                        $script:TapToStartClickState[$pdKey] = $nowUtc
                        [void][RoKWin32]::ClickNormalizedClientPoint($hwnd, 0.50, 0.64)
                        Write-AppLog $accName (U "[T\u1ef1 K\u1ebft N\u1ed1i L\u1ea1i] Ph\u00e1t hi\u1ec7n NETWORK DISCONNECTED -> \u0110\u00e3 t\u1ef1 b\u1ea5m [CONFIRM] k\u1ebft n\u1ed1i l\u1ea1i.")
                    }
                }
            }
        }
        catch {}
    }
}

function Invoke-AutoTutorialStepForBox([string]$accName) {
    if (-not $accName) { return }
    if ((Get-Command Test-IsBoxPureManualMode -ErrorAction SilentlyContinue) -and (Test-IsBoxPureManualMode $accName)) {
        if ((Get-Command Test-IsBoxPureLoginOnlyMode -ErrorAction SilentlyContinue) -and (Test-IsBoxPureLoginOnlyMode $accName)) {
            $authSt = $null
            if (Get-Command Get-BoxAuthLifecycleState -ErrorAction SilentlyContinue) {
                try { $authSt = Get-BoxAuthLifecycleState $accName } catch {}
            }
            $enteredGame = $false
            if (Get-Command Get-LiveSessionBoxTelemetry -ErrorAction SilentlyContinue) {
                try {
                    $hasLaunchUtc = ($script:BoxLastLaunchUtc -and $script:BoxLastLaunchUtc.ContainsKey($accName))
                    $refUtc = if ($hasLaunchUtc) { [DateTime]$script:BoxLastLaunchUtc[$accName] } else { [DateTime]::UtcNow.AddMinutes(-30) }
                    $wasAlready = (-not $hasLaunchUtc)
                    $tel = Get-LiveSessionBoxTelemetry $accName $refUtc $wasAlready
                    if ($tel -and $tel.EnteredGame) { $enteredGame = $true }
                } catch {}
            }
            $loginSettled = $enteredGame -or ($null -ne $authSt -and (
                $authSt.IsFailed -or
                ($authSt.IsLoginDone -and (-not $authSt.IsGuest) -and $authSt.HasToken)
            ))
            if ($loginSettled) {
                if (Get-Command Set-BoxPureLoginOnlyFlag -ErrorAction SilentlyContinue) {
                    Set-BoxPureLoginOnlyFlag $accName $false
                }
                return
            }
            Invoke-AutoAcceptSdkEulaForBox $accName
        }
        return
    }
    Invoke-AutoAcceptSdkEulaForBox $accName
    if (-not $script:AutoTutSyncedByBox) { $script:AutoTutSyncedByBox = @{} }
    if (-not $script:AutoTutSyncedByBox.ContainsKey($accName)) {
        [void](Enable-BoxDirectAutoTutorialSave $accName)
        $script:AutoTutSyncedByBox[$accName] = $true
    }

    # Clean up any legacy reroll request files so existing Guest characters are never wiped automatically
    try {
        $boxSaveDir = Join-Path $AccountsRoot "$accName\save"
        $rerollReqPath = Join-Path $boxSaveDir "autoserver_reroll.req"
        if (Test-Path $rerollReqPath) {
            Remove-Item -LiteralPath $rerollReqPath -Force -ErrorAction SilentlyContinue
        }
        $rerollCntFile = Join-Path $ConfigRoot ("reroll_cnt_" + $accName + ".txt")
        if (Test-Path $rerollCntFile) {
            Remove-Item -LiteralPath $rerollCntFile -Force -ErrorAction SilentlyContinue
        }
    }
    catch {}
    $sv = Get-BoxScoutSaveState $accName
    if (-not $script:TutBoxState.ContainsKey($accName)) {
        $script:TutBoxState[$accName] = @{
            LastSkipCnt = $sv.TutSkipCnt
            TotalSkips  = $sv.TutSkipCnt
        }
        return
    }
    $tst = $script:TutBoxState[$accName]
    if ($sv.TutSkipCnt -lt $tst.LastSkipCnt) { $tst.LastSkipCnt = 0 }
    if ($sv.TutSkipCnt -gt $tst.LastSkipCnt) {
        $delta = $sv.TutSkipCnt - $tst.LastSkipCnt
        $tst.TotalSkips += $delta
        $tst.LastSkipCnt = $sv.TutSkipCnt
        $descT = if ($sv.LastTutDesc -ne "") { $sv.LastTutDesc } else { U "\u0110\u00e3 b\u1ecf qua h\u01b0\u1edbng d\u1eabn g\u00e2y k\u1eb9t" }
        Write-AppLog $accName ((U "[Ch\u1ed1ng K\u1eb9t H\u01b0\u1edbng D\u1eabn] ") + $descT)
    }
}

function Get-BuildConfigSummaryText {
    $sideEn = if ($null -ne $script:BuildConfig.EnableSideBuildings) { [bool]$script:BuildConfig.EnableSideBuildings } else { $true }
    $activeList = @()
    if ($script:BuildingCatalog -and $script:BuildConfig -and $script:BuildConfig.Targets) {
        foreach ($b in $script:BuildingCatalog) {
            $k = [string]$b.Key
            if ((-not $sideEn) -and ($k -ne "TownCenter")) { continue }
            $v = if ($script:BuildConfig.Targets.ContainsKey($k)) { [int]$script:BuildConfig.Targets[$k] } else { 0 }
            if ($v -gt 0) {
                $activeList += ($b.Name + ":" + $v)
            }
        }
    }
    $opts = @()
    if ($activeList.Count -eq 0) {
        if (-not $script:BuildConfig.AutoFullNew) {
            $opts += (U "Ch\u01b0a \u0111\u1eb7t m\u1ee5c ti\u00eau")
        }
    } elseif ($activeList.Count -le 2) {
        $opts += ($activeList -join ", ")
    } else {
        $opts += ($activeList[0] + ", " + $activeList[1] + " (+" + ($activeList.Count - 2) + (U " CT)"))
    }
    $opts += (U "Th\u1ee3 1: Nh\u00e0 Ch\u00ednh & \u0110K")
    $hireGemOn = if ($null -ne $script:BuildConfig.AutoHireBuilder2Gem) { [bool]$script:BuildConfig.AutoHireBuilder2Gem } else { $true }
    if ($hireGemOn) {
        $opts += (U "Th\u1ee3 2: Th\u1ebb/150 Ruby -> \u0110K & CT ch\u1ecdn")
    } else {
        $opts += (U "Th\u1ee3 2: Ch\u1ec9 Th\u1ebb -> \u0110K & CT ch\u1ecdn")
    }
    $autoRssOn = if ($null -ne $script:BuildConfig.AutoUseRss) { [bool]$script:BuildConfig.AutoUseRss } else { $true }
    if ($autoRssOn) { $opts += (U "Th\u00eam RSS thi\u1ebfu") }
    if ($script:BuildConfig.AutoSpeedup) {
        $hp = if ($null -ne $script:BuildConfig.SpeedupHelpGate -and (-not [bool]$script:BuildConfig.SpeedupHelpGate)) { 0 } elseif ($null -ne $script:BuildConfig.SpeedupHelpPct) { [int]$script:BuildConfig.SpeedupHelpPct } else { 100 }
        $opts += ((U "+TT X\u00e2y(Help>=$hp%)") + ($(if ($script:BuildConfig.SpeedupUniversal) { U "(+Chung)" } else { "" })))
    }
    return ($opts -join " | ")
}

function Format-BuildStatusSummary($sv) {
    if (-not $sv) { return "--" }
    if ($sv.BuildChLv -le 0) {
        if ($sv.BuildFocusName) {
            return ("[" + $sv.BuildStatus + "] " + $sv.BuildFocusName)
        }
        return "--"
    }
    $fName = if ($sv.BuildFocusName) { $sv.BuildFocusName } else { U "Nh\u00e0 Ch\u00ednh" }
    if ($sv.BuildTargetLv -gt $sv.BuildChLv) {
        $nextCh = [int]$sv.BuildChLv + 1
        $chTag  = if ([int]$sv.BuildTargetLv -gt $nextCh) {
            "CH Lv$($sv.BuildChLv)->Lv$nextCh (" + (U "\u0110\u00edch") + " Lv$($sv.BuildTargetLv))"
        } else {
            "CH Lv$($sv.BuildChLv)->Lv$nextCh"
        }
    } elseif ($sv.BuildTargetLv -gt 0) {
        $chTag = "CH Lv$($sv.BuildChLv) (" + (U "\u0110\u1ea1t") + " Lv$($sv.BuildTargetLv))"
    } else {
        $chTag = "CH Lv$($sv.BuildChLv)"
    }
    $fromL = if ($null -ne $sv.BuildFromLv -and [int]$sv.BuildFromLv -ge 0) { [int]$sv.BuildFromLv } else { [Math]::Max(0, [int]$sv.BuildFocusLv - 1) }
    $toL   = [int]$sv.BuildFocusLv
    $lvStep = if ($fromL -eq 0 -and $toL -eq 1) {
        "Lv0->Lv1 (" + (U "X\u00e2y m\u1edbi") + ")"
    } elseif ($toL -gt $fromL) {
        "Lv$fromL->Lv$toL"
    } else {
        "Lv$toL"
    }
    $upgVerb = if ($fromL -eq 0 -and $toL -eq 1) { U "\u0110ang x\u00e2y m\u1edbi " } else { U "\u0110ang n\u00e2ng " }
    $remStr = if ($sv.BuildMinRemSec -gt 0) {
        " - " + (U "C\u00f2n ") + [TimeSpan]::FromSeconds([int]$sv.BuildMinRemSec).ToString("hh\:mm\:ss")
    } else { "" }
    $stDesc = switch ($sv.BuildStatus) {
        "UNVEIL"        { (U "\u0110ang m\u1edf b\u0103ng kh\u00e1nh th\u00e0nh ") + $fName + " (Lv1)" }
        "UPGRADING"     { $upgVerb + $fName + ": " + $lvStep + $remStr }
        "DONE"          { (U "\u0110\u00e3 ho\u00e0n t\u1ea5t x\u00e2y & n\u00e2ng m\u1ee5c ti\u00eau (") + $chTag + ")" }
        "NO_RSS"        { (U "Thi\u1ebfu t\u00e0i nguy\u00ean: ") + $fName + " (" + $lvStep + ")" }
        "NO_ITEM"       { (U "Thi\u1ebfu v\u1eadt ph\u1ea9m: ") + $fName + " (" + $lvStep + ")" }
        "NO_QUEUE_TIME" { (U "H\u1ebft h\u1ea1n cu\u1ed9n Th\u1ee3 #2: ") + $fName + " (" + $lvStep + ")" }
        "NO_SPACE"      { (U "Thi\u1ebfu \u00f4 \u0111\u1ea5t x\u00e2y ") + $fName }
        "WAIT_PRE"      { (U "Ch\u1edd c\u00f4ng tr\u00ecnh \u0110K: ") + $fName + " (" + $lvStep + ")" }
        "WAIT_NEW"      { (U "Ch\u1edd x\u00e2y m\u1edbi: ") + $fName + " (Lv0->Lv1)" }
        "WAIT_UPG"      { (U "Ch\u1edd n\u00e2ng xong: ") + $fName + " (" + $lvStep + ")" + $remStr }
        default         { (U "S\u1eb5n s\u00e0ng (") + $chTag + ")" }
    }
    return ($chTag + " | " + (U "Th\u1ee3 ") + "$($sv.BuildBusyQueues)/$($sv.BuildTotalQueues) | " + $stDesc)
}

function Invoke-AutoBuildStepForBox([string]$accName, [bool]$forceImmediate = $false) {
    if ((Get-Command Test-IsBoxPureManualMode -ErrorAction SilentlyContinue) -and (Test-IsBoxPureManualMode $accName)) { return }
    $running = Get-RunningAccountProcesses
    if (-not $running.ContainsKey($accName)) {
        if ($forceImmediate) {
            Write-AppLog $accName (U "[Auto X\u00e2y] Box ch\u01b0a m\u1edf Game. H\u00e3y b\u1ea5m [\u25b6 B\u1eaft \u0111\u1ea7u Ch\u1ea1y] tr\u01b0\u1edbc!")
        }
        return
    }

    [void](Enable-BoxDirectAutoBuildSave $accName)
    $sv = Get-BoxScoutSaveState $accName

    if (-not $script:BuildBoxState.ContainsKey($accName)) {
        $script:BuildBoxState[$accName] = @{
            LastActionCnt  = $sv.BuildActionCnt
            LastSpdCnt     = $sv.SpdBuildCnt
            LastStatusKey  = ""
            TotalBuildActs = $sv.BuildActionCnt
            LastErrMsg     = ""
            LastQDetail    = ""
            AnnouncedBuild = $false
        }
    }
    $bst = $script:BuildBoxState[$accName]

    if ($sv.BuildActionCnt -lt $bst.LastActionCnt) { $bst.LastActionCnt = 0 }
    if ($sv.SpdBuildCnt    -lt $bst.LastSpdCnt)    { $bst.LastSpdCnt    = 0 }

    $cfgSum = Get-BuildConfigSummaryText
    if ($forceImmediate -or (-not $bst.AnnouncedBuild)) {
        $bst.AnnouncedBuild = $true
        $stTxt = if ($sv.BuildChLv -gt 0) { " | " + (Format-BuildStatusSummary $sv) } else { U " | \u0110ang ki\u1ec3m tra c\u00f4ng tr\u00ecnh Th\u00e0nh & h\u00e0ng \u0111\u1ee3i Th\u1ee3 x\u00e2y..." }
        $gemModeTxt = if ($null -eq $script:BuildConfig.AutoHireBuilder2Gem -or $script:BuildConfig.AutoHireBuilder2Gem) {
            U "] Ch\u1ea1y ng\u1ea7m 100% (T\u1ef1 m\u1edf/gia h\u1ea1n Th\u1ee3 2: Th\u1ebb -> 150 Ruby)"
        } else {
            U "] Ch\u1ea1y ng\u1ea7m 100% (0 t\u1ed1n Gem)"
        }
        Write-AppLog $accName ((U "[Auto X\u00e2y] [") + $cfgSum + $gemModeTxt + $stTxt)
    }

    if ($sv.BuildActionCnt -gt $bst.LastActionCnt) {
        $delta = $sv.BuildActionCnt - $bst.LastActionCnt
        $bst.TotalBuildActs += $delta
        $bst.LastActionCnt   = $sv.BuildActionCnt
        $descB = if ($sv.LastBuildDesc -ne "") { $sv.LastBuildDesc } else { Format-BuildStatusSummary $sv }
        Write-AppLog $accName ((U "[Auto X\u00e2y] \u0110\u00e3 th\u1ef1c hi\u1ec7n (#") + $bst.TotalBuildActs + "): " + $descB)
    }

    if ($sv.SpdBuildCnt -gt $bst.LastSpdCnt) {
        $bst.LastSpdCnt = $sv.SpdBuildCnt
        if ($sv.LastSpdBuildDesc) {
            Write-AppLog $accName ((U "[Auto X\u00e2y] ") + $sv.LastSpdBuildDesc)
        }
    }

    if ($sv.BuildLastErr -and $sv.BuildLastErr -ne $bst.LastErrMsg) {
        $bst.LastErrMsg = $sv.BuildLastErr
        Write-AppLog $accName ((U "[Auto X\u00e2y] L\u1ed7i Lua ng\u1ea7m: ") + $sv.BuildLastErr)
    }

    if ($sv.BuildQueueDetail -and $sv.BuildQueueDetail -ne $bst.LastQDetail) {
        $bst.LastQDetail = $sv.BuildQueueDetail
        Write-AppLog $accName ((U "[Auto X\u00e2y] T\u00ecnh tr\u1ea1ng th\u1ee3: ") + $sv.BuildQueueDetail)
    }

    $curKey = "$($sv.BuildStatus)|$($sv.BuildFocusName)|$($sv.BuildFocusLv)"
    if ($sv.BuildStatus -in @("UPGRADING", "DONE", "NO_RSS", "NO_ITEM", "NO_QUEUE_TIME", "NO_SPACE", "WAIT_UPG", "WAIT_PRE", "WAIT_NEW") -and $curKey -ne $bst.LastStatusKey) {
        $bst.LastStatusKey = $curKey
        Write-AppLog $accName ((U "[Auto X\u00e2y] Tr\u1ea1ng th\u00e1i: ") + (Format-BuildStatusSummary $sv))
    }
}

$script:ResearchCatalog = @(
    @{ Type = 101; Branch = "ECON"; Name = (U "Khai th\u00e1c \u0111\u00e1"); Note = ""; MaxLv = 1; CampusLv = 1 },
    @{ Type = 102; Branch = "ECON"; Name = (U "Th\u1ee7y l\u1ee3i"); Note = ""; MaxLv = 5; CampusLv = 1 },
    @{ Type = 103; Branch = "ECON"; Name = (U "C\u01b0a tay"); Note = ""; MaxLv = 5; CampusLv = 1 },
    @{ Type = 104; Branch = "ECON"; Name = (U "L\u01b0\u1ee1i h\u00e1i"); Note = ""; MaxLv = 5; CampusLv = 5 },
    @{ Type = 105; Branch = "ECON"; Name = (U "Kh\u1ed1i x\u00e2y"); Note = (U "T\u1ed1c \u0111\u1ed9 X\u00e2y d\u1ef1ng"); MaxLv = 5; CampusLv = 5 },
    @{ Type = 106; Branch = "ECON"; Name = (U "R\u00ecu tay"); Note = ""; MaxLv = 5; CampusLv = 5 },
    @{ Type = 107; Branch = "ECON"; Name = (U "Luy\u1ec7n kim"); Note = (U "M\u1edf \u0111\u00e0o V\u00e0ng"); MaxLv = 1; CampusLv = 10 },
    @{ Type = 108; Branch = "ECON"; Name = (U "C\u00e1i \u0111\u1ee5c"); Note = ""; MaxLv = 5; CampusLv = 10 },
    @{ Type = 109; Branch = "ECON"; Name = (U "Vi\u1ebft l\u00e1ch"); Note = (U "T\u1ed1c \u0111\u1ed9 Nghi\u00ean c\u1ee9u"); MaxLv = 5; CampusLv = 10 },
    @{ Type = 110; Branch = "ECON"; Name = (U "Gia c\u00f4ng kim lo\u1ea1i"); Note = ""; MaxLv = 5; CampusLv = 10 },
    @{ Type = 111; Branch = "ECON"; Name = (U "C\u1ea5u tr\u00fac nhi\u1ec1u l\u1edbp"); Note = ""; MaxLv = 5; CampusLv = 12 },
    @{ Type = 112; Branch = "ECON"; Name = (U "Xe r\u00f9a"); Note = (U "T\u1ea3i tr\u1ecdng & \u0110\u00e0o m\u1ecf"); MaxLv = 5; CampusLv = 12 },
    @{ Type = 113; Branch = "ECON"; Name = (U "Khai th\u00e1c m\u1ecf"); Note = ""; MaxLv = 5; CampusLv = 12 },
    @{ Type = 114; Branch = "ECON"; Name = (U "B\u00e1nh xe"); Note = (U "T\u1ed1c \u0111\u1ed9 H\u00e0nh qu\u00e2n"); MaxLv = 5; CampusLv = 13 },
    @{ Type = 115; Branch = "ECON"; Name = (U "Trang s\u1ee9c"); Note = (U "M\u1edf \u0111\u00e0o Gem"); MaxLv = 1; CampusLv = 16 },
    @{ Type = 116; Branch = "ECON"; Name = (U "C\u00e1i c\u00e0y"); Note = ""; MaxLv = 10; CampusLv = 16 },
    @{ Type = 117; Branch = "ECON"; Name = (U "X\u01b0\u1edfng c\u01b0a"); Note = ""; MaxLv = 10; CampusLv = 16 },
    @{ Type = 118; Branch = "ECON"; Name = (U "Li\u1ec1m"); Note = ""; MaxLv = 10; CampusLv = 17 },
    @{ Type = 119; Branch = "ECON"; Name = (U "L\u01b0\u1ee1i c\u01b0a"); Note = ""; MaxLv = 10; CampusLv = 17 },
    @{ Type = 120; Branch = "ECON"; Name = (U "C\u00f4ng tr\u00ecnh"); Note = (U "X\u00e2y d\u1ef1ng +35%"); MaxLv = 10; CampusLv = 17 },
    @{ Type = 121; Branch = "ECON"; Name = (U "To\u00e1n h\u1ecdc"); Note = (U "Nghi\u00ean c\u1ee9u +15%"); MaxLv = 10; CampusLv = 18 },
    @{ Type = 122; Branch = "ECON"; Name = (U "M\u1ecf \u0111\u00e1 l\u1ed9 thi\u00ean"); Note = ""; MaxLv = 10; CampusLv = 19 },
    @{ Type = 123; Branch = "ECON"; Name = (U "Ti\u1ec1n xu"); Note = ""; MaxLv = 10; CampusLv = 19 },
    @{ Type = 124; Branch = "ECON"; Name = (U "C\u01b0a \u0111\u00e1"); Note = ""; MaxLv = 10; CampusLv = 20 },
    @{ Type = 125; Branch = "ECON"; Name = (U "\u0110\u00e0o tr\u1ee5c"); Note = ""; MaxLv = 10; CampusLv = 20 },
    @{ Type = 126; Branch = "ECON"; Name = (U "M\u00e1y m\u00f3c"); Note = (U "\u0110\u00e0o m\u1ecf +25%"); MaxLv = 10; CampusLv = 20 },
    @{ Type = 127; Branch = "ECON"; Name = (U "V\u1eadn chuy\u1ec3n"); Note = (U "T\u1ea3i tr\u1ecdng +100%"); MaxLv = 10; CampusLv = 20 },
    @{ Type = 128; Branch = "ECON"; Name = (U "C\u1eaft & \u0111\u00e1nh b\u00f3ng"); Note = (U "\u0110\u00e0o Gem"); MaxLv = 10; CampusLv = 20 },
    @{ Type = 201; Branch = "MIL"; Name = (U "K\u1ef7 lu\u1eadt qu\u00e2n s\u1ef1"); Note = ""; MaxLv = 1; CampusLv = 1 },
    @{ Type = 202; Branch = "MIL"; Name = (U "Gia c\u00f4ng s\u1eaft"); Note = ""; MaxLv = 5; CampusLv = 1 },
    @{ Type = 203; Branch = "MIL"; Name = (U "G\u1eafn l\u00f4ng chim"); Note = ""; MaxLv = 5; CampusLv = 1 },
    @{ Type = 204; Branch = "MIL"; Name = (U "C\u01b0\u1ee1i ng\u1ef1a"); Note = ""; MaxLv = 5; CampusLv = 1 },
    @{ Type = 205; Branch = "MIL"; Name = (U "T\u00ean l\u1eeda"); Note = ""; MaxLv = 5; CampusLv = 1 },
    @{ Type = 206; Branch = "MIL"; Name = (U "Ki\u1ebfm s\u0129"); Note = (U "M\u1edf B\u1ed9 binh T2"); MaxLv = 1; CampusLv = 8 },
    @{ Type = 207; Branch = "MIL"; Name = (U "L\u00ednh b\u1eafn cung"); Note = (U "M\u1edf Cung th\u1ee7 T2"); MaxLv = 1; CampusLv = 8 },
    @{ Type = 208; Branch = "MIL"; Name = (U "K\u1ef5 binh h\u1ea1ng nh\u1eb9"); Note = (U "M\u1edf K\u1ef5 binh T2"); MaxLv = 1; CampusLv = 8 },
    @{ Type = 209; Branch = "MIL"; Name = (U "M\u00e1y b\u1eafn cung"); Note = (U "M\u1edf Xe c\u00f4ng T2"); MaxLv = 1; CampusLv = 8 },
    @{ Type = 210; Branch = "MIL"; Name = (U "Theo d\u00f5i"); Note = (U "Trinh s\u00e1t"); MaxLv = 5; CampusLv = 8 },
    @{ Type = 211; Branch = "MIL"; Name = (U "T\u00ecm \u0111\u01b0\u1eddng"); Note = (U "T\u1ed1c \u0111\u1ed9 D\u00f2 s\u01b0\u01a1ng"); MaxLv = 5; CampusLv = 8 },
    @{ Type = 212; Branch = "MIL"; Name = (U "Khi\u00ean s\u1eaft"); Note = ""; MaxLv = 5; CampusLv = 11 },
    @{ Type = 213; Branch = "MIL"; Name = (U "\u00c1o gi\u00e1p da"); Note = ""; MaxLv = 5; CampusLv = 11 },
    @{ Type = 214; Branch = "MIL"; Name = (U "\u00c1o gi\u00e1p v\u1ea3y c\u00e1"); Note = ""; MaxLv = 5; CampusLv = 11 },
    @{ Type = 215; Branch = "MIL"; Name = (U "Tr\u1ee5c xoay c\u1ea3i ti\u1ebfn"); Note = ""; MaxLv = 5; CampusLv = 11 },
    @{ Type = 216; Branch = "MIL"; Name = (U "Th\u01b0\u01a1ng s\u0129"); Note = (U "M\u1edf B\u1ed9 binh T3"); MaxLv = 1; CampusLv = 16 },
    @{ Type = 217; Branch = "MIL"; Name = (U "L\u00ednh b\u1eafn cung h\u1ed7n h\u1ee3p"); Note = (U "M\u1edf Cung th\u1ee7 T3"); MaxLv = 1; CampusLv = 16 },
    @{ Type = 218; Branch = "MIL"; Name = (U "K\u1ef5 binh h\u1ea1ng n\u1eb7ng"); Note = (U "M\u1edf K\u1ef5 binh T3"); MaxLv = 1; CampusLv = 16 },
    @{ Type = 219; Branch = "MIL"; Name = (U "M\u00e1y b\u1eafn \u0111\u00e1"); Note = (U "M\u1edf Xe c\u00f4ng T3"); MaxLv = 1; CampusLv = 16 },
    @{ Type = 220; Branch = "MIL"; Name = (U "Ng\u1ee5y trang"); Note = ""; MaxLv = 5; CampusLv = 16 },
    @{ Type = 221; Branch = "MIL"; Name = (U "Chi\u1ebfn thu\u1eadt tr\u1eadn \u0111\u1ea5u"); Note = ""; MaxLv = 10; CampusLv = 16 },
    @{ Type = 222; Branch = "MIL"; Name = (U "D\u00e0n qu\u00e2n ph\u00f2ng th\u1ee7"); Note = ""; MaxLv = 10; CampusLv = 16 },
    @{ Type = 223; Branch = "MIL"; Name = (U "Th\u1ea3o d\u01b0\u1ee3c"); Note = ""; MaxLv = 10; CampusLv = 16 },
    @{ Type = 224; Branch = "MIL"; Name = (U "B\u1ea3n \u0111\u1ed3"); Note = (U "H\u00e0nh qu\u00e2n"); MaxLv = 5; CampusLv = 16 },
    @{ Type = 225; Branch = "MIL"; Name = (U "Ki\u1ebfm s\u0129 g\u01b0\u01a1m d\u00e0i"); Note = (U "M\u1edf B\u1ed9 binh T4"); MaxLv = 1; CampusLv = 21 },
    @{ Type = 226; Branch = "MIL"; Name = (U "L\u00ednh b\u1eafn n\u1ecf"); Note = (U "M\u1edf Cung th\u1ee7 T4"); MaxLv = 1; CampusLv = 21 },
    @{ Type = 227; Branch = "MIL"; Name = (U "Hi\u1ec7p s\u0129"); Note = (U "M\u1edf K\u1ef5 binh T4"); MaxLv = 1; CampusLv = 21 },
    @{ Type = 228; Branch = "MIL"; Name = (U "M\u00e1y b\u1eafn t\u00ean"); Note = (U "M\u1edf Xe c\u00f4ng T4"); MaxLv = 1; CampusLv = 21 },
    @{ Type = 229; Branch = "MIL"; Name = (U "Th\u00e9p Wootz"); Note = ""; MaxLv = 10; CampusLv = 23 },
    @{ Type = 230; Branch = "MIL"; Name = (U "T\u00ean Bodkin"); Note = ""; MaxLv = 10; CampusLv = 23 },
    @{ Type = 231; Branch = "MIL"; Name = (U "B\u00e0n \u0111\u1ea1p"); Note = ""; MaxLv = 10; CampusLv = 23 },
    @{ Type = 232; Branch = "MIL"; Name = (U "\u0110\u1ea1n \u0111\u1ea1o"); Note = ""; MaxLv = 10; CampusLv = 23 },
    @{ Type = 233; Branch = "MIL"; Name = (U "Khi\u00ean Scutum"); Note = ""; MaxLv = 10; CampusLv = 23 },
    @{ Type = 234; Branch = "MIL"; Name = (U "Khi\u00ean Pavise"); Note = ""; MaxLv = 10; CampusLv = 23 },
    @{ Type = 235; Branch = "MIL"; Name = (U "\u00c1o gi\u00e1p kim lo\u1ea1i"); Note = ""; MaxLv = 10; CampusLv = 23 },
    @{ Type = 236; Branch = "MIL"; Name = (U "Khung n\u1eb7ng"); Note = ""; MaxLv = 10; CampusLv = 23 },
    @{ Type = 237; Branch = "MIL"; Name = (U "Qu\u00e2n \u0111o\u00e0n y t\u1ebf"); Note = ""; MaxLv = 10; CampusLv = 23 },
    @{ Type = 238; Branch = "MIL"; Name = (U "V\u0169 trang h\u1ed7n h\u1ee3p"); Note = ""; MaxLv = 10; CampusLv = 23 },
    @{ Type = 239; Branch = "MIL"; Name = (U "C\u1eafm tr\u1ea1i"); Note = ""; MaxLv = 10; CampusLv = 23 },
    @{ Type = 240; Branch = "MIL"; Name = (U "L\u00ednh g\u00e1c ho\u00e0ng gia"); Note = (U "M\u1edf B\u1ed9 binh T5"); MaxLv = 1; CampusLv = 25 },
    @{ Type = 241; Branch = "MIL"; Name = (U "L\u00ednh b\u1eafn n\u1ecf ho\u00e0ng gia"); Note = (U "M\u1edf Cung th\u1ee7 T5"); MaxLv = 1; CampusLv = 25 },
    @{ Type = 242; Branch = "MIL"; Name = (U "Hi\u1ec7p s\u0129 ho\u00e0ng gia"); Note = (U "M\u1edf K\u1ef5 binh T5"); MaxLv = 1; CampusLv = 25 },
    @{ Type = 243; Branch = "MIL"; Name = (U "M\u00e1y b\u1eafn \u0111\u00e1 bao v\u00e2y"); Note = (U "M\u1edf Xe c\u00f4ng T5"); MaxLv = 1; CampusLv = 25 }
)

$script:ResearchByType = @{}
foreach ($rc in $script:ResearchCatalog) {
    $script:ResearchByType[[int]$rc.Type] = $rc
}

$script:ResearchConfigFile = Join-Path $ConfigRoot "research_config.json"
$script:ResearchConfig = @{
    AutoPreTech      = $true
    SkipBlocked      = $true
    AutoHelp         = $true
    AutoSpeedup      = $false
    SpeedupUniversal = $false
    Schedule         = @()
}
$script:ResearchBoxState = @{}

function Load-ResearchConfigFromDisk {
    if (-not (Test-Path $script:ResearchConfigFile)) { return }
    try {
        $raw = [System.IO.File]::ReadAllText($script:ResearchConfigFile, [System.Text.Encoding]::UTF8)
        $obj = $raw | ConvertFrom-Json
        if ($null -eq $obj) { return }
        if ($null -ne $obj.AutoPreTech)      { $script:ResearchConfig.AutoPreTech      = [bool]$obj.AutoPreTech }
        if ($null -ne $obj.SkipBlocked)      { $script:ResearchConfig.SkipBlocked      = [bool]$obj.SkipBlocked }
        if ($null -ne $obj.AutoHelp)         { $script:ResearchConfig.AutoHelp         = [bool]$obj.AutoHelp }
        if ($null -ne $obj.AutoSpeedup)      { $script:ResearchConfig.AutoSpeedup      = [bool]$obj.AutoSpeedup }
        if ($null -ne $obj.SpeedupUniversal) { $script:ResearchConfig.SpeedupUniversal = [bool]$obj.SpeedupUniversal }
        if ($null -ne $obj.Schedule) {
            $loaded = @()
            foreach ($s in @($obj.Schedule)) {
                if ($null -eq $s) { continue }
                $tt = 0; $tl = 0
                try { $tt = [int]$s.Type }     catch { $tt = 0 }
                try { $tl = [int]$s.TargetLv } catch { $tl = 0 }
                if ($tt -gt 0 -and $tl -gt 0 -and $script:ResearchByType.ContainsKey($tt)) {
                    $mx = [int]$script:ResearchByType[$tt].MaxLv
                    if ($tl -gt $mx) { $tl = $mx }
                    $loaded += @{ Type = $tt; TargetLv = $tl }
                }
            }
            $script:ResearchConfig.Schedule = $loaded
        }
    } catch {}
}

function Save-ResearchConfigToDisk {
    try {
        $dir = Split-Path -Parent $script:ResearchConfigFile
        if (-not (Test-Path $dir)) { [void](New-Item -ItemType Directory -Path $dir -Force) }
        $schedOut = @()
        foreach ($s in @($script:ResearchConfig.Schedule)) {
            if ($null -eq $s) { continue }
            $tt = [int]$s.Type
            $tl = [int]$s.TargetLv
            if ($tt -gt 0 -and $tl -gt 0 -and $script:ResearchByType.ContainsKey($tt)) {
                $mx = [int]$script:ResearchByType[$tt].MaxLv
                if ($tl -gt $mx) { $tl = $mx }
                $schedOut += ([ordered]@{ Type = $tt; TargetLv = $tl })
            }
        }
        $payload = [ordered]@{
            AutoPreTech      = [bool]$script:ResearchConfig.AutoPreTech
            SkipBlocked      = [bool]$script:ResearchConfig.SkipBlocked
            AutoHelp         = [bool]$script:ResearchConfig.AutoHelp
            AutoSpeedup      = [bool]$script:ResearchConfig.AutoSpeedup
            SpeedupUniversal = [bool]$script:ResearchConfig.SpeedupUniversal
            Schedule         = $schedOut
        }
        $json = $payload | ConvertTo-Json -Depth 5
        [System.IO.File]::WriteAllText($script:ResearchConfigFile, $json, (New-Object System.Text.UTF8Encoding($false)))
    } catch {}
}

Load-ResearchConfigFromDisk

function Get-ResearchConfigSummaryText {
    $sched = @($script:ResearchConfig.Schedule)
    if ($sched.Count -le 0) {
        return (U "Ch\u01b0a \u0111\u1eb7t l\u1ecbch tr\u00ecnh nghi\u00ean c\u1ee9u")
    }
    $preview = @()
    $take = [Math]::Min(2, $sched.Count)
    for ($i = 0; $i -lt $take; $i++) {
        $tt = [int]$sched[$i].Type
        $tl = [int]$sched[$i].TargetLv
        $nm = if ($script:ResearchByType.ContainsKey($tt)) { $script:ResearchByType[$tt].Name } else { "Tech#$tt" }
        $preview += ($nm + " Lv" + $tl)
    }
    $head = ($preview -join " -> ")
    if ($sched.Count -gt 2) {
        $head += " (+" + ($sched.Count - 2) + (U " b\u01b0\u1edbc)")
    }
    $opts = @($head)
    if ($script:ResearchConfig.AutoPreTech) { $opts += (U "T\u1ef1 NC \u0110K") }
    if ($script:ResearchConfig.SkipBlocked) { $opts += (U "Nh\u1ea3y m\u1ee5c ngh\u1ebdn") } else { $opts += (U "\u0110\u00fang th\u1ee9 t\u1ef1") }
    if ($script:ResearchConfig.AutoSpeedup) {
        $opts += ((U "+T\u0103ng t\u1ed1c NC") + ($(if ($script:ResearchConfig.SpeedupUniversal) { U "(+Chung)" } else { "" })))
    }
    return ($opts -join " | ")
}

function Format-ResearchStatusSummary($sv) {
    if (-not $sv -or ($sv.TechCampusLv -le 0 -and (-not $sv.TechStatus))) { return "--" }
    $camTag  = if ($sv.TechCampusLv -gt 0) { (U "HV Lv") + $sv.TechCampusLv } else { U "Ch\u01b0a x\u00e2y HV" }
    $planTag = if ($sv.TechTotalPlan -gt 0) { (U "L\u1ecbch ") + "$($sv.TechDoneCnt)/$($sv.TechTotalPlan)" } else { "" }
    $fName   = if ($sv.TechFocusName) { $sv.TechFocusName } else { U "C\u00f4ng ngh\u1ec7" }
    $fromL   = if ($null -ne $sv.TechFromLv -and [int]$sv.TechFromLv -ge 0) { [int]$sv.TechFromLv } else { [Math]::Max(0, [int]$sv.TechFocusLv - 1) }
    $toL     = [int]$sv.TechFocusLv
    $lvStep  = if ($toL -gt $fromL) { "Lv$fromL->Lv$toL" } else { "Lv$toL" }
    $remStr  = if ($sv.TechMinRemSec -gt 0) {
        " - " + (U "C\u00f2n ") + [TimeSpan]::FromSeconds([int]$sv.TechMinRemSec).ToString("hh\:mm\:ss")
    } else { "" }

    $stDesc = switch ($sv.TechStatus) {
        "NO_CAMPUS"     { U "Ch\u01b0a x\u00e2y H\u1ecdc vi\u1ec7n (C\u1ea7n CH Lv4)" }
        "CAMPUS_UPG"    { (U "\u0110ang n\u00e2ng H\u1ecdc vi\u1ec7n (") + $lvStep + $remStr + ")" }
        "COLLECT"       { (U "\u0110ang nh\u1eadn nghi\u00ean c\u1ee9u xong: ") + $fName + " (Lv$toL)" }
        "RESEARCHING"   { (U "\u0110ang nghi\u00ean c\u1ee9u ") + $fName + ": " + $lvStep + $remStr }
        "WAIT_CAMPUS"   { (U "Ch\u1edd H\u1ecdc vi\u1ec7n Lv") + $sv.TechExtraLv + ": " + $fName + " (" + $lvStep + ")" }
        "NO_RSS"        { (U "Thi\u1ebfu t\u00e0i nguy\u00ean: ") + $fName + " (" + $lvStep + ")" }
        "WAIT_PRE"      { (U "Ch\u1edd c\u00f4ng ngh\u1ec7 \u0110K: ") + $fName + " (" + $lvStep + ")" }
        "WAIT_RESEARCH" { (U "Ch\u1edd ho\u00e0n t\u1ea5t: ") + $fName + " (" + $lvStep + ")" + $remStr }
        "DONE"          { U "\u0110\u00e3 ho\u00e0n t\u1ea5t to\u00e0n b\u1ed9 l\u1ecbch tr\u00ecnh nghi\u00ean c\u1ee9u!" }
        default         { U "S\u1eb5n s\u00e0ng nghi\u00ean c\u1ee9u theo l\u1ecbch" }
    }
    $prefix = if ($planTag) { "$camTag | $planTag | " } else { "$camTag | " }
    return ($prefix + $stDesc)
}

function Invoke-AutoResearchStepForBox([string]$accName, [bool]$forceImmediate = $false) {
    if ((Get-Command Test-IsBoxPureManualMode -ErrorAction SilentlyContinue) -and (Test-IsBoxPureManualMode $accName)) { return }
    $running = Get-RunningAccountProcesses
    if (-not $running.ContainsKey($accName)) {
        if ($forceImmediate) {
            Write-AppLog $accName (U "[Nghi\u00ean C\u1ee9u Theo L\u1ecbch] Box ch\u01b0a m\u1edf Game. H\u00e3y b\u1ea5m [\u25b6 B\u1eaft \u0111\u1ea7u Ch\u1ea1y] tr\u01b0\u1edbc!")
        }
        return
    }

    [void](Enable-BoxDirectAutoResearchSave $accName)
    $sv = Get-BoxScoutSaveState $accName

    if (-not $script:ResearchBoxState.ContainsKey($accName)) {
        $script:ResearchBoxState[$accName] = @{
            LastActionCnt     = $sv.TechActionCnt
            LastSpdCnt        = $sv.SpdTechCnt
            LastStatusKey     = ""
            TotalResearchActs = $sv.TechActionCnt
            AnnouncedResearch = $false
        }
    }
    $rst = $script:ResearchBoxState[$accName]

    if ($sv.TechActionCnt -lt $rst.LastActionCnt) { $rst.LastActionCnt = 0 }
    if ($sv.SpdTechCnt    -lt $rst.LastSpdCnt)    { $rst.LastSpdCnt    = 0 }

    $cfgSum = Get-ResearchConfigSummaryText
    if ($forceImmediate -or (-not $rst.AnnouncedResearch)) {
        $rst.AnnouncedResearch = $true
        $stTxt = if ($sv.TechCampusLv -gt 0 -or $sv.TechStatus) { " | " + (Format-ResearchStatusSummary $sv) } else { U " | \u0110ang ki\u1ec3m tra H\u1ecdc vi\u1ec7n & l\u1ecbch tr\u00ecnh..." }
        Write-AppLog $accName ((U "[Nghi\u00ean C\u1ee9u Theo L\u1ecbch] [") + $cfgSum + (U "] Ch\u1ea1y ng\u1ea7m 100% (0 t\u1ed1n Gem)") + $stTxt)
    }

    if ($sv.TechActionCnt -gt $rst.LastActionCnt) {
        $delta = $sv.TechActionCnt - $rst.LastActionCnt
        $rst.TotalResearchActs += $delta
        $rst.LastActionCnt      = $sv.TechActionCnt
        $descR = if ($sv.LastTechDesc -ne "") { $sv.LastTechDesc } else { Format-ResearchStatusSummary $sv }
        Write-AppLog $accName ((U "[Nghi\u00ean C\u1ee9u Theo L\u1ecbch] \u0110\u00e3 th\u1ef1c hi\u1ec7n (#") + $rst.TotalResearchActs + "): " + $descR)
    }

    if ($sv.SpdTechCnt -gt $rst.LastSpdCnt) {
        $rst.LastSpdCnt = $sv.SpdTechCnt
        if ($sv.LastSpdTechDesc) {
            Write-AppLog $accName ((U "[Nghi\u00ean C\u1ee9u Theo L\u1ecbch] ") + $sv.LastSpdTechDesc)
        }
    }

    $curKey = "$($sv.TechStatus)|$($sv.TechFocusName)|$($sv.TechFocusLv)"
    if ($sv.TechStatus -in @("DONE", "NO_CAMPUS", "WAIT_CAMPUS", "NO_RSS", "WAIT_PRE", "CAMPUS_UPG") -and $curKey -ne $rst.LastStatusKey) {
        $rst.LastStatusKey = $curKey
        Write-AppLog $accName ((U "[Nghi\u00ean C\u1ee9u Theo L\u1ecbch] Tr\u1ea1ng th\u00e1i: ") + (Format-ResearchStatusSummary $sv))
    } elseif ($sv.TechStatus -eq "RESEARCHING") {
        $rst.LastStatusKey = $curKey
    }
}
