# ==============================================================================
# AUTOMATED ACCEPTANCE & REGRESSION TESTS (PESTER 3.4.0 / POWERSHELL 5.1)
# Scope: RSS Order Execution, Cancellation & Detailed History (R1-R4)
# Non-destructive: isolated under $env:TEMP\zigp_order_test_* with ZIGP_TEST_MODE=1
# ==============================================================================

$ErrorActionPreference = "Stop"

$script:TestsDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$script:BuildDir = Split-Path -Parent $script:TestsDir
$script:RepoRoot = Split-Path -Parent $script:BuildDir
$script:AppRoot  = Join-Path $script:RepoRoot "Zigp"

$script:PrevZigpTestMode   = $env:ZIGP_TEST_MODE
$script:PrevGlobalToolRoot = $Global:ToolRoot
$script:TestTempRoot       = Join-Path $env:TEMP ("zigp_order_test_" + [Guid]::NewGuid().ToString("N").Substring(0, 10))
$script:CapturedOrderLogs  = New-Object System.Collections.ArrayList

if (-not ("OrdTestUiDriver" -as [type])) {
    $drvCs = @"
using System;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;

public static class OrdTestUiDriver {
    private delegate bool EnumWinProc(IntPtr hWnd, IntPtr lParam);

    [DllImport("user32.dll")]
    private static extern bool EnumThreadWindows(uint dwThreadId, EnumWinProc lpfn, IntPtr lParam);

    [DllImport("user32.dll")]
    private static extern bool EnumChildWindows(IntPtr hWndParent, EnumWinProc lpfn, IntPtr lParam);

    [DllImport("user32.dll", CharSet = CharSet.Auto)]
    private static extern int GetClassName(IntPtr hWnd, StringBuilder lpClassName, int nMaxCount);

    [DllImport("user32.dll")]
    private static extern bool IsWindowVisible(IntPtr hWnd);

    [DllImport("user32.dll")]
    private static extern int GetDlgCtrlID(IntPtr hWnd);

    [DllImport("user32.dll")]
    private static extern IntPtr SendMessage(IntPtr hWnd, uint Msg, IntPtr wParam, IntPtr lParam);

    [DllImport("kernel32.dll")]
    public static extern uint GetCurrentThreadId();

    private const uint WM_CLOSE   = 0x0010;
    private const uint WM_COMMAND = 0x0111;
    private const uint BM_CLICK   = 0x00F5;

    public static void DismissNextDialogOnThread(uint uiThreadId, int preferredDlgCtrlId, int timeoutMs) {
        ThreadPool.QueueUserWorkItem(_ => {
            int waited = 0;
            while (waited < timeoutMs) {
                Thread.Sleep(35);
                waited += 35;
                IntPtr foundDlg = IntPtr.Zero;
                EnumThreadWindows(uiThreadId, (h, lp) => {
                    if (!IsWindowVisible(h)) return true;
                    StringBuilder sb = new StringBuilder(64);
                    GetClassName(h, sb, sb.Capacity);
                    if (sb.ToString() == "#32770") {
                        foundDlg = h;
                        return false;
                    }
                    return true;
                }, IntPtr.Zero);

                if (foundDlg != IntPtr.Zero) {
                    IntPtr targetBtn = IntPtr.Zero;
                    IntPtr firstBtn  = IntPtr.Zero;
                    EnumChildWindows(foundDlg, (ch, lp) => {
                        StringBuilder sb = new StringBuilder(64);
                        GetClassName(ch, sb, sb.Capacity);
                        if (sb.ToString() == "Button") {
                            if (firstBtn == IntPtr.Zero) firstBtn = ch;
                            if (GetDlgCtrlID(ch) == preferredDlgCtrlId) {
                                targetBtn = ch;
                                return false;
                            }
                        }
                        return true;
                    }, IntPtr.Zero);

                    if (targetBtn != IntPtr.Zero) {
                        SendMessage(foundDlg, WM_COMMAND, (IntPtr)preferredDlgCtrlId, targetBtn);
                        SendMessage(targetBtn, BM_CLICK, IntPtr.Zero, IntPtr.Zero);
                        return;
                    } else if (firstBtn != IntPtr.Zero) {
                        int fid = GetDlgCtrlID(firstBtn);
                        SendMessage(foundDlg, WM_COMMAND, (IntPtr)fid, firstBtn);
                        SendMessage(firstBtn, BM_CLICK, IntPtr.Zero, IntPtr.Zero);
                        return;
                    }
                    // Continue polling if #32770 has not created its child Button controls yet
                }
            }
        });
    }
}
"@
    Add-Type -TypeDefinition $drvCs -Language CSharp -IgnoreWarnings -ErrorAction Stop
}

function Remove-OrdTestTempTreeSafely([string]$rootPath) {
    if (-not $rootPath -or (-not (Test-Path -LiteralPath $rootPath))) { return }
    try {
        $reparseDirs = @(Get-ChildItem -LiteralPath $rootPath -Directory -Recurse -Force -ErrorAction SilentlyContinue | Where-Object {
            $_.Attributes -band [System.IO.FileAttributes]::ReparsePoint
        } | Sort-Object { $_.FullName.Length } -Descending)
        foreach ($rd in $reparseDirs) {
            try {
                if ("RoKWin32" -as [type]) { [void][RoKWin32]::RemoveJunctionSilent($rd.FullName) }
                if (Test-Path -LiteralPath $rd.FullName) { & cmd.exe /c ("rmdir `"" + $rd.FullName + "`"") 2>$null | Out-Null }
            } catch {}
        }
    } catch {}
    try { Remove-Item -LiteralPath $rootPath -Recurse -Force -ErrorAction SilentlyContinue } catch {}
}

function Assert-OrdDialogLayoutWithinBounds($rootCtrl) {
    if ($null -eq $rootCtrl) { throw "Dialog root control is null" }
    $cw = [int]$rootCtrl.ClientSize.Width
    $ch = [int]$rootCtrl.ClientSize.Height
    foreach ($c in $rootCtrl.Controls) {
        if ($null -eq $c -or (-not $c.Visible)) { continue }
        $c.Left   | Should Not BeLessThan 0
        $c.Top    | Should Not BeLessThan 0
        $c.Width  | Should BeGreaterThan 0
        $c.Height | Should BeGreaterThan 0
        $c.Right  | Should Not BeGreaterThan $cw
        $c.Bottom | Should Not BeGreaterThan $ch
        if ($c -is [System.Windows.Forms.Panel] -and $c.Controls.Count -gt 0) {
            Assert-OrdDialogLayoutWithinBounds $c
        }
    }
}

function Assert-OrdDialogNoSiblingOverlaps($rootCtrl) {
    if ($null -eq $rootCtrl) { throw "Dialog root control is null" }
    $ctrls = @($rootCtrl.Controls | Where-Object { $null -ne $_ -and $_.Visible })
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
            Assert-OrdDialogNoSiblingOverlaps $a
        }
    }
}

function Find-OrdControlsRecursive($parent) {
    $out = New-Object System.Collections.ArrayList
    if ($null -eq $parent) { return $out }
    foreach ($c in $parent.Controls) {
        [void]$out.Add($c)
        if ($c.Controls -and $c.Controls.Count -gt 0) {
            foreach ($sub in (Find-OrdControlsRecursive $c)) { [void]$out.Add($sub) }
        }
    }
    return $out
}

function Invoke-OrdModalAction {
    param(
        [scriptblock]$OpenDialog,
        [scriptblock]$OnDialogOpen
    )
    $state = @{
        Err    = $null
        Done   = $false
        Action = $OnDialogOpen
    }
    $tmr = New-Object System.Windows.Forms.Timer
    $tmr.Interval = 40
    $tmr.Tag = $state
    $tmr.Add_Tick({
        param($s, $e)
        $st = $s.Tag
        if ($st.Done) { return }
        $st.Done = $true
        try { $s.Stop(); $s.Dispose() } catch {}
        try {
            $dlgOpen = $null
            foreach ($of in [System.Windows.Forms.Application]::OpenForms) {
                if ($null -ne $of -and (-not $of.IsDisposed) -and $of -ne $form) {
                    $dlgOpen = $of
                }
            }
            if ($null -eq $dlgOpen) { throw "Expected modal dialog to be open" }
            & $st.Action $dlgOpen
        } catch {
            $st.Err = $_
            foreach ($of in @([System.Windows.Forms.Application]::OpenForms)) {
                if ($null -ne $of -and (-not $of.IsDisposed) -and $of -ne $form) {
                    try { $of.Close() } catch {}
                }
            }
        }
    })
    $tmr.Start()
    $ret = & $OpenDialog
    if ($null -ne $state.Err) { throw $state.Err }
    return $ret
}

function Seed-OrdTestBoxFiles {
    param(
        [string]$BoxName,
        [string]$RoleId,
        [string]$RealServerId = "3134",
        [int]$MarketLv = 25,
        [double]$TaxRate = 0.08,
        [long]$Food = 60000000,
        [long]$Wood = 40000000,
        [long]$Stone = 20000000,
        [long]$Gold = 15000000,
        [int]$PosX = 500,
        [int]$PosY = 600
    )
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    $accDir = Join-Path $AccountsRoot $BoxName
    $svDir  = Join-Path $accDir "save"
    if (-not (Test-Path -LiteralPath $svDir)) {
        New-Item -ItemType Directory -Path $svDir -Force | Out-Null
    }
    $kdCode = Convert-RoKRealServerToKingdomCode $RealServerId
    $rolesTxt = "7770001`n$RoleId|$RealServerId|1|25|5000000|Gov_$BoxName|7770001|#$kdCode|1733700000`n"
    $actTxt   = "$RoleId|7770001|$RealServerId`n"
    $taxTxt   = "$RoleId|$RealServerId|$MarketLv|$TaxRate|$PosX|$PosY`n"
    $logLine  = '{"E":"AutoFogRss","1":"' + "$Food|$Wood|$Stone|$Gold|1000" + '","2":"5000000|25|6|900|1000|6","3":"' + "$RoleId|$RealServerId|Gov_$BoxName|ALLY" + '"}' + "`n"
    [System.IO.File]::WriteAllText((Join-Path $svDir "account_roles.txt"), $rolesTxt, $utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $svDir "active_role.txt"), $actTxt, $utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $svDir "market_tax.txt"), $taxTxt, $utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $svDir "log.txt"), $logLine, $utf8NoBom)
}

try {
    # Snapshot real workspace Zigp\Accounts\ and Zigp\config\ before tests
    $realAccountsDir = Join-Path $script:AppRoot "Accounts"
    $realConfigDir   = Join-Path $script:AppRoot "config"
    $realMetaPath    = Join-Path $realConfigDir "accounts_meta.json"
    $realOrdersPath  = Join-Path $realConfigDir "orders_history.json"

    $realAccountsBefore = if (Test-Path -LiteralPath $realAccountsDir) {
        @((Get-ChildItem -LiteralPath $realAccountsDir -Directory -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Name | Sort-Object)) -join "|"
    } else { "__MISSING__" }
    $realMetaHashBefore = if (Test-Path -LiteralPath $realMetaPath) {
        (Get-FileHash -LiteralPath $realMetaPath -Algorithm SHA256).Hash
    } else { "__MISSING__" }
    $realOrdersHashBefore = if (Test-Path -LiteralPath $realOrdersPath) {
        (Get-FileHash -LiteralPath $realOrdersPath -Algorithm SHA256).Hash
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
    New-Item -ItemType Directory -Path $fakeAccDir -Force | Out-Null
    New-Item -ItemType Directory -Path $fakeLogsDir -Force | Out-Null

    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText((Join-Path $fakeGameDir "MASS.exe"), "FAKE_EXE", $utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $fakeGameDir "GameAssembly.dll"), "FAKE_DLL", $utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $fakeGameDir "MASS_Data\il2cpp_data\Metadata\global-metadata.dat"), "FAKE_META", $utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $fakeGameDir "MASS_Data\StreamingAssets\ls.dat"), "FAKE_LS", $utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $fakeCfgDir "game_path.txt"), $fakeGameDir, $utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $fakeCfgDir "accounts_meta.json"), '{"Acc_1":{"OnboardingMode":"EXISTING","Idfa":"id1","SelectedRoleId":"100001","SelectedServerId":"3134"},"Acc_2":{"OnboardingMode":"EXISTING","Idfa":"id2","SelectedRoleId":"100002","SelectedServerId":"3134"},"Acc_3":{"OnboardingMode":"EXISTING","Idfa":"id3","SelectedRoleId":"100003","SelectedServerId":"3134"}}', $utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $script:TestTempRoot "Sandboxie.ini"), "[GlobalSettings]`r`n", $utf8NoBom)

    $env:ZIGP_TEST_MODE = "1"
    $Global:ToolRoot = $script:TestTempRoot

    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing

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
    $script:RssOrdersFile    = Join-Path $ConfigRoot "orders_history.json"
    $script:CoordCacheFile   = Join-Path $ConfigRoot "coord_cache.json"
    $script:OrderPrefsFile   = Join-Path $ConfigRoot "order_prefs.json"
    $script:BotLogFile       = Join-Path $LogsRoot "bot_activity.log"
    $script:AccountMetaCache = $null
    $script:AccountMetaJsonLast = ""

    if ("RoKAsyncEngine" -as [type]) { [RoKAsyncEngine]::StopBackgroundMonitor() }
    foreach ($tmr in @($timer, $scoutTimer, $cycleTimer, $winArrangeTimer, $uiDrainTimer)) {
        if ($null -ne $tmr) { try { $tmr.Stop() } catch {} }
    }
    $form.CreateControl()
    Register-ZigpUiControl $form

    function Reset-OrderDeliveryTestState {
        $script:RssOrdersList.Clear()
        foreach ($cf in @($script:RssOrdersFile, $script:CoordCacheFile, $script:OrderPrefsFile)) {
            if (Test-Path -LiteralPath $cf) { Remove-Item -LiteralPath $cf -Force -ErrorAction SilentlyContinue }
        }
        $script:OrderPrefs = @{ ReservePerBoxM = 1.0 }
        if ($script:OrderLogOffsets)   { $script:OrderLogOffsets.Clear() }
        if ($script:OrderLogStamps)    { $script:OrderLogStamps.Clear() }
        if ($script:OrderBoxLaunchUtc) { $script:OrderBoxLaunchUtc.Clear() }
        $script:OrderHistoryRefreshCallback = $null
        if ($script:ScoutStateFileCache) { $script:ScoutStateFileCache.Clear() }
        if ($script:LiveTelemetryCache)  { $script:LiveTelemetryCache.Clear() }
        if ($script:BoxReportCache)      { $script:BoxReportCache.Clear() }
        if ($script:BoxStaticCache)      { $script:BoxStaticCache.Clear() }
        $script:CapturedOrderLogs.Clear()
        $script:Orch.Active = $false
        $script:Orch.ActiveBoxes = @{}
        $script:Orch.Queue = @()
        if (Get-Command Clear-AllBoxesPureManualMode -ErrorAction SilentlyContinue) { Clear-AllBoxesPureManualMode }

        Seed-OrdTestBoxFiles -BoxName "Acc_1" -RoleId "100001" -RealServerId "3134" -MarketLv 25 -TaxRate 0.08 -Food 60000000 -Wood 40000000 -Stone 20000000 -Gold 15000000 -PosX 500 -PosY 600
        Seed-OrdTestBoxFiles -BoxName "Acc_2" -RoleId "100002" -RealServerId "3134" -MarketLv 22 -TaxRate 0.14 -Food 80000000 -Wood 50000000 -Stone 10000000 -Gold 10000000 -PosX 510 -PosY 610
        Seed-OrdTestBoxFiles -BoxName "Acc_3" -RoleId "100003" -RealServerId "3134" -MarketLv 25 -TaxRate 0.08 -Food 30000000 -Wood 30000000 -Stone 30000000 -Gold 30000000 -PosX 520 -PosY 620
        Disable-AllBoxesAllAutomationFlags
    }

    Describe "Project Standards: AST, 7-bit ASCII, BOM & UI Responsiveness Hygiene" {
        It "Passes 0 AST errors, 0 BOMs, 0 non-ASCII bytes in OrderDelivery.Tests.ps1 and Zigp\src\, and 0 Start-Sleep/DoEvents in Main/UI/Bots" {
            $scanFiles = @(Get-Item (Join-Path $script:TestsDir "OrderDelivery.Tests.ps1"))
            $scanFiles += @(Get-ChildItem -Path (Join-Path $script:AppRoot "src") -Filter "*.ps1" -Recurse)
            $badFiles = @()
            foreach ($f in $scanFiles) {
                $bytes = [System.IO.File]::ReadAllBytes($f.FullName)
                if ($bytes.Length -ge 3 -and $bytes[0] -eq 239 -and $bytes[1] -eq 187 -and $bytes[2] -eq 191) {
                    $badFiles += "BOM:$($f.Name)"
                }
                $txtRaw = [System.Text.Encoding]::UTF8.GetString($bytes)
                if ([regex]::IsMatch($txtRaw, '[^\x00-\x7F]')) {
                    $badFiles += "NON_ASCII:$($f.Name)"
                }
                $raw = [System.Text.Encoding]::ASCII.GetString($bytes)
                $t = $null; $e = $null
                $ast = [System.Management.Automation.Language.Parser]::ParseInput($raw, [ref]$t, [ref]$e)
                if ($e.Count -gt 0) {
                    $badFiles += "AST:$($f.Name):$($e[0].Message)"
                }
                if ($f.FullName -match '\\src\\(Main\.ps1|(UI|Bots)\\)') {
                    $sleeps = @($ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] -and $n.GetCommandName() -eq "Start-Sleep" }, $true))
                    $doev   = @($ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.InvokeMemberExpressionAst] -and $n.Member.Extent.Text -eq "DoEvents" }, $true))
                    if ($sleeps.Count -gt 0) { $badFiles += "SLEEP:$($f.Name)" }
                    if ($doev.Count -gt 0)   { $badFiles += "DOEVENTS:$($f.Name)" }
                }
            }
            ($badFiles -join "; ") | Should Be ""
        }
    }

    Describe "R1: Create Order Dialog Footer Buttons, Anchors & Bounds" {
        BeforeEach {
            Reset-OrderDeliveryTestState
        }

        It "Renders exact footer buttons (Luu & Mo Box don left, Thuc Hien & Huy Don right), null Accept/CancelButton, zero overlaps, and preserves ACTIVE status on Luu & Mo Box don" {
            $script:TestStaggerCalls = New-Object System.Collections.ArrayList
            Mock Start-SelectedBoxesStaggered {
                param($targetBoxes)
                foreach ($b in @($targetBoxes)) { [void]$script:TestStaggerCalls.Add($b) }
            }
            Mock Get-RunningAccountProcesses { return @{} }

            $r1Check = @{}
            $dlgOk = Invoke-OrdModalAction -OpenDialog {
                Show-CreateOrderDialog -ExplicitBoxes @("Acc_1", "Acc_2")
            } -OnDialogOpen {
                param($dlg)
                $ctx = $script:OrdDlgCtx
                $r1Check.CtxNotNull      = ($null -ne $ctx)
                $r1Check.AcceptIsNull    = ($null -eq $dlg.AcceptButton)
                $r1Check.CancelIsNull    = ($null -eq $dlg.CancelButton)
                $r1Check.SaveOpenText    = [string]$ctx.BtnSaveOpenOrder.Text
                $r1Check.ExecText        = [string]$ctx.BtnExecuteOrder.Text
                $r1Check.CancelText      = [string]$ctx.BtnCancelOrder.Text
                $r1Check.SaveOpenAnchor  = [string]$ctx.BtnSaveOpenOrder.Anchor
                $r1Check.ExecAnchor      = [string]$ctx.BtnExecuteOrder.Anchor
                $r1Check.CancelAnchor    = [string]$ctx.BtnCancelOrder.Anchor
                $r1Check.LeftOrderOk     = ($ctx.BtnSaveOpenOrder.Right -lt $ctx.BtnExecuteOrder.Left) -and ($ctx.BtnExecuteOrder.Right -lt $ctx.BtnCancelOrder.Left)
                Assert-OrdDialogLayoutWithinBounds $dlg
                Assert-OrdDialogNoSiblingOverlaps $dlg

                $ctx.TbCoordX.Text = "716"
                $ctx.TbCoordY.Text = "1089"
                $ctx.RssInputs["food"].Value = 10.0
                $ctx.BtnSaveOpenOrder.PerformClick()
            }

            $dlgOk | Should Be $true
            $r1Check.CtxNotNull | Should Be $true
            $r1Check.AcceptIsNull | Should Be $true
            $r1Check.CancelIsNull | Should Be $true
            $r1Check.SaveOpenText | Should Be (U "L\u01b0u & M\u1edf Box \u0111\u01a1n")
            $r1Check.ExecText | Should Be (U "Th\u1ef1c Hi\u1ec7n")
            $r1Check.CancelText | Should Be (U "H\u1ee7y \u0110\u01a1n")
            $r1Check.SaveOpenAnchor | Should Match "Bottom"
            $r1Check.SaveOpenAnchor | Should Match "Left"
            $r1Check.ExecAnchor | Should Match "Bottom"
            $r1Check.ExecAnchor | Should Match "Right"
            $r1Check.CancelAnchor | Should Match "Bottom"
            $r1Check.CancelAnchor | Should Match "Right"
            $r1Check.LeftOrderOk | Should Be $true

            $script:RssOrdersList.Count | Should Be 1
            $savedPending = $script:RssOrdersList[0]
            $savedPending.Status | Should Be "PENDING"
            (Test-Path -LiteralPath (Join-Path $AccountsRoot "Acc_1\save\autoorder.on")) | Should Be $false
            ($script:TestStaggerCalls -contains "Acc_1") | Should Be $true

            # Editing an ACTIVE order and clicking Luu & Mo Box don must keep ACTIVE status and re-sync autoorder_cfg.txt
            $savedPending.Status = "ACTIVE"
            $savedPending.StartedAt = "2026-12-16 09:00:00"
            $script:TestStaggerCalls.Clear()
            $dlgOk2 = Invoke-OrdModalAction -OpenDialog {
                Show-CreateOrderDialog -EditOrder $savedPending
            } -OnDialogOpen {
                param($dlg)
                $script:OrdDlgCtx.RssInputs["food"].Value = 12.0
                $script:OrdDlgCtx.BtnSaveOpenOrder.PerformClick()
            }
            $dlgOk2 | Should Be $true
            $savedPending.Status | Should Be "ACTIVE"
            (Test-Path -LiteralPath (Join-Path $AccountsRoot "Acc_1\save\autoorder.on")) | Should Be $true
            (Test-Path -LiteralPath (Join-Path $AccountsRoot "Acc_1\save\autoorder_cfg.txt")) | Should Be $true
        }
    }

    Describe "R2: Order Validation, 2-Decimal Reconciliation, IPC Flags, Log Tracking, Orchestrator Protection & Conflicts" {
        BeforeEach {
            Reset-OrderDeliveryTestState
        }

        It "Rejects invalid coordinates/RSS in ExecuteOrderCore and Start-RssOrderExecution without mutating orders_history.json" {
            Mock Start-SelectedBoxesStaggered {}
            Mock Get-RunningAccountProcesses { return @{} }

            $preFile = Join-Path $ConfigRoot "orders_history.json"
            [System.IO.File]::WriteAllText($preFile, "[]", $utf8NoBom)
            $hashBefore = (Get-FileHash -LiteralPath $preFile -Algorithm SHA256).Hash

            # Direct Start-RssOrderExecution validation
            (Start-RssOrderExecution -Order @{ CoordX = "abc"; CoordY = "100"; Boxes = @("Acc_1"); TargetFood = 5.0 }) | Should Be $false
            (Start-RssOrderExecution -Order @{ CoordX = "1201"; CoordY = "100"; Boxes = @("Acc_1"); TargetFood = 5.0 }) | Should Be $false
            (Start-RssOrderExecution -Order @{ CoordX = "716"; CoordY = "1089"; Boxes = @(); TargetFood = 5.0 }) | Should Be $false
            (Start-RssOrderExecution -Order @{ CoordX = "716"; CoordY = "1089"; Boxes = @("Acc_1"); TargetFood = 0.0 }) | Should Be $false

            $uiThreadId = [OrdTestUiDriver]::GetCurrentThreadId()
            $valState = @{}
            $dlgRes = Invoke-OrdModalAction -OpenDialog {
                Show-CreateOrderDialog -ExplicitBoxes @("Acc_1")
            } -OnDialogOpen {
                param($dlg)
                $ctx = $script:OrdDlgCtx
                # 1. Zero RSS -> ExecuteOrderCore returns $false, dialog remains open
                [OrdTestUiDriver]::DismissNextDialogOnThread($uiThreadId, 1, 3000)
                $valState.ZeroRssOk = (& $ctx.ExecuteOrderCore)
                $valState.StillVisibleAfterZero = $dlg.Visible

                # 2. Invalid coord X=1250 -> ExecuteOrderCore returns $false, dialog remains open
                $ctx.RssInputs["food"].Value = 5.0
                $ctx.TbCoordX.Text = "1250"
                $ctx.TbCoordY.Text = "100"
                [OrdTestUiDriver]::DismissNextDialogOnThread($uiThreadId, 1, 3000)
                $valState.BadCoordOk = (& $ctx.ExecuteOrderCore)
                $valState.StillVisibleAfterBadCoord = $dlg.Visible

                $dlg.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
                $dlg.Close()
            }

            $dlgRes | Should Be $false
            $valState.ZeroRssOk | Should Be $false
            $valState.StillVisibleAfterZero | Should Be $true
            $valState.BadCoordOk | Should Be $false
            $valState.StillVisibleAfterBadCoord | Should Be $true
            $script:RssOrdersList.Count | Should Be 0
            (Get-FileHash -LiteralPath $preFile -Algorithm SHA256).Hash | Should Be $hashBefore
        }

        It "Executes via Thuc Hien: reconciles 2-decimal plan, writes UTF-8 no-BOM autoorder_cfg.txt with real ServerId & remaining gross, launches only stopped Boxes" {
            $script:LaunchedList = New-Object System.Collections.ArrayList
            Mock Start-SelectedBoxesStaggered {
                param($targetBoxes)
                foreach ($b in @($targetBoxes)) { [void]$script:LaunchedList.Add($b) }
            }
            # Simulate Acc_1 already running on Role 100001; Acc_2 stopped
            Mock Get-RunningAccountProcesses {
                return @{ "Acc_1" = @{ PID = 4001; Handle = [IntPtr]::Zero } }
            }

            $dlgRes = Invoke-OrdModalAction -OpenDialog {
                Show-CreateOrderDialog -ExplicitBoxes @("Acc_1", "Acc_2")
            } -OnDialogOpen {
                param($dlg)
                $ctx = $script:OrdDlgCtx
                $ctx.TbCoordX.Text = "716"
                $ctx.TbCoordY.Text = "1089"
                $ctx.TbCust.Text = "BuyerAlpha"
                # Acc_1 has 59M avail food (8% tax -> 54.28M net). Order 75M net food so both Acc_1 & Acc_2 are allocated
                $ctx.RssInputs["food"].Value = 75.0
                $ctx.RssInputs["wood"].Value = 10.0
                $ctx.BtnExecuteOrder.PerformClick()
            }

            $dlgRes | Should Be $true
            $script:RssOrdersList.Count | Should Be 1
            $ord = $script:RssOrdersList[0]
            $ord.Status | Should Be "ACTIVE"
            $ord.Customer | Should Be "BuyerAlpha"
            $ord.Server | Should Be "4134"
            $ord.CoordX | Should Be "716"
            $ord.CoordY | Should Be "1089"
            ([string]::IsNullOrWhiteSpace($ord.StartedAt)) | Should Be $false
            ([string]::IsNullOrWhiteSpace($ord.UpdatedAt)) | Should Be $false

            # 2-decimal rounding reconciliation: sum(PerBoxDetails.Plan*) == Target*
            $sumPlanF = 0.0; $sumPlanW = 0.0
            foreach ($bp in @($ord.PerBoxDetails)) {
                $sumPlanF += [double]$bp.PlanFood
                $sumPlanW += [double]$bp.PlanWood
            }
            [Math]::Abs($sumPlanF - [double]$ord.TargetFood) | Should Not BeGreaterThan 0.001
            [Math]::Abs($sumPlanW - [double]$ord.TargetWood) | Should Not BeGreaterThan 0.001

            # Only Acc_2 was stopped, so only Acc_2 launched
            ($script:LaunchedList -contains "Acc_2") | Should Be $true
            ($script:LaunchedList -contains "Acc_1") | Should Be $false

            # Verify autoorder.on and autoorder_cfg.txt on both Boxes
            foreach ($bn in @("Acc_1", "Acc_2")) {
                $onPath  = Join-Path $AccountsRoot "$bn\save\autoorder.on"
                $cfgPath = Join-Path $AccountsRoot "$bn\save\autoorder_cfg.txt"
                (Test-Path -LiteralPath $onPath)  | Should Be $true
                (Test-Path -LiteralPath $cfgPath) | Should Be $true

                $cfgBytes = [System.IO.File]::ReadAllBytes($cfgPath)
                ($cfgBytes.Length -ge 3 -and $cfgBytes[0] -eq 0xEF -and $cfgBytes[1] -eq 0xBB -and $cfgBytes[2] -eq 0xBF) | Should Be $false
                $cfgTxt = [System.Text.Encoding]::UTF8.GetString($cfgBytes)
                $cfgTxt | Should Not Match "`r`n"
                $cfgTxt | Should Match ("ORDER_ID=" + [regex]::Escape($ord.Id))
                $cfgTxt | Should Match "TARGET_X=716"
                $cfgTxt | Should Match "TARGET_Y=1089"
                $cfgTxt | Should Match "TARGET_SRV=3134"
                $cfgTxt | Should Match "RESERVE=1000000"
            }

            $bp1 = @($ord.PerBoxDetails | Where-Object { $_.Box -eq "Acc_1" })[0]
            $bp2 = @($ord.PerBoxDetails | Where-Object { $_.Box -eq "Acc_2" })[0]
            $bp1.RunToken | Should Not Be $bp2.RunToken
            $cfg1Txt = [System.IO.File]::ReadAllText((Join-Path $AccountsRoot "Acc_1\save\autoorder_cfg.txt"), $utf8NoBom)
            $expFoodUnits1 = [long][Math]::Round(([double]$bp1.PlanFood) * 1000000.0)
            $cfg1Txt | Should Match "SENDER_PID=100001"
            $cfg1Txt | Should Match ("RUN_TOKEN=" + [regex]::Escape($bp1.RunToken))
            $cfg1Txt | Should Match ("FOOD=" + $expFoodUnits1)
        }

        It "Handles ShortCount > 0 decline vs confirm, keeps shortage order ACTIVE when Box finishes partial plan until Delivered >= Target - 0.01" {
            Mock Start-SelectedBoxesStaggered {}
            Mock Get-RunningAccountProcesses { return @{ "Acc_1" = @{ PID = 4001; Handle = [IntPtr]::Zero } } }

            $uiThreadId = [OrdTestUiDriver]::GetCurrentThreadId()
            $shortCheck = @{}

            # 1. Decline shortage confirmation -> returns $false, does not save
            [void](Invoke-OrdModalAction -OpenDialog {
                Show-CreateOrderDialog -ExplicitBoxes @("Acc_1")
            } -OnDialogOpen {
                param($dlg)
                $ctx = $script:OrdDlgCtx
                $ctx.TbCoordX.Text = "716"
                $ctx.TbCoordY.Text = "1089"
                $ctx.RssInputs["food"].Value = 120.0
                [OrdTestUiDriver]::DismissNextDialogOnThread($uiThreadId, 7, 5000) # IDNO = 7
                $shortCheck.DeclineRes = (& $ctx.ExecuteOrderCore)
                $shortCheck.StillOpenOnDecline = $dlg.Visible
                $dlg.Close()
            })

            $shortCheck.DeclineRes | Should Be $false
            $shortCheck.StillOpenOnDecline | Should Be $true
            $script:RssOrdersList.Count | Should Be 0

            # 2. Confirm shortage -> saves full TargetFood, Box 1 delivers its PlanFood & reports DONE -> order stays ACTIVE!
            $confRes = Invoke-OrdModalAction -OpenDialog {
                Show-CreateOrderDialog -ExplicitBoxes @("Acc_1")
            } -OnDialogOpen {
                param($dlg)
                $ctx = $script:OrdDlgCtx
                $ctx.TbCoordX.Text = "716"
                $ctx.TbCoordY.Text = "1089"
                $ctx.RssInputs["food"].Value = 120.0
                [OrdTestUiDriver]::DismissNextDialogOnThread($uiThreadId, 6, 5000) # IDYES = 6
                $ctx.BtnExecuteOrder.PerformClick()
            }

            $confRes | Should Be $true
            $ord = $script:RssOrdersList[0]
            $ord.Status | Should Be "ACTIVE"
            ([double]$ord.TargetFood -gt 120.0) | Should Be $true
            $bp1 = $ord.PerBoxDetails[0]
            $planUnits = [long][Math]::Round([double]$bp1.PlanFood * 1000000.0)

            $log1 = Join-Path $AccountsRoot "Acc_1\save\log.txt"
            [System.IO.File]::AppendAllText($log1, ('{"E":"AutoFogOrderSend","1":"' + "$($ord.Id)|$($bp1.RunToken)|1|$planUnits|0|0|0" + '","2":"' + "$planUnits|0|0|0" + '","3":"100001|998877|0|0|0|0|DONE"}' + "`n"), $utf8NoBom)
            [System.IO.File]::AppendAllText($log1, ('{"E":"AutoFogOrderStat","1":"' + "$($ord.Id)|$($bp1.RunToken)|DONE" + '","2":"' + "$planUnits|0|0|0" + '","3":"100001|998877|0|0|0|0|"}' + "`n"), $utf8NoBom)

            [void](Invoke-OrderDeliveryLogPollStep)
            $bp1.State | Should Be "DONE"
            # TargetFood > DeliveredFood by large margin -> order MUST stay ACTIVE (ineligible for DONE)!
            $ord.Status | Should Be "ACTIVE"
            $ord.CompletedAt | Should Be ""
        }

        It "Parses AutoFogOrderSend/Stat idempotently, ignores stale RunTokens, cleans Box flags on DONE, and completes order when all Boxes & Targets meet" {
            Mock Start-SelectedBoxesStaggered {}
            Mock Get-RunningAccountProcesses {
                return @{
                    "Acc_1" = @{ PID = 4001; Handle = [IntPtr]::Zero }
                    "Acc_2" = @{ PID = 4002; Handle = [IntPtr]::Zero }
                }
            }

            $ord = @{
                Id                = "ORD-20261216-901"
                CreatedAt         = "2026-12-16 10:00:00"
                Customer          = "TargetCust"
                Server            = "4134"
                CoordX            = "716"
                CoordY            = "1089"
                RecipientPlayerId = 0L
                TaxPct            = 10.0
                ReserveM          = 1.0
                TargetFood        = 20.0
                TargetWood        = 10.0
                TargetStone       = 0.0
                TargetGold        = 0.0
                NetFood           = 18.0
                NetWood           = 9.0
                NetStone          = 0.0
                NetGold           = 0.0
                DeliveredFood     = 0.0
                DeliveredWood     = 0.0
                DeliveredStone    = 0.0
                DeliveredGold     = 0.0
                Boxes             = @("Acc_1", "Acc_2")
                PerBoxDetails     = @(
                    (New-OrderPerBoxDetailSkeleton -BoxName "Acc_1" -RoleId "100001" -Server "4134" -TaxPct 8.0 -PlanFood 10.0 -PlanWood 5.0 -State "INIT"),
                    (New-OrderPerBoxDetailSkeleton -BoxName "Acc_2" -RoleId "100002" -Server "4134" -TaxPct 14.0 -PlanFood 10.0 -PlanWood 5.0 -State "INIT")
                )
                Status            = "PENDING"
            }

            (Start-RssOrderExecution -Order $ord -AutoConfirm) | Should Be $true
            $bp1 = @($ord.PerBoxDetails | Where-Object { $_.Box -eq "Acc_1" })[0]
            $bp2 = @($ord.PerBoxDetails | Where-Object { $_.Box -eq "Acc_2" })[0]

            $script:HistRefreshHits = 0
            $script:OrderHistoryRefreshCallback = { $script:HistRefreshHits++ }

            $log1 = Join-Path $AccountsRoot "Acc_1\save\log.txt"
            $log2 = Join-Path $AccountsRoot "Acc_2\save\log.txt"

            # Stale RunToken MUST be ignored!
            [System.IO.File]::AppendAllText($log1, ('{"E":"AutoFogOrderSend","1":"' + "$($ord.Id)|STALE_TOKEN_OLD|1|9000000|0|0|0" + '","2":"9000000|0|0|0","3":"100001|111111|1000000|5000000|0|0|DISPATCHING"}' + "`n"), $utf8NoBom)
            [void](Invoke-OrderDeliveryLogPollStep)
            $ord.DeliveredFood | Should Be 0.0
            $ord.RecipientPlayerId | Should Be 0L

            # Valid partial delivery from Acc_1
            [System.IO.File]::AppendAllText($log1, ('{"E":"AutoFogOrderSend","1":"' + "$($ord.Id)|$($bp1.RunToken)|1|4000000|2000000|0|0" + '","2":"4000000|2000000|0|0","3":"100001|44556677|6000000|3000000|0|0|DISPATCHING"}' + "`n"), $utf8NoBom)
            [void](Invoke-OrderDeliveryLogPollStep)
            $ord.RecipientPlayerId | Should Be 44556677L
            $bp1.DeliveredFood | Should Be 4.0
            $bp1.DeliveredWood | Should Be 2.0
            $bp1.State | Should Be "DISPATCHING"
            $ord.DeliveredFood | Should Be 4.0
            $ord.DeliveredWood | Should Be 2.0
            ($script:HistRefreshHits -ge 1) | Should Be $true

            # Idempotency: re-polling with no new lines or duplicate cumulative sent never double-counts
            [void](Invoke-OrderDeliveryLogPollStep)
            [System.IO.File]::AppendAllText($log1, ('{"E":"AutoFogOrderStat","1":"' + "$($ord.Id)|$($bp1.RunToken)|DISPATCHING" + '","2":"4000000|2000000|0|0","3":"100001|44556677|6000000|3000000|0|0|"}' + "`n"), $utf8NoBom)
            [void](Invoke-OrderDeliveryLogPollStep)
            $bp1.DeliveredFood | Should Be 4.0
            $ord.DeliveredFood | Should Be 4.0

            # Acc_1 completes its quota -> Acc_1 autoorder.on deleted, Acc_2 stays active
            [System.IO.File]::AppendAllText($log1, ('{"E":"AutoFogOrderSend","1":"' + "$($ord.Id)|$($bp1.RunToken)|2|6000000|3000000|0|0" + '","2":"10000000|5000000|0|0","3":"100001|44556677|0|0|0|0|DONE"}' + "`n"), $utf8NoBom)
            [void](Invoke-OrderDeliveryLogPollStep)
            $bp1.State | Should Be "DONE"
            (Test-Path -LiteralPath (Join-Path $AccountsRoot "Acc_1\save\autoorder.on")) | Should Be $false
            (Test-Path -LiteralPath (Join-Path $AccountsRoot "Acc_2\save\autoorder.on")) | Should Be $true
            $ord.Status | Should Be "ACTIVE"

            # Acc_2 completes its quota -> entire order transitions to DONE with CompletedAt
            [System.IO.File]::AppendAllText($log2, ('{"E":"AutoFogOrderSend","1":"' + "$($ord.Id)|$($bp2.RunToken)|1|10000000|5000000|0|0" + '","2":"10000000|5000000|0|0","3":"100002|44556677|0|0|0|0|DONE"}' + "`n"), $utf8NoBom)
            [System.IO.File]::AppendAllText($log2, ('{"E":"AutoFogOrderStat","1":"' + "$($ord.Id)|$($bp2.RunToken)|DONE" + '","2":"10000000|5000000|0|0","3":"100002|44556677|0|0|0|0|"}' + "`n"), $utf8NoBom)
            [void](Invoke-OrderDeliveryLogPollStep)

            $bp2.State | Should Be "DONE"
            $ord.Status | Should Be "DONE"
            $ord.DeliveredFood | Should Be 20.0
            $ord.DeliveredWood | Should Be 10.0
            ([string]::IsNullOrWhiteSpace($ord.CompletedAt)) | Should Be $false
            (Test-Path -LiteralPath (Join-Path $AccountsRoot "Acc_2\save\autoorder.on")) | Should Be $false
        }

        It "Protects active order Boxes in Sync-BoxAllAutomationFlags, Test-BoxSessionTasksDone, and Start-Orchestrator" {
            Mock Start-SelectedBoxesStaggered {}
            Mock Get-RunningAccountProcesses {
                return @{
                    "Acc_1" = @{ PID = 4001; Handle = [IntPtr]::Zero }
                    "Acc_3" = @{ PID = 4003; Handle = [IntPtr]::Zero }
                }
            }
            $script:StoppedBoxesByOrch = New-Object System.Collections.ArrayList
            Mock Stop-SingleAccountBox {
                param($accName, $keepAutoFlags)
                [void]$script:StoppedBoxesByOrch.Add($accName)
            }

            $ord = @{
                Id = "ORD-20261216-902"; Customer = "CustProtect"; Server = "4134"; CoordX = "700"; CoordY = "700"
                TargetFood = 10.0; TargetWood = 0.0; TargetStone = 0.0; TargetGold = 0.0
                NetFood = 9.2; NetWood = 0.0; NetStone = 0.0; NetGold = 0.0
                DeliveredFood = 0.0; DeliveredWood = 0.0; DeliveredStone = 0.0; DeliveredGold = 0.0
                Boxes = @("Acc_1"); Status = "PENDING"
            }
            (Start-RssOrderExecution -Order $ord -AutoConfirm) | Should Be $true

            # Sync-BoxAllAutomationFlags must preserve Acc_1's autoorder.on and clean any stray autoorder.on on Acc_3
            [System.IO.File]::WriteAllText((Join-Path $AccountsRoot "Acc_3\save\autoorder.on"), "1", [System.Text.Encoding]::ASCII)
            Sync-BoxAllAutomationFlags "Acc_1"
            Sync-BoxAllAutomationFlags "Acc_3"
            (Test-Path -LiteralPath (Join-Path $AccountsRoot "Acc_1\save\autoorder.on")) | Should Be $true
            (Test-Path -LiteralPath (Join-Path $AccountsRoot "Acc_1\save\autoorder_cfg.txt")) | Should Be $true
            (Test-Path -LiteralPath (Join-Path $AccountsRoot "Acc_3\save\autoorder.on")) | Should Be $false

            # Test-BoxSessionTasksDone must return Done=$false for active order Box even when no other bots are checked
            $telDummy = @{ EnteredGame = $true; HasAutoFogRss = $true; AccName = "Acc_1" }
            $taskRes = Test-BoxSessionTasksDone -tel $telDummy -inGameSec 120 -wantFog $false -wantFarm $false -holdModeSec 0 -accName "Acc_1"
            $taskRes.Done | Should Be $false
            $taskRes.Reason | Should Match "ORD-20261216-902"

            # Start-Orchestrator queued for Acc_2 must NOT stop running Acc_1 (active order), while stopping idle Acc_3
            $dgvBox.Rows.Clear()
            $rIdx = $dgvBox.Rows.Add("Acc_2", "Gov_2", "100", "CH25", "10M", "OK")
            $dgvBox.ClearSelection()
            $dgvBox.Rows[$rIdx].Selected = $true
            $numBatchSize.Value = 1
            Start-Orchestrator 0
            try {
                ($script:StoppedBoxesByOrch -contains "Acc_1") | Should Be $false
                ($script:StoppedBoxesByOrch -contains "Acc_3") | Should Be $true
            } finally {
                Stop-Orchestrator $true
            }
        }

        It "Reassigns overlapping Boxes (REASSIGNED) when starting Order B, and cancels single-box Order A if no active Boxes remain" {
            Mock Start-SelectedBoxesStaggered {}
            Mock Get-RunningAccountProcesses { return @{} }

            # Case 1: Order A has Acc_1 & Acc_2; Order B steals Acc_1 -> Order A keeps Acc_2 ACTIVE, marks Acc_1 REASSIGNED
            $ordA = @{
                Id = "ORD-20261216-903"; Customer = "CustA"; Server = "4134"; CoordX = "710"; CoordY = "710"
                TargetFood = 20.0; TargetWood = 0.0; TargetStone = 0.0; TargetGold = 0.0
                NetFood = 18.0; NetWood = 0.0; NetStone = 0.0; NetGold = 0.0
                DeliveredFood = 0.0; DeliveredWood = 0.0; DeliveredStone = 0.0; DeliveredGold = 0.0
                Boxes = @("Acc_1", "Acc_2")
                PerBoxDetails = @(
                    (New-OrderPerBoxDetailSkeleton -BoxName "Acc_1" -RoleId "100001" -Server "4134" -PlanFood 10.0 -State "INIT"),
                    (New-OrderPerBoxDetailSkeleton -BoxName "Acc_2" -RoleId "100002" -Server "4134" -PlanFood 10.0 -State "INIT")
                )
                Status = "PENDING"
            }
            (Start-RssOrderExecution -Order $ordA -AutoConfirm) | Should Be $true
            $bpA1 = @($ordA.PerBoxDetails | Where-Object { $_.Box -eq "Acc_1" })[0]
            [System.IO.File]::AppendAllText((Join-Path $AccountsRoot "Acc_1\save\log.txt"), ('{"E":"AutoFogOrderSend","1":"' + "$($ordA.Id)|$($bpA1.RunToken)|1|3000000|0|0|0" + '","2":"3000000|0|0|0","3":"100001|555|7000000|0|0|0|DISPATCHING"}' + "`n"), $utf8NoBom)

            $ordB = @{
                Id = "ORD-20261216-904"; Customer = "CustB"; Server = "4134"; CoordX = "720"; CoordY = "720"
                TargetFood = 8.0; TargetWood = 0.0; TargetStone = 0.0; TargetGold = 0.0
                NetFood = 7.36; NetWood = 0.0; NetStone = 0.0; NetGold = 0.0
                DeliveredFood = 0.0; DeliveredWood = 0.0; DeliveredStone = 0.0; DeliveredGold = 0.0
                Boxes = @("Acc_1"); Status = "PENDING"
            }
            (Start-RssOrderExecution -Order $ordB -AutoConfirm) | Should Be $true

            $bpA1After = @($ordA.PerBoxDetails | Where-Object { $_.Box -eq "Acc_1" })[0]
            $bpA1After.State | Should Be "REASSIGNED"
            $bpA1After.DeliveredFood | Should Be 3.0
            $ordA.Status | Should Be "ACTIVE"
            $cfgAcc1 = [System.IO.File]::ReadAllText((Join-Path $AccountsRoot "Acc_1\save\autoorder_cfg.txt"), $utf8NoBom)
            $cfgAcc1 | Should Match "ORDER_ID=ORD-20261216-904"

            # Case 2: Order C steals Acc_2 from Order A -> Order A now has 0 active boxes -> Order A becomes CANCELLED
            $ordC = @{
                Id = "ORD-20261216-905"; Customer = "CustC"; Server = "4134"; CoordX = "730"; CoordY = "730"
                TargetFood = 8.0; TargetWood = 0.0; TargetStone = 0.0; TargetGold = 0.0
                NetFood = 7.36; NetWood = 0.0; NetStone = 0.0; NetGold = 0.0
                DeliveredFood = 0.0; DeliveredWood = 0.0; DeliveredStone = 0.0; DeliveredGold = 0.0
                Boxes = @("Acc_2"); Status = "PENDING"
            }
            (Start-RssOrderExecution -Order $ordC -AutoConfirm) | Should Be $true
            $ordA.Status | Should Be "CANCELLED"
            ([string]::IsNullOrWhiteSpace($ordA.CancelledAt)) | Should Be $false
        }

        It "Preserves delivered RSS and cleans removed Box autoorder flags when editing an ACTIVE order to change Boxes" {
            Mock Start-SelectedBoxesStaggered {}
            Mock Get-RunningAccountProcesses {
                return @{
                    "Acc_1" = @{ PID = 4001; Handle = [IntPtr]::Zero }
                    "Acc_2" = @{ PID = 4002; Handle = [IntPtr]::Zero }
                }
            }

            # Start ACTIVE order on Acc_1 with 10M NetFood (~10.87M gross at 8% tax)
            $createOk = Invoke-OrdModalAction -OpenDialog {
                Show-CreateOrderDialog -ExplicitBoxes @("Acc_1")
            } -OnDialogOpen {
                param($dlg)
                $ctx = $script:OrdDlgCtx
                $ctx.TbCoordX.Text = "715"
                $ctx.TbCoordY.Text = "1085"
                $ctx.TbCust.Text = "BuyerEditBox"
                $ctx.RssInputs["food"].Value = 10.0
                $ctx.BtnExecuteOrder.PerformClick()
            }
            $createOk | Should Be $true
            $ord = $script:RssOrdersList[0]
            $ord.Status | Should Be "ACTIVE"
            $bp1 = @($ord.PerBoxDetails | Where-Object { $_.Box -eq "Acc_1" })[0]
            (Test-Path -LiteralPath (Join-Path $AccountsRoot "Acc_1\save\autoorder.on")) | Should Be $true
            (Test-Path -LiteralPath (Join-Path $AccountsRoot "Acc_1\save\autoorder_cfg.txt")) | Should Be $true

            # Simulate Acc_1 delivering 3.0M food before order is edited to switch to Acc_2
            $log1 = Join-Path $AccountsRoot "Acc_1\save\log.txt"
            [System.IO.File]::AppendAllText($log1, ('{"E":"AutoFogOrderSend","1":"' + "$($ord.Id)|$($bp1.RunToken)|1|3000000|0|0|0" + '","2":"3000000|0|0|0","3":"100001|555|7870000|0|0|0|DISPATCHING"}' + "`n"), $utf8NoBom)
            [void](Invoke-OrderDeliveryLogPollStep)
            $bp1.DeliveredFood | Should Be 3.0
            ([double]$ord.DeliveredFood -ge 3.0) | Should Be $true

            # Edit ACTIVE order via Show-CreateOrderDialog changing Boxes from Acc_1 to Acc_2 and click Thuc Hien
            $editOk = Invoke-OrdModalAction -OpenDialog {
                Show-CreateOrderDialog -EditOrder $ord -ExplicitBoxes @("Acc_2")
            } -OnDialogOpen {
                param($dlg)
                $ctx = $script:OrdDlgCtx
                $ctx.BtnExecuteOrder.PerformClick()
            }
            $editOk | Should Be $true
            $ordAfter = @($script:RssOrdersList | Where-Object { $_.Id -eq $ord.Id })[0]
            $ordAfter.Status | Should Be "ACTIVE"

            # Removed Box Acc_1 must have its autoorder IPC flags cleaned; Acc_2 must be active
            (Test-Path -LiteralPath (Join-Path $AccountsRoot "Acc_1\save\autoorder.on")) | Should Be $false
            (Test-Path -LiteralPath (Join-Path $AccountsRoot "Acc_1\save\autoorder_cfg.txt")) | Should Be $false
            (Test-Path -LiteralPath (Join-Path $AccountsRoot "Acc_2\save\autoorder.on")) | Should Be $true
            (Test-Path -LiteralPath (Join-Path $AccountsRoot "Acc_2\save\autoorder_cfg.txt")) | Should Be $true

            # Acc_1 DeliveredFood=3.0 must be preserved in PerBoxDetails with non-active state and order DeliveredFood >= 3.0
            $bp1After = @($ordAfter.PerBoxDetails | Where-Object { $_.Box -eq "Acc_1" })[0]
            $bp1After | Should Not Be $null
            $bp1After.State | Should Match "^(REASSIGNED|CANCELLED)$"
            ([double]$bp1After.DeliveredFood) | Should Be 3.0
            ([double]$ordAfter.DeliveredFood -ge 3.0) | Should Be $true
        }
    }

    Describe "R3: Order Cancellation (Huy Don) in Create Order & History" {
        BeforeEach {
            Reset-OrderDeliveryTestState
        }

        It "Saves new draft as CANCELLED when clicking Huy Don in Create Order dialog" {
            Mock Get-RunningAccountProcesses { return @{} }

            $dlgRes = Invoke-OrdModalAction -OpenDialog {
                Show-CreateOrderDialog -ExplicitBoxes @("Acc_1")
            } -OnDialogOpen {
                param($dlg)
                $ctx = $script:OrdDlgCtx
                $ctx.TbCoordX.Text = "650"
                $ctx.TbCoordY.Text = "750"
                $ctx.TbCust.Text = "DraftCancelBuyer"
                $ctx.RssInputs["wood"].Value = 5.0
                $ctx.BtnCancelOrder.PerformClick()
            }

            $dlgRes | Should Be $false
            $script:RssOrdersList.Count | Should Be 1
            $canc = $script:RssOrdersList[0]
            $canc.Status | Should Be "CANCELLED"
            $canc.Customer | Should Be "DraftCancelBuyer"
            $canc.DeliveredWood | Should Be 0.0
            ([string]::IsNullOrWhiteSpace($canc.CancelledAt)) | Should Be $false
            ([string]::IsNullOrWhiteSpace($canc.UpdatedAt))   | Should Be $false
            $canc.PerBoxDetails[0].State | Should Be "CANCELLED"
            (Test-Path -LiteralPath $script:RssOrdersFile) | Should Be $true
        }

        It "Drains unread logs, stops only that order's Boxes, preserves delivered RSS, and marks CANCELLED via History Huy Don" {
            Mock Start-SelectedBoxesStaggered {}
            Mock Get-RunningAccountProcesses { return @{} }

            $ord = @{
                Id = "ORD-20261216-906"; Customer = "ActiveCancelBuyer"; Server = "4134"; CoordX = "716"; CoordY = "1089"
                TargetFood = 20.0; TargetWood = 0.0; TargetStone = 0.0; TargetGold = 0.0
                NetFood = 18.0; NetWood = 0.0; NetStone = 0.0; NetGold = 0.0
                DeliveredFood = 0.0; DeliveredWood = 0.0; DeliveredStone = 0.0; DeliveredGold = 0.0
                Boxes = @("Acc_1", "Acc_2")
                PerBoxDetails = @(
                    (New-OrderPerBoxDetailSkeleton -BoxName "Acc_1" -RoleId "100001" -Server "4134" -PlanFood 10.0 -State "INIT"),
                    (New-OrderPerBoxDetailSkeleton -BoxName "Acc_2" -RoleId "100002" -Server "4134" -PlanFood 10.0 -State "INIT")
                )
                Status = "PENDING"
            }
            (Start-RssOrderExecution -Order $ord -AutoConfirm) | Should Be $true
            $bp1 = @($ord.PerBoxDetails | Where-Object { $_.Box -eq "Acc_1" })[0]
            $bp2 = @($ord.PerBoxDetails | Where-Object { $_.Box -eq "Acc_2" })[0]

            # Unrelated Acc_3 has its own flags that MUST remain untouched!
            [System.IO.File]::WriteAllText((Join-Path $AccountsRoot "Acc_3\save\autoorder.on"), "1", [System.Text.Encoding]::ASCII)
            [System.IO.File]::WriteAllText((Join-Path $AccountsRoot "Acc_3\save\autofarm.on"), "1", [System.Text.Encoding]::ASCII)

            # Append unread AutoFogOrderSend right before cancelling via History UI button
            [System.IO.File]::AppendAllText((Join-Path $AccountsRoot "Acc_1\save\log.txt"), ('{"E":"AutoFogOrderSend","1":"' + "$($ord.Id)|$($bp1.RunToken)|1|6500000|0|0|0" + '","2":"6500000|0|0|0","3":"100001|778899|3500000|0|0|0|DISPATCHING"}' + "`n"), $utf8NoBom)
            [System.IO.File]::AppendAllText((Join-Path $AccountsRoot "Acc_2\save\log.txt"), ('{"E":"AutoFogOrderSend","1":"' + "$($ord.Id)|$($bp2.RunToken)|1|2250000|0|0|0" + '","2":"2250000|0|0|0","3":"100002|778899|7750000|0|0|0|DISPATCHING"}' + "`n"), $utf8NoBom)

            [void](Invoke-OrdModalAction -OpenDialog {
                Show-OrderHistoryDialog
            } -OnDialogOpen {
                param($histDlg)
                $allCtrls = Find-OrdControlsRecursive $histDlg
                $btnCanc = $allCtrls | Where-Object { $_ -is [System.Windows.Forms.Button] -and $_.Text -eq (U "H\u1ee7y \u0110\u01a1n") } | Select-Object -First 1
                if ($null -eq $btnCanc) { throw "History Huy Don button not found" }
                $btnCanc.PerformClick()
                $histDlg.Close()
            })

            $ordAfterCanc = @($script:RssOrdersList | Where-Object { $_.Id -eq "ORD-20261216-906" })[0]
            $ordAfterCanc | Should Not BeNullOrEmpty
            $ordAfterCanc.Status | Should Be "CANCELLED"
            ([string]::IsNullOrWhiteSpace($ordAfterCanc.CancelledAt)) | Should Be $false
            $bp1After = @($ordAfterCanc.PerBoxDetails | Where-Object { $_.Box -eq "Acc_1" })[0]
            $bp2After = @($ordAfterCanc.PerBoxDetails | Where-Object { $_.Box -eq "Acc_2" })[0]
            $bp1After.DeliveredFood | Should Be 6.5
            $bp2After.DeliveredFood | Should Be 2.25
            $ordAfterCanc.DeliveredFood | Should Be 8.75
            $bp1After.State | Should Be "CANCELLED"
            $bp2After.State | Should Be "CANCELLED"

            (Test-Path -LiteralPath (Join-Path $AccountsRoot "Acc_1\save\autoorder.on")) | Should Be $false
            (Test-Path -LiteralPath (Join-Path $AccountsRoot "Acc_1\save\autoorder_cfg.txt")) | Should Be $false
            (Test-Path -LiteralPath (Join-Path $AccountsRoot "Acc_2\save\autoorder.on")) | Should Be $false
            (Test-Path -LiteralPath (Join-Path $AccountsRoot "Acc_3\save\autoorder.on")) | Should Be $true
            (Test-Path -LiteralPath (Join-Path $AccountsRoot "Acc_3\save\autofarm.on")) | Should Be $true

            # Verify persisted on disk
            $script:RssOrdersList.Clear()
            Load-RssOrdersFromDisk
            $reloaded = $script:RssOrdersList[0]
            $reloaded.Status | Should Be "CANCELLED"
            $reloaded.DeliveredFood | Should Be 8.75
            $reloaded.RecipientPlayerId | Should Be 778899L
        }
    }

    Describe "R4: Legacy Schema Compatibility, Persistence (-Depth 8 UTF-8 No BOM), History UI, Resume & CSV" {
        BeforeEach {
            Reset-OrderDeliveryTestState
        }

        It "Loads legacy ORD-20261216-001 without errors and saves -Depth 8 UTF-8 without BOM" {
            $legacyJson = '[{"Id":"ORD-20261216-001","CreatedAt":"2026-12-16 09:04:31","CompletedAt":"","Customer":"[Frienhoin] GovLegacy","Server":"4134","CoordX":"716","CoordY":"1089","TaxPct":20,"ReserveM":1,"TargetFood":1.25,"TargetWood":0,"TargetStone":0,"TargetGold":0,"NetFood":1,"NetWood":0,"NetStone":0,"NetGold":0,"DeliveredFood":0,"DeliveredWood":0,"DeliveredStone":0,"DeliveredGold":0,"Boxes":["Acc_3"],"Note":"test","Status":"CANCELLED"}]'
            [System.IO.File]::WriteAllText($script:RssOrdersFile, $legacyJson, $utf8NoBom)

            Load-RssOrdersFromDisk
            $script:RssOrdersList.Count | Should Be 1
            $leg = $script:RssOrdersList[0]
            $leg.Id | Should Be "ORD-20261216-001"
            $leg.StartedAt | Should Be ""
            $leg.UpdatedAt | Should Be ""
            $leg.CancelledAt | Should Be ""
            $leg.RecipientPlayerId | Should Be 0L
            $leg.PerBoxDetails.Count | Should Be 1
            $leg.PerBoxDetails[0].Box | Should Be "Acc_3"
            $leg.PerBoxDetails[0].PlanFood | Should Be 1.25
            $leg.PerBoxDetails[0].State | Should Be "CANCELLED"

            # Add nested PerBoxDetails record and verify -Depth 8 UTF-8 no BOM round-trip
            $leg.PerBoxDetails[0].RunToken = "20261216_tok1"
            Save-RssOrdersToDisk
            $rawBytes = [System.IO.File]::ReadAllBytes($script:RssOrdersFile)
            ($rawBytes.Length -ge 3 -and $rawBytes[0] -eq 0xEF -and $rawBytes[1] -eq 0xBB -and $rawBytes[2] -eq 0xBF) | Should Be $false

            $script:RssOrdersList.Clear()
            Load-RssOrdersFromDisk
            $script:RssOrdersList[0].PerBoxDetails[0].RunToken | Should Be "20261216_tok1"
        }

        It "Displays all statuses including CANCELLED, 4 timestamps, Ordered vs Delivered, per-Box dgvBoxDetails, resumes interrupted ACTIVE order, and exports CSV" {
            Mock Start-SelectedBoxesStaggered {}
            Mock Get-RunningAccountProcesses { return @{} }

            # Interrupted ACTIVE order (cold restart wiped autoorder.on, preserving DeliveredFood = 4.0)
            $ordAct = @{
                Id = "ORD-20261216-907"; CreatedAt = "2026-12-16 08:00:00"; StartedAt = "2026-12-16 08:00:05"
                UpdatedAt = "2026-12-16 08:10:00"; CompletedAt = ""; CancelledAt = ""
                Customer = "InterruptedBuyer"; Server = "4134"; CoordX = "716"; CoordY = "1089"; RecipientPlayerId = 55443322L
                TaxPct = 8.0; ReserveM = 1.0
                TargetFood = 10.0; TargetWood = 0.0; TargetStone = 0.0; TargetGold = 0.0
                NetFood = 9.2; NetWood = 0.0; NetStone = 0.0; NetGold = 0.0
                DeliveredFood = 4.0; DeliveredWood = 0.0; DeliveredStone = 0.0; DeliveredGold = 0.0
                Boxes = @("Acc_1", "Acc_2")
                PerBoxDetails = @(
                    (New-OrderPerBoxDetailSkeleton -BoxName "Acc_1" -RoleId "100001" -Server "4134" -TaxPct 8.0 -PlanFood 6.0 -DeliveredFood 4.0 -State "DISPATCHING" -UpdatedAt "2026-12-16 08:10:00"),
                    (New-OrderPerBoxDetailSkeleton -BoxName "Acc_2" -RoleId "100002" -Server "4134" -TaxPct 14.0 -PlanFood 4.0 -DeliveredFood 0.0 -State "INIT" -UpdatedAt "2026-12-16 08:00:05")
                )
                Note = "resume test"; Status = "ACTIVE"
            }
            $ordCanc = @{
                Id = "ORD-20261216-908"; CreatedAt = "2026-12-16 07:00:00"; StartedAt = "2026-12-16 07:01:00"
                UpdatedAt = "2026-12-16 07:05:00"; CompletedAt = ""; CancelledAt = "2026-12-16 07:05:00"
                Customer = "CancelledBuyer"; Server = "4134"; CoordX = "500"; CoordY = "600"; RecipientPlayerId = 11223344L
                TaxPct = 8.0; ReserveM = 1.0
                TargetFood = 10.0; TargetWood = 5.0; TargetStone = 2.0; TargetGold = 1.0
                NetFood = 9.2; NetWood = 4.6; NetStone = 1.84; NetGold = 0.92
                DeliveredFood = 3.5; DeliveredWood = 1.0; DeliveredStone = 0.0; DeliveredGold = 0.0
                Boxes = @("Acc_3")
                PerBoxDetails = @(
                    (New-OrderPerBoxDetailSkeleton -BoxName "Acc_3" -RoleId "100003" -Server "4134" -TaxPct 8.0 -PlanFood 10.0 -PlanWood 5.0 -PlanStone 2.0 -PlanGold 1.0 -DeliveredFood 3.5 -DeliveredWood 1.0 -State "CANCELLED" -UpdatedAt "2026-12-16 07:05:00")
                )
                Note = ""; Status = "CANCELLED"
            }
            [void]$script:RssOrdersList.Add($ordAct)
            [void]$script:RssOrdersList.Add($ordCanc)
            Save-RssOrdersToDisk

            $histCheck = @{}
            $csvTempPath = Join-Path $script:TestTempRoot "exported_orders.csv"
            $uiThreadIdR4 = [OrdTestUiDriver]::GetCurrentThreadId()

            [void](Invoke-OrdModalAction -OpenDialog {
                Show-OrderHistoryDialog
            } -OnDialogOpen {
                param($histDlg)
                Assert-OrdDialogLayoutWithinBounds $histDlg
                Assert-OrdDialogNoSiblingOverlaps $histDlg

                $allCtrls = Find-OrdControlsRecursive $histDlg
                $dgvs = @($allCtrls | Where-Object { $_ -is [System.Windows.Forms.DataGridView] })
                $dgvOrd = $dgvs | Where-Object { $_.Columns.Contains("OrdId") } | Select-Object -First 1
                $dgvBox = $dgvs | Where-Object { $_.Columns.Contains("Box") -and $_.Columns.Contains("State") } | Select-Object -First 1

                $histCheck.OrderRowsCount = $dgvOrd.Rows.Count
                $ordIds = @()
                foreach ($r in $dgvOrd.Rows) { $ordIds += [string]$r.Cells["OrdId"].Value }
                $histCheck.HasActiveRow = ($ordIds -contains "ORD-20261216-907")
                $histCheck.HasCancelRow = ($ordIds -contains "ORD-20261216-908")

                # Select CANCELLED order and inspect 4 timestamps, PlayerId, Ordered vs Delivered, and per-Box rows
                for ($ri = 0; $ri -lt $dgvOrd.Rows.Count; $ri++) {
                    if ([string]$dgvOrd.Rows[$ri].Cells["OrdId"].Value -eq "ORD-20261216-908") {
                        $dgvOrd.ClearSelection()
                        $dgvOrd.Rows[$ri].Selected = $true
                        break
                    }
                }
                $lblTexts = @($allCtrls | Where-Object { $_ -is [System.Windows.Forms.Label] } | ForEach-Object { [string]$_.Text })
                $joinedLbls = $lblTexts -join "`n"
                $histCheck.ShowsPlayerId  = ($joinedLbls -match "11223344")
                $histCheck.ShowsCreatedAt = ($joinedLbls -match "2026-12-16 07:00:00")
                $histCheck.ShowsStartedAt = ($joinedLbls -match "2026-12-16 07:01:00")
                $histCheck.ShowsCancelAt  = ($joinedLbls -match "2026-12-16 07:05:00")
                $histCheck.ShowsDelivFood = ($joinedLbls -match "3\.5M")
                $histCheck.BoxDetRowsCanc = $dgvBox.Rows.Count
                $histCheck.BoxDetCellFood = [string]$dgvBox.Rows[0].Cells["Food"].Value

                # Select interrupted ACTIVE order and click Thuc Hien to resume
                for ($ri = 0; $ri -lt $dgvOrd.Rows.Count; $ri++) {
                    if ([string]$dgvOrd.Rows[$ri].Cells["OrdId"].Value -eq "ORD-20261216-907") {
                        $dgvOrd.ClearSelection()
                        $dgvOrd.Rows[$ri].Selected = $true
                        break
                    }
                }
                $btnExecHist = $allCtrls | Where-Object { $_ -is [System.Windows.Forms.Button] -and $_.Text -eq (U "Th\u1ef1c Hi\u1ec7n") } | Select-Object -First 1
                $btnExecHist.PerformClick()

                # Verify Xuat CSV button exists and is enabled (actual CSV export tested via Export-RssOrdersToCsv below)
                $btnExpCsv = $allCtrls | Where-Object { $_ -is [System.Windows.Forms.Button] -and $_.Text -eq (U "Xu\u1ea5t CSV") } | Select-Object -First 1
                $histCheck.ExpCsvEnabled = ($null -ne $btnExpCsv -and $btnExpCsv.Enabled)
                $histDlg.Close()
            })

            $histCheck.ExpCsvEnabled | Should Be $true
            $histCheck.OrderRowsCount | Should Be 2
            $histCheck.HasActiveRow | Should Be $true
            $histCheck.HasCancelRow | Should Be $true
            $histCheck.ShowsPlayerId | Should Be $true
            $histCheck.ShowsCreatedAt | Should Be $true
            $histCheck.ShowsStartedAt | Should Be $true
            $histCheck.ShowsCancelAt | Should Be $true
            $histCheck.ShowsDelivFood | Should Be $true
            $histCheck.BoxDetRowsCanc | Should Be 1
            $histCheck.BoxDetCellFood | Should Match "3\.5M / 10M"

            # Verify interrupted ACTIVE order resumed with RunBaseFood=4.0 and remaining FOOD=2000000 (6.0 - 4.0)
            $ordActAfter = @($script:RssOrdersList | Where-Object { $_.Id -eq "ORD-20261216-907" })[0]
            $bp1Resumed = @($ordActAfter.PerBoxDetails | Where-Object { $_.Box -eq "Acc_1" })[0]
            $bp1Resumed.DeliveredFood | Should Be 4.0
            $bp1Resumed.RunBaseFood   | Should Be 4.0
            (Test-Path -LiteralPath (Join-Path $AccountsRoot "Acc_1\save\autoorder.on")) | Should Be $true
            $cfg1Resumed = [System.IO.File]::ReadAllText((Join-Path $AccountsRoot "Acc_1\save\autoorder_cfg.txt"), $utf8NoBom)
            $cfg1Resumed | Should Match "FOOD=2000000"

            # Verify CSV export directly via Export-RssOrdersToCsv
            $csvOk = Export-RssOrdersToCsv -FilePath $csvTempPath
            $csvOk | Should Be $true
            (Test-Path -LiteralPath $csvTempPath) | Should Be $true
            $csvTxt = [System.IO.File]::ReadAllText($csvTempPath, [System.Text.Encoding]::UTF8)
            $csvTxt | Should Match "OrderId,CreatedAt,StartedAt,UpdatedAt,CompletedAt,CancelledAt"
            $csvTxt | Should Match "PerBoxBreakdown"
            $csvTxt | Should Match "ORD-20261216-907"
            $csvTxt | Should Match "ORD-20261216-908"
            $csvTxt | Should Match "Acc_3\[CANCELLED\]:L=3\.5/10\|G=1/5"
        }
    }

    Describe "Workspace Safety Guard: Zero Mutation of Real Zigp Runtime Files" {
        It "Leaves real Zigp\Accounts\ and Zigp\config\orders_history.json & accounts_meta.json untouched" {
            $realAccountsAfter = if (Test-Path -LiteralPath $realAccountsDir) {
                @((Get-ChildItem -LiteralPath $realAccountsDir -Directory -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Name | Sort-Object)) -join "|"
            } else { "__MISSING__" }
            $realMetaHashAfter = if (Test-Path -LiteralPath $realMetaPath) {
                (Get-FileHash -LiteralPath $realMetaPath -Algorithm SHA256).Hash
            } else { "__MISSING__" }
            $realOrdersHashAfter = if (Test-Path -LiteralPath $realOrdersPath) {
                (Get-FileHash -LiteralPath $realOrdersPath -Algorithm SHA256).Hash
            } else { "__MISSING__" }
            $realConfigCountAfter = if (Test-Path -LiteralPath $realConfigDir) {
                @(Get-ChildItem -LiteralPath $realConfigDir -File -ErrorAction SilentlyContinue).Count
            } else { -1 }

            $realAccountsAfter | Should Be $realAccountsBefore
            $realMetaHashAfter | Should Be $realMetaHashBefore
            $realOrdersHashAfter | Should Be $realOrdersHashBefore
            $realConfigCountAfter | Should Be $realConfigCountBefore
        }
    }
}
finally {
    try {
        if ("RoKAsyncEngine" -as [type]) { [RoKAsyncEngine]::StopBackgroundMonitor() }
        foreach ($tmr in @($timer, $scoutTimer, $cycleTimer, $winArrangeTimer, $uiDrainTimer)) {
            if ($null -ne $tmr) { try { $tmr.Stop() } catch {} }
        }
        if ($null -ne $form -and (-not $form.IsDisposed)) { $form.Dispose() }
    } catch {}
    $env:ZIGP_TEST_MODE = $script:PrevZigpTestMode
    $Global:ToolRoot = $script:PrevGlobalToolRoot
    Remove-OrdTestTempTreeSafely $script:TestTempRoot
}
