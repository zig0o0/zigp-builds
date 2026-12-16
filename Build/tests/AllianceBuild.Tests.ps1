# ==============================================================================
# AUTOMATED ACCEPTANCE & REGRESSION TESTS (PESTER 3.4.0 / POWERSHELL 5.1)
# Scope: Feature <Xay Lien Minh> (AutoAllianceBuild) UI, Config, Sync, Telemetry
# Non-destructive: isolated under $env:TEMP\zigp_allibuild_test_* with ZIGP_TEST_MODE=1
# ==============================================================================

$ErrorActionPreference = "Stop"

$script:TestsDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$script:BuildDir = Split-Path -Parent $script:TestsDir
$script:RepoRoot = Split-Path -Parent $script:BuildDir
$script:AppRoot  = Join-Path $script:RepoRoot "Zigp"

$script:PrevZigpTestMode   = $env:ZIGP_TEST_MODE
$script:PrevGlobalToolRoot = $Global:ToolRoot
$script:TestTempRoot       = Join-Path $env:TEMP ("zigp_allibuild_test_" + [Guid]::NewGuid().ToString("N").Substring(0, 10))

function Remove-AlliBuildTestTempTreeSafely([string]$rootPath) {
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

function Assert-AbDialogLayoutWithinBounds($rootCtrl) {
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
            Assert-AbDialogLayoutWithinBounds $c
        }
    }
}

function Assert-AbDialogNoSiblingOverlaps($rootCtrl) {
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
            Assert-AbDialogNoSiblingOverlaps $a
        }
    }
}

function Find-AbControlsRecursive($parent) {
    $out = New-Object System.Collections.ArrayList
    if ($null -eq $parent) { return $out }
    foreach ($c in $parent.Controls) {
        [void]$out.Add($c)
        if ($c.Controls -and $c.Controls.Count -gt 0) {
            foreach ($sub in (Find-AbControlsRecursive $c)) {
                [void]$out.Add($sub)
            }
        }
    }
    return $out
}

function Get-AbControlStrings($ctrl) {
    $vals = New-Object System.Collections.Generic.List[string]
    if ($null -eq $ctrl) { return $vals }
    foreach ($prop in @("Title", "Subtitle", "Text", "TitleText", "SubtitleText")) {
        if ($ctrl.PSObject.Properties[$prop]) {
            $v = [string]$ctrl.$prop
            if ($v) { $vals.Add($v) }
        }
    }
    if ($ctrl.PSObject.Properties["Items"] -and $null -ne $ctrl.Items) {
        foreach ($it in $ctrl.Items) {
            if ($null -ne $it) { $vals.Add([string]$it) }
        }
    }
    return $vals
}

function Get-AbComboItemsText($combo) {
    $list = @()
    if ($null -eq $combo -or $null -eq $combo.Items) { return $list }
    foreach ($it in $combo.Items) {
        if ($null -eq $it) { continue }
        if ($it -is [hashtable] -and $it.ContainsKey("Label")) {
            $list += [string]$it.Label
        } elseif ($it.PSObject -and $it.PSObject.Properties["Label"]) {
            $list += [string]$it.Label
        } else {
            $list += [string]$it
        }
    }
    return $list
}

function Select-AbComboItemByPattern($combo, [string]$regexPattern) {
    $items = Get-AbComboItemsText $combo
    for ($i = 0; $i -lt $items.Count; $i++) {
        if ($items[$i] -match $regexPattern) {
            $combo.SelectedIndex = $i
            return
        }
    }
    throw ("Combo item matching '" + $regexPattern + "' not found in: " + ($items -join ", "))
}

function Invoke-AbWinFormsClick([System.Windows.Forms.Control]$btn) {
    $flags = [System.Reflection.BindingFlags]::Instance -bor [System.Reflection.BindingFlags]::NonPublic
    $mClick = $btn.GetType().GetMethod("OnClick", $flags)
    [void]$mClick.Invoke($btn, [object[]]@([System.EventArgs]::Empty))
}

try {
    # Snapshot real workspace Zigp\Accounts\ and Zigp\config\ before tests
    $realAccountsDir = Join-Path $script:AppRoot "Accounts"
    $realConfigDir   = Join-Path $script:AppRoot "config"
    $realMetaPath    = Join-Path $realConfigDir "accounts_meta.json"
    $realAbCfgPath   = Join-Path $realConfigDir "alliance_build_config.json"

    $realAccountsBefore = if (Test-Path -LiteralPath $realAccountsDir) {
        @((Get-ChildItem -LiteralPath $realAccountsDir -Directory -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Name | Sort-Object)) -join "|"
    } else { "__MISSING__" }
    $realMetaHashBefore = if (Test-Path -LiteralPath $realMetaPath) {
        (Get-FileHash -LiteralPath $realMetaPath -Algorithm SHA256).Hash
    } else { "__MISSING__" }
    $realAbHashBefore = if (Test-Path -LiteralPath $realAbCfgPath) {
        (Get-FileHash -LiteralPath $realAbCfgPath -Algorithm SHA256).Hash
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
    [System.IO.File]::WriteAllText((Join-Path $fakeCfgDir "accounts_meta.json"), '{"Acc_1":{"OnboardingMode":"EXISTING","Idfa":"id1"},"Acc_2":{"OnboardingMode":"EXISTING","Idfa":"id2"},"Acc_3":{"OnboardingMode":"EXISTING","Idfa":"id3"}}', $utf8NoBom)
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
    $script:AllianceBuildConfigPath = Join-Path $ConfigRoot "alliance_build_config.json"
    $script:BotLogFile = Join-Path $LogsRoot "bot_activity.log"

    if ("RoKAsyncEngine" -as [type]) { [RoKAsyncEngine]::StopBackgroundMonitor() }
    if ("RoKWin32" -as [type]) {
        try { [RoKWin32]::SyncAutoArranger($false, "HORIZONTAL", 0, 0, $true, "", $false) } catch {}
    }

    function Reset-AllianceBuildTestState {
        $script:SyncingChecks = $true
        try {
            if ($null -ne $chkAutoAllianceBuild) { $chkAutoAllianceBuild.SetCheckedSilent($false) }
            if ($null -ne $chkAutoBuild) { $chkAutoBuild.SetCheckedSilent($false) }
            if ($null -ne $chkAutoResearch) { $chkAutoResearch.SetCheckedSilent($false) }
        } finally {
            $script:SyncingChecks = $false
        }
        if (Test-Path -LiteralPath $script:AllianceBuildConfigPath) {
            Remove-Item -LiteralPath $script:AllianceBuildConfigPath -Force -ErrorAction SilentlyContinue
        }
        $script:AllianceBuildConfig = @{
            Default = (New-DefaultAllianceBuildProfile)
            Boxes   = @{}
        }
        if ($script:AllianceBuildBoxState) { $script:AllianceBuildBoxState.Clear() }
        foreach ($bn in @("Acc_1", "Acc_2", "Acc_3")) {
            $sv = Join-Path $AccountsRoot "$bn\save"
            if (Test-Path -LiteralPath $sv) {
                Get-ChildItem -LiteralPath $sv -File -Force -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
            }
        }
        if ($script:AutoAllianceBuildAppliedBoxes) { $script:AutoAllianceBuildAppliedBoxes.Clear() }
        if (Get-Command Clear-AllBoxesPureManualMode -ErrorAction SilentlyContinue) {
            Clear-AllBoxesPureManualMode
        }
        Disable-AllBoxesAllAutomationFlags
        Update-LeftFuncCards
        if ($script:PrefetchedLogDataCache) { $script:PrefetchedLogDataCache.Clear() }
        if ($script:ScoutStateFileCache) { $script:ScoutStateFileCache.Clear() }
        if ($script:LiveTelemetryCache) { $script:LiveTelemetryCache.Clear() }
    }

    Describe "Project Standards: AST Parse & 7-bit ASCII Compliance" {
        It "Has 0 AST parse errors, 0 UTF-8 BOMs, and 0 non-ASCII bytes in AllianceBuild.Tests.ps1 and Zigp\src\" {
            $scanFiles = @(Get-Item (Join-Path $script:TestsDir "AllianceBuild.Tests.ps1"))
            $scanFiles += @(Get-ChildItem -Path (Join-Path $script:AppRoot "src") -Filter "*.ps1" -Recurse)
            $badFiles = @()
            foreach ($f in $scanFiles) {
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
                $txtRaw = [System.Text.Encoding]::UTF8.GetString($bytes)
                if ([regex]::IsMatch($txtRaw, '[^\x00-\x7F]')) {
                    $nonAscii = [regex]::Matches($txtRaw, '[^\x00-\x7F]').Count
                    $badFiles += "NON_ASCII($nonAscii):$($f.Name)"
                }
            }
            ($badFiles -join "; ") | Should Be ""
        }
    }

    Describe "AC-1: MainForm Group 4 (4. Lien Minh / LIEN_MINH) Registration" {
        BeforeEach {
            Reset-AllianceBuildTestState
        }

        It "Places Xay Lien Minh (without angle brackets) in LIEN_MINH alongside Auto Lien Minh & Lien Minh, not in XAY_DUNG, and updates active row state" {
            $grp = $script:FuncGroupMap["LIEN_MINH"]
            $grp | Should Not BeNullOrEmpty
            $grp.TitleLabel.Text | Should Be (U "4. Li\u00ean Minh")

            $grpBuild = $script:FuncGroupMap["XAY_DUNG"]
            $grpBuild | Should Not BeNullOrEmpty

            $alliBuildRow | Should Not BeNullOrEmpty
            $chkAutoAllianceBuild | Should Not BeNullOrEmpty
            $btnAllianceBuildGear | Should Not BeNullOrEmpty
            $alliBuildRow.GroupKey | Should Be "LIEN_MINH"

            $titles = @($grp.Items | ForEach-Object { [string]$_.CheckBox.Title })
            ($titles -contains (U "Auto Li\u00ean Minh")) | Should Be $true
            ($titles -contains (U "Li\u00ean Minh")) | Should Be $true
            ($titles -contains (U "X\u00e2y Li\u00ean Minh")) | Should Be $true
            ($titles -contains (U "<X\u00e2y Li\u00ean Minh>")) | Should Be $false

            $buildTitles = @($grpBuild.Items | ForEach-Object { [string]$_.CheckBox.Title })
            ($buildTitles -contains (U "X\u00e2y Li\u00ean Minh")) | Should Be $false
            ($buildTitles -contains (U "<X\u00e2y Li\u00ean Minh>")) | Should Be $false

            $chkAutoAllianceBuild.Checked = $true
            Update-LeftFuncCards -StateOnly
            $grp.CountLabel.Text | Should Be ("1/" + $grp.Items.Count)
            $alliBuildRow.GearButton.IsRowActive | Should Be $true
        }
    }

    Describe "AC-2, AC-3, AC-4: Show-AllianceBuildConfigDialog UI, R1 Controls & R2 Strict Rules" {
        BeforeEach {
            Reset-AllianceBuildTestState
        }

        It "Exposes ScopeCombo, 3 main tasks + troop steppers, Auto Xay Bai Lien Minh (4 types + X/Y), exact 3 R2-kept options, 0 R2-removed options, and clean bounds" {
            $ctx = Show-AllianceBuildConfigDialog -TestNoShow
            try {
                $ctx | Should Not BeNullOrEmpty
                $ctx.Dialog | Should Not BeNullOrEmpty
                Assert-AbDialogLayoutWithinBounds $ctx.Dialog
                Assert-AbDialogNoSiblingOverlaps $ctx.Dialog

                $allCtrls = Find-AbControlsRecursive $ctx.Dialog
                $allStrings = @()
                foreach ($c in $allCtrls) {
                    $allStrings += Get-AbControlStrings $c
                }
                $joined = $allStrings -join "`n"

                # Scope selector
                $ctx.ScopeCombo | Should Not BeNullOrEmpty
                ($joined -match [regex]::Escape((U "\u00c1p d\u1ee5ng cho:"))) | Should Be $true
                $scopeItems = Get-AbComboItemsText $ctx.ScopeCombo
                $scopeItems.Count | Should BeGreaterThan 1
                $scopeItems[0] | Should Match ([regex]::Escape((U "T\u1ea5t c\u1ea3 Box")))
                ($scopeItems -contains "Acc_1") | Should Be $true
                ($scopeItems -contains "Acc_2") | Should Be $true
                ($scopeItems -contains "Acc_3") | Should Be $true

                # 3 Chuc nang chinh + So quan moi doi + 0=max note
                ($joined -match [regex]::Escape((U "Ch\u1ee9c n\u0103ng ch\u00ednh"))) | Should Be $true
                ($joined -match [regex]::Escape((U "S\u1ed1 qu\u00e2n m\u1ed7i \u0111\u1ed9i"))) | Should Be $true
                $ctx.BuildFlag | Should Not BeNullOrEmpty
                $ctx.FlagTroops | Should Not BeNullOrEmpty
                $ctx.BuildFortress | Should Not BeNullOrEmpty
                $ctx.FortressTroops | Should Not BeNullOrEmpty
                $ctx.BuildMine | Should Not BeNullOrEmpty
                $ctx.MineTroops | Should Not BeNullOrEmpty
                ($joined -match [regex]::Escape((U "\u0110i\u1ec1u qu\u00e2n x\u00e2y c\u1edd"))) | Should Be $true
                ($joined -match [regex]::Escape((U "\u0110i\u1ec1u qu\u00e2n x\u00e2y ph\u00e1o \u0111\u00e0i"))) | Should Be $true
                ($joined -match [regex]::Escape((U "\u0110i\u1ec1u qu\u00e2n x\u00e2y b\u00e3i li\u00ean minh"))) | Should Be $true
                ($joined -match [regex]::Escape((U "S\u1ed1 qu\u00e2n = 0: L\u1ea5y t\u1ed1i \u0111a qu\u00e2n h\u1ee3p l\u1ec7 trong s\u1ee9c ch\u1ee9a."))) | Should Be $true

                # Auto Xay Bai Lien Minh + all 4 types + X/Y + placement note
                $ctx.AutoBuildMine | Should Not BeNullOrEmpty
                $ctx.MineTypeCombo | Should Not BeNullOrEmpty
                $ctx.TargetX | Should Not BeNullOrEmpty
                $ctx.TargetY | Should Not BeNullOrEmpty
                ($joined -match [regex]::Escape((U "Auto X\u00e2y B\u00e3i Li\u00ean Minh"))) | Should Be $true
                ($joined -match [regex]::Escape((U "Lo\u1ea1i b\u00e3i:"))) | Should Be $true
                $mineItems = Get-AbComboItemsText $ctx.MineTypeCombo
                $mineItems.Count | Should Be 4
                $mineJoined = $mineItems -join "|"
                $mineJoined | Should Match (U "L\u00faa|l\u00faa")
                $mineJoined | Should Match (U "G\u1ed7|g\u1ed7")
                $mineJoined | Should Match (U "\u0110\u00e1|\u0111\u00e1")
                $mineJoined | Should Match (U "V\u00e0ng|v\u00e0ng")
                ($joined -match "X:") | Should Be $true
                ($joined -match "Y:") | Should Be $true
                ($joined -match [regex]::Escape((U "\u0110\u1eb7t t\u1ea1i t\u00e2m t\u1ecda \u0111\u1ed9 \u0111\u00e3 nh\u1eadp, kh\u00f4ng t\u1ef1 \u0111\u1ed5i v\u1ecb tr\u00ed ho\u1eb7c lo\u1ea1i b\u00e3i."))) | Should Be $true

                # R2 Kept Options (exact 3 items)
                ($joined -match [regex]::Escape((U "T\u00f9y ch\u1ecdn"))) | Should Be $true
                $ctx.UseSiegeOnly | Should Not BeNullOrEmpty
                $ctx.RadiusEnabled | Should Not BeNullOrEmpty
                $ctx.RadiusKm | Should Not BeNullOrEmpty
                $ctx.TroopSortCombo | Should Not BeNullOrEmpty
                ($joined -match [regex]::Escape((U "S\u1eed d\u1ee5ng xe \u0111\u1ee5c th\u00e0nh tham gia x\u00e2y d\u1ef1ng"))) | Should Be $true
                ($joined -match [regex]::Escape((U "Ch\u1ec9 x\u00e2y d\u1ef1ng c\u00f4ng tr\u00ecnh trong b\u00e1n k\u00ednh \(km\)"))) | Should Be $true
                ($joined -match [regex]::Escape((U "C\u00e1ch ch\u1ecdn l\u00ednh"))) | Should Be $true
                $sortItems = Get-AbComboItemsText $ctx.TroopSortCombo
                $sortItems.Count | Should Be 2
                ($sortItems[0] -eq (U "Level t\u1eeb th\u1ea5p \u0111\u1ebfn cao")) | Should Be $true
                ($sortItems[1] -eq (U "Level t\u1eeb cao \u0111\u1ebfn th\u1ea5p")) | Should Be $true

                # R2 Strict Exclusion: 3 removed options MUST NOT appear anywhere
                $joined | Should Not Match (U "G\u1ecdi qu\u00e2n \u0111\u1ed3n tr\u00fa")
                $joined | Should Not Match (U "S\u1eed d\u1ee5ng t\u01b0\u1edbng ph\u1ee5")
                $joined | Should Not Match (U "c\u00f3 \u00edt h\u01a1n")

                $ctx.SaveButton | Should Not BeNullOrEmpty
                $ctx.CancelButton | Should Not BeNullOrEmpty
                $ctx.StatusLabel | Should Not BeNullOrEmpty
            } finally {
                if ($ctx -and $ctx.Dialog -and (-not $ctx.Dialog.IsDisposed)) { $ctx.Dialog.Dispose() }
            }
        }
    }

    Describe "AC-5: Config Persistence (Per-Box & ALL), Legacy Key Stripping & Box Flag Sync" {
        BeforeEach {
            Reset-AllianceBuildTestState
        }

        It "Persists per-box overrides and ALL global resets cleanly, and strips unknown R2 legacy keys" {
            # 1. Edit & save per-box override for Acc_2 via dialog controls
            $ctx = Show-AllianceBuildConfigDialog -InitialBox "Acc_2" -TestNoShow
            try {
                $ctx.BuildFlag.Checked = $false
                $ctx.FlagTroops.Value = 25000
                $ctx.BuildFortress.Checked = $true
                $ctx.FortressTroops.Value = 50000
                $ctx.BuildMine.Checked = $true
                $ctx.MineTroops.Value = 0
                $ctx.AutoBuildMine.Checked = $true
                Select-AbComboItemByPattern $ctx.MineTypeCombo (U "V\u00e0ng|v\u00e0ng")
                $ctx.TargetX.Value = 412
                $ctx.TargetY.Value = 789
                $ctx.UseSiegeOnly.Checked = $false
                $ctx.RadiusEnabled.Checked = $true
                $ctx.RadiusKm.Value = 85
                Select-AbComboItemByPattern $ctx.TroopSortCombo (U "cao \u0111\u1ebfn th\u1ea5p")
                Invoke-AbWinFormsClick $ctx.SaveButton
            } finally {
                if ($ctx -and $ctx.Dialog -and (-not $ctx.Dialog.IsDisposed)) { $ctx.Dialog.Dispose() }
            }

            (Test-Path -LiteralPath $script:AllianceBuildConfigPath) | Should Be $true
            $rawJson = [System.IO.File]::ReadAllText($script:AllianceBuildConfigPath, $utf8NoBom)
            $rawJson | Should Not Match "RecallGarrison|UseViceHero|MaxBuildingMarchThreshold"

            # Reload from disk and verify Acc_1 (Default) vs Acc_2 (override)
            $script:AllianceBuildConfig = $null
            Load-AllianceBuildConfigFromDisk

            $eff1 = Get-EffectiveAllianceBuildConfigForBox "Acc_1"
            $eff1.BuildFlag | Should Be $true
            $eff1.FlagTroops | Should Be 0
            $eff1.AutoBuildMine | Should Be $false

            $eff2 = Get-EffectiveAllianceBuildConfigForBox "Acc_2"
            $eff2.BuildFlag | Should Be $false
            $eff2.FlagTroops | Should Be 25000
            $eff2.FortressTroops | Should Be 50000
            $eff2.MineTroops | Should Be 0
            $eff2.AutoBuildMine | Should Be $true
            $eff2.MineType | Should Be "Gold"
            $eff2.TargetX | Should Be 412
            $eff2.TargetY | Should Be 789
            $eff2.UseSiegeOnly | Should Be $false
            $eff2.RadiusEnabled | Should Be $true
            $eff2.RadiusKm | Should Be 85
            $eff2.TroopSort | Should Be "DESC"

            # Verify switching ScopeCombo loads saved values immediately
            $ctx2 = Show-AllianceBuildConfigDialog -TestNoShow
            try {
                Select-AbComboItemByPattern $ctx2.ScopeCombo "^Acc_2$"
                $ctx2.BuildFlag.Checked | Should Be $false
                [int]$ctx2.FlagTroops.Value | Should Be 25000
                $ctx2.AutoBuildMine.Checked | Should Be $true
                [int]$ctx2.TargetX.Value | Should Be 412
                [int]$ctx2.TargetY.Value | Should Be 789
                $ctx2.UseSiegeOnly.Checked | Should Be $false
                [int]$ctx2.RadiusKm.Value | Should Be 85

                # Save as ALL -> clears per-box overrides deterministically
                Select-AbComboItemByPattern $ctx2.ScopeCombo ([regex]::Escape((U "T\u1ea5t c\u1ea3 Box")))
                $ctx2.TargetX.Value = 333
                $ctx2.TargetY.Value = 444
                $ctx2.AutoBuildMine.Checked = $true
                Select-AbComboItemByPattern $ctx2.MineTypeCombo (U "L\u00faa|l\u00faa")
                Invoke-AbWinFormsClick $ctx2.SaveButton
            } finally {
                if ($ctx2 -and $ctx2.Dialog -and (-not $ctx2.Dialog.IsDisposed)) { $ctx2.Dialog.Dispose() }
            }

            Load-AllianceBuildConfigFromDisk
            $script:AllianceBuildConfig.Boxes.Count | Should Be 0
            $eff2AfterAll = Get-EffectiveAllianceBuildConfigForBox "Acc_2"
            $eff2AfterAll.MineType | Should Be "Food"
            $eff2AfterAll.TargetX | Should Be 333
            $eff2AfterAll.TargetY | Should Be 444

            # Inject unknown legacy R2 keys into JSON -> Load ignores & Save strips them
            $legacyJson = '{"Default":{"BuildFlag":true,"RecallGarrison":true,"UseViceHero":true,"MaxBuildingMarchThreshold":3},"Boxes":{"Acc_1":{"BuildFlag":false,"RecallGarrison":true,"UseViceHero":true}}}'
            [System.IO.File]::WriteAllText($script:AllianceBuildConfigPath, $legacyJson, $utf8NoBom)
            Load-AllianceBuildConfigFromDisk
            $script:AllianceBuildConfig.Default.ContainsKey("RecallGarrison") | Should Be $false
            $script:AllianceBuildConfig.Default.ContainsKey("UseViceHero") | Should Be $false
            $script:AllianceBuildConfig.Default.ContainsKey("MaxBuildingMarchThreshold") | Should Be $false
            $script:AllianceBuildConfig.Boxes["Acc_1"].ContainsKey("RecallGarrison") | Should Be $false
            Save-AllianceBuildConfigToDisk
            $cleanedJson = [System.IO.File]::ReadAllText($script:AllianceBuildConfigPath, $utf8NoBom)
            $cleanedJson | Should Not Match "RecallGarrison|UseViceHero|MaxBuildingMarchThreshold"
        }

        It "Clamps int64 overflow and NaN cleanly in Normalize-AllianceBuildProfile and Load-AllianceBuildConfigFromDisk without discarding valid fields" {
            $norm = Normalize-AllianceBuildProfile @{
                FlagTroops = [long]9999999999
                TargetX    = 555
                TargetY    = -50
                RadiusKm   = [double]::NaN
            }
            $norm.FlagTroops | Should Be 1000000
            $norm.TargetX    | Should Be 555
            $norm.TargetY    | Should Be 0
            $norm.RadiusKm   | Should Be 50

            $overflowJson = '{"Default":{"FlagTroops":9999999999,"TargetX":555,"TargetY":666},"Boxes":{}}'
            [System.IO.File]::WriteAllText($script:AllianceBuildConfigPath, $overflowJson, $utf8NoBom)
            Load-AllianceBuildConfigFromDisk
            $script:AllianceBuildConfig.Default.FlagTroops | Should Be 1000000
            $script:AllianceBuildConfig.Default.TargetX    | Should Be 555
            $script:AllianceBuildConfig.Default.TargetY    | Should Be 666
        }

        It "Syncs autoalli_build.on & autoalli_build_cfg.txt via Sync-BoxFeatureFlags / Build-RoKBoxFlagPlanForFeature and cleans up on disable / pure manual" {
            $sv1 = Join-Path $AccountsRoot "Acc_1\save"
            $sv2 = Join-Path $AccountsRoot "Acc_2\save"
            $script:AllianceBuildConfig.Default.BuildFlag = $true
            $script:AllianceBuildConfig.Default.FlagTroops = 0
            $script:AllianceBuildConfig.Default.BuildFortress = $true
            $script:AllianceBuildConfig.Default.FortressTroops = 45000
            $script:AllianceBuildConfig.Default.BuildMine = $true
            $script:AllianceBuildConfig.Default.MineTroops = 0
            $script:AllianceBuildConfig.Default.AutoBuildMine = $true
            $script:AllianceBuildConfig.Default.MineType = "Wood"
            $script:AllianceBuildConfig.Default.TargetX = 515
            $script:AllianceBuildConfig.Default.TargetY = 620
            $script:AllianceBuildConfig.Default.UseSiegeOnly = $true
            $script:AllianceBuildConfig.Default.RadiusEnabled = $true
            $script:AllianceBuildConfig.Default.RadiusKm = 65
            $script:AllianceBuildConfig.Default.TroopSort = "ASC"
            Save-AllianceBuildConfigToDisk

            $chkAutoAllianceBuild.Checked = $true
            Sync-BoxFeatureFlags -Feature "AllianceBuild" -Enabled $true

            (Join-Path $sv1 "autoalli_build.on") | Should Exist
            (Join-Path $sv1 "autoalli_build_cfg.txt") | Should Exist
            (Join-Path $sv2 "autoalli_build.on") | Should Exist
            (Join-Path $sv2 "autoalli_build_cfg.txt") | Should Exist

            $cfgText1 = [System.IO.File]::ReadAllText((Join-Path $sv1 "autoalli_build_cfg.txt"), [System.Text.Encoding]::ASCII)
            $cfgText1 | Should Match "BUILD_FLAG=1"
            $cfgText1 | Should Match "FORTRESS_TROOPS=45000"
            $cfgText1 | Should Match "AUTO_BUILD_MINE=1"
            $cfgText1 | Should Match "MINE_TYPE=Wood"
            $cfgText1 | Should Match "TARGET_X=515"
            $cfgText1 | Should Match "TARGET_Y=620"
            $cfgText1 | Should Match "USE_SIEGE_ONLY=1"
            $cfgText1 | Should Match "RADIUS_EN=1"
            $cfgText1 | Should Match "RADIUS_KM=65"
            $cfgText1 | Should Match "TROOP_SORT=ASC"
            $cfgText1 | Should Not Match "RECALL_GARRISON|USE_VICE|MAX_MARCH|RecallGarrison|UseViceHero|MaxBuildingMarchThreshold"

            # Verify 7-bit ASCII only on autoalli_build_cfg.txt
            $cfgBytes = [System.IO.File]::ReadAllBytes((Join-Path $sv1 "autoalli_build_cfg.txt"))
            (@($cfgBytes | Where-Object { $_ -gt 127 }).Count) | Should Be 0

            # Disable via Pure Manual cleanup removes both files
            Disable-BoxAllPureManualAutomationFlags "Acc_1"
            (Join-Path $sv1 "autoalli_build.on") | Should Not Exist
            (Join-Path $sv1 "autoalli_build_cfg.txt") | Should Not Exist

            # Disable feature globally removes remaining box files
            Sync-BoxFeatureFlags -Feature "AllianceBuild" -Enabled $false
            (Join-Path $sv2 "autoalli_build.on") | Should Not Exist
            (Join-Path $sv2 "autoalli_build_cfg.txt") | Should Not Exist
        }
    }

    Describe "AC-8: Resolve-AutoAllianceMineCreatorBox (Single Creator per Alliance & Failover)" {
        BeforeEach {
            Reset-AllianceBuildTestState
        }

        It "Assigns ALLOW_CREATE=1 to at most 1 eligible box per alliance and fails over when AlliCanBuild=0" {
            $script:AllianceBuildConfig.Default.AutoBuildMine = $true
            $script:AllianceBuildConfig.Default.MineType = "Stone"
            $script:AllianceBuildConfig.Default.TargetX = 600
            $script:AllianceBuildConfig.Default.TargetY = 600

            Mock Get-RunningAccountProcesses {
                return @{
                    "Acc_1" = @{ PID = 1001 }
                    "Acc_2" = @{ PID = 1002 }
                    "Acc_3" = @{ PID = 1003 }
                }
            }
            Mock Get-RealBoxSaveReport {
                param($accName)
                if ($accName -eq "Acc_3") {
                    return @{ ActiveRoleId = "3"; Characters = @(@{ RoleId = "3"; Server = "4100"; AllianceName = "OtherAlli" }) }
                }
                return @{ ActiveRoleId = "1"; Characters = @(@{ RoleId = "1"; Server = "4100"; AllianceName = "MainAlli" }) }
            }

            # Case 1: Acc_1 & Acc_2 share Alliance 7001, Acc_3 is in Alliance 7002. Both Acc_1 & Acc_2 eligible.
            Mock Get-BoxScoutSaveState {
                param($accName)
                if ($accName -eq "Acc_1") {
                    return @{ AlliBuildAid = 7001; AlliBuildCanCreate = 1; AlliBuildGrade = 4; AlliBuildStatus = "IDLE" }
                }
                if ($accName -eq "Acc_2") {
                    return @{ AlliBuildAid = 7001; AlliBuildCanCreate = 1; AlliBuildGrade = 4; AlliBuildStatus = "IDLE" }
                }
                return @{ AlliBuildAid = 7002; AlliBuildCanCreate = 1; AlliBuildGrade = 5; AlliBuildStatus = "IDLE" }
            }

            $map1 = Resolve-AutoAllianceMineCreatorBox @("Acc_1", "Acc_2", "Acc_3")
            $sameAlliCreators = @(@("Acc_1", "Acc_2") | Where-Object { [bool]$map1[$_] })
            $sameAlliCreators.Count | Should Be 1
            [bool]$map1["Acc_3"] | Should Be $true

            # Case 2: Failover when Acc_1 reports AlliBuildCanCreate = 0 (e.g. R3 without Construct_Category)
            Mock Get-BoxScoutSaveState {
                param($accName)
                if ($accName -eq "Acc_1") {
                    return @{ AlliBuildAid = 7001; AlliBuildCanCreate = 0; AlliBuildGrade = 3; AlliBuildStatus = "NO_PRIVILEGE" }
                }
                if ($accName -eq "Acc_2") {
                    return @{ AlliBuildAid = 7001; AlliBuildCanCreate = 1; AlliBuildGrade = 4; AlliBuildStatus = "IDLE" }
                }
                return @{ AlliBuildAid = 7002; AlliBuildCanCreate = 1; AlliBuildGrade = 5; AlliBuildStatus = "IDLE" }
            }

            $map2 = Resolve-AutoAllianceMineCreatorBox @("Acc_1", "Acc_2", "Acc_3")
            [bool]$map2["Acc_1"] | Should Be $false
            [bool]$map2["Acc_2"] | Should Be $true
            [bool]$map2["Acc_3"] | Should Be $true
        }
    }

    Describe "AC-6/AC-8: Telemetry Parsing (AutoFogAlliBuild*) & Test-BoxSessionTasksDone" {
        BeforeEach {
            Reset-AllianceBuildTestState
        }

        It "Parses AutoFogAlliBuild* logs in Get-BoxScoutSaveState & Get-LiveSessionBoxTelemetry and gates Test-BoxSessionTasksDone" {
            $sv1 = Join-Path $AccountsRoot "Acc_1\save"
            $logFile = Join-Path $sv1 "log.txt"
            $nowStr = [DateTime]::UtcNow.ToString("yyyy-MM-dd HH:mm:ss")
            $lines = @(
                "$nowStr {`"E`":`"AutoFogAlliBuildStat`",`"1`":`"7001|1|4|1000,1000`",`"2`":`"1|0|1|4`",`"3`":`"DISPATCHED`"}",
                "$nowStr {`"E`":`"AutoFogAlliBuild`",`"1`":`"MINE`",`"2`":`"301|201|40000|1`",`"3`":`"600,600|12.5`"}",
                "$nowStr {`"E`":`"AutoFogAlliBuildAck`",`"1`":`"0`",`"2`":`"1`",`"3`":`"301`"}",
                "$nowStr {`"E`":`"AutoFogAlliBuildMineAck`",`"1`":`"99001`",`"2`":`"1`",`"3`":`"Stone|600,600`"}"
            )
            [System.IO.File]::WriteAllText($logFile, ($lines -join "`r`n") + "`r`n", $utf8NoBom)

            $sv = Get-BoxScoutSaveState "Acc_1"
            $sv.AlliBuildAid | Should Be 7001
            $sv.AlliBuildCanCreate | Should Be 1
            $sv.AlliBuildGrade | Should Be 4
            $sv.AlliBuildStatus | Should Be "DISPATCHED"
            $sv.AlliBuildDispatchCnt | Should Be 1
            $sv.AlliBuildPlaceCnt | Should Be 1
            $sv.AlliBuildLastDesc | Should Not BeNullOrEmpty

            $tel = Get-LiveSessionBoxTelemetry "Acc_1" ([DateTime]::UtcNow.AddSeconds(-40)) $false
            $tel.EnteredGame | Should Be $true
            $tel.AlliBuildAid | Should Be 7001
            $tel.AlliBuildCanCreate | Should Be 1
            $tel.AlliBuildGrade | Should Be 4
            $tel.AlliBuildStatus | Should Be "DISPATCHED"
            $tel.AlliBuildDispatchCnt | Should BeGreaterThan 0

            # With wantAllianceBuild=$true, must NOT trigger 18s all-features-off shortcut
            $resEarly = Test-BoxSessionTasksDone -tel $tel -inGameSec 20 -wantFog $false -wantFarm $false -holdModeSec 0 -wantAllianceBuild $true
            $resEarly.Done | Should Be $false

            # Once inGameSec >= 30 and action dispatched, AllianceBuild session task completes cleanly
            $resDone = Test-BoxSessionTasksDone -tel $tel -inGameSec 32 -wantFog $false -wantFarm $false -holdModeSec 0 -wantAllianceBuild $true
            $resDone.Done | Should Be $true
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
            $realAbHashAfter = if (Test-Path -LiteralPath $realAbCfgPath) {
                (Get-FileHash -LiteralPath $realAbCfgPath -Algorithm SHA256).Hash
            } else { "__MISSING__" }
            $realConfigCountAfter = if (Test-Path -LiteralPath $realConfigDir) {
                @(Get-ChildItem -LiteralPath $realConfigDir -File -ErrorAction SilentlyContinue).Count
            } else { -1 }

            $realAccountsAfter    | Should Be $realAccountsBefore
            $realMetaHashAfter    | Should Be $realMetaHashBefore
            $realAbHashAfter      | Should Be $realAbHashBefore
            $realConfigCountAfter | Should Be $realConfigCountBefore
        }
    }
}
finally {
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
    Remove-AlliBuildTestTempTreeSafely $script:TestTempRoot
}
