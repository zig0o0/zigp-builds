# ==============================================================================
# AUTOMATED REGRESSION & ACCEPTANCE TESTS (PESTER 3.4.0 / POWERSHELL 5.1)
# Scope: Bulk Account Import, Auto Box Creation, Proxy Pool, Login State & Audit
# Non-destructive: isolated under $env:TEMP\zigp_test_* with ZIGP_TEST_MODE=1
# ==============================================================================

$ErrorActionPreference = "Stop"

$script:TestsDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$script:BuildDir = Split-Path -Parent $script:TestsDir
$script:RepoRoot = Split-Path -Parent $script:BuildDir
$script:AppRoot  = Join-Path $script:RepoRoot "Zigp"

$script:PrevZigpTestMode = $env:ZIGP_TEST_MODE
$script:PrevGlobalToolRoot = $Global:ToolRoot
$script:TestTempRoot = Join-Path $env:TEMP ("zigp_test_" + [Guid]::NewGuid().ToString("N").Substring(0, 10))
$script:CapturedTestLogs = New-Object System.Collections.ArrayList

function Remove-TestTempTreeSafely([string]$rootPath) {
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

function Write-TestSyntheticAcif {
    param(
        [string]$BoxName,
        [string]$AccountName,
        [int]$LoginType = 1,
        [string]$AppToken = "tok_test_1234567890abcdef",
        [int64]$AppUid = 987654321
    )
    $accDir = Join-Path $AccountsRoot $BoxName
    $acifDir = Join-Path $accDir "Profile\.limpc\2104267\prod"
    if (-not (Test-Path -LiteralPath $acifDir)) {
        New-Item -ItemType Directory -Path $acifDir -Force | Out-Null
    }
    $payload = @{
        auto_login = 1
        device_id  = "v2test-device-id"
        last_account = @{
            app_uid    = $AppUid
            app_token  = $AppToken
            account    = $AccountName
            login_type = $LoginType
        }
    } | ConvertTo-Json -Depth 4 -Compress
    $bytes = ConvertTo-LimpcAcifBytes $payload
    $acifPath = Join-Path $acifDir "acif.dat"
    [System.IO.File]::WriteAllBytes($acifPath, $bytes)
    return $acifPath
}

try {
    # Snapshot real workspace Zigp\Accounts\ and Zigp\config\accounts_meta.json before tests
    $realAccountsDir = Join-Path $script:AppRoot "Accounts"
    $realConfigDir = Join-Path $script:AppRoot "config"
    $realMetaPath = Join-Path $realConfigDir "accounts_meta.json"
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
    $fakeCfgDir = Join-Path $script:TestTempRoot "config"
    $fakeAccDir = Join-Path $script:TestTempRoot "Accounts"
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
    [System.IO.File]::WriteAllText((Join-Path $fakeCfgDir "accounts_meta.json"), "{}", $utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $fakeCfgDir "proxy_pool.txt"), "10.10.1.1:8001:pu1:pp1`r`n10.10.1.2:8002:pu2:pp2`r`n", $utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $script:TestTempRoot "Sandboxie.ini"), "[GlobalSettings]`r`n", $utf8NoBom)

    $env:ZIGP_TEST_MODE = "1"
    $Global:ToolRoot = $script:TestTempRoot

    function Write-AppLog([string]$boxName, [string]$msg) {
        [void]$script:CapturedTestLogs.Add(@{ Box = $boxName; Msg = $msg })
    }

    if (-not (Get-Command Get-ConfiguredWindowSize -ErrorAction SilentlyContinue)) {
        function Get-ConfiguredWindowSize {
            return @{ W = 800; H = 450; Label = "816x489"; KeepGame = $false }
        }
    }

    $requiredModules = @(
        "src\Core\01_Config.ps1",
        "src\Core\02_Win32Native.ps1",
        "src\Engine\01_SaveParser.ps1",
        "src\Engine\02_BoxFlagSync.ps1",
        "src\Engine\03_ProxyEngine.ps1",
        "src\Engine\04_SandboxManager.ps1",
        "src\Engine\07_BulkAccountEngine.ps1",
        "src\Bots\01_TelemetryState.ps1",
        "src\Bots\07_AutoMarketBot.ps1",
        "src\UI\07_OrderDialogs.ps1"
    )
    foreach ($relMod in $requiredModules) {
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
    $script:RssOrdersFile  = Join-Path $ConfigRoot "orders_history.json"
    $script:CoordCacheFile = Join-Path $ConfigRoot "coord_cache.json"
    $script:OrderPrefsFile = Join-Path $ConfigRoot "order_prefs.json"
    $script:SandboxieIniPath = Join-Path $script:TestTempRoot "Sandboxie.ini"
    $script:AccountMetaCache = $null
    $script:AccountMetaJsonLast = ""
    if ("RoKAsyncEngine" -as [type]) {
        [RoKAsyncEngine]::StopBackgroundMonitor()
    }

    Describe "Isolation Guard & Test Environment" {
        It "Points ToolRoot, AccountsRoot, ConfigRoot, MetaFile, and SandboxieIniPath inside temp root" {
            $ToolRoot | Should Be $script:TestTempRoot
            $AccountsRoot | Should Be $fakeAccDir
            $ConfigRoot | Should Be $fakeCfgDir
            $MetaFile | Should Be (Join-Path $fakeCfgDir "accounts_meta.json")
            $script:SandboxieIniPath | Should Be (Join-Path $script:TestTempRoot "Sandboxie.ini")
        }
    }

    Describe "Bulk Account Line Parsing (Parse-BulkAccountLines)" {
        It "Parses pipe, colon, tab, semicolon, comma, and quoted CSV formats with password safety" {
            $raw = @(
                "",
                "   ",
                "# comment line to skip",
                "// slash comment to skip",
                "user1@example.com|PassWord123",
                "user2@example.com:SimplePass",
                "user3@example.com:Pass:with:colons",
                "user4@example.com:Pass,123",
                "user5@example.com:Pass;456",
                '"csvuser@example.com","p,1""quoted"""',
                "tabuser@example.com`tTabPass`tMyNote`t10.0.0.1:8080",
                "semiuser@example.com;SemiPass",
                "commauser@example.com,CommaPass"
            ) -join "`r`n"

            $res = Parse-BulkAccountLines $raw
            $res.TotalNonEmptyLines | Should Be 9
            $res.InvalidLines.Count | Should Be 0
            $res.DuplicateInBatch.Count | Should Be 0
            $res.ValidItems.Count | Should Be 9

            $res.ValidItems[0].Username | Should Be "user1@example.com"
            $res.ValidItems[0].Password | Should Be "PassWord123"
            $res.ValidItems[0].LineNumber | Should Be 5

            $res.ValidItems[1].Username | Should Be "user2@example.com"
            $res.ValidItems[1].Password | Should Be "SimplePass"

            $res.ValidItems[2].Username | Should Be "user3@example.com"
            $res.ValidItems[2].Password | Should Be "Pass:with:colons"

            $res.ValidItems[3].Username | Should Be "user4@example.com"
            $res.ValidItems[3].Password | Should Be "Pass,123"

            $res.ValidItems[4].Username | Should Be "user5@example.com"
            $res.ValidItems[4].Password | Should Be "Pass;456"

            $res.ValidItems[5].Username | Should Be "csvuser@example.com"
            $res.ValidItems[5].Password | Should Be 'p,1"quoted"'

            $res.ValidItems[6].Username | Should Be "tabuser@example.com"
            $res.ValidItems[6].Password | Should Be "TabPass"
            $res.ValidItems[6].Note | Should Be "MyNote"
            $res.ValidItems[6].Proxy | Should Be "10.0.0.1:8080"

            $res.ValidItems[7].Username | Should Be "semiuser@example.com"
            $res.ValidItems[7].Password | Should Be "SemiPass"

            $res.ValidItems[8].Username | Should Be "commauser@example.com"
            $res.ValidItems[8].Password | Should Be "CommaPass"
        }

        It "Distinguishes inline proxy vs note in 3-column and 4-column lines and extracts trailing colon proxies" {
            $raw = @(
                "p3@example.com|Secret3|1.2.3.4:8080:pxu:pxp",
                "n3@example.com|Secret3|FarmGroupA",
                "p4@example.com|Secret4|MainFarm|socks5://u:p@1.2.3.4:1080",
                "cproxy@example.com:MyPass:123:socks5://u:p@1.2.3.4:8080",
                "cproxy2@example.com:MyPass2:1.2.3.4:8080:pxu:pxp"
            ) -join "`n"

            $res = Parse-BulkAccountLines $raw
            $res.InvalidLines.Count | Should Be 0
            $res.ValidItems.Count | Should Be 5

            $res.ValidItems[0].Proxy | Should Be "1.2.3.4:8080:pxu:pxp"
            $res.ValidItems[0].Note | Should Be ""

            $res.ValidItems[1].Note | Should Be "FarmGroupA"
            $res.ValidItems[1].Proxy | Should Be ""

            $res.ValidItems[2].Note | Should Be "MainFarm"
            $res.ValidItems[2].Proxy | Should Be "socks5://u:p@1.2.3.4:1080"

            $res.ValidItems[3].Username | Should Be "cproxy@example.com"
            $res.ValidItems[3].Password | Should Be "MyPass:123"
            $res.ValidItems[3].Proxy | Should Be "socks5://u:p@1.2.3.4:8080"

            $res.ValidItems[4].Username | Should Be "cproxy2@example.com"
            $res.ValidItems[4].Password | Should Be "MyPass2"
            $res.ValidItems[4].Proxy | Should Be "1.2.3.4:8080:pxu:pxp"
        }

        It "Captures invalid lines with masked password preview and continues parsing valid lines" {
            $raw = @(
                "onlyusername_nopass",
                "a|SecretBadPass1",
                "bad user@example.com|SecretBadPass2",
                "badpx@example.com|SecretBadPass3|Note|not_a_valid_proxy",
                "good@example.com|GoodPass1"
            ) -join "`n"

            $res = Parse-BulkAccountLines $raw
            $res.ValidItems.Count | Should Be 1
            $res.ValidItems[0].Username | Should Be "good@example.com"
            $res.InvalidLines.Count | Should Be 4
            foreach ($inv in $res.InvalidLines) {
                $inv.RawPreview | Should Not Match "SecretBadPass1"
                $inv.RawPreview | Should Not Match "SecretBadPass2"
                $inv.RawPreview | Should Not Match "SecretBadPass3"
                ($inv.Reason.Length -gt 0) | Should Be $true
            }
        }

        It "Masks username safely in Get-MaskedUsernameDisplay" {
            $maskedEmail = Get-MaskedUsernameDisplay "playerone@example.com"
            $maskedEmail | Should Match "\*\*\*"
            $maskedEmail | Should Match "@example\.com"
            $maskedEmail | Should Not Be "playerone@example.com"
        }

        It "Rejects whitespace-only password, hides leading-delimiter secrets, parses mixed quoted CSV, and rejects out-of-range IPv4 proxies" {
            $resWs = Parse-BulkAccountLines "user7b@mail.com|   |Note7b"
            $resWs.ValidItems.Count | Should Be 0
            $resWs.InvalidLines.Count | Should Be 1
            $resWs.InvalidLines[0].Reason | Should Be "INVALID_PASSWORD"

            $resLead = Parse-BulkAccountLines ":VeryLongSecretPassword123`n|AnotherSecretPassword123"
            $resLead.ValidItems.Count | Should Be 0
            $resLead.InvalidLines.Count | Should Be 2
            $resLead.InvalidLines[0].RawPreview | Should Be "***"
            $resLead.InvalidLines[1].RawPreview | Should Be "***"

            $resMixed = Parse-BulkAccountLines 'user@mail.com,"pass,with,comma"'
            $resMixed.InvalidLines.Count | Should Be 0
            $resMixed.ValidItems.Count | Should Be 1
            $resMixed.ValidItems[0].Username | Should Be "user@mail.com"
            $resMixed.ValidItems[0].Password | Should Be "pass,with,comma"

            (Parse-BoxProxySpec "999.999.999.999:8080").Mode | Should Be "INVALID"
            (Parse-BoxProxySpec "bind:999.999.999.999").Mode | Should Be "INVALID"

            $resBadIp = Parse-BulkAccountLines "pxbad@mail.com|Pass1|Note|999.999.999.999:8080`npxbad2@mail.com|Pass2|Note|bind:999.999.999.999"
            $resBadIp.ValidItems.Count | Should Be 0
            $resBadIp.InvalidLines.Count | Should Be 2
            $resBadIp.InvalidLines[0].Reason | Should Be "INVALID_PROXY"
            $resBadIp.InvalidLines[1].Reason | Should Be "INVALID_PROXY"
        }

        It "Parses all 13 sample space-separated email password lines from ORIGINAL_REQUEST.md including trailing spaces" {
            $raw13 = @(
                "xetidok737@coloruz.com 123654aq",
                "cgb03291@vogco.com 123654aq",
                "jpp73851@doolk.com 123654aq",
                "eyz61933@ilebi.com 123654aq",
                "lmb37881@vogco.com 123654aq",
                "ndl84841@vogco.com 123654aq",
                "ynj67774@doolk.com 123654aq",
                "muu86746@doolk.com 123654aq",
                "suf21712@ilebi.com 123654aq ",
                "eac71677@vogco.com 123654aq",
                "kat24212@ilebi.com 123654aq",
                "aye75383@doolk.com 123654aq ",
                "eai75340@vogco.com 123654aq"
            ) -join "`r`n"

            $res = Parse-BulkAccountLines $raw13
            $res.TotalNonEmptyLines | Should Be 13
            $res.ValidItems.Count | Should Be 13
            $res.InvalidLines.Count | Should Be 0
            $res.DuplicateInBatch.Count | Should Be 0

            $expectedEmails = @(
                "xetidok737@coloruz.com", "cgb03291@vogco.com", "jpp73851@doolk.com",
                "eyz61933@ilebi.com", "lmb37881@vogco.com", "ndl84841@vogco.com",
                "ynj67774@doolk.com", "muu86746@doolk.com", "suf21712@ilebi.com",
                "eac71677@vogco.com", "kat24212@ilebi.com", "aye75383@doolk.com",
                "eai75340@vogco.com"
            )
            for ($i = 0; $i -lt 13; $i++) {
                $res.ValidItems[$i].Username | Should Be $expectedEmails[$i]
                $res.ValidItems[$i].Password | Should Be "123654aq"
                $res.ValidItems[$i].Proxy | Should Be ""
            }
        }

        It "Parses mixed whitespace, 3/4-token space-separated proxy/direct/note lines, colons in passwords, and rejects single-token lines" {
            $raw = @(
                "multi@example.com    MultiPass1",
                "spacetab@example.com  `tSpaceTabPass",
                "colonpass@example.com Pass:With:Colons",
                "sp3px@example.com Pass3px 1.2.3.4:8080",
                "sp3dir@example.com Pass3dir direct",
                "sp3none@example.com Pass3none none",
                "sp3dash@example.com Pass3dash -",
                "sp3note@example.com Pass3note FarmNote",
                "sp4tail@example.com Pass4tail GroupA socks5://u:p@1.2.3.4:1080",
                "sp4head@example.com Pass4head bind:10.0.0.5 GroupB",
                "sp4none@example.com Pass4none GroupC none",
                "spcol4@example.com Pass:Colon2 FarmZ 1.2.3.4:8080:pu:pp",
                "onlysinglewordnodelim"
            ) -join "`n"

            $res = Parse-BulkAccountLines $raw
            $res.TotalNonEmptyLines | Should Be 13
            $res.ValidItems.Count | Should Be 12
            $res.InvalidLines.Count | Should Be 1
            $res.InvalidLines[0].Reason | Should Be "MISSING_DELIMITER"

            $res.ValidItems[0].Username | Should Be "multi@example.com"
            $res.ValidItems[0].Password | Should Be "MultiPass1"
            $res.ValidItems[1].Username | Should Be "spacetab@example.com"
            $res.ValidItems[1].Password | Should Be "SpaceTabPass"
            $res.ValidItems[2].Username | Should Be "colonpass@example.com"
            $res.ValidItems[2].Password | Should Be "Pass:With:Colons"

            $res.ValidItems[3].Proxy | Should Be "1.2.3.4:8080"
            $res.ValidItems[3].Note | Should Be ""
            $res.ValidItems[4].Proxy | Should Be ""
            $res.ValidItems[4].Note | Should Be ""
            $res.ValidItems[5].Proxy | Should Be ""
            $res.ValidItems[5].Note | Should Be ""
            $res.ValidItems[6].Proxy | Should Be ""
            $res.ValidItems[6].Note | Should Be ""
            $res.ValidItems[7].Proxy | Should Be ""
            $res.ValidItems[7].Note | Should Be "FarmNote"

            $res.ValidItems[8].Note | Should Be "GroupA"
            $res.ValidItems[8].Proxy | Should Be "socks5://u:p@1.2.3.4:1080"
            $res.ValidItems[9].Proxy | Should Be "bind:10.0.0.5"
            $res.ValidItems[9].Note | Should Be "GroupB"
            $res.ValidItems[10].Note | Should Be "GroupC"
            $res.ValidItems[10].Proxy | Should Be ""
            $res.ValidItems[11].Password | Should Be "Pass:Colon2"
            $res.ValidItems[11].Note | Should Be "FarmZ"
            $res.ValidItems[11].Proxy | Should Be "1.2.3.4:8080:pu:pp"
        }

        It "Masks space-separated short and long lines in Get-MaskedBulkLinePreview without leaking password characters" {
            $mShort = Get-MaskedBulkLinePreview "ab@c.co 1234"
            $mShort | Should Match "\*\*\*"
            $mShort | Should Not Match "1234"

            $mSample = Get-MaskedBulkLinePreview "xetidok737@coloruz.com 123654aq "
            $mSample | Should Match "\*\*\*"
            $mSample | Should Match "@coloruz\.com"
            $mSample | Should Not Match "123654aq"

            $mLong = Get-MaskedBulkLinePreview "longusername@example.com VerySecretSpacePass123"
            $mLong | Should Match "\*\*\*"
            $mLong | Should Not Match "VerySecretSpacePass123"
            $mLong | Should Not Match "Very"
        }

        It "Parses space-separated email password lines containing semicolon, comma, or pipe in password without leaking password in RawPreview" {
            $rawSpecial = @(
                "spsemi@example.com pass;123",
                "spcomma@example.com pass,123",
                "sppipe@example.com pass|123",
                'spqcomma@example.com pass,"123"'
            ) -join "`n"

            $res = Parse-BulkAccountLines $rawSpecial
            foreach ($inv in $res.InvalidLines) {
                $inv.RawPreview | Should Not Match "pass"
            }
            $res.InvalidLines.Count | Should Be 0
            $res.ValidItems.Count | Should Be 4
            $res.ValidItems[0].Username | Should Be "spsemi@example.com"
            $res.ValidItems[0].Password | Should Be "pass;123"
            $res.ValidItems[1].Username | Should Be "spcomma@example.com"
            $res.ValidItems[1].Password | Should Be "pass,123"
            $res.ValidItems[2].Username | Should Be "sppipe@example.com"
            $res.ValidItems[2].Password | Should Be "pass|123"
            $res.ValidItems[3].Username | Should Be "spqcomma@example.com"
            $res.ValidItems[3].Password | Should Be 'pass,"123"'

            $hintLeak = Get-MaskedBulkLinePreview "spcomma@example.com pass,123" "spcomma@example.com pass"
            $hintLeak | Should Not Match "pass"
        }

        It "Rejects whitespace in proxy Host in Parse-BoxProxySpec and does not treat Note + invalid IPv4 as valid Proxy" {
            (Parse-BoxProxySpec "NoteA 999.999.999.999:8080").Mode | Should Be "INVALID"
            (Parse-BoxProxySpec "My Host:8080").Mode | Should Be "INVALID"

            $res = Parse-BulkAccountLines "user4badip@example.com pass123 NoteA 999.999.999.999:8080"
            if ($res.ValidItems.Count -gt 0) {
                $res.ValidItems[0].Proxy | Should Be ""
            } else {
                $res.InvalidLines.Count | Should Be 1
            }
        }
    }

    Describe "Deduplication, Batch Box Creation, Proxy Allocation & Partial-Failure Sync" {
        Mock Get-RunningAccountProcesses { return @{} }
        Mock Find-SbieIni { return $null }
        Mock Find-SandboxieStart { return $null }
        Mock Reload-SandboxieConfiguration {}
        Mock Ensure-SandboxieBox {
            param($accName, $accDir, $deferReload)
            $boxClean = $accName -replace '[^a-zA-Z0-9_]', '_'
            $ini = $script:SandboxieIniPath
            $cur = if (Test-Path -LiteralPath $ini) { [System.IO.File]::ReadAllText($ini) } else { "" }
            if ($cur -notmatch ("(?m)^\[" + [regex]::Escape($boxClean) + "\]")) {
                $sec = "`r`n[$boxClean]`r`nEnabled=y`r`nBoxNameTitle=y`r`nOpenFilePath=$accDir\save\`r`nOpenFilePath=$accDir\Profile\`r`n"
                [System.IO.File]::AppendAllText($ini, $sec)
            }
        }
        Mock Export-BoxesProxifierProfile { param($outPath) return @{ Count = 0; Path = $outPath } }
        Mock Export-BoxesProxiFyreConfig { param($outPath) return @{ Count = 0; Path = $outPath } }

        BeforeEach {
            # Reset temp Accounts, meta, and proxy pool cleanly before each test
            Get-ChildItem -LiteralPath $AccountsRoot -Directory -ErrorAction SilentlyContinue | ForEach-Object {
                Remove-TestTempTreeSafely $_.FullName
            }
            [System.IO.File]::WriteAllText($MetaFile, "{}", $utf8NoBom)
            [System.IO.File]::WriteAllText((Join-Path $ConfigRoot "proxy_pool.txt"), "10.10.1.1:8001:pu1:pp1`r`n10.10.1.2:8002:pu2:pp2`r`n", $utf8NoBom)
            [System.IO.File]::WriteAllText($script:SandboxieIniPath, "[GlobalSettings]`r`n", $utf8NoBom)
            $script:AccountMetaCache = $null
            $script:AccountMetaJsonLast = ""
            $script:LimpcTokenCache = @{}
            $script:CapturedTestLogs.Clear()
            $script:CreateAccountConfig.StarterCivId = 6
            $script:CreateAccountConfig.TargetKingdom = "4121"
            $script:CreateAccountConfig.TargetZone = 3
            $script:CreateAccountConfig.AutoAssignProxy = $true
        }

        It "Detects intra-batch duplicates and creates monotonic Acc_N boxes with unused-first and round-robin proxy fallback" {
            # Pre-create Acc_2 directory so monotonic naming must start at Acc_3
            New-Item -ItemType Directory -Path (Join-Path $AccountsRoot "Acc_2\save") -Force | Out-Null

            $raw = @(
                "Alpha@Example.com|PassAlpha1!",
                "alpha@example.com|PassAlphaDup",
                "Beta@Example.com|PassBeta2!",
                "Gamma@Example.com|PassGamma3!"
            ) -join "`n"

            $res = Import-BulkAccountsAndCreateBoxes -RawText $raw -DuplicatePolicy "SKIP" -AutoAssignProxy $true -ProxyAssignMode "ROUND_ROBIN"
            $res.DuplicateInBatch.Count | Should Be 1
            $res.DuplicateInBatch[0].FirstLineNumber | Should Be 1
            $res.DuplicateInBatch[0].LineNumber | Should Be 2

            $res.CreatedBoxes.Count | Should Be 3
            $res.CreatedBoxes[0] | Should Be "Acc_3"
            $res.CreatedBoxes[1] | Should Be "Acc_4"
            $res.CreatedBoxes[2] | Should Be "Acc_5"

            $script:AccountMetaCache = $null
            $meta = Get-AccountMeta
            $meta["Acc_3"].Username | Should Be "Alpha@Example.com"
            $meta["Acc_3"].Password | Should Be "PassAlpha1!"
            $meta["Acc_3"].OnboardingMode | Should Be "EXISTING"
            $meta["Acc_3"].LoginStatus | Should Be "PENDING"
            $meta["Acc_3"].Proxy | Should Be "10.10.1.1:8001:pu1:pp1"
            $meta["Acc_4"].Proxy | Should Be "10.10.1.2:8002:pu2:pp2"
            $meta["Acc_5"].Proxy | Should Be "10.10.1.1:8001:pu1:pp1"

            # Must not write unintended Guest autociv.cfg / autoserver.cfg for EXISTING boxes when unset
            (Test-Path (Join-Path $AccountsRoot "Acc_3\save\autociv.cfg")) | Should Be $false
            (Test-Path (Join-Path $AccountsRoot "Acc_3\save\autoserver.cfg")) | Should Be $false

            # Must never log raw passwords
            foreach ($lg in $script:CapturedTestLogs) {
                $lg.Msg | Should Not Match "PassAlpha1!"
                $lg.Msg | Should Not Match "PassBeta2!"
                $lg.Msg | Should Not Match "PassGamma3!"
            }
        }

        It "Returns Direct (empty) after pool exhaustion in UNUSED_ONLY mode and preserves explicit inline proxy even when AutoAssignProxy is false" {
            $script:CreateAccountConfig.AutoAssignProxy = $false
            $raw = @(
                "u1@example.com|p1",
                "u2@example.com|p2",
                "u3@example.com|p3",
                "u4@example.com|p4|CustomNote|192.168.50.10:9090:iu:ip"
            ) -join "`n"

            $resPool = Import-BulkAccountsAndCreateBoxes -RawText ("u1@example.com|p1`nu2@example.com|p2`nu3@example.com|p3") -AutoAssignProxy $true -ProxyAssignMode "UNUSED_ONLY"
            $resPool.CreatedBoxes.Count | Should Be 3
            $meta = Get-AccountMeta
            $meta[$resPool.CreatedBoxes[0]].Proxy | Should Be "10.10.1.1:8001:pu1:pp1"
            $meta[$resPool.CreatedBoxes[1]].Proxy | Should Be "10.10.1.2:8002:pu2:pp2"
            $meta[$resPool.CreatedBoxes[2]].Proxy | Should Be ""

            $resExplicit = Import-BulkAccountsAndCreateBoxes -RawText "u4@example.com|p4|CustomNote|192.168.50.10:9090:iu:ip" -AutoAssignProxy $false
            $boxExp = $resExplicit.CreatedBoxes[0]
            $meta2 = Get-AccountMeta
            $meta2[$boxExp].Proxy | Should Be "192.168.50.10:9090:iu:ip"
            $meta2[$boxExp].Label | Should Be "CustomNote"
        }

        It "Handles existing accounts_meta.json deduplication with SKIP vs UPDATE and clears stale acif.dat on UPDATE" {
            $seed = Import-BulkAccountsAndCreateBoxes -RawText "Existing@Example.com|OldSecret1" -AutoAssignProxy $false
            $existingBox = $seed.CreatedBoxes[0]
            $acifPath = Write-TestSyntheticAcif -BoxName $existingBox -AccountName "other_or_guest@example.com" -LoginType 0

            $mPre = Get-AccountMeta
            $mPre[$existingBox]["BoundUsername"] = "other_or_guest@example.com"
            $mPre[$existingBox]["LoginStatus"] = "LOGGED_IN"
            Save-AccountMeta $mPre

            # SKIP policy leaves box untouched
            $resSkip = Import-BulkAccountsAndCreateBoxes -RawText "existing@example.com|NewSecret2" -DuplicatePolicy "SKIP" -AutoAssignProxy $false
            $resSkip.CreatedBoxes.Count | Should Be 0
            $resSkip.UpdatedBoxes.Count | Should Be 0
            $resSkip.SkippedExisting.Count | Should Be 1
            $resSkip.SkippedExisting[0].ExistingBox | Should Be $existingBox

            $script:AccountMetaCache = $null
            $mAfterSkip = Get-AccountMeta
            $mAfterSkip[$existingBox].Password | Should Be "OldSecret1"
            (Test-Path -LiteralPath $acifPath) | Should Be $true

            # UPDATE policy updates password, resets LoginStatus=PENDING, clears BoundUsername & stale acif.dat
            $resUpd = Import-BulkAccountsAndCreateBoxes -RawText "existing@example.com|NewSecret2" -DuplicatePolicy "UPDATE" -AutoAssignProxy $false
            $resUpd.CreatedBoxes.Count | Should Be 0
            $resUpd.UpdatedBoxes.Count | Should Be 1
            $resUpd.UpdatedBoxes[0] | Should Be $existingBox

            $script:AccountMetaCache = $null
            $mAfterUpd = Get-AccountMeta
            $mAfterUpd[$existingBox].Password | Should Be "NewSecret2"
            $mAfterUpd[$existingBox].OnboardingMode | Should Be "EXISTING"
            $mAfterUpd[$existingBox].LoginStatus | Should Be "PENDING"
            $mAfterUpd[$existingBox].BoundUsername | Should Be ""
            (Test-BoxHasSavedLimpcToken $existingBox) | Should Be $false
            (Test-BoxHasSavedLimpcToken $existingBox "existing@example.com") | Should Be $false
            if (Test-Path -LiteralPath $acifPath) {
                $decAfterUpd = ConvertFrom-LimpcAcifBytes ([System.IO.File]::ReadAllBytes($acifPath))
                $decAfterUpd | Should Not Match "tok_test_1234567890abcdef"
                $decAfterUpd | Should Not Match "other_or_guest@example\.com"
            }
        }

        Context "Mid-Batch Partial Failure Commit" {
            It "Commits successfully created boxes in try/finally even if a later box creation fails mid-batch" {
                $script:MockBoxCallCount = 0
                Mock New-AccountBoxWithCredentials {
                    param($username, $password, $phone, $label, $otpCode, $phoneVerified, $onboardingMode, $starterCivId, $targetKingdom, $targetZone, $batchDeferSync, $explicitProxy, $autoAssignProxy, $extraUsedProxies, $roundRobinFallback)
                    $script:MockBoxCallCount++
                    if ($script:MockBoxCallCount -ge 2) {
                        throw "Simulated disk error on box 2"
                    }
                    $accName = "Acc_1"
                    $accDir = Join-Path $AccountsRoot $accName
                    New-Item -ItemType Directory -Path (Join-Path $accDir "save") -Force | Out-Null
                    $meta = Get-AccountMeta
                    $en = Ensure-AccountMetaEntry $meta $accName
                    $en.Username = $username
                    $en.Password = $password
                    $en.OnboardingMode = "EXISTING"
                    $en.LoginStatus = "PENDING"
                    $en.Proxy = if ($explicitProxy -and $explicitProxy -ne "__AUTO__") { $explicitProxy } else { "" }
                    $meta[$accName] = $en
                    # Intentionally rely on batch finally -> Complete-BatchAccountBoxSync / Save-AccountMeta to flush disk!
                    $script:AccountMetaCache = $meta
                    return $accName
                }

                { Import-BulkAccountsAndCreateBoxes -RawText "first@example.com|p1`nsecond@example.com|p2" -AutoAssignProxy $false } | Should Throw

                $script:AccountMetaCache = $null
                $diskMeta = Get-AccountMeta
                $diskMeta.ContainsKey("Acc_1") | Should Be $true
                $diskMeta["Acc_1"].Username | Should Be "first@example.com"
                $diskMeta["Acc_1"].Password | Should Be "p1"
            }
        }

        It "Creates 13 isolated EXISTING boxes from ORIGINAL_REQUEST.md space-separated sample lines without errors" {
            $raw13 = @(
                "xetidok737@coloruz.com 123654aq",
                "cgb03291@vogco.com 123654aq",
                "jpp73851@doolk.com 123654aq",
                "eyz61933@ilebi.com 123654aq",
                "lmb37881@vogco.com 123654aq",
                "ndl84841@vogco.com 123654aq",
                "ynj67774@doolk.com 123654aq",
                "muu86746@doolk.com 123654aq",
                "suf21712@ilebi.com 123654aq ",
                "eac71677@vogco.com 123654aq",
                "kat24212@ilebi.com 123654aq",
                "aye75383@doolk.com 123654aq ",
                "eai75340@vogco.com 123654aq"
            ) -join "`r`n"

            $res = Import-BulkAccountsAndCreateBoxes -RawText $raw13 -DuplicatePolicy "SKIP" -AutoAssignProxy $false
            $res.CreatedBoxes.Count | Should Be 13
            $res.InvalidLines.Count | Should Be 0
            $res.DuplicateInBatch.Count | Should Be 0

            $script:AccountMetaCache = $null
            $meta = Get-AccountMeta
            foreach ($bx in $res.CreatedBoxes) {
                $meta.ContainsKey($bx) | Should Be $true
                $meta[$bx].OnboardingMode | Should Be "EXISTING"
                $meta[$bx].LoginStatus | Should Be "PENDING"
                $meta[$bx].Password | Should Be "123654aq"
                ($meta[$bx].Username.Length -gt 5) | Should Be $true
                (Test-Path (Join-Path $AccountsRoot "$bx\save")) | Should Be $true
                (Test-IsBoxGuestAutoAccount $meta[$bx]) | Should Be $false
            }
            foreach ($lg in $script:CapturedTestLogs) {
                $lg.Msg | Should Not Match "123654aq"
            }
        }
    }

    Describe "Guest vs Existing Dispatch & Saved Token Validation" {
        Mock Get-RunningAccountProcesses { return @{} }

        It "Test-IsBoxGuestAutoAccount returns false for EXISTING and true for GUEST" {
            (Test-IsBoxGuestAutoAccount @{ OnboardingMode = "EXISTING"; Username = "u@e.com"; Password = "p" }) | Should Be $false
            (Test-IsBoxGuestAutoAccount @{ OnboardingMode = "EXISTING"; Username = ""; Password = "" }) | Should Be $false
            (Test-IsBoxGuestAutoAccount @{ OnboardingMode = "GUEST"; Username = "u@e.com"; Password = "p" }) | Should Be $false
            (Test-IsBoxGuestAutoAccount @{ OnboardingMode = "GUEST"; Username = ""; Password = "" }) | Should Be $true
            (Test-IsBoxGuestAutoAccount $null) | Should Be $true
        }

        It "Test-BoxHasSavedLimpcToken validates matching expectedUsername and rejects mismatched or Guest tokens" {
            $boxName = "Acc_9"
            New-Item -ItemType Directory -Path (Join-Path $AccountsRoot "$boxName\save") -Force | Out-Null
            [void](Write-TestSyntheticAcif -BoxName $boxName -AccountName "target@example.com" -LoginType 1)
            $script:LimpcTokenCache = @{}

            (Test-BoxHasSavedLimpcToken $boxName) | Should Be $true
            (Test-BoxHasSavedLimpcToken $boxName "TARGET@example.com") | Should Be $true
            (Test-BoxHasSavedLimpcToken $boxName "different@example.com") | Should Be $false

            [void](Write-TestSyntheticAcif -BoxName $boxName -AccountName "Player" -LoginType 0)
            $script:LimpcTokenCache = @{}
            (Test-BoxHasSavedLimpcToken $boxName "target@example.com") | Should Be $false
        }

        It "Preserves real Lilith masked-email, nickname, and historical_acc tokens across Lock-BoxImmediateSessionBackup and Launch-AccountBox even when BoundUsername starts empty" {
            $boxPersist = "Acc_PersistLogin"
            $accDirP = Join-Path $AccountsRoot $boxPersist
            $prodDirP = Join-Path $accDirP "Profile\.limpc\2104267\prod"
            New-Item -ItemType Directory -Path (Join-Path $accDirP "save") -Force | Out-Null
            New-Item -ItemType Directory -Path $prodDirP -Force | Out-Null

            $meta = Get-AccountMeta
            $enP = Ensure-AccountMetaEntry $meta $boxPersist
            $enP.Username = "xetidok737@coloruz.com"
            $enP.Password = "123654aq"
            $enP.OnboardingMode = "EXISTING"
            $enP.BoundUsername = ""
            $enP.LoginStatus = "LOGGING_IN"
            $meta[$boxPersist] = $enP
            Save-AccountMeta $meta

            # Simulate real Lilith SDK acif.dat right after login (masked email + historical_acc, BoundUsername still empty!)
            $realMaskedJson = @{
                auto_login = 1
                device_id  = $enP.Idfa
                historical_acc = @(
                    @{
                        app_uid        = 88776655
                        app_token      = "tok_real_lilith_masked_persist_998877"
                        account        = "xe***@coloruz.com"
                        lilith_account = "xe***@coloruz.com"
                        login_type     = 1
                    }
                )
                last_account = @{
                    app_uid        = 88776655
                    app_token      = "tok_real_lilith_masked_persist_998877"
                    account        = "xe***@coloruz.com"
                    lilith_account = "xe***@coloruz.com"
                    login_type     = 1
                }
            } | ConvertTo-Json -Depth 5 -Compress
            $acifP = Join-Path $prodDirP "acif.dat"
            [System.IO.File]::WriteAllBytes($acifP, (ConvertTo-LimpcAcifBytes $realMaskedJson))
            $script:LimpcTokenCache = @{}
            if ($script:SessionLockedInRun) { [void]$script:SessionLockedInRun.Remove($boxPersist) }

            (Test-BoxHasSavedLimpcToken $boxPersist "xetidok737@coloruz.com") | Should Be $true
            (Test-BoxHasSavedLimpcToken $boxPersist "other999@gmail.com") | Should Be $false

            # Calling Lock-BoxImmediateSessionBackup BEFORE Update-BoxLoginStatus must NOT wipe acif.dat!
            (Lock-BoxImmediateSessionBackup $boxPersist) | Should Be $true
            Ensure-BoxEulaAgreedCache $boxPersist
            $script:LimpcTokenCache = @{}

            $decAfterLock = (ConvertFrom-LimpcAcifBytes ([System.IO.File]::ReadAllBytes($acifP))) | ConvertFrom-Json
            $decAfterLock.last_account.app_token | Should Be "tok_real_lilith_masked_persist_998877"
            ([int]$decAfterLock.auto_login) | Should Be 1
            (Get-AccountMeta)[$boxPersist].BoundUsername | Should Be "xetidok737@coloruz.com"

            # Also verify non-email display nickname with login_type = 1 survives Ensure-BoxEulaAgreedCache
            $nickJson = @{
                auto_login = 1
                device_id  = $enP.Idfa
                last_account = @{
                    app_uid        = 88776655
                    app_token      = "tok_real_lilith_nickname_persist_112233"
                    account        = "GovernorZigp"
                    lilith_account = ""
                    login_type     = 1
                }
            } | ConvertTo-Json -Depth 5 -Compress
            [System.IO.File]::WriteAllBytes($acifP, (ConvertTo-LimpcAcifBytes $nickJson))
            $script:LimpcTokenCache = @{}
            Ensure-BoxEulaAgreedCache $boxPersist
            $decNick = (ConvertFrom-LimpcAcifBytes ([System.IO.File]::ReadAllBytes($acifP))) | ConvertFrom-Json
            $decNick.last_account.app_token | Should Be "tok_real_lilith_nickname_persist_112233"
        }

        It "Does not resurrect mismatched sdk_sessions acif.dat on Clear-BoxActiveSdkForRelogin or Ensure-BoxEulaAgreedCache" {
            $boxName = "Acc_11"
            $accDir = Join-Path $AccountsRoot $boxName
            $saveDir = Join-Path $accDir "save"
            $sdkSessDir = Join-Path $saveDir "sdk_sessions\987654321"
            New-Item -ItemType Directory -Path $sdkSessDir -Force | Out-Null

            $meta = Get-AccountMeta
            $en = Ensure-AccountMetaEntry $meta $boxName
            $en.Username = "intended@example.com"
            $en.Password = "IntendedPass1!"
            $en.OnboardingMode = "EXISTING"
            $en.BoundUsername = ""
            $meta[$boxName] = $en
            Save-AccountMeta $meta

            # Seed LoginData / playAppUid + Guest & mismatched backup acif.dat in sdk_sessions
            [System.IO.File]::WriteAllText((Join-Path $saveDir "playAppUid"), "987654321", $utf8NoBom)
            $guestPayload = @{
                auto_login = 1
                device_id  = "v2test-device-id"
                last_account = @{
                    app_uid    = 987654321
                    app_token  = "tok_guest_do_not_resurrect"
                    account    = "Player"
                    login_type = 0
                }
            } | ConvertTo-Json -Depth 4 -Compress
            [System.IO.File]::WriteAllBytes((Join-Path $sdkSessDir "acif.dat"), (ConvertTo-LimpcAcifBytes $guestPayload))

            $activeAcif = Write-TestSyntheticAcif -BoxName $boxName -AccountName "other_acc@example.com" -LoginType 1 -AppToken "tok_other_do_not_resurrect"
            $script:LimpcTokenCache = @{}

            (Clear-BoxActiveSdkForRelogin $boxName) | Should Be $true
            (Test-BoxHasSavedLimpcToken $boxName) | Should Be $false
            (Test-BoxHasSavedLimpcToken $boxName "intended@example.com") | Should Be $false
            $decAfterClear = (ConvertFrom-LimpcAcifBytes ([System.IO.File]::ReadAllBytes($activeAcif))) | ConvertFrom-Json
            $decAfterClear.last_account.app_token | Should Be ""
            ([int64]$decAfterClear.last_account.app_uid) | Should Be 0

            Ensure-BoxEulaAgreedCache $boxName
            $script:LimpcTokenCache = @{}
            (Test-BoxHasSavedLimpcToken $boxName) | Should Be $false
            (Test-BoxHasSavedLimpcToken $boxName "intended@example.com") | Should Be $false
            $decAfterEula = (ConvertFrom-LimpcAcifBytes ([System.IO.File]::ReadAllBytes($activeAcif))) | ConvertFrom-Json
            $decAfterEula.last_account.app_token | Should Be ""
            ([int64]$decAfterEula.last_account.app_uid) | Should Be 0
        }

        It "Treats credentialed boxes with non-EXISTING OnboardingMode as non-Guest in Test-IsBoxGuestAutoAccount, Ensure-BoxEulaAgreedCache, and Update-BoxLoginStatus" {
            $credBox = "Acc_CredImplicit"
            $guestBox = "Acc_GuestOnly"
            foreach ($bn in @($credBox, $guestBox)) {
                $sd = Join-Path $AccountsRoot "$bn\save\sdk_sessions\11223344"
                New-Item -ItemType Directory -Path $sd -Force | Out-Null
            }

            $meta = Get-AccountMeta
            $ec = Ensure-AccountMetaEntry $meta $credBox
            $ec.Username = "implicit@example.com"
            $ec.Password = "ImplicitPass1!"
            $ec.OnboardingMode = "GUEST"
            $ec.BoundUsername = ""
            $meta[$credBox] = $ec

            $eg = Ensure-AccountMetaEntry $meta $guestBox
            $eg.Username = ""
            $eg.Password = ""
            $eg.OnboardingMode = "GUEST"
            $eg.BoundUsername = ""
            $meta[$guestBox] = $eg
            Save-AccountMeta $meta

            (Test-IsBoxGuestAutoAccount $ec) | Should Be $false
            (Test-IsBoxGuestAutoAccount $eg) | Should Be $true

            $guestTokPayload = @{
                auto_login = 1
                device_id  = "v2test-device-id"
                last_account = @{
                    app_uid    = 11223344
                    app_token  = "tok_guest_11223344"
                    account    = "Player"
                    login_type = 0
                }
            } | ConvertTo-Json -Depth 4 -Compress
            $guestBytes = ConvertTo-LimpcAcifBytes $guestTokPayload
            [System.IO.File]::WriteAllBytes((Join-Path $AccountsRoot "$credBox\save\sdk_sessions\11223344\acif.dat"), $guestBytes)
            [System.IO.File]::WriteAllBytes((Join-Path $AccountsRoot "$guestBox\save\sdk_sessions\11223344\acif.dat"), $guestBytes)

            $credAcif = Write-TestSyntheticAcif -BoxName $credBox -AccountName "Player" -LoginType 0 -AppToken "tok_guest_11223344" -AppUid 11223344
            $script:LimpcTokenCache = @{}

            Ensure-BoxEulaAgreedCache $credBox
            Ensure-BoxEulaAgreedCache $guestBox
            $script:LimpcTokenCache = @{}

            (Test-BoxHasSavedLimpcToken $credBox) | Should Be $false
            $decCred = (ConvertFrom-LimpcAcifBytes ([System.IO.File]::ReadAllBytes($credAcif))) | ConvertFrom-Json
            $decCred.last_account.app_token | Should Be ""
            (Test-BoxHasSavedLimpcToken $guestBox) | Should Be $true

            [void](Update-BoxLoginStatus -accName $credBox -status "LOGGED_IN" -reason "" -saveToDisk $true)
            $script:AccountMetaCache = $null
            $reloaded = Get-AccountMeta
            $reloaded[$credBox].BoundUsername | Should Be "implicit@example.com"

            $resCred = Invoke-CredentialLoginForBox $credBox
            $resCred.Reason | Should Not Be "MISSING_CREDENTIALS"
            $resCred.Reason | Should Be "BOX_NOT_RUNNING"

            $resNoCred = Invoke-CredentialLoginForBox $guestBox
            $resNoCred.State | Should Be "FAILED"
            $resNoCred.Reason | Should Be "MISSING_CREDENTIALS"
        }

        Context "Launch-AccountBox Stale Session Cleanup" {
            It "Prevents Guest historical_acc tokens in acif.dat from hijacking EXISTING boxes in Ensure-BoxEulaAgreedCache and Launch-AccountBox" {
                $boxName = "Acc_HistHijack"
                $accDir = Join-Path $AccountsRoot $boxName
                $prodDir = Join-Path $accDir "Profile\.limpc\2104267\prod"
                New-Item -ItemType Directory -Path (Join-Path $accDir "save") -Force | Out-Null
                New-Item -ItemType Directory -Path $prodDir -Force | Out-Null

                $meta = Get-AccountMeta
                $en = Ensure-AccountMetaEntry $meta $boxName
                $en.Username = "owner@example.com"
                $en.Password = "OwnerPass1!"
                $en.OnboardingMode = "EXISTING"
                $en.BoundUsername = ""
                $meta[$boxName] = $en
                Save-AccountMeta $meta

                $histGuestJson = @{
                    auto_login = 1
                    device_id  = "v2test-device-id"
                    historical_acc = @(
                        @{
                            app_uid    = 555666777
                            app_token  = "tok_guest_hist_hijack"
                            account    = "Player"
                            login_type = 0
                        }
                    )
                    last_account = @{
                        app_uid    = 0
                        app_token  = ""
                        account    = ""
                        login_type = 0
                    }
                } | ConvertTo-Json -Depth 5 -Compress

                $acifPath = Join-Path $prodDir "acif.dat"
                [System.IO.File]::WriteAllBytes($acifPath, (ConvertTo-LimpcAcifBytes $histGuestJson))
                $script:LimpcTokenCache = @{}

                Ensure-BoxEulaAgreedCache $boxName
                $dec1 = ConvertFrom-LimpcAcifBytes ([System.IO.File]::ReadAllBytes($acifPath))
                $dec1 | Should Not Match "tok_guest_hist_hijack"
                (Test-BoxHasSavedLimpcToken $boxName) | Should Be $false

                # Re-seed historical_acc guest token and verify Launch-AccountBox clears it cleanly before launch
                [System.IO.File]::WriteAllBytes($acifPath, (ConvertTo-LimpcAcifBytes $histGuestJson))
                $script:LimpcTokenCache = @{}

                Mock Sync-PendingLsDatPatch { return $false }
                Mock Get-RealBoxSaveReport { return @{ AppUid = ""; TargetRoleId = ""; ActiveRoleId = ""; Characters = @(); HasLoginToken = $false } }
                Mock Get-ConfiguredWindowSize { return @{ W = 800; H = 450; Label = "800x450"; KeepGame = $false } }
                Mock Update-AccountLauncherBat {}
                Mock Find-SandboxieStart { return "C:\fake\Start.exe" }
                Mock Ensure-SandboxieBox {}
                Mock Reload-SandboxieConfiguration {}
                Mock Test-SandboxieBoxDefined { return $false }

                $prevChkSbie = $chkUseSandboxie
                try {
                    $chkUseSandboxie = @{ Checked = $true }
                    Launch-AccountBox $boxName $true
                } finally {
                    $chkUseSandboxie = $prevChkSbie
                }

                $script:LimpcTokenCache = @{}
                $dec2 = ConvertFrom-LimpcAcifBytes ([System.IO.File]::ReadAllBytes($acifPath))
                $dec2 | Should Not Match "tok_guest_hist_hijack"
                $dec2 | Should Not Match "555666777"
                (Test-BoxHasSavedLimpcToken $boxName) | Should Be $false
            }
        }

        It "Enforces safe LoginCardLayout coordinates clear of agreeLink and strictly above Guest Login" {
            ($null -ne $script:LoginCardLayout) | Should Be $true
            ([int]$script:LoginCardLayout.AgreementDx -ge -190) | Should Be $true
            ([int]$script:LoginCardLayout.AgreementDx -le -176) | Should Be $true
            ([int]$script:LoginCardLayout.AgreementBottomOff -ge 345) | Should Be $true
            ([int]$script:LoginCardLayout.AgreementBottomOff -le 362) | Should Be $true
            ([int]$script:LoginCardLayout.AgreementBottomOff -ne 321) | Should Be $true
            ([int]$script:LoginCardLayout.SubmitBottomOffset -ge 248) | Should Be $true
            ([int]$script:LoginCardLayout.SubmitBottomOffset -le 275) | Should Be $true
            ([int]$script:LoginCardLayout.PassTabTopY -lt [int]$script:LoginCardLayout.UserTopY) | Should Be $true
            ([int]$script:LoginCardLayout.UserTopY -lt [int]$script:LoginCardLayout.PassTopY) | Should Be $true
        }

        Context "Send-CredentialsToGame Dispatch Routing" {
            Mock Invoke-CredentialLoginForBox { return @{ Ok = $true; State = "LOGGING_IN"; Reason = "SUBMITTED" } }
            Mock Invoke-GuestQuickLoginForBox { return $true }

            It "Routes credentialed boxes (explicit or implicit) to Invoke-CredentialLoginForBox and credential-less boxes to Invoke-GuestQuickLoginForBox" {
                foreach ($rb in @("Acc_RouteExp", "Acc_RouteImp", "Acc_RouteGst")) {
                    New-Item -ItemType Directory -Path (Join-Path $AccountsRoot "$rb\save") -Force | Out-Null
                }
                $meta = Get-AccountMeta
                $bExp = Ensure-AccountMetaEntry $meta "Acc_RouteExp"
                $bExp.Username = "exp@example.com"
                $bExp.Password = "ExpPass1!"
                $bExp.OnboardingMode = "EXISTING"
                $meta["Acc_RouteExp"] = $bExp

                $bImp = Ensure-AccountMetaEntry $meta "Acc_RouteImp"
                $bImp.Username = "imp@example.com"
                $bImp.Password = "ImpPass1!"
                $bImp.OnboardingMode = ""
                $meta["Acc_RouteImp"] = $bImp

                $bGst = Ensure-AccountMetaEntry $meta "Acc_RouteGst"
                $bGst.Username = ""
                $bGst.Password = ""
                $bGst.OnboardingMode = "GUEST"
                $meta["Acc_RouteGst"] = $bGst
                Save-AccountMeta $meta

                [void](Send-CredentialsToGame "Acc_RouteExp")
                [void](Send-CredentialsToGame "Acc_RouteImp")
                Assert-MockCalled Invoke-CredentialLoginForBox -Times 2 -Scope It
                Assert-MockCalled Invoke-GuestQuickLoginForBox -Times 0 -Scope It

                [void](Send-CredentialsToGame "Acc_RouteGst")
                Assert-MockCalled Invoke-GuestQuickLoginForBox -Times 1 -Scope It
                Assert-MockCalled Invoke-CredentialLoginForBox -Times 2 -Scope It
            }
        }
    }

    Describe "Get-BoxCurrentLimpcState Log Detection & Regressions" {
        $fakePid = 999991
        Mock Get-RunningAccountProcesses {
            return @{
                "Acc_Limpc" = @{
                    PID            = 999991
                    Handle         = [IntPtr]::Zero
                    RamMB          = 256
                    StartTimeLocal = [DateTime]::Now.AddMinutes(-20)
                    Proc           = $null
                }
            }
        }

        BeforeEach {
            $boxDir = Join-Path $AccountsRoot "Acc_Limpc"
            if (Test-Path -LiteralPath $boxDir) {
                Remove-TestTempTreeSafely $boxDir
            }
            New-Item -ItemType Directory -Path (Join-Path $boxDir "save") -Force | Out-Null
            New-Item -ItemType Directory -Path (Join-Path $boxDir "Profile\.limpc\prod95fa8d9f035da4e7f4ca8317b3e5\log") -Force | Out-Null
            $script:LimpcStateCache = @{}
            $script:ProcStartTimeByPid[$fakePid] = [DateTime]::Now.AddMinutes(-20)
        }

        It "Detects MainReady and preserves full latestLog path prefix in LoginInitStamp" {
            $ts = [DateTime]::Now.AddSeconds(-5).ToString("yyyy-MM-dd HH:mm:ss.fff")
            $limpcLog = Join-Path $AccountsRoot "Acc_Limpc\save\limpc.log"
            [System.IO.File]::WriteAllText($limpcLog, "[$ts] LIMPCInit ok`r`n[$ts] LimPCEventResult {`"evt_code`":204110,`"url`":`"https://lim-pc.lilithgame.com/#/main`"}`r`n", $utf8NoBom)

            $detailLog = Join-Path $AccountsRoot "Acc_Limpc\Profile\.limpc\prod95fa8d9f035da4e7f4ca8317b3e5\log\log-261207.txt"
            [System.IO.File]::WriteAllText($detailLog, "$ts [OUT]after [GetHistoricalAccount]`r`n", $utf8NoBom)

            $st = Get-BoxCurrentLimpcState "Acc_Limpc" $true
            $st.Page | Should Be "main"
            $st.MainReady | Should Be $true
            $st.LoginInitStamp | Should Match "log-261207\.txt\|"
            $st.HasCaptcha | Should Be $false
            $st.NeedsManualAuth | Should Be $false
        }

        It "Maps 11027 need_captcha and browser CAPTCHA signals to HasCaptcha & MANUAL_AUTH even past 240s (350s)" {
            $tsOld = [DateTime]::Now.AddSeconds(-350).ToString("yyyy-MM-dd HH:mm:ss.fff")
            $detailLog = Join-Path $AccountsRoot "Acc_Limpc\Profile\.limpc\prod95fa8d9f035da4e7f4ca8317b3e5\log\log-261207.txt"
            $browserLog = Join-Path $AccountsRoot "Acc_Limpc\Profile\.limpc\prod95fa8d9f035da4e7f4ca8317b3e5\log\log-browser-261207.txt"

            $dLines = @(
                "$tsOld [IN] [LoginRequest] {}",
                "$tsOld [NEWHTTP] RES => {`"result`":{`"action`":`"login`",`"code`":11027,`"msg`":`"need_captcha`"}}",
                "$tsOld [OUT]before [LoginRequest] {`"func`":`"LoginRequest`",`"result`":{`"code`":11027,`"msg`":`"need_captcha`"}}"
            ) -join "`r`n"
            [System.IO.File]::WriteAllText($detailLog, $dLines, $utf8NoBom)
            [System.IO.File]::WriteAllText($browserLog, "$tsOld LoadUrl https://turing.captcha.gtimg.com/drag_ele.html`r`n", $utf8NoBom)

            $st = Get-BoxCurrentLimpcState "Acc_Limpc" $true
            $st.HasCaptcha | Should Be $true
            $st.NeedsManualAuth | Should Be $true
            $st.ManualAuthKind | Should Be "CAPTCHA"
            $st.AuthErrorCode | Should Be ""
            $st.CaptchaStamp | Should Match "\|.*"
        }

        It "Detects anchored 2FA_CODE route without false-positive on startup config JSON keys" {
            $ts = [DateTime]::Now.AddSeconds(-4).ToString("yyyy-MM-dd HH:mm:ss.fff")
            $detailLog = Join-Path $AccountsRoot "Acc_Limpc\Profile\.limpc\prod95fa8d9f035da4e7f4ca8317b3e5\log\log-261207.txt"

            # Startup config contains login_mobile / lim_pc_realname -> must NOT trigger NeedsManualAuth
            [System.IO.File]::WriteAllText($detailLog, "$ts LoginInit config {`"login_mobile`":1,`"lim_pc_realname`":0}`r`n$ts [OUT]after [GetHistoricalAccount]`r`n", $utf8NoBom)
            $stClean = Get-BoxCurrentLimpcState "Acc_Limpc" $true
            $stClean.NeedsManualAuth | Should Be $false
            $stClean.ManualAuthKind | Should Be ""

            # Anchored SPA verify route -> MUST trigger 2FA_CODE
            [System.IO.File]::WriteAllText($detailLog, "$ts OnNavigateState https://lim-pc.lilithgame.com/#/verify`r`n", $utf8NoBom)
            $st2fa = Get-BoxCurrentLimpcState "Acc_Limpc" $true
            $st2fa.NeedsManualAuth | Should Be $true
            $st2fa.ManualAuthKind | Should Be "2FA_CODE"
        }

        It "Maps terminal auth error code 11025 to AuthErrorCode and detects LoginSucceeded" {
            $ts = [DateTime]::Now.AddSeconds(-3).ToString("yyyy-MM-dd HH:mm:ss.fff")
            $detailLog = Join-Path $AccountsRoot "Acc_Limpc\Profile\.limpc\prod95fa8d9f035da4e7f4ca8317b3e5\log\log-261207.txt"
            [System.IO.File]::WriteAllText($detailLog, "$ts [NEWHTTP] RES => {`"result`":{`"action`":`"login`",`"code`":11025,`"msg`":`"wrong password`"}}`r`n", $utf8NoBom)

            $stErr = Get-BoxCurrentLimpcState "Acc_Limpc" $true
            $stErr.HasCaptcha | Should Be $false
            $stErr.AuthErrorCode | Should Be "INVALID_CREDENTIALS"
            $stErr.LoginSucceeded | Should Be $false

            [System.IO.File]::WriteAllText($detailLog, "$ts LoginSucc close window succ`r`n", $utf8NoBom)
            $stOk = Get-BoxCurrentLimpcState "Acc_Limpc" $true
            $stOk.Page | Should Be "CLOSED"
            $stOk.LoginSucceeded | Should Be $true
        }

        It "Clears HasCaptcha when user solves CAPTCHA (newer browser LoginSucc or newer LoginRequest) and preserves token-bound device_id" {
            $tsCap  = [DateTime]::Now.AddSeconds(-20).ToString("yyyy-MM-dd HH:mm:ss.fff")
            $tsDone = [DateTime]::Now.AddSeconds(-4).ToString("yyyy-MM-dd HH:mm:ss.fff")
            $detailLog  = Join-Path $AccountsRoot "Acc_Limpc\Profile\.limpc\prod95fa8d9f035da4e7f4ca8317b3e5\log\log-261207.txt"
            $browserLog = Join-Path $AccountsRoot "Acc_Limpc\Profile\.limpc\prod95fa8d9f035da4e7f4ca8317b3e5\log\log-browser-261207.txt"

            # Case 1: detail log has 11027 need_captcha, then browser log gets newer LoginSucc -> must NOT stay stuck in HasCaptcha!
            [System.IO.File]::WriteAllText($detailLog, "$tsCap [NEWHTTP] RES => {`"result`":{`"action`":`"login`",`"code`":11027,`"msg`":`"need_captcha`"}}`r`n", $utf8NoBom)
            [System.IO.File]::WriteAllText($browserLog, "$tsCap LoadUrl https://turing.captcha.gtimg.com/drag_ele.html`r`n$tsDone LoginSucc`r`n", $utf8NoBom)
            $stSolved = Get-BoxCurrentLimpcState "Acc_Limpc" $true
            $stSolved.LoginSucceeded | Should Be $true
            $stSolved.HasCaptcha | Should Be $false
            $stSolved.NeedsManualAuth | Should Be $false
            $stSolved.Page | Should Be "CLOSED"

            # Case 2: detail log has 11027 followed by newer [IN] [LoginRequest] -> must NOT re-flag old 11027
            [System.IO.File]::WriteAllText($browserLog, "", $utf8NoBom)
            $dAfter = @(
                "$tsCap [NEWHTTP] RES => {`"result`":{`"action`":`"login`",`"code`":11027,`"msg`":`"need_captcha`"}}",
                "$tsDone [IN] [LoginRequest] {`"login_mode`":2}"
            ) -join "`r`n"
            [System.IO.File]::WriteAllText($detailLog, $dAfter, $utf8NoBom)
            $stSubmit = Get-BoxCurrentLimpcState "Acc_Limpc" $true
            $stSubmit.HasCaptcha | Should Be $false

            # Case 3: Repair-LimpcSessionJson must NOT mutate an existing non-empty device_id on a valid token-bearing session
            $tokJson = '{"auto_login":1,"confirmed_eula":["{\"eula_id\":\"lilith_gl_en\",\"eula_version\":2022031101}"],"device_id":"ORIGINAL-SDK-DEV-ID","last_account":{"app_uid":12345678,"app_token":"tok_keep_bound_dev_999","account":"u@test.com","login_type":1}}'
            $repKeep = Repair-LimpcSessionJson $tokJson "DIFFERENT-BOX-IDFA" "lilith_gl_en" 2022031101L
            $repKeep.HasToken | Should Be $true
            $repKeep.Changed | Should Be $false
            $repObj = $repKeep.Json | ConvertFrom-Json
            $repObj.device_id | Should Be "ORIGINAL-SDK-DEV-ID"

            # Case 4: Auto-login via saved token (LoginStart code:0 + loginSuccessToast followed by toast's GetHistoricalAccount) must still resolve LoginSucceeded=true
            $dToast = @(
                "$tsCap [OUT]before [/park/v1/login/LoginStart] {`"code`":0,`"data`":{`"app_token`":`"******`"}}",
                "$tsDone CallbackEvent called, {`"data`":{`"url`":`"https://lim-pc.lilithgame.com/#/loginSuccessToast?lang=en`"}}",
                "$tsDone [OUT]after [GetHistoricalAccount]"
            ) -join "`r`n"
            [System.IO.File]::WriteAllText($detailLog, $dToast, $utf8NoBom)
            $stToast = Get-BoxCurrentLimpcState "Acc_Limpc" $true
            $stToast.LoginSucceeded | Should Be $true
            $stToast.Page | Should Be "CLOSED"
        }

        It "Returns LoginSucceeded=false and AuthErrorCode=INVALID_CREDENTIALS when same-process prior LoginSucc is followed by newer LoginRequest 11025" {
            $tsPrev = [DateTime]::Now.AddSeconds(-15).ToString("yyyy-MM-dd HH:mm:ss.fff")
            $tsNew  = [DateTime]::Now.AddSeconds(-3).ToString("yyyy-MM-dd HH:mm:ss.fff")
            $detailLog = Join-Path $AccountsRoot "Acc_Limpc\Profile\.limpc\prod95fa8d9f035da4e7f4ca8317b3e5\log\log-261207.txt"
            $lines = @(
                "$tsPrev LoginSucc close window succ",
                "$tsNew [OUT]after [GetHistoricalAccount]",
                "$tsNew [IN] [LoginRequest] {}",
                "$tsNew [NEWHTTP] RES => {`"result`":{`"action`":`"login`",`"code`":11025,`"msg`":`"wrong password`"}}"
            ) -join "`r`n"
            [System.IO.File]::WriteAllText($detailLog, $lines, $utf8NoBom)

            $st = Get-BoxCurrentLimpcState "Acc_Limpc" $true
            $st.LoginSucceeded | Should Be $false
            $st.AuthErrorCode | Should Be "INVALID_CREDENTIALS"
            $st.Page | Should Not Be "CLOSED"
        }

        It "Does NOT treat evt_code 204109 or browser destroyed as LoginSucceeded and still scans detail log for 11401 when CLOSED" {
            $ts = [DateTime]::Now.AddSeconds(-3).ToString("yyyy-MM-dd HH:mm:ss.fff")
            $limpcLog = Join-Path $AccountsRoot "Acc_Limpc\save\limpc.log"
            $detailLog = Join-Path $AccountsRoot "Acc_Limpc\Profile\.limpc\prod95fa8d9f035da4e7f4ca8317b3e5\log\log-261208.txt"

            # Case 1: 204109 + browser destroyed with no success marker
            [System.IO.File]::WriteAllText($limpcLog, "[$ts] LimPCEventResult {`"evt_code`":204109}`r`n", $utf8NoBom)
            [System.IO.File]::WriteAllText($detailLog, "$ts [OUT]after [GetHistoricalAccount]`r`n$ts browser destroyed, req_id=101, browser_id=1`r`n", $utf8NoBom)
            $stClosedOnly = Get-BoxCurrentLimpcState "Acc_Limpc" $true
            $stClosedOnly.Page | Should Be "CLOSED"
            $stClosedOnly.LoginSucceeded | Should Be $false

            # Case 2: 204109 + browser destroyed following 11401 validate_lilith_account_pass_fail
            $dErrLines = @(
                "$ts [IN] [LoginRequest] {`"login_mode`":4}",
                "$ts [NEWHTTP] RES => {`"result`":{`"action`":`"login`",`"code`":11401,`"msg`":`"validate_lilith_account_pass_fail`"}}",
                "$ts [OUT]before [LoginRequest] {`"func`":`"LoginRequest`",`"result`":{`"code`":11401,`"msg`":`"validate_lilith_account_pass_fail`"}}",
                "$ts browser destroyed, req_id=101, browser_id=1"
            ) -join "`r`n"
            [System.IO.File]::WriteAllText($detailLog, $dErrLines, $utf8NoBom)
            $st11401 = Get-BoxCurrentLimpcState "Acc_Limpc" $true
            $st11401.LoginSucceeded | Should Be $false
            $st11401.AuthErrorCode | Should Be "INVALID_CREDENTIALS"
            $st11401.AuthErrorMsg | Should Match "11401"
        }

        It "Does NOT misclassify 11401 combined with verifycode_funnel as NeedsManualAuth" {
            $ts = [DateTime]::Now.AddSeconds(-3).ToString("yyyy-MM-dd HH:mm:ss.fff")
            $detailLog = Join-Path $AccountsRoot "Acc_Limpc\Profile\.limpc\prod95fa8d9f035da4e7f4ca8317b3e5\log\log-261208.txt"
            $lines = @(
                "$ts [IN] [LoginRequest] {`"login_mode`":4}",
                "$ts {`"event_name`":`"verifycode_funnel`",`"action`":`"click_submit`"}",
                "$ts [NEWHTTP] RES => {`"result`":{`"action`":`"login`",`"code`":11401,`"msg`":`"validate_lilith_account_pass_fail`"}}"
            ) -join "`r`n"
            [System.IO.File]::WriteAllText($detailLog, $lines, $utf8NoBom)

            $st = Get-BoxCurrentLimpcState "Acc_Limpc" $true
            $st.AuthErrorCode | Should Be "INVALID_CREDENTIALS"
            $st.NeedsManualAuth | Should Be $false
            $st.ManualAuthKind | Should Be ""
            $st.LoginSucceeded | Should Be $false
        }

        It "Parses LastLoginMode and LastClickStartType regardless of JSON key order or escaped quotes, keeping only the latest event" {
            $ts1 = [DateTime]::Now.AddSeconds(-8).ToString("yyyy-MM-dd HH:mm:ss.fff")
            $ts2 = [DateTime]::Now.AddSeconds(-3).ToString("yyyy-MM-dd HH:mm:ss.fff")
            $detailLog = Join-Path $AccountsRoot "Acc_Limpc\Profile\.limpc\prod95fa8d9f035da4e7f4ca8317b3e5\log\log-261208.txt"

            $linesPassLatest = @(
                "$ts1 [OUT]after [GetHistoricalAccount]",
                "$ts1 {`"type`":1,`"event_name`":`"clickStart`"}",
                "$ts1 [IN] [LoginRequest] {`"login_mode`":1,`"account`":`"old@example.com`"}",
                "$ts2 {`"event_name`":`"clickStart`",`"ext`":`"{\`"type\`":2,\`"tab\`":\`"pass\`"}`"}",
                "$ts2 [IN] [LoginRequest] {`"account`":`"user@example.com`",`"login_mode`":4}"
            ) -join "`r`n"
            [System.IO.File]::WriteAllText($detailLog, $linesPassLatest, $utf8NoBom)

            $stPass = Get-BoxCurrentLimpcState "Acc_Limpc" $true
            $stPass.LoginAttemptedInSession | Should Be $true
            $stPass.LastLoginMode | Should Be 4
            $stPass.LastClickStartType | Should Be 2

            $linesCodeLatest = @(
                "$ts1 [OUT]after [GetHistoricalAccount]",
                "$ts1 {`"event_name`":`"clickStart`",`"ext`":`"{\`"type\`":2}`"}",
                "$ts1 [IN] [LoginRequest] {`"login_mode`":4}",
                "$ts2 {`"source`":`"sdk`",`"type`":1,`"event_name`":`"clickStart`"}",
                "$ts2 [IN] [LoginRequest] {`"login_mode`":1}"
            ) -join "`r`n"
            [System.IO.File]::WriteAllText($detailLog, $linesCodeLatest, $utf8NoBom)

            $stCode = Get-BoxCurrentLimpcState "Acc_Limpc" $true
            $stCode.LoginAttemptedInSession | Should Be $true
            $stCode.LastLoginMode | Should Be 1
            $stCode.LastClickStartType | Should Be 1
        }

        It "Keeps MainReady false when LoginInit is present without GetHistoricalAccount completion" {
            $tsInit = [DateTime]::Now.AddSeconds(-5).ToString("yyyy-MM-dd HH:mm:ss.fff")
            $tsDone = [DateTime]::Now.AddSeconds(-3).ToString("yyyy-MM-dd HH:mm:ss.fff")
            $limpcLog = Join-Path $AccountsRoot "Acc_Limpc\save\limpc.log"
            $detailLog = Join-Path $AccountsRoot "Acc_Limpc\Profile\.limpc\prod95fa8d9f035da4e7f4ca8317b3e5\log\log-261208.txt"

            [System.IO.File]::WriteAllText($limpcLog, "[$tsInit] LIMPCInit ok`r`n[$tsInit] LimPCEventResult {`"evt_code`":204110,`"url`":`"https://lim-pc.lilithgame.com/#/main`"}`r`n", $utf8NoBom)
            [System.IO.File]::WriteAllText($detailLog, "$tsInit LoginInit config {`"login_mobile`":1,`"lim_pc_realname`":0}`r`n", $utf8NoBom)

            $stBefore = Get-BoxCurrentLimpcState "Acc_Limpc" $true
            $stBefore.MainReady | Should Be $false

            [System.IO.File]::AppendAllText($detailLog, "$tsDone [OUT]after [GetHistoricalAccount]`r`n", $utf8NoBom)
            $stAfter = Get-BoxCurrentLimpcState "Acc_Limpc" $true
            $stAfter.MainReady | Should Be $true
        }
    }

    Describe "Login State Machine, Persistence Round-Trip & Guest Compatibility" {
        It "Transitions PENDING -> LAUNCHING -> LOGGING_IN -> MANUAL_AUTH -> LOGGED_IN and LOGGING_IN -> FAILED with disk round-trip" {
            $boxName = "Acc_20"
            New-Item -ItemType Directory -Path (Join-Path $AccountsRoot "$boxName\save") -Force | Out-Null
            $meta = Get-AccountMeta
            $en = Ensure-AccountMetaEntry $meta $boxName
            $en.Username = "stateuser@example.com"
            $en.Password = "StatePass1!"
            $en.OnboardingMode = "EXISTING"
            $en.BoundUsername = ""
            $en.LoginStatus = "PENDING"
            $meta[$boxName] = $en
            Save-AccountMeta $meta

            foreach ($pair in @(
                @{ S = "LAUNCHING"; R = "Starting MASS.exe" },
                @{ S = "LOGGING_IN"; R = "Submitting credentials" },
                @{ S = "MANUAL_AUTH"; R = "CAPTCHA" },
                @{ S = "LOGGED_IN"; R = "" }
            )) {
                [void](Update-BoxLoginStatus -accName $boxName -status $pair.S -reason $pair.R -saveToDisk $true)
                $script:AccountMetaCache = $null
                $reloaded = Get-AccountMeta
                $reloaded[$boxName].LoginStatus | Should Be $pair.S
                $reloaded[$boxName].LoginStatusReason | Should Be $pair.R
            }
            ($reloaded[$boxName].LastLoginUtc.Length -gt 0) | Should Be $true

            $mBind = Get-AccountMeta
            $mBind[$boxName].BoundUsername = "stateuser@example.com"
            Save-AccountMeta $mBind
            [void](Update-BoxLoginStatus -accName $boxName -status "FAILED" -reason "INVALID_CREDENTIALS" -saveToDisk $true)
            $script:AccountMetaCache = $null
            $reloadedFail = Get-AccountMeta
            $reloadedFail[$boxName].LoginStatus | Should Be "FAILED"
            $reloadedFail[$boxName].LoginStatusReason | Should Be "INVALID_CREDENTIALS"
            $reloadedFail[$boxName].BoundUsername | Should Be "stateuser@example.com"

            if (-not $script:BoxLoginRuntime) { $script:BoxLoginRuntime = @{} }
            $script:BoxLoginRuntime[$boxName] = @{
                Attempts       = 2
                LastAttemptUtc = [DateTime]::UtcNow
                LoginInitStamp = "STALE_STAMP"
                NoticeKey      = "STALE_NOTICE"
                LastAuthError  = "INVALID_CREDENTIALS"
            }
            [void](Update-BoxLoginStatus -accName $boxName -status "PENDING" -reason "" -saveToDisk $true)
            $script:BoxLoginRuntime[$boxName].Attempts | Should Be 0
            $script:BoxLoginRuntime[$boxName].Status | Should Be "PENDING"
        }

        It "Preserves legacy Guest accounts_meta.json entries via Ensure-AccountMetaEntry and Get-AccountMeta" {
            $guestBox = "Acc_1"
            New-Item -ItemType Directory -Path (Join-Path $AccountsRoot "$guestBox\save") -Force | Out-Null
            $legacyJson = @{
                Acc_1 = @{
                    Label = "GuestLegacy"
                    Username = ""
                    Password = ""
                    Phone = ""
                    PhoneVerified = $false
                    LastOtp = ""
                    Proxy = ""
                    Idfa = "v2legacy-idfa"
                    Gid = "legacygid"
                    InstallId = "legacyinst"
                    SelectedRoleId = "12345"
                    SelectedServerId = "3121"
                    OnboardingMode = "GUEST"
                    StarterCivId = 6
                    TargetKingdom = "4121"
                    TargetZone = 3
                }
            } | ConvertTo-Json -Depth 4
            [System.IO.File]::WriteAllText($MetaFile, $legacyJson, $utf8NoBom)
            $script:AccountMetaCache = $null

            $meta = Get-AccountMeta
            $en = Ensure-AccountMetaEntry $meta $guestBox
            $en.OnboardingMode | Should Be "GUEST"
            $en.SelectedRoleId | Should Be "12345"
            $en.BoundUsername | Should Be ""
            $en.LoginStatus | Should Be ""
            $en.LoginStatusReason | Should Be ""
            $en.LastLoginUtc | Should Be ""
            (Test-IsBoxGuestAutoAccount $en) | Should Be $true
        }
    }

    Describe "Lilith SDK Visual State Parsing & Click Plan Geometry" {
        It "Parses DETECTED CODE_LOGIN, DETECTED PASS_LOGIN, and UNAVAILABLE visual states" {
            $vCode = Parse-LoginCardVisualState "DETECTED|CODE_LOGIN|290|10|750|668|95|176|404|1040|660"
            $vCode.CardDetected | Should Be $true
            $vCode.ActiveTab | Should Be "CODE_LOGIN"
            $vCode.CardLeft | Should Be 290
            $vCode.CardTop | Should Be 10
            $vCode.CardRight | Should Be 750
            $vCode.CardBottom | Should Be 668
            $vCode.PassTabDx | Should Be 95
            $vCode.PassTabY | Should Be 176
            $vCode.SubmitY | Should Be 404
            $vCode.W | Should Be 1040
            $vCode.H | Should Be 660

            $vPass = Parse-LoginCardVisualState "DETECTED|PASS_LOGIN|290|10|750|668|94|186|412|1040|660"
            $vPass.CardDetected | Should Be $true
            $vPass.ActiveTab | Should Be "PASS_LOGIN"
            $vPass.PassTabDx | Should Be 94
            $vPass.PassTabY | Should Be 186
            $vPass.SubmitY | Should Be 412

            foreach ($rawUnavail in @("UNAVAILABLE|UNKNOWN|0|0|0|0|0|0|0|0|0", "", $null, "GARBAGE")) {
                $vUn = Parse-LoginCardVisualState $rawUnavail
                $vUn.CardDetected | Should Be $false
                $vUn.ActiveTab | Should Be "UNKNOWN"
            }
        }

        It "Computes responsive scale, card bounds, and PassTabProbeYs across 1280x720, 800x600, 420x660, and 360x600 viewports" {
            $p1280 = Get-LoginCardClickPlan 1280 720
            $p1280.Scale | Should Be 1.0
            $p1280.CardTop | Should Be 30
            $p1280.CardBottom | Should Be 690
            $p1280.PassTabDx | Should Be 95
            $p1280.PassTabY | Should Be 206
            $p1280.UserY | Should Be 261
            $p1280.PassY | Should Be 329
            $p1280.AgreementY | Should Be 337
            $p1280.SubmitY | Should Be 434
            $p1280.PassTabProbeYs.Count | Should Be 3
            ($p1280.PassTabProbeYs -contains 206) | Should Be $true
            ($p1280.PassTabProbeYs -contains 188) | Should Be $true
            ($p1280.PassTabProbeYs -contains 222) | Should Be $true

            $p800 = Get-LoginCardClickPlan 800 600
            $p800.Scale | Should Be 1.0
            $p800.CardTop | Should Be 0
            $p800.CardBottom | Should Be 600
            $p800.PassTabY | Should Be 176
            $p800.UserY | Should Be 231
            $p800.PassY | Should Be 299
            $p800.AgreementY | Should Be 247
            $p800.SubmitY | Should Be 344

            $p420 = Get-LoginCardClickPlan 420 660
            $expScale420 = (420 * 0.95) / 460.0
            ([Math]::Abs($p420.Scale - $expScale420) -lt 0.001) | Should Be $true
            $p420.PassTabDx | Should Be ([int][Math]::Round(95 * $expScale420))
            $p420.PassTabY | Should Be ([int][Math]::Round(176 * $expScale420))
            ($p420.PassTabY -lt $p420.UserY) | Should Be $true
            ($p420.UserY -lt $p420.PassY) | Should Be $true

            $p360 = Get-LoginCardClickPlan 360 600
            $p360.Scale | Should Be 0.9
            $p360.PassTabDx | Should Be 86
            $p360.PassTabY | Should Be 158
            $p360.UserY | Should Be 208
            $p360.PassY | Should Be 269
            $p360.PassTabProbeYs.Count | Should Be 3
        }

        It "Applies DPI CardRight minus CardLeft scaling and propagates deltaY to UserY and PassY for 1-line and 3-line subtitles" {
            $visDpi = @{
                CardDetected = $true
                ActiveTab    = "CODE_LOGIN"
                CardLeft     = 175
                CardTop      = 20
                CardRight    = 750
                CardBottom   = 700
                PassTabDx    = 119
                PassTabY     = 240
                SubmitY      = 420
                W            = 925
                H            = 720
            }
            $pDpi = Get-LoginCardClickPlan 925 720 $visDpi
            ([Math]::Abs($pDpi.Scale - 1.25) -lt 0.001) | Should Be $true
            $pDpi.CardTop | Should Be 20
            $pDpi.CardBottom | Should Be 700
            $pDpi.PassTabDx | Should Be 119
            $pDpi.PassTabY | Should Be 240
            $pDpi.SubmitY | Should Be 420
            $pDpi.UserY | Should Be (20 + [int][Math]::Round(231 * 1.25))
            $pDpi.PassY | Should Be (20 + [int][Math]::Round(299 * 1.25))
            $pDpi.AgreementY | Should Be (700 - [int][Math]::Round(353 * 1.25))

            # 1-line subtitle (PassTabY shifted -18px from 176 -> 158 at 1040x660)
            $p1Line = Get-LoginCardClickPlan 1040 660 $null 158
            $p1Line.PassTabY | Should Be 158
            $p1Line.UserY | Should Be 213
            $p1Line.PassY | Should Be 281

            # 3-line subtitle (PassTabY shifted +16px from 176 -> 192 via visualInfo)
            $vis3Line = @{
                CardDetected = $true
                ActiveTab    = "PASS_LOGIN"
                CardLeft     = 290
                CardTop      = 0
                CardRight    = 750
                CardBottom   = 660
                PassTabDx    = 95
                PassTabY     = 192
                SubmitY      = 404
                W            = 1040
                H            = 660
            }
            $p3Line = Get-LoginCardClickPlan 1040 660 $vis3Line
            $p3Line.PassTabY | Should Be 192
            $p3Line.UserY | Should Be 247
            $p3Line.PassY | Should Be 315
        }
    }

    Describe "PassLogin Tab Switch Verification (Invoke-EnsurePassLoginTabForBox)" {
        $script:TabSpy = @{
            Clicks   = New-Object System.Collections.ArrayList
            VisSeq   = @()
            VisIndex = 0
        }

        Mock Invoke-ClickLoginCardPixel {
            param($hwnd, $dxFromCenter, $yFromTop, $cefHwnd)
            [void]$script:TabSpy.Clicks.Add(@{ Dx = [int]$dxFromCenter; Y = [int]$yFromTop })
            return $true
        }

        Mock Parse-LoginCardVisualState {
            param($raw)
            $idx = [int]$script:TabSpy.VisIndex
            $seq = $script:TabSpy.VisSeq
            $script:TabSpy.VisIndex = $idx + 1
            if ($seq -and $seq.Count -gt 0) {
                if ($idx -lt $seq.Count) { return $seq[$idx] }
                return $seq[$seq.Count - 1]
            }
            return @{ CardDetected = $false; ActiveTab = "UNKNOWN"; CardLeft = 0; CardTop = 0; CardRight = 0; CardBottom = 0; PassTabDx = 0; PassTabY = 0; SubmitY = 0; W = 0; H = 0 }
        }

        BeforeEach {
            $script:TabSpy.Clicks.Clear()
            $script:TabSpy.VisSeq = @()
            $script:TabSpy.VisIndex = 0
        }

        It "Succeeds immediately with zero clicks when visual state is already PASS_LOGIN" {
            $script:TabSpy.VisSeq = @(
                @{ CardDetected = $true; ActiveTab = "PASS_LOGIN"; CardLeft = 290; CardTop = 0; CardRight = 750; CardBottom = 660; PassTabDx = 95; PassTabY = 176; SubmitY = 404; W = 1040; H = 660 }
            )
            $res = Invoke-EnsurePassLoginTabForBox "Acc_Tab1" ([IntPtr]::Zero) ([IntPtr]::Zero) 1040 660 0
            $res.Ok | Should Be $true
            $res.ActiveTab | Should Be "PASS_LOGIN"
            $script:TabSpy.Clicks.Count | Should Be 0
            $res.Plan.UserY | Should Be 231
            $res.Plan.PassY | Should Be 299
        }

        It "Clicks PassTab on CODE_LOGIN, verifies switch to PASS_LOGIN, and returns updated Plan with deltaY" {
            $script:TabSpy.VisSeq = @(
                @{ CardDetected = $true; ActiveTab = "CODE_LOGIN"; CardLeft = 290; CardTop = 0; CardRight = 750; CardBottom = 660; PassTabDx = 95; PassTabY = 192; SubmitY = 404; W = 1040; H = 660 },
                @{ CardDetected = $true; ActiveTab = "PASS_LOGIN"; CardLeft = 290; CardTop = 0; CardRight = 750; CardBottom = 660; PassTabDx = 95; PassTabY = 192; SubmitY = 404; W = 1040; H = 660 }
            )
            $res = Invoke-EnsurePassLoginTabForBox "Acc_Tab2" ([IntPtr]::Zero) ([IntPtr]::Zero) 1040 660 0
            $res.Ok | Should Be $true
            $res.ActiveTab | Should Be "PASS_LOGIN"
            $script:TabSpy.Clicks.Count | Should Be 1
            $script:TabSpy.Clicks[0].Dx | Should Be 95
            $script:TabSpy.Clicks[0].Y | Should Be 192
            $res.Plan.UserY | Should Be 247
            $res.Plan.PassY | Should Be 315
        }

        It "Recovers via PassTabProbeYs when initial PassTab Y misses and fails with PASS_TAB_NOT_ACTIVE when all probes stay CODE_LOGIN" {
            # Recovers on 2nd candidate (158)
            $script:TabSpy.VisSeq = @(
                @{ CardDetected = $true; ActiveTab = "CODE_LOGIN"; CardLeft = 290; CardTop = 0; CardRight = 750; CardBottom = 660; PassTabDx = 95; PassTabY = 176; SubmitY = 404; W = 1040; H = 660 },
                @{ CardDetected = $true; ActiveTab = "CODE_LOGIN"; CardLeft = 290; CardTop = 0; CardRight = 750; CardBottom = 660; PassTabDx = 95; PassTabY = 176; SubmitY = 404; W = 1040; H = 660 },
                @{ CardDetected = $true; ActiveTab = "PASS_LOGIN"; CardLeft = 290; CardTop = 0; CardRight = 750; CardBottom = 660; PassTabDx = 95; PassTabY = 158; SubmitY = 404; W = 1040; H = 660 }
            )
            $resWin = Invoke-EnsurePassLoginTabForBox "Acc_Tab3" ([IntPtr]::Zero) ([IntPtr]::Zero) 1040 660 0
            $resWin.Ok | Should Be $true
            $resWin.ActiveTab | Should Be "PASS_LOGIN"
            $script:TabSpy.Clicks.Count | Should Be 2
            $script:TabSpy.Clicks[0].Y | Should Be 176
            $script:TabSpy.Clicks[1].Y | Should Be 158
            $resWin.Plan.UserY | Should Be 213
            $resWin.Plan.PassY | Should Be 281

            # Stuck on CODE_LOGIN across all probes
            $script:TabSpy.Clicks.Clear()
            $script:TabSpy.VisIndex = 0
            $script:TabSpy.VisSeq = @(
                @{ CardDetected = $true; ActiveTab = "CODE_LOGIN"; CardLeft = 290; CardTop = 0; CardRight = 750; CardBottom = 660; PassTabDx = 95; PassTabY = 176; SubmitY = 404; W = 1040; H = 660 }
            )
            $resFail = Invoke-EnsurePassLoginTabForBox "Acc_Tab3" ([IntPtr]::Zero) ([IntPtr]::Zero) 1040 660 0
            $resFail.Ok | Should Be $false
            $resFail.ActiveTab | Should Be "CODE_LOGIN"
            $resFail.Reason | Should Be "PASS_TAB_NOT_ACTIVE"
            $script:TabSpy.Clicks.Count | Should Be 3
        }

        It "Cycles PassTabProbeYs using probeIndex when visual inspection is UNAVAILABLE and propagates deltaY" {
            $script:TabSpy.VisSeq = @(
                @{ CardDetected = $false; ActiveTab = "UNKNOWN"; CardLeft = 0; CardTop = 0; CardRight = 0; CardBottom = 0; PassTabDx = 0; PassTabY = 0; SubmitY = 0; W = 0; H = 0 }
            )
            $expectedProbes = @(176, 158, 192)
            $expectedUsers  = @(231, 213, 247)
            $expectedPasses = @(299, 281, 315)
            for ($pi = 0; $pi -lt 3; $pi++) {
                $script:TabSpy.Clicks.Clear()
                $script:TabSpy.VisIndex = 0
                $resUn = Invoke-EnsurePassLoginTabForBox "Acc_TabUn" ([IntPtr]::Zero) ([IntPtr]::Zero) 1040 660 $pi
                $resUn.Ok | Should Be $true
                $resUn.ActiveTab | Should Be "UNKNOWN"
                $script:TabSpy.Clicks.Count | Should Be 1
                $script:TabSpy.Clicks[0].Dx | Should Be 95
                $script:TabSpy.Clicks[0].Y | Should Be $expectedProbes[$pi]
                $resUn.Plan.UserY | Should Be $expectedUsers[$pi]
                $resUn.Plan.PassY | Should Be $expectedPasses[$pi]
            }
        }
    }

    Describe "Credential Login Flow, Agreement Preservation & Blind Retry (Invoke-CredentialLoginForBox)" {
        $script:CredSpy = @{
            Clicks           = New-Object System.Collections.ArrayList
            GameHwnd         = [IntPtr]::Zero
            DummyForm        = $null
            EnsureMode       = "PASS"
            EnsureCalls      = 0
            EnsureFailOnCall = 0
            LastProbeIndex   = -1
            LimpcState       = $null
            PrevBgInput      = $false
        }

        Mock Get-RunningAccountProcesses {
            return @{
                "Acc_CredTest" = @{
                    PID            = 999992
                    Handle         = $script:CredSpy.GameHwnd
                    RamMB          = 256
                    StartTimeLocal = [DateTime]::Now.AddMinutes(-5)
                    Proc           = $null
                }
                "Acc_GuestIntact" = @{
                    PID            = 999993
                    Handle         = $script:CredSpy.GameHwnd
                    RamMB          = 256
                    StartTimeLocal = [DateTime]::Now.AddMinutes(-5)
                    Proc           = $null
                }
            }
        }

        Mock Test-BoxHasSavedLimpcToken { return $false }

        Mock Get-BoxCurrentLimpcState {
            param($accName, $forceRefresh)
            $base = @{
                Page                    = "main"
                MainReady               = $true
                HasLiveWindow           = $true
                LoginAttemptedInSession = $false
                LoginInitStamp          = "log-261208.txt|READY"
                ModalSignature          = ""
                HasCaptcha              = $false
                CaptchaStamp            = ""
                NeedsManualAuth         = $false
                ManualAuthKind          = ""
                LoginSucceeded          = $false
                AuthErrorCode           = ""
                AuthErrorMsg            = ""
                CefHwnd                 = [IntPtr]::Zero
                GameHwnd                = $script:CredSpy.GameHwnd
                LastLoginMode           = 0
                LastClickStartType      = 0
            }
            if ($script:CredSpy.LimpcState) {
                foreach ($k in $script:CredSpy.LimpcState.Keys) {
                    $base[$k] = $script:CredSpy.LimpcState[$k]
                }
            }
            return $base
        }

        Mock Invoke-ClickLoginCardPixel {
            param($hwnd, $dxFromCenter, $yFromTop, $cefHwnd)
            [void]$script:CredSpy.Clicks.Add(@{ Dx = [int]$dxFromCenter; Y = [int]$yFromTop })
            return $true
        }

        Mock Invoke-ClickNormalizedForeground {
            param($hwnd, $nx, $ny, $cefHwnd)
            return $true
        }

        BeforeEach {
            $script:CredSpy.PrevBgInput = [RoKWin32]::UseBackgroundInput
            [RoKWin32]::UseBackgroundInput = $true

            $f = New-Object System.Windows.Forms.Form
            $f.FormBorderStyle = "None"
            $f.ShowInTaskbar = $false
            $f.ClientSize = New-Object System.Drawing.Size(1040, 660)
            $script:CredSpy.DummyForm = $f
            $script:CredSpy.GameHwnd = $f.Handle

            $script:CredSpy.Clicks.Clear()
            $script:CredSpy.EnsureMode = "PASS"
            $script:CredSpy.EnsureCalls = 0
            $script:CredSpy.EnsureFailOnCall = 0
            $script:CredSpy.LastProbeIndex = -1
            $script:CredSpy.LimpcState = $null

            $script:BoxLoginRuntime = @{}
            $script:SdkReadmeCheckedStamp = @{}
            $script:SdkCaptchaNoticeStamp = @{}
            $script:LimpcStateCache = @{}
            $script:LimpcTokenCache = @{}
            $script:LastCredentialSubmitUtc = [DateTime]::MinValue
            $script:CapturedTestLogs.Clear()

            foreach ($bn in @("Acc_CredTest", "Acc_GuestIntact")) {
                $bDir = Join-Path $AccountsRoot "$bn\save"
                if (Test-Path -LiteralPath (Join-Path $AccountsRoot $bn)) {
                    Remove-TestTempTreeSafely (Join-Path $AccountsRoot $bn)
                }
                New-Item -ItemType Directory -Path $bDir -Force | Out-Null
            }

            $meta = Get-AccountMeta
            $ec = Ensure-AccountMetaEntry $meta "Acc_CredTest"
            $ec.Username = "creduser@example.com"
            $ec.Password = "SuperSecretPass99!"
            $ec.OnboardingMode = "EXISTING"
            $ec.LoginStatus = "PENDING"
            $meta["Acc_CredTest"] = $ec

            $eg = Ensure-AccountMetaEntry $meta "Acc_GuestIntact"
            $eg.Username = ""
            $eg.Password = ""
            $eg.OnboardingMode = "GUEST"
            $eg.LoginStatus = ""
            $meta["Acc_GuestIntact"] = $eg
            Save-AccountMeta $meta
        }

        AfterEach {
            [RoKWin32]::UseBackgroundInput = $script:CredSpy.PrevBgInput
            if ($script:CredSpy.DummyForm) {
                try { $script:CredSpy.DummyForm.Dispose() } catch {}
                $script:CredSpy.DummyForm = $null
                $script:CredSpy.GameHwnd = [IntPtr]::Zero
            }
        }

        Context "Tab Switch Failure Guard (Always PASS_TAB_NOT_ACTIVE)" {
            It "Aborts without typing password or marking LOGGING_IN on PASS_TAB_NOT_ACTIVE and transitions to FAILED after 3 failures" {
                Mock Invoke-EnsurePassLoginTabForBox {
                    param($accName, $hwnd, $cefHwnd, $cefW, $cefH, $probeIndex)
                    $script:CredSpy.EnsureCalls++
                    $plan = Get-LoginCardClickPlan $cefW $cefH
                    return @{ Ok = $false; ActiveTab = "CODE_LOGIN"; Reason = "PASS_TAB_NOT_ACTIVE"; Visual = $null; Plan = $plan }
                }

                $r1 = Invoke-CredentialLoginForBox "Acc_CredTest"
                $r1.Ok | Should Be $false
                $r1.State | Should Be "LAUNCHING"
                $r1.Reason | Should Be "PASS_TAB_NOT_ACTIVE"
                $script:BoxLoginRuntime["Acc_CredTest"].TabSwitchFailures | Should Be 1
                [int]$script:BoxLoginRuntime["Acc_CredTest"].Attempts | Should Be 0

                $r2 = Invoke-CredentialLoginForBox "Acc_CredTest"
                $r2.Ok | Should Be $false
                $r2.State | Should Be "LAUNCHING"
                $r2.Reason | Should Be "PASS_TAB_NOT_ACTIVE"
                $script:BoxLoginRuntime["Acc_CredTest"].TabSwitchFailures | Should Be 2

                $r3 = Invoke-CredentialLoginForBox "Acc_CredTest"
                $r3.Ok | Should Be $false
                $r3.State | Should Be "FAILED"
                $r3.Reason | Should Be "PASS_TAB_SWITCH_FAILED"

                $script:AccountMetaCache = $null
                $mAfter = Get-AccountMeta
                $mAfter["Acc_CredTest"].LoginStatus | Should Be "FAILED"
                $mAfter["Acc_CredTest"].LoginStatusReason | Should Be "PASS_TAB_SWITCH_FAILED"

                # Never clicked User (0, 231), Pass (-30, 299), or Submit (0, 404)
                $typedClicks = @($script:CredSpy.Clicks | Where-Object { $_.Dx -eq 0 -or $_.Dx -eq -30 })
                $typedClicks.Count | Should Be 0

                foreach ($lg in $script:CapturedTestLogs) {
                    $lg.Msg | Should Not Match "SuperSecretPass99!"
                }
            }
        }

        Context "Agreement Stamp Preservation Across PASS_TAB_NOT_ACTIVE Retry" {
            It "Preserves SdkReadmeCheckedStamp across PASS_TAB_NOT_ACTIVE retry without re-clicking Agreement" {
                # Step 1 succeeds, Step 2 clicks Agreement & sets SdkReadmeCheckedStamp, Step 3 re-verify fails on call #2 -> aborts cleanly
                # Retry: Step 1 & Step 3 succeed -> MUST NOT re-click Agreement!
                Mock Invoke-EnsurePassLoginTabForBox {
                    param($accName, $hwnd, $cefHwnd, $cefW, $cefH, $probeIndex)
                    $script:CredSpy.EnsureCalls++
                    $plan = Get-LoginCardClickPlan $cefW $cefH
                    if ($script:CredSpy.EnsureCalls -eq 2) {
                        return @{ Ok = $false; ActiveTab = "CODE_LOGIN"; Reason = "PASS_TAB_NOT_ACTIVE"; Visual = $null; Plan = $plan }
                    }
                    return @{ Ok = $true; ActiveTab = "PASS_LOGIN"; Visual = $null; Plan = $plan }
                }

                $rAbort = Invoke-CredentialLoginForBox "Acc_CredTest"
                $rAbort.Ok | Should Be $false
                $rAbort.Reason | Should Be "PASS_TAB_NOT_ACTIVE"
                $script:SdkReadmeCheckedStamp["Acc_CredTest"] | Should Be "log-261208.txt|READY"
                $script:BoxLoginRuntime["Acc_CredTest"].TabSwitchFailures | Should Be 1
                [int]$script:BoxLoginRuntime["Acc_CredTest"].Attempts | Should Be 0

                $agreeClicks1 = @($script:CredSpy.Clicks | Where-Object { $_.Dx -eq [int]$script:LoginCardLayout.AgreementDx })
                $agreeClicks1.Count | Should Be 1
                $userPassClicks1 = @($script:CredSpy.Clicks | Where-Object { $_.Dx -eq 0 -or $_.Dx -eq -30 })
                $userPassClicks1.Count | Should Be 0

                # Now retry in the same LoginInitStamp
                $script:CredSpy.Clicks.Clear()
                $rRetry = Invoke-CredentialLoginForBox "Acc_CredTest"
                $rRetry.Ok | Should Be $true
                $rRetry.State | Should Be "LOGGING_IN"

                $agreeClicks2 = @($script:CredSpy.Clicks | Where-Object { $_.Dx -eq [int]$script:LoginCardLayout.AgreementDx })
                $agreeClicks2.Count | Should Be 0
                $userClicks2 = @($script:CredSpy.Clicks | Where-Object { $_.Dx -eq 0 -and $_.Y -eq 231 })
                $passClicks2 = @($script:CredSpy.Clicks | Where-Object { $_.Dx -eq -30 -and $_.Y -eq 299 })
                $userClicks2.Count | Should Be 1
                $passClicks2.Count | Should Be 1
            }
        }

        Context "Live PassTab Switch End-to-End (Visual Detected)" {
            It "Switches PassTab, submits credentials end-to-end via Send-CredentialsToGame, and never logs raw password" {
                $script:CredSpy.EnsureCalls = 0
                Mock Parse-LoginCardVisualState {
                    param($raw)
                    $script:CredSpy.EnsureCalls++
                    if ($script:CredSpy.EnsureCalls -eq 1) {
                        return @{ CardDetected = $true; ActiveTab = "CODE_LOGIN"; CardLeft = 290; CardTop = 0; CardRight = 750; CardBottom = 660; PassTabDx = 95; PassTabY = 192; SubmitY = 404; W = 1040; H = 660 }
                    }
                    return @{ CardDetected = $true; ActiveTab = "PASS_LOGIN"; CardLeft = 290; CardTop = 0; CardRight = 750; CardBottom = 660; PassTabDx = 95; PassTabY = 192; SubmitY = 404; W = 1040; H = 660 }
                }

                $res = Send-CredentialsToGame "Acc_CredTest"
                $res.Ok | Should Be $true
                $res.State | Should Be "LOGGING_IN"
                $res.Reason | Should Be "SUBMITTED"

                $script:AccountMetaCache = $null
                $mAfter = Get-AccountMeta
                $mAfter["Acc_CredTest"].LoginStatus | Should Be "LOGGING_IN"

                # PassTab clicked at (95, 192), User clicked with +16 deltaY (0, 247), Pass clicked with +16 deltaY (-30, 315)
                (@($script:CredSpy.Clicks | Where-Object { $_.Dx -eq 95 -and $_.Y -eq 192 }).Count -ge 1) | Should Be $true
                (@($script:CredSpy.Clicks | Where-Object { $_.Dx -eq 0 -and $_.Y -eq 247 }).Count -eq 1) | Should Be $true
                (@($script:CredSpy.Clicks | Where-Object { $_.Dx -eq -30 -and $_.Y -eq 315 }).Count -eq 1) | Should Be $true

                foreach ($lg in $script:CapturedTestLogs) {
                    $lg.Msg | Should Not Match "SuperSecretPass99!"
                }
            }
        }

        Context "Blind Mode Probe Cycling on Retry" {
            It "Advances probeIndex across PassTabProbeYs in blind UNAVAILABLE mode after LastLoginMode 1 or LastClickStartType 1" {
                Mock Parse-LoginCardVisualState {
                    return @{ CardDetected = $false; ActiveTab = "UNKNOWN"; CardLeft = 0; CardTop = 0; CardRight = 0; CardBottom = 0; PassTabDx = 0; PassTabY = 0; SubmitY = 0; W = 0; H = 0 }
                }

                $script:SdkReadmeCheckedStamp["Acc_CredTest"] = "log-261208.txt|READY"
                $script:BoxLoginRuntime["Acc_CredTest"] = @{
                    Attempts          = 1
                    LastAttemptUtc    = [DateTime]::UtcNow.AddSeconds(-15)
                    LoginInitStamp    = "log-261208.txt|READY"
                    TabSwitchFailures = 0
                }
                $script:CredSpy.LimpcState = @{
                    LoginAttemptedInSession = $true
                    LastLoginMode           = 1
                    LastClickStartType      = 1
                }

                $resBlind = Invoke-CredentialLoginForBox "Acc_CredTest"
                $resBlind.Ok | Should Be $true
                $resBlind.State | Should Be "LOGGING_IN"

                # probeIndex = 1 selects PassTabProbeYs[1] = 158 (1-line subtitle), shifting UserY=213 and PassY=281
                (@($script:CredSpy.Clicks | Where-Object { $_.Dx -eq 95 -and $_.Y -eq 158 }).Count -ge 1) | Should Be $true
                (@($script:CredSpy.Clicks | Where-Object { $_.Dx -eq 0 -and $_.Y -eq 213 }).Count -eq 1) | Should Be $true
                (@($script:CredSpy.Clicks | Where-Object { $_.Dx -eq -30 -and $_.Y -eq 281 }).Count -eq 1) | Should Be $true
            }
        }

        Context "Guest Account Dispatch Preservation" {
            It "Routes credential-less Guest box via Send-CredentialsToGame to Invoke-GuestQuickLoginForBox intact" {
                Mock Invoke-CredentialLoginForBox { return @{ Ok = $true; State = "LOGGING_IN"; Reason = "SHOULD_NOT_RUN" } }

                $resGuest = Send-CredentialsToGame "Acc_GuestIntact"
                $resGuest | Should Be $true
                Assert-MockCalled Invoke-CredentialLoginForBox -Times 0 -Scope It

                # Guest Login button clicked at dx = 0, Agreement clicked at AgreementDx
                (@($script:CredSpy.Clicks | Where-Object { $_.Dx -eq [int]$script:LoginCardLayout.AgreementDx }).Count -eq 1) | Should Be $true
                (@($script:CredSpy.Clicks | Where-Object { $_.Dx -eq 0 }).Count -eq 1) | Should Be $true
            }
        }
    }

    Describe "Star-Based Sequential Character Rotation (Xoay Nhan Vat theo Danh Sao a1->a2 .. z1->z2)" {
        It "Selects ONLY starred characters across 3 roles (even across different servers) and skips unstarred higher-level role" {
            $boxStar = "Acc_RotStar2of3"
            $svStar = Join-Path $AccountsRoot "$boxStar\save"
            New-Item -ItemType Directory -Path $svStar -Force | Out-Null
            $rolesBody = @(
                "7770001",
                "10001|3120|1|19|2900000|UnstarredMain|7770001|#4120|0",
                "10002|3121|1|15|1100000|StarredFarmA|7770001|#4121|1733700100",
                "10003|3120|1|11|380000|StarredFarmB|7770001|#4120|1733700200"
            ) -join "`n"
            [System.IO.File]::WriteAllText((Join-Path $svStar "account_roles.txt"), ($rolesBody + "`n"), $utf8NoBom)
            [System.IO.File]::WriteAllText((Join-Path $svStar "active_role.txt"), "10001|7770001|3120`n", $utf8NoBom)
            if ($script:BoxReportCache) { [void]$script:BoxReportCache.Remove($boxStar) }

            $plan = Get-BoxCharacterRotationPlan $boxStar
            $plan.HasAnyChar | Should Be $true
            $plan.StarSource | Should Be "STARRED"
            $plan.StarredCount | Should Be 2
            $plan.RotationCount | Should Be 2
            $plan.UnstarredSkipped | Should Be 1
            $plan.HasMultiRotation | Should Be $true
            [string]$plan.PrimaryChar.RoleId | Should Be "10002"
            [string]$plan.SecondaryChar.RoleId | Should Be "10003"

            $p1 = Apply-BoxCharacterForRotationPass $boxStar 1
            $p1.Ready | Should Be $true
            $p1.TotalPasses | Should Be 2
            [string]$p1.CharObj.RoleId | Should Be "10002"
            ([System.IO.File]::ReadAllText((Join-Path $svStar "target_role.txt"), $utf8NoBom)) | Should Match "^10002\|3121\|1\|ROTATE_NV1_"

            $p2 = Apply-BoxCharacterForRotationPass $boxStar 2
            $p2.Ready | Should Be $true
            [string]$p2.CharObj.RoleId | Should Be "10003"
            ([System.IO.File]::ReadAllText((Join-Path $svStar "target_role.txt"), $utf8NoBom)) | Should Match "^10003\|3120\|1\|ROTATE_NV2_"

            $p3 = Apply-BoxCharacterForRotationPass $boxStar 3
            $p3.Ready | Should Be $false
            $p3.CharObj | Should Be $null
        }

        It "Supports rotating 1 single starred role or 3 starred roles accurately" {
            $boxOneStar = "Acc_RotStar1"
            $svOne = Join-Path $AccountsRoot "$boxOneStar\save"
            New-Item -ItemType Directory -Path $svOne -Force | Out-Null
            $rolesOne = @(
                "7770011",
                "11001|3121|1|17|1800000|UnstarredTop|7770011|#4121|0",
                "11002|3121|1|12|450000|OnlyStarred|7770011|#4121|1733700555"
            ) -join "`n"
            [System.IO.File]::WriteAllText((Join-Path $svOne "account_roles.txt"), ($rolesOne + "`n"), $utf8NoBom)
            [System.IO.File]::WriteAllText((Join-Path $svOne "active_role.txt"), "11001|7770011|3121`n", $utf8NoBom)
            if ($script:BoxReportCache) { [void]$script:BoxReportCache.Remove($boxOneStar) }

            $plOne = Get-BoxCharacterRotationPlan $boxOneStar
            $plOne.StarSource | Should Be "STARRED"
            $plOne.RotationCount | Should Be 1
            $plOne.HasMultiRotation | Should Be $false
            [string]$plOne.PrimaryChar.RoleId | Should Be "11002"
            (Apply-BoxCharacterForRotationPass $boxOneStar 2).Ready | Should Be $false

            $boxThreeStar = "Acc_RotStar3"
            $svThree = Join-Path $AccountsRoot "$boxThreeStar\save"
            New-Item -ItemType Directory -Path $svThree -Force | Out-Null
            $rolesThree = @(
                "7770013",
                "13001|3120|1|16|1500000|Star1|7770013|#4120|1733700111",
                "13002|3121|1|14|900000|Star2|7770013|#4121|1733700222",
                "13003|3122|1|10|300000|Star3|7770013|#4122|1733700333"
            ) -join "`n"
            [System.IO.File]::WriteAllText((Join-Path $svThree "account_roles.txt"), ($rolesThree + "`n"), $utf8NoBom)
            [System.IO.File]::WriteAllText((Join-Path $svThree "active_role.txt"), "13001|7770013|3120`n", $utf8NoBom)
            if ($script:BoxReportCache) { [void]$script:BoxReportCache.Remove($boxThreeStar) }

            $plThree = Get-BoxCharacterRotationPlan $boxThreeStar
            $plThree.RotationCount | Should Be 3
            $ap3 = Apply-BoxCharacterForRotationPass $boxThreeStar 3
            $ap3.Ready | Should Be $true
            [string]$ap3.CharObj.RoleId | Should Be "13003"
            ([System.IO.File]::ReadAllText((Join-Path $svThree "target_role.txt"), $utf8NoBom)) | Should Match "^13003\|3122\|1\|ROTATE_NV3_"
            (Apply-BoxCharacterForRotationPass $boxThreeStar 4).Ready | Should Be $false
        }

        It "When 0 characters are starred, auto-selects up to top 2 ALREADY-PLAYED characters and skips newly created CH1-2 characters" {
            # Case A: 3 played characters, 0 stars -> top 2 played selected
            $boxAuto2 = "Acc_RotAuto2Played"
            $svAuto2 = Join-Path $AccountsRoot "$boxAuto2\save"
            New-Item -ItemType Directory -Path $svAuto2 -Force | Out-Null
            $rolesAuto2 = @(
                "7770002",
                "20001|3120|1|16|1600000|TopPlayed1|7770002|#4120|0",
                "20002|3121|1|12|520000|TopPlayed2|7770002|#4121|0",
                "20003|3121|1|7|95000|Played3|7770002|#4121|0"
            ) -join "`n"
            [System.IO.File]::WriteAllText((Join-Path $svAuto2 "account_roles.txt"), ($rolesAuto2 + "`n"), $utf8NoBom)
            [System.IO.File]::WriteAllText((Join-Path $svAuto2 "active_role.txt"), "20003|7770002|3121`n", $utf8NoBom)
            if ($script:BoxReportCache) { [void]$script:BoxReportCache.Remove($boxAuto2) }

            $plAuto2 = Get-BoxCharacterRotationPlan $boxAuto2
            $plAuto2.StarSource | Should Be "AUTO_STAR"
            $plAuto2.RotationCount | Should Be 2
            $plAuto2.AutoStarCount | Should Be 2
            [string]$plAuto2.PrimaryChar.RoleId | Should Be "20001"
            [string]$plAuto2.SecondaryChar.RoleId | Should Be "20002"
            (Apply-BoxCharacterForRotationPass $boxAuto2 3).Ready | Should Be $false

            # Case B: 1 played character + 1 newly created character (CH1, Power 450) -> skips newly created character!
            $boxSkipNew = "Acc_RotSkipNewbie"
            $svSkipNew = Join-Path $AccountsRoot "$boxSkipNew\save"
            New-Item -ItemType Directory -Path $svSkipNew -Force | Out-Null
            $rolesSkipNew = @(
                "7770003",
                "21001|3121|1|10|280000|PlayedMain|7770003|#4121|0",
                "21002|3121|1|1|450|FreshNewbie|7770003|#4121|0"
            ) -join "`n"
            [System.IO.File]::WriteAllText((Join-Path $svSkipNew "account_roles.txt"), ($rolesSkipNew + "`n"), $utf8NoBom)
            [System.IO.File]::WriteAllText((Join-Path $svSkipNew "active_role.txt"), "21001|7770003|3121`n", $utf8NoBom)
            if ($script:BoxReportCache) { [void]$script:BoxReportCache.Remove($boxSkipNew) }

            $plSkip = Get-BoxCharacterRotationPlan $boxSkipNew
            $plSkip.StarSource | Should Be "AUTO_STAR"
            $plSkip.RotationCount | Should Be 1
            $plSkip.AutoStarCount | Should Be 1
            $plSkip.NewCharSkipped | Should Be 1
            $plSkip.HasMultiRotation | Should Be $false
            [string]$plSkip.PrimaryChar.RoleId | Should Be "21001"
            $plSkip.SecondaryChar | Should Be $null
            (Apply-BoxCharacterForRotationPass $boxSkipNew 2).Ready | Should Be $false

            # Case C: Only brand-new unplayed character (CH1, Power 320) -> UNPLAYED_SINGLE (0 auto-stars)
            $boxBrandNew = "Acc_RotBrandNew"
            $svBrandNew = Join-Path $AccountsRoot "$boxBrandNew\save"
            New-Item -ItemType Directory -Path $svBrandNew -Force | Out-Null
            $rolesBrandNew = "7770004`n22001|3121|1|1|320|BrandNewGov|7770004|#4121|0`n"
            [System.IO.File]::WriteAllText((Join-Path $svBrandNew "account_roles.txt"), $rolesBrandNew, $utf8NoBom)
            [System.IO.File]::WriteAllText((Join-Path $svBrandNew "active_role.txt"), "22001|7770004|3121`n", $utf8NoBom)
            if ($script:BoxReportCache) { [void]$script:BoxReportCache.Remove($boxBrandNew) }

            $plNew = Get-BoxCharacterRotationPlan $boxBrandNew
            $plNew.StarSource | Should Be "UNPLAYED_SINGLE"
            $plNew.AutoStarCount | Should Be 0
            $plNew.RotationCount | Should Be 1
            [string]$plNew.PrimaryChar.RoleId | Should Be "22001"

            # Also verify save\autorotate.on IPC flag sync
            Sync-AllBoxesAutoRotateSave $true
            (Test-Path (Join-Path $svSkipNew "autorotate.on")) | Should Be $true
            Sync-AllBoxesAutoRotateSave $false
            (Test-Path (Join-Path $svSkipNew "autorotate.on")) | Should Be $false
        }

        It "Excludes cross-UID leftover roles from rotation pair calculation" {
            $boxUid = "Acc_RotUid"
            $svUid = Join-Path $AccountsRoot "$boxUid\save"
            New-Item -ItemType Directory -Path $svUid -Force | Out-Null
            $rolesA = "8880001`n30001|3121|1|14|700000|ActiveChar|8880001|#4121|1733700100`n"
            $rolesB = "9999999`n30002|3121|1|22|9000000|StaleOtherUid|9999999|#4121|1733700200`n"
            [System.IO.File]::WriteAllText((Join-Path $svUid "account_roles_8880001.txt"), $rolesA, $utf8NoBom)
            [System.IO.File]::WriteAllText((Join-Path $svUid "account_roles_9999999.txt"), $rolesB, $utf8NoBom)
            [System.IO.File]::WriteAllText((Join-Path $svUid "active_role.txt"), "30001|8880001|3121`n", $utf8NoBom)
            if ($script:BoxReportCache) { [void]$script:BoxReportCache.Remove($boxUid) }

            $plan = Get-BoxCharacterRotationPlan $boxUid
            $plan.HasAnyChar | Should Be $true
            $plan.HasMultiRotation | Should Be $false
            $plan.RotationCount | Should Be 1
            [string]$plan.PrimaryChar.RoleId | Should Be "30001"
        }

        It "Blocks pre-switch telemetry until target character ACTIVE_ROLE arrives and slices away NV1 lines" {
            $boxTel = "Acc_RotTel"
            $svTel = Join-Path $AccountsRoot "$boxTel\save"
            New-Item -ItemType Directory -Path $svTel -Force | Out-Null
            $launchUtc = [DateTime]::UtcNow.AddSeconds(-5)
            $t1 = [DateTime]::Now.AddSeconds(-3).ToString("yyyy-MM-dd HH:mm:ss.fff")
            $t2 = [DateTime]::Now.AddSeconds(-1).ToString("yyyy-MM-dd HH:mm:ss.fff")

            [System.IO.File]::WriteAllText((Join-Path $svTel "target_role.txt"), "10001|3121|1|ROTATE_NV2_1`n", $utf8NoBom)
            [System.IO.File]::WriteAllText((Join-Path $svTel "active_role.txt"), "10002|7770001|3121`n", $utf8NoBom)
            $preSwitchLines = @(
                "[$t1] {`"1`":`"ACTIVE_ROLE`",`"2`":`"10002`",`"3`":`"7770001|3121`",`"E`":`"AutoFogChar`"}",
                "[$t1] {`"1`":`"9|3|2`",`"2`":`"1|3|0|0`",`"3`":`"IDLE`",`"E`":`"AutoFogGiftStat`"}",
                "[$t1] {`"1`":`"SWITCHING`",`"2`":`"10002->10001`",`"3`":`"3121`",`"E`":`"AutoFogChar`"}"
            ) -join "`r`n"
            [System.IO.File]::WriteAllText((Join-Path $svTel "log.txt"), ($preSwitchLines + "`r`n"), $utf8NoBom)

            $telBefore = Get-LiveSessionBoxTelemetry $boxTel $launchUtc $false
            $telBefore.EnteredGame | Should Be $false
            $telBefore.SwitchingRole | Should Be $true
            $telBefore.GiftTotal | Should Be 0

            # Now NV2 (10001) finishes loading; pre-switch GiftTotal=9 from NV1 (10002) must NOT bleed into NV2!
            [System.IO.File]::WriteAllText((Join-Path $svTel "active_role.txt"), "10001|7770001|3121`n", $utf8NoBom)
            $postSwitchLine = "[$t2] {`"1`":`"ACTIVE_ROLE`",`"2`":`"10001`",`"3`":`"7770001|3121`",`"E`":`"AutoFogChar`"}`r`n"
            [System.IO.File]::AppendAllText((Join-Path $svTel "log.txt"), $postSwitchLine, $utf8NoBom)

            $telAfter = Get-LiveSessionBoxTelemetry $boxTel $launchUtc $false
            $telAfter.EnteredGame | Should Be $true
            $telAfter.SwitchingRole | Should Be $false
            $telAfter.ActiveRoleId | Should Be "10001"
            $telAfter.GiftTotal | Should Be 0

            # Also verify Get-BoxScoutSaveState slices away NV1's pre-switch stats and Reset-BoxBotSessionTrackers clears per-box trackers on a1->a2 hot-switch
            $svAfter = Get-BoxScoutSaveState $boxTel
            $svAfter.GiftTotal | Should Be 0
            $script:MarketBoxState[$boxTel] = @{ LastActCnt = 7; TotalActs = 7; Announced = $true }
            Reset-BoxBotSessionTrackers $boxTel
            $script:MarketBoxState.ContainsKey($boxTel) | Should Be $false
        }
    }

    Describe "Project Standards: 7-bit ASCII, PowerShell AST & Secret Hygiene Audit" {
        It "Passes 0 AST parse errors and 0 non-ASCII bytes across Zigp\src\, Build\, Zigp\tools\, and Build\tests\" {
            $scanRoots = @(
                (Join-Path $script:AppRoot "src"),
                $script:BuildDir,
                (Join-Path $script:AppRoot "tools"),
                $script:TestsDir
            )
            $psFiles = @(Get-ChildItem -Path $scanRoots -Filter "*.ps1" -Recurse -ErrorAction SilentlyContinue | Where-Object {
                $_.FullName -notmatch '\\(\.agents|docs|dist|Installer|archive)\\'
            })
            ($psFiles.Count -gt 0) | Should Be $true

            foreach ($f in $psFiles) {
                $tokens = $null
                $errors = $null
                [void][System.Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$tokens, [ref]$errors)
                $errors.Count | Should Be 0

                $bytes = [System.IO.File]::ReadAllBytes($f.FullName)
                $hasBom = ($bytes.Length -ge 3 -and $bytes[0] -eq 239 -and $bytes[1] -eq 187 -and $bytes[2] -eq 191)
                $hasBom | Should Be $false

                $nonAsciiCount = @($bytes | Where-Object { $_ -gt 127 }).Count
                $nonAsciiCount | Should Be 0
            }
        }

        It "Contains zero leaked GitHub PAT prefixes or local GitHubToken strings in Zigp\src\, Build\, Build\tests\, or Installer\update\zigp_update.zip" {
            $patPrefixes = @(("ghp" + "_"), ("github" + "_pat" + "_"))
            $dynToken = ""
            $updCfgPath = Join-Path $script:AppRoot "config\update_config.json"
            if (Test-Path -LiteralPath $updCfgPath) {
                try {
                    $cfgJson = ([System.IO.File]::ReadAllText($updCfgPath, [System.Text.Encoding]::UTF8)) | ConvertFrom-Json
                    if ($cfgJson -and $cfgJson.GitHubToken) {
                        $cand = ([string]$cfgJson.GitHubToken).Trim()
                        if ($cand.Length -ge 8) { $dynToken = $cand }
                    }
                } catch {}
            }

            $codeRoots = @(
                (Join-Path $script:AppRoot "src"),
                $script:BuildDir
            ) | Where-Object { Test-Path -LiteralPath $_ }
            $textExts = @(".ps1", ".cs", ".py", ".txt", ".json", ".manifest", ".md")
            $filesToAudit = @(Get-ChildItem -Path $codeRoots -File -Recurse -ErrorAction SilentlyContinue | Where-Object {
                $_.Extension -in $textExts
            })
            foreach ($af in $filesToAudit) {
                $txt = [System.IO.File]::ReadAllText($af.FullName, [System.Text.Encoding]::UTF8)
                foreach ($pfx in $patPrefixes) {
                    ($txt.IndexOf($pfx, [System.StringComparison]::OrdinalIgnoreCase) -ge 0) | Should Be $false
                }
                if ($dynToken) {
                    ($txt.IndexOf($dynToken, [System.StringComparison]::Ordinal) -ge 0) | Should Be $false
                }
            }

            $updZipPath = Join-Path $script:RepoRoot "Installer\update\zigp_update.zip"
            if (Test-Path -LiteralPath $updZipPath) {
                $za = [System.IO.Compression.ZipFile]::OpenRead($updZipPath)
                try {
                    foreach ($entry in $za.Entries) {
                        $ext = [System.IO.Path]::GetExtension($entry.FullName).ToLowerInvariant()
                        if ($ext -in @(".ps1", ".cs", ".json", ".txt", ".manifest")) {
                            $sr = New-Object System.IO.StreamReader($entry.Open(), [System.Text.Encoding]::UTF8)
                            try {
                                $eTxt = $sr.ReadToEnd()
                            } finally {
                                $sr.Dispose()
                            }
                            foreach ($pfx in $patPrefixes) {
                                ($eTxt.IndexOf($pfx, [System.StringComparison]::OrdinalIgnoreCase) -ge 0) | Should Be $false
                            }
                            if ($dynToken) {
                                ($eTxt.IndexOf($dynToken, [System.StringComparison]::Ordinal) -ge 0) | Should Be $false
                            }
                        }
                    }
                } finally {
                    $za.Dispose()
                }
            }
            $dynToken = $null
        }
    }

    Describe "Auto Market 4-Group Modes & Buff Backpack Caps" {
        It "Saves, reloads, and syncs 4-group RSS/Ruby modes, UseFood..UseCoin, and Buff backpack stock limits to save\automarket_cfg.txt without BOM" {
            $mktBox = "Acc_MktTest"
            $mktSaveDir = Join-Path $AccountsRoot "$mktBox\save"
            New-Item -ItemType Directory -Path $mktSaveDir -Force | Out-Null
            $script:MarketConfigFile = Join-Path $ConfigRoot "market_config.json"

            $script:MarketConfig.BuyWithRss    = $true
            $script:MarketConfig.BuyWithGem    = $true
            $script:MarketConfig.FreeRefresh   = $true
            $script:MarketConfig.UseFood       = $false
            $script:MarketConfig.UseWood       = $true
            $script:MarketConfig.UseStone      = $false
            $script:MarketConfig.UseCoin       = $true
            $script:MarketConfig.MinGemReserve = 8000
            $script:MarketConfig.Groups = @{
                RES   = @{ RssMode = 1; GemMode = 0 }
                SPD   = @{ RssMode = 2; GemMode = 2 }
                GAIN  = @{ RssMode = 1; GemMode = 0 }
                OTHER = @{ RssMode = 0; GemMode = 2 }
            }
            $script:MarketConfig.BuffCaps = (New-DefaultMarketBuffCapsMap)
            $script:MarketConfig.BuffCaps["GATHER"]    = 5
            $script:MarketConfig.BuffCaps["SHIELD"]    = 3
            $script:MarketConfig.BuffCaps["PROD_WOOD"] = 0

            Save-MarketConfigToDisk
            $mktBytes = [System.IO.File]::ReadAllBytes($script:MarketConfigFile)
            $hasBom = ($mktBytes.Length -ge 3 -and $mktBytes[0] -eq 239 -and $mktBytes[1] -eq 187 -and $mktBytes[2] -eq 191)
            $hasBom | Should Be $false

            $script:MarketConfig.UseFood = $true
            $script:MarketConfig.UseWood = $false
            $script:MarketConfig.Groups["RES"].RssMode = 0
            $script:MarketConfig.BuffCaps["GATHER"] = 0
            Load-MarketConfigFromDisk

            [bool]$script:MarketConfig.UseFood         | Should Be $false
            [bool]$script:MarketConfig.UseWood         | Should Be $true
            [bool]$script:MarketConfig.UseStone        | Should Be $false
            [bool]$script:MarketConfig.UseCoin         | Should Be $true
            $script:MarketConfig.Groups["RES"].RssMode   | Should Be 1
            $script:MarketConfig.Groups["SPD"].RssMode   | Should Be 2
            $script:MarketConfig.Groups["SPD"].GemMode   | Should Be 2
            $script:MarketConfig.Groups["GAIN"].RssMode  | Should Be 1
            $script:MarketConfig.Groups["OTHER"].RssMode | Should Be 0
            $script:MarketConfig.Groups["OTHER"].GemMode | Should Be 2
            $script:MarketConfig.BuffCaps["GATHER"]      | Should Be 5
            $script:MarketConfig.BuffCaps["SHIELD"]      | Should Be 3
            $script:MarketConfig.BuffCaps["PROD_WOOD"]   | Should Be 0

            $script:AutoMarketAppliedBoxes.Clear()
            (Enable-BoxDirectAutoMarketSave $mktBox) | Should Be $true
            $cfgRaw = [System.IO.File]::ReadAllText((Join-Path $mktSaveDir "automarket_cfg.txt"), [System.Text.Encoding]::ASCII)
            $cfgRaw | Should Match "BUY_RSS=1"
            $cfgRaw | Should Match "BUY_GEM=1"
            $cfgRaw | Should Match "USE_FOOD=0"
            $cfgRaw | Should Match "USE_WOOD=1"
            $cfgRaw | Should Match "USE_STONE=0"
            $cfgRaw | Should Match "USE_COIN=1"
            $cfgRaw | Should Match "MIN_GEM_RESERVE=8000"
            $cfgRaw | Should Match "CAT=1:1:0"
            $cfgRaw | Should Match "CAT=2:2:2"
            $cfgRaw | Should Match "CAT=3:1:0"
            $cfgRaw | Should Match "CAT=4:0:2"
            $cfgRaw | Should Match "CAP_GRP=122,112:5"
            $cfgRaw | Should Match "CAP_GRP=49,53,50,51:3"
            $cfgRaw | Should Match "CAP_GRP=104,103:0"
        }

        It "Handles null Get-BoxScoutSaveState cleanly inside Invoke-AutoMarketStepForBox" {
            $mktBox = "Acc_MktNullSv"
            $mktSaveDir = Join-Path $AccountsRoot "$mktBox\save"
            New-Item -ItemType Directory -Path $mktSaveDir -Force | Out-Null
            if ($script:MarketBoxState.ContainsKey($mktBox)) { $script:MarketBoxState.Remove($mktBox) }

            Mock Get-RunningAccountProcesses { return @{ "Acc_MktNullSv" = @{ PID = 4242; Handle = [IntPtr]::Zero } } }
            Mock Get-BoxScoutSaveState { return $null }

            { Invoke-AutoMarketStepForBox $mktBox $false } | Should Not Throw
            $script:MarketBoxState.ContainsKey($mktBox) | Should Be $true
            [bool]$script:MarketBoxState[$mktBox].Announced | Should Be $true
        }

        It "Migrates legacy per-item market_config.json cleanly into 4 group modes" {
            $script:MarketConfigFile = Join-Path $ConfigRoot "market_config_legacy.json"
            $legacyJson = @{
                BuyWithRss = $true
                BuyWithGem = $false
                Items = @(
                    @{ Id = 1;   RssPct = 0;  GemPct = -1 },
                    @{ Id = 58;  RssPct = 50; GemPct = -1 },
                    @{ Id = 122; RssPct = 70; GemPct = 80 },
                    @{ Id = 124; RssPct = -1; GemPct = -1 }
                )
            } | ConvertTo-Json -Depth 5
            [System.IO.File]::WriteAllText($script:MarketConfigFile, $legacyJson, [System.Text.Encoding]::UTF8)

            Load-MarketConfigFromDisk
            $script:MarketConfig.Groups["RES"].RssMode   | Should Be 1
            $script:MarketConfig.Groups["SPD"].RssMode   | Should Be 2
            $script:MarketConfig.Groups["GAIN"].RssMode  | Should Be 2
            $script:MarketConfig.Groups["GAIN"].GemMode  | Should Be 2
            $script:MarketConfig.Groups["OTHER"].RssMode | Should Be 0
        }
    }

    Describe "Auto Market Speedup Catalog & Telemetry Integration" {
        It "Resolves all allowed Building and General speedup IDs via Get-MarketItemName without fallback" {
            $addedIds = @(34, 42, 43, 57, 61, 63, 70)
            $unknownPfx = U "V\u1eadt ph\u1ea9m #"
            foreach ($sid in $addedIds) {
                $nm = Get-MarketItemName $sid
                ($nm.Length -gt 0) | Should Be $true
                $nm.StartsWith($unknownPfx) | Should Be $false
                ($nm -match ('#\d+$')) | Should Be $false
            }
            @($script:MarketItemCatalog | Where-Object { $_.Id -eq 33 -and $_.Cat -eq "SPD" }).Count | Should Be 0
            $actBuy = Format-MarketLastAction "BUY|61|F|50|10000"
            $actBuy | Should Not Match ([regex]::Escape($unknownPfx))
            $actBuy | Should Match "-50%"
            $actRef = Format-MarketLastAction "REFRESH|FREE"
            $actRef | Should Match "0 Ruby"
        }

        It "Preserves CAP_GRP, MIN_GEM_RESERVE, FREE_REFRESH and parses BUY and REFRESH|FREE telemetry via Enable-BoxDirectAutoMarketSave and Invoke-AutoMarketStepForBox" {
            $mktBox = "Acc_MktTelemetry"
            $mktSaveDir = Join-Path $AccountsRoot "$mktBox\save"
            New-Item -ItemType Directory -Path $mktSaveDir -Force | Out-Null

            $script:MarketConfig.BuyWithRss    = $true
            $script:MarketConfig.BuyWithGem    = $true
            $script:MarketConfig.FreeRefresh   = $true
            $script:MarketConfig.MinGemReserve = 6500
            $script:MarketConfig.Groups["SPD"]  = @{ RssMode = 1; GemMode = 0 }
            $script:MarketConfig.Groups["GAIN"] = @{ RssMode = 2; GemMode = 0 }
            $script:MarketConfig.BuffCaps["GATHER"] = 4
            $script:MarketConfig.BuffCaps["SHIELD"] = 2

            $script:AutoMarketAppliedBoxes.Clear()
            if ($script:MarketBoxState.ContainsKey($mktBox)) { [void]$script:MarketBoxState.Remove($mktBox) }
            $script:CapturedTestLogs.Clear()

            Mock Get-RunningAccountProcesses { return @{ "Acc_MktTelemetry" = @{ PID = 5150; Handle = [IntPtr]::Zero } } }

            $logPath = Join-Path $mktSaveDir "log.txt"
            [System.IO.File]::WriteAllText($logPath, '{"E":"AutoFogMarketStat","1":"PRESENT|1200|1|1","2":"1|0|0|1","3":"BUY|61|F|50|10000#61:F:50:10000:1"}' + "`r`n", $utf8NoBom)
            if ($script:ScoutStateFileCache.ContainsKey($mktBox)) { [void]$script:ScoutStateFileCache.Remove($mktBox) }

            Invoke-AutoMarketStepForBox $mktBox $false

            $cfgPath = Join-Path $mktSaveDir "automarket_cfg.txt"
            $onPath  = Join-Path $mktSaveDir "automarket.on"
            (Test-Path -LiteralPath $onPath) | Should Be $true
            $cfgRaw = [System.IO.File]::ReadAllText($cfgPath, [System.Text.Encoding]::ASCII)
            $cfgRaw | Should Match "FREE_REFRESH=1"
            $cfgRaw | Should Match "MIN_GEM_RESERVE=6500"
            $cfgRaw | Should Match "CAP_GRP=122,112:4"
            $cfgRaw | Should Match "CAP_GRP=49,53,50,51:2"

            $script:MarketBoxState[$mktBox].TotalActs  | Should Be 1
            $script:MarketBoxState[$mktBox].LastActCnt | Should Be 1
            $buyName61 = Get-MarketItemName 61
            (@($script:CapturedTestLogs | Where-Object { $_.Box -eq $mktBox -and $_.Msg -match [regex]::Escape($buyName61) -and $_.Msg -match '\(#1\)' }).Count -ge 1) | Should Be $true

            [System.IO.File]::AppendAllText($logPath, '{"E":"AutoFogMarketStat","1":"PRESENT|1190|0|1","2":"1|0|1|2","3":"REFRESH|FREE#"}' + "`r`n", $utf8NoBom)
            if ($script:ScoutStateFileCache.ContainsKey($mktBox)) { [void]$script:ScoutStateFileCache.Remove($mktBox) }

            Invoke-AutoMarketStepForBox $mktBox $false
            $script:MarketBoxState[$mktBox].TotalActs  | Should Be 2
            $script:MarketBoxState[$mktBox].LastActCnt | Should Be 2
            (@($script:CapturedTestLogs | Where-Object { $_.Box -eq $mktBox -and $_.Msg -match '0 Ruby' -and $_.Msg -match '\(#2\)' }).Count -ge 1) | Should Be $true
        }
    }

    Describe "RSS Delivery Order Plan: Selected Boxes, Per-Box Reserve & Auto Tax Gross-Up" {
        It "Enforces per-box reserve (Giu lai 1M) across all 4 resources and auto-compensates progressive Market Tax" {
            $items = @(
                [PSCustomObject]@{
                    BoxSnap   = [PSCustomObject]@{ Box = "Acc_Ord2" }
                    CharEntry = @{ Server = "4121"; TaxPct = 14.0; FoodM = 101.0; WoodM = 20.0; StoneM = 5.0; GoldM = 1.0 }
                },
                [PSCustomObject]@{
                    BoxSnap   = [PSCustomObject]@{ Box = "Acc_Ord1" }
                    CharEntry = @{ Server = "4121"; TaxPct = 8.0;  FoodM = 51.0;  WoodM = 11.0; StoneM = 0.7; GoldM = 4.0 }
                }
            )

            # Customer orders 100M Net Food -> Acc_Ord1 (8% tax, 50M avail after 1M reserve -> 46M net) + Acc_Ord2 (14% tax -> 54M / 0.86 = 62.79M gross) = 112.79M Gross
            $netReq = @{ food = 100.0; wood = 0.0; stone = 0.0; gold = 0.0 }
            $plan = Compute-RssOrderTransferPlan -BoxItems $items -NetReqMap $netReq -ReservePerBoxM 1.0

            $plan.BoxCount | Should Be 2
            $plan.RawHaveMap["food"]   | Should Be 152.0
            $plan.AvailHaveMap["food"] | Should Be 150.0
            # Stone: Acc_Ord2 has 5M -> 4M avail; Acc_Ord1 has 0.7M (< 1M reserve) -> 0M avail!
            $plan.AvailHaveMap["stone"] | Should Be 4.0
            # Gold: Acc_Ord2 has 1M (== 1M reserve) -> 0M avail; Acc_Ord1 has 4M -> 3M avail!
            $plan.AvailHaveMap["gold"]  | Should Be 3.0

            $plan.NetMap["food"]   | Should Be 100.0
            $plan.GrossMap["food"] | Should Be 112.79
            $plan.TaxMap["food"]   | Should Be 12.79
            $plan.ShortCount       | Should Be 0
            $plan.PerBoxAlloc["Acc_Ord1"].SendFood | Should Be 50.0
            $plan.PerBoxAlloc["Acc_Ord2"].SendFood | Should Be 62.79
            ($plan.OptimalBoxes -join ",") | Should Be "Acc_Ord1,Acc_Ord2"

            # Verify MaxNetHaveMap ("Lay Max kho" leaving exact 1M per Box)
            $maxNetFood = $plan.MaxNetHaveMap["food"]
            $maxNetFood | Should Be 132.0
            $planMax = Compute-RssOrderTransferPlan -BoxItems $items -NetReqMap @{ food = $maxNetFood; wood = 0.0; stone = 0.0; gold = 0.0 } -ReservePerBoxM 1.0
            $planMax.GrossMap["food"] | Should Be 150.0
            $planMax.ShortCount       | Should Be 0

            # Requesting above MaxNet triggers Shortage warning
            $planOver = Compute-RssOrderTransferPlan -BoxItems $items -NetReqMap @{ food = 140.0; wood = 0.0; stone = 0.0; gold = 0.0 } -ReservePerBoxM 1.0
            $planOver.ShortCount | Should Be 1
            ($planOver.ShortMap["food"] -gt 0) | Should Be $true
        }

        It "Persists ReservePerBoxM preference and Order Gross/Net/Reserve fields without Server selector" {
            $sel = Get-SelectedBoxesForOrderDialog -EditOrder $null -ExplicitBoxes @("Acc_10", "Acc_2", "Acc_2")
            ($sel -join ",") | Should Be "Acc_2,Acc_10"

            $script:OrderPrefs.ReservePerBoxM = 2.5
            Save-OrderPrefsToDisk
            $script:OrderPrefs.ReservePerBoxM = 1.0
            Load-OrderPrefsFromDisk
            $script:OrderPrefs.ReservePerBoxM | Should Be 2.5

            $script:RssOrdersList.Clear()
            [void]$script:RssOrdersList.Add(@{
                Id             = "ORD-20261209-001"
                CreatedAt      = "2026-12-09 21:20:00"
                CompletedAt    = ""
                Customer       = "TestBuyer"
                Server         = "4121"
                CoordX         = "240"
                CoordY         = "880"
                TaxPct         = 8.0
                ReserveM       = 2.5
                TargetFood     = 108.7
                TargetWood     = 0.0
                TargetStone    = 0.0
                TargetGold     = 0.0
                NetFood        = 100.0
                NetWood        = 0.0
                NetStone       = 0.0
                NetGold        = 0.0
                DeliveredFood  = 0.0
                DeliveredWood  = 0.0
                DeliveredStone = 0.0
                DeliveredGold  = 0.0
                Boxes          = @("Acc_2", "Acc_10")
                Note           = "Auto tax + keep 2.5M"
                Status         = "ACTIVE"
            })
            Save-RssOrdersToDisk
            $script:RssOrdersList.Clear()
            Load-RssOrdersFromDisk
            $script:RssOrdersList.Count | Should Be 1
            $loaded = $script:RssOrdersList[0]
            $loaded.ReserveM   | Should Be 2.5
            $loaded.TargetFood | Should Be 108.7
            $loaded.NetFood    | Should Be 100.0
            ((Get-SelectedBoxesForOrderDialog -EditOrder $loaded) -join ",") | Should Be "Acc_2,Acc_10"
        }
    }

    Describe "Unified Box Live Status & Proxy Health Engine (Resolve-BoxUnifiedLiveStatus)" {
        BeforeEach {
            $script:ProxyHealthCache   = @{}
            $script:BadProxiesSession  = @{}
            $script:DisabledProxyBoxes = @{}
            $script:BoxProxySwapAlerts = @{}
            $script:BoxNetErrorAlert   = @{}
            $script:Orch               = @{ Active = $false; ActiveBoxes = @{}; Queue = @(); NextQueueIdx = 0 }
        }

        It "Classifies Direct, Invalid, Dead, Bypassed, Swapped, and Healthy proxies in Get-BoxProxyCachedHealthState" {
            $d0 = Get-BoxProxyCachedHealthState "Acc_Px0" "" "14.161.1.2" "VN"
            $d0.State   | Should Be "DIRECT"
            $d0.IsError | Should Be $false
            $d0.DisplayText | Should Match "VN \| 14\.161\.1\.2"

            $dInv = Get-BoxProxyCachedHealthState "Acc_Px1" "999.999.1.1:abc"
            $dInv.State   | Should Be "ERROR"
            $dInv.IsError | Should Be $true

            $script:BadProxiesSession["113.160.146.209:15380"] = [DateTime]::UtcNow
            $dDead = Get-BoxProxyCachedHealthState "Acc_Px2" "socks5://113.160.146.209:15380"
            $dDead.State       | Should Be "ERROR"
            $dDead.IsError     | Should Be $true
            $dDead.DisplayText | Should Be "113.160.146.209:15380"

            $script:DisabledProxyBoxes["Acc_Px3"] = [DateTime]::UtcNow
            $dByp = Get-BoxProxyCachedHealthState "Acc_Px3" "socks5://113.160.146.209:16001"
            $dByp.State     | Should Be "BYPASSED"
            $dByp.IsWarning | Should Be $true

            $spOk = Parse-BoxProxySpec "socks5://113.160.146.209:17000"
            $script:ProxyHealthCache[$spOk.Raw] = @{
                At     = [DateTime]::UtcNow
                Result = @{ Ok = $true; Mode = "PROXY"; Scheme = "socks5"; Message = "OK" }
            }
            $dOk = Get-BoxProxyCachedHealthState "Acc_Px4" "socks5://113.160.146.209:17000"
            $dOk.State       | Should Be "OK"
            $dOk.IsError     | Should Be $false
            $dOk.DisplayText | Should Be "113.160.146.209:17000"

            $script:BoxProxySwapAlerts["Acc_Px4"] = @{ OldHp = "113.160.147.217:19489"; NewHp = "113.160.146.209:17000"; Reason = "Err2"; AtUtc = [DateTime]::UtcNow }
            $dSw = Get-BoxProxyCachedHealthState "Acc_Px4" "socks5://113.160.146.209:17000"
            $dSw.State | Should Be "SWAPPED"
        }

        It "Resolves Login, Wrong Password, Captcha/2FA, Error 2[-1], and Offline Proxy Error states accurately" {
            $entryLogin = @{ OnboardingMode = "EXISTING"; Username = "acc1@test.com"; LoginStatus = "LOGGING_IN"; LoginStatusReason = ""; Proxy = "" }
            $repEmpty   = @{ HasLoginToken = $false; Characters = @(); LastGameAction = "" }
            $sdkOpen    = @{ Page = "main"; LoginSucceeded = $false; HasCaptcha = $false; NeedsManualAuth = $false; AuthErrorCode = "" }

            $stLog = Resolve-BoxUnifiedLiveStatus -AccName "Acc_S1" -Entry $entryLogin -Rep $repEmpty -IsRunning $true -SdkStateOverride $sdkOpen
            $stLog.BadgeMode  | Should Be 1
            $stLog.StatusText | Should Match "TK/MK"
            $stLog.HasIssue   | Should Be $false

            $entryBadPw = @{ OnboardingMode = "EXISTING"; Username = "acc1@test.com"; LoginStatus = "FAILED"; LoginStatusReason = "11025"; Proxy = "" }
            $stBad = Resolve-BoxUnifiedLiveStatus -AccName "Acc_S1" -Entry $entryBadPw -Rep $repEmpty -IsRunning $false
            $stBad.BadgeMode  | Should Be 4
            $stBad.HasIssue   | Should Be $true
            $stBad.StatusText | Should Match "Sai TK/MK"

            $sdk2fa = @{ Page = "main"; LoginSucceeded = $false; HasCaptcha = $false; NeedsManualAuth = $true; ManualAuthKind = "2FA_CODE"; AuthErrorCode = "" }
            $st2fa = Resolve-BoxUnifiedLiveStatus -AccName "Acc_S2" -Entry $entryLogin -Rep $repEmpty -IsRunning $true -SdkStateOverride $sdk2fa
            $st2fa.BadgeMode  | Should Be 3
            $st2fa.HasIssue   | Should Be $true
            $st2fa.StatusText | Should Match "2FA"

            $script:BoxNetErrorAlert["Acc_S3"] = @{ Code = "Error 2[-1]"; Hits = 2; AtUtc = [DateTime]::UtcNow }
            $stErr2 = Resolve-BoxUnifiedLiveStatus -AccName "Acc_S3" -Entry $entryLogin -Rep $repEmpty -IsRunning $true -SdkStateOverride $sdkOpen
            $stErr2.BadgeMode  | Should Be 4
            $stErr2.HasIssue   | Should Be $true
            $stErr2.StatusText | Should Match "Error 2\[-1\] \(#2/4\)"

            $script:BadProxiesSession["113.160.147.217:19489"] = [DateTime]::UtcNow
            $entryDeadPx = @{ OnboardingMode = "EXISTING"; Username = "acc4@test.com"; LoginStatus = "LOGGED_IN"; Proxy = "socks5://113.160.147.217:19489" }
            $repSaved    = @{ HasLoginToken = $true; Characters = @(@{ RoleId = "1001"; Server = "#4225"; CityHallText = "CH15"; IsStarred = $true }) }
            $stOffPx = Resolve-BoxUnifiedLiveStatus -AccName "Acc_S4" -Entry $entryDeadPx -Rep $repSaved -IsRunning $false
            $stOffPx.BadgeMode  | Should Be 4
            $stOffPx.HasIssue   | Should Be $true
            $stOffPx.ProxyState | Should Be "ERROR"
            $stOffPx.StatusText | Should Match "Proxy"
        }

        It "Synthesizes live Resource Gathering (Thu thap / Farm), Build, Market, and Starred Character Rotation [NV2*]" {
            $script:Orch = @{
                Active      = $true
                ActiveBoxes = @{
                    "Acc_Farm1" = @{ Entered = $true; CharPass = 2; TotalCharPasses = 2; PendingRestart = $false }
                }
                Queue        = @("Acc_Farm1")
                NextQueueIdx = 0
            }
            $entryOk = @{ OnboardingMode = "EXISTING"; Username = "farmer@test.com"; LoginStatus = "LOGGED_IN"; Proxy = "" }
            $repInGame = @{
                HasLoginToken  = $true
                ActiveRoleId   = "2002"
                TargetRoleId   = "2002"
                LastGameAction = "Trong Game"
                Characters     = @(
                    @{ RoleId = "2001"; Server = "#4225"; CityHallText = "CH17"; IsStarred = $true; GovernorName = "MainGov" },
                    @{ RoleId = "2002"; Server = "#4225"; CityHallText = "CH14"; IsStarred = $true; GovernorName = "FarmGov" }
                )
            }
            $svFarm = @{
                IsInGame          = $true
                InCity            = $true
                FarmActiveMarches = 3
                FarmMaxMarches    = 4
                FarmDispatches    = 3
                FarmIdleUnits     = 12000
                LastFarmDesc      = "Mo Go Lv4"
                BuildChLv         = 14
                BuildBusyQueues   = 2
                BuildTotalQueues  = 2
                BuildStatus       = "BUSY"
                MarketBoughtRss   = 5
                MarketBoughtGem   = 0
                MarketStatus      = "READY"
            }
            $sdkDone = @{ Page = "CLOSED"; LoginSucceeded = $true; HasCaptcha = $false; NeedsManualAuth = $false; AuthErrorCode = "" }
            $featMap = @{ Rotate = $true; Farm = $true; Build = $true; Market = $true }

            $stFarm = Resolve-BoxUnifiedLiveStatus -AccName "Acc_Farm1" -Entry $entryOk -Rep $repInGame -IsRunning $true -SdkStateOverride $sdkDone -ScoutStateOverride $svFarm -ActiveFeaturesOverride $featMap
            $stFarm.BadgeMode    | Should Be 5
            $stFarm.IsAutoActive | Should Be $true
            $stFarm.HasIssue     | Should Be $false
            $stFarm.StatusText   | Should Match "\[NV2.*\]"
            $stFarm.StatusText   | Should Match "3/4"
            $stFarm.StatusText   | Should Match "CH14"
            $stFarm.StatusText   | Should Match "\(\+1\)"
            $stFarm.ToolTip      | Should Match "Mo Go Lv4"
            $stFarm.ToolTip      | Should Match "5"
        }
    }

    Describe "Pure/Manual Login-Only Mode (Mo va Login N Box Proxy + Credential + Non-Gameplay-Bot)" {
        BeforeEach {
            if (Get-Command Clear-AllBoxesPureManualMode -ErrorAction SilentlyContinue) {
                Clear-AllBoxesPureManualMode
            }
        }
        AfterEach {
            if (Get-Command Clear-AllBoxesPureManualMode -ErrorAction SilentlyContinue) {
                Clear-AllBoxesPureManualMode
            }
        }

        Context "Proxy, Credential & Bot Suppression" {
            It "Preserves proxy routing and credential login in LoginOnly pure mode while blocking gameplay bots and .on flags" {
            $boxPure = "Acc_PureLoginProxy"
            $svPure = Join-Path $AccountsRoot "$boxPure\save"
            New-Item -ItemType Directory -Path $svPure -Force | Out-Null

            $meta = Get-AccountMeta
            $en = Ensure-AccountMetaEntry $meta $boxPure
            $en.Username = "purelogin@example.com"
            $en.Password = "PurePass1!"
            $en.OnboardingMode = "EXISTING"
            $en.LoginStatus = "PENDING"
            $en.Proxy = "10.10.1.1:8001:pu1:pp1"
            $meta[$boxPure] = $en
            Save-AccountMeta $meta

            $forbidden = @("autotut.on", "autorotate.on", "autoserver.cfg", "autociv.cfg", "autofarm.on", "automarket.on", "autobuild.on", "autouse.on", "autofog.on", "autocave.on")
            foreach ($fn in $forbidden) {
                [System.IO.File]::WriteAllText((Join-Path $svPure $fn), "1", [System.Text.Encoding]::ASCII)
            }
            [System.IO.File]::WriteAllText((Join-Path $svPure "pause_tasks.on"), "1", [System.Text.Encoding]::ASCII)

            Set-BoxPureManualMode $boxPure $true $true
            (Test-IsBoxPureManualMode $boxPure) | Should Be $true
            (Test-IsBoxPureLoginOnlyMode $boxPure) | Should Be $true
            foreach ($fn in $forbidden) {
                (Join-Path $svPure $fn) | Should Not Exist
            }
            (Join-Path $svPure "pause_tasks.on") | Should Exist

            $script:PureProxySynced = $false
            Mock Get-RunningAccountProcesses { return @{} }
            Mock Test-BoxProxyQuickCached { return @{ Ok = $true; Mode = "PROXY"; Scheme = "socks5"; Message = "OK" } }
            Mock Export-BoxesProxifierProfile { param($outPath) return @{ Count = 1; Path = $outPath } }
            Mock Export-BoxesProxiFyreConfig { param($outPath) return @{ Count = 1; Path = $outPath } }
            Mock Install-OrSyncProxiFyreService { $script:PureProxySynced = $true; return @{ Ok = $true; Message = "OK" } }
            Mock Sync-PendingLsDatPatch { return $false }
            Mock Get-RealBoxSaveReport { return @{ AppUid = ""; TargetRoleId = ""; ActiveRoleId = ""; Characters = @(); HasLoginToken = $false } }
            Mock Get-ConfiguredWindowSize { return @{ W = 800; H = 450; Label = "800x450"; KeepGame = $false } }
            Mock Find-SandboxieStart { return "C:\fake\Start.exe" }
            Mock Ensure-SandboxieBox {}
            Mock Reload-SandboxieConfiguration {}
            Mock Test-SandboxieBoxDefined { return $false }

            Ensure-BatchProxiesReadyAndSynced @($boxPure)
            $prevChkSbie = $chkUseSandboxie
            try {
                $chkUseSandboxie = @{ Checked = $true }
                Launch-AccountBox $boxPure $true
            } finally {
                $chkUseSandboxie = $prevChkSbie
            }

            $script:PureProxySynced | Should Be $true
            (Join-Path $AccountsRoot "$boxPure\Chay_$boxPure.bat") | Should Exist
            foreach ($fn in $forbidden) {
                (Join-Path $svPure $fn) | Should Not Exist
            }

            # Credential login dispatch works while LoginOnly is true
            Mock Invoke-CredentialLoginForBox { return @{ Ok = $true; State = "LOGGING_IN"; Reason = "SUBMITTED" } }
            (Send-CredentialsToGame $boxPure) | Should Be $true
            Assert-MockCalled Invoke-CredentialLoginForBox -Times 1 -Scope It

            # Post-login flip: LoginOnly -> $false, pure mode stays active, gameplay bots & flag sync are blocked
            Set-BoxPureLoginOnlyFlag $boxPure $false
            (Test-IsBoxPureManualMode $boxPure) | Should Be $true
            (Test-IsBoxPureLoginOnlyMode $boxPure) | Should Be $false

            (Sync-BoxAllAutomationFlags $boxPure @{ AutoMarket = $true; AutoFarm = $true } $true $true) | Should Be $false
            if ($script:MarketBoxState.ContainsKey($boxPure)) { [void]$script:MarketBoxState.Remove($boxPure) }
            Mock Get-RunningAccountProcesses { return @{ "Acc_PureLoginProxy" = @{ PID = 5551; Handle = [IntPtr]::Zero } } }
            Invoke-AutoMarketStepForBox $boxPure $false
            $script:MarketBoxState.ContainsKey($boxPure) | Should Be $false
            foreach ($fn in $forbidden) {
                (Join-Path $svPure $fn) | Should Not Exist
            }
        }
        }

        Context "Orchestrator Handler Contract" {
            It "Verifies Mo va Login N Box handler in 06_Orchestrator.ps1 uses pure/manual mode and Start-SelectedBoxesStaggered instead of Start-TargetBoxesOnboarding" {
            $orchPath = Join-Path $script:AppRoot "src\UI\06_Orchestrator.ps1"
            $orchRaw = [System.IO.File]::ReadAllText($orchPath, [System.Text.Encoding]::ASCII)
            $m = [regex]::Match($orchRaw, '(?s)\$miOpenLoginBoxes\.Add_Click\(\{.*?\n\}\)')
            $m.Success | Should Be $true
            $handlerBody = $m.Value
            $handlerBody | Should Match 'Set-BoxPureManualMode'
            $handlerBody | Should Match 'Start-SelectedBoxesStaggered'
            $handlerBody | Should Match 'Send-CredentialsToGame'
            $handlerBody | Should Not Match 'Start-TargetBoxesOnboarding'
        }

        It "Does not stall or wait on CAPTCHA: marks CAPTCHA as FAILED and removes manual captcha window expansion" {
            (Get-Command Expand-BoxWindowForManualCaptcha -ErrorAction SilentlyContinue) | Should BeNullOrEmpty
            (Get-Command Restore-BoxWindowAfterCaptcha -ErrorAction SilentlyContinue) | Should BeNullOrEmpty

            $boxCap = "Acc_NoCapWait"
            New-Item -ItemType Directory -Path (Join-Path $AccountsRoot "$boxCap\save") -Force | Out-Null
            $meta = Get-AccountMeta
            $en = Ensure-AccountMetaEntry $meta $boxCap
            $en.Username = "cap@test.com"
            $en.Password = "Pass123!"
            $en.OnboardingMode = "EXISTING"
            $meta[$boxCap] = $en
            Save-AccountMeta $meta

            $dummyFrm = New-Object System.Windows.Forms.Form
            try {
                $realHwnd = $dummyFrm.Handle
                Mock Get-RunningAccountProcesses { return @{ $boxCap = @{ PID = 99999; Handle = $realHwnd } } }
                Mock Get-BoxCurrentLimpcState { return @{ Page = "main"; HasCaptcha = $true; NeedsManualAuth = $true; ManualAuthKind = "CAPTCHA"; AuthErrorCode = ""; LoginSucceeded = $false } }
                Mock Test-BoxHasSavedLimpcToken { return $false }

                $res = Invoke-CredentialLoginForBox $boxCap
                $res.Ok | Should Be $false
                $res.State | Should Be "FAILED"
                $res.Reason | Should Be "CAPTCHA"
            } finally {
                $dummyFrm.Dispose()
            }

            $orchPath = Join-Path $script:AppRoot "src\UI\06_Orchestrator.ps1"
            if (-not (Test-Path $orchPath)) { $orchPath = "c:\Users\Admin\Downloads\tool\Zigp\src\UI\06_Orchestrator.ps1" }
            $orchText = [System.IO.File]::ReadAllText($orchPath, [System.Text.Encoding]::ASCII)
            ($orchText -match 'anyManualAuthInBatch') | Should Be $false
            ($orchText -match 'sdkWaitCap') | Should Be $false
        }
        }
    }

    Describe "Non-Destructive Workspace Integrity" {
        It "Leaves real repo Accounts\ and config\accounts_meta.json completely untouched" {
            $realAccountsAfter = if (Test-Path -LiteralPath $realAccountsDir) {
                @((Get-ChildItem -LiteralPath $realAccountsDir -Directory -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Name | Sort-Object)) -join "|"
            } else { "__MISSING__" }
            $realMetaHashAfter = if (Test-Path -LiteralPath $realMetaPath) {
                (Get-FileHash -LiteralPath $realMetaPath -Algorithm SHA256).Hash
            } else { "__MISSING__" }
            $realConfigCountAfter = if (Test-Path -LiteralPath $realConfigDir) {
                @(Get-ChildItem -LiteralPath $realConfigDir -File -ErrorAction SilentlyContinue).Count
            } else { -1 }

            $realAccountsAfter | Should Be $realAccountsBefore
            $realMetaHashAfter | Should Be $realMetaHashBefore
            $realConfigCountAfter | Should Be $realConfigCountBefore
        }
    }
}
finally {
    try {
        if ("RoKAsyncEngine" -as [type]) {
            [RoKAsyncEngine]::StopBackgroundMonitor()
        }
    } catch {}
    $env:ZIGP_TEST_MODE = $script:PrevZigpTestMode
    $Global:ToolRoot = $script:PrevGlobalToolRoot
    Remove-TestTempTreeSafely $script:TestTempRoot
}
