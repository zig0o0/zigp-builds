#requires -Version 5.1
# ==============================================================================
# Gate 2 Adversarial Regression Tests (Shard 1: R1-R4 Boundary & Int64 Probes)
# Pester 3.4.0 compatible, headless ($env:ZIGP_TEST_MODE = '1'), isolated via TestDrive
# ==============================================================================

$script:RepoRoot = Split-Path -Parent $PSScriptRoot

Describe "Challenger_PS: R1-R4 Boundary & Safety Regressions" {
    BeforeAll {
        $script:IsoRoot = Join-Path (Get-Item "TestDrive:\").FullName "iso_challenger"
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

    It "R1: Select-BestAutoFarmTarget rejects alliance mines with State = 'Destroyed' even when Destroyed bool is absent" {
        $cfg = @{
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
        $city = @{ X = 100; Y = 100 }
        $alliMines = @(
            @{ CharId = 101; ResourceType = "AllianceFoodMine"; X = 101; Y = 100; Remain = 500000; AllianceId = 77; BuildProgress = 99.9 },
            @{ CharId = 103; ResourceType = "AllianceFoodMine"; X = 102; Y = 100; Remain = 500000; AllianceId = 77; State = "Destroyed" },
            @{ CharId = 102; ResourceType = "AllianceFoodMine"; X = 110; Y = 100; Remain = 500000; AllianceId = 77; BuildProgress = $null }
        )

        $pick = Select-BestAutoFarmTarget -AllianceNodes $alliMines -NormalNodes @() -CityPos $city -Config $cfg -MyAllianceId 77
        $pick | Should Not BeNullOrEmpty
        [int]$pick.CharId | Should Be 102
    }

    It "R3: Get-OptimalFarmTroopAllocation excludes zero/negative/missing UnitLoad stacks and uses SlotCap = HeroCap" {
        $stacks = @(
            @{ UnitId = 101; UnitCount = 100000; UnitLoad = 0 },
            @{ UnitId = 102; UnitCount = 100000; UnitLoad = -5 },
            @{ UnitId = 103; UnitCount = 100000 },
            @{ UnitId = 401; UnitCount = 100;    UnitLoad = 20; IsSiege = $true }
        )

        $res = Get-OptimalFarmTroopAllocation -NodeRemain 2000 -ResourceType 1 -HeroCap 50000 -OpenSlots 2 -UnitStacks $stacks -LoadRatio 1.0
        [int]$res.SlotCap | Should Be 50000
        [int]$res.TotalUnits | Should Be 100
        [long]$res.EstimatedLoad | Should Be 2000
    }

    It "R3: Get-OptimalFarmTroopAllocation avoids Int32 overflow on large NodeRemain when remLoad / uLoad exceeds Int32.MaxValue" {
        $stacks = @(
            @{ UnitId = 901; UnitCount = 500000; UnitLoad = 0.01; IsSiege = $false }
        )

        $res = Get-OptimalFarmTroopAllocation -NodeRemain 50000000 -ResourceType 4 -HeroCap 250000 -OpenSlots 1 -UnitStacks $stacks -LoadRatio 2.0
        [int]$res.TotalUnits | Should Be 250000
        [int]$res.SlotCap | Should Be 250000
    }

    It "R3: Get-OptimalFarmTroopAllocation handles NaN and Infinity on NodeRemain and LoadRatio without overflow exceptions" {
        $stacks = @(
            @{ UnitId = 401; UnitCount = 50000; UnitLoad = 20; IsSiege = $true }
        )

        # NaN / PositiveInfinity NodeRemain -> TotalUnits = 0, RequiredLoad = 0
        $rNanRem = Get-OptimalFarmTroopAllocation -NodeRemain ([double]::NaN) -ResourceType 1 -HeroCap 50000 -OpenSlots 1 -UnitStacks $stacks
        [int]$rNanRem.TotalUnits | Should Be 0
        [long]$rNanRem.RequiredLoad | Should Be 0

        $rInfRem = Get-OptimalFarmTroopAllocation -NodeRemain ([double]::PositiveInfinity) -ResourceType 1 -HeroCap 50000 -OpenSlots 1 -UnitStacks $stacks
        [int]$rInfRem.TotalUnits | Should Be 0
        [long]$rInfRem.RequiredLoad | Should Be 0

        # PositiveInfinity LoadRatio on Gold (4) -> falls back to default 2.0 (ceil(1.01 * 5000 * 2.0) = 10100, ceil(10100 / 20) = 505)
        $rInfRatio = Get-OptimalFarmTroopAllocation -NodeRemain 5000 -ResourceType 4 -HeroCap 50000 -OpenSlots 1 -UnitStacks $stacks -LoadRatio ([double]::PositiveInfinity)
        [long]$rInfRatio.RequiredLoad | Should Be 10100
        [int]$rInfRatio.TotalUnits | Should Be 505

        # NaN LoadRatio on Stone (3) -> falls back to default 1.4 (ceil(1.01 * 5000 * 1.4) = 7070, ceil(7070 / 20) = 354)
        $rNanRatio = Get-OptimalFarmTroopAllocation -NodeRemain 5000 -ResourceType 3 -HeroCap 50000 -OpenSlots 1 -UnitStacks $stacks -LoadRatio ([double]::NaN)
        [long]$rNanRatio.RequiredLoad | Should Be 7070
        [int]$rNanRatio.TotalUnits | Should Be 354
    }
}
