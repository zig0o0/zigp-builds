# ==============================================================================
# AUTOMATED ACCEPTANCE & REGRESSION TESTS (PESTER 3.4.0 / POWERSHELL 5.1)
# Scope: Upgraded <BOX / CAU HINH> Right-Click Context Menu (23 Items + 1 Sep)
#        & 5 New In-Game Account/City Ops + Pause/NoRun State Machine
# Non-destructive: isolated under $env:TEMP\zigp_ctxmenu_test_* with ZIGP_TEST_MODE=1
# ==============================================================================

$ErrorActionPreference = "Stop"

$script:TestsDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$script:BuildDir = Split-Path -Parent $script:TestsDir
$script:RepoRoot = Split-Path -Parent $script:BuildDir
$script:AppRoot  = Join-Path $script:RepoRoot "Zigp"

$script:PrevZigpTestMode   = $env:ZIGP_TEST_MODE
$script:PrevGlobalToolRoot = $Global:ToolRoot
$script:TestTempRoot       = Join-Path $env:TEMP ("zigp_ctxmenu_test_" + [Guid]::NewGuid().ToString("N").Substring(0, 10))

function Remove-CtxTestTempTreeSafely([string]$rootPath) {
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

function Assert-CtxDialogLayoutWithinBounds($rootCtrl) {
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
            Assert-CtxDialogLayoutWithinBounds $c
        }
    }
}

function Invoke-CtxMenuOpening([System.Windows.Forms.ContextMenuStrip]$menu) {
    $flags = [System.Reflection.BindingFlags]::Instance -bor [System.Reflection.BindingFlags]::NonPublic
    $mOpen = $menu.GetType().GetMethod("OnOpening", $flags)
    $cea = New-Object System.ComponentModel.CancelEventArgs($false)
    [void]$mOpen.Invoke($menu, [object[]]@($cea.PSObject.BaseObject))
}

function Invoke-GridRightCellMouseDown([System.Windows.Forms.DataGridView]$grid, [int]$rowIdx, [int]$colIdx = 0) {
    $flags = [System.Reflection.BindingFlags]::Instance -bor [System.Reflection.BindingFlags]::NonPublic
    $mDown = $grid.GetType().GetMethod("OnCellMouseDown", $flags, $null, [type[]]@([System.Windows.Forms.DataGridViewCellMouseEventArgs]), $null)
    $me = New-Object System.Windows.Forms.MouseEventArgs([System.Windows.Forms.MouseButtons]::Right, 1, 10, 10, 0)
    $cme = New-Object System.Windows.Forms.DataGridViewCellMouseEventArgs($colIdx, $rowIdx, 10, 10, $me)
    [void]$mDown.Invoke($grid, [object[]]@($cme.PSObject.BaseObject))
}

function Invoke-ScoutTimerTick([System.Windows.Forms.Timer]$timer) {
    $flags = [System.Reflection.BindingFlags]::Instance -bor [System.Reflection.BindingFlags]::NonPublic
    $mTick = $timer.GetType().GetMethod("OnTick", $flags)
    [void]$mTick.Invoke($timer, [object[]]@([System.EventArgs]::Empty))
}

function Invoke-WinFormsButtonClick([System.Windows.Forms.Control]$btn) {
    $flags = [System.Reflection.BindingFlags]::Instance -bor [System.Reflection.BindingFlags]::NonPublic
    $mClick = $btn.GetType().GetMethod("OnClick", $flags)
    [void]$mClick.Invoke($btn, [object[]]@([System.EventArgs]::Empty))
}

function Get-PureManualForbiddenFlagFiles {
    return @(
        "autotut.on", "autorotate.on", "autoserver.cfg", "autociv.cfg",
        "autofarm.on", "autofarm_territory.on", "autofarm_r1.on",
        "autobuild.on", "autobuild_pre.on", "autobuild_new.on", "autobuild_help.on", "autospeedup.on",
        "automarket.on", "autouse.on", "autofog.on",
        "autocave.on", "autocave_r1.on",
        "autotrain.on", "autotrain_t1.on", "autotrain_b1.on", "autotrain_heal.on",
        "autoresearch.on", "autocommander.on", "autorift.on", "autorift_push.on",
        "autogift.on", "autogift_c1.on", "autoalliance.on", "autoclan.on",
        "autoharvest.on", "autoharvest_r1.on", "autobarb.on", "autoevent.on"
    )
}

function Seed-AllPureManualForbiddenFlagFiles([string]$saveDir) {
    $enc = [System.Text.Encoding]::ASCII
    if (-not (Test-Path -LiteralPath $saveDir)) {
        New-Item -ItemType Directory -Path $saveDir -Force | Out-Null
    }
    foreach ($fn in (Get-PureManualForbiddenFlagFiles)) {
        [System.IO.File]::WriteAllText((Join-Path $saveDir $fn), "1", $enc)
    }
}

function Assert-ZeroPureManualForbiddenFlagFiles([string]$saveDir) {
    foreach ($fn in (Get-PureManualForbiddenFlagFiles)) {
        (Join-Path $saveDir $fn) | Should Not Exist
    }
}

try {
    # Snapshot real workspace Zigp\Accounts\ and Zigp\config\ metadata before tests
    $realAccountsDir = Join-Path $script:AppRoot "Accounts"
    $realConfigDir   = Join-Path $script:AppRoot "config"
    $realMetaPath    = Join-Path $realConfigDir "accounts_meta.json"
    $realAccountsBefore = if (Test-Path -LiteralPath $realAccountsDir) {
        @((Get-ChildItem -LiteralPath $realAccountsDir -Directory -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Name | Sort-Object)) -join "|"
    } else { "__MISSING__" }
    $realMetaHashBefore = if (Test-Path -LiteralPath $realMetaPath) {
        (Get-FileHash -LiteralPath $realMetaPath -Algorithm SHA256).Hash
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
    New-Item -ItemType Directory -Path (Join-Path $fakeAccDir "Acc_3\save") -Force | Out-Null
    New-Item -ItemType Directory -Path $fakeLogsDir -Force | Out-Null

    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText((Join-Path $fakeGameDir "MASS.exe"), "FAKE_EXE", $utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $fakeGameDir "GameAssembly.dll"), "FAKE_DLL", $utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $fakeGameDir "MASS_Data\il2cpp_data\Metadata\global-metadata.dat"), "FAKE_META", $utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $fakeGameDir "MASS_Data\StreamingAssets\ls.dat"), "FAKE_LS", $utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $fakeCfgDir "game_path.txt"), $fakeGameDir, $utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $fakeCfgDir "accounts_meta.json"), "{}", $utf8NoBom)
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
    $script:BotLogFile = Join-Path $LogsRoot "bot_activity.log"
    if ("RoKAsyncEngine" -as [type]) { [RoKAsyncEngine]::StopBackgroundMonitor() }
    if ("RoKWin32" -as [type]) {
        try { [RoKWin32]::SyncAutoArranger($false, "HORIZONTAL", 0, 0, $true, "", $false) } catch {}
    }

    function Reset-BoxContextTestEnvironment {
        if ($cycleTimer) { $cycleTimer.Stop() }
        if ($scoutTimer) { $scoutTimer.Stop() }
        if ($script:Orch) {
            $script:Orch.Active = $false
            $script:Orch.ActiveBoxes = @{}
            $script:Orch.KeepBoxes = @()
            $script:Orch.CurrentBatch = @()
            $script:Orch.Queue = @()
            $script:Orch.BaseQueue = @()
            $script:Orch.NextQueueIdx = 0
            $script:Orch.LaunchCursor = 0
        }
        $script:AccountMetaCache = $null
        $script:AccountMetaJsonLast = ""
        $script:SelectedAccName = ""
        $script:AccountOpLogOffsets = @{}
        if ($script:BoxReportCache) { $script:BoxReportCache.Clear() }
        if ($script:BoxStaticCache) { $script:BoxStaticCache.Clear() }
        if ($script:ScoutStateFileCache) { $script:ScoutStateFileCache.Clear() }
        if ($script:ScoutMailReportCache) { $script:ScoutMailReportCache.Clear() }
        if ($script:LimpcTokenCache) { $script:LimpcTokenCache.Clear() }
        if ($script:LimpcStateCache) { $script:LimpcStateCache.Clear() }
        if ($script:AuthLifecycleCache) { $script:AuthLifecycleCache.Clear() }
        if (Get-Command Clear-AllBoxesPureManualMode -ErrorAction SilentlyContinue) {
            Clear-AllBoxesPureManualMode
        }

        foreach ($bn in @("Acc_1", "Acc_2", "Acc_3")) {
            $sv = Join-Path $AccountsRoot "$bn\save"
            if (-not (Test-Path -LiteralPath $sv)) {
                New-Item -ItemType Directory -Path $sv -Force | Out-Null
            }
            Get-ChildItem -LiteralPath $sv -File -Force -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
        }

        $seedMeta = @{
            "Acc_1" = @{
                Label = "FarmMain"
                Username = "alpha.raw@example.com"
                Password = "PassAlpha#1"
                BoundUsername = "alpha.raw@example.com"
                Proxy = "10.0.0.1:8001:u1:p1"
                Idfa = "idfa-1"
                Gid = "gid-1"
                InstallId = "inst-1"
                OnboardingMode = "EXISTING"
                LoginStatus = "LOGGED_IN"
                NoRun = $false
                TasksPaused = $false
                SecondPasswordSet = $false
            }
            "Acc_2" = @{
                Label = "ScoutSide"
                Username = "beta.raw@example.com"
                Password = "PassBeta#2"
                BoundUsername = ""
                Proxy = "Local"
                Idfa = "idfa-2"
                Gid = "gid-2"
                InstallId = "inst-2"
                OnboardingMode = "EXISTING"
                LoginStatus = "PENDING"
                NoRun = $false
                TasksPaused = $false
                SecondPasswordSet = $false
            }
            "Acc_3" = @{
                Label = (U "TK Kh\u00e1ch")
                Username = ""
                Password = ""
                BoundUsername = ""
                Proxy = ""
                Idfa = "idfa-3"
                Gid = "gid-3"
                InstallId = "inst-3"
                OnboardingMode = "GUEST"
                LoginStatus = ""
                NoRun = $false
                TasksPaused = $false
                SecondPasswordSet = $false
            }
        }
        Save-AccountMeta $seedMeta

        $script:IsUpdatingGrids = $true
        try {
            $dgvBox.Rows.Clear()
            [void]$dgvBox.Rows.Add("Acc_1", (U "S\u1eb5n s\u00e0ng"), "alp***@example.com", "10.0.0.1:8001", "1", "FarmMain")
            [void]$dgvBox.Rows.Add("Acc_2", (U "Ch\u1edd \u0110N TK/MK"), "bet***@example.com", "Local", "0", "ScoutSide")
            [void]$dgvBox.Rows.Add("Acc_3", (U "Box m\u1edbi (Ch\u01b0a \u0110N)"), "Guest", "--", "0", (U "TK Kh\u00e1ch"))
            $dgvBox.ClearSelection()
        } finally {
            $script:IsUpdatingGrids = $false
        }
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

    Describe "Context Menu Structure, Icons & Dynamic State Machine" {
        BeforeEach {
            Reset-BoxContextTestEnvironment
        }

        It "Renders exact 23 items + 1 separator after Copy Note, exact casing, icons, and zero legacy items" {
            $ctxMenu | Should Not BeNullOrEmpty
            $ctxMenu.ShowImageMargin | Should Be $true
            $ctxMenu.Renderer.GetType().FullName | Should Be "RoKMinimalUi.DarkMenuRenderer"
            $ctxMenu.Items.Count | Should Be 24
            ($ctxMenu.Items[5] -is [System.Windows.Forms.ToolStripSeparator]) | Should Be $true

            $dgvBox.ClearSelection()
            $dgvBox.Rows[0].Selected = $true
            Invoke-CtxMenuOpening $ctxMenu

            $expectedLabels = @(
                "Copy Email",
                "Copy Pass",
                "Copy Status",
                "Copy Proxy",
                "Copy Note",
                "__SEP__",
                (U "S\u1eeda Proxy"),
                (U "S\u1eeda Note"),
                (U "\u0110\u1ecdc d\u1eef li\u1ec7u"),
                (U "M\u1edf 1 Box"),
                (U "M\u1edf v\u00e0 Login 1 Box"),
                (U "Li\u00ean k\u1ebft mail"),
                (U "C\u00e0i m\u1eadt kh\u1ea9u"),
                (U "\u0110\u1ed5i t\u00ean"),
                (U "Bi\u00ean t\u1eadp th\u00e0nh ph\u1ed1"),
                (U "Nh\u1eadn qu\u00e0 sinh nh\u1eadt"),
                (U "Load l\u1ea1i game"),
                (U "\u0110\u00f3ng 1 Box"),
                (U "X\u00f3a 1 box"),
                (U "X\u00f3a d\u1eef li\u1ec7u 1 box"),
                (U "D\u1eebng t\u00e1c v\u1ee5"),
                (U "Ti\u1ebfp t\u1ee5c t\u00e1c v\u1ee5"),
                (U "Kh\u00f4ng ch\u1ea1y"),
                (U "Cho ph\u00e9p ch\u1ea1y")
            )

            for ($i = 0; $i -lt 24; $i++) {
                if ($i -eq 5) { continue }
                $item = $ctxMenu.Items[$i]
                ($item -is [System.Windows.Forms.ToolStripMenuItem]) | Should Be $true
                $item.Text | Should Be $expectedLabels[$i]
                $item.Image | Should Not BeNullOrEmpty
            }

            # Verify all 12 vector menu_* icons exist in RoKWin32
            foreach ($ik in @("menu_copy","menu_wrench","menu_read_data","menu_play","menu_link_mail","menu_key","menu_gift","menu_refresh","menu_stop","menu_trash","menu_pause","menu_disable")) {
                $bmp = [RoKWin32]::GetResourceIcon($ik, 16, $false)
                $bmp | Should Not BeNullOrEmpty
            }

            # Zero legacy items remain in $ctxMenu
            $allTexts = @($ctxMenu.Items | Where-Object { $_ -is [System.Windows.Forms.ToolStripMenuItem] } | ForEach-Object { $_.Text })
            foreach ($legacyPat in @("Kh\u1edfi \u0111\u1ed9ng Box", "T\u1ea1o \u0110\u01a1n", "T\u1ea1o L\u00f4 Box", "Nh\u1eadp List", "Guest Login", "Xem Th\u01b0", "M\u1edf th\u01b0 m\u1ee5c Save", "IDFA")) {
                ($allTexts -match $legacyPat).Count | Should Be 0
            }
        }

        It "Enforces dynamic {N} and exact enable/disable state machine for empty, all-stopped, all-running, mixed, paused, and NoRun selections" {
            # 1. Selection count = 0 -> all 23 disabled
            Mock Get-RunningAccountProcesses { return @{} }
            $dgvBox.ClearSelection()
            $script:SelectedAccName = ""
            Invoke-CtxMenuOpening $ctxMenu
            for ($i = 0; $i -lt 24; $i++) {
                if ($i -eq 5) { continue }
                $ctxMenu.Items[$i].Enabled | Should Be $false
            }

            # 2. All stopped (Acc_1 + Acc_2), TasksPaused=false, NoRun=false
            $dgvBox.Rows[0].Selected = $true
            $dgvBox.Rows[1].Selected = $true
            Invoke-CtxMenuOpening $ctxMenu
            $ctxMenu.Items[9].Text  | Should Be (U "M\u1edf 2 Box")
            $ctxMenu.Items[10].Text | Should Be (U "M\u1edf v\u00e0 Login 2 Box")
            $ctxMenu.Items[17].Text | Should Be (U "\u0110\u00f3ng 2 Box")
            $ctxMenu.Items[18].Text | Should Be (U "X\u00f3a 2 box")
            $ctxMenu.Items[19].Text | Should Be (U "X\u00f3a d\u1eef li\u1ec7u 2 box")

            $ctxMenu.Items[0].Enabled  | Should Be $true
            $ctxMenu.Items[6].Enabled  | Should Be $true
            $ctxMenu.Items[8].Enabled  | Should Be $false  # Doc du lieu
            $ctxMenu.Items[9].Enabled  | Should Be $true   # Mo {N} Box
            $ctxMenu.Items[10].Enabled | Should Be $true   # Mo va Login
            $ctxMenu.Items[11].Enabled | Should Be $true   # Lien ket mail
            $ctxMenu.Items[15].Enabled | Should Be $true   # Nhan qua sinh nhat
            $ctxMenu.Items[16].Enabled | Should Be $false  # Load lai game
            $ctxMenu.Items[17].Enabled | Should Be $false  # Dong {N} Box
            $ctxMenu.Items[18].Enabled | Should Be $true   # Xoa {N} box
            $ctxMenu.Items[19].Enabled | Should Be $true   # Xoa du lieu {N} box
            $ctxMenu.Items[20].Enabled | Should Be $true   # Dung tac vu
            $ctxMenu.Items[21].Enabled | Should Be $false  # Tiep tuc tac vu
            $ctxMenu.Items[22].Enabled | Should Be $true   # Khong chay
            $ctxMenu.Items[23].Enabled | Should Be $false  # Cho phep chay

            # 3. All running
            Mock Get-RunningAccountProcesses { return @{ "Acc_1" = @{ PID = 101 }; "Acc_2" = @{ PID = 102 } } }
            Invoke-CtxMenuOpening $ctxMenu
            $ctxMenu.Items[8].Enabled  | Should Be $true
            $ctxMenu.Items[9].Enabled  | Should Be $false
            $ctxMenu.Items[10].Enabled | Should Be $true
            $ctxMenu.Items[16].Enabled | Should Be $true
            $ctxMenu.Items[17].Enabled | Should Be $true

            # 4. Mixed running/stopped + mixed TasksPaused + mixed NoRun
            Mock Get-RunningAccountProcesses { return @{ "Acc_1" = @{ PID = 101 } } }
            $m = Get-AccountMeta
            $m["Acc_1"].TasksPaused = $true
            $m["Acc_1"].NoRun = $true
            Save-AccountMeta $m
            Invoke-CtxMenuOpening $ctxMenu
            $ctxMenu.Items[8].Enabled  | Should Be $true
            $ctxMenu.Items[9].Enabled  | Should Be $true
            $ctxMenu.Items[16].Enabled | Should Be $true
            $ctxMenu.Items[17].Enabled | Should Be $true
            $ctxMenu.Items[20].Enabled | Should Be $true
            $ctxMenu.Items[21].Enabled | Should Be $true
            $ctxMenu.Items[22].Enabled | Should Be $true
            $ctxMenu.Items[23].Enabled | Should Be $true

            # 5. Single box both TasksPaused=true & NoRun=true
            $dgvBox.ClearSelection()
            $dgvBox.Rows[0].Selected = $true
            Invoke-CtxMenuOpening $ctxMenu
            $ctxMenu.Items[20].Enabled | Should Be $false
            $ctxMenu.Items[21].Enabled | Should Be $true
            $ctxMenu.Items[22].Enabled | Should Be $false
            $ctxMenu.Items[23].Enabled | Should Be $true
        }
    }

    Describe "Right-Click Selection, Display Order & Clipboard Copy Actions" {
        BeforeEach {
            Reset-BoxContextTestEnvironment
        }

        It "Selects unselected row on right-click and preserves multi-selection when right-clicking inside selection" {
            $dgvBox.ClearSelection()
            $dgvBox.Rows[0].Selected = $true
            Invoke-GridRightCellMouseDown $dgvBox 2 0
            $sel1 = @(Get-SelectedBoxNamesFromGrid)
            ($sel1 -join ",") | Should Be "Acc_3"
            $script:SelectedAccName | Should Be "Acc_3"

            # Now select rows 0 and 2 in reverse click order and right-click row 0 -> preserves both in display order!
            $dgvBox.ClearSelection()
            $dgvBox.Rows[2].Selected = $true
            $dgvBox.Rows[0].Selected = $true
            Invoke-GridRightCellMouseDown $dgvBox 0 1
            $sel2 = @(Get-SelectedBoxNamesFromGrid)
            ($sel2 -join ",") | Should Be "Acc_1,Acc_3"
        }

        It "Copies raw Email, Pass, Status, Proxy (Local -> empty), and Note in display order and handles all-empty safely" {
            $dgvBox.ClearSelection()
            $dgvBox.Rows[2].Selected = $true
            $dgvBox.Rows[1].Selected = $true
            $dgvBox.Rows[0].Selected = $true
            $nl = [Environment]::NewLine

            $ctxMenu.Items[0].PerformClick()  # Copy Email
            ([System.Windows.Forms.Clipboard]::GetText()) | Should Be ("alpha.raw@example.com${nl}beta.raw@example.com${nl}")

            $ctxMenu.Items[1].PerformClick()  # Copy Pass
            ([System.Windows.Forms.Clipboard]::GetText()) | Should Be ("PassAlpha#1${nl}PassBeta#2${nl}")

            $ctxMenu.Items[2].PerformClick()  # Copy Status
            ([System.Windows.Forms.Clipboard]::GetText()) | Should Be ("$($dgvBox.Rows[0].Cells['Status'].Value)${nl}$($dgvBox.Rows[1].Cells['Status'].Value)${nl}$($dgvBox.Rows[2].Cells['Status'].Value)")

            $ctxMenu.Items[3].PerformClick()  # Copy Proxy (Acc_2 is Local -> "", Acc_3 is "" -> "")
            ([System.Windows.Forms.Clipboard]::GetText()) | Should Be ("10.0.0.1:8001:u1:p1${nl}${nl}")

            $ctxMenu.Items[4].PerformClick()  # Copy Note
            ([System.Windows.Forms.Clipboard]::GetText()) | Should Be ("FarmMain${nl}ScoutSide${nl}" + (U "TK Kh\u00e1ch"))

            # Empty copy on Guest Acc_3 only must not throw and clears clipboard
            [System.Windows.Forms.Clipboard]::SetText("PREV_CLIP")
            $dgvBox.ClearSelection()
            $dgvBox.Rows[2].Selected = $true
            { $ctxMenu.Items[0].PerformClick() } | Should Not Throw
            ([System.Windows.Forms.Clipboard]::GetText()) | Should Be ""
        }
    }

    Describe "Box Control, Reload, Wipe, Pause/Resume & NoRun Integration" {
        BeforeEach {
            Reset-BoxContextTestEnvironment
        }

        It "Clears caches and reads save report + scout state on Doc du lieu" {
            Mock Get-RunningAccountProcesses { return @{ "Acc_1" = @{ PID = 555 } } }
            $script:BoxReportCache["Acc_1"]       = @{ Cached = $true }
            $script:BoxStaticCache["Acc_1"]       = @{ Cached = $true }
            $script:ScoutStateFileCache["Acc_1"]  = @{ Cached = $true }
            $script:ScoutMailReportCache["Acc_1"] = @{ Cached = $true }
            $script:LimpcTokenCache["Acc_1"]      = @{ Cached = $true }
            $script:LimpcStateCache["Acc_1"]      = @{ Cached = $true }

            $script:SanitizeCalled = $false
            Mock Sanitize-RoKSaveLogs { param($sd) $script:SanitizeCalled = $true }
            Mock Get-RealBoxSaveReport { param($a,$d,$f) return @{ Characters = @(); HasLoginToken = $false; LastGameAction = "Test"; Food = 0; Wood = 0; Stone = 0; Gold = 0; Gem = 0 } }
            Mock Get-BoxScoutSaveState { param($a) return @{ IsInGame = $true } }

            $dgvBox.ClearSelection()
            $dgvBox.Rows[0].Selected = $true
            Invoke-CtxMenuOpening $ctxMenu
            $ctxMenu.Items[8].PerformClick()

            $script:SanitizeCalled | Should Be $true
            $script:BoxReportCache.ContainsKey("Acc_1") | Should Be $false
            $script:ScoutStateFileCache.ContainsKey("Acc_1") | Should Be $false
            $script:LimpcStateCache.ContainsKey("Acc_1") | Should Be $false
        }

        It "Starts selected stopped boxes via Start-SelectedBoxesStaggered without killing running boxes or clearing AutoRotate, and honors TasksPaused" {
            $m = Get-AccountMeta
            $m["Acc_2"].TasksPaused = $true
            $m["Acc_2"].NoRun = $true
            Save-AccountMeta $m

            $script:LaunchedList = New-Object System.Collections.ArrayList
            $script:StoppedList  = New-Object System.Collections.ArrayList
            Mock Get-RunningAccountProcesses { return @{ "Acc_3" = @{ PID = 303 } } }
            Mock Ensure-BatchProxiesReadyAndSynced {}
            Mock Launch-AccountBox { param($accName) [void]$script:LaunchedList.Add($accName) }
            Mock Stop-SingleAccountBox { param($accName, $keepAutoFlags) [void]$script:StoppedList.Add($accName) }

            $chkRotateChars.SetCheckedSilent($true)
            $dgvBox.ClearSelection()
            $dgvBox.Rows[0].Selected = $true
            $dgvBox.Rows[1].Selected = $true
            Invoke-CtxMenuOpening $ctxMenu
            $ctxMenu.Items[9].PerformClick()

            ($script:LaunchedList -contains "Acc_1") | Should Be $true
            ($script:LaunchedList -contains "Acc_2") | Should Be $true
            ($script:StoppedList -contains "Acc_3")  | Should Be $false
            [bool]$chkRotateChars.Checked            | Should Be $true
            (Join-Path $AccountsRoot "Acc_2\save\pause_tasks.on") | Should Exist
            (Join-Path $AccountsRoot "Acc_1\save\pause_tasks.on") | Should Not Exist
        }

        It "Reloads running box via Invoke-ReloadGameBox keeping auto flags, waiting exit, and resetting Orch watchdog keys" {
            $script:ReloadStopKeep = $null
            $script:ReloadCalls = 0
            Mock Stop-SingleAccountBox { param($accName, $keepAutoFlags) $script:ReloadStopKeep = $keepAutoFlags }
            Mock Get-RunningAccountProcesses {
                param($force)
                $script:ReloadCalls++
                if ($script:ReloadCalls -le 1) { return @{ "Acc_1" = @{ PID = 111 } } }
                return @{}
            }
            Mock Sync-PendingLsDatPatch { return $false }
            Mock Launch-AccountBox { param($accName) $script:ReloadLaunched = $accName }

            $script:Orch.Active = $true
            $script:Orch.ActiveBoxes["Acc_1"] = @{
                LaunchUtc    = [DateTime]::UtcNow.AddMinutes(-10)
                Entered      = $true
                EnteredUtc   = [DateTime]::UtcNow.AddMinutes(-9)
                WasRunning   = $true
                LastLogUtc   = [DateTime]::UtcNow.AddMinutes(-5)
                MissingTicks = 4
                DiscSinceUtc = [DateTime]::UtcNow.AddMinutes(-1)
            }

            Invoke-ReloadGameBox @("Acc_1")

            $script:ReloadStopKeep | Should Be $true
            $script:ReloadLaunched | Should Be "Acc_1"
            $bx = $script:Orch.ActiveBoxes["Acc_1"]
            $bx.Entered      | Should Be $false
            $bx.WasRunning   | Should Be $false
            $bx.MissingTicks | Should Be 0
            $bx.EnteredUtc   | Should Be ([DateTime]::MinValue)
            $bx.DiscSinceUtc | Should Be ([DateTime]::MinValue)
        }

        It "Clears one-shot account-op flags and resets SecondPasswordSet + TasksPaused on Wipe while preserving Proxy, Note, and NoRun" {
            Mock Get-RunningAccountProcesses { return @{} }
            Mock Find-SbieIni { return $null }
            Mock Find-SandboxieStart { return $null }
            Mock Reload-SandboxieConfiguration {}

            $m = Get-AccountMeta
            $m["Acc_1"].SecondPasswordSet = $true
            $m["Acc_1"].TasksPaused = $true
            $m["Acc_1"].NoRun = $true
            $m["Acc_1"].Proxy = "10.0.0.1:8001:u1:p1"
            $m["Acc_1"].Label = "KeepThisNote"
            Save-AccountMeta $m

            $sv1 = Join-Path $AccountsRoot "Acc_1\save"
            foreach ($fn in @("autobind_mail.on","autobind_mail_cfg.txt","autoset_pwd.on","autoset_pwd_cfg.txt","autorename.on","autorename_cfg.txt","autocity_edit.on","autocity_edit_cfg.txt","autobirthday_gift.on","autobirthday_gift_cfg.txt","pause_tasks.on")) {
                [System.IO.File]::WriteAllText((Join-Path $sv1 $fn), "1", $utf8NoBom)
            }

            [void](Reset-BoxToFreshGuestIdentity "Acc_1" $true)

            foreach ($fn in @("autobind_mail.on","autobind_mail_cfg.txt","autoset_pwd.on","autoset_pwd_cfg.txt","autorename.on","autorename_cfg.txt","autocity_edit.on","autocity_edit_cfg.txt","autobirthday_gift.on","autobirthday_gift_cfg.txt","pause_tasks.on")) {
                (Join-Path $sv1 $fn) | Should Not Exist
            }
            $mAfter = Get-AccountMeta
            [bool]$mAfter["Acc_1"].SecondPasswordSet | Should Be $false
            [bool]$mAfter["Acc_1"].TasksPaused       | Should Be $false
            [bool]$mAfter["Acc_1"].NoRun             | Should Be $true
            $mAfter["Acc_1"].Proxy                   | Should Be "10.0.0.1:8001:u1:p1"
            $mAfter["Acc_1"].Label                   | Should Be "KeepThisNote"
            $mAfter["Acc_1"].OnboardingMode          | Should Be "GUEST"
        }

        It "Toggles Dung/Tiep tuc tac vu, skips Invoke-BoxAutomationSteps, and shows [Tam dung tac vu] badge" {
            $dgvBox.ClearSelection()
            $dgvBox.Rows[0].Selected = $true
            Invoke-CtxMenuOpening $ctxMenu
            $ctxMenu.Items[20].PerformClick() # Dung tac vu

            (Join-Path $AccountsRoot "Acc_1\save\pause_tasks.on") | Should Exist
            [bool](Get-AccountMeta)["Acc_1"].TasksPaused | Should Be $true

            $script:PausedStepRan = $false
            Mock Invoke-AutoFarmStepForBox { $script:PausedStepRan = $true }
            $chkAutoFarm.SetCheckedSilent($true)
            Invoke-BoxAutomationSteps "Acc_1" $true
            $script:PausedStepRan | Should Be $false

            $mPause = (Get-AccountMeta)["Acc_1"]
            $repOk  = @{ HasLoginToken = $true; Characters = @(@{ RoleId = "101"; Server = "#4225"; CityHallText = "CH12" }); LastGameAction = "Trong Game" }
            $sdkOk  = @{ Page = "CLOSED"; LoginSucceeded = $true; HasCaptcha = $false; NeedsManualAuth = $false; AuthErrorCode = "" }
            $stPaused = Resolve-BoxUnifiedLiveStatus -AccName "Acc_1" -Entry $mPause -Rep $repOk -IsRunning $true -SdkStateOverride $sdkOk
            $stPaused.BadgeMode  | Should Be 3
            $stPaused.StatusText | Should Match (U "T\u1ea1m d\u1eebng t\u00e1c v\u1ee5")

            # Resume tasks
            $dgvBox.ClearSelection()
            $dgvBox.Rows[0].Selected = $true
            Invoke-CtxMenuOpening $ctxMenu
            $ctxMenu.Items[21].PerformClick() # Tiep tuc tac vu

            (Join-Path $AccountsRoot "Acc_1\save\pause_tasks.on") | Should Not Exist
            [bool](Get-AccountMeta)["Acc_1"].TasksPaused | Should Be $false
            (Join-Path $AccountsRoot "Acc_1\save\autofarm.on") | Should Exist
        }

        It "Enforces Khong chay / Cho phep chay across Get-TargetBoxQueueForAuto, Mode 1/2 guards, and Resolve-BoxUnifiedLiveStatus" {
            $dgvBox.ClearSelection()
            $dgvBox.Rows[0].Selected = $true
            Invoke-CtxMenuOpening $ctxMenu
            $ctxMenu.Items[22].PerformClick() # Khong chay

            [bool](Get-AccountMeta)["Acc_1"].NoRun | Should Be $true
            $qAll = @(Get-TargetBoxQueueForAuto $true)
            ($qAll -contains "Acc_1") | Should Be $false
            ($qAll -contains "Acc_2") | Should Be $true
            ($qAll -contains "Acc_3") | Should Be $true

            $qSel = @(Get-TargetBoxQueueForAuto $false)
            $qSel.Count | Should Be 0

            # Offline status badge for NoRun
            $mNoRun = (Get-AccountMeta)["Acc_1"]
            $stNoRun = Resolve-BoxUnifiedLiveStatus -AccName "Acc_1" -Entry $mNoRun -Rep @{ HasLoginToken = $true; Characters = @() } -IsRunning $false
            $stNoRun.StatusText | Should Be (U "Kh\u00f4ng ch\u1ea1y")
            $stNoRun.BadgeMode  | Should Be 4

            # Cho phep chay restores eligibility
            $dgvBox.ClearSelection()
            $dgvBox.Rows[0].Selected = $true
            Invoke-CtxMenuOpening $ctxMenu
            $ctxMenu.Items[23].PerformClick() # Cho phep chay
            [bool](Get-AccountMeta)["Acc_1"].NoRun | Should Be $false
            (@(Get-TargetBoxQueueForAuto $true) -contains "Acc_1") | Should Be $true

            # Verify Mode 1 no-fallback guard and Mode 2 SelectedAccName NoRun guard in 06_Orchestrator.ps1
            $orchSrc = [System.IO.File]::ReadAllText((Join-Path $script:AppRoot "src\UI\06_Orchestrator.ps1"))
            $orchSrc | Should Match 'NoRun'
            $orchSrc | Should Match 'Start-SelectedBoxesStaggered'
        }
    }

    Describe "5 New In-Game Account & City Ops (IPC, Validation, Bot Tail Reader & Lua Compliance)" {
        BeforeEach {
            Reset-BoxContextTestEnvironment
        }

        It "Validates & syncs all 5 IPC flag/config pairs and enforces 0-Gem Rename default + 6-12 alphanumeric SecondPwd" {
            # 1. Bind Email
            (Enable-BoxBindEmailSave "Acc_1" "newmail@example.com" "Secret123") | Should Be $true
            (Join-Path $AccountsRoot "Acc_1\save\autobind_mail.on") | Should Exist
            ([System.IO.File]::ReadAllText((Join-Path $AccountsRoot "Acc_1\save\autobind_mail_cfg.txt"))) | Should Match "newmail@example\.com\|Secret123"
            { [void](Enable-BoxBindEmailSave "Acc_1" "not-an-email" "") } | Should Throw

            # 2. Set Second Password (6-12 alphanumeric)
            (Enable-BoxSetPasswordSave "Acc_1" "SECOND" "Abc12345" "") | Should Be $true
            (Join-Path $AccountsRoot "Acc_1\save\autoset_pwd.on") | Should Exist
            ([System.IO.File]::ReadAllText((Join-Path $AccountsRoot "Acc_1\save\autoset_pwd_cfg.txt"))) | Should Match "SECOND\|Abc12345\|"
            { [void](Enable-BoxSetPasswordSave "Acc_1" "SECOND" "123" "") } | Should Throw
            { [void](Enable-BoxSetPasswordSave "Acc_1" "SECOND" "Bad@Pass!" "") } | Should Throw

            # 3. Rename Governor (0-Gem default AllowGem=0)
            (Enable-BoxRenameSave "Acc_1" "Zigp_1" $false $true) | Should Be $true
            (Join-Path $AccountsRoot "Acc_1\save\autorename.on") | Should Exist
            ([System.IO.File]::ReadAllText((Join-Path $AccountsRoot "Acc_1\save\autorename_cfg.txt")).Trim()) | Should Be "Zigp_1|0|1"

            # 4. City Editor (AUTO_ARRANGE / ENABLE_SLOT / OPEN_UI)
            (Enable-BoxCityEditSave "Acc_1" "ENABLE_SLOT" 3) | Should Be $true
            (Join-Path $AccountsRoot "Acc_1\save\autocity_edit.on") | Should Exist
            ([System.IO.File]::ReadAllText((Join-Path $AccountsRoot "Acc_1\save\autocity_edit_cfg.txt")).Trim()) | Should Be "ENABLE_SLOT|3"

            # 5. Birthday Gift
            (Enable-BoxBirthdayGiftSave "Acc_1" $true "ROK2026BDAY" $false) | Should Be $true
            (Join-Path $AccountsRoot "Acc_1\save\autobirthday_gift.on") | Should Exist
            ([System.IO.File]::ReadAllText((Join-Path $AccountsRoot "Acc_1\save\autobirthday_gift_cfg.txt")).Trim()) | Should Be "1|ROK2026BDAY|0"
        }

        It "Verifies all 7 new context dialog commands exist and pass -TestNoShow layout bounds when supported" {
            $dlgNames = @(
                "Show-BulkEditProxyDialog",
                "Show-BulkEditNoteDialog",
                "Show-BindEmailDialog",
                "Show-SetPasswordDialog",
                "Show-RenameGovernorDialog",
                "Show-CityEditorDialog",
                "Show-BirthdayGiftDialog"
            )
            foreach ($dn in $dlgNames) {
                $cmd = Get-Command $dn -ErrorAction SilentlyContinue
                $cmd | Should Not BeNullOrEmpty
                if ($cmd.Parameters.ContainsKey("TestNoShow")) {
                    $res = & $dn @("Acc_1", "Acc_2") -TestNoShow
                    try {
                        $res | Should Not BeNullOrEmpty
                        $res.Dialog | Should Not BeNullOrEmpty
                        Assert-CtxDialogLayoutWithinBounds $res.Dialog
                    } finally {
                        if ($res -and $res.Dialog) { $res.Dialog.Dispose() }
                    }
                }
            }
        }

        It "Processes AutoFogAccountOp incremental log lines in 08_AccountOpsBot.ps1 and updates accounts_meta.json" {
            $sv1 = Join-Path $AccountsRoot "Acc_1\save"
            $logPath = Join-Path $sv1 "log.txt"
            $nowIso = [DateTime]::Now.ToString("yyyy-MM-dd HH:mm:ss.fff")
            [System.IO.File]::WriteAllText((Join-Path $sv1 "autobind_mail_cfg.txt"), "bound@example.com|BoundPass99", $utf8NoBom)

            $lines = @(
                "[$nowIso] {`"E`":`"AutoFogAccountOp`",`"1`":`"BIND_MAIL_OK`",`"2`":`"bound@example.com`",`"3`":`"1`"}",
                "[$nowIso] {`"E`":`"AutoFogAccountOp`",`"1`":`"SET_SECOND_PWD_OK`",`"2`":`"1`",`"3`":`"1`"}",
                "[$nowIso] {`"E`":`"AutoFogAccountOp`",`"1`":`"RENAME_OK`",`"2`":`"GovNewName`",`"3`":`"1`"}",
                "[$nowIso] {`"E`":`"AutoFogAccountOp`",`"1`":`"CITY_EDIT_OK`",`"2`":`"AUTO_ARRANGE`",`"3`":`"12`"}",
                "[$nowIso] {`"E`":`"AutoFogAccountOp`",`"1`":`"BIRTHDAY_GIFT_OK`",`"2`":`"CLAIMED`",`"3`":`"3`"}"
            ) -join "`r`n"
            [System.IO.File]::WriteAllText($logPath, $lines + "`r`n", $utf8NoBom)

            Invoke-AccountOpsLogPollStep @("Acc_1")

            $m = Get-AccountMeta
            $m["Acc_1"].Username          | Should Be "bound@example.com"
            $m["Acc_1"].BoundUsername     | Should Be "bound@example.com"
            $m["Acc_1"].OnboardingMode    | Should Be "EXISTING"
            $m["Acc_1"].LoginStatus       | Should Be "LOGGED_IN"
            [bool]$m["Acc_1"].SecondPasswordSet | Should Be $true
            (Join-Path $sv1 "autobind_mail_cfg.txt") | Should Not Exist
        }

        It "Complies with Lua AutoFog prefix, _G.__rok_tasks_paused gating, 0-Gem Rename guard, PSPLua:Show(false), and double-hook prevention" {
            $p08 = Join-Path $script:BuildDir "lua_patches\p08_account_and_city_ops.py"
            $p02 = Join-Path $script:BuildDir "lua_patches\p02_scout_and_cave.py"
            $p03 = Join-Path $script:BuildDir "lua_patches\p03_city_and_troops.py"
            $p04 = Join-Path $script:BuildDir "lua_patches\p04_tutorial_and_load.py"
            $p05 = Join-Path $script:BuildDir "lua_patches\p05_gift_and_alliance.py"

            (Test-Path -LiteralPath $p08) | Should Be $true
            $s08 = [System.IO.File]::ReadAllText($p08)
            $s02 = [System.IO.File]::ReadAllText($p02)
            $s03 = [System.IO.File]::ReadAllText($p03)
            $s04 = [System.IO.File]::ReadAllText($p04)
            $s05 = [System.IO.File]::ReadAllText($p05)

            # All GameServerLog calls in p08 must start with AutoFog
            $gslMatches = [regex]::Matches($s08, 'GameServerLog\(\s*"([^"]+)"')
            ($gslMatches.Count -gt 0) | Should Be $true
            foreach ($gm in $gslMatches) {
                $gm.Groups[1].Value | Should Match '^AutoFog'
            }

            $s08 | Should Match '_G\.__rok_bind_hooked'
            $s08 | Should Match 'PSPLua[\.:]Show'
            $s08 | Should Not Match 'VIPUrlGet'
            $s08 | Should Match '133'
            $s08 | Should Match 'AllowGem|allowGem'
            $s08 | Should Match '\^\[0-9a-zA-Z\]\+\$'
            $s08 | Should Match 'autoset_pwd_cfg\.txt'

            # Pause gating across all 4 bot loops + AutoFogBotControl prefix
            $s02 | Should Match '__rok_tasks_paused'
            $s03 | Should Match '__rok_tasks_paused'
            $s08 | Should Match 'AutoFogBotControl'
            $s03 | Should Match 'AutoAccountOpsTick'
            $s04 | Should Match '__rok_tasks_paused'
            $s05 | Should Match '__rok_tasks_paused'

            # Bundle zip includes patched modules
            $bundleZip = Join-Path $script:AppRoot "tools\patch_bundle\ls_patch_bundle.zip"
            (Test-Path -LiteralPath $bundleZip) | Should Be $true
        }
    }

    Describe "Pure/Manual Mode for Right-Click Mo N Box & Mo va Login N Box" {
        BeforeEach {
            Reset-BoxContextTestEnvironment
        }

        Context "Right-Click Mo N Box (Items[9])" {
            It "Sets pure/manual mode on Mo N Box (Items[9]), deletes all gameplay/tutorial flags, and preserves pause_tasks.on & account-op flags" {
                $m = Get-AccountMeta
                $m["Acc_2"].TasksPaused = $true
                Save-AccountMeta $m

                $sv1 = Join-Path $AccountsRoot "Acc_1\save"
                $sv2 = Join-Path $AccountsRoot "Acc_2\save"
                Seed-AllPureManualForbiddenFlagFiles $sv1
                Seed-AllPureManualForbiddenFlagFiles $sv2
                [System.IO.File]::WriteAllText((Join-Path $sv1 "autorename.on"), "1", [System.Text.Encoding]::ASCII)
                [System.IO.File]::WriteAllText((Join-Path $sv2 "pause_tasks.on"), "1", [System.Text.Encoding]::ASCII)

                $chkAutoFarm.SetCheckedSilent($true)
                $chkAutoBuild.SetCheckedSilent($true)
                $chkExploreFogCave.SetCheckedSilent($true)
                $chkRotateChars.SetCheckedSilent($true)

                $script:PureLaunched = New-Object System.Collections.ArrayList
                Mock Get-RunningAccountProcesses { return @{ "Acc_3" = @{ PID = 303; Handle = [IntPtr]::Zero } } }
                Mock Ensure-BatchProxiesReadyAndSynced { param($targetBoxes) }
                Mock Launch-AccountBox { param($accName, $NoClipboardCopy) [void]$script:PureLaunched.Add($accName) }

                $dgvBox.ClearSelection()
                $dgvBox.Rows[0].Selected = $true
                $dgvBox.Rows[1].Selected = $true
                Invoke-CtxMenuOpening $ctxMenu
                $ctxMenu.Items[9].PerformClick()

                ($script:PureLaunched -contains "Acc_1") | Should Be $true
                ($script:PureLaunched -contains "Acc_2") | Should Be $true
                (Test-IsBoxPureManualMode "Acc_1") | Should Be $true
                (Test-IsBoxPureManualMode "Acc_2") | Should Be $true
                (Test-IsBoxPureLoginOnlyMode "Acc_1") | Should Be $false
                (Test-IsBoxPureLoginOnlyMode "Acc_2") | Should Be $false
                (Test-IsBoxPureManualMode "Acc_3") | Should Be $false

                Assert-ZeroPureManualForbiddenFlagFiles $sv1
                Assert-ZeroPureManualForbiddenFlagFiles $sv2
                (Join-Path $sv1 "autorename.on") | Should Exist
                (Join-Path $sv2 "pause_tasks.on") | Should Exist
            }
        }

        Context "Right-Click Mo va Login N Box (Items[10])" {
            It "Handles Mo va Login N Box (Items[10]) for running + >batchSz idle + NoRun targets with proxy/creds, no Stop-Orchestrator, zero .on flags, and LoginOnly->false on EnteredGame/IsLoginDone" {
                $extraBoxes = @("Acc_101", "Acc_102", "Acc_103", "Acc_104", "Acc_105", "Acc_106", "Acc_107", "Acc_108", "Acc_109", "Acc_110", "Acc_111")
                $prevBatchVal = [int]$numBatchSize.Value
                $numBatchSize.Value = 4

                try {
                    $m = Get-AccountMeta
                    $m["Acc_2"].NoRun = $true
                    $m["Acc_2"].LoginStatus = "FAILED"
                    $m["Acc_2"].LoginStatusReason = "ERR"
                    foreach ($eb in $extraBoxes) {
                        $svEb = Join-Path $AccountsRoot "$eb\save"
                        New-Item -ItemType Directory -Path $svEb -Force | Out-Null
                        Seed-AllPureManualForbiddenFlagFiles $svEb
                        $m[$eb] = @{
                            Label = "Batch_$eb"
                            Username = "$eb@example.com"
                            Password = "Pass_$eb"
                            BoundUsername = ""
                            Proxy = "10.0.0.9:8009:u:p"
                            Idfa = "idfa-$eb"
                            Gid = "gid-$eb"
                            InstallId = "inst-$eb"
                            OnboardingMode = "EXISTING"
                            LoginStatus = "PENDING"
                            NoRun = $false
                            TasksPaused = $false
                            SecondPasswordSet = $false
                        }
                        [void]$dgvBox.Rows.Add($eb, (U "Ch\u1edd \u0110N TK/MK"), "$eb@example.com", "10.0.0.9:8009", "0", "Batch_$eb")
                    }
                    Save-AccountMeta $m
                    Seed-AllPureManualForbiddenFlagFiles (Join-Path $AccountsRoot "Acc_1\save")
                    Seed-AllPureManualForbiddenFlagFiles (Join-Path $AccountsRoot "Acc_2\save")

                    $script:LoginProxySynced = New-Object System.Collections.ArrayList
                    $script:LoginCredsSent   = New-Object System.Collections.ArrayList
                    $script:LoginLaunched    = New-Object System.Collections.ArrayList
                    $script:LoginStopped     = New-Object System.Collections.ArrayList

                    $script:Orch.Active = $true
                    Mock Stop-Orchestrator { param($silent) throw "Stop-Orchestrator must NOT be called by Mo va Login N Box" }
                    Mock Start-TargetBoxesOnboarding { param($targetBoxes, $oneShotOnboarding) throw "Start-TargetBoxesOnboarding must NOT be called by Mo va Login N Box" }
                    Mock Get-RunningAccountProcesses { return @{ "Acc_1" = @{ PID = 101; Handle = [IntPtr]::Zero } } }
                    Mock Ensure-BatchProxiesReadyAndSynced {
                        param($targetBoxes)
                        foreach ($bx in @($targetBoxes)) { [void]$script:LoginProxySynced.Add($bx) }
                    }
                    Mock Send-CredentialsToGame {
                        param($accName, $forceReenter)
                        [void]$script:LoginCredsSent.Add($accName)
                        return $true
                    }
                    Mock Launch-AccountBox {
                        param($accName, $NoClipboardCopy)
                        [void]$script:LoginLaunched.Add($accName)
                    }
                    Mock Stop-SingleAccountBox {
                        param($accName, $keepAutoFlags)
                        [void]$script:LoginStopped.Add($accName)
                    }

                    # Select Acc_1 (running), Acc_2 (NoRun idle), and 11 extra idle boxes = 13 total (12 idle > batchSz=4)
                    $dgvBox.ClearSelection()
                    $dgvBox.Rows[0].Selected = $true
                    $dgvBox.Rows[1].Selected = $true
                    for ($ri = 3; $ri -lt $dgvBox.Rows.Count; $ri++) {
                        $dgvBox.Rows[$ri].Selected = $true
                    }

                    Invoke-CtxMenuOpening $ctxMenu
                    $ctxMenu.Items[10].PerformClick()

                    $script:Orch.Active | Should Be $true
                    $script:LoginStopped.Count | Should Be 0
                    ($script:LoginCredsSent -contains "Acc_1") | Should Be $true
                    $script:LoginLaunched.Count | Should Be 12
                    ($script:LoginLaunched -contains "Acc_2") | Should Be $true
                    ($script:LoginProxySynced -contains "Acc_2") | Should Be $true
                    ($script:LoginProxySynced -contains "Acc_111") | Should Be $true
                    ((Get-AccountMeta)["Acc_2"].LoginStatus) | Should Be "PENDING"

                    foreach ($tb in (@("Acc_1", "Acc_2") + $extraBoxes)) {
                        (Test-IsBoxPureManualMode $tb) | Should Be $true
                        (Test-IsBoxPureLoginOnlyMode $tb) | Should Be $true
                        Assert-ZeroPureManualForbiddenFlagFiles (Join-Path $AccountsRoot "$tb\save")
                    }

                    # While still logging in -> Invoke-AutoTutorialStepForBox runs EULA/cred helper ONLY, no autotut.on
                    $script:EulaCalls = 0
                    $script:SimEntered = $false
                    $script:SimAuthDone = $false
                    Mock Invoke-AutoAcceptSdkEulaForBox { param($accName) $script:EulaCalls++ }
                    Mock Get-LiveSessionBoxTelemetry {
                        param($accName, $launchUtc, $wasAlreadyRunning)
                        return @{ EnteredGame = $script:SimEntered; CreatingChar = $false }
                    }
                    Mock Get-BoxAuthLifecycleState {
                        param($accName)
                        return @{ IsLoginDone = $script:SimAuthDone; IsGuest = $false; HasToken = $script:SimAuthDone; IsFailed = $false }
                    }

                    Invoke-AutoTutorialStepForBox "Acc_1"
                    $script:EulaCalls | Should Be 1
                    (Join-Path $AccountsRoot "Acc_1\save\autotut.on") | Should Not Exist
                    (Test-IsBoxPureLoginOnlyMode "Acc_1") | Should Be $true

                    # EnteredGame flips LoginOnly -> $false while keeping pure/manual mode active and box open
                    $script:SimEntered = $true
                    Invoke-AutoTutorialStepForBox "Acc_1"
                    (Test-IsBoxPureLoginOnlyMode "Acc_1") | Should Be $false
                    (Test-IsBoxPureManualMode "Acc_1") | Should Be $true

                    # Subsequent calls skip EULA helper completely
                    $eulaBefore = $script:EulaCalls
                    Invoke-AutoTutorialStepForBox "Acc_1"
                    $script:EulaCalls | Should Be $eulaBefore
                    (Join-Path $AccountsRoot "Acc_1\save\autotut.on") | Should Not Exist

                    # IsLoginDone + HasToken on Acc_2 also flips LoginOnly -> $false on $scoutTimer tick
                    Mock Get-RunningAccountProcesses { return @{ "Acc_2" = @{ PID = 102; Handle = [IntPtr]::Zero } } }
                    Mock Invoke-AccountOpsLogPollStep { return $false }
                    $script:SimEntered = $false
                    $script:SimAuthDone = $true
                    Invoke-ScoutTimerTick $scoutTimer
                    (Test-IsBoxPureLoginOnlyMode "Acc_2") | Should Be $false
                    (Test-IsBoxPureManualMode "Acc_2") | Should Be $true
                    $script:LoginStopped.Count | Should Be 0
                } finally {
                    $numBatchSize.Value = $prevBatchVal
                    $script:Orch.Active = $false
                    foreach ($eb in $extraBoxes) {
                        $pEb = Join-Path $AccountsRoot $eb
                        if (Test-Path -LiteralPath $pEb) { Remove-CtxTestTempTreeSafely $pEb }
                    }
                }
            }
        }

        Context "Orchestrator, Watchdog & UI Checkbox Exclusion" {
            It "Blocks Sync-BoxAllAutomationFlags, left-panel CheckedChanged ticks, Watchdog, and scoutTimer gameplay bots on pure/manual boxes" {
                Set-BoxPureManualMode "Acc_1" $true $false
                (Test-IsBoxPureManualMode "Acc_1") | Should Be $true
                (Test-IsBoxPureManualMode "Acc_3") | Should Be $false

                $sv1 = Join-Path $AccountsRoot "Acc_1\save"
                $sv3 = Join-Path $AccountsRoot "Acc_3\save"

                $chkAutoFarm.SetCheckedSilent($true)
                $chkAutoBuild.SetCheckedSilent($true)
                $chkExploreFogCave.SetCheckedSilent($true)
                $chkRotateChars.SetCheckedSilent($true)

                # 1. Direct Sync-BoxAllAutomationFlags blocked for Acc_1, allowed for Acc_3
                (Sync-BoxAllAutomationFlags "Acc_1" $null $true $true) | Should Be $false
                Assert-ZeroPureManualForbiddenFlagFiles $sv1
                [void](Sync-BoxAllAutomationFlags "Acc_3" $null $true $true)
                (Join-Path $sv3 "autofarm.on") | Should Exist

                # 2. Left-panel checkbox CheckedChanged handlers skip Acc_1, update Acc_3
                $script:FarmStepHits = New-Object System.Collections.ArrayList
                $script:FogStepHits  = New-Object System.Collections.ArrayList
                $script:BuildStepHits = New-Object System.Collections.ArrayList
                Mock Get-RunningAccountProcesses {
                    return @{
                        "Acc_1" = @{ PID = 101; Handle = [IntPtr]::Zero }
                        "Acc_3" = @{ PID = 103; Handle = [IntPtr]::Zero }
                    }
                }
                Mock Invoke-AutoFarmStepForBox  { param($accName, $forceImmediate) [void]$script:FarmStepHits.Add($accName) }
                Mock Invoke-ScoutFogStepForBox  { param($accName, $forceImmediate) [void]$script:FogStepHits.Add($accName) }
                Mock Invoke-AutoBuildStepForBox { param($accName, $forceImmediate) [void]$script:BuildStepHits.Add($accName) }
                Mock Invoke-AccountOpsLogPollStep { return $false }

                $chkAutoFarm.Checked = $false
                $chkAutoFarm.Checked = $true
                $chkExploreFogCave.Checked = $false
                $chkExploreFogCave.Checked = $true
                Assert-ZeroPureManualForbiddenFlagFiles $sv1
                ($script:FarmStepHits -contains "Acc_1") | Should Be $false
                ($script:FogStepHits -contains "Acc_1") | Should Be $false

                # 3. $scoutTimer tick does not run gameplay bots on Acc_1
                $script:FarmStepHits.Clear()
                $script:FogStepHits.Clear()
                $script:BuildStepHits.Clear()
                $script:ScoutSliceCursor = 0
                Invoke-ScoutTimerTick $scoutTimer
                ($script:FarmStepHits -contains "Acc_1") | Should Be $false
                ($script:FogStepHits -contains "Acc_1") | Should Be $false
                ($script:BuildStepHits -contains "Acc_1") | Should Be $false
                Assert-ZeroPureManualForbiddenFlagFiles $sv1

                # 4. Invoke-BoxWatchdogMonitor skips Invoke-BoxInitialStepsOnEnter for Acc_1
                $script:InitStepsCalledFor = New-Object System.Collections.ArrayList
                Mock Invoke-BoxInitialStepsOnEnter { param($acc) [void]$script:InitStepsCalledFor.Add($acc) }
                Mock Get-BoxAuthLifecycleState { param($accName) return @{ IsFailed = $false; IsManualAuth = $false; IsGuest = $false; LoginStatus = "LOGGED_IN" } }
                Mock Get-BoxLogHealth { param($accName) return @{ Changed = $false; Disconnect = $false; Reason = "" } }
                Mock Get-LiveSessionBoxTelemetry { param($accName, $launchUtc, $wasAlreadyRunning) return @{ EnteredGame = $true; CreatingChar = $false } }
                Mock Invoke-SystemOptimizationPass { return $false }

                $script:Orch.Active = $true
                $script:Orch.ActiveBoxes["Acc_1"] = @{
                    LaunchUtc    = [DateTime]::UtcNow.AddSeconds(-10)
                    Entered      = $false
                    EnteredUtc   = [DateTime]::MinValue
                    WasRunning   = $true
                    LastLogUtc   = [DateTime]::UtcNow
                    MissingTicks = 0
                    DiscSinceUtc = [DateTime]::MinValue
                }
                $runMapWd = @{ "Acc_1" = @{ PID = 101; Handle = [IntPtr]::Zero } }
                [void](Invoke-BoxWatchdogMonitor -TargetBoxes @("Acc_1") -RunningMap $runMapWd -NowUtc ([DateTime]::UtcNow))
                ($script:InitStepsCalledFor -contains "Acc_1") | Should Be $false
                Assert-ZeroPureManualForbiddenFlagFiles $sv1
            }
        }

        Context "Process-State Tracking & Pure/Manual Clearing" {
            It "Preserves queued boxes (>25s) in Update-PureManualBoxProcessStates and clears only on 3 absent ticks post-SeenRunning, close/stop, or Auto start" {
                # 1. Queued boxes (>25s before SeenRunning) must survive multiple absent ticks
                Set-BoxPureManualMode "Acc_1" $true $false
                Set-BoxPureManualMode "Acc_2" $true $true
                $script:PureManualBoxes["Acc_1"].SetUtc = [DateTime]::UtcNow.AddSeconds(-60)
                $script:PureManualBoxes["Acc_2"].SetUtc = [DateTime]::UtcNow.AddSeconds(-60)
                for ($t = 0; $t -lt 5; $t++) {
                    Update-PureManualBoxProcessStates @{}
                }
                (Test-IsBoxPureManualMode "Acc_1") | Should Be $true
                (Test-IsBoxPureManualMode "Acc_2") | Should Be $true

                # 2. Reload/launching parameter shields Acc_1 after SeenRunning, then 3 consecutive absent ticks clear it
                Update-PureManualBoxProcessStates @{ "Acc_1" = @{ PID = 101 } }
                [bool]$script:PureManualBoxes["Acc_1"].SeenRunning | Should Be $true

                Update-PureManualBoxProcessStates @{} "" "Acc_1"
                (Test-IsBoxPureManualMode "Acc_1") | Should Be $true
                Update-PureManualBoxProcessStates @{}
                (Test-IsBoxPureManualMode "Acc_1") | Should Be $true
                Update-PureManualBoxProcessStates @{}
                (Test-IsBoxPureManualMode "Acc_1") | Should Be $true
                Update-PureManualBoxProcessStates @{}
                (Test-IsBoxPureManualMode "Acc_1") | Should Be $false

                # 3. Real Stop-SingleAccountBox($false), $miCloseBoxes, and $btnStopSel clear pure/manual mode (keepAutoFlags=$true preserves it)
                Mock Find-SandboxieStart { return $null }
                Mock Reload-SandboxieConfiguration {}
                Set-BoxPureManualMode "Acc_1" $true $false
                Stop-SingleAccountBox "Acc_1" $true
                (Test-IsBoxPureManualMode "Acc_1") | Should Be $true
                Stop-SingleAccountBox "Acc_1" $false
                (Test-IsBoxPureManualMode "Acc_1") | Should Be $false

                Mock Get-RunningAccountProcesses { return @{ "Acc_1" = @{ PID = 101; Handle = [IntPtr]::Zero } } }
                Set-BoxPureManualMode "Acc_1" $true $false
                $dgvBox.ClearSelection()
                $dgvBox.Rows[0].Selected = $true
                Invoke-CtxMenuOpening $ctxMenu
                $ctxMenu.Items[17].PerformClick()  # $miCloseBoxes
                (Test-IsBoxPureManualMode "Acc_1") | Should Be $false

                Set-BoxPureManualMode "Acc_1" $true $false
                $dgvBox.ClearSelection()
                $dgvBox.Rows[0].Selected = $true
                Invoke-WinFormsButtonClick $btnStopSel
                (Test-IsBoxPureManualMode "Acc_1") | Should Be $false

                # 4. Explicit Auto start ($btnStartBox / Start-Orchestrator) clears pure/manual mode for target queue boxes
                try {
                    Set-BoxPureManualMode "Acc_1" $true $false
                    Set-BoxPureManualMode "Acc_2" $true $false
                    Mock Get-RunningAccountProcesses { return @{} }
                    Mock Ensure-BatchProxiesReadyAndSynced { param($targetBoxes) }
                    Mock Sync-AllBoxesAutoRotateSave { param($enabled) }
                    Mock Get-SafeMaxConcurrentBoxes { return 5 }

                    $cmbRunMode.SelectedIndex = 2
                    $dgvBox.ClearSelection()
                    $dgvBox.Rows[0].Selected = $true
                    Invoke-WinFormsButtonClick $btnStartBox

                    (Test-IsBoxPureManualMode "Acc_1") | Should Be $false
                    (Test-IsBoxPureManualMode "Acc_2") | Should Be $true
                    $cycleTimer.Stop()
                    $script:Orch.Active = $false

                    Set-BoxPureManualMode "Acc_1" $true $false
                    Start-Orchestrator 0
                    (Test-IsBoxPureManualMode "Acc_1") | Should Be $false
                    (Test-IsBoxPureManualMode "Acc_2") | Should Be $false
                } finally {
                    if ($cycleTimer) { $cycleTimer.Stop() }
                    $script:Orch.Active = $false
                }
            }

            It "Preserves pure/manual mode across Invoke-ReloadGameBox and async post-reload boot window (>3 scoutTimer ticks)" {
                Set-BoxPureManualMode "Acc_1" $true $false
                Update-PureManualBoxProcessStates @{ "Acc_1" = @{ PID = 101; Handle = [IntPtr]::Zero } }
                [bool]$script:PureManualBoxes["Acc_1"].SeenRunning | Should Be $true

                Mock Stop-SingleAccountBox { param($accName, $keepAutoFlags) if (-not $keepAutoFlags) { Clear-BoxPureManualMode $accName } }
                Mock Get-RunningAccountProcesses { return @{} }
                Mock Sync-PendingLsDatPatch { return $false }
                Mock Launch-AccountBox { param($accName, $NoClipboardCopy) }
                Mock Invoke-AccountOpsLogPollStep { return $false }

                [void](Invoke-ReloadGameBox @("Acc_1"))

                for ($t = 0; $t -lt 5; $t++) {
                    Invoke-ScoutTimerTick $scoutTimer
                }
                (Test-IsBoxPureManualMode "Acc_1") | Should Be $true
                Assert-ZeroPureManualForbiddenFlagFiles (Join-Path $AccountsRoot "Acc_1\save")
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
            $realConfigCountAfter = if (Test-Path -LiteralPath $realConfigDir) {
                @(Get-ChildItem -LiteralPath $realConfigDir -File -ErrorAction SilentlyContinue).Count
            } else { -1 }

            $realAccountsAfter    | Should Be $realAccountsBefore
            $realMetaHashAfter    | Should Be $realMetaHashBefore
            $realConfigCountAfter | Should Be $realConfigCountBefore
        }
    }
}
finally {
    try {
        [System.Windows.Forms.Clipboard]::Clear()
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
        if ($cycleTimer) { $cycleTimer.Stop(); $cycleTimer.Dispose() }
        if ($scoutTimer) { $scoutTimer.Stop(); $scoutTimer.Dispose() }
    } catch {}
    try {
        if ($form -is [System.Windows.Forms.Form]) {
            $form.Dispose()
        }
    } catch {}
    $env:ZIGP_TEST_MODE = $script:PrevZigpTestMode
    $Global:ToolRoot = $script:PrevGlobalToolRoot
    Remove-CtxTestTempTreeSafely $script:TestTempRoot
}
