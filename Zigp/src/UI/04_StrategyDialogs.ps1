# ==============================================================================
# UI 04: INTERACTIVE TECH TREE, COMMANDER MANAGER, TALENT TREE & RIFT DIALOGS
# ==============================================================================
function Show-ResearchConfigDialog {
    Load-ResearchConfigFromDisk

    $wa = [System.Windows.Forms.Screen]::FromControl($form).WorkingArea
    $dlgW = [Math]::Max(1180, [Math]::Min(1460, $wa.Width - 36))
    $dlgH = [Math]::Max(660, [Math]::Min(780, $wa.Height - 40))

    $dlg = New-Object System.Windows.Forms.Form
    Initialize-ModernDialog $dlg (U "C\u00e0i \u0111\u1eb7t Nghi\u00ean C\u1ee9u H\u1ecdc Vi\u1ec7n") $dlgW $dlgH
    $dlg.FormBorderStyle = "Sizable"
    $dlg.MaximizeBox = $true
    $dlg.MinimumSize = New-Object System.Drawing.Size(1120, 620)
    $dlg.StartPosition = "CenterScreen"

    $rightW = 264
    $gapX = 12
    $treeW = $dlgW - 32 - $rightW - $gapX
    $rightX = 16 + $treeW + $gapX
    $treeH = $dlgH - 224

    $banner = New-FeatureBanner $dlg 16 10 ($dlgW - 32) "" `
    (U "Nghi\u00ean C\u1ee9u H\u1ecdc Vi\u1ec7n Theo L\u1ecbch") `
    (U "Chu\u1ed9t tr\u00e1i: +1 c\u1ea5p  |  Chu\u1ed9t ph\u1ea3i: -1 c\u1ea5p (h\u1ee7y v\u1ec1 0)  |  Shift+Click: Max / H\u1ee7y ngay (0 Gem).") `
        "research" $null $chkAutoResearch
    $banner.Anchor = "Top, Left, Right"

    # --- Rule Checks + Auto Speedup Research ---
    $cbRPre = New-UiToggleCard $dlg 12  62 224 26 (U "T\u1ef1 m\u1edf nh\u00e1nh \u0110K (Pre-tech)") "" $null ([bool]$script:ResearchConfig.AutoPreTech)
    $cbRSkip = New-UiToggleCard $dlg 242 62 258 26 (U "Nh\u1ea3y b\u01b0\u1edbc khi thi\u1ebfu TN / C\u1ea5p HV") "" $null ([bool]$script:ResearchConfig.SkipBlocked)
    $cbRHelp = New-UiToggleCard $dlg 506 62 226 26 (U "T\u1ef1 thu xong & Xin Tr\u1ee3 gi\u00fap LM") "" $null ([bool]$script:ResearchConfig.AutoHelp)
    $cbRSpd = New-UiToggleCard $dlg 738 62 216 26 (U "Auto t\u0103ng t\u1ed1c Nghi\u00ean c\u1ee9u") "" "speedup" ([bool]$script:ResearchConfig.AutoSpeedup)
    $cbRUniv = New-UiToggleCard $dlg 960 62 144 26 (U "D\u00f9ng ti\u1ebfp TT Chung") "" $null ([bool]$script:ResearchConfig.SpeedupUniversal)

    # --- LEFT/CENTER: FULL-TREE VISUAL RISE OF KINGDOMS TECH TREE ---
    $btnTabEcon = New-UiChip $dlg (U "Kinh T\u1ebf (28)")            16  96 126 26
    $btnTabMil = New-UiChip $dlg (U "Qu\u00e2n S\u1ef1 (43)")       148 96 126 26
    $btnModeFit = New-UiChip $dlg (U "To\u00e0n b\u1ed9 c\u00e2y")   ($rightX - $gapX - 332) 96 102 26
    $btnModeZoom = New-UiChip $dlg (U "Ph\u00f3ng to")                ($rightX - $gapX - 224) 96 80  26
    $btnAddBranchEcon = New-UiChip $dlg (U "+ Th\u00eam c\u1ea3 nh\u00e1nh") ($rightX - $gapX - 138) 96 138 26
    $btnModeFit.Anchor = "Top, Right"
    $btnModeZoom.Anchor = "Top, Right"
    $btnAddBranchEcon.Anchor = "Top, Right"

    $treeView = New-Object RoKTechTreeView
    $treeView.Location = New-Object System.Drawing.Point(16, 128)
    $treeView.Size = New-Object System.Drawing.Size($treeW, $treeH)
    $treeView.Anchor = "Top, Bottom, Left, Right"
    $treeView.FitToView = $true
    $treeView.TechIconsDir = Join-Path $ToolRoot "assets\icons\tech"
    if (-not $script:TechTreeVisualNodes -or $script:TechTreeVisualNodes.Count -eq 0) {
        $vtFallback = Join-Path $BotsDir "06_VisualTreesData.ps1"
        if (Test-Path $vtFallback) { . $vtFallback }
    }
    foreach ($nd in $script:TechTreeVisualNodes) {
        $pArr = [int[]]@($nd.Parents)
        $treeView.AddNode([int]$nd.Type, [int]$nd.Branch, [int]$nd.Col, [single]$nd.RowY, [string]$nd.Name, [string]$nd.Pic, [int]$nd.MaxLv, [int]$nd.CampusLv, $pArr)
    }
    $dlg.Controls.Add($treeView)

    $barY = 128 + $treeH + 6
    $pnlNodeBar = New-Object System.Windows.Forms.Panel
    $pnlNodeBar.Location = New-Object System.Drawing.Point(16, $barY)
    $pnlNodeBar.Size = New-Object System.Drawing.Size($treeW, 32)
    $pnlNodeBar.Anchor = "Bottom, Left, Right"
    $pnlNodeBar.BackColor = $script:UiSurface
    $pnlNodeBar.BorderStyle = "FixedSingle"
    $dlg.Controls.Add($pnlNodeBar)

    $lblSelTech = New-Object System.Windows.Forms.Label
    $lblSelTech.Text = U "Chu\u1ed9t tr\u00e1i tr\u00ean \u00f4: +1 c\u1ea5p  |  Chu\u1ed9t ph\u1ea3i: -1 c\u1ea5p (0 = H\u1ee7y)"
    $lblSelTech.UseMnemonic = $false
    $lblSelTech.ForeColor = $script:UiTextPrimary
    $lblSelTech.Font = New-Object System.Drawing.Font("Segoe UI", 8.25)
    $lblSelTech.Location = New-Object System.Drawing.Point(10, 6)
    $lblSelTech.Size = New-Object System.Drawing.Size(($treeW - 280), 18)
    $lblSelTech.Anchor = "Top, Left, Right"
    $pnlNodeBar.Controls.Add($lblSelTech)

    $lTgtLv = New-Object System.Windows.Forms.Label
    $lTgtLv.Text = U "C\u1ea5p:"
    $lTgtLv.UseMnemonic = $false
    $lTgtLv.ForeColor = $script:UiTextMuted
    $lTgtLv.Location = New-Object System.Drawing.Point(($treeW - 266), 6)
    $lTgtLv.Size = New-Object System.Drawing.Size(34, 18)
    $lTgtLv.Anchor = "Top, Right"
    $pnlNodeBar.Controls.Add($lTgtLv)

    $numEditLv = New-UiStepper $pnlNodeBar ($treeW - 230) 2 84 26 1 10 1 1 ""
    $btnApplyLv = New-UiChip $pnlNodeBar (U "\u0110\u1eb7t c\u1ea5p") ($treeW - 140) 3 72 24
    $btnRemNode = New-UiChip $pnlNodeBar (U "G\u1ee1")                ($treeW - 64)  3 56 24
    $numEditLv.Anchor = "Top, Right"
    $btnApplyLv.Anchor = "Top, Right"
    $btnRemNode.Anchor = "Top, Right"

    # --- RIGHT: SCHEDULED QUEUE (#1 -> #N) ---
    $hdrPlan = New-UiSectionHeader $dlg (U "L\u1ecbch tr\u00ecnh tu\u1ea7n t\u1ef1") $rightX 99 170
    $hdrPlan.Anchor = "Top, Right"

    $lblPlanCount = New-Object System.Windows.Forms.Label
    $lblPlanCount.Text = "0"
    $lblPlanCount.TextAlign = "MiddleRight"
    $lblPlanCount.ForeColor = $script:UiTextMuted
    $lblPlanCount.Font = New-Object System.Drawing.Font("Segoe UI", 8.5, [System.Drawing.FontStyle]::Bold)
    $lblPlanCount.Location = New-Object System.Drawing.Point(($rightX + 174), 99)
    $lblPlanCount.Size = New-Object System.Drawing.Size(($rightW - 174), 18)
    $lblPlanCount.Anchor = "Top, Right"
    $dlg.Controls.Add($lblPlanCount)

    $btnMoveTop = New-UiChip $dlg (U "\u0110\u1ea7u")    $rightX          128 46 24
    $btnMoveUp = New-UiChip $dlg (U "L\u00ean")         ($rightX + 50)   128 44 24
    $btnMoveDown = New-UiChip $dlg (U "Xu\u1ed1ng")       ($rightX + 98)   128 54 24
    $btnDelStep = New-UiChip $dlg (U "X\u00f3a")         ($rightX + 156)  128 44 24
    $btnClearAll = New-UiChip $dlg (U "X\u00f3a h\u1ebft") ($rightX + 204) 128 60 24
    foreach ($mb in @($btnMoveTop, $btnMoveUp, $btnMoveDown, $btnDelStep, $btnClearAll)) {
        $mb.Anchor = "Top, Right"
    }

    $dgvPlan = New-StyledGrid $false
    $dgvPlan.Location = New-Object System.Drawing.Point($rightX, 158)
    $dgvPlan.Size = New-Object System.Drawing.Size($rightW, ($treeH - 30))
    $dgvPlan.Anchor = "Top, Bottom, Right"
    [void]$dgvPlan.Columns.Add("POrd", "#")
    [void]$dgvPlan.Columns.Add("PBr", (U "Nh\u00e1nh"))
    [void]$dgvPlan.Columns.Add("PName", (U "C\u00f4ng Ngh\u1ec7"))
    [void]$dgvPlan.Columns.Add("PLv", (U "C\u1ea5p"))
    $dgvPlan.Columns["POrd"].Width = 32
    $dgvPlan.Columns["PBr"].Width = 48
    $dgvPlan.Columns["PName"].AutoSizeMode = [System.Windows.Forms.DataGridViewAutoSizeColumnMode]::Fill
    $dgvPlan.Columns["PLv"].Width = 44
    $dgvPlan.Columns["POrd"].DefaultCellStyle.Alignment = "MiddleCenter"
    $dgvPlan.Columns["PLv"].DefaultCellStyle.Alignment = "MiddleCenter"
    $dlg.Controls.Add($dgvPlan)

    $tbRStatus = New-QuietStatusBar $dlg $rightX $barY $rightW
    $tbRStatus.Parent.Anchor = "Bottom, Right"

    # Read live researched levels from selected Box (if tech_snap.txt exists)
    $liveTechLv = @{}
    $snapAcc = if ($script:SelectedAccName) { $script:SelectedAccName } else { "Acc_1" }
    $tSnapPath = Join-Path $AccountsRoot "$snapAcc\save\tech_snap.txt"
    if (Test-Path $tSnapPath) {
        try {
            $rawTs = [System.IO.File]::ReadAllText($tSnapPath, [System.Text.Encoding]::ASCII).Trim()
            foreach ($kv in ($rawTs -split ',')) {
                if ($kv -match '^(\d+):(\d+)$') {
                    $liveTechLv[[int]$matches[1]] = [int]$matches[2]
                }
            }
        }
        catch {}
    }

    $script:ResDlgPlan = New-Object System.Collections.ArrayList
    foreach ($s in @($script:ResearchConfig.Schedule)) {
        if ($null -ne $s -and $script:ResearchByType.ContainsKey([int]$s.Type)) {
            [void]$script:ResDlgPlan.Add(@{ Type = [int]$s.Type; TargetLv = [int]$s.TargetLv })
        }
    }

    $visNodeByType = @{}
    $childrenByParent = @{}
    foreach ($vn in $script:TechTreeVisualNodes) {
        $cid = [int]$vn.Type
        $visNodeByType[$cid] = $vn
        foreach ($p in @($vn.Parents)) {
            $pidInt = [int]$p
            if ($pidInt -gt 0) {
                if (-not $childrenByParent.ContainsKey($pidInt)) {
                    $childrenByParent[$pidInt] = New-Object System.Collections.Generic.List[int]
                }
                $childrenByParent[$pidInt].Add($cid)
            }
        }
    }

    $script:ResDlgActiveBranch = 1
    $script:ResDlgSelectedType = 101
    $script:ResDlgSyncing = $false

    $updateSelectedInfoBar = {
        param([int]$selType, [int]$curGoal)
        if ($script:ResearchByType.ContainsKey($selType)) {
            $selRc = $script:ResearchByType[$selType]
            $liveCur = if ($liveTechLv.ContainsKey($selType)) { [int]$liveTechLv[$selType] } else { 0 }
            $script:ResDlgSyncing = $true
            try {
                $numEditLv.Maximum = [int]$selRc.MaxLv
                $numEditLv.Value = if ($curGoal -gt 0) { [Math]::Min([int]$selRc.MaxLv, $curGoal) } else { 1 }
            }
            finally { $script:ResDlgSyncing = $false }
            $stTag = " [Ch\u1ecdn: $curGoal/$($selRc.MaxLv)]"
            $lvTag = if ($liveCur -gt 0) { " | Game: Lv$liveCur" } else { "" }
            $lblSelTech.Text = $selRc.Name + " (HV Lv" + $selRc.CampusLv + ")" + (U $stTag) + $lvTag
        }
    }

    $syncTreeAndGrid = {
        param([int]$selectPlanIdx = -1)
        $treeView.ResetAllPlanStates()
        $maxGoalByType = @{}
        $firstOrdByType = @{}
        for ($i = 0; $i -lt $script:ResDlgPlan.Count; $i++) {
            $tt = [int]$script:ResDlgPlan[$i].Type
            $tl = [int]$script:ResDlgPlan[$i].TargetLv
            if ((-not $maxGoalByType.ContainsKey($tt)) -or $tl -gt $maxGoalByType[$tt]) {
                $maxGoalByType[$tt] = $tl
            }
            if (-not $firstOrdByType.ContainsKey($tt)) {
                $firstOrdByType[$tt] = ($i + 1)
            }
        }
        foreach ($vn in $script:TechTreeVisualNodes) {
            $tt = [int]$vn.Type
            $curL = if ($liveTechLv.ContainsKey($tt)) { [int]$liveTechLv[$tt] } else { 0 }
            $tgtL = if ($maxGoalByType.ContainsKey($tt)) { [int]$maxGoalByType[$tt] } else { 0 }
            $ordI = if ($firstOrdByType.ContainsKey($tt)) { [int]$firstOrdByType[$tt] } else { 0 }
            $treeView.UpdateNodeState($tt, $curL, $tgtL, $ordI)
        }
        $treeView.SelectedTypeId = $script:ResDlgSelectedType
        $treeView.RefreshTree()

        $script:ResDlgSyncing = $true
        $dgvPlan.SuspendLayout()
        try {
            $dgvPlan.Rows.Clear()
            for ($i = 0; $i -lt $script:ResDlgPlan.Count; $i++) {
                $st = $script:ResDlgPlan[$i]
                $tt = [int]$st.Type
                $tl = [int]$st.TargetLv
                if (-not $script:ResearchByType.ContainsKey($tt)) { continue }
                $rc = $script:ResearchByType[$tt]
                $brTxt = if ($rc.Branch -eq "ECON") { U "K.T\u1ebf" } else { U "Q.S\u1ef1" }
                $lvTxt = "$tl/$($rc.MaxLv)"
                $rIdx = $dgvPlan.Rows.Add(("#" + ($i + 1)), $brTxt, $rc.Name, $lvTxt)
                $dgvPlan.Rows[$rIdx].Cells[0].Style.ForeColor = $script:UiTextMuted
                $dgvPlan.Rows[$rIdx].Cells[1].Style.ForeColor = $script:UiTextSub
                $dgvPlan.Rows[$rIdx].Cells[3].Style.ForeColor = [System.Drawing.Color]::FromArgb(147, 197, 253)
            }
            $dgvPlan.ClearSelection()
            if ($dgvPlan.Rows.Count -gt 0 -and $selectPlanIdx -ge 0) {
                if ($selectPlanIdx -ge $dgvPlan.Rows.Count) { $selectPlanIdx = $dgvPlan.Rows.Count - 1 }
                $dgvPlan.Rows[$selectPlanIdx].Selected = $true
                $dgvPlan.CurrentCell = $dgvPlan.Rows[$selectPlanIdx].Cells[0]
            }
        }
        finally {
            $dgvPlan.ResumeLayout()
            $script:ResDlgSyncing = $false
        }
        $lblPlanCount.Text = ([string]$script:ResDlgPlan.Count) + (U " b\u01b0\u1edbc")

        $selGoal = if ($maxGoalByType.ContainsKey($script:ResDlgSelectedType)) { [int]$maxGoalByType[$script:ResDlgSelectedType] } else { 0 }
        & $updateSelectedInfoBar $script:ResDlgSelectedType $selGoal
    }

    $ensureParentsInPlan = {
        param([int]$targetType)
        if (-not $cbRPre.Checked) { return 0 }
        $chain = New-Object System.Collections.Generic.List[int]
        $visited = @{}
        $visitFn = {
            param([int]$t)
            if ($visited.ContainsKey($t) -or (-not $visNodeByType.ContainsKey($t))) { return }
            $visited[$t] = $true
            foreach ($p in @($visNodeByType[$t].Parents)) {
                if ([int]$p -gt 0) { & $visitFn ([int]$p) }
            }
            if ($t -ne $targetType) { $chain.Add($t) }
        }
        & $visitFn $targetType
        $existingSet = @{}
        foreach ($it in $script:ResDlgPlan) { $existingSet[[int]$it.Type] = $true }
        $addedCount = 0
        foreach ($preId in $chain) {
            if (-not $existingSet.ContainsKey($preId)) {
                [void]$script:ResDlgPlan.Add(@{ Type = $preId; TargetLv = 1 })
                $existingSet[$preId] = $true
                $addedCount++
            }
        }
        return $addedCount
    }

    $removeNodeAndDescendants = {
        param([int]$rootType)
        $toRemove = New-Object 'System.Collections.Generic.HashSet[int]'
        $queue = New-Object 'System.Collections.Generic.Queue[int]'
        [void]$toRemove.Add($rootType)
        $queue.Enqueue($rootType)
        while ($queue.Count -gt 0) {
            $curr = $queue.Dequeue()
            if ($childrenByParent.ContainsKey($curr)) {
                foreach ($chId in $childrenByParent[$curr]) {
                    if ($toRemove.Add($chId)) {
                        $queue.Enqueue($chId)
                    }
                }
            }
        }
        for ($i = $script:ResDlgPlan.Count - 1; $i -ge 0; $i--) {
            if ($toRemove.Contains([int]$script:ResDlgPlan[$i].Type)) {
                $script:ResDlgPlan.RemoveAt($i)
            }
        }
    }

    $setNodeGoalInPlan = {
        param([int]$tt, [int]$goalLv)
        if (-not $script:ResearchByType.ContainsKey($tt)) { return }
        $mx = [int]$script:ResearchByType[$tt].MaxLv
        if ($goalLv -le 0) {
            & $removeNodeAndDescendants $tt
            & $syncTreeAndGrid -1
            return
        }
        $effLv = [Math]::Min($mx, [Math]::Max(1, $goalLv))
        $addedParents = & $ensureParentsInPlan $tt
        $foundIdx = -1
        for ($i = $script:ResDlgPlan.Count - 1; $i -ge 0; $i--) {
            if ([int]$script:ResDlgPlan[$i].Type -eq $tt) {
                $foundIdx = $i
                break
            }
        }
        if ($foundIdx -ge 0) {
            $script:ResDlgPlan[$foundIdx] = @{ Type = $tt; TargetLv = $effLv }
            if ($addedParents -eq 0 -and $dgvPlan.Rows.Count -eq $script:ResDlgPlan.Count) {
                # Zero-lag fast path: update ONLY the 1 modified node + 1 grid cell
                $curL = if ($liveTechLv.ContainsKey($tt)) { [int]$liveTechLv[$tt] } else { 0 }
                $treeView.UpdateNodeState($tt, $curL, $effLv, ($foundIdx + 1))
                $treeView.SelectedTypeId = $tt
                $treeView.RefreshTree()
                $script:ResDlgSyncing = $true
                try {
                    $dgvPlan.Rows[$foundIdx].Cells[3].Value = "$effLv/$mx"
                    $dgvPlan.ClearSelection()
                    $dgvPlan.Rows[$foundIdx].Selected = $true
                    $dgvPlan.CurrentCell = $dgvPlan.Rows[$foundIdx].Cells[0]
                }
                finally { $script:ResDlgSyncing = $false }
                & $updateSelectedInfoBar $tt $effLv
            }
            else {
                & $syncTreeAndGrid $foundIdx
            }
        }
        else {
            $newIdx = $script:ResDlgPlan.Add(@{ Type = $tt; TargetLv = $effLv })
            & $syncTreeAndGrid $newIdx
        }
    }

    $syncViewModeChips = {
        $btnModeFit.IsActive = [bool]$treeView.FitToView
        $btnModeZoom.IsActive = (-not [bool]$treeView.FitToView)
    }

    $switchTechBranch = {
        param([int]$br)
        $script:ResDlgActiveBranch = $br
        $btnTabEcon.IsActive = ($br -eq 1)
        $btnTabMil.IsActive = ($br -eq 2)
        $hdrT = if ($br -eq 1) { U "C\u00d4NG NGH\u1ec6 KINH T\u1ebe (28)" } else { U "C\u00d4NG NGH\u1ec6 QU\u00c2N S\u1ef0 (43)" }
        $hintT = if ($treeView.FitToView) {
            U "Chu\u1ed9t tr\u00e1i: +1 c\u1ea5p  |  Chu\u1ed9t ph\u1ea3i: -1 c\u1ea5p (v\u1ec1 0 = H\u1ee7y)  |  Shift+Click: Max / H\u1ee7y"
        }
        else {
            U "Chu\u1ed9t tr\u00e1i: +1 c\u1ea5p  |  Chu\u1ed9t ph\u1ea3i: -1 c\u1ea5p  |  L\u0103n/K\u00e9o: Tr\u01b0\u1ee3t ngang"
        }
        $treeView.SetBranch($br, $hdrT, $hintT)
        & $syncViewModeChips
    }

    $btnTabEcon.Add_Click({ & $switchTechBranch 1 })
    $btnTabMil.Add_Click({ & $switchTechBranch 2 })
    $btnModeFit.Add_Click({
            $treeView.SetFitToView($true)
            & $switchTechBranch $script:ResDlgActiveBranch
        })
    $btnModeZoom.Add_Click({
            $treeView.SetFitToView($false)
            & $switchTechBranch $script:ResDlgActiveBranch
        })

    $treeView.add_NodeClicked({
            param($sender, $e)
            $tt = [int]$e.TypeId
            $script:ResDlgSelectedType = $tt
            $curMaxGoal = 0
            foreach ($it in $script:ResDlgPlan) {
                if ([int]$it.Type -eq $tt -and [int]$it.TargetLv -gt $curMaxGoal) {
                    $curMaxGoal = [int]$it.TargetLv
                }
            }
            $mx = [int]$script:ResearchByType[$tt].MaxLv
            $isShift = (([System.Windows.Forms.Control]::ModifierKeys -band [System.Windows.Forms.Keys]::Shift) -ne 0)

            if ($e.Button -eq [System.Windows.Forms.MouseButtons]::Right) {
                if ($curMaxGoal -gt 0) {
                    $nextLv = if ($isShift) { 0 } else { $curMaxGoal - 1 }
                    & $setNodeGoalInPlan $tt $nextLv
                }
                else {
                    & $updateSelectedInfoBar $tt 0
                }
                return
            }
            if ($e.Button -eq [System.Windows.Forms.MouseButtons]::Left) {
                $nextLv = if ($isShift) { $mx } else { [Math]::Min($mx, $curMaxGoal + 1) }
                if ($nextLv -ne $curMaxGoal) {
                    & $setNodeGoalInPlan $tt $nextLv
                }
                else {
                    & $updateSelectedInfoBar $tt $curMaxGoal
                }
            }
        })

    $btnApplyLv.Add_Click({
            $v = 1; if (-not [int]::TryParse($numEditLv.Text.Trim(), [ref]$v)) { $v = [int]$numEditLv.Value }
            & $setNodeGoalInPlan $script:ResDlgSelectedType $v
        })
    $btnRemNode.Add_Click({
            & $setNodeGoalInPlan $script:ResDlgSelectedType 0
        })

    $dgvPlan.Add_SelectionChanged({
            if ($script:ResDlgSyncing -or (-not $dgvPlan.Focused) -or $dgvPlan.SelectedRows.Count -le 0) { return }
            $idx = $dgvPlan.SelectedRows[0].Index
            if ($idx -ge 0 -and $idx -lt $script:ResDlgPlan.Count) {
                $tt = [int]$script:ResDlgPlan[$idx].Type
                $tl = [int]$script:ResDlgPlan[$idx].TargetLv
                $script:ResDlgSelectedType = $tt
                if ($visNodeByType.ContainsKey($tt)) {
                    $wantBr = [int]$visNodeByType[$tt].Branch
                    if ($wantBr -ne $script:ResDlgActiveBranch) {
                        & $switchTechBranch $wantBr
                    }
                    $treeView.SelectedTypeId = $tt
                    $treeView.ScrollToNode($tt)
                }
                if ($script:ResearchByType.ContainsKey($tt)) {
                    $selRc = $script:ResearchByType[$tt]
                    $script:ResDlgSyncing = $true
                    try {
                        $numEditLv.Maximum = [int]$selRc.MaxLv
                        $numEditLv.Value = [Math]::Min([int]$selRc.MaxLv, [Math]::Max(1, $tl))
                    }
                    finally { $script:ResDlgSyncing = $false }
                    $lblSelTech.Text = $selRc.Name + " (#" + ($idx + 1) + " - Lv " + $tl + "/" + $selRc.MaxLv + ")"
                }
            }
        })

    $btnAddBranchEcon.Add_Click({
            $wantBrStr = if ($script:ResDlgActiveBranch -eq 1) { "ECON" } else { "MIL" }
            $existingTypes = @{}
            foreach ($s in $script:ResDlgPlan) { $existingTypes[[int]$s.Type] = [int]$s.TargetLv }
            foreach ($rc in $script:ResearchCatalog) {
                if ($rc.Branch -eq $wantBrStr) {
                    $tt = [int]$rc.Type
                    $mx = [int]$rc.MaxLv
                    if (-not $existingTypes.ContainsKey($tt)) {
                        [void]$script:ResDlgPlan.Add(@{ Type = $tt; TargetLv = $mx })
                    }
                    elseif ($existingTypes[$tt] -lt $mx) {
                        for ($i = $script:ResDlgPlan.Count - 1; $i -ge 0; $i--) {
                            if ([int]$script:ResDlgPlan[$i].Type -eq $tt) {
                                $script:ResDlgPlan[$i] = @{ Type = $tt; TargetLv = $mx }
                                break
                            }
                        }
                    }
                }
            }
            & $syncTreeAndGrid ($script:ResDlgPlan.Count - 1)
        })

    $btnMoveUp.Add_Click({
            if ($dgvPlan.SelectedRows.Count -le 0) { return }
            $idx = $dgvPlan.SelectedRows[0].Index
            if ($idx -gt 0 -and $idx -lt $script:ResDlgPlan.Count) {
                $tmp = $script:ResDlgPlan[$idx - 1]
                $script:ResDlgPlan[$idx - 1] = $script:ResDlgPlan[$idx]
                $script:ResDlgPlan[$idx] = $tmp
                & $syncTreeAndGrid ($idx - 1)
            }
        })
    $btnMoveDown.Add_Click({
            if ($dgvPlan.SelectedRows.Count -le 0) { return }
            $idx = $dgvPlan.SelectedRows[0].Index
            if ($idx -ge 0 -and $idx -lt ($script:ResDlgPlan.Count - 1)) {
                $tmp = $script:ResDlgPlan[$idx + 1]
                $script:ResDlgPlan[$idx + 1] = $script:ResDlgPlan[$idx]
                $script:ResDlgPlan[$idx] = $tmp
                & $syncTreeAndGrid ($idx + 1)
            }
        })
    $btnMoveTop.Add_Click({
            if ($dgvPlan.SelectedRows.Count -le 0) { return }
            $idx = $dgvPlan.SelectedRows[0].Index
            if ($idx -gt 0 -and $idx -lt $script:ResDlgPlan.Count) {
                $item = $script:ResDlgPlan[$idx]
                $script:ResDlgPlan.RemoveAt($idx)
                $script:ResDlgPlan.Insert(0, $item)
                & $syncTreeAndGrid 0
            }
        })
    $btnDelStep.Add_Click({
            if ($dgvPlan.SelectedRows.Count -le 0) { return }
            $idx = $dgvPlan.SelectedRows[0].Index
            if ($idx -ge 0 -and $idx -lt $script:ResDlgPlan.Count) {
                $delType = [int]$script:ResDlgPlan[$idx].Type
                & $removeNodeAndDescendants $delType
                $nextSel = [Math]::Min($idx, $script:ResDlgPlan.Count - 1)
                & $syncTreeAndGrid $nextSel
            }
        })
    $btnClearAll.Add_Click({
            $script:ResDlgPlan.Clear()
            & $syncTreeAndGrid -1
        })

    $updateLiveResearchBox = {
        $running = Get-RunningAccountProcesses
        if ($running.Count -eq 0) {
            $tbRStatus.Text = U "Tr\u1ea1ng th\u00e1i: Ch\u01b0a c\u00f3 Box \u0111ang m\u1edf Game."
        }
        else {
            $lines = @()
            foreach ($acc in ($running.Keys | Sort-Object)) {
                $sv = Get-BoxScoutSaveState $acc
                $lines += ("${acc}: " + (Format-ResearchStatusSummary $sv))
            }
            $tbRStatus.Text = ($lines -join "  |  ")
        }
    }

    $commitDialogToResearchConfig = {
        $script:ResearchConfig.AutoPreTech = [bool]$cbRPre.Checked
        $script:ResearchConfig.SkipBlocked = [bool]$cbRSkip.Checked
        $script:ResearchConfig.AutoHelp = [bool]$cbRHelp.Checked
        $script:ResearchConfig.AutoSpeedup = [bool]$cbRSpd.Checked
        $script:ResearchConfig.SpeedupUniversal = [bool]$cbRUniv.Checked
        $newSched = @()
        foreach ($s in $script:ResDlgPlan) {
            $newSched += @{ Type = [int]$s.Type; TargetLv = [int]$s.TargetLv }
        }
        $script:ResearchConfig.Schedule = $newSched
        Save-ResearchConfigToDisk

        if ($null -ne $chkAutoResearch -and $chkAutoResearch.Checked -ne $banner.MasterChecked) {
            $script:SyncingChecks = $true
            try { $chkAutoResearch.Checked = $banner.MasterChecked } finally { $script:SyncingChecks = $false }
        }
        if (Get-Command Update-LeftFuncCards -ErrorAction SilentlyContinue) { Update-LeftFuncCards }

        $wantRes = [bool]($banner.MasterChecked -or ($chkAutoResearch -and $chkAutoResearch.Checked))
        if (Get-Command Invoke-ZigpFeatureFlagSync -ErrorAction SilentlyContinue) {
            Invoke-ZigpFeatureFlagSync -Feature "Research" -Enabled $wantRes -Control $form -SyncFallback {
                param($enFlag)
                Get-ChildItem -Path $AccountsRoot -Directory -ErrorAction SilentlyContinue | ForEach-Object {
                    if ([bool]$enFlag) { [void](Enable-BoxDirectAutoResearchSave $_.Name) }
                    else { Disable-BoxDirectAutoResearchSave $_.Name }
                }
            }
        } else {
            Get-ChildItem -Path $AccountsRoot -Directory -ErrorAction SilentlyContinue | ForEach-Object {
                if ($wantRes) { [void](Enable-BoxDirectAutoResearchSave $_.Name) }
                else { Disable-BoxDirectAutoResearchSave $_.Name }
            }
        }
    }

    & $switchTechBranch 1
    & $syncTreeAndGrid -1
    & $updateLiveResearchBox

    $btnY = $dlgH - 46
    $btnRRunNow = New-MinimalButton (U "Ch\u1ea1y ngay")                16              $btnY 116 32 $false
    $btnRSave = New-MinimalButton (U "L\u01b0u l\u1ecbch tr\u00ecnh") ($dlgW - 240)   $btnY 136 32 $true
    $btnRCancel = New-MinimalButton (U "\u0110\u00f3ng")                ($dlgW - 98)    $btnY 82  32 $false
    $btnRRunNow.Anchor = "Bottom, Left"
    $btnRSave.Anchor = "Bottom, Right"
    $btnRCancel.Anchor = "Bottom, Right"
    $dlg.Controls.AddRange(@($btnRRunNow, $btnRSave, $btnRCancel))

    $btnRRunNow.Add_Click({
            if ($script:ResDlgPlan.Count -le 0) {
                [System.Windows.Forms.MessageBox]::Show((U "L\u1ecbch tr\u00ecnh \u0111ang tr\u1ed1ng! H\u00e3y b\u1ea5m chu\u1ed9t tr\u00e1i ch\u1ecdn c\u00e1c \u00f4 tr\u00ean C\u00e2y C\u00f4ng Ngh\u1ec7 tr\u01b0\u1edbc."), (U "Ch\u01b0a c\u00f3 l\u1ecbch tr\u00ecnh"))
                return
            }
            $banner.SetMasterCheckedSilent($true)
            & $commitDialogToResearchConfig
            $runResNow = {
                param($dArg)
                $running = Get-RunningAccountProcesses $false
                foreach ($acc in ($running.Keys | Sort-Object)) {
                    Invoke-AutoResearchStepForBox $acc $true
                }
                if ($dArg -and $dArg.Dlg -and (-not $dArg.Dlg.IsDisposed) -and $dArg.Dlg.Visible -and $dArg.UpdateFn) {
                    try { & $dArg.UpdateFn } catch {}
                }
                Refresh-AllBoxesGrid
            }
            $rTag = @{ Dlg = $dlg; UpdateFn = $updateLiveResearchBox }
            if ((Test-Path function:Test-ZigpShouldRunSync) -and (-not (Test-ZigpShouldRunSync)) -and (Test-Path function:Schedule-ZigpUiTimerOnce)) {
                Schedule-ZigpUiTimerOnce "dlg_run_research" 40 $runResNow $rTag
            } else {
                & $runResNow $rTag
            }
        })

    $btnRSave.Add_Click({
            & $commitDialogToResearchConfig
            $cfgSum = Get-ResearchConfigSummaryText
            Write-AppLog "NGHIEN_CUU" ((U "\u0110\u00e3 l\u01b0u [C\u00e2y L\u1ecbch Tr\u00ecnh Nghi\u00ean C\u1ee9u]: ") + $cfgSum)
            $dlg.DialogResult = [System.Windows.Forms.DialogResult]::OK
            $dlg.Close()
        })
    $btnRCancel.Add_Click({ $dlg.Close() })
    [void]$dlg.ShowDialog($form)
}

function Format-CommanderTalentModeReadable([string]$code) {
    if (-not $code -or $code -eq "NONE") { return (U "Kh\u00f4ng t\u1ef1 c\u1ed9ng") }
    if ($code -match '^CUSTOM_') {
        $cnt = @([regex]::Matches($code, '\d+x\d+')).Count
        return ((U "C\u00e2y t\u1ef1 ch\u1ecdn (") + $cnt + (U " \u00f4)"))
    }
    if ($script:TalentModeLabelByCode.ContainsKey($code)) {
        return $script:TalentModeLabelByCode[$code]
    }
    return $code
}

function Show-CommanderTalentTreeDialog([int]$heroId, [string]$heroName, [string]$initialMode) {
    $tdlg = New-Object System.Windows.Forms.Form
    Initialize-ModernDialog $tdlg ((U "C\u00e2y Ti\u1ec1m N\u0103ng - ") + $heroName + " (#" + $heroId + ")") 1020 740

    $catInfo = Get-CommanderCatalogInfo $heroId
    if (-not $script:TalentTreeVisualNodes -or $script:TalentTreeVisualNodes.Count -eq 0) {
        $vtFallback = Join-Path $BotsDir "06_VisualTreesData.ps1"
        if (Test-Path $vtFallback) { . $vtFallback }
    }
    $trees = @()
    if ($script:HeroTalentTreesMap -and $script:HeroTalentTreesMap.ContainsKey($heroId)) {
        $trees = @($script:HeroTalentTreesMap[$heroId])
    }
    else {
        foreach ($tg in ($catInfo.Tags -split ',')) {
            if ($tg -match '^\d+$') { $trees += [int]$tg }
        }
    }
    if ($trees.Count -eq 0) { $trees = @(1, 7, 11) }

    $getTreeLabel = {
        param([int]$trId)
        $k = "TAG_" + $trId
        if ($script:TalentModeLabelByCode.ContainsKey($k)) {
            return ($script:TalentModeLabelByCode[$k] -replace '^.*:\s*', '')
        }
        return ("Nh\u00e1nh #" + $trId)
    }

    $brNames = @(
        (& $getTreeLabel [int]$trees[0]),
        (if ($trees.Count -ge 2) { & $getTreeLabel [int]$trees[1] } else { "" }),
        (if ($trees.Count -ge 3) { & $getTreeLabel [int]$trees[2] } else { "" })
    )

    # Top Preset & Control Toolbar (Neutral Modern)
    $pnlTBar = New-Object System.Windows.Forms.Panel
    $pnlTBar.Location = New-Object System.Drawing.Point(16, 10)
    $pnlTBar.Size = New-Object System.Drawing.Size(988, 36)
    $pnlTBar.BackColor = $script:UiSurface
    $pnlTBar.BorderStyle = "FixedSingle"
    $tdlg.Controls.Add($pnlTBar)

    $lblPreT = New-Object System.Windows.Forms.Label
    $lblPreT.Text = U "\u0110i\u1ec1n nhanh:"
    $lblPreT.ForeColor = $script:UiTextMuted
    $lblPreT.Font = New-Object System.Drawing.Font("Segoe UI", 8.5, [System.Drawing.FontStyle]::Bold)
    $lblPreT.Location = New-Object System.Drawing.Point(10, 8)
    $lblPreT.Size = New-Object System.Drawing.Size(78, 18)
    $pnlTBar.Controls.Add($lblPreT)

    $btnPre1 = New-UiChip $pnlTBar (U "B\u1ed9 \u0111\u1ec1 xu\u1ea5t #1")         90  5 120 24
    $btnPre2 = New-UiChip $pnlTBar (U "B\u1ed9 \u0111\u1ec1 xu\u1ea5t #2")         214 5 120 24
    $btnFull1 = New-UiChip $pnlTBar ("+ " + $brNames[0])                              338 5 110 24
    $btnFull2 = New-UiChip $pnlTBar ("+ " + $brNames[1])                              452 5 110 24
    $btnFull3 = New-UiChip $pnlTBar ("+ " + $brNames[2])                              566 5 110 24
    $btnClrTal = New-UiChip $pnlTBar (U "X\u00f3a \u0111i\u1ec3m")                    680 5 80  24
    $btnResetV = New-UiChip $pnlTBar (U "C\u0103n gi\u1eefa")                         764 5 76  24

    $lblPtsSum = New-Object System.Windows.Forms.Label
    $lblPtsSum.Text = "0 / 74"
    $lblPtsSum.TextAlign = "MiddleRight"
    $lblPtsSum.ForeColor = $script:UiTextMuted
    $lblPtsSum.Font = New-Object System.Drawing.Font("Segoe UI", 8.5, [System.Drawing.FontStyle]::Bold)
    $lblPtsSum.Location = New-Object System.Drawing.Point(844, 8)
    $lblPtsSum.Size = New-Object System.Drawing.Size(134, 18)
    $pnlTBar.Controls.Add($lblPtsSum)

    # 3-Lobed Radial Constellation Talent Tree View (matching authentic game screenshot)
    $talTree = New-Object RoKRadialTalentTreeView
    $talTree.Location = New-Object System.Drawing.Point(16, 52)
    $talTree.Size = New-Object System.Drawing.Size(988, 626)
    $talTree.TalentIconsDir = Join-Path $ToolRoot "assets\icons\talent"
    $talTree.SetHeroInfo($heroId, $heroName, [int]$catInfo.Rare, [int[]]$trees, [string[]]$brNames)

    $talNodeById = @{}
    for ($bi = 0; $bi -lt $trees.Count; $bi++) {
        $trId = [int]$trees[$bi]
        foreach ($tn in $script:TalentTreeVisualNodes) {
            if ([int]$tn.Tree -eq $trId) {
                $talNodeById[[int]$tn.Id] = $tn
                $pArr = [int[]]@($tn.Parents)
                $talTree.AddNode([int]$tn.Id, $trId, $bi, [int]$tn.Col, [single]$tn.RowY, [string]$tn.Name, [string]$tn.Pic, [int]$tn.MaxLv, $pArr)
            }
        }
    }
    $tdlg.Controls.Add($talTree)

    $script:TalDlgOrder = New-Object System.Collections.ArrayList
    $script:TalDlgResultCode = $null

    $addTalentWithParents = {
        param([int]$nid, [int]$goalLv)
        if (-not $talNodeById.ContainsKey($nid)) { return }
        $visitParents = {
            param([int]$curId)
            if (-not $talNodeById.ContainsKey($curId)) { return }
            $nd = $talNodeById[$curId]
            $ps = @($nd.Parents)
            if ($ps.Count -gt 0) {
                $anyParentMax = $false
                foreach ($parId in $ps) {
                    $pMax = [int]$talNodeById[[int]$parId].MaxLv
                    foreach ($it in $script:TalDlgOrder) {
                        if ([int]$it.Id -eq [int]$parId -and [int]$it.Lv -ge $pMax) { $anyParentMax = $true; break }
                    }
                    if ($anyParentMax) { break }
                }
                if (-not $anyParentMax) {
                    $firstP = [int]$ps[0]
                    & $visitParents $firstP
                    $fpMax = [int]$talNodeById[$firstP].MaxLv
                    $foundP = -1
                    for ($k = 0; $k -lt $script:TalDlgOrder.Count; $k++) {
                        if ([int]$script:TalDlgOrder[$k].Id -eq $firstP) { $foundP = $k; break }
                    }
                    if ($foundP -ge 0) {
                        $script:TalDlgOrder[$foundP] = @{ Id = $firstP; Lv = $fpMax }
                    }
                    else {
                        [void]$script:TalDlgOrder.Add(@{ Id = $firstP; Lv = $fpMax })
                    }
                }
            }
        }
        & $visitParents $nid
        $mx = [int]$talNodeById[$nid].MaxLv
        $eff = [Math]::Min($mx, [Math]::Max(1, $goalLv))
        $idx = -1
        for ($k = 0; $k -lt $script:TalDlgOrder.Count; $k++) {
            if ([int]$script:TalDlgOrder[$k].Id -eq $nid) { $idx = $k; break }
        }
        if ($idx -ge 0) {
            $script:TalDlgOrder[$idx] = @{ Id = $nid; Lv = $eff }
        }
        else {
            [void]$script:TalDlgOrder.Add(@{ Id = $nid; Lv = $eff })
        }
    }

    $removeTalent = {
        param([int]$nid)
        $idx = -1
        for ($k = 0; $k -lt $script:TalDlgOrder.Count; $k++) {
            if ([int]$script:TalDlgOrder[$k].Id -eq $nid) { $idx = $k; break }
        }
        if ($idx -ge 0) {
            $curLv = [int]$script:TalDlgOrder[$idx].Lv
            if ($curLv -gt 1) {
                $script:TalDlgOrder[$idx] = @{ Id = $nid; Lv = ($curLv - 1) }
            }
            else {
                $script:TalDlgOrder.RemoveAt($idx)
                $toCheck = $true
                while ($toCheck) {
                    $toCheck = $false
                    $remIdx = -1
                    for ($i = $script:TalDlgOrder.Count - 1; $i -ge 0; $i--) {
                        $cId = [int]$script:TalDlgOrder[$i].Id
                        if (-not $talNodeById.ContainsKey($cId)) { continue }
                        $ps = @($talNodeById[$cId].Parents)
                        if ($ps.Count -gt 0) {
                            $hasValidParent = $false
                            foreach ($parId in $ps) {
                                foreach ($ordIt in $script:TalDlgOrder) {
                                    if ([int]$ordIt.Id -eq [int]$parId -and [int]$ordIt.Lv -ge [int]$talNodeById[[int]$parId].MaxLv) {
                                        $hasValidParent = $true; break
                                    }
                                }
                                if ($hasValidParent) { break }
                            }
                            if (-not $hasValidParent) {
                                $remIdx = $i; break
                            }
                        }
                    }
                    if ($remIdx -ge 0) {
                        $script:TalDlgOrder.RemoveAt($remIdx)
                        $toCheck = $true
                    }
                }
            }
        }
    }

    $loadModeIntoTalOrder = {
        param([string]$mCode)
        $script:TalDlgOrder.Clear()
        if ($mCode -match '^CUSTOM_') {
            foreach ($m in [regex]::Matches($mCode, '(\d+)x(\d+)')) {
                $id = [int]$m.Groups[1].Value
                $lv = [int]$m.Groups[2].Value
                if ($talNodeById.ContainsKey($id)) {
                    [void]$script:TalDlgOrder.Add(@{ Id = $id; Lv = $lv })
                }
            }
        }
        elseif ($mCode -match '^PRESET_(\d+)$') {
            $pIdx = [int]$matches[1] - 1
            if ($script:HeroTalentPresetsMap -and $script:HeroTalentPresetsMap.ContainsKey($heroId)) {
                $pArr = @($script:HeroTalentPresetsMap[$heroId])
                if ($pArr.Count -gt 0) {
                    $pick = if ($pIdx -lt $pArr.Count) { $pArr[$pIdx] } else { $pArr[0] }
                    foreach ($seg in ($pick -split ';')) {
                        if ($seg -match '^(\d+):(\d+)$') {
                            $id = [int]$matches[1]; $lv = [int]$matches[2]
                            if ($talNodeById.ContainsKey($id)) {
                                [void]$script:TalDlgOrder.Add(@{ Id = $id; Lv = $lv })
                            }
                        }
                    }
                }
            }
            if ($script:TalDlgOrder.Count -eq 0) {
                $trPick = if ($pIdx -eq 1 -and $trees.Count -ge 3) { [int]$trees[2] } else { [int]$trees[0] }
                foreach ($tn in $script:TalentTreeVisualNodes) {
                    if ([int]$tn.Tree -eq $trPick) {
                        [void]$script:TalDlgOrder.Add(@{ Id = [int]$tn.Id; Lv = [int]$tn.MaxLv })
                    }
                }
            }
        }
        elseif ($mCode -match '^TAG_(\d+)$') {
            $trPick = [int]$matches[1]
            if ($trees -notcontains $trPick) { $trPick = [int]$trees[0] }
            foreach ($tn in $script:TalentTreeVisualNodes) {
                if ([int]$tn.Tree -eq $trPick) {
                    [void]$script:TalDlgOrder.Add(@{ Id = [int]$tn.Id; Lv = [int]$tn.MaxLv })
                }
            }
        }
    }

    $refreshTalCanvas = {
        $talTree.ResetAllPlanStates()
        $totPts = 0
        for ($i = 0; $i -lt $script:TalDlgOrder.Count; $i++) {
            $it = $script:TalDlgOrder[$i]
            $totPts += [int]$it.Lv
            $talTree.UpdateNodeState([int]$it.Id, 0, [int]$it.Lv, ($i + 1))
        }
        $lblPtsSum.Text = (U "T\u1ed5ng \u0111i\u1ec3m: ") + $totPts + " / 74"
        $talTree.RefreshTree()
    }

    $talTree.add_NodeClicked({
            param($s, $e)
            $nid = [int]$e.TypeId
            if ($e.Button -eq [System.Windows.Forms.MouseButtons]::Right) {
                & $removeTalent $nid
                & $refreshTalCanvas
                return
            }
            $curLv = 0
            foreach ($it in $script:TalDlgOrder) {
                if ([int]$it.Id -eq $nid) { $curLv = [int]$it.Lv; break }
            }
            $mx = [int]$talNodeById[$nid].MaxLv
            if ([System.Windows.Forms.Control]::ModifierKeys -eq [System.Windows.Forms.Keys]::Shift) {
                & $addTalentWithParents $nid $mx
            }
            else {
                $nextLv = [Math]::Min($mx, $curLv + 1)
                & $addTalentWithParents $nid $nextLv
            }
            & $refreshTalCanvas
        })

    $talTree.add_SectorClicked({
            param($s, $secIdx)
            if ($secIdx -ge 0 -and $secIdx -lt $trees.Count) {
                $pickTree = [int]$trees[$secIdx]
                foreach ($tn in $script:TalentTreeVisualNodes) {
                    if ([int]$tn.Tree -eq $pickTree) {
                        & $addTalentWithParents ([int]$tn.Id) ([int]$tn.MaxLv)
                    }
                }
                & $refreshTalCanvas
            }
        })

    $btnPre1.Add_Click({ & $loadModeIntoTalOrder "PRESET_1"; & $refreshTalCanvas })
    $btnPre2.Add_Click({ & $loadModeIntoTalOrder "PRESET_2"; & $refreshTalCanvas })
    $btnFull1.Add_Click({
            $tr0 = [int]$trees[0]
            foreach ($tn in $script:TalentTreeVisualNodes) {
                if ([int]$tn.Tree -eq $tr0) { & $addTalentWithParents ([int]$tn.Id) ([int]$tn.MaxLv) }
            }
            & $refreshTalCanvas
        })
    $btnFull2.Add_Click({
            if ($trees.Count -ge 2) {
                $tr1 = [int]$trees[1]
                foreach ($tn in $script:TalentTreeVisualNodes) {
                    if ([int]$tn.Tree -eq $tr1) { & $addTalentWithParents ([int]$tn.Id) ([int]$tn.MaxLv) }
                }
                & $refreshTalCanvas
            }
        })
    $btnFull3.Add_Click({
            if ($trees.Count -ge 3) {
                $tr2 = [int]$trees[2]
                foreach ($tn in $script:TalentTreeVisualNodes) {
                    if ([int]$tn.Tree -eq $tr2) { & $addTalentWithParents ([int]$tn.Id) ([int]$tn.MaxLv) }
                }
                & $refreshTalCanvas
            }
        })
    $btnClrTal.Add_Click({ $script:TalDlgOrder.Clear(); & $refreshTalCanvas })
    $btnResetV.Add_Click({ $talTree.ResetView() })

    & $loadModeIntoTalOrder $initialMode
    & $refreshTalCanvas

    $btnTOk = New-MinimalButton (U "L\u01b0u c\u00e2y ti\u1ec1m n\u0103ng") 740 688 160 32 $true
    $btnTCancel = New-MinimalButton (U "\u0110\u00f3ng")                        908 688 96  32 $false
    $tdlg.Controls.AddRange(@($btnTOk, $btnTCancel))

    $btnTOk.Add_Click({
            if ($script:TalDlgOrder.Count -le 0) {
                $script:TalDlgResultCode = "NONE"
            }
            else {
                $segs = @()
                foreach ($it in $script:TalDlgOrder) {
                    $segs += ("$($it.Id)x$($it.Lv)")
                }
                $script:TalDlgResultCode = "CUSTOM_" + ($segs -join "_")
            }
            $tdlg.DialogResult = [System.Windows.Forms.DialogResult]::OK
            $tdlg.Close()
        })
    $btnTCancel.Add_Click({ $tdlg.Close() })
    $res = $tdlg.ShowDialog($form)
    if ($res -eq [System.Windows.Forms.DialogResult]::OK -and $null -ne $script:TalDlgResultCode) {
        return $script:TalDlgResultCode
    }
    return $null
}

function Show-CommanderConfigDialog {
    Load-CommanderConfigFromDisk

    if (-not $script:TalentTreeVisualNodes -or $script:TalentTreeVisualNodes.Count -eq 0) {
        $vtFallback = Join-Path $BotsDir "06_VisualTreesData.ps1"
        if (Test-Path $vtFallback) { . $vtFallback }
    }

    $scrRect = [System.Windows.Forms.Screen]::FromControl($form).WorkingArea
    $dlgW = [Math]::Min(1420, [Math]::Max(1180, $scrRect.Width - 40))
    $dlgH = [Math]::Min(780, [Math]::Max(650, $scrRect.Height - 40))

    $dlg = New-Object System.Windows.Forms.Form
    Initialize-ModernDialog $dlg (U "C\u00e0i \u0111\u1eb7t Auto Ch\u1ec9 Huy") $dlgW $dlgH
    $dlg.FormBorderStyle = "Sizable"
    $dlg.MaximizeBox = $true
    $dlg.MinimumSize = New-Object System.Drawing.Size(1140, 620)

    $cmdBanner = New-FeatureBanner $dlg 16 10 ($dlgW - 32) "" `
    (U "Auto Ch\u1ec9 Huy") `
    (U "Ch\u1ecdn Ch\u1ec9 Huy theo nh\u00e1nh v\u00e0 c\u1ed9ng C\u00e2y Ti\u1ec1m N\u0103ng tr\u1ef1c ti\u1ebfp ngay b\u00ean ph\u1ea3i (Box n\u00e0o c\u00f3 t\u01b0\u1edbng s\u1ebd t\u1ef1 n\u00e2ng theo c\u00e0i \u0111\u1eb7t, 0 Gem).") `
        "commander" $null $chkAutoCommander
    $cmdBanner.Anchor = "Top, Left, Right"

    # Row 1: 3 global toggles
    $cbFreeRec = New-UiToggleCard $dlg 16  62 320 26 (U "Qu\u00e1n R\u01b0\u1ee3u mi\u1ec5n ph\u00ed (0 Gem)") "" $null ([bool]$script:CommanderConfig.FreeRecruit)
    $cbAutoCmp = New-UiToggleCard $dlg 346 62 320 26 (U "T\u1ef1 tri\u1ec7u h\u1ed3i t\u01b0\u1edbng \u0111\u1ee7 t\u01b0\u1ee3ng")     "" $null ([bool]$script:CommanderConfig.AutoCompose)
    $cbDefEn = New-UiToggleCard $dlg 676 62 320 26 (U "T\u1ef1 n\u00e2ng t\u01b0\u1edbng m\u1edbi m\u1edf")     "" $null ([bool]$script:CommanderConfig.DefaultEnabled)

    $leftW = 510
    $rightX = 16 + $leftW + 12
    $rightW = $dlgW - $rightX - 16
    $bodyTop = 94
    $bodyH = $dlgH - $bodyTop - 54

    # Short Vietnamese branch label helper
    $tagShortLabels = @{
        "1" = (U "B\u1ed9 binh"); "2" = (U "Cung th\u1ee7"); "3" = (U "K\u1ef5 binh")
        "4" = (U "K\u1ebft h\u1ee3p"); "5" = (U "L\u00e3nh \u0111\u1ea1o"); "6" = (U "C\u00f4ng th\u00e0nh")
        "7" = (U "\u0110\u1ed3n tr\u00fa"); "8" = (U "H\u00f2a b\u00ecnh"); "9" = (U "Thu th\u1eadp")
        "10" = (U "\u0110a n\u0103ng"); "11" = (U "K\u1ef9 n\u0103ng"); "12" = (U "T\u1ea5n c\u00f4ng")
        "13" = (U "Ph\u00f2ng th\u1ee7"); "14" = (U "H\u1ed7 tr\u1ee3"); "15" = (U "Linh \u0111\u1ed9ng")
        "16" = (U "C\u00f4ng tr\u00ecnh"); "17" = (U "Tr\u1eebng ph\u1ea1t"); "18" = "Combo"
    }
    $getTreeLabel = {
        param([int]$trId)
        $k = [string]$trId
        if ($tagShortLabels.ContainsKey($k)) { return $tagShortLabels[$k] }
        return ((U "Nh\u00e1nh #") + $trId)
    }

    # All playable 3-branch commanders (clean catalog, 0 ownership clutter)
    $allPlayableHeroes = @($script:CommanderCatalog | Where-Object {
            $_.Name -notmatch '^LC_HERO_NAME_' -and ($_.Tags -split ',').Count -ge 3 -and ([int]$_.Presets -ge 1 -or $_.Id -in @(143, 144))
        } | Sort-Object @{ Expression = { - [int]$_.Rare } }, Name)

    # --- LEFT PANEL: BRANCH TABS + SEARCH + 5-COL DIRECT GRID + TARGET BAR ---
    $quickBranches = @(
        @{ Code = "ALL"; Label = (U "T\u1ea5t c\u1ea3") },
        @{ Code = "9"; Label = (U "Thu th\u1eadp") },
        @{ Code = "8"; Label = (U "H\u00f2a b\u00ecnh") },
        @{ Code = "11"; Label = (U "K\u1ef9 n\u0103ng") },
        @{ Code = "1"; Label = (U "B\u1ed9 binh") },
        @{ Code = "3"; Label = (U "K\u1ef5 binh") },
        @{ Code = "2"; Label = (U "Cung th\u1ee7") }
    )
    $branchChips = @{}
    $chipX = 16
    foreach ($qb in $quickBranches) {
        $cw = if ($qb.Code -eq "ALL") { 62 } elseif ($qb.Code -in @("9", "8", "11")) { 76 } else { 68 }
        $chBtn = New-UiChip $dlg $qb.Label $chipX $bodyTop $cw 24
        $branchChips[$qb.Code] = $chBtn
        $chipX += ($cw + 4)
    }

    # Row 2 on Left: All-18-Branches dropdown + Search box + Enable/Disable branch
    $moreBranches = @(
        @{ Code = "ALL"; Label = ((U "Nh\u00e1nh: T\u1ea5t c\u1ea3 (") + $allPlayableHeroes.Count + ")") },
        @{ Code = "ENABLED"; Label = (U "\u0110ang b\u1eadt n\u00e2ng") },
        @{ Code = "9"; Label = (U "Nh\u00e1nh: Thu th\u1eadp") },
        @{ Code = "8"; Label = (U "Nh\u00e1nh: Gi\u1eef h\u00f2a b\u00ecnh") },
        @{ Code = "11"; Label = (U "Nh\u00e1nh: K\u1ef9 n\u0103ng") },
        @{ Code = "1"; Label = (U "Nh\u00e1nh: B\u1ed9 binh") },
        @{ Code = "3"; Label = (U "Nh\u00e1nh: K\u1ef5 binh") },
        @{ Code = "2"; Label = (U "Nh\u00e1nh: Cung th\u1ee7") },
        @{ Code = "5"; Label = (U "Nh\u00e1nh: L\u00e3nh \u0111\u1ea1o") },
        @{ Code = "14"; Label = (U "Nh\u00e1nh: H\u1ed7 tr\u1ee3") },
        @{ Code = "7"; Label = (U "Nh\u00e1nh: \u0110\u1ed3n tr\u00fa") },
        @{ Code = "6"; Label = (U "Nh\u00e1nh: C\u00f4ng th\u00e0nh") },
        @{ Code = "12"; Label = (U "Nh\u00e1nh: T\u1ea5n c\u00f4ng") },
        @{ Code = "13"; Label = (U "Nh\u00e1nh: Ph\u00f2ng th\u1ee7") },
        @{ Code = "10"; Label = (U "Nh\u00e1nh: \u0110a n\u0103ng") },
        @{ Code = "15"; Label = (U "Nh\u00e1nh: Linh \u0111\u1ed9ng") },
        @{ Code = "4"; Label = (U "Nh\u00e1nh: K\u1ebft h\u1ee3p") },
        @{ Code = "16"; Label = (U "Nh\u00e1nh: C\u00f4ng tr\u00ecnh") },
        @{ Code = "17"; Label = (U "Nh\u00e1nh: Tr\u1eebng ph\u1ea1t") },
        @{ Code = "18"; Label = (U "Nh\u00e1nh: Combo") }
    )
    $cmbBranch = New-Object System.Windows.Forms.ComboBox
    $cmbBranch.DropDownStyle = "DropDownList"
    $cmbBranch.BackColor = $script:UiSurface
    $cmbBranch.ForeColor = $script:UiTextPrimary
    $cmbBranch.Location = New-Object System.Drawing.Point(16, ($bodyTop + 28))
    $cmbBranch.Size = New-Object System.Drawing.Size(166, 24)
    foreach ($mb in $moreBranches) { [void]$cmbBranch.Items.Add($mb.Label) }
    $cmbBranch.SelectedIndex = 0
    $dlg.Controls.Add($cmbBranch)

    $tbSearchHero = New-Object System.Windows.Forms.TextBox
    $tbSearchHero.Location = New-Object System.Drawing.Point(188, ($bodyTop + 28))
    $tbSearchHero.Size = New-Object System.Drawing.Size(172, 23)
    $tbSearchHero.BackColor = $script:UiSurface
    $tbSearchHero.ForeColor = $script:UiTextPrimary
    $tbSearchHero.BorderStyle = "FixedSingle"
    $tbSearchHero.Font = New-Object System.Drawing.Font("Segoe UI", 8.5)
    $dlg.Controls.Add($tbSearchHero)
    $uiToolTip.SetToolTip($tbSearchHero, (U "T\u00ecm t\u00ean Ch\u1ec9 Huy..."))

    $btnEnAll = New-UiChip $dlg (U "B\u1eadt nh\u00e1nh") 366 ($bodyTop + 28) 78 24
    $btnDisAll = New-UiChip $dlg (U "T\u1eaft nh\u00e1nh") 448 ($bodyTop + 28) 78 24

    $gridTop = $bodyTop + 58
    $gridH = $bodyH - 102
    $dgvCmd = New-StyledGrid $true
    $dgvCmd.Location = New-Object System.Drawing.Point(16, $gridTop)
    $dgvCmd.Size = New-Object System.Drawing.Size($leftW, $gridH)
    $dgvCmd.Anchor = "Top, Bottom, Left"
    $dgvCmd.ReadOnly = $false
    $dgvCmd.EditMode = "EditOnEnter"

    $colEn = New-Object System.Windows.Forms.DataGridViewCheckBoxColumn
    $colEn.Name = "CEn"
    $colEn.HeaderText = U "B\u1eadt"
    $colEn.Width = 40
    [void]$dgvCmd.Columns.Add($colEn)
    [void]$dgvCmd.Columns.Add("CName", (U "Ch\u1ec9 Huy"))
    [void]$dgvCmd.Columns.Add("CBranch", (U "Nh\u00e1nh"))
    [void]$dgvCmd.Columns.Add("CTgt", (U "M\u1ee5c Ti\u00eau"))
    $colSk = New-Object System.Windows.Forms.DataGridViewCheckBoxColumn
    $colSk.Name = "CSkill"
    $colSk.HeaderText = "Skill"
    $colSk.Width = 44
    [void]$dgvCmd.Columns.Add($colSk)

    $dgvCmd.Columns["CName"].Width = 172
    $dgvCmd.Columns["CBranch"].AutoSizeMode = [System.Windows.Forms.DataGridViewAutoSizeColumnMode]::Fill
    $dgvCmd.Columns["CTgt"].Width = 82
    $dgvCmd.Columns["CTgt"].DefaultCellStyle.Alignment = "MiddleCenter"
    foreach ($roCol in @("CName", "CBranch", "CTgt")) {
        $dgvCmd.Columns[$roCol].ReadOnly = $true
    }
    $dlg.Controls.Add($dgvCmd)

    # Bottom Left Bar: Target Level / Star for selected hero(es) or whole branch
    $pnlLeftBar = New-Object System.Windows.Forms.Panel
    $pnlLeftBar.Location = New-Object System.Drawing.Point(16, ($gridTop + $gridH + 6))
    $pnlLeftBar.Size = New-Object System.Drawing.Size($leftW, 38)
    $pnlLeftBar.Anchor = "Bottom, Left"
    $pnlLeftBar.BackColor = $script:UiSurface
    $pnlLeftBar.BorderStyle = "FixedSingle"
    $dlg.Controls.Add($pnlLeftBar)

    $lRowLv = New-Object System.Windows.Forms.Label
    $lRowLv.Text = U "C\u1ea5p \u0111\u00edch:"
    $lRowLv.ForeColor = $script:UiTextMuted
    $lRowLv.Location = New-Object System.Drawing.Point(8, 10)
    $lRowLv.Size = New-Object System.Drawing.Size(58, 18)
    $pnlLeftBar.Controls.Add($lRowLv)
    $numRowLv = New-UiStepper $pnlLeftBar 68 5 78 26 1 60 1 60 ""

    $lRowSt = New-Object System.Windows.Forms.Label
    $lRowSt.Text = U "Sao:"
    $lRowSt.ForeColor = $script:UiTextMuted
    $lRowSt.Location = New-Object System.Drawing.Point(154, 10)
    $lRowSt.Size = New-Object System.Drawing.Size(32, 18)
    $pnlLeftBar.Controls.Add($lRowSt)
    $numRowStar = New-UiStepper $pnlLeftBar 188 5 70 26 1 6 1 6 ""

    $btnApplyBranchLv = New-UiChip $pnlLeftBar (U "\u0110\u1eb7t C\u1ea5p/Sao cho c\u1ea3 nh\u00e1nh") 268 6 232 25

    # --- RIGHT PANEL: INLINE RADIAL TALENT TREE (ALWAYS VISIBLE, 0 POPUPS!) ---
    $pnlTalTop = New-Object System.Windows.Forms.Panel
    $pnlTalTop.Location = New-Object System.Drawing.Point($rightX, $bodyTop)
    $pnlTalTop.Size = New-Object System.Drawing.Size($rightW, 54)
    $pnlTalTop.Anchor = "Top, Left, Right"
    $pnlTalTop.BackColor = $script:UiSurface
    $pnlTalTop.BorderStyle = "FixedSingle"
    $dlg.Controls.Add($pnlTalTop)

    $lblTalHero = New-Object System.Windows.Forms.Label
    $lblTalHero.Text = U "C\u00c2Y TI\u1ec0M N\u0102NG CH\u1ec8 HUY"
    $lblTalHero.UseMnemonic = $false
    $lblTalHero.ForeColor = [System.Drawing.Color]::FromArgb(251, 191, 36)
    $lblTalHero.Font = New-Object System.Drawing.Font("Segoe UI", 9.0, [System.Drawing.FontStyle]::Bold)
    $lblTalHero.Location = New-Object System.Drawing.Point(10, 4)
    $lblTalHero.Size = New-Object System.Drawing.Size(($rightW - 180), 18)
    $lblTalHero.Anchor = "Top, Left, Right"
    $pnlTalTop.Controls.Add($lblTalHero)

    $lblPtsSum = New-Object System.Windows.Forms.Label
    $lblPtsSum.Text = (U "\u0110i\u1ec3m: 0 / 74")
    $lblPtsSum.TextAlign = "MiddleRight"
    $lblPtsSum.ForeColor = [System.Drawing.Color]::FromArgb(147, 197, 253)
    $lblPtsSum.Font = New-Object System.Drawing.Font("Segoe UI", 8.75, [System.Drawing.FontStyle]::Bold)
    $lblPtsSum.Location = New-Object System.Drawing.Point(($rightW - 166), 4)
    $lblPtsSum.Size = New-Object System.Drawing.Size(154, 18)
    $lblPtsSum.Anchor = "Top, Right"
    $pnlTalTop.Controls.Add($lblPtsSum)

    $btnPre1 = New-UiChip $pnlTalTop (U "\u0110\u1ec1 xu\u1ea5t #1") 10  25 96  23
    $btnPre2 = New-UiChip $pnlTalTop (U "\u0110\u1ec1 xu\u1ea5t #2") 110 25 96  23
    $btnFull1 = New-UiChip $pnlTalTop "+ Nhanh 1"                      210 25 112 23
    $btnFull2 = New-UiChip $pnlTalTop "+ Nhanh 2"                      326 25 112 23
    $btnFull3 = New-UiChip $pnlTalTop "+ Nhanh 3"                      442 25 112 23
    $btnClrTal = New-UiChip $pnlTalTop (U "X\u00f3a c\u00e2y")          558 25 78  23
    $btnResetV = New-UiChip $pnlTalTop (U "C\u0103n gi\u1eefa")         640 25 78  23

    $talTree = New-Object RoKRadialTalentTreeView
    $talTree.Location = New-Object System.Drawing.Point($rightX, $gridTop)
    $talTree.Size = New-Object System.Drawing.Size($rightW, ($gridH + 44))
    $talTree.Anchor = "Top, Bottom, Left, Right"
    $talTree.TalentIconsDir = Join-Path $ToolRoot "assets\icons\talent"
    $dlg.Controls.Add($talTree)

    # Load saved rules (normalized to global HeroId -> rule so any Box owning that hero upgrades it)
    $script:CmdDlgRules = @{}
    foreach ($hr in @($script:CommanderConfig.Heroes)) {
        if ($null -eq $hr) { continue }
        $hid = [int]$hr.HeroId
        if ($hid -gt 0) {
            if ((-not $script:CmdDlgRules.ContainsKey($hid)) -or ([string]$hr.Scope -eq "ALL")) {
                $script:CmdDlgRules[$hid] = @{
                    Scope      = "ALL"
                    HeroId     = $hid
                    Enabled    = [bool]$hr.Enabled
                    TargetLv   = [Math]::Max(1, [Math]::Min(60, [int]$hr.TargetLv))
                    TargetStar = [Math]::Max(1, [Math]::Min(6, [int]$hr.TargetStar))
                    UpSkill    = [bool]$hr.UpSkill
                    TalentMode = [string]$hr.TalentMode
                }
            }
        }
    }

    $getEffectiveRule = {
        param([int]$hid)
        if ($script:CmdDlgRules.ContainsKey($hid)) { return $script:CmdDlgRules[$hid] }
        $smart = Get-CommanderSmartDefaultRule $hid
        $rObj = @{
            Scope      = "ALL"
            HeroId     = $hid
            Enabled    = $false
            TargetLv   = [int]$smart.TargetLv
            TargetStar = [int]$smart.TargetStar
            UpSkill    = [bool]$smart.UpSkill
            TalentMode = [string]$smart.TalentMode
        }
        $script:CmdDlgRules[$hid] = $rObj
        return $rObj
    }

    $script:CmdDlgActiveBranch = "ALL"
    $script:CmdDlgRowsData = New-Object System.Collections.ArrayList
    $script:CmdDlgSyncing = $false
    $script:ActiveTalHeroId = 0
    $script:ActiveTalTrees = @(1, 7, 11)
    $script:ActiveTalNodeById = @{}
    $script:TalDlgOrder = New-Object System.Collections.ArrayList

    $addTalentWithParents = {
        param([int]$nid, [int]$goalLv)
        if (-not $script:ActiveTalNodeById.ContainsKey($nid)) { return }
        $visitParents = {
            param([int]$curId)
            if (-not $script:ActiveTalNodeById.ContainsKey($curId)) { return }
            $nd = $script:ActiveTalNodeById[$curId]
            $ps = @($nd.Parents)
            if ($ps.Count -gt 0) {
                $anyParentMax = $false
                foreach ($parId in $ps) {
                    $pMax = [int]$script:ActiveTalNodeById[[int]$parId].MaxLv
                    foreach ($it in $script:TalDlgOrder) {
                        if ([int]$it.Id -eq [int]$parId -and [int]$it.Lv -ge $pMax) { $anyParentMax = $true; break }
                    }
                    if ($anyParentMax) { break }
                }
                if (-not $anyParentMax) {
                    $firstP = [int]$ps[0]
                    & $visitParents $firstP
                    $fpMax = [int]$script:ActiveTalNodeById[$firstP].MaxLv
                    $foundP = -1
                    for ($k = 0; $k -lt $script:TalDlgOrder.Count; $k++) {
                        if ([int]$script:TalDlgOrder[$k].Id -eq $firstP) { $foundP = $k; break }
                    }
                    if ($foundP -ge 0) {
                        $script:TalDlgOrder[$foundP] = @{ Id = $firstP; Lv = $fpMax }
                    }
                    else {
                        [void]$script:TalDlgOrder.Add(@{ Id = $firstP; Lv = $fpMax })
                    }
                }
            }
        }
        & $visitParents $nid
        $mx = [int]$script:ActiveTalNodeById[$nid].MaxLv
        $eff = [Math]::Min($mx, [Math]::Max(1, $goalLv))
        $idx = -1
        for ($k = 0; $k -lt $script:TalDlgOrder.Count; $k++) {
            if ([int]$script:TalDlgOrder[$k].Id -eq $nid) { $idx = $k; break }
        }
        if ($idx -ge 0) {
            $script:TalDlgOrder[$idx] = @{ Id = $nid; Lv = $eff }
        }
        else {
            [void]$script:TalDlgOrder.Add(@{ Id = $nid; Lv = $eff })
        }
    }

    $removeTalent = {
        param([int]$nid, [bool]$forceZero = $false)
        $idx = -1
        for ($k = 0; $k -lt $script:TalDlgOrder.Count; $k++) {
            if ([int]$script:TalDlgOrder[$k].Id -eq $nid) { $idx = $k; break }
        }
        if ($idx -ge 0) {
            $curLv = [int]$script:TalDlgOrder[$idx].Lv
            if ((-not $forceZero) -and $curLv -gt 1) {
                $script:TalDlgOrder[$idx] = @{ Id = $nid; Lv = ($curLv - 1) }
            }
            else {
                $script:TalDlgOrder.RemoveAt($idx)
                $toCheck = $true
                while ($toCheck) {
                    $toCheck = $false
                    $remIdx = -1
                    for ($i = $script:TalDlgOrder.Count - 1; $i -ge 0; $i--) {
                        $cId = [int]$script:TalDlgOrder[$i].Id
                        if (-not $script:ActiveTalNodeById.ContainsKey($cId)) { continue }
                        $ps = @($script:ActiveTalNodeById[$cId].Parents)
                        if ($ps.Count -gt 0) {
                            $hasValidParent = $false
                            foreach ($parId in $ps) {
                                foreach ($ordIt in $script:TalDlgOrder) {
                                    if ([int]$ordIt.Id -eq [int]$parId -and [int]$ordIt.Lv -ge [int]$script:ActiveTalNodeById[[int]$parId].MaxLv) {
                                        $hasValidParent = $true; break
                                    }
                                }
                                if ($hasValidParent) { break }
                            }
                            if (-not $hasValidParent) { $remIdx = $i; break }
                        }
                    }
                    if ($remIdx -ge 0) {
                        $script:TalDlgOrder.RemoveAt($remIdx)
                        $toCheck = $true
                    }
                }
            }
        }
    }

    $loadModeIntoTalOrder = {
        param([int]$heroId, [string]$mCode)
        $script:TalDlgOrder.Clear()
        $trees = $script:ActiveTalTrees
        if ($mCode -match '^CUSTOM_') {
            foreach ($m in [regex]::Matches($mCode, '(\d+)x(\d+)')) {
                $id = [int]$m.Groups[1].Value
                $lv = [int]$m.Groups[2].Value
                if ($script:ActiveTalNodeById.ContainsKey($id)) {
                    [void]$script:TalDlgOrder.Add(@{ Id = $id; Lv = $lv })
                }
            }
        }
        elseif ($mCode -match '^PRESET_(\d+)$') {
            $pIdx = [int]$matches[1] - 1
            if ($script:HeroTalentPresetsMap -and $script:HeroTalentPresetsMap.ContainsKey($heroId)) {
                $pArr = @($script:HeroTalentPresetsMap[$heroId])
                if ($pArr.Count -gt 0) {
                    $pick = if ($pIdx -lt $pArr.Count) { $pArr[$pIdx] } else { $pArr[0] }
                    foreach ($seg in ($pick -split ';')) {
                        if ($seg -match '^(\d+):(\d+)$') {
                            $id = [int]$matches[1]; $lv = [int]$matches[2]
                            if ($script:ActiveTalNodeById.ContainsKey($id)) {
                                [void]$script:TalDlgOrder.Add(@{ Id = $id; Lv = $lv })
                            }
                        }
                    }
                }
            }
            if ($script:TalDlgOrder.Count -eq 0) {
                $trPick = if ($pIdx -eq 1 -and $trees.Count -ge 3) { [int]$trees[2] } else { [int]$trees[0] }
                foreach ($tn in $script:TalentTreeVisualNodes) {
                    if ([int]$tn.Tree -eq $trPick) {
                        [void]$script:TalDlgOrder.Add(@{ Id = [int]$tn.Id; Lv = [int]$tn.MaxLv })
                    }
                }
            }
        }
        elseif ($mCode -match '^TAG_(\d+)$') {
            $trPick = [int]$matches[1]
            if ($trees -notcontains $trPick) { $trPick = [int]$trees[0] }
            foreach ($tn in $script:TalentTreeVisualNodes) {
                if ([int]$tn.Tree -eq $trPick) {
                    [void]$script:TalDlgOrder.Add(@{ Id = [int]$tn.Id; Lv = [int]$tn.MaxLv })
                }
            }
        }
    }

    $commitTalOrderToSelectedHero = {
        $talTree.ResetAllPlanStates()
        $totPts = 0
        for ($i = 0; $i -lt $script:TalDlgOrder.Count; $i++) {
            $it = $script:TalDlgOrder[$i]
            $totPts += [int]$it.Lv
            $talTree.UpdateNodeState([int]$it.Id, 0, [int]$it.Lv, ($i + 1))
        }
        $lblPtsSum.Text = (U "\u0110i\u1ec3m: ") + $totPts + " / 74"
        $talTree.RefreshTree()

        if ($script:ActiveTalHeroId -gt 0 -and (-not $script:CmdDlgSyncing)) {
            $newCode = "NONE"
            if ($script:TalDlgOrder.Count -gt 0) {
                $segs = @()
                foreach ($it in $script:TalDlgOrder) { $segs += ("$($it.Id)x$($it.Lv)") }
                $newCode = "CUSTOM_" + ($segs -join "_")
            }
            $r = & $getEffectiveRule $script:ActiveTalHeroId
            $r.TalentMode = $newCode
            if ($script:TalDlgOrder.Count -gt 0 -and (-not $r.Enabled)) {
                $r.Enabled = $true
                if ($dgvCmd.SelectedRows.Count -gt 0) {
                    $ri = $dgvCmd.SelectedRows[0].Index
                    if ($ri -ge 0 -and $ri -lt $dgvCmd.Rows.Count) {
                        $script:CmdDlgSyncing = $true
                        try { $dgvCmd.Rows[$ri].Cells["CEn"].Value = $true } finally { $script:CmdDlgSyncing = $false }
                    }
                }
            }
        }
    }

    $loadHeroIntoTalentView = {
        param($heroInfo, $rule)
        $hid = [int]$heroInfo.Id
        $script:ActiveTalHeroId = $hid
        $trees = @()
        if ($script:HeroTalentTreesMap -and $script:HeroTalentTreesMap.ContainsKey($hid)) {
            $trees = @($script:HeroTalentTreesMap[$hid])
        }
        else {
            foreach ($tg in ($heroInfo.Tags -split ',')) {
                if ($tg -match '^\d+$') { $trees += [int]$tg }
            }
        }
        if ($trees.Count -eq 0) { $trees = @(1, 7, 11) }
        if ($script:TalentTreeSlotIndex) {
            $trees = @($trees | Sort-Object { if ($script:TalentTreeSlotIndex.ContainsKey([int]$_)) { [int]$script:TalentTreeSlotIndex[[int]$_] } else { 9 } })
        }
        $script:ActiveTalTrees = $trees

        $b0 = & $getTreeLabel ([int]$trees[0])
        $b1 = if ($trees.Count -ge 2) { & $getTreeLabel ([int]$trees[1]) } else { "" }
        $b2 = if ($trees.Count -ge 3) { & $getTreeLabel ([int]$trees[2]) } else { "" }
        $brNames = @($b0, $b1, $b2)
        $btnFull1.Text = "+ " + $brNames[0]
        $btnFull2.Text = "+ " + $brNames[1]
        $btnFull3.Text = "+ " + $brNames[2]
        $rShort = switch ([int]$heroInfo.Rare) { 5 { "Cam" } 4 { (U "T\u00edm") } 3 { "Lam" } default { (U "L\u1ee5c") } }
        $lblTalHero.Text = $heroInfo.Name + " ($rShort)" + (U "  \u2014  ") + ($brNames -join "  /  ")

        $talTree.ClearNodes()
        $talTree.SetHeroInfo($hid, [string]$heroInfo.Name, [int]$heroInfo.Rare, [int[]]$trees, [string[]]$brNames)
        $brIcons = @("", "", "")
        for ($ii = 0; $ii -lt [Math]::Min(3, $trees.Count); $ii++) {
            if ($script:TalentTreeIconsMap -and $script:TalentTreeIconsMap.ContainsKey([int]$trees[$ii])) { $brIcons[$ii] = [string]$script:TalentTreeIconsMap[[int]$trees[$ii]] }
        }
        $talTree.BranchIcons = [string[]]$brIcons
        $talTree.HeroPortraitPath = Join-Path $ToolRoot ("assets\icons\portraits\hero_" + $hid + ".png")
        $script:ActiveTalNodeById = @{}
        for ($bi = 0; $bi -lt $trees.Count; $bi++) {
            $trId = [int]$trees[$bi]
            foreach ($tn in $script:TalentTreeVisualNodes) {
                if ([int]$tn.Tree -eq $trId) {
                    $script:ActiveTalNodeById[[int]$tn.Id] = $tn
                    $talTree.AddNode([int]$tn.Id, $trId, $bi, [int]$tn.Col, [single]$tn.RowY, [string]$tn.Name, [string]$tn.Pic, [int]$tn.MaxLv, [int[]]@($tn.Parents))
                    if ($script:TalentNodeGamePos -and $script:TalentNodeGamePos.ContainsKey([int]$tn.Id)) {
                        $gp = $script:TalentNodeGamePos[[int]$tn.Id]
                        $talTree.SetNodeGamePos([int]$tn.Id, [single]$gp[0], [single]$gp[1], ([int]$gp[2] -eq 1))
                    }
                }
            }
        }

        $script:CmdDlgSyncing = $true
        try {
            & $loadModeIntoTalOrder $hid ([string]$rule.TalentMode)
            & $commitTalOrderToSelectedHero
        }
        finally {
            $script:CmdDlgSyncing = $false
        }
    }

    $talTree.add_NodeClicked({
            param($s, $e)
            $nid = [int]$e.TypeId
            $isShift = (([System.Windows.Forms.Control]::ModifierKeys -band [System.Windows.Forms.Keys]::Shift) -ne 0)
            if ($e.Button -eq [System.Windows.Forms.MouseButtons]::Right) {
                & $removeTalent $nid $isShift
                & $commitTalOrderToSelectedHero
                return
            }
            $curLv = 0
            foreach ($it in $script:TalDlgOrder) {
                if ([int]$it.Id -eq $nid) { $curLv = [int]$it.Lv; break }
            }
            $mx = [int]$script:ActiveTalNodeById[$nid].MaxLv
            $nextLv = if ($isShift) { $mx } else { [Math]::Min($mx, $curLv + 1) }
            & $addTalentWithParents $nid $nextLv
            & $commitTalOrderToSelectedHero
        })

    $talTree.add_SectorClicked({
            param($s, $secIdx)
            if ($secIdx -ge 0 -and $secIdx -lt $script:ActiveTalTrees.Count) {
                $pickTree = [int]$script:ActiveTalTrees[$secIdx]
                foreach ($tn in $script:TalentTreeVisualNodes) {
                    if ([int]$tn.Tree -eq $pickTree) {
                        & $addTalentWithParents ([int]$tn.Id) ([int]$tn.MaxLv)
                    }
                }
                & $commitTalOrderToSelectedHero
            }
        })

    $btnPre1.Add_Click({ & $loadModeIntoTalOrder $script:ActiveTalHeroId "PRESET_1"; & $commitTalOrderToSelectedHero })
    $btnPre2.Add_Click({ & $loadModeIntoTalOrder $script:ActiveTalHeroId "PRESET_2"; & $commitTalOrderToSelectedHero })
    $btnFull1.Add_Click({
            $tr0 = [int]$script:ActiveTalTrees[0]
            foreach ($tn in $script:TalentTreeVisualNodes) { if ([int]$tn.Tree -eq $tr0) { & $addTalentWithParents ([int]$tn.Id) ([int]$tn.MaxLv) } }
            & $commitTalOrderToSelectedHero
        })
    $btnFull2.Add_Click({
            if ($script:ActiveTalTrees.Count -ge 2) {
                $tr1 = [int]$script:ActiveTalTrees[1]
                foreach ($tn in $script:TalentTreeVisualNodes) { if ([int]$tn.Tree -eq $tr1) { & $addTalentWithParents ([int]$tn.Id) ([int]$tn.MaxLv) } }
                & $commitTalOrderToSelectedHero
            }
        })
    $btnFull3.Add_Click({
            if ($script:ActiveTalTrees.Count -ge 3) {
                $tr2 = [int]$script:ActiveTalTrees[2]
                foreach ($tn in $script:TalentTreeVisualNodes) { if ([int]$tn.Tree -eq $tr2) { & $addTalentWithParents ([int]$tn.Id) ([int]$tn.MaxLv) } }
                & $commitTalOrderToSelectedHero
            }
        })
    $btnClrTal.Add_Click({ $script:TalDlgOrder.Clear(); & $commitTalOrderToSelectedHero })
    $btnResetV.Add_Click({ $talTree.ResetView() })

    $syncEditorFromSelectedRow = {
        if ($dgvCmd.SelectedRows.Count -le 0) { return }
        $idx = $dgvCmd.SelectedRows[0].Index
        if ($idx -ge 0 -and $idx -lt $script:CmdDlgRowsData.Count) {
            $entry = $script:CmdDlgRowsData[$idx]
            $r = $entry.Rule
            $script:CmdDlgSyncing = $true
            try {
                $numRowLv.Value = [Math]::Max(1, [Math]::Min(60, [int]$r.TargetLv))
                $numRowStar.Value = [Math]::Max(1, [Math]::Min(6, [int]$r.TargetStar))
            }
            finally {
                $script:CmdDlgSyncing = $false
            }
            if ([int]$entry.Info.Id -ne $script:ActiveTalHeroId) {
                & $loadHeroIntoTalentView $entry.Info $r
            }
        }
    }

    $refreshCmdGrid = {
        param([int]$keepRowIdx = -1)
        $brCode = $script:CmdDlgActiveBranch
        $qHero = $tbSearchHero.Text.Trim().ToLowerInvariant()

        foreach ($ck in $branchChips.Keys) {
            $branchChips[$ck].IsActive = ($ck -eq $brCode)
        }

        $filtered = @($allPlayableHeroes | Where-Object {
                $h = $_
                if ($qHero -and (-not ([string]$h.Name).ToLowerInvariant().Contains($qHero))) { return $false }
                if ($brCode -eq "ALL") { return $true }
                if ($brCode -eq "ENABLED") {
                    $rr = & $getEffectiveRule ([int]$h.Id)
                    return ([bool]$rr.Enabled)
                }
                $tArr = @($h.Tags -split ',')
                return ($tArr -contains $brCode)
            })

        $script:CmdDlgSyncing = $true
        $dgvCmd.SuspendLayout()
        try {
            $script:CmdDlgRowsData.Clear()
            $dgvCmd.Rows.Clear()
            foreach ($hObj in $filtered) {
                $hid = [int]$hObj.Id
                $rule = & $getEffectiveRule $hid
                [void]$script:CmdDlgRowsData.Add(@{ Info = $hObj; Rule = $rule })

                $tParts = @()
                foreach ($tg in ($hObj.Tags -split ',')) {
                    if ($tagShortLabels.ContainsKey($tg)) { $tParts += $tagShortLabels[$tg] }
                }
                $brCol = ($tParts -join " / ")
                $tgtCol = "Lv$($rule.TargetLv) | $($rule.TargetStar)*"

                $rIdx = $dgvCmd.Rows.Add([bool]$rule.Enabled, $hObj.Name, $brCol, $tgtCol, [bool]$rule.UpSkill)
                $dgvCmd.Rows[$rIdx].Cells["CName"].Style.ForeColor = switch ([int]$hObj.Rare) {
                    5 { [System.Drawing.Color]::FromArgb(251, 191, 36) }
                    4 { [System.Drawing.Color]::FromArgb(192, 132, 252) }
                    3 { [System.Drawing.Color]::FromArgb(96, 165, 250) }
                    default { $script:UiTextSub }
                }
                $dgvCmd.Rows[$rIdx].Cells["CBranch"].Style.ForeColor = $script:UiTextMuted
                $dgvCmd.Rows[$rIdx].Cells["CTgt"].Style.ForeColor = [System.Drawing.Color]::FromArgb(147, 197, 253)
            }
            if ($dgvCmd.Rows.Count -gt 0) {
                if ($keepRowIdx -lt 0 -or $keepRowIdx -ge $dgvCmd.Rows.Count) { $keepRowIdx = 0 }
                $dgvCmd.ClearSelection()
                $dgvCmd.Rows[$keepRowIdx].Selected = $true
                $dgvCmd.CurrentCell = $dgvCmd.Rows[$keepRowIdx].Cells["CName"]
            }
        }
        finally {
            $dgvCmd.ResumeLayout()
            $script:CmdDlgSyncing = $false
        }
        $script:ActiveTalHeroId = 0
        & $syncEditorFromSelectedRow
    }

    foreach ($qb in $quickBranches) {
        $codeCapture = $qb.Code
        $branchChips[$codeCapture].Tag = $codeCapture
        $branchChips[$codeCapture].Add_Click({
                param($s, $e)
                $c = [string]$s.Tag
                $script:CmdDlgActiveBranch = $c
                $script:CmdDlgSyncing = $true
                try {
                    for ($mi = 0; $mi -lt $moreBranches.Count; $mi++) {
                        if ($moreBranches[$mi].Code -eq $c) { $cmbBranch.SelectedIndex = $mi; break }
                    }
                }
                finally { $script:CmdDlgSyncing = $false }
                & $refreshCmdGrid 0
            })
    }

    $cmbBranch.Add_SelectedIndexChanged({
            if ($script:CmdDlgSyncing) { return }
            $idx = $cmbBranch.SelectedIndex
            if ($idx -ge 0 -and $idx -lt $moreBranches.Count) {
                $script:CmdDlgActiveBranch = [string]$moreBranches[$idx].Code
                & $refreshCmdGrid 0
            }
        })
    $tbSearchHero.Add_TextChanged({ & $refreshCmdGrid 0 })

    $dgvCmd.Add_SelectionChanged({
            if (-not $script:CmdDlgSyncing) { & $syncEditorFromSelectedRow }
        })

    $dgvCmd.Add_CurrentCellDirtyStateChanged({
            if ($dgvCmd.IsCurrentCellDirty) {
                [void]$dgvCmd.CommitEdit([System.Windows.Forms.DataGridViewDataErrorContexts]::Commit)
            }
        })
    $dgvCmd.Add_CellValueChanged({
            param($s, $e)
            if ($script:CmdDlgSyncing -or $e.RowIndex -lt 0 -or $e.RowIndex -ge $script:CmdDlgRowsData.Count) { return }
            $colName = $dgvCmd.Columns[$e.ColumnIndex].Name
            if ($colName -notin @("CEn", "CSkill")) { return }
            $entry = $script:CmdDlgRowsData[$e.RowIndex]
            $r = $entry.Rule
            $r.Enabled = [bool]$dgvCmd.Rows[$e.RowIndex].Cells["CEn"].Value
            $r.UpSkill = [bool]$dgvCmd.Rows[$e.RowIndex].Cells["CSkill"].Value
        })

    $applyLvStarToSelected = {
        if ($script:CmdDlgSyncing -or $dgvCmd.SelectedRows.Count -le 0) { return }
        $lvVal = [Math]::Max(1, [Math]::Min(60, [int]$numRowLv.Value))
        $stVal = [Math]::Max(1, [Math]::Min(6, [int]$numRowStar.Value))
        foreach ($selRow in $dgvCmd.SelectedRows) {
            $ri = $selRow.Index
            if ($ri -ge 0 -and $ri -lt $script:CmdDlgRowsData.Count) {
                $r = $script:CmdDlgRowsData[$ri].Rule
                $r.TargetLv = $lvVal; $r.TargetStar = $stVal
                $dgvCmd.Rows[$ri].Cells["CTgt"].Value = "Lv$lvVal | $stVal*"
            }
        }
    }
    $numRowLv.Add_ValueChanged({ & $applyLvStarToSelected })
    $numRowStar.Add_ValueChanged({ & $applyLvStarToSelected })

    $btnApplyBranchLv.Add_Click({
            if ($script:CmdDlgRowsData.Count -le 0) { return }
            $lvVal = [Math]::Max(1, [Math]::Min(60, [int]$numRowLv.Value))
            $stVal = [Math]::Max(1, [Math]::Min(6, [int]$numRowStar.Value))
            for ($i = 0; $i -lt $script:CmdDlgRowsData.Count; $i++) {
                $r = $script:CmdDlgRowsData[$i].Rule
                $r.TargetLv = $lvVal; $r.TargetStar = $stVal
                $dgvCmd.Rows[$i].Cells["CTgt"].Value = "Lv$lvVal | $stVal*"
            }
        })

    $btnEnAll.Add_Click({
            $script:CmdDlgSyncing = $true
            try {
                for ($i = 0; $i -lt $script:CmdDlgRowsData.Count; $i++) {
                    $script:CmdDlgRowsData[$i].Rule.Enabled = $true
                    $dgvCmd.Rows[$i].Cells["CEn"].Value = $true
                }
            }
            finally { $script:CmdDlgSyncing = $false }
        })

    $btnDisAll.Add_Click({
            $script:CmdDlgSyncing = $true
            try {
                for ($i = 0; $i -lt $script:CmdDlgRowsData.Count; $i++) {
                    $script:CmdDlgRowsData[$i].Rule.Enabled = $false
                    $dgvCmd.Rows[$i].Cells["CEn"].Value = $false
                }
            }
            finally { $script:CmdDlgSyncing = $false }
        })

    $commitCommanderConfig = {
        $script:CommanderConfig.FreeRecruit = [bool]$cbFreeRec.Checked
        $script:CommanderConfig.AutoCompose = [bool]$cbAutoCmp.Checked
        $script:CommanderConfig.DefaultEnabled = [bool]$cbDefEn.Checked

        $newHeroes = @()
        foreach ($rk in ($script:CmdDlgRules.Keys | Sort-Object)) {
            $hrObj = $script:CmdDlgRules[$rk]
            if ($hrObj.Enabled -or ($hrObj.TalentMode -match '^CUSTOM_')) {
                $newHeroes += $hrObj
            }
        }
        $script:CommanderConfig.Heroes = $newHeroes
        Save-CommanderConfigToDisk

        if ($null -ne $chkAutoCommander -and $chkAutoCommander.Checked -ne $cmdBanner.MasterChecked) {
            $script:SyncingChecks = $true
            try { $chkAutoCommander.Checked = $cmdBanner.MasterChecked } finally { $script:SyncingChecks = $false }
        }
        if (Get-Command Update-LeftFuncCards -ErrorAction SilentlyContinue) { Update-LeftFuncCards }

        $wantCmd = [bool]($cmdBanner.MasterChecked -or ($chkAutoCommander -and $chkAutoCommander.Checked))
        if (Get-Command Invoke-ZigpFeatureFlagSync -ErrorAction SilentlyContinue) {
            Invoke-ZigpFeatureFlagSync -Feature "Commander" -Enabled $wantCmd -Control $form -SyncFallback {
                param($enFlag)
                Get-ChildItem -Path $AccountsRoot -Directory -ErrorAction SilentlyContinue | ForEach-Object {
                    if ([bool]$enFlag) { [void](Enable-BoxDirectAutoCommanderSave $_.Name) }
                    else { Disable-BoxDirectAutoCommanderSave $_.Name }
                }
            }
        } else {
            Get-ChildItem -Path $AccountsRoot -Directory -ErrorAction SilentlyContinue | ForEach-Object {
                if ($wantCmd) { [void](Enable-BoxDirectAutoCommanderSave $_.Name) }
                else { Disable-BoxDirectAutoCommanderSave $_.Name }
            }
        }
    }

    & $refreshCmdGrid 0

    $btnY = $dlgH - 44
    $btnCRunNow = New-MinimalButton (U "Ch\u1ea1y ngay")    16              $btnY 116 32 $false
    $btnCSave = New-MinimalButton (U "L\u01b0u")          ($dlgW - 224)   $btnY 116 32 $true
    $btnCCancel = New-MinimalButton (U "\u0110\u00f3ng")    ($dlgW - 100)   $btnY 84  32 $false
    $btnCRunNow.Anchor = "Bottom, Left"
    $btnCSave.Anchor = "Bottom, Right"
    $btnCCancel.Anchor = "Bottom, Right"
    $dlg.Controls.AddRange(@($btnCRunNow, $btnCSave, $btnCCancel))

    $btnCRunNow.Add_Click({
            $cmdBanner.SetMasterCheckedSilent($true)
            & $commitCommanderConfig
            $runCmdNow = {
                $running = Get-RunningAccountProcesses $false
                foreach ($acc in ($running.Keys | Sort-Object)) {
                    Invoke-AutoCommanderStepForBox $acc $true
                }
            }
            if ((Get-Command Test-ZigpShouldRunSync -ErrorAction SilentlyContinue) -and (-not (Test-ZigpShouldRunSync)) -and (Get-Command Schedule-ZigpUiTimerOnce -ErrorAction SilentlyContinue)) {
                Schedule-ZigpUiTimerOnce "dlg_run_commander" 40 $runCmdNow
            } else {
                & $runCmdNow
            }
        })

    $btnCSave.Add_Click({
            & $commitCommanderConfig
            Write-AppLog "CHI_HUY" ((U "\u0110\u00e3 l\u01b0u c\u1ea5u h\u00ecnh [Auto Ch\u1ec9 Huy]: ") + (Get-CommanderConfigSummaryText))
            $dlg.DialogResult = [System.Windows.Forms.DialogResult]::OK
            $dlg.Close()
        })
    $btnCCancel.Add_Click({ $dlg.Close() })
    [void]$dlg.ShowDialog($form)
}

function Show-RiftConfigDialog {
    Load-RiftConfigFromDisk

    $dlg = New-Object System.Windows.Forms.Form
    Initialize-ModernDialog $dlg (U "C\u00e0i \u0111\u1eb7t Ph\u00f3 B\u1ea3n Con \u0110\u01b0\u1eddng B\u00e1o Th\u00f9 & Qu\u00e0 AFK") 900 590

    $riftBanner = New-FeatureBanner $dlg 16 10 868 "" `
    (U "Ph\u00f3 B\u1ea3n Con \u0110\u01b0\u1eddng B\u00e1o Th\u00f9 (500 M\u00e0n)") `
    (U "T\u1ef1 x\u1ebfp \u0111\u1ed9i h\u00ecnh m\u1ea1nh nh\u1ea5t, \u0111\u00e1nh v\u01b0\u1ee3t m\u00e0n X2 li\u00ean ti\u1ebfp, t\u1ef1 d\u00f9ng chi\u00eau n\u1ed9 v\u00e0 gom qu\u00e0 treo m\u00e1y AFK ng\u1ea7m.") `
        "rift" $null $chkAutoRift

    $cbRiftPush = New-UiToggleCard $dlg 16  66 428 30 (U "T\u1ef1 \u0111\u1ed9ng v\u01b0\u1ee3t m\u00e0n li\u00ean ti\u1ebfp (X2 + Auto chi\u00eau)") "" $null ([bool]$script:RiftConfig.PushStages)
    $cbRiftClaim = New-UiToggleCard $dlg 454 66 430 30 (U "T\u1ef1 \u0111\u1ed9ng nh\u1eadn Qu\u00e0 treo m\u00e1y AFK & R\u01b0\u01a1ng m\u00e0n") "" $null ([bool]$script:RiftConfig.ClaimRewards)

    $pnlRiftParams = New-Object System.Windows.Forms.Panel
    $pnlRiftParams.Location = New-Object System.Drawing.Point(16, 104)
    $pnlRiftParams.Size = New-Object System.Drawing.Size(868, 38)
    $pnlRiftParams.BackColor = $script:UiSurface
    $pnlRiftParams.BorderStyle = "FixedSingle"
    $dlg.Controls.Add($pnlRiftParams)

    $lMaxStg = New-Object System.Windows.Forms.Label
    $lMaxStg.Text = U "M\u00e0n t\u1ed1i \u0111a:"
    $lMaxStg.ForeColor = $script:UiTextSub
    $lMaxStg.Location = New-Object System.Drawing.Point(10, 9)
    $lMaxStg.Size = New-Object System.Drawing.Size(80, 18)
    $pnlRiftParams.Controls.Add($lMaxStg)

    $numRiftMax = New-UiStepper $pnlRiftParams 92 5 106 26 1 500 10 ([Math]::Max(1, [Math]::Min(500, [int]$script:RiftConfig.MaxStage))) ""
    $riftStgChips = @()
    $rxS = 206
    foreach ($sv in @(100, 250, 500)) {
        $ch = New-UiChip $pnlRiftParams "$sv" $rxS 6 54 24
        $sCap = $sv
        $ch.Add_Click({ $numRiftMax.Value = $sCap }.GetNewClosure())
        $riftStgChips += @{ Val = $sv; Chip = $ch }
        $rxS += 59
    }

    $lRetryMin = New-Object System.Windows.Forms.Label
    $lRetryMin.Text = U "Ch\u1edd th\u1eed l\u1ea1i khi thua:"
    $lRetryMin.ForeColor = $script:UiTextSub
    $lRetryMin.Location = New-Object System.Drawing.Point(434, 9)
    $lRetryMin.Size = New-Object System.Drawing.Size(134, 18)
    $pnlRiftParams.Controls.Add($lRetryMin)

    $numRiftRetry = New-UiStepper $pnlRiftParams 570 5 100 26 1 120 1 ([Math]::Max(1, [Math]::Min(120, [int]$script:RiftConfig.RetryMinutes))) "p"
    $riftRetChips = @()
    $rxR = 678
    foreach ($mv in @(2, 5, 10)) {
        $ch = New-UiChip $pnlRiftParams "${mv}p" $rxR 6 54 24
        $mCap = $mv
        $ch.Add_Click({ $numRiftRetry.Value = $mCap }.GetNewClosure())
        $riftRetChips += @{ Val = $mv; Chip = $ch }
        $rxR += 59
    }

    $syncRiftChips = {
        foreach ($it in $riftStgChips) { $it.Chip.IsActive = ($numRiftMax.Value -eq $it.Val) }
        foreach ($it in $riftRetChips) { $it.Chip.IsActive = ($numRiftRetry.Value -eq $it.Val) }
    }
    $numRiftMax.Add_ValueChanged($syncRiftChips)
    $numRiftRetry.Add_ValueChanged($syncRiftChips)
    & $syncRiftChips

    [void](New-UiSectionHeader $dlg (U "Ti\u1ebfn \u0111\u1ed9 c\u00e1c Box") 16 150 760)
    $btnRefreshRift = New-UiChip $dlg (U "L\u00e0m m\u1edbi") 794 147 90 24

    $dgvRift = New-LiveStatusGrid $dlg 16 176 868 316 @(
        @{ Name = "RBox"; Header = "Box"; Width = 85; Align = "Center" },
        @{ Name = "RRun"; Header = (U "C\u1eeda s\u1ed5 Game"); Width = 108; Align = "Center" },
        @{ Name = "RHeroes"; Header = (U "Ch\u1ec9 Huy"); Width = 92; Align = "Center" },
        @{ Name = "RStage"; Header = (U "M\u00e0n Hi\u1ec7n T\u1ea1i"); Width = 114; Align = "Center" },
        @{ Name = "RStat"; Header = (U "Th\u1eafng / Qu\u00e0 AFK"); Width = 136; Align = "Center" },
        @{ Name = "RDesc"; Header = (U "Tr\u1ea1ng Th\u00e1i Chi Ti\u1ebft"); Fill = $true }
    )

    $refreshRiftGrid = {
        $dgvRift.SuspendLayout()
        try {
            $dgvRift.Rows.Clear()
            $running = Get-RunningAccountProcesses $false
            Get-ChildItem -Path $AccountsRoot -Directory -ErrorAction SilentlyContinue | Sort-Object {
                if ($_.Name -match '^Acc_(\d+)$') { [int]$matches[1] } else { 999999 }
            }, Name | ForEach-Object {
                $acc = $_.Name
                $isRun = $running.ContainsKey($acc)
                $runTxt = if ($isRun) { U "\u0110ang ch\u1ea1y" } else { U "\u0110ang t\u1eaft" }
                $ownedB = @(Get-BoxOwnedCommanders $acc)
                $sv = Get-BoxScoutSaveState $acc
                $stgTxt = if ($sv.RiftCurStage -gt 0) { (U "M\u00e0n ") + $sv.RiftCurStage + " / " + $script:RiftConfig.MaxStage } else { "--" }
                $statTxt = "+" + $sv.RiftWins + (U " Th\u1eafng | ") + $sv.RiftHangupCnt + (U " Qu\u00e0")
                $descTxt = if ($sv.LastRiftDesc) { $sv.LastRiftDesc } elseif ($sv.RiftStatus) { $sv.RiftStatus } else { U "Ch\u1edd v\u00e0o Game \u0111\u1ec3 qu\u00e9t m\u00e0n & nh\u1eadn qu\u00e0 AFK" }
                $ri = $dgvRift.Rows.Add($acc, $runTxt, ($ownedB.Count.ToString() + (U " t\u01b0\u1edbng")), $stgTxt, $statTxt, $descTxt)
                $dgvRift.Rows[$ri].Cells[1].Style.ForeColor = if ($isRun) { [System.Drawing.Color]::FromArgb(96, 165, 250) } else { $script:UiTextMuted }
                $dgvRift.Rows[$ri].Cells[3].Style.ForeColor = $script:UiTextSub
            }
        } finally {
            $dgvRift.ResumeLayout()
        }
    }

    $btnRefreshRift.Add_Click({ & $refreshRiftGrid })

    $commitRiftConfig = {
        $rMax = [int]$numRiftMax.Value
        $rRet = [int]$numRiftRetry.Value
        $script:RiftConfig.PushStages = [bool]$cbRiftPush.Checked
        $script:RiftConfig.ClaimRewards = [bool]$cbRiftClaim.Checked
        $script:RiftConfig.MaxStage = [Math]::Max(1, [Math]::Min(500, $rMax))
        $script:RiftConfig.RetryMinutes = [Math]::Max(1, [Math]::Min(120, $rRet))
        Save-RiftConfigToDisk

        if ($null -ne $chkAutoRift -and $chkAutoRift.Checked -ne $riftBanner.MasterChecked) {
            $script:SyncingChecks = $true
            try { $chkAutoRift.Checked = $riftBanner.MasterChecked } finally { $script:SyncingChecks = $false }
        }
        if (Get-Command Update-LeftFuncCards -ErrorAction SilentlyContinue) { Update-LeftFuncCards }

        $wantRift = [bool]($riftBanner.MasterChecked -or ($chkAutoRift -and $chkAutoRift.Checked))
        if (Get-Command Invoke-ZigpFeatureFlagSync -ErrorAction SilentlyContinue) {
            Invoke-ZigpFeatureFlagSync -Feature "Rift" -Enabled $wantRift -Control $form -SyncFallback {
                param($enFlag)
                Get-ChildItem -Path $AccountsRoot -Directory -ErrorAction SilentlyContinue | ForEach-Object {
                    if ([bool]$enFlag) { [void](Enable-BoxDirectAutoRiftSave $_.Name) }
                    else { Disable-BoxDirectAutoRiftSave $_.Name }
                }
            }
        } else {
            Get-ChildItem -Path $AccountsRoot -Directory -ErrorAction SilentlyContinue | ForEach-Object {
                if ($wantRift) { [void](Enable-BoxDirectAutoRiftSave $_.Name) }
                else { Disable-BoxDirectAutoRiftSave $_.Name }
            }
        }
    }

    & $refreshRiftGrid
    [void](Attach-DialogAutoRefresh $dlg { & $refreshRiftGrid } 3000)

    $btnRRunNow = New-MinimalButton (U "Ch\u1ea1y ngay")    16  506 116 32 $false
    $btnRSave = New-MinimalButton (U "L\u01b0u")          678 506 116 32 $true
    $btnRCancel = New-MinimalButton (U "\u0110\u00f3ng")    800 506 84  32 $false
    $dlg.Controls.AddRange(@($btnRRunNow, $btnRSave, $btnRCancel))

    $btnRRunNow.Add_Click({
            $riftBanner.SetMasterCheckedSilent($true)
            & $commitRiftConfig
            $runRiftNow = {
                param($dArg)
                $running = Get-RunningAccountProcesses $false
                foreach ($acc in ($running.Keys | Sort-Object)) {
                    Invoke-AutoRiftStepForBox $acc $true
                }
                if ($dArg -and $dArg.Dlg -and (-not $dArg.Dlg.IsDisposed) -and $dArg.Dlg.Visible -and $dArg.UpdateFn) {
                    try { & $dArg.UpdateFn } catch {}
                }
                Refresh-AllBoxesGrid
            }
            $rfTag = @{ Dlg = $dlg; UpdateFn = $refreshRiftGrid }
            if ((Test-Path function:Test-ZigpShouldRunSync) -and (-not (Test-ZigpShouldRunSync)) -and (Test-Path function:Schedule-ZigpUiTimerOnce)) {
                Schedule-ZigpUiTimerOnce "dlg_run_rift" 40 $runRiftNow $rfTag
            } else {
                & $runRiftNow $rfTag
            }
        })

    $btnRSave.Add_Click({
            & $commitRiftConfig
            Write-AppLog "CHI_HUY" ((U "\u0110\u00e3 l\u01b0u c\u1ea5u h\u00ecnh [Ph\u00f3 B\u1ea3n Con \u0110\u01b0\u1eddng B\u00e1o Th\u00f9]: MaxStage=") + $script:RiftConfig.MaxStage + " | Retry=" + $script:RiftConfig.RetryMinutes + "p")
            $dlg.DialogResult = [System.Windows.Forms.DialogResult]::OK
            $dlg.Close()
        })
    $btnRCancel.Add_Click({ $dlg.Close() })
    [void]$dlg.ShowDialog($form)
}

function Sync-MktDialogUiState($ctx = $script:MktDlgCtx) {
    if ($null -eq $ctx -or $ctx.Syncing) { return }
    $ctx.Syncing = $true
    try {
        $rssOn = [bool]$ctx.CbBuyRss.Checked
        $gemOn = [bool]$ctx.CbBuyGem.Checked

        foreach ($rc in $ctx.RssTypeChecks) {
            if ($rc) { $rc.Enabled = $rssOn }
        }
        if ($ctx.NumGemRes) { $ctx.NumGemRes.Enabled = $gemOn }

        if ($ctx.LblHdrRss) {
            $ctx.LblHdrRss.ForeColor = if ($rssOn) { [System.Drawing.Color]::FromArgb(52, 211, 153) } else { $script:UiTextMuted }
        }
        if ($ctx.LblHdrGem) {
            $ctx.LblHdrGem.ForeColor = if ($gemOn) { [System.Drawing.Color]::FromArgb(250, 204, 21) } else { $script:UiTextMuted }
        }

        foreach ($gd in $script:MarketGroupDefs) {
            $code = [string]$gd.Code
            $st = $ctx.GroupModes[$code]
            $sets = $ctx.GroupChips[$code]
            foreach ($it in $sets.Rss) {
                $it.Chip.IsActive = ([int]$it.Mode -eq [int]$st.RssMode)
            }
            foreach ($it in $sets.Gem) {
                $it.Chip.IsActive = ([int]$it.Mode -eq [int]$st.GemMode)
            }
        }
    }
    finally {
        $ctx.Syncing = $false
    }
}

function Invoke-MarketDialogSave($ctx = $script:MktDlgCtx) {
    if ($null -eq $ctx) { return }
    $script:MarketConfig.BuyWithRss = [bool]$ctx.CbBuyRss.Checked
    $script:MarketConfig.BuyWithGem = [bool]$ctx.CbBuyGem.Checked
    $script:MarketConfig.FreeRefresh = [bool]$ctx.CbFreeRef.Checked
    $script:MarketConfig.UseFood = [bool]$ctx.RssTypeChecks[0].Checked
    $script:MarketConfig.UseWood = [bool]$ctx.RssTypeChecks[1].Checked
    $script:MarketConfig.UseStone = [bool]$ctx.RssTypeChecks[2].Checked
    $script:MarketConfig.UseCoin = [bool]$ctx.RssTypeChecks[3].Checked
    $script:MarketConfig.MinGemReserve = [Math]::Max(0, [int]$ctx.NumGemRes.Value)

    $newGroups = @{}
    foreach ($gd in $script:MarketGroupDefs) {
        $code = [string]$gd.Code
        $st = $ctx.GroupModes[$code]
        $newGroups[$code] = @{
            RssMode = [Math]::Max(0, [Math]::Min(2, [int]$st.RssMode))
            GemMode = [Math]::Max(0, [Math]::Min(2, [int]$st.GemMode))
        }
    }
    $script:MarketConfig.Groups = $newGroups

    $newCaps = @{}
    foreach ($bf in $script:MarketBuffFamilies) {
        $bk = [string]$bf.Key
        $sv = 0
        if ($ctx.BuffRows.ContainsKey($bk)) {
            $br = $ctx.BuffRows[$bk]
            if ($br.Check.Checked -and [int]$br.Stepper.Value -gt 0) {
                $sv = [Math]::Max(1, [Math]::Min(999, [int]$br.Stepper.Value))
            }
        }
        $newCaps[$bk] = $sv
    }
    $script:MarketConfig.BuffCaps = $newCaps

    Save-MarketConfigToDisk

    $bMaster = if ($null -ne $chkAutoMarket) { [bool]$chkAutoMarket.Checked } else { $true }
    if (Get-Command Update-LeftFuncCards -ErrorAction SilentlyContinue) {
        Update-LeftFuncCards
    }
    if (Get-Command Invoke-ZigpFeatureFlagSync -ErrorAction SilentlyContinue) {
        Invoke-ZigpFeatureFlagSync -Feature "Market" -Enabled $bMaster -Control $form -SyncFallback {
            param($enFlag)
            Get-ChildItem -Path $AccountsRoot -Directory -ErrorAction SilentlyContinue | ForEach-Object {
                if ([bool]$enFlag) { [void](Enable-BoxDirectAutoMarketSave $_.Name) }
                else { Disable-BoxDirectAutoMarketSave $_.Name }
            }
        }
    } else {
        Get-ChildItem -Path $AccountsRoot -Directory -ErrorAction SilentlyContinue | ForEach-Object {
            if ($bMaster) { [void](Enable-BoxDirectAutoMarketSave $_.Name) }
            else { Disable-BoxDirectAutoMarketSave $_.Name }
        }
    }
}

function Show-MarketConfigDialog {
    param([switch]$TestNoShow)

    Load-MarketConfigFromDisk

    $dlg = New-Object System.Windows.Forms.Form
    Initialize-ModernDialog $dlg (U "C\u1ea5u h\u00ecnh Auto Ch\u1ee3") 710 486

    $emeraldCol = [System.Drawing.Color]::FromArgb(16, 185, 129)
    $amberCol = [System.Drawing.Color]::FromArgb(245, 158, 11)
    $slateCol = [System.Drawing.Color]::FromArgb(100, 116, 139)
    $txtCol = [System.Drawing.Color]::FromArgb(236, 241, 249)
    $cardBg = [System.Drawing.Color]::FromArgb(18, 23, 34)

    $newMktRow = {
        param($parent, [int]$x, [int]$y, [int]$w, [string]$title, [string]$iconKey, [bool]$checked, $accent, [string]$accName = "")
        $r = New-UiToggleCard $parent $x $y $w 28 $title "" $iconKey $checked $accent
        $r.BackColor = $cardBg
        if ($accName) { $r.AccessibleName = $accName }
        return $r
    }

    # --- 1. CLEAN TOP PANEL (2 ROWS, NO REDUNDANT MASTER TOGGLE, UNIFIED 18x18 + 22x22) ---
    $pnlTop = New-Object System.Windows.Forms.Panel
    $pnlTop.Location = New-Object System.Drawing.Point(14, 10)
    $pnlTop.Size = New-Object System.Drawing.Size(682, 70)
    $pnlTop.BackColor = $cardBg
    $pnlTop.BorderStyle = "FixedSingle"
    $dlg.Controls.Add($pnlTop)

    # Row 1: Buy with Resources + 4 unified icon-only Resource toggles
    $cbBuyRss  = & $newMktRow $pnlTop 8   6 158 (U "Mua B\u1eb1ng RSS") "res_pack_box" ([bool]$script:MarketConfig.BuyWithRss) $emeraldCol ""
    $cUseFood  = & $newMktRow $pnlTop 174 6 62  "" "food"  ([bool]$script:MarketConfig.UseFood)  $emeraldCol "UseFood"
    $cUseWood  = & $newMktRow $pnlTop 242 6 62  "" "wood"  ([bool]$script:MarketConfig.UseWood)  $emeraldCol "UseWood"
    $cUseStone = & $newMktRow $pnlTop 310 6 62  "" "stone" ([bool]$script:MarketConfig.UseStone) $emeraldCol "UseStone"
    $cUseCoin  = & $newMktRow $pnlTop 378 6 62  "" "gold"  ([bool]$script:MarketConfig.UseCoin)  $emeraldCol "UseCoin"

    # Row 2: Buy with Ruby + Reserve + Free Refresh
    $cbBuyGem = & $newMktRow $pnlTop 8 36 158 (U "Mua b\u1eb1ng Ruby") "pack_gem" ([bool]$script:MarketConfig.BuyWithGem) $amberCol ""

    $lGemRes = New-Object System.Windows.Forms.Label
    $lGemRes.Text = U "Gi\u1eef l\u1ea1i:"
    $lGemRes.UseMnemonic = $false
    $lGemRes.ForeColor = $txtCol
    $lGemRes.Location = New-Object System.Drawing.Point(174, 39)
    $lGemRes.Size = New-Object System.Drawing.Size(56, 22)
    $lGemRes.TextAlign = "MiddleLeft"
    $pnlTop.Controls.Add($lGemRes)

    $numGemRes = New-UiStepper $pnlTop 232 37 132 26 0 999999 500 ([Math]::Max(0, [int]$script:MarketConfig.MinGemReserve)) " R" $null $true
    $cbFreeRef = & $newMktRow $pnlTop 456 36 218 (U "L\u00e0m m\u1edbi MP (0 Ruby)") "speedup" ([bool]$script:MarketConfig.FreeRefresh) $emeraldCol ""

    # --- 2. 4 GROUPS MATRIX (TN | RUBY) ---
    $pnlGroups = New-Object System.Windows.Forms.Panel
    $pnlGroups.Location = New-Object System.Drawing.Point(14, 86)
    $pnlGroups.Size = New-Object System.Drawing.Size(682, 142)
    $pnlGroups.BackColor = $cardBg
    $pnlGroups.BorderStyle = "FixedSingle"
    $dlg.Controls.Add($pnlGroups)

    $lblHdrGrp = New-Object System.Windows.Forms.Label
    $lblHdrGrp.Text = U "NH\u00d3M"
    $lblHdrGrp.UseMnemonic = $false
    $lblHdrGrp.ForeColor = $script:UiTextMuted
    $lblHdrGrp.Font = New-Object System.Drawing.Font("Segoe UI", 8, [System.Drawing.FontStyle]::Bold)
    $lblHdrGrp.Location = New-Object System.Drawing.Point(12, 6)
    $lblHdrGrp.Size = New-Object System.Drawing.Size(150, 16)
    $pnlGroups.Controls.Add($lblHdrGrp)

    $lblHdrRss = New-Object System.Windows.Forms.Label
    $lblHdrRss.Text = U "MUA B\u1eb0NG T\u00c0I NGUY\u00caN"
    $lblHdrRss.UseMnemonic = $false
    $lblHdrRss.ForeColor = [System.Drawing.Color]::FromArgb(52, 211, 153)
    $lblHdrRss.Font = New-Object System.Drawing.Font("Segoe UI", 8, [System.Drawing.FontStyle]::Bold)
    $lblHdrRss.Location = New-Object System.Drawing.Point(176, 6)
    $lblHdrRss.Size = New-Object System.Drawing.Size(236, 16)
    $pnlGroups.Controls.Add($lblHdrRss)

    $lblHdrGem = New-Object System.Windows.Forms.Label
    $lblHdrGem.Text = U "MUA B\u1eb0NG RUBY"
    $lblHdrGem.UseMnemonic = $false
    $lblHdrGem.ForeColor = [System.Drawing.Color]::FromArgb(250, 204, 21)
    $lblHdrGem.Font = New-Object System.Drawing.Font("Segoe UI", 8, [System.Drawing.FontStyle]::Bold)
    $lblHdrGem.Location = New-Object System.Drawing.Point(426, 6)
    $lblHdrGem.Size = New-Object System.Drawing.Size(236, 16)
    $pnlGroups.Controls.Add($lblHdrGem)

    $modeDefs = @(
        @{ Mode = 0; Lbl = (U "T\u1eaft"); W = 48 },
        @{ Mode = 1; Lbl = (U "Mua h\u1ebft"); W = 74 },
        @{ Mode = 2; Lbl = (U "Gi\u1ea3m gi\u00e1"); W = 86 }
    )

    $shortGroupTitles = @{
        "RES"   = (U "T\u00e0i nguy\u00ean")
        "SPD"   = (U "T\u0103ng t\u1ed1c")
        "GAIN"  = "Buff"
        "OTHER" = (U "Kh\u00e1c")
    }
    $groupIcons = @{
        "RES"   = "res_chest"
        "SPD"   = "speedup"
        "GAIN"  = "buff_gather"
        "OTHER" = "item_chest"
    }

    $groupModes = @{}
    $groupChips = @{}
    $rowY = 26
    foreach ($gd in $script:MarketGroupDefs) {
        $code = [string]$gd.Code
        $curRssMode = [int]$gd.DefRssMode
        $curGemMode = [int]$gd.DefGemMode
        if ($script:MarketConfig.Groups -and $script:MarketConfig.Groups.ContainsKey($code)) {
            $gn = $script:MarketConfig.Groups[$code]
            if ($null -ne $gn.RssMode) { $curRssMode = [Math]::Max(0, [Math]::Min(2, [int]$gn.RssMode)) }
            if ($null -ne $gn.GemMode) { $curGemMode = [Math]::Max(0, [Math]::Min(2, [int]$gn.GemMode)) }
        }
        $groupModes[$code] = @{ RssMode = $curRssMode; GemMode = $curGemMode }

        $pbGrp = New-Object System.Windows.Forms.PictureBox
        $pbGrp.Location = New-Object System.Drawing.Point(12, ($rowY + 1))
        $pbGrp.Size = New-Object System.Drawing.Size(22, 22)
        $pbGrp.SizeMode = "Zoom"
        $gIc = [RoKWin32]::GetResourceIcon($groupIcons[$code], 22, $false)
        if ($gIc) { $pbGrp.Image = $gIc }
        $pnlGroups.Controls.Add($pbGrp)

        $lTitle = New-Object System.Windows.Forms.Label
        $lTitle.Text = if ($shortGroupTitles.ContainsKey($code)) { $shortGroupTitles[$code] } else { [string]$gd.Title }
        $lTitle.UseMnemonic = $false
        $lTitle.ForeColor = $txtCol
        $lTitle.Location = New-Object System.Drawing.Point(38, ($rowY + 2))
        $lTitle.Size = New-Object System.Drawing.Size(132, 20)
        $lTitle.TextAlign = "MiddleLeft"
        $pnlGroups.Controls.Add($lTitle)

        $rssSet = @()
        $rx = 176
        foreach ($md in $modeDefs) {
            $mVal = [int]$md.Mode
            $cAcc = if ($mVal -eq 0) { $slateCol } else { $emeraldCol }
            $ch = New-UiChip $pnlGroups $md.Lbl $rx $rowY $md.W 24 $cAcc
            $ch.Tag = @{ Code = $code; Mode = $mVal }
            $ch.Add_Click({
                    param($s, $e)
                    $inf = $s.Tag
                    $f = $s.FindForm()
                    $c = if ($f -and $f.Tag) { $f.Tag } else { $script:MktDlgCtx }
                    if ($null -eq $inf -or $null -eq $c) { return }
                    $c.GroupModes[[string]$inf.Code].RssMode = [int]$inf.Mode
                    if ([int]$inf.Mode -gt 0 -and (-not $c.CbBuyRss.Checked)) {
                        $c.CbBuyRss.Checked = $true
                    }
                    Sync-MktDialogUiState $c
                })
            $rssSet += @{ Mode = $mVal; Chip = $ch }
            $rx += ($md.W + 5)
        }

        $gemSet = @()
        $gx = 426
        foreach ($md in $modeDefs) {
            $mVal = [int]$md.Mode
            $cAcc = if ($mVal -eq 0) { $slateCol } else { $amberCol }
            $ch = New-UiChip $pnlGroups $md.Lbl $gx $rowY $md.W 24 $cAcc
            $ch.Tag = @{ Code = $code; Mode = $mVal }
            $ch.Add_Click({
                    param($s, $e)
                    $inf = $s.Tag
                    $f = $s.FindForm()
                    $c = if ($f -and $f.Tag) { $f.Tag } else { $script:MktDlgCtx }
                    if ($null -eq $inf -or $null -eq $c) { return }
                    $c.GroupModes[[string]$inf.Code].GemMode = [int]$inf.Mode
                    if ([int]$inf.Mode -gt 0 -and (-not $c.CbBuyGem.Checked)) {
                        $c.CbBuyGem.Checked = $true
                    }
                    Sync-MktDialogUiState $c
                })
            $gemSet += @{ Mode = $mVal; Chip = $ch }
            $gx += ($md.W + 5)
        }

        $groupChips[$code] = @{ Rss = $rssSet; Gem = $gemSet }
        $rowY += 28
    }

    # --- 3. BUFF BACKPACK CAPS (2 CLEAN COLUMNS WITH UNIFIED 18x18 + 22x22) ---
    $pnlBuffCard = New-Object System.Windows.Forms.Panel
    $pnlBuffCard.Location = New-Object System.Drawing.Point(14, 234)
    $pnlBuffCard.Size = New-Object System.Drawing.Size(682, 204)
    $pnlBuffCard.BackColor = $cardBg
    $pnlBuffCard.BorderStyle = "FixedSingle"
    $dlg.Controls.Add($pnlBuffCard)

    $lblBuffHdr = New-Object System.Windows.Forms.Label
    $lblBuffHdr.Text = U "Gi\u1eef Buff trong Balo (0 = Kh\u00f4ng mua):"
    $lblBuffHdr.UseMnemonic = $false
    $lblBuffHdr.ForeColor = $txtCol
    $lblBuffHdr.Font = New-Object System.Drawing.Font("Segoe UI", 8.25, [System.Drawing.FontStyle]::Bold)
    $lblBuffHdr.Location = New-Object System.Drawing.Point(12, 6)
    $lblBuffHdr.Size = New-Object System.Drawing.Size(360, 18)
    $pnlBuffCard.Controls.Add($lblBuffHdr)

    $shortBuffMeta = @{
        "GATHER"     = @{ Name = (U "Thu th\u1eadp"); Icon = "buff_gather" }
        "SHIELD"     = @{ Name = (U "Khi\u00ean HB"); Icon = "buff_shield" }
        "ATK"        = @{ Name = (U "T\u0103ng C\u00f4ng"); Icon = "buff_atk" }
        "DEF"        = @{ Name = (U "T\u0103ng Th\u1ee7"); Icon = "buff_def" }
        "ARMY_CAP"   = @{ Name = (U "M\u1edf Qu\u00e2n"); Icon = "buff_cap" }
        "ANTI_SCOUT" = @{ Name = (U "Do Th\u00e1m"); Icon = "buff_antiscout" }
        "PROD_FOOD"  = @{ Name = (U "SL L\u00faa"); Icon = "buff_food" }
        "PROD_WOOD"  = @{ Name = (U "SL G\u1ed7"); Icon = "buff_wood" }
        "PROD_STONE" = @{ Name = (U "SL \u0110\u00e1"); Icon = "buff_stone" }
        "PROD_GOLD"  = @{ Name = (U "SL V\u00e0ng"); Icon = "buff_gold" }
        "TRAIN_CAP"  = @{ Name = (U "Luy\u1ec7n L\u00ednh"); Icon = "infantry" }
    }

    $buffRows = @{}
    $bIdx = 0
    foreach ($bf in $script:MarketBuffFamilies) {
        $bk = [string]$bf.Key
        $col = $bIdx % 2
        $row = [int][Math]::Floor($bIdx / 2)
        $bx = if ($col -eq 0) { 8 } else { 346 }
        $by = 28 + ($row * 29)

        $curCap = [int]$bf.DefCap
        if ($script:MarketConfig.BuffCaps -and $script:MarketConfig.BuffCaps.ContainsKey($bk)) {
            $curCap = [Math]::Max(0, [Math]::Min(999, [int]$script:MarketConfig.BuffCaps[$bk]))
        }
        $isOn = ($curCap -gt 0)
        $defRestore = if ($curCap -gt 0) { $curCap } elseif ([int]$bf.DefCap -gt 0) { [int]$bf.DefCap } else { 5 }

        $meta = $shortBuffMeta[$bk]
        $bLabel = if ($meta) { $meta.Name } else { [string]$bf.Name }
        $bIcon = if ($meta) { $meta.Icon } else { "buff_gather" }

        $chkB = & $newMktRow $pnlBuffCard $bx $by 204 $bLabel $bIcon $isOn $emeraldCol ""
        $chkB.Tag = $bk

        $stpB = New-UiStepper $pnlBuffCard ($bx + 208) ($by + 1) 114 26 0 999 1 $curCap ""
        $stpB.Tag = $bk

        $buffRows[$bk] = @{
            Check       = $chkB
            Stepper     = $stpB
            LastNonZero = $defRestore
        }

        $chkB.Add_CheckedChanged({
                param($s, $e)
                $f = $s.FindForm()
                $ctx = if ($f -and $f.Tag) { $f.Tag } else { $script:MktDlgCtx }
                if ($null -eq $ctx -or $ctx.Syncing) { return }
                $k = [string]$s.Tag
                if (-not $ctx.BuffRows.ContainsKey($k)) { return }
                $br = $ctx.BuffRows[$k]
                if ($s.Checked) {
                    $val = if ([int]$br.LastNonZero -gt 0) { [int]$br.LastNonZero } else { 5 }
                    $br.Stepper.SetValueSilent($val)
                    if ([int]$ctx.GroupModes["GAIN"].RssMode -eq 0 -and [int]$ctx.GroupModes["GAIN"].GemMode -eq 0) {
                        $ctx.GroupModes["GAIN"].RssMode = 2
                    }
                }
                else {
                    if ([int]$br.Stepper.Value -gt 0) { $br.LastNonZero = [int]$br.Stepper.Value }
                    $br.Stepper.SetValueSilent(0)
                }
                Sync-MktDialogUiState $ctx
            })

        $stpB.Add_ValueChanged({
                param($s, $e)
                $f = $s.FindForm()
                $ctx = if ($f -and $f.Tag) { $f.Tag } else { $script:MktDlgCtx }
                if ($null -eq $ctx -or $ctx.Syncing) { return }
                $k = [string]$s.Tag
                if (-not $ctx.BuffRows.ContainsKey($k)) { return }
                $br = $ctx.BuffRows[$k]
                $v = [int]$s.Value
                if ($v -gt 0) {
                    $br.LastNonZero = $v
                    if (-not $br.Check.Checked) { $br.Check.SetCheckedSilent($true) }
                    if ([int]$ctx.GroupModes["GAIN"].RssMode -eq 0 -and [int]$ctx.GroupModes["GAIN"].GemMode -eq 0) {
                        $ctx.GroupModes["GAIN"].RssMode = 2
                    }
                }
                else {
                    if ($br.Check.Checked) { $br.Check.SetCheckedSilent($false) }
                }
                Sync-MktDialogUiState $ctx
            })

        $bIdx++
    }

    $ctx = @{
        Syncing       = $false
        Dialog        = $dlg
        CbBuyRss      = $cbBuyRss
        CbBuyGem      = $cbBuyGem
        CbFreeRef     = $cbFreeRef
        NumGemRes     = $numGemRes
        RssTypeChecks = @($cUseFood, $cUseWood, $cUseStone, $cUseCoin)
        LblHdrRss     = $lblHdrRss
        LblHdrGem     = $lblHdrGem
        GroupModes    = $groupModes
        GroupChips    = $groupChips
        BuffRows      = $buffRows
    }
    $dlg.Tag = $ctx
    $script:MktDlgCtx = $ctx

    $syncFromSender = {
        param($s, $e)
        $f = $s.FindForm()
        $c = if ($f -and $f.Tag) { $f.Tag } else { $script:MktDlgCtx }
        Sync-MktDialogUiState $c
    }
    $cbBuyRss.Add_CheckedChanged($syncFromSender)
    $cbBuyGem.Add_CheckedChanged($syncFromSender)

    Sync-MktDialogUiState $ctx

    $btnMSave = New-MinimalButton (U "L\u01b0u") 508 446 90 30 $true
    $btnMCancel = New-MinimalButton (U "H\u1ee7y") 604 446 92 30 $false
    $dlg.Controls.AddRange(@($btnMSave, $btnMCancel))

    $btnMSave.Add_Click({
            param($s, $e)
            $f = $s.FindForm()
            $c = if ($f -and $f.Tag) { $f.Tag } else { $script:MktDlgCtx }
            Invoke-MarketDialogSave $c
            Write-AppLog "AUTO_CHO" ((U "\u0110\u00e3 l\u01b0u c\u1ea5u h\u00ecnh [Auto Ch\u1ee3]: ") + (Get-MarketConfigSummaryText))
            if ($f) {
                $f.DialogResult = [System.Windows.Forms.DialogResult]::OK
                $f.Close()
            }
        })
    $btnMCancel.Add_Click({
            param($s, $e)
            $f = $s.FindForm()
            if ($f) { $f.Close() }
        })

    if ($TestNoShow) {
        $fnSave = Get-Command Invoke-MarketDialogSave -ErrorAction Stop
        return @{
            Dialog       = $dlg
            Controls     = $ctx
            SaveButton   = $btnMSave
            CancelButton = $btnMCancel
            SaveAction   = ({ & $fnSave $ctx }.GetNewClosure())
        }
    }
    if ($form) { [void]$dlg.ShowDialog($form) } else { [void]$dlg.ShowDialog() }
}
