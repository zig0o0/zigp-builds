#requires -Version 5.1
# ==============================================================================
# M4 Acceptance & Regression Tests: R1, R3, R4 Pure Engine & Troop Allocation
# Pester 3.4.0 compatible, headless ($env:ZIGP_TEST_MODE = '1'), isolated via TestDrive
# ==============================================================================

$script:RepoRoot = Split-Path -Parent $PSScriptRoot

Describe "R1 & R4: Select-BestAutoFarmTarget (Alliance Mine Priority & Nearest-Node Selection)" {
    BeforeAll {
        $script:IsoRoot = Join-Path (Get-Item "TestDrive:\").FullName "iso_worldbot"
        New-Item -ItemType Directory -Path (Join-Path $script:IsoRoot "config"), (Join-Path $script:IsoRoot "logs"), (Join-Path $script:IsoRoot "Accounts") -Force | Out-Null
        $env:ZIGP_TEST_MODE = "1"
        $Global:ToolRoot = $script:IsoRoot

        foreach ($m in @(
            "Core\01_Config.ps1",
            "Core\02_Win32Native.ps1",
            "Bots\01_TelemetryState.ps1",
            "Bots\02_WorldBot.ps1"
        )) {
            . (Join-Path $script:RepoRoot ("src\" + $m))
        }
        [RoKWin32]::IconsDir = Join-Path $script:RepoRoot "assets\icons"
    }

    BeforeEach {
        $script:BaseCfg = @{
            Enabled         = $true
            FarmFood        = $true
            FarmWood        = $true
            FarmStone       = $true
            FarmGold        = $true
            FarmAllianceRss = $true
            TerritoryMode   = 1
            MaxDistKm       = 50
            MinRssRemain    = 100
        }
        $script:CityPos = @{ X = 100; Y = 100 }
    }

    Context "R1: Alliance mine priority, eligibility filters & de-confliction" {
        It "prefers an eligible own-alliance mine over a physically closer normal node when FarmAllianceRss is true" {
            $alliMines = @(
                @{ CharId = 9001; ResourceType = "AllianceWoodMine"; X = 120; Y = 100; Remain = 12000000; AllianceId = 777; Active = $true; Destroyed = $false; IsConstruct = $false; BuildProgress = 100 }
            )
            $normalNodes = @(
                @{ CharId = 1001; ResourceType = 1; X = 102; Y = 100; Remain = 50000; TerritoryAllianceId = 0 }
            )

            $pick = Select-BestAutoFarmTarget -AllianceNodes $alliMines -NormalNodes $normalNodes -CityPos $script:CityPos -Config $script:BaseCfg -MyAllianceId 777
            $pick | Should Not BeNullOrEmpty
            [int]$pick.CharId | Should Be 9001
        }

        It "picks the nearest eligible own-alliance mine among multiple alliance mines" {
            $alliMines = @(
                @{ CharId = 9010; ResourceType = "AllianceFoodMine";  X = 135; Y = 100; Remain = 25000000; AllianceId = 777; Active = $true }
                @{ CharId = 9011; ResourceType = "AllianceStoneMine"; X = 112; Y = 100; Remain = 15000000; AllianceId = 777; Active = $true }
                @{ CharId = 9012; ResourceType = "AllianceGoldMine";  X = 125; Y = 100; Remain = 18000000; AllianceId = 777; Active = $true }
            )
            $pick = Select-BestAutoFarmTarget -AllianceNodes $alliMines -NormalNodes @() -CityPos $script:CityPos -Config $script:BaseCfg -MyAllianceId 777
            [int]$pick.CharId | Should Be 9011
        }

        It "rejects alliance mines when MyAllianceId <= 0 or FarmAllianceRss is false and falls back to normal nodes" {
            $alliMines = @(
                @{ CharId = 9020; ResourceType = "AllianceFoodMine"; X = 105; Y = 100; Remain = 10000000; AllianceId = 777; Active = $true }
            )
            $normalNodes = @(
                @{ CharId = 2020; ResourceType = "Wood"; X = 115; Y = 100; Remain = 40000; TerritoryAllianceId = 0 }
            )

            # Case 1: MyAllianceId = 0
            $p1 = Select-BestAutoFarmTarget -AllianceNodes $alliMines -NormalNodes $normalNodes -CityPos $script:CityPos -Config $script:BaseCfg -MyAllianceId 0
            [int]$p1.CharId | Should Be 2020

            # Case 2: FarmAllianceRss = $false
            $cfgOff = $script:BaseCfg.Clone()
            $cfgOff.FarmAllianceRss = $false
            $p2 = Select-BestAutoFarmTarget -AllianceNodes $alliMines -NormalNodes $normalNodes -CityPos $script:CityPos -Config $cfgOff -MyAllianceId 777
            [int]$p2.CharId | Should Be 2020
        }

        It "rejects destroyed, inactive, under-construction, depleted, out-of-range, wrong-alliance, and disabled-resource alliance mines" {
            $cfgNoWood = $script:BaseCfg.Clone()
            $cfgNoWood.FarmWood = $false

            $alliMines = @(
                @{ CharId = 9101; ResourceType = "AllianceFoodMine";  X = 102; Y = 100; Remain = 1000000; AllianceId = 777; Destroyed = $true }
                @{ CharId = 9102; ResourceType = "AllianceFoodMine";  X = 103; Y = 100; Remain = 1000000; AllianceId = 777; Active = $false }
                @{ CharId = 9103; ResourceType = "AllianceFoodMine";  X = 104; Y = 100; Remain = 1000000; AllianceId = 777; IsConstruct = $true }
                @{ CharId = 9104; ResourceType = "AllianceFoodMine";  X = 105; Y = 100; Remain = 1000000; AllianceId = 777; BuildProgress = 65 }
                @{ CharId = 9105; ResourceType = "AllianceFoodMine";  X = 106; Y = 100; Remain = 50;      AllianceId = 777; Active = $true } # < MinRssRemain 100
                @{ CharId = 9106; ResourceType = "AllianceFoodMine";  X = 180; Y = 100; Remain = 1000000; AllianceId = 777; Active = $true } # 80km > MaxDistKm 50
                @{ CharId = 9107; ResourceType = "AllianceFoodMine";  X = 107; Y = 100; Remain = 1000000; AllianceId = 888; Active = $true } # other alliance
                @{ CharId = 9108; ResourceType = "AllianceWoodMine";  X = 108; Y = 100; Remain = 1000000; AllianceId = 777; Active = $true } # Wood disabled
                @{ CharId = 9109; ResourceType = "AllianceStoneMine"; X = 125; Y = 100; Remain = 500000;  AllianceId = 777; Active = $true } # ONLY valid one
            )

            $pick = Select-BestAutoFarmTarget -AllianceNodes $alliMines -NormalNodes @() -CityPos $script:CityPos -Config $cfgNoWood -MyAllianceId 777
            $pick | Should Not BeNullOrEmpty
            [int]$pick.CharId | Should Be 9109
        }

        It "enforces 1-march-per-alliance-mine & autoalli_build de-confliction via BusyCharIds, BadCharIds, and AlliBuildClaimedCharIds" {
            $alliMines = @(
                @{ CharId = 9201; ResourceType = "AllianceFoodMine";  X = 104; Y = 100; Remain = 5000000; AllianceId = 777; Active = $true }
                @{ CharId = 9202; ResourceType = "AllianceWoodMine";  X = 108; Y = 100; Remain = 5000000; AllianceId = 777; Active = $true }
                @{ CharId = 9203; ResourceType = "AllianceStoneMine"; X = 112; Y = 100; Remain = 5000000; AllianceId = 777; Active = $true }
                @{ CharId = 9204; ResourceType = "AllianceGoldMine";  X = 116; Y = 100; Remain = 5000000; AllianceId = 777; Active = $true }
            )
            $normalNodes = @(
                @{ CharId = 2201; ResourceType = 1; X = 103; Y = 100; Remain = 60000; TerritoryAllianceId = 0 }
            )

            # 9201 busy by another march, 9202 bad, 9203 claimed by autoalli_build -> picks 9204
            $pick1 = Select-BestAutoFarmTarget -AllianceNodes $alliMines -NormalNodes $normalNodes -CityPos $script:CityPos -Config $script:BaseCfg -MyAllianceId 777 `
                -BusyCharIds @(9201) -BadCharIds @(9202) -AlliBuildClaimedCharIds @(9203)
            [int]$pick1.CharId | Should Be 9204

            # When all alliance mines are busy/claimed -> falls back to nearest normal node 2201
            $pick2 = Select-BestAutoFarmTarget -AllianceNodes $alliMines -NormalNodes $normalNodes -CityPos $script:CityPos -Config $script:BaseCfg -MyAllianceId 777 `
                -BusyCharIds @(9201, 9204) -BadCharIds @(9202) -AlliBuildClaimedCharIds @(9203)
            [int]$pick2.CharId | Should Be 2201
        }
    }

    Context "R1 fallback & R4 nearest-node-only replacement (no resource-balancing skip)" {
        It "falls back to nearest normal node honoring TerritoryMode=2 (<ko farm rss lm khac>)" {
            $normalNodes = @(
                @{ CharId = 3001; ResourceType = 1; X = 103; Y = 100; Remain = 120000; TerritoryAllianceId = 999 } # Enemy territory, closest (3km)
                @{ CharId = 3002; ResourceType = 2; X = 110; Y = 100; Remain = 80000;  TerritoryAllianceId = 0 }   # Neutral (10km)
                @{ CharId = 3003; ResourceType = 3; X = 112; Y = 100; Remain = 80000;  TerritoryAllianceId = 777 } # Own alliance territory (12km)
            )

            # TerritoryMode = 2 skips 3001 and picks nearest allowed (3002 at 10km)
            $cfgStrict = $script:BaseCfg.Clone()
            $cfgStrict.TerritoryMode = 2
            $pStrict = Select-BestAutoFarmTarget -AllianceNodes @() -NormalNodes $normalNodes -CityPos $script:CityPos -Config $cfgStrict -MyAllianceId 777
            [int]$pStrict.CharId | Should Be 3002

            # TerritoryMode = 1 allows 3001 (3km)
            $cfgFree = $script:BaseCfg.Clone()
            $cfgFree.TerritoryMode = 1
            $pFree = Select-BestAutoFarmTarget -AllianceNodes @() -NormalNodes $normalNodes -CityPos $script:CityPos -Config $cfgFree -MyAllianceId 777
            [int]$pFree.CharId | Should Be 3001
        }

        It "always picks the nearest eligible node across all enabled resource types (never skips closer Wood/Stone/Gold for farther Food)" {
            $cases = @(
                @{ ExpectedId = 4002; Nodes = @(
                    @{ CharId = 4001; ResourceType = "Food";  X = 125; Y = 100; Remain = 200000; TerritoryAllianceId = 0 },
                    @{ CharId = 4002; ResourceType = "Wood";  X = 104; Y = 100; Remain = 50000;  TerritoryAllianceId = 0 },
                    @{ CharId = 4003; ResourceType = "Stone"; X = 115; Y = 100; Remain = 150000; TerritoryAllianceId = 0 }
                )},
                @{ ExpectedId = 4013; Nodes = @(
                    @{ CharId = 4011; ResourceType = "Food";  X = 130; Y = 100; Remain = 200000; TerritoryAllianceId = 0 },
                    @{ CharId = 4012; ResourceType = "Wood";  X = 120; Y = 100; Remain = 200000; TerritoryAllianceId = 0 },
                    @{ CharId = 4013; ResourceType = "Gold";  X = 106; Y = 100; Remain = 40000;  TerritoryAllianceId = 0 }
                )},
                @{ ExpectedId = 4023; Nodes = @(
                    @{ CharId = 4021; ResourceType = "Food";  X = 140; Y = 100; Remain = 300000; TerritoryAllianceId = 0 },
                    @{ CharId = 4022; ResourceType = "Stone"; X = 118; Y = 100; Remain = 300000; TerritoryAllianceId = 0 },
                    @{ CharId = 4023; ResourceType = "Stone"; X = 105; Y = 108; Remain = 90000;  TerritoryAllianceId = 0 }
                )}
            )
            foreach ($c in $cases) {
                $pick = Select-BestAutoFarmTarget -AllianceNodes @() -NormalNodes $c.Nodes -CityPos $script:CityPos -Config $script:BaseCfg -MyAllianceId 777
                [int]$pick.CharId | Should Be $c.ExpectedId
            }
        }

        It "breaks equal-distance ties deterministically (Remain desc, Lv desc, CharId asc) and returns null when none qualify" {
            $tied = @(
                @{ CharId = 5002; ResourceType = 1; X = 110; Y = 100; Remain = 80000; Lv = 4 },
                @{ CharId = 5001; ResourceType = 2; X = 100; Y = 110; Remain = 90000; Lv = 4 }
            )
            $pTie = Select-BestAutoFarmTarget -AllianceNodes @() -NormalNodes $tied -CityPos $script:CityPos -Config $script:BaseCfg -MyAllianceId 777
            [int]$pTie.CharId | Should Be 5001

            $outOfRange = @(
                @{ CharId = 5010; ResourceType = 1; X = 200; Y = 100; Remain = 100000 }
            )
            $pNull = Select-BestAutoFarmTarget -AllianceNodes @() -NormalNodes $outOfRange -CityPos $script:CityPos -Config $script:BaseCfg -MyAllianceId 777
            $pNull | Should Be $null
        }
    }
}

Describe "R3: Get-OptimalFarmTroopAllocation (Exact Units Matching Node Remain)" {
    BeforeAll {
        $script:IsoRoot2 = Join-Path (Get-Item "TestDrive:\").FullName "iso_troops"
        New-Item -ItemType Directory -Path (Join-Path $script:IsoRoot2 "config"), (Join-Path $script:IsoRoot2 "logs"), (Join-Path $script:IsoRoot2 "Accounts") -Force | Out-Null
        $env:ZIGP_TEST_MODE = "1"
        $Global:ToolRoot = $script:IsoRoot2

        foreach ($m in @(
            "Core\01_Config.ps1",
            "Core\02_Win32Native.ps1",
            "Bots\01_TelemetryState.ps1",
            "Bots\02_WorldBot.ps1"
        )) {
            . (Join-Path $script:RepoRoot ("src\" + $m))
        }
        [RoKWin32]::IconsDir = Join-Path $script:RepoRoot "assets\icons"
    }

    Context "Boundary guards" {
        It "returns 0 units when HeroCap <= 0, NodeRemain <= 0, or UnitStacks empty/zero" {
            $stacks = @(@{ UnitId = 401; UnitType = "Siege"; UnitCount = 50000; UnitLoad = 20 })

            $r1 = Get-OptimalFarmTroopAllocation -NodeRemain 5000 -ResourceType 1 -HeroCap 0 -OpenSlots 1 -UnitStacks $stacks
            $r1.TotalUnits | Should Be 0
            $r1.EstimatedLoad | Should Be 0
            @($r1.Units).Count | Should Be 0

            $r2 = Get-OptimalFarmTroopAllocation -NodeRemain 0 -ResourceType 1 -HeroCap 100000 -OpenSlots 1 -UnitStacks $stacks
            $r2.TotalUnits | Should Be 0

            $r3 = Get-OptimalFarmTroopAllocation -NodeRemain 5000 -ResourceType 1 -HeroCap 100000 -OpenSlots 1 -UnitStacks @()
            $r3.TotalUnits | Should Be 0

            $r4 = Get-OptimalFarmTroopAllocation -NodeRemain 5000 -ResourceType 1 -HeroCap 100000 -OpenSlots 1 -UnitStacks @(@{ UnitId = 401; UnitCount = 0; UnitLoad = 20 })
            $r4.TotalUnits | Should Be 0
        }

        It "handles OpenSlots <= 0 and zero-load stacks gracefully without divide-by-zero" {
            $stacks = @(
                @{ UnitId = 999; UnitCount = 1000; UnitLoad = 0 },
                @{ UnitId = 401; UnitCount = 5000; UnitLoad = 20; IsSiege = $true }
            )
            $r = Get-OptimalFarmTroopAllocation -NodeRemain 1000 -ResourceType 1 -HeroCap 50000 -OpenSlots 0 -UnitStacks $stacks
            $r.RequiredLoad | Should Be 1010
            $r.TotalUnits | Should Be 51
            $r.EstimatedLoad | Should Be 1020
        }
    }

    Context "Small node exact allocation & resource load weights" {
        It "never dispatches full march (HeroCap) on small nodes and matches exact ceil(1.01 * NodeRemain * loadRatio / unitLoad)" {
            $cases = @(
                @{ Res = 1; Remain = 5000;  LoadRatio = 0;   UnitLoad = 20; ExpectedUnits = 253;  ExpectedReqLoad = 5050 },  # Food 1.0
                @{ Res = 2; Remain = 5001;  LoadRatio = 0;   UnitLoad = 20; ExpectedUnits = 253;  ExpectedReqLoad = 5052 },  # Wood 1.0 ceil
                @{ Res = 3; Remain = 10000; LoadRatio = 0;   UnitLoad = 20; ExpectedUnits = 707;  ExpectedReqLoad = 14140 }, # Stone 1.4
                @{ Res = 4; Remain = 10000; LoadRatio = 0;   UnitLoad = 20; ExpectedUnits = 1010; ExpectedReqLoad = 20200 }, # Gold 2.0
                @{ Res = "Gold"; Remain = 3000; LoadRatio = 2.0; UnitLoad = 11; ExpectedUnits = 551; ExpectedReqLoad = 6060 } # non-siege ceil(6060/11)=551
            )
            foreach ($c in $cases) {
                $stacks = @(@{ UnitId = 1; UnitCount = 150000; UnitLoad = $c.UnitLoad; IsSiege = ($c.UnitLoad -ge 20) })
                $res = Get-OptimalFarmTroopAllocation -NodeRemain $c.Remain -ResourceType $c.Res -HeroCap 120000 -OpenSlots 1 -UnitStacks $stacks -LoadRatio $c.LoadRatio
                $res.TotalUnits | Should Be $c.ExpectedUnits
                $res.TotalUnits | Should BeLessThan 120000
                $res.RequiredLoad | Should Be $c.ExpectedReqLoad
                ($res.EstimatedLoad -ge $c.ExpectedReqLoad) | Should Be $true
            }
        }

        It "allocates Siege stacks first before spilling into non-Siege stacks across multi-stack rosters" {
            # Node needs ceil(1.01 * 5000) = 5,050 load. Have 150 Siege (load 20 -> 3,000 load) + 10,000 Infantry (load 11).
            # Remaining load = 2,050 -> ceil(2050 / 11) = 187 Infantry. Total units = 150 + 187 = 337.
            $stacks = @(
                @{ UnitId = 101; UnitType = "Infantry"; IsSiege = $false; UnitCount = 10000; UnitLoad = 11 },
                @{ UnitId = 401; UnitType = "Siege";    IsSiege = $true;  UnitCount = 150;   UnitLoad = 20 }
            )
            $res = Get-OptimalFarmTroopAllocation -NodeRemain 5000 -ResourceType 1 -HeroCap 100000 -OpenSlots 1 -UnitStacks $stacks
            $res.TotalUnits | Should Be 337
            @($res.Units).Count | Should Be 2
            $res.Units[0].IsSiege | Should Be $true
            $res.Units[0].UnitCount | Should Be 150
            $res.Units[1].IsSiege | Should Be $false
            $res.Units[1].UnitCount | Should Be 187
            ($res.EstimatedLoad -ge 5050) | Should Be $true
        }

        It "caps allocation at HeroCap even when OpenSlots >= 2 (no OpenSlots fair-share division)" {
            # 30,000,000 Gold mine (RequiredLoad = 60,600,000), HeroCap = 120,000, TotalIdle = 300,000 across 3 OpenSlots -> SlotCap = 120,000
            $stacks = @(
                @{ UnitId = 401; IsSiege = $true;  UnitCount = 60000;  UnitLoad = 20 },
                @{ UnitId = 101; IsSiege = $false; UnitCount = 240000; UnitLoad = 11 }
            )
            $res = Get-OptimalFarmTroopAllocation -NodeRemain 30000000 -ResourceType 4 -HeroCap 120000 -OpenSlots 3 -UnitStacks $stacks
            $res.SlotCap | Should Be 120000
            $res.TotalUnits | Should Be 120000
            ($res.TotalUnits -le $res.SlotCap) | Should Be $true
            $res.Units[0].UnitCount | Should Be 60000
            $res.Units[1].UnitCount | Should Be 60000
        }

        It "sorts Siege-first then Tier ascending (T1 Siege before T2 Siege before T1 Infantry)" {
            # Input intentionally unordered: T2 Inf, T2 Siege, T1 Inf, T1 Siege
            # NodeRemain = 6000, Food (1.0) -> RequiredLoad = ceil(1.01 * 6000) = 6060
            # T1 Siege (100 * 20 = 2000) -> T2 Siege (100 * 22 = 2200) -> rem 1860 -> ceil(1860 / 11) = 170 T1 Inf
            $stacks = @(
                @{ UnitId = 102; UnitType = "Infantry"; IsSiege = $false; Tier = 2; UnitCount = 5000; UnitLoad = 12 },
                @{ UnitId = 402; UnitType = "Siege";    IsSiege = $true;  Tier = 2; UnitCount = 100;  UnitLoad = 22 },
                @{ UnitId = 101; UnitType = "Infantry"; IsSiege = $false; Tier = 1; UnitCount = 5000; UnitLoad = 11 },
                @{ UnitId = 401; UnitType = "Siege";    IsSiege = $true;  Tier = 1; UnitCount = 100;  UnitLoad = 20 }
            )
            $res = Get-OptimalFarmTroopAllocation -NodeRemain 6000 -ResourceType 1 -HeroCap 80000 -OpenSlots 1 -UnitStacks $stacks
            @($res.Units).Count | Should Be 3
            [int]$res.Units[0].UnitId | Should Be 401
            [int]$res.Units[0].UnitCount | Should Be 100
            [int]$res.Units[1].UnitId | Should Be 402
            [int]$res.Units[1].UnitCount | Should Be 100
            [int]$res.Units[2].UnitId | Should Be 101
            [int]$res.Units[2].UnitCount | Should Be 170
            $res.TotalUnits | Should Be 370
        }

        It "applies LoadBuff > 0 as (1 + LoadBuff) multiplier reducing required unit count" {
            # NodeRemain = 10000, Gold (LoadRatio=2.0) -> RequiredLoad = ceil(1.01 * 10000 * 2.0) = 20200
            # T1 Siege base UnitLoad = 20, LoadBuff = 0.5 -> effLoad = 20 * 1.5 = 30 -> ceil(20200 / 30) = 674
            $stacks = @(
                @{ UnitId = 401; UnitType = "Siege"; IsSiege = $true; Tier = 1; UnitCount = 50000; UnitLoad = 20 }
            )
            $res = Get-OptimalFarmTroopAllocation -NodeRemain 10000 -ResourceType 4 -HeroCap 80000 -OpenSlots 2 -UnitStacks $stacks -LoadRatio 2.0 -LoadBuff 0.5
            $res.RequiredLoad | Should Be 20200
            $res.TotalUnits | Should Be 674
            ($res.EstimatedLoad -ge 20200) | Should Be $true
        }
    }
}
