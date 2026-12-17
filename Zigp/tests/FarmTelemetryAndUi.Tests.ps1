#requires -Version 5.1
# ==============================================================================
# M4 Acceptance & Regression Tests: R2 Gathering Commander Telemetry & UI (4+ Heroes)
# Pester 3.4.0 compatible, headless ($env:ZIGP_TEST_MODE = '1'), isolated via TestDrive
# ==============================================================================

$script:RepoRoot = Split-Path -Parent $PSScriptRoot

function Write-BoxLogLines {
    param(
        [string]$AccountsDir,
        [string]$BoxName,
        [string[]]$Lines
    )
    $saveDir = Join-Path $AccountsDir "$BoxName\save"
    New-Item -ItemType Directory -Path $saveDir -Force | Out-Null
    $logPath = Join-Path $saveDir "log.txt"
    $ts = (Get-Date).ToString("yyyy-MM-dd HH:mm:ss")
    $formatted = foreach ($l in $Lines) { "[$ts] $l" }
    [System.IO.File]::WriteAllLines($logPath, [string[]]$formatted, (New-Object System.Text.UTF8Encoding($false)))
    return $logPath
}

Describe "R2: Gathering Commander Telemetry & Display (4+ Active Marches)" {
    BeforeAll {
        $script:IsoRoot = Join-Path (Get-Item "TestDrive:\").FullName "iso_tel_ui"
        New-Item -ItemType Directory -Path (Join-Path $script:IsoRoot "config"), (Join-Path $script:IsoRoot "logs"), (Join-Path $script:IsoRoot "Accounts"), (Join-Path $script:IsoRoot "assets\icons\portraits") -Force | Out-Null

        foreach ($fn in @("hero_1.png", "hero_3.png", "hero_10.png", "hero_11.png", "hero_15.png", "hero_24.png", "hero_34.png", "hero_36.png", "hero_38.png", "hero_61.png")) {
            $srcPng = Join-Path $script:RepoRoot ("assets\icons\portraits\" + $fn)
            if ([System.IO.File]::Exists($srcPng)) {
                Copy-Item -LiteralPath $srcPng -Destination (Join-Path $script:IsoRoot "assets\icons\portraits\$fn") -Force
            }
        }
        foreach ($icoFn in @("commander.png", "food.png", "wood.png", "stone.png", "gold.png", "gem.png")) {
            $srcIco = Join-Path $script:RepoRoot ("assets\icons\" + $icoFn)
            if ([System.IO.File]::Exists($srcIco)) {
                Copy-Item -LiteralPath $srcIco -Destination (Join-Path $script:IsoRoot "assets\icons\$icoFn") -Force
            }
        }

        $env:ZIGP_TEST_MODE = "1"
        $Global:ToolRoot = $script:IsoRoot

        $mods = @(
            "Core\01_Config.ps1",
            "Core\02_Win32Native.ps1",
            "Engine\01_SaveParser.ps1",
            "Engine\02_BoxFlagSync.ps1",
            "Engine\03_ProxyEngine.ps1",
            "Engine\04_SandboxManager.ps1",
            "Engine\07_BulkAccountEngine.ps1",
            "Engine\05_SystemOptimizer.ps1",
            "Engine\06_AutoUpdater.ps1",
            "Bots\01_TelemetryState.ps1",
            "Bots\02_WorldBot.ps1",
            "Bots\03_CityEconomyBot.ps1",
            "Bots\04_RewardAllianceBot.ps1",
            "Bots\05_CommanderRiftBot.ps1",
            "Bots\06_VisualTreesData.ps1",
            "Bots\07_AutoMarketBot.ps1",
            "Bots\08_AccountOpsBot.ps1",
            "UI\01_UiComponents.ps1",
            "UI\02_AccountDialogs.ps1",
            "UI\03_FeatureDialogs.ps1",
            "UI\04_StrategyDialogs.ps1",
            "UI\07_OrderDialogs.ps1",
            "UI\08_BoxContextDialogs.ps1",
            "UI\05_MainForm.ps1"
        )
        foreach ($m in $mods) {
            if ($m -eq "UI\05_MainForm.ps1" -and [string]::IsNullOrEmpty($BaseGameDir)) {
                $BaseGameDir = $script:IsoRoot
            }
            . (Join-Path $script:RepoRoot ("src\" + $m))
        }
        [RoKWin32]::IconsDir = Join-Path $script:RepoRoot "assets\icons"
    }

    AfterAll {
        if (Get-Command Clear-HeroPortraitBitmapCache -ErrorAction SilentlyContinue) {
            Clear-HeroPortraitBitmapCache
        }
        if ($form) { $form.Dispose() }
    }

    BeforeEach {
        if ($script:ScoutStateFileCache) { $script:ScoutStateFileCache.Clear() }
        if ($script:LiveTelemetryCache)  { $script:LiveTelemetryCache.Clear() }
    }

    Context "Telemetry parsing: Get-BoxScoutSaveState & Get-LiveSessionBoxTelemetry" {
        It "parses 4, 5, and 6+ active hero IDs from AutoFogFarmStat field '3' without capping at 3" {
            $launchUtc = [DateTime]::UtcNow.AddMinutes(-5)
            $cases = @(
                @{ Box = "Acc_R2_4"; Csv = "1,3,10,11";          Active = 4; Max = 5; Expected = @(1, 3, 10, 11) },
                @{ Box = "Acc_R2_5"; Csv = "1,3,10,11,36";       Active = 5; Max = 5; Expected = @(1, 3, 10, 11, 36) },
                @{ Box = "Acc_R2_6"; Csv = "1,3,10,11,36,61,10"; Active = 6; Max = 6; Expected = @(1, 3, 10, 11, 36, 61) } # deduped preserving order
            )

            foreach ($c in $cases) {
                $line = '{"1":"' + $c.Active + '/' + $c.Max + '","2":"1|50000","3":"' + $c.Csv + '","E":"AutoFogFarmStat"}'
                [void](Write-BoxLogLines -AccountsDir $AccountsRoot -BoxName $c.Box -Lines @($line))

                $sv = Get-BoxScoutSaveState $c.Box
                [int]$sv.FarmActiveMarches | Should Be $c.Active
                [int]$sv.FarmMaxMarches    | Should Be $c.Max
                @($sv.FarmActiveHeroIds).Count | Should Be $c.Expected.Count
                for ($i = 0; $i -lt $c.Expected.Count; $i++) {
                    [int]$sv.FarmActiveHeroIds[$i] | Should Be $c.Expected[$i]
                }

                $tel = Get-LiveSessionBoxTelemetry -AccName $c.Box -LaunchUtc $launchUtc -WasAlreadyRunning $false
                [int]$tel.FarmActiveMarches | Should Be $c.Active
                [int]$tel.FarmMaxMarches    | Should Be $c.Max
                @($tel.FarmActiveHeroIds).Count | Should Be $c.Expected.Count
                for ($i = 0; $i -lt $c.Expected.Count; $i++) {
                    [int]$tel.FarmActiveHeroIds[$i] | Should Be $c.Expected[$i]
                }
            }
        }

        It "guards legacy logs without field '3': returns empty when FarmActiveMarches == 0 and caps fallback when > 0" {
            $launchUtc = [DateTime]::UtcNow.AddMinutes(-5)

            # Case 1: Legacy log has historical AutoFogFarm dispatches, then AutoFogFarmStat shows 0/5 without field "3"
            [void](Write-BoxLogLines -AccountsDir $AccountsRoot -BoxName "Acc_R2_LegacyZero" -Lines @(
                '{"1":"1|5","2":"3|40000","3":"1000,1000|5|50000","E":"AutoFogFarm"}',
                '{"1":"2|5","2":"36|40000","3":"1010,1010|6|50000","E":"AutoFogFarm"}',
                '{"1":"0/5","2":"5|200000","E":"AutoFogFarmStat"}'
            ))

            $sv0 = Get-BoxScoutSaveState "Acc_R2_LegacyZero"
            [int]$sv0.FarmActiveMarches | Should Be 0
            @($sv0.FarmActiveHeroIds).Count | Should Be 0

            $tel0 = Get-LiveSessionBoxTelemetry -AccName "Acc_R2_LegacyZero" -LaunchUtc $launchUtc -WasAlreadyRunning $false
            [int]$tel0.FarmActiveMarches | Should Be 0
            @($tel0.FarmActiveHeroIds).Count | Should Be 0

            # Case 2: Legacy log has 4 historical dispatches, AutoFogFarmStat shows 2/5 without field "3" -> fallback <= 2 distinct recent IDs
            [void](Write-BoxLogLines -AccountsDir $AccountsRoot -BoxName "Acc_R2_LegacyTwo" -Lines @(
                '{"1":"1|5","2":"1|40000","3":"1000,1000|5|50000","E":"AutoFogFarm"}',
                '{"1":"2|5","2":"3|40000","3":"1010,1010|6|50000","E":"AutoFogFarm"}',
                '{"1":"3|5","2":"10|40000","3":"1020,1020|7|50000","E":"AutoFogFarm"}',
                '{"1":"4|5","2":"11|40000","3":"1030,1030|8|50000","E":"AutoFogFarm"}',
                '{"1":"2/5","2":"3|120000","E":"AutoFogFarmStat"}'
            ))

            $sv2 = Get-BoxScoutSaveState "Acc_R2_LegacyTwo"
            [int]$sv2.FarmActiveMarches | Should Be 2
            @($sv2.FarmActiveHeroIds).Count | Should Be 2
            [int]$sv2.FarmActiveHeroIds[0] | Should Be 10
            [int]$sv2.FarmActiveHeroIds[1] | Should Be 11

            $tel2 = Get-LiveSessionBoxTelemetry -AccName "Acc_R2_LegacyTwo" -LaunchUtc $launchUtc -WasAlreadyRunning $false
            [int]$tel2.FarmActiveMarches | Should Be 2
            @($tel2.FarmActiveHeroIds).Count | Should Be 2
        }

        It "returns default empty FarmActiveHeroIds when log.txt does not exist" {
            $telEmpty = Get-LiveSessionBoxTelemetry -AccName "Acc_NonExistent_XYZ" -LaunchUtc ([DateTime]::UtcNow) -WasAlreadyRunning $false
            @($telEmpty.FarmActiveHeroIds).Count | Should Be 0
            [int]$telEmpty.FarmActiveMarches | Should Be 0
        }

        It "simulates 4/4 (34,24,38,15), 5/5, and 6/6 AutoFogFarmStat logs across SaveState, LiveTelemetry, and DisplayModel" {
            $launchUtc = [DateTime]::UtcNow.AddMinutes(-5)
            $cases = @(
                @{ Box = "Acc_Sim_44"; Active = 4; Max = 4; Idle = "7|334641"; Csv = "34,24,38,15";          Expected = @(34, 24, 38, 15) },
                @{ Box = "Acc_Sim_55"; Active = 5; Max = 5; Idle = "4|210000"; Csv = "34,24,38,15,1";        Expected = @(34, 24, 38, 15, 1) },
                @{ Box = "Acc_Sim_66"; Active = 6; Max = 6; Idle = "2|120000"; Csv = "34,24,38,15,1,3";      Expected = @(34, 24, 38, 15, 1, 3) }
            )

            foreach ($c in $cases) {
                $line = '{"1":"' + $c.Active + '/' + $c.Max + '","2":"' + $c.Idle + '","3":"' + $c.Csv + '","E":"AutoFogFarmStat"}'
                [void](Write-BoxLogLines -AccountsDir $AccountsRoot -BoxName $c.Box -Lines @($line))

                $sv = Get-BoxScoutSaveState $c.Box
                [int]$sv.FarmActiveMarches | Should Be $c.Active
                [int]$sv.FarmMaxMarches    | Should Be $c.Max
                @($sv.FarmActiveHeroIds).Count | Should Be $c.Expected.Count
                for ($i = 0; $i -lt $c.Expected.Count; $i++) {
                    [int]$sv.FarmActiveHeroIds[$i] | Should Be $c.Expected[$i]
                }

                $tel = Get-LiveSessionBoxTelemetry -AccName $c.Box -LaunchUtc $launchUtc -WasAlreadyRunning $false
                [int]$tel.FarmActiveMarches | Should Be $c.Active
                [int]$tel.FarmMaxMarches    | Should Be $c.Max
                @($tel.FarmActiveHeroIds).Count | Should Be $c.Expected.Count
                for ($i = 0; $i -lt $c.Expected.Count; $i++) {
                    [int]$tel.FarmActiveHeroIds[$i] | Should Be $c.Expected[$i]
                }

                $model = Get-FarmGatheringCommanderDisplayModel $sv
                [int]$model.ActiveMarches | Should Be $c.Active
                [int]$model.MaxMarches    | Should Be $c.Max
                @($model.Commanders).Count | Should Be $c.Expected.Count
                for ($i = 0; $i -lt $c.Expected.Count; $i++) {
                    [int]$model.Commanders[$i].HeroId | Should Be $c.Expected[$i]
                    $model.Commanders[$i].Name | Should Not BeNullOrEmpty
                    $model.Commanders[$i].HasPortraitFile | Should Be $true
                }
            }
        }

        It "falls back to 4 distinct AutoFogFarm dispatches when field '3' is '0' or '' and FarmActiveMarches == 4, and guards 0/4" {
            $launchUtc = [DateTime]::UtcNow.AddMinutes(-5)
            $dispatches = @(
                '{"1":"1|5","2":"34|80000","3":"1000,1000|5|50000","E":"AutoFogFarm"}',
                '{"1":"2|5","2":"24|80000","3":"1010,1010|6|50000","E":"AutoFogFarm"}',
                '{"1":"3|5","2":"38|80000","3":"1020,1020|7|50000","E":"AutoFogFarm"}',
                '{"1":"4|5","2":"15|80000","3":"1030,1030|8|50000","E":"AutoFogFarm"}'
            )

            foreach ($fbCase in @(
                @{ Box = "Acc_Fallback_ZeroCsv"; Stat = '{"1":"4/4","2":"7|334641","3":"0","E":"AutoFogFarmStat"}' },
                @{ Box = "Acc_Fallback_EmptyCsv"; Stat = '{"1":"4/4","2":"7|334641","3":"","E":"AutoFogFarmStat"}' }
            )) {
                [void](Write-BoxLogLines -AccountsDir $AccountsRoot -BoxName $fbCase.Box -Lines ($dispatches + @($fbCase.Stat)))

                $sv = Get-BoxScoutSaveState $fbCase.Box
                [int]$sv.FarmActiveMarches | Should Be 4
                @($sv.FarmActiveHeroIds).Count | Should Be 4
                [int]$sv.FarmActiveHeroIds[0] | Should Be 34
                [int]$sv.FarmActiveHeroIds[1] | Should Be 24
                [int]$sv.FarmActiveHeroIds[2] | Should Be 38
                [int]$sv.FarmActiveHeroIds[3] | Should Be 15

                $tel = Get-LiveSessionBoxTelemetry -AccName $fbCase.Box -LaunchUtc $launchUtc -WasAlreadyRunning $false
                [int]$tel.FarmActiveMarches | Should Be 4
                @($tel.FarmActiveHeroIds).Count | Should Be 4
                [int]$tel.FarmActiveHeroIds[0] | Should Be 34
                [int]$tel.FarmActiveHeroIds[3] | Should Be 15
            }

            # Guard: 0/4 with "3":"0" and historical AutoFogFarm dispatches must still resolve 0 active heroes
            $guardBox = "Acc_Guard_ZeroActive"
            [void](Write-BoxLogLines -AccountsDir $AccountsRoot -BoxName $guardBox -Lines ($dispatches + @(
                '{"1":"0/4","2":"7|334641","3":"0","E":"AutoFogFarmStat"}'
            )))

            $svGuard = Get-BoxScoutSaveState $guardBox
            [int]$svGuard.FarmActiveMarches | Should Be 0
            @($svGuard.FarmActiveHeroIds).Count | Should Be 0

            $telGuard = Get-LiveSessionBoxTelemetry -AccName $guardBox -LaunchUtc $launchUtc -WasAlreadyRunning $false
            [int]$telGuard.FarmActiveMarches | Should Be 0
            @($telGuard.FarmActiveHeroIds).Count | Should Be 0

            $directZero = Resolve-AutoFarmActiveHeroIds $true ([int[]]@()) 0 ([int[]]@(34, 24, 38, 15))
            @($directZero).Count | Should Be 0
        }
    }

    Context "Display Model: Get-FarmGatheringCommanderDisplayModel" {
        It "returns all 4+ commanders with portrait existence flags and never truncates to 3" {
            $sv = @{
                FarmActiveMarches = 5
                FarmMaxMarches    = 5
                FarmActiveHeroIds = @(1, 3, 10, 11, 999999)
            }
            $model = Get-FarmGatheringCommanderDisplayModel $sv
            [int]$model.ActiveMarches | Should Be 5
            [int]$model.MaxMarches    | Should Be 5
            @($model.Commanders).Count | Should Be 5

            $model.Commanders[0].HeroId | Should Be 1
            $model.Commanders[0].Name | Should Not BeNullOrEmpty
            $model.Commanders[0].HasPortraitFile | Should Be $true
            $model.Commanders[3].HeroId | Should Be 11
            $model.Commanders[3].HasPortraitFile | Should Be $true
            $model.Commanders[4].HeroId | Should Be 999999
            $model.Commanders[4].HasPortraitFile | Should Be $false
        }
    }

    Context "MainForm dgvInfo Row 17 (4+ portrait rendering, Row 15 intact, cache & reset)" {
        It "renders 4+ gathering commander portraits in Row 17, grows row height, preserves Row 15, and resets on empty details" {
            $box = "Acc_R2_UiBox"
            [void](Write-BoxLogLines -AccountsDir $AccountsRoot -BoxName $box -Lines @(
                '{"1":"4/5","2":"1|125000","3":"1,3,10,11","E":"AutoFogFarmStat"}',
                '{"1":"1|5","2":"11|30000","3":"1800,1800|4|120000","E":"AutoFogFarm"}'
            ))

            $charObj = [pscustomobject]@{
                RoleId         = "123456789"
                GovernorName   = "GovTest"
                Server         = "#1001"
                CityHallText   = "Lv25"
                Power          = 15000000L
                HasSnapshot    = $true
                VipLevel       = 10
                ApCurrent      = 1000
                ApMax          = 1000
                AllianceName   = "[ZIGP]"
                CivName        = "China"
                Food           = 1000000L
                Wood           = 1000000L
                Stone          = 500000L
                Gold           = 250000L
                Gem            = 1000L
                HeroIds        = @(1, 3, 10, 11)
                HeroCount      = 4
                ScoutFindCount = 0
                SaveTime       = "2026-12-15 10:00:00"
            }
            $rep = [pscustomobject]@{
                Characters      = @($charObj)
                ActiveRoleId    = "123456789"
                TargetRoleId    = "123456789"
                TargetRoleToken = "MANUAL"
                GovernorName    = "GovTest"
                Power           = 15000000L
                VipLevel        = 10
                ApCurrent       = 1000
                ApMax           = 1000
                AllianceName    = "[ZIGP]"
                CivName         = "China"
                Region          = "Global"
                FarmedMailCount = 3
                FarmedFood      = 120000L
                FarmedWood      = 90000L
                FarmedStone     = 0L
                FarmedGold      = 0L
                CityPosStr      = "X:200 Y:200"
                MailCount       = 2
                UnreadMailCount = 0
                EquipFileKB     = 12
                QueueEntries    = 1
                LatestMailSub   = "Gather Report"
                TutorialState   = "Done"
                AppUid          = "998877"
                OpenId          = "oid_1"
                TokenExpireStr  = "--"
                WindowRes       = "800 x 450"
                GraphicLevel    = 1
                ClientVersion   = "1.0.85"
                SaveSizeMB      = 50
                IdfaOnDisk      = "idfa"
                GidOnDisk       = "gid"
                InstallIdOnDisk = "inst"
            }
            $entry = [pscustomobject]@{
                Label        = "TestBox"
                OnboardingMode = "GUEST"
                Username     = ""
                LoginStatus  = ""
                Proxy        = ""
                Idfa         = "idfa"
                Gid          = "gid"
            }

            Show-RealCharacterDetails $box $charObj $rep $entry $null

            @($script:CurFarmActiveHeroes).Count | Should Be 4
            $dgvInfo.Rows.Count | Should BeGreaterThan 18
            ($dgvInfo.Rows[15].Cells[0].Value -match 'thu hoạch Mỏ') | Should Be $true
            ($dgvInfo.Rows[17].Cells[0].Value -match 'Đội quân Farm ngầm') | Should Be $true

            $baseH = $dgvInfo.RowTemplate.Height
            $expectedH4 = Get-FarmInfoRowHeight 4 $dgvInfo.Columns[1].Width $baseH
            $dgvInfo.Rows[17].Height | Should Be $expectedH4
            ($dgvInfo.Rows[17].Height -gt $baseH) | Should Be $true

            # Dynamic growth for 7+ heroes (wraps into multiple rows cleanly)
            $expectedH7 = Get-FarmInfoRowHeight 7 166 $baseH
            ($expectedH7 -gt $expectedH4) | Should Be $true

            # Scroll rows 15..17 into view and render to an offscreen bitmap to exercise CellPainting on Row 15 & Row 17
            $form.CreateControl()
            $dgvInfo.CreateControl()
            $dgvInfo.FirstDisplayedScrollingRowIndex = 14
            $bmp = New-Object System.Drawing.Bitmap (320, 460)
            try {
                $dgvInfo.DrawToBitmap($bmp, (New-Object System.Drawing.Rectangle (0, 0, 310, 442)))
            } finally {
                $bmp.Dispose()
            }

            # Verify GDI+ portrait cache populated and reuses cached instances without leak
            ($script:HeroPortraitBitmapCache.Count -ge 4) | Should Be $true
            $cntBefore = $script:HeroPortraitBitmapCache.Count
            $b1 = Get-CachedHeroPortraitBitmap $script:CurFarmActiveHeroes[0].PortraitPath 22
            $b2 = Get-CachedHeroPortraitBitmap $script:CurFarmActiveHeroes[0].PortraitPath 22
            [object]::ReferenceEquals($b1, $b2) | Should Be $true
            $script:HeroPortraitBitmapCache.Count | Should Be $cntBefore

            # Missing portrait PNG falls back cleanly without throwing
            $fbBmp = Get-CachedHeroPortraitBitmap (Join-Path $script:IsoRoot "assets\icons\portraits\hero_999999.png") 22
            $fbBmp | Should Not BeNullOrEmpty

            # Switching to a box with 0 active farm marches resets Row 17 height and clears active heroes
            $boxIdle = "Acc_R2_IdleBox"
            [void](Write-BoxLogLines -AccountsDir $AccountsRoot -BoxName $boxIdle -Lines @(
                '{"1":"0/5","2":"5|200000","E":"AutoFogFarmStat"}'
            ))
            Show-RealCharacterDetails $boxIdle $charObj $rep $entry $null
            @($script:CurFarmActiveHeroes).Count | Should Be 0
            $dgvInfo.Rows[17].Height | Should Be $dgvInfo.RowTemplate.Height

            # Switching to empty details also clears active heroes cleanly
            Show-EmptyCharacterDetails "" $null $null
            @($script:CurFarmActiveHeroes).Count | Should Be 0
        }

        It "verifies 4/4 (34,24,38,15), 5/5, 6/6 Row 17 text/tooltip/portraits, DrawToBitmap, ColumnWidthChanged height sync, and Show-EmptyCharacterDetails ToolTipText reset" {
            $charObj = [pscustomobject]@{
                RoleId = "223344556"; GovernorName = "GovFarm4"; Server = "#1002"; CityHallText = "Lv25"; Power = 22000000L
                HasSnapshot = $true; VipLevel = 11; ApCurrent = 1000; ApMax = 1000; AllianceName = "[ZIGP]"; CivName = "China"
                Food = 1000000L; Wood = 1000000L; Stone = 500000L; Gold = 250000L; Gem = 1000L
                HeroIds = @(34, 24, 38, 15, 1, 3); HeroCount = 6; ScoutFindCount = 0; SaveTime = "2026-12-17 15:00:00"
            }
            $rep = [pscustomobject]@{
                Characters = @($charObj); ActiveRoleId = "223344556"; TargetRoleId = "223344556"; TargetRoleToken = "MANUAL"
                GovernorName = "GovFarm4"; Power = 22000000L; VipLevel = 11; ApCurrent = 1000; ApMax = 1000
                AllianceName = "[ZIGP]"; CivName = "China"; Region = "Global"
                FarmedMailCount = 4; FarmedFood = 150000L; FarmedWood = 100000L; FarmedStone = 0L; FarmedGold = 0L
                CityPosStr = "X:210 Y:210"; MailCount = 2; UnreadMailCount = 0; EquipFileKB = 12; QueueEntries = 1
                LatestMailSub = "Gather Report"; TutorialState = "Done"; AppUid = "998877"; OpenId = "oid_2"
                TokenExpireStr = "--"; WindowRes = "800 x 450"; GraphicLevel = 1; ClientVersion = "1.0.85"; SaveSizeMB = 50
                IdfaOnDisk = "idfa"; GidOnDisk = "gid"; InstallIdOnDisk = "inst"
            }
            $entry = [pscustomobject]@{
                Label = "TestBox4"; OnboardingMode = "GUEST"; Username = ""; LoginStatus = ""; Proxy = ""; Idfa = "idfa"; Gid = "gid"
            }

            $form.CreateControl()
            $dgvInfo.CreateControl()

            $uiCases = @(
                @{ Box = "Acc_Ui_44"; Active = 4; Max = 4; Idle = "7|334641"; Csv = "34,24,38,15";     ExpectedIds = @(34, 24, 38, 15) },
                @{ Box = "Acc_Ui_55"; Active = 5; Max = 5; Idle = "4|210000"; Csv = "34,24,38,15,1";   ExpectedIds = @(34, 24, 38, 15, 1) },
                @{ Box = "Acc_Ui_66"; Active = 6; Max = 6; Idle = "2|120000"; Csv = "34,24,38,15,1,3"; ExpectedIds = @(34, 24, 38, 15, 1, 3) }
            )

            foreach ($uc in $uiCases) {
                [void](Write-BoxLogLines -AccountsDir $AccountsRoot -BoxName $uc.Box -Lines @(
                    '{"1":"' + $uc.Active + '/' + $uc.Max + '","2":"' + $uc.Idle + '","3":"' + $uc.Csv + '","E":"AutoFogFarmStat"}'
                ))
                $svUi = Get-BoxScoutSaveState $uc.Box
                $dispUi = Get-FarmGatheringCommanderDisplayModel $svUi

                Show-RealCharacterDetails $uc.Box $charObj $rep $entry $null

                $dgvInfo.Rows.Count | Should BeGreaterThan 18
                ([string]$dgvInfo.Rows[17].Cells[1].Value -match ($uc.Active.ToString() + '/' + $uc.Max.ToString() + '\s+' + (U "\u0111\u1ea1o"))) | Should Be $true
                @($script:CurFarmActiveHeroes).Count | Should Be $uc.ExpectedIds.Count
                foreach ($h in $script:CurFarmActiveHeroes) {
                    $h.HasPortraitFile | Should Be $true
                }

                $baseH = $dgvInfo.RowTemplate.Height
                $expectedH = Get-FarmInfoRowHeight $uc.ExpectedIds.Count $dgvInfo.Columns[1].Width $baseH
                $dgvInfo.Rows[17].Height | Should Be $expectedH
                ($dgvInfo.Rows[17].Height -gt $baseH) | Should Be $true

                $tip = [string]$dgvInfo.Rows[17].Cells[1].ToolTipText
                $tip | Should Not BeNullOrEmpty
                foreach ($cmd in $dispUi.Commanders) {
                    ($tip -match [regex]::Escape([string]$cmd.Name)) | Should Be $true
                }

                $dgvInfo.FirstDisplayedScrollingRowIndex = 14
                $bmp = New-Object System.Drawing.Bitmap (320, 460)
                try {
                    $dgvInfo.DrawToBitmap($bmp, (New-Object System.Drawing.Rectangle (0, 0, 310, 442)))
                } finally {
                    $bmp.Dispose()
                }
            }

            # Re-select 4/4 (34,24,38,15) and verify DrawToBitmap cached all 4 hero portraits
            Show-RealCharacterDetails "Acc_Ui_44" $charObj $rep $entry $null
            $dgvInfo.FirstDisplayedScrollingRowIndex = 14
            $bmp4 = New-Object System.Drawing.Bitmap (320, 460)
            try {
                $dgvInfo.DrawToBitmap($bmp4, (New-Object System.Drawing.Rectangle (0, 0, 310, 442)))
            } finally {
                $bmp4.Dispose()
            }
            foreach ($hid4 in @(34, 24, 38, 15)) {
                $matchKey = @($script:HeroPortraitBitmapCache.Keys | Where-Object { $_ -match ("hero_" + $hid4 + "\.png\|") })
                $matchKey.Count | Should BeGreaterThan 0
            }

            # Column width resize simulation: narrowing Column 1 via Column 0 resize must dynamically grow Row 17 height via Get-FarmInfoRowHeight
            $origCol0W = $dgvInfo.Columns[0].Width
            try {
                $wBefore = $dgvInfo.Columns[1].Width
                $hBefore = $dgvInfo.Rows[17].Height
                $dgvInfo.Columns[0].Width = 220
                $wNarrow = $dgvInfo.Columns[1].Width
                ($wNarrow -lt $wBefore) | Should Be $true
                $expectedNarrowH = Get-FarmInfoRowHeight 4 $wNarrow $dgvInfo.RowTemplate.Height
                $dgvInfo.Rows[17].Height | Should Be $expectedNarrowH
                ($dgvInfo.Rows[17].Height -gt $hBefore) | Should Be $true

                $dgvInfo.Columns[0].Width = $origCol0W
                $wRestored = $dgvInfo.Columns[1].Width
                $dgvInfo.Rows[17].Height | Should Be (Get-FarmInfoRowHeight 4 $wRestored $dgvInfo.RowTemplate.Height)
            } finally {
                $dgvInfo.Columns[0].Width = $origCol0W
            }

            # Switching to 0/4 active marches resets Row 17 height and clears ToolTipText
            [void](Write-BoxLogLines -AccountsDir $AccountsRoot -BoxName "Acc_Ui_Idle4" -Lines @(
                '{"1":"0/4","2":"7|334641","3":"0","E":"AutoFogFarmStat"}'
            ))
            Show-RealCharacterDetails "Acc_Ui_Idle4" $charObj $rep $entry $null
            @($script:CurFarmActiveHeroes).Count | Should Be 0
            $dgvInfo.Rows[17].Height | Should Be $dgvInfo.RowTemplate.Height
            [string]$dgvInfo.Rows[17].Cells[1].ToolTipText | Should Be ""

            # Re-populate 4/4, capture Row 17 reference, then verify Show-EmptyCharacterDetails resets ToolTipText to ""
            Show-RealCharacterDetails "Acc_Ui_44" $charObj $rep $entry $null
            $row17BeforeEmpty = $dgvInfo.Rows[17]
            [string]$row17BeforeEmpty.Cells[1].ToolTipText | Should Not BeNullOrEmpty
            Show-EmptyCharacterDetails "" $null $null
            @($script:CurFarmActiveHeroes).Count | Should Be 0
            [string]$row17BeforeEmpty.Cells[1].ToolTipText | Should Be ""
        }
    }
}
