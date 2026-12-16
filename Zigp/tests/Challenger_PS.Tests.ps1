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

    It "R3: Get-OptimalFarmTroopAllocation excludes zero/negative/missing UnitLoad stacks from TotalIdle when computing SlotCap" {
        $stacks = @(
            @{ UnitId = 101; UnitCount = 100000; UnitLoad = 0 },
            @{ UnitId = 102; UnitCount = 100000; UnitLoad = -5 },
            @{ UnitId = 103; UnitCount = 100000 },
            @{ UnitId = 401; UnitCount = 100;    UnitLoad = 20; IsSiege = $true }
        )

        $res = Get-OptimalFarmTroopAllocation -NodeRemain 2000 -ResourceType 1 -HeroCap 50000 -OpenSlots 2 -UnitStacks $stacks -LoadRatio 1.0
        [int]$res.SlotCap | Should Be 50
        [int]$res.TotalUnits | Should Be 50
        [long]$res.EstimatedLoad | Should Be 1000
    }

    It "R3: Get-OptimalFarmTroopAllocation avoids Int32 overflow on large NodeRemain when remLoad / uLoad exceeds Int32.MaxValue" {
        $stacks = @(
            @{ UnitId = 901; UnitCount = 500000; UnitLoad = 0.01; IsSiege = $false }
        )

        $res = Get-OptimalFarmTroopAllocation -NodeRemain 50000000 -ResourceType 4 -HeroCap 250000 -OpenSlots 1 -UnitStacks $stacks -LoadRatio 2.0
        [int]$res.TotalUnits | Should Be 250000
        [int]$res.SlotCap | Should Be 250000
    }
}
