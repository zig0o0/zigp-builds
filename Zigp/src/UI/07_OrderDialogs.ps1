# ==============================================================================
# UI 07: RSS DELIVERY ORDER MANAGER (TAO DON & LICH SU DON)
# ==============================================================================
$script:RssOrdersFile  = Join-Path $ConfigRoot "orders_history.json"
$script:CoordCacheFile = Join-Path $ConfigRoot "coord_cache.json"
$script:OrderPrefsFile = Join-Path $ConfigRoot "order_prefs.json"
$script:RssOrdersList  = New-Object System.Collections.ArrayList
$script:OrderPrefs     = @{ ReservePerBoxM = 1.0 }

function Load-OrderPrefsFromDisk {
    if (-not $script:OrderPrefs) { $script:OrderPrefs = @{ ReservePerBoxM = 1.0 } }
    $p = Join-Path $ConfigRoot "order_prefs.json"
    $script:OrderPrefsFile = $p
    if (-not (Test-Path -LiteralPath $p)) { return }
    try {
        $raw = [System.IO.File]::ReadAllText($p, [System.Text.Encoding]::UTF8)
        if (-not $raw -or $raw.Trim().Length -lt 2) { return }
        $obj = $raw | ConvertFrom-Json
        if ($null -ne $obj -and $null -ne $obj.ReservePerBoxM) {
            $script:OrderPrefs.ReservePerBoxM = [Math]::Max(0.0, [Math]::Round([double]$obj.ReservePerBoxM, 2))
        }
    } catch {}
}

function Save-OrderPrefsToDisk {
    try {
        if (-not (Test-Path -LiteralPath $ConfigRoot)) {
            New-Item -ItemType Directory -Path $ConfigRoot -Force | Out-Null
        }
        $p = Join-Path $ConfigRoot "order_prefs.json"
        $script:OrderPrefsFile = $p
        $payload = [ordered]@{
            ReservePerBoxM = [Math]::Max(0.0, [Math]::Round([double]$script:OrderPrefs.ReservePerBoxM, 2))
        }
        $json = ConvertTo-Json -InputObject $payload -Depth 3
        [System.IO.File]::WriteAllText($p, $json, (New-Object System.Text.UTF8Encoding($false)))
    } catch {}
}

# Official Rise of Kingdoms Trading Post (Market Lv 1..25) Tax Rate Table
$script:RoKMarketTaxByLv = @{
    1 = 0.35;  2 = 0.34;  3 = 0.33;  4 = 0.32;  5 = 0.31
    6 = 0.30;  7 = 0.29;  8 = 0.28;  9 = 0.27; 10 = 0.26
   11 = 0.25; 12 = 0.24; 13 = 0.23; 14 = 0.22; 15 = 0.21
   16 = 0.20; 17 = 0.19; 18 = 0.18; 19 = 0.17; 20 = 0.16
   21 = 0.15; 22 = 0.14; 23 = 0.12; 24 = 0.10; 25 = 0.08
}

function Get-RoKMarketTaxRate([int]$marketLv) {
    if ($marketLv -le 0) { return 0.35 }
    $clamped = [Math]::Max(1, [Math]::Min(25, $marketLv))
    if ($script:RoKMarketTaxByLv.ContainsKey($clamped)) {
        return [double]$script:RoKMarketTaxByLv[$clamped]
    }
    return 0.08
}

function Format-RssMillionShort([double]$val) {
    if ($val -le 0.001) { return "0" }
    if ($val -ge 1000.0) {
        return ([Math]::Round($val / 1000.0, 2).ToString([System.Globalization.CultureInfo]::InvariantCulture) + "B")
    }
    if ([Math]::Abs($val - [Math]::Round($val)) -lt 0.01) {
        return ([long][Math]::Round($val)).ToString() + "M"
    }
    return ([Math]::Round($val, 2).ToString([System.Globalization.CultureInfo]::InvariantCulture) + "M")
}

function Parse-RssRawToMillions($rawVal) {
    if ($null -eq $rawVal) { return 0.0 }
    if ($rawVal -is [int] -or $rawVal -is [long] -or $rawVal -is [double] -or $rawVal -is [decimal]) {
        return [Math]::Round(([double]$rawVal) / 1000000.0, 2)
    }
    $s = ([string]$rawVal).Trim().Replace(",", "").Replace(" ", "")
    if (-not $s -or $s -eq "--") { return 0.0 }
    $mult = 1.0 / 1000000.0
    if ($s -match '^([0-9]+(?:\.[0-9]+)?)\s*([KkMmBb])$') {
        $num = [double]::Parse($matches[1], [System.Globalization.CultureInfo]::InvariantCulture)
        switch ($matches[2].ToUpper()) {
            "K" { $mult = 0.001 }
            "M" { $mult = 1.0 }
            "B" { $mult = 1000.0 }
        }
        return [Math]::Round($num * $mult, 2)
    }
    $d = 0.0
    if ([double]::TryParse($s, [System.Globalization.NumberStyles]::Any, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$d)) {
        if ($d -ge 10000) { return [Math]::Round($d / 1000000.0, 2) }
        return [Math]::Round($d, 2)
    }
    return 0.0
}

function Parse-DecimalInputM([string]$txt) {
    if (-not $txt) { return 0.0 }
    $s = $txt.Trim().Replace(",", ".").Trim()
    $mult = 1.0
    if ($s -match '^([0-9]+(?:\.[0-9]+)?)\s*([Bb])$') {
        $s = $matches[1]
        $mult = 1000.0
    } elseif ($s -match '^([0-9]+(?:\.[0-9]+)?)\s*([Kk])$') {
        $s = $matches[1]
        $mult = 0.001
    } else {
        $s = $s.Replace("M", "").Replace("m", "").Trim()
    }
    $v = 0.0
    if ([double]::TryParse($s, [System.Globalization.NumberStyles]::Any, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$v)) {
        return [Math]::Max(0.0, [Math]::Round($v * $mult, 2))
    }
    return 0.0
}

function Normalize-ServerCode([string]$rawSrv) {
    if (-not $rawSrv) { return "" }
    $clean = ($rawSrv -replace '[^0-9]', '').Trim()
    if ($clean -match '^[1-9]\d*$') { return $clean }
    return ""
}

function Load-CoordCacheFromDisk {
    $map = @{}
    if (-not (Test-Path -LiteralPath $script:CoordCacheFile)) { return $map }
    try {
        $raw = [System.IO.File]::ReadAllText($script:CoordCacheFile, [System.Text.Encoding]::UTF8)
        if (-not $raw -or $raw.Trim().Length -lt 2) { return $map }
        $arr = $raw | ConvertFrom-Json
        foreach ($it in @($arr)) {
            if ($null -ne $it -and $it.Key) {
                $map[[string]$it.Key] = @{
                    Key       = [string]$it.Key
                    Server    = [string]$it.Server
                    X         = [int]$it.X
                    Y         = [int]$it.Y
                    Name      = [string]$it.Name
                    Alliance  = [string]$it.Alliance
                    CityHall  = [int]$it.CityHall
                    PlayerId  = [string]$it.PlayerId
                    UpdatedAt = [string]$it.UpdatedAt
                }
            }
        }
    } catch {}
    return $map
}

function Save-CoordCacheEntry([string]$srv, [int]$x, [int]$y, [string]$name, [string]$alli, [int]$chLv, [string]$playerId) {
    if (-not $name) { return }
    try {
        $map = Load-CoordCacheFromDisk
        $sc = Normalize-ServerCode $srv
        $k = "${sc}_${x}_${y}"
        $map[$k] = @{
            Key       = $k
            Server    = $sc
            X         = $x
            Y         = $y
            Name      = $name
            Alliance  = $alli
            CityHall  = $chLv
            PlayerId  = $playerId
            UpdatedAt = (Get-Date -Format "yyyy-MM-dd HH:mm:ss")
        }
        if (-not (Test-Path -LiteralPath $ConfigRoot)) {
            New-Item -ItemType Directory -Path $ConfigRoot -Force | Out-Null
        }
        $outArr = @($map.Values)
        $json = if ($outArr.Count -eq 0) { "[]" } else { ConvertTo-Json -InputObject @($outArr) -Depth 4 }
        [System.IO.File]::WriteAllText($script:CoordCacheFile, $json, (New-Object System.Text.UTF8Encoding($false)))
    } catch {}
}

function New-OrderPerBoxDetailSkeleton {
    param(
        [string]$BoxName,
        [string]$RoleId = "",
        [string]$Server = "",
        [double]$TaxPct = 8.0,
        [double]$PlanFood = 0.0,
        [double]$PlanWood = 0.0,
        [double]$PlanStone = 0.0,
        [double]$PlanGold = 0.0,
        [double]$DeliveredFood = 0.0,
        [double]$DeliveredWood = 0.0,
        [double]$DeliveredStone = 0.0,
        [double]$DeliveredGold = 0.0,
        [string]$State = "PENDING",
        [string]$UpdatedAt = ""
    )
    return @{
        Box            = $BoxName
        RoleId         = $RoleId
        Server         = $Server
        TaxPct         = [Math]::Round($TaxPct, 1)
        PlanFood       = [Math]::Round([Math]::Max(0.0, $PlanFood), 2)
        PlanWood       = [Math]::Round([Math]::Max(0.0, $PlanWood), 2)
        PlanStone      = [Math]::Round([Math]::Max(0.0, $PlanStone), 2)
        PlanGold       = [Math]::Round([Math]::Max(0.0, $PlanGold), 2)
        DeliveredFood  = [Math]::Round([Math]::Max(0.0, $DeliveredFood), 4)
        DeliveredWood  = [Math]::Round([Math]::Max(0.0, $DeliveredWood), 4)
        DeliveredStone = [Math]::Round([Math]::Max(0.0, $DeliveredStone), 4)
        DeliveredGold  = [Math]::Round([Math]::Max(0.0, $DeliveredGold), 4)
        RunBaseFood    = [Math]::Round([Math]::Max(0.0, $DeliveredFood), 4)
        RunBaseWood    = [Math]::Round([Math]::Max(0.0, $DeliveredWood), 4)
        RunBaseStone   = [Math]::Round([Math]::Max(0.0, $DeliveredStone), 4)
        RunBaseGold    = [Math]::Round([Math]::Max(0.0, $DeliveredGold), 4)
        RunToken       = ""
        State          = $State
        LastError      = ""
        UpdatedAt      = $UpdatedAt
        RelaunchCount  = 0
        LaunchedAt     = ""
    }
}

function Load-RssOrdersFromDisk {
    $script:RssOrdersList.Clear()
    if (-not (Test-Path -LiteralPath $script:RssOrdersFile)) { return }
    try {
        $raw = [System.IO.File]::ReadAllText($script:RssOrdersFile, [System.Text.Encoding]::UTF8)
        if (-not $raw -or $raw.Trim().Length -lt 2) { return }
        $parsed = $raw | ConvertFrom-Json
        foreach ($item in @($parsed)) {
            if ($null -eq $item -or (-not $item.Id)) { continue }
            $boxesArr = @()
            if ($null -ne $item.Boxes) {
                foreach ($b in @($item.Boxes)) {
                    if ($b) { $boxesArr += [string]$b }
                }
            }
            $taxPct    = if ($null -ne $item.TaxPct) { [double]$item.TaxPct } else { 8.0 }
            $resvM     = if ($null -ne $item.ReserveM) { [Math]::Max(0.0, [double]$item.ReserveM) } else { 1.0 }
            $srvNorm   = Normalize-ServerCode ([string]$item.Server)
            $stStr     = if ($item.Status) { [string]$item.Status } else { "PENDING" }
            $updAt     = if ($item.UpdatedAt) { [string]$item.UpdatedAt } else { "" }
            $startAt   = if ($item.StartedAt) { [string]$item.StartedAt } else { "" }
            $compAt    = if ($item.CompletedAt) { [string]$item.CompletedAt } else { "" }
            $cancAt    = if ($item.CancelledAt) { [string]$item.CancelledAt } else { "" }
            $recPid    = 0L
            if ($null -ne $item.RecipientPlayerId) {
                $tmpPid = 0L
                if ([long]::TryParse(([string]$item.RecipientPlayerId).Trim(), [ref]$tmpPid) -and $tmpPid -gt 0) {
                    $recPid = $tmpPid
                } else {
                    try {
                        $dPid = [double]$item.RecipientPlayerId
                        if ($dPid -gt 0) { $recPid = [long][Math]::Floor($dPid) }
                    } catch {}
                }
            }

            $perBoxList = New-Object System.Collections.ArrayList
            $seenBoxMap = @{}
            if ($null -ne $item.PerBoxDetails) {
                foreach ($pb in @($item.PerBoxDetails)) {
                    if ($null -eq $pb -or (-not $pb.Box)) { continue }
                    $bn = [string]$pb.Box
                    $seenBoxMap[$bn] = $true
                    $pbEntry = @{
                        Box            = $bn
                        RoleId         = if ($pb.RoleId) { [string]$pb.RoleId } else { "" }
                        Server         = if ($pb.Server) { Normalize-ServerCode ([string]$pb.Server) } else { $srvNorm }
                        TaxPct         = if ($null -ne $pb.TaxPct) { [double]$pb.TaxPct } else { $taxPct }
                        PlanFood       = if ($null -ne $pb.PlanFood)       { [double]$pb.PlanFood }       else { 0.0 }
                        PlanWood       = if ($null -ne $pb.PlanWood)       { [double]$pb.PlanWood }       else { 0.0 }
                        PlanStone      = if ($null -ne $pb.PlanStone)      { [double]$pb.PlanStone }      else { 0.0 }
                        PlanGold       = if ($null -ne $pb.PlanGold)       { [double]$pb.PlanGold }       else { 0.0 }
                        DeliveredFood  = if ($null -ne $pb.DeliveredFood)  { [double]$pb.DeliveredFood }  else { 0.0 }
                        DeliveredWood  = if ($null -ne $pb.DeliveredWood)  { [double]$pb.DeliveredWood }  else { 0.0 }
                        DeliveredStone = if ($null -ne $pb.DeliveredStone) { [double]$pb.DeliveredStone } else { 0.0 }
                        DeliveredGold  = if ($null -ne $pb.DeliveredGold)  { [double]$pb.DeliveredGold }  else { 0.0 }
                        RunBaseFood    = if ($null -ne $pb.RunBaseFood)    { [double]$pb.RunBaseFood }    else { 0.0 }
                        RunBaseWood    = if ($null -ne $pb.RunBaseWood)    { [double]$pb.RunBaseWood }    else { 0.0 }
                        RunBaseStone   = if ($null -ne $pb.RunBaseStone)   { [double]$pb.RunBaseStone }   else { 0.0 }
                        RunBaseGold    = if ($null -ne $pb.RunBaseGold)    { [double]$pb.RunBaseGold }    else { 0.0 }
                        RunToken       = if ($pb.RunToken)   { [string]$pb.RunToken }   else { "" }
                        State          = if ($pb.State)      { [string]$pb.State }      else { $stStr }
                        LastError      = if ($pb.LastError)  { [string]$pb.LastError }  else { "" }
                        UpdatedAt      = if ($pb.UpdatedAt)  { [string]$pb.UpdatedAt }  else { $updAt }
                        RelaunchCount  = if ($null -ne $pb.RelaunchCount) { [int]$pb.RelaunchCount } else { 0 }
                        LaunchedAt     = if ($pb.LaunchedAt) { [string]$pb.LaunchedAt } else { "" }
                    }
                    [void]$perBoxList.Add($pbEntry)
                }
            }
            foreach ($bn in $boxesArr) {
                if (-not $seenBoxMap.ContainsKey($bn)) {
                    $seenBoxMap[$bn] = $true
                    $isSingleLegacy = ($boxesArr.Count -eq 1 -and $perBoxList.Count -eq 0)
                    $skel = New-OrderPerBoxDetailSkeleton `
                        -BoxName $bn `
                        -Server $srvNorm `
                        -TaxPct $taxPct `
                        -PlanFood $(if ($isSingleLegacy) { [double]$item.TargetFood } else { 0.0 }) `
                        -PlanWood $(if ($isSingleLegacy) { [double]$item.TargetWood } else { 0.0 }) `
                        -PlanStone $(if ($isSingleLegacy) { [double]$item.TargetStone } else { 0.0 }) `
                        -PlanGold $(if ($isSingleLegacy) { [double]$item.TargetGold } else { 0.0 }) `
                        -DeliveredFood $(if ($isSingleLegacy) { [double]$item.DeliveredFood } else { 0.0 }) `
                        -DeliveredWood $(if ($isSingleLegacy) { [double]$item.DeliveredWood } else { 0.0 }) `
                        -DeliveredStone $(if ($isSingleLegacy) { [double]$item.DeliveredStone } else { 0.0 }) `
                        -DeliveredGold $(if ($isSingleLegacy) { [double]$item.DeliveredGold } else { 0.0 }) `
                        -State $stStr `
                        -UpdatedAt $updAt
                    [void]$perBoxList.Add($skel)
                }
            }
            $pbArr = @()
            foreach ($pbe in $perBoxList) { $pbArr += $pbe }

            [void]$script:RssOrdersList.Add(@{
                Id                = [string]$item.Id
                CreatedAt         = [string]$item.CreatedAt
                StartedAt         = $startAt
                UpdatedAt         = $updAt
                CompletedAt       = $compAt
                CancelledAt       = $cancAt
                Customer          = if ($item.Customer) { [string]$item.Customer } else { "" }
                Server            = $srvNorm
                CoordX            = if ($item.CoordX) { [string]$item.CoordX } else { "" }
                CoordY            = if ($item.CoordY) { [string]$item.CoordY } else { "" }
                RecipientPlayerId = $recPid
                TaxPct            = $taxPct
                ReserveM          = $resvM
                TargetFood        = [double]$item.TargetFood
                TargetWood        = [double]$item.TargetWood
                TargetStone       = [double]$item.TargetStone
                TargetGold        = [double]$item.TargetGold
                NetFood           = if ($null -ne $item.NetFood)   { [double]$item.NetFood }   else { [Math]::Round([double]$item.TargetFood  * (1.0 - $taxPct / 100.0), 2) }
                NetWood           = if ($null -ne $item.NetWood)   { [double]$item.NetWood }   else { [Math]::Round([double]$item.TargetWood  * (1.0 - $taxPct / 100.0), 2) }
                NetStone          = if ($null -ne $item.NetStone)  { [double]$item.NetStone }  else { [Math]::Round([double]$item.TargetStone * (1.0 - $taxPct / 100.0), 2) }
                NetGold           = if ($null -ne $item.NetGold)   { [double]$item.NetGold }   else { [Math]::Round([double]$item.TargetGold  * (1.0 - $taxPct / 100.0), 2) }
                DeliveredFood     = [double]$item.DeliveredFood
                DeliveredWood     = [double]$item.DeliveredWood
                DeliveredStone    = [double]$item.DeliveredStone
                DeliveredGold     = [double]$item.DeliveredGold
                Boxes             = $boxesArr
                PerBoxDetails     = $pbArr
                Note              = if ($item.Note) { [string]$item.Note } else { "" }
                Status            = $stStr
            })
        }
    } catch {}
}

function Save-RssOrdersToDisk {
    try {
        if (-not (Test-Path -LiteralPath $ConfigRoot)) {
            New-Item -ItemType Directory -Path $ConfigRoot -Force | Out-Null
        }
        $arr = @()
        foreach ($o in $script:RssOrdersList) { $arr += $o }
        $json = if ($arr.Count -eq 0) { "[]" } else { ConvertTo-Json -InputObject @($arr) -Depth 8 }
        [System.IO.File]::WriteAllText($script:RssOrdersFile, $json, (New-Object System.Text.UTF8Encoding($false)))
    } catch {}
}

function New-RssOrderId {
    $dayPrefix = "ORD-" + (Get-Date -Format "yyyyMMdd") + "-"
    $maxSeq = 0
    foreach ($o in $script:RssOrdersList) {
        if ($o.Id -and $o.Id.StartsWith($dayPrefix)) {
            $tail = $o.Id.Substring($dayPrefix.Length)
            $n = 0
            if ([int]::TryParse($tail, [ref]$n) -and $n -gt $maxSeq) { $maxSeq = $n }
        }
    }
    return ($dayPrefix + ($maxSeq + 1).ToString("D3"))
}

function Get-RssOrderStatusLabel([string]$st) {
    switch ($st) {
        "ACTIVE"    { return (U "\u0110ang giao") }
        "DONE"      { return (U "Ho\u00e0n th\u00e0nh") }
        "CANCELLED" { return (U "\u0110\u00e3 h\u1ee7y") }
        default     { return (U "\u0110ang ch\u1edd") }
    }
}

function Get-RssOrderProgressPct($ord) {
    $totTgt = [double]$ord.TargetFood + [double]$ord.TargetWood + [double]$ord.TargetStone + [double]$ord.TargetGold
    if ($totTgt -le 0.001) {
        if ($ord.Status -eq "DONE") { return 100 }
        return 0
    }
    $totDel = [Math]::Min([double]$ord.TargetFood,  [double]$ord.DeliveredFood) +
              [Math]::Min([double]$ord.TargetWood,  [double]$ord.DeliveredWood) +
              [Math]::Min([double]$ord.TargetStone, [double]$ord.DeliveredStone) +
              [Math]::Min([double]$ord.TargetGold,  [double]$ord.DeliveredGold)
    return [Math]::Min(100, [Math]::Max(0, [int][Math]::Round(($totDel / $totTgt) * 100.0)))
}

Load-OrderPrefsFromDisk
Load-RssOrdersFromDisk

function Read-BoxMarketTaxInfo([string]$saveDir, [string]$roleId, [int]$cityHallLv) {
    $mktLv = 0
    $taxRate = -1.0
    $posX = 0; $posY = 0
    $hasSnap = $false

    $candFiles = @()
    if ($roleId) { $candFiles += (Join-Path $saveDir ("market_tax_" + $roleId + ".txt")) }
    $candFiles += (Join-Path $saveDir "market_tax.txt")

    foreach ($cf in $candFiles) {
        if (Test-Path -LiteralPath $cf) {
            try {
                $ln = [System.IO.File]::ReadAllText($cf, [System.Text.Encoding]::UTF8).Trim()
                $parts = $ln.Split("|")
                if ($parts.Count -ge 4) {
                    if ((-not $roleId) -or $parts[0] -eq $roleId -or $cf.EndsWith("market_tax_$roleId.txt")) {
                        $hasSnap = $true
                        $mktLv = [int]$parts[2]
                        $tr = 0.0
                        if ([double]::TryParse($parts[3], [System.Globalization.NumberStyles]::Any, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$tr)) {
                            if ($mktLv -gt 0 -and $tr -ge 0.01 -and $tr -le 0.50) {
                                $taxRate = $tr
                            }
                        }
                        if ($parts.Count -ge 6) {
                            $posX = [int]$parts[4]
                            $posY = [int]$parts[5]
                        }
                        break
                    }
                }
            } catch {}
        }
    }

    if ($taxRate -lt 0.0) {
        if ($mktLv -gt 0) {
            $taxRate = Get-RoKMarketTaxRate $mktLv
        } elseif ($hasSnap) {
            $taxRate = 0.35
        } elseif ($cityHallLv -ge 10) {
            $estLv = [Math]::Min(25, $cityHallLv)
            $taxRate = Get-RoKMarketTaxRate $estLv
        } else {
            $taxRate = 0.35
        }
    }
    return @{
        HasSnap  = $hasSnap
        MarketLv = $mktLv
        TaxPct   = [Math]::Round($taxRate * 100.0, 1)
        PosX     = $posX
        PosY     = $posY
    }
}

function Get-AllBoxesRssSnapshot([string[]]$FilterBoxes = $null) {
    $list = @()
    $filterSet = @{}
    $useFilter = ($null -ne $FilterBoxes -and @($FilterBoxes).Count -gt 0)
    if ($useFilter) {
        foreach ($fb in @($FilterBoxes)) {
            if ($fb) { $filterSet[[string]$fb] = $true }
        }
    }
    $metaAll = $null
    try { if (Get-Command Get-AccountMeta -ErrorAction SilentlyContinue) { $metaAll = Get-AccountMeta } } catch {}

    $dirs = @(Get-ChildItem -Path $AccountsRoot -Directory -ErrorAction SilentlyContinue | Where-Object {
        (-not $useFilter) -or $filterSet.ContainsKey($_.Name)
    } | Sort-Object {
        if ($_.Name -match '(\d+)$') { [int]$matches[1] } else { 9999 }
    })

    foreach ($d in $dirs) {
        $acc = $d.Name
        $saveDir = Join-Path $d.FullName "save"
        $rep = $null
        try { $rep = Get-RealBoxSaveReport $acc $d.FullName } catch {}

        $charsBySrv = @{}
        $allSrvs = New-Object System.Collections.ArrayList
        $defSrv = ""
        $activeRid = if ($rep -and $rep.ActiveRoleId) { [string]$rep.ActiveRoleId } else { "" }

        if ($metaAll -and $metaAll.ContainsKey($acc)) {
            $meta = $metaAll[$acc]
            if ($meta.SelectedServer) { $defSrv = Normalize-ServerCode ([string]$meta.SelectedServer) }
            elseif ($meta.LockedServer) { $defSrv = Normalize-ServerCode ([string]$meta.LockedServer) }
            if ((-not $activeRid) -and $meta.SelectedRoleId) { $activeRid = [string]$meta.SelectedRoleId }
            elseif ((-not $activeRid) -and $meta.LockedRoleId) { $activeRid = [string]$meta.LockedRoleId }
        } elseif ($script:AccountsMeta -and $script:AccountsMeta.ContainsKey($acc)) {
            $meta = $script:AccountsMeta[$acc]
            if ($meta.LockedServer) { $defSrv = Normalize-ServerCode ([string]$meta.LockedServer) }
            if ((-not $activeRid) -and $meta.LockedRoleId) { $activeRid = [string]$meta.LockedRoleId }
        }
        if ((-not $defSrv) -and $rep) {
            if ($rep.ActiveServerId) { $defSrv = Convert-RoKRealServerToKingdomCode ([string]$rep.ActiveServerId) }
            elseif ($rep.DefaultServer) { $defSrv = Convert-RoKRealServerToKingdomCode ([string]$rep.DefaultServer) }
        }

        $primaryEntry = $null
        if ($rep -and $rep.Characters -and $rep.Characters.Count -gt 0) {
            foreach ($ch in @($rep.Characters)) {
                $sc = Normalize-ServerCode ([string]$ch.Server)
                if ((-not $sc) -and $ch.RoleId -eq $activeRid -and $defSrv) { $sc = $defSrv }
                $rid = [string]$ch.RoleId
                $chLv = [int]$ch.CityHall
                $hasChRss = ($ch.HasSnapshot -or $ch.Food -gt 0 -or $ch.Wood -gt 0 -or $ch.Stone -gt 0 -or $ch.Gold -gt 0)
                $fM = if ($hasChRss) { Parse-RssRawToMillions $ch.Food }  elseif ($rid -eq $activeRid) { Parse-RssRawToMillions $rep.Food }  else { 0.0 }
                $wM = if ($hasChRss) { Parse-RssRawToMillions $ch.Wood }  elseif ($rid -eq $activeRid) { Parse-RssRawToMillions $rep.Wood }  else { 0.0 }
                $sM = if ($hasChRss) { Parse-RssRawToMillions $ch.Stone } elseif ($rid -eq $activeRid) { Parse-RssRawToMillions $rep.Stone } else { 0.0 }
                $gM = if ($hasChRss) { Parse-RssRawToMillions $ch.Gold }  elseif ($rid -eq $activeRid) { Parse-RssRawToMillions $rep.Gold }  else { 0.0 }

                $mktInfo = Read-BoxMarketTaxInfo $saveDir $rid $chLv
                $px = $mktInfo.PosX; $py = $mktInfo.PosY
                if ($px -le 0 -and $rid -eq $activeRid -and $rep.CityPosStr -match 'X:(\d+)\s+Y:(\d+)') {
                    $px = [int]$matches[1]; $py = [int]$matches[2]
                }

                $gov  = if ($ch.GovernorName) { [string]$ch.GovernorName } elseif ($rid -eq $activeRid -and $rep.GovernorName) { [string]$rep.GovernorName } elseif ($rid) { "ID $rid" } else { "--" }
                $alli = if ($ch.AllianceName) { [string]$ch.AllianceName } elseif ($rid -eq $activeRid -and $rep.AllianceName) { [string]$rep.AllianceName } else { "" }

                $cEntry = @{
                    RoleId   = $rid
                    Server   = $sc
                    Name     = $gov
                    Alliance = $alli
                    CityHall = $chLv
                    HasSnap  = $mktInfo.HasSnap
                    MarketLv = $mktInfo.MarketLv
                    TaxPct   = $mktInfo.TaxPct
                    PosX     = $px
                    PosY     = $py
                    FoodM    = $fM
                    WoodM    = $wM
                    StoneM   = $sM
                    GoldM    = $gM
                    TotalM   = [Math]::Round($fM + $wM + $sM + $gM, 2)
                }

                if ($sc) {
                    if (-not ($allSrvs -contains $sc)) { [void]$allSrvs.Add($sc) }
                    if ((-not $charsBySrv.ContainsKey($sc)) -or $rid -eq $activeRid -or $cEntry.TotalM -gt $charsBySrv[$sc].TotalM) {
                        $charsBySrv[$sc] = $cEntry
                    }
                }
                if ($null -eq $primaryEntry -or $rid -eq $activeRid) {
                    $primaryEntry = $cEntry
                }
            }
        }

        if ($null -eq $primaryEntry) {
            $fM = if ($rep) { Parse-RssRawToMillions $rep.Food }  else { 0.0 }
            $wM = if ($rep) { Parse-RssRawToMillions $rep.Wood }  else { 0.0 }
            $sM = if ($rep) { Parse-RssRawToMillions $rep.Stone } else { 0.0 }
            $gM = if ($rep) { Parse-RssRawToMillions $rep.Gold }  else { 0.0 }
            $mktInfo = Read-BoxMarketTaxInfo $saveDir $activeRid 0
            $gov  = if ($rep -and $rep.GovernorName) { [string]$rep.GovernorName } elseif ($activeRid) { "ID $activeRid" } else { "--" }
            $alli = if ($rep -and $rep.AllianceName) { [string]$rep.AllianceName } else { "" }
            $primaryEntry = @{
                RoleId   = $activeRid
                Server   = $defSrv
                Name     = $gov
                Alliance = $alli
                CityHall = 0
                HasSnap  = $mktInfo.HasSnap
                MarketLv = $mktInfo.MarketLv
                TaxPct   = $mktInfo.TaxPct
                PosX     = $mktInfo.PosX
                PosY     = $mktInfo.PosY
                FoodM    = $fM
                WoodM    = $wM
                StoneM   = $sM
                GoldM    = $gM
                TotalM   = [Math]::Round($fM + $wM + $sM + $gM, 2)
            }
            if ($defSrv) {
                if (-not ($allSrvs -contains $defSrv)) { [void]$allSrvs.Add($defSrv) }
                $charsBySrv[$defSrv] = $primaryEntry
            }
        }

        if ((-not $primaryEntry.Server) -and $allSrvs.Count -gt 0) {
            $primaryEntry.Server = [string]$allSrvs[0]
        }

        $list += [PSCustomObject]@{
            Box           = $acc
            AccDir        = $d.FullName
            SaveDir       = $saveDir
            DefaultServer = [string]$primaryEntry.Server
            AllServers    = @($allSrvs)
            CharsByServer = $charsBySrv
            Primary       = $primaryEntry
        }
    }
    return @($list)
}

function Resolve-BoxEntryForServer($boxSnap, [string]$srvCode) {
    $sc = Normalize-ServerCode $srvCode
    if ($sc -and $boxSnap.CharsByServer -and $boxSnap.CharsByServer.ContainsKey($sc)) {
        return $boxSnap.CharsByServer[$sc]
    }
    return $boxSnap.Primary
}

function Get-SelectedBoxesForOrderDialog([hashtable]$EditOrder = $null, [string[]]$ExplicitBoxes = $null) {
    $picked = @()
    if ($null -ne $ExplicitBoxes -and @($ExplicitBoxes).Count -gt 0) {
        foreach ($b in @($ExplicitBoxes)) {
            if ($b -and ([string]$b).Trim()) { $picked += ([string]$b).Trim() }
        }
    } elseif ($null -ne $EditOrder -and $EditOrder.Boxes -and @($EditOrder.Boxes).Count -gt 0) {
        foreach ($b in @($EditOrder.Boxes)) {
            if ($b -and ([string]$b).Trim()) { $picked += ([string]$b).Trim() }
        }
    } else {
        if ($null -ne $dgvBox -and -not $dgvBox.IsDisposed -and $dgvBox.SelectedRows.Count -gt 0) {
            foreach ($r in $dgvBox.SelectedRows) {
                $bn = [string]$r.Cells["BoxName"].Value
                if ($bn -and $bn.Trim()) { $picked += $bn.Trim() }
            }
        }
        if ($picked.Count -eq 0 -and $script:SelectedAccName) {
            $picked += [string]$script:SelectedAccName
        }
    }
    if ($picked.Count -eq 0) { return @() }
    $seen = @{}
    $uniq = @()
    foreach ($bn in $picked) {
        if (-not $seen.ContainsKey($bn)) {
            $seen[$bn] = $true
            $uniq += $bn
        }
    }
    return @($uniq | Sort-Object { if ($_ -match '(\d+)$') { [int]$matches[1] } else { 9999 } })
}

function Compute-RssOrderTransferPlan {
    param(
        [array]$BoxItems,
        [hashtable]$NetReqMap,
        [double]$ReservePerBoxM = 1.0
    )

    $resv = [Math]::Max(0.0, [Math]::Round($ReservePerBoxM, 2))
    $itemsArr = @()
    if ($null -ne $BoxItems) {
        foreach ($bi in @($BoxItems)) {
            if ($null -ne $bi -and $null -ne $bi.CharEntry) { $itemsArr += $bi }
        }
    }

    $sortedItems = @($itemsArr | Sort-Object `
        @{ Expression = { [double]$_.CharEntry.TaxPct } }, `
        @{ Expression = {
            $ce = $_.CharEntry
            -([Math]::Max(0.0, [double]$ce.FoodM  - $resv) +
              [Math]::Max(0.0, [double]$ce.WoodM  - $resv) +
              [Math]::Max(0.0, [double]$ce.StoneM - $resv) +
              [Math]::Max(0.0, [double]$ce.GoldM  - $resv))
        } }, `
        @{ Expression = {
            $bn = if ($_.BoxSnap -and $_.BoxSnap.Box) { [string]$_.BoxSnap.Box } else { "" }
            if ($bn -match '(\d+)$') { [int]$matches[1] } else { 9999 }
        } }
    )

    $bestTaxPct  = if ($sortedItems.Count -gt 0) { [double]$sortedItems[0].CharEntry.TaxPct }  else { 8.0 }
    $worstTaxPct = if ($sortedItems.Count -gt 0) { [double]$sortedItems[-1].CharEntry.TaxPct } else { 8.0 }

    $rawHaveMap    = @{ food = 0.0; wood = 0.0; stone = 0.0; gold = 0.0 }
    $availHaveMap  = @{ food = 0.0; wood = 0.0; stone = 0.0; gold = 0.0 }
    $maxNetHaveMap = @{ food = 0.0; wood = 0.0; stone = 0.0; gold = 0.0 }
    $perBoxAlloc   = @{}

    foreach ($it in $sortedItems) {
        $bName = if ($it.BoxSnap -and $it.BoxSnap.Box) { [string]$it.BoxSnap.Box } else { "" }
        $ce = $it.CharEntry
        $tp = [double]$ce.TaxPct
        $keepMul = [Math]::Max(0.05, (1.0 - ($tp / 100.0)))

        $fRaw = [Math]::Max(0.0, [double]$ce.FoodM)
        $wRaw = [Math]::Max(0.0, [double]$ce.WoodM)
        $sRaw = [Math]::Max(0.0, [double]$ce.StoneM)
        $gRaw = [Math]::Max(0.0, [double]$ce.GoldM)

        $fAv = [Math]::Max(0.0, [Math]::Round($fRaw - $resv, 2))
        $wAv = [Math]::Max(0.0, [Math]::Round($wRaw - $resv, 2))
        $sAv = [Math]::Max(0.0, [Math]::Round($sRaw - $resv, 2))
        $gAv = [Math]::Max(0.0, [Math]::Round($gRaw - $resv, 2))

        $rawHaveMap["food"]  += $fRaw
        $rawHaveMap["wood"]  += $wRaw
        $rawHaveMap["stone"] += $sRaw
        $rawHaveMap["gold"]  += $gRaw

        $availHaveMap["food"]  += $fAv
        $availHaveMap["wood"]  += $wAv
        $availHaveMap["stone"] += $sAv
        $availHaveMap["gold"]  += $gAv

        $maxNetHaveMap["food"]  += ($fAv * $keepMul)
        $maxNetHaveMap["wood"]  += ($wAv * $keepMul)
        $maxNetHaveMap["stone"] += ($sAv * $keepMul)
        $maxNetHaveMap["gold"]  += ($gAv * $keepMul)

        if ($bName) {
            $perBoxAlloc[$bName] = @{
                Box        = $bName
                Server     = [string]$ce.Server
                TaxPct     = [Math]::Round($tp, 1)
                RawTotM    = [Math]::Round($fRaw + $wRaw + $sRaw + $gRaw, 2)
                AvailTotM  = [Math]::Round($fAv + $wAv + $sAv + $gAv, 2)
                AvailFood  = $fAv
                AvailWood  = $wAv
                AvailStone = $sAv
                AvailGold  = $gAv
                SendFood   = 0.0
                SendWood   = 0.0
                SendStone  = 0.0
                SendGold   = 0.0
                SendTotM   = 0.0
            }
        }
    }

    foreach ($rk in @("food", "wood", "stone", "gold")) {
        $rawHaveMap[$rk]    = [Math]::Round($rawHaveMap[$rk], 2)
        $availHaveMap[$rk]  = [Math]::Round($availHaveMap[$rk], 2)
        $maxNetHaveMap[$rk] = [Math]::Round($maxNetHaveMap[$rk], 2)
    }

    $netMap   = @{ food = 0.0; wood = 0.0; stone = 0.0; gold = 0.0 }
    $grossMap = @{ food = 0.0; wood = 0.0; stone = 0.0; gold = 0.0 }
    $taxMap   = @{ food = 0.0; wood = 0.0; stone = 0.0; gold = 0.0 }
    $shortMap = @{ food = 0.0; wood = 0.0; stone = 0.0; gold = 0.0 }
    $usedSet  = @{}

    foreach ($rk in @("food", "wood", "stone", "gold")) {
        $wantNet = if ($null -ne $NetReqMap -and $NetReqMap.ContainsKey($rk)) { [Math]::Max(0.0, [Math]::Round([double]$NetReqMap[$rk], 2)) } else { 0.0 }
        $netMap[$rk] = $wantNet
        if ($wantNet -le 0.0001) { continue }

        $remNet   = $wantNet
        $accGross = 0.0
        foreach ($it in $sortedItems) {
            if ($remNet -le 0.0001) { break }
            $bName = if ($it.BoxSnap -and $it.BoxSnap.Box) { [string]$it.BoxSnap.Box } else { "" }
            $rawVal = switch ($rk) {
                "food"  { [double]$it.CharEntry.FoodM }
                "wood"  { [double]$it.CharEntry.WoodM }
                "stone" { [double]$it.CharEntry.StoneM }
                "gold"  { [double]$it.CharEntry.GoldM }
            }
            $avGross = [Math]::Max(0.0, [Math]::Round($rawVal - $resv, 2))
            if ($avGross -le 0.0001) { continue }

            $tp = [double]$it.CharEntry.TaxPct
            $keepMul = [Math]::Max(0.05, (1.0 - ($tp / 100.0)))
            $needGrossHere = $remNet / $keepMul

            if ($needGrossHere -le $avGross + 0.00001) {
                $takeGross = [Math]::Min($avGross, $needGrossHere)
                $accGross += $takeGross
                $remNet    = 0.0
            } else {
                $takeGross = $avGross
                $accGross += $takeGross
                $remNet   -= ($takeGross * $keepMul)
            }

            if ($bName -and $perBoxAlloc.ContainsKey($bName) -and $takeGross -gt 0.0001) {
                $usedSet[$bName] = $true
                $takeRound = [Math]::Round($takeGross, 2)
                switch ($rk) {
                    "food"  { $perBoxAlloc[$bName].SendFood  = $takeRound }
                    "wood"  { $perBoxAlloc[$bName].SendWood  = $takeRound }
                    "stone" { $perBoxAlloc[$bName].SendStone = $takeRound }
                    "gold"  { $perBoxAlloc[$bName].SendGold  = $takeRound }
                }
            }
        }

        if ($remNet -gt 0.0001) {
            $fbTax  = if ($accGross -gt 0.0001) { $worstTaxPct } else { $bestTaxPct }
            $fbKeep = [Math]::Max(0.05, (1.0 - ($fbTax / 100.0)))
            $accGross += ($remNet / $fbKeep)
        }

        $gFinal = [Math]::Round($accGross, 2)
        if ($gFinal -lt $wantNet) { $gFinal = $wantNet }
        $grossMap[$rk] = $gFinal
        $taxMap[$rk]   = [Math]::Max(0.0, [Math]::Round($gFinal - $wantNet, 2))
        $shortMap[$rk] = if ($gFinal -gt $availHaveMap[$rk] + 0.01) {
            [Math]::Max(0.0, [Math]::Round($gFinal - $availHaveMap[$rk], 2))
        } else { 0.0 }
    }

    $shortCnt = 0
    foreach ($rk in @("food", "wood", "stone", "gold")) {
        if ($shortMap[$rk] -gt 0.001) { $shortCnt++ }
    }

    if ($shortCnt -eq 0) {
        $propByRk = @{
            "food"  = "SendFood"
            "wood"  = "SendWood"
            "stone" = "SendStone"
            "gold"  = "SendGold"
        }
        foreach ($rk in @("food", "wood", "stone", "gold")) {
            $sendProp = $propByRk[$rk]
            $targetR  = [Math]::Round([double]$grossMap[$rk], 2)
            $sumAlloc = 0.0
            $allocBoxes = @()
            foreach ($it in $sortedItems) {
                $bName = if ($it.BoxSnap -and $it.BoxSnap.Box) { [string]$it.BoxSnap.Box } else { "" }
                if ($bName -and $perBoxAlloc.ContainsKey($bName)) {
                    $v = [double]$perBoxAlloc[$bName][$sendProp]
                    if ($v -gt 0.0001) {
                        $sumAlloc += $v
                        $allocBoxes += $bName
                    }
                }
            }
            $sumAlloc = [Math]::Round($sumAlloc, 2)
            $delta = [Math]::Round($targetR - $sumAlloc, 2)
            if ([Math]::Abs($delta) -ge 0.009 -and $targetR -gt 0.0001) {
                if ($allocBoxes.Count -gt 0) {
                    $lastBk = $allocBoxes[-1]
                    $cand = [Math]::Round([double]$perBoxAlloc[$lastBk][$sendProp] + $delta, 2)
                    if ($cand -ge 0.0) {
                        $perBoxAlloc[$lastBk][$sendProp] = $cand
                    } else {
                        $remDelta = $delta
                        for ($bi = $allocBoxes.Count - 1; $bi -ge 0; $bi--) {
                            $bk = $allocBoxes[$bi]
                            $curV = [double]$perBoxAlloc[$bk][$sendProp]
                            $nxtV = [Math]::Max(0.0, [Math]::Round($curV + $remDelta, 2))
                            $applied = [Math]::Round($nxtV - $curV, 2)
                            $perBoxAlloc[$bk][$sendProp] = $nxtV
                            $remDelta = [Math]::Round($remDelta - $applied, 2)
                            if ([Math]::Abs($remDelta) -lt 0.009) { break }
                        }
                    }
                } elseif ($sortedItems.Count -gt 0) {
                    $fbBk = if ($sortedItems[-1].BoxSnap -and $sortedItems[-1].BoxSnap.Box) { [string]$sortedItems[-1].BoxSnap.Box } else { "" }
                    if ($fbBk -and $perBoxAlloc.ContainsKey($fbBk) -and $delta -gt 0.0) {
                        $perBoxAlloc[$fbBk][$sendProp] = $delta
                        $usedSet[$fbBk] = $true
                    }
                }
            }
        }
    }

    foreach ($bk in @($perBoxAlloc.Keys)) {
        $ba = $perBoxAlloc[$bk]
        $ba.SendTotM = [Math]::Round($ba.SendFood + $ba.SendWood + $ba.SendStone + $ba.SendGold, 2)
    }

    $rawTot   = [Math]::Round($rawHaveMap["food"]   + $rawHaveMap["wood"]   + $rawHaveMap["stone"]   + $rawHaveMap["gold"],   2)
    $availTot = [Math]::Round($availHaveMap["food"] + $availHaveMap["wood"] + $availHaveMap["stone"] + $availHaveMap["gold"], 2)
    $netTot   = [Math]::Round($netMap["food"]       + $netMap["wood"]       + $netMap["stone"]       + $netMap["gold"],       2)
    $grossTot = [Math]::Round($grossMap["food"]     + $grossMap["wood"]     + $grossMap["stone"]     + $grossMap["gold"],     2)
    $taxTot   = [Math]::Max(0.0, [Math]::Round($grossTot - $netTot, 2))

    $effTaxPct = if ($grossTot -gt 0.01) {
        [Math]::Max(0.0, [Math]::Round(($taxTot / $grossTot) * 100.0, 1))
    } else {
        [Math]::Round($bestTaxPct, 1)
    }

    $pickedBoxes = @()
    foreach ($it in $sortedItems) {
        $bName = if ($it.BoxSnap -and $it.BoxSnap.Box) { [string]$it.BoxSnap.Box } else { "" }
        if ($bName -and $usedSet.ContainsKey($bName)) { $pickedBoxes += $bName }
    }
    if ($pickedBoxes.Count -eq 0) {
        foreach ($it in $sortedItems) {
            $bName = if ($it.BoxSnap -and $it.BoxSnap.Box) { [string]$it.BoxSnap.Box } else { "" }
            if ($bName) { $pickedBoxes += $bName }
        }
    }

    return @{
        BoxCount      = $sortedItems.Count
        ReserveM      = $resv
        RawHaveMap    = $rawHaveMap
        RawTot        = $rawTot
        AvailHaveMap  = $availHaveMap
        AvailTot      = $availTot
        MaxNetHaveMap = $maxNetHaveMap
        NetMap        = $netMap
        NetTot        = $netTot
        GrossMap      = $grossMap
        GrossTot      = $grossTot
        TaxMap        = $taxMap
        TaxTot        = $taxTot
        ShortMap      = $shortMap
        ShortCount    = $shortCnt
        EffectiveTax  = $effTaxPct
        BestTax       = [Math]::Round($bestTaxPct, 1)
        PerBoxAlloc   = $perBoxAlloc
        OptimalBoxes  = $pickedBoxes
    }
}

function Invoke-LookupCustomerByCoord([string]$srvCode, [int]$qx, [int]$qy, $boxSnaps) {
    $sc = Normalize-ServerCode $srvCode

    # 1. Check own Boxes on this Server
    foreach ($bs in @($boxSnaps)) {
        $ce = Resolve-BoxEntryForServer $bs $sc
        if ($ce -and ((-not $sc) -or $ce.Server -eq $sc) -and $ce.PosX -gt 0 -and $ce.PosY -gt 0) {
            if ([Math]::Abs($ce.PosX - $qx) -le 2 -and [Math]::Abs($ce.PosY - $qy) -le 2 -and $ce.Name -and $ce.Name -ne "--") {
                return @{
                    Found    = $true
                    Source   = ("Box " + $bs.Box)
                    Server   = $(if ($ce.Server) { $ce.Server } else { $sc })
                    Name     = $ce.Name
                    Alliance = $ce.Alliance
                    CityHall = $ce.CityHall
                    PlayerId = $ce.RoleId
                    Power    = 0.0
                    X        = $ce.PosX
                    Y        = $ce.PosY
                }
            }
        }
    }

    # 2. Query LIVE running Box on the selected Server via Lua IPC (ApiUpdateViewReq)
    $runningMap = @{}
    try { $runningMap = Get-RunningAccountProcesses } catch {}
    $liveCandidates = @()
    foreach ($bs in @($boxSnaps)) {
        if ($runningMap.ContainsKey($bs.Box)) {
            if ((-not $sc) -or ($bs.AllServers -contains $sc) -or ($bs.DefaultServer -eq $sc)) {
                $liveCandidates += $bs
            }
        }
    }
    if ($liveCandidates.Count -eq 0) {
        foreach ($bs in @($boxSnaps)) {
            if ($runningMap.ContainsKey($bs.Box)) { $liveCandidates += $bs }
        }
    }

    if ($liveCandidates.Count -gt 0) {
        $pickBox = $liveCandidates[0]
        $rFile = Join-Path $pickBox.SaveDir "coord_result.txt"
        if (Test-Path -LiteralPath $rFile) {
            try {
                $resRaw = [System.IO.File]::ReadAllText($rFile, [System.Text.Encoding]::UTF8).Trim()
                $rp = $resRaw.Split("|")
                if ($rp.Count -ge 8 -and $rp[1] -eq "FOUND" -and $rp[2]) {
                    $fx = [int]$rp[6]; $fy = [int]$rp[7]
                    if ([Math]::Abs($fx - $qx) -le 2 -and [Math]::Abs($fy - $qy) -le 2) {
                        $gName = $rp[2].Trim()
                        $aAbbr = $rp[3].Trim()
                        $chLv  = [int]$rp[4]
                        $foundPlayerId = $rp[5].Trim()
                        $pwr   = 0.0
                        if ($rp.Count -ge 9) { [void][double]::TryParse($rp[8], [System.Globalization.NumberStyles]::Any, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$pwr) }
                        $foundSrv = if ($sc) { $sc } else { $pickBox.DefaultServer }
                        Save-CoordCacheEntry $foundSrv $qx $qy $gName $aAbbr $chLv $foundPlayerId
                        return @{
                            Found    = $true
                            Source   = ("Live Map (" + $pickBox.Box + ")")
                            Server   = $foundSrv
                            Name     = $gName
                            Alliance = $aAbbr
                            CityHall = $chLv
                            PlayerId = $foundPlayerId
                            Power    = $pwr
                            X        = $fx
                            Y        = $fy
                        }
                    }
                }
            } catch {}
        }
    }

    # 3. Check recent coord_result.txt in Box save folders & persisted coordinate cache
    foreach ($bs in @($boxSnaps)) {
        if ((-not $sc) -or ($bs.AllServers -contains $sc) -or ($bs.DefaultServer -eq $sc)) {
            $prevResFile = Join-Path $bs.SaveDir "coord_result.txt"
            if (Test-Path -LiteralPath $prevResFile) {
                try {
                    $prevRaw = [System.IO.File]::ReadAllText($prevResFile, [System.Text.Encoding]::UTF8).Trim()
                    $prp = $prevRaw.Split("|")
                    if ($prp.Count -ge 8 -and $prp[1] -eq "FOUND" -and $prp[2]) {
                        $px = [int]$prp[6]; $py = [int]$prp[7]
                        if ([Math]::Abs($px - $qx) -le 2 -and [Math]::Abs($py - $qy) -le 2) {
                            $pgName = $prp[2].Trim()
                            $paAbbr = $prp[3].Trim()
                            $pchLv  = [int]$prp[4]
                            $pPlayerId = $prp[5].Trim()
                            $ppwr   = 0.0
                            if ($prp.Count -ge 9) { [void][double]::TryParse($prp[8], [System.Globalization.NumberStyles]::Any, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$ppwr) }
                            $pSrv = if ($sc) { $sc } else { $bs.DefaultServer }
                            Save-CoordCacheEntry $pSrv $qx $qy $pgName $paAbbr $pchLv $pPlayerId
                            return @{
                                Found    = $true
                                Source   = ("Save (" + $bs.Box + ")")
                                Server   = $pSrv
                                Name     = $pgName
                                Alliance = $paAbbr
                                CityHall = $pchLv
                                PlayerId = $pPlayerId
                                Power    = $ppwr
                                X        = $px
                                Y        = $py
                            }
                        }
                    }
                } catch {}
            }
        }
    }

    $cMap = Load-CoordCacheFromDisk
    $ck = "${sc}_${qx}_${qy}"
    if ($cMap.ContainsKey($ck)) {
        $hit = $cMap[$ck]
        return @{
            Found    = $true
            Source   = "Cache"
            Server   = $hit.Server
            Name     = $hit.Name
            Alliance = $hit.Alliance
            CityHall = $hit.CityHall
            PlayerId = $hit.PlayerId
            Power    = 0.0
            X        = $hit.X
            Y        = $hit.Y
        }
    }
    foreach ($v in $cMap.Values) {
        if (((-not $sc) -or $v.Server -eq $sc) -and [Math]::Abs([int]$v.X - $qx) -le 2 -and [Math]::Abs([int]$v.Y - $qy) -le 2) {
            return @{
                Found    = $true
                Source   = "Cache"
                Server   = $v.Server
                Name     = $v.Name
                Alliance = $v.Alliance
                CityHall = $v.CityHall
                PlayerId = $v.PlayerId
                Power    = 0.0
                X        = $v.X
                Y        = $v.Y
            }
        }
    }

    # 4. Check Order History matching (Server, X, Y)
    foreach ($ord in $script:RssOrdersList) {
        $ox = 0; $oy = 0
        if ([int]::TryParse([string]$ord.CoordX, [ref]$ox) -and [int]::TryParse([string]$ord.CoordY, [ref]$oy)) {
            $osrv = Normalize-ServerCode ([string]$ord.Server)
            if (((-not $sc) -or $osrv -eq $sc) -and [Math]::Abs($ox - $qx) -le 2 -and [Math]::Abs($oy - $qy) -le 2 -and $ord.Customer) {
                return @{
                    Found    = $true
                    Source   = (U "L\u1ecbch s\u1eed \u0111\u01a1n")
                    Server   = $osrv
                    Name     = [string]$ord.Customer
                    Alliance = ""
                    CityHall = 0
                    PlayerId = ""
                    Power    = 0.0
                    X        = $ox
                    Y        = $oy
                }
            }
        }
    }

    return @{
        Found      = $false
        LiveTested = ($liveCandidates.Count -gt 0)
        HasSrvBox  = (@($boxSnaps | Where-Object { ($_.AllServers -contains $sc) -or ($_.DefaultServer -eq $sc) }).Count -gt 0)
    }
}

function Show-CreateOrderDialog {
    param(
        [hashtable]$EditOrder = $null,
        [string[]]$ExplicitBoxes = $null
    )

    Load-OrderPrefsFromDisk
    if ($null -eq $EditOrder -or $null -eq $script:RssOrdersList -or $script:RssOrdersList.Count -eq 0) {
        Load-RssOrdersFromDisk
    }
    if ($null -ne $EditOrder -and $EditOrder.Id) {
        for ($li = 0; $li -lt $script:RssOrdersList.Count; $li++) {
            $candOrd = $script:RssOrdersList[$li]
            if ($null -ne $candOrd -and [string]$candOrd.Id -eq [string]$EditOrder.Id) {
                if (-not [object]::ReferenceEquals($candOrd, $EditOrder)) {
                    $script:RssOrdersList[$li] = $EditOrder
                }
                break
            }
        }
    }
    $isEdit = ($null -ne $EditOrder)

    $selectedBoxNames = @(Get-SelectedBoxesForOrderDialog $EditOrder $ExplicitBoxes)
    if ($selectedBoxNames.Count -eq 0) {
        [System.Windows.Forms.MessageBox]::Show(
            (U "Vui l\u00f2ng b\u00f4i ch\u1ecdn c\u00e1c Box c\u1ea7n chuy\u1ec3n t\u00e0i nguy\u00ean \u1edf b\u1ea3ng [BOX / C\u1ea4U H\u00ccNH] (ho\u1eb7c t\u00edch [Ch\u1ecdn t\u1ea5t c\u1ea3]) tr\u01b0\u1edbc khi \u1ea5n [T\u1ea1o \u0110\u01a1n]!"),
            (U "Ch\u01b0a ch\u1ecdn Box chuy\u1ec3n \u0111\u01a1n")
        ) | Out-Null
        return $false
    }

    $selectedSnaps = @(Get-AllBoxesRssSnapshot $selectedBoxNames)
    if ($selectedSnaps.Count -eq 0) {
        [System.Windows.Forms.MessageBox]::Show(
            (U "Kh\u00f4ng t\u00ecm th\u1ea5y d\u1eef li\u1ec7u c\u1ee7a c\u00e1c Box \u0111\u00e3 ch\u1ecdn trong th\u01b0 m\u1ee5c Accounts!"),
            (U "Th\u00f4ng b\u00e1o")
        ) | Out-Null
        return $false
    }

    # Infer dominant Kingdom/Server across selected Boxes so multi-character Boxes match automatically
    $srvCountMap = @{}
    foreach ($bs in $selectedSnaps) {
        $candSrvs = if ($bs.DefaultServer) { @($bs.DefaultServer) } else { @($bs.AllServers) }
        foreach ($sc in $candSrvs) {
            if (-not $sc) { continue }
            if (-not $srvCountMap.ContainsKey($sc)) { $srvCountMap[$sc] = 0 }
            $srvCountMap[$sc] = [int]$srvCountMap[$sc] + 1
        }
    }
    $dominantSrv = ""
    $bestSrvHits = -1
    foreach ($sk in $srvCountMap.Keys) {
        if ([int]$srvCountMap[$sk] -gt $bestSrvHits) {
            $bestSrvHits = [int]$srvCountMap[$sk]
            $dominantSrv = [string]$sk
        }
    }
    if ($isEdit -and $EditOrder.Server) {
        $edSrv = Normalize-ServerCode ([string]$EditOrder.Server)
        if ($edSrv) { $dominantSrv = $edSrv }
    }

    $selectedBoxItems = @()
    foreach ($bs in $selectedSnaps) {
        $ce = Resolve-BoxEntryForServer $bs $dominantSrv
        $selectedBoxItems += [PSCustomObject]@{ BoxSnap = $bs; CharEntry = $ce }
    }

    $scrArea = if ($null -ne $form -and -not $form.IsDisposed) {
        [System.Windows.Forms.Screen]::FromControl($form).WorkingArea
    } else {
        [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
    }
    $dlgW = [Math]::Min(1040, [Math]::Max(960, $scrArea.Width - 72))
    $dlgH = 524

    $dlg = New-Object System.Windows.Forms.Form
    $dlgTitle = if ($isEdit) { U "S\u1eeda \u0110\u01a1n Giao T\u00e0i Nguy\u00ean (RSS)" } else { U "T\u1ea1o \u0110\u01a1n Giao T\u00e0i Nguy\u00ean (RSS)" }
    Initialize-ModernDialog $dlg $dlgTitle $dlgW $dlgH
    $dlg.FormBorderStyle = "Sizable"
    $dlg.MaximizeBox = $true
    $dlg.MinimumSize = New-Object System.Drawing.Size(960, 516)

    $innerW = $dlg.ClientSize.Width - 32
    $subTxt = (U "\u0110\u00e3 nh\u1eadn ") + $selectedBoxItems.Count + (U " Box \u0111\u00e3 ch\u1ecdn ngo\u00e0i b\u1ea3ng ch\u00ednh \u2022 T\u1ef1 \u0111\u1ed9ng ch\u1eeba t\u00e0i nguy\u00ean gi\u1eef l\u1ea1i m\u1ed7i Box & t\u1ef1 \u0111\u1ed9ng b\u00f9 thu\u1ebf Ch\u1ee3 ngay khi nh\u1eadp.")
    $ordBanner = New-FeatureBanner $dlg 16 8 $innerW "" $dlgTitle $subTxt "gold" $script:UiPrimaryBlue $null
    $ordBanner.Anchor = "Top, Left, Right"

    $orderIdVal = if ($isEdit) { [string]$EditOrder.Id } else { New-RssOrderId }
    $initReserveM = if ($isEdit -and $null -ne $EditOrder.ReserveM) {
        [Math]::Max(0.0, [double]$EditOrder.ReserveM)
    } elseif ($script:OrderPrefs -and $null -ne $script:OrderPrefs.ReservePerBoxM) {
        [Math]::Max(0.0, [double]$script:OrderPrefs.ReservePerBoxM)
    } else { 1.0 }

    function Add-OrdLbl($parent, [string]$txt, [int]$x, [int]$y, [int]$w) {
        $l = New-Object System.Windows.Forms.Label
        $l.Text = $txt
        $l.UseMnemonic = $false
        $l.ForeColor = $script:UiTextMuted
        $l.Font = New-Object System.Drawing.Font("Segoe UI", 7.85)
        $l.Location = New-Object System.Drawing.Point($x, $y)
        $l.Size = New-Object System.Drawing.Size($w, 15)
        $parent.Controls.Add($l)
        return $l
    }

    function Add-OrdBox($parent, [int]$x, [int]$y, [int]$w, [string]$val = "", [bool]$center = $false) {
        $tb = New-Object System.Windows.Forms.TextBox
        $tb.AutoSize = $false
        $tb.Location = New-Object System.Drawing.Point($x, $y)
        $tb.Size = New-Object System.Drawing.Size($w, 26)
        $tb.BackColor = [System.Drawing.Color]::FromArgb(15, 18, 26)
        $tb.ForeColor = $script:UiTextPrimary
        $tb.BorderStyle = "FixedSingle"
        $tb.Font = New-Object System.Drawing.Font("Segoe UI", 9.0, $(if ($center) { [System.Drawing.FontStyle]::Bold } else { [System.Drawing.FontStyle]::Regular }))
        if ($center) { $tb.TextAlign = "Center" }
        $tb.Text = $val
        $parent.Controls.Add($tb)
        return $tb
    }

    # ==========================================================================
    # SECTION 1: THONG TIN KHACH HANG (TOA DO X, Y -> TIM -> TEN KHACH & GHI CHU)
    # ==========================================================================
    [void](New-UiSectionHeader $dlg (U "1. Th\u00f4ng tin Kh\u00e1ch h\u00e0ng (T\u1ecda \u0111\u1ed9 nh\u1eadn t\u00e0i nguy\u00ean)") 16 58 460)

    $lblCode = New-Object System.Windows.Forms.Label
    $lblCode.Text = (U "M\u00e3 \u0111\u01a1n: ") + $orderIdVal
    $lblCode.ForeColor = [System.Drawing.Color]::FromArgb(96, 165, 250)
    $lblCode.Font = New-Object System.Drawing.Font("Segoe UI", 8.5, [System.Drawing.FontStyle]::Bold)
    $lblCode.TextAlign = "MiddleRight"
    $lblCode.Location = New-Object System.Drawing.Point(($dlg.ClientSize.Width - 260), 58)
    $lblCode.Size = New-Object System.Drawing.Size(244, 18)
    $lblCode.Anchor = "Top, Right"
    $dlg.Controls.Add($lblCode)

    [void](Add-OrdLbl $dlg (U "T\u1ecda \u0111\u1ed9 X") 16 80 80)
    $tbCoordX = Add-OrdBox $dlg 16 97 80 $(if ($isEdit) { [string]$EditOrder.CoordX } else { "" }) $true

    [void](Add-OrdLbl $dlg (U "T\u1ecda \u0111\u1ed9 Y") 104 80 80)
    $tbCoordY = Add-OrdBox $dlg 104 97 80 $(if ($isEdit) { [string]$EditOrder.CoordY } else { "" }) $true

    $btnFindCust = New-MinimalButton (U "T\u00ecm") 192 97 76 26 $true
    $dlg.Controls.Add($btnFindCust)

    [void](Add-OrdLbl $dlg (U "T\u00ean kh\u00e1ch / Nh\u00e2n v\u1eadt nh\u1eadn (\u1ea4n [T\u00ecm] ho\u1eb7c nh\u1eadp)") 278 80 310)
    $tbCust = Add-OrdBox $dlg 278 97 310 $(if ($isEdit) { [string]$EditOrder.Customer } else { "" }) $false
    $tbCust.BackColor = [System.Drawing.Color]::FromArgb(18, 24, 36)
    $tbCust.ForeColor = [System.Drawing.Color]::FromArgb(147, 197, 253)
    $tbCust.Font      = New-Object System.Drawing.Font("Segoe UI", 9.0, [System.Drawing.FontStyle]::Bold)

    $noteX = 598
    $noteW = [Math]::Max(180, ($dlg.ClientSize.Width - 16 - $noteX))
    [void](Add-OrdLbl $dlg (U "Ghi ch\u00fa \u0111\u01a1n h\u00e0ng") $noteX 80 $noteW)
    $tbNote = Add-OrdBox $dlg $noteX 97 $noteW $(if ($isEdit) { [string]$EditOrder.Note } else { "" }) $false
    $tbNote.Anchor = "Top, Left, Right"

    $boxPreviewStr = if ($selectedBoxNames.Count -le 6) {
        $selectedBoxNames -join ", "
    } else {
        ($selectedBoxNames[0..5] -join ", ") + " (+" + ($selectedBoxNames.Count - 6) + " Box)"
    }
    $lblLookupStatus = New-Object System.Windows.Forms.Label
    $lblLookupStatus.Text = (U "Box \u0111\u00e3 ch\u1ecdn (") + $selectedBoxNames.Count + "): " + $boxPreviewStr + (U "  \u2022  Nh\u1eadp X, Y \u1ea5n [T\u00ecm] \u0111\u1ec3 t\u1ef1 \u0111i\u1ec1n t\u00ean kh\u00e1ch.")
    $lblLookupStatus.UseMnemonic = $false
    $lblLookupStatus.ForeColor = $script:UiTextMuted
    $lblLookupStatus.Font = New-Object System.Drawing.Font("Segoe UI", 7.65)
    $lblLookupStatus.Location = New-Object System.Drawing.Point(16, 126)
    $lblLookupStatus.Size = New-Object System.Drawing.Size($innerW, 16)
    $lblLookupStatus.Anchor = "Top, Left, Right"
    $dlg.Controls.Add($lblLookupStatus)

    # ==========================================================================
    # SECTION 2: SO LUONG KHACH NHAN + GIU LAI MOI BOX (STEPPER [- SO M +] LIEN KHOI)
    # ==========================================================================
    [void](New-UiSectionHeader $dlg (U "2. S\u1ed1 l\u01b0\u1ee3ng Kh\u00e1ch nh\u1eadn (Tri\u1ec7u M \u2022 T\u1ef1 b\u00f9 thu\u1ebf)") 16 150 300)

    $lblResvTag = New-Object System.Windows.Forms.Label
    $lblResvTag.Text = U "Gi\u1eef l\u1ea1i / Box:"
    $lblResvTag.UseMnemonic = $false
    $lblResvTag.TextAlign = "MiddleRight"
    $lblResvTag.ForeColor = [System.Drawing.Color]::FromArgb(253, 224, 71)
    $lblResvTag.Font = New-Object System.Drawing.Font("Segoe UI", 8.15, [System.Drawing.FontStyle]::Bold)
    $lblResvTag.Location = New-Object System.Drawing.Point(($dlg.ClientSize.Width - 594), 148)
    $lblResvTag.Size = New-Object System.Drawing.Size(86, 22)
    $lblResvTag.Anchor = "Top, Right"
    $dlg.Controls.Add($lblResvTag)

    $numReserve = New-UiDecimalStepper $dlg ($dlg.ClientSize.Width - 504) 147 106 24 0.0 99999.0 1.0 $initReserveM "M"
    $numReserve.TextForeColor = [System.Drawing.Color]::FromArgb(253, 224, 71)
    $numReserve.Anchor = "Top, Right"

    $chipM10  = New-UiChip $dlg "-10M"                 ($dlg.ClientSize.Width - 388) 147 48 24
    $chipP10  = New-UiChip $dlg "+10M"                 ($dlg.ClientSize.Width - 336) 147 48 24
    $chipP50  = New-UiChip $dlg "+50M"                 ($dlg.ClientSize.Width - 284) 147 48 24
    $chipP100 = New-UiChip $dlg "+100M"                ($dlg.ClientSize.Width - 232) 147 54 24
    $chipMax  = New-UiChip $dlg (U "L\u1ea5y Max kho") ($dlg.ClientSize.Width - 174) 147 92 24
    $chipZero = New-UiChip $dlg (U "X\u00f3a 0")       ($dlg.ClientSize.Width - 78)  147 62 24
    foreach ($chp in @($chipM10, $chipP10, $chipP50, $chipP100, $chipMax, $chipZero)) {
        $chp.Anchor = "Top, Right"
    }

    $pnlRssRow = New-Object System.Windows.Forms.Panel
    $pnlRssRow.Location = New-Object System.Drawing.Point(16, 177)
    $pnlRssRow.Size = New-Object System.Drawing.Size($innerW, 44)
    $pnlRssRow.Anchor = "Top, Left, Right"
    $pnlRssRow.BackColor = $dlg.BackColor
    $dlg.Controls.Add($pnlRssRow)

    $initF = if ($isEdit) { [Math]::Max(0.0, [double]$EditOrder.NetFood) }  else { 0.0 }
    $initW = if ($isEdit) { [Math]::Max(0.0, [double]$EditOrder.NetWood) }  else { 0.0 }
    $initS = if ($isEdit) { [Math]::Max(0.0, [double]$EditOrder.NetStone) } else { 0.0 }
    $initG = if ($isEdit) { [Math]::Max(0.0, [double]$EditOrder.NetGold) }  else { 0.0 }

    $rssDefs = @(
        @{ Kind = "food";  Label = (U "L\u00faa");  Col = [System.Drawing.Color]::FromArgb(250, 204, 21);  Init = $initF },
        @{ Kind = "wood";  Label = (U "G\u1ed7");   Col = [System.Drawing.Color]::FromArgb(251, 146, 60);  Init = $initW },
        @{ Kind = "stone"; Label = (U "\u0110\u00e1"); Col = [System.Drawing.Color]::FromArgb(203, 213, 225); Init = $initS },
        @{ Kind = "gold";  Label = (U "V\u00e0ng"); Col = [System.Drawing.Color]::FromArgb(253, 224, 71);  Init = $initG }
    )

    $rssCards       = @()
    $rssInputs      = @{}
    $rssAvailLabels = @{}

    for ($ri = 0; $ri -lt 4; $ri++) {
        $rd = $rssDefs[$ri]
        $card = New-Object System.Windows.Forms.Panel
        $card.Size = New-Object System.Drawing.Size(240, 42)
        $card.Location = New-Object System.Drawing.Point(($ri * 248), 0)
        $card.BackColor = $script:UiSurface
        $card.BorderStyle = "FixedSingle"
        $pnlRssRow.Controls.Add($card)
        $rssCards += $card

        $pb = New-Object System.Windows.Forms.PictureBox
        $pb.Location = New-Object System.Drawing.Point(8, 10)
        $pb.Size = New-Object System.Drawing.Size(20, 20)
        $pb.SizeMode = "Zoom"
        try { $pb.Image = [RoKWin32]::GetResourceIcon($rd.Kind, 20, $false) } catch {}
        $card.Controls.Add($pb)

        $lbName = New-Object System.Windows.Forms.Label
        $lbName.Text = $rd.Label
        $lbName.UseMnemonic = $false
        $lbName.ForeColor = $rd.Col
        $lbName.Font = New-Object System.Drawing.Font("Segoe UI", 8.85, [System.Drawing.FontStyle]::Bold)
        $lbName.Location = New-Object System.Drawing.Point(32, 4)
        $lbName.Size = New-Object System.Drawing.Size(68, 16)
        $card.Controls.Add($lbName)

        $lbSub = New-Object System.Windows.Forms.Label
        $lbSub.Text = "Kho: 0"
        $lbSub.UseMnemonic = $false
        $lbSub.ForeColor = $script:UiTextMuted
        $lbSub.Font = New-Object System.Drawing.Font("Segoe UI", 7.35)
        $lbSub.Location = New-Object System.Drawing.Point(32, 21)
        $lbSub.Size = New-Object System.Drawing.Size(72, 15)
        $card.Controls.Add($lbSub)
        $rssAvailLabels[$rd.Kind] = $lbSub

        $stInput = New-UiDecimalStepper $card 104 7 126 26 0.0 999999.0 1.0 $rd.Init "M"
        $stInput.Anchor = "Top, Left, Right"
        $stInput.Tag = $rd.Kind
        $stInput.Add_BoxGotFocus({
            param($s, $e)
            if ($script:OrdDlgCtx) { $script:OrdDlgCtx.LastFocusedRssKind = [string]$s.Tag }
        })
        $stInput.Add_ValueChanged({
            param($s, $e)
            if ($script:OrdDlgCtx) { & $script:OrdDlgCtx.RefreshUi }
        })
        $rssInputs[$rd.Kind] = $stInput
    }

    $layoutRssCards = {
        $totW = [Math]::Max(680, $pnlRssRow.ClientSize.Width)
        $gap = 8
        $cW = [int][Math]::Floor(($totW - ($gap * 3)) / 4.0)
        for ($i = 0; $i -lt $rssCards.Count; $i++) {
            $cx = $i * ($cW + $gap)
            $actualW = if ($i -eq 3) { $totW - $cx } else { $cW }
            $rssCards[$i].Location = New-Object System.Drawing.Point($cx, 0)
            $rssCards[$i].Size     = New-Object System.Drawing.Size($actualW, 42)
        }
    }
    $pnlRssRow.Add_Resize($layoutRssCards)
    & $layoutRssCards

    # ==========================================================================
    # SECTION 3: 2 KHUNG 50% - 50% RONG RAI, CAN DOI (TRAI: BOX DA CHON | PHAI: 1 BANG TONG HOP)
    # ==========================================================================
    [void](New-UiSectionHeader $dlg (U "3. C\u00e1c Box \u0111\u00e3 ch\u1ecdn & B\u1ea3ng t\u1ed5ng h\u1ee3p Xu\u1ea5t kho (\u0110\u00e3 tr\u1eeb Gi\u1eef l\u1ea1i & T\u1ef1 b\u00f9 thu\u1ebf)") 16 229 680)

    $pnlBottomZone = New-Object System.Windows.Forms.Panel
    $pnlBottomZone.Location = New-Object System.Drawing.Point(16, 251)
    $pnlBottomZone.Size = New-Object System.Drawing.Size($innerW, 214)
    $pnlBottomZone.Anchor = "Top, Bottom, Left, Right"
    $pnlBottomZone.BackColor = $dlg.BackColor
    $dlg.Controls.Add($pnlBottomZone)

    # --- LEFT FRAME (50%): SELECTED BOXES WITH L / G / D / V PER BOX ---
    $pnlSelBoxes = New-Object System.Windows.Forms.Panel
    $pnlSelBoxes.Size = New-Object System.Drawing.Size(488, 212)
    $pnlSelBoxes.BackColor = $script:UiSurface
    $pnlSelBoxes.BorderStyle = "FixedSingle"
    $pnlBottomZone.Controls.Add($pnlSelBoxes)

    $barSelTop = New-Object System.Windows.Forms.Panel
    $barSelTop.Dock = "Top"
    $barSelTop.Height = 3
    $barSelTop.BackColor = [System.Drawing.Color]::FromArgb(56, 189, 248)
    $pnlSelBoxes.Controls.Add($barSelTop)

    $lblSelBoxTitle = New-Object System.Windows.Forms.Label
    $lblSelBoxTitle.Text = (U "Danh s\u00e1ch Box \u0110\u00e3 Ch\u1ecdn (") + $selectedBoxItems.Count + " Box)"
    $lblSelBoxTitle.UseMnemonic = $false
    $lblSelBoxTitle.ForeColor = [System.Drawing.Color]::FromArgb(56, 189, 248)
    $lblSelBoxTitle.Font = New-Object System.Drawing.Font("Segoe UI", 8.75, [System.Drawing.FontStyle]::Bold)
    $lblSelBoxTitle.Location = New-Object System.Drawing.Point(10, 6)
    $lblSelBoxTitle.Size = New-Object System.Drawing.Size(466, 17)
    $lblSelBoxTitle.Anchor = "Top, Left, Right"
    $pnlSelBoxes.Controls.Add($lblSelBoxTitle)

    $lblSelBoxSub = New-Object System.Windows.Forms.Label
    $lblSelBoxSub.Text = "--"
    $lblSelBoxSub.UseMnemonic = $false
    $lblSelBoxSub.ForeColor = $script:UiTextMuted
    $lblSelBoxSub.Font = New-Object System.Drawing.Font("Segoe UI", 7.6)
    $lblSelBoxSub.Location = New-Object System.Drawing.Point(10, 23)
    $lblSelBoxSub.Size = New-Object System.Drawing.Size(466, 15)
    $lblSelBoxSub.Anchor = "Top, Left, Right"
    $pnlSelBoxes.Controls.Add($lblSelBoxSub)

    $dgvSelBoxes = New-StyledGrid $false
    $dgvSelBoxes.Location = New-Object System.Drawing.Point(0, 41)
    $dgvSelBoxes.Size = New-Object System.Drawing.Size(486, 169)
    $dgvSelBoxes.Anchor = "Top, Bottom, Left, Right"
    $dgvSelBoxes.ShowCellToolTips = $true
    $dgvSelBoxes.ColumnHeadersHeight = 23
    $dgvSelBoxes.RowTemplate.Height = 23
    [void]$dgvSelBoxes.Columns.Add("Box", "Box")
    [void]$dgvSelBoxes.Columns.Add("Srv", "KD")
    [void]$dgvSelBoxes.Columns.Add("Tax", (U "Thu\u1ebf"))
    [void]$dgvSelBoxes.Columns.Add("Food", (U "L\u00faa"))
    [void]$dgvSelBoxes.Columns.Add("Wood", (U "G\u1ed7"))
    [void]$dgvSelBoxes.Columns.Add("Stone", (U "\u0110\u00e1"))
    [void]$dgvSelBoxes.Columns.Add("Gold", (U "V\u00e0ng"))
    $dgvSelBoxes.Columns["Box"].Width   = 64
    $dgvSelBoxes.Columns["Srv"].Width   = 52
    $dgvSelBoxes.Columns["Tax"].Width   = 48
    $dgvSelBoxes.Columns["Food"].Width  = 78
    $dgvSelBoxes.Columns["Wood"].Width  = 78
    $dgvSelBoxes.Columns["Stone"].Width = 78
    $dgvSelBoxes.Columns["Gold"].AutoSizeMode = [System.Windows.Forms.DataGridViewAutoSizeColumnMode]::Fill
    $dgvSelBoxes.Columns["Srv"].DefaultCellStyle.Alignment = "MiddleCenter"
    $dgvSelBoxes.Columns["Srv"].HeaderCell.Style.Alignment = "MiddleCenter"
    foreach ($cn in @("Tax", "Food", "Wood", "Stone", "Gold")) {
        $dgvSelBoxes.Columns[$cn].DefaultCellStyle.Alignment = "MiddleRight"
        $dgvSelBoxes.Columns[$cn].HeaderCell.Style.Alignment = "MiddleRight"
    }
    $pnlSelBoxes.Controls.Add($dgvSelBoxes)

    # --- RIGHT FRAME (50%): SINGLE UNIFIED SUMMARY TABLE (KHO KHA DUNG | XUAT DA BU THUE | KHACH NHAN) ---
    $pnlSumCard = New-Object System.Windows.Forms.Panel
    $pnlSumCard.Size = New-Object System.Drawing.Size(488, 212)
    $pnlSumCard.BackColor = $script:UiSurface
    $pnlSumCard.BorderStyle = "FixedSingle"
    $pnlBottomZone.Controls.Add($pnlSumCard)

    $accentGreen = [System.Drawing.Color]::FromArgb(74, 222, 128)
    $barSumTop = New-Object System.Windows.Forms.Panel
    $barSumTop.Dock = "Top"
    $barSumTop.Height = 3
    $barSumTop.BackColor = $accentGreen
    $pnlSumCard.Controls.Add($barSumTop)

    $lblSumTitle = New-Object System.Windows.Forms.Label
    $lblSumTitle.Text = U "B\u1ea3ng T\u1ed5ng H\u1ee3p \u0110\u01a1n H\u00e0ng (\u0110\u00e3 T\u1ef1 B\u00f9 Thu\u1ebf)"
    $lblSumTitle.UseMnemonic = $false
    $lblSumTitle.ForeColor = $accentGreen
    $lblSumTitle.Font = New-Object System.Drawing.Font("Segoe UI", 8.75, [System.Drawing.FontStyle]::Bold)
    $lblSumTitle.Location = New-Object System.Drawing.Point(12, 6)
    $lblSumTitle.Size = New-Object System.Drawing.Size(462, 17)
    $lblSumTitle.Anchor = "Top, Left, Right"
    $pnlSumCard.Controls.Add($lblSumTitle)

    $lblSumSub = New-Object System.Windows.Forms.Label
    $lblSumSub.Text = "--"
    $lblSumSub.UseMnemonic = $false
    $lblSumSub.ForeColor = $script:UiTextMuted
    $lblSumSub.Font = New-Object System.Drawing.Font("Segoe UI", 7.6)
    $lblSumSub.Location = New-Object System.Drawing.Point(12, 23)
    $lblSumSub.Size = New-Object System.Drawing.Size(462, 15)
    $lblSumSub.Anchor = "Top, Left, Right"
    $pnlSumCard.Controls.Add($lblSumSub)

    $hdrSum = New-Object System.Windows.Forms.Panel
    $hdrSum.Location = New-Object System.Drawing.Point(0, 41)
    $hdrSum.Size = New-Object System.Drawing.Size(486, 23)
    $hdrSum.Anchor = "Top, Left, Right"
    $hdrSum.BackColor = [System.Drawing.Color]::FromArgb(16, 20, 30)
    $pnlSumCard.Controls.Add($hdrSum)

    $sh1 = New-Object System.Windows.Forms.Label
    $sh1.Text = U "T\u00e0i nguy\u00ean"
    $sh1.ForeColor = $script:UiTextMuted
    $sh1.Font = New-Object System.Drawing.Font("Segoe UI", 7.65, [System.Drawing.FontStyle]::Bold)
    $sh1.Location = New-Object System.Drawing.Point(12, 3)
    $sh1.Size = New-Object System.Drawing.Size(92, 17)
    $hdrSum.Controls.Add($sh1)

    $sh2 = New-Object System.Windows.Forms.Label
    $sh2.Text = U "Kho kh\u1ea3 d\u1ee5ng"
    $sh2.ForeColor = $script:UiTextMuted
    $sh2.Font = New-Object System.Drawing.Font("Segoe UI", 7.65, [System.Drawing.FontStyle]::Bold)
    $sh2.TextAlign = "MiddleRight"
    $sh2.Location = New-Object System.Drawing.Point(108, 3)
    $sh2.Size = New-Object System.Drawing.Size(108, 17)
    $hdrSum.Controls.Add($sh2)

    $sh3 = New-Object System.Windows.Forms.Label
    $sh3.Text = U "Xu\u1ea5t \u0111\u00e3 b\u00f9 thu\u1ebf"
    $sh3.ForeColor = $script:UiTextMuted
    $sh3.Font = New-Object System.Drawing.Font("Segoe UI", 7.65, [System.Drawing.FontStyle]::Bold)
    $sh3.TextAlign = "MiddleRight"
    $sh3.Location = New-Object System.Drawing.Point(220, 3)
    $sh3.Size = New-Object System.Drawing.Size(140, 17)
    $hdrSum.Controls.Add($sh3)

    $sh4 = New-Object System.Windows.Forms.Label
    $sh4.Text = U "Kh\u00e1ch nh\u1eadn"
    $sh4.ForeColor = $script:UiTextMuted
    $sh4.Font = New-Object System.Drawing.Font("Segoe UI", 7.65, [System.Drawing.FontStyle]::Bold)
    $sh4.TextAlign = "MiddleRight"
    $sh4.Location = New-Object System.Drawing.Point(364, 3)
    $sh4.Size = New-Object System.Drawing.Size(110, 17)
    $sh4.Anchor = "Top, Left, Right"
    $hdrSum.Controls.Add($sh4)

    $sumAvailLbls = @{}
    $sumGrossLbls = @{}
    $sumNetLbls   = @{}

    for ($ri = 0; $ri -lt 4; $ri++) {
        $rd = $rssDefs[$ri]
        $ry = 72 + ($ri * 27)

        $ico = New-Object System.Windows.Forms.PictureBox
        $ico.Location = New-Object System.Drawing.Point(12, ($ry + 2))
        $ico.Size = New-Object System.Drawing.Size(16, 16)
        $ico.SizeMode = "Zoom"
        try { $ico.Image = [RoKWin32]::GetResourceIcon($rd.Kind, 16, $false) } catch {}
        $pnlSumCard.Controls.Add($ico)

        $ln = New-Object System.Windows.Forms.Label
        $ln.Text = $rd.Label
        $ln.UseMnemonic = $false
        $ln.ForeColor = $rd.Col
        $ln.Font = New-Object System.Drawing.Font("Segoe UI", 8.5, [System.Drawing.FontStyle]::Bold)
        $ln.Location = New-Object System.Drawing.Point(33, $ry)
        $ln.Size = New-Object System.Drawing.Size(70, 20)
        $ln.TextAlign = "MiddleLeft"
        $pnlSumCard.Controls.Add($ln)

        $lAv = New-Object System.Windows.Forms.Label
        $lAv.Text = "0"
        $lAv.ForeColor = $script:UiTextPrimary
        $lAv.Font = New-Object System.Drawing.Font("Segoe UI", 8.75)
        $lAv.Location = New-Object System.Drawing.Point(108, $ry)
        $lAv.Size = New-Object System.Drawing.Size(108, 20)
        $lAv.TextAlign = "MiddleRight"
        $pnlSumCard.Controls.Add($lAv)
        $sumAvailLbls[$rd.Kind] = $lAv

        $lGr = New-Object System.Windows.Forms.Label
        $lGr.Text = "0"
        $lGr.ForeColor = $script:UiTextMuted
        $lGr.Font = New-Object System.Drawing.Font("Segoe UI", 8.95, [System.Drawing.FontStyle]::Bold)
        $lGr.Location = New-Object System.Drawing.Point(220, $ry)
        $lGr.Size = New-Object System.Drawing.Size(140, 20)
        $lGr.TextAlign = "MiddleRight"
        $pnlSumCard.Controls.Add($lGr)
        $sumGrossLbls[$rd.Kind] = $lGr

        $lNt = New-Object System.Windows.Forms.Label
        $lNt.Text = "0"
        $lNt.ForeColor = $script:UiTextMuted
        $lNt.Font = New-Object System.Drawing.Font("Segoe UI", 8.95, [System.Drawing.FontStyle]::Bold)
        $lNt.Location = New-Object System.Drawing.Point(364, $ry)
        $lNt.Size = New-Object System.Drawing.Size(110, 20)
        $lNt.TextAlign = "MiddleRight"
        $lNt.Anchor = "Top, Left, Right"
        $pnlSumCard.Controls.Add($lNt)
        $sumNetLbls[$rd.Kind] = $lNt
    }

    $footSum = New-Object System.Windows.Forms.Panel
    $footSum.Location = New-Object System.Drawing.Point(0, 184)
    $footSum.Size = New-Object System.Drawing.Size(486, 26)
    $footSum.Anchor = "Bottom, Left, Right"
    $footSum.BackColor = [System.Drawing.Color]::FromArgb(15, 19, 29)
    $pnlSumCard.Controls.Add($footSum)

    $ftLbl = New-Object System.Windows.Forms.Label
    $ftLbl.Text = U "T\u1ed5ng c\u1ed9ng"
    $ftLbl.ForeColor = $accentGreen
    $ftLbl.Font = New-Object System.Drawing.Font("Segoe UI", 8.65, [System.Drawing.FontStyle]::Bold)
    $ftLbl.Location = New-Object System.Drawing.Point(12, 3)
    $ftLbl.Size = New-Object System.Drawing.Size(92, 20)
    $ftLbl.TextAlign = "MiddleLeft"
    $footSum.Controls.Add($ftLbl)

    $ftAv = New-Object System.Windows.Forms.Label
    $ftAv.Text = "0"
    $ftAv.ForeColor = [System.Drawing.Color]::FromArgb(56, 189, 248)
    $ftAv.Font = New-Object System.Drawing.Font("Segoe UI", 9.1, [System.Drawing.FontStyle]::Bold)
    $ftAv.Location = New-Object System.Drawing.Point(108, 3)
    $ftAv.Size = New-Object System.Drawing.Size(108, 20)
    $ftAv.TextAlign = "MiddleRight"
    $footSum.Controls.Add($ftAv)
    $sumAvailLbls["total"] = $ftAv

    $ftGr = New-Object System.Windows.Forms.Label
    $ftGr.Text = "0"
    $ftGr.ForeColor = $accentGreen
    $ftGr.Font = New-Object System.Drawing.Font("Segoe UI", 9.25, [System.Drawing.FontStyle]::Bold)
    $ftGr.Location = New-Object System.Drawing.Point(220, 3)
    $ftGr.Size = New-Object System.Drawing.Size(140, 20)
    $ftGr.TextAlign = "MiddleRight"
    $footSum.Controls.Add($ftGr)
    $sumGrossLbls["total"] = $ftGr

    $ftNt = New-Object System.Windows.Forms.Label
    $ftNt.Text = "0"
    $ftNt.ForeColor = [System.Drawing.Color]::FromArgb(147, 197, 253)
    $ftNt.Font = New-Object System.Drawing.Font("Segoe UI", 9.25, [System.Drawing.FontStyle]::Bold)
    $ftNt.Location = New-Object System.Drawing.Point(364, 3)
    $ftNt.Size = New-Object System.Drawing.Size(110, 20)
    $ftNt.TextAlign = "MiddleRight"
    $ftNt.Anchor = "Top, Left, Right"
    $footSum.Controls.Add($ftNt)
    $sumNetLbls["total"] = $ftNt

    $layoutBottomZone = {
        $totW = [Math]::Max(720, $pnlBottomZone.ClientSize.Width)
        $totH = [Math]::Max(196, $pnlBottomZone.ClientSize.Height - 2)
        $gap = 10
        $halfW = [int][Math]::Floor(($totW - $gap) / 2.0)
        $rightW = $totW - $halfW - $gap

        $pnlSelBoxes.Location = New-Object System.Drawing.Point(0, 0)
        $pnlSelBoxes.Size     = New-Object System.Drawing.Size($halfW, $totH)

        $pnlSumCard.Location  = New-Object System.Drawing.Point(($halfW + $gap), 0)
        $pnlSumCard.Size      = New-Object System.Drawing.Size($rightW, $totH)
    }
    $pnlBottomZone.Add_Resize($layoutBottomZone)
    & $layoutBottomZone

    # Pre-populate Selected Boxes rows once (showing real L / G / D / V per Box)
    foreach ($it in $selectedBoxItems) {
        $bName = [string]$it.BoxSnap.Box
        $ce = $it.CharEntry
        $kdTxt = if ($ce.Server) { "#$($ce.Server)" } else { "--" }
        $rIdx = $dgvSelBoxes.Rows.Add(
            $bName,
            $kdTxt,
            "$($ce.TaxPct)%",
            (Format-RssMillionShort ([double]$ce.FoodM)),
            (Format-RssMillionShort ([double]$ce.WoodM)),
            (Format-RssMillionShort ([double]$ce.StoneM)),
            (Format-RssMillionShort ([double]$ce.GoldM))
        )
        $dgvSelBoxes.Rows[$rIdx].Tag = $bName
    }

    # ==========================================================================
    # FOOTER BUTTONS
    # ==========================================================================
    $btnY = $dlg.ClientSize.Height - 44
    $btnSaveOpenOrder = New-MinimalButton (U "L\u01b0u & M\u1edf Box \u0111\u01a1n") 16 $btnY 168 34 $false
    $btnSaveOpenOrder.Anchor = "Bottom, Left"
    $dlg.Controls.Add($btnSaveOpenOrder)

    $btnExecuteOrder = New-MinimalButton (U "Th\u1ef1c Hi\u1ec7n") ($dlg.ClientSize.Width - 238) $btnY 116 34 $true
    $btnExecuteOrder.Anchor = "Bottom, Right"
    $dlg.Controls.Add($btnExecuteOrder)

    $btnCancelOrder = New-MinimalButton (U "H\u1ee7y \u0110\u01a1n") ($dlg.ClientSize.Width - 114) $btnY 98 34 $false
    $btnCancelOrder.Anchor = "Bottom, Right"
    $dlg.Controls.Add($btnCancelOrder)

    $dlg.AcceptButton = $null
    $dlg.CancelButton = $null

    # ==========================================================================
    # DIALOG CONTEXT & LIVE REFRESH LOGIC (NO .GetNewClosure() SCOPING TRAPS)
    # ==========================================================================
    $initRecPid = 0L
    if ($isEdit -and $null -ne $EditOrder.RecipientPlayerId) {
        [void][long]::TryParse(([string]$EditOrder.RecipientPlayerId).Trim(), [ref]$initRecPid)
    }
    $initCoordKey = if ($isEdit) { (([string]$EditOrder.CoordX).Trim() + "|" + ([string]$EditOrder.CoordY).Trim()) } else { "" }

    $script:OrdDlgCtx = @{
        Syncing            = $false
        IsEdit             = $isEdit
        EditOrder          = $EditOrder
        OrderIdVal         = $orderIdVal
        DominantSrv        = $dominantSrv
        SelectedBoxNames   = $selectedBoxNames
        SelectedSnaps      = $selectedSnaps
        SelectedBoxItems   = $selectedBoxItems
        LastFocusedRssKind = ""
        ResolvedPlayerId   = $initRecPid
        ResolvedCoordKey   = $initCoordKey
        RssInputs          = $rssInputs
        RssAvailLabels     = $rssAvailLabels
        NumReserve         = $numReserve
        TbCoordX           = $tbCoordX
        TbCoordY           = $tbCoordY
        TbCust             = $tbCust
        TbNote             = $tbNote
        BtnFindCust        = $btnFindCust
        LblLookupStatus    = $lblLookupStatus
        LblSelBoxSub       = $lblSelBoxSub
        DgvSelBoxes        = $dgvSelBoxes
        LblSumSub          = $lblSumSub
        SumAvailLbls       = $sumAvailLbls
        SumGrossLbls       = $sumGrossLbls
        SumNetLbls         = $sumNetLbls
        BtnSaveOpenOrder   = $btnSaveOpenOrder
        BtnExecuteOrder    = $btnExecuteOrder
        BtnCancelOrder     = $btnCancelOrder
    }

    $resetCoordPidIfChanged = {
        $c = $script:OrdDlgCtx
        if (-not $c) { return }
        $curKey = $c.TbCoordX.Text.Trim() + "|" + $c.TbCoordY.Text.Trim()
        if ($c.ResolvedCoordKey -and $curKey -ne $c.ResolvedCoordKey) {
            $c.ResolvedPlayerId = 0L
            $c.ResolvedCoordKey = ""
        }
    }
    $tbCoordX.Add_TextChanged($resetCoordPidIfChanged)
    $tbCoordY.Add_TextChanged($resetCoordPidIfChanged)

    $script:OrdDlgCtx.RefreshUi = {
        $ctx = $script:OrdDlgCtx
        if (-not $ctx -or $ctx.Syncing) { return }
        $ctx.Syncing = $true
        try {
            $resvM = [Math]::Max(0.0, [Math]::Round([double]$ctx.NumReserve.Value, 2))
            $netReq = @{
                food  = [Math]::Max(0.0, [Math]::Round([double]$ctx.RssInputs["food"].Value,  2))
                wood  = [Math]::Max(0.0, [Math]::Round([double]$ctx.RssInputs["wood"].Value,  2))
                stone = [Math]::Max(0.0, [Math]::Round([double]$ctx.RssInputs["stone"].Value, 2))
                gold  = [Math]::Max(0.0, [Math]::Round([double]$ctx.RssInputs["gold"].Value,  2))
            }

            $plan = Compute-RssOrderTransferPlan -BoxItems $ctx.SelectedBoxItems -NetReqMap $netReq -ReservePerBoxM $resvM
            $ctx.LastPlan = $plan

            $colGreen = [System.Drawing.Color]::FromArgb(74, 222, 128)
            $colRed   = [System.Drawing.Color]::FromArgb(248, 113, 113)
            $colBlue  = [System.Drawing.Color]::FromArgb(147, 197, 253)
            $colCyan  = [System.Drawing.Color]::FromArgb(56, 189, 248)
            $colMuted = $script:UiTextMuted
            $colPrim  = $script:UiTextPrimary

            foreach ($rk in @("food", "wood", "stone", "gold")) {
                $av = [double]$plan.AvailHaveMap[$rk]
                $gr = [double]$plan.GrossMap[$rk]
                $nt = [double]$plan.NetMap[$rk]
                $sh = [double]$plan.ShortMap[$rk]

                $ctx.RssAvailLabels[$rk].Text = "Kho: " + (Format-RssMillionShort $av)
                $ctx.RssAvailLabels[$rk].ForeColor = if ($sh -gt 0.001) { $colRed } else { $colMuted }

                $ctx.SumAvailLbls[$rk].Text = (Format-RssMillionShort $av)
                $ctx.SumAvailLbls[$rk].ForeColor = if ($av -gt 0.001) { $colPrim } else { $colMuted }

                if ($nt -le 0.001) {
                    $ctx.SumGrossLbls[$rk].Text = "0"
                    $ctx.SumGrossLbls[$rk].ForeColor = $colMuted
                    $ctx.SumNetLbls[$rk].Text = "0"
                    $ctx.SumNetLbls[$rk].ForeColor = $colMuted
                } elseif ($sh -gt 0.001) {
                    $ctx.SumGrossLbls[$rk].Text = (Format-RssMillionShort $gr) + (U " (Thi\u1ebfu ") + (Format-RssMillionShort $sh) + ")"
                    $ctx.SumGrossLbls[$rk].ForeColor = $colRed
                    $ctx.SumNetLbls[$rk].Text = (Format-RssMillionShort $nt)
                    $ctx.SumNetLbls[$rk].ForeColor = $colRed
                } else {
                    $ctx.SumGrossLbls[$rk].Text = (Format-RssMillionShort $gr)
                    $ctx.SumGrossLbls[$rk].ForeColor = $colGreen
                    $ctx.SumNetLbls[$rk].Text = (Format-RssMillionShort $nt)
                    $ctx.SumNetLbls[$rk].ForeColor = $colBlue
                }
            }

            $ctx.SumAvailLbls["total"].Text = (Format-RssMillionShort ([double]$plan.AvailTot))
            $ctx.SumGrossLbls["total"].Text = (Format-RssMillionShort ([double]$plan.GrossTot))
            $ctx.SumGrossLbls["total"].ForeColor = if ($plan.ShortCount -gt 0) { $colRed } elseif ($plan.GrossTot -gt 0.001) { $colGreen } else { $colMuted }
            $ctx.SumNetLbls["total"].Text   = (Format-RssMillionShort ([double]$plan.NetTot))
            $ctx.SumNetLbls["total"].ForeColor = if ($plan.ShortCount -gt 0) { $colRed } elseif ($plan.NetTot -gt 0.001) { $colBlue } else { $colMuted }

            if ($plan.ShortCount -gt 0) {
                $ctx.LblSumSub.Text = (U "\u26a0 V\u01b0\u1ee3t kho kh\u1ea3 d\u1ee5ng (sau khi gi\u1eef l\u1ea1i ") + (Format-RssMillionShort $resvM) + (U "/lo\u1ea1i/Box) \u1edf ") + $plan.ShortCount + (U " lo\u1ea1i t\u00e0i nguy\u00ean!")
                $ctx.LblSumSub.ForeColor = $colRed
            } elseif ($plan.NetTot -gt 0.001) {
                $ctx.LblSumSub.Text = (U "Thu\u1ebf Ch\u1ee3 t\u1ed1i \u01b0u: ") + $plan.EffectiveTax + (U "%  \u2022  \u0110\u00e3 t\u1ef1 b\u00f9 thu\u1ebf: +") + (Format-RssMillionShort ([double]$plan.TaxTot))
                $ctx.LblSumSub.ForeColor = $colGreen
            } else {
                $ctx.LblSumSub.Text = (U "Gi\u1eef l\u1ea1i m\u1ed7i Box: ") + (Format-RssMillionShort $resvM) + (U "/lo\u1ea1i  \u2022  Thu\u1ebf Ch\u1ee3 th\u1ea5p nh\u1ea5t: ") + $plan.BestTax + "%"
                $ctx.LblSumSub.ForeColor = $colMuted
            }

            $activeExportBoxes = 0
            foreach ($row in $ctx.DgvSelBoxes.Rows) {
                $bName = [string]$row.Tag
                if (-not $bName -or (-not $plan.PerBoxAlloc.ContainsKey($bName))) { continue }
                $ba = $plan.PerBoxAlloc[$bName]
                $isSending = ($ba.SendTotM -gt 0.001)
                if ($isSending) { $activeExportBoxes++ }

                $row.Cells["Box"].Style.ForeColor = if ($isSending) { $colGreen } else { $colPrim }
                $row.Cells["Tax"].Style.ForeColor = if ($ba.TaxPct -le 12.0) { $colGreen } elseif ($ba.TaxPct -le 20.0) { $colCyan } else { $colMuted }

                $tipParts = @()
                if ($ba.SendFood  -gt 0.001) { $tipParts += ("L:" + (Format-RssMillionShort $ba.SendFood)) }
                if ($ba.SendWood  -gt 0.001) { $tipParts += ("G:" + (Format-RssMillionShort $ba.SendWood)) }
                if ($ba.SendStone -gt 0.001) { $tipParts += ("D:" + (Format-RssMillionShort $ba.SendStone)) }
                if ($ba.SendGold  -gt 0.001) { $tipParts += ("V:" + (Format-RssMillionShort $ba.SendGold)) }
                $tipTxt = if ($tipParts.Count -gt 0) {
                    (U "Xu\u1ea5t \u0111\u01a1n: ") + ($tipParts -join " | ") + (U " (Ch\u1eeba gi\u1eef l\u1ea1i ") + (Format-RssMillionShort $resvM) + "/loai)"
                } else {
                    (U "Kh\u1ea3 d\u1ee5ng sau gi\u1eef l\u1ea1i: ") + (Format-RssMillionShort $ba.AvailTotM)
                }
                foreach ($cell in $row.Cells) { $cell.ToolTipText = $tipTxt }

                $row.Cells["Food"].Style.ForeColor  = if ($ba.SendFood  -gt 0.001) { $colGreen } else { $colPrim }
                $row.Cells["Wood"].Style.ForeColor  = if ($ba.SendWood  -gt 0.001) { $colGreen } else { $colPrim }
                $row.Cells["Stone"].Style.ForeColor = if ($ba.SendStone -gt 0.001) { $colGreen } else { $colPrim }
                $row.Cells["Gold"].Style.ForeColor  = if ($ba.SendGold  -gt 0.001) { $colGreen } else { $colPrim }
            }

            $ctx.LblSelBoxSub.Text = (U "Gi\u1eef l\u1ea1i: ") + (Format-RssMillionShort $resvM) + (U "/lo\u1ea1i/Box  \u2022  ") + $activeExportBoxes + "/" + $plan.BoxCount + (U " Box xu\u1ea5t t\u00e0i nguy\u00ean (\u01b0u ti\u00ean thu\u1ebf th\u1ea5p)")
        } finally {
            $ctx.Syncing = $false
        }
    }

    $script:OrdDlgCtx.AddRssDeltaSmart = {
        param([double]$deltaM)
        $ctx = $script:OrdDlgCtx
        if (-not $ctx) { return }
        $targets = if ($ctx.LastFocusedRssKind -and $ctx.RssInputs.ContainsKey($ctx.LastFocusedRssKind)) {
            @($ctx.LastFocusedRssKind)
        } else {
            @("food", "wood", "stone", "gold")
        }
        $ctx.Syncing = $true
        try {
            foreach ($rk in $targets) {
                $cur = [double]$ctx.RssInputs[$rk].Value
                $nxt = [Math]::Max(0.0, [Math]::Round($cur + $deltaM, 2))
                $ctx.RssInputs[$rk].SetValueSilent($nxt)
            }
        } finally {
            $ctx.Syncing = $false
        }
        & $ctx.RefreshUi
    }

    $numReserve.Add_ValueChanged({
        if ($script:OrdDlgCtx) { & $script:OrdDlgCtx.RefreshUi }
    })

    $chipM10.Add_Click({  if ($script:OrdDlgCtx) { & $script:OrdDlgCtx.AddRssDeltaSmart -10.0 } })
    $chipP10.Add_Click({  if ($script:OrdDlgCtx) { & $script:OrdDlgCtx.AddRssDeltaSmart  10.0 } })
    $chipP50.Add_Click({  if ($script:OrdDlgCtx) { & $script:OrdDlgCtx.AddRssDeltaSmart  50.0 } })
    $chipP100.Add_Click({ if ($script:OrdDlgCtx) { & $script:OrdDlgCtx.AddRssDeltaSmart 100.0 } })

    $chipMax.Add_Click({
        $ctx = $script:OrdDlgCtx
        if (-not $ctx) { return }
        $resvM = [Math]::Max(0.0, [Math]::Round([double]$ctx.NumReserve.Value, 2))
        $emptyPlan = Compute-RssOrderTransferPlan -BoxItems $ctx.SelectedBoxItems -NetReqMap @{ food = 0; wood = 0; stone = 0; gold = 0 } -ReservePerBoxM $resvM
        $ctx.Syncing = $true
        try {
            foreach ($rk in @("food", "wood", "stone", "gold")) {
                $maxNet = [Math]::Max(0.0, [Math]::Floor([double]$emptyPlan.MaxNetHaveMap[$rk] * 100.0) / 100.0)
                $ctx.RssInputs[$rk].SetValueSilent($maxNet)
            }
        } finally {
            $ctx.Syncing = $false
        }
        & $ctx.RefreshUi
    })

    $chipZero.Add_Click({
        $ctx = $script:OrdDlgCtx
        if (-not $ctx) { return }
        $ctx.LastFocusedRssKind = ""
        $ctx.Syncing = $true
        try {
            foreach ($rk in @("food", "wood", "stone", "gold")) {
                $ctx.RssInputs[$rk].SetValueSilent(0.0)
            }
        } finally {
            $ctx.Syncing = $false
        }
        & $ctx.RefreshUi
    })

    $script:OrdDlgCtx.DoCoordinateSearch = {
        $ctx = $script:OrdDlgCtx
        if (-not $ctx) { return }
        $qx = 0; $qy = 0
        if ((-not [int]::TryParse($ctx.TbCoordX.Text.Trim(), [ref]$qx)) -or (-not [int]::TryParse($ctx.TbCoordY.Text.Trim(), [ref]$qy)) -or $qx -lt 0 -or $qy -lt 0) {
            $ctx.LblLookupStatus.Text = U "\u26a0 Vui l\u00f2ng nh\u1eadp T\u1ecda \u0111\u1ed9 X v\u00e0 Y h\u1ee3p l\u1ec7 (v\u00ed d\u1ee5 X: 512, Y: 634) tr\u01b0\u1edbc khi \u1ea5n [T\u00ecm]!"
            $ctx.LblLookupStatus.ForeColor = [System.Drawing.Color]::FromArgb(248, 113, 113)
            return
        }
        $ctx.BtnFindCust.Enabled = $false
        $ctx.BtnFindCust.Text = "..."
        $ctx.LblLookupStatus.Text = (U "\u0110ang d\u00f2 t\u1ecda \u0111\u1ed9 (X:") + $qx + ", Y:" + $qy + ")..."
        $ctx.LblLookupStatus.ForeColor = [System.Drawing.Color]::FromArgb(96, 165, 250)

        $script:ActiveOrdLookupState = @{
            Ctx = $ctx
            Qx  = $qx
            Qy  = $qy
        }
        $applyLookupRes = {
            param($res)
            $stOrd = $script:ActiveOrdLookupState
            if (-not $stOrd -or (-not $stOrd.Ctx)) { return }
            $cOrd = $stOrd.Ctx
            try {
                if ($res -and $res.Found) {
                    $dispName = $res.Name
                    if ($res.Alliance -and (-not $dispName.StartsWith("["))) {
                        $dispName = "[" + $res.Alliance + "] " + $dispName
                    }
                    $cOrd.TbCust.Text = $dispName
                    $pidFound = 0L
                    if ($res.PlayerId -and [long]::TryParse(([string]$res.PlayerId).Trim(), [ref]$pidFound) -and $pidFound -gt 0) {
                        $cOrd.ResolvedPlayerId = $pidFound
                        $cOrd.ResolvedCoordKey = $cOrd.TbCoordX.Text.Trim() + "|" + $cOrd.TbCoordY.Text.Trim()
                    }
                    $chInfo = if ($res.CityHall -gt 0) { " | CH " + $res.CityHall } else { "" }
                    $cOrd.LblLookupStatus.Text = (U "\u2713 \u0110\u00e3 t\u00ecm th\u1ea5y: ") + $dispName + $chInfo + " (X:" + $res.X + " Y:" + $res.Y + " - " + $res.Source + ")"
                    $cOrd.LblLookupStatus.ForeColor = [System.Drawing.Color]::FromArgb(74, 222, 128)
                } else {
                    if ($res -and $res.LiveTested) {
                        $cOrd.LblLookupStatus.Text = (U "\u26a0 Kh\u00f4ng th\u1ea5y Th\u00e0nh t\u1ea1i X:") + $stOrd.Qx + " Y:" + $stOrd.Qy + (U " (ho\u1eb7c b\u1ea1n c\u00f3 th\u1ec3 nh\u1eadp tay t\u00ean kh\u00e1ch v\u00e0o \u00f4 b\u00ean c\u1ea1nh).")
                    } else {
                        $cOrd.LblLookupStatus.Text = (U "\u26a0 Ch\u01b0a c\u00f3 Box n\u00e0o \u0111ang m\u1edf Game \u0111\u1ec3 d\u00f2 Live Map t\u1ecda \u0111\u1ed9 X:") + $stOrd.Qx + " Y:" + $stOrd.Qy + (U " (c\u00f3 th\u1ec3 nh\u1eadp tay t\u00ean kh\u00e1ch).")
                    }
                    $cOrd.LblLookupStatus.ForeColor = [System.Drawing.Color]::FromArgb(250, 204, 21)
                }
            } finally {
                $cOrd.BtnFindCust.Text = (U "T\u00ecm")
                $cOrd.BtnFindCust.Enabled = $true
            }
        }

        try {
            $allSnaps = @(Get-AllBoxesRssSnapshot)
            $res = Invoke-LookupCustomerByCoord $ctx.DominantSrv $qx $qy $allSnaps
            if ($res.Found) {
                & $applyLookupRes $res
                return
            }

            $scLive = Normalize-ServerCode $ctx.DominantSrv
            $runMapLive = @{}
            try { $runMapLive = Get-RunningAccountProcesses $false } catch {}
            $livePick = $null
            foreach ($bs in @($allSnaps)) {
                if ($runMapLive.ContainsKey($bs.Box) -and ((-not $scLive) -or ($bs.AllServers -contains $scLive) -or ($bs.DefaultServer -eq $scLive))) {
                    $livePick = $bs; break
                }
            }
            if (-not $livePick) {
                foreach ($bs in @($allSnaps)) { if ($runMapLive.ContainsKey($bs.Box)) { $livePick = $bs; break } }
            }
            $shouldSyncOrd = (Get-Command Test-ZigpShouldRunSync -ErrorAction SilentlyContinue) -and (Test-ZigpShouldRunSync)
            if ((-not $livePick) -or $shouldSyncOrd) {
                & $applyLookupRes $res
                return
            }

            $reqId = "CQ" + [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds().ToString()
            $qFile = Join-Path $livePick.SaveDir "coord_query.txt"
            $rFile = Join-Path $livePick.SaveDir "coord_result.txt"
            if (Test-Path -LiteralPath $rFile) { Remove-Item -LiteralPath $rFile -Force -ErrorAction SilentlyContinue }
            $realQuerySrv = if ($scLive) { Convert-RoKKingdomCodeToRealServer $scLive } else { "" }
            [System.IO.File]::WriteAllText($qFile, "$reqId|$realQuerySrv|$qx|$qy", (New-Object System.Text.UTF8Encoding($false)))

            $pollState = @{
                Sw      = [System.Diagnostics.Stopwatch]::StartNew()
                ReqId   = $reqId
                QFile   = $qFile
                RFile   = $rFile
                PickBox = $livePick
                Sc      = $scLive
                Qx      = $qx
                Qy      = $qy
                Snaps   = $allSnaps
                ApplyCb = $applyLookupRes
            }
            $pollTmr = New-Object System.Windows.Forms.Timer
            $pollTmr.Interval = 120
            $pollTmr.Tag = $pollState
            $pollTmr.Add_Tick({
                param($s, $e)
                $ps = $s.Tag
                $done = $false
                $finalRes = $null
                try {
                    if ($null -eq $script:OrdDlgCtx) {
                        $done = $true
                    } elseif (Test-Path -LiteralPath $ps.RFile) {
                        $resRaw = [System.IO.File]::ReadAllText($ps.RFile, [System.Text.Encoding]::UTF8).Trim()
                        if ($resRaw.StartsWith("$($ps.ReqId)|")) {
                            $done = $true
                            Remove-Item -LiteralPath $ps.QFile -Force -ErrorAction SilentlyContinue
                            $rp = $resRaw.Split("|")
                            if ($rp.Count -ge 8 -and $rp[1] -eq "FOUND" -and $rp[2]) {
                                $gName = $rp[2].Trim(); $aAbbr = $rp[3].Trim(); $chLv = [int]$rp[4]; $pidF = $rp[5].Trim()
                                $fx = [int]$rp[6]; $fy = [int]$rp[7]; $pwr = 0.0
                                if ($rp.Count -ge 9) { [void][double]::TryParse($rp[8], [System.Globalization.NumberStyles]::Any, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$pwr) }
                                $foundSrv = if ($ps.Sc) { $ps.Sc } else { $ps.PickBox.DefaultServer }
                                Save-CoordCacheEntry $foundSrv $ps.Qx $ps.Qy $gName $aAbbr $chLv $pidF
                                $finalRes = @{ Found = $true; Source = ("Live Map (" + $ps.PickBox.Box + ")"); Server = $foundSrv; Name = $gName; Alliance = $aAbbr; CityHall = $chLv; PlayerId = $pidF; Power = $pwr; X = $fx; Y = $fy }
                            } else {
                                $finalRes = @{ Found = $false; LiveTested = $true; BoxUsed = $ps.PickBox.Box }
                            }
                        }
                    } elseif ($ps.Sw.ElapsedMilliseconds -ge 3800) {
                        $done = $true
                        Remove-Item -LiteralPath $ps.QFile -Force -ErrorAction SilentlyContinue
                        $finalRes = Invoke-LookupCustomerByCoord $ps.Sc $ps.Qx $ps.Qy $ps.Snaps
                    }
                } catch {
                    $done = $true
                }
                if ($done) {
                    try { $s.Stop(); $s.Dispose() } catch {}
                    if ($null -ne $script:OrdDlgCtx -and $ps.ApplyCb) {
                        & $ps.ApplyCb $finalRes
                    }
                }
            })
            $pollTmr.Start()
        } catch {
            $ctx.BtnFindCust.Text = (U "T\u00ecm")
            $ctx.BtnFindCust.Enabled = $true
        }
    }

    $btnFindCust.Add_Click({
        if ($script:OrdDlgCtx) { & $script:OrdDlgCtx.DoCoordinateSearch }
    })
    $tbCoordY.Add_KeyDown({
        param($s, $e)
        if ($e.KeyCode -eq [System.Windows.Forms.Keys]::Enter -and $script:OrdDlgCtx) {
            $e.SuppressKeyPress = $true
            & $script:OrdDlgCtx.DoCoordinateSearch
        }
    })

    $script:OrdDlgCtx.ResolveRecipientPidSync = {
        param([string]$srvCode, [string]$cxStr, [string]$cyStr, [long]$curPid)
        if ($curPid -gt 0) { return $curPid }
        $qx = 0; $qy = 0
        if ((-not ($cxStr -match '^\d+$')) -or (-not ($cyStr -match '^\d+$'))) { return 0L }
        $qx = [int]$cxStr; $qy = [int]$cyStr
        if ($qx -lt 0 -or $qx -gt 1200 -or $qy -lt 0 -or $qy -gt 1200) { return 0L }
        $sc = Normalize-ServerCode $srvCode
        $ctxLocal = $script:OrdDlgCtx
        if ($ctxLocal -and $ctxLocal.SelectedBoxItems) {
            foreach ($bi in @($ctxLocal.SelectedBoxItems)) {
                $ce = $bi.CharEntry
                if ($ce -and ((-not $sc) -or $ce.Server -eq $sc) -and $ce.PosX -gt 0 -and $ce.PosY -gt 0) {
                    if ([Math]::Abs([int]$ce.PosX - $qx) -le 2 -and [Math]::Abs([int]$ce.PosY - $qy) -le 2) {
                        $pChk = 0L
                        if ($ce.RoleId -and [long]::TryParse(([string]$ce.RoleId).Trim(), [ref]$pChk) -and $pChk -gt 0) {
                            return $pChk
                        }
                    }
                }
            }
        }
        $cMap = Load-CoordCacheFromDisk
        $ck = "${sc}_${qx}_${qy}"
        if ($cMap.ContainsKey($ck)) {
            $pExact = 0L
            if ($cMap[$ck].PlayerId -and [long]::TryParse(([string]$cMap[$ck].PlayerId).Trim(), [ref]$pExact) -and $pExact -gt 0) {
                return $pExact
            }
        }
        foreach ($v in $cMap.Values) {
            if (((-not $sc) -or $v.Server -eq $sc) -and [Math]::Abs([int]$v.X - $qx) -le 2 -and [Math]::Abs([int]$v.Y - $qy) -le 2) {
                $pNear = 0L
                if ($v.PlayerId -and [long]::TryParse(([string]$v.PlayerId).Trim(), [ref]$pNear) -and $pNear -gt 0) {
                    return $pNear
                }
            }
        }
        return 0L
    }

    $script:OrdDlgCtx.BuildPerBoxDetailsFromPlan = {
        param([array]$pickedBoxes, $plan, [hashtable]$existingOrd, [string]$defaultState, [string]$nowTs)
        $existingByBox = @{}
        $existingOrder = New-Object System.Collections.ArrayList
        if ($null -ne $existingOrd -and $null -ne $existingOrd.PerBoxDetails) {
            foreach ($ep in @($existingOrd.PerBoxDetails)) {
                if ($null -ne $ep -and $ep.Box) {
                    $ek = ([string]$ep.Box).ToLowerInvariant()
                    $existingByBox[$ek] = $ep
                    [void]$existingOrder.Add($ep)
                }
            }
        }
        $pickedSet = @{}
        foreach ($bn in @($pickedBoxes)) {
            if ($bn) { $pickedSet[$bn.ToLowerInvariant()] = $true }
        }
        $itemByBox = @{}
        if ($script:OrdDlgCtx -and $script:OrdDlgCtx.SelectedBoxItems) {
            foreach ($bi in @($script:OrdDlgCtx.SelectedBoxItems)) {
                if ($bi.BoxSnap -and $bi.BoxSnap.Box) {
                    $itemByBox[([string]$bi.BoxSnap.Box).ToLowerInvariant()] = $bi.CharEntry
                }
            }
        }
        $outArr = @()
        foreach ($bn in @($pickedBoxes)) {
            if (-not $bn) { continue }
            $bk = $bn.ToLowerInvariant()
            $ce = if ($itemByBox.ContainsKey($bk)) { $itemByBox[$bk] } else { $null }
            $ba = if ($plan -and $plan.PerBoxAlloc -and $plan.PerBoxAlloc.ContainsKey($bn)) { $plan.PerBoxAlloc[$bn] } else { $null }
            $pF = if ($ba) { [double]$ba.SendFood }  else { 0.0 }
            $pW = if ($ba) { [double]$ba.SendWood }  else { 0.0 }
            $pS = if ($ba) { [double]$ba.SendStone } else { 0.0 }
            $pG = if ($ba) { [double]$ba.SendGold }  else { 0.0 }
            $rId = if ($ce -and $ce.RoleId) { [string]$ce.RoleId } else { "" }
            $srv = if ($ce -and $ce.Server) { [string]$ce.Server } elseif ($script:OrdDlgCtx) { [string]$script:OrdDlgCtx.DominantSrv } else { "" }
            $txP = if ($ce -and $null -ne $ce.TaxPct) { [double]$ce.TaxPct } elseif ($plan) { [double]$plan.EffectiveTax } else { 8.0 }

            if ($existingByBox.ContainsKey($bk)) {
                $ex = $existingByBox[$bk]
                $ex.RoleId    = if ($rId) { $rId } else { [string]$ex.RoleId }
                $ex.Server    = if ($srv) { $srv } else { [string]$ex.Server }
                $ex.TaxPct    = [Math]::Round($txP, 1)
                $ex.PlanFood  = [Math]::Round($pF, 2)
                $ex.PlanWood  = [Math]::Round($pW, 2)
                $ex.PlanStone = [Math]::Round($pS, 2)
                $ex.PlanGold  = [Math]::Round($pG, 2)
                if ($defaultState -eq "CANCELLED" -and $ex.State -notin @("DONE", "REASSIGNED")) {
                    $ex.State     = "CANCELLED"
                    $ex.UpdatedAt = $nowTs
                }
                $outArr += $ex
            } else {
                $outArr += (New-OrderPerBoxDetailSkeleton `
                    -BoxName $bn -RoleId $rId -Server $srv -TaxPct $txP `
                    -PlanFood $pF -PlanWood $pW -PlanStone $pS -PlanGold $pG `
                    -State $defaultState -UpdatedAt $nowTs)
            }
        }
        foreach ($ep in $existingOrder) {
            $ek = ([string]$ep.Box).ToLowerInvariant()
            if ($pickedSet.ContainsKey($ek)) { continue }
            if (Get-Command Disable-BoxDirectAutoOrderSave -ErrorAction SilentlyContinue) {
                Disable-BoxDirectAutoOrderSave ([string]$ep.Box)
            } else {
                $rmSvDir = Join-Path $AccountsRoot ([string]$ep.Box + "\save")
                if ([System.IO.Directory]::Exists($rmSvDir)) {
                    foreach ($rmFn in @("autoorder.on", "autoorder_cfg.txt")) {
                        $rmFp = Join-Path $rmSvDir $rmFn
                        try { if ([System.IO.File]::Exists($rmFp)) { Remove-Item -LiteralPath $rmFp -Force -ErrorAction SilentlyContinue } } catch {}
                    }
                }
            }
            $delSumEp = [double]$ep.DeliveredFood + [double]$ep.DeliveredWood + [double]$ep.DeliveredStone + [double]$ep.DeliveredGold
            if ($delSumEp -gt 0.0001 -or ([string]$ep.State -in @("DONE", "REASSIGNED", "CANCELLED"))) {
                if ([string]$ep.State -notin @("DONE", "REASSIGNED", "CANCELLED")) {
                    $ep.State     = if ($defaultState -eq "CANCELLED") { "CANCELLED" } else { "REASSIGNED" }
                    $ep.UpdatedAt = $nowTs
                }
                $outArr += $ep
            }
        }
        return ,$outArr
    }

    $script:OrdDlgCtx.RecomputeDeliveredTotalsFromPerBox = {
        param([hashtable]$ord)
        if ($null -eq $ord -or $null -eq $ord.PerBoxDetails -or @($ord.PerBoxDetails).Count -eq 0) { return }
        $sumF = 0.0; $sumW = 0.0; $sumS = 0.0; $sumG = 0.0
        foreach ($pb in @($ord.PerBoxDetails)) {
            if ($null -eq $pb) { continue }
            $sumF += [double]$pb.DeliveredFood
            $sumW += [double]$pb.DeliveredWood
            $sumS += [double]$pb.DeliveredStone
            $sumG += [double]$pb.DeliveredGold
        }
        $ord.DeliveredFood  = [Math]::Round($sumF, 2)
        $ord.DeliveredWood  = [Math]::Round($sumW, 2)
        $ord.DeliveredStone = [Math]::Round($sumS, 2)
        $ord.DeliveredGold  = [Math]::Round($sumG, 2)
    }

    $script:OrdDlgCtx.SaveOpenOrderCore = {
        $ctx = $script:OrdDlgCtx
        if (-not $ctx) { return $false }

        $resvM = [Math]::Max(0.0, [Math]::Round([double]$ctx.NumReserve.Value, 2))
        $netReq = @{
            food  = [Math]::Max(0.0, [Math]::Round([double]$ctx.RssInputs["food"].Value,  2))
            wood  = [Math]::Max(0.0, [Math]::Round([double]$ctx.RssInputs["wood"].Value,  2))
            stone = [Math]::Max(0.0, [Math]::Round([double]$ctx.RssInputs["stone"].Value, 2))
            gold  = [Math]::Max(0.0, [Math]::Round([double]$ctx.RssInputs["gold"].Value,  2))
        }
        $plan = Compute-RssOrderTransferPlan -BoxItems $ctx.SelectedBoxItems -NetReqMap $netReq -ReservePerBoxM $resvM
        if ($plan.NetTot -le 0.001) {
            [System.Windows.Forms.MessageBox]::Show(
                (U "Vui l\u00f2ng nh\u1eadp ho\u1eb7c b\u1ea5m [+] ch\u1ecdn s\u1ed1 l\u01b0\u1ee3ng T\u00e0i nguy\u00ean kh\u00e1ch nh\u1eadn (> 0M)!"),
                (U "Thi\u1ebfu s\u1ed1 l\u01b0\u1ee3ng T\u00e0i nguy\u00ean")
            ) | Out-Null
            return $false
        }

        $cx = $ctx.TbCoordX.Text.Trim()
        $cy = $ctx.TbCoordY.Text.Trim()
        $isActiveEdit = ($ctx.IsEdit -and $ctx.EditOrder.Status -eq "ACTIVE")
        if ($isActiveEdit) {
            if ((-not ($cx -match '^\d+$')) -or (-not ($cy -match '^\d+$')) -or [int]$cx -lt 0 -or [int]$cx -gt 1200 -or [int]$cy -lt 0 -or [int]$cy -gt 1200) {
                [System.Windows.Forms.MessageBox]::Show(
                    (U "\u0110\u01a1n \u0111ang giao c\u1ea7n T\u1ecda \u0111\u1ed9 X, Y h\u1ee3p l\u1ec7 (0..1200)!"),
                    (U "Thi\u1ebfu t\u1ecda \u0111\u1ed9 nh\u1eadn")
                ) | Out-Null
                return $false
            }
        }

        $custName = $ctx.TbCust.Text.Trim()
        if (-not $custName) {
            $custName = if ($cx -or $cy) { "Toa do ($cx,$cy)" } else { ("Don " + $ctx.OrderIdVal) }
        }
        $resolvedPid = & $ctx.ResolveRecipientPidSync $ctx.DominantSrv $cx $cy ([long]$ctx.ResolvedPlayerId)
        $ctx.ResolvedPlayerId = $resolvedPid

        $script:OrderPrefs.ReservePerBoxM = $resvM
        Save-OrderPrefsToDisk

        $pickedBoxes = if ($plan.OptimalBoxes -and $plan.OptimalBoxes.Count -gt 0) { @($plan.OptimalBoxes) } else { @($ctx.SelectedBoxNames) }
        $nowStr = Get-Date -Format "yyyy-MM-dd HH:mm:ss"

        if ($ctx.IsEdit) {
            $ed = $ctx.EditOrder
            if ($isActiveEdit -and (Get-Command Invoke-OrderDeliveryLogPollStep -ErrorAction SilentlyContinue)) {
                try { [void](Invoke-OrderDeliveryLogPollStep) } catch {}
            }
            $ed.UpdatedAt         = $nowStr
            $ed.Customer          = $custName
            $ed.Server            = $ctx.DominantSrv
            $ed.CoordX            = $cx
            $ed.CoordY            = $cy
            $ed.RecipientPlayerId = $resolvedPid
            $ed.TaxPct            = $plan.EffectiveTax
            $ed.ReserveM          = $resvM
            $ed.TargetFood        = [double]$plan.GrossMap["food"]
            $ed.TargetWood        = [double]$plan.GrossMap["wood"]
            $ed.TargetStone       = [double]$plan.GrossMap["stone"]
            $ed.TargetGold        = [double]$plan.GrossMap["gold"]
            $ed.NetFood           = [double]$plan.NetMap["food"]
            $ed.NetWood           = [double]$plan.NetMap["wood"]
            $ed.NetStone          = [double]$plan.NetMap["stone"]
            $ed.NetGold           = [double]$plan.NetMap["gold"]
            $ed.Boxes             = $pickedBoxes
            $ed.Note              = $ctx.TbNote.Text.Trim()
            if (-not $isActiveEdit) {
                $ed.Status = "PENDING"
                $ed.PerBoxDetails = & $ctx.BuildPerBoxDetailsFromPlan $pickedBoxes $plan $ed "PENDING" $nowStr
            } else {
                $ed.PerBoxDetails = & $ctx.BuildPerBoxDetailsFromPlan $pickedBoxes $plan $ed "INIT" $nowStr
            }
            & $ctx.RecomputeDeliveredTotalsFromPerBox $ed
            for ($li = 0; $li -lt $script:RssOrdersList.Count; $li++) {
                $candOrd = $script:RssOrdersList[$li]
                if ($null -ne $candOrd -and [string]$candOrd.Id -eq [string]$ed.Id) {
                    if (-not [object]::ReferenceEquals($candOrd, $ed)) {
                        $script:RssOrdersList[$li] = $ed
                    }
                    break
                }
            }
            $savedOrd = $ed
        } else {
            $pbArr = & $ctx.BuildPerBoxDetailsFromPlan $pickedBoxes $plan $null "PENDING" $nowStr
            $savedOrd = @{
                Id                = $ctx.OrderIdVal
                CreatedAt         = $nowStr
                StartedAt         = ""
                UpdatedAt         = $nowStr
                CompletedAt       = ""
                CancelledAt       = ""
                Customer          = $custName
                Server            = $ctx.DominantSrv
                CoordX            = $cx
                CoordY            = $cy
                RecipientPlayerId = $resolvedPid
                TaxPct            = $plan.EffectiveTax
                ReserveM          = $resvM
                TargetFood        = [double]$plan.GrossMap["food"]
                TargetWood        = [double]$plan.GrossMap["wood"]
                TargetStone       = [double]$plan.GrossMap["stone"]
                TargetGold        = [double]$plan.GrossMap["gold"]
                NetFood           = [double]$plan.NetMap["food"]
                NetWood           = [double]$plan.NetMap["wood"]
                NetStone          = [double]$plan.NetMap["stone"]
                NetGold           = [double]$plan.NetMap["gold"]
                DeliveredFood     = 0.0
                DeliveredWood     = 0.0
                DeliveredStone    = 0.0
                DeliveredGold     = 0.0
                Boxes             = $pickedBoxes
                PerBoxDetails     = $pbArr
                Note              = $ctx.TbNote.Text.Trim()
                Status            = "PENDING"
            }
            $script:RssOrdersList.Insert(0, $savedOrd)
        }

        if ($isActiveEdit -and (Get-Command Start-RssOrderExecution -ErrorAction SilentlyContinue)) {
            [void](Start-RssOrderExecution -Order $savedOrd)
        } else {
            Save-RssOrdersToDisk
            if (Get-Command Write-AppLog -ErrorAction SilentlyContinue) {
                Write-AppLog "DON_HANG" (
                    (U "\u0110\u00e3 l\u01b0u \u0111\u01a1n ch\u1edd [") + $savedOrd.Id + "] -> " + $custName +
                    (U " | Kh\u00e1ch nh\u1eadn: ") + (Format-RssMillionShort ([double]$plan.NetTot)) +
                    (U " | Xu\u1ea5t \u0111\u00e3 b\u00f9 thu\u1ebf: ") + (Format-RssMillionShort ([double]$plan.GrossTot)) +
                    (U " (Gi\u1eef l\u1ea1i ") + (Format-RssMillionShort $resvM) + "/Box | " + $pickedBoxes.Count + " Box)"
                )
            }
            if ($pickedBoxes.Count -gt 0) {
                if (Get-Command Start-SelectedBoxesStaggered -ErrorAction SilentlyContinue) {
                    Start-SelectedBoxesStaggered @($pickedBoxes)
                } else {
                    foreach ($bx in $pickedBoxes) { Launch-AccountBox $bx }
                }
            }
        }
        Refresh-AllBoxesGrid
        if ($script:OrderHistoryRefreshCallback -is [scriptblock]) {
            try { & $script:OrderHistoryRefreshCallback } catch {}
        }
        return $true
    }

    $script:OrdDlgCtx.ExecuteOrderCore = {
        $ctx = $script:OrdDlgCtx
        if (-not $ctx) { return $false }

        $resvM = [Math]::Max(0.0, [Math]::Round([double]$ctx.NumReserve.Value, 2))
        $netReq = @{
            food  = [Math]::Max(0.0, [Math]::Round([double]$ctx.RssInputs["food"].Value,  2))
            wood  = [Math]::Max(0.0, [Math]::Round([double]$ctx.RssInputs["wood"].Value,  2))
            stone = [Math]::Max(0.0, [Math]::Round([double]$ctx.RssInputs["stone"].Value, 2))
            gold  = [Math]::Max(0.0, [Math]::Round([double]$ctx.RssInputs["gold"].Value,  2))
        }
        $plan = Compute-RssOrderTransferPlan -BoxItems $ctx.SelectedBoxItems -NetReqMap $netReq -ReservePerBoxM $resvM
        if ($plan.NetTot -le 0.001) {
            [System.Windows.Forms.MessageBox]::Show(
                (U "Vui l\u00f2ng nh\u1eadp ho\u1eb7c b\u1ea5m [+] ch\u1ecdn s\u1ed1 l\u01b0\u1ee3ng T\u00e0i nguy\u00ean kh\u00e1ch nh\u1eadn (> 0M)!"),
                (U "Thi\u1ebfu s\u1ed1 l\u01b0\u1ee3ng T\u00e0i nguy\u00ean")
            ) | Out-Null
            return $false
        }

        $pickedBoxes = if ($plan.OptimalBoxes -and $plan.OptimalBoxes.Count -gt 0) { @($plan.OptimalBoxes) } else { @($ctx.SelectedBoxNames) }
        if ($pickedBoxes.Count -lt 1) {
            [System.Windows.Forms.MessageBox]::Show(
                (U "Vui l\u00f2ng ch\u1ecdn \u00edt nh\u1ea5t 1 Box \u0111\u1ec3 th\u1ef1c hi\u1ec7n \u0111\u01a1n!"),
                (U "Thi\u1ebfu Box th\u1ef1c hi\u1ec7n")
            ) | Out-Null
            return $false
        }

        $cx = $ctx.TbCoordX.Text.Trim()
        $cy = $ctx.TbCoordY.Text.Trim()
        if ((-not ($cx -match '^\d+$')) -or (-not ($cy -match '^\d+$')) -or [int]$cx -lt 0 -or [int]$cx -gt 1200 -or [int]$cy -lt 0 -or [int]$cy -gt 1200) {
            [System.Windows.Forms.MessageBox]::Show(
                (U "Vui l\u00f2ng nh\u1eadp T\u1ecda \u0111\u1ed9 X v\u00e0 Y h\u1ee3p l\u1ec7 (s\u1ed1 nguy\u00ean 0..1200) tr\u01b0\u1edbc khi b\u1ea5m [Th\u1ef1c Hi\u1ec7n]!"),
                (U "Thi\u1ebfu t\u1ecda \u0111\u1ed9 nh\u1eadn")
            ) | Out-Null
            return $false
        }

        if ($plan.ShortCount -gt 0) {
            $shortLines = @()
            $shortMapNames = @{ food = (U "L\u00faa"); wood = (U "G\u1ed7"); stone = (U "\u0110\u00e1"); gold = (U "V\u00e0ng") }
            foreach ($rk in @("food", "wood", "stone", "gold")) {
                if ([double]$plan.ShortMap[$rk] -gt 0.001) {
                    $shortLines += ("- " + $shortMapNames[$rk] + (U ": thi\u1ebfu ") + (Format-RssMillionShort ([double]$plan.ShortMap[$rk])))
                }
            }
            $shortAns = [System.Windows.Forms.MessageBox]::Show(
                ((U "Kho kh\u1ea3 d\u1ee5ng hi\u1ec7n ch\u01b0a \u0111\u1ee7 cho to\u00e0n b\u1ed9 \u0111\u01a1n:`n") + ($shortLines -join "`n") + (U "`n`nB\u1ea1n v\u1eabn mu\u1ed1n [Th\u1ef1c Hi\u1ec7n] \u0111\u01a1n? C\u00e1c Box s\u1ebd giao ph\u1ea7n hi\u1ec7n c\u00f3 v\u00e0 ti\u1ebfp t\u1ee5c giao khi c\u00f3 th\u00eam t\u00e0i nguy\u00ean.")),
                (U "X\u00e1c nh\u1eadn thi\u1ebfu t\u00e0i nguy\u00ean"),
                [System.Windows.Forms.MessageBoxButtons]::YesNo,
                [System.Windows.Forms.MessageBoxIcon]::Warning
            )
            if ($shortAns -ne [System.Windows.Forms.DialogResult]::Yes) { return $false }
        }

        if (Get-Command Get-ActiveOrderBoxConflict -ErrorAction SilentlyContinue) {
            $conflicts = @(Get-ActiveOrderBoxConflict -BoxNames @($pickedBoxes) -ExcludeOrderId $ctx.OrderIdVal)
            if ($conflicts.Count -gt 0) {
                $confParts = @()
                foreach ($cf in $conflicts) {
                    $confParts += ("- " + $cf.OrderId + ": " + (@($cf.ConflictingBoxes) -join ", "))
                }
                $confAns = [System.Windows.Forms.MessageBox]::Show(
                    ((U "C\u00e1c Box sau \u0111ang ch\u1ea1y \u0111\u01a1n giao t\u00e0i nguy\u00ean kh\u00e1c:`n") + ($confParts -join "`n") + (U "`n`nChuy\u1ec3n c\u00e1c Box n\u00e0y sang \u0111\u01a1n m\u1edbi [") + $ctx.OrderIdVal + "]?"),
                    (U "Xung \u0111\u1ed9t Box \u0111ang giao"),
                    [System.Windows.Forms.MessageBoxButtons]::YesNo,
                    [System.Windows.Forms.MessageBoxIcon]::Warning
                )
                if ($confAns -ne [System.Windows.Forms.DialogResult]::Yes) { return $false }
                if (Get-Command Resolve-ActiveOrderBoxConflicts -ErrorAction SilentlyContinue) {
                    [void](Resolve-ActiveOrderBoxConflicts -BoxNames @($pickedBoxes) -ExcludeOrderId $ctx.OrderIdVal -AutoConfirm)
                }
            }
        }

        $custName = $ctx.TbCust.Text.Trim()
        if (-not $custName) {
            $custName = "Toa do ($cx,$cy)"
        }
        $resolvedPid = & $ctx.ResolveRecipientPidSync $ctx.DominantSrv $cx $cy ([long]$ctx.ResolvedPlayerId)
        $ctx.ResolvedPlayerId = $resolvedPid

        $script:OrderPrefs.ReservePerBoxM = $resvM
        Save-OrderPrefsToDisk

        $nowStr = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
        $insertedNew = $false
        if ($ctx.IsEdit) {
            $ed = $ctx.EditOrder
            if ($ed.Status -eq "ACTIVE" -and (Get-Command Invoke-OrderDeliveryLogPollStep -ErrorAction SilentlyContinue)) {
                try { [void](Invoke-OrderDeliveryLogPollStep) } catch {}
            }
            $ed.UpdatedAt         = $nowStr
            $ed.Customer          = $custName
            $ed.Server            = $ctx.DominantSrv
            $ed.CoordX            = $cx
            $ed.CoordY            = $cy
            $ed.RecipientPlayerId = $resolvedPid
            $ed.TaxPct            = $plan.EffectiveTax
            $ed.ReserveM          = $resvM
            $ed.TargetFood        = [double]$plan.GrossMap["food"]
            $ed.TargetWood        = [double]$plan.GrossMap["wood"]
            $ed.TargetStone       = [double]$plan.GrossMap["stone"]
            $ed.TargetGold        = [double]$plan.GrossMap["gold"]
            $ed.NetFood           = [double]$plan.NetMap["food"]
            $ed.NetWood           = [double]$plan.NetMap["wood"]
            $ed.NetStone          = [double]$plan.NetMap["stone"]
            $ed.NetGold           = [double]$plan.NetMap["gold"]
            $ed.Boxes             = $pickedBoxes
            $ed.PerBoxDetails     = & $ctx.BuildPerBoxDetailsFromPlan $pickedBoxes $plan $ed "INIT" $nowStr
            & $ctx.RecomputeDeliveredTotalsFromPerBox $ed
            $ed.Note              = $ctx.TbNote.Text.Trim()
            for ($li = 0; $li -lt $script:RssOrdersList.Count; $li++) {
                $candOrd = $script:RssOrdersList[$li]
                if ($null -ne $candOrd -and [string]$candOrd.Id -eq [string]$ed.Id) {
                    if (-not [object]::ReferenceEquals($candOrd, $ed)) {
                        $script:RssOrdersList[$li] = $ed
                    }
                    break
                }
            }
            $savedOrd             = $ed
        } else {
            $pbArr = & $ctx.BuildPerBoxDetailsFromPlan $pickedBoxes $plan $null "INIT" $nowStr
            $savedOrd = @{
                Id                = $ctx.OrderIdVal
                CreatedAt         = $nowStr
                StartedAt         = ""
                UpdatedAt         = $nowStr
                CompletedAt       = ""
                CancelledAt       = ""
                Customer          = $custName
                Server            = $ctx.DominantSrv
                CoordX            = $cx
                CoordY            = $cy
                RecipientPlayerId = $resolvedPid
                TaxPct            = $plan.EffectiveTax
                ReserveM          = $resvM
                TargetFood        = [double]$plan.GrossMap["food"]
                TargetWood        = [double]$plan.GrossMap["wood"]
                TargetStone       = [double]$plan.GrossMap["stone"]
                TargetGold        = [double]$plan.GrossMap["gold"]
                NetFood           = [double]$plan.NetMap["food"]
                NetWood           = [double]$plan.NetMap["wood"]
                NetStone          = [double]$plan.NetMap["stone"]
                NetGold           = [double]$plan.NetMap["gold"]
                DeliveredFood     = 0.0
                DeliveredWood     = 0.0
                DeliveredStone    = 0.0
                DeliveredGold     = 0.0
                Boxes             = $pickedBoxes
                PerBoxDetails     = $pbArr
                Note              = $ctx.TbNote.Text.Trim()
                Status            = "PENDING"
            }
            $script:RssOrdersList.Insert(0, $savedOrd)
            $insertedNew = $true
        }

        if (Get-Command Start-RssOrderExecution -ErrorAction SilentlyContinue) {
            $startedOk = Start-RssOrderExecution -Order $savedOrd -AutoConfirm
            if (-not $startedOk) {
                if ($insertedNew) {
                    [void]$script:RssOrdersList.Remove($savedOrd)
                    Save-RssOrdersToDisk
                }
                return $false
            }
        } else {
            $savedOrd.Status = "ACTIVE"
            if (-not $savedOrd.StartedAt) { $savedOrd.StartedAt = $nowStr }
            Save-RssOrdersToDisk
            if ($pickedBoxes.Count -gt 0) {
                if (Get-Command Start-SelectedBoxesStaggered -ErrorAction SilentlyContinue) {
                    Start-SelectedBoxesStaggered @($pickedBoxes)
                } else {
                    foreach ($bx in $pickedBoxes) { Launch-AccountBox $bx }
                }
            }
        }

        Refresh-AllBoxesGrid
        if ($script:OrderHistoryRefreshCallback -is [scriptblock]) {
            try { & $script:OrderHistoryRefreshCallback } catch {}
        }
        return $true
    }

    $script:OrdDlgCtx.CancelOrderCore = {
        $ctx = $script:OrdDlgCtx
        if (-not $ctx) { return $false }

        $resvM = [Math]::Max(0.0, [Math]::Round([double]$ctx.NumReserve.Value, 2))
        $netReq = @{
            food  = [Math]::Max(0.0, [Math]::Round([double]$ctx.RssInputs["food"].Value,  2))
            wood  = [Math]::Max(0.0, [Math]::Round([double]$ctx.RssInputs["wood"].Value,  2))
            stone = [Math]::Max(0.0, [Math]::Round([double]$ctx.RssInputs["stone"].Value, 2))
            gold  = [Math]::Max(0.0, [Math]::Round([double]$ctx.RssInputs["gold"].Value,  2))
        }
        $plan = Compute-RssOrderTransferPlan -BoxItems $ctx.SelectedBoxItems -NetReqMap $netReq -ReservePerBoxM $resvM
        $cx = $ctx.TbCoordX.Text.Trim()
        $cy = $ctx.TbCoordY.Text.Trim()
        $custName = $ctx.TbCust.Text.Trim()
        if (-not $custName) {
            $custName = if ($cx -or $cy) { "Toa do ($cx,$cy)" } else { ("Don " + $ctx.OrderIdVal) }
        }
        $resolvedPid = & $ctx.ResolveRecipientPidSync $ctx.DominantSrv $cx $cy ([long]$ctx.ResolvedPlayerId)
        $pickedBoxes = if ($plan.NetTot -gt 0.001 -and $plan.OptimalBoxes -and $plan.OptimalBoxes.Count -gt 0) {
            @($plan.OptimalBoxes)
        } else {
            @($ctx.SelectedBoxNames)
        }
        $nowStr = Get-Date -Format "yyyy-MM-dd HH:mm:ss"

        if ($ctx.IsEdit) {
            $ed = $ctx.EditOrder
            $ed.Customer = $custName
            $ed.Server   = $ctx.DominantSrv
            $ed.CoordX   = $cx
            $ed.CoordY   = $cy
            if ($resolvedPid -gt 0 -and ([long]$ed.RecipientPlayerId -le 0)) {
                $ed.RecipientPlayerId = $resolvedPid
            }
            $ed.Note     = $ctx.TbNote.Text.Trim()
            if ($ed.Status -ne "ACTIVE") {
                $ed.TaxPct        = $plan.EffectiveTax
                $ed.ReserveM      = $resvM
                $ed.TargetFood    = [double]$plan.GrossMap["food"]
                $ed.TargetWood    = [double]$plan.GrossMap["wood"]
                $ed.TargetStone   = [double]$plan.GrossMap["stone"]
                $ed.TargetGold    = [double]$plan.GrossMap["gold"]
                $ed.NetFood       = [double]$plan.NetMap["food"]
                $ed.NetWood       = [double]$plan.NetMap["wood"]
                $ed.NetStone      = [double]$plan.NetMap["stone"]
                $ed.NetGold       = [double]$plan.NetMap["gold"]
                $ed.Boxes         = $pickedBoxes
                $ed.PerBoxDetails = & $ctx.BuildPerBoxDetailsFromPlan $pickedBoxes $plan $ed "CANCELLED" $nowStr
                & $ctx.RecomputeDeliveredTotalsFromPerBox $ed
            }
            for ($li = 0; $li -lt $script:RssOrdersList.Count; $li++) {
                $candOrd = $script:RssOrdersList[$li]
                if ($null -ne $candOrd -and [string]$candOrd.Id -eq [string]$ed.Id) {
                    if (-not [object]::ReferenceEquals($candOrd, $ed)) {
                        $script:RssOrdersList[$li] = $ed
                    }
                    break
                }
            }
            $ordToCancel = $ed
        } else {
            $pbArr = & $ctx.BuildPerBoxDetailsFromPlan $pickedBoxes $plan $null "CANCELLED" $nowStr
            $ordToCancel = @{
                Id                = $ctx.OrderIdVal
                CreatedAt         = $nowStr
                StartedAt         = ""
                UpdatedAt         = $nowStr
                CompletedAt       = ""
                CancelledAt       = ""
                Customer          = $custName
                Server            = $ctx.DominantSrv
                CoordX            = $cx
                CoordY            = $cy
                RecipientPlayerId = $resolvedPid
                TaxPct            = $plan.EffectiveTax
                ReserveM          = $resvM
                TargetFood        = [double]$plan.GrossMap["food"]
                TargetWood        = [double]$plan.GrossMap["wood"]
                TargetStone       = [double]$plan.GrossMap["stone"]
                TargetGold        = [double]$plan.GrossMap["gold"]
                NetFood           = [double]$plan.NetMap["food"]
                NetWood           = [double]$plan.NetMap["wood"]
                NetStone          = [double]$plan.NetMap["stone"]
                NetGold           = [double]$plan.NetMap["gold"]
                DeliveredFood     = 0.0
                DeliveredWood     = 0.0
                DeliveredStone    = 0.0
                DeliveredGold     = 0.0
                Boxes             = $pickedBoxes
                PerBoxDetails     = $pbArr
                Note              = $ctx.TbNote.Text.Trim()
                Status            = "PENDING"
            }
        }

        if (Get-Command Cancel-RssOrderRecord -ErrorAction SilentlyContinue) {
            [void](Cancel-RssOrderRecord $ordToCancel)
        } else {
            $ordToCancel.Status      = "CANCELLED"
            $ordToCancel.CancelledAt = $nowStr
            $ordToCancel.UpdatedAt   = $nowStr
            if (-not ($script:RssOrdersList -contains $ordToCancel)) {
                $script:RssOrdersList.Insert(0, $ordToCancel)
            }
            Save-RssOrdersToDisk
            if (Get-Command Write-AppLog -ErrorAction SilentlyContinue) {
                Write-AppLog "DON_HANG" ((U "\u0110\u00e3 h\u1ee7y \u0111\u01a1n [") + $ordToCancel.Id + "] - " + $ordToCancel.Customer)
            }
            if ($script:OrderHistoryRefreshCallback -is [scriptblock]) {
                try { & $script:OrderHistoryRefreshCallback } catch {}
            }
        }
        Refresh-AllBoxesGrid
        return $true
    }

    $btnSaveOpenOrder.Add_Click({
        if ($script:OrdDlgCtx -and (& $script:OrdDlgCtx.SaveOpenOrderCore)) {
            $dlg.DialogResult = [System.Windows.Forms.DialogResult]::OK
            $dlg.Close()
        }
    })
    $btnExecuteOrder.Add_Click({
        if ($script:OrdDlgCtx -and (& $script:OrdDlgCtx.ExecuteOrderCore)) {
            $dlg.DialogResult = [System.Windows.Forms.DialogResult]::OK
            $dlg.Close()
        }
    })
    $btnCancelOrder.Add_Click({
        if ($script:OrdDlgCtx) {
            [void](& $script:OrdDlgCtx.CancelOrderCore)
            $dlg.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
            $dlg.Close()
        }
    })

    & $script:OrdDlgCtx.RefreshUi

    try {
        return ($dlg.ShowDialog($form) -eq [System.Windows.Forms.DialogResult]::OK)
    } finally {
        $script:OrdDlgCtx = $null
    }
}

function Get-RssOrderBoxStateLabel([string]$st) {
    if (-not $st) { return (U "\u0110ang ch\u1edd") }
    switch ($st.ToUpperInvariant()) {
        "INIT"             { return (U "Kh\u1edfi t\u1ea1o") }
        "PENDING"          { return (U "\u0110ang ch\u1edd") }
        "DISPATCHING"      { return (U "\u0110ang chuy\u1ec3n") }
        "DONE"             { return (U "Ho\u00e0n th\u00e0nh") }
        "CANCELLED"        { return (U "\u0110\u00e3 h\u1ee7y") }
        "REASSIGNED"       { return (U "Chuy\u1ec3n \u0111\u01a1n") }
        "LOW_RSS"          { return (U "Ch\u1edd th\u00eam TN") }
        "SHORTAGE"         { return (U "Thi\u1ebfu TN") }
        "WAIT_MARCH_SLOT"  { return (U "Ch\u1edd l\u01b0\u1ee3t qu\u00e2n") }
        "TARGET_NOT_FOUND" { return (U "\u0110ang t\u00ecm T\u0110") }
        "NO_MARKET"        { return (U "Ch\u01b0a c\u00f3 Ch\u1ee3") }
        "NO_ALLIANCE"      { return (U "Ch\u01b0a c\u00f3 LM") }
        "DIFF_ALLIANCE"    { return (U "Kh\u00e1c Li\u00ean minh") }
        "WRONG_ROLE"       { return (U "Sai nh\u00e2n v\u1eadt") }
        "SELF_TARGET"      { return (U "Tr\u00f9ng t\u1ecda \u0111\u1ed9") }
        "DISCONNECTED"     { return (U "M\u1ea5t k\u1ebft n\u1ed1i") }
        default            { return $st }
    }
}

function Export-RssOrdersToCsv([string]$FilePath) {
    if (-not $FilePath -or [string]::IsNullOrWhiteSpace($FilePath)) { return $false }
    $parentDir = Split-Path -Parent $FilePath
    if ($parentDir -and (-not (Test-Path -LiteralPath $parentDir))) {
        New-Item -ItemType Directory -Path $parentDir -Force | Out-Null
    }
    $lines = @("OrderId,CreatedAt,StartedAt,UpdatedAt,CompletedAt,CancelledAt,Customer,Server,CoordX,CoordY,RecipientPlayerId,TaxPct,ReservePerBoxM,TargetFoodM,TargetWoodM,TargetStoneM,TargetGoldM,NetFoodM,NetWoodM,NetStoneM,NetGoldM,DeliveredFoodM,DeliveredWoodM,DeliveredStoneM,DeliveredGoldM,Boxes,PerBoxBreakdown,Status,Note")
    $esc = { param($v) '"' + (([string]$v) -replace '"', '""') + '"' }
    foreach ($o in @($script:RssOrdersList)) {
        if ($null -eq $o) { continue }
        $pbParts = @()
        if ($null -ne $o.PerBoxDetails) {
            foreach ($pb in @($o.PerBoxDetails)) {
                if ($null -eq $pb) { continue }
                $pbParts += ("{0}[{1}]:L={2}/{3}|G={4}/{5}|D={6}/{7}|V={8}/{9}" -f `
                    $pb.Box, $pb.State, `
                    [Math]::Round([double]$pb.DeliveredFood, 2),  [Math]::Round([double]$pb.PlanFood, 2), `
                    [Math]::Round([double]$pb.DeliveredWood, 2),  [Math]::Round([double]$pb.PlanWood, 2), `
                    [Math]::Round([double]$pb.DeliveredStone, 2), [Math]::Round([double]$pb.PlanStone, 2), `
                    [Math]::Round([double]$pb.DeliveredGold, 2),  [Math]::Round([double]$pb.PlanGold, 2))
            }
        }
        $boxesJoined = if ($null -ne $o.Boxes) { (@($o.Boxes) -join ";") } else { "" }
        $recPidVal   = if ($null -ne $o.RecipientPlayerId) { [long]$o.RecipientPlayerId } else { 0L }
        $lines += @(
            (& $esc $o.Id), (& $esc $o.CreatedAt), (& $esc $o.StartedAt), (& $esc $o.UpdatedAt),
            (& $esc $o.CompletedAt), (& $esc $o.CancelledAt), (& $esc $o.Customer),
            (& $esc $o.Server), (& $esc $o.CoordX), (& $esc $o.CoordY), $recPidVal,
            $o.TaxPct, $o.ReserveM,
            $o.TargetFood, $o.TargetWood, $o.TargetStone, $o.TargetGold,
            $o.NetFood, $o.NetWood, $o.NetStone, $o.NetGold,
            $o.DeliveredFood, $o.DeliveredWood, $o.DeliveredStone, $o.DeliveredGold,
            (& $esc $boxesJoined), (& $esc ($pbParts -join "; ")),
            (& $esc (Get-RssOrderStatusLabel $o.Status)), (& $esc $o.Note)
        ) -join ","
    }
    [System.IO.File]::WriteAllLines($FilePath, $lines, (New-Object System.Text.UTF8Encoding($true)))
    if (Get-Command Write-AppLog -ErrorAction SilentlyContinue) {
        Write-AppLog "DON_HANG" ((U "\u0110\u00e3 xu\u1ea5t ") + $script:RssOrdersList.Count + (U " \u0111\u01a1n ra file CSV."))
    }
    return $true
}

function Show-OrderHistoryDialog {
    Load-OrderPrefsFromDisk
    Load-RssOrdersFromDisk

    $dlg = New-Object System.Windows.Forms.Form
    Initialize-ModernDialog $dlg (U "L\u1ecbch S\u1eed \u0110\u01a1n Giao T\u00e0i Nguy\u00ean (RSS)") 1180 720
    $dlg.FormBorderStyle = "Sizable"
    $dlg.MaximizeBox = $true
    $dlg.MinimumSize = New-Object System.Drawing.Size(1040, 640)

    $banner = New-FeatureBanner $dlg 16 10 1148 "" (U "L\u1ecbch S\u1eed \u0110\u01a1n Giao T\u00e0i Nguy\u00ean (RSS)") (U "Theo d\u00f5i tr\u1ea1ng th\u00e1i, t\u00e0i nguy\u00ean \u0111\u1eb7t vs \u0111\u00e3 chuy\u1ec3n th\u1ef1c t\u1ebf theo t\u1eebng lo\u1ea1i, chi ti\u1ebft t\u1eebng Box v\u00e0 c\u00e1c m\u1ed1c th\u1eddi gian.") "gift" $script:UiPrimaryBlue $null
    $banner.Anchor = "Top, Left, Right"

    $cmbStatusFilter = New-UiSelectBox $dlg 16 66 150 26 @(
        (U "T\u1ea5t c\u1ea3 tr\u1ea1ng th\u00e1i"),
        (U "\u0110ang giao"),
        (U "\u0110ang ch\u1edd"),
        (U "Ho\u00e0n th\u00e0nh"),
        (U "\u0110\u00e3 h\u1ee7y")
    ) 0

    $tbSearch = New-Object System.Windows.Forms.TextBox
    $tbSearch.Location = New-Object System.Drawing.Point(174, 67)
    $tbSearch.Size = New-Object System.Drawing.Size(220, 24)
    $tbSearch.BackColor = $script:UiSurface
    $tbSearch.ForeColor = $script:UiTextPrimary
    $tbSearch.BorderStyle = "FixedSingle"
    $tbSearch.Font = New-Object System.Drawing.Font("Segoe UI", 8.5)
    $dlg.Controls.Add($tbSearch)

    $lblSearchHint = New-Object System.Windows.Forms.Label
    $lblSearchHint.Text = U "T\u00ecm m\u00e3 \u0111\u01a1n / kh\u00e1ch / KD"
    $lblSearchHint.ForeColor = $script:UiTextMuted
    $lblSearchHint.Font = New-Object System.Drawing.Font("Segoe UI", 7.75)
    $lblSearchHint.Location = New-Object System.Drawing.Point(400, 71)
    $lblSearchHint.Size = New-Object System.Drawing.Size(146, 16)
    $dlg.Controls.Add($lblSearchHint)

    $lblKpi = New-Object System.Windows.Forms.Label
    $lblKpi.Text = ""
    $lblKpi.TextAlign = "MiddleRight"
    $lblKpi.ForeColor = [System.Drawing.Color]::FromArgb(147, 197, 253)
    $lblKpi.Font = New-Object System.Drawing.Font("Segoe UI", 8.5, [System.Drawing.FontStyle]::Bold)
    $lblKpi.Location = New-Object System.Drawing.Point(552, 69)
    $lblKpi.Size = New-Object System.Drawing.Size(612, 20)
    $lblKpi.Anchor = "Top, Left, Right"
    $dlg.Controls.Add($lblKpi)

    $dgvOrd = New-StyledGrid $false
    $dgvOrd.Location = New-Object System.Drawing.Point(16, 100)
    $dgvOrd.Size = New-Object System.Drawing.Size(1148, 244)
    $dgvOrd.Anchor = "Top, Bottom, Left, Right"
    [void]$dgvOrd.Columns.Add("OrdId",     (U "M\u00e3 \u0110\u01a1n"))
    [void]$dgvOrd.Columns.Add("Times",     (U "T\u1ea1o / C\u1eadp nh\u1eadt"))
    [void]$dgvOrd.Columns.Add("Customer",  (U "Kh\u00e1ch h\u00e0ng"))
    [void]$dgvOrd.Columns.Add("Loc",       (U "T\u1ecda \u0111\u1ed9"))
    [void]$dgvOrd.Columns.Add("Ordered",   (U "\u0110\u1eb7t (L/G/\u0110/V)"))
    [void]$dgvOrd.Columns.Add("Delivered", (U "\u0110\u00e3 chuy\u1ec3n (L/G/\u0110/V)"))
    [void]$dgvOrd.Columns.Add("Prog",      (U "Ti\u1ebfn \u0111\u1ed9 %"))
    [void]$dgvOrd.Columns.Add("Status",    (U "Tr\u1ea1ng th\u00e1i"))
    [void]$dgvOrd.Columns.Add("Boxes",     "Box")

    $dgvOrd.Columns["OrdId"].Width     = 114
    $dgvOrd.Columns["Times"].Width     = 124
    $dgvOrd.Columns["Customer"].Width  = 128
    $dgvOrd.Columns["Loc"].Width       = 104
    $dgvOrd.Columns["Ordered"].Width   = 150
    $dgvOrd.Columns["Delivered"].AutoSizeMode = [System.Windows.Forms.DataGridViewAutoSizeColumnMode]::Fill
    $dgvOrd.Columns["Prog"].Width      = 68
    $dgvOrd.Columns["Status"].Width    = 84
    $dgvOrd.Columns["Boxes"].Width     = 100
    $dgvOrd.Columns["Prog"].DefaultCellStyle.Alignment   = "MiddleCenter"
    $dgvOrd.Columns["Status"].DefaultCellStyle.Alignment = "MiddleCenter"
    $dlg.Controls.Add($dgvOrd)

    $pnlDet = New-Object System.Windows.Forms.Panel
    $pnlDet.Location = New-Object System.Drawing.Point(16, 352)
    $pnlDet.Size = New-Object System.Drawing.Size(1148, 248)
    $pnlDet.Anchor = "Bottom, Left, Right"
    $pnlDet.BackColor = $script:UiSurface
    $pnlDet.BorderStyle = "FixedSingle"
    $dlg.Controls.Add($pnlDet)

    $lblDetHeader = New-Object System.Windows.Forms.Label
    $lblDetHeader.Text = U "Ch\u1ecdn m\u1ed9t \u0111\u01a1n trong b\u1ea3ng \u0111\u1ec3 xem chi ti\u1ebft kh\u00e1ch h\u00e0ng, th\u1eddi gian v\u00e0 ti\u1ebfn \u0111\u1ed9 t\u1eebng Box."
    $lblDetHeader.UseMnemonic = $false
    $lblDetHeader.ForeColor = $script:UiTextPrimary
    $lblDetHeader.Font = New-Object System.Drawing.Font("Segoe UI", 8.5, [System.Drawing.FontStyle]::Bold)
    $lblDetHeader.Location = New-Object System.Drawing.Point(10, 6)
    $lblDetHeader.Size = New-Object System.Drawing.Size(1126, 18)
    $lblDetHeader.Anchor = "Top, Left, Right"
    $pnlDet.Controls.Add($lblDetHeader)

    $lblDetTimes = New-Object System.Windows.Forms.Label
    $lblDetTimes.Text = (U "T\u1ea1o l\u00fac: --  \u2022  B\u1eaft \u0111\u1ea7u: --  \u2022  C\u1eadp nh\u1eadt: --  \u2022  Ho\u00e0n th\u00e0nh / H\u1ee7y l\u00fac: --")
    $lblDetTimes.UseMnemonic = $false
    $lblDetTimes.ForeColor = $script:UiTextMuted
    $lblDetTimes.Font = New-Object System.Drawing.Font("Segoe UI", 7.85)
    $lblDetTimes.Location = New-Object System.Drawing.Point(10, 26)
    $lblDetTimes.Size = New-Object System.Drawing.Size(1126, 17)
    $lblDetTimes.Anchor = "Top, Left, Right"
    $pnlDet.Controls.Add($lblDetTimes)

    $pnlResSummary = New-Object System.Windows.Forms.Panel
    $pnlResSummary.Location = New-Object System.Drawing.Point(10, 46)
    $pnlResSummary.Size = New-Object System.Drawing.Size(1126, 28)
    $pnlResSummary.Anchor = "Top, Left, Right"
    $pnlResSummary.BackColor = $script:UiSurface
    $pnlDet.Controls.Add($pnlResSummary)

    $detResDefs = @(
        @{ Kind = "food";  Label = (U "L\u00faa");  Col = [System.Drawing.Color]::FromArgb(250, 204, 21) },
        @{ Kind = "wood";  Label = (U "G\u1ed7");   Col = [System.Drawing.Color]::FromArgb(251, 146, 60) },
        @{ Kind = "stone"; Label = (U "\u0110\u00e1"); Col = [System.Drawing.Color]::FromArgb(203, 213, 225) },
        @{ Kind = "gold";  Label = (U "V\u00e0ng"); Col = [System.Drawing.Color]::FromArgb(253, 224, 71) }
    )
    $detResCards = @()
    $detResLbls  = @{}
    foreach ($rd in $detResDefs) {
        $rc = New-Object System.Windows.Forms.Panel
        $rc.BackColor = [System.Drawing.Color]::FromArgb(16, 20, 30)
        $rc.BorderStyle = "FixedSingle"
        $rc.Size = New-Object System.Drawing.Size(274, 26)
        $pnlResSummary.Controls.Add($rc)
        $detResCards += $rc

        $rlName = New-Object System.Windows.Forms.Label
        $rlName.Text = $rd.Label + ":"
        $rlName.UseMnemonic = $false
        $rlName.ForeColor = $rd.Col
        $rlName.Font = New-Object System.Drawing.Font("Segoe UI", 8.15, [System.Drawing.FontStyle]::Bold)
        $rlName.Location = New-Object System.Drawing.Point(6, 4)
        $rlName.Size = New-Object System.Drawing.Size(44, 17)
        $rc.Controls.Add($rlName)

        $rlVal = New-Object System.Windows.Forms.Label
        $rlVal.Text = (U "\u0110\u1eb7t: 0 | \u0110\u00e3 chuy\u1ec3n: 0")
        $rlVal.UseMnemonic = $false
        $rlVal.ForeColor = $script:UiTextPrimary
        $rlVal.Font = New-Object System.Drawing.Font("Segoe UI", 8.0)
        $rlVal.Location = New-Object System.Drawing.Point(52, 4)
        $rlVal.Size = New-Object System.Drawing.Size(216, 17)
        $rlVal.Anchor = "Top, Left, Right"
        $rc.Controls.Add($rlVal)
        $detResLbls[$rd.Kind] = $rlVal
    }
    $layoutDetResCards = {
        $tw = [Math]::Max(640, $pnlResSummary.ClientSize.Width)
        $gap = 6
        $cw = [int][Math]::Floor(($tw - ($gap * 3)) / 4.0)
        for ($ri = 0; $ri -lt $detResCards.Count; $ri++) {
            $rx = $ri * ($cw + $gap)
            $aw = if ($ri -eq 3) { $tw - $rx } else { $cw }
            $detResCards[$ri].Location = New-Object System.Drawing.Point($rx, 0)
            $detResCards[$ri].Size     = New-Object System.Drawing.Size($aw, 26)
        }
    }
    $pnlResSummary.Add_Resize($layoutDetResCards)
    & $layoutDetResCards

    $dgvBoxDetails = New-StyledGrid $false
    $dgvBoxDetails.Location = New-Object System.Drawing.Point(10, 78)
    $dgvBoxDetails.Size = New-Object System.Drawing.Size(1126, 162)
    $dgvBoxDetails.Anchor = "Top, Bottom, Left, Right"
    $dgvBoxDetails.ColumnHeadersHeight = 23
    $dgvBoxDetails.RowTemplate.Height = 22
    [void]$dgvBoxDetails.Columns.Add("Box",     "Box")
    [void]$dgvBoxDetails.Columns.Add("State",   (U "Tr\u1ea1ng th\u00e1i"))
    [void]$dgvBoxDetails.Columns.Add("Food",    (U "L\u00faa (\u0110\u00e3/KH)"))
    [void]$dgvBoxDetails.Columns.Add("Wood",    (U "G\u1ed7 (\u0110\u00e3/KH)"))
    [void]$dgvBoxDetails.Columns.Add("Stone",   (U "\u0110\u00e1 (\u0110\u00e3/KH)"))
    [void]$dgvBoxDetails.Columns.Add("Gold",    (U "V\u00e0ng (\u0110\u00e3/KH)"))
    [void]$dgvBoxDetails.Columns.Add("Updated", (U "C\u1eadp nh\u1eadt"))

    $dgvBoxDetails.Columns["Box"].Width     = 90
    $dgvBoxDetails.Columns["State"].Width   = 128
    $dgvBoxDetails.Columns["Food"].AutoSizeMode  = [System.Windows.Forms.DataGridViewAutoSizeColumnMode]::Fill
    $dgvBoxDetails.Columns["Wood"].AutoSizeMode  = [System.Windows.Forms.DataGridViewAutoSizeColumnMode]::Fill
    $dgvBoxDetails.Columns["Stone"].AutoSizeMode = [System.Windows.Forms.DataGridViewAutoSizeColumnMode]::Fill
    $dgvBoxDetails.Columns["Gold"].AutoSizeMode  = [System.Windows.Forms.DataGridViewAutoSizeColumnMode]::Fill
    $dgvBoxDetails.Columns["Updated"].Width = 136
    foreach ($cn in @("Food", "Wood", "Stone", "Gold")) {
        $dgvBoxDetails.Columns[$cn].DefaultCellStyle.Alignment = "MiddleRight"
        $dgvBoxDetails.Columns[$cn].HeaderCell.Style.Alignment = "MiddleRight"
    }
    $pnlDet.Controls.Add($dgvBoxDetails)

    $pnlEditProg = New-Object System.Windows.Forms.Panel
    $pnlEditProg.Location = New-Object System.Drawing.Point(16, 608)
    $pnlEditProg.Size = New-Object System.Drawing.Size(1148, 58)
    $pnlEditProg.Anchor = "Bottom, Left, Right"
    $pnlEditProg.BackColor = $script:UiSurface
    $pnlEditProg.BorderStyle = "FixedSingle"
    $dlg.Controls.Add($pnlEditProg)

    function Add-DelivField($parent, [string]$lbl, [int]$x) {
        $l = New-Object System.Windows.Forms.Label
        $l.Text = $lbl
        $l.UseMnemonic = $false
        $l.ForeColor = $script:UiTextMuted
        $l.Font = New-Object System.Drawing.Font("Segoe UI", 7.65)
        $l.Location = New-Object System.Drawing.Point($x, 6)
        $l.Size = New-Object System.Drawing.Size(84, 14)
        $parent.Controls.Add($l)

        $t = New-Object System.Windows.Forms.TextBox
        $t.Location = New-Object System.Drawing.Point($x, 23)
        $t.Size = New-Object System.Drawing.Size(84, 24)
        $t.BackColor = [System.Drawing.Color]::FromArgb(15, 18, 26)
        $t.ForeColor = $script:UiTextPrimary
        $t.BorderStyle = "FixedSingle"
        $t.Font = New-Object System.Drawing.Font("Segoe UI", 8.5, [System.Drawing.FontStyle]::Bold)
        $t.Text = "0"
        $parent.Controls.Add($t)
        return $t
    }

    $tbDelF = Add-DelivField $pnlEditProg (U "\u0110\u00e3 chuy\u1ec3n L\u00faa")  10
    $tbDelW = Add-DelivField $pnlEditProg (U "\u0110\u00e3 chuy\u1ec3n G\u1ed7")   100
    $tbDelS = Add-DelivField $pnlEditProg (U "\u0110\u00e3 chuy\u1ec3n \u0110\u00e1") 190
    $tbDelG = Add-DelivField $pnlEditProg (U "\u0110\u00e3 chuy\u1ec3n V\u00e0ng") 280

    $btnSaveProg  = New-MinimalButton (U "C\u1eadp nh\u1eadt")        376 17 92  28 $false
    $btnExecHist  = New-MinimalButton (U "Th\u1ef1c Hi\u1ec7n")       474 17 104 28 $true
    $btnMarkDone  = New-MinimalButton (U "Ho\u00e0n Th\u00e0nh")      584 17 104 28 $false
    $btnMarkCanc  = New-MinimalButton (U "H\u1ee7y \u0110\u01a1n")    694 17 92  28 $false
    $btnOpenBoxes = New-MinimalButton (U "M\u1edf Box \u0111\u01a1n") 792 17 108 28 $false
    $pnlEditProg.Controls.AddRange(@($btnSaveProg, $btnExecHist, $btnMarkDone, $btnMarkCanc, $btnOpenBoxes))

    $btnNewOrd = New-MinimalButton (U "+ T\u1ea1o \u0110\u01a1n m\u1edbi") 16   674 134 32 $true
    $btnEditOrd = New-MinimalButton (U "S\u1eeda \u0110\u01a1n")           158  674 92  32 $false
    $btnDelOrd  = New-MinimalButton (U "X\u00f3a \u0110\u01a1n")           258  674 92  32 $false
    $btnExpCsv  = New-MinimalButton (U "Xu\u1ea5t CSV")                    358  674 96  32 $false
    $btnCloseH  = New-MinimalButton (U "\u0110\u00f3ng")                   1076 674 88  32 $false
    foreach ($b in @($btnNewOrd, $btnEditOrd, $btnDelOrd, $btnExpCsv)) { $b.Anchor = "Bottom, Left" }
    $btnCloseH.Anchor = "Bottom, Right"
    $dlg.Controls.AddRange(@($btnNewOrd, $btnEditOrd, $btnDelOrd, $btnExpCsv, $btnCloseH))

    $getSelectedOrder = {
        if ($dgvOrd.SelectedRows.Count -le 0) { return $null }
        return $dgvOrd.SelectedRows[0].Tag
    }

    $syncSelectedEditor = {
        $ord = & $getSelectedOrder
        $dgvBoxDetails.SuspendLayout()
        try {
            $dgvBoxDetails.Rows.Clear()
            if ($null -eq $ord) {
                $lblDetHeader.Text = U "Ch\u01b0a ch\u1ecdn \u0111\u01a1n n\u00e0o."
                $lblDetTimes.Text  = (U "T\u1ea1o l\u00fac: --  \u2022  B\u1eaft \u0111\u1ea7u: --  \u2022  C\u1eadp nh\u1eadt: --  \u2022  Ho\u00e0n th\u00e0nh / H\u1ee7y l\u00fac: --")
                foreach ($rk in @("food", "wood", "stone", "gold")) {
                    $detResLbls[$rk].Text = (U "\u0110\u1eb7t: 0 | \u0110\u00e3 chuy\u1ec3n: 0")
                    $detResLbls[$rk].ForeColor = $script:UiTextMuted
                }
                $tbDelF.Text = "0"; $tbDelW.Text = "0"; $tbDelS.Text = "0"; $tbDelG.Text = "0"
                return
            }

            $srvDisp  = if ($ord.Server) { "#" + $ord.Server } else { "--" }
            $coordTxt = if ($ord.CoordX -or $ord.CoordY) { " (" + $ord.CoordX + ", " + $ord.CoordY + ")" } else { "" }
            $pidTxt   = if ([long]$ord.RecipientPlayerId -gt 0) { " | PlayerId: " + $ord.RecipientPlayerId } else { "" }
            $resvInfo = if ($null -ne $ord.ReserveM) { (U " | Gi\u1eef l\u1ea1i: ") + (Format-RssMillionShort ([double]$ord.ReserveM)) + "/Box" } else { "" }
            $noteTxt  = if ($ord.Note) { " | " + $ord.Note } else { "" }
            $lblDetHeader.Text = "[" + $ord.Id + "] " + $ord.Customer + " | KD " + $srvDisp + $coordTxt + $pidTxt + (U " | Thu\u1ebf ") + $ord.TaxPct + "%" + $resvInfo + $noteTxt

            $tCreated = if ($ord.CreatedAt) { [string]$ord.CreatedAt } else { "--" }
            $tStarted = if ($ord.StartedAt) { [string]$ord.StartedAt } else { "--" }
            $tUpdated = if ($ord.UpdatedAt) { [string]$ord.UpdatedAt } else { "--" }
            $endLabel = if ($ord.Status -eq "CANCELLED") { (U "H\u1ee7y l\u00fac") } elseif ($ord.Status -eq "DONE") { (U "Ho\u00e0n th\u00e0nh l\u00fac") } else { (U "Ho\u00e0n th\u00e0nh / H\u1ee7y l\u00fac") }
            $tEndVal  = if ($ord.CancelledAt) { [string]$ord.CancelledAt } elseif ($ord.CompletedAt) { [string]$ord.CompletedAt } else { "--" }
            $lblDetTimes.Text = (U "T\u1ea1o l\u00fac: ") + $tCreated + (U "  \u2022  B\u1eaft \u0111\u1ea7u: ") + $tStarted + (U "  \u2022  C\u1eadp nh\u1eadt: ") + $tUpdated + "  \u2022  " + $endLabel + ": " + $tEndVal

            $colGreen = [System.Drawing.Color]::FromArgb(74, 222, 128)
            $colBlue  = [System.Drawing.Color]::FromArgb(147, 197, 253)
            $resPairs = @(
                @{ Key = "food";  Tgt = [double]$ord.TargetFood;  Del = [double]$ord.DeliveredFood },
                @{ Key = "wood";  Tgt = [double]$ord.TargetWood;  Del = [double]$ord.DeliveredWood },
                @{ Key = "stone"; Tgt = [double]$ord.TargetStone; Del = [double]$ord.DeliveredStone },
                @{ Key = "gold";  Tgt = [double]$ord.TargetGold;  Del = [double]$ord.DeliveredGold }
            )
            foreach ($rp in $resPairs) {
                $detResLbls[$rp.Key].Text = (U "\u0110\u1eb7t: ") + (Format-RssMillionShort $rp.Tgt) + (U " | \u0110\u00e3 chuy\u1ec3n: ") + (Format-RssMillionShort $rp.Del)
                if ($rp.Tgt -gt 0.001 -and $rp.Del -ge ($rp.Tgt - 0.01)) {
                    $detResLbls[$rp.Key].ForeColor = $colGreen
                } elseif ($rp.Del -gt 0.001) {
                    $detResLbls[$rp.Key].ForeColor = $colBlue
                } else {
                    $detResLbls[$rp.Key].ForeColor = $script:UiTextMuted
                }
            }

            $pbList = if ($null -ne $ord.PerBoxDetails -and @($ord.PerBoxDetails).Count -gt 0) {
                @($ord.PerBoxDetails)
            } else {
                $synth = @()
                foreach ($bn in @($ord.Boxes)) {
                    if ($bn) {
                        $synth += (New-OrderPerBoxDetailSkeleton -BoxName $bn -Server ([string]$ord.Server) -TaxPct ([double]$ord.TaxPct) -State ([string]$ord.Status) -UpdatedAt ([string]$ord.UpdatedAt))
                    }
                }
                $synth
            }
            foreach ($pb in $pbList) {
                if ($null -eq $pb) { continue }
                $stTxt = Get-RssOrderBoxStateLabel ([string]$pb.State)
                if ($pb.LastError) { $stTxt += (" (" + $pb.LastError + ")") }
                $fCell = (Format-RssMillionShort ([double]$pb.DeliveredFood))  + " / " + (Format-RssMillionShort ([double]$pb.PlanFood))
                $wCell = (Format-RssMillionShort ([double]$pb.DeliveredWood))  + " / " + (Format-RssMillionShort ([double]$pb.PlanWood))
                $sCell = (Format-RssMillionShort ([double]$pb.DeliveredStone)) + " / " + (Format-RssMillionShort ([double]$pb.PlanStone))
                $gCell = (Format-RssMillionShort ([double]$pb.DeliveredGold))  + " / " + (Format-RssMillionShort ([double]$pb.PlanGold))
                $updCell = if ($pb.UpdatedAt) { [string]$pb.UpdatedAt } else { "--" }
                $bRowIdx = $dgvBoxDetails.Rows.Add([string]$pb.Box, $stTxt, $fCell, $wCell, $sCell, $gCell, $updCell)
                if ($pb.State -eq "DONE") {
                    $dgvBoxDetails.Rows[$bRowIdx].Cells["State"].Style.ForeColor = $colGreen
                } elseif ($pb.State -eq "CANCELLED" -or $pb.State -eq "REASSIGNED" -or $pb.State -eq "DISCONNECTED") {
                    $dgvBoxDetails.Rows[$bRowIdx].Cells["State"].Style.ForeColor = [System.Drawing.Color]::FromArgb(248, 113, 113)
                } else {
                    $dgvBoxDetails.Rows[$bRowIdx].Cells["State"].Style.ForeColor = $colBlue
                }
            }

            $tbDelF.Text = [string][Math]::Round([double]$ord.DeliveredFood, 2)
            $tbDelW.Text = [string][Math]::Round([double]$ord.DeliveredWood, 2)
            $tbDelS.Text = [string][Math]::Round([double]$ord.DeliveredStone, 2)
            $tbDelG.Text = [string][Math]::Round([double]$ord.DeliveredGold, 2)
        } finally {
            $dgvBoxDetails.ResumeLayout()
        }
    }

    $refreshOrdersGrid = {
        param([string]$keepId = "")
        if (-not $keepId -and $dgvOrd.SelectedRows.Count -gt 0 -and $null -ne $dgvOrd.SelectedRows[0].Tag) {
            $keepId = [string]$dgvOrd.SelectedRows[0].Tag.Id
        }
        $stIdx = $cmbStatusFilter.SelectedIndex
        $q = $tbSearch.Text.Trim().ToLowerInvariant()

        $totCnt = $script:RssOrdersList.Count
        $actCnt = 0; $doneCnt = 0; $cancCnt = 0; $totDeliveredM = 0.0
        foreach ($o in $script:RssOrdersList) {
            if ($o.Status -eq "ACTIVE") { $actCnt++ }
            elseif ($o.Status -eq "DONE") { $doneCnt++ }
            elseif ($o.Status -eq "CANCELLED") { $cancCnt++ }
            $totDeliveredM += ([double]$o.DeliveredFood + [double]$o.DeliveredWood + [double]$o.DeliveredStone + [double]$o.DeliveredGold)
        }
        $lblKpi.Text = (U "T\u1ed5ng: ") + $totCnt + (U " \u0111\u01a1n  \u2022  \u0110ang giao: ") + $actCnt +
            (U "  \u2022  Ho\u00e0n th\u00e0nh: ") + $doneCnt + (U "  \u2022  \u0110\u00e3 h\u1ee7y: ") + $cancCnt +
            (U "  \u2022  \u0110\u00e3 chuy\u1ec3n: ") + (Format-RssMillionShort $totDeliveredM)

        $dgvOrd.SuspendLayout()
        try {
            $dgvOrd.Rows.Clear()
            $selRow = -1
            foreach ($o in $script:RssOrdersList) {
                if ($stIdx -eq 1 -and $o.Status -ne "ACTIVE")    { continue }
                if ($stIdx -eq 2 -and $o.Status -ne "PENDING")   { continue }
                if ($stIdx -eq 3 -and $o.Status -ne "DONE")      { continue }
                if ($stIdx -eq 4 -and $o.Status -ne "CANCELLED") { continue }
                if ($q) {
                    $hay = ($o.Id + " " + $o.Customer + " " + $o.Server + " " + $o.CoordX + "," + $o.CoordY + " " + $o.Note + " " + ($o.Boxes -join " ")).ToLowerInvariant()
                    if (-not $hay.Contains($q)) { continue }
                }
                $timesStr = [string]$o.CreatedAt
                if ($o.UpdatedAt -and $o.UpdatedAt -ne $o.CreatedAt) {
                    $uShort = if ($o.UpdatedAt.Length -ge 16) { $o.UpdatedAt.Substring(11) } else { $o.UpdatedAt }
                    $timesStr += (" / " + $uShort)
                }
                $locStr = $(if ($o.Server) { "#" + $o.Server } else { "--" })
                if ($o.CoordX -or $o.CoordY) { $locStr += " (" + $o.CoordX + "," + $o.CoordY + ")" }
                $ordStr = "L:" + (Format-RssMillionShort $o.TargetFood) +
                    " G:" + (Format-RssMillionShort $o.TargetWood) +
                    " D:" + (Format-RssMillionShort $o.TargetStone) +
                    " V:" + (Format-RssMillionShort $o.TargetGold)
                $delStr = "L:" + (Format-RssMillionShort $o.DeliveredFood) +
                    " G:" + (Format-RssMillionShort $o.DeliveredWood) +
                    " D:" + (Format-RssMillionShort $o.DeliveredStone) +
                    " V:" + (Format-RssMillionShort $o.DeliveredGold)
                $bxStr = if ($o.Boxes -and $o.Boxes.Count -gt 0) {
                    if ($o.Boxes.Count -le 3) { $o.Boxes -join ", " } else { ($o.Boxes[0..1] -join ", ") + " (+" + ($o.Boxes.Count - 2) + ")" }
                } else { "--" }
                $pct   = Get-RssOrderProgressPct $o
                $stLbl = Get-RssOrderStatusLabel $o.Status

                $rIdx = $dgvOrd.Rows.Add($o.Id, $timesStr, $o.Customer, $locStr, $ordStr, $delStr, "$pct%", $stLbl, $bxStr)
                $dgvOrd.Rows[$rIdx].Tag = $o
                $dgvOrd.Rows[$rIdx].Cells["Delivered"].Style.ForeColor = [System.Drawing.Color]::FromArgb(147, 197, 253)
                if ($o.Status -eq "DONE") {
                    $dgvOrd.Rows[$rIdx].Cells["Status"].Style.ForeColor = [System.Drawing.Color]::FromArgb(74, 222, 128)
                } elseif ($o.Status -eq "CANCELLED") {
                    $dgvOrd.Rows[$rIdx].Cells["Status"].Style.ForeColor = [System.Drawing.Color]::FromArgb(248, 113, 113)
                } elseif ($o.Status -eq "PENDING") {
                    $dgvOrd.Rows[$rIdx].Cells["Status"].Style.ForeColor = [System.Drawing.Color]::FromArgb(250, 204, 21)
                } else {
                    $dgvOrd.Rows[$rIdx].Cells["Status"].Style.ForeColor = [System.Drawing.Color]::FromArgb(96, 165, 250)
                }
                if ($keepId -and $o.Id -eq $keepId) { $selRow = $rIdx }
            }
            if ($dgvOrd.Rows.Count -gt 0) {
                $targetIdx = if ($selRow -ge 0) { $selRow } else { 0 }
                $dgvOrd.ClearSelection()
                $dgvOrd.Rows[$targetIdx].Selected = $true
            }
        } finally {
            $dgvOrd.ResumeLayout()
        }
        & $syncSelectedEditor
    }

    $cmbStatusFilter.Add_SelectedIndexChanged({ & $refreshOrdersGrid "" })
    $tbSearch.Add_TextChanged({ & $refreshOrdersGrid "" })
    $dgvOrd.Add_SelectionChanged({ & $syncSelectedEditor })

    $btnSaveProg.Add_Click({
        $ord = & $getSelectedOrder
        if ($null -eq $ord) { return }
        $nowStr = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
        $ord.DeliveredFood  = Parse-DecimalInputM $tbDelF.Text
        $ord.DeliveredWood  = Parse-DecimalInputM $tbDelW.Text
        $ord.DeliveredStone = Parse-DecimalInputM $tbDelS.Text
        $ord.DeliveredGold  = Parse-DecimalInputM $tbDelG.Text
        $ord.UpdatedAt      = $nowStr
        if ((Get-RssOrderProgressPct $ord) -ge 100 -and $ord.Status -eq "ACTIVE") {
            $ord.Status      = "DONE"
            $ord.CompletedAt = $nowStr
            if (Get-Command Stop-RssOrderExecution -ErrorAction SilentlyContinue) {
                [void](Stop-RssOrderExecution $ord)
            }
        }
        Save-RssOrdersToDisk
        if (Get-Command Write-AppLog -ErrorAction SilentlyContinue) {
            Write-AppLog "DON_HANG" ((U "C\u1eadp nh\u1eadt ti\u1ebfn \u0111\u1ed9 \u0111\u01a1n [") + $ord.Id + "]: " + (Get-RssOrderProgressPct $ord) + "%")
        }
        & $refreshOrdersGrid $ord.Id
    })

    $btnExecHist.Add_Click({
        $ord = & $getSelectedOrder
        if ($null -eq $ord) { return }
        if ($ord.Status -notin @("PENDING", "ACTIVE")) {
            [System.Windows.Forms.MessageBox]::Show(
                (U "Ch\u1ec9 c\u00f3 th\u1ec3 [Th\u1ef1c Hi\u1ec7n] \u0111\u01a1n \u1edf tr\u1ea1ng th\u00e1i [\u0110ang ch\u1edd] ho\u1eb7c ti\u1ebfp t\u1ee5c \u0111\u01a1n [\u0110ang giao]."),
                (U "Th\u00f4ng b\u00e1o")
            ) | Out-Null
            return
        }
        $cx = ([string]$ord.CoordX).Trim()
        $cy = ([string]$ord.CoordY).Trim()
        $totTgt = [double]$ord.TargetFood + [double]$ord.TargetWood + [double]$ord.TargetStone + [double]$ord.TargetGold
        if ((-not ($cx -match '^\d+$')) -or (-not ($cy -match '^\d+$')) -or [int]$cx -lt 0 -or [int]$cx -gt 1200 -or [int]$cy -lt 0 -or [int]$cy -gt 1200 -or (-not $ord.Boxes) -or @($ord.Boxes).Count -lt 1 -or $totTgt -le 0.001) {
            [System.Windows.Forms.MessageBox]::Show(
                (U "\u0110\u01a1n ch\u01b0a \u0111\u1ee7 T\u1ecda \u0111\u1ed9 X, Y (0..1200), Box ho\u1eb7c s\u1ed1 l\u01b0\u1ee3ng T\u00e0i nguy\u00ean. H\u00e3y b\u1ea5m [S\u1eeda \u0110\u01a1n] \u0111\u1ec3 b\u1ed5 sung!"),
                (U "Thi\u1ebfu th\u00f4ng tin \u0111\u01a1n")
            ) | Out-Null
            return
        }
        if (Get-Command Get-ActiveOrderBoxConflict -ErrorAction SilentlyContinue) {
            $conflicts = @(Get-ActiveOrderBoxConflict -BoxNames @($ord.Boxes) -ExcludeOrderId $ord.Id)
            if ($conflicts.Count -gt 0) {
                $confParts = @()
                foreach ($cf in $conflicts) {
                    $confParts += ("- " + $cf.OrderId + ": " + (@($cf.ConflictingBoxes) -join ", "))
                }
                $confAns = [System.Windows.Forms.MessageBox]::Show(
                    ((U "C\u00e1c Box sau \u0111ang ch\u1ea1y \u0111\u01a1n kh\u00e1c:`n") + ($confParts -join "`n") + (U "`n`nChuy\u1ec3n c\u00e1c Box n\u00e0y sang th\u1ef1c hi\u1ec7n \u0111\u01a1n [") + $ord.Id + "]?"),
                    (U "Xung \u0111\u1ed9t Box \u0111ang giao"),
                    [System.Windows.Forms.MessageBoxButtons]::YesNo,
                    [System.Windows.Forms.MessageBoxIcon]::Warning
                )
                if ($confAns -ne [System.Windows.Forms.DialogResult]::Yes) { return }
                if (Get-Command Resolve-ActiveOrderBoxConflicts -ErrorAction SilentlyContinue) {
                    [void](Resolve-ActiveOrderBoxConflicts -BoxNames @($ord.Boxes) -ExcludeOrderId $ord.Id -AutoConfirm)
                }
            }
        }
        if (Get-Command Start-RssOrderExecution -ErrorAction SilentlyContinue) {
            [void](Start-RssOrderExecution -Order $ord -AutoConfirm)
        } else {
            $nowStr = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
            $ord.Status = "ACTIVE"
            if (-not $ord.StartedAt) { $ord.StartedAt = $nowStr }
            $ord.UpdatedAt = $nowStr
            Save-RssOrdersToDisk
            if (Get-Command Start-SelectedBoxesStaggered -ErrorAction SilentlyContinue) {
                Start-SelectedBoxesStaggered @($ord.Boxes)
            }
        }
        Refresh-AllBoxesGrid
        & $refreshOrdersGrid $ord.Id
    })

    $btnMarkDone.Add_Click({
        $ord = & $getSelectedOrder
        if ($null -eq $ord) { return }
        $nowStr = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
        if ($ord.Status -eq "ACTIVE") {
            if (Get-Command Invoke-OrderDeliveryLogPollStep -ErrorAction SilentlyContinue) {
                [void](Invoke-OrderDeliveryLogPollStep)
            }
            if (Get-Command Stop-RssOrderExecution -ErrorAction SilentlyContinue) {
                [void](Stop-RssOrderExecution $ord)
            }
        }
        $ord.DeliveredFood  = [double]$ord.TargetFood
        $ord.DeliveredWood  = [double]$ord.TargetWood
        $ord.DeliveredStone = [double]$ord.TargetStone
        $ord.DeliveredGold  = [double]$ord.TargetGold
        $ord.Status         = "DONE"
        $ord.CompletedAt    = $nowStr
        $ord.UpdatedAt      = $nowStr
        if ($null -ne $ord.PerBoxDetails) {
            foreach ($pb in @($ord.PerBoxDetails)) {
                if ($null -ne $pb -and $pb.State -ne "REASSIGNED") {
                    $pb.State     = "DONE"
                    $pb.UpdatedAt = $nowStr
                }
            }
        }
        Save-RssOrdersToDisk
        if (Get-Command Write-AppLog -ErrorAction SilentlyContinue) {
            Write-AppLog "DON_HANG" ((U "\u0110\u00e1nh d\u1ea5u HO\u00c0N TH\u00c0NH \u0111\u01a1n [") + $ord.Id + "] - " + $ord.Customer)
        }
        & $refreshOrdersGrid $ord.Id
    })

    $btnMarkCanc.Add_Click({
        $ord = & $getSelectedOrder
        if ($null -eq $ord) { return }
        if (Get-Command Cancel-RssOrderRecord -ErrorAction SilentlyContinue) {
            [void](Cancel-RssOrderRecord $ord)
        } else {
            $nowStr = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
            $ord.Status      = "CANCELLED"
            $ord.CancelledAt = $nowStr
            $ord.UpdatedAt   = $nowStr
            Save-RssOrdersToDisk
            if (Get-Command Write-AppLog -ErrorAction SilentlyContinue) {
                Write-AppLog "DON_HANG" ((U "\u0110\u00e3 h\u1ee7y \u0111\u01a1n [") + $ord.Id + "] - " + $ord.Customer)
            }
        }
        & $refreshOrdersGrid $ord.Id
    })

    $btnOpenBoxes.Add_Click({
        $ord = & $getSelectedOrder
        if ($null -eq $ord -or (-not $ord.Boxes) -or $ord.Boxes.Count -eq 0) {
            [System.Windows.Forms.MessageBox]::Show((U "\u0110\u01a1n n\u00e0y ch\u01b0a g\u00e1n Box g\u00f3p t\u00e0i nguy\u00ean n\u00e0o!"), (U "Th\u00f4ng b\u00e1o"))
            return
        }
        if (Get-Command Start-SelectedBoxesStaggered -ErrorAction SilentlyContinue) {
            Start-SelectedBoxesStaggered @($ord.Boxes)
        } else {
            foreach ($bx in @($ord.Boxes)) { Launch-AccountBox $bx }
        }
        Refresh-AllBoxesGrid
        if (Get-Command Write-AppLog -ErrorAction SilentlyContinue) {
            Write-AppLog "DON_HANG" ((U "\u0110\u00e3 m\u1edf ") + $ord.Boxes.Count + (U " Box cho \u0111\u01a1n [") + $ord.Id + "]: " + ($ord.Boxes -join ", "))
        }
    })

    $btnNewOrd.Add_Click({
        [void](Show-CreateOrderDialog $null)
        & $refreshOrdersGrid ""
    })

    $btnEditOrd.Add_Click({
        $ord = & $getSelectedOrder
        if ($null -eq $ord) { return }
        [void](Show-CreateOrderDialog $ord)
        & $refreshOrdersGrid $ord.Id
    })

    $btnDelOrd.Add_Click({
        $ord = & $getSelectedOrder
        if ($null -eq $ord) { return }
        $ans = [System.Windows.Forms.MessageBox]::Show(
            (U "X\u00f3a v\u0129nh vi\u1ec5n \u0111\u01a1n [") + $ord.Id + "] (" + $ord.Customer + ")?",
            (U "X\u00e1c nh\u1eadn x\u00f3a \u0111\u01a1n"),
            [System.Windows.Forms.MessageBoxButtons]::YesNo,
            [System.Windows.Forms.MessageBoxIcon]::Warning
        )
        if ($ans -eq [System.Windows.Forms.DialogResult]::Yes) {
            if ($ord.Status -eq "ACTIVE" -and (Get-Command Stop-RssOrderExecution -ErrorAction SilentlyContinue)) {
                [void](Stop-RssOrderExecution $ord)
            }
            $script:RssOrdersList.Remove($ord)
            Save-RssOrdersToDisk
            & $refreshOrdersGrid ""
        }
    })

    $btnExpCsv.Add_Click({
        $sfd = New-Object System.Windows.Forms.SaveFileDialog
        $sfd.Title = U "Xu\u1ea5t L\u1ecbch S\u1eed \u0110\u01a1n Giao T\u00e0i Nguy\u00ean (CSV)"
        $sfd.Filter = "CSV Files (*.csv)|*.csv"
        $sfd.FileName = "Zigp_Orders_" + (Get-Date -Format "yyyyMMdd") + ".csv"
        if ($sfd.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
            [void](Export-RssOrdersToCsv -FilePath $sfd.FileName)
        }
    })

    $btnCloseH.Add_Click({ $dlg.Close() })

    $script:OrderHistoryRefreshing = $false
    $script:OrderHistoryRefreshCallback = {
        if ($script:OrderHistoryRefreshing) { return }
        if ($null -eq $dlg -or $dlg.IsDisposed -or (-not $dlg.Visible)) { return }
        $script:OrderHistoryRefreshing = $true
        try {
            & $refreshOrdersGrid ""
        } finally {
            $script:OrderHistoryRefreshing = $false
        }
    }

    $histLiveTimer = New-Object System.Windows.Forms.Timer
    $histLiveTimer.Interval = 2500
    $histLiveTimer.Add_Tick({
        if ($null -eq $dlg -or $dlg.IsDisposed -or (-not $dlg.Visible)) { return }
        if (Get-Command Invoke-OrderDeliveryLogPollStep -ErrorAction SilentlyContinue) {
            if (Invoke-OrderDeliveryLogPollStep) {
                if ($script:OrderHistoryRefreshCallback -is [scriptblock]) {
                    try { & $script:OrderHistoryRefreshCallback } catch {}
                }
            }
        }
    })
    $dlg.Add_Shown({
        if ($env:ZIGP_TEST_MODE -ne "1") {
            $histLiveTimer.Start()
        }
    })
    $dlg.Add_FormClosed({
        try { $histLiveTimer.Stop(); $histLiveTimer.Dispose() } catch {}
        $script:OrderHistoryRefreshCallback = $null
    })

    & $refreshOrdersGrid ""
    try {
        [void]$dlg.ShowDialog($form)
    } finally {
        try { $histLiveTimer.Stop(); $histLiveTimer.Dispose() } catch {}
        $script:OrderHistoryRefreshCallback = $null
    }
}
