#requires -Version 5.1
# ==============================================================================
# M4 Acceptance & Regression Tests: R1 & R4 Config, Flag Sync, Cleanup, UI Dialog
# Pester 3.4.0 compatible, headless ($env:ZIGP_TEST_MODE = '1'), isolated via TestDrive
# ==============================================================================

$script:RepoRoot = Split-Path -Parent $PSScriptRoot

Describe "R1 & R4: Auto Farm Config, Persistence, Summary & Flag Sync" {
    BeforeAll {
        $script:IsoRoot = Join-Path (Get-Item "TestDrive:\").FullName "iso_cfg_sync"
        New-Item -ItemType Directory -Path (Join-Path $script:IsoRoot "config"), (Join-Path $script:IsoRoot "logs"), (Join-Path $script:IsoRoot "Accounts") -Force | Out-Null

        $env:ZIGP_TEST_MODE = "1"
        $Global:ToolRoot = $script:IsoRoot

        foreach ($m in @(
            "Core\01_Config.ps1",
            "Core\02_Win32Native.ps1",
            "Engine\01_SaveParser.ps1",
            "Engine\02_BoxFlagSync.ps1",
            "Bots\01_TelemetryState.ps1",
            "Bots\02_WorldBot.ps1",
            "Bots\03_CityEconomyBot.ps1",
            "UI\01_UiComponents.ps1",
            "UI\03_FeatureDialogs.ps1"
        )) {
            . (Join-Path $script:RepoRoot ("src\" + $m))
        }
        [RoKWin32]::IconsDir = Join-Path $script:RepoRoot "assets\icons"
        $PatchBundleFile = Join-Path $script:RepoRoot "tools\patch_bundle\ls_patch_bundle.zip"
    }

    Context "FarmConfig schema defaults & legacy normalization (02_WorldBot + 03_CityEconomyBot)" {
        It "defaults FarmAllianceRss to true and TerritoryMode to 1 on fresh config" {
            $script:FarmConfig.ContainsKey("FarmAllianceRss") | Should Be $true
            [bool]$script:FarmConfig.FarmAllianceRss | Should Be $true
            [int]$script:FarmConfig.TerritoryMode | Should Be 1
            [int]$script:FarmConfig.MaxDistKm | Should Be 50
            [int]$script:FarmConfig.MinRssRemain | Should Be 100
        }

        It "defaults FarmAllianceRss to true when loading legacy automation_config.json without FarmAllianceRss" {
            $legacyJson = @{
                Farm = @{
                    Enabled       = $true
                    FarmFood      = $true
                    FarmWood      = $false
                    FarmStone     = $true
                    FarmGold      = $false
                    TerritoryMode = 2
                    MaxDistKm     = 35
                    MinRssRemain  = 500
                }
            } | ConvertTo-Json -Depth 4
            [System.IO.File]::WriteAllText($script:AutomationCfgPath, $legacyJson, [System.Text.Encoding]::UTF8)

            $script:FarmConfig.FarmAllianceRss = $false
            Load-AutomationConfigsFromDisk

            [bool]$script:FarmConfig.FarmAllianceRss | Should Be $true
            [bool]$script:FarmConfig.FarmFood | Should Be $true
            [bool]$script:FarmConfig.FarmWood | Should Be $false
            [int]$script:FarmConfig.TerritoryMode | Should Be 2
            [int]$script:FarmConfig.MaxDistKm | Should Be 35
            [int]$script:FarmConfig.MinRssRemain | Should Be 500
        }

        It "normalizes invalid TerritoryMode values to 1 while preserving 2" {
            foreach ($badMode in @(0, -1, 3, 99)) {
                $badJson = @{
                    Farm = @{
                        Enabled         = $true
                        FarmAllianceRss = $false
                        TerritoryMode   = $badMode
                    }
                } | ConvertTo-Json -Depth 4
                [System.IO.File]::WriteAllText($script:AutomationCfgPath, $badJson, [System.Text.Encoding]::UTF8)
                Load-AutomationConfigsFromDisk
                [int]$script:FarmConfig.TerritoryMode | Should Be 1
                [bool]$script:FarmConfig.FarmAllianceRss | Should Be $false
            }
        }

        It "round-trips FarmAllianceRss and TerritoryMode through Save-AutomationConfigsToDisk & Load-AutomationConfigsFromDisk" {
            $script:FarmConfig.FarmAllianceRss = $false
            $script:FarmConfig.TerritoryMode   = 2
            $script:FarmConfig.MaxDistKm       = 75
            $script:FarmConfig.MinRssRemain    = 2500
            Save-AutomationConfigsToDisk

            # Clobber in-memory state, then reload from isolated config path
            $script:FarmConfig.FarmAllianceRss = $true
            $script:FarmConfig.TerritoryMode   = 1
            $script:FarmConfig.MaxDistKm       = 10
            $script:FarmConfig.MinRssRemain    = 0
            Load-AutomationConfigsFromDisk

            [bool]$script:FarmConfig.FarmAllianceRss | Should Be $false
            [int]$script:FarmConfig.TerritoryMode | Should Be 2
            [int]$script:FarmConfig.MaxDistKm | Should Be 75
            [int]$script:FarmConfig.MinRssRemain | Should Be 2500
            $script:AutomationCfgPath.StartsWith($script:IsoRoot, [System.StringComparison]::OrdinalIgnoreCase) | Should Be $true
        }
    }

    Context "R4 summary wording (Get-FarmConfigSummaryText & Get-FarmHarvestConfigSummaryText)" {
        It "replaces 'Can bang deu' with nearest-node wording across all resource subsets" {
            $cases = @(
                @{ F=$true;  W=$true;  S=$true;  G=$true;  A=$true;  T=1 },
                @{ F=$true;  W=$false; S=$true;  G=$false; A=$false; T=2 },
                @{ F=$false; W=$false; S=$false; G=$false; A=$true;  T=1 }
            )
            foreach ($c in $cases) {
                $script:FarmConfig.FarmFood        = $c.F
                $script:FarmConfig.FarmWood        = $c.W
                $script:FarmConfig.FarmStone       = $c.S
                $script:FarmConfig.FarmGold        = $c.G
                $script:FarmConfig.FarmAllianceRss = $c.A
                $script:FarmConfig.TerritoryMode   = $c.T

                $txt = Get-FarmConfigSummaryText
                $txt | Should Not BeNullOrEmpty
                ($txt -match 'Cân bằng') | Should Be $false
                if ($c.F -or $c.W -or $c.S -or $c.G) {
                    ($txt -match 'gần nhất') | Should Be $true
                }
                if ($c.A) {
                    ($txt -match 'Farm RSS LM') | Should Be $true
                } else {
                    ($txt -match 'Farm RSS LM') | Should Be $false
                }
            }
        }
    }

    Context "R1 Save-folder IPC sync & cleanup (02_BoxFlagSync.ps1)" {
        BeforeEach {
            $script:BoxName = "Acc_TestR1"
            $script:BoxSave = Join-Path $AccountsRoot "$($script:BoxName)\save"
            New-Item -ItemType Directory -Path $script:BoxSave -Force | Out-Null
            if ($script:AutoFarmAppliedBoxes) { $script:AutoFarmAppliedBoxes.Clear() }
        }

        It "Enable-BoxDirectAutoFarmSave writes autofarm_alliance.on and FARM_ALLIANCE=1 when FarmAllianceRss is true" {
            $script:FarmConfig.FarmFood        = $true
            $script:FarmConfig.FarmWood        = $true
            $script:FarmConfig.FarmStone       = $true
            $script:FarmConfig.FarmGold        = $true
            $script:FarmConfig.FarmAllianceRss = $true
            $script:FarmConfig.TerritoryMode   = 2
            $script:FarmConfig.MaxDistKm       = 45
            $script:FarmConfig.MinRssRemain    = 300

            $ok = Enable-BoxDirectAutoFarmSave $script:BoxName
            $ok | Should Be $true

            $allyFlag = Join-Path $script:BoxSave "autofarm_alliance.on"
            $terrFlag = Join-Path $script:BoxSave "autofarm_territory.on"
            $cfgFile  = Join-Path $script:BoxSave "autofarm_cfg.txt"

            [System.IO.File]::Exists($allyFlag) | Should Be $true
            [System.IO.File]::ReadAllText($allyFlag).Trim() | Should Be "1"
            [System.IO.File]::Exists($terrFlag) | Should Be $true
            $cfgBody = [System.IO.File]::ReadAllText($cfgFile)
            ($cfgBody -match 'MAX_KM=45') | Should Be $true
            ($cfgBody -match 'MIN_RSS=300') | Should Be $true
            ($cfgBody -match 'FARM_ALLIANCE=1') | Should Be $true
        }

        It "Enable-BoxDirectAutoFarmSave removes autofarm_alliance.on and writes FARM_ALLIANCE=0 when FarmAllianceRss toggles to false" {
            $script:FarmConfig.FarmAllianceRss = $true
            [void](Enable-BoxDirectAutoFarmSave $script:BoxName)
            $allyFlag = Join-Path $script:BoxSave "autofarm_alliance.on"
            [System.IO.File]::Exists($allyFlag) | Should Be $true

            $script:FarmConfig.FarmAllianceRss = $false
            [void](Enable-BoxDirectAutoFarmSave $script:BoxName)

            [System.IO.File]::Exists($allyFlag) | Should Be $false
            $cfgBody = [System.IO.File]::ReadAllText((Join-Path $script:BoxSave "autofarm_cfg.txt"))
            ($cfgBody -match 'FARM_ALLIANCE=0') | Should Be $true
        }

        It "Disable-BoxDirectAutoFarmSave removes autofarm_alliance.on and all autofarm flags" {
            $script:FarmConfig.FarmAllianceRss = $true
            $script:FarmConfig.TerritoryMode   = 2
            [void](Enable-BoxDirectAutoFarmSave $script:BoxName)

            Disable-BoxDirectAutoFarmSave $script:BoxName

            foreach ($fn in @("autofarm.on", "autofarm_alliance.on", "autofarm_territory.on", "autofarm_cfg.txt", "autofarm_r1.on", "autofarm_r2.on", "autofarm_r3.on", "autofarm_r4.on")) {
                [System.IO.File]::Exists((Join-Path $script:BoxSave $fn)) | Should Be $false
            }
        }

        It "Build-RoKBoxFlagPlanForFeature includes autofarm_alliance.on on enable, disable, and AssumeManual cleanup" {
            $script:FarmConfig.FarmFood        = $true
            $script:FarmConfig.FarmAllianceRss = $true
            $script:FarmConfig.TerritoryMode   = 2
            $state = @{ Farm = $true; Harvest = $false }

            $planOn = Build-RoKBoxFlagPlanForFeature -BoxName $script:BoxName -Feature "Farm" -Enabled $true -StateMap $state -AssumeNormal $true
            ($planOn.WriteRelPaths -contains "autofarm_alliance.on") | Should Be $true
            $idxCfg = [Array]::IndexOf($planOn.WriteRelPaths, "autofarm_cfg.txt")
            ($idxCfg -ge 0) | Should Be $true
            ($planOn.WriteAsciiContents[$idxCfg] -match 'FARM_ALLIANCE=1') | Should Be $true

            $script:FarmConfig.FarmAllianceRss = $false
            $planAllyOff = Build-RoKBoxFlagPlanForFeature -BoxName $script:BoxName -Feature "FarmHarvest" -Enabled $true -StateMap $state -AssumeNormal $true
            ($planAllyOff.DeleteRelPaths -contains "autofarm_alliance.on") | Should Be $true
            $idxCfg2 = [Array]::IndexOf($planAllyOff.WriteRelPaths, "autofarm_cfg.txt")
            ($idxCfg2 -ge 0) | Should Be $true
            ($planAllyOff.WriteAsciiContents[$idxCfg2] -match 'FARM_ALLIANCE=0') | Should Be $true

            $planOff = Build-RoKBoxFlagPlanForFeature -BoxName $script:BoxName -Feature "Farm" -Enabled $false -StateMap $state -AssumeNormal $true
            ($planOff.DeleteRelPaths -contains "autofarm_alliance.on") | Should Be $true
            ($planOff.DeleteRelPaths -contains "autofarm_territory.on") | Should Be $true
            ($planOff.DeleteRelPaths -contains "autofarm_cfg.txt") | Should Be $true

            $planManual = Build-RoKBoxFlagPlanForFeature -BoxName $script:BoxName -Feature "All" -Enabled $false -StateMap $state -AssumeManual $true
            ($planManual.DeleteRelPaths -contains "autofarm_alliance.on") | Should Be $true
        }
    }

    Context "R1 Cold-boot & Host Shutdown Cleanup Lists (06_Orchestrator.ps1 & LauncherHost.cs)" {
        It "06_Orchestrator.ps1 cold-boot flagNames includes autofarm_alliance.on, autofarm_territory.on, and autofarm_cfg.txt" {
            $orchPath = Join-Path $script:RepoRoot "src\UI\06_Orchestrator.ps1"
            $txt = [System.IO.File]::ReadAllText($orchPath, [System.Text.Encoding]::UTF8)
            $m = [regex]::Match($txt, '\$flagNames\s*=\s*@\(([^)]+)\)')
            $m.Success | Should Be $true
            $block = $m.Groups[1].Value
            ($block -match '"autofarm_alliance\.on"') | Should Be $true
            ($block -match '"autofarm_territory\.on"') | Should Be $true
            ($block -match '"autofarm_cfg\.txt"') | Should Be $true
        }

        It "LauncherHost.cs CleanupAutoFogFlags includes autofarm_alliance.on and autofarm_cfg.txt, and Zigp-0.0.1.exe exists" {
            $hostCs = Join-Path $script:RepoRoot "src\LauncherHost.cs"
            $txt = [System.IO.File]::ReadAllText($hostCs, [System.Text.Encoding]::UTF8)
            $m = [regex]::Match($txt, 'CleanupAutoFogFlags[\s\S]+?new string\[\]\s*\{([^}]+)\}')
            $m.Success | Should Be $true
            $block = $m.Groups[1].Value
            ($block -match '"autofarm_alliance\.on"') | Should Be $true
            ($block -match '"autofarm_cfg\.txt"') | Should Be $true

            $exePath = Join-Path $script:RepoRoot "Zigp-0.0.1.exe"
            [System.IO.File]::Exists($exePath) | Should Be $true
            $bytes = [System.IO.File]::ReadAllBytes($exePath)
            $bytes.Length | Should BeGreaterThan 4096
            $bytes[0] | Should Be 0x4D # 'M'
            $bytes[1] | Should Be 0x5A # 'Z'
        }
    }

    Context "R1 UI Dialog (Show-FarmConfigDialog -TestNoShow)" {
        It "exposes FarmAllianceRss control cleanly without overlapping any sibling control" {
            $script:FarmConfig.FarmAllianceRss = $true
            $script:FarmConfig.TerritoryMode   = 1
            $res = Show-FarmConfigDialog -TestNoShow
            try {
                $res.Controls.ContainsKey("FarmAllianceRss") | Should Be $true
                $ctrl = $res.Controls.FarmAllianceRss
                $ctrl | Should Not BeNullOrEmpty
                $ctrl.AccessibleName | Should Be "FarmAllianceRss"
                [bool]$ctrl.Checked | Should Be $true

                $pnl = $ctrl.Parent
                $pnl | Should Not BeNullOrEmpty
                $children = @($pnl.Controls)
                $children.Count | Should BeGreaterThan 6

                # Verify all controls fit inside panel bounds and have zero pairwise overlap
                for ($i = 0; $i -lt $children.Count; $i++) {
                    $a = $children[$i].Bounds
                    ($a.Left -ge 0) | Should Be $true
                    ($a.Top -ge 0) | Should Be $true
                    ($a.Right -le $pnl.ClientSize.Width) | Should Be $true
                    ($a.Bottom -le $pnl.ClientSize.Height) | Should Be $true
                    for ($j = $i + 1; $j -lt $children.Count; $j++) {
                        $b = $children[$j].Bounds
                        $intersects = $a.IntersectsWith($b)
                        $intersects | Should Be $false
                    }
                }
            } finally {
                if ($res -and $res.Dialog) { $res.Dialog.Dispose() }
            }
        }

        It "persists FarmAllianceRss on SaveAction, auto-enables FarmFood when all types unchecked, and resets to true on ResetAction" {
            $script:FarmConfig.FarmAllianceRss = $true
            $res = Show-FarmConfigDialog -TestNoShow
            try {
                $res.Controls.FarmEnable.Checked      = $true
                $res.Controls.FarmFood.Checked        = $false
                $res.Controls.FarmWood.Checked        = $false
                $res.Controls.FarmStone.Checked       = $false
                $res.Controls.FarmGold.Checked        = $false
                $res.Controls.FarmAllianceRss.Checked = $false
                $res.Controls.ModeTerritory.Checked   = $true

                & $res.SaveAction

                [bool]$script:FarmConfig.FarmAllianceRss | Should Be $false
                [bool]$script:FarmConfig.FarmFood | Should Be $true
                [int]$script:FarmConfig.TerritoryMode | Should Be 2

                $savedObj = ([System.IO.File]::ReadAllText($script:AutomationCfgPath, [System.Text.Encoding]::UTF8)) | ConvertFrom-Json
                [bool]$savedObj.Farm.FarmAllianceRss | Should Be $false
                [int]$savedObj.Farm.TerritoryMode | Should Be 2

                & $res.ResetAction
                [bool]$res.Controls.FarmAllianceRss.Checked | Should Be $true
                [bool]$res.Controls.ModeTerritory.Checked | Should Be $false
                [int]$res.Controls.MaxDistKm.Value | Should Be 50
                [int]$res.Controls.MinRssRemain.Value | Should Be 100
            } finally {
                if ($res -and $res.Dialog) { $res.Dialog.Dispose() }
            }
        }
    }
}
