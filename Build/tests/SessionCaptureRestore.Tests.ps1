# ==============================================================================
# AUTOMATED ACCEPTANCE & REGRESSION TESTS (PESTER 3.4.0 / POWERSHELL 5.1)
# Scope: Session Capture, DPAPI Persistence, Atomic Restore, RAM Rollback,
#        Persistent Login / No-Auto-Logout & Character Binding (M5 / R1-R4)
# Non-destructive: isolated under $env:TEMP\zigp_session_test_* & $TestDrive
#                  with ZIGP_TEST_MODE=1
# ==============================================================================

$ErrorActionPreference = "Stop"

$script:TestsDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$script:BuildDir = Split-Path -Parent $script:TestsDir
$script:RepoRoot = Split-Path -Parent $script:BuildDir
$script:AppRoot  = Join-Path $script:RepoRoot "Zigp"

$script:PrevZigpTestMode   = $env:ZIGP_TEST_MODE
$script:PrevGlobalToolRoot = $Global:ToolRoot
$script:TestTempRoot       = Join-Path $env:TEMP ("zigp_session_test_" + [Guid]::NewGuid().ToString("N").Substring(0, 10))

function Remove-SessionTestTempTreeSafely([string]$rootPath) {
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

function New-TestRoKBinarySaveBytes([hashtable]$kvPairs) {
    $ms = New-Object System.IO.MemoryStream
    $bw = New-Object System.IO.BinaryWriter($ms)
    try {
        # 0xFF binary save header + 0x04 UTF-8 string key/value records
        $bw.Write([byte]0xFF)
        $bw.Write([byte]0x00)
        $bw.Write([byte]0x00)
        $bw.Write([byte]0x00)
        foreach ($k in $kvPairs.Keys) {
            $kb = [System.Text.Encoding]::UTF8.GetBytes([string]$k)
            $vb = [System.Text.Encoding]::UTF8.GetBytes([string]$kvPairs[$k])
            $bw.Write([byte]0x04)
            $bw.Write([int32]$kb.Length)
            $bw.Write($kb)
            $bw.Write([byte]0x04)
            $bw.Write([int32]$vb.Length)
            $bw.Write($vb)
        }
        $bw.Flush()
        return $ms.ToArray()
    } finally {
        $bw.Dispose()
        $ms.Dispose()
    }
}

function New-TestAcifFile {
    param(
        [string]$BoxName,
        [string]$SdkAppId = "2104267",
        [string]$AccountName = "session.user@example.com",
        [string]$AppToken = "tok_session_0123456789abcdef0123456789abcdef",
        [int64]$AppUid = 259396088,
        [int]$LoginType = 1,
        [bool]$MirrorSaveLimpc = $true,
        [bool]$OmitToken = $false
    )
    $accDir = Join-Path $AccountsRoot $BoxName
    $profDir = Join-Path $accDir ("Profile\.limpc\" + $SdkAppId + "\prod")
    if (-not (Test-Path -LiteralPath $profDir)) {
        New-Item -ItemType Directory -Path $profDir -Force | Out-Null
    }
    $eulaId = if ($SdkAppId -eq "6626468") { "gamota_gl_vietnamese" } else { "lilith_gl_en" }
    $eulaVer = if ($SdkAppId -eq "6626468") { 0 } else { 2022031101 }
    $payloadObj = @{
        auto_login = 1
        confirmed_eula = @(('{"eula_id":"' + $eulaId + '","eula_version":' + $eulaVer + '}'))
        device_id = "v2-test-session-device-id-0001"
        historical_acc = @()
        ver = 1
    }
    if (-not $OmitToken) {
        $payloadObj["last_account"] = @{
            app_uid        = $AppUid
            app_token      = $AppToken
            account        = $AccountName
            lilith_account = $AccountName
            lilith_type    = 1
            login_type     = $LoginType
            open_id        = ("1001-" + $AppUid + "-00000000000000000000000000000000")
            qr_auto_login  = 0
            qr_mode        = 0
        }
    }
    $payload = $payloadObj | ConvertTo-Json -Depth 5 -Compress
    $bytes = ConvertTo-LimpcAcifBytes $payload
    $acifPath = Join-Path $profDir "acif.dat"
    [System.IO.File]::WriteAllBytes($acifPath, $bytes)
    if ($MirrorSaveLimpc) {
        $saveLimDir = Join-Path $accDir ("save\limpc\" + $SdkAppId + "\prod")
        if (-not (Test-Path -LiteralPath $saveLimDir)) {
            New-Item -ItemType Directory -Path $saveLimDir -Force | Out-Null
        }
        [System.IO.File]::WriteAllBytes((Join-Path $saveLimDir "acif.dat"), $bytes)
    }
    return $acifPath
}

function New-TestSyntheticSessionBox {
    param(
        [string]$BoxName = "Acc_1",
        [string]$GameVersion = "intl",
        [string]$RoleId = "230889371",
        [string]$ServerId = "2141",
        [string]$GovernorName = "GovAlpha",
        [string]$AppUid = "259396088",
        [string]$Username = "session.user@example.com",
        [string]$AppToken = "tok_session_0123456789abcdef0123456789abcdef",
        [bool]$IsGuest = $false,
        [bool]$IncludeLoginData = $true,
        [bool]$IncludeAcif = $true,
        [bool]$OmitAcifToken = $false
    )
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    $sdkAppId = if ($GameVersion -eq "vn") { "6626468" } else { "2104267" }
    $parkEnvId = if ($GameVersion -eq "vn") { "prodf98f4160e6f3f744828e5b57dfa1" } else { "prod95fa8d9f035da4e7f4ca8317b3e5" }

    $accDir = Join-Path $AccountsRoot $BoxName
    $saveDir = Join-Path $accDir "save"
    $parkDir = Join-Path $accDir ("Profile\.limpc\" + $parkEnvId)
    $parkLimDir = Join-Path $parkDir ".lim"

    foreach ($d in @($saveDir, $parkDir, $parkLimDir, (Join-Path $saveDir "CHF"), (Join-Path $saveDir "SU"))) {
        if (-not (Test-Path -LiteralPath $d)) {
            New-Item -ItemType Directory -Path $d -Force | Out-Null
        }
    }

    if ($IncludeAcif) {
        $acifAccount = if ($IsGuest) { "Player" } else { $Username }
        $loginType = if ($IsGuest) { 0 } else { 1 }
        [void](New-TestAcifFile -BoxName $BoxName -SdkAppId $sdkAppId -AccountName $acifAccount -AppToken $AppToken -AppUid ([int64]$AppUid) -LoginType $loginType -MirrorSaveLimpc $true -OmitToken $OmitAcifToken)
    }

    [System.IO.File]::WriteAllText((Join-Path $parkDir "common_data.dat"), ("common_" + $BoxName + "_" + $RoleId), $utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $parkDir "env.dat"), ("env_" + $GameVersion), $utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $parkLimDir "config.json"), '{"park":1}', $utf8NoBom)

    if ($IncludeLoginData) {
        $ldBytes = New-TestRoKBinarySaveBytes @{
            "app_uid" = $AppUid
            "region"  = "GL"
            "ip"      = "127.0.0.1"
            "IDFA"    = ("idfa-" + $BoxName.ToLower())
        }
        [System.IO.File]::WriteAllBytes((Join-Path $saveDir "LoginData"), $ldBytes)
    }

    [System.IO.File]::WriteAllText((Join-Path $saveDir "playAppUid"), $AppUid, [System.Text.Encoding]::ASCII)
    [System.IO.File]::WriteAllText((Join-Path $saveDir "active_role.txt"), ("{0}|{1}|{2}" -f $RoleId, $AppUid, $ServerId), $utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $saveDir "account_roles.txt"), ("{0}|{1}|25|{2}" -f $RoleId, $ServerId, $AppUid), $utf8NoBom)
    $snapLines = @(
        "100000|100000|50000|25000|500",
        "1500000|25|10|1000|1000|1",
        ("{0}|{1}|{2}|TestAlly" -f $RoleId, $ServerId, $GovernorName)
    ) -join "`r`n"
    [System.IO.File]::WriteAllText((Join-Path $saveDir ("rok_char_snapshot_" + $RoleId + ".txt")), $snapLines, $utf8NoBom)

    [System.IO.File]::WriteAllText((Join-Path $saveDir "GameSetting_device"), ("devcfg_" + $BoxName), $utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $saveDir ("GameSetting_player_" + $RoleId)), ("playercfg_" + $RoleId), $utf8NoBom)

    # Box device-identity & launcher files that MUST never be deleted by absent-file cleanup
    [System.IO.File]::WriteAllText((Join-Path $saveDir "install.json"), '{"install_id":"INST-KEEP-1"}', $utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $saveDir "gid.txt"), "gid-keep-1234", $utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $saveDir "IDFASave"), "idfa-keep-1234", $utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $saveDir "win_size_lock.txt"), "800x450", $utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $saveDir "fps_cap.txt"), "30", $utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $saveDir "autofarm.on"), "1", $utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $saveDir "log.txt"), "keep_log_line`r`n", $utf8NoBom)

    $meta = Get-AccountMeta
    $entry = Ensure-AccountMetaEntry $meta $BoxName
    $entry.Label = "Session_" + $BoxName
    $entry.Username = if ($IsGuest) { "" } else { $Username }
    $entry.Password = if ($IsGuest) { "" } else { "SecretPass123!" }
    $entry.BoundUsername = if ($IsGuest) { "" } else { $Username }
    $entry.OnboardingMode = if ($IsGuest) { "GUEST" } else { "EXISTING" }
    $entry.GameVersion = $GameVersion
    $entry.Idfa = "idfa-" + $BoxName.ToLower()
    $entry.Gid = "gid-keep-1234"
    $entry.InstallId = "INST-KEEP-1"
    $entry.SelectedRoleId = $RoleId
    $entry.SelectedServerId = $ServerId
    $entry.LoginStatus = "LOGGED_IN"
    $meta[$BoxName] = $entry
    Save-AccountMeta $meta

    if ($script:BoxReportCache) { $script:BoxReportCache.Clear() }
    if ($script:BoxStaticCache) { $script:BoxStaticCache.Clear() }
    if ($script:LimpcTokenCache) { $script:LimpcTokenCache.Clear() }
    if ($script:LimpcStateCache) { $script:LimpcStateCache.Clear() }
}

function Reset-SessionTestEnvironment {
    if ($cycleTimer) { $cycleTimer.Stop() }
    if ($scoutTimer) { $scoutTimer.Stop() }
    if ($script:Orch) {
        $script:Orch.Active = $false
        $script:Orch.ActiveBoxes = @{}
    }
    $script:AccountMetaCache = $null
    $script:AccountMetaJsonLast = ""
    if ($script:BoxReportCache) { $script:BoxReportCache.Clear() }
    if ($script:BoxStaticCache) { $script:BoxStaticCache.Clear() }
    if ($script:LimpcTokenCache) { $script:LimpcTokenCache.Clear() }
    if ($script:LimpcStateCache) { $script:LimpcStateCache.Clear() }

    foreach ($bn in @("Acc_1", "Acc_2", "Acc_3")) {
        $bx = Join-Path $AccountsRoot $bn
        if (Test-Path -LiteralPath $bx) {
            Remove-SessionTestTempTreeSafely $bx
        }
        New-Item -ItemType Directory -Path (Join-Path $bx "save") -Force | Out-Null
    }
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($MetaFile, "{}", $utf8NoBom)
}

function Invoke-SessionWinFormsButtonClick([System.Windows.Forms.Control]$btn) {
    $flags = [System.Reflection.BindingFlags]::Instance -bor [System.Reflection.BindingFlags]::NonPublic
    $mClick = $btn.GetType().GetMethod("OnClick", $flags)
    [void]$mClick.Invoke($btn, [object[]]@([System.EventArgs]::Empty))
}

function Get-ControlSelfVisibleFlag([System.Windows.Forms.Control]$ctrl) {
    if ($null -eq $ctrl) { return $false }
    $flags = [System.Reflection.BindingFlags]::Instance -bor [System.Reflection.BindingFlags]::NonPublic
    $mGetState = [System.Windows.Forms.Control].GetMethod("GetState", $flags)
    if ($null -ne $mGetState) {
        return [bool]$mGetState.Invoke($ctrl, [object[]]@(2))
    }
    return [bool]$ctrl.Visible
}

function Assert-SessionTestDialogAudit($rootCtrl, [string]$dialogLabel = "Dialog") {
    if ($null -eq $rootCtrl) { throw "$dialogLabel root control is null" }
    $cw = [int]$rootCtrl.ClientSize.Width
    $ch = [int]$rootCtrl.ClientSize.Height
    $visCtrls = @()
    foreach ($c in $rootCtrl.Controls) {
        if ($null -eq $c) { continue }
        if (-not (Get-ControlSelfVisibleFlag $c)) { continue }
        $c.Left   | Should Not BeLessThan 0
        $c.Top    | Should Not BeLessThan 0
        $c.Width  | Should BeGreaterThan 0
        $c.Height | Should BeGreaterThan 0
        $c.Right  | Should Not BeGreaterThan $cw
        $c.Bottom | Should Not BeGreaterThan $ch
        $visCtrls += $c
        if ($c -is [System.Windows.Forms.Panel] -and $c.Controls.Count -gt 0) {
            Assert-SessionTestDialogAudit $c ($dialogLabel + "." + $c.Name)
        }
    }
    for ($i = 0; $i -lt $visCtrls.Count; $i++) {
        $a = $visCtrls[$i]
        for ($j = ($i + 1); $j -lt $visCtrls.Count; $j++) {
            $b = $visCtrls[$j]
            $inter = [System.Drawing.Rectangle]::Intersect($a.Bounds, $b.Bounds)
            if ($inter.Width -gt 0 -and $inter.Height -gt 0) {
                throw ("Overlapping visible sibling controls in " + $dialogLabel + ": " + $a.GetType().Name + " " + $a.Bounds + " vs " + $b.GetType().Name + " " + $b.Bounds)
            }
        }
    }
}

try {
    # Snapshot real workspace Zigp\Accounts\ and Zigp\config\ before tests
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
    $fakeGameIntlDir = Join-Path $script:TestTempRoot "game_intl"
    $fakeGameVnDir   = Join-Path $script:TestTempRoot "game_vn"
    $fakeCfgDir      = Join-Path $script:TestTempRoot "config"
    $fakeAccDir      = Join-Path $script:TestTempRoot "Accounts"
    $fakeLogsDir     = Join-Path $script:TestTempRoot "logs"

    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    foreach ($gd in @($fakeGameIntlDir, $fakeGameVnDir)) {
        New-Item -ItemType Directory -Path (Join-Path $gd "MASS_Data\il2cpp_data\Metadata") -Force | Out-Null
        New-Item -ItemType Directory -Path (Join-Path $gd "MASS_Data\StreamingAssets") -Force | Out-Null
        New-Item -ItemType Directory -Path (Join-Path $gd "save") -Force | Out-Null
        [System.IO.File]::WriteAllText((Join-Path $gd "MASS.exe"), "FAKE_EXE", $utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $gd "GameAssembly.dll"), "FAKE_DLL", $utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $gd "MASS_Data\il2cpp_data\Metadata\global-metadata.dat"), "FAKE_META", $utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $gd "MASS_Data\StreamingAssets\ls.dat"), "FAKE_LS", $utf8NoBom)
    }
    [System.IO.File]::WriteAllText((Join-Path $fakeGameIntlDir "MASS_Data\StreamingAssets\ConfigFile.json"), '{"TW":{"mycard":"","appstore":""}}', $utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $fakeGameVnDir "MASS_Data\StreamingAssets\ConfigFile.json"), '{"TW":{"mycard":"","appstore":""},"VN":"true"}', $utf8NoBom)

    New-Item -ItemType Directory -Path $fakeCfgDir -Force | Out-Null
    New-Item -ItemType Directory -Path $fakeAccDir -Force | Out-Null
    New-Item -ItemType Directory -Path $fakeLogsDir -Force | Out-Null

    [System.IO.File]::WriteAllText((Join-Path $fakeCfgDir "game_path.txt"), $fakeGameIntlDir, $utf8NoBom)
    $gpJson = (@{ intl = $fakeGameIntlDir; vn = $fakeGameVnDir } | ConvertTo-Json -Compress)
    [System.IO.File]::WriteAllText((Join-Path $fakeCfgDir "game_paths.json"), $gpJson, $utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $fakeCfgDir "accounts_meta.json"), "{}", $utf8NoBom)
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
        "src\Engine\08_SessionProfileManager.ps1",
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
        if (Test-Path -LiteralPath $modFull) {
            . $modFull
        }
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

    Describe "Isolation Guard & Native Primitives (RoKSessionNative - M1)" {
        It "Pins ToolRoot, AccountsRoot, ConfigRoot, MetaFile, and SandboxieIniPath inside temp root" {
            $ToolRoot | Should Be $script:TestTempRoot
            $AccountsRoot | Should Be $fakeAccDir
            $ConfigRoot | Should Be $fakeCfgDir
            $MetaFile | Should Be (Join-Path $fakeCfgDir "accounts_meta.json")
            $script:SandboxieIniPath | Should Be (Join-Path $script:TestTempRoot "Sandboxie.ini")
        }

        It "Round-trips DPAPI bytes, rejects wrong entropy, zeroes memory buffers, and computes SHA-256" {
            ("RoKSessionNative" -as [type]) | Should Not Be $null

            $entropy = [System.Text.Encoding]::UTF8.GetBytes("Zigp.RoK.SessionProfile.v1")
            $wrongEntropy = [System.Text.Encoding]::UTF8.GetBytes("Zigp.RoK.WrongTag")
            $plain = [System.Text.Encoding]::UTF8.GetBytes('{"app_token":"secret_tok_999"}')

            $cipher = [RoKSessionNative]::ProtectDpapiBytes($plain, $entropy)
            $cipher | Should Not BeNullOrEmpty
            ([Convert]::ToBase64String($cipher) -eq [Convert]::ToBase64String($plain)) | Should Be $false

            $unprot = [RoKSessionNative]::UnprotectDpapiBytes($cipher, $entropy)
            [System.Text.Encoding]::UTF8.GetString($unprot) | Should Be '{"app_token":"secret_tok_999"}'

            $wrongThrew = $false
            try {
                [void][RoKSessionNative]::UnprotectDpapiBytes($cipher, $wrongEntropy)
            } catch {
                $wrongThrew = $true
            }
            $wrongThrew | Should Be $true

            $sha = [RoKSessionNative]::ComputeBytesSha256Hex($plain)
            $sha.Length | Should Be 64
            $sha | Should Match '^[0-9a-f]{64}$'

            [RoKSessionNative]::ZeroMemoryBytes($plain)
            ([byte[]]$plain | Where-Object { $_ -ne 0 }).Count | Should Be 0
            [RoKSessionNative]::ZeroMemoryBytes($null)

            $chars = [char[]]("sensitive_secret".ToCharArray())
            [RoKSessionNative]::ZeroMemoryChars($chars)
            ([char[]]$chars | Where-Object { [int]$_ -ne 0 }).Count | Should Be 0
            [RoKSessionNative]::ZeroMemoryChars($null)
        }

        It "Writes atomically with ReadOnly clearing and read-back verify, and deletes with verify" {
            ("RoKSessionNative" -as [type]) | Should Not Be $null

            $tdTarget = Join-Path $TestDrive "atomic_sub\state.dat"
            $errOut = ""
            $b1 = [System.Text.Encoding]::UTF8.GetBytes("initial_payload_123")
            $ok1 = [RoKSessionNative]::WriteFileAtomicAndVerify($tdTarget, $b1, [ref]$errOut)
            $ok1 | Should Be $true
            $errOut | Should Be ""
            [System.Text.Encoding]::UTF8.GetString([System.IO.File]::ReadAllBytes($tdTarget)) | Should Be "initial_payload_123"

            # Mark ReadOnly and overwrite atomically
            [System.IO.File]::SetAttributes($tdTarget, [System.IO.FileAttributes]::ReadOnly)
            $b2 = [System.Text.Encoding]::UTF8.GetBytes("updated_payload_456789")
            $ok2 = [RoKSessionNative]::WriteFileAtomicAndVerify($tdTarget, $b2, [ref]$errOut)
            $ok2 | Should Be $true
            [System.Text.Encoding]::UTF8.GetString([System.IO.File]::ReadAllBytes($tdTarget)) | Should Be "updated_payload_456789"

            $leftTmp = @(Get-ChildItem -LiteralPath (Split-Path -Parent $tdTarget) -Filter "*.tmp.*" -Force -ErrorAction SilentlyContinue)
            $leftTmp.Count | Should Be 0

            # Delete ReadOnly file with verify
            [System.IO.File]::SetAttributes($tdTarget, [System.IO.FileAttributes]::ReadOnly)
            $okDel = [RoKSessionNative]::DeleteFileWithVerify($tdTarget, [ref]$errOut)
            $okDel | Should Be $true
            (Test-Path -LiteralPath $tdTarget) | Should Be $false

            # Delete already-absent file returns true
            ([RoKSessionNative]::DeleteFileWithVerify($tdTarget, [ref]$errOut)) | Should Be $true
        }

        It "Reports idle isolated test box as not running in AreBoxProcessesRunning and StopAndVerifyBoxProcesses" {
            ("RoKSessionNative" -as [type]) | Should Not Be $null
            $idleBoxName = "ZigpTestIdleBox_9999"
            $idleBoxDir = Join-Path $TestDrive $idleBoxName
            New-Item -ItemType Directory -Path (Join-Path $idleBoxDir "save") -Force | Out-Null
            [RoKSessionNative]::AreBoxProcessesRunning($idleBoxName, $idleBoxDir) | Should Be $false
            $stopErr = ""
            ([RoKSessionNative]::StopAndVerifyBoxProcesses($idleBoxName, $idleBoxDir, "", 500, [ref]$stopErr)) | Should Be $true
            $stopErr | Should Be ""
        }
    }

    Describe "R1: Session Capture, Double-Read Stability, DPAPI & Metadata Linkage" {
        It "Aborts with UNSTABLE_STATE and writes no .roksession when BeforeSecondRead mutates a state file" {
            Reset-SessionTestEnvironment
            New-TestSyntheticSessionBox -BoxName "Acc_1" -GameVersion "intl" -RoleId "230889371" -ServerId "2141" -GovernorName "GovAlpha"

            $acc1Dir = Join-Path $AccountsRoot "Acc_1"
            $outProfile = Join-Path $TestDrive "unstable_capture.roksession"
            $mutated = $false
            $hooks = @{
                CaptureDelayMs = 0
                BeforeSecondRead = {
                    param($relPath, $pass)
                    if (-not $script:InstabilityHitOnce) {
                        $script:InstabilityHitOnce = $true
                        $ldPath = Join-Path $AccountsRoot "Acc_1\save\LoginData"
                        $newBytes = New-TestRoKBinarySaveBytes @{
                            "app_uid" = "259396088"
                            "region"  = "MUTATED"
                            "ip"      = "127.0.0.2"
                        }
                        [System.IO.File]::WriteAllBytes($ldPath, $newBytes)
                    }
                }
            }
            $script:InstabilityHitOnce = $false

            $capRes = Capture-AccountSessionProfile -accName "Acc_1" -ProfilePath $outProfile -Hooks $hooks
            $capRes.Ok | Should Be $false
            $capRes.ErrorCode | Should Be "UNSTABLE_STATE"
            (Test-Path -LiteralPath $outProfile) | Should Be $false

            $profDir = Join-Path $acc1Dir "save\session_profiles"
            if (Test-Path -LiteralPath $profDir) {
                @(Get-ChildItem -LiteralPath $profDir -Filter "*.roksession" -ErrorAction SilentlyContinue).Count | Should Be 0
            }
            $metaAfter = Get-AccountMeta
            ([string]$metaAfter["Acc_1"].SessionProfilePath) | Should Be ""
        }

        It "Aborts with MISSING_LOGIN_DATA when LoginData is absent and MISSING_SDK_STATE when acif.dat is absent or tokenless" {
            Reset-SessionTestEnvironment
            New-TestSyntheticSessionBox -BoxName "Acc_1" -IncludeLoginData $false -IncludeAcif $true
            $p1 = Join-Path $TestDrive "missing_ld.roksession"
            $resNoLd = Capture-AccountSessionProfile -accName "Acc_1" -ProfilePath $p1 -Hooks @{ CaptureDelayMs = 0 }
            $resNoLd.Ok | Should Be $false
            $resNoLd.ErrorCode | Should Be "MISSING_LOGIN_DATA"
            (Test-Path -LiteralPath $p1) | Should Be $false

            Reset-SessionTestEnvironment
            New-TestSyntheticSessionBox -BoxName "Acc_1" -IncludeLoginData $true -IncludeAcif $false
            $p2 = Join-Path $TestDrive "missing_acif.roksession"
            $resNoAcif = Capture-AccountSessionProfile -accName "Acc_1" -ProfilePath $p2 -Hooks @{ CaptureDelayMs = 0 }
            $resNoAcif.Ok | Should Be $false
            $resNoAcif.ErrorCode | Should Be "MISSING_SDK_STATE"
            (Test-Path -LiteralPath $p2) | Should Be $false

            Reset-SessionTestEnvironment
            New-TestSyntheticSessionBox -BoxName "Acc_1" -IncludeLoginData $true -IncludeAcif $true -OmitAcifToken $true
            $p3 = Join-Path $TestDrive "tokenless_acif.roksession"
            $resNoTok = Capture-AccountSessionProfile -accName "Acc_1" -ProfilePath $p3 -Hooks @{ CaptureDelayMs = 0 }
            $resNoTok.Ok | Should Be $false
            $resNoTok.ErrorCode | Should Be "MISSING_SDK_STATE"
            (Test-Path -LiteralPath $p3) | Should Be $false
        }

        It "Captures valid DPAPI .roksession without outer plaintext secrets, round-trips payload, and links accounts_meta" {
            Reset-SessionTestEnvironment
            $secretTok = "tok_ultra_secret_9876543210abcdef"
            New-TestSyntheticSessionBox -BoxName "Acc_1" -GameVersion "intl" -RoleId "230889371" -ServerId "2141" -GovernorName "GovAlpha" -AppUid "259396088" -AppToken $secretTok

            $capRes = Capture-AccountSessionProfile -accName "Acc_1" -Hooks @{ CaptureDelayMs = 0 }
            $capRes.Ok | Should Be $true
            $capRes.ErrorCode | Should Be ""
            $capRes.RoleId | Should Be "230889371"
            $capRes.KingdomDisplay | Should Be "#3141"
            $capRes.GovernorName | Should Be "GovAlpha"
            $capRes.ProfilePath | Should Not BeNullOrEmpty
            (Test-Path -LiteralPath $capRes.ProfilePath) | Should Be $true
            $capRes.ProfilePath | Should Match 'profile_230889371\.roksession$'

            $rawEnvelope = [System.IO.File]::ReadAllText($capRes.ProfilePath, [System.Text.Encoding]::UTF8)
            $rawEnvelope.Contains($secretTok) | Should Be $false
            $rawEnvelope.Contains("SecretPass123!") | Should Be $false

            $envObj = $rawEnvelope | ConvertFrom-Json
            [int]$envObj.FormatVersion | Should Be 1
            $envObj.BoxName | Should Be "Acc_1"
            $envObj.GameVersion | Should Be "intl"
            $envObj.SdkAppId | Should Be "2104267"
            $envObj.Character.RoleId | Should Be "230889371"
            $envObj.Character.KingdomDisplay | Should Be "#3141"
            $envObj.Character.GovernorName | Should Be "GovAlpha"
            $envObj.PayloadSha256 | Should Match '^[0-9a-f]{64}$'
            $envObj.ProtectedPayloadBase64 | Should Not BeNullOrEmpty

            $decRes = Unprotect-SessionProfilePayload $rawEnvelope
            $decRes | Should Not Be $null
            $decRes.Ok | Should Be $true
            $decPayload = $decRes.Payload
            $decPayload | Should Not Be $null
            $decPayload.Identity.RoleId | Should Be "230889371"
            $decPayload.Identity.KingdomDisplay | Should Be "#3141"
            $decPayload.Identity.AppUid | Should Be "259396088"
            @($decPayload.SdkEntries).Count | Should BeGreaterThan 0
            @($decPayload.SettingsEntries).Count | Should BeGreaterThan 0
            @($decPayload.GameEntries).Count | Should BeGreaterThan 0

            # Tamper PayloadSha256 -> Unprotect-SessionProfilePayload must fail
            $tamperedObj = $rawEnvelope | ConvertFrom-Json
            $tamperedObj.PayloadSha256 = ("0" * 64)
            $tamperedJson = $tamperedObj | ConvertTo-Json -Depth 6
            $badDec = Unprotect-SessionProfilePayload $tamperedJson
            $badDec.Ok | Should Be $false
            $badDec.ErrorCode | Should Be "CHECKSUM_MISMATCH"

            # Verify accounts_meta.json linkage
            $meta = Get-AccountMeta
            $entry = $meta["Acc_1"]
            $entry.SessionProfilePath | Should Not BeNullOrEmpty
            $entry.SessionProfileRoleId | Should Be "230889371"
            $entry.SessionProfileKingdom | Should Be "#3141"
            $entry.SessionProfileGovernorName | Should Be "GovAlpha"
            $entry.SessionProfileAppUid | Should Be "259396088"
            $entry.SessionProfileCapturedUtc | Should Not BeNullOrEmpty
        }

        It "Unrolls byte[] cleanly for 0-byte, 1-byte, and multi-byte files, zeroes RAM buffers, and round-trips 0-byte SwitchCharacter" {
            Reset-SessionTestEnvironment
            New-TestSyntheticSessionBox -BoxName "Acc_1" -GameVersion "intl" -RoleId "230889371" -ServerId "2141" -GovernorName "GovAlpha"

            $acc1Dir = Join-Path $AccountsRoot "Acc_1"
            $zeroPath = Join-Path $acc1Dir "save\SwitchCharacter"
            $onePath = Join-Path $TestDrive "one_byte.bin"
            $multiPath = Join-Path $TestDrive "multi_byte.bin"
            [System.IO.File]::WriteAllBytes($zeroPath, [byte[]]@())
            [System.IO.File]::WriteAllBytes($onePath, [byte[]]@(0x5A))
            [System.IO.File]::WriteAllBytes($multiPath, [byte[]]@(0x41, 0x42, 0x43))

            $bZero = Invoke-SessionReadFileBytes $zeroPath
            $bOne  = Invoke-SessionReadFileBytes $onePath
            $bMult = Invoke-SessionReadFileBytes $multiPath
            ($bZero -is [byte[]]) | Should Be $true
            $bZero.Length | Should Be 0
            ($bOne -is [byte[]]) | Should Be $true
            $bOne.Length | Should Be 1
            [int]$bOne[0] | Should Be 0x5A
            ($bMult -is [byte[]]) | Should Be $true
            $bMult.Length | Should Be 3

            # Verify hooks ReadFileBytes also preserves [byte[]] for 0/1/multi bytes
            $hookRead = {
                param($p)
                if ([System.IO.File]::Exists($p)) { return ,([System.IO.File]::ReadAllBytes($p)) }
                return $null
            }
            $hbZero = Invoke-SessionReadFileBytes $zeroPath @{ ReadFileBytes = $hookRead }
            $hbOne  = Invoke-SessionReadFileBytes $onePath @{ ReadFileBytes = $hookRead }
            ($hbZero -is [byte[]]) | Should Be $true
            $hbZero.Length | Should Be 0
            ($hbOne -is [byte[]]) | Should Be $true
            $hbOne.Length | Should Be 1

            # Verify Pass 1 (and failed Pass 2) buffers are actually zeroed in RAM
            $script:Pass1SpyBuffers = New-Object System.Collections.ArrayList
            $script:Pass2SpyBuffers = New-Object System.Collections.ArrayList
            $script:SpyCallByPath = @{}
            $spyHooks = @{
                CaptureDelayMs = 0
                ReadFileBytes = {
                    param($p)
                    if (-not [System.IO.File]::Exists($p)) { return $null }
                    $arr = [System.IO.File]::ReadAllBytes($p)
                    $cnt = if ($script:SpyCallByPath.ContainsKey($p)) { [int]$script:SpyCallByPath[$p] } else { 0 }
                    $script:SpyCallByPath[$p] = $cnt + 1
                    if ($cnt -eq 0) { [void]$script:Pass1SpyBuffers.Add($arr) }
                    else { [void]$script:Pass2SpyBuffers.Add($arr) }
                    return ,$arr
                }
            }
            $stabOk = Read-SessionFilesWithStabilityCheck "Acc_1" @("save\LoginData", "save\SwitchCharacter") $spyHooks
            $stabOk.Ok | Should Be $true
            ($stabOk.Files["save\SwitchCharacter"].Bytes -is [byte[]]) | Should Be $true
            $stabOk.Files["save\SwitchCharacter"].Bytes.Length | Should Be 0
            $script:Pass1SpyBuffers.Count | Should Be 2
            foreach ($p1Buf in $script:Pass1SpyBuffers) {
                ([byte[]]$p1Buf | Where-Object { $_ -ne 0 }).Count | Should Be 0
            }

            # Verify 0-byte SwitchCharacter round-trips through Capture + Restore
            $zeroProf = Join-Path $TestDrive "zero_byte_rt.roksession"
            $capZ = Capture-AccountSessionProfile -accName "Acc_1" -ProfilePath $zeroProf -Hooks @{ CaptureDelayMs = 0 }
            $capZ.Ok | Should Be $true

            Remove-Item -LiteralPath $zeroPath -Force
            (Test-Path -LiteralPath $zeroPath) | Should Be $false

            $restZ = Restore-AccountSessionProfile -accName "Acc_1" -ProfilePath $zeroProf -NoRelaunch -SkipCharacterVerify -Hooks @{
                CloseGameAndLauncher = { param($acc) return @{ Ok = $true; Closed = $true; Error = "" } }
                IsGameClosed = { param($acc) return $true }
            }
            $restZ.Ok | Should Be $true
            (Test-Path -LiteralPath $zeroPath) | Should Be $true
            (Get-Item -LiteralPath $zeroPath).Length | Should Be 0
        }
    }

    Describe "R2: Restore Validation, RAM Backup, Apply Order & Rollback" {
        It "Aborts with GAME_STILL_RUNNING before any file write when game or CEF process stays open" {
            Reset-SessionTestEnvironment
            New-TestSyntheticSessionBox -BoxName "Acc_1" -GameVersion "intl" -RoleId "230889371" -AppToken "tok_captured_1111111111111111"
            $profileCopy = Join-Path $TestDrive "running_guard.roksession"
            $cap = Capture-AccountSessionProfile -accName "Acc_1" -ProfilePath $profileCopy -Hooks @{ CaptureDelayMs = 0 }
            $cap.Ok | Should Be $true

            # Mutate LoginData on disk so we can prove restore does not touch it when game stays open
            $ldPath = Join-Path $AccountsRoot "Acc_1\save\LoginData"
            $sentinelBytes = [System.Text.Encoding]::ASCII.GetBytes("SENTINEL_DO_NOT_OVERWRITE")
            [System.IO.File]::WriteAllBytes($ldPath, $sentinelBytes)

            $writeCount = 0
            $hooks = @{
                CloseGameAndLauncher = { param($acc) return @{ Ok = $false; Closed = $false; Error = "MASS.exe still open" } }
                IsGameClosed = { param($acc) return $false }
                WriteFileBytes = { param($p, $b) $script:TestWriteCount++; return @{ Ok = $true; Error = "" } }
            }
            $script:TestWriteCount = 0

            $restRes = Restore-AccountSessionProfile -accName "Acc_1" -ProfilePath $profileCopy -NoRelaunch -Hooks $hooks
            $restRes.Ok | Should Be $false
            $restRes.ErrorCode | Should Be "GAME_STILL_RUNNING"
            $restRes.RolledBack | Should Be $false
            if ($restRes.ContainsKey("WroteAnyFile")) { $restRes.WroteAnyFile | Should Be $false }
            $script:TestWriteCount | Should Be 0
            [System.Text.Encoding]::ASCII.GetString([System.IO.File]::ReadAllBytes($ldPath)) | Should Be "SENTINEL_DO_NOT_OVERWRITE"
        }

        It "Rejects corrupted DPAPI, unsupported FormatVersion, VERSION_MISMATCH, missing SDK, and path traversal before writing" {
            Reset-SessionTestEnvironment
            New-TestSyntheticSessionBox -BoxName "Acc_1" -GameVersion "intl" -RoleId "230889371"
            $validPath = Join-Path $TestDrive "valid_intl.roksession"
            (Capture-AccountSessionProfile -accName "Acc_1" -ProfilePath $validPath -Hooks @{ CaptureDelayMs = 0 }).Ok | Should Be $true
            $validRaw = [System.IO.File]::ReadAllText($validPath, [System.Text.Encoding]::UTF8)

            # 1. Corrupted DPAPI ciphertext
            $badCipherObj = $validRaw | ConvertFrom-Json
            $badCipherObj.ProtectedPayloadBase64 = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes("not_dpapi_ciphertext"))
            $badCipherPath = Join-Path $TestDrive "bad_cipher.roksession"
            [System.IO.File]::WriteAllText($badCipherPath, ($badCipherObj | ConvertTo-Json -Depth 6), $utf8NoBom)

            # 2. Unsupported FormatVersion
            $badVerObj = $validRaw | ConvertFrom-Json
            $badVerObj.FormatVersion = 99
            $badVerPath = Join-Path $TestDrive "bad_ver.roksession"
            [System.IO.File]::WriteAllText($badVerPath, ($badVerObj | ConvertTo-Json -Depth 6), $utf8NoBom)

            # 3. Missing SDK entry inside encrypted payload
            $decResNoSdk = Unprotect-SessionProfilePayload $validRaw
            $decResNoSdk.Ok | Should Be $true
            $noSdkPayloadHt = @{
                FormatVersion   = 1
                BoxName         = [string]$decResNoSdk.Payload.BoxName
                GameVersion     = [string]$decResNoSdk.Payload.GameVersion
                SdkAppId        = [string]$decResNoSdk.Payload.SdkAppId
                ParkEnvId       = [string]$decResNoSdk.Payload.ParkEnvId
                IsGuest         = [bool]$decResNoSdk.Payload.IsGuest
                Identity        = $decResNoSdk.Payload.Identity
                SdkEntries      = @()
                SettingsEntries = @($decResNoSdk.Payload.SettingsEntries)
                GameEntries     = @($decResNoSdk.Payload.GameEntries)
                ManagedRelPaths = @($decResNoSdk.Payload.ManagedRelPaths)
            }
            $protNoSdk = Protect-SessionProfilePayload $noSdkPayloadHt
            $protNoSdk.Ok | Should Be $true
            $noSdkEnvObj = $validRaw | ConvertFrom-Json
            $noSdkEnvObj.PayloadSha256 = $protNoSdk.PayloadSha256
            $noSdkEnvObj.ProtectedPayloadBase64 = $protNoSdk.ProtectedPayloadBase64
            $noSdkPath = Join-Path $TestDrive "no_sdk.roksession"
            [System.IO.File]::WriteAllText($noSdkPath, ($noSdkEnvObj | ConvertTo-Json -Depth 6), $utf8NoBom)

            # 4. Path traversal inside RelPath
            $travPayloadHt = @{
                FormatVersion   = 1
                BoxName         = [string]$decResNoSdk.Payload.BoxName
                GameVersion     = [string]$decResNoSdk.Payload.GameVersion
                SdkAppId        = [string]$decResNoSdk.Payload.SdkAppId
                ParkEnvId       = [string]$decResNoSdk.Payload.ParkEnvId
                IsGuest         = [bool]$decResNoSdk.Payload.IsGuest
                Identity        = $decResNoSdk.Payload.Identity
                SdkEntries      = @($decResNoSdk.Payload.SdkEntries)
                SettingsEntries = @($decResNoSdk.Payload.SettingsEntries)
                GameEntries     = @(@{
                    RelPath       = "..\..\outside_evil.txt"
                    Sha256        = [RoKSessionNative]::ComputeBytesSha256Hex([byte[]](65, 66))
                    ContentBase64 = [Convert]::ToBase64String([byte[]](65, 66))
                })
                ManagedRelPaths = @($decResNoSdk.Payload.ManagedRelPaths)
            }
            $protTrav = Protect-SessionProfilePayload $travPayloadHt
            $protTrav.Ok | Should Be $true
            $travEnvObj = $validRaw | ConvertFrom-Json
            $travEnvObj.PayloadSha256 = $protTrav.PayloadSha256
            $travEnvObj.ProtectedPayloadBase64 = $protTrav.ProtectedPayloadBase64
            $travPath = Join-Path $TestDrive "trav.roksession"
            [System.IO.File]::WriteAllText($travPath, ($travEnvObj | ConvertTo-Json -Depth 6), $utf8NoBom)

            $script:PreWriteRejectCount = 0
            $hooks = @{
                CloseGameAndLauncher = { param($acc) return @{ Ok = $true; Closed = $true; Error = "" } }
                IsGameClosed = { param($acc) return $true }
                WriteFileBytes = { param($p, $b) $script:PreWriteRejectCount++; return @{ Ok = $true; Error = "" } }
            }

            foreach ($badP in @($badCipherPath, $badVerPath, $noSdkPath, $travPath)) {
                $rBad = Restore-AccountSessionProfile -accName "Acc_1" -ProfilePath $badP -NoRelaunch -Hooks $hooks
                $rBad.Ok | Should Be $false
                $rBad.ErrorCode | Should Not BeNullOrEmpty
                if ($rBad.ContainsKey("WroteAnyFile")) { $rBad.WroteAnyFile | Should Be $false }
            }

            # 5. Cross-version VERSION_MISMATCH: VN box restoring INTL profile
            New-TestSyntheticSessionBox -BoxName "Acc_2" -GameVersion "vn" -RoleId "444555666" -AppUid "777888999"
            $rMismatch = Restore-AccountSessionProfile -accName "Acc_2" -ProfilePath $validPath -NoRelaunch -Hooks $hooks
            $rMismatch.Ok | Should Be $false
            $rMismatch.ErrorCode | Should Be "VERSION_MISMATCH"
            if ($rMismatch.ContainsKey("WroteAnyFile")) { $rMismatch.WroteAnyFile | Should Be $false }

            $script:PreWriteRejectCount | Should Be 0
        }

        It "Applies SdkEntries then SettingsEntries then GameEntries atomically and deletes only allowlisted absent files" {
            Reset-SessionTestEnvironment
            New-TestSyntheticSessionBox -BoxName "Acc_1" -GameVersion "intl" -RoleId "230889371" -AppToken "tok_order_test_1234567890abcdef"
            $profPath = Join-Path $TestDrive "apply_order.roksession"
            (Capture-AccountSessionProfile -accName "Acc_1" -ProfilePath $profPath -Hooks @{ CaptureDelayMs = 0 }).Ok | Should Be $true

            $acc1Dir = Join-Path $AccountsRoot "Acc_1"
            $saveDir = Join-Path $acc1Dir "save"

            # Add an allowlisted file NOT in snapshot (must be deleted) and a second player setting absent from snapshot
            $extraAllowlisted = Join-Path $saveDir "GameSetting_player_999999999"
            [System.IO.File]::WriteAllText($extraAllowlisted, "old_other_player", $utf8NoBom)
            $extraSwitchFile = Join-Path $saveDir "SwitchCharacter"
            [System.IO.File]::WriteAllText($extraSwitchFile, "stale_switch", $utf8NoBom)

            # Mark target LoginData ReadOnly to verify atomic overwrite handles ReadOnly
            [System.IO.File]::SetAttributes((Join-Path $saveDir "LoginData"), [System.IO.FileAttributes]::ReadOnly)

            $script:ApplyWriteSeq = New-Object System.Collections.ArrayList
            $hooks = @{
                CloseGameAndLauncher = { param($acc) return @{ Ok = $true; Closed = $true; Error = "" } }
                IsGameClosed = { param($acc) return $true }
                WriteFileBytes = {
                    param($p, $b)
                    [void]$script:ApplyWriteSeq.Add($p)
                    $err = ""
                    $ok = [RoKSessionNative]::WriteFileAtomicAndVerify($p, $b, [ref]$err)
                    return @{ Ok = $ok; Error = $err }
                }
            }

            $res = Restore-AccountSessionProfile -accName "Acc_1" -ProfilePath $profPath -NoRelaunch -SkipCharacterVerify -Hooks $hooks
            $res.Ok | Should Be $true
            $res.ApplyMilestoneCompleted | Should Be $true

            # Verify strict ordering: all SDK writes precede Settings writes, which precede Game writes
            $lastSdkIdx = -1
            $firstSetIdx = 999999
            $lastSetIdx = -1
            $firstGameIdx = 999999
            for ($idx = 0; $idx -lt $script:ApplyWriteSeq.Count; $idx++) {
                $wp = [string]$script:ApplyWriteSeq[$idx]
                if ($wp -match '(\.limpc|save\\limpc)') {
                    if ($idx -gt $lastSdkIdx) { $lastSdkIdx = $idx }
                } elseif ($wp -match '(GameSetting_|IsGraphicSettingV2|musicvolume|firstsavelanguage|Setting_FastFight|SETTING_GoToRecord|PCShortCut)') {
                    if ($idx -lt $firstSetIdx) { $firstSetIdx = $idx }
                    if ($idx -gt $lastSetIdx) { $lastSetIdx = $idx }
                } elseif ($wp -match 'save\\(LoginData|LoginDataV2|playAppUid|PRE_USER_REGION_AND_SERVER|active_role\.txt|SwitchCharacter|target_role_sdk_ack\.txt)$') {
                    if ($idx -lt $firstGameIdx) { $firstGameIdx = $idx }
                }
            }
            $lastSdkIdx | Should Not Be -1
            $firstSetIdx | Should BeGreaterThan $lastSdkIdx
            $firstGameIdx | Should BeGreaterThan $lastSetIdx

            # Allowlisted absent files deleted
            (Test-Path -LiteralPath $extraAllowlisted) | Should Be $false
            (Test-Path -LiteralPath $extraSwitchFile) | Should Be $false

            # Protected files MUST remain untouched
            (Test-Path -LiteralPath $profPath) | Should Be $true
            (Test-Path -LiteralPath (Join-Path $saveDir "install.json")) | Should Be $true
            (Test-Path -LiteralPath (Join-Path $saveDir "gid.txt")) | Should Be $true
            (Test-Path -LiteralPath (Join-Path $saveDir "IDFASave")) | Should Be $true
            (Test-Path -LiteralPath (Join-Path $saveDir "win_size_lock.txt")) | Should Be $true
            (Test-Path -LiteralPath (Join-Path $saveDir "fps_cap.txt")) | Should Be $true
            (Test-Path -LiteralPath (Join-Path $saveDir "autofarm.on")) | Should Be $true
            (Test-Path -LiteralPath (Join-Path $saveDir "log.txt")) | Should Be $true
        }

        It "Checks IsGameClosed on mid-apply write failure and rolls back prior state from SessionRamBackup" {
            Reset-SessionTestEnvironment
            New-TestSyntheticSessionBox -BoxName "Acc_1" -GameVersion "intl" -RoleId "230889371" -AppToken "tok_snap_original_11111111"
            $profPath = Join-Path $TestDrive "rollback_src.roksession"
            (Capture-AccountSessionProfile -accName "Acc_1" -ProfilePath $profPath -Hooks @{ CaptureDelayMs = 0 }).Ok | Should Be $true

            # Mutate on-disk state BEFORE restore so we can verify rollback restores these exact pre-restore disk bytes
            $ldPath = Join-Path $AccountsRoot "Acc_1\save\LoginData"
            $devSetPath = Join-Path $AccountsRoot "Acc_1\save\GameSetting_device"
            $preRestoreLd = [System.Text.Encoding]::ASCII.GetBytes("PRE_RESTORE_LOGINDATA_BYTES")
            [System.IO.File]::WriteAllBytes($ldPath, $preRestoreLd)
            [System.IO.File]::WriteAllText($devSetPath, "PRE_RESTORE_DEVICE_SETTING", $utf8NoBom)

            $script:ClosedChecks = 0
            $script:FailWriteCalls = 0
            $hooks = @{
                CloseGameAndLauncher = { param($acc) return @{ Ok = $true; Closed = $true; Error = "" } }
                IsGameClosed = {
                    param($acc)
                    $script:ClosedChecks++
                    return $true
                }
                WriteFileBytes = {
                    param($p, $b)
                    $script:FailWriteCalls++
                    if ($p -like "*\save\LoginData") {
                        return @{ Ok = $false; Error = "Injected disk I/O failure on LoginData" }
                    }
                    $err = ""
                    $ok = [RoKSessionNative]::WriteFileAtomicAndVerify($p, $b, [ref]$err)
                    return @{ Ok = $ok; Error = $err }
                }
            }

            Mock Clear-AccountLoginSession {}
            Mock Clear-BoxActiveSdkForRelogin {}

            $res = Restore-AccountSessionProfile -accName "Acc_1" -ProfilePath $profPath -NoRelaunch -Hooks $hooks
            $res.Ok | Should Be $false
            $res.RolledBack | Should Be $true
            $res.RollbackStatus | Should Be "ROLLED_BACK_OK"
            $script:ClosedChecks | Should BeGreaterThan 1

            # Verify pre-restore disk state was accurately restored
            [System.Text.Encoding]::ASCII.GetString([System.IO.File]::ReadAllBytes($ldPath)) | Should Be "PRE_RESTORE_LOGINDATA_BYTES"
            [System.IO.File]::ReadAllText($devSetPath, [System.Text.Encoding]::UTF8) | Should Be "PRE_RESTORE_DEVICE_SETTING"

            # Session-cleanup helpers must remain strictly separate and uncalled
            Assert-MockCalled Clear-AccountLoginSession -Times 0
            Assert-MockCalled Clear-BoxActiveSdkForRelogin -Times 0
        }

        It "Returns honest NO_RAM_BACKUP, ROLLBACK_FAILED, and GAME_RUNNING_ROLLBACK_ABORTED warnings" {
            Reset-SessionTestEnvironment
            New-TestSyntheticSessionBox -BoxName "Acc_1" -GameVersion "intl" -RoleId "230889371"
            $profPath = Join-Path $TestDrive "rollback_warn.roksession"
            (Capture-AccountSessionProfile -accName "Acc_1" -ProfilePath $profPath -Hooks @{ CaptureDelayMs = 0 }).Ok | Should Be $true

            # Case 1: Missing RAM backup
            $hooksNoRam = @{
                CloseGameAndLauncher = { param($acc) return @{ Ok = $true; Closed = $true; Error = "" } }
                IsGameClosed = { param($acc) return $true }
                CreateRamBackup = { param($acc, $rels) return @{ Available = $false; BoxName = $acc; Error = "Simulated OOM" } }
                WriteFileBytes = { param($p, $b) return @{ Ok = $false; Error = "Injected write error" } }
            }
            $rNoRam = Restore-AccountSessionProfile -accName "Acc_1" -ProfilePath $profPath -NoRelaunch -Hooks $hooksNoRam
            $rNoRam.Ok | Should Be $false
            $rNoRam.RolledBack | Should Be $false
            $rNoRam.RollbackStatus | Should Be "NO_RAM_BACKUP"
            $rNoRam.RollbackWarning | Should Not BeNullOrEmpty

            # Case 2: Rollback fails
            $hooksRbFail = @{
                CloseGameAndLauncher = { param($acc) return @{ Ok = $true; Closed = $true; Error = "" } }
                IsGameClosed = { param($acc) return $true }
                CreateRamBackup = { param($acc, $rels) return @{ Available = $true; BoxName = $acc; ExistingFiles = @{}; AbsentRelPaths = @() } }
                WriteFileBytes = { param($p, $b) return @{ Ok = $false; Error = "Injected write error" } }
                RollbackFromRamBackup = { param($acc, $bak) return @{ Ok = $false; RestoredCount = 0; DeletedCount = 0; Error = "Disk locked" } }
            }
            $rRbFail = Restore-AccountSessionProfile -accName "Acc_1" -ProfilePath $profPath -NoRelaunch -Hooks $hooksRbFail
            $rRbFail.Ok | Should Be $false
            $rRbFail.RolledBack | Should Be $false
            $rRbFail.RollbackStatus | Should Be "ROLLBACK_FAILED"
            $rRbFail.RollbackWarning | Should Not BeNullOrEmpty

            # Case 3: Game opens right before rollback -> GAME_RUNNING_ROLLBACK_ABORTED
            $script:ClosedFlip = 0
            $hooksOpenDuringRb = @{
                CloseGameAndLauncher = { param($acc) return @{ Ok = $true; Closed = $true; Error = "" } }
                IsGameClosed = {
                    param($acc)
                    $script:ClosedFlip++
                    return ($script:ClosedFlip -eq 1)
                }
                CreateRamBackup = { param($acc, $rels) return @{ Available = $true; BoxName = $acc; ExistingFiles = @{}; AbsentRelPaths = @() } }
                WriteFileBytes = { param($p, $b) return @{ Ok = $false; Error = "Injected write error" } }
            }
            $rOpenRb = Restore-AccountSessionProfile -accName "Acc_1" -ProfilePath $profPath -NoRelaunch -Hooks $hooksOpenDuringRb
            $rOpenRb.Ok | Should Be $false
            $rOpenRb.RolledBack | Should Be $false
            $rOpenRb.RollbackStatus | Should Be "GAME_RUNNING_ROLLBACK_ABORTED"
        }
    }

    Describe "R3: Relaunch, Guest Handling, Separate Character Milestone & No Auto-Logout" {
        It "Executes LaunchGame, HandleGuestLogin (when IsGuest=true), and VerifyOrSwitchCharacter strictly after ApplyMilestoneCompleted" {
            Reset-SessionTestEnvironment
            New-TestSyntheticSessionBox -BoxName "Acc_1" -GameVersion "intl" -RoleId "230889371" -ServerId "2141" -IsGuest $true
            $guestProf = Join-Path $TestDrive "guest_session.roksession"
            $capG = Capture-AccountSessionProfile -accName "Acc_1" -ProfilePath $guestProf -Hooks @{ CaptureDelayMs = 0 }
            $capG.Ok | Should Be $true
            $capG.IsGuest | Should Be $true

            # Simulate current active role is different from target role 230889371 before restore
            [System.IO.File]::WriteAllText((Join-Path $AccountsRoot "Acc_1\save\active_role.txt"), "111222333|259396088|2141", $utf8NoBom)

            $script:MilestoneOrder = New-Object System.Collections.ArrayList
            $script:GuestHookCalled = $false
            $script:LaunchIsGuestArg = $null
            $script:CharTargetObserved = ""

            Mock Clear-BoxActiveSdkForRelogin {}
            Mock Clear-AccountLoginSession {}
            Mock Reset-BoxToFreshGuestIdentity {}

            $hooks = @{
                CloseGameAndLauncher = { param($acc) return @{ Ok = $true; Closed = $true; Error = "" } }
                IsGameClosed = { param($acc) return $true }
                LaunchGame = {
                    param($acc, $isGuest)
                    [void]$script:MilestoneOrder.Add("LAUNCH")
                    $script:LaunchIsGuestArg = [bool]$isGuest
                    return @{ Ok = $true; Error = "" }
                }
                HandleGuestLogin = {
                    param($acc, $profileMeta)
                    [void]$script:MilestoneOrder.Add("GUEST")
                    $script:GuestHookCalled = $true
                    return @{ Ok = $true; Handled = $true; Error = "" }
                }
                VerifyOrSwitchCharacter = {
                    param($acc, $targetRoleId, $targetServerId)
                    [void]$script:MilestoneOrder.Add("CHAR_VERIFY")
                    $script:CharTargetObserved = $targetRoleId
                    # On-disk LoginData & active_role from Apply must already exist on disk before character verification runs
                    $ldExists = Test-Path -LiteralPath (Join-Path $AccountsRoot "$acc\save\LoginData")
                    if (-not $ldExists) {
                        return @{ Ok = $false; Verified = $false; ActiveRoleId = ""; Switched = $false; Error = "LoginData missing" }
                    }
                    return @{ Ok = $true; Verified = $true; ActiveRoleId = $targetRoleId; Switched = $true; Error = "" }
                }
            }

            $res = Restore-AccountSessionProfile -accName "Acc_1" -ProfilePath $guestProf -Hooks $hooks
            $res.Ok | Should Be $true
            $res.ApplyMilestoneCompleted | Should Be $true
            $res.Relaunched | Should Be $true
            $res.GuestHandled | Should Be $true
            $res.CharacterMilestoneCompleted | Should Be $true
            $res.TargetRoleId | Should Be "230889371"
            $res.ActiveRoleId | Should Be "230889371"

            $script:LaunchIsGuestArg | Should Be $true
            $script:GuestHookCalled | Should Be $true
            $script:CharTargetObserved | Should Be "230889371"

            ($script:MilestoneOrder -join "->") | Should Be "LAUNCH->GUEST->CHAR_VERIFY"

            Assert-MockCalled Clear-BoxActiveSdkForRelogin -Times 0
            Assert-MockCalled Clear-AccountLoginSession -Times 0
            Assert-MockCalled Reset-BoxToFreshGuestIdentity -Times 0
        }

        It "Writes target_role.txt with SESSION_RESTORE in Confirm-RestoredTargetCharacter without auto-logout" {
            Reset-SessionTestEnvironment
            New-TestSyntheticSessionBox -BoxName "Acc_1" -GameVersion "intl" -RoleId "230889371" -ServerId "2141"
            [System.IO.File]::WriteAllText((Join-Path $AccountsRoot "Acc_1\save\active_role.txt"), "111222333|259396088|2141", $utf8NoBom)

            Mock Clear-BoxActiveSdkForRelogin {}
            Mock Clear-AccountLoginSession {}
            Mock Reset-BoxToFreshGuestIdentity {}

            $charRes = Confirm-RestoredTargetCharacter -accName "Acc_1" -targetRoleId "230889371" -targetServerId "2141" -Hooks $null
            $charRes.Ok | Should Be $true

            $trFile = Join-Path $AccountsRoot "Acc_1\save\target_role.txt"
            (Test-Path -LiteralPath $trFile) | Should Be $true
            $trContent = [System.IO.File]::ReadAllText($trFile, $utf8NoBom)
            $trContent | Should Match '230889371'
            $trContent | Should Match 'SESSION_RESTORE'

            Assert-MockCalled Clear-BoxActiveSdkForRelogin -Times 0
            Assert-MockCalled Clear-AccountLoginSession -Times 0
            Assert-MockCalled Reset-BoxToFreshGuestIdentity -Times 0
        }

        It "Keeps Launch-AccountBox -RestoreSafeMode and Invoke-AutoAcceptSdkEulaForBox (GUEST, EXISTING & stale-cache mismatch) free of auto-logout, token reset, or credential refill" {
            Reset-SessionTestEnvironment
            New-TestSyntheticSessionBox -BoxName "Acc_1" -GameVersion "intl" -RoleId "230889371" -IsGuest $true -AppToken "tok_keep_alive_guest_123456789"
            $acifPath = Join-Path $AccountsRoot "Acc_1\Profile\.limpc\2104267\prod\acif.dat"
            $acifHashBefore = (Get-FileHash -LiteralPath $acifPath -Algorithm SHA256).Hash

            Mock Clear-BoxActiveSdkForRelogin {}
            Mock Clear-AccountLoginSession {}
            Mock Reset-BoxToFreshGuestIdentity {}
            Mock Send-CredentialsToGame {}
            Mock Repair-AccountJunctions { return $true }
            Mock Sync-PendingLsDatPatch { return $false }
            Mock Ensure-SandboxieBox { return $true }
            Mock Reload-SandboxieConfiguration {}
            Mock Update-AccountLauncherBat {}
            Mock Find-SandboxieStart { return $null }
            Mock Start-Process { return $null }
            Mock Get-RunningAccountProcesses { return @{} }

            $launchRes = Launch-AccountBox -accName "Acc_1" -NoClipboardCopy $true -RestoreSafeMode $true
            $launchRes.Ok | Should Be $true
            ((Get-FileHash -LiteralPath $acifPath -Algorithm SHA256).Hash) | Should Be $acifHashBefore

            # Exercise Invoke-AutoAcceptSdkEulaForBox on restored GUEST session with live main-page SDK state
            Mock Get-RunningAccountProcesses { return @{ "Acc_1" = @{ PID = 12345; Handle = [IntPtr]::new(12345) } } }
            Mock Get-BoxCurrentLimpcState {
                return @{
                    Page                    = "main"
                    MainReady               = $true
                    HasLiveWindow           = $true
                    HasCaptcha              = $false
                    AuthErrorCode           = ""
                    AuthErrorMsg            = ""
                    NeedsManualAuth         = $false
                    ManualAuthKind          = ""
                    LoginSucceeded          = $false
                    LoginAttemptedInSession = $false
                    LastLoginSubmitAgeSec   = $null
                    LoginInitStamp          = "st_guest_1"
                    CefHwnd                 = [IntPtr]::Zero
                }
            }
            Invoke-AutoAcceptSdkEulaForBox "Acc_1"

            Assert-MockCalled Send-CredentialsToGame -Times 0
            Assert-MockCalled Clear-BoxActiveSdkForRelogin -Times 0
            Assert-MockCalled Clear-AccountLoginSession -Times 0
            Assert-MockCalled Reset-BoxToFreshGuestIdentity -Times 0
            ((Get-FileHash -LiteralPath $acifPath -Algorithm SHA256).Hash) | Should Be $acifHashBefore

            # Exercise Invoke-AutoAcceptSdkEulaForBox on restored EXISTING session
            Reset-SessionTestEnvironment
            New-TestSyntheticSessionBox -BoxName "Acc_1" -GameVersion "intl" -RoleId "230889371" -IsGuest $false -Username "existing.user@example.com" -AppToken "tok_keep_alive_existing_123456"
            $capEx = Capture-AccountSessionProfile -accName "Acc_1" -Hooks @{ CaptureDelayMs = 0 }
            $capEx.Ok | Should Be $true
            $acifHashEx = (Get-FileHash -LiteralPath $acifPath -Algorithm SHA256).Hash

            Invoke-AutoAcceptSdkEulaForBox "Acc_1"
            Assert-MockCalled Send-CredentialsToGame -Times 0
            Assert-MockCalled Clear-BoxActiveSdkForRelogin -Times 0
            Assert-MockCalled Clear-AccountLoginSession -Times 0
            Assert-MockCalled Reset-BoxToFreshGuestIdentity -Times 0
            ((Get-FileHash -LiteralPath $acifPath -Algorithm SHA256).Hash) | Should Be $acifHashEx

            # Regression (Challenger Shard 2): stale BoxReportCache (HasLoginToken=$false, HasSessionProfile=$false)
            # AND mismatched Username vs BoundUsername must STILL protect restored EXISTING session from credential refill
            $metaStale = Get-AccountMeta
            $entryStale = Ensure-AccountMetaEntry $metaStale "Acc_1"
            $entryStale.Username = "aliased.new@example.com"
            $entryStale.BoundUsername = "existing.user@example.com"
            $entryStale.LoginStatus = "LOGGED_IN"
            $metaStale["Acc_1"] = $entryStale
            Save-AccountMeta $metaStale

            if ($script:BoxReportCache) {
                $script:BoxReportCache["Acc_1"] = @{
                    CheckedAt = [DateTime]::UtcNow
                    Report    = @{
                        HasLoginToken     = $false
                        HasSessionProfile = $false
                        Characters        = @()
                    }
                }
            }
            if ($script:AutoLoginFillState) { $script:AutoLoginFillState.Clear() }
            $script:LastAnyBoxAutoLoginUtc = [DateTime]::MinValue

            Invoke-AutoAcceptSdkEulaForBox "Acc_1"
            Assert-MockCalled Send-CredentialsToGame -Times 0
            Assert-MockCalled Clear-BoxActiveSdkForRelogin -Times 0
            Assert-MockCalled Clear-AccountLoginSession -Times 0
            Assert-MockCalled Reset-BoxToFreshGuestIdentity -Times 0
            ((Get-FileHash -LiteralPath $acifPath -Algorithm SHA256).Hash) | Should Be $acifHashEx
        }
    }

    Describe "R4: Zigp Integration, Metadata Persistence, UI Audit & 7-Bit ASCII/AST" {
        It "Round-trips SessionProfile* fields via Save-AccountMeta/SerializeMetaDictJson and preserves them in CreateBatchWork UPDATE" {
            Reset-SessionTestEnvironment
            New-TestSyntheticSessionBox -BoxName "Acc_1" -GameVersion "intl" -RoleId "230889371" -ServerId "2141" -GovernorName "GovAlpha"
            $cap = Capture-AccountSessionProfile -accName "Acc_1" -Hooks @{ CaptureDelayMs = 0 }
            $cap.Ok | Should Be $true

            # Force cache reload from disk to test SerializeMetaDictJson round-trip
            $script:AccountMetaCache = $null
            $script:AccountMetaJsonLast = ""
            $metaReloaded = Get-AccountMeta
            $metaReloaded["Acc_1"].SessionProfilePath | Should Be $cap.ProfilePath
            $metaReloaded["Acc_1"].SessionProfileRoleId | Should Be "230889371"
            $metaReloaded["Acc_1"].SessionProfileKingdom | Should Be "#3141"
            $metaReloaded["Acc_1"].SessionProfileGovernorName | Should Be "GovAlpha"
            $metaReloaded["Acc_1"].SessionProfileAppUid | Should Be "259396088"
            $metaReloaded["Acc_1"].SessionProfileCapturedUtc | Should Not BeNullOrEmpty

            # Invoke CreateBatchWork UPDATE on existing Acc_1 and verify SessionProfile* fields are preserved
            $updRes = Import-BulkAccountsAndCreateBoxes -RawText "session.user@example.com|UpdatedPass99|UpdatedNote" -DuplicatePolicy "UPDATE" -AutoAssignProxy $false -GameVersion "intl"
            (@($updRes.UpdatedBoxes) -contains "Acc_1") | Should Be $true

            $script:AccountMetaCache = $null
            $metaAfterBulk = Get-AccountMeta
            $metaAfterBulk["Acc_1"].SessionProfilePath | Should Be $cap.ProfilePath
            $metaAfterBulk["Acc_1"].SessionProfileRoleId | Should Be "230889371"
            $metaAfterBulk["Acc_1"].SessionProfileKingdom | Should Be "#3141"
            $metaAfterBulk["Acc_1"].SessionProfileGovernorName | Should Be "GovAlpha"
            $metaAfterBulk["Acc_1"].SessionProfileAppUid | Should Be "259396088"
        }

        It "Directly invokes RoKBulkEngineNative.SerializeMetaDictJson (with escaping), CreateBatchWork, and CreateRawImportWork preserving SessionProfile*" {
            Reset-SessionTestEnvironment
            New-TestSyntheticSessionBox -BoxName "Acc_1" -GameVersion "intl" -RoleId "230889371" -ServerId "2141" -GovernorName "GovAlpha"

            $specialPath = 'C:\Boxes\Acc_1\"quoted"\profile_230889371.roksession'
            $specialGov  = 'Gov\"Alpha\\Beta'
            $dictType = 'System.Collections.Generic.Dictionary[string,hashtable]' -as [type]
            $dict = New-Object $dictType ([System.StringComparer]::OrdinalIgnoreCase)
            $dict["Acc_1"] = @{
                Label                      = "EscapedBox"
                Username                   = "native.bulk@example.com"
                Password                   = "Pass123"
                BoundUsername              = "native.bulk@example.com"
                Phone                      = ""
                PhoneVerified              = $false
                LastOtp                    = ""
                Proxy                      = ""
                Idfa                       = "idfa-native-1"
                Gid                        = "gid-native-1"
                InstallId                  = "inst-native-1"
                SelectedRoleId             = "230889371"
                SelectedServerId           = "2141"
                OnboardingMode             = "EXISTING"
                StarterCivId               = 0
                TargetKingdom              = ""
                TargetZone                 = 0
                GameVersion                = "intl"
                LoginStatus                = "LOGGED_IN"
                LoginStatusReason          = ""
                LastLoginUtc               = ""
                NoRun                      = $false
                TasksPaused                = $false
                SecondPasswordSet          = $false
                SessionProfilePath         = $specialPath
                SessionProfileRoleId       = "230889371"
                SessionProfileKingdom      = "#3141"
                SessionProfileGovernorName = $specialGov
                SessionProfileAppUid       = "259396088"
                SessionProfileCapturedUtc  = "2026-12-16T01:00:00.0000000Z"
            }

            $serFlags = [System.Reflection.BindingFlags]::Public -bor [System.Reflection.BindingFlags]::NonPublic -bor [System.Reflection.BindingFlags]::Static
            $serMethod = [RoKBulkEngineNative].GetMethod("SerializeMetaDictJson", $serFlags)
            $serMethod | Should Not Be $null
            $jsonOut = [string]$serMethod.Invoke($null, [object[]]@($dict.PSObject.BaseObject))
            $parsedJson = $jsonOut | ConvertFrom-Json
            $parsedJson.Acc_1.SessionProfilePath | Should Be $specialPath
            $parsedJson.Acc_1.SessionProfileRoleId | Should Be "230889371"
            $parsedJson.Acc_1.SessionProfileKingdom | Should Be "#3141"
            $parsedJson.Acc_1.SessionProfileGovernorName | Should Be $specialGov
            $parsedJson.Acc_1.SessionProfileAppUid | Should Be "259396088"
            $parsedJson.Acc_1.SessionProfileCapturedUtc | Should Be "2026-12-16T01:00:00.0000000Z"

            # Direct CreateBatchWork UPDATE preservation test
            $initMap = @{ "Acc_1" = $dict["Acc_1"] }
            $item = New-Object RoKBulkEngineNative+BulkBoxPlanItem
            $item.BoxName = "Acc_1"
            $item.AccDir = (Join-Path $AccountsRoot "Acc_1")
            $item.TargetGameDir = $fakeGameIntlDir
            $item.MasterBinDir = ""
            $item.LaunchToken = ""
            $item.GameVersion = "intl"
            $item.Username = "native.bulk@example.com"
            $item.Password = "NewPassBatch1"
            $item.BoundUsername = "native.bulk@example.com"
            $item.Label = "BatchUpdated"
            $item.OnboardingMode = "EXISTING"
            $item.Proxy = ""
            $item.BindIp = ""
            $item.LoginStatus = "LOGGED_IN"
            $item.WinW = 800; $item.WinH = 450; $item.TargetFps = 30
            $item.IsUpdate = $true
            $item.ExistingIdfa = "idfa-native-1"
            $item.ExistingGid = "gid-native-1"
            $item.ExistingInstallId = "inst-native-1"
            $item.LineNumber = 1

            $bc = New-Object RoKBulkEngineNative+BulkBatchContext
            $bc.AccountsRoot = $AccountsRoot
            $bc.ConfigRoot = $ConfigRoot
            $bc.MetaFile = $MetaFile
            $bc.SandboxieIniPath = $script:SandboxieIniPath
            $bc.IsTestMode = $true
            $bc.ChunkSize = 5
            $bc.CheckpointInterval = 5
            $bc.InitialMetaMap = $initMap
            $bc.Items = [RoKBulkEngineNative+BulkBoxPlanItem[]]@($item)

            $bcWork = [RoKBulkEngineNative]::CreateBatchWork($bc)
            $bcRes = $bcWork.Invoke([System.Threading.CancellationToken]::None)
            (@($bcRes["UpdatedBoxes"]) -contains "Acc_1") | Should Be $true

            $diskAfterBatch = ([System.IO.File]::ReadAllText($MetaFile, [System.Text.Encoding]::UTF8)) | ConvertFrom-Json
            $diskAfterBatch.Acc_1.SessionProfilePath | Should Be $specialPath
            $diskAfterBatch.Acc_1.SessionProfileRoleId | Should Be "230889371"
            $diskAfterBatch.Acc_1.SessionProfileKingdom | Should Be "#3141"
            $diskAfterBatch.Acc_1.SessionProfileGovernorName | Should Be $specialGov
            $diskAfterBatch.Acc_1.SessionProfileAppUid | Should Be "259396088"
            $diskAfterBatch.Acc_1.SessionProfileCapturedUtc | Should Be "2026-12-16T01:00:00.0000000Z"

            # Direct CreateRawImportWork UPDATE preservation test
            $rc = New-Object RoKBulkEngineNative+BulkRawImportContext
            $rc.RawText = "native.bulk@example.com|RawImportUpdatedPass|RawNote"
            $rc.DuplicatePolicy = "UPDATE"
            $rc.DefaultLabel = "RawDefault"
            $rc.AutoAssignProxy = $false
            $rc.ExplicitVer = "intl"
            $rc.CreateVer = "intl"
            $rc.TargetGameDir = $fakeGameIntlDir
            $rc.ExplicitTargetGameDir = $fakeGameIntlDir
            $rc.WinW = 800; $rc.WinH = 450; $rc.TargetFps = 30
            $rc.AccountsRoot = $AccountsRoot
            $rc.ConfigRoot = $ConfigRoot
            $rc.MetaFile = $MetaFile
            $rc.SandboxieIniPath = $script:SandboxieIniPath
            $rc.IsTestMode = $true
            $rc.ChunkSize = 5
            $rc.CheckpointInterval = 5

            $rcWork = [RoKBulkEngineNative]::CreateRawImportWork($rc)
            $rcRes = $rcWork.Invoke([System.Threading.CancellationToken]::None)
            (@($rcRes["UpdatedBoxes"]) -contains "Acc_1") | Should Be $true

            $diskAfterRaw = ([System.IO.File]::ReadAllText($MetaFile, [System.Text.Encoding]::UTF8)) | ConvertFrom-Json
            $diskAfterRaw.Acc_1.Password | Should Be "RawImportUpdatedPass"
            $diskAfterRaw.Acc_1.SessionProfilePath | Should Be $specialPath
            $diskAfterRaw.Acc_1.SessionProfileRoleId | Should Be "230889371"
            $diskAfterRaw.Acc_1.SessionProfileKingdom | Should Be "#3141"
            $diskAfterRaw.Acc_1.SessionProfileGovernorName | Should Be $specialGov
            $diskAfterRaw.Acc_1.SessionProfileAppUid | Should Be "259396088"
            $diskAfterRaw.Acc_1.SessionProfileCapturedUtc | Should Be "2026-12-16T01:00:00.0000000Z"
        }

        It "Exposes HasSessionProfile / SessionProfileInfo in Get-RealBoxSaveReport and HasLoginToken after restore" {
            Reset-SessionTestEnvironment
            New-TestSyntheticSessionBox -BoxName "Acc_1" -GameVersion "intl" -RoleId "230889371" -ServerId "2141" -GovernorName "GovAlpha"
            $cap = Capture-AccountSessionProfile -accName "Acc_1" -Hooks @{ CaptureDelayMs = 0 }
            $cap.Ok | Should Be $true

            $rep = Get-RealBoxSaveReport "Acc_1" (Join-Path $AccountsRoot "Acc_1") $true
            $rep.HasLoginToken | Should Be $true
            $rep.HasSessionProfile | Should Be $true
            $rep.SessionProfileInfo | Should Not Be $null
            $rep.SessionProfileInfo.RoleId | Should Be "230889371"
        }

        It "Passes Show-EditAccountDialog bounds/overlap audit and preserves 24-item ctxMenu while adding session items to ctxCharMenu" {
            Reset-SessionTestEnvironment
            New-TestSyntheticSessionBox -BoxName "Acc_1" -GameVersion "intl" -RoleId "230889371" -ServerId "2141" -GovernorName "GovAlpha"
            [void](Capture-AccountSessionProfile -accName "Acc_1" -Hooks @{ CaptureDelayMs = 0 })

            Mock Get-RunningAccountProcesses { return @{} }

            # 1. Show-EditAccountDialog layout audit and new session controls
            $ed = Show-EditAccountDialog "Acc_1" -TestNoShow
            try {
                $ed | Should Not Be $null
                Assert-SessionTestDialogAudit $ed.Dialog "Show-EditAccountDialog"
                $ed.Controls.SessionInfoLabel | Should Not Be $null
                $ed.Controls.CaptureSessionBtn | Should Not Be $null
                $ed.Controls.RestoreSessionBtn | Should Not Be $null
            } finally {
                if ($ed -and $ed.Dialog) { $ed.Dialog.Dispose() }
            }

            # 2. $ctxMenu invariant (must remain exactly 24 items)
            $ctxMenu | Should Not Be $null
            $ctxMenu.Items.Count | Should Be 24

            # 3. $ctxCharMenu exposes session capture & restore items enabled for selected box
            $ctxCharMenu | Should Not Be $null
            $miCharCaptureSession | Should Not Be $null
            $miCharRestoreSession | Should Not Be $null
            (@($ctxCharMenu.Items) -contains $miCharCaptureSession) | Should Be $true
            (@($ctxCharMenu.Items) -contains $miCharRestoreSession) | Should Be $true
        }

        It "Syncs Show-EditAccountDialog State.Mode, UserText, IdfaText, and formatted SessionInfoLabel after Restore, and re-enables buttons on error" {
            Reset-SessionTestEnvironment
            New-TestSyntheticSessionBox -BoxName "Acc_1" -GameVersion "intl" -RoleId "230889371" -ServerId "2141" -GovernorName "GovAlpha" -IsGuest $true
            $capUi = Capture-AccountSessionProfile -accName "Acc_1" -Hooks @{ CaptureDelayMs = 0 }
            $capUi.Ok | Should Be $true

            # Seed dialog opening state as GUEST with old IDFA while keeping SessionProfilePath pointing to captured profile
            $mUi0 = Get-AccountMeta
            $eUi0 = Ensure-AccountMetaEntry $mUi0 "Acc_1"
            $eUi0.OnboardingMode = "GUEST"
            $eUi0.Username = ""
            $eUi0.BoundUsername = ""
            $eUi0.Idfa = "old-idfa-000"
            $eUi0.SessionProfilePath = $capUi.ProfilePath
            $mUi0["Acc_1"] = $eUi0
            Save-AccountMeta $mUi0

            Mock Get-RunningAccountProcesses { return @{} }

            $edUi = Show-EditAccountDialog "Acc_1" -TestNoShow
            try {
                $edUi | Should Not Be $null
                $edUi.State.Mode | Should Be "GUEST"
                $edUi.Controls.IdfaText.Text | Should Be "idfa-acc_1"

                # 1. Mock Restore-AccountSessionProfile to update meta to EXISTING with restored user/IDFA and return Message = "OK"
                $script:RestoredUiProfilePath = $capUi.ProfilePath
                Mock Restore-AccountSessionProfile {
                    param($accName, $ProfilePath)
                    $mUpd = Get-AccountMeta
                    $eUpd = Ensure-AccountMetaEntry $mUpd $accName
                    $eUpd.OnboardingMode = "EXISTING"
                    $eUpd.Username = "restored.user@example.com"
                    $eUpd.BoundUsername = "restored.user@example.com"
                    $eUpd.Idfa = "new-idfa-999"
                    $eUpd.LoginStatus = "LOGGED_IN"
                    $eUpd.SessionProfilePath = $script:RestoredUiProfilePath
                    $eUpd.SessionProfileRoleId = "230889371"
                    $eUpd.SessionProfileKingdom = "#3141"
                    $eUpd.SessionProfileGovernorName = "GovAlpha"
                    $mUpd[$accName] = $eUpd
                    Save-AccountMeta $mUpd
                    return @{
                        Ok          = $true
                        ErrorCode   = ""
                        Message     = "OK"
                        ProfilePath = $script:RestoredUiProfilePath
                    }
                }

                Invoke-SessionWinFormsButtonClick $edUi.Controls.RestoreSessionBtn

                $edUi.State.Mode | Should Be "EXISTING"
                $edUi.Controls.UserText.Text | Should Be "restored.user@example.com"
                $edUi.Controls.IdfaText.Text | Should Be "new-idfa-999"
                $edUi.Controls.SessionInfoLabel.Text | Should Not Be "OK"
                $edUi.Controls.SessionInfoLabel.Text | Should Match '230889371'
                $edUi.Controls.CaptureSessionBtn.Enabled | Should Be $true
                $edUi.Controls.RestoreSessionBtn.Enabled | Should Be $true

                # 2. Exception thrown during Restore / Capture MUST still re-enable CaptureSessionBtn & RestoreSessionBtn
                Mock Restore-AccountSessionProfile { throw "Simulated restore crash" }
                try { Invoke-SessionWinFormsButtonClick $edUi.Controls.RestoreSessionBtn } catch {}
                $edUi.Controls.CaptureSessionBtn.Enabled | Should Be $true
                $edUi.Controls.RestoreSessionBtn.Enabled | Should Be $true

                Mock Capture-AccountSessionProfile { throw "Simulated capture crash" }
                try { Invoke-SessionWinFormsButtonClick $edUi.Controls.CaptureSessionBtn } catch {}
                $edUi.Controls.CaptureSessionBtn.Enabled | Should Be $true
                $edUi.Controls.RestoreSessionBtn.Enabled | Should Be $true
            } finally {
                if ($edUi -and $edUi.Dialog) { $edUi.Dialog.Dispose() }
            }
        }

        It "Registers 08_SessionProfileManager.ps1 in Main.ps1 and passes 100% 7-bit ASCII + 0 AST errors on all touched files" {
            $mainContent = [System.IO.File]::ReadAllText((Join-Path $script:AppRoot "src\Main.ps1"), [System.Text.Encoding]::UTF8)
            ($mainContent -match 'Engine\\08_SessionProfileManager\.ps1') | Should Be $true

            $auditFiles = @(
                (Join-Path $script:AppRoot "src\Main.ps1"),
                (Join-Path $script:AppRoot "src\Core\02_Win32Native.ps1"),
                (Join-Path $script:AppRoot "src\Engine\01_SaveParser.ps1"),
                (Join-Path $script:AppRoot "src\Engine\04_SandboxManager.ps1"),
                (Join-Path $script:AppRoot "src\Engine\07_BulkAccountEngine.ps1"),
                (Join-Path $script:AppRoot "src\Engine\08_SessionProfileManager.ps1"),
                (Join-Path $script:AppRoot "src\Bots\03_CityEconomyBot.ps1"),
                (Join-Path $script:AppRoot "src\UI\02_AccountDialogs.ps1"),
                (Join-Path $script:AppRoot "src\UI\05_MainForm.ps1"),
                (Join-Path $script:AppRoot "src\UI\06_Orchestrator.ps1"),
                (Join-Path $script:TestsDir "SessionCaptureRestore.Tests.ps1")
            )

            foreach ($af in $auditFiles) {
                (Test-Path -LiteralPath $af) | Should Be $true
                $bytes = [System.IO.File]::ReadAllBytes($af)
                # Zero UTF-8 BOM
                if ($bytes.Length -ge 3) {
                    ($bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) | Should Be $false
                }
                # Zero non-ASCII bytes (>127)
                $nonAsciiCount = @($bytes | Where-Object { $_ -gt 127 }).Count
                $nonAsciiCount | Should Be 0

                # Zero AST parse errors
                $tokens = $null
                $parseErrors = $null
                [void][System.Management.Automation.Language.Parser]::ParseFile($af, [ref]$tokens, [ref]$parseErrors)
                $parseErrors.Count | Should Be 0
            }
        }
    }

    Describe "Non-Destructive Workspace Integrity" {
        It "Leaves real repo Zigp\Accounts\ and Zigp\config\ free of any test contamination" {
            $realAccountsAfter = if (Test-Path -LiteralPath $realAccountsDir) {
                @((Get-ChildItem -LiteralPath $realAccountsDir -Directory -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Name | Sort-Object)) -join "|"
            } else { "__MISSING__" }
            $realConfigCountAfter = if (Test-Path -LiteralPath $realConfigDir) {
                @(Get-ChildItem -LiteralPath $realConfigDir -File -ErrorAction SilentlyContinue).Count
            } else { -1 }

            $realAccountsAfter    | Should Be $realAccountsBefore
            $realConfigCountAfter | Should Be $realConfigCountBefore
            if (Test-Path -LiteralPath $realMetaPath) {
                $realMetaText = [System.IO.File]::ReadAllText($realMetaPath, [System.Text.Encoding]::UTF8)
                $realMetaText.Contains("session.user@example.com") | Should Be $false
                $realMetaText.Contains("Session_Acc_") | Should Be $false
                $realMetaText.Contains("ZigpTestIdleBox_9999") | Should Be $false
            }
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
    Remove-SessionTestTempTreeSafely $script:TestTempRoot
}
