# ==============================================================================
# UI 05: 5-PANEL TACTICAL MAIN DASHBOARD, LIVE GRIDS & ROTATING LOGGER
# ==============================================================================
$form = New-Object System.Windows.Forms.Form
$form.Text = U "Tr\u1ee3 L\u00fd Zigp beta-0.0.1"
$form.Size = New-Object System.Drawing.Size(1352, 762)
$form.StartPosition = "CenterScreen"
$form.FormBorderStyle = "FixedSingle"
$form.MaximizeBox = $false
$form.BackColor = $BgMain
$form.ForeColor = $FgWhite
$form.Font = New-Object System.Drawing.Font("Segoe UI", 8.75)
Enable-ControlDoubleBuffer $form
if (Get-Command Register-ZigpUiControl -ErrorAction SilentlyContinue) { Register-ZigpUiControl $form }
$form.Add_HandleCreated({
        param($s, $e)
        try { [RoKMinimalUi.Theme]::EnableDarkTitleBar($s.Handle) } catch {}
    })

$iconCandidates = @(
    (Join-Path $ToolRoot "assets\app.ico"),
    (Join-Path $BaseGameDir "MASS_Data\StreamingAssets\TrayIcon\setup.ico"),
    (Join-Path $BaseGameDir "MASS_Data\StreamingAssets\TrayIcon\default.ico")
)
foreach ($icp in $iconCandidates) {
    if ($icp -and (Test-Path -LiteralPath $icp)) {
        try {
            $form.Icon = New-Object System.Drawing.Icon($icp)
            break
        } catch {}
    }
}

# --- ROW 1: REAL-TIME TELEMETRY HEADER & ACTIVE RUN MODE STATUS ---
$lblTotalChar = New-Object System.Windows.Forms.Label
$lblTotalChar.Text = U "Box: 0  \u2022  Nh\u00e2n v\u1eadt: 0  \u2022  \u0110ang m\u1edf: 0  \u2022  CPU Game: 0%  \u2022  RAM: 0 MB"
$lblTotalChar.UseMnemonic = $false
$lblTotalChar.Font = New-Object System.Drawing.Font("Segoe UI", 8.5, [System.Drawing.FontStyle]::Bold)
$lblTotalChar.ForeColor = $script:UiTextPrimary
$lblTotalChar.Location = New-Object System.Drawing.Point(10, 6)
$lblTotalChar.Size = New-Object System.Drawing.Size(546, 18)
$form.Controls.Add($lblTotalChar)

$lblCycleStatus = New-Object System.Windows.Forms.Label
$lblCycleStatus.Text = U "Tr\u1ea1ng th\u00e1i: \u0110ang ch\u1edd l\u1ec7nh"
$lblCycleStatus.UseMnemonic = $false
$lblCycleStatus.Font = New-Object System.Drawing.Font("Segoe UI", 8.25)
$lblCycleStatus.ForeColor = $script:UiTextMuted
$lblCycleStatus.Location = New-Object System.Drawing.Point(562, 6)
$lblCycleStatus.Size = New-Object System.Drawing.Size(646, 18)
$form.Controls.Add($lblCycleStatus)

$chkTopMost = New-UiToggleCard $form 1216 3 120 22 (U "Lu\u00f4n n\u1ed5i (Top)") "" $null $false
$chkTopMost.Add_CheckedChanged({ $form.TopMost = $chkTopMost.Checked })

function New-FlatButton($text, $x, $y, $w, $h, $bgColor, $fgColor) {
    $b = New-Object System.Windows.Forms.Button
    $b.Text = $text
    $b.UseMnemonic = $false
    $b.Location = New-Object System.Drawing.Point($x, $y)
    $b.Size = New-Object System.Drawing.Size($w, $h)
    $b.BackColor = $bgColor
    $b.ForeColor = $fgColor
    $b.FlatStyle = "Flat"
    $b.FlatAppearance.BorderColor = $script:UiBorder
    $b.Font = New-Object System.Drawing.Font("Segoe UI", 8.25)
    $b.Cursor = [System.Windows.Forms.Cursors]::Hand
    return $b
}

# --- ROW 2: MINIMALIST EXECUTION CONTROL & SYSTEM OPTIMIZATION BAR ---
$pnlTopBar = New-Object System.Windows.Forms.Panel
$pnlTopBar.Location = New-Object System.Drawing.Point(8, 28)
$pnlTopBar.Size = New-Object System.Drawing.Size(1328, 50)
$pnlTopBar.BackColor = $script:UiSurface
$pnlTopBar.BorderStyle = "FixedSingle"
Enable-ControlDoubleBuffer $pnlTopBar
$form.Controls.Add($pnlTopBar)

function Add-TopDivider($parent, [int]$xPos) {
    $div = New-Object System.Windows.Forms.Panel
    $div.Location = New-Object System.Drawing.Point($xPos, 8)
    $div.Size = New-Object System.Drawing.Size(1, 34)
    $div.BackColor = $script:UiBorder
    $parent.Controls.Add($div)
}

function Add-TopMiniLabel($parent, [string]$text, [int]$x, [int]$w) {
    $l = New-Object System.Windows.Forms.Label
    $l.Text = $text
    $l.UseMnemonic = $false
    $l.ForeColor = $script:UiTextMuted
    $l.Font = New-Object System.Drawing.Font("Segoe UI", 7.5)
    $l.Location = New-Object System.Drawing.Point($x, 3)
    $l.Size = New-Object System.Drawing.Size($w, 14)
    $parent.Controls.Add($l)
    return $l
}

# Zone 1: Execution Configuration (Mode + Batch Size + Duration + Window Size)
[void](Add-TopMiniLabel $pnlTopBar (U "Ch\u1ebf \u0111\u1ed9 v\u1eadn h\u00e0nh") 10 150)
$cmbRunMode = New-UiSelectBox $pnlTopBar 10 19 150 25 @(
    (U "M\u1edf l\u1ea7n l\u01b0\u1ee3t"),
    (U "M\u1edf To\u00e0n b\u1ed9"),
    (U "M\u1edf gi\u1eef")
) ([int]$script:SysOptConfig.RunModeIdx)

[void](Add-TopMiniLabel $pnlTopBar (U "S\u1ed1 Box / l\u01b0\u1ee3t") 166 96)
$initBatchSz = if ($script:SysOptConfig.BatchSize -ge 1) { [int]$script:SysOptConfig.BatchSize } else { 10 }
$numBatchSize = New-UiStepper $pnlTopBar 166 19 96 25 1 50 1 $initBatchSz ""

$uiToolTip = New-Object System.Windows.Forms.ToolTip
$uiToolTip.InitialDelay = 180
$uiToolTip.ReshowDelay = 80

[void](Add-TopMiniLabel $pnlTopBar (U "Th\u1eddi l\u01b0\u1ee3ng / NV") 268 116)
$initHoldIdx = if ($null -ne $script:SysOptConfig.HoldTimeIdx) { [Math]::Max(0, [Math]::Min(7, [int]$script:SysOptConfig.HoldTimeIdx)) } else { 0 }
$cmbHoldTime = New-UiSelectBox $pnlTopBar 268 19 116 25 @(
    (U "Xong NV t\u1ef1 t\u1eaft"),
    (U "2 ph\u00fat"),
    (U "3 ph\u00fat"),
    (U "5 ph\u00fat"),
    (U "10 ph\u00fat"),
    (U "15 ph\u00fat"),
    (U "30 ph\u00fat"),
    (U "60 ph\u00fat")
) $initHoldIdx
$uiToolTip.SetToolTip($cmbHoldTime, (U "Ch\u1ecdn [Xong NV t\u1ef1 t\u1eaft] \u0111\u1ec3 Box ho\u00e0n th\u00e0nh h\u1ebft t\u00ednh n\u0103ng \u0111\u00e3 t\u00edch th\u00ec t\u1ef1 \u0111\u00f3ng chuy\u1ec3n Box ti\u1ebfp theo, ho\u1eb7c ch\u1ecdn th\u1eddi gian c\u1ed1 \u0111\u1ecbnh (2-60 ph\u00fat)."))
$lblSmartTurnBadge = $null

[void](Add-TopMiniLabel $pnlTopBar (U "C\u1ee1 c\u1eeda s\u1ed5") 390 114)
$cmbRunCfg = New-UiSelectBox $pnlTopBar 390 19 114 25 @(
    (U "816x489 (Chu\u1ea9n)"),
    "960x540",
    "1280x720",
    (U "Gi\u1eef c\u1ee1 Game"),
    "640x360",
    "480x270"
) ([int]$script:SysOptConfig.WinSizeIdx)

$numBatchSize.Enabled = ($cmbRunMode.SelectedIndex -eq 0)
$cmbHoldTime.Enabled  = ($cmbRunMode.SelectedIndex -ne 2)

Add-TopDivider $pnlTopBar 514

# Zone 2: Control Panel (Bat Dau / Dung Don / Dung Toan Bo)
[void](Add-TopMiniLabel $pnlTopBar (U "B\u1ea3ng \u0110i\u1ec1u khi\u1ec3n") 526 240)
$btnStartBox = New-MinimalButton (U "B\u1eaft \u0110\u1ea7u (0 m\u1edf)") 526 19 136 25 $true
$btnStopSel  = New-MinimalButton (U "D\u1eebng \u0110\u01a1n")              668 19 102 25 $false
$btnStopAll  = New-MinimalButton (U "D\u1eebng To\u00e0n B\u1ed9")       776 19 118 25 $false
$pnlTopBar.Controls.AddRange(@($btnStartBox, $btnStopSel, $btnStopAll))

Add-TopDivider $pnlTopBar 904

# Zone 3: Orders & Window Management (Tao Don / Lich Su Don / Cua So)
[void](Add-TopMiniLabel $pnlTopBar (U "T\u1ed1i \u01b0u & Qu\u1ea3n l\u00fd") 916 320)
$btnCreateOrder  = New-MinimalButton (U "T\u1ea1o \u0110\u01a1n")              916  19 128 25 $false
$btnOrderHistory = New-MinimalButton (U "L\u1ecbch S\u1eed \u0110\u01a1n")     1050 19 132 25 $false
$btnArrange      = New-MinimalButton (U "C\u1eeda S\u1ed5 \u25be")             1188 19 128 25 $false
$uiToolTip.SetToolTip($btnCreateOrder, (U "Ch\u1ecdn c\u00e1c Box c\u1ea7n chuy\u1ec3n t\u00e0i nguy\u00ean \u1edf b\u1ea3ng [BOX / C\u1ea4U H\u00ccNH] r\u1ed3i \u1ea5n [T\u1ea1o \u0110\u01a1n] (t\u1ef1 \u0111\u1ed9ng ch\u1eeba Gi\u1eef l\u1ea1i m\u1ed7i Box & t\u1ef1 b\u00f9 thu\u1ebf Ch\u1ee3)"))
$pnlTopBar.Controls.AddRange(@($btnCreateOrder, $btnOrderHistory, $btnArrange))

# Backing buttons preserved for legacy/context actions (Import / Export / Refresh)
$btnImport    = New-Object System.Windows.Forms.Button
$btnExport    = New-Object System.Windows.Forms.Button
$btnRefresh   = New-Object System.Windows.Forms.Button

$ctxArrangeMenu = New-DarkContextMenu
$miArrHoriz   = $ctxArrangeMenu.Items.Add((U "X\u1ebfp Ngang (Gi\u1eef nguy\u00ean khung Game)"))
$miArrCascade = $ctxArrangeMenu.Items.Add((U "X\u1ebfp T\u1ea7ng (Gi\u1eef nguy\u00ean khung Game)"))
[void]$ctxArrangeMenu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))
$miArrAuto    = $ctxArrangeMenu.Items.Add((U "T\u1ef1 \u0111\u1ed9ng s\u1eafp x\u1ebfp khi m\u1edf Box"))
[void]$ctxArrangeMenu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))
$miSysOptDlg  = $ctxArrangeMenu.Items.Add((U "C\u00e0i \u0111\u1eb7t H\u1ea1 FPS & T\u1ed1i \u01afu M\u00e1y..."))
$miAutoUpdDlg = $ctxArrangeMenu.Items.Add((U "C\u1eadp nh\u1eadt b\u1ea3n m\u1edbi (GitHub / Online)..."))

function New-SectionPanel($title, $x, $y, $w, $h) {
    $p = New-Object System.Windows.Forms.Panel
    $p.Location = New-Object System.Drawing.Point($x, $y)
    $p.Size = New-Object System.Drawing.Size($w, $h)
    $p.BackColor = $BgPanel
    $p.BorderStyle = "FixedSingle"
    Enable-ControlDoubleBuffer $p

    $hdr = New-Object System.Windows.Forms.Label
    $hdr.Text = $title
    $hdr.UseMnemonic = $false
    $hdr.BackColor = $BgHeader
    $hdr.ForeColor = $FgBlueHeader
    $hdr.Font = New-Object System.Drawing.Font("Segoe UI", 8.75, [System.Drawing.FontStyle]::Bold)
    $hdr.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter
    $hdr.Location = New-Object System.Drawing.Point(0, 0)
    $hdr.Size = New-Object System.Drawing.Size($w, 26)
    $p.Controls.Add($hdr)
    return $p
}

# ==============================================================================
# PANEL 1 (LEFT): CHUC NANG - 5 NHOM TRUC QUAN + DARK CUSTOM SCROLLBAR (0 OVERLAP)
# ==============================================================================
$pnlFunc = New-SectionPanel (U "CH\u1ee8C N\u0102NG") 8 84 228 460
$form.Controls.Add($pnlFunc)
if ($pnlFunc.Controls.Count -gt 0) {
    $pnlFunc.Controls[0].TextAlign = [System.Drawing.ContentAlignment]::MiddleLeft
    $pnlFunc.Controls[0].Padding = New-Object System.Windows.Forms.Padding(8, 0, 0, 0)
}
$btnRushCH17 = New-Object System.Windows.Forms.Button
$btnRushCH17.Text = U "\u26a1 Rush CH17"
$btnRushCH17.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
$btnRushCH17.FlatAppearance.BorderSize = 1
$btnRushCH17.FlatAppearance.BorderColor = [System.Drawing.Color]::FromArgb(245, 158, 11)
$btnRushCH17.BackColor = [System.Drawing.Color]::FromArgb(56, 36, 10)
$btnRushCH17.ForeColor = [System.Drawing.Color]::FromArgb(253, 224, 71)
$btnRushCH17.Font = New-Object System.Drawing.Font("Segoe UI", 7.75, [System.Drawing.FontStyle]::Bold)
$btnRushCH17.Location = New-Object System.Drawing.Point(132, 3)
$btnRushCH17.Size = New-Object System.Drawing.Size(92, 20)
$btnRushCH17.Cursor = [System.Windows.Forms.Cursors]::Hand
$btnRushCH17.TabStop = $false
$pnlFunc.Controls.Add($btnRushCH17)
$btnRushCH17.BringToFront()

$pnlFuncScroll = New-Object System.Windows.Forms.Panel
$pnlFuncScroll.Location = New-Object System.Drawing.Point(2, 27)
$pnlFuncScroll.Size = New-Object System.Drawing.Size(215, 429)
$pnlFuncScroll.BackColor = $BgPanel
$pnlFuncScroll.AutoScroll = $false
Enable-ControlDoubleBuffer $pnlFuncScroll
$pnlFunc.Controls.Add($pnlFuncScroll)

$funcScrollBar = New-Object RoKMinimalUi.RoKDarkScrollBar
$funcScrollBar.Location = New-Object System.Drawing.Point(219, 29)
$funcScrollBar.Size = New-Object System.Drawing.Size(6, 425)
$funcScrollBar.BackColor = $BgPanel
$funcScrollBar.Visible = $false
$pnlFunc.Controls.Add($funcScrollBar)

$script:FuncGroupMap = @{}
$script:FuncGroupList = New-Object System.Collections.ArrayList

$script:LastFuncWheelTick = 0
function Invoke-ScrollLeftFunc([int]$deltaPixels) {
    if (-not $funcScrollBar -or $funcScrollBar.MaximumOffset -le 0) { return }
    $funcScrollBar.Value = [Math]::Max(0, [Math]::Min($funcScrollBar.MaximumOffset, $funcScrollBar.Value + $deltaPixels))
}

$script:OnFuncMouseWheel = {
    param($s, $e)
    if ($e -and $e.Delta -ne 0) {
        $nowTick = [Environment]::TickCount
        if ([Math]::Abs($nowTick - $script:LastFuncWheelTick) -lt 12) { return }
        $script:LastFuncWheelTick = $nowTick
        $step = if ($e.Delta -gt 0) { -32 } else { 32 }
        Invoke-ScrollLeftFunc $step
    }
}

$form.Add_MouseWheel({
        param($s, $e)
        if ($e -and $e.Delta -ne 0 -and $pnlFunc -and $pnlFunc.IsHandleCreated) {
            $scrRc = $pnlFunc.RectangleToScreen($pnlFunc.ClientRectangle)
            if ($scrRc.Contains([System.Windows.Forms.Cursor]::Position)) {
                & $script:OnFuncMouseWheel $s $e
            }
        }
    })
$pnlFunc.Add_MouseWheel($script:OnFuncMouseWheel)
$pnlFuncScroll.Add_MouseWheel($script:OnFuncMouseWheel)
$funcScrollBar.Add_MouseWheel($script:OnFuncMouseWheel)
$funcScrollBar.Add_ValueChanged({ Update-LeftFuncLayout })

function Invoke-ToggleFuncGroup([string]$groupKey) {
    if (-not $groupKey -or (-not $script:FuncGroupMap.ContainsKey($groupKey))) { return }
    $g = $script:FuncGroupMap[$groupKey]
    $g.Expanded = (-not [bool]$g.Expanded)
    Update-LeftFuncLayout
}

function Add-FuncGroup($parent, [string]$groupKey, [string]$title, [string]$iconKind, $accentColor) {
    $hdrPnl = New-Object System.Windows.Forms.Panel
    $hdrPnl.Size = New-Object System.Drawing.Size(211, 24)
    $hdrPnl.BackColor = [System.Drawing.Color]::FromArgb(14, 22, 36)
    $hdrPnl.Cursor = [System.Windows.Forms.Cursors]::Hand
    $hdrPnl.Tag = $groupKey
    Enable-ControlDoubleBuffer $hdrPnl

    $stripe = New-Object System.Windows.Forms.Panel
    $stripe.Location = New-Object System.Drawing.Point(0, 0)
    $stripe.Size = New-Object System.Drawing.Size(3, 24)
    $stripe.BackColor = $accentColor
    $stripe.Cursor = [System.Windows.Forms.Cursors]::Hand
    $stripe.Tag = $groupKey
    $hdrPnl.Controls.Add($stripe)

    $lblArrow = New-Object System.Windows.Forms.Label
    $lblArrow.Text = U "\u25be"
    $lblArrow.UseMnemonic = $false
    $lblArrow.Font = New-Object System.Drawing.Font("Segoe UI", 8.25, [System.Drawing.FontStyle]::Bold)
    $lblArrow.ForeColor = $accentColor
    $lblArrow.BackColor = [System.Drawing.Color]::Transparent
    $lblArrow.Location = New-Object System.Drawing.Point(6, 3)
    $lblArrow.Size = New-Object System.Drawing.Size(13, 18)
    $lblArrow.Cursor = [System.Windows.Forms.Cursors]::Hand
    $lblArrow.Tag = $groupKey
    $hdrPnl.Controls.Add($lblArrow)

    $pbIco = New-Object System.Windows.Forms.PictureBox
    $pbIco.Location = New-Object System.Drawing.Point(20, 4)
    $pbIco.Size = New-Object System.Drawing.Size(16, 16)
    $pbIco.SizeMode = [System.Windows.Forms.PictureBoxSizeMode]::Zoom
    $pbIco.BackColor = [System.Drawing.Color]::Transparent
    $pbIco.Cursor = [System.Windows.Forms.Cursors]::Hand
    $pbIco.Tag = $groupKey
    try {
        $gIco = [RoKWin32]::GetResourceIcon($iconKind, 18, $false)
        if ($gIco) { $pbIco.Image = $gIco }
    }
    catch {}
    $hdrPnl.Controls.Add($pbIco)

    $lblTitle = New-Object System.Windows.Forms.Label
    $lblTitle.Text = $title
    $lblTitle.UseMnemonic = $false
    $lblTitle.Font = New-Object System.Drawing.Font("Segoe UI", 8.25, [System.Drawing.FontStyle]::Bold)
    $lblTitle.ForeColor = $accentColor
    $lblTitle.BackColor = [System.Drawing.Color]::Transparent
    $lblTitle.Location = New-Object System.Drawing.Point(39, 4)
    $lblTitle.Size = New-Object System.Drawing.Size(132, 17)
    $lblTitle.Cursor = [System.Windows.Forms.Cursors]::Hand
    $lblTitle.Tag = $groupKey
    $hdrPnl.Controls.Add($lblTitle)

    $lblCnt = New-Object System.Windows.Forms.Label
    $lblCnt.Text = "0/0"
    $lblCnt.UseMnemonic = $false
    $lblCnt.TextAlign = [System.Drawing.ContentAlignment]::MiddleRight
    $lblCnt.Font = New-Object System.Drawing.Font("Segoe UI", 7.75, [System.Drawing.FontStyle]::Bold)
    $lblCnt.ForeColor = $FgMuted
    $lblCnt.BackColor = [System.Drawing.Color]::Transparent
    $lblCnt.Location = New-Object System.Drawing.Point(172, 4)
    $lblCnt.Size = New-Object System.Drawing.Size(34, 17)
    $lblCnt.Cursor = [System.Windows.Forms.Cursors]::Hand
    $lblCnt.Tag = $groupKey
    $hdrPnl.Controls.Add($lblCnt)

    $parent.Controls.Add($hdrPnl)
    $grpObj = @{
        Key         = $groupKey
        Title       = $title
        AccentColor = $accentColor
        Expanded    = $true
        HeaderPanel = $hdrPnl
        Stripe      = $stripe
        ArrowLabel  = $lblArrow
        TitleLabel  = $lblTitle
        CountLabel  = $lblCnt
        Items       = (New-Object System.Collections.ArrayList)
    }
    $script:FuncGroupMap[$groupKey] = $grpObj
    [void]$script:FuncGroupList.Add($grpObj)

    $onHdrMouseDown = {
        param($s, $e)
        if ($e.Button -eq [System.Windows.Forms.MouseButtons]::Left -and $s -and $s.Tag) {
            Invoke-ToggleFuncGroup ([string]$s.Tag)
        }
    }

    foreach ($ctrl in @($hdrPnl, $stripe, $lblArrow, $pbIco, $lblTitle, $lblCnt)) {
        $ctrl.Add_MouseDown($onHdrMouseDown)
        $ctrl.Add_MouseWheel($script:OnFuncMouseWheel)
    }
    return $grpObj
}

function Add-RealCheckItem($parent, [string]$groupKey, [string]$text, [bool]$defaultChecked, [bool]$withGear = $false, [string]$iconKind = "") {
    $rowPnl = New-Object System.Windows.Forms.Panel
    $rowPnl.Size = New-Object System.Drawing.Size(211, 25)
    $rowPnl.BackColor = $BgGrid
    Enable-ControlDoubleBuffer $rowPnl

    $cb = New-Object RoKMinimalUi.RoKCheckRow
    $cb.Title = $text
    $cb.CompactMode = $true
    $cb.CheckAccent = [System.Drawing.Color]::FromArgb(16, 185, 129)
    $cb.BackColor = $BgGrid
    $cb.Location = New-Object System.Drawing.Point(1, 1)
    $cb.Size = New-Object System.Drawing.Size($(if ($withGear) { 183 } else { 208 }), 23)
    if ($iconKind) {
        try { $cb.IconImage = [RoKWin32]::GetResourceIcon($iconKind, 16, $false) } catch {}
    }
    $cb.SetCheckedSilent($defaultChecked)
    $cb.Add_MouseWheel($script:OnFuncMouseWheel)
    $rowPnl.Controls.Add($cb)

    $gearBtn = $null
    if ($withGear) {
        $gearBtn = New-Object RoKMinimalUi.RoKFuncGearButton
        $gearBtn.Location = New-Object System.Drawing.Point(186, 2)
        $gearBtn.Size = New-Object System.Drawing.Size(22, 21)
        $gearBtn.BackColor = $BgGrid
        $gearBtn.Add_MouseWheel($script:OnFuncMouseWheel)
        $rowPnl.Controls.Add($gearBtn)
    }
    $rowPnl.Add_MouseWheel($script:OnFuncMouseWheel)

    $parent.Controls.Add($rowPnl)
    $itemObj = @{ CheckBox = $cb; GearButton = $gearBtn; RowPanel = $rowPnl; GroupKey = $groupKey }
    if ($script:FuncGroupMap.ContainsKey($groupKey)) {
        [void]$script:FuncGroupMap[$groupKey].Items.Add($itemObj)
    }
    return $itemObj
}

function Update-LeftFuncLayout {
    if ($script:IsUpdatingLeftFunc) { return }
    $script:IsUpdatingLeftFunc = $true
    $pnlFuncScroll.SuspendLayout()
    try {
        $viewH = [Math]::Max(50, $pnlFuncScroll.ClientSize.Height)
        $estH = 2
        foreach ($g in $script:FuncGroupList) {
            $estH += 25
            if ($g.Expanded) { $estH += ($g.Items.Count * 26) }
            $estH += 4
        }
        $needScroll = ($estH -gt $viewH)
        if ($funcScrollBar.Visible -ne $needScroll) {
            $funcScrollBar.Visible = $needScroll
        }
        $pnlFuncScroll.Width = if ($needScroll) { 215 } else { 222 }
        $funcScrollBar.ViewportHeight = $viewH
        $funcScrollBar.ContentHeight = $estH

        $scrollY = -([int]$funcScrollBar.Value)
        $availW = [Math]::Max(180, $pnlFuncScroll.ClientSize.Width - 4)
        $curY = 2
        foreach ($g in $script:FuncGroupList) {
            $g.HeaderPanel.Location = New-Object System.Drawing.Point(2, ($curY + $scrollY))
            $g.HeaderPanel.Width = $availW
            $g.CountLabel.Left = $availW - 37
            $g.TitleLabel.Width = [Math]::Max(90, $availW - 78)
            $g.ArrowLabel.Text = if ($g.Expanded) { U "\u25be" } else { U "\u25b8" }
            $curY += 25

            foreach ($it in $g.Items) {
                if ($g.Expanded) {
                    $it.RowPanel.Location = New-Object System.Drawing.Point(2, ($curY + $scrollY))
                    $it.RowPanel.Width = $availW
                    if ($it.GearButton) {
                        $it.GearButton.Left = $availW - 25
                        $it.CheckBox.Width = [Math]::Max(120, $availW - 28)
                    }
                    else {
                        $it.CheckBox.Width = [Math]::Max(140, $availW - 4)
                    }
                    if (-not $it.RowPanel.Visible) { $it.RowPanel.Visible = $true }
                    $curY += 26
                }
                else {
                    if ($it.RowPanel.Visible) { $it.RowPanel.Visible = $false }
                    $it.RowPanel.Location = New-Object System.Drawing.Point(2, -40)
                }
            }
            $curY += 4
        }
    }
    finally {
        $pnlFuncScroll.ResumeLayout($true)
        $pnlFuncScroll.Invalidate($true)
        if ($funcScrollBar.Visible) { $funcScrollBar.Invalidate() }
        $script:IsUpdatingLeftFunc = $false
    }
}

# --- NHOM 1: KHAI THAC (AUTO DI FARM + THU HOACH, AUTO CHO, AUTO SU DUNG + NHAN QUA) ---
$grpKhaiThac = Add-FuncGroup $pnlFuncScroll "KHAI_THAC" (U "1. Khai Th\u00e1c") "food" ([System.Drawing.Color]::FromArgb(52, 211, 153))
$uiToolTip.SetToolTip($grpKhaiThac.HeaderPanel, (U "Nh\u00f3m Khai Th\u00e1c: Auto \u0110i Farm (+ Thu ho\u1ea1ch), Auto Ch\u1ee3, Auto S\u1eed D\u1ee5ng (+ Nh\u1eadn qu\u00e0) (B\u1ea5m ti\u00eau \u0111\u1ec1 \u0111\u1ec3 Thu g\u1ecdn / M\u1edf r\u1ed9ng)"))

$farmRow = Add-RealCheckItem $pnlFuncScroll "KHAI_THAC" (U "Auto \u0110i Farm") $false $true "food"
$chkAutoFarm = $farmRow.CheckBox
$btnFarmGear = $farmRow.GearButton
$uiToolTip.SetToolTip($chkAutoFarm, (U "Auto \u0110i Farm & Thu Ho\u1ea1ch Ng\u1ea7m: \u01afu ti\u00ean Farm RSS Li\u00ean minh & qu\u00e9t c\u00e1c m\u1ecf L\u00faa/G\u1ed7/\u0110\u00e1/V\u00e0ng g\u1ea7n nh\u1ea5t theo Gi\u1edbi h\u1ea1n Ph\u1ea1m vi (km) & Tr\u1eef l\u01b0\u1ee3ng t\u1ed1i thi\u1ec3u + Auto Thu ho\u1ea1ch s\u1ea3n xu\u1ea5t trong Th\u00e0nh ng\u1ea7m 100% (0 Gem)"))

$marketRow = Add-RealCheckItem $pnlFuncScroll "KHAI_THAC" (U "Auto Ch\u1ee3") $false $true "market"
$chkAutoMarket = $marketRow.CheckBox
$btnMarketGear = $marketRow.GearButton
$uiToolTip.SetToolTip($chkAutoMarket, (U "Auto Ch\u1ee3 (Th\u01b0\u01a1ng Nh\u00e2n B\u00ed \u1ea8n): T\u1ef1 \u0111\u1ed9ng mua v\u1eadt ph\u1ea9m gi\u1ea3m gi\u00e1 b\u1eb1ng T\u00e0i Nguy\u00ean / Ruby theo t\u1eebng m\u1ee9c % & t\u1ef1 l\u00e0m m\u1edbi mi\u1ec5n ph\u00ed ng\u1ea7m 100%"))

$autoUseRow = Add-RealCheckItem $pnlFuncScroll "KHAI_THAC" (U "Auto S\u1eed D\u1ee5ng") $false $true "bag"
$chkAutoUse = $autoUseRow.CheckBox
$btnAutoUseGear = $autoUseRow.GearButton
$uiToolTip.SetToolTip($chkAutoUse, (U "Auto S\u1eed D\u1ee5ng & Nh\u1eadn Qu\u00e0 Mi\u1ec5n Ph\u00ed: T\u1ef1 m\u1edf H\u00f2m kho b\u00e1u, H\u00f2m Nguy\u00ean Li\u1ec7u, Ch\u00eca Kh\u00f3a B\u1ea1c/V\u00e0ng, g\u00f3i T\u00e0i nguy\u00ean, T\u0103ng c\u01b0\u1eddng thu th\u1eadp +50% (t\u1ef1 t\u00ednh gi\u1edd & t\u1ef1 d\u00f9ng l\u1ea1i khi h\u1ebft) & nh\u1eadn qu\u00e0 Nhi\u1ec7m v\u1ee5/VIP ng\u1ea7m 100% (0 t\u1ed1n Gem)"))

# --- NHOM 2: QUAN DOI (AUTO DANH QUAI, DO SUONG & DO HANG, AUTO LUYEN LINH, AUTO CHI HUY, PB CON DUONG BAO THU) ---
$grpQuanDoi = Add-FuncGroup $pnlFuncScroll "QUAN_DOI" (U "2. Qu\u00e2n \u0110\u1ed9i") "infantry" ([System.Drawing.Color]::FromArgb(56, 189, 248))
$uiToolTip.SetToolTip($grpQuanDoi.HeaderPanel, (U "Nh\u00f3m Qu\u00e2n \u0110\u1ed9i: Auto \u0110\u00e1nh Qu\u00e1i, D\u00f2 S\u01b0\u01a1ng & D\u00f2 Hang, Auto Luy\u1ec7n L\u00ednh, Auto Ch\u1ec9 Huy, PB Con \u0110\u01b0\u1eddng B\u00e1o Th\u00f9 (B\u1ea5m ti\u00eau \u0111\u1ec1 \u0111\u1ec3 Thu g\u1ecdn / M\u1edf r\u1ed9ng)"))

$barbRow = Add-RealCheckItem $pnlFuncScroll "QUAN_DOI" (U "Auto \u0110\u00e1nh Qu\u00e1i") $false $true "barbarian"
$chkAutoBarb = $barbRow.CheckBox
$btnBarbGear = $barbRow.GearButton
$uiToolTip.SetToolTip($chkAutoBarb, (U "Auto \u0110\u00e1nh Qu\u00e1i & Nh\u1eadn Qu\u00e0: T\u1ef1 \u0111\u1ed9ng \u0111i\u1ec1u l\u00ednh v\u1eeba \u0111\u1ee7 theo c\u1ea5p qu\u00e1i, s\u0103n n\u1ed1i chu\u1ed7i gi\u1ea3m AP & t\u1ef1 nh\u1eadn qu\u00e0 Qu\u00e1i / Nhi\u1ec7m v\u1ee5 / Th\u01b0 / Radar ng\u1ea7m 100% (0 Gem)"))

$scoutCaveRow = Add-RealCheckItem $pnlFuncScroll "QUAN_DOI" (U "D\u00f2 S\u01b0\u01a1ng & D\u00f2 Hang") $false $true "scout"
$chkExploreFogCave = $scoutCaveRow.CheckBox
$btnFogCaveGear = $scoutCaveRow.GearButton
$uiToolTip.SetToolTip($chkExploreFogCave, (U "D\u00f2 S\u01b0\u01a1ng & D\u00f2 Hang: T\u1ef1 \u0111\u1ed9ng \u0111i\u1ec1u l\u00ednh trinh s\u00e1t m\u1edf S\u01b0\u01a1ng m\u00f9 tr\u1ef1c ti\u1ebfp, d\u00f2 Hang b\u00ed \u1ea9n, nh\u1eadn Th\u01b0 R\u01b0\u01a1ng hang \u0111\u1ed9ng & Qu\u00e0 L\u00e0ng b\u1ed9 l\u1ea1c ng\u1ea7m 100%"))

$trainRow = Add-RealCheckItem $pnlFuncScroll "QUAN_DOI" (U "Auto Luy\u1ec7n L\u00ednh") $false $true "infantry"
$chkAutoTrain = $trainRow.CheckBox
$btnTrainGear = $trainRow.GearButton
$uiToolTip.SetToolTip($chkAutoTrain, (U "Auto Luy\u1ec7n L\u00ednh & Ch\u1eefa L\u00ednh: T\u1ef1 thu & luy\u1ec7n l\u00ednh m\u1edbi + T\u1ef1 ch\u1eefa l\u00ednh b\u1ecb th\u01b0\u01a1ng trong B\u1ec7nh vi\u1ec7n & xin Tr\u1ee3 gi\u00fap LM ng\u1ea7m 100% (0 t\u1ed1n Gem)"))

$cmdRow = Add-RealCheckItem $pnlFuncScroll "QUAN_DOI" (U "Auto Ch\u1ec9 Huy") $false $true "commander"
$chkAutoCommander = $cmdRow.CheckBox
$btnCommanderGear = $cmdRow.GearButton
$uiToolTip.SetToolTip($chkAutoCommander, (U "Auto Tuy\u1ec3n d\u1ee5ng Mi\u1ec5n Ph\u00ed Qu\u00e1n R\u01b0\u1ee3u, li\u1ec7t k\u00ea & n\u00e2ng c\u1ea5p Ch\u1ec9 huy hi\u1ec7n c\u00f3 (C\u1ea5p, Sao, K\u1ef9 n\u0103ng) v\u00e0 c\u1ed9ng C\u00e2y Ti\u1ec1m N\u0103ng (0 t\u1ed1n Gem)"))

$riftRow = Add-RealCheckItem $pnlFuncScroll "QUAN_DOI" (U "PB Con \u0110\u01b0\u1eddng B\u00e1o Th\u00f9") $false $true "rift"
$chkAutoRift = $riftRow.CheckBox
$btnRiftGear = $riftRow.GearButton
$uiToolTip.SetToolTip($chkAutoRift, (U "Auto \u0111i Ph\u00f3 B\u1ea3n < Con \u0110\u01b0\u1eddng B\u00e1o Th\u00f9 > (X\u1ebfp \u0111\u1ed9i m\u1ea1nh nh\u1ea5t + X2 + Auto Skill + T\u1ef1 qua m\u00e0n) & Auto nh\u1eadn qu\u00e0 treo m\u00e1y AFK"))

# --- NHOM 3: XAY DUNG (AUTO XAY, NGHIEN CUU THEO LICH, <XAY LIEN MINH>) ---
$grpXayDung = Add-FuncGroup $pnlFuncScroll "XAY_DUNG" (U "3. X\u00e2y D\u1ef1ng") "cityhall" ([System.Drawing.Color]::FromArgb(250, 204, 21))
$uiToolTip.SetToolTip($grpXayDung.HeaderPanel, (U "Nh\u00f3m X\u00e2y D\u1ef1ng: Auto X\u00e2y, Nghi\u00ean c\u1ee9u H\u1ecdc Vi\u1ec7n theo c\u00e2y l\u1ecbch tr\u00ecnh, <X\u00e2y Li\u00ean Minh> (B\u1ea5m ti\u00eau \u0111\u1ec1 \u0111\u1ec3 Thu g\u1ecdn / M\u1edf r\u1ed9ng)"))

$buildRow = Add-RealCheckItem $pnlFuncScroll "XAY_DUNG" (U "Auto X\u00e2y") $false $true "cityhall"
$chkAutoBuild = $buildRow.CheckBox
$btnBuildGear = $buildRow.GearButton
$uiToolTip.SetToolTip($chkAutoBuild, (U "Auto X\u00e2y: Th\u1ee3 1 ch\u1ec9 x\u00e2y Nh\u00e0 Ch\u00ednh (& \u0110K l\u00ean Nh\u00e0 Ch\u00ednh) | Th\u1ee3 2 \u01b0u ti\u00ean chu\u1ea9n b\u1ecb CT cho Nh\u00e0 Ch\u00ednh -> x\u00e2y \u0111\u1ec1u CT kh\u00e1c ng\u1ea7m 100% (0 Gem)"))

$researchRow = Add-RealCheckItem $pnlFuncScroll "XAY_DUNG" (U "Nghi\u00ean C\u1ee9u Theo L\u1ecbch") $false $true "research"
$chkAutoResearch = $researchRow.CheckBox
$btnResearchGear = $researchRow.GearButton
$uiToolTip.SetToolTip($chkAutoResearch, (U "T\u1ef1 \u0111\u1ed9ng nghi\u00ean c\u1ee9u c\u00f4ng ngh\u1ec7 Kinh T\u1ebf & Qu\u00e2n S\u1ef1 theo C\u00e2y L\u1ecbch Tr\u00ecnh \u0111\u00e3 \u0111\u1eb7t, t\u1ef1 m\u1edf Pre-tech, nh\u1eadn xong & xin Tr\u1ee3 gi\u00fap Li\u00ean minh (0 t\u1ed1n Gem)"))

$alliBuildRow = Add-RealCheckItem $pnlFuncScroll "XAY_DUNG" (U "<X\u00e2y Li\u00ean Minh>") $false $true "alliance"
$chkAutoAllianceBuild = $alliBuildRow.CheckBox
$btnAllianceBuildGear = $alliBuildRow.GearButton
$uiToolTip.SetToolTip($chkAutoAllianceBuild, (U "<X\u00e2y Li\u00ean Minh>: \u0110i\u1ec1u qu\u00e2n x\u00e2y c\u1edd, ph\u00e1o \u0111\u00e0i, b\u00e3i li\u00ean minh (\u1edf l\u1ea1i farm ti\u1ebfp) & Auto X\u00e2y B\u00e3i Li\u00ean Minh theo t\u1ecda \u0111\u1ed9 ng\u1ea7m 100% (0 Gem)"))

# --- NHOM 4: LIEN MINH (AUTO TRO GIUP, AUTO TANG CONG NGHE, AUTO NHAN QUA TANG LM) ---
$grpLienMinh = Add-FuncGroup $pnlFuncScroll "LIEN_MINH" (U "4. Li\u00ean Minh") "alliance" ([System.Drawing.Color]::FromArgb(167, 139, 250))
$uiToolTip.SetToolTip($grpLienMinh.HeaderPanel, (U "Nh\u00f3m Li\u00ean Minh: Auto Tr\u1ee3 gi\u00fap, Auto T\u1eb7ng c\u00f4ng ngh\u1ec7, Auto Nh\u1eadn qu\u00e0 t\u1eb7ng Li\u00ean minh (B\u1ea5m ti\u00eau \u0111\u1ec1 \u0111\u1ec3 Thu g\u1ecdn / M\u1edf r\u1ed9ng)"))

$alliRow = Add-RealCheckItem $pnlFuncScroll "LIEN_MINH" (U "Auto Li\u00ean Minh") $false $true "alliance"
$chkAutoAlliance = $alliRow.CheckBox
$btnAllianceGear = $alliRow.GearButton
$uiToolTip.SetToolTip($chkAutoAlliance, (U "Auto Li\u00ean Minh: T\u1ef1 \u0111\u1ed9ng Tr\u1ee3 gi\u00fap \u0111\u1ed3ng \u0111\u1ed9i, T\u1eb7ng C\u00f4ng ngh\u1ec7 b\u1eb1ng T\u00e0i nguy\u00ean & Nh\u1eadn Qu\u00e0 t\u1eb7ng Li\u00ean minh ng\u1ea7m 100% (0 t\u1ed1n Gem)"))

$clanRow = Add-RealCheckItem $pnlFuncScroll "LIEN_MINH" (U "Li\u00ean Minh") $false $true "alliance"
$chkAutoClan = $clanRow.CheckBox
$btnClanGear = $clanRow.GearButton
$uiToolTip.SetToolTip($chkAutoClan, (U "Li\u00ean Minh: Ch\u1ecdn Box t\u1ea1o l\u00e2u nh\u1ea5t m\u1ed7i Server l\u00e0m Tr\u01b0\u1edfng LM t\u1ef1 t\u1ea1o Li\u00ean minh m\u1edbi, auto m\u1eddi c\u00e1c Box kh\u00e1c c\u00f9ng Server v\u00e0 c\u00e1c Box kh\u00e1c t\u1ef1 \u0111\u1ed3ng \u00fd gia nh\u1eadp."))

# --- NHOM 5: TAO & XOAY NHAN VAT (TAO HANG LOAT BOX MOI & XOAY NHAN VAT THEO DANH SAO) ---
$grpTao = Add-FuncGroup $pnlFuncScroll "TAO" (U "5. T\u1ea1o & Nh\u00e2n V\u1eadt") "cityhall" ([System.Drawing.Color]::FromArgb(244, 114, 182))
$uiToolTip.SetToolTip($grpTao.HeaderPanel, (U "Nh\u00f3m T\u1ea1o Box & Xoay Nh\u00e2n V\u1eadt: T\u1ea1o l\u00f4 Box m\u1edbi v\u00e0 Xoay li\u1ec1n m\u1ea1ch c\u00e1c Nh\u00e2n v\u1eadt \u0110\u00c1NH SAO (\u2605) t\u1eebng Box (a1->a2, b1->b2 ... z1->z2)"))

$rotateCharRow = Add-RealCheckItem $pnlFuncScroll "TAO" (U "Xoay Nh\u00e2n V\u1eadt") ([bool]$script:SysOptConfig.RotateCharacters) $true "commander"
$chkRotateChars    = $rotateCharRow.CheckBox
$btnRotateCharGear = $rotateCharRow.GearButton
$uiToolTip.SetToolTip($chkRotateChars, (U "Xoay Nh\u00e2n V\u1eadt theo \u0110\u00e1nh Sao (\u2605 a1->a2 .. z1->z2): Ch\u1ec9 m\u1edf c\u00e1c nh\u00e2n v\u1eadt \u0111\u00e1nh sao; n\u1ebfu Box ch\u01b0a c\u00f3 sao s\u1ebd t\u1ef1 \u0111\u00e1nh sao t\u1ed1i \u0111a 2 NV cao nh\u1ea5t \u0111\u00e3 ch\u01a1i (b\u1ecf qua NV m\u1edbi t\u1ea1o)"))

$createAccRow = Add-RealCheckItem $pnlFuncScroll "TAO" (U "T\u1ea1o L\u00f4 Box M\u1edbi") ([bool]$script:CreateAccountConfig.Enabled) $true "cityhall"
$chkCreateAccPhone = $createAccRow.CheckBox
$btnCreateAccGear  = $createAccRow.GearButton
$uiToolTip.SetToolTip($chkCreateAccPhone, (U "T\u1ea1o H\u00e0ng Lo\u1ea1t Box M\u1edbi (TK Kh\u00e1ch A -> Z): T\u1ea1o l\u00f4 Box c\u00f4 l\u1eadp (0 MB copy), t\u1ef1 v\u00e0o TK Kh\u00e1ch ch\u1ecdn V\u0103n minh ch\u01a1i ngay"))

# --- NHOM 6: EVENT (NHAN QUA SU KIEN REGULAR EVENTS / CLAIM COMMANDERS) ---
$grpEvent = Add-FuncGroup $pnlFuncScroll "EVENT" "6. Event" "gift" ([System.Drawing.Color]::FromArgb(251, 146, 60))
$uiToolTip.SetToolTip($grpEvent.HeaderPanel, (U "Nh\u00f3m Event: T\u1ef1 \u0111\u1ed9ng qu\u00e9t L\u1ecbch S\u1ef1 Ki\u1ec7n & nh\u1eadn h\u1ebft qu\u00e0 trong m\u1ee5c Regular Events / Claim Commanders (B\u1ea5m ti\u00eau \u0111\u1ec1 \u0111\u1ec3 Thu g\u1ecdn / M\u1edf r\u1ed9ng)"))

$eventGiftRow = Add-RealCheckItem $pnlFuncScroll "EVENT" (U "Nh\u1eadn qu\u00e0") $false $false "gift"
$chkAutoEvent = $eventGiftRow.CheckBox

$uiToolTip.SetToolTip($btnRushCH17, (U "Preset 1 ch\u1ea1m \u0111\u1ea9y Nh\u00e0 Ch\u00ednh 1 -> 17:\n- M\u1edf Th\u1ee3 2 + D\u00f9ng Ruby/H\u00f2m/VIP/TN trong Balo\n- CH1->CH6 x\u1ea3 T\u0103ng t\u1ed1c ngay | CH6+: Ch\u1ec9 Box 1 t\u1ea1o LM & m\u1eddi c\u00f9ng server -> \u0110\u1ee3i Full Help m\u1edbi d\u00f9ng T\u0103ng t\u1ed1c\n- T\u1ef1 b\u1eadt D\u00f2 Hang/S\u01b0\u01a1ng, PB B\u00e1o Th\u00f9, \u0110\u00e1nh Qu\u00e1i, Auto Ch\u1ee3 mua T\u0103ng t\u1ed1c, Event, Qu\u00e0, Farm, Luy\u1ec7n L\u00ednh."))

function Invoke-ApplyRushCH17Preset {
    # 1. Auto Xay: CHI uu tien Nha Chinh + DK bat buoc + Full Auto Speedup (CH1->6 xa ngay, CH6+ doi Full Help)
    if ($script:BuildConfig) {
        $script:BuildConfig.AutoFullNew         = $true
        $script:BuildConfig.AutoPreUpgrade      = $true
        $script:BuildConfig.AutoBuildNewPre     = $true
        $script:BuildConfig.AutoHelpAndUnveil   = $true
        $script:BuildConfig.AutoHireBuilder2Gem = $true
        $script:BuildConfig.AutoSpeedup         = $true
        $script:BuildConfig.SpeedupUniversal    = $true
        if ($script:BuildConfig.Enabled) {
            foreach ($bk in @($script:BuildConfig.Enabled.Keys)) {
                $script:BuildConfig.Enabled[$bk] = ($bk -eq "TownCenter")
            }
        }
        Save-BuildConfigToDisk
        if ($script:AutoBuildAppliedBoxes) { $script:AutoBuildAppliedBoxes.Clear() }
    }

    # 2. Auto Su Dung + Nhan Qua: Mo Hom + Hom Nguyen Lieu + Chia Khoa Bac/Vang + Tho 2 + Ruby/VIP/TN + Bua Thu Gom (0 ton Gem)
    if ($script:AutoUseConfig) {
        $script:AutoUseConfig.Enabled      = $true
        $script:AutoUseConfig.UseChest     = $true
        $script:AutoUseConfig.UseResChest  = $true
        $script:AutoUseConfig.UseSilverKey = $true
        $script:AutoUseConfig.UseGoldKey   = $true
        $script:AutoUseConfig.UseFood      = $true
        $script:AutoUseConfig.UseWood      = $true
        $script:AutoUseConfig.UseStone     = $true
        $script:AutoUseConfig.UseGold      = $true
        $script:AutoUseConfig.UseBuilder2  = $true
        $script:AutoUseConfig.UseVip       = $true
        $script:AutoUseConfig.UseGem        = $true
        $script:AutoUseConfig.BuffGather    = $true
        $script:AutoUseConfig.GatherBuffMode = 0
        Save-AutoUseConfigToDisk
        if ($script:AutoUseAppliedBoxes) { $script:AutoUseAppliedBoxes.Clear() }
    }
    if ($script:GiftConfig) {
        $script:GiftConfig.Enabled = $true
        Save-GiftConfigToDisk
    }
    if ($script:FarmConfig -or $script:HarvestConfig -or $script:ScoutConfig -or $script:CaveConfig) {
        if ($script:FarmConfig)    { $script:FarmConfig.Enabled = $true }
        if ($script:HarvestConfig) { $script:HarvestConfig.Enabled = $true }
        if ($script:ScoutConfig)   { $script:ScoutConfig.Enabled = $true }
        if ($script:CaveConfig)    { $script:CaveConfig.Enabled = $true }
        Save-AutomationConfigsToDisk
    }

    # 3. Auto Cho: Tu lam moi mien phi + Mua sach Tai nguyen & Tang toc bang Tai nguyen (0 Ruby)
    if ($script:MarketConfig) {
        $script:MarketConfig.BuyWithRss  = $true
        $script:MarketConfig.BuyWithGem  = $false
        $script:MarketConfig.FreeRefresh = $true
        if (-not $script:MarketConfig.Groups) {
            $script:MarketConfig.Groups = (New-DefaultMarketGroupsMap)
        }
        $script:MarketConfig.Groups["RES"]   = @{ RssMode = 1; GemMode = 0 }
        $script:MarketConfig.Groups["SPD"]   = @{ RssMode = 1; GemMode = 0 }
        $script:MarketConfig.Groups["GAIN"]  = @{ RssMode = 2; GemMode = 0 }
        $script:MarketConfig.Groups["OTHER"] = @{ RssMode = 1; GemMode = 0 }
        Save-MarketConfigToDisk
        if ($script:AutoMarketAppliedBoxes) { $script:AutoMarketAppliedBoxes.Clear() }
    }

    # 4. Bat dong loat toan bo tinh nang chien dich Rush CH17 (1 coalesced sync)
    $targetChecks = @(
        $chkAutoBuild, $chkAutoUse, $chkAutoMarket,
        $chkAutoFarm, $chkAutoBarb, $chkExploreFogCave, $chkAutoTrain,
        $chkAutoRift, $chkAutoResearch, $chkAutoAlliance, $chkAutoClan, $chkAutoEvent
    )
    $script:SyncingChecks = $true
    try {
        foreach ($c in $targetChecks) {
            if ($c -and (-not $c.Checked)) {
                $c.Checked = $true
            }
        }
    } finally {
        $script:SyncingChecks = $false
    }
    Update-LeftFuncCards

    $syncRushCb = {
        $runNow = Get-RunningAccountProcesses $false
        if ($runNow) {
            foreach ($acc in @($runNow.Keys)) {
                try {
                    if (Get-Command Invoke-BoxInitialStepsOnEnter -ErrorAction SilentlyContinue) {
                        Invoke-BoxInitialStepsOnEnter $acc
                    }
                } catch {}
            }
        }
    }
    $rushSyncFallback = {
        $allBoxDirs = @(Get-ChildItem -Path $AccountsRoot -Directory -ErrorAction SilentlyContinue | ForEach-Object { $_.Name })
        foreach ($bn in $allBoxDirs) {
            try { Sync-BoxAllAutomationFlags $bn } catch {}
        }
    }
    Invoke-ZigpFeatureFlagSync -Feature "All" -Enabled $true -Control $form -SyncFallback $rushSyncFallback -OnComplete $syncRushCb
    Write-AppLog "RUSH_CH17" (U "\u0110\u00e3 k\u00edch ho\u1ea1t Preset [Rush CH17]: M\u1edf Th\u1ee3 2 + D\u00f9ng Balo (Ruby/H\u00f2m/VIP/TN) + CH1->6 x\u1ea3 T\u0103ng t\u1ed1c ngay + CH6 t\u1ea1o LM (ch\u1ec9 Box 1) & \u0111\u1ee3i Full Help + D\u00f2 Hang/S\u01b0\u01a1ng + PB B\u00e1o Th\u00f9 + \u0110\u00e1nh Qu\u00e1i + Auto Ch\u1ee3 + Event/Qu\u00e0.")
}

$btnRushCH17.Add_Click({ Invoke-ApplyRushCH17Preset })
$uiToolTip.SetToolTip($chkAutoEvent, (U "T\u1ef1 \u0111\u1ed9ng nh\u1eadn qu\u00e0 L\u1ecbch S\u1ef1 Ki\u1ec7n -> m\u1ee5c Regular Events (Claim Commanders, King of the Tribes, Japan, Hanami & to\u00e0n b\u1ed9 s\u1ef1 ki\u1ec7n Regular Events c\u00f3 qu\u00e0) ng\u1ea7m 100% (0 Gem)"))

$pnlFuncScroll.Add_SizeChanged({ Update-LeftFuncLayout })
Update-LeftFuncLayout

# Internal state checkboxes kept with optimal defaults
$chkUseSandboxie = New-Object System.Windows.Forms.CheckBox; $chkUseSandboxie.Checked = $true
$chkIsolateIdfa = New-Object System.Windows.Forms.CheckBox; $chkIsolateIdfa.Checked = $true
$chkForceWindow = New-Object System.Windows.Forms.CheckBox; $chkForceWindow.Checked = $true
$chkCopyEmail = New-Object System.Windows.Forms.CheckBox; $chkCopyEmail.Checked = $true
$chkAutoTypeLogin = New-Object System.Windows.Forms.CheckBox; $chkAutoTypeLogin.Checked = $false
$chkAutoArrange = New-Object System.Windows.Forms.CheckBox; $chkAutoArrange.Checked = $false
$chkAutoTrimRam = New-Object System.Windows.Forms.CheckBox; $chkAutoTrimRam.Checked = $true
$chkLiveLogTail = New-Object System.Windows.Forms.CheckBox; $chkLiveLogTail.Checked = $true

# ==============================================================================
# PANEL 2 (CENTER-LEFT): BOX / CAU HINH (x=240, y=84, w=516, h=460)
# ==============================================================================
$pnlBox = New-SectionPanel (U "BOX / C\u1ea4U H\u00ccNH (TO\u00c0N B\u1ed8 ACC)") 240 84 516 460
$form.Controls.Add($pnlBox)

function Style-DarkGrid($dgv, $multiSelect = $false) {
    Enable-ControlDoubleBuffer $dgv
    $dgv.BackgroundColor = $BgGrid
    $dgv.BorderStyle = "None"
    $dgv.GridColor = [System.Drawing.Color]::FromArgb(35, 45, 62)
    $dgv.EnableHeadersVisualStyles = $false
    $dgv.ColumnHeadersBorderStyle = "Single"
    $dgv.ColumnHeadersDefaultCellStyle.BackColor = $BgHeader
    $dgv.ColumnHeadersDefaultCellStyle.ForeColor = $FgMuted
    $dgv.ColumnHeadersDefaultCellStyle.Font = New-Object System.Drawing.Font("Segoe UI", 8, [System.Drawing.FontStyle]::Bold)
    $dgv.ColumnHeadersDefaultCellStyle.WrapMode = [System.Windows.Forms.DataGridViewTriState]::False
    $dgv.ColumnHeadersHeight = 28
    $dgv.ColumnHeadersHeightSizeMode = "DisableResizing"
    $dgv.RowHeadersVisible = $false
    $dgv.DefaultCellStyle.BackColor = $BgGrid
    $dgv.DefaultCellStyle.ForeColor = $FgWhite
    $dgv.DefaultCellStyle.Font = New-Object System.Drawing.Font("Segoe UI", 8.25)
    $dgv.DefaultCellStyle.SelectionBackColor = $BgRowSelect
    $dgv.DefaultCellStyle.SelectionForeColor = $FgWhite
    $dgv.AlternatingRowsDefaultCellStyle.BackColor = $BgGridAlt
    $dgv.RowTemplate.Height = 26
    $dgv.AllowUserToAddRows = $false
    $dgv.AllowUserToDeleteRows = $false
    $dgv.AllowUserToResizeRows = $false
    $dgv.SelectionMode = "FullRowSelect"
    $dgv.MultiSelect = $multiSelect
}

$dgvBox = New-Object System.Windows.Forms.DataGridView
$dgvBox.Location = New-Object System.Drawing.Point(3, 28)
$dgvBox.Size = New-Object System.Drawing.Size(508, 394)
$dgvBox.ScrollBars = "Vertical"
$dgvBox.ShowCellToolTips = $true
Style-DarkGrid $dgvBox $true

function Add-GridCol($dgv, $name, $header, $width, $readOnly = $true, $alignCenter = $false) {
    $c = New-Object System.Windows.Forms.DataGridViewTextBoxColumn
    $c.Name = $name
    $c.HeaderText = $header
    $c.Width = $width
    $c.ReadOnly = $readOnly
    $c.SortMode = [System.Windows.Forms.DataGridViewColumnSortMode]::NotSortable
    if ($alignCenter) {
        $c.DefaultCellStyle.Alignment = [System.Windows.Forms.DataGridViewContentAlignment]::MiddleCenter
        $c.HeaderCell.Style.Alignment = [System.Windows.Forms.DataGridViewContentAlignment]::MiddleCenter
    }
    [void]$dgv.Columns.Add($c)
}

Add-GridCol $dgvBox "BoxName"  "Box" 48 $true $true
Add-GridCol $dgvBox "Status"   (U "Tr\u1ea1ng th\u00e1i th\u1ef1c t\u1ebf") 156 $true $false
Add-GridCol $dgvBox "GuestUid" (U "TK Kh\u00e1ch (UID)") 100 $true $true
Add-GridCol $dgvBox "IpReg"    "IP / Proxy" 92 $false $true
Add-GridCol $dgvBox "CharCnt"  "NV" 34 $true $true
Add-GridCol $dgvBox "Note"     (U "Ghi ch\u00fa") 44 $false $false
Add-GridCol $dgvBox "GameVer"  (U "B\u1ea3n") 34 $true $true
$dgvBox.Columns["Note"].AutoSizeMode = [System.Windows.Forms.DataGridViewAutoSizeColumnMode]::Fill

$pnlBox.Controls.Add($dgvBox)

# Bottom bar inside BOX / CAU HINH: Tao, Sua, Xoa, Proxy, Tat ca Box, Chon tat ca, Da chon: .../...
$btnCreateBox = New-MinimalButton (U "T\u1ea1o") 4   427 44 25 $false
$btnEditData  = New-MinimalButton (U "S\u1eeda") 51  427 44 25 $false
$btnDeleteBox = New-MinimalButton (U "X\u00f3a") 98  427 44 25 $false
$btnProxyMgr  = New-MinimalButton "Proxy"        145 427 50 25 $false
$uiToolTip.SetToolTip($btnCreateBox, (U "T\u1ea1o Box m\u1edbi: Nh\u1eadp List TK/MK h\u00e0ng lo\u1ea1t (t\u1ef1 \u0111\u0103ng nh\u1eadp) ho\u1eb7c t\u1ea1o l\u00f4 TK Kh\u00e1ch A -> Z (0 MB copy)"))
$uiToolTip.SetToolTip($btnEditData,  (U "C\u1ea5u h\u00ecnh Proxy / IDFA / Ghi ch\u00fa c\u1ee7a Box TK Kh\u00e1ch \u0111ang ch\u1ecdn"))
$uiToolTip.SetToolTip($btnDeleteBox, (U "X\u00f3a s\u1ea1ch c\u00e1c Box \u0111ang ch\u1ecdn (k\u00e8m Save, Sandboxie & IDFA c\u0169) kh\u1ecfi \u1ed5 c\u1ee9ng"))
$uiToolTip.SetToolTip($btnProxyMgr,  (U "Qu\u1ea3n l\u00fd Proxy IP ri\u00eang t\u1eebng Box & k\u00edch ho\u1ea1t ProxiFyre / xu\u1ea5t Proxifier (.ppx)"))

# Backing buttons kept for right-click context menu actions (Guest Login / IDFA / Thu / Save)
$btnAutoFill     = New-Object System.Windows.Forms.Button
$btnResetIdfa    = New-Object System.Windows.Forms.Button
$btnBoxBotMail   = New-Object System.Windows.Forms.Button
$btnBoxBotFolder = New-Object System.Windows.Forms.Button

$cmbFilterStatus = New-UiSelectBox $pnlBox 199 427 96 25 @(
    (U "T\u1ea5t c\u1ea3 Box"),
    (U "\u0110ang ch\u1ea1y"),
    (U "C\u00f3 L\u1ed7i"),
    (U "C\u00f3 Token \u0110N"),
    (U "Ch\u01b0a \u0110N")
) 0

$chkAutoSelectAll = New-UiToggleCard $pnlBox 298 426 118 26 (U "Ch\u1ecdn t\u1ea5t c\u1ea3") "" $null $false

$lblSelectedCount = New-Object System.Windows.Forms.Label
$lblSelectedCount.Text = U "\u0110\u00e3 ch\u1ecdn: 0/0"
$lblSelectedCount.UseMnemonic = $false
$lblSelectedCount.ForeColor = $script:UiTextMuted
$lblSelectedCount.Font = New-Object System.Drawing.Font("Segoe UI", 8)
$lblSelectedCount.TextAlign = [System.Drawing.ContentAlignment]::MiddleRight
$lblSelectedCount.Location = New-Object System.Drawing.Point(418, 430)
$lblSelectedCount.Size = New-Object System.Drawing.Size(92, 18)

$pnlBox.Controls.AddRange(@($btnCreateBox, $btnEditData, $btnDeleteBox, $btnProxyMgr, $lblSelectedCount))

# Right-click ContextMenuStrip on BOX / CAU HINH (23 items + 1 separator)
$ctxMenu = New-DarkContextMenu $true
$miCopyEmail      = $ctxMenu.Items.Add("Copy Email")
$miCopyEmail.Image = [RoKWin32]::GetResourceIcon("menu_copy", 16, $false)
$miCopyPass       = $ctxMenu.Items.Add("Copy Pass")
$miCopyPass.Image = [RoKWin32]::GetResourceIcon("menu_copy", 16, $false)
$miCopyStatus     = $ctxMenu.Items.Add("Copy Status")
$miCopyStatus.Image = [RoKWin32]::GetResourceIcon("menu_copy", 16, $false)
$miCopyProxy      = $ctxMenu.Items.Add("Copy Proxy")
$miCopyProxy.Image = [RoKWin32]::GetResourceIcon("menu_copy", 16, $false)
$miCopyNote       = $ctxMenu.Items.Add("Copy Note")
$miCopyNote.Image = [RoKWin32]::GetResourceIcon("menu_copy", 16, $false)
$miMenuSep1       = New-Object System.Windows.Forms.ToolStripSeparator
[void]$ctxMenu.Items.Add($miMenuSep1)
$miEditProxy      = $ctxMenu.Items.Add((U "S\u1eeda Proxy"))
$miEditProxy.Image = [RoKWin32]::GetResourceIcon("menu_wrench", 16, $false)
$miEditNote       = $ctxMenu.Items.Add((U "S\u1eeda Note"))
$miEditNote.Image = [RoKWin32]::GetResourceIcon("menu_wrench", 16, $false)
$miReadData       = $ctxMenu.Items.Add((U "\u0110\u1ecdc d\u1eef li\u1ec7u"))
$miReadData.Image = [RoKWin32]::GetResourceIcon("menu_read_data", 16, $false)
$miOpenBoxes      = $ctxMenu.Items.Add((U "M\u1edf 0 Box"))
$miOpenBoxes.Image = [RoKWin32]::GetResourceIcon("menu_play", 16, $false)
$miOpenLoginBoxes = $ctxMenu.Items.Add((U "M\u1edf v\u00e0 Login 0 Box"))
$miOpenLoginBoxes.Image = [RoKWin32]::GetResourceIcon("menu_play", 16, $false)
$miBindMail       = $ctxMenu.Items.Add((U "Li\u00ean k\u1ebft mail"))
$miBindMail.Image = [RoKWin32]::GetResourceIcon("menu_link_mail", 16, $false)
$miSetPassword    = $ctxMenu.Items.Add((U "C\u00e0i m\u1eadt kh\u1ea9u"))
$miSetPassword.Image = [RoKWin32]::GetResourceIcon("menu_key", 16, $false)
$miRenameGov      = $ctxMenu.Items.Add((U "\u0110\u1ed5i t\u00ean"))
$miRenameGov.Image = [RoKWin32]::GetResourceIcon("menu_wrench", 16, $false)
$miCityEditor     = $ctxMenu.Items.Add((U "Bi\u00ean t\u1eadp th\u00e0nh ph\u1ed1"))
$miCityEditor.Image = [RoKWin32]::GetResourceIcon("menu_wrench", 16, $false)
$miBirthdayGift   = $ctxMenu.Items.Add((U "Nh\u1eadn qu\u00e0 sinh nh\u1eadt"))
$miBirthdayGift.Image = [RoKWin32]::GetResourceIcon("menu_gift", 16, $false)
$miReloadGame     = $ctxMenu.Items.Add((U "Load l\u1ea1i game"))
$miReloadGame.Image = [RoKWin32]::GetResourceIcon("menu_refresh", 16, $false)
$miCloseBoxes     = $ctxMenu.Items.Add((U "\u0110\u00f3ng 0 Box"))
$miCloseBoxes.Image = [RoKWin32]::GetResourceIcon("menu_stop", 16, $false)
$miDeleteBoxes    = $ctxMenu.Items.Add((U "X\u00f3a 0 box"))
$miDeleteBoxes.Image = [RoKWin32]::GetResourceIcon("menu_trash", 16, $false)
$miWipeBoxData    = $ctxMenu.Items.Add((U "X\u00f3a d\u1eef li\u1ec7u 0 box"))
$miWipeBoxData.Image = [RoKWin32]::GetResourceIcon("menu_trash", 16, $false)
$miPauseTasks     = $ctxMenu.Items.Add((U "D\u1eebng t\u00e1c v\u1ee5"))
$miPauseTasks.Image = [RoKWin32]::GetResourceIcon("menu_pause", 16, $false)
$miResumeTasks    = $ctxMenu.Items.Add((U "Ti\u1ebfp t\u1ee5c t\u00e1c v\u1ee5"))
$miResumeTasks.Image = [RoKWin32]::GetResourceIcon("menu_play", 16, $false)
$miDisableRun     = $ctxMenu.Items.Add((U "Kh\u00f4ng ch\u1ea1y"))
$miDisableRun.Image = [RoKWin32]::GetResourceIcon("menu_disable", 16, $false)
$miAllowRun       = $ctxMenu.Items.Add((U "Cho ph\u00e9p ch\u1ea1y"))
$miAllowRun.Image = [RoKWin32]::GetResourceIcon("menu_play", 16, $false)
$dgvBox.ContextMenuStrip = $ctxMenu

# ==============================================================================
# PANEL 3 (CENTER-RIGHT): NHAN VAT (x=760, y=84, w=254, h=460)
# ==============================================================================
$pnlChar = New-SectionPanel (U "NH\u00c2N V\u1eacT (TRONG FILE SAVE)") 760 84 254 460
$form.Controls.Add($pnlChar)

$dgvChar = New-Object System.Windows.Forms.DataGridView
$dgvChar.Location = New-Object System.Drawing.Point(3, 28)
$dgvChar.Size = New-Object System.Drawing.Size(246, 426)
$dgvChar.ScrollBars = "Vertical"
Style-DarkGrid $dgvChar $false

Add-GridCol $dgvChar "RoleId"   (U "ID nh\u00e2n v\u1eadt") 72 $true $false
Add-GridCol $dgvChar "Status"   "Status" 52 $true $true
Add-GridCol $dgvChar "Server"   "Server" 44 $true $true
Add-GridCol $dgvChar "CityHall" (U "C\u1ea5p") 40 $true $true
Add-GridCol $dgvChar "Heroes"   (U "T\u01b0\u1edbng") 36 $true $true
$dgvChar.Columns["Heroes"].AutoSizeMode = [System.Windows.Forms.DataGridViewAutoSizeColumnMode]::Fill

$ctxCharMenu = New-DarkContextMenu
$miCharLaunch = $ctxCharMenu.Items.Add((U "\u25b6 Kh\u00f3a & Ch\u1ea1y nh\u00e2n v\u1eadt n\u00e0y"))
[void]$ctxCharMenu.Items.Add("-")
$miCharDelete = $ctxCharMenu.Items.Add((U "\u2716 X\u00f3a nh\u00e2n v\u1eadt n\u00e0y kh\u1ecfi Box"))
$dgvChar.ContextMenuStrip = $ctxCharMenu

$pnlChar.Controls.Add($dgvChar)

# ==============================================================================
# PANEL 4 (BOTTOM WIDE): LOG (x=8, y=548, w=1006, h=168)
# ==============================================================================
$pnlLog = New-Object System.Windows.Forms.Panel
$pnlLog.Location = New-Object System.Drawing.Point(8, 548)
$pnlLog.Size = New-Object System.Drawing.Size(1006, 168)
$pnlLog.BackColor = $BgLog
$pnlLog.BorderStyle = "FixedSingle"
$form.Controls.Add($pnlLog)

$lblLogTitle = New-Object System.Windows.Forms.Label
$lblLogTitle.Text = U "LOG H\u1ec6 TH\u1ed0NG & S\u1ef0 KI\u1ec6N GAME TH\u1ef0C T\u1ebe (T\u1eea SAVE\\LOG.TXT & LIMPC.LOG)"
$lblLogTitle.UseMnemonic = $false
$lblLogTitle.Font = New-Object System.Drawing.Font("Segoe UI", 8, [System.Drawing.FontStyle]::Bold)
$lblLogTitle.ForeColor = $FgBlueHeader
$lblLogTitle.Location = New-Object System.Drawing.Point(6, 4)
$lblLogTitle.Size = New-Object System.Drawing.Size(600, 15)
$pnlLog.Controls.Add($lblLogTitle)

$txtLog = New-Object System.Windows.Forms.TextBox
$txtLog.Multiline = $true
$txtLog.ReadOnly = $true
$txtLog.ScrollBars = "Vertical"
$txtLog.BackColor = $BgLog
$txtLog.ForeColor = [System.Drawing.Color]::FromArgb(203, 213, 225)
$txtLog.BorderStyle = "None"
$txtLog.Font = New-Object System.Drawing.Font("Consolas", 8.5)
$txtLog.Location = New-Object System.Drawing.Point(6, 21)
$txtLog.Size = New-Object System.Drawing.Size(992, 120)
$pnlLog.Controls.Add($txtLog)

$lblBottomStatus = New-Object System.Windows.Forms.Label
$lblBottomStatus.Text = U "Tr\u1ea1ng th\u00e1i Sandboxie: \u0110ang ki\u1ec3m tra..."
$lblBottomStatus.UseMnemonic = $false
$lblBottomStatus.Font = New-Object System.Drawing.Font("Segoe UI", 8.25, [System.Drawing.FontStyle]::Bold)
$lblBottomStatus.ForeColor = [System.Drawing.Color]::FromArgb(74, 222, 128)
$lblBottomStatus.Location = New-Object System.Drawing.Point(6, 145)
$lblBottomStatus.Size = New-Object System.Drawing.Size(984, 18)
$pnlLog.Controls.Add($lblBottomStatus)

# ==============================================================================
# PANEL 5 (FAR RIGHT): TONG TAI NGUYEN & THONG TIN NHAN VAT (x=1018, w=318)
# ==============================================================================
$pnlRss = New-SectionPanel (U "T\u1ed4NG T\u00c0I NGUY\u00caN") 1018 84 318 116
$form.Controls.Add($pnlRss)

$dgvRss = New-Object System.Windows.Forms.DataGridView
$dgvRss.Location = New-Object System.Drawing.Point(3, 28)
$dgvRss.Size = New-Object System.Drawing.Size(310, 82)
$dgvRss.ScrollBars = "None"
Style-DarkGrid $dgvRss $false
$dgvRss.ColumnHeadersHeight = 30
$dgvRss.RowTemplate.Height = 25
$dgvRss.ShowCellToolTips = $true
$dgvRss.DefaultCellStyle.SelectionBackColor = $BgGrid
$dgvRss.DefaultCellStyle.SelectionForeColor = $FgWhite
$dgvRss.DefaultCellStyle.Font = New-Object System.Drawing.Font("Segoe UI", 8.25, [System.Drawing.FontStyle]::Bold)

Add-GridCol $dgvRss "Scope" (U "Ph\u1ea1m vi") 74 $true $false
Add-GridCol $dgvRss "Food"  "" 47 $true $true
Add-GridCol $dgvRss "Wood"  "" 47 $true $true
Add-GridCol $dgvRss "Stone" "" 47 $true $true
Add-GridCol $dgvRss "Gold"  "" 47 $true $true
Add-GridCol $dgvRss "Gem"   "" 46 $true $true
$dgvRss.Columns["Gem"].AutoSizeMode = [System.Windows.Forms.DataGridViewAutoSizeColumnMode]::Fill

$dgvRss.Columns["Food"].HeaderCell.ToolTipText = U "L\u00faa (Food)"
$dgvRss.Columns["Wood"].HeaderCell.ToolTipText = U "G\u1ed7 (Wood)"
$dgvRss.Columns["Stone"].HeaderCell.ToolTipText = U "\u0110\u00e1 (Stone)"
$dgvRss.Columns["Gold"].HeaderCell.ToolTipText = U "V\u00e0ng (Gold)"
$dgvRss.Columns["Gem"].HeaderCell.ToolTipText = U "\u0110\u00e1 qu\u00fd (Gems)"

$dgvRss.Add_CellPainting({
        param($s, $e)
        if ($e.RowIndex -eq -1 -and $e.ColumnIndex -ge 1 -and $e.ColumnIndex -le 5) {
            $e.PaintBackground($e.ClipBounds, $false)
            $kind = switch ($e.ColumnIndex) {
                1 { "food" }
                2 { "wood" }
                3 { "stone" }
                4 { "gold" }
                5 { "gem" }
            }
            $ico = [RoKWin32]::GetResourceIcon($kind, 20, $false)
            if ($ico) {
                $ix = $e.CellBounds.X + [int](($e.CellBounds.Width - 20) / 2)
                $iy = $e.CellBounds.Y + [int](($e.CellBounds.Height - 20) / 2)
                $e.Graphics.DrawImage($ico, $ix, $iy, 20, 20)
            }
            $e.Handled = $true
        }
    })

[void]$dgvRss.Rows.Add((U "To\u00e0n b\u1ed9 Box"), "0", "0", "0", "0", "0")
[void]$dgvRss.Rows.Add((U "Acc \u0111ang ch\u1ecdn"), "0", "0", "0", "0", "0")

for ($cIdx = 1; $cIdx -le 5; $cIdx++) {
    $topClr = if ($cIdx -eq 5) { [System.Drawing.Color]::FromArgb(251, 113, 133) } else { [System.Drawing.Color]::FromArgb(250, 204, 21) }
    $dgvRss.Rows[0].Cells[$cIdx].Style.ForeColor = $topClr
    $dgvRss.Rows[0].Cells[$cIdx].Style.SelectionForeColor = $topClr
    $dgvRss.Rows[1].Cells[$cIdx].Style.ForeColor = [System.Drawing.Color]::FromArgb(110, 231, 183)
    $dgvRss.Rows[1].Cells[$cIdx].Style.SelectionForeColor = [System.Drawing.Color]::FromArgb(110, 231, 183)
}
$pnlRss.Controls.Add($dgvRss)

# THONG TIN NHAN VAT THUC TE
$pnlInfo = New-SectionPanel (U "TH\u00d4NG TIN NH\u00c2N V\u1eacT") 1018 204 318 476
$form.Controls.Add($pnlInfo)

$dgvInfo = New-Object System.Windows.Forms.DataGridView
$dgvInfo.Location = New-Object System.Drawing.Point(3, 28)
$dgvInfo.Size = New-Object System.Drawing.Size(310, 442)
$dgvInfo.ScrollBars = "Vertical"
Style-DarkGrid $dgvInfo $false
$dgvInfo.DefaultCellStyle.Font = New-Object System.Drawing.Font("Segoe UI", 8, [System.Drawing.FontStyle]::Bold)

Add-GridCol $dgvInfo "Field" (U "Tr\u01b0\u1eddng d\u1eef li\u1ec7u") 122 $true $false
Add-GridCol $dgvInfo "Value" (U "Gi\u00e1 tr\u1ecb th\u1ef1c t\u1ebf") 166 $true $false
$dgvInfo.Columns["Value"].AutoSizeMode = [System.Windows.Forms.DataGridViewAutoSizeColumnMode]::Fill
$pnlInfo.Controls.Add($dgvInfo)

$script:InfoRowIconMap = @{}
$script:CurFarmedStats = $null
$script:CurFarmedTrips = ""
$script:CurFarmActiveHeroes = @()
$script:HeroPortraitBitmapCache = New-Object System.Collections.Hashtable ([System.StringComparer]::OrdinalIgnoreCase)

function Get-FarmInfoRowHeight {
    param(
        [int]$HeroCount = 0,
        [int]$ColWidth = 166,
        [int]$BaseHeight = 26
    )
    $safeBase = [Math]::Max(18, $BaseHeight)
    if ($HeroCount -le 0) { return $safeBase }
    $iconSz = 22
    $gap = 4
    $step = $iconSz + $gap
    $availW = [Math]::Max($step, $ColWidth - 10)
    $perRow = [Math]::Max(1, [int][Math]::Floor(($availW + $gap) / $step))
    $rows = [int][Math]::Ceiling($HeroCount / [double]$perRow)
    $calcH = 22 + ($rows * $step) + 4
    return [Math]::Max($safeBase, $calcH)
}

function Clear-HeroPortraitBitmapCache {
    if ($null -eq $script:HeroPortraitBitmapCache) { return }
    foreach ($k in @($script:HeroPortraitBitmapCache.Keys)) {
        $bmp = $script:HeroPortraitBitmapCache[$k]
        if ($null -ne $bmp -and ($bmp -is [System.IDisposable])) {
            try { $bmp.Dispose() } catch {}
        }
    }
    $script:HeroPortraitBitmapCache.Clear()
}

function Get-CachedHeroPortraitBitmap {
    param(
        [string]$PortraitPath,
        [int]$Size = 22
    )
    $sz = [Math]::Max(8, $Size)
    if ($null -eq $script:HeroPortraitBitmapCache) {
        $script:HeroPortraitBitmapCache = New-Object System.Collections.Hashtable ([System.StringComparer]::OrdinalIgnoreCase)
    }

    $hasFile = (-not [string]::IsNullOrWhiteSpace($PortraitPath)) -and [System.IO.File]::Exists($PortraitPath)
    $cacheKey = if ($hasFile) { "$PortraitPath|$sz" } else { "__fallback__|$sz" }

    if ($script:HeroPortraitBitmapCache.ContainsKey($cacheKey) -and $null -ne $script:HeroPortraitBitmapCache[$cacheKey]) {
        return $script:HeroPortraitBitmapCache[$cacheKey]
    }

    $bmpOut = New-Object System.Drawing.Bitmap ($sz, $sz)
    $g = $null
    try {
        $g = [System.Drawing.Graphics]::FromImage($bmpOut)
        $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
        $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
        $g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
        $g.Clear([System.Drawing.Color]::FromArgb(24, 34, 52))

        $drew = $false
        if ($hasFile) {
            $fs = $null
            $srcImg = $null
            try {
                $fs = New-Object System.IO.FileStream ($PortraitPath, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
                $srcImg = [System.Drawing.Image]::FromStream($fs)
                $g.DrawImage($srcImg, 0, 0, $sz, $sz)
                $drew = $true
            } catch {
                $drew = $false
            } finally {
                if ($null -ne $srcImg) { try { $srcImg.Dispose() } catch {} }
                if ($null -ne $fs)     { try { $fs.Dispose() } catch {} }
            }
        }
        if (-not $drew) {
            $fbIco = $null
            try {
                if ("RoKWin32" -as [type]) {
                    $fbIco = [RoKWin32]::GetResourceIcon("commander", $sz, $false)
                }
            } catch {}
            if ($null -ne $fbIco) {
                $g.DrawImage($fbIco, 1, 1, ($sz - 2), ($sz - 2))
            } else {
                $brFb = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(245, 158, 11))
                try {
                    $pad = [Math]::Max(3, [int]($sz / 4))
                    $g.FillEllipse($brFb, $pad, $pad, ($sz - (2 * $pad)), ($sz - (2 * $pad)))
                } finally {
                    $brFb.Dispose()
                }
            }
        }
    } finally {
        if ($null -ne $g) { try { $g.Dispose() } catch {} }
    }

    $script:HeroPortraitBitmapCache[$cacheKey] = $bmpOut
    return $bmpOut
}

if ($form) {
    $form.Add_FormClosing({
        try { Clear-HeroPortraitBitmapCache } catch {}
    })
}

$dgvInfo.Add_CellPainting({
        param($s, $e)
        if ($e.RowIndex -lt 0) { return }
        if ($e.ColumnIndex -eq 0 -and $script:InfoRowIconMap.ContainsKey($e.RowIndex)) {
            $e.Paint($e.CellBounds, [System.Windows.Forms.DataGridViewPaintParts]::All)
            $kind = $script:InfoRowIconMap[$e.RowIndex]
            $ico = [RoKWin32]::GetResourceIcon($kind, 18, $false)
            if ($ico) {
                $ix = $e.CellBounds.X + 6
                $iy = $e.CellBounds.Y + [int](($e.CellBounds.Height - 18) / 2)
                $e.Graphics.DrawImage($ico, $ix, $iy, 18, 18)
            }
            $e.Handled = $true
        }
        elseif ($e.ColumnIndex -eq 1 -and $e.RowIndex -eq 15 -and $null -ne $script:CurFarmedStats -and $script:CurFarmedStats.Count -gt 0) {
            $e.PaintBackground($e.ClipBounds, $true)
            $e.Paint($e.CellBounds, [System.Windows.Forms.DataGridViewPaintParts]::Border)
            $curX = $e.CellBounds.X + 5
            $cy = $e.CellBounds.Y + [int](($e.CellBounds.Height - 15) / 2)
            $ty = $e.CellBounds.Y + [int](($e.CellBounds.Height - 14) / 2)
            $fnt = $dgvInfo.DefaultCellStyle.Font
            $br = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(110, 231, 183))
            if ($script:CurFarmedTrips) {
                $brMuted = New-Object System.Drawing.SolidBrush $FgWhite
                $e.Graphics.DrawString($script:CurFarmedTrips, $fnt, $brMuted, [float]$curX, [float]$ty)
                $szP = $e.Graphics.MeasureString($script:CurFarmedTrips, $fnt)
                $curX += [int][Math]::Ceiling($szP.Width) + 2
                $brMuted.Dispose()
            }
            foreach ($pair in $script:CurFarmedStats) {
                if (($curX + 38) -gt $e.CellBounds.Right) { break }
                $ico = [RoKWin32]::GetResourceIcon($pair.Kind, 15, $false)
                if ($ico) {
                    $e.Graphics.DrawImage($ico, $curX, $cy, 15, 15)
                    $curX += 16
                }
                $txt = [string]$pair.Text
                $e.Graphics.DrawString($txt, $fnt, $br, [float]$curX, [float]$ty)
                $sz = $e.Graphics.MeasureString($txt, $fnt)
                $curX += [int][Math]::Ceiling($sz.Width) + 4
            }
            $br.Dispose()
            $e.Handled = $true
        }
        elseif ($e.ColumnIndex -eq 1 -and $e.RowIndex -eq 17 -and $null -ne $script:CurFarmActiveHeroes -and $script:CurFarmActiveHeroes.Count -gt 0) {
            $e.PaintBackground($e.ClipBounds, $true)
            $e.Paint($e.CellBounds, [System.Windows.Forms.DataGridViewPaintParts]::Border)
            $fnt = $dgvInfo.DefaultCellStyle.Font
            $brTxt = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(110, 231, 183))
            $sf = New-Object System.Drawing.StringFormat
            $sf.Trimming = [System.Drawing.StringTrimming]::EllipsisCharacter
            $sf.FormatFlags = [System.Drawing.StringFormatFlags]::NoWrap
            $penBorder = New-Object System.Drawing.Pen ([System.Drawing.Color]::FromArgb(71, 85, 105)), 1
            try {
                $valTxt = if ($null -ne $e.Value) { [string]$e.Value } else { "" }
                $txtRect = New-Object System.Drawing.RectangleF (($e.CellBounds.X + 5), ($e.CellBounds.Y + 3), [Math]::Max(20, ($e.CellBounds.Width - 10)), 17)
                $e.Graphics.DrawString($valTxt, $fnt, $brTxt, $txtRect, $sf)

                $iconSz = 22
                $gap = 4
                $startX = $e.CellBounds.X + 5
                $curX = $startX
                $curY = $e.CellBounds.Y + 22
                $maxRight = $e.CellBounds.Right - 4

                foreach ($hItem in $script:CurFarmActiveHeroes) {
                    if ($curX -gt $startX -and ($curX + $iconSz) -gt $maxRight) {
                        $curX = $startX
                        $curY += ($iconSz + $gap)
                    }
                    $pPath = if ($hItem -and $hItem.PortraitPath) { [string]$hItem.PortraitPath } else { "" }
                    $hBmp = Get-CachedHeroPortraitBitmap $pPath $iconSz
                    if ($null -ne $hBmp) {
                        $e.Graphics.DrawImage($hBmp, $curX, $curY, $iconSz, $iconSz)
                        $e.Graphics.DrawRectangle($penBorder, $curX, $curY, ($iconSz - 1), ($iconSz - 1))
                    }
                    $curX += ($iconSz + $gap)
                }
            } finally {
                $penBorder.Dispose()
                $sf.Dispose()
                $brTxt.Dispose()
            }
            $e.Handled = $true
        }
    })

function Sync-FarmInfoRow17Height {
    if ($dgvInfo -and (-not $dgvInfo.IsDisposed) -and $dgvInfo.Columns.Count -gt 1 -and $dgvInfo.Rows.Count -gt 17 -and $script:CurFarmActiveHeroes -and $script:CurFarmActiveHeroes.Count -gt 0) {
        $newH = Get-FarmInfoRowHeight $script:CurFarmActiveHeroes.Count $dgvInfo.Columns[1].Width $dgvInfo.RowTemplate.Height
        if ($dgvInfo.Rows[17].Height -ne $newH) {
            $dgvInfo.Rows[17].Height = $newH
        }
        $dgvInfo.InvalidateCell(1, 17)
    }
}

$dgvInfo.Add_ColumnWidthChanged({
        param($s, $e)
        if ($dgvInfo -and $dgvInfo.Columns.Count -gt 1 -and $dgvInfo.Rows.Count -gt 17 -and $script:CurFarmActiveHeroes -and $script:CurFarmActiveHeroes.Count -gt 0) {
            try {
                Sync-FarmInfoRow17Height
            } catch {
                if (((-not (Test-Path function:Test-ZigpShouldRunSync)) -or (-not (Test-ZigpShouldRunSync))) -and (Get-Command Schedule-ZigpUiTimerOnce -ErrorAction SilentlyContinue)) {
                    Schedule-ZigpUiTimerOnce "dgvinfo_row17_height" 15 { Sync-FarmInfoRow17Height }
                }
            }
        }
    })

$btnPauseLog = New-FlatButton (U "\u23f8 T\u1ea1m d\u1eebng ghi log") 1018 686 164 30 $BgPanel $FgWhite
$btnClearLog = New-FlatButton (U "\u2716 X\u00f3a log")               1188 686 148 30 $BgPanel $FgWhite
$form.Controls.Add($btnPauseLog)
$form.Controls.Add($btnClearLog)

$script:LogPaused = $false
$script:BotLogFile = Join-Path $LogsRoot "bot_activity.log"
function Append-BotLogBatchToDisk([string]$batchText) {
    if (-not $batchText) { return }
    try {
        if ([System.IO.File]::Exists($script:BotLogFile)) {
            $fi = New-Object System.IO.FileInfo($script:BotLogFile)
            if ($fi.Length -gt 2097152) {
                $bakLog = Join-Path $LogsRoot "bot_activity.1.log"
                if ([System.IO.File]::Exists($bakLog)) { [System.IO.File]::Delete($bakLog) }
                [System.IO.File]::Move($script:BotLogFile, $bakLog)
            }
        }
        [System.IO.File]::AppendAllText($script:BotLogFile, $batchText, [System.Text.Encoding]::UTF8)
    } catch {}
}

$script:DeferredDiskLogLines = New-Object System.Collections.Generic.List[string]

function Flush-QueuedAppLogs {
    if (-not ("RoKAsyncEngine" -as [type])) { return }
    if ((Test-Path function:Test-ZigpIsUiThread) -and (-not (Test-ZigpIsUiThread))) { return }
    $queued = [RoKAsyncEngine]::DrainLogs(256)
    $diskSb = New-Object System.Text.StringBuilder
    if ($script:DeferredDiskLogLines.Count -gt 0) {
        foreach ($dl in $script:DeferredDiskLogLines) { [void]$diskSb.Append($dl) }
        $script:DeferredDiskLogLines.Clear()
    }
    if ($queued -and $queued.Length -gt 0 -and (-not $script:LogPaused)) {
        $sbLog = New-Object System.Text.StringBuilder
        foreach ($qLn in $queued) {
            if ([string]::IsNullOrEmpty($qLn)) { continue }
            $normLn = ($qLn -replace '\r?\n$', '')
            [void]$sbLog.Append($normLn)
            [void]$sbLog.Append("`r`n")
        }
        $joined = $sbLog.ToString()
        if ($joined) {
            if ($txtLog -and (-not $txtLog.IsDisposed)) {
                if ($txtLog.TextLength -gt 48000) {
                    $txtLog.Text = $txtLog.Text.Substring($txtLog.TextLength - 24000)
                    $txtLog.SelectionStart = $txtLog.TextLength
                }
                $txtLog.AppendText($joined)
            }
            [void]$diskSb.Append($joined)
        }
    }
    if ($diskSb.Length -gt 0) {
        Append-BotLogBatchToDisk ($diskSb.ToString())
    }
}

function Write-AppLog([string]$boxName, [string]$msg) {
    if ($script:LogPaused) { return }
    $ts = (Get-Date).ToString("HH:mm:ss")
    $line = "[$ts] [$boxName] $msg`r`n"
    if ((Test-Path function:Test-ZigpIsUiThread) -and (-not (Test-ZigpIsUiThread))) {
        if ("RoKAsyncEngine" -as [type]) {
            [RoKAsyncEngine]::EnqueueLog($line)
        }
        return
    }
    if ($txtLog -and (-not $txtLog.IsDisposed)) {
        if ($txtLog.TextLength -gt 48000) {
            $txtLog.Text = $txtLog.Text.Substring($txtLog.TextLength - 24000)
            $txtLog.SelectionStart = $txtLog.TextLength
        }
        $txtLog.AppendText($line)
    }
    if ((Test-Path function:Test-ZigpShouldRunSync) -and (Test-ZigpShouldRunSync)) {
        Flush-QueuedAppLogs
        Append-BotLogBatchToDisk $line
    } else {
        [void]$script:DeferredDiskLogLines.Add($line)
    }
}

function Sync-FuncRowState($rowObj, [bool]$active, [string]$gearTip) {
    if ($null -eq $rowObj) { return }
    $changedAct = (-not $rowObj.ContainsKey("_LastAct")) -or ([bool]$rowObj._LastAct -ne $active)
    $changedTip = (-not $rowObj.ContainsKey("_LastTip")) -or ([string]$rowObj._LastTip -ne $gearTip)
    if (-not $changedAct -and (-not $changedTip)) { return }
    if ($changedAct) {
        $rowObj["_LastAct"] = $active
        $rowBg = if ($active) { [System.Drawing.Color]::FromArgb(16, 36, 62) } else { $BgGrid }
        if ($null -ne $rowObj.RowPanel) { $rowObj.RowPanel.BackColor = $rowBg }
        if ($null -ne $rowObj.CheckBox) {
            $rowObj.CheckBox.BackColor = $rowBg
            $rowObj.CheckBox.Invalidate()
        }
        if ($null -ne $rowObj.GearButton) {
            $rowObj.GearButton.BackColor = $rowBg
            $rowObj.GearButton.IsRowActive = $active
        }
    }
    if ($changedTip -and ($null -ne $rowObj.GearButton)) {
        $rowObj["_LastTip"] = $gearTip
        $uiToolTip.SetToolTip($rowObj.GearButton, $gearTip)
    }
}

function Update-LeftFuncCards([switch]$StateOnly) {
    if ($StateOnly) {
        $pairs = @(
            @($farmRow,       $chkAutoFarm),
            @($marketRow,     $chkAutoMarket),
            @($autoUseRow,    $chkAutoUse),
            @($barbRow,       $chkAutoBarb),
            @($scoutCaveRow,  $chkExploreFogCave),
            @($trainRow,      $chkAutoTrain),
            @($cmdRow,        $chkAutoCommander),
            @($riftRow,       $chkAutoRift),
            @($buildRow,      $chkAutoBuild),
            @($researchRow,   $chkAutoResearch),
            @($alliBuildRow,  $chkAutoAllianceBuild),
            @($alliRow,       $chkAutoAlliance),
            @($clanRow,       $chkAutoClan),
            @($rotateCharRow, $chkRotateChars),
            @($createAccRow,  $chkCreateAccPhone),
            @($eventGiftRow,  $chkAutoEvent)
        )
        foreach ($pr in $pairs) {
            $rObj = $pr[0]
            $cObj = $pr[1]
            if ($null -eq $rObj -or $null -eq $cObj) { continue }
            $actNow = [bool]$cObj.Checked
            if ((-not $rObj.ContainsKey("_LastAct")) -or ([bool]$rObj._LastAct -ne $actNow)) {
                $rObj["_LastAct"] = $actNow
                $rowBg = if ($actNow) { [System.Drawing.Color]::FromArgb(16, 36, 62) } else { $BgGrid }
                if ($null -ne $rObj.RowPanel) { $rObj.RowPanel.BackColor = $rowBg }
                if ($null -ne $rObj.CheckBox) {
                    $rObj.CheckBox.BackColor = $rowBg
                    $rObj.CheckBox.Invalidate()
                }
                if ($null -ne $rObj.GearButton) {
                    $rObj.GearButton.BackColor = $rowBg
                    $rObj.GearButton.IsRowActive = $actNow
                }
            }
        }
        foreach ($g in $script:FuncGroupList) {
            $tot = $g.Items.Count
            $act = 0
            foreach ($it in $g.Items) {
                if ($it.CheckBox -and $it.CheckBox.Checked) { $act++ }
            }
            $cntTxt = "$act/$tot"
            if ([string]$g.CountLabel.Text -ne $cntTxt) {
                $g.CountLabel.Text = $cntTxt
                if ($act -gt 0) {
                    $g.CountLabel.ForeColor = [System.Drawing.Color]::FromArgb(110, 231, 183)
                    $g.HeaderPanel.BackColor = [System.Drawing.Color]::FromArgb(16, 30, 52)
                } else {
                    $g.CountLabel.ForeColor = $FgMuted
                    $g.HeaderPanel.BackColor = [System.Drawing.Color]::FromArgb(12, 19, 32)
                }
            }
        }
        return
    }

    $farmSum = if (Test-Path function:Get-FarmHarvestConfigSummaryText) { Get-FarmHarvestConfigSummaryText } else { Get-FarmConfigSummaryText }
    $useSum  = if (Test-Path function:Get-AutoUseGiftConfigSummaryText) { Get-AutoUseGiftConfigSummaryText } else { Get-AutoUseConfigSummaryText }
    $scSum   = if (Test-Path function:Get-ScoutCaveConfigSummaryText) { Get-ScoutCaveConfigSummaryText } else { Get-CaveConfigSummaryText }

    Sync-FuncRowState $farmRow      ([bool]$chkAutoFarm.Checked)        ((U "[Khai Th\u00e1c] C\u00e0i \u0111\u1eb7t Auto \u0110i Farm & Thu Ho\u1ea1ch (G\u1ea7n nh\u1ea5t): ") + $farmSum)
    Sync-FuncRowState $marketRow    ([bool]$chkAutoMarket.Checked)      ((U "[Khai Th\u00e1c] C\u00e0i \u0111\u1eb7t Auto Ch\u1ee3 (Th\u01b0\u01a1ng Nh\u00e2n): ") + (Get-MarketConfigSummaryText))
    Sync-FuncRowState $autoUseRow   ([bool]$chkAutoUse.Checked)         ((U "[Khai Th\u00e1c] C\u00e0i \u0111\u1eb7t Auto S\u1eed D\u1ee5ng & Nh\u1eadn Qu\u00e0: ") + $useSum)

    Sync-FuncRowState $barbRow      ([bool]$chkAutoBarb.Checked)        ((U "[Qu\u00e2n \u0110\u1ed9i] C\u00e0i \u0111\u1eb7t Auto \u0110\u00e1nh Qu\u00e1i & Nh\u1eadn Qu\u00e0: ") + (Get-BarbConfigSummaryText))
    Sync-FuncRowState $scoutCaveRow ([bool]$chkExploreFogCave.Checked)  ((U "[Qu\u00e2n \u0110\u1ed9i] C\u00e0i \u0111\u1eb7t D\u00f2 S\u01b0\u01a1ng & D\u00f2 Hang: ") + $scSum)
    Sync-FuncRowState $trainRow     ([bool]$chkAutoTrain.Checked)       ((U "[Qu\u00e2n \u0110\u1ed9i] C\u00e0i \u0111\u1eb7t Auto Luy\u1ec7n & Nh\u1eadn L\u00ednh: ") + (Get-TrainConfigSummaryText))
    Sync-FuncRowState $cmdRow       ([bool]$chkAutoCommander.Checked)   ((U "[Qu\u00e2n \u0110\u1ed9i] C\u00e0i \u0111\u1eb7t Auto Ch\u1ec9 Huy: ") + (Get-CommanderConfigSummaryText))
    Sync-FuncRowState $riftRow      ([bool]$chkAutoRift.Checked)        ((U "[Qu\u00e2n \u0110\u1ed9i] C\u00e0i \u0111\u1eb7t PB Con \u0110\u01b0\u1eddng B\u00e1o Th\u00f9 (Max M\u00e0n ") + $script:RiftConfig.MaxStage + ")")

    Sync-FuncRowState $buildRow    ([bool]$chkAutoBuild.Checked)     ((U "[X\u00e2y D\u1ef1ng] C\u00e0i \u0111\u1eb7t Auto X\u00e2y: ") + (Get-BuildConfigSummaryText))
    Sync-FuncRowState $researchRow ([bool]$chkAutoResearch.Checked)  ((U "[X\u00e2y D\u1ef1ng] C\u00e0i \u0111\u1eb7t Nghi\u00ean C\u1ee9u Theo L\u1ecbch: ") + (Get-ResearchConfigSummaryText))
    $abSumTxt = if (Get-Command Format-AllianceBuildConfigSummaryText -ErrorAction SilentlyContinue) {
        Format-AllianceBuildConfigSummaryText $(if ($script:SelectedAccName) { $script:SelectedAccName } else { "" })
    } else { "" }
    $abLiveSuffix = ""
    if (Get-Command Get-RunningAccountProcesses -ErrorAction SilentlyContinue) {
        $abRunMap = Get-RunningAccountProcesses $false
        if ($abRunMap -and $abRunMap.Count -gt 0) {
            $abBoxKey = if ($script:SelectedAccName -and $abRunMap.ContainsKey($script:SelectedAccName)) {
                $script:SelectedAccName
            } else {
                @($abRunMap.Keys | Sort-Object)[0]
            }
            if ($abBoxKey -and (Get-Command Get-BoxScoutSaveState -ErrorAction SilentlyContinue)) {
                $abBoxSv = Get-BoxScoutSaveState $abBoxKey
                if ($abBoxSv -and $abBoxSv.AlliBuildStatus) {
                    $abLiveSuffix = " | ${abBoxKey}: $($abBoxSv.AlliBuildStatus)"
                }
            }
        }
    }
    Sync-FuncRowState $alliBuildRow ([bool]$chkAutoAllianceBuild.Checked) ((U "[X\u00e2y D\u1ef1ng] C\u00e0i \u0111\u1eb7t <X\u00e2y Li\u00ean Minh>: ") + $abSumTxt + $abLiveSuffix)

    Sync-FuncRowState $alliRow       ([bool]$chkAutoAlliance.Checked)    ((U "[Li\u00ean Minh] C\u00e0i \u0111\u1eb7t Auto Li\u00ean Minh: ") + (Get-AllianceConfigSummaryText))
    Sync-FuncRowState $clanRow       ([bool]$chkAutoClan.Checked)        ((U "[Li\u00ean Minh] T\u1ef1 t\u1ea1o & M\u1eddi LM c\u00f9ng Server: ") + (Get-ClanConfigSummaryText))
    Sync-FuncRowState $rotateCharRow ([bool]$chkRotateChars.Checked)     ((U "[Nh\u00e2n V\u1eadt] Xoay 2 NV c\u00f9ng Server: ") + (Get-CharRotationSummaryText))
    Sync-FuncRowState $createAccRow  ([bool]$chkCreateAccPhone.Checked)  ((U "[T\u1ea1o Box] T\u1ea1o h\u00e0ng lo\u1ea1t Box TK Kh\u00e1ch: ") + (Get-CreateAccountConfigSummaryText))
    Sync-FuncRowState $eventGiftRow ([bool]$chkAutoEvent.Checked)       (U "[Event] T\u1ef1 \u0111\u1ed9ng nh\u1eadn h\u1ebft qu\u00e0 trong Regular Events & Claim Commanders")

    foreach ($g in $script:FuncGroupList) {
        $tot = $g.Items.Count
        $act = 0
        foreach ($it in $g.Items) {
            if ($it.CheckBox -and $it.CheckBox.Checked) { $act++ }
        }
        $cntTxt = "$act/$tot"
        if ([string]$g.CountLabel.Text -ne $cntTxt) {
            $g.CountLabel.Text = $cntTxt
            if ($act -gt 0) {
                $g.CountLabel.ForeColor = [System.Drawing.Color]::FromArgb(110, 231, 183)
                $g.HeaderPanel.BackColor = [System.Drawing.Color]::FromArgb(16, 30, 52)
            }
            else {
                $g.CountLabel.ForeColor = $FgMuted
                $g.HeaderPanel.BackColor = [System.Drawing.Color]::FromArgb(12, 19, 32)
            }
        }
    }
}

# ==============================================================================
# 3-STAGE REAL DATA BINDING:
#   [BOX / CAU HINH] -> [NHAN VAT] -> [THONG TIN NHAN VAT] & [TONG TAI NGUYEN]
# ==============================================================================
$script:SelectedAccName = ""
$script:SelectedRoleId = ""
$script:IsUpdatingGrids = $false
$script:LastLogLineMap = @{}
$script:TotalRssAllBoxes = @{ Food = 0L; Wood = 0L; Stone = 0L; Gold = 0L; Gem = 0L }

function Update-TotalResourceGrid($curRep) {
    $totF = Format-RoKNumber $script:TotalRssAllBoxes.Food
    $totW = Format-RoKNumber $script:TotalRssAllBoxes.Wood
    $totS = Format-RoKNumber $script:TotalRssAllBoxes.Stone
    $totG = Format-RoKNumber $script:TotalRssAllBoxes.Gold
    $totM = Format-RoKNumber $script:TotalRssAllBoxes.Gem

    $curF = if ($curRep) { Format-RoKNumber $curRep.Food }  else { "0" }
    $curW = if ($curRep) { Format-RoKNumber $curRep.Wood }  else { "0" }
    $curS = if ($curRep) { Format-RoKNumber $curRep.Stone } else { "0" }
    $curG = if ($curRep) { Format-RoKNumber $curRep.Gold }  else { "0" }
    $curM = if ($curRep) { Format-RoKNumber $curRep.Gem }   else { "0" }

    $r0 = $dgvRss.Rows[0]
    if ([string]$r0.Cells[1].Value -ne $totF) { $r0.Cells[1].Value = $totF }
    if ([string]$r0.Cells[2].Value -ne $totW) { $r0.Cells[2].Value = $totW }
    if ([string]$r0.Cells[3].Value -ne $totS) { $r0.Cells[3].Value = $totS }
    if ([string]$r0.Cells[4].Value -ne $totG) { $r0.Cells[4].Value = $totG }
    if ([string]$r0.Cells[5].Value -ne $totM) { $r0.Cells[5].Value = $totM }

    $r1 = $dgvRss.Rows[1]
    $accLabel = if ($script:SelectedAccName) { $script:SelectedAccName } else { (U "Acc \u0111ang ch\u1ecdn") }
    if ([string]$r1.Cells[0].Value -ne $accLabel) { $r1.Cells[0].Value = $accLabel }
    if ([string]$r1.Cells[1].Value -ne $curF) { $r1.Cells[1].Value = $curF }
    if ([string]$r1.Cells[2].Value -ne $curW) { $r1.Cells[2].Value = $curW }
    if ([string]$r1.Cells[3].Value -ne $curS) { $r1.Cells[3].Value = $curS }
    if ([string]$r1.Cells[4].Value -ne $curG) { $r1.Cells[4].Value = $curG }
    if ([string]$r1.Cells[5].Value -ne $curM) { $r1.Cells[5].Value = $curM }
}

function Update-InfoGridRows($rows, [int]$highlightMode = 0) {
    $dgvInfo.SuspendLayout()
    try {
    if ($dgvInfo.Rows.Count -ne $rows.Count) {
        $dgvInfo.Rows.Clear()
        for ($i = 0; $i -lt $rows.Count; $i++) {
            $r = $rows[$i]
            [void]$dgvInfo.Rows.Add($r[0], $r[1])
        }
    }
    else {
        for ($i = 0; $i -lt $rows.Count; $i++) {
            $r = $rows[$i]
            $rowObj = $dgvInfo.Rows[$i]
            if ([string]$rowObj.Cells[0].Value -ne [string]$r[0]) { $rowObj.Cells[0].Value = $r[0] }
            if ([string]$rowObj.Cells[1].Value -ne [string]$r[1]) { $rowObj.Cells[1].Value = $r[1] }
        }
    }
    if ($highlightMode -eq 1 -and $dgvInfo.Rows.Count -gt 2) {
        $c = $dgvInfo.Rows[1].Cells["Value"]
        if ($null -ne $c -and $null -ne $c.Style) {
            $bTag = if ($null -ne $script:LastEmptyInfoBadge) { [int]$script:LastEmptyInfoBadge } else { 0 }
            if ($bTag -eq 4) {
                $c.Style.BackColor = [System.Drawing.Color]::FromArgb(76, 19, 27)
                $c.Style.ForeColor = [System.Drawing.Color]::FromArgb(254, 202, 202)
            } elseif ($bTag -eq 3) {
                $c.Style.BackColor = [System.Drawing.Color]::FromArgb(66, 42, 11)
                $c.Style.ForeColor = [System.Drawing.Color]::FromArgb(254, 240, 138)
            } elseif ($bTag -eq 1) {
                $c.Style.BackColor = [System.Drawing.Color]::FromArgb(16, 38, 74)
                $c.Style.ForeColor = [System.Drawing.Color]::FromArgb(191, 219, 254)
            } else {
                $c.Style.BackColor = $StatusWait
                $c.Style.ForeColor = $FgWhite
            }
        }
    }
    elseif ($highlightMode -eq 2 -and $dgvInfo.Rows.Count -gt 10) {
        # Highlight ID Nhan Vat (row 1) and Trang thai Box/Game (row 9) + 4 Resources (rows 10..13)
        $cId = $dgvInfo.Rows[1].Cells["Value"]
        if ($null -ne $cId -and $null -ne $cId.Style) {
            $cId.Style.ForeColor = $StatusYellow
            $cId.Style.SelectionForeColor = $StatusYellow
        }

        $cCh = $dgvInfo.Rows[4].Cells["Value"]
        if ($null -ne $cCh -and $null -ne $cCh.Style) {
            $cCh.Style.ForeColor = [System.Drawing.Color]::FromArgb(56, 189, 248)
            $cCh.Style.SelectionForeColor = [System.Drawing.Color]::FromArgb(56, 189, 248)
        }

        $cSt = $dgvInfo.Rows[9].Cells["Value"]
        if ($null -ne $cSt -and $null -ne $cSt.Style) {
            $bReal = if ($null -ne $script:LastRealInfoBadge) { [int]$script:LastRealInfoBadge } else { 2 }
            if ($bReal -eq 4) {
                $stBg = [System.Drawing.Color]::FromArgb(76, 19, 27)
                $stFg = [System.Drawing.Color]::FromArgb(254, 202, 202)
            } elseif ($bReal -eq 3) {
                $stBg = [System.Drawing.Color]::FromArgb(66, 42, 11)
                $stFg = [System.Drawing.Color]::FromArgb(254, 240, 138)
            } elseif ($bReal -eq 1) {
                $stBg = [System.Drawing.Color]::FromArgb(16, 38, 74)
                $stFg = [System.Drawing.Color]::FromArgb(191, 219, 254)
            } else {
                $stBg = $StatusGreen
                $stFg = [System.Drawing.Color]::FromArgb(110, 231, 183)
            }
            $cSt.Style.BackColor = $stBg
            $cSt.Style.ForeColor = $stFg
            $cSt.Style.SelectionBackColor = $stBg
            $cSt.Style.SelectionForeColor = $stFg
        }

        for ($rIdx = 10; $rIdx -le 13; $rIdx++) {
            $cRss = $dgvInfo.Rows[$rIdx].Cells["Value"]
            $cRss.Style.ForeColor = [System.Drawing.Color]::FromArgb(250, 204, 21)
            $cRss.Style.SelectionForeColor = [System.Drawing.Color]::FromArgb(250, 204, 21)
        }
        if ($dgvInfo.Rows.Count -gt 14) {
            $cGem = $dgvInfo.Rows[14].Cells["Value"]
            $cGem.Style.ForeColor = [System.Drawing.Color]::FromArgb(251, 113, 133)
            $cGem.Style.SelectionForeColor = [System.Drawing.Color]::FromArgb(251, 113, 133)
        }
        if ($dgvInfo.Rows.Count -gt 15) {
            $dgvInfo.InvalidateCell(1, 15)
        }
    }
    } finally {
        $dgvInfo.ResumeLayout()
    }
}

function Show-EmptyCharacterDetails($accName, $rep, $entry, $runningInfo = $null) {
    $script:InfoRowIconMap = @{}
    $script:CurFarmedStats = $null
    $script:CurFarmActiveHeroes = @()
    if ($dgvInfo -and $dgvInfo.Rows.Count -gt 17) {
        $dgvInfo.Rows[17].Height = $dgvInfo.RowTemplate.Height
        $dgvInfo.Rows[17].Cells[1].ToolTipText = ""
    }
    Update-TotalResourceGrid $rep
    if (-not $accName) {
        $script:LastEmptyInfoBadge = 0
        Update-InfoGridRows @(, @((U "Tr\u1ea1ng th\u00e1i"), (U "Ch\u01b0a c\u00f3 Box n\u00e0o"))) 0
        return
    }
    $isRunEmpty = ($null -ne $runningInfo)
    $uStEmpty = Resolve-BoxUnifiedLiveStatus -AccName $accName -Entry $entry -Rep $rep -IsRunning $isRunEmpty -RunProcInfo $runningInfo
    $script:LastEmptyInfoBadge = [int]$uStEmpty.BadgeMode

    $isExistingEmpty = $entry -and (([string]$entry.OnboardingMode -eq "EXISTING") -or (-not [string]::IsNullOrWhiteSpace([string]$entry.Username)))
    $guestDispEmpty = if ($isExistingEmpty) {
        $mU = if ($entry.Username) {
            if (Get-Command Get-MaskedUsernameDisplay -ErrorAction SilentlyContinue) { Get-MaskedUsernameDisplay ([string]$entry.Username) } else { [string]$entry.Username }
        } else { "TK/MK" }
        $stE = if ($entry.LoginStatus) { " [" + [string]$entry.LoginStatus + "]" } else { "" }
        if ($rep -and $rep.AppUid) { "$mU #$($rep.AppUid)$stE" } else { "$mU$stE" }
    } elseif ($rep -and $rep.AppUid) {
        (U "TK Kh\u00e1ch #") + $rep.AppUid
    } else {
        (U "TK Kh\u00e1ch (M\u1edbi - Kh\u00f4ng TK/MK)")
    }
    $ramEmpStr = if ($isRunEmpty) { "$($runningInfo.RamMB) MB (PID $($runningInfo.PID))" } else { (U "0 MB (\u0110\u00e3 t\u1eaft)") }
    $boxVerLabelEmpty = Get-RoKGameVersionLabel (Resolve-BoxGameVersion $accName) $false
    $rows = @(
        @("Box", $accName),
        @((U "Tr\u1ea1ng th\u00e1i Box"), $uStEmpty.StatusText),
        @((U "Phi\u00ean b\u1ea3n Game"), $boxVerLabelEmpty),
        @((U "Proxy & M\u1ea1ng"), $uStEmpty.ProxyDetail),
        @((U "T\u00e0i kho\u1ea3n"), $guestDispEmpty),
        @((U "Token \u0110\u0103ng nh\u1eadp"), $(if ($rep -and $rep.HasLoginToken) { (U "\u0110\u00e3 l\u01b0u Token") } else { (U "Ch\u01b0a c\u00f3 Token (T\u1ef1 v\u00e0o khi m\u1edf)") })),
        @((U "RAM / Ti\u1ebfn tr\u00ecnh"), $ramEmpStr),
        @((U "Dung l\u01b0\u1ee3ng Save"), "$(if ($rep) { $rep.SaveSizeMB } else { 0 }) MB"),
        @("IDFA Box", $(if ($entry) { $entry.Idfa } else { "--" })),
        @("GID Box", $(if ($entry) { $entry.Gid } else { "--" })),
        @((U "Ghi ch\u00fa"), $(if ($entry) { $entry.Label } else { "" }))
    )
    Update-InfoGridRows $rows 1
}

function Show-RealCharacterDetails($accName, $charObj, $rep, $entry, $runningInfo) {
    if (-not $charObj) {
        Show-EmptyCharacterDetails $accName $rep $entry $runningInfo
        return
    }
    $script:SelectedRoleId = [string]$charObj.RoleId
    $script:InfoRowIconMap = @{
        10 = "food"
        11 = "wood"
        12 = "stone"
        13 = "gold"
        14 = "gem"
        19 = "gift"
        20 = "scout"
        25 = "infantry"
        26 = "commander"
        27 = "cityhall"
        28 = "research"
        29 = "alliance"
    }
    Update-TotalResourceGrid $rep

    $isRun = ($null -ne $runningInfo)
    $ramStr = if ($isRun) { "$($runningInfo.RamMB) MB (PID $($runningInfo.PID))" } else { (U "0 MB (\u0110\u00e3 t\u1eaft)") }
    if ($rep.LuaMemoryKB) { $ramStr += " | Lua: $($rep.LuaMemoryKB)" }

    $heroNameList = @()
    if ($charObj.HeroIds) {
        foreach ($hidItem in $charObj.HeroIds) {
            $ci = Get-CommanderCatalogInfo ([int]$hidItem)
            $heroNameList += $ci.Name
        }
    }
    $heroListStr = if ($charObj.HeroCount -gt 0) { "$($charObj.HeroCount) " + (U "t\u01b0\u1edbng: ") + ($heroNameList -join ', ') } else { "0" }
    $mailStr = if ($rep.MailCount -gt 0) { "$($rep.MailCount) " + (U "th\u01b0 (Ch\u01b0a \u0111\u1ecdc: ") + "$($rep.UnreadMailCount))" } else { (U "0 th\u01b0") }
    $uLiveReal = Resolve-BoxUnifiedLiveStatus -AccName $accName -Entry $entry -Rep $rep -IsRunning $isRun -RunProcInfo $runningInfo
    $script:LastRealInfoBadge = [int]$uLiveReal.BadgeMode
    $actStr = $uLiveReal.StatusText
    $proxyRealStr = $uLiveReal.ProxyDetail

    $svScout = Get-BoxScoutSaveState $accName
    $scoutCntStr = "$($svScout.ActiveScouts)/$($svScout.RealScoutLimit) " + (U "l\u00ednh (R\u1ea3nh: ") + $svScout.IdleScouts + ")"
    $s0 = if ($svScout.ScoutDetails.Count -gt 0) { $svScout.ScoutDetails[0] } else { $null }
    $s0DetailStr = if ($s0) {
        $rS = if ($s0.RemainingSec -gt 0) { (U " - C\u00f2n ") + $s0.RemainingSec + "s" } else { "" }
        $pS = if ($s0.Pos -ne "") { " (" + $s0.Pos + ")" } else { "" }
        $s0.StateText + $rS + $pS
    }
    else { "--" }
    $fogPctStr = if ($svScout.LastExplorePct -ne "") {
        $svScout.LastExplorePct + (U " (\u0110\u00e3 \u0111i\u1ec1u: ") + $svScout.FogClicks + (U " l\u01b0\u1ee3t)")
    }
    else { "--" }
    $caveProgStr = if ($svScout.CaveDiscovered -gt 0 -or $svScout.VilDiscovered -gt 0 -or $svScout.CaveTotalMap -gt 0) {
        $cLimPart = if ($svScout.CaveScoutLimit -gt 0) { (U "L\u00ednh ") + "$($svScout.CaveActiveScouts)/$($svScout.CaveScoutLimit) | " } else { "" }
        $vPart    = if ($svScout.VilDiscovered -gt 0) { (U " | L\u00e0ng: ") + "$($svScout.VilVisited)/$($svScout.VilDiscovered)" } else { "" }
        $cLimPart + "$($svScout.CaveInvestigated)/$($svScout.CaveDiscovered) " + (U "hang (Ch\u1edd: ") + "$($svScout.CavePending))" + $vPart
    }
    elseif ($svScout.LastCaveDesc -ne "") {
        $svScout.LastCaveDesc
    }
    else { "--" }
    $farmMarchStr = "$($svScout.FarmActiveMarches)/$($svScout.FarmMaxMarches) " + (U "\u0111\u1ea1o (L\u00ednh r\u1ea3nh: ") + (Format-RoKNumber $svScout.FarmIdleUnits) + ")"
    $farmNodeStr = if ($svScout.LastFarmDesc -ne "") { $svScout.LastFarmDesc } else { "--" }
    $farmDispModel = if (Get-Command Get-FarmGatheringCommanderDisplayModel -ErrorAction SilentlyContinue) {
        Get-FarmGatheringCommanderDisplayModel $svScout
    } else {
        $null
    }
    $script:CurFarmActiveHeroes = if ($farmDispModel -and $farmDispModel.Commanders) { @($farmDispModel.Commanders) } else { @() }
    $cityReapStr = if ($svScout.ReapCount -gt 0 -and $svScout.LastReapDesc -ne "") {
        "$($svScout.ReapCount) " + (U "l\u01b0\u1ee3t - ") + $svScout.LastReapDesc
    }
    elseif ($svScout.ReapTotalBld -gt 0) {
        "$($svScout.ReapTotalBld) " + (U "nh\u00e0 s\u1ea3n xu\u1ea5t (\u0110ang ch\u1edd \u0111\u1ee7 s\u1ea3n l\u01b0\u1ee3ng)")
    }
    else { "--" }
    $trainStatStr = if ($svScout.TrainTotalBld -gt 0 -and $svScout.TrainDetailSummary -ne "") {
        "$($svScout.TrainActiveBld)/$($svScout.TrainTotalBld) " + (U "nh\u00e0: ") + $svScout.TrainDetailSummary
    }
    elseif ($svScout.LastTrainDesc -ne "") {
        $svScout.LastTrainDesc + (U " (Nh\u1eadn: ") + "$($svScout.TrainCollectCnt) | " + (U "Luy\u1ec7n: ") + "$($svScout.TrainStartCnt))"
    }
    else { "--" }
    $buildStatStr = if ($svScout.BuildChLv -gt 0) {
        Format-BuildStatusSummary $svScout
    }
    elseif ($svScout.LastBuildDesc -ne "") {
        $svScout.LastBuildDesc
    }
    else { "--" }
    $techStatStr = if ($svScout.TechCampusLv -gt 0 -or $svScout.TechStatus) {
        Format-ResearchStatusSummary $svScout
    }
    elseif ($svScout.LastTechDesc -ne "") {
        $svScout.LastTechDesc
    }
    else { "--" }
    $cmdStatStr = Format-CommanderAndRiftStatusSummary $svScout ([int]$charObj.HeroCount)
    $giftStatStr = Format-GiftStatusSummary $svScout
    $alliStatStr = Format-AllianceStatusSummary $svScout

    $useCharSnap = ($charObj.HasSnapshot -eq $true)
    $isSameActive = (-not $rep.ActiveRoleId -or [string]$charObj.RoleId -eq [string]$rep.ActiveRoleId)
    $effGovName = if ($charObj.GovernorName) { $charObj.GovernorName } elseif ($isSameActive -and $rep.GovernorName) { $rep.GovernorName } else { "" }
    $effPower = if ($charObj.Power -gt 0) { [long]$charObj.Power } elseif ($isSameActive -and $rep.Power -gt 0) { [long]$rep.Power } else { 0L }
    $effVip = if ($useCharSnap) { [int]$charObj.VipLevel } elseif ($isSameActive) { [int]$rep.VipLevel } else { 0 }
    $effApCur = if ($useCharSnap) { [int]$charObj.ApCurrent } elseif ($isSameActive) { [int]$rep.ApCurrent } else { 1000 }
    $effApMax = if ($useCharSnap -and $charObj.ApMax -gt 0) { [int]$charObj.ApMax } elseif ($isSameActive -and $rep.ApMax -gt 0) { [int]$rep.ApMax } else { 1000 }
    $effAlly = if ($charObj.AllianceName) { $charObj.AllianceName } elseif ($isSameActive -and $rep.AllianceName) { $rep.AllianceName } else { "" }
    $effCiv = if ($useCharSnap -and $charObj.CivilizationId -gt 0) { [int]$charObj.CivilizationId } elseif ($isSameActive) { [int]$rep.CivilizationId } else { 0 }
    $effFood = if ($useCharSnap) { [long]$charObj.Food } elseif ($isSameActive) { [long]$rep.Food } else { 0L }
    $effWood = if ($useCharSnap) { [long]$charObj.Wood } elseif ($isSameActive) { [long]$rep.Wood } else { 0L }
    $effStone = if ($useCharSnap) { [long]$charObj.Stone } elseif ($isSameActive) { [long]$rep.Stone } else { 0L }
    $effGold = if ($useCharSnap) { [long]$charObj.Gold } elseif ($isSameActive) { [long]$rep.Gold } else { 0L }
    $effGem = if ($useCharSnap) { [long]$charObj.Gem } elseif ($isSameActive) { [long]$rep.Gem } else { 0L }

    $govNameStr = if ($effGovName) { $effGovName } else { (U "Th\u1ed1ng \u0110\u1ed1c #") + $charObj.RoleId }
    $powerStr = if ($effPower -gt 0) { Format-RoKNumberFull $effPower } else { (U "\u0110ang c\u1eadp nh\u1eadt khi v\u00e0o Game") }
    $vipApStr = if ($effPower -gt 0 -or $effVip -gt 0) { "VIP $effVip | AP: $effApCur/$effApMax" } else { "VIP 0 | AP: 1000/1000" }
    $allyStr = if ($effAlly) { $effAlly } else { (U "(Ch\u01b0a v\u00e0o Li\u00ean minh)") }
    $civStr = Get-RoKCivilizationName $effCiv

    $uidDispStr = if ($charObj.OwnerAppUid) {
        if ($rep.AppUid -and $charObj.OwnerAppUid -ne $rep.AppUid) {
            "$($charObj.OwnerAppUid) " + $(if ($charObj.HasSavedSdkSession) { (U "(\u0110\u00e3 l\u01b0u phi\u00ean t\u1ef1 \u0111\u1ed5i)") } else { (U "(Kh\u00e1c UID \u0111ang m\u1edf: ") + $rep.AppUid + ")" })
        }
        elseif (-not $rep.HasLoginToken -and $charObj.HasSavedSdkSession) {
            "$($charObj.OwnerAppUid) " + (U "(\u0110\u00e3 c\u1ea5t an to\u00e0n - nh\u1ea5n Ch\u1ecdn \u0111\u1ec3 n\u1ea1p)")
        }
        else {
            "$($charObj.OwnerAppUid) " + (U "(\u0110ang k\u00edch ho\u1ea1t)")
        }
    }
    elseif ($charObj.KnownNotOwnedByActiveUid -eq $true) {
        (U "TK Lilith kh\u00e1c UID ") + $rep.AppUid + (U " (S\u1ebd m\u1edf \u0110N 1 l\u1ea7n)")
    }
    elseif ($rep.AppUid) {
        $rep.AppUid
    }
    else {
        U "Ch\u1edd \u0111\u0103ng nh\u1eadp 1 l\u1ea7n \u0111\u1ec3 nh\u1edb v\u0129nh vi\u1ec5n"
    }

    if ($rep.FarmedMailCount -gt 0) {
        $fPairs = @()
        if ($rep.FarmedFood -gt 0) { $fPairs += @{ Kind = "food"; Text = (Format-RoKNumber $rep.FarmedFood) } }
        if ($rep.FarmedWood -gt 0) { $fPairs += @{ Kind = "wood"; Text = (Format-RoKNumber $rep.FarmedWood) } }
        if ($rep.FarmedStone -gt 0) { $fPairs += @{ Kind = "stone"; Text = (Format-RoKNumber $rep.FarmedStone) } }
        if ($rep.FarmedGold -gt 0) { $fPairs += @{ Kind = "gold"; Text = (Format-RoKNumber $rep.FarmedGold) } }
        $script:CurFarmedStats = if ($fPairs.Count -gt 0) { $fPairs } else { $null }
        $script:CurFarmedTrips = "$($rep.FarmedMailCount)x"
        $farmedSumStr = "$($rep.FarmedMailCount) " + (U "chuy\u1ebfn")
    }
    else {
        $script:CurFarmedStats = $null
        $script:CurFarmedTrips = ""
        $farmedSumStr = U "0 chuy\u1ebfn"
    }

    $scoutFindCnt = if ($null -ne $charObj.ScoutFindCount) { [int]$charObj.ScoutFindCount } else { 0 }
    $scoutFindStr = if ($scoutFindCnt -gt 0) { "$scoutFindCnt " + (U "\u0111i\u1ec3m (Hang / L\u00e0ng b\u1ed9 l\u1ea1c)") } else { (U "0 \u0111i\u1ec3m") }

    $allCharsArr = @()
    foreach ($cItem in $rep.Characters) {
        $allCharsArr += "$($cItem.RoleId) ($($cItem.Server) $($cItem.CityHallText))"
    }
    $allCharsStr = if ($allCharsArr.Count -gt 0) { "$($allCharsArr.Count) NV: " + ($allCharsArr -join ", ") } else { "--" }
    $winGfxStr = $(if ($rep.WindowRes) { $rep.WindowRes } else { "800 x 450" }) + $(if ($rep.GraphicLevel -gt 0) { (U " (\u0110\u1ed3 h\u1ecda: M\u1ee9c ") + $rep.GraphicLevel + ")" } else { "" })
    $boxNoteStr = if ($entry.Label) { "$accName ($($entry.Label))" } else { $accName }

    $isExistingDet = $entry -and (([string]$entry.OnboardingMode -eq "EXISTING") -or (-not [string]::IsNullOrWhiteSpace([string]$entry.Username)))
    $accInfoDetStr = if ($isExistingDet) {
        $mDet = if ($entry.Username) {
            if (Get-Command Get-MaskedUsernameDisplay -ErrorAction SilentlyContinue) { Get-MaskedUsernameDisplay ([string]$entry.Username) } else { [string]$entry.Username }
        } else { "TK/MK" }
        $stDet = if ($entry.LoginStatus) { " (" + [string]$entry.LoginStatus + ")" } else { "" }
        if ($rep.AppUid) { "$mDet #$($rep.AppUid)$stDet" } else { "$mDet$stDet" }
    } elseif ($rep.AppUid) {
        (U "TK Kh\u00e1ch #") + $rep.AppUid
    } else {
        (U "TK Kh\u00e1ch (Kh\u00f4ng d\u00f9ng TK/MK)")
    }
    $rows = @(
        @((U "Box / Ghi ch\u00fa"), $boxNoteStr),
        @((U "ID Nh\u00e2n v\u1eadt"), [string]$charObj.RoleId),
        @((U "T\u00ean Th\u1ed1ng \u0110\u1ed1c"), $govNameStr),
        @((U "M\u00e1y ch\u1ee7 (Kingdom)"), [string]$charObj.Server + $(if ($rep.Region) { " ($($rep.Region))" } else { "" })),
        @((U "T\u00f2a Th\u1ecb Ch\u00ednh"), [string]$charObj.CityHallText),
        @((U "L\u1ef1c chi\u1ebfn (Power)"), $powerStr),
        @((U "C\u1ea5p VIP & \u0110i\u1ec3m H\u0110"), $vipApStr),
        @((U "Li\u00ean minh"), $allyStr),
        @((U "N\u1ec1n v\u0103n minh"), $civStr),
        @((U "Tr\u1ea1ng th\u00e1i Game"), $actStr),
        @((U "       L\u00faa"), (Format-RoKNumberFull $effFood)),
        @((U "       G\u1ed7"), (Format-RoKNumberFull $effWood)),
        @((U "       \u0110\u00e1"), (Format-RoKNumberFull $effStone)),
        @((U "       V\u00e0ng"), (Format-RoKNumberFull $effGold)),
        @("       Gems", (Format-RoKNumberFull $effGem)),
        @((U "\u0110\u00e3 thu ho\u1ea1ch M\u1ecf"), $farmedSumStr),
        @((U "T\u1ecda \u0111\u1ed9 Th\u00e0nh ph\u1ed1"), $(if ($rep.CityPosStr) { $rep.CityPosStr } else { "--" })),
        @((U "\u0110\u1ed9i qu\u00e2n Farm ng\u1ea7m"), ($farmMarchStr + $(if ($farmNodeStr -ne "--") { " | $farmNodeStr" } else { "" }))),
        @((U "Auto Thu ho\u1ea1ch Th\u00e0nh"), $cityReapStr),
        @((U "       Auto Nh\u1eadn qu\u00e0"), $giftStatStr),
        @((U "       L\u00ednh d\u00f2 s\u01b0\u01a1ng"), $scoutCntStr),
        @((U "L\u00ednh trinh s\u00e1t #1"), $s0DetailStr),
        @((U "Ti\u1ebfn \u0111\u1ed9 m\u1edf s\u01b0\u01a1ng"), $fogPctStr),
        @((U "D\u00f2 hang & L\u00e0ng b\u1ed9 l\u1ea1c"), $caveProgStr),
        @((U "\u0110i\u1ec3m \u0111\u00e3 kh\u00e1m ph\u00e1"), $scoutFindStr),
        @((U "       Auto Luy\u1ec7n l\u00ednh"), $trainStatStr),
        @((U "       Ch\u1ec9 huy & B\u00e1o th\u00f9"), $cmdStatStr),
        @((U "       Auto X\u00e2y d\u1ef1ng"), $buildStatStr),
        @((U "       Nghi\u00ean c\u1ee9u"), $techStatStr),
        @((U "       Auto Li\u00ean minh"), $alliStatStr),
        @((U "T\u01b0\u1edbng s\u1edf h\u1eefu"), $heroListStr),
        @((U "Trang b\u1ecb (EquipSave)"), $(if ($rep.EquipFileKB -gt 0) { "$($rep.EquipFileKB) KB" } else { "--" })),
        @((U "H\u00e0ng \u0111\u1ee3i (Queues)"), "$($rep.QueueEntries) " + (U "m\u1ee5c")),
        @((U "H\u1ed9p th\u01b0 (MailCache)"), $mailStr),
        @((U "Th\u01b0 m\u1edbi nh\u1ea5t"), $(if ($rep.LatestMailSub) { $rep.LatestMailSub } else { "--" })),
        @((U "Ti\u1ebfn \u0111\u1ed9 T\u00e2n th\u1ee7"), $(if ($rep.TutorialState) { $rep.TutorialState } else { (U "\u0110\u00e3 ho\u00e0n t\u1ea5t c\u01a1 b\u1ea3n") })),
        @((U "DS Nh\u00e2n v\u1eadt Box"), $allCharsStr),
        @((U "M\u00e3 App UID"), $uidDispStr),
        @("OpenID SDK", $(if ($rep.OpenId) { $rep.OpenId } else { "--" })),
        @((U "T\u00e0i kho\u1ea3n"), $accInfoDetStr),
        @((U "H\u1ea1n Token \u0110N"), $(if ($rep.TokenExpireStr) { $rep.TokenExpireStr } else { "--" })),
        @((U "Proxy & M\u1ea1ng"), $proxyRealStr),
        @((U "C\u1ee1 c\u1eeda s\u1ed5 & \u0110\u1ed3 h\u1ecda"), $winGfxStr),
        @((U "Phi\u00ean b\u1ea3n Client"), $(if ($rep.ClientVersion) { $rep.ClientVersion } else { "--" })),
        @((U "Phi\u00ean b\u1ea3n Game"), (Get-RoKGameVersionLabel (Resolve-BoxGameVersion $accName) $false)),
        @((U "RAM / Ti\u1ebfn tr\u00ecnh"), $ramStr),
        @((U "Dung l\u01b0\u1ee3ng Save Box"), "$($rep.SaveSizeMB) MB (Goc 5.5 GB)"),
        @("IDFA Box", $(if ($rep.IdfaOnDisk) { $rep.IdfaOnDisk } else { $entry.Idfa })),
        @("GID Box", $(if ($rep.GidOnDisk) { $rep.GidOnDisk } else { $entry.Gid })),
        @("Install ID", $(if ($rep.InstallIdOnDisk) { $rep.InstallIdOnDisk } else { "--" })),
        @((U "L\u1ea7n l\u01b0u cu\u1ed1i"), [string]$charObj.SaveTime)
    )

    Update-InfoGridRows $rows 2
    if ($dgvInfo -and $dgvInfo.Rows.Count -gt 17) {
        $baseRowH = $dgvInfo.RowTemplate.Height
        $valColW  = if ($dgvInfo.Columns.Count -gt 1) { [int]$dgvInfo.Columns[1].Width } else { 166 }
        if ($script:CurFarmActiveHeroes -and $script:CurFarmActiveHeroes.Count -gt 0) {
            $dgvInfo.Rows[17].Height = Get-FarmInfoRowHeight $script:CurFarmActiveHeroes.Count $valColW $baseRowH
            $heroTipNames = @($script:CurFarmActiveHeroes | ForEach-Object { $_.Name }) -join ", "
            $dgvInfo.Rows[17].Cells[1].ToolTipText = (U "\u0110ang Farm ($($script:CurFarmActiveHeroes.Count)): ") + $heroTipNames
        } else {
            $dgvInfo.Rows[17].Height = $baseRowH
            $dgvInfo.Rows[17].Cells[1].ToolTipText = ""
        }
        $dgvInfo.InvalidateCell(1, 17)
    }
}

function Load-CharactersForBox($accName, $cachedRep = $null, $cachedEntry = $null, $cachedRunning = $null) {
    if (-not $accName) {
        $dgvChar.SuspendLayout()
        try {
            if ($dgvChar.Rows.Count -gt 0) { $dgvChar.Rows.Clear() }
        } finally { $dgvChar.ResumeLayout() }
        Show-EmptyCharacterDetails "" $null $null
        return
    }
    $accDir = Join-Path $AccountsRoot $accName
    if (-not (Test-Path $accDir)) {
        $dgvChar.SuspendLayout()
        try {
            if ($dgvChar.Rows.Count -gt 0) { $dgvChar.Rows.Clear() }
        } finally { $dgvChar.ResumeLayout() }
        Show-EmptyCharacterDetails "" $null $null
        return
    }

    $script:SelectedAccName = $accName
    $metaMap = if (Get-Command Get-AccountMetaSnapshot -ErrorAction SilentlyContinue) { Get-AccountMetaSnapshot } else { Get-AccountMeta }
    $entry = if ($null -ne $cachedEntry) { $cachedEntry } elseif (Get-Command Ensure-AccountMetaEntry -ErrorAction SilentlyContinue) { Ensure-AccountMetaEntry $metaMap $accName } else { $null }
    $rep = if ($null -ne $cachedRep) { $cachedRep } elseif (Get-Command Get-RealBoxSaveReportSnapshot -ErrorAction SilentlyContinue) { Get-RealBoxSaveReportSnapshot $accName $accDir } else { Get-RealBoxSaveReport $accName $accDir }
    $running = if ($null -ne $cachedRunning) { $cachedRunning } else { Get-RunningAccountProcesses $false }
    $runInfo = if ($running.ContainsKey($accName)) { $running[$accName] } else { $null }

    $chars = @($rep.Characters)
    if ($chars.Count -eq 0) {
        $dgvChar.SuspendLayout()
        try {
            if ($dgvChar.Rows.Count -gt 0) { $dgvChar.Rows.Clear() }
        } finally { $dgvChar.ResumeLayout() }
        Show-EmptyCharacterDetails $accName $rep $entry $runInfo
        return
    }

    if ($rep.TargetRoleToken -eq "MANUAL" -and $rep.TargetRoleId -and $entry.SelectedRoleId -ne $rep.TargetRoleId) {
        $entry.SelectedRoleId = [string]$rep.TargetRoleId
        $metaMap[$accName] = $entry
        Save-AccountMeta $metaMap
    }

    $preferredRole = ""
    foreach ($cand in @($script:SelectedRoleId, $entry.SelectedRoleId, $rep.TargetRoleId, $rep.ActiveRoleId)) {
        if ($cand) {
            foreach ($chItem in $chars) {
                if ([string]$chItem.RoleId -eq [string]$cand) {
                    $preferredRole = [string]$cand
                    break
                }
            }
            if ($preferredRole) { break }
        }
    }

    $selIdx = 0
    if ($preferredRole) {
        for ($i = 0; $i -lt $chars.Count; $i++) {
            if ([string]$chars[$i].RoleId -eq $preferredRole) {
                $selIdx = $i
                break
            }
        }
    }
    $script:SelectedRoleId = [string]$chars[$selIdx].RoleId

    $pendingLs = Test-HasPendingLsDatPatch
    $statusByIdx = @()
    for ($i = 0; $i -lt $chars.Count; $i++) {
        $ch = $chars[$i]
        $isTarget = ($i -eq $selIdx)
        $isActive = ($null -ne $runInfo -and $rep.ActiveRoleId -and [string]$ch.RoleId -eq [string]$rep.ActiveRoleId)
        $isDiffUid = ($ch.KnownNotOwnedByActiveUid -eq $true) -or ($ch.OwnerAppUid -and $rep.AppUid -and $ch.OwnerAppUid -ne $rep.AppUid)
        if ($null -ne $runInfo) {
            if ($isActive) {
                $stTxt = U "\u0110ang ch\u1ea1y"
            }
            elseif ($isTarget) {
                if ($pendingLs -or $isDiffUid) {
                    $stTxt = U "Nh\u00e1y \u0111\u00fap \u0111\u1ed5i"
                }
                else {
                    $stTxt = U "\u0110ang chuy\u1ec3n..."
                }
            }
            elseif ($isDiffUid) {
                $stTxt = U "Kh\u00e1c TK SDK"
            }
            else {
                $stTxt = U "\u0110\u00e3 l\u01b0u"
            }
        }
        else {
            if (-not $rep.HasLoginToken) {
                if ($isTarget) {
                    $stTxt = if ($ch.HasSavedSdkSession) { U "Kh\u00f3a \u0110N" } else { U "Ch\u1edd \u0110N 1 l\u1ea7n" }
                }
                else {
                    $stTxt = if ($ch.HasSavedSdkSession) { U "\u0110\u00e3 l\u01b0u TK" } else { U "Ch\u01b0a l\u01b0u TK" }
                }
            }
            elseif ($isTarget) {
                if ($isDiffUid -and (-not $ch.HasSavedSdkSession)) {
                    $stTxt = U "Ch\u1edd \u0110N 1 l\u1ea7n"
                }
                else {
                    $stTxt = U "Kh\u00f3a \u0110N"
                }
            }
            elseif ($isDiffUid) {
                $stTxt = if ($ch.HasSavedSdkSession) { U "\u0110\u00e3 l\u01b0u TK" } else { U "Kh\u00e1c TK SDK" }
            }
            else {
                $stTxt = U "\u0110\u00e3 l\u01b0u"
            }
        }
        if ($ch.IsStarred -eq $true) {
            $stTxt = (U "\u2605 ") + $stTxt
        }
        $statusByIdx += $stTxt
    }

    $dgvChar.SuspendLayout()
    try {
    if ($dgvChar.Rows.Count -ne $chars.Count) {
        while ($dgvChar.Rows.Count -gt $chars.Count) {
            $dgvChar.Rows.RemoveAt($dgvChar.Rows.Count - 1)
        }
        for ($i = 0; $i -lt $chars.Count; $i++) {
            $ch = $chars[$i]
            $st = $statusByIdx[$i]
            if ($i -ge $dgvChar.Rows.Count) {
                [void]$dgvChar.Rows.Add($ch.RoleId, $st, $ch.Server, $ch.CityHallText, $ch.HeroCount)
            } else {
                $rowObj = $dgvChar.Rows[$i]
                if ([string]$rowObj.Cells[0].Value -ne [string]$ch.RoleId) { $rowObj.Cells[0].Value = $ch.RoleId }
                if ([string]$rowObj.Cells[1].Value -ne [string]$st) { $rowObj.Cells[1].Value = $st }
                if ([string]$rowObj.Cells[2].Value -ne [string]$ch.Server) { $rowObj.Cells[2].Value = $ch.Server }
                if ([string]$rowObj.Cells[3].Value -ne [string]$ch.CityHallText) { $rowObj.Cells[3].Value = $ch.CityHallText }
                if ([string]$rowObj.Cells[4].Value -ne [string]$ch.HeroCount) { $rowObj.Cells[4].Value = $ch.HeroCount }
            }
        }
    }
    else {
        for ($i = 0; $i -lt $chars.Count; $i++) {
            $ch = $chars[$i]
            $st = $statusByIdx[$i]
            $rowObj = $dgvChar.Rows[$i]
            if ([string]$rowObj.Cells[0].Value -ne [string]$ch.RoleId) { $rowObj.Cells[0].Value = $ch.RoleId }
            if ([string]$rowObj.Cells[1].Value -ne [string]$st) { $rowObj.Cells[1].Value = $st }
            if ([string]$rowObj.Cells[2].Value -ne [string]$ch.Server) { $rowObj.Cells[2].Value = $ch.Server }
            if ([string]$rowObj.Cells[3].Value -ne [string]$ch.CityHallText) { $rowObj.Cells[3].Value = $ch.CityHallText }
            if ([string]$rowObj.Cells[4].Value -ne [string]$ch.HeroCount) { $rowObj.Cells[4].Value = $ch.HeroCount }
        }
    }

    for ($i = 0; $i -lt $chars.Count; $i++) {
        $ch = $chars[$i]
        $idCell = $dgvChar.Rows[$i].Cells["RoleId"]
        $stCell = $dgvChar.Rows[$i].Cells["Status"]
        $isActive = ($null -ne $runInfo -and $rep.ActiveRoleId -and [string]$ch.RoleId -eq [string]$rep.ActiveRoleId)
        if ($i -eq $selIdx) {
            $idCell.Style.BackColor = $StatusYellow
            $idCell.Style.ForeColor = [System.Drawing.Color]::Black
            $idCell.Style.SelectionBackColor = $StatusYellow
            $idCell.Style.SelectionForeColor = [System.Drawing.Color]::Black
        }
        else {
            $idCell.Style.BackColor = $BgGrid
            $idCell.Style.ForeColor = $FgWhite
            $idCell.Style.SelectionBackColor = $BgRowSelect
            $idCell.Style.SelectionForeColor = $FgWhite
        }
        if ($isActive) {
            $stCell.Style.ForeColor = [System.Drawing.Color]::FromArgb(110, 231, 183)
            $stCell.Style.SelectionForeColor = [System.Drawing.Color]::FromArgb(110, 231, 183)
        }
        elseif ($i -eq $selIdx) {
            $stCell.Style.ForeColor = $StatusYellow
            $stCell.Style.SelectionForeColor = $StatusYellow
        }
        else {
            $stCell.Style.ForeColor = $FgMuted
            $stCell.Style.SelectionForeColor = $FgWhite
        }
    }

    if (-not $dgvChar.Rows[$selIdx].Selected) {
        $dgvChar.ClearSelection()
        $dgvChar.Rows[$selIdx].Selected = $true
    }
    } finally {
        $dgvChar.ResumeLayout()
    }
    Show-RealCharacterDetails $accName $chars[$selIdx] $rep $entry $runInfo
}

$script:LastGridRenderUtc   = [DateTime]::MinValue
$script:GridAsyncInFlight   = $false
$script:GridAsyncStartedUtc = [DateTime]::MinValue
$script:GridRefreshPending  = $false

function Build-BoxesUiSnapshot {
    param(
        [int]$FilterIdx = 0,
        [string]$SelectedAcc = "",
        [hashtable]$PreloadedBgData = $null
    )
    $meta = if (Test-Path function:Get-AccountMetaSnapshot) { Get-AccountMetaSnapshot } else { Get-AccountMeta }
    $running = Get-RunningAccountProcesses $false
    if ($null -eq $running) { $running = @{} }

    $boxPairs = @()
    if ($null -ne $PreloadedBgData -and $PreloadedBgData.ContainsKey("BoxPairs")) {
        $boxPairs = @($PreloadedBgData.BoxPairs)
    } elseif ($AccountsRoot -and [System.IO.Directory]::Exists($AccountsRoot)) {
        $dirs = @(Get-ChildItem -Path $AccountsRoot -Directory -ErrorAction SilentlyContinue | Sort-Object {
                if ($_.Name -match '(\d+)$') { [int]$matches[1] } else { 9999 }
            })
        foreach ($d in $dirs) {
            $boxPairs += @{ Name = $d.Name; FullName = $d.FullName }
        }
    }

    $totalChars = 0
    $totalRam = 0
    foreach ($k in $running.Keys) { $totalRam += $running[$k].RamMB }

    $sumFood = 0L
    $sumWood = 0L
    $sumStone = 0L
    $sumGold = 0L
    $sumGem = 0L

    $restoreIdx = 0
    $rowItems = @()
    $repByAcc = @{}
    $entryByAcc = @{}
    $preRepMap = if ($null -ne $PreloadedBgData -and $PreloadedBgData.ContainsKey("RepByAcc")) { $PreloadedBgData.RepByAcc } else { $null }
    $preVerMap = if ($null -ne $PreloadedBgData -and $PreloadedBgData.ContainsKey("BoxVerByAcc")) { $PreloadedBgData.BoxVerByAcc } else { $null }

    foreach ($bp in $boxPairs) {
        $accName = [string]$bp.Name
        $accFull = [string]$bp.FullName
        $entry = Ensure-AccountMetaEntry $meta $accName
        $rep = if ($null -ne $preRepMap -and $preRepMap.ContainsKey($accName)) {
            $preRepMap[$accName]
        } elseif (Test-Path function:Get-RealBoxSaveReportSnapshot) {
            Get-RealBoxSaveReportSnapshot $accName $accFull
        } else {
            Get-RealBoxSaveReport $accName $accFull
        }
        $repByAcc[$accName] = $rep
        $entryByAcc[$accName] = $entry

        $chars = @($rep.Characters)
        $totalChars += $chars.Count
        $sumFood  += [long]$rep.Food
        $sumWood  += [long]$rep.Wood
        $sumStone += [long]$rep.Stone
        $sumGold  += [long]$rep.Gold
        $sumGem   += [long]$rep.Gem

        $isRun = $running.ContainsKey($accName)
        $runProc = if ($isRun) { $running[$accName] } else { $null }
        $uStat = Resolve-BoxUnifiedLiveStatus -AccName $accName -Entry $entry -Rep $rep -IsRunning $isRun -RunProcInfo $runProc

        if ($FilterIdx -eq 1 -and (-not $isRun))             { continue }
        if ($FilterIdx -eq 2 -and (-not $uStat.HasIssue))    { continue }
        if ($FilterIdx -eq 3 -and (-not $rep.HasLoginToken)) { continue }
        if ($FilterIdx -eq 4 -and $rep.HasLoginToken)        { continue }

        $isExistingAcc = ([string]$entry.OnboardingMode -eq "EXISTING") -or (-not [string]::IsNullOrWhiteSpace([string]$entry.Username))
        $loginSt = if ($entry.LoginStatus) { ([string]$entry.LoginStatus).Trim().ToUpperInvariant() } else { "" }

        $guestCol = if ($isExistingAcc) {
            $maskedAccUser = ""
            if ($entry.Username) {
                if (Test-Path function:Get-MaskedUsernameDisplay) {
                    $maskedAccUser = Get-MaskedUsernameDisplay ([string]$entry.Username)
                } else {
                    $uRaw = [string]$entry.Username
                    $maskedAccUser = if ($uRaw.Length -gt 2) { $uRaw.Substring(0, 2) + "***" } else { "***" }
                }
            }
            if ($rep.AppUid -and ($loginSt -eq "LOGGED_IN" -or ([string]$entry.BoundUsername -and [string]$entry.BoundUsername -ieq [string]$entry.Username) -or $rep.HasLoginToken)) {
                if ($maskedAccUser) { "$maskedAccUser #$($rep.AppUid)" } else { "#$($rep.AppUid)" }
            } elseif ($maskedAccUser) {
                $maskedAccUser
            } else {
                "TK/MK"
            }
        }
        elseif ($rep.AppUid) {
            (U "Kh\u00e1ch #") + $rep.AppUid
        }
        else {
            U "TK Kh\u00e1ch (M\u1edbi)"
        }

        $ipRegCol = "--"
        if ($entry.Proxy -and $entry.Proxy -ne "Local") {
            $pSp = Parse-BoxProxySpec $entry.Proxy
            if ($pSp.Mode -eq "PROXY") {
                $ipRegCol = "$($pSp.Host):$($pSp.Port)"
            } elseif ($pSp.Mode -eq "BIND") {
                $ipRegCol = $pSp.DisplayShort
            } else {
                $ipRegCol = $entry.Proxy
            }
        } elseif ($rep.IpAddress) {
            $ipRegCol = "$($rep.Region) | $($rep.IpAddress)"
        }

        $curIdx = $rowItems.Count
        if ($accName -eq $SelectedAcc) {
            $restoreIdx = $curIdx
        }

        $boxVerCode = if ($null -ne $preVerMap -and $preVerMap.ContainsKey($accName)) {
            [string]$preVerMap[$accName]
        } else {
            Resolve-BoxGameVersion $accName
        }
        $boxVerShort = Get-RoKGameVersionLabel $boxVerCode $true
        $rowItems += @{
            AccName   = $accName
            Status    = $uStat.StatusText
            GuestUid  = $guestCol
            IpReg     = $ipRegCol
            CharCnt   = $chars.Count
            Note      = [string]$entry.Label
            GameVer   = $boxVerShort
            BadgeMode = [int]$uStat.BadgeMode
            ToolTip   = [string]$uStat.ToolTip
        }
    }

    $rotPairCnt = 0
    if ($null -ne $PreloadedBgData -and $PreloadedBgData.ContainsKey("RotPairCnt")) {
        $rotPairCnt = [int]$PreloadedBgData.RotPairCnt
    } elseif ($boxPairs.Count -gt 0) {
        foreach ($rkAcc in $repByAcc.Keys) {
            try {
                if ((Get-BoxCharacterRotationPlan $rkAcc $repByAcc[$rkAcc]).HasMultiRotation) { $rotPairCnt++ }
            } catch {}
        }
    }
    $sysMet = if ($null -ne $PreloadedBgData -and $PreloadedBgData.ContainsKey("SysMet") -and $null -ne $PreloadedBgData.SysMet) {
        $PreloadedBgData.SysMet
    } else {
        Get-LiveGameSystemMetrics $false
    }

    return @{
        DirsCount  = $boxPairs.Count
        Running    = $running
        TotalChars = $totalChars
        TotalRam   = $totalRam
        SumFood    = $sumFood
        SumWood    = $sumWood
        SumStone   = $sumStone
        SumGold    = $sumGold
        SumGem     = $sumGem
        RestoreIdx = $restoreIdx
        RowItems   = $rowItems
        RepByAcc   = $repByAcc
        EntryByAcc = $entryByAcc
        RotPairCnt = $rotPairCnt
        SysMet     = $sysMet
    }
}

function Render-BoxesUiSnapshot($snap) {
    if ($null -eq $snap) { return }
    if ($form -and $form.IsDisposed) { return }
    $script:LastGridRenderUtc = [DateTime]::UtcNow
    $script:IsUpdatingGrids = $true
    try {
        $rowItems   = @($snap.RowItems)
        $running    = $snap.Running
        $repByAcc   = $snap.RepByAcc
        $entryByAcc = $snap.EntryByAcc
        $restoreIdx = [int]$snap.RestoreIdx

        $script:TotalRssAllBoxes = @{
            Food  = [long]$snap.SumFood
            Wood  = [long]$snap.SumWood
            Stone = [long]$snap.SumStone
            Gold  = [long]$snap.SumGold
            Gem   = [long]$snap.SumGem
        }

        $dgvBox.SuspendLayout()
        try {
            while ($dgvBox.Rows.Count -gt $rowItems.Count) {
                $dgvBox.Rows.RemoveAt($dgvBox.Rows.Count - 1)
            }
            for ($i = 0; $i -lt $rowItems.Count; $i++) {
                $it = $rowItems[$i]
                if ($i -ge $dgvBox.Rows.Count) {
                    [void]$dgvBox.Rows.Add($it.AccName, $it.Status, $it.GuestUid, $it.IpReg, $it.CharCnt, $it.Note, $it.GameVer)
                }
                else {
                    $rowObj = $dgvBox.Rows[$i]
                    if ([string]$rowObj.Cells[0].Value -ne [string]$it.AccName)  { $rowObj.Cells[0].Value = $it.AccName }
                    if ([string]$rowObj.Cells[1].Value -ne [string]$it.Status)   { $rowObj.Cells[1].Value = $it.Status }
                    if ([string]$rowObj.Cells[2].Value -ne [string]$it.GuestUid) { $rowObj.Cells[2].Value = $it.GuestUid }
                    if ([string]$rowObj.Cells[3].Value -ne [string]$it.IpReg)    { $rowObj.Cells[3].Value = $it.IpReg }
                    if ([string]$rowObj.Cells[4].Value -ne [string]$it.CharCnt)  { $rowObj.Cells[4].Value = $it.CharCnt }
                    if ([string]$rowObj.Cells[5].Value -ne [string]$it.Note)     { $rowObj.Cells[5].Value = $it.Note }
                    if ([string]$rowObj.Cells[6].Value -ne [string]$it.GameVer)  { $rowObj.Cells[6].Value = $it.GameVer }
                }
            }

            $safeRowCnt = [Math]::Min($rowItems.Count, $dgvBox.Rows.Count)
            for ($i = 0; $i -lt $safeRowCnt; $i++) {
                $it = $rowItems[$i]
                $stCell = $dgvBox.Rows[$i].Cells["Status"]
                if ($null -eq $stCell -or $null -eq $stCell.Style) { continue }
                if ($stCell.ToolTipText -ne $it.ToolTip) {
                    $stCell.ToolTipText = $it.ToolTip
                }
                $effMode = switch ([int]$it.BadgeMode) {
                    5 { 2 }
                    6 { 1 }
                    default { [int]$it.BadgeMode }
                }
                if ($null -eq $stCell.Tag -or [int]$stCell.Tag -ne $effMode) {
                    $stCell.Tag = $effMode
                    if ($effMode -eq 2) {
                        $stCell.Style.BackColor = $StatusGreen
                        $stCell.Style.ForeColor = [System.Drawing.Color]::FromArgb(110, 231, 183)
                        $stCell.Style.SelectionBackColor = $StatusGreen
                        $stCell.Style.SelectionForeColor = [System.Drawing.Color]::FromArgb(110, 231, 183)
                    }
                    elseif ($effMode -eq 3) {
                        $stCell.Style.BackColor = [System.Drawing.Color]::FromArgb(74, 48, 12)
                        $stCell.Style.ForeColor = [System.Drawing.Color]::FromArgb(253, 224, 71)
                        $stCell.Style.SelectionBackColor = [System.Drawing.Color]::FromArgb(74, 48, 12)
                        $stCell.Style.SelectionForeColor = [System.Drawing.Color]::FromArgb(253, 224, 71)
                    }
                    elseif ($effMode -eq 4) {
                        $stCell.Style.BackColor = [System.Drawing.Color]::FromArgb(82, 22, 28)
                        $stCell.Style.ForeColor = [System.Drawing.Color]::FromArgb(252, 165, 165)
                        $stCell.Style.SelectionBackColor = [System.Drawing.Color]::FromArgb(82, 22, 28)
                        $stCell.Style.SelectionForeColor = [System.Drawing.Color]::FromArgb(252, 165, 165)
                    }
                    elseif ($effMode -eq 1) {
                        $stCell.Style.BackColor = [System.Drawing.Color]::FromArgb(20, 40, 74)
                        $stCell.Style.ForeColor = [System.Drawing.Color]::FromArgb(147, 197, 253)
                        $stCell.Style.SelectionBackColor = [System.Drawing.Color]::FromArgb(20, 40, 74)
                        $stCell.Style.SelectionForeColor = [System.Drawing.Color]::FromArgb(147, 197, 253)
                    }
                    else {
                        $stCell.Style.BackColor = $StatusWait
                        $stCell.Style.ForeColor = $FgMuted
                        $stCell.Style.SelectionBackColor = $StatusWait
                        $stCell.Style.SelectionForeColor = $FgMuted
                    }
                }
            }
        } finally {
            $dgvBox.ResumeLayout()
        }

        $sysMet = $snap.SysMet
        $effRam = if ($sysMet -and $sysMet.Count -gt 0) { $sysMet.RamMB } else { $snap.TotalRam }
        $cpuPct = if ($sysMet) { $sysMet.CpuPct } else { 0.0 }
        $lblTotalChar.Text = "Box: " + $snap.DirsCount + (U "  \u2022  Nh\u00e2n v\u1eadt: ") + $snap.TotalChars + (U "  \u2022  \u0110ang m\u1edf: ") + $running.Count + (U "  \u2022  CPU Game: ") + "$cpuPct%" + (U "  \u2022  RAM: ") + $effRam + " MB"

        if ($snap.DirsCount -gt 0) {
            $script:CachedCharRotationSummary = (U "\u2605 A1->A2 .. Z1->Z2 (") + $snap.RotPairCnt + "/" + $snap.DirsCount + (U " Box xoay >=2 NV)")
            if ($rotateCharRow) {
                Sync-FuncRowState $rotateCharRow ([bool]$chkRotateChars.Checked) ((U "[Nh\u00e2n V\u1eadt] Xoay theo \u0110\u00e1nh Sao (\u2605): ") + $script:CachedCharRotationSummary)
            }
        } else {
            $script:CachedCharRotationSummary = ""
        }

        if ($script:Orch -and $script:Orch.Active) {
            $btnStartBox.BackColor = [System.Drawing.Color]::FromArgb(30, 58, 118)
            $btnStartBox.FlatAppearance.BorderColor = [System.Drawing.Color]::FromArgb(96, 165, 250)
            $btnStartBox.Text = U "T\u1ea1m d\u1eebng"
        }
        else {
            $btnStartBox.BackColor = $script:UiPrimaryBlue
            $btnStartBox.FlatAppearance.BorderColor = [System.Drawing.Color]::FromArgb(59, 130, 246)
            $btnStartBox.Text = (U "B\u1eaft \u0110\u1ea7u (") + $running.Count + (U " m\u1edf)")
        }

        if (-not $script:CachedSbieStart) { $script:CachedSbieStart = Find-SandboxieStart }
        $sbie = $script:CachedSbieStart
        $lblBottomStatus.Text = if ($sbie) {
            (U "\u2714 \u0110\u00e3 k\u1ebft n\u1ed1i Sandboxie-Plus (") + $sbie + (U ") | M\u1ed7i Box ch\u1ea1y tr\u00ean IDFA, GID & Th\u01b0 m\u1ee5c Save \u0111\u1ed9c l\u1eadp 100%")
        }
        else {
            U "\u26a0 Ch\u01b0a t\u00ecm th\u1ea5y Sandboxie-Plus"
        }

        if ($dgvBox.Rows.Count -gt 0) {
            if ($chkAutoSelectAll.Checked) {
                $dgvBox.SelectAll()
            }
            else {
                if ($restoreIdx -ge $dgvBox.Rows.Count) { $restoreIdx = 0 }
                if ($dgvBox.SelectedRows.Count -le 1 -and (-not $dgvBox.Rows[$restoreIdx].Selected)) {
                    $dgvBox.ClearSelection()
                    $dgvBox.Rows[$restoreIdx].Selected = $true
                }
            }
            $selAcc = [string]$dgvBox.Rows[$restoreIdx].Cells["BoxName"].Value
            $cRep = if ($repByAcc.ContainsKey($selAcc)) { $repByAcc[$selAcc] } else { $null }
            $cEntry = if ($entryByAcc.ContainsKey($selAcc)) { $entryByAcc[$selAcc] } else { $null }
            Load-CharactersForBox $selAcc $cRep $cEntry $running
        }
        else {
            $script:SelectedAccName = ""
            Load-CharactersForBox ""
        }

        $selCnt = $dgvBox.SelectedRows.Count
        $lblSelectedCount.Text = (U "\u0110\u00e3 ch\u1ecdn: ") + "$selCnt/$($dgvBox.Rows.Count)"
        Flush-QueuedAppLogs
    } finally {
        $script:IsUpdatingGrids = $false
    }
}

$script:GridBgSnapScript = @'
param($unusedArg, $ctxEnv)
$dirs = @()
if ($AccountsRoot -and [System.IO.Directory]::Exists($AccountsRoot)) {
    $dirs = @(Get-ChildItem -Path $AccountsRoot -Directory -ErrorAction SilentlyContinue | Sort-Object {
        if ($_.Name -match '(\d+)$') { [int]$matches[1] } else { 9999 }
    })
}
$boxPairs = @()
$repByAcc = @{}
$boxVerByAcc = @{}
$rotPairCnt = 0
foreach ($d in $dirs) {
    $bn = $d.Name
    $boxPairs += @{ Name = $bn; FullName = $d.FullName }
    $rep = if (Test-Path function:Get-RealBoxSaveReportSnapshot) {
        Get-RealBoxSaveReportSnapshot $bn $d.FullName
    } else {
        Get-RealBoxSaveReport $bn $d.FullName
    }
    $repByAcc[$bn] = $rep
    $boxVerByAcc[$bn] = Resolve-BoxGameVersion $bn
    try {
        if ((Get-BoxCharacterRotationPlan $bn $rep).HasMultiRotation) { $rotPairCnt++ }
    } catch {}
}
$sysMet = Get-LiveGameSystemMetrics $false
return @{
    BoxPairs    = $boxPairs
    RepByAcc    = $repByAcc
    BoxVerByAcc = $boxVerByAcc
    RotPairCnt  = $rotPairCnt
    SysMet      = $sysMet
}
'@

function Invoke-GridAsyncBgGatherAndRender {
    if ($form -and $form.IsDisposed) {
        $script:GridAsyncInFlight = $false
        return
    }
    if (Test-Path function:Start-ZigpUiBackgroundPsWork) {
        Start-ZigpUiBackgroundPsWork -TaskKey "MainGridSnapshot" -ScriptBody $script:GridBgSnapScript -Argument $null -Control $form -ReplacePending -OnComplete {
            param($bgOut)
            $script:GridAsyncInFlight = $false
            if ($form -and $form.IsDisposed) { return }
            $preData = if ($bgOut -and $bgOut.Ok) { $bgOut.Result } else { $null }
            $fNow = if ($cmbFilterStatus) { [int]$cmbFilterStatus.SelectedIndex } else { 0 }
            $sNow = [string]$script:SelectedAccName
            $uiSnap = Build-BoxesUiSnapshot -FilterIdx $fNow -SelectedAcc $sNow -PreloadedBgData $preData
            Render-BoxesUiSnapshot $uiSnap
            if ($script:GridRefreshPending) {
                $script:GridRefreshPending = $false
                Schedule-ZigpUiTimerOnce "grid_refresh_debounce" 250 { Refresh-AllBoxesGrid -Force }
            }
        }
        return
    }
    $script:GridAsyncInFlight = $false
    $fNow = if ($cmbFilterStatus) { [int]$cmbFilterStatus.SelectedIndex } else { 0 }
    $sNow = [string]$script:SelectedAccName
    $uiSnap = Build-BoxesUiSnapshot -FilterIdx $fNow -SelectedAcc $sNow
    Render-BoxesUiSnapshot $uiSnap
    if ($script:GridRefreshPending) {
        $script:GridRefreshPending = $false
        Schedule-ZigpUiTimerOnce "grid_refresh_debounce" 250 { Refresh-AllBoxesGrid -Force }
    }
}

function Refresh-AllBoxesGrid {
    param(
        [switch]$Sync,
        [switch]$Force
    )
    $shouldSync = $Sync -or ((Test-Path function:Test-ZigpShouldRunSync) -and (Test-ZigpShouldRunSync))
    $fIdx = if ($cmbFilterStatus) { [int]$cmbFilterStatus.SelectedIndex } else { 0 }
    $selAcc = [string]$script:SelectedAccName

    if ($shouldSync) {
        $snap = Build-BoxesUiSnapshot -FilterIdx $fIdx -SelectedAcc $selAcc
        Render-BoxesUiSnapshot $snap
        return
    }

    $nowG = [DateTime]::UtcNow
    if ((-not $Force) -and (($nowG - $script:LastGridRenderUtc).TotalMilliseconds -lt 250)) {
        Schedule-ZigpUiTimerOnce "grid_refresh_debounce" 250 { Refresh-AllBoxesGrid -Force }
        return
    }

    if ($script:GridAsyncInFlight -and (($nowG - $script:GridAsyncStartedUtc).TotalSeconds -lt 10.0)) {
        $script:GridRefreshPending = $true
        return
    }

    $boxNames = @()
    if ($AccountsRoot -and [System.IO.Directory]::Exists($AccountsRoot)) {
        try {
            foreach ($dp in [System.IO.Directory]::GetDirectories($AccountsRoot)) {
                $bn = [System.IO.Path]::GetFileName($dp)
                if ($bn) { $boxNames += $bn }
            }
        } catch {}
    }

    $script:GridAsyncInFlight = $true
    $script:GridAsyncStartedUtc = $nowG
    $script:GridRefreshPending = $false

    $onTelDone = {
        param($snapMap)
        Invoke-GridAsyncBgGatherAndRender
    }

    $dispatched = $false
    if (Test-Path function:Update-TelemetrySnapshotCache) {
        $dispatched = [bool](Update-TelemetrySnapshotCache -BoxNames $boxNames -Control $form -OnComplete $onTelDone)
    }
    if (-not $dispatched) {
        if ($script:TelemetryPrefetchInFlight -and (($nowG - $script:TelemetryPrefetchStartedUtc).TotalSeconds -lt 12.0)) {
            $script:GridAsyncInFlight = $true
            $script:GridRefreshPending = $true
            Schedule-ZigpUiTimerOnce "grid_wait_telemetry" 60 {
                if (-not $script:TelemetryPrefetchInFlight) {
                    $script:GridRefreshPending = $false
                    Invoke-GridAsyncBgGatherAndRender
                } elseif ($script:GridRefreshPending) {
                    Schedule-ZigpUiTimerOnce "grid_wait_telemetry" 60 {
                        $script:GridAsyncInFlight = $false
                        $script:GridRefreshPending = $false
                        Refresh-AllBoxesGrid -Force
                    }
                }
            }
            return
        }
        Invoke-GridAsyncBgGatherAndRender
    }
}

# --- GRID & BUTTON EVENTS ---
$dgvBox.Add_SelectionChanged({
        if ($script:IsUpdatingGrids -or $script:SyncingSelectAll) { return }
        $totCnt = $dgvBox.Rows.Count
        $selCnt = $dgvBox.SelectedRows.Count
        $lblSelectedCount.Text = (U "\u0110\u00e3 ch\u1ecdn: ") + "$selCnt/$totCnt"
        $allSel = ($totCnt -gt 0 -and $selCnt -eq $totCnt)
        if ($chkAutoSelectAll.Checked -ne $allSel) {
            $chkAutoSelectAll.SetCheckedSilent($allSel)
        }
    })

$dgvBox.Add_CellClick({
        param($s, $e)
        if ($e.RowIndex -ge 0) {
            $accName = [string]$dgvBox.Rows[$e.RowIndex].Cells["BoxName"].Value
            if ($accName) {
                $meta = Get-AccountMeta
                $entry = Ensure-AccountMetaEntry $meta $accName
                if ($accName -ne $script:SelectedAccName) {
                    $script:SelectedRoleId = [string]$entry.SelectedRoleId
                }
                elseif (-not $script:SelectedRoleId) {
                    $script:SelectedRoleId = [string]$entry.SelectedRoleId
                }
                Load-CharactersForBox $accName $null $entry
            }
            $selCnt = $dgvBox.SelectedRows.Count
            $lblSelectedCount.Text = (U "\u0110\u00e3 ch\u1ecdn: ") + "$selCnt/$($dgvBox.Rows.Count)"
        }
    })

$dgvBox.Add_CellMouseDown({
        param($s, $e)
        if ($e.RowIndex -ge 0 -and $e.Button -eq [System.Windows.Forms.MouseButtons]::Right) {
            $row = $dgvBox.Rows[$e.RowIndex]
            if (-not $row.Selected) {
                $dgvBox.ClearSelection()
                $row.Selected = $true
                if ($row.Cells.Count -gt 0) {
                    try { $dgvBox.CurrentCell = $row.Cells[0] } catch {}
                }
                $accName = [string]$row.Cells["BoxName"].Value
                if ($accName) {
                    $script:SelectedAccName = $accName
                    $metaR = Get-AccountMeta
                    $enR = Ensure-AccountMetaEntry $metaR $accName
                    $script:SelectedRoleId = [string]$enR.SelectedRoleId
                    Load-CharactersForBox $accName $null $enR
                }
                if ($lblSelectedCount) {
                    $lblSelectedCount.Text = (U "\u0110\u00e3 ch\u1ecdn: ") + "$($dgvBox.SelectedRows.Count)/$($dgvBox.Rows.Count)"
                }
            }
        }
    })

$dgvChar.Add_CellClick({
        param($s, $e)
        if ($e.RowIndex -ge 0 -and $script:SelectedAccName) {
            $accName = $script:SelectedAccName
            $accDir = Join-Path $AccountsRoot $accName
            $rep = Get-RealBoxSaveReport $accName $accDir
            $chars = @($rep.Characters)
            if ($e.RowIndex -lt $chars.Count) {
                $clickedChar = $chars[$e.RowIndex]
                $script:SelectedRoleId = [string]$clickedChar.RoleId
                $swRes = Set-BoxTargetCharacter $accName $clickedChar "CLICK"

                $running = Get-RunningAccountProcesses
                $isRunning = $running.ContainsKey($accName)
                Refresh-AllBoxesGrid

                if ($isRunning) {
                    if ($rep.ActiveRoleId -and [string]$clickedChar.RoleId -eq [string]$rep.ActiveRoleId) {
                        Write-AppLog $accName ((U "Nh\u00e2n v\u1eadt ID [") + $clickedChar.RoleId + "] (" + $clickedChar.Server + (U ") \u0111ang ch\u1ea1y tr\u1ef1c ti\u1ebfp trong Game."))
                    }
                    elseif ((Test-HasPendingLsDatPatch) -or ($clickedChar.OwnerAppUid -and $rep.AppUid -and $clickedChar.OwnerAppUid -ne $rep.AppUid -and $clickedChar.HasSavedSdkSession)) {
                        Write-AppLog $accName ((U "\u0110\u00e3 ch\u1ecdn NV [") + $clickedChar.RoleId + "] (" + $clickedChar.Server + (U ") -> Nh\u00e1y \u0111\u00fap v\u00e0o nh\u00e2n v\u1eadt (ho\u1eb7c b\u1ea5m B\u1eaft \u0111\u1ea7u Ch\u1ea1y) \u0111\u1ec3 t\u1ef1 kh\u1edfi \u0111\u1ed9ng l\u1ea1i v\u00e0o th\u1eb3ng NV n\u00e0y!"))
                    }
                    elseif ($swRes.CrossSdk) {
                        Write-AppLog $accName ((U "NV [") + $clickedChar.RoleId + (U "] thu\u1ed9c TK Lilith UID ") + $swRes.OwnerAppUid + (U " -> \u0110ang t\u1ef1 m\u1edf b\u1ea3ng \u0110\u1ed5i T\u00e0i Kho\u1ea3n trong Game (ch\u1ecdn 1 l\u1ea7n, t\u1eeb l\u1ea7n sau t\u1ef1 \u0111\u1ed5i 100%)."))
                    }
                    else {
                        Write-AppLog $accName ((U "\u0110ang t\u1ef1 \u0111\u1ed9ng chuy\u1ec3n sang nh\u00e2n v\u1eadt ID [") + $clickedChar.RoleId + "] (" + $clickedChar.Server + ") ngay trong Game...")
                    }
                }
                else {
                    if ($swRes.RestoredSdk) {
                        Write-AppLog $accName ((U "\u0110\u00e3 kh\u00f3a NV [") + $clickedChar.RoleId + "] (" + $clickedChar.Server + (U ") & t\u1ef1 n\u1ea1p phi\u00ean TK Lilith UID ") + $swRes.OwnerAppUid + (U " -> B\u1ea5m Ch\u1ea1y s\u1ebd v\u00e0o th\u1eb3ng NV n\u00e0y!"))
                    }
                    elseif ($swRes.SignedOutForLogin) {
                        Write-AppLog $accName ((U "\u0110\u00e3 kh\u00f3a NV [") + $clickedChar.RoleId + "] (" + $clickedChar.Server + (U ") -> \u0110\u00e3 c\u1ea5t an to\u00e0n TK c\u0169 & chu\u1ea9n b\u1ecb M\u00e0n h\u00ecnh \u0110\u0103ng nh\u1eadp s\u1ea1ch (b\u1ea5m Ch\u1ea1y v\u00e0 \u0111\u0103ng nh\u1eadp 1 l\u1ea7n \u0111\u1ec3 Tool t\u1ef1 nh\u1edb v\u0129nh vi\u1ec5n)!"))
                    }
                    elseif ($swRes.CrossSdk) {
                        Write-AppLog $accName ((U "\u0110\u00e3 kh\u00f3a NV [") + $clickedChar.RoleId + "] (" + $clickedChar.Server + (U ") -> B\u1ea5m Ch\u1ea1y s\u1ebd m\u1edf M\u00e0n h\u00ecnh \u0110\u0103ng nh\u1eadp s\u1ea1ch \u0111\u1ec3 v\u00e0o NV n\u00e0y!"))
                    }
                    else {
                        Write-AppLog $accName ((U "\u0110\u00e3 kh\u00f3a \u0111\u0103ng nh\u1eadp nh\u00e2n v\u1eadt ID [") + $clickedChar.RoleId + "] (" + $clickedChar.Server + ", " + $clickedChar.CityHallText + ").")
                    }
                }
            }
        }
    })

$dgvChar.Add_CellDoubleClick({
        param($s, $e)
        if ($e.RowIndex -ge 0 -and $script:SelectedAccName) {
            $accName = $script:SelectedAccName
            $accDir = Join-Path $AccountsRoot $accName
            $rep = Get-RealBoxSaveReport $accName $accDir
            $chars = @($rep.Characters)
            if ($e.RowIndex -lt $chars.Count) {
                $clickedChar = $chars[$e.RowIndex]
                $script:SelectedRoleId = [string]$clickedChar.RoleId
                [void](Set-BoxTargetCharacter $accName $clickedChar "DBLCLICK")
                Launch-AccountBox $accName
                Schedule-ZigpUiTimerOnce "grid_post_launch" 600 { Refresh-AllBoxesGrid -Force }
            }
        }
    })

$dgvChar.Add_CellMouseDown({
        param($s, $e)
        if ($e.RowIndex -ge 0 -and $e.Button -eq [System.Windows.Forms.MouseButtons]::Right) {
            $dgvChar.ClearSelection()
            $dgvChar.Rows[$e.RowIndex].Selected = $true
            $rVal = [string]$dgvChar.Rows[$e.RowIndex].Cells["RoleId"].Value
            if ($rVal) { $script:SelectedRoleId = $rVal }
        }
    })

$miCharLaunch.Add_Click({
        if (-not $script:SelectedAccName -or (-not $script:SelectedRoleId)) { return }
        $accName = $script:SelectedAccName
        $rep = Get-RealBoxSaveReport $accName (Join-Path $AccountsRoot $accName)
        foreach ($ch in @($rep.Characters)) {
            if ([string]$ch.RoleId -eq [string]$script:SelectedRoleId) {
                [void](Set-BoxTargetCharacter $accName $ch "DBLCLICK")
                Launch-AccountBox $accName
                Schedule-ZigpUiTimerOnce "grid_post_launch" 600 { Refresh-AllBoxesGrid -Force }
                break
            }
        }
    })

$miCharDelete.Add_Click({
        if (-not $script:SelectedAccName) { return }
        $accName = $script:SelectedAccName
        $roleId = $script:SelectedRoleId
        if (-not $roleId -and $dgvChar.SelectedRows.Count -gt 0) {
            $roleId = [string]$dgvChar.SelectedRows[0].Cells["RoleId"].Value
        }
        if (-not $roleId) { return }
        $running = Get-RunningAccountProcesses
        if ($running.ContainsKey($accName)) {
            [System.Windows.Forms.MessageBox]::Show((U "H\u00e3y D\u1eebng Box tr\u01b0\u1edbc khi x\u00f3a nh\u00e2n v\u1eadt kh\u1ecfi file Save!"), "Box dang chay")
            return
        }
        $ans = [System.Windows.Forms.MessageBox]::Show(
            (U "X\u00f3a nh\u00e2n v\u1eadt ID [") + $roleId + (U "] kh\u1ecfi danh s\u00e1ch v\u00e0 b\u1ed9 nh\u1edb Save c\u1ee7a [") + $accName + "]?",
            (U "X\u00e1c nh\u1eadn X\u00f3a Nh\u00e2n V\u1eadt"),
            [System.Windows.Forms.MessageBoxButtons]::YesNo,
            [System.Windows.Forms.MessageBoxIcon]::Question
        )
        if ($ans -eq [System.Windows.Forms.DialogResult]::Yes) {
            $delRes = Remove-CharacterFromBoxSave $accName $roleId
            if ($delRes.Ok) {
                $script:SelectedRoleId = ""
                Refresh-AllBoxesGrid
                Write-AppLog $accName ((U "\u0110\u00e3 x\u00f3a s\u1ea1ch nh\u00e2n v\u1eadt ID [") + $roleId + (U "] kh\u1ecfi Box!"))
            }
        }
    })

$dgvBox.Add_CellEndEdit({
        param($s, $e)
        if ($script:IsUpdatingGrids -or $e.RowIndex -lt 0) { return }
        $row = $dgvBox.Rows[$e.RowIndex]
        $accName = [string]$row.Cells["BoxName"].Value
        $colName = $dgvBox.Columns[$e.ColumnIndex].Name

        $meta = Get-AccountMeta
        $entry = Ensure-AccountMetaEntry $meta $accName
        if ($colName -eq "IpReg") {
            $v = ([string]$row.Cells["IpReg"].Value).Trim()
            $dispDirect = (U "M\u1ea1ng g\u1ed1c")
            $dispBypass = (U "T\u1ea1m g\u1ed1c")
            $dispSyntax = (U "L\u1ed7i c\u00fa ph\u00e1p")
            if (-not $v -or $v -eq "--" -or $v -ieq "Local" -or $v -ieq "Off" -or $v -ieq "Direct" -or $v -eq $dispDirect) {
                if ($v -ne $dispDirect -or (-not $entry.Proxy)) {
                    $entry.Proxy = ""
                    $accDir = Join-Path $AccountsRoot $accName
                    Update-AccountLauncherBat $accName $entry
                    if (((Test-Path function:Test-ZigpShouldRunSync) -and (Test-ZigpShouldRunSync)) -or (-not (Test-Path function:Start-ZigpUiBackgroundPsWork))) {
                        Ensure-SandboxieBox $accName $accDir
                    } else {
                        Start-ZigpUiBackgroundPsWork -TaskKey ("CellEditSbie:" + $accName) -ScriptBody 'param($a,$e); Ensure-SandboxieBox $a.Acc $a.Dir; return $true' -Argument @{ Acc = $accName; Dir = $accDir } -Control $form -ReplacePending
                    }
                }
            }
            elseif ($v.StartsWith($dispBypass) -or $v -eq $dispSyntax) {
                # Ignore unchanged status display label when exiting inline edit
            }
            elseif ($v -notmatch '^[A-Z]{2}\s*\|') {
                $sp = Parse-BoxProxySpec $v
                if ($sp.Mode -ne "INVALID") {
                    if (-not ($entry.Proxy -and $sp.Mode -eq "PROXY" -and (-not $sp.User) -and $entry.Proxy -match ([regex]::Escape("$($sp.Host):$($sp.Port)") + ':'))) {
                        $entry.Proxy = $v
                        $accDir = Join-Path $AccountsRoot $accName
                        Update-AccountLauncherBat $accName $entry
                        if (((Test-Path function:Test-ZigpShouldRunSync) -and (Test-ZigpShouldRunSync)) -or (-not (Test-Path function:Start-ZigpUiBackgroundPsWork))) {
                            Ensure-SandboxieBox $accName $accDir
                        } else {
                            Start-ZigpUiBackgroundPsWork -TaskKey ("CellEditSbie:" + $accName) -ScriptBody 'param($a,$e); Ensure-SandboxieBox $a.Acc $a.Dir; return $true' -Argument @{ Acc = $accName; Dir = $accDir } -Control $form -ReplacePending
                        }
                        Write-AppLog $accName ((U "\u0110\u00e3 c\u1eadp nh\u1eadt Proxy Box -> ") + $v)
                    }
                }
                else {
                    Write-AppLog $accName ((U "Sai \u0111\u1ecbnh d\u1ea1ng Proxy: ") + $v + " (nhap ip:port:user:pass hoac bind:IP)")
                }
            }
        }
        elseif ($colName -eq "Note") {
            $entry.Label = [string]$row.Cells["Note"].Value
        }
        $meta[$accName] = $entry
        Save-AccountMeta $meta
        Refresh-AllBoxesGrid
    })

$dgvBox.Add_CellDoubleClick({
        param($s, $e)
        if ($e.RowIndex -ge 0) {
            $colName = $dgvBox.Columns[$e.ColumnIndex].Name
            if ($colName -in @("BoxName", "Status")) {
                $accName = [string]$dgvBox.Rows[$e.RowIndex].Cells["BoxName"].Value
                Launch-AccountBox $accName
                Schedule-ZigpUiTimerOnce "grid_post_launch" 800 { Refresh-AllBoxesGrid -Force }
            }
        }
    })

$btnRefresh.Add_Click({
        if ($script:BoxReportCache) { $script:BoxReportCache.Clear() }
        if ($script:BoxStaticCache) { $script:BoxStaticCache.Clear() }
        if ($script:ScoutStateFileCache) { $script:ScoutStateFileCache.Clear() }
        if ($script:ScoutMailReportCache) { $script:ScoutMailReportCache.Clear() }
        [void](Get-RunningAccountProcesses $true)
        Refresh-AllBoxesGrid
        Write-AppLog "SYSTEM" (U "\u0110\u00e3 qu\u00e9t l\u1ea1i to\u00e0n b\u1ed9 th\u01b0 m\u1ee5c Save & ti\u1ebfn tr\u00ecnh MASS.exe.")
    })

$btnCreateBox.Add_Click({ Show-BatchCreateBoxDialog })

$btnEditData.Add_Click({ Show-EditAccountDialog $script:SelectedAccName })
$btnProxyMgr.Add_Click({ Show-BulkProxyManagerDialog })
$btnBoxBotMail.Add_Click({ Show-GameMailReaderDialog $script:SelectedAccName })
$btnBoxBotFolder.Add_Click({
        if ($script:SelectedAccName) {
            $p = Join-Path $AccountsRoot "$($script:SelectedAccName)\save"
            if (Test-Path $p) { Start-Process explorer.exe $p }
        }
    })
$btnAutoFill.Add_Click({ Send-CredentialsToGame $script:SelectedAccName })
$btnCreateOrder.Add_Click({ [void](Show-CreateOrderDialog $null) })
$btnOrderHistory.Add_Click({ Show-OrderHistoryDialog })
$btnArrange.Add_Click({
        $isAutoOn = [bool]($script:SysOptConfig -and $script:SysOptConfig.AutoArrangeNew)
        $rawLay = if ($script:SysOptConfig -and $script:SysOptConfig.LayoutMode) { $script:SysOptConfig.LayoutMode.ToUpper() } else { "HORIZONTAL" }
        $curLay = if ($rawLay -eq "CASCADE") { "CASCADE" } else { "HORIZONTAL" }
        $cfgSzMenu = Get-ConfiguredWindowSize
        $szLabel = if ($cfgSzMenu.Label) { $cfgSzMenu.Label } elseif ($cfgSzMenu.KeepGame) { (U "Gi\u1eef c\u1ee1 Game") } else { "$($cfgSzMenu.W)x$($cfgSzMenu.H)" }
        $miArrHoriz.Text   = $(if ($curLay -eq "HORIZONTAL") { (U "\u2022 ") } else { "   " }) + (U "X\u1ebfp Ngang (") + $szLabel + ")"
        $miArrCascade.Text = $(if ($curLay -eq "CASCADE")    { (U "\u2022 ") } else { "   " }) + (U "X\u1ebfp T\u1ea7ng (") + $szLabel + ")"
        $miArrAuto.Text    = $(if ($isAutoOn) { (U "[\u2713] ") } else { "[  ] " }) + (U "T\u1ef1 \u0111\u1ed9ng s\u1eafp x\u1ebfp khi m\u1edf Box")
        $ctxArrangeMenu.Show($btnArrange, (New-Object System.Drawing.Point(0, ($btnArrange.Height + 1))))
    })
$miArrHoriz.Add_Click({
        $script:SysOptConfig.LayoutMode = "HORIZONTAL"
        $script:AutoArrangeSig = ""
        Save-SystemOptConfigToDisk
        Arrange-AllWindows "HORIZONTAL"
    })
$miArrCascade.Add_Click({
        $script:SysOptConfig.LayoutMode = "CASCADE"
        $script:AutoArrangeSig = ""
        Save-SystemOptConfigToDisk
        Arrange-AllWindows "CASCADE"
    })
$miArrAuto.Add_Click({
        $script:SysOptConfig.AutoArrangeNew = (-not [bool]$script:SysOptConfig.AutoArrangeNew)
        $script:AutoArrangeSig = ""
        $script:AutoArrangeSettleLeft = 5
        Save-SystemOptConfigToDisk
        if ($script:SysOptConfig.AutoArrangeNew) {
            Write-AppLog "WINDOW" (U "\u0110\u00e3 B\u1eacT [T\u1ef1 \u0111\u1ed9ng s\u1eafp x\u1ebfp khi m\u1edf Box].")
            Arrange-AllWindows $script:SysOptConfig.LayoutMode $false
        } else {
            Write-AppLog "WINDOW" (U "\u0110\u00e3 T\u1eaeT [T\u1ef1 \u0111\u1ed9ng s\u1eafp x\u1ebfp khi m\u1edf Box].")
        }
    })
$miSysOptDlg.Add_Click({ Show-SystemOptimizeDialog })
$miAutoUpdDlg.Add_Click({ Show-AutoUpdateDialog })

$btnResetIdfa.Add_Click({
        $targets = @()
        foreach ($r in $dgvBox.SelectedRows) {
            $bn = [string]$r.Cells["BoxName"].Value
            if ($bn) { $targets += $bn }
        }
        if ($targets.Count -eq 0 -and $script:SelectedAccName) {
            $targets = @($script:SelectedAccName)
        }
        if ($targets.Count -eq 0) { return }
        $targets = @($targets | Sort-Object { if ($_ -match '(\d+)$') { [int]$matches[1] } else { 9999 } })
        $promptTxt = if ($targets.Count -eq 1) {
            (U "X\u00f3a s\u1ea1ch d\u1eef li\u1ec7u c\u0169 v\u00e0 t\u1ea1o TK Kh\u00e1ch / IDFA m\u1edbi 100% cho [") + $targets[0] + "]?"
        } else {
            (U "X\u00f3a s\u1ea1ch d\u1eef li\u1ec7u c\u0169 v\u00e0 t\u1ea1o TK Kh\u00e1ch / IDFA m\u1edbi 100% cho ") + $targets.Count + (U " Box \u0111ang ch\u1ecdn?")
        }
        $ans = [System.Windows.Forms.MessageBox]::Show(
            $promptTxt,
            (U "X\u00e1c nh\u1eadn L\u00e0m M\u1edbi D\u1eef Li\u1ec7u TK Kh\u00e1ch"),
            [System.Windows.Forms.MessageBoxButtons]::YesNo,
            [System.Windows.Forms.MessageBoxIcon]::Question
        )
        if ($ans -eq [System.Windows.Forms.DialogResult]::Yes) {
            if (((Test-Path function:Test-ZigpShouldRunSync) -and (Test-ZigpShouldRunSync)) -or (-not (Test-Path function:Start-ZigpUiBackgroundPsWork))) {
                foreach ($acc in $targets) {
                    Stop-SingleAccountBox $acc $true
                    $newEntry = Reset-BoxToFreshGuestIdentity $acc $true
                    $newIdfa = if ($newEntry) { $newEntry.Idfa } else { "" }
                    Write-AppLog $acc ((U "\u0110\u00e3 x\u00f3a s\u1ea1ch d\u1eef li\u1ec7u c\u0169 & c\u1ea5p IDFA TK Kh\u00e1ch m\u1edbi 100%: ") + $newIdfa)
                }
                if (Test-Path function:Reload-SandboxieConfiguration) {
                    Reload-SandboxieConfiguration
                }
                Refresh-AllBoxesGrid -Force
            } else {
                foreach ($acc in $targets) {
                    Stop-SingleAccountBox $acc $true
                }
                $bgResetIdfaScript = @'
param($accList, $ctxEnv)
$outList = @()
foreach ($acc in @($accList)) {
    if (-not $acc) { continue }
    $newEntry = Reset-BoxToFreshGuestIdentity $acc $true
    $newIdfa = if ($newEntry) { [string]$newEntry.Idfa } else { "" }
    $outList += @{ Acc = $acc; Idfa = $newIdfa }
}
if (Test-Path function:Reload-SandboxieConfiguration) {
    Reload-SandboxieConfiguration
}
return $outList
'@
                Start-ZigpUiBackgroundPsWork -TaskKey "ResetIdfaBatch" -ScriptBody $bgResetIdfaScript -Argument @($targets) -Control $form -ReplacePending -OnComplete {
                    param($bgOut)
                    $script:AccountMetaCache = $null
                    $script:AccountMetaDiskTicks = 0
                    $script:AccountMetaJsonLast = ""
                    [void](Get-AccountMeta)
                    $items = if ($bgOut -and $bgOut.Ok -and $bgOut.Result) { @($bgOut.Result) } else { @() }
                    foreach ($it in $items) {
                        if (-not $it -or (-not $it.Acc)) { continue }
                        if ($script:BoxReportCache) { [void]$script:BoxReportCache.Remove($it.Acc) }
                        if ($script:BoxStaticCache) { [void]$script:BoxStaticCache.Remove($it.Acc) }
                        Write-AppLog $it.Acc ((U "\u0110\u00e3 x\u00f3a s\u1ea1ch d\u1eef li\u1ec7u c\u0169 & c\u1ea5p IDFA TK Kh\u00e1ch m\u1edbi 100%: ") + $it.Idfa)
                    }
                    Refresh-AllBoxesGrid -Force
                }
            }
        }
    })

$btnImport.Add_Click({ Show-BulkPasteAccountsDialog })

$btnExport.Add_Click({
        $sfd = New-Object System.Windows.Forms.SaveFileDialog
        $sfd.Title = U "Xu\u1ea5t danh s\u00e1ch Box & T\u00e0i kho\u1ea3n th\u1ef1c t\u1ebf"
        $sfd.Filter = "Text Files (*.txt)|*.txt"
        $sfd.FileName = "RoK_Accounts_Export.txt"
        if ($sfd.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
            $meta = Get-AccountMeta
            $out = @()
            foreach ($k in ($meta.Keys | Sort-Object)) {
                $e = $meta[$k]
                $out += "$k|$($e.Username)|$($e.Password)|$($e.Label)|$($e.Idfa)|$($e.Proxy)"
            }
            $out | Set-Content -Path $sfd.FileName -Encoding UTF8
            Write-AppLog "EXPORT" ((U "\u0110\u00e3 xu\u1ea5t ") + $out.Count + " Box ra file.")
        }
    })

