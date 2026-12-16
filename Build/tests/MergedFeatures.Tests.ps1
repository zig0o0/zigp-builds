# ==============================================================================
# AUTOMATED ACCEPTANCE & REGRESSION TESTS (PESTER 3.4.0 / POWERSHELL 5.1)
# Scope: Merged Automation Feature Pairs (R1 Farm+Harvest, R2 Use+Gift, R3 Fog+Cave)
# Non-destructive: isolated under $env:TEMP\zigp_merged_test_* with ZIGP_TEST_MODE=1
# ==============================================================================

$ErrorActionPreference = "Stop"

$script:TestsDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$script:BuildDir = Split-Path -Parent $script:TestsDir
$script:RepoRoot = Split-Path -Parent $script:BuildDir
$script:AppRoot  = Join-Path $script:RepoRoot "Zigp"

$script:PrevZigpTestMode = $env:ZIGP_TEST_MODE
$script:PrevGlobalToolRoot = $Global:ToolRoot
$script:TestTempRoot = Join-Path $env:TEMP ("zigp_merged_test_" + [Guid]::NewGuid().ToString("N").Substring(0, 10))

function Remove-MergedTestTempTreeSafely([string]$rootPath) {
    if (-not $rootPath -or (-not (Test-Path -LiteralPath $rootPath))) { return }
    try {
        $reparseDirs = @(Get-ChildItem -LiteralPath $rootPath -Directory -Recurse -Force -ErrorAction SilentlyContinue | Where-Object {
            $_.Attributes -band [System.IO.FileAttributes]::ReparsePoint
        } | Sort-Object { $_.FullName.Length } -Descending)
        foreach ($rd in $reparseDirs) {
            try {
                if ("RoKWin32" -as [type]) {
                    [void][RoKWin32]::RemoveJunctionSilent($rd.FullName)
                }
                if (Test-Path -LiteralPath $rd.FullName) {
                    & cmd.exe /c ("rmdir `"" + $rd.FullName + "`"") 2>$null | Out-Null
                }
            } catch {}
        }
    } catch {}
    try {
        Remove-Item -LiteralPath $rootPath -Recurse -Force -ErrorAction SilentlyContinue
    } catch {}
}

function Assert-DialogLayoutWithinBounds($rootCtrl) {
    if ($null -eq $rootCtrl) { throw "Dialog root control is null" }
    $cw = [int]$rootCtrl.ClientSize.Width
    $ch = [int]$rootCtrl.ClientSize.Height
    foreach ($c in $rootCtrl.Controls) {
        if ($null -eq $c) { continue }
        $c.Left   | Should Not BeLessThan 0
        $c.Top    | Should Not BeLessThan 0
        $c.Width  | Should BeGreaterThan 0
        $c.Height | Should BeGreaterThan 0
        $c.Right  | Should Not BeGreaterThan $cw
        $c.Bottom | Should Not BeGreaterThan $ch
        if ($c -is [System.Windows.Forms.Panel] -and $c.Controls.Count -gt 0) {
            Assert-DialogLayoutWithinBounds $c
        }
    }
}

function Assert-DialogNoSiblingOverlaps($rootCtrl) {
    if ($null -eq $rootCtrl) { throw "Dialog root control is null" }
    $ctrls = @($rootCtrl.Controls | Where-Object { $null -ne $_ })
    for ($i = 0; $i -lt $ctrls.Count; $i++) {
        $a = $ctrls[$i]
        for ($j = ($i + 1); $j -lt $ctrls.Count; $j++) {
            $b = $ctrls[$j]
            $inter = [System.Drawing.Rectangle]::Intersect($a.Bounds, $b.Bounds)
            if ($inter.Width -gt 0 -and $inter.Height -gt 0) {
                throw ("Overlapping sibling controls in " + $rootCtrl.GetType().Name + ": " + $a.GetType().Name + " " + $a.Bounds + " vs " + $b.GetType().Name + " " + $b.Bounds)
            }
        }
        if ($a -is [System.Windows.Forms.Panel] -and $a.Controls.Count -gt 0) {
            Assert-DialogNoSiblingOverlaps $a
        }
    }
}

function Find-ControlsRecursive($parent) {
    $out = New-Object System.Collections.ArrayList
    if ($null -eq $parent) { return $out }
    foreach ($c in $parent.Controls) {
        [void]$out.Add($c)
        if ($c.Controls -and $c.Controls.Count -gt 0) {
            foreach ($sub in (Find-ControlsRecursive $c)) {
                [void]$out.Add($sub)
            }
        }
    }
    return $out
}

function Find-CheckRowByTitlePattern($parent, [string]$regexPattern) {
    foreach ($c in (Find-ControlsRecursive $parent)) {
        if ($c.GetType().FullName -eq "RoKMinimalUi.RoKCheckRow") {
            if ([string]$c.Title -match $regexPattern) {
                return $c
            }
        }
    }
    return $null
}

function Find-ChipByTextPattern($parent, [string]$regexPattern) {
    foreach ($c in (Find-ControlsRecursive $parent)) {
        if ($c.GetType().FullName -eq "RoKMinimalUi.RoKChip") {
            if ([string]$c.Text -match $regexPattern) {
                return $c
            }
        }
    }
    return $null
}

try {
    # Snapshot real workspace Zigp\Accounts\ and Zigp\config\ metadata before tests (never touch update_config.json)
    $realAccountsDir = Join-Path $script:AppRoot "Accounts"
    $realConfigDir = Join-Path $script:AppRoot "config"
    $realMetaPath = Join-Path $realConfigDir "accounts_meta.json"
    $realAutoCfgPath = Join-Path $realConfigDir "automation_config.json"
    $realGiftCfgPath = Join-Path $realConfigDir "gift_config.json"
    $realUseCfgPath  = Join-Path $realConfigDir "autouse_config.json"
    $realMarketCfgPath = Join-Path $realConfigDir "market_config.json"

    $realAccountsBefore = if (Test-Path -LiteralPath $realAccountsDir) {
        @((Get-ChildItem -LiteralPath $realAccountsDir -Directory -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Name | Sort-Object)) -join "|"
    } else { "__MISSING__" }
    $realMetaHashBefore = if (Test-Path -LiteralPath $realMetaPath) {
        (Get-FileHash -LiteralPath $realMetaPath -Algorithm SHA256).Hash
    } else { "__MISSING__" }
    $realAutoHashBefore = if (Test-Path -LiteralPath $realAutoCfgPath) {
        (Get-FileHash -LiteralPath $realAutoCfgPath -Algorithm SHA256).Hash
    } else { "__MISSING__" }
    $realGiftHashBefore = if (Test-Path -LiteralPath $realGiftCfgPath) {
        (Get-FileHash -LiteralPath $realGiftCfgPath -Algorithm SHA256).Hash
    } else { "__MISSING__" }
    $realUseHashBefore = if (Test-Path -LiteralPath $realUseCfgPath) {
        (Get-FileHash -LiteralPath $realUseCfgPath -Algorithm SHA256).Hash
    } else { "__MISSING__" }
    $realMarketHashBefore = if (Test-Path -LiteralPath $realMarketCfgPath) {
        (Get-FileHash -LiteralPath $realMarketCfgPath -Algorithm SHA256).Hash
    } else { "__MISSING__" }
    $realConfigCountBefore = if (Test-Path -LiteralPath $realConfigDir) {
        @(Get-ChildItem -LiteralPath $realConfigDir -File -ErrorAction SilentlyContinue).Count
    } else { -1 }

    # Create isolated temp workspace
    New-Item -ItemType Directory -Path $script:TestTempRoot -Force | Out-Null
    $fakeGameDir = Join-Path $script:TestTempRoot "game_1"
    $fakeCfgDir  = Join-Path $script:TestTempRoot "config"
    $fakeAccDir  = Join-Path $script:TestTempRoot "Accounts"
    $fakeLogsDir = Join-Path $script:TestTempRoot "logs"

    New-Item -ItemType Directory -Path (Join-Path $fakeGameDir "MASS_Data\il2cpp_data\Metadata") -Force | Out-Null
    New-Item -ItemType Directory -Path (Join-Path $fakeGameDir "MASS_Data\StreamingAssets") -Force | Out-Null
    New-Item -ItemType Directory -Path (Join-Path $fakeGameDir "save") -Force | Out-Null
    New-Item -ItemType Directory -Path $fakeCfgDir -Force | Out-Null
    New-Item -ItemType Directory -Path (Join-Path $fakeAccDir "Acc_1\save") -Force | Out-Null
    New-Item -ItemType Directory -Path (Join-Path $fakeAccDir "Acc_2\save") -Force | Out-Null
    New-Item -ItemType Directory -Path $fakeLogsDir -Force | Out-Null

    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText((Join-Path $fakeGameDir "MASS.exe"), "FAKE_EXE", $utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $fakeGameDir "GameAssembly.dll"), "FAKE_DLL", $utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $fakeGameDir "MASS_Data\il2cpp_data\Metadata\global-metadata.dat"), "FAKE_META", $utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $fakeGameDir "MASS_Data\StreamingAssets\ls.dat"), "FAKE_LS", $utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $fakeCfgDir "game_path.txt"), $fakeGameDir, $utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $fakeCfgDir "accounts_meta.json"), '{"Acc_1":{"OnboardingMode":"GUEST","Idfa":"id1"},"Acc_2":{"OnboardingMode":"GUEST","Idfa":"id2"}}', $utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $script:TestTempRoot "Sandboxie.ini"), "[GlobalSettings]`r`n", $utf8NoBom)

    $env:ZIGP_TEST_MODE = "1"
    $Global:ToolRoot = $script:TestTempRoot

    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing

    # Dot-source layered modules directly (NEVER src\Main.ps1 which acquires single-instance mutex)
    $layeredModules = @(
        "src\Core\01_Config.ps1",
        "src\Core\02_Win32Native.ps1",
        "src\Engine\01_SaveParser.ps1",
        "src\Engine\02_BoxFlagSync.ps1",
        "src\Engine\03_ProxyEngine.ps1",
        "src\Engine\04_SandboxManager.ps1",
        "src\Engine\07_BulkAccountEngine.ps1",
        "src\Engine\05_SystemOptimizer.ps1",
        "src\Engine\06_AutoUpdater.ps1",
        "src\Bots\01_TelemetryState.ps1",
        "src\Bots\02_WorldBot.ps1",
        "src\Bots\03_CityEconomyBot.ps1",
        "src\Bots\04_RewardAllianceBot.ps1",
        "src\Bots\05_CommanderRiftBot.ps1",
        "src\Bots\06_VisualTreesData.ps1",
        "src\Bots\07_AutoMarketBot.ps1",
        "src\Bots\08_AccountOpsBot.ps1",
        "src\UI\01_UiComponents.ps1",
        "src\UI\02_AccountDialogs.ps1",
        "src\UI\03_FeatureDialogs.ps1",
        "src\UI\04_StrategyDialogs.ps1",
        "src\UI\07_OrderDialogs.ps1",
        "src\UI\08_BoxContextDialogs.ps1",
        "src\UI\05_MainForm.ps1",
        "src\UI\06_Orchestrator.ps1"
    )
    foreach ($relMod in $layeredModules) {
        $modFull = Join-Path $script:AppRoot $relMod
        if (-not (Test-Path -LiteralPath $modFull)) {
            throw "Required module missing for tests: $modFull"
        }
        . $modFull
    }

    # Re-pin isolated paths defensively after dot-sourcing
    $ToolRoot = $script:TestTempRoot
    $ConfigRoot = $fakeCfgDir
    $AccountsRoot = $fakeAccDir
    $LogsRoot = $fakeLogsDir
    $MetaFile = Join-Path $ConfigRoot "accounts_meta.json"
    $script:SandboxieIniPath = Join-Path $script:TestTempRoot "Sandboxie.ini"
    $script:AutomationCfgPath = Join-Path $ConfigRoot "automation_config.json"
    $script:GiftConfigFile = Join-Path $ConfigRoot "gift_config.json"
    $script:AutoUseConfigFile = Join-Path $ConfigRoot "autouse_config.json"
    $script:MarketConfigFile = Join-Path $ConfigRoot "market_config.json"
    $script:BuildConfigFile  = Join-Path $ConfigRoot "build_config.json"
    $script:BotLogFile = Join-Path $LogsRoot "bot_activity.log"
    if ("RoKAsyncEngine" -as [type]) {
        [RoKAsyncEngine]::StopBackgroundMonitor()
    }
    if ("RoKWin32" -as [type]) {
        try { [RoKWin32]::SyncAutoArranger($false, "HORIZONTAL", 0, 0, $true, "", $false) } catch {}
    }

    function Reset-AllMergedTestState {
        $script:SyncingChecks = $true
        try {
            foreach ($cb in @(
                $chkAutoFarm, $chkAutoMarket, $chkAutoUse,
                $chkAutoBarb, $chkExploreFogCave, $chkAutoTrain, $chkAutoCommander, $chkAutoRift,
                $chkAutoBuild, $chkAutoResearch, $chkAutoAlliance, $chkAutoClan,
                $chkRotateChars, $chkCreateAccPhone, $chkAutoEvent
            )) {
                if ($null -ne $cb) { $cb.SetCheckedSilent($false) }
            }
        } finally {
            $script:SyncingChecks = $false
        }
        $script:FarmConfig.Enabled       = $true
        $script:FarmConfig.FarmFood      = $true
        $script:FarmConfig.FarmWood      = $true
        $script:FarmConfig.FarmStone     = $true
        $script:FarmConfig.FarmGold      = $true
        $script:FarmConfig.TerritoryMode = 1
        $script:FarmConfig.MaxDistKm     = 50
        $script:FarmConfig.MinRssRemain  = 100

        $script:HarvestConfig.Enabled      = $true
        $script:HarvestConfig.HarvestFood  = $true
        $script:HarvestConfig.HarvestWood  = $true
        $script:HarvestConfig.HarvestStone = $true
        $script:HarvestConfig.HarvestGold  = $true

        $script:ScoutConfig.Enabled                = $true
        $script:ScoutConfig.MaximizeAllScouts      = $true
        $script:ScoutConfig.MaxScoutsInCamp        = 2
        $script:ScoutConfig.WaitReportCompletion   = $true
        $script:ScoutConfig.FallbackRecheckSeconds = 120

        $script:CaveConfig.Enabled   = $true
        $script:CaveConfig.CaveHigh  = $true
        $script:CaveConfig.CaveMed   = $true
        $script:CaveConfig.CaveLow   = $true
        $script:CaveConfig.ClaimVil  = $true
        $script:CaveConfig.ClaimMail = $true
        $script:CaveConfig.MaxScouts = 0

        $script:GiftConfig.Enabled    = $true
        $script:GiftConfig.ClaimMain  = $true
        $script:GiftConfig.ClaimSide  = $true
        $script:GiftConfig.ClaimDaily = $true
        $script:GiftConfig.ClaimVip   = $true

        $script:AutoUseConfig.Enabled         = $true
        $script:AutoUseConfig.UseChest        = $true
        $script:AutoUseConfig.UseSelectResBox = $true
        $script:AutoUseConfig.UseResPackBox   = $true
        $script:AutoUseConfig.UseResChest     = $true
        $script:AutoUseConfig.UseSilverKey    = $true
        $script:AutoUseConfig.UseGoldKey      = $true
        $script:AutoUseConfig.UseFood         = $true
        $script:AutoUseConfig.UseWood         = $true
        $script:AutoUseConfig.UseStone        = $true
        $script:AutoUseConfig.UseGold         = $true
        $script:AutoUseConfig.UseGem          = $true
        $script:AutoUseConfig.UseBuilder2     = $true
        $script:AutoUseConfig.UseVip          = $true
        $script:AutoUseConfig.BuffGather      = $true
        $script:AutoUseConfig.BuffProdFood   = $false
        $script:AutoUseConfig.BuffProdWood   = $false
        $script:AutoUseConfig.BuffProdStone  = $false
        $script:AutoUseConfig.BuffProdGold   = $false
        $script:AutoUseConfig.BuffShield     = $false
        $script:AutoUseConfig.BuffAntiScout  = $false
        $script:AutoUseConfig.BuffAttack     = $false
        $script:AutoUseConfig.BuffDefense    = $false
        $script:AutoUseConfig.BuffArmyCap    = $false

        foreach ($cacheMap in @(
            $script:AutoFogAppliedBoxes, $script:AutoFogDisabledBoxes,
            $script:AutoCaveAppliedBoxes, $script:AutoFarmAppliedBoxes,
            $script:AutoHarvestAppliedBoxes, $script:AutoGiftAppliedBoxes,
            $script:AutoUseAppliedBoxes, $script:AutoBuildAppliedBoxes,
            $script:AutoResearchAppliedBoxes, $script:AutoCommanderAppliedBoxes,
            $script:AutoRiftAppliedBoxes, $script:AutoAllianceAppliedBoxes,
            $script:AutoClanAppliedBoxes, $script:AutoMarketAppliedBoxes,
            $script:AutoBarbAppliedBoxes, $script:AutoEventAppliedBoxes,
            $script:AutoRotateAppliedBoxes, $script:AutoTutAppliedBoxes
        )) {
            if ($cacheMap -is [hashtable]) { $cacheMap.Clear() }
        }
        if (Get-Command Clear-AllBoxesPureManualMode -ErrorAction SilentlyContinue) {
            Clear-AllBoxesPureManualMode
        }
        Disable-AllBoxesAllAutomationFlags
        Update-LeftFuncCards
    }

    Describe "Project Standards: AST Parse & 7-bit ASCII Compliance" {
        It "Passes 0 AST parse errors, 0 UTF-8 BOMs, and 0 non-ASCII bytes across Zigp\src\, Build\, Zigp\tools\, and Build\tests\" {
            $scanDirs = @(
                (Join-Path $script:AppRoot "src"),
                $script:BuildDir,
                (Join-Path $script:AppRoot "tools"),
                $script:TestsDir
            )
            $psFiles = @(Get-ChildItem -Path $scanDirs -Filter "*.ps1" -Recurse -ErrorAction SilentlyContinue | Where-Object {
                $_.FullName -notmatch '\\(\.agents|docs|dist|Installer|archive)\\'
            })
            $psFiles.Count | Should BeGreaterThan 10
            $badFiles = @()
            foreach ($f in $psFiles) {
                $tokens = $null
                $errors = $null
                [void][System.Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$tokens, [ref]$errors)
                if ($errors.Count -gt 0) {
                    $badFiles += "AST:$($f.Name):$($errors[0].Message)"
                }
                $bytes = [System.IO.File]::ReadAllBytes($f.FullName)
                if ($bytes.Length -ge 3 -and $bytes[0] -eq 239 -and $bytes[1] -eq 187 -and $bytes[2] -eq 191) {
                    $badFiles += "BOM:$($f.Name)"
                }
                $nonAscii = @($bytes | Where-Object { $_ -gt 127 }).Count
                if ($nonAscii -gt 0) {
                    $badFiles += "NON_ASCII($nonAscii):$($f.Name)"
                }
            }
            ($badFiles -join "; ") | Should Be ""
        }
    }

    Describe "MainForm Tree Structure, Labels & Counters" {
        BeforeEach {
            Reset-AllMergedTestState
        }

        It "Reduces KHAI_THAC to 3 items (Auto Di Farm, Auto Cho, Auto Su Dung) and QUAN_DOI to 5 items (with Do Suong & Do Hang)" {
            $gKhaiThac = $script:FuncGroupMap["KHAI_THAC"]
            $gQuanDoi  = $script:FuncGroupMap["QUAN_DOI"]
            $gKhaiThac | Should Not BeNullOrEmpty
            $gQuanDoi  | Should Not BeNullOrEmpty

            $gKhaiThac.Items.Count | Should Be 3
            $ktTitles = @($gKhaiThac.Items | ForEach-Object { [string]$_.CheckBox.Title })
            $ktTitles[0] | Should Be (U "Auto \u0110i Farm")
            $ktTitles[1] | Should Be (U "Auto Ch\u1ee3")
            $ktTitles[2] | Should Be (U "Auto S\u1eed D\u1ee5ng")
            ($ktTitles -contains (U "Auto Thu Ho\u1ea1ch")) | Should Be $false
            ($ktTitles -contains (U "Auto Nh\u1eadn Qu\u00e0")) | Should Be $false

            $gQuanDoi.Items.Count | Should Be 5
            $qdTitles = @($gQuanDoi.Items | ForEach-Object { [string]$_.CheckBox.Title })
            $qdTitles[0] | Should Be (U "Auto \u0110\u00e1nh Qu\u00e1i")
            $qdTitles[1] | Should Be (U "D\u00f2 S\u01b0\u01a1ng & D\u00f2 Hang")
            $qdTitles[2] | Should Be (U "Auto Luy\u1ec7n L\u00ednh")
            $qdTitles[3] | Should Be (U "Auto Ch\u1ec9 Huy")
            $qdTitles[4] | Should Be (U "PB Con \u0110\u01b0\u1eddng B\u00e1o Th\u00f9")
            ($qdTitles -contains (U "D\u00f2 S\u01b0\u01a1ng")) | Should Be $false
            ($qdTitles -contains (U "D\u00f2 Hang & Qu\u00e0 L\u00e0ng")) | Should Be $false

            $gKhaiThac.CountLabel.Text | Should Be "0/3"
            $gQuanDoi.CountLabel.Text  | Should Be "0/5"

            $chkAutoFarm        | Should Not BeNullOrEmpty
            $btnFarmGear        | Should Not BeNullOrEmpty
            $chkAutoUse         | Should Not BeNullOrEmpty
            $btnAutoUseGear     | Should Not BeNullOrEmpty
            $chkExploreFogCave  | Should Not BeNullOrEmpty
            $btnFogCaveGear     | Should Not BeNullOrEmpty

            # Legacy separate checkbox variables must not exist in UI
            (Get-Variable -Name "chkAutoHarvest" -ValueOnly -ErrorAction SilentlyContinue) | Should BeNullOrEmpty
            (Get-Variable -Name "chkAutoGift"    -ValueOnly -ErrorAction SilentlyContinue) | Should BeNullOrEmpty
            (Get-Variable -Name "chkExploreFog"  -ValueOnly -ErrorAction SilentlyContinue) | Should BeNullOrEmpty
            (Get-Variable -Name "chkExploreCave" -ValueOnly -ErrorAction SilentlyContinue) | Should BeNullOrEmpty
        }

        It "Updates group counters and combined gear tooltips via Update-LeftFuncCards" {
            $script:SyncingChecks = $true
            $chkAutoFarm.Checked = $true
            $chkAutoUse.Checked = $true
            $chkExploreFogCave.Checked = $true
            $script:SyncingChecks = $false
            Update-LeftFuncCards

            $script:FuncGroupMap["KHAI_THAC"].CountLabel.Text | Should Be "2/3"
            $script:FuncGroupMap["QUAN_DOI"].CountLabel.Text  | Should Be "1/5"
            $uiToolTip.GetToolTip($btnFarmGear)    | Should Match "Farm"
            $uiToolTip.GetToolTip($btnAutoUseGear) | Should Match "Buff"
            $uiToolTip.GetToolTip($btnFogCaveGear) | Should Match "Hang|l\u00ednh"
        }
    }

    Describe "Config Schema & Backward Compatibility" {
        BeforeEach {
            Reset-AllMergedTestState
        }

        It "Defaults Enabled to true when loading legacy automation_config.json, gift_config.json, and autouse_config.json without Enabled" {
            $legacyAuto = @{
                Scout   = @{ MaximizeAllScouts = $false; MaxScoutsInCamp = 3; WaitReportCompletion = $false; FallbackRecheckSeconds = 240 }
                Cave    = @{ CaveHigh = $true; CaveMed = $false; CaveLow = $false; ClaimVil = $false; ClaimMail = $true; MaxScouts = 2 }
                Farm    = @{ FarmFood = $true; FarmWood = $true; FarmStone = $false; FarmGold = $false; TerritoryMode = 2; MaxDistKm = 75; MinRssRemain = 5000 }
                Harvest = @{ HarvestFood = $true; HarvestWood = $false; HarvestStone = $false; HarvestGold = $true }
            } | ConvertTo-Json -Depth 4
            [System.IO.File]::WriteAllText($script:AutomationCfgPath, $legacyAuto, $utf8NoBom)

            $legacyGift = @{
                ClaimQuests = $false
                ClaimDaily  = $true
            } | ConvertTo-Json -Depth 3
            [System.IO.File]::WriteAllText($script:GiftConfigFile, $legacyGift, $utf8NoBom)

            $legacyUse = @{
                UseChest   = $false
                BuffAttack = $true
            } | ConvertTo-Json -Depth 3
            [System.IO.File]::WriteAllText($script:AutoUseConfigFile, $legacyUse, $utf8NoBom)

            # Force false in-memory Enabled first to prove loader restores default $true when absent in JSON
            $script:FarmConfig.Enabled    = $false
            $script:HarvestConfig.Enabled = $false
            $script:ScoutConfig.Enabled   = $false
            $script:CaveConfig.Enabled    = $false
            $script:GiftConfig.Enabled    = $false
            $script:AutoUseConfig.Enabled = $false

            Load-AutomationConfigsFromDisk
            Load-GiftConfigFromDisk
            Load-AutoUseConfigFromDisk

            [bool]$script:FarmConfig.Enabled    | Should Be $true
            [bool]$script:HarvestConfig.Enabled | Should Be $true
            [bool]$script:ScoutConfig.Enabled   | Should Be $true
            [bool]$script:CaveConfig.Enabled    | Should Be $true
            [bool]$script:GiftConfig.Enabled    | Should Be $true
            [bool]$script:AutoUseConfig.Enabled | Should Be $true

            $script:FarmConfig.MaxDistKm      | Should Be 75
            $script:FarmConfig.MinRssRemain   | Should Be 5000
            $script:FarmConfig.TerritoryMode  | Should Be 2
            $script:FarmConfig.FarmGold       | Should Be $false
            $script:HarvestConfig.HarvestWood | Should Be $false
            $script:ScoutConfig.MaxScoutsInCamp | Should Be 3
            $script:CaveConfig.ClaimVil       | Should Be $false
            $script:CaveConfig.MaxScouts      | Should Be 2
            $script:GiftConfig.ClaimMain      | Should Be $false
            $script:GiftConfig.ClaimSide      | Should Be $false
            $script:GiftConfig.ClaimDaily     | Should Be $true
            $script:GiftConfig.ClaimVip       | Should Be $true
            $script:AutoUseConfig.UseChest    | Should Be $false
            $script:AutoUseConfig.BuffAttack  | Should Be $true
        }

        It "Persists Enabled = false across Save and Load round-trip for all merged sections" {
            $script:HarvestConfig.Enabled = $false
            $script:CaveConfig.Enabled    = $false
            $script:GiftConfig.Enabled    = $false
            Save-AutomationConfigsToDisk
            Save-GiftConfigToDisk
            Save-AutoUseConfigToDisk

            # Flip in memory then reload from disk
            $script:HarvestConfig.Enabled = $true
            $script:CaveConfig.Enabled    = $true
            $script:GiftConfig.Enabled    = $true
            Load-AutomationConfigsFromDisk
            Load-GiftConfigFromDisk
            Load-AutoUseConfigFromDisk

            [bool]$script:HarvestConfig.Enabled | Should Be $false
            [bool]$script:CaveConfig.Enabled    | Should Be $false
            [bool]$script:GiftConfig.Enabled    | Should Be $false
            [bool]$script:FarmConfig.Enabled    | Should Be $true
            [bool]$script:ScoutConfig.Enabled   | Should Be $true
            [bool]$script:AutoUseConfig.Enabled | Should Be $true
        }
    }

    Describe "Unified Feature Dialogs (-TestNoShow), Layout Bounds, Sub-Enable Guard & Wrappers" {
        BeforeEach {
            Reset-AllMergedTestState
        }

        It "Builds Show-FarmConfigDialog cleanly within bounds, saves sub-enable + fields, enforces primary invariant, resets, and supports Show-HarvestConfigDialog wrapper" {
            $res = Show-FarmConfigDialog -TestNoShow
            try {
                $res | Should Not BeNullOrEmpty
                $res.Dialog | Should Not BeNullOrEmpty
                $res.SaveButton | Should Not BeNullOrEmpty
                $res.CancelButton | Should Not BeNullOrEmpty
                Assert-DialogLayoutWithinBounds $res.Dialog

                $cFarmEn = $res.Controls["FarmEnable"]
                $cHarvEn = $res.Controls["HarvestEnable"]
                $cGold   = $res.Controls["FarmGold"]
                $cFarmEn | Should Not BeNullOrEmpty
                $cHarvEn | Should Not BeNullOrEmpty
                $cGold   | Should Not BeNullOrEmpty

                $chkAutoFarm.Checked = $true
                $cFarmEn.Checked = $true
                $cHarvEn.Checked = $false
                $cGold.Checked   = $false
                $res.Controls.ContainsKey("MaxDistKm") | Should Be $true
                $res.Controls["MaxDistKm"].Value = 80
                & $res.SaveAction

                [bool]$script:FarmConfig.Enabled    | Should Be $true
                [bool]$script:HarvestConfig.Enabled | Should Be $false
                [bool]$script:FarmConfig.FarmGold   | Should Be $false
                [int]$script:FarmConfig.MaxDistKm   | Should Be 80
                (Join-Path $fakeAccDir "Acc_1\save\autofarm.on")    | Should Exist
                (Join-Path $fakeAccDir "Acc_1\save\autoharvest.on") | Should Not Exist

                $diskAuto = [System.IO.File]::ReadAllText($script:AutomationCfgPath, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
                [bool]$diskAuto.Harvest.Enabled | Should Be $false
                [int]$diskAuto.Farm.MaxDistKm   | Should Be 80
            } finally {
                if ($res -and $res.Dialog) { $res.Dialog.Dispose() }
            }

            # Invariant guard: unchecking both Farm & Harvest forces primary Farm.Enabled = $true
            $resInv = Show-FarmConfigDialog -TestNoShow
            try {
                $cFarmEn = $resInv.Controls["FarmEnable"]
                $cHarvEn = $resInv.Controls["HarvestEnable"]
                $chkAutoFarm.Checked = $true
                $cFarmEn.Checked = $false
                $cHarvEn.Checked = $false
                & $resInv.SaveAction

                [bool]$script:FarmConfig.Enabled    | Should Be $true
                [bool]$script:HarvestConfig.Enabled | Should Be $false
                (Join-Path $fakeAccDir "Acc_1\save\autofarm.on") | Should Exist

                & $resInv.ResetAction
                [bool]$cFarmEn.Checked | Should Be $true
                [bool]$cHarvEn.Checked | Should Be $true
                [int]$resInv.Controls["MaxDistKm"].Value | Should Be 50
            } finally {
                if ($resInv -and $resInv.Dialog) { $resInv.Dialog.Dispose() }
            }

            # Legacy wrapper verification
            $cmdHarv = Get-Command Show-HarvestConfigDialog -ErrorAction SilentlyContinue
            $cmdHarv | Should Not BeNullOrEmpty
            if ($cmdHarv.Parameters.ContainsKey("TestNoShow")) {
                $wRes = Show-HarvestConfigDialog -TestNoShow
                try {
                    $wRes.Dialog | Should Not BeNullOrEmpty
                    $wRes.Dialog.Text | Should Match "khai th"
                } finally {
                    if ($wRes -and $wRes.Dialog) { $wRes.Dialog.Dispose() }
                }
            }
        }

        It "Builds Show-AutoUseConfigDialog cleanly within bounds (compact single screen), saves Use+Gift, enforces primary invariant, resets, and supports Show-GiftConfigDialog wrapper" {
            $res = Show-AutoUseConfigDialog -TestNoShow
            try {
                $res | Should Not BeNullOrEmpty
                $res.Dialog | Should Not BeNullOrEmpty
                $res.SaveButton | Should Not BeNullOrEmpty
                $res.ResetButton | Should Not BeNullOrEmpty
                $res.RunNowButton | Should Not BeNullOrEmpty
                Assert-DialogLayoutWithinBounds $res.Dialog

                $cUseEn  = $res.Controls["UseEnable"]
                $cGiftEn = $res.Controls["GiftEnable"]
                $cMaster = $res.Controls["MasterEnable"]
                $cBuffAtk = $res.Controls["BuffAttack"]
                $cUseEn   | Should Not BeNullOrEmpty
                $cGiftEn  | Should Not BeNullOrEmpty
                $cMaster  | Should Not BeNullOrEmpty
                $cBuffAtk | Should Not BeNullOrEmpty

                $cMaster.Checked  = $true
                $cUseEn.Checked   = $true
                $cGiftEn.Checked  = $false
                $cBuffAtk.Checked = $true
                & $res.SaveAction

                [bool]$script:AutoUseConfig.Enabled    | Should Be $true
                [bool]$script:AutoUseConfig.BuffAttack | Should Be $true
                [bool]$script:GiftConfig.Enabled       | Should Be $false
                [bool]$chkAutoUse.Checked              | Should Be $true
                (Join-Path $fakeAccDir "Acc_1\save\autouse.on")  | Should Exist
                (Join-Path $fakeAccDir "Acc_1\save\autogift.on") | Should Not Exist

                $diskGift = [System.IO.File]::ReadAllText($script:GiftConfigFile, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
                [bool]$diskGift.Enabled | Should Be $false
                $diskUse  = [System.IO.File]::ReadAllText($script:AutoUseConfigFile, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
                [bool]$diskUse.Enabled    | Should Be $true
                [bool]$diskUse.BuffAttack | Should Be $true
            } finally {
                if ($res -and $res.Dialog) { $res.Dialog.Dispose() }
            }

            # Invariant guard: unchecking both AutoUse & Gift forces primary AutoUse.Enabled = $true
            $resInv = Show-AutoUseConfigDialog -TestNoShow
            try {
                $cUseEn  = $resInv.Controls["UseEnable"]
                $cGiftEn = $resInv.Controls["GiftEnable"]
                $resInv.Controls["MasterEnable"].Checked = $true
                $cUseEn.Checked  = $false
                $cGiftEn.Checked = $false
                & $resInv.SaveAction

                [bool]$script:AutoUseConfig.Enabled | Should Be $true
                [bool]$script:GiftConfig.Enabled    | Should Be $false
                (Join-Path $fakeAccDir "Acc_1\save\autouse.on") | Should Exist

                & $resInv.ResetAction
                [bool]$cUseEn.Checked  | Should Be $true
                [bool]$cGiftEn.Checked | Should Be $true
            } finally {
                if ($resInv -and $resInv.Dialog) { $resInv.Dialog.Dispose() }
            }

            $cmdGift = Get-Command Show-GiftConfigDialog -ErrorAction SilentlyContinue
            $cmdGift | Should Not BeNullOrEmpty
                if ($cmdGift.Parameters.ContainsKey("TestNoShow")) {
                    $wRes = Show-GiftConfigDialog -TestNoShow
                    try {
                        $wRes.Dialog | Should Not BeNullOrEmpty
                        $wRes.Dialog.Text | Should Match 'S\u1eed D\u1ee5ng'
                    } finally {
                        if ($wRes -and $wRes.Dialog) { $wRes.Dialog.Dispose() }
                    }
                }
            }

        It "Renders 3 clean AutoUse groups (Tai nguyen, Buff, Khac) + Gift with game icons, full resource box toggles, and direct buff sync" {
            $res = Show-AutoUseConfigDialog -TestNoShow
            try {
                Assert-DialogLayoutWithinBounds $res.Dialog
                $res.Controls["ResCard"]   | Should Not BeNullOrEmpty
                $res.Controls["BuffCard"]  | Should Not BeNullOrEmpty
                $res.Controls["OtherCard"] | Should Not BeNullOrEmpty
                $res.Controls["GiftCard"]  | Should Not BeNullOrEmpty
                $res.Controls.ContainsKey("SpdCard")          | Should Be $false
                $res.Controls.ContainsKey("GatherModeSelect") | Should Be $false

                $checkRows = @(Find-ControlsRecursive $res.Dialog | Where-Object { $_.GetType().FullName -eq "RoKMinimalUi.RoKCheckRow" })
                $checkRows.Count | Should Be 29
                foreach ($cr in $checkRows) {
                    $cr.IconImage | Should Not BeNullOrEmpty
                    @($cr.Left -in @(10, 178, 220, 346, 514)) | Should Be $true
                }

                $res.Controls["MasterEnable"].Checked    = $true
                $res.Controls["UseSelectResBox"].Checked = $true
                $res.Controls["UseResPackBox"].Checked   = $false
                $res.Controls["UseResChest"].Checked     = $true
                $res.Controls["BuffGather"].Checked      = $true
                $res.Controls["BuffAntiScout"].Checked   = $true
                & $res.SaveAction

                [bool]$script:AutoUseConfig.UseSelectResBox | Should Be $true
                [bool]$script:AutoUseConfig.UseResPackBox   | Should Be $false
                [bool]$script:AutoUseConfig.UseResChest     | Should Be $true
                [bool]$script:AutoUseConfig.BuffGather      | Should Be $true
                [bool]$script:AutoUseConfig.BuffAntiScout   | Should Be $true
                $cfgTxt = [System.IO.File]::ReadAllText((Join-Path $fakeAccDir "Acc_1\save\autouse_cfg.txt"), [System.Text.Encoding]::ASCII)
                $cfgTxt | Should Match "RES_SELECT=1"
                $cfgTxt | Should Match "RES_BOX=0"
                $cfgTxt | Should Match "RES_CHEST=1"
                $cfgTxt | Should Match "B_GATHER=1"
                $cfgTxt | Should Match "B_ANTISCOUT=1"
                ($cfgTxt -match "SPD_BUILD") | Should Be $false
            } finally {
                if ($res -and $res.Dialog) { $res.Dialog.Dispose() }
            }
        }

        It "Builds compact Show-MarketConfigDialog cleanly within bounds, applies R1 UI cleanup, and saves UseFood..UseCoin + 4 groups + buff caps" {
            if (Test-Path -LiteralPath $script:MarketConfigFile) {
                Remove-Item -LiteralPath $script:MarketConfigFile -Force -ErrorAction SilentlyContinue
            }
            $script:MarketConfig.BuyWithRss    = $true
            $script:MarketConfig.BuyWithGem    = $false
            $script:MarketConfig.FreeRefresh   = $true
            $script:MarketConfig.UseFood       = $true
            $script:MarketConfig.UseWood       = $true
            $script:MarketConfig.UseStone      = $true
            $script:MarketConfig.UseCoin       = $true
            $script:MarketConfig.MinGemReserve = 5000
            $script:MarketConfig.Groups        = New-DefaultMarketGroupsMap
            $script:MarketConfig.BuffCaps      = New-DefaultMarketBuffCapsMap
            $chkAutoMarket.Checked = $true

            $res = Show-MarketConfigDialog -TestNoShow
            try {
                $res | Should Not BeNullOrEmpty
                $res.Dialog | Should Not BeNullOrEmpty
                $res.SaveButton | Should Not BeNullOrEmpty
                $res.CancelButton | Should Not BeNullOrEmpty
                $res.ContainsKey("RunNowButton") | Should Be $false

                Assert-DialogLayoutWithinBounds $res.Dialog
                Assert-DialogNoSiblingOverlaps $res.Dialog

                $res.Controls.CbBuyRss.Title | Should Be (U "Mua B\u1eb1ng RSS")
                [string]::IsNullOrWhiteSpace($res.Controls.CbBuyGem.Title)  | Should Be $false
                [string]::IsNullOrWhiteSpace($res.Controls.CbFreeRef.Title) | Should Be $false

                $res.Controls.RssTypeChecks.Count | Should Be 4
                $expectedRssNames = @("UseFood", "UseWood", "UseStone", "UseCoin")
                for ($ri = 0; $ri -lt 4; $ri++) {
                    $rc = $res.Controls.RssTypeChecks[$ri]
                    $rc | Should Not BeNullOrEmpty
                    [string]$rc.Title | Should Be ""
                    $rc.IconImage | Should Not BeNullOrEmpty
                    [string]$rc.AccessibleName | Should Be $expectedRssNames[$ri]
                }

                $res.Controls.BuffRows.Count | Should Be 11
                foreach ($bf in $script:MarketBuffFamilies) {
                    $bk = [string]$bf.Key
                    $br = $res.Controls.BuffRows[$bk]
                    $br | Should Not BeNullOrEmpty
                    [string]::IsNullOrWhiteSpace([string]$br.Check.Title) | Should Be $false
                    $br.Check.IconImage | Should Not BeNullOrEmpty
                }

                $allCtrls = Find-ControlsRecursive $res.Dialog
                $grpLabels = @($allCtrls | Where-Object {
                    ($_ -is [System.Windows.Forms.Label]) -and $_.Left -eq 38
                } | Sort-Object Top)
                $grpLabels.Count | Should Be 4
                $expectedGroupTitles = @(
                    (U "T\u00e0i nguy\u00ean"),
                    (U "T\u0103ng t\u1ed1c"),
                    "Buff",
                    (U "Kh\u00e1c")
                )
                for ($gi = 0; $gi -lt 4; $gi++) {
                    [string]$grpLabels[$gi].Text | Should Be $expectedGroupTitles[$gi]
                    ([string]$grpLabels[$gi].Text -match '^[1-4]\.\s') | Should Be $false
                }

                $forbiddenRe = "(" + [regex]::Escape((U "Ch\u1ecdn h\u1ebft")) + "|" + [regex]::Escape((U "B\u1ecf h\u1ebft")) + "|" + [regex]::Escape((U "Ch\u1ea1y ngay")) + ")"
                foreach ($ctrl in $allCtrls) {
                    ([string]$ctrl.Text -match $forbiddenRe) | Should Be $false
                    if ($null -ne $ctrl.PSObject.Properties["Title"]) {
                        ([string]$ctrl.Title -match $forbiddenRe) | Should Be $false
                    }
                    if ($null -ne $ctrl.PSObject.Properties["Subtitle"]) {
                        ([string]$ctrl.Subtitle -match $forbiddenRe) | Should Be $false
                    }
                }

                $res.Controls.CbBuyRss.Checked  = $true
                $res.Controls.CbBuyGem.Checked  = $false
                $res.Controls.RssTypeChecks[0].Checked = $false
                $res.Controls.RssTypeChecks[1].Checked = $true
                $res.Controls.RssTypeChecks[2].Checked = $false
                $res.Controls.RssTypeChecks[3].Checked = $true
                $res.Controls.GroupModes["RES"].RssMode = 2
                $res.Controls.GroupModes["SPD"].GemMode = 1
                $res.Controls.BuffRows["GATHER"].Check.Checked = $true
                $res.Controls.BuffRows["GATHER"].Stepper.SetValueSilent(7)
                $res.Controls.BuffRows["SHIELD"].Check.Checked = $false
                & $res.SaveAction

                $script:MarketConfig.UseFood = $true
                $script:MarketConfig.Groups["RES"].RssMode = 0
                $script:MarketConfig.BuffCaps["GATHER"] = 0
                Load-MarketConfigFromDisk

                [bool]$script:MarketConfig.BuyWithRss | Should Be $true
                [bool]$script:MarketConfig.BuyWithGem | Should Be $false
                [bool]$script:MarketConfig.UseFood    | Should Be $false
                [bool]$script:MarketConfig.UseWood    | Should Be $true
                [bool]$script:MarketConfig.UseStone   | Should Be $false
                [bool]$script:MarketConfig.UseCoin    | Should Be $true
                [int]$script:MarketConfig.Groups["RES"].RssMode | Should Be 2
                [int]$script:MarketConfig.Groups["SPD"].GemMode | Should Be 1
                [int]$script:MarketConfig.BuffCaps["GATHER"]    | Should Be 7
                [int]$script:MarketConfig.BuffCaps["SHIELD"]    | Should Be 0

                $mktCfgTxt = [System.IO.File]::ReadAllText((Join-Path $fakeAccDir "Acc_1\save\automarket_cfg.txt"), [System.Text.Encoding]::ASCII)
                $mktCfgTxt | Should Match "USE_FOOD=0"
                $mktCfgTxt | Should Match "USE_WOOD=1"
                $mktCfgTxt | Should Match "USE_STONE=0"
                $mktCfgTxt | Should Match "USE_COIN=1"
                $mktCfgTxt | Should Match "CAT=1:2:0"
                $mktCfgTxt | Should Match "CAT=2:1:1"
                $mktCfgTxt | Should Match "CAP_GRP=122,112:7"
                $mktCfgTxt | Should Match "CAP_GRP=49,53,50,51:0"
            } finally {
                if ($res -and $res.Dialog) { $res.Dialog.Dispose() }
            }
        }

        It "Builds Show-ScoutCaveConfigDialog cleanly within bounds, saves Fog+Cave, enforces primary invariant, resets, and supports Show-ScoutConfigDialog / Show-CaveConfigDialog wrappers" {
            $res = Show-ScoutCaveConfigDialog -TestNoShow
            try {
                $res | Should Not BeNullOrEmpty
                $res.Dialog | Should Not BeNullOrEmpty
                $res.Banner | Should Not BeNullOrEmpty
                $res.SaveButton | Should Not BeNullOrEmpty
                $res.ResetButton | Should Not BeNullOrEmpty
                $res.RunNowButton | Should Not BeNullOrEmpty
                Assert-DialogLayoutWithinBounds $res.Dialog

                $cFogEn  = Find-CheckRowByTitlePattern $res.Dialog 'B\u1eadt Auto D\u00f2 S\u01b0\u01a1ng'
                $cCaveEn = Find-CheckRowByTitlePattern $res.Dialog 'B\u1eadt Auto D\u00f2 Hang'
                $cCaveLo = Find-CheckRowByTitlePattern $res.Dialog 'Hang Th\u1ea5p|Th\u1ea5p'
                $cFogEn  | Should Not BeNullOrEmpty
                $cCaveEn | Should Not BeNullOrEmpty
                $cCaveLo | Should Not BeNullOrEmpty

                $res.Banner.MasterChecked = $true
                $cFogEn.Checked  = $true
                $cCaveEn.Checked = $false
                $cCaveLo.Checked = $false
                & $res.SaveAction

                [bool]$script:ScoutConfig.Enabled | Should Be $true
                [bool]$script:CaveConfig.Enabled  | Should Be $false
                [bool]$script:CaveConfig.CaveLow  | Should Be $false
                [bool]$chkExploreFogCave.Checked  | Should Be $true
                (Join-Path $fakeAccDir "Acc_1\save\autofog.on")  | Should Exist
                (Join-Path $fakeAccDir "Acc_1\save\autocave.on") | Should Not Exist
            } finally {
                if ($res -and $res.Dialog) { $res.Dialog.Dispose() }
            }

            # Invariant guard: unchecking both Fog & Cave forces primary Scout.Enabled = $true
            $resInv = Show-ScoutCaveConfigDialog -TestNoShow
            try {
                $cFogEn  = Find-CheckRowByTitlePattern $resInv.Dialog 'B\u1eadt Auto D\u00f2 S\u01b0\u01a1ng'
                $cCaveEn = Find-CheckRowByTitlePattern $resInv.Dialog 'B\u1eadt Auto D\u00f2 Hang'
                $resInv.Banner.MasterChecked = $true
                $cFogEn.Checked  = $false
                $cCaveEn.Checked = $false
                & $resInv.SaveAction

                [bool]$script:ScoutConfig.Enabled | Should Be $true
                [bool]$script:CaveConfig.Enabled  | Should Be $false
                (Join-Path $fakeAccDir "Acc_1\save\autofog.on") | Should Exist

                & $resInv.ResetAction
                [bool]$cFogEn.Checked  | Should Be $true
                [bool]$cCaveEn.Checked | Should Be $true
            } finally {
                if ($resInv -and $resInv.Dialog) { $resInv.Dialog.Dispose() }
            }

            foreach ($wName in @("Show-ScoutConfigDialog", "Show-CaveConfigDialog")) {
                $cmdW = Get-Command $wName -ErrorAction SilentlyContinue
                $cmdW | Should Not BeNullOrEmpty
                if ($cmdW.Parameters.ContainsKey("TestNoShow")) {
                    $wRes = & $wName -TestNoShow
                    try {
                        $wRes.Dialog | Should Not BeNullOrEmpty
                        $wRes.Banner.TitleText | Should Match 'D\u00f2 S\u01b0\u01a1ng'
                    } finally {
                        if ($wRes -and $wRes.Dialog) { $wRes.Dialog.Dispose() }
                    }
                }
            }
        }

        It "Executes RunNowAction on all 3 unified dialogs without running disabled sub-engines" {
            Mock Get-RunningAccountProcesses { return @{ "Acc_1" = @{ PID = 99999; Handle = [IntPtr]::Zero } } }
            $script:RunNowCalled = New-Object System.Collections.ArrayList
            Mock Invoke-AutoFarmStepForBox     { param($acc, $f) [void]$script:RunNowCalled.Add("Farm") }
            Mock Invoke-AutoHarvestStepForBox  { param($acc, $f) [void]$script:RunNowCalled.Add("Harvest") }
            Mock Invoke-AutoUseStepForBox      { param($acc, $f) [void]$script:RunNowCalled.Add("Use") }
            Mock Invoke-AutoGiftStepForBox     { param($acc, $f) [void]$script:RunNowCalled.Add("Gift") }
            Mock Invoke-ScoutFogStepForBox     { param($acc, $f) [void]$script:RunNowCalled.Add("Fog") }
            Mock Invoke-ExploreCaveStepForBox  { param($acc, $f) [void]$script:RunNowCalled.Add("Cave") }

            $r1 = Show-FarmConfigDialog -TestNoShow
            try {
                $r1.Controls["HarvestEnable"].Checked = $false
                & $r1.RunNowAction
                [bool]$chkAutoFarm.Checked | Should Be $true
                ($script:RunNowCalled -contains "Farm")    | Should Be $true
                ($script:RunNowCalled -contains "Harvest") | Should Be $false
            } finally { if ($r1.Dialog) { $r1.Dialog.Dispose() } }

            $r2 = Show-AutoUseConfigDialog -TestNoShow
            try {
                $r2.Controls["GiftEnable"].Checked = $false
                & $r2.RunNowAction
                [bool]$r2.Controls["MasterEnable"].Checked | Should Be $true
                ($script:RunNowCalled -contains "Use")  | Should Be $true
                ($script:RunNowCalled -contains "Gift") | Should Be $false
            } finally { if ($r2.Dialog) { $r2.Dialog.Dispose() } }

            $r3 = Show-ScoutCaveConfigDialog -TestNoShow
            try {
                (Find-CheckRowByTitlePattern $r3.Dialog 'B\u1eadt Auto D\u00f2 Hang').Checked = $false
                & $r3.RunNowAction
                [bool]$r3.Banner.MasterChecked | Should Be $true
                ($script:RunNowCalled -contains "Fog")  | Should Be $true
                ($script:RunNowCalled -contains "Cave") | Should Be $false
            } finally { if ($r3.Dialog) { $r3.Dialog.Dispose() } }
        }
    }

    Describe "BoxFlagSync Pair Helpers, Centralized Sync & SandboxManager" {
        BeforeEach {
            Reset-AllMergedTestState
        }

        It "Syncs both halves, partial sub-disable, primary invariant, and full disable for Sync-BoxAutoFarmHarvestSave" {
            [void](Sync-BoxAutoFarmHarvestSave "Acc_1" $true)
            (Join-Path $fakeAccDir "Acc_1\save\autofarm.on")     | Should Exist
            (Join-Path $fakeAccDir "Acc_1\save\autofarm_cfg.txt") | Should Exist
            (Join-Path $fakeAccDir "Acc_1\save\autofarm_r1.on")  | Should Exist
            (Join-Path $fakeAccDir "Acc_1\save\autoharvest.on")  | Should Exist
            (Join-Path $fakeAccDir "Acc_1\save\autoharvest_r1.on") | Should Exist

            $script:HarvestConfig.Enabled = $false
            [void](Sync-BoxAutoFarmHarvestSave "Acc_1" $true)
            (Join-Path $fakeAccDir "Acc_1\save\autofarm.on")    | Should Exist
            (Join-Path $fakeAccDir "Acc_1\save\autoharvest.on") | Should Not Exist

            $script:FarmConfig.Enabled = $false
            [void](Sync-BoxAutoFarmHarvestSave "Acc_1" $true)
            (Join-Path $fakeAccDir "Acc_1\save\autofarm.on")    | Should Exist
            (Join-Path $fakeAccDir "Acc_1\save\autoharvest.on") | Should Not Exist

            [void](Sync-BoxAutoFarmHarvestSave "Acc_1" $false)
            (Join-Path $fakeAccDir "Acc_1\save\autofarm.on")    | Should Not Exist
            (Join-Path $fakeAccDir "Acc_1\save\autoharvest.on") | Should Not Exist
        }

        It "Syncs both halves, partial sub-disable, primary invariant, and full disable for Sync-BoxAutoUseGiftSave" {
            [void](Sync-BoxAutoUseGiftSave "Acc_1" $true)
            (Join-Path $fakeAccDir "Acc_1\save\autouse.on")         | Should Exist
            (Join-Path $fakeAccDir "Acc_1\save\autouse_cfg.txt")    | Should Exist
            (Join-Path $fakeAccDir "Acc_1\save\autogift.on")        | Should Exist
            (Join-Path $fakeAccDir "Acc_1\save\autogift_cfg.marker") | Should Exist
            (Join-Path $fakeAccDir "Acc_1\save\autogift_c1.on")     | Should Exist

            $script:GiftConfig.Enabled = $false
            [void](Sync-BoxAutoUseGiftSave "Acc_1" $true)
            (Join-Path $fakeAccDir "Acc_1\save\autouse.on")  | Should Exist
            (Join-Path $fakeAccDir "Acc_1\save\autogift.on") | Should Not Exist

            $script:AutoUseConfig.Enabled = $false
            [void](Sync-BoxAutoUseGiftSave "Acc_1" $true)
            (Join-Path $fakeAccDir "Acc_1\save\autouse.on")  | Should Exist
            (Join-Path $fakeAccDir "Acc_1\save\autogift.on") | Should Not Exist

            [void](Sync-BoxAutoUseGiftSave "Acc_1" $false)
            (Join-Path $fakeAccDir "Acc_1\save\autouse.on")  | Should Not Exist
            (Join-Path $fakeAccDir "Acc_1\save\autogift.on") | Should Not Exist
        }

        It "Syncs both halves, partial sub-disable, primary invariant, and full disable for Sync-BoxAutoFogCaveSave" {
            [void](Sync-BoxAutoFogCaveSave "Acc_1" $true)
            (Join-Path $fakeAccDir "Acc_1\save\autofog.on")      | Should Exist
            (Join-Path $fakeAccDir "Acc_1\save\autocave.on")     | Should Exist
            (Join-Path $fakeAccDir "Acc_1\save\autocave_cfg.txt") | Should Exist
            (Join-Path $fakeAccDir "Acc_1\save\autocave_r1.on")  | Should Exist

            $script:CaveConfig.Enabled = $false
            [void](Sync-BoxAutoFogCaveSave "Acc_1" $true)
            (Join-Path $fakeAccDir "Acc_1\save\autofog.on")  | Should Exist
            (Join-Path $fakeAccDir "Acc_1\save\autocave.on") | Should Not Exist

            $script:ScoutConfig.Enabled = $false
            [void](Sync-BoxAutoFogCaveSave "Acc_1" $true)
            (Join-Path $fakeAccDir "Acc_1\save\autofog.on")  | Should Exist
            (Join-Path $fakeAccDir "Acc_1\save\autocave.on") | Should Not Exist

            [void](Sync-BoxAutoFogCaveSave "Acc_1" $false)
            (Join-Path $fakeAccDir "Acc_1\save\autofog.on")  | Should Not Exist
            (Join-Path $fakeAccDir "Acc_1\save\autocave.on") | Should Not Exist
        }

        It "Dispatches centralized Sync-BoxAllAutomationFlags and clears all via Disable-AllBoxesAllAutomationFlags" {
            $script:SysOptConfig.RotateCharacters = $true
            $feat = @{
                AutoFarm       = $true
                AutoUse        = $true
                ExploreFogCave = $true
                AutoBuild      = $true
                AutoMarket     = $true
            }
            Sync-BoxAllAutomationFlags "Acc_1" $feat $false $true

            foreach ($fn in @("autotut.on","autofarm.on","autoharvest.on","autouse.on","autogift.on","autofog.on","autocave.on","autobuild.on","automarket.on","autorotate.on")) {
                (Join-Path $fakeAccDir "Acc_1\save\$fn") | Should Exist
            }

            if (Get-Command Clear-AllBoxesPureManualMode -ErrorAction SilentlyContinue) {
            Clear-AllBoxesPureManualMode
        }
        Disable-AllBoxesAllAutomationFlags
            foreach ($fn in @("autofarm.on","autoharvest.on","autouse.on","autogift.on","autofog.on","autocave.on","autobuild.on","automarket.on")) {
                (Join-Path $fakeAccDir "Acc_1\save\$fn") | Should Not Exist
            }
            $script:SysOptConfig.RotateCharacters = $false
        }

        It "Delegates Update-AccountLauncherBat to Sync-BoxAllAutomationFlags without eager ScoutBoxState init" {
            $script:ScoutBoxState.Clear()
            $script:SyncingChecks = $true
            $chkAutoFarm.Checked = $true
            $chkAutoUse.Checked = $true
            $chkExploreFogCave.Checked = $true
            $script:SyncingChecks = $false

            [void](Update-AccountLauncherBat "Acc_2" "id2" "")
            foreach ($fn in @("autotut.on","autofarm.on","autoharvest.on","autouse.on","autogift.on","autofog.on","autocave.on")) {
                (Join-Path $fakeAccDir "Acc_2\save\$fn") | Should Exist
            }
            $script:ScoutBoxState.ContainsKey("Acc_2") | Should Be $false
        }
    }

    Describe "Orchestrator Flow, Task Completion, Rush CH17, Cold-Boot & Live Status" {
        BeforeEach {
            Reset-AllMergedTestState
        }

        It "Resolves Get-ActiveAutomationFeatureState override precedence, sub-configs, and primary fallback invariant" {
            # 1. Both sub-enabled
            $st1 = Get-ActiveAutomationFeatureState @{ AutoFarm = $true; AutoUse = $true; ExploreFogCave = $true }
            $st1.Farm    | Should Be $true
            $st1.Harvest | Should Be $true
            $st1.Use     | Should Be $true
            $st1.Gift    | Should Be $true
            $st1.Fog     | Should Be $true
            $st1.Cave    | Should Be $true

            # 2. Sub-config disabled
            $script:HarvestConfig.Enabled = $false
            $script:GiftConfig.Enabled    = $false
            $script:CaveConfig.Enabled    = $false
            $st2 = Get-ActiveAutomationFeatureState @{ AutoFarm = $true; AutoUse = $true; ExploreFogCave = $true }
            $st2.Farm    | Should Be $true
            $st2.Harvest | Should Be $false
            $st2.Use     | Should Be $true
            $st2.Gift    | Should Be $false
            $st2.Fog     | Should Be $true
            $st2.Cave    | Should Be $false

            # 3. Both sub-configs disabled -> primary fallback invariant
            $script:FarmConfig.Enabled    = $false
            $script:AutoUseConfig.Enabled = $false
            $script:ScoutConfig.Enabled   = $false
            $st3 = Get-ActiveAutomationFeatureState @{ AutoFarm = $true; AutoUse = $true; ExploreFogCave = $true }
            $st3.Farm    | Should Be $true
            $st3.Harvest | Should Be $false
            $st3.Use     | Should Be $true
            $st3.Gift    | Should Be $false
            $st3.Fog     | Should Be $true
            $st3.Cave    | Should Be $false

            # 4. Direct sub-key override precedence
            $script:FarmConfig.Enabled = $true
            $script:HarvestConfig.Enabled = $true
            $st4 = Get-ActiveAutomationFeatureState @{ AutoFarm = $true; Harvest = $false; AutoUse = $false; Gift = $true }
            $st4.Farm    | Should Be $true
            $st4.Harvest | Should Be $false
            $st4.Use     | Should Be $false
            $st4.Gift    | Should Be $true
        }

        It "Evaluates Test-AnyGameplayBotsChecked accurately for merged nodes" {
            Test-AnyGameplayBotsChecked | Should Be $false

            $script:SyncingChecks = $true
            $chkRotateChars.Checked = $true
            $script:SyncingChecks = $false
            Test-AnyGameplayBotsChecked | Should Be $false

            $script:SyncingChecks = $true
            $chkRotateChars.Checked = $false
            $chkAutoFarm.Checked = $true
            $script:SyncingChecks = $false
            Test-AnyGameplayBotsChecked | Should Be $true

            Reset-AllMergedTestState
            $script:SyncingChecks = $true
            $chkAutoUse.Checked = $true
            $script:SyncingChecks = $false
            Test-AnyGameplayBotsChecked | Should Be $true

            Reset-AllMergedTestState
            $script:SyncingChecks = $true
            $chkExploreFogCave.Checked = $true
            $script:SyncingChecks = $false
            Test-AnyGameplayBotsChecked | Should Be $true
        }

        It "Enables active flags via Enable-BoxActiveFeaturesOnAttach and dispatches only enabled sub-steps in Invoke-BoxAutomationSteps" {
            $script:SyncingChecks = $true
            $chkAutoFarm.Checked       = $true
            $chkAutoUse.Checked        = $true
            $chkExploreFogCave.Checked = $true
            $script:SyncingChecks = $false

            $script:HarvestConfig.Enabled = $false
            $script:GiftConfig.Enabled    = $false
            $script:CaveConfig.Enabled    = $false

            Enable-BoxActiveFeaturesOnAttach "Acc_1"
            (Join-Path $fakeAccDir "Acc_1\save\autofarm.on")    | Should Exist
            (Join-Path $fakeAccDir "Acc_1\save\autoharvest.on") | Should Not Exist
            (Join-Path $fakeAccDir "Acc_1\save\autouse.on")     | Should Exist
            (Join-Path $fakeAccDir "Acc_1\save\autogift.on")    | Should Not Exist
            (Join-Path $fakeAccDir "Acc_1\save\autofog.on")     | Should Exist
            (Join-Path $fakeAccDir "Acc_1\save\autocave.on")    | Should Not Exist

            $script:CalledSteps = New-Object System.Collections.ArrayList
            Mock Invoke-AutoFarmStepForBox     { param($acc, $f) [void]$script:CalledSteps.Add("Farm") }
            Mock Invoke-AutoHarvestStepForBox  { param($acc, $f) [void]$script:CalledSteps.Add("Harvest") }
            Mock Invoke-AutoUseStepForBox      { param($acc, $f) [void]$script:CalledSteps.Add("Use") }
            Mock Invoke-AutoGiftStepForBox     { param($acc, $f) [void]$script:CalledSteps.Add("Gift") }
            Mock Invoke-ScoutFogStepForBox     { param($acc, $f) [void]$script:CalledSteps.Add("Fog") }
            Mock Invoke-ExploreCaveStepForBox  { param($acc, $f) [void]$script:CalledSteps.Add("Cave") }

            Invoke-BoxAutomationSteps "Acc_1" $true
            ($script:CalledSteps -contains "Farm")    | Should Be $true
            ($script:CalledSteps -contains "Harvest") | Should Be $false
            ($script:CalledSteps -contains "Use")     | Should Be $true
            ($script:CalledSteps -contains "Gift")    | Should Be $false
            ($script:CalledSteps -contains "Fog")     | Should Be $true
            ($script:CalledSteps -contains "Cave")    | Should Be $false
        }

        It "Waits for both sub-engines in Test-BoxSessionTasksDone when enabled and skips disabled sub-engine" {
            $tel = @{
                EnteredGame         = $true
                HasAutoFogFarmStat  = $true
                FarmActiveMarches   = 4
                FarmMaxMarches      = 4
                FarmIdleHeroes      = 1
                FarmIdleUnits       = 5000
                HasAutoFogReapStat  = $true
                ReapAcks            = 0
                ReapReadyBld        = 2
            }

            $script:SyncingChecks = $true
            $chkAutoFarm.Checked = $true
            $script:SyncingChecks = $false
            $script:FarmConfig.Enabled    = $true
            $script:HarvestConfig.Enabled = $true

            $stBoth = Get-ActiveAutomationFeatureState
            $doneWait = Test-BoxSessionTasksDone $tel 20 $stBoth.Fog $stBoth.Farm 0 $stBoth.Harvest $stBoth.Train $stBoth.Cave 1 2 $stBoth.Build $stBoth.Gift $stBoth.Research $stBoth.Commander $stBoth.Rift $stBoth.Alliance $stBoth.Market $stBoth.Clan $stBoth.Event $stBoth.Use $stBoth.Barb
            $doneWait.Done | Should Be $false

            $script:HarvestConfig.Enabled = $false
            $stFarmOnly = Get-ActiveAutomationFeatureState
            $doneSkip = Test-BoxSessionTasksDone $tel 20 $stFarmOnly.Fog $stFarmOnly.Farm 0 $stFarmOnly.Harvest $stFarmOnly.Train $stFarmOnly.Cave 1 2 $stFarmOnly.Build $stFarmOnly.Gift $stFarmOnly.Research $stFarmOnly.Commander $stFarmOnly.Rift $stFarmOnly.Alliance $stFarmOnly.Market $stFarmOnly.Clan $stFarmOnly.Event $stFarmOnly.Use $stFarmOnly.Barb
            $doneSkip.Done | Should Be $true
        }

        It "Enables all 6 sub-configs and checks all 12 Rush CH17 boxes in Invoke-ApplyRushCH17Preset" {
            $script:FarmConfig.Enabled    = $false
            $script:HarvestConfig.Enabled = $false
            $script:GiftConfig.Enabled    = $false
            $script:AutoUseConfig.Enabled = $false
            $script:ScoutConfig.Enabled   = $false
            $script:CaveConfig.Enabled    = $false

            Invoke-ApplyRushCH17Preset

            [bool]$script:FarmConfig.Enabled    | Should Be $true
            [bool]$script:HarvestConfig.Enabled | Should Be $true
            [bool]$script:GiftConfig.Enabled    | Should Be $true
            [bool]$script:AutoUseConfig.Enabled | Should Be $true
            [bool]$script:ScoutConfig.Enabled   | Should Be $true
            [bool]$script:CaveConfig.Enabled    | Should Be $true

            foreach ($cb in @($chkAutoBuild, $chkAutoUse, $chkAutoMarket, $chkAutoFarm, $chkAutoBarb, $chkExploreFogCave, $chkAutoTrain, $chkAutoRift, $chkAutoResearch, $chkAutoAlliance, $chkAutoClan, $chkAutoEvent)) {
                [bool]$cb.Checked | Should Be $true
            }
        }

        It "Restores merged checkboxes on cold boot when only secondary half flag (.on) exists on disk" {
            [System.IO.File]::WriteAllText((Join-Path $fakeAccDir "Acc_1\save\autoharvest.on"), "1", [System.Text.Encoding]::ASCII)
            [System.IO.File]::WriteAllText((Join-Path $fakeAccDir "Acc_1\save\autogift.on"), "1", [System.Text.Encoding]::ASCII)
            [System.IO.File]::WriteAllText((Join-Path $fakeAccDir "Acc_1\save\autocave.on"), "1", [System.Text.Encoding]::ASCII)

            Mock Get-RunningAccountProcesses {
                return @{ "Acc_1" = @{ PID = 99999; Handle = [IntPtr]::Zero } }
            }
            . (Join-Path $script:AppRoot "src\UI\06_Orchestrator.ps1")

            [bool]$chkAutoFarm.Checked       | Should Be $true
            [bool]$chkAutoUse.Checked        | Should Be $true
            [bool]$chkExploreFogCave.Checked | Should Be $true
        }

        It "Regression A: Respects disabled ScoutConfig when toggling chkExploreFogCave on running box (no autofog.on created)" {
            Mock Get-RunningAccountProcesses {
                return @{ "Acc_1" = @{ PID = 99999; Handle = [IntPtr]::Zero } }
            }
            $script:ScoutConfig.Enabled = $false
            $script:CaveConfig.Enabled  = $true
            $chkExploreFogCave.Checked  = $true

            (Join-Path $fakeAccDir "Acc_1\save\autofog.on")  | Should Not Exist
            (Join-Path $fakeAccDir "Acc_1\save\autocave.on") | Should Exist
        }

        It "Synthesizes unified live status tags in Resolve-BoxUnifiedLiveStatus from merged checkboxes when ActiveFeaturesOverride is null" {
            $script:SyncingChecks = $true
            $chkAutoFarm.Checked       = $true
            $chkAutoUse.Checked        = $true
            $chkExploreFogCave.Checked = $true
            $script:SyncingChecks = $false

            $entryOk = @{ OnboardingMode = "EXISTING"; Username = "u@test.com"; LoginStatus = "LOGGED_IN"; Proxy = "" }
            $repInGame = @{
                HasLoginToken  = $true
                ActiveRoleId   = "1001"
                TargetRoleId   = "1001"
                LastGameAction = "Trong Game"
                Characters     = @(@{ RoleId = "1001"; Server = "#4225"; CityHallText = "CH15"; IsStarred = $false })
            }
            $svRun = @{
                IsInGame          = $true
                InCity            = $true
                FarmActiveMarches = 2
                FarmMaxMarches    = 4
                FarmDispatches    = 2
                FarmIdleUnits     = 8000
                LastFarmDesc      = "Mo Lua Lv3"
                ReapCount         = 5
                ActiveScouts      = 2
                RealScoutLimit    = 3
                CaveActiveScouts  = 1
                CaveInvestigated  = 4
                CaveDiscovered    = 10
                CavePending       = 6
                LastExplorePct    = "42%"
                GiftTotal         = 3
                BuildChLv         = 15
                BuildBusyQueues   = 1
                BuildTotalQueues  = 2
                BuildStatus       = "BUSY"
            }
            $sdkDone = @{ Page = "CLOSED"; LoginSucceeded = $true; HasCaptcha = $false; NeedsManualAuth = $false; AuthErrorCode = "" }

            $st = Resolve-BoxUnifiedLiveStatus -AccName "Acc_1" -Entry $entryOk -Rep $repInGame -IsRunning $true -SdkStateOverride $sdkDone -ScoutStateOverride $svRun
            $st.IsAutoActive | Should Be $true
            $st.ToolTip | Should Match "Farm"
            $st.ToolTip | Should Match "Thu ho"
            $st.ToolTip | Should Match "S\u01b0\u01a1ng|Suong"
            $st.ToolTip | Should Match "Hang 4/10"

            # When Cave is disabled in config, only Fog appears
            $script:CaveConfig.Enabled = $false
            $stFogOnly = Resolve-BoxUnifiedLiveStatus -AccName "Acc_1" -Entry $entryOk -Rep $repInGame -IsRunning $true -SdkStateOverride $sdkDone -ScoutStateOverride $svRun
            $stFogOnly.ToolTip | Should Not Match "Hang 4/10"
        }

        It "Regression B: Preserves Harvest, Fog, Cave, and Gift telemetry when Resolve-BoxUnifiedLiveStatus receives partial ActiveFeaturesOverride" {
            $script:SyncingChecks = $true
            $chkAutoFarm.Checked       = $true
            $chkAutoUse.Checked        = $true
            $chkExploreFogCave.Checked = $true
            $script:SyncingChecks = $false

            $entryOk = @{ OnboardingMode = "EXISTING"; Username = "u@test.com"; LoginStatus = "LOGGED_IN"; Proxy = "" }
            $repInGame = @{
                HasLoginToken  = $true
                ActiveRoleId   = "1001"
                TargetRoleId   = "1001"
                LastGameAction = "Trong Game"
                Characters     = @(@{ RoleId = "1001"; Server = "#4225"; CityHallText = "CH15"; IsStarred = $false })
            }
            $svRun = @{
                IsInGame          = $true
                InCity            = $true
                FarmActiveMarches = 2
                FarmMaxMarches    = 4
                FarmDispatches    = 2
                FarmIdleUnits     = 8000
                LastFarmDesc      = "Mo Lua Lv3"
                ReapCount         = 5
                ActiveScouts      = 2
                RealScoutLimit    = 3
                CaveActiveScouts  = 1
                CaveInvestigated  = 4
                CaveDiscovered    = 10
                CavePending       = 6
                LastExplorePct    = "42%"
                GiftTotal         = 3
                BuildChLv         = 15
                BuildBusyQueues   = 1
                BuildTotalQueues  = 2
                BuildStatus       = "BUSY"
            }
            $sdkDone = @{ Page = "CLOSED"; LoginSucceeded = $true; HasCaptcha = $false; NeedsManualAuth = $false; AuthErrorCode = "" }

            $stOvr = Resolve-BoxUnifiedLiveStatus -AccName "Acc_1" -Entry $entryOk -Rep $repInGame -IsRunning $true -SdkStateOverride $sdkDone -ScoutStateOverride $svRun -ActiveFeaturesOverride @{ Build = $true }
            $stOvr.IsAutoActive | Should Be $true
            ($stOvr.StatusText + " " + $stOvr.ToolTip) | Should Match "CH\s*(?:Lv)?15"
            $stOvr.StatusText   | Should Match "\(\+3\)"
            $stOvr.ToolTip      | Should Match "Thu ho"
            $stOvr.ToolTip      | Should Match "S\u01b0\u01a1ng|Suong"
            $stOvr.ToolTip      | Should Match "Hang 4/10"

            $svGiftOnly = $svRun.Clone()
            $svGiftOnly.FarmActiveMarches = 0
            $stGiftOnly = Resolve-BoxUnifiedLiveStatus -AccName "Acc_1" -Entry $entryOk -Rep $repInGame -IsRunning $true -SdkStateOverride $sdkDone -ScoutStateOverride $svGiftOnly -ActiveFeaturesOverride @{ AutoFarm = $false; ExploreFogCave = $false; Build = $true }
            $stGiftOnly.StatusText | Should Match 'Qu\u00e0\(\+3\)'
            $stGiftOnly.StatusText | Should Match "CH15"
        }
    }

    Describe "Auto Build & Builder #2 150-Ruby Hire Sync" {
        BeforeEach {
            Reset-AllMergedTestState
        }

        It "Defaults AutoHireBuilder2Gem to true, writes HIRE_B2_GEM=1 to autobuild_cfg.txt, and parses HIRE_B2_GEM telemetry" {
            [bool]$script:BuildConfig.AutoHireBuilder2Gem | Should Be $true

            $script:BuildConfig.Enabled["TownCenter"] = $true
            $script:BuildConfig.Levels["TownCenter"]  = 17
            Save-BuildConfigToDisk
            [void](Enable-BoxDirectAutoBuildSave "Acc_1")

            $saveDir = Join-Path $AccountsRoot "Acc_1\save"
            $flagPath = Join-Path $saveDir "autobuild.on"
            $cfgPath  = Join-Path $saveDir "autobuild_cfg.txt"
            (Test-Path -LiteralPath $flagPath) | Should Be $true
            (Test-Path -LiteralPath $cfgPath)  | Should Be $true
            $rawCfg = [System.IO.File]::ReadAllText($cfgPath, [System.Text.Encoding]::ASCII)
            ($rawCfg -match "(?m)^HIRE_B2_GEM=1\r?$") | Should Be $true
            ($rawCfg -match "(?m)^TownCenter=17\r?$") | Should Be $true

            # Verify toggling AutoHireBuilder2Gem off writes HIRE_B2_GEM=0
            $script:BuildConfig.AutoHireBuilder2Gem = $false
            Save-BuildConfigToDisk
            Load-BuildConfigFromDisk
            [bool]$script:BuildConfig.AutoHireBuilder2Gem | Should Be $false
            [void](Enable-BoxDirectAutoBuildSave "Acc_1")
            $rawCfgOff = [System.IO.File]::ReadAllText($cfgPath, [System.Text.Encoding]::ASCII)
            ($rawCfgOff -match "(?m)^HIRE_B2_GEM=0\r?$") | Should Be $true

            # Restore default true and verify HIRE_B2_GEM log telemetry parsing
            $script:BuildConfig.AutoHireBuilder2Gem = $true
            Save-BuildConfigToDisk
            $logPath = Join-Path $saveDir "log.txt"
            $logLines = @(
                '{"E":"AutoFogBuild","1":"HIRE_B2_GEM","2":"150|12|1","3":"0"}',
                '{"E":"AutoFogBuildStat","1":"12/17","2":"2/2|1800","3":"UPGRADING|Tuong thanh|13|12"}'
            ) -join "`r`n"
            [System.IO.File]::WriteAllText($logPath, $logLines + "`r`n", $utf8NoBom)
            if ($script:ScoutStateFileCache) { $script:ScoutStateFileCache.Clear() }
            $svB = Get-BoxScoutSaveState "Acc_1"
            $svB.BuildActionCnt   | Should Be 1
            $svB.BuildBusyQueues  | Should Be 2
            $svB.BuildTotalQueues | Should Be 2
            $svB.LastBuildDesc    | Should Match "150 Ruby"

            # Verify AutoFogBuildErr parsing & AutoBuildTick anti-idle-builder invariants
            $logErr = @(
                '{"E":"AutoFogBuildErr","1":"test_lua_err_msg","2":"0","3":"0"}'
            ) -join "`r`n"
            [System.IO.File]::WriteAllText($logPath, $logErr + "`r`n", $utf8NoBom)
            if ($script:ScoutStateFileCache) { $script:ScoutStateFileCache.Clear() }
            $svErr = Get-BoxScoutSaveState "Acc_1"
            $svErr.BuildLastErr | Should Be "test_lua_err_msg"

            $cbhLua = [System.IO.File]::ReadAllText((Join-Path $script:BuildDir "lua_patches\p03_city_and_troops.py"))
            $cbhLua | Should Match 'local canRunBuilder2 = \(not actKind\) and \(busyCnt < totalQueues\)'
            $cbhLua | Should Match 'for pass = 1, 3 do'
            $cbhLua | Should Match 'looseFallback'
            $cbhLua | Should Match 'qListCount == 0'
            $cbhLua | Should Not Match 'if totalQueues < 2 and cityHasRemainingWork\(\) then\s+local hRes = tryHireOrExtendBuilder2\(300\)\s+if hRes == "HIRED" or hRes == "WAIT_BAG"'
            $cbhLua | Should Not Match 'elseif unPreType and allowPre then\s+goalLv = 1'
        }
    }

    Describe "Show-BuildConfigDialog -TestNoShow & Config Sync" {
        BeforeEach {
            Reset-AllMergedTestState
            if (Test-Path -LiteralPath $script:BuildConfigFile) {
                Remove-Item -LiteralPath $script:BuildConfigFile -Force -ErrorAction SilentlyContinue
            }
            $script:BuildConfig = @{
                AutoFullNew         = $true
                AutoPreUpgrade      = $true
                AutoBuildNewPre     = $true
                AutoHelpAndUnveil   = $true
                AutoLayout          = $true
                AutoHireBuilder2Gem = $true
                AutoSpeedup         = $false
                SpeedupUniversal    = $false
                Enabled             = $script:DefaultBuildEnabled.Clone()
                Levels              = $script:DefaultBuildLevels.Clone()
                Targets             = $script:DefaultBuildTargets.Clone()
            }
            if ($script:AutoBuildAppliedBoxes -is [hashtable]) {
                $script:AutoBuildAppliedBoxes.Clear()
            }
        }

        function Invoke-ControlClick([System.Windows.Forms.Control]$ctrl) {
            $mi = [System.Windows.Forms.Control].GetMethod("InvokeOnClick", [System.Reflection.BindingFlags]"Instance,NonPublic")
            [void]$mi.Invoke($ctrl, @($ctrl, [System.EventArgs]::Empty))
        }

        It "Renders all sections matching reference image 1 with non-overlapping bounds and 10-item 2-column side grid" {
            $res = Show-BuildConfigDialog -TestNoShow
            try {
                $res | Should Not BeNullOrEmpty
                $res.Dialog | Should Not BeNullOrEmpty
                $res.Banner | Should Not BeNullOrEmpty
                $res.SaveButton | Should Not BeNullOrEmpty
                $res.ResetButton | Should Not BeNullOrEmpty
                $res.RunNowButton | Should Not BeNullOrEmpty
                $res.CancelButton | Should Not BeNullOrEmpty
                $res.SaveAction | Should Not BeNullOrEmpty
                $res.ResetAction | Should Not BeNullOrEmpty
                $res.RunNowAction | Should Not BeNullOrEmpty

                $dlg = $res.Dialog
                $dlg.Text | Should Be (U "C\u00e0i \u0111\u1eb7t Auto X\u00e2y")
                [int]$dlg.ClientSize.Width | Should Be 560
                [int]$dlg.ClientSize.Height | Should Be 584

                $res.Banner.TitleText | Should Be (U "Auto X\u00e2y")
                $res.Banner.SubtitleText | Should Match ([regex]::Escape((U "Th\u1ee3 1: Nh\u00e0 Ch\u00ednh & \u0110K")))
                [bool]$res.Banner.ShowMasterToggle | Should Be $true

                $ctrls = $res.Controls
                [int]$ctrls.TownCenterGoalStepper.Value | Should Be 25
                $ctrls.AutoUseRss.Title | Should Be (U "T\u1ef1 th\u00eam t\u00e0i nguy\u00ean n\u1ebfu thi\u1ebfu")
                $ctrls.EnableSideBuildings.Title | Should Be (U "N\u00e2ng c\u00e1c c\u00f4ng tr\u00ecnh ph\u1ee5")
                $ctrls.AutoSpeedup.Title | Should Be (U "D\u00f9ng t\u0103ng t\u1ed1c x\u00e2y d\u1ef1ng")
                $ctrls.SpeedupHelpGate.Title | Should Match ([regex]::Escape((U "l\u01b0\u1ee3t tr\u1ee3 gi\u00fap >=")))
                [int]$ctrls.SpeedupHelpPctStepper.Value | Should Be 100
                $ctrls.SpeedupUniversal.Title | Should Be (U "D\u00f9ng th\u00eam t\u0103ng t\u1ed1c th\u01b0\u1eddng")
                $ctrls.SpeedupChThresholdEnabled.Title | Should Match ([regex]::Escape((U "M\u1ed1c nh\u00e0 ch\u00ednh")))
                [int]$ctrls.SpeedupChLevelStepper.Value | Should Be 17
                $ctrls.StatusLabel.Text | Should Be (U "Tr\u1ea1ng th\u00e1i: Ch\u01b0a c\u00f3 Box \u0111ang m\u1edf Game.")
                $res.RunNowButton.Text | Should Be (U "Ch\u1ea1y ngay")
                $res.ResetButton.Text | Should Be (U "M\u1eb7c \u0111\u1ecbnh")
                $res.SaveButton.Text | Should Be (U "L\u01b0u")
                $res.CancelButton.Text | Should Be (U "\u0110\u00f3ng")

                $topCtrls = @($dlg.Controls | Where-Object { $null -ne $_ })
                foreach ($c in $topCtrls) {
                    $c.Left   | Should Not BeLessThan 0
                    $c.Top    | Should Not BeLessThan 0
                    $c.Width  | Should BeGreaterThan 0
                    $c.Height | Should BeGreaterThan 0
                    $c.Right  | Should Not BeGreaterThan ([int]$dlg.ClientSize.Width)
                    $c.Bottom | Should Not BeGreaterThan ([int]$dlg.ClientSize.Height)
                }
                for ($i = 0; $i -lt $topCtrls.Count; $i++) {
                    for ($j = ($i + 1); $j -lt $topCtrls.Count; $j++) {
                        $inter = [System.Drawing.Rectangle]::Intersect($topCtrls[$i].Bounds, $topCtrls[$j].Bounds)
                        ($inter.Width -gt 0 -and $inter.Height -gt 0) | Should Be $false
                    }
                }

                $pnl = $ctrls.SideBuildingsPanel
                $ctrls.BuildingChecks.Count | Should Be 10
                $ctrls.BuildingSteppers.Count | Should Be 10
                $pnl.Controls.Count | Should Be 20
                $expectedKeys = @("AllianceCenter", "Campus", "GuardTower", "Market", "BuildingCastle", "SiegeWorkshop", "Barracks", "Stable", "ArcheryRange", "Hospital")
                foreach ($k in $expectedKeys) {
                    $ctrls.BuildingChecks.ContainsKey($k) | Should Be $true
                    $ctrls.BuildingSteppers.ContainsKey($k) | Should Be $true
                }
                Assert-DialogNoSiblingOverlaps $pnl
            } finally {
                if ($res -and $res.Dialog) { $res.Dialog.Dispose() }
            }
        }

        It "Auto-checks side building when stepper changes and toggles dependent speedup/side controls" {
            $res = Show-BuildConfigDialog -TestNoShow
            try {
                $ctrls = $res.Controls
                [bool]$ctrls.BuildingChecks["Campus"].Checked | Should Be $false
                $ctrls.BuildingSteppers["Campus"].Value = 16
                [bool]$ctrls.BuildingChecks["Campus"].Checked | Should Be $true

                $ctrls.EnableSideBuildings.Checked = $false
                [bool]$ctrls.SideBuildingsPanel.Enabled | Should Be $false

                [bool]$ctrls.AutoSpeedup.Checked | Should Be $false
                [bool]$ctrls.SpeedupHelpGate.Enabled | Should Be $false
                $ctrls.AutoSpeedup.Checked = $true
                [bool]$ctrls.SpeedupHelpGate.Enabled | Should Be $true
                [bool]$ctrls.SpeedupChLevelStepper.Enabled | Should Be $false
                $ctrls.SpeedupChThresholdEnabled.Checked = $true
                [bool]$ctrls.SpeedupChLevelStepper.Enabled | Should Be $true
                [bool]$ctrls.SpeedupChTypeCombo.Enabled | Should Be $true
            } finally {
                if ($res -and $res.Dialog) { $res.Dialog.Dispose() }
            }
        }

        It "Persists BOM-free UTF-8 build_config.json on Save, syncs master without duplicate trigger, updates summary & autobuild_cfg.txt" {
            $script:AutoBuildStepCalls = 0
            Mock Get-RunningAccountProcesses { return @{ "Acc_1" = @{ PID = 99999; Handle = [IntPtr]::Zero } } }
            Mock Invoke-AutoBuildStepForBox { param($acc, $f) $script:AutoBuildStepCalls++ }

            $res = Show-BuildConfigDialog -TestNoShow
            try {
                $ctrls = $res.Controls
                $res.Banner.MasterChecked = $true
                $ctrls.TownCenterGoalStepper.Value = 17
                $ctrls.AutoUseRss.Checked = $false
                $ctrls.EnableSideBuildings.Checked = $true
                $ctrls.BuildingChecks["Campus"].Checked = $true
                $ctrls.BuildingSteppers["Campus"].Value = 16
                $ctrls.AutoSpeedup.Checked = $true
                $ctrls.SpeedupHelpGate.Checked = $true
                $ctrls.SpeedupHelpPctStepper.Value = 80
                $ctrls.SpeedupUniversal.Checked = $true
                $ctrls.SpeedupChThresholdEnabled.Checked = $true
                $ctrls.SpeedupChLevelStepper.Value = 17
                $ctrls.SpeedupChTypeCombo.SelectedIndex = 9

                & $res.SaveAction

                [bool]$chkAutoBuild.Checked | Should Be $true
                $script:AutoBuildStepCalls | Should Be 0

                (Test-Path -LiteralPath $script:BuildConfigFile) | Should Be $true
                $rawBytes = [System.IO.File]::ReadAllBytes($script:BuildConfigFile)
                $hasBom = ($rawBytes.Length -ge 3 -and $rawBytes[0] -eq 239 -and $rawBytes[1] -eq 187 -and $rawBytes[2] -eq 191)
                $hasBom | Should Be $false

                $script:BuildConfig.AutoUseRss = $true
                $script:BuildConfig.Targets["Campus"] = 0
                Load-BuildConfigFromDisk
                [bool]$script:BuildConfig.AutoUseRss | Should Be $false
                [bool]$script:BuildConfig.AutoSpeedup | Should Be $true
                [int]$script:BuildConfig.SpeedupHelpPct | Should Be 80
                [bool]$script:BuildConfig.SpeedupUniversal | Should Be $true
                [bool]$script:BuildConfig.SpeedupChThresholdEnabled | Should Be $true
                [int]$script:BuildConfig.SpeedupChLevel | Should Be 17
                [int]$script:BuildConfig.SpeedupChItemSec | Should Be 604800
                [int]$script:BuildConfig.Targets["TownCenter"] | Should Be 17
                [int]$script:BuildConfig.Targets["Campus"] | Should Be 16

                $sum = Get-BuildConfigSummaryText
                $sum | Should Match ":17"
                $sum | Should Match ":16"
                $sum | Should Match "Help>=80%"
                $sum | Should Match ([regex]::Escape((U "(+Chung)")))

                $saveDir = Join-Path $AccountsRoot "Acc_1\save"
                (Join-Path $saveDir "autobuild.on") | Should Exist
                $cfgTxt = [System.IO.File]::ReadAllText((Join-Path $saveDir "autobuild_cfg.txt"), [System.Text.Encoding]::ASCII)
                ($cfgTxt -match "(?m)^AUTO_RSS=0\r?$") | Should Be $true
                ($cfgTxt -match "(?m)^SPD=1\r?$") | Should Be $true
                ($cfgTxt -match "(?m)^SPD_UNIV=1\r?$") | Should Be $true
                ($cfgTxt -match "(?m)^SPD_HELP_PCT=80\r?$") | Should Be $true
                ($cfgTxt -match "(?m)^SPD_CH_LV=17\r?$") | Should Be $true
                ($cfgTxt -match "(?m)^SPD_CH_SEC=604800\r?$") | Should Be $true
                ($cfgTxt -match "(?m)^TownCenter=17\r?$") | Should Be $true
                ($cfgTxt -match "(?m)^Campus=16\r?$") | Should Be $true
            } finally {
                if ($res -and $res.Dialog) { $res.Dialog.Dispose() }
            }
        }

        It "Resets all fields on Default and runs on RunNow" {
            Mock Get-RunningAccountProcesses { return @{} }
            $res = Show-BuildConfigDialog -TestNoShow
            try {
                $ctrls = $res.Controls
                $ctrls.TownCenterGoalStepper.Value = 22
                $ctrls.AutoUseRss.Checked = $false
                $ctrls.AutoSpeedup.Checked = $true
                $ctrls.SpeedupHelpPctStepper.Value = 50
                $ctrls.BuildingChecks["Campus"].Checked = $true

                & $res.ResetAction
                [int]$ctrls.TownCenterGoalStepper.Value | Should Be 17
                [bool]$ctrls.AutoUseRss.Checked | Should Be $true
                [bool]$ctrls.EnableSideBuildings.Checked | Should Be $true
                [bool]$ctrls.AutoSpeedup.Checked | Should Be $false
                [int]$ctrls.SpeedupHelpPctStepper.Value | Should Be 100
                [bool]$ctrls.BuildingChecks["Campus"].Checked | Should Be $false
                $ctrls.StatusLabel.Text | Should Be (U "Tr\u1ea1ng th\u00e1i: Ch\u01b0a c\u00f3 Box \u0111ang m\u1edf Game.")

                $script:RunNowStepCalls = 0
                Mock Get-RunningAccountProcesses { return @{ "Acc_1" = @{ PID = 99999; Handle = [IntPtr]::Zero } } }
                Mock Invoke-AutoBuildStepForBox { param($acc, $f) $script:RunNowStepCalls++ }

                $res.Banner.SetMasterCheckedSilent($false)
                $script:SyncingChecks = $true
                $chkAutoBuild.Checked = $false
                $script:SyncingChecks = $false

                & $res.RunNowAction
                [bool]$res.Banner.MasterChecked | Should Be $true
                [bool]$chkAutoBuild.Checked | Should Be $true
                $script:RunNowStepCalls | Should Be 1
                (Join-Path $AccountsRoot "Acc_1\save\autobuild.on") | Should Exist
            } finally {
                if ($res -and $res.Dialog) { $res.Dialog.Dispose() }
            }
        }
    }

    Describe "Event-Driven Hospital Auto-Heal Flag Sync & Telemetry" {
        BeforeEach {
            Reset-AllMergedTestState
        }

        It "Syncs autotrain_heal.on / autotrain_noheal.on with self-repair and parses HEAL_START / HEAL_COLLECT telemetry" {
            [bool]$script:TrainConfig.AutoHeal | Should Be $true
            $script:TrainConfig.HealBatchSize = 0
            [void](Enable-BoxDirectAutoTrainSave "Acc_1")

            $saveDir    = Join-Path $AccountsRoot "Acc_1\save"
            $trainFlag  = Join-Path $saveDir "autotrain.on"
            $healFlag   = Join-Path $saveDir "autotrain_heal.on"
            $noHealFlag = Join-Path $saveDir "autotrain_noheal.on"

            (Test-Path -LiteralPath $trainFlag)  | Should Be $true
            (Test-Path -LiteralPath $healFlag)   | Should Be $true
            (Test-Path -LiteralPath $noHealFlag) | Should Be $false

            # Self-repair if autotrain_heal.on was missing while AutoTrainAppliedBoxes cache matched
            Remove-Item -LiteralPath $healFlag -Force
            [void](Enable-BoxDirectAutoTrainSave "Acc_1")
            (Test-Path -LiteralPath $healFlag)   | Should Be $true

            # Explicit opt-out writes autotrain_noheal.on
            $script:TrainConfig.AutoHeal = $false
            [void](Enable-BoxDirectAutoTrainSave "Acc_1")
            (Test-Path -LiteralPath $healFlag)   | Should Be $false
            (Test-Path -LiteralPath $noHealFlag) | Should Be $true

            # Re-enable clears autotrain_noheal.on
            $script:TrainConfig.AutoHeal = $true
            [void](Enable-BoxDirectAutoTrainSave "Acc_1")
            (Test-Path -LiteralPath $healFlag)   | Should Be $true
            (Test-Path -LiteralPath $noHealFlag) | Should Be $false

            # Verify Hospital HEAL_START, HEAL_COLLECT & AutoFogHealStat telemetry
            $nowIso = [DateTime]::Now.ToString("yyyy-MM-dd HH:mm:ss.fff")
            $logPath = Join-Path $saveDir "log.txt"
            $logLines = @(
                "$nowIso {`"E`":`"AutoFogTrain`",`"1`":`"HEAL_START`",`"2`":`"450|450`",`"3`":`"12`"}",
                "$nowIso {`"E`":`"AutoFogHealStat`",`"1`":`"HEALING`",`"2`":`"450|0`",`"3`":`"12`"}",
                "$nowIso {`"E`":`"AutoFogTrain`",`"1`":`"HEAL_COLLECT`",`"2`":`"450`",`"3`":`"1001`"}"
            ) -join "`r`n"
            [System.IO.File]::WriteAllText($logPath, $logLines + "`r`n", $utf8NoBom)
            if ($script:ScoutStateFileCache) { $script:ScoutStateFileCache.Clear() }

            $svH = Get-BoxScoutSaveState "Acc_1"
            $svH.HealStartCnt   | Should Be 1
            $svH.HealCollectCnt | Should Be 1
            $svH.HealActiveCnt  | Should Be 450
            $svH.LastHealDesc   | Should Match "450"

            $telH = Get-LiveSessionBoxTelemetry "Acc_1" ([DateTime]::UtcNow.AddSeconds(-5)) $true
            $telH.HasAutoFogHealStat | Should Be $true
            $telH.HealStartAcks      | Should Be 1
            $telH.HealCollectAcks    | Should Be 1
            $telH.TrainStartAcks     | Should Be 0
        }
    }

    Describe "Auto Farm Territory Mode 2 - Avoid Other Alliance Territory" {
        BeforeEach {
            Reset-AllMergedTestState
        }

        It "Syncs autofarm_territory.on for Mode 2, shows new summary text, and Lua filter allows own/neutral while blocking other alliances" {
            $saveDir  = Join-Path $AccountsRoot "Acc_1\save"
            $terrFlag = Join-Path $saveDir "autofarm_territory.on"

            $script:FarmConfig.TerritoryMode = 2
            [void](Enable-BoxDirectAutoFarmSave "Acc_1")
            (Test-Path -LiteralPath $terrFlag) | Should Be $true
            (Get-FarmConfigSummaryText) | Should Match ([regex]::Escape((U "Tr\u00e1nh l\u00e3nh th\u1ed5 LM kh\u00e1c")))

            $script:FarmConfig.TerritoryMode = 1
            [void](Enable-BoxDirectAutoFarmSave "Acc_1")
            (Test-Path -LiteralPath $terrFlag) | Should Be $false

            $luaSrc = [System.IO.File]::ReadAllText((Join-Path $script:BuildDir "lua_patches\p01_net_and_world.py"))
            $luaSrc | Should Match 'isFriendlyAid'
            $luaSrc | Should Match 'TARGET_AID'
            $luaSrc | Should Match 'rss\.ownerAs'
            $luaSrc | Should Not Match 'if myAsId <= 0 then\s+return nil'
            $luaSrc | Should Not Match 'if myAid <= 0 then return end'
        }
    }

    Describe "Auto Farm Multi-March Gathering Commanders & Nearest-First Radius (R1 & R2)" {
        BeforeEach {
            Reset-AllMergedTestState
        }

        function Invoke-RssSearchLuaScenario {
            param(
                [Parameter(Mandatory = $true)][string]$ScenarioLua,
                [int]$MaxDistKm = 50,
                [int]$MinRssRemain = 100,
                [int[]]$EnabledResources = @(1, 2, 3, 4),
                [switch]$TerritoryMode2
            )

            $luaWorkDir = Join-Path $script:TestTempRoot ("lua_run_" + [Guid]::NewGuid().ToString("N").Substring(0, 8))
            $cacheDir = Join-Path $luaWorkDir "cache"
            New-Item -ItemType Directory -Path $cacheDir -Force | Out-Null

            [System.IO.File]::WriteAllText((Join-Path $cacheDir "autofarm.on"), "1", [System.Text.Encoding]::ASCII)
            foreach ($ri in $EnabledResources) {
                [System.IO.File]::WriteAllText((Join-Path $cacheDir ("autofarm_r" + $ri + ".on")), "1", [System.Text.Encoding]::ASCII)
            }
            [System.IO.File]::WriteAllText((Join-Path $cacheDir "autofarm_cfg.txt"), "MAX_KM=$MaxDistKm`nMIN_RSS=$MinRssRemain`n", [System.Text.Encoding]::ASCII)
            if ($TerritoryMode2) {
                [System.IO.File]::WriteAllText((Join-Path $cacheDir "autofarm_territory.on"), "1", [System.Text.Encoding]::ASCII)
            }

            $cacheDirLua = ($cacheDir -replace '\\', '/') + "/"
            $runnerPy = Join-Path $luaWorkDir "run_lua.py"
            $preludePath = Join-Path $luaWorkDir "prelude.lua"
            $scenPath = Join-Path $luaWorkDir "scenario.lua"

            $preludeLua = @"
local function escStr(s)
    s = tostring(s)
    s = s:gsub('\\', '\\\\'):gsub('"', '\\"'):gsub('\n', '\\n'):gsub('\r', '\\r'):gsub('\t', '\\t')
    return '"' .. s .. '"'
end

function __to_json(v)
    local t = type(v)
    if v == nil then return "null"
    elseif t == "boolean" then return v and "true" or "false"
    elseif t == "number" then
        if v ~= v or v == math.huge or v == -math.huge then return "null" end
        if math.floor(v) == v then return string.format("%.0f", v) end
        return tostring(v)
    elseif t == "string" then return escStr(v)
    elseif t == "table" then
        local maxI = 0
        local cnt = 0
        for k, _ in pairs(v) do
            cnt = cnt + 1
            if type(k) == "number" and k >= 1 and math.floor(k) == k and k > maxI then
                maxI = k
            end
        end
        if maxI > 0 and maxI == cnt then
            local parts = {}
            for i = 1, maxI do parts[i] = __to_json(v[i]) end
            return "[" .. table.concat(parts, ",") .. "]"
        else
            local parts = {}
            for k, val in pairs(v) do
                parts[#parts + 1] = escStr(k) .. ":" .. __to_json(val)
            end
            return "{" .. table.concat(parts, ",") .. "}"
        end
    end
    return "null"
end

_SIM = {
    nowMs = 10000,
    maxMarches = 4,
    cityX = 500,
    cityY = 500,
    cityId = 100,
    heroes = {},
    heroTags = {},
    heroConfigs = {},
    units = { { unitId = 401, unitCount = 100000, isSiege = true, tier = 4 } },
    userRss = { [1] = 100000, [2] = 100000, [3] = 100000, [4] = 100000, [5] = 0 },
    maxLv = { [1] = 6, [2] = 6, [3] = 6, [4] = 6 },
    nodesByCharId = {},
    searchPoints = {},
    activeTroops = {},
    dispatches = {},
    searches = {},
    logs = {},
    pendingSearch = nil,
    autoAck = true,
}

const_pb = { Food = 1, Wood = 2, Stone = 3, Coin = 4, Gem = 5, SiegeWorkshop = 10, Campus = 11, Normal = 0 }
error_pb = { OK = 1 }
GameLoadingMgr = { isLogicLoadingPhaseEnd = true }
TutorialMgr = { IsInFTE = function() return false end }
CarriageHandler = { GetCarriageNum = function() return 0 end }
NetMessageMgr = { HasRequest = function() return false end }
api_module = { ApiSearchRssReq = 1, ApiSearchNPCReq = 2, ApiDispatchTroopReq = 3, ApiTechniqueEndReq = 4, ApiTechniqueUpgradeReq = 5 }
VipHandler = { GetLevel = function() return 5 end }
PveHandler = { GetAP = function() return 1000 end, GetMaxAP = function() return 1000 end, ClientCalcAP = function() return 1000 end }
UserHandler = {
    GetPower = function() return 500000 end,
    GetCenterLevel = function() return 17 end,
    GetCivilization = function() return 1 end,
    GetPlayerId = function() return 9001 end,
    GetServerId = function() return 1001 end,
    GetPlayerName = function() return "TestGov" end,
    GetAllianceName = function() return "TestAlly" end,
    GetAllianceId = function() return 77 end,
}

GameTimer = {
    ServerTime = function() return _SIM.nowMs end
}

eng = {
    GetCachePath = function() return "$cacheDirLua" end
}

Utils = {
    FileExists = function(self, p)
        local f = io.open(p, "r")
        if f then f:close(); return true end
        return false
    end
}

function GameServerLog(ev, a1, a2, a3)
    _SIM.logs[#_SIM.logs + 1] = { e = ev, p1 = tostring(a1 or ""), p2 = tostring(a2 or ""), p3 = tostring(a3 or "") }
end

CityBuildRssHandler = {
    GetUserRss = function(self, rt) return _SIM.userRss[rt] or 0 end
}

CityBuildHandler = {
    GetMyCityPos = function()
        if _SIM.cityX == nil or _SIM.cityY == nil then return nil end
        return { x = _SIM.cityX, y = _SIM.cityY }
    end
}

WorldMapData = { MyChars = { TroopCount = 0 } }

RssSearchData = {
    MaxLv = _SIM.maxLv,
    LocalData = {}
}

HeroHandler = {
    Heros = _SIM.heroes,
    IsHeroLocked = function(self, hid) return false end,
    IsHeroInHome = function(self, hid)
        for _, tr in pairs(_SIM.activeTroops) do
            if tr.troop and tr.troop.heros then
                for _, h in ipairs(tr.troop.heros) do
                    if h.heroId == hid then return false end
                end
            end
        end
        return true
    end,
    GetHeroLeadershipWithVice = function(self, hid) return 50000 end,
    GetAllSendHeros = function(self) return {} end,
    GetHeroTags = function(self, hid)
        return _SIM.heroTags[hid]
    end,
    GetHeroConfig = function(self, hid)
        return _SIM.heroConfigs[hid]
    end,
}

TrainingHandler = {
    GetAllUnit = function(self) return _SIM.units end,
    GetUnitData = function(self, uid)
        for _, u in ipairs(_SIM.units) do
            if u.unitId == uid then
                return { BuildingType = u.isSiege and const_pb.SiegeWorkshop or 1, Tier = u.tier or 4, Type = u.isSiege and 4 or 1 }
            end
        end
        return { BuildingType = 1, Tier = 1, Type = 1 }
    end,
}

WorldMapHandler = {
    GetMyCityId = function(self) return _SIM.cityId end,
    GetChar = function(self, cid)
        if cid ~= nil and cid == _SIM.cityId then
            if _SIM.cityX == nil or _SIM.cityY == nil then return nil end
            return { pos = { x = _SIM.cityX, y = _SIM.cityY } }
        end
        return _SIM.nodesByCharId[cid]
    end,
    GetMyTroops = function(self) return _SIM.activeTroops end,
    GetTroopLimit = function(self) return _SIM.maxMarches end,
    CanCollectRss = function(self, rt) return true end,
    SetStayAfterBattle = function(self, v) end,
}

WorldMgr = {
    UpdateViewReq = function(self, x, y, r, b) end,
    DispatchTroopReq = function(self, heros, units, vice, dstPos, charId, isAtk)
        local hCopy = {}
        local hTotalKeys = 0
        local sumU = 0
        local resT = 1
        if type(heros) == "table" then
            for _, hid in pairs(heros) do hTotalKeys = hTotalKeys + 1 end
            for i, hid in ipairs(heros) do hCopy[i] = hid end
        end
        if type(units) == "table" then
            for _, u in ipairs(units) do sumU = sumU + (tonumber(u.unitCount) or 0) end
        end
        local nObj = _SIM.nodesByCharId[charId]
        if type(nObj) == "table" and type(nObj.rss) == "table" then
            resT = tonumber(nObj.rss.type) or 1
        end
        _SIM.dispatches[#_SIM.dispatches + 1] = {
            heros = hCopy,
            heroCount = hTotalKeys,
            unitCount = sumU,
            dstX = dstPos and dstPos.x or 0,
            dstY = dstPos and dstPos.y or 0,
            charId = charId,
            isAtk = isAtk,
        }
        local tHeros = {}
        for i, hid in ipairs(hCopy) do tHeros[i] = { heroId = hid } end
        _SIM.activeTroops[#_SIM.activeTroops + 1] = {
            troop = { heros = tHeros },
            target = { charId = charId },
            resType = resT,
        }
        if nObj and type(nObj.rss) == "table" then
            nObj.rss.troopId = #_SIM.activeTroops + 100
        end
        if _SIM.autoAck and RssSearchHandler and RssSearchHandler.OnAutoFarmDispatchAck then
            RssSearchHandler:OnAutoFarmDispatchAck(1)
        end
    end
}

function __setup_hero(hid, cap)
    _SIM.heroes[hid] = { Id = hid, cap = cap or 50000 }
end

function __setup_node(charId, rssType, lv, x, y, remain)
    local pt = { CharId = charId, X = x, Y = y, RssInfo = { Remain = remain } }
    _SIM.nodesByCharId[charId] = {
        playerId = 0,
        rss = { type = rssType, troopId = 0, remain = remain },
        RssInfo = { Remain = remain },
    }
    _SIM.searchPoints[rssType] = _SIM.searchPoints[rssType] or {}
    _SIM.searchPoints[rssType][lv] = _SIM.searchPoints[rssType][lv] or {}
    table.insert(_SIM.searchPoints[rssType][lv], pt)
    return pt
end

function __run_ticks(maxSteps)
    RssSearchHandler.Search = function(self, rssType, lv)
        _SIM.searches[#_SIM.searches + 1] = { rssType = rssType, lv = lv }
        _SIM.pendingSearch = { rssType = rssType, lv = lv }
    end
    for step = 1, (maxSteps or 80) do
        if _SIM.pendingSearch then
            local s = _SIM.pendingSearch
            _SIM.pendingSearch = nil
            local key = tostring(s.rssType) .. "_" .. tostring(s.lv)
            local pts = (_SIM.searchPoints[s.rssType] and _SIM.searchPoints[s.rssType][s.lv]) or {}
            RssSearchData.LocalData[key] = { Points = pts }
            RssSearchHandler:HandleAutoFarmSearchResult(s.rssType, s.lv, key)
            local w = tonumber(RssSearchHandler.autoFarmWaitMs) or 150
            _SIM.nowMs = _SIM.nowMs + math.max(150, w) + 5
        else
            RssSearchHandler:AutoFarmTick()
            local w = tonumber(RssSearchHandler.autoFarmWaitMs) or 600
            _SIM.nowMs = _SIM.nowMs + math.max(150, w) + 5
        end
    end
end
"@

            $pyCode = @'
import sys, os, json, zipfile, ctypes
repo_root = sys.argv[1]
prelude_path = sys.argv[2]
scenario_path = sys.argv[3]

sys.path.insert(0, os.path.join(repo_root, "Build", "lua_patches"))
import core_codec

bundle_path = os.path.join(repo_root, "Zigp", "tools", "patch_bundle", "ls_patch_bundle.zip")
with zipfile.ZipFile(bundle_path, "r") as zf:
    entry_name = "global/RssSearchHandler.ls" if "global/RssSearchHandler.ls" in zf.namelist() else "RssSearchHandler.ls"
    raw = zf.read(entry_name)

dec = core_codec.crypt_ls(raw, "RssSearchHandler.ls", encrypt=False)
r = core_codec.Reader(dec)
top = r.proto()
core_codec.verify_lua51_checkcode(top, "RssSearchHandler.ls")

methods = {}
code = top["code"]
consts = top["consts"]
for pc, ins in enumerate(code):
    opn = core_codec.OPNAMES[ins & 0x3F]
    if opn != "SETTABLE":
        continue
    a = (ins >> 6) & 0xFF
    c = (ins >> 14) & 0x1FF
    b = (ins >> 23) & 0x1FF
    if pc >= 2:
        i2 = code[pc - 2]
        i1 = code[pc - 1]
        if core_codec.OPNAMES[i2 & 0x3F] == "LOADK" and core_codec.OPNAMES[i1 & 0x3F] == "CLOSURE":
            k_idx = (i2 >> 14) & 0x3FFFF
            p_idx = (i1 >> 14) & 0x3FFFF
            if k_idx < len(consts) and consts[k_idx][0] == 4:
                methods[consts[k_idx][1]] = p_idx
                continue
    if b >= 256 and pc >= 1:
        i1 = code[pc - 1]
        if core_codec.OPNAMES[i1 & 0x3F] == "CLOSURE":
            k_idx = b - 256
            p_idx = (i1 >> 14) & 0x3FFFF
            if k_idx < len(consts) and consts[k_idx][0] == 4:
                methods[consts[k_idx][1]] = p_idx

dll = core_codec._engine_dll
dll.luaL_openlibs.argtypes = [ctypes.c_void_p]
dll.lua_pcall.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_int, ctypes.c_int]
dll.lua_pcall.restype = ctypes.c_int
dll.lua_setfield.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_char_p]
dll.lua_getfield.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_char_p]
dll.lua_createtable.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_int]

L = dll.luaL_newstate()
dll.luaL_openlibs(L)

rc_full = dll.luaL_loadbuffer(L, dec, len(dec), b"RssSearchHandler.ls")
if rc_full != 0:
    raise RuntimeError("luaL_loadbuffer failed for full RssSearchHandler.ls")
dll.lua_close(L)

L = dll.luaL_newstate()
dll.luaL_openlibs(L)

def run_lua_bytes(src_bytes, chunk_name):
    rc = dll.luaL_loadbuffer(L, src_bytes, len(src_bytes), chunk_name.encode("utf-8"))
    if rc != 0:
        sz = ctypes.c_size_t(0)
        err = dll.lua_tolstring(L, -1, ctypes.byref(sz))
        raise RuntimeError(f"load {chunk_name}: {err.decode('utf-8', 'replace') if err else rc}")
    rc = dll.lua_pcall(L, 0, 0, 0)
    if rc != 0:
        sz = ctypes.c_size_t(0)
        err = dll.lua_tolstring(L, -1, ctypes.byref(sz))
        raise RuntimeError(f"exec {chunk_name}: {err.decode('utf-8', 'replace') if err else rc}")

with open(prelude_path, "rb") as fp:
    run_lua_bytes(fp.read(), "@prelude.lua")

dll.lua_createtable(L, 0, 16)
for mname, pidx in methods.items():
    p = top["protos"][pidx]
    wrap = {
        "src": p["src"], "line": 1, "last": 1,
        "nups": 0, "params": 0, "vararg": 0, "stack": 2,
        "code": [core_codec.ABx("CLOSURE", 0, 0), core_codec.ABC("RETURN", 0, 2, 0)],
        "consts": [], "protos": [p], "lines": [1, 1], "locs": [], "upvs": []
    }
    w = core_codec.Writer(r.header)
    w.proto(wrap)
    chunk = bytes(w.out)
    rc = dll.luaL_loadbuffer(L, chunk, len(chunk), mname.encode("utf-8"))
    if rc != 0:
        raise RuntimeError(f"load proto {mname} failed: {rc}")
    rc = dll.lua_pcall(L, 0, 1, 0)
    if rc != 0:
        raise RuntimeError(f"eval proto {mname} failed: {rc}")
    dll.lua_setfield(L, -2, mname.encode("utf-8"))

dll.lua_setfield(L, -10002, b"RssSearchHandler")

with open(scenario_path, "rb") as fs:
    run_lua_bytes(fs.read(), "@scenario.lua")

dll.lua_getfield(L, -10002, b"__TEST_RESULT")
sz = ctypes.c_size_t(0)
res_ptr = dll.lua_tolstring(L, -1, ctypes.byref(sz))
if not res_ptr:
    raise RuntimeError("__TEST_RESULT was not set by scenario.lua")
res_text = ctypes.string_at(res_ptr, sz.value).decode("utf-8")
dll.lua_close(L)
print(res_text)
'@

            [System.IO.File]::WriteAllText($preludePath, $preludeLua, [System.Text.Encoding]::ASCII)
            [System.IO.File]::WriteAllText($scenPath, $ScenarioLua, [System.Text.Encoding]::ASCII)
            [System.IO.File]::WriteAllText($runnerPy, $pyCode, [System.Text.Encoding]::ASCII)

            $rawOut = & python $runnerPy $script:RepoRoot $preludePath $scenPath 2>&1
            if ($LASTEXITCODE -ne 0) {
                throw ("Lua harness failed (exit $LASTEXITCODE): " + ($rawOut -join "`n"))
            }
            $jsonLine = @($rawOut | Where-Object { $_ -and ([string]$_).Trim().StartsWith("{") }) | Select-Object -Last 1
            if (-not $jsonLine) {
                throw ("Lua harness returned no JSON: " + ($rawOut -join "`n"))
            }
            return ($jsonLine | ConvertFrom-Json)
        }

        It "R1-Test 1: Dispatches across 4 unlocked slots using 1 primary Gathering commander each and never falls back when a 5th slot opens" {
            $scen = @'
_SIM.maxMarches = 4
for _, gid in ipairs({15, 33, 38, 102}) do
    __setup_hero(gid, 50000)
end
for _, cid in ipairs({108, 119, 11}) do
    __setup_hero(cid, 80000)
end
__setup_node(1001, 1, 3, 530, 500, 150000)
__setup_node(1002, 2, 3, 535, 500, 150000)
__setup_node(1003, 3, 3, 540, 500, 150000)
__setup_node(1004, 4, 3, 545, 500, 150000)
__setup_node(1005, 1, 3, 550, 500, 150000)

__run_ticks(120)

local dispatchesAt4 = #_SIM.dispatches
_SIM.maxMarches = 5
__run_ticks(30)

local lastStat2 = ""
for _, lg in ipairs(_SIM.logs) do
    if lg.e == "AutoFogFarmStat" then lastStat2 = lg.p2 end
end

__TEST_RESULT = __to_json({
    dispatchesAt4 = dispatchesAt4,
    dispatchesAfterSlot5 = #_SIM.dispatches,
    dispatches = _SIM.dispatches,
    lastStat2 = lastStat2,
})
'@
            $res = Invoke-RssSearchLuaScenario -ScenarioLua $scen -MaxDistKm 50 -MinRssRemain 100
            [int]$res.dispatchesAt4 | Should Be 4
            [int]$res.dispatchesAfterSlot5 | Should Be 4
            $res.dispatches.Count | Should Be 4

            $allowedGather = @(15, 33, 38, 102)
            $forbiddenCombat = @(108, 119, 11)
            $usedHeroes = @()
            foreach ($d in $res.dispatches) {
                [int]$d.heroCount | Should Be 1
                $d.heros.Count | Should Be 1
                $hid = [int]$d.heros[0]
                ($allowedGather -contains $hid) | Should Be $true
                ($forbiddenCombat -contains $hid) | Should Be $false
                $usedHeroes += $hid
            }
            (@($usedHeroes | Select-Object -Unique)).Count | Should Be 4
            $res.lastStat2 | Should Match "^0\|"
        }

        It "R1-Test 2: Stops at 2 Gathering marches across 5 open slots with zero combat fallback and validates IsGatheringHero across Tag-9 & edge cases" {
            $scen = @'
_SIM.maxMarches = 5
for _, gid in ipairs({15, 38}) do
    __setup_hero(gid, 50000)
end
for _, cid in ipairs({52, 60, 76, 108, 119, 11}) do
    __setup_hero(cid, 80000)
end
__setup_node(2001, 1, 3, 530, 500, 150000)
__setup_node(2002, 2, 3, 535, 500, 150000)
__setup_node(2003, 3, 3, 540, 500, 150000)

__run_ticks(90)

local lastStat2 = ""
for _, lg in ipairs(_SIM.logs) do
    if lg.e == "AutoFogFarmStat" then lastStat2 = lg.p2 end
end

local hasIsGath = (type(RssSearchHandler.IsGatheringHero) == "function")
local tag9Ids = {15, 24, 32, 33, 34, 38, 102, 105, 116, 134, 463, 572, 573, 627}
local nonGathIds = {52, 60, 76, 108, 119}
local tag9Pass = true
local nonGathPass = true
local edgeStringTag = false
local edgeEmptyTblGath = false
local edgeNilNonGath = false

if hasIsGath then
    for _, id in ipairs(tag9Ids) do
        if RssSearchHandler:IsGatheringHero(id) ~= true then tag9Pass = false end
    end
    for _, id in ipairs(nonGathIds) do
        if RssSearchHandler:IsGatheringHero(id) == true then nonGathPass = false end
    end
    -- Non-table GetHeroTags (e.g. raw string from HeroHandler.ls#154) falls back to GetHeroConfig.Tag
    _SIM.heroTags[9001] = "4,9,13"
    _SIM.heroConfigs[9001] = { Tag = "4,9,13" }
    edgeStringTag = (RssSearchHandler:IsGatheringHero(9001) == true)

    -- Empty-table GetHeroTags falls back to GetHeroConfig.Tag
    _SIM.heroTags[9003] = {}
    _SIM.heroConfigs[9003] = { Tag = "4,9,14" }
    edgeEmptyTblGath = (RssSearchHandler:IsGatheringHero(9003) == true)

    -- Nil GetHeroTags + non-gathering GetHeroConfig.Tag returns false
    _SIM.heroTags[9002] = nil
    _SIM.heroConfigs[9002] = { Tag = "1,6,11" }
    edgeNilNonGath = (RssSearchHandler:IsGatheringHero(9002) == false)
end

__TEST_RESULT = __to_json({
    dispatches = _SIM.dispatches,
    lastStat2 = lastStat2,
    hasIsGath = hasIsGath,
    tag9Pass = tag9Pass,
    nonGathPass = nonGathPass,
    edgeStringTag = edgeStringTag,
    edgeEmptyTblGath = edgeEmptyTblGath,
    edgeNilNonGath = edgeNilNonGath,
})
'@
            $res = Invoke-RssSearchLuaScenario -ScenarioLua $scen -MaxDistKm 50 -MinRssRemain 100
            $res.dispatches.Count | Should Be 2
            $allowed = @(15, 38)
            $forbidden = @(52, 60, 76, 108, 119, 11)
            foreach ($d in $res.dispatches) {
                [int]$d.heroCount | Should Be 1
                $hid = [int]$d.heros[0]
                ($allowed -contains $hid) | Should Be $true
                ($forbidden -contains $hid) | Should Be $false
            }
            $res.lastStat2 | Should Match "^0\|"
            [bool]$res.hasIsGath | Should Be $true
            [bool]$res.tag9Pass | Should Be $true
            [bool]$res.nonGathPass | Should Be $true
            [bool]$res.edgeStringTag | Should Be $true
            [bool]$res.edgeEmptyTblGath | Should Be $true
            [bool]$res.edgeNilNonGath | Should Be $true
        }

        It "R2-Test 1: Multi-level sweep selects nearest 3 km Lv 3 node over distant 48 km Lv 6 node and rejects nodes beyond MaxDistKm" {
            $scen = @'
_SIM.maxMarches = 1
__setup_hero(15, 50000)

-- City at (500, 500), MaxDistKm = 50 (500 map units)
-- Lv 6 at 48 km, Lv 3 at 3 km, Lv 6 at 51 km (> MaxDistKm)
__setup_node(6001, 1, 6, 980, 500, 630000)
__setup_node(3001, 1, 3, 530, 500, 120000)
local pt51 = __setup_node(6002, 1, 6, 1010, 500, 630000)

-- Verify SelectBestAutoFarmPoint strictly rejects 51 km (> 50 km)
local rejected51 = (RssSearchHandler:SelectBestAutoFarmPoint({ pt51 }, 6, 1) == nil)

__run_ticks(30)

__TEST_RESULT = __to_json({
    rejected51 = rejected51,
    dispatches = _SIM.dispatches,
    logs = _SIM.logs,
})
'@
            $res = Invoke-RssSearchLuaScenario -ScenarioLua $scen -MaxDistKm 50 -MinRssRemain 100 -EnabledResources @(1)
            [bool]$res.rejected51 | Should Be $true
            $res.dispatches.Count | Should Be 1
            [int]$res.dispatches[0].charId | Should Be 3001
            [int]$res.dispatches[0].dstX | Should Be 530
            [int]$res.dispatches[0].dstY | Should Be 500
        }

        It "R2-Test 2: Enforces tie-breakers, preserves Lv 2 winner when Lv 6 is empty, fails closed on nil coords/rem<=0, sets 600ms ack wait, and syncs MAX_KM" {
            $scen = @'
_SIM.maxMarches = 1
__setup_hero(15, 50000)

-- 1. Equal distance & equal level -> higher remain wins
local pLowRem  = __setup_node(7001, 1, 3, 530, 500, 120000)
local pHighRem = __setup_node(7002, 1, 3, 530, 500, 250000)
local bestRem = RssSearchHandler:SelectBestAutoFarmPoint({ pLowRem, pHighRem }, 3, 1)

-- 2. Equal distance, different level across sweep -> higher level wins
_SIM.searchPoints = {}
_SIM.nodesByCharId = {}
__setup_node(7010, 1, 2, 530, 500, 250000)
__setup_node(7011, 1, 4, 530, 500, 100000)
_SIM.maxLv = { [1] = 4, [2] = 1, [3] = 1, [4] = 1 }
RssSearchData.MaxLv = _SIM.maxLv
__run_ticks(20)
local tieLevelWinner = _SIM.dispatches[1] and _SIM.dispatches[1].charId or 0

-- 3. Empty final level (Lv 6 returns {}) preserves Lv 2 (3 km, 85000) winner & logs Lv 2 metadata
_SIM.dispatches = {}
_SIM.activeTroops = {}
_SIM.logs = {}
_SIM.searchPoints = {}
_SIM.nodesByCharId = {}
_SIM.pendingSearch = nil
_SIM.maxLv = { [1] = 6, [2] = 1, [3] = 1, [4] = 1 }
RssSearchData.MaxLv = _SIM.maxLv
RssSearchHandler.autoFarmTick = 0
RssSearchHandler.autoFarmWaitMs = 0
RssSearchHandler._lastPendingHeroId = nil
RssSearchHandler._farmSweepActive = false
RssSearchHandler._farmSteppingActive = false
RssSearchHandler._farmSweepBest = nil
RssSearchHandler._farmCurLv = 0
RssSearchHandler._farmOrderIdx = 1
RssSearchHandler._resExhaustUntil = {}
__setup_node(2002, 1, 2, 530, 500, 85000)
__run_ticks(25)
local emptyFinalWinner = _SIM.dispatches[1] and _SIM.dispatches[1].charId or 0
local farmLogP1 = ""
local farmLogP3 = ""
for _, lg in ipairs(_SIM.logs) do
    if lg.e == "AutoFogFarm" then
        farmLogP1 = lg.p1
        farmLogP3 = lg.p3
    end
end

-- 4. rem <= 0 returns nil even when MinRssRemain = 0
local pZero = __setup_node(8001, 1, 2, 530, 500, 0)
local zeroRes = RssSearchHandler:SelectBestAutoFarmPoint({ pZero }, 2, 1)

-- 5. nil city coords returns nil (fail closed)
local pValid = __setup_node(8002, 1, 2, 530, 500, 50000)
local savedX, savedY = _SIM.cityX, _SIM.cityY
_SIM.cityX, _SIM.cityY = nil, nil
local nilCoordRes = RssSearchHandler:SelectBestAutoFarmPoint({ pValid }, 2, 1)
_SIM.cityX, _SIM.cityY = savedX, savedY

-- 6. OnAutoFarmDispatchAck sets autoFarmWaitMs = 600
RssSearchHandler._lastPendingHeroId = 15
RssSearchHandler._lastPendingCharId = 2002
RssSearchHandler._lastPendingResIdx = 1
RssSearchHandler._lastPendingTs = _SIM.nowMs
RssSearchHandler.autoFarmWaitMs = 2500
RssSearchHandler:OnAutoFarmDispatchAck(1)
local ackWaitMs = tonumber(RssSearchHandler.autoFarmWaitMs) or -1

__TEST_RESULT = __to_json({
    bestRemCharId = bestRem and bestRem.CharId or 0,
    tieLevelWinner = tieLevelWinner,
    emptyFinalWinner = emptyFinalWinner,
    farmLogP1 = farmLogP1,
    farmLogP3 = farmLogP3,
    zeroRejected = (zeroRes == nil),
    nilCoordsRejected = (nilCoordRes == nil),
    ackWaitMs = ackWaitMs,
})
'@
            $res = Invoke-RssSearchLuaScenario -ScenarioLua $scen -MaxDistKm 50 -MinRssRemain 0 -EnabledResources @(1)
            [int]$res.bestRemCharId | Should Be 7002
            [int]$res.tieLevelWinner | Should Be 7011
            [int]$res.emptyFinalWinner | Should Be 2002
            $res.farmLogP1 | Should Match "\|2$"
            $res.farmLogP3 | Should Match "\|3\|85000$"
            [bool]$res.zeroRejected | Should Be $true
            [bool]$res.nilCoordsRejected | Should Be $true
            [int]$res.ackWaitMs | Should Be 600

            # PowerShell Flag Sync: MAX_KM=50 default and custom MAX_KM=25
            $cfgPath = Join-Path $fakeAccDir "Acc_1\save\autofarm_cfg.txt"
            [void](Enable-BoxDirectAutoFarmSave "Acc_1")
            $raw50 = [System.IO.File]::ReadAllText($cfgPath, [System.Text.Encoding]::ASCII)
            ($raw50 -match "(?m)^MAX_KM=50\r?$") | Should Be $true

            $script:FarmConfig.MaxDistKm = 25
            [void](Enable-BoxDirectAutoFarmSave "Acc_1")
            $raw25 = [System.IO.File]::ReadAllText($cfgPath, [System.Text.Encoding]::ASCII)
            ($raw25 -match "(?m)^MAX_KM=25\r?$") | Should Be $true
        }
    }

    Describe "Pure/Manual Mode Flag Suppression, Launcher & Bot Guards" {
        BeforeEach {
            Reset-AllMergedTestState
        }

        Context "Flag Sync & Disable Guards" {
            It "Blocks all Enable-BoxDirectAuto*Save, composite Sync-Box*, Enable-AllBoxesAutoTutorial, and Sync-BoxAllAutomationFlags on pure/manual boxes while preserving pause_tasks.on" {
            $sv1 = Join-Path $fakeAccDir "Acc_1\save"
            $sv2 = Join-Path $fakeAccDir "Acc_2\save"
            $allForbidden = @(
                "autotut.on", "autorotate.on", "autoserver.cfg", "autociv.cfg",
                "autofog.on", "autocave.on", "autofarm.on", "autoharvest.on",
                "autobarb.on", "autotrain.on", "autobuild.on", "autoresearch.on",
                "autocommander.on", "autorift.on", "autogift.on", "autoalliance.on",
                "autoclan.on", "automarket.on", "autouse.on", "autoevent.on"
            )
            foreach ($fn in $allForbidden) {
                [System.IO.File]::WriteAllText((Join-Path $sv1 $fn), "1", [System.Text.Encoding]::ASCII)
            }
            [System.IO.File]::WriteAllText((Join-Path $sv1 "pause_tasks.on"), "1", [System.Text.Encoding]::ASCII)
            [System.IO.File]::WriteAllText((Join-Path $sv1 "autobind_mail.on"), "1", [System.Text.Encoding]::ASCII)
            [System.IO.File]::WriteAllText((Join-Path $sv1 "autorename.on"), "1", [System.Text.Encoding]::ASCII)

            Set-BoxPureManualMode "Acc_1" $true $false
            (Test-IsBoxPureManualMode "Acc_1") | Should Be $true
            (Test-IsBoxPureManualMode "Acc_2") | Should Be $false

            foreach ($fn in $allForbidden) {
                (Join-Path $sv1 $fn) | Should Not Exist
            }
            (Join-Path $sv1 "pause_tasks.on")    | Should Exist
            (Join-Path $sv1 "autobind_mail.on")  | Should Exist
            (Join-Path $sv1 "autorename.on")     | Should Exist

            $script:SyncingChecks = $true
            $chkAutoFarm.Checked       = $true
            $chkAutoUse.Checked        = $true
            $chkExploreFogCave.Checked = $true
            $chkAutoBuild.Checked      = $true
            $chkAutoMarket.Checked     = $true
            $chkRotateChars.Checked    = $true
            $script:SyncingChecks = $false

            (Enable-BoxDirectAutoTutorialSave "Acc_1")  | Should Be $false
            (Enable-BoxDirectAutoBuildSave "Acc_1")     | Should Be $false
            (Enable-BoxDirectAutoResearchSave "Acc_1")  | Should Be $false
            (Enable-BoxDirectAutoCommanderSave "Acc_1") | Should Be $false
            (Enable-BoxDirectAutoRiftSave "Acc_1")      | Should Be $false
            (Enable-BoxDirectAutoGiftSave "Acc_1")      | Should Be $false
            (Enable-BoxDirectAutoAllianceSave "Acc_1")  | Should Be $false
            (Enable-BoxDirectAutoClanSave "Acc_1")      | Should Be $false
            (Enable-BoxDirectAutoCaveSave "Acc_1")      | Should Be $false
            (Enable-BoxDirectAutoFogSave "Acc_1")       | Should Be $false
            (Enable-BoxDirectAutoFarmSave "Acc_1")      | Should Be $false
            (Enable-BoxDirectAutoBarbSave "Acc_1")      | Should Be $false
            (Enable-BoxDirectAutoHarvestSave "Acc_1")   | Should Be $false
            (Enable-BoxDirectAutoTrainSave "Acc_1")     | Should Be $false
            (Enable-BoxDirectAutoMarketSave "Acc_1")    | Should Be $false
            (Enable-BoxDirectAutoEventSave "Acc_1")     | Should Be $false
            (Enable-BoxDirectAutoUseSave "Acc_1")       | Should Be $false
            (Enable-BoxDirectAutoRotateSave "Acc_1")    | Should Be $false

            (Sync-BoxAutoFarmHarvestSave "Acc_1" $true) | Should Be $false
            (Sync-BoxAutoUseGiftSave "Acc_1" $true)     | Should Be $false
            (Sync-BoxAutoFogCaveSave "Acc_1" $true)     | Should Be $false
            (Sync-BoxAllAutomationFlags "Acc_1" $null $true $true) | Should Be $false

            Enable-AllBoxesAutoTutorial
            (Join-Path $sv1 "autotut.on") | Should Not Exist
            (Join-Path $sv2 "autotut.on") | Should Exist

            [void](Sync-BoxAllAutomationFlags "Acc_2" $null $false $true)
            (Join-Path $sv2 "autofarm.on") | Should Exist
            foreach ($fn in $allForbidden) {
                (Join-Path $sv1 $fn) | Should Not Exist
            }
        }
        }

        Context "Launcher & Sandbox Guard" {
            It "Prevents Update-AccountLauncherBat and Launch-AccountBox from creating autotut.on, autoserver.cfg, autociv.cfg, or gameplay .on flags in pure/manual mode" {
            $sv1 = Join-Path $fakeAccDir "Acc_1\save"
            $meta = Get-AccountMeta
            $en1 = Ensure-AccountMetaEntry $meta "Acc_1"
            $en1.StarterCivId = 6
            $en1.TargetKingdom = "4121"
            $en1.TargetZone = 3
            $en1.Proxy = "10.10.1.1:8001:pu1:pp1"
            $meta["Acc_1"] = $en1
            Save-AccountMeta $meta

            $script:SyncingChecks = $true
            $chkAutoFarm.Checked       = $true
            $chkExploreFogCave.Checked = $true
            $chkAutoBuild.Checked      = $true
            $script:SyncingChecks = $false

            Set-BoxPureManualMode "Acc_1" $true $false
            [void](Update-AccountLauncherBat "Acc_1" $en1 800 450 $true $true)

            (Join-Path $fakeAccDir "Acc_1\Chay_Acc_1.bat") | Should Exist
            (Join-Path $sv1 "gid.txt")      | Should Exist
            (Join-Path $sv1 "install.json") | Should Exist
            (Join-Path $sv1 "autotut.on")     | Should Not Exist
            (Join-Path $sv1 "autoserver.cfg") | Should Not Exist
            (Join-Path $sv1 "autociv.cfg")    | Should Not Exist
            (Join-Path $sv1 "autofarm.on")    | Should Not Exist
            (Join-Path $sv1 "autofog.on")     | Should Not Exist
            (Join-Path $sv1 "autobuild.on")   | Should Not Exist

            Mock Get-RunningAccountProcesses { return @{} }
            Mock Sync-PendingLsDatPatch { return $false }
            Mock Get-RealBoxSaveReport { return @{ AppUid = ""; TargetRoleId = ""; ActiveRoleId = ""; Characters = @(); HasLoginToken = $false } }
            Mock Get-ConfiguredWindowSize { return @{ W = 800; H = 450; Label = "800x450"; KeepGame = $false } }
            Mock Find-SandboxieStart { return "C:\fake\Start.exe" }
            Mock Ensure-SandboxieBox {}
            Mock Reload-SandboxieConfiguration {}
            Mock Test-SandboxieBoxDefined { return $false }
            Mock Test-BoxProxyQuickCached { return @{ Ok = $true; Mode = "PROXY"; Scheme = "socks5"; Message = "OK" } }
            $script:PfSyncHit = $false
            Mock Install-OrSyncProxiFyreService { $script:PfSyncHit = $true; return @{ Ok = $true; Message = "OK" } }

            $prevChkSbie = $chkUseSandboxie
            try {
                $chkUseSandboxie = @{ Checked = $true }
                Launch-AccountBox "Acc_1" $true
            } finally {
                $chkUseSandboxie = $prevChkSbie
            }

            $script:PfSyncHit | Should Be $true
            (Join-Path $sv1 "autotut.on")     | Should Not Exist
            (Join-Path $sv1 "autoserver.cfg") | Should Not Exist
            (Join-Path $sv1 "autociv.cfg")    | Should Not Exist
            (Join-Path $sv1 "autofarm.on")    | Should Not Exist
            (Join-Path $sv1 "autofog.on")     | Should Not Exist
            (Join-Path $sv1 "autobuild.on")   | Should Not Exist
        }
        }

        Context "Bot Entrypoint & ScoutState Guards" {
            It "Returns early in Initialize-BoxScoutState and all Invoke-Auto*StepForBox bots when pure/manual mode is active" {
            $sv1 = Join-Path $fakeAccDir "Acc_1\save"
            $script:ScoutBoxState.Clear()
            Set-BoxPureManualMode "Acc_1" $true $false
            Mock Get-RunningAccountProcesses { return @{ "Acc_1" = @{ PID = 99999; Handle = [IntPtr]::Zero } } }

            $initRes = Initialize-BoxScoutState "Acc_1"
            $initRes | Should BeNullOrEmpty
            $script:ScoutBoxState.ContainsKey("Acc_1") | Should Be $false
            (Join-Path $sv1 "autofog.on") | Should Not Exist

            {
                Invoke-ScoutFogCaveStepForBox "Acc_1" $true
                Invoke-AutoFarmHarvestStepForBox "Acc_1" $true
                Invoke-AutoGiftUseStepForBox "Acc_1" $true
                Invoke-AutoHarvestStepForBox "Acc_1" $true
                Invoke-AutoTrainStepForBox "Acc_1" $true
                Invoke-AutoBuildStepForBox "Acc_1" $true
                Invoke-AutoResearchStepForBox "Acc_1" $true
                Invoke-AutoCommanderStepForBox "Acc_1" $true
                Invoke-AutoRiftStepForBox "Acc_1" $true
                Invoke-AutoAllianceStepForBox "Acc_1" $true
                Invoke-AutoClanStepForBox "Acc_1" $true
                Invoke-AutoBarbStepForBox "Acc_1" $true
                Invoke-AutoEventStepForBox "Acc_1" $true
                Invoke-AutoMarketStepForBox "Acc_1" $true
            } | Should Not Throw

            foreach ($fn in @("autofog.on","autocave.on","autofarm.on","autoharvest.on","autogift.on","autouse.on","autotrain.on","autobuild.on","autoresearch.on","autocommander.on","autorift.on","autoalliance.on","autoclan.on","autobarb.on","autoevent.on","automarket.on","autotut.on")) {
                (Join-Path $sv1 $fn) | Should Not Exist
            }
        }
        }
    }

    Describe "Non-Destructive Workspace Integrity" {
        It "Leaves real repo Accounts\ and config\ files completely untouched" {
            $realAccountsAfter = if (Test-Path -LiteralPath $realAccountsDir) {
                @((Get-ChildItem -LiteralPath $realAccountsDir -Directory -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Name | Sort-Object)) -join "|"
            } else { "__MISSING__" }
            $realMetaHashAfter = if (Test-Path -LiteralPath $realMetaPath) {
                (Get-FileHash -LiteralPath $realMetaPath -Algorithm SHA256).Hash
            } else { "__MISSING__" }
            $realAutoHashAfter = if (Test-Path -LiteralPath $realAutoCfgPath) {
                (Get-FileHash -LiteralPath $realAutoCfgPath -Algorithm SHA256).Hash
            } else { "__MISSING__" }
            $realGiftHashAfter = if (Test-Path -LiteralPath $realGiftCfgPath) {
                (Get-FileHash -LiteralPath $realGiftCfgPath -Algorithm SHA256).Hash
            } else { "__MISSING__" }
            $realUseHashAfter = if (Test-Path -LiteralPath $realUseCfgPath) {
                (Get-FileHash -LiteralPath $realUseCfgPath -Algorithm SHA256).Hash
            } else { "__MISSING__" }
            $realMarketHashAfter = if (Test-Path -LiteralPath $realMarketCfgPath) {
                (Get-FileHash -LiteralPath $realMarketCfgPath -Algorithm SHA256).Hash
            } else { "__MISSING__" }
            $realConfigCountAfter = if (Test-Path -LiteralPath $realConfigDir) {
                @(Get-ChildItem -LiteralPath $realConfigDir -File -ErrorAction SilentlyContinue).Count
            } else { -1 }

            $realAccountsAfter    | Should Be $realAccountsBefore
            $realMetaHashAfter    | Should Be $realMetaHashBefore
            $realAutoHashAfter    | Should Be $realAutoHashBefore
            $realGiftHashAfter    | Should Be $realGiftHashBefore
            $realUseHashAfter     | Should Be $realUseHashBefore
            $realMarketHashAfter  | Should Be $realMarketHashBefore
            $realConfigCountAfter | Should Be $realConfigCountBefore
        }
    }
}
finally {
    try {
        if (Get-Command Stop-LanUpdateServer -ErrorAction SilentlyContinue) {
            Stop-LanUpdateServer
        }
    } catch {}
    try {
        if ("RoKWin32" -as [type]) {
            [RoKWin32]::SyncAutoArranger($false, "HORIZONTAL", 0, 0, $true, "", $false)
        }
    } catch {}
    try {
        if ("RoKAsyncEngine" -as [type]) {
            [RoKAsyncEngine]::StopBackgroundMonitor()
        }
    } catch {}
    try {
        if ($form -is [System.Windows.Forms.Form]) {
            $form.Dispose()
        }
    } catch {}
    $env:ZIGP_TEST_MODE = $script:PrevZigpTestMode
    $Global:ToolRoot = $script:PrevGlobalToolRoot
    Remove-MergedTestTempTreeSafely $script:TestTempRoot
}
