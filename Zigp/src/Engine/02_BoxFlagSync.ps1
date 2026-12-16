# ==============================================================================
# ENGINE 02: BOX FEATURE IPC FLAG & CONFIG FILE SYNCHRONIZER
# ==============================================================================
if (-not ("RoKFlagSyncNative" -as [type])) {
    $flagSyncCs = @"
using System;
using System.Collections;
using System.Collections.Generic;
using System.IO;
using System.Text;
using System.Threading;

public static class RoKFlagSyncNative {
    private static readonly UTF8Encoding Utf8NoBom = new UTF8Encoding(false);

    public sealed class BoxFlagPlan {
        public string BoxName;
        public string SaveDir;
        public bool IsPureManual;
        public string[] WriteRelPaths;
        public string[] WriteAsciiContents;
        public byte[][] WriteBinaryContents;
        public string[] WriteBinRelPaths;
        public string[] DeleteRelPaths;
        public int FogStayMode; // 0 = none, 1 = enable StayAfterBattleSave*, -1 = disable StayAfterBattleSave*
        public byte[] FogStayBytes;
        public bool WantScoutQueue;
    }

    public static bool WriteAsciiIfChanged(string path, string content) {
        if (string.IsNullOrEmpty(path)) return false;
        string val = content ?? "";
        try {
            if (File.Exists(path)) {
                string cur = File.ReadAllText(path, Encoding.ASCII);
                if (string.Equals(cur, val, StringComparison.Ordinal)) return false;
            }
            File.WriteAllText(path, val, Encoding.ASCII);
            return true;
        } catch {
            return false;
        }
    }

    public static bool WriteUtf8NoBomIfChanged(string path, string content) {
        if (string.IsNullOrEmpty(path)) return false;
        string val = content ?? "";
        try {
            if (File.Exists(path)) {
                string cur = File.ReadAllText(path, Encoding.UTF8);
                if (string.Equals(cur, val, StringComparison.Ordinal)) return false;
            }
            File.WriteAllText(path, val, Utf8NoBom);
            return true;
        } catch {
            return false;
        }
    }

    public static bool WriteBytesIfChanged(string path, byte[] data) {
        if (string.IsNullOrEmpty(path) || data == null) return false;
        try {
            if (File.Exists(path)) {
                var fi = new FileInfo(path);
                if (fi.Length == data.LongLength) {
                    byte[] cur = File.ReadAllBytes(path);
                    if (cur.Length == data.Length) {
                        bool same = true;
                        for (int i = 0; i < data.Length; i++) {
                            if (cur[i] != data[i]) { same = false; break; }
                        }
                        if (same) return false;
                    }
                }
            }
            File.WriteAllBytes(path, data);
            return true;
        } catch {
            return false;
        }
    }

    public static bool DeleteIfExists(string path) {
        if (string.IsNullOrEmpty(path)) return false;
        try {
            if (!File.Exists(path)) return false;
            File.Delete(path);
            return true;
        } catch {
            return false;
        }
    }

    public static int ApplyBoxFlagPlans(BoxFlagPlan[] plans, CancellationToken ct) {
        if (plans == null || plans.Length == 0) return 0;
        int touched = 0;
        for (int i = 0; i < plans.Length; i++) {
            if (ct.IsCancellationRequested) break;
            var p = plans[i];
            if (p == null || string.IsNullOrEmpty(p.SaveDir) || !Directory.Exists(p.SaveDir)) continue;
            if (p.WriteRelPaths != null && p.WriteAsciiContents != null) {
                int wLen = Math.Min(p.WriteRelPaths.Length, p.WriteAsciiContents.Length);
                for (int w = 0; w < wLen; w++) {
                    if (!string.IsNullOrEmpty(p.WriteRelPaths[w])) {
                        WriteAsciiIfChanged(Path.Combine(p.SaveDir, p.WriteRelPaths[w]), p.WriteAsciiContents[w]);
                    }
                }
            }
            if (p.WriteBinRelPaths != null && p.WriteBinaryContents != null) {
                int bLen = Math.Min(p.WriteBinRelPaths.Length, p.WriteBinaryContents.Length);
                for (int b = 0; b < bLen; b++) {
                    if (!string.IsNullOrEmpty(p.WriteBinRelPaths[b]) && p.WriteBinaryContents[b] != null) {
                        WriteBytesIfChanged(Path.Combine(p.SaveDir, p.WriteBinRelPaths[b]), p.WriteBinaryContents[b]);
                    }
                }
            }
            if (p.DeleteRelPaths != null) {
                for (int d = 0; d < p.DeleteRelPaths.Length; d++) {
                    if (!string.IsNullOrEmpty(p.DeleteRelPaths[d])) {
                        DeleteIfExists(Path.Combine(p.SaveDir, p.DeleteRelPaths[d]));
                    }
                }
            }
            if (p.FogStayMode != 0 && p.FogStayBytes != null) {
                try {
                    if (p.FogStayMode > 0) {
                        var roleIds = new HashSet<string>(StringComparer.Ordinal);
                        foreach (string fp in Directory.GetFiles(p.SaveDir)) {
                            string fn = Path.GetFileName(fp);
                            var m = System.Text.RegularExpressions.Regex.Match(fn, @"^(?:StayAfterBattleSave|mycitylvrecord|D_Info_|GameSetting_player_|Persistent\.DirectOwnHero_)([1-9]\d+)$");
                            if (m.Success) roleIds.Add(m.Groups[1].Value);
                            else {
                                var m2 = System.Text.RegularExpressions.Regex.Match(fn, @"^ScoutFind_([1-9]\d+)_");
                                if (m2.Success) roleIds.Add(m2.Groups[1].Value);
                            }
                        }
                        foreach (string rId in roleIds) {
                            WriteBytesIfChanged(Path.Combine(p.SaveDir, "StayAfterBattleSave" + rId), p.FogStayBytes);
                        }
                    } else {
                        foreach (string fp in Directory.GetFiles(p.SaveDir, "StayAfterBattleSave*")) {
                            WriteBytesIfChanged(fp, p.FogStayBytes);
                        }
                    }
                } catch {}
            }
            touched++;
        }
        return touched;
    }

    private static Type FindRoKWin32Type() {
        foreach (var asm in AppDomain.CurrentDomain.GetAssemblies()) {
            try {
                var t = asm.GetType("RoKWin32", false);
                if (t != null) return t;
            } catch {}
        }
        return null;
    }

    private static void ResolveDeferredWin32Bytes(BoxFlagPlan p) {
        if (p == null) return;
        Type w32 = null;
        if (p.WantScoutQueue) {
            w32 = FindRoKWin32Type();
            if (w32 != null) {
                try {
                    var mi = w32.GetMethod("BuildScoutQueueManagementBytes", System.Reflection.BindingFlags.Public | System.Reflection.BindingFlags.Static);
                    if (mi != null) {
                        byte[] qBytes = mi.Invoke(null, null) as byte[];
                        if (qBytes != null) {
                            var rels = p.WriteBinRelPaths != null ? new List<string>(p.WriteBinRelPaths) : new List<string>();
                            var bins = p.WriteBinaryContents != null ? new List<byte[]>(p.WriteBinaryContents) : new List<byte[]>();
                            rels.Add("QueueManagement");
                            bins.Add(qBytes);
                            p.WriteBinRelPaths = rels.ToArray();
                            p.WriteBinaryContents = bins.ToArray();
                        }
                    }
                } catch {}
            }
            p.WantScoutQueue = false;
        }
        if (p.FogStayMode != 0 && p.FogStayBytes == null) {
            if (w32 == null) w32 = FindRoKWin32Type();
            if (w32 != null) {
                try {
                    var mi = w32.GetMethod("BuildStayAfterBattleSaveBytes", System.Reflection.BindingFlags.Public | System.Reflection.BindingFlags.Static);
                    if (mi != null) {
                        p.FogStayBytes = mi.Invoke(null, new object[] { true, p.FogStayMode > 0 }) as byte[];
                    }
                } catch {}
            }
        }
    }

    public static Func<CancellationToken, object> CreateApplyPlansWork(BoxFlagPlan[] plans) {
        return ct => (object)ApplyBoxFlagPlans(plans, ct);
    }

    public static Func<CancellationToken, object> CreateApplyPlansWork(BoxFlagPlan[] plans, string callbackId) {
        return delegate(CancellationToken ct) {
            int touched = ApplyBoxFlagPlans(plans, ct);
            var ht = new Hashtable(StringComparer.OrdinalIgnoreCase);
            ht["CallbackId"] = callbackId ?? "";
            ht["Touched"] = touched;
            return (object)ht;
        };
    }

    public static Func<CancellationToken, object> CreateApplyTemplatePlansWork(
        BoxFlagPlan normalTpl,
        BoxFlagPlan manualTpl,
        string[] explicitBoxNames,
        string accountsRoot,
        string[] manualBoxNames,
        string callbackId) {
        return delegate(CancellationToken ct) {
            ResolveDeferredWin32Bytes(normalTpl);
            ResolveDeferredWin32Bytes(manualTpl);
            var manSet = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            if (manualBoxNames != null) {
                foreach (string mb in manualBoxNames) {
                    if (!string.IsNullOrEmpty(mb)) manSet.Add(mb);
                }
            }
            var boxList = new List<string>();
            var allPeerSet = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            var allPeerList = new List<string>();
            if (!string.IsNullOrEmpty(accountsRoot) && Directory.Exists(accountsRoot)) {
                try {
                    foreach (string dir in Directory.GetDirectories(accountsRoot)) {
                        string nm = Path.GetFileName(dir);
                        if (!string.IsNullOrEmpty(nm) && allPeerSet.Add(nm)) allPeerList.Add(nm);
                    }
                } catch {}
            }
            if (explicitBoxNames != null && explicitBoxNames.Length > 0) {
                foreach (string eb in explicitBoxNames) {
                    if (!string.IsNullOrEmpty(eb)) {
                        boxList.Add(eb);
                        if (allPeerSet.Add(eb)) allPeerList.Add(eb);
                    }
                }
            } else {
                boxList.AddRange(allPeerList);
            }
            Comparison<string> boxSort = delegate(string a, string b) {
                int na = 999999, nb = 999999;
                var ma = System.Text.RegularExpressions.Regex.Match(a ?? "", @"(\d+)$");
                var mb = System.Text.RegularExpressions.Regex.Match(b ?? "", @"(\d+)$");
                if (ma.Success) int.TryParse(ma.Groups[1].Value, out na);
                if (mb.Success) int.TryParse(mb.Groups[1].Value, out nb);
                int cmp = na.CompareTo(nb);
                return cmp != 0 ? cmp : StringComparer.OrdinalIgnoreCase.Compare(a, b);
            };
            allPeerList.Sort(boxSort);
            boxList.Sort(boxSort);
            var globalIdxByBox = new Dictionary<string, int>(StringComparer.OrdinalIgnoreCase);
            for (int gi = 0; gi < allPeerList.Count; gi++) {
                globalIdxByBox[allPeerList[gi]] = gi;
            }
            var plans = new BoxFlagPlan[boxList.Count];
            for (int i = 0; i < boxList.Count; i++) {
                string bn = boxList[i];
                bool isMan = manSet.Contains(bn);
                BoxFlagPlan src = (isMan && manualTpl != null) ? manualTpl : normalTpl;
                if (src == null) continue;
                var bp = new BoxFlagPlan();
                bp.BoxName = bn;
                bp.SaveDir = Path.Combine(Path.Combine(accountsRoot ?? "", bn), "save");
                bp.IsPureManual = isMan;
                bp.WriteRelPaths = src.WriteRelPaths;
                string[] wContents = src.WriteAsciiContents;
                if (src.WriteRelPaths != null && wContents != null) {
                    for (int w = 0; w < src.WriteRelPaths.Length && w < wContents.Length; w++) {
                        if (string.Equals(src.WriteRelPaths[w], "autofarm_cfg.txt", StringComparison.OrdinalIgnoreCase) && wContents[w] != null) {
                            string[] cloned = (string[])wContents.Clone();
                            var peers = new List<string>(allPeerList.Count);
                            for (int pi = 0; pi < allPeerList.Count; pi++) {
                                if (!string.Equals(allPeerList[pi], bn, StringComparison.OrdinalIgnoreCase)) peers.Add(allPeerList[pi]);
                            }
                            int gIdx = globalIdxByBox.ContainsKey(bn) ? globalIdxByBox[bn] : i;
                            string accDirFwd = ((accountsRoot ?? "").Replace('\\', '/').TrimEnd('/')) + "/";
                            string body = cloned[w];
                            body = System.Text.RegularExpressions.Regex.Replace(body, @"(?m)^MY_BOX=.*$", "MY_BOX=" + bn);
                            body = System.Text.RegularExpressions.Regex.Replace(body, @"(?m)^BOX_INDEX=.*$", "BOX_INDEX=" + gIdx);
                            body = System.Text.RegularExpressions.Regex.Replace(body, @"(?m)^BOX_COUNT=.*$", "BOX_COUNT=" + Math.Max(1, allPeerList.Count));
                            body = System.Text.RegularExpressions.Regex.Replace(body, @"(?m)^FARM_STAGGER_MS=.*$", "FARM_STAGGER_MS=" + (gIdx * 1500));
                            body = System.Text.RegularExpressions.Regex.Replace(body, @"(?m)^PEER_BOXES=.*$", "PEER_BOXES=" + string.Join(",", peers.ToArray()));
                            body = System.Text.RegularExpressions.Regex.Replace(body, @"(?m)^ACCOUNTS_DIR=.*$", "ACCOUNTS_DIR=" + accDirFwd);
                            cloned[w] = body;
                            wContents = cloned;
                            break;
                        }
                    }
                }
                bp.WriteAsciiContents = wContents;
                bp.WriteBinRelPaths = src.WriteBinRelPaths;
                bp.WriteBinaryContents = src.WriteBinaryContents;
                bp.DeleteRelPaths = src.DeleteRelPaths;
                bp.FogStayMode = src.FogStayMode;
                bp.FogStayBytes = src.FogStayBytes;
                plans[i] = bp;
            }
            int touched = ApplyBoxFlagPlans(plans, ct);
            var ht = new Hashtable(StringComparer.OrdinalIgnoreCase);
            ht["CallbackId"] = callbackId ?? "";
            ht["Touched"] = touched;
            return (object)ht;
        };
    }
}
"@
    Add-Type -TypeDefinition $flagSyncCs -Language CSharp -IgnoreWarnings -ErrorAction Stop
}

function Set-AsciiFileIfChanged([string]$filePath, [string]$content = "1") {
    [void][RoKFlagSyncNative]::WriteAsciiIfChanged($filePath, $content)
}

function Set-Utf8NoBomFileIfChanged([string]$filePath, [string]$content) {
    [void][RoKFlagSyncNative]::WriteUtf8NoBomIfChanged($filePath, $content)
}

function Set-BinaryFileIfChanged([string]$filePath, [byte[]]$bytes) {
    [void][RoKFlagSyncNative]::WriteBytesIfChanged($filePath, $bytes)
}

function Remove-FlagFileIfExists([string]$filePath) {
    [void][RoKFlagSyncNative]::DeleteIfExists($filePath)
}

function Get-AllAccountBoxNamesFast {
    if (-not $AccountsRoot -or (-not [System.IO.Directory]::Exists($AccountsRoot))) { return @() }
    $dirs = [System.IO.Directory]::GetDirectories($AccountsRoot)
    if (-not $dirs -or $dirs.Length -eq 0) { return @() }
    $out = New-Object string[] $dirs.Length
    for ($i = 0; $i -lt $dirs.Length; $i++) {
        $out[$i] = [System.IO.Path]::GetFileName($dirs[$i])
    }
    return $out
}

$script:AutoFogAppliedBoxes       = [hashtable]::Synchronized(@{})
$script:AutoFogDisabledBoxes      = [hashtable]::Synchronized(@{})
$script:AutoFarmAppliedBoxes      = [hashtable]::Synchronized(@{})
$script:AutoHarvestAppliedBoxes   = [hashtable]::Synchronized(@{})
$script:AutoTrainAppliedBoxes     = [hashtable]::Synchronized(@{})
$script:AutoCaveAppliedBoxes      = [hashtable]::Synchronized(@{})
$script:AutoBuildAppliedBoxes     = [hashtable]::Synchronized(@{})
$script:AutoGiftAppliedBoxes      = [hashtable]::Synchronized(@{})
$script:AutoResearchAppliedBoxes  = [hashtable]::Synchronized(@{})
$script:AutoCommanderAppliedBoxes = [hashtable]::Synchronized(@{})
$script:AutoRiftAppliedBoxes      = [hashtable]::Synchronized(@{})
$script:AutoAllianceAppliedBoxes  = [hashtable]::Synchronized(@{})
$script:AutoAllianceBuildAppliedBoxes = [hashtable]::Synchronized(@{})
$script:AutoClanAppliedBoxes      = [hashtable]::Synchronized(@{})
$script:AutoMarketAppliedBoxes    = [hashtable]::Synchronized(@{})
$script:AutoBarbAppliedBoxes      = [hashtable]::Synchronized(@{})
$script:AutoTutAppliedBoxes       = [hashtable]::Synchronized(@{})
$script:PureManualBoxes = [hashtable]::Synchronized((New-Object System.Collections.Hashtable ([System.StringComparer]::OrdinalIgnoreCase)))

function Test-IsBoxPureManualMode([string]$accName) {
    if (-not $accName) { return $false }
    if (-not $script:PureManualBoxes -or (-not $script:PureManualBoxes.ContainsKey($accName))) { return $false }
    $entry = $script:PureManualBoxes[$accName]
    return [bool]($null -ne $entry -and $entry.Enabled)
}

function Test-IsBoxPureLoginOnlyMode([string]$accName) {
    if (-not $accName) { return $false }
    if (-not $script:PureManualBoxes -or (-not $script:PureManualBoxes.ContainsKey($accName))) { return $false }
    $entry = $script:PureManualBoxes[$accName]
    return [bool]($null -ne $entry -and $entry.Enabled -and $entry.LoginOnly)
}

function Set-BoxPureLoginOnlyFlag([string]$accName, [bool]$loginOnly) {
    if (-not $accName) { return }
    if ($script:PureManualBoxes -and $script:PureManualBoxes.ContainsKey($accName)) {
        $entry = $script:PureManualBoxes[$accName]
        if ($null -ne $entry) {
            $entry.LoginOnly = [bool]$loginOnly
        }
    }
}

function Reset-BoxPureManualSeenState([string]$accName) {
    if (-not $accName) { return }
    if ($script:PureManualBoxes -and $script:PureManualBoxes.ContainsKey($accName)) {
        $entry = $script:PureManualBoxes[$accName]
        if ($null -ne $entry) {
            $entry.SeenRunning = $false
            $entry.MissCount   = 0
            $entry.SetUtc      = [DateTime]::UtcNow
        }
    }
}

function Clear-BoxPureManualMode([string]$accName) {
    if (-not $accName) { return }
    if ($script:PureManualBoxes -and $script:PureManualBoxes.ContainsKey($accName)) {
        [void]$script:PureManualBoxes.Remove($accName)
    }
}

function Clear-AllBoxesPureManualMode {
    if ($script:PureManualBoxes) {
        $script:PureManualBoxes.Clear()
    }
}

function Disable-BoxDirectAutoTutorialSave([string]$accName) {
    if (-not $accName) { return }
    if ($script:AutoTutAppliedBoxes) { [void]$script:AutoTutAppliedBoxes.Remove($accName) }
    if ($script:AutoTutSyncedByBox)  { [void]$script:AutoTutSyncedByBox.Remove($accName) }
    $saveDir = Join-Path $AccountsRoot "$accName\save"
    if (-not (Test-Path $saveDir)) { return }
    $fp = Join-Path $saveDir "autotut.on"
    try {
        if (Test-Path $fp) {
            Remove-Item -LiteralPath $fp -Force -ErrorAction SilentlyContinue
        }
    } catch {}
}

function Disable-BoxAllPureManualAutomationFlags([string]$accName) {
    if (-not $accName) { return }
    Disable-BoxDirectAutoTutorialSave $accName
    Disable-BoxDirectAutoBuildSave $accName
    Disable-BoxDirectAutoResearchSave $accName
    Disable-BoxDirectAutoCommanderSave $accName
    Disable-BoxDirectAutoRiftSave $accName
    Disable-BoxDirectAutoGiftSave $accName
    Disable-BoxDirectAutoAllianceSave $accName
    Disable-BoxDirectAutoAllianceBuildSave $accName
    Disable-BoxDirectAutoClanSave $accName
    Disable-BoxDirectAutoCaveSave $accName
    Disable-BoxDirectAutoFogSave $accName
    Disable-BoxDirectAutoFarmSave $accName
    Disable-BoxDirectAutoBarbSave $accName
    Disable-BoxDirectAutoHarvestSave $accName
    Disable-BoxDirectAutoTrainSave $accName
    Disable-BoxDirectAutoMarketSave $accName
    Disable-BoxDirectAutoEventSave $accName
    Disable-BoxDirectAutoUseSave $accName
    Disable-BoxDirectAutoRotateSave $accName
    $saveDir = Join-Path $AccountsRoot "$accName\save"
    if (Test-Path $saveDir) {
        foreach ($fn in @("autotut.on", "autoserver.cfg", "autociv.cfg")) {
            $fp = Join-Path $saveDir $fn
            try {
                if (Test-Path $fp) {
                    Remove-Item -LiteralPath $fp -Force -ErrorAction SilentlyContinue
                }
            } catch {}
        }
    }
}

function Set-BoxPureManualMode([string]$accName, [bool]$enabled = $true, [bool]$loginOnly = $false) {
    if (-not $accName) { return }
    if ($enabled) {
        if ($script:PureManualBoxes.ContainsKey($accName) -and $null -ne $script:PureManualBoxes[$accName]) {
            $entry = $script:PureManualBoxes[$accName]
            $entry.Enabled   = $true
            $entry.LoginOnly = [bool]$loginOnly
        } else {
            $script:PureManualBoxes[$accName] = @{
                Enabled     = $true
                LoginOnly   = [bool]$loginOnly
                SetUtc      = [DateTime]::UtcNow
                SeenRunning = $false
                MissCount   = 0
                Launching   = $false
            }
        }
        Disable-BoxAllPureManualAutomationFlags $accName
    } else {
        Clear-BoxPureManualMode $accName
    }
}

function Update-PureManualBoxProcessStates([hashtable]$runningMap, [string]$launchingBox = "", [string]$reloadingBox = "") {
    if (-not $script:PureManualBoxes -or $script:PureManualBoxes.Count -eq 0) { return }
    $keys = @($script:PureManualBoxes.Keys)
    foreach ($acc in $keys) {
        $entry = $script:PureManualBoxes[$acc]
        if ($null -eq $entry) { continue }
        if ($runningMap -and $runningMap.ContainsKey($acc)) {
            $entry.SeenRunning = $true
            $entry.MissCount   = 0
        } elseif ($entry.SeenRunning -eq $true -and $acc -ne $launchingBox -and $acc -ne $reloadingBox) {
            $entry.MissCount = [int]$entry.MissCount + 1
            if ($entry.MissCount -ge 3) {
                Clear-BoxPureManualMode $acc
            }
        }
    }
}

function Enable-BoxDirectAutoTutorialSave([string]$accName) {
    if (-not $accName) { return $false }
    if (Test-IsBoxPureManualMode $accName) {
        Disable-BoxDirectAutoTutorialSave $accName
        return $false
    }
    $accDir  = Join-Path $AccountsRoot $accName
    if (-not (Test-Path $accDir)) { return $false }
    $saveDir = Join-Path $accDir "save"
    try {
        if (-not (Test-Path $saveDir)) {
            New-Item -ItemType Directory -Path $saveDir -Force | Out-Null
        }
        $flagFile = Join-Path $saveDir "autotut.on"
        if ($script:AutoTutAppliedBoxes[$accName] -eq $true -and [System.IO.File]::Exists($flagFile)) {
            return $true
        }
        Set-AsciiFileIfChanged $flagFile "1"
        $script:AutoTutAppliedBoxes[$accName] = $true
        return $true
    } catch {
        return $false
    }
}

function Enable-AllBoxesAutoTutorial {
    $gameDirsToFlag = @($Global:IntlGameDir, $Global:VnGameDir, $BaseGameDir) | Where-Object { $_ } | Select-Object -Unique
    foreach ($gd in $gameDirsToFlag) {
        if ([System.IO.Directory]::Exists($gd)) {
            $baseSave = Join-Path $gd "save"
            if ([System.IO.Directory]::Exists($baseSave)) {
                Set-AsciiFileIfChanged (Join-Path $baseSave "autotut.on") "1"
            }
        }
    }
    foreach ($bn in (Get-AllAccountBoxNamesFast)) {
        if (Test-IsBoxPureManualMode $bn) {
            Disable-BoxDirectAutoTutorialSave $bn
        } else {
            [void](Enable-BoxDirectAutoTutorialSave $bn)
        }
    }
}

function Enable-BoxDirectAutoBuildSave([string]$accName) {
    if (Test-IsBoxPureManualMode $accName) {
        Disable-BoxDirectAutoBuildSave $accName
        return $false
    }
    $saveDir = Join-Path $AccountsRoot "$accName\save"
    if (-not (Test-Path $saveDir)) { return $false }
    try {
        [void](Enable-BoxDirectAutoTutorialSave $accName)
        if (Get-Command Sync-BuildTargetsFromEnabledAndLevels -ErrorAction SilentlyContinue) {
            Sync-BuildTargetsFromEnabledAndLevels
        }
        $autoFull   = if ($script:BuildConfig -and $null -ne $script:BuildConfig.AutoFullNew)         { [bool]$script:BuildConfig.AutoFullNew }         else { $true }
        $allowPre   = if ($script:BuildConfig -and $null -ne $script:BuildConfig.AutoPreUpgrade)      { [bool]$script:BuildConfig.AutoPreUpgrade }      else { $true }
        $allowNew   = if ($script:BuildConfig -and $null -ne $script:BuildConfig.AutoBuildNewPre)     { [bool]$script:BuildConfig.AutoBuildNewPre }     else { $true }
        $allowHelp  = if ($script:BuildConfig -and $null -ne $script:BuildConfig.AutoHelpAndUnveil)   { [bool]$script:BuildConfig.AutoHelpAndUnveil }   else { $true }
        $autoLayout = if ($script:BuildConfig -and $null -ne $script:BuildConfig.AutoLayout)          { [bool]$script:BuildConfig.AutoLayout }          else { $true }
        $hireB2Gem  = if ($script:BuildConfig -and $null -ne $script:BuildConfig.AutoHireBuilder2Gem) { [bool]$script:BuildConfig.AutoHireBuilder2Gem } else { $true }
        $autoSpd    = if ($script:BuildConfig -and $null -ne $script:BuildConfig.AutoSpeedup)         { [bool]$script:BuildConfig.AutoSpeedup }         else { $false }
        $spdUniv    = if ($script:BuildConfig -and $null -ne $script:BuildConfig.SpeedupUniversal)    { [bool]$script:BuildConfig.SpeedupUniversal }    else { $false }
        $autoRss    = if ($script:BuildConfig -and $null -ne $script:BuildConfig.AutoUseRss)          { [bool]$script:BuildConfig.AutoUseRss }          else { $true }
        $sideEn     = if ($script:BuildConfig -and $null -ne $script:BuildConfig.EnableSideBuildings) { [bool]$script:BuildConfig.EnableSideBuildings } else { $true }
        $helpGate   = if ($script:BuildConfig -and $null -ne $script:BuildConfig.SpeedupHelpGate)     { [bool]$script:BuildConfig.SpeedupHelpGate }     else { $true }
        $helpPct    = if ($script:BuildConfig -and $null -ne $script:BuildConfig.SpeedupHelpPct)      { [int]$script:BuildConfig.SpeedupHelpPct }      else { 100 }
        if (-not $helpGate) { $helpPct = 0 }
        $chThresOn  = if ($script:BuildConfig -and $null -ne $script:BuildConfig.SpeedupChThresholdEnabled) { [bool]$script:BuildConfig.SpeedupChThresholdEnabled } else { $false }
        $chThresLv  = if ($chThresOn -and $script:BuildConfig -and $null -ne $script:BuildConfig.SpeedupChLevel)   { [int]$script:BuildConfig.SpeedupChLevel }   else { 0 }
        $chItemSec  = if ($chThresOn -and $script:BuildConfig -and $null -ne $script:BuildConfig.SpeedupChItemSec) { [int]$script:BuildConfig.SpeedupChItemSec } else { 0 }

        $cfgLines = New-Object System.Collections.Generic.List[string]
        $cfgLines.Add("FULL="         + ($(if ($autoFull)   { "1" } else { "0" })))
        $cfgLines.Add("PRE="          + ($(if ($allowPre)   { "1" } else { "0" })))
        $cfgLines.Add("NEW="          + ($(if ($allowNew)   { "1" } else { "0" })))
        $cfgLines.Add("HELP="         + ($(if ($allowHelp)  { "1" } else { "0" })))
        $cfgLines.Add("LAYOUT="       + ($(if ($autoLayout) { "1" } else { "0" })))
        $cfgLines.Add("HIRE_B2_GEM="  + ($(if ($hireB2Gem)  { "1" } else { "0" })))
        $cfgLines.Add("AUTO_RSS="     + ($(if ($autoRss)    { "1" } else { "0" })))
        $cfgLines.Add("SPD="          + ($(if ($autoSpd)    { "1" } else { "0" })))
        $cfgLines.Add("SPD_UNIV="     + ($(if ($spdUniv)    { "1" } else { "0" })))
        $cfgLines.Add("SPD_HELP_PCT=" + $helpPct)
        $cfgLines.Add("SPD_CH_LV="    + $chThresLv)
        $cfgLines.Add("SPD_CH_SEC="   + $chItemSec)

        if ($script:BuildingCatalog -and $script:BuildConfig -and $script:BuildConfig.Targets) {
            foreach ($b in $script:BuildingCatalog) {
                $k = [string]$b.Key
                if ((-not $sideEn) -and ($k -ne "TownCenter")) { continue }
                $v = 0
                if ($script:BuildConfig.Targets.ContainsKey($k)) {
                    $v = [int]$script:BuildConfig.Targets[$k]
                }
                if ($v -gt 0) {
                    if ($v -gt [int]$b.MaxLv) { $v = [int]$b.MaxLv }
                    $cfgLines.Add("$k=$v")
                }
            }
        } else {
            $cfgLines.Add("TownCenter=25")
        }

        $cfgBody  = ($cfgLines -join "`n") + "`n"
        $flagFile = Join-Path $saveDir "autobuild.on"
        $cfgFile  = Join-Path $saveDir "autobuild_cfg.txt"
        if ($script:AutoBuildAppliedBoxes[$accName] -eq $cfgBody -and [System.IO.File]::Exists($flagFile) -and [System.IO.File]::Exists($cfgFile)) {
            return $true
        }

        Set-AsciiFileIfChanged $cfgFile $cfgBody
        Set-AsciiFileIfChanged $flagFile "1"

        $script:AutoBuildAppliedBoxes[$accName] = $cfgBody
        return $true
    } catch {
        return $false
    }
}

function Disable-BoxDirectAutoBuildSave([string]$accName) {
    $saveDir = Join-Path $AccountsRoot "$accName\save"
    if (-not [System.IO.Directory]::Exists($saveDir)) { return }
    [void]$script:AutoBuildAppliedBoxes.Remove($accName)
    $names = @("autobuild.on", "autobuild_pre.on", "autobuild_new.on", "autobuild_help.on", "autospeedup.on", "autospeedup_cfg.txt")
    for ($lv = 2; $lv -le 25; $lv++) { $names += ("autobuild_lv" + $lv + ".on") }
    foreach ($fn in $names) {
        Remove-FlagFileIfExists (Join-Path $saveDir $fn)
    }
}

function Disable-AllBoxesAutoBuild {
    foreach ($bn in (Get-AllAccountBoxNamesFast)) {
        Disable-BoxDirectAutoBuildSave $bn
    }
}

function Enable-BoxDirectAutoResearchSave([string]$accName) {
    if (Test-IsBoxPureManualMode $accName) {
        Disable-BoxDirectAutoResearchSave $accName
        return $false
    }
    $saveDir = Join-Path $AccountsRoot "$accName\save"
    if (-not (Test-Path $saveDir)) { return $false }
    try {
        [void](Enable-BoxDirectAutoTutorialSave $accName)
        $autoPre  = if ($script:ResearchConfig -and $null -ne $script:ResearchConfig.AutoPreTech)      { [bool]$script:ResearchConfig.AutoPreTech }      else { $true }
        $skipBlk  = if ($script:ResearchConfig -and $null -ne $script:ResearchConfig.SkipBlocked)      { [bool]$script:ResearchConfig.SkipBlocked }      else { $true }
        $autoHelp = if ($script:ResearchConfig -and $null -ne $script:ResearchConfig.AutoHelp)         { [bool]$script:ResearchConfig.AutoHelp }         else { $true }
        $autoSpd  = if ($script:ResearchConfig -and $null -ne $script:ResearchConfig.AutoSpeedup)      { [bool]$script:ResearchConfig.AutoSpeedup }      else { $false }
        $spdUniv  = if ($script:ResearchConfig -and $null -ne $script:ResearchConfig.SpeedupUniversal) { [bool]$script:ResearchConfig.SpeedupUniversal } else { $false }

        $planPairs = New-Object System.Collections.Generic.List[string]
        if ($script:ResearchConfig -and $script:ResearchConfig.Schedule) {
            foreach ($step in @($script:ResearchConfig.Schedule)) {
                if ($null -eq $step) { continue }
                $tt = 0; $tl = 0
                try { $tt = [int]$step.Type }     catch { $tt = 0 }
                try { $tl = [int]$step.TargetLv } catch { $tl = 0 }
                if ($tt -gt 0 -and $tl -gt 0) {
                    $planPairs.Add("${tt}:${tl}")
                }
            }
        }

        $cfgLines = New-Object System.Collections.Generic.List[string]
        $cfgLines.Add("PRE="      + ($(if ($autoPre)  { "1" } else { "0" })))
        $cfgLines.Add("SKIP="     + ($(if ($skipBlk)  { "1" } else { "0" })))
        $cfgLines.Add("HELP="     + ($(if ($autoHelp) { "1" } else { "0" })))
        $cfgLines.Add("SPD="      + ($(if ($autoSpd)  { "1" } else { "0" })))
        $cfgLines.Add("SPD_UNIV=" + ($(if ($spdUniv)  { "1" } else { "0" })))
        $cfgLines.Add("PLAN=" + ($planPairs -join ","))

        $cfgBody  = ($cfgLines -join "`n") + "`n"
        $flagFile = Join-Path $saveDir "autoresearch.on"
        $cfgFile  = Join-Path $saveDir "autoresearch_cfg.txt"
        $hasPlan  = ($planPairs.Count -gt 0)

        if ($script:AutoResearchAppliedBoxes[$accName] -eq $cfgBody -and ([System.IO.File]::Exists($flagFile) -eq $hasPlan) -and [System.IO.File]::Exists($cfgFile)) {
            return $true
        }

        Set-AsciiFileIfChanged $cfgFile $cfgBody
        if ($hasPlan) {
            Set-AsciiFileIfChanged $flagFile "1"
        } else {
            Remove-FlagFileIfExists $flagFile
        }

        $script:AutoResearchAppliedBoxes[$accName] = $cfgBody
        return $true
    } catch {
        return $false
    }
}

function Disable-BoxDirectAutoResearchSave([string]$accName) {
    $saveDir = Join-Path $AccountsRoot "$accName\save"
    if (-not [System.IO.Directory]::Exists($saveDir)) { return }
    [void]$script:AutoResearchAppliedBoxes.Remove($accName)
    Remove-FlagFileIfExists (Join-Path $saveDir "autoresearch.on")
}

function Disable-AllBoxesAutoResearch {
    foreach ($bn in (Get-AllAccountBoxNamesFast)) {
        Disable-BoxDirectAutoResearchSave $bn
    }
}

function Enable-BoxDirectAutoCommanderSave([string]$accName, $preloadedMeta = $null) {
    if (Test-IsBoxPureManualMode $accName) {
        Disable-BoxDirectAutoCommanderSave $accName
        return $false
    }
    $saveDir = Join-Path $AccountsRoot "$accName\save"
    if (-not [System.IO.Directory]::Exists($saveDir)) { return $false }
    try {
        [void](Enable-BoxDirectAutoTutorialSave $accName)
        $cfg = $script:CommanderConfig
        $freeRec = if ($cfg -and $null -ne $cfg.FreeRecruit) { [bool]$cfg.FreeRecruit } else { $true }
        $autoCmp = if ($cfg -and $null -ne $cfg.AutoCompose) { [bool]$cfg.AutoCompose } else { $false }
        $defEn   = if ($cfg -and $null -ne $cfg.DefaultEnabled) { [bool]$cfg.DefaultEnabled } else { $false }
        $defLv   = if ($cfg -and $cfg.DefaultTargetLv)   { [Math]::Max(1, [Math]::Min(60, [int]$cfg.DefaultTargetLv)) }   else { 10 }
        $defStar = if ($cfg -and $cfg.DefaultTargetStar) { [Math]::Max(1, [Math]::Min(6,  [int]$cfg.DefaultTargetStar)) } else { 1 }
        $defSk   = if ($cfg -and $null -ne $cfg.DefaultUpSkill) { [bool]$cfg.DefaultUpSkill } else { $true }
        $defTal  = if ($cfg -and $cfg.DefaultTalentMode) { [string]$cfg.DefaultTalentMode } else { "NONE" }
        if ($defTal -notmatch '^[A-Za-z0-9_]+$') { $defTal = "NONE" }

        $cfgLines = New-Object System.Collections.Generic.List[string]
        $cfgLines.Add("FREE_RECRUIT=" + ($(if ($freeRec) { "1" } else { "0" })))
        $cfgLines.Add("AUTO_COMPOSE=" + ($(if ($autoCmp) { "1" } else { "0" })))
        $cfgLines.Add(("DEFAULT={0}:{1}:{2}:{3}:{4}" -f ($(if ($defEn) { "1" } else { "0" })), $defLv, $defStar, ($(if ($defSk) { "1" } else { "0" })), $defTal))

        $anyHeroEn = $false
        if ($cfg -and $cfg.Heroes) {
            $meta = if ($null -ne $preloadedMeta) { $preloadedMeta } else { try { Get-AccountMeta } catch { $null } }
            $selRole = ""
            if ($meta -and $meta.ContainsKey($accName) -and $meta[$accName].SelectedRoleId) {
                $selRole = [string]$meta[$accName].SelectedRoleId
            }

            $mergedRules = @{}
            $ruleOrder   = New-Object System.Collections.Generic.List[int]

            # Layer 1: Global ("ALL") rules
            foreach ($hRule in @($cfg.Heroes)) {
                if ($null -eq $hRule) { continue }
                $scope = if ($hRule.Scope) { [string]$hRule.Scope } else { "ALL" }
                if ($scope -eq "ALL") {
                    $hid = 0; try { $hid = [int]$hRule.HeroId } catch { $hid = 0 }
                    if ($hid -gt 0) {
                        $mergedRules[$hid] = $hRule
                        if (-not $ruleOrder.Contains($hid)) { $ruleOrder.Add($hid) }
                    }
                }
            }
            # Layer 2: Box-specific ("Acc_X") rules override global
            foreach ($hRule in @($cfg.Heroes)) {
                if ($null -eq $hRule) { continue }
                $scope = if ($hRule.Scope) { [string]$hRule.Scope } else { "ALL" }
                if ($scope -eq $accName -or ($selRole -and $scope -eq "$accName|$selRole")) {
                    $hid = 0; try { $hid = [int]$hRule.HeroId } catch { $hid = 0 }
                    if ($hid -gt 0) {
                        $mergedRules[$hid] = $hRule
                        if (-not $ruleOrder.Contains($hid)) { $ruleOrder.Add($hid) }
                    }
                }
            }

            foreach ($hid in $ruleOrder) {
                $r = $mergedRules[$hid]
                $hEn   = if ($null -ne $r.Enabled) { [bool]$r.Enabled } else { $false }
                $hLv   = if ($r.TargetLv)   { [Math]::Max(1, [Math]::Min(60, [int]$r.TargetLv)) }   else { 10 }
                $hStar = if ($r.TargetStar) { [Math]::Max(1, [Math]::Min(6,  [int]$r.TargetStar)) } else { 1 }
                $hSk   = if ($null -ne $r.UpSkill) { [bool]$r.UpSkill } else { $true }
                $hTal  = if ($r.TalentMode) { [string]$r.TalentMode } else { "NONE" }
                if ($hTal -notmatch '^[A-Za-z0-9_]+$') { $hTal = "NONE" }
                if ($hEn) { $anyHeroEn = $true }
                $cfgLines.Add(("HERO={0}:{1}:{2}:{3}:{4}:{5}" -f $hid, ($(if ($hEn) { "1" } else { "0" })), $hLv, $hStar, ($(if ($hSk) { "1" } else { "0" })), $hTal))
            }
        }

        $cfgBody  = ($cfgLines -join "`n") + "`n"
        $flagFile = Join-Path $saveDir "autocommander.on"
        $cfgFile  = Join-Path $saveDir "autocommander_cfg.txt"
        $anyActive = ($freeRec -or $autoCmp -or $defEn -or $anyHeroEn)

        if ($script:AutoCommanderAppliedBoxes[$accName] -eq $cfgBody -and ([System.IO.File]::Exists($flagFile) -eq $anyActive) -and [System.IO.File]::Exists($cfgFile)) {
            return $true
        }

        Set-AsciiFileIfChanged $cfgFile $cfgBody
        if ($anyActive) {
            Set-AsciiFileIfChanged $flagFile "1"
        } else {
            Remove-FlagFileIfExists $flagFile
        }

        $script:AutoCommanderAppliedBoxes[$accName] = $cfgBody
        return $true
    } catch {
        return $false
    }
}

function Disable-BoxDirectAutoCommanderSave([string]$accName) {
    $saveDir = Join-Path $AccountsRoot "$accName\save"
    if (-not [System.IO.Directory]::Exists($saveDir)) { return }
    [void]$script:AutoCommanderAppliedBoxes.Remove($accName)
    Remove-FlagFileIfExists (Join-Path $saveDir "autocommander.on")
}

function Disable-AllBoxesAutoCommander {
    foreach ($bn in (Get-AllAccountBoxNamesFast)) {
        Disable-BoxDirectAutoCommanderSave $bn
    }
}

function Enable-BoxDirectAutoRiftSave([string]$accName) {
    if (Test-IsBoxPureManualMode $accName) {
        Disable-BoxDirectAutoRiftSave $accName
        return $false
    }
    $saveDir = Join-Path $AccountsRoot "$accName\save"
    if (-not (Test-Path $saveDir)) { return $false }
    try {
        [void](Enable-BoxDirectAutoTutorialSave $accName)
        $cfg      = $script:RiftConfig
        $pushEn   = if ($cfg -and $null -ne $cfg.PushStages)   { [bool]$cfg.PushStages }   else { $true }
        $claimEn  = if ($cfg -and $null -ne $cfg.ClaimRewards) { [bool]$cfg.ClaimRewards } else { $true }
        $maxStg   = if ($cfg -and $cfg.MaxStage)   { [Math]::Max(1, [Math]::Min(500, [int]$cfg.MaxStage)) }   else { 500 }
        $retryMin = if ($cfg -and $cfg.RetryMinutes) { [Math]::Max(1, [Math]::Min(120, [int]$cfg.RetryMinutes)) } else { 5 }
        $retrySec = $retryMin * 60

        $cfgLines = New-Object System.Collections.Generic.List[string]
        $cfgLines.Add("PUSH="      + ($(if ($pushEn)  { "1" } else { "0" })))
        $cfgLines.Add("CLAIM="     + ($(if ($claimEn) { "1" } else { "0" })))
        $cfgLines.Add("MAX_STAGE=" + $maxStg)
        $cfgLines.Add("RETRY_SEC=" + $retrySec)

        $cfgBody   = ($cfgLines -join "`n") + "`n"
        $flagFile  = Join-Path $saveDir "autorift.on"
        $pushFile  = Join-Path $saveDir "autorift_push.on"
        $cfgFile   = Join-Path $saveDir "autorift_cfg.txt"
        $anyActive = ($pushEn -or $claimEn)

        if ($script:AutoRiftAppliedBoxes[$accName] -eq $cfgBody -and ([System.IO.File]::Exists($flagFile) -eq $anyActive) -and ([System.IO.File]::Exists($pushFile) -eq $pushEn) -and [System.IO.File]::Exists($cfgFile)) {
            return $true
        }

        Set-AsciiFileIfChanged $cfgFile $cfgBody
        if ($anyActive) {
            Set-AsciiFileIfChanged $flagFile "1"
        } else {
            Remove-FlagFileIfExists $flagFile
        }

        if ($pushEn) {
            Set-AsciiFileIfChanged $pushFile "1"
        } else {
            Remove-FlagFileIfExists $pushFile
        }

        $script:AutoRiftAppliedBoxes[$accName] = $cfgBody
        return $true
    } catch {
        return $false
    }
}

function Disable-BoxDirectAutoRiftSave([string]$accName) {
    $saveDir = Join-Path $AccountsRoot "$accName\save"
    if (-not [System.IO.Directory]::Exists($saveDir)) { return }
    [void]$script:AutoRiftAppliedBoxes.Remove($accName)
    foreach ($fn in @("autorift.on", "autorift_push.on")) {
        Remove-FlagFileIfExists (Join-Path $saveDir $fn)
    }
}

function Disable-AllBoxesAutoRift {
    foreach ($bn in (Get-AllAccountBoxNamesFast)) {
        Disable-BoxDirectAutoRiftSave $bn
    }
}

function Enable-BoxDirectAutoGiftSave([string]$accName) {
    if (Test-IsBoxPureManualMode $accName) {
        Disable-BoxDirectAutoGiftSave $accName
        return $false
    }
    $saveDir = Join-Path $AccountsRoot "$accName\save"
    if (-not (Test-Path $saveDir)) { return $false }
    try {
        [void](Enable-BoxDirectAutoTutorialSave $accName)
        $c1 = if ($script:GiftConfig -and $null -ne $script:GiftConfig.ClaimMain)  { [bool]$script:GiftConfig.ClaimMain }  else { $true }
        $c2 = if ($script:GiftConfig -and $null -ne $script:GiftConfig.ClaimSide)  { [bool]$script:GiftConfig.ClaimSide }  else { $true }
        $c3 = if ($script:GiftConfig -and $null -ne $script:GiftConfig.ClaimDaily) { [bool]$script:GiftConfig.ClaimDaily } else { $true }
        $c4 = if ($script:GiftConfig -and $null -ne $script:GiftConfig.ClaimVip)   { [bool]$script:GiftConfig.ClaimVip }   else { $true }

        $anyGift    = ($c1 -or $c2 -or $c3 -or $c4)
        $flagFile   = Join-Path $saveDir "autogift.on"
        $markerFile = Join-Path $saveDir "autogift_cfg.marker"
        $sig        = "$c1|$c2|$c3|$c4"

        if ($script:AutoGiftAppliedBoxes[$accName] -eq $sig -and ([System.IO.File]::Exists($flagFile) -eq $anyGift) -and [System.IO.File]::Exists($markerFile)) {
            return $true
        }

        Set-AsciiFileIfChanged $markerFile "1"
        if ($anyGift) {
            Set-AsciiFileIfChanged $flagFile "1"
        } else {
            Remove-FlagFileIfExists $flagFile
        }

        $catFlags = @(
            @{ Index = 1; Enabled = $c1 },
            @{ Index = 2; Enabled = $c2 },
            @{ Index = 3; Enabled = $c3 },
            @{ Index = 4; Enabled = $c4 },
            @{ Index = 5; Enabled = $false },
            @{ Index = 6; Enabled = $false }
        )
        foreach ($cf in $catFlags) {
            $cfPath = Join-Path $saveDir ("autogift_c" + $cf.Index + ".on")
            if ($cf.Enabled) {
                Set-AsciiFileIfChanged $cfPath "1"
            } else {
                Remove-FlagFileIfExists $cfPath
            }
        }

        $script:AutoGiftAppliedBoxes[$accName] = $sig
        return $true
    } catch {
        return $false
    }
}

function Disable-BoxDirectAutoGiftSave([string]$accName) {
    $saveDir = Join-Path $AccountsRoot "$accName\save"
    if (-not [System.IO.Directory]::Exists($saveDir)) { return }
    [void]$script:AutoGiftAppliedBoxes.Remove($accName)
    foreach ($fn in @("autogift.on", "autogift_cfg.marker", "autogift_c1.on", "autogift_c2.on", "autogift_c3.on", "autogift_c4.on", "autogift_c5.on", "autogift_c6.on")) {
        Remove-FlagFileIfExists (Join-Path $saveDir $fn)
    }
}

function Disable-AllBoxesAutoGift {
    foreach ($bn in (Get-AllAccountBoxNamesFast)) {
        Disable-BoxDirectAutoGiftSave $bn
    }
}

function Enable-BoxDirectAutoAllianceSave([string]$accName) {
    if (Test-IsBoxPureManualMode $accName) {
        Disable-BoxDirectAutoAllianceSave $accName
        return $false
    }
    $saveDir = Join-Path $AccountsRoot "$accName\save"
    if (-not (Test-Path $saveDir)) { return $false }
    try {
        [void](Enable-BoxDirectAutoTutorialSave $accName)
        $doHelp = if ($script:AllianceConfig -and $null -ne $script:AllianceConfig.AutoHelp)       { [bool]$script:AllianceConfig.AutoHelp }       else { $true }
        $doTech = if ($script:AllianceConfig -and $null -ne $script:AllianceConfig.AutoDonateTech) { [bool]$script:AllianceConfig.AutoDonateTech } else { $true }
        $doGift = if ($script:AllianceConfig -and $null -ne $script:AllianceConfig.AutoClaimGifts) { [bool]$script:AllianceConfig.AutoClaimGifts } else { $true }

        $anyAlli  = ($doHelp -or $doTech -or $doGift)
        $flagFile = Join-Path $saveDir "autoalliance.on"
        $cfgFile  = Join-Path $saveDir "autoalliance_cfg.txt"
        $cfgBody  = "HELP=" + ($(if ($doHelp) { "1" } else { "0" })) + "`n" +
                    "TECH=" + ($(if ($doTech) { "1" } else { "0" })) + "`n" +
                    "GIFT=" + ($(if ($doGift) { "1" } else { "0" })) + "`n"

        if ($script:AutoAllianceAppliedBoxes[$accName] -eq $cfgBody -and ([System.IO.File]::Exists($flagFile) -eq $anyAlli) -and [System.IO.File]::Exists($cfgFile)) {
            return $true
        }

        Set-AsciiFileIfChanged $cfgFile $cfgBody
        if ($anyAlli) {
            Set-AsciiFileIfChanged $flagFile "1"
        } else {
            Remove-FlagFileIfExists $flagFile
        }

        $script:AutoAllianceAppliedBoxes[$accName] = $cfgBody
        return $true
    } catch {
        return $false
    }
}

function Disable-BoxDirectAutoAllianceSave([string]$accName) {
    $saveDir = Join-Path $AccountsRoot "$accName\save"
    if (-not [System.IO.Directory]::Exists($saveDir)) { return }
    [void]$script:AutoAllianceAppliedBoxes.Remove($accName)
    Remove-FlagFileIfExists (Join-Path $saveDir "autoalliance.on")
}

function Disable-AllBoxesAutoAlliance {
    foreach ($bn in (Get-AllAccountBoxNamesFast)) {
        Disable-BoxDirectAutoAllianceSave $bn
    }
}

function Build-AutoAllianceBuildCfgText([string]$accName, [bool]$allowCreate = $false) {
    $cfg = if (Get-Command Get-EffectiveAllianceBuildConfigForBox -ErrorAction SilentlyContinue) {
        Get-EffectiveAllianceBuildConfigForBox $accName
    } else {
        @{
            BuildFlag      = $true
            FlagTroops     = 0
            BuildFortress  = $true
            FortressTroops = 0
            BuildMine      = $true
            MineTroops     = 0
            AutoBuildMine  = $false
            MineType       = "Stone"
            TargetX        = 0
            TargetY        = 0
            UseSiegeOnly   = $true
            RadiusEnabled  = $true
            RadiusKm       = 50
            TroopSort      = "ASC"
        }
    }
    $canPlace = ([bool]$cfg.AutoBuildMine -and $allowCreate -and ([int]$cfg.TargetX -gt 0 -or [int]$cfg.TargetY -gt 0))
    $lines = @(
        ("BUILD_FLAG="      + ($(if ($cfg.BuildFlag)     { "1" } else { "0" }))),
        ("FLAG_TROOPS="     + ([int]$cfg.FlagTroops)),
        ("BUILD_FORTRESS="  + ($(if ($cfg.BuildFortress) { "1" } else { "0" }))),
        ("FORTRESS_TROOPS=" + ([int]$cfg.FortressTroops)),
        ("BUILD_MINE="      + ($(if ($cfg.BuildMine)     { "1" } else { "0" }))),
        ("MINE_TROOPS="     + ([int]$cfg.MineTroops)),
        ("AUTO_BUILD_MINE=" + ($(if ($cfg.AutoBuildMine) { "1" } else { "0" }))),
        ("MINE_TYPE="       + ([string]$cfg.MineType)),
        ("TARGET_X="        + ([int]$cfg.TargetX)),
        ("TARGET_Y="        + ([int]$cfg.TargetY)),
        ("USE_SIEGE_ONLY="  + ($(if ($cfg.UseSiegeOnly)  { "1" } else { "0" }))),
        ("RADIUS_EN="       + ($(if ($cfg.RadiusEnabled) { "1" } else { "0" }))),
        ("RADIUS_KM="       + ([int]$cfg.RadiusKm)),
        ("TROOP_SORT="      + ([string]$cfg.TroopSort)),
        ("ALLOW_CREATE="    + ($(if ($canPlace)          { "1" } else { "0" })))
    )
    return (($lines -join "`n") + "`n")
}

function Enable-BoxDirectAutoAllianceBuildSave([string]$accName, $allowCreate = $null) {
    if (-not $accName) { return $false }
    if (Test-IsBoxPureManualMode $accName) {
        Disable-BoxDirectAutoAllianceBuildSave $accName
        return $false
    }
    $saveDir = Join-Path $AccountsRoot "$accName\save"
    if (-not [System.IO.Directory]::Exists($saveDir)) { return $false }
    try {
        [void](Enable-BoxDirectAutoTutorialSave $accName)
        $effAllow = $false
        if ($null -ne $allowCreate) {
            $effAllow = [bool]$allowCreate
        } elseif (Get-Command Resolve-AutoAllianceMineCreatorBox -ErrorAction SilentlyContinue) {
            try {
                $am = Resolve-AutoAllianceMineCreatorBox
                $effAllow = [bool]($am -and $am.ContainsKey($accName) -and $am[$accName])
            } catch { $effAllow = $false }
        }

        $cfg = if (Get-Command Get-EffectiveAllianceBuildConfigForBox -ErrorAction SilentlyContinue) {
            Get-EffectiveAllianceBuildConfigForBox $accName
        } else { $null }
        $anyActive = if ($cfg) {
            ([bool]$cfg.BuildFlag -or [bool]$cfg.BuildFortress -or [bool]$cfg.BuildMine -or [bool]$cfg.AutoBuildMine)
        } else { $true }

        $flagFile = Join-Path $saveDir "autoalli_build.on"
        $cfgFile  = Join-Path $saveDir "autoalli_build_cfg.txt"
        $cfgBody  = Build-AutoAllianceBuildCfgText $accName $effAllow

        if ($script:AutoAllianceBuildAppliedBoxes[$accName] -eq $cfgBody -and ([System.IO.File]::Exists($flagFile) -eq $anyActive) -and [System.IO.File]::Exists($cfgFile)) {
            return $true
        }

        Set-AsciiFileIfChanged $cfgFile $cfgBody
        if ($anyActive) {
            Set-AsciiFileIfChanged $flagFile "1"
        } else {
            Remove-FlagFileIfExists $flagFile
        }

        $script:AutoAllianceBuildAppliedBoxes[$accName] = $cfgBody
        return $true
    } catch {
        return $false
    }
}

function Disable-BoxDirectAutoAllianceBuildSave([string]$accName) {
    if (-not $accName) { return }
    $saveDir = Join-Path $AccountsRoot "$accName\save"
    if (-not [System.IO.Directory]::Exists($saveDir)) { return }
    [void]$script:AutoAllianceBuildAppliedBoxes.Remove($accName)
    foreach ($fn in @("autoalli_build.on", "autoalli_build_cfg.txt")) {
        Remove-FlagFileIfExists (Join-Path $saveDir $fn)
    }
}

function Disable-AllBoxesAutoAllianceBuild {
    foreach ($bn in (Get-AllAccountBoxNamesFast)) {
        Disable-BoxDirectAutoAllianceBuildSave $bn
    }
}

function Sync-BoxAutoAllianceBuildSave([string]$accName, [bool]$enabled, $allowCreate = $null) {
    if (-not $accName) { return $false }
    if (Test-IsBoxPureManualMode $accName) {
        Disable-BoxDirectAutoAllianceBuildSave $accName
        return $false
    }
    if ($enabled) {
        return (Enable-BoxDirectAutoAllianceBuildSave $accName $allowCreate)
    } else {
        Disable-BoxDirectAutoAllianceBuildSave $accName
        return $true
    }
}

function Sync-AllBoxesAutoAllianceBuildSave([bool]$enabled) {
    $boxes = @(Get-AllAccountBoxNamesFast)
    $allowMap = if ($enabled -and (Get-Command Resolve-AutoAllianceMineCreatorBox -ErrorAction SilentlyContinue)) {
        try { Resolve-AutoAllianceMineCreatorBox $boxes } catch { @{} }
    } else { @{} }
    foreach ($bn in $boxes) {
        if (Test-IsBoxPureManualMode $bn) {
            Disable-BoxDirectAutoAllianceBuildSave $bn
        } elseif ($enabled) {
            $ac = [bool]($allowMap -and $allowMap.ContainsKey($bn) -and $allowMap[$bn])
            [void](Enable-BoxDirectAutoAllianceBuildSave $bn $ac)
        } else {
            Disable-BoxDirectAutoAllianceBuildSave $bn
        }
    }
}

function Enable-BoxDirectAutoClanSave([string]$accName, [string]$role = "MEMBER", [long]$targetAid = 0, [string]$invitePidsCsv = "") {
    if (Test-IsBoxPureManualMode $accName) {
        Disable-BoxDirectAutoClanSave $accName
        return $false
    }
    $saveDir = Join-Path $AccountsRoot "$accName\save"
    if (-not (Test-Path $saveDir)) { return $false }
    try {
        [void](Enable-BoxDirectAutoTutorialSave $accName)
        $doCreate = [bool]($script:ClanConfig -and $script:ClanConfig.AutoCreate)
        $doInvite = [bool]($script:ClanConfig -and $script:ClanConfig.AutoInvite)
        $doAccept = [bool]($script:ClanConfig -and $script:ClanConfig.AutoAccept)
        $cName    = if ($script:ClanConfig -and $script:ClanConfig.NamePrefix) { ([string]$script:ClanConfig.NamePrefix).Trim() } else { "Zigp Clan" }
        $cAbbr    = if ($script:ClanConfig -and $script:ClanConfig.AbbrPrefix) { ([string]$script:ClanConfig.AbbrPrefix).Trim().ToUpper() } else { "ZP" }
        $cDesc    = if ($script:ClanConfig -and $script:ClanConfig.Desc)       { ([string]$script:ClanConfig.Desc).Trim() } else { "Auto Alliance" }
        $cName = ($cName -replace '[\r\n]', ' ')
        $cAbbr = ($cAbbr -replace '[^A-Z0-9]', '')
        if ($cAbbr.Length -lt 2) { $cAbbr = "ZP" }
        $cDesc = ($cDesc -replace '[\r\n]', ' ')
        $effRole = if ($role -and $role.ToUpper() -eq "LEADER") { "LEADER" } else { "MEMBER" }

        $flagFile = Join-Path $saveDir "autoclan.on"
        $cfgFile  = Join-Path $saveDir "autoclan_cfg.txt"
        $cfgBody  = "ROLE=" + $effRole + "`n" +
                    "AUTO_CREATE=" + ($(if ($doCreate) { "1" } else { "0" })) + "`n" +
                    "AUTO_INVITE=" + ($(if ($doInvite) { "1" } else { "0" })) + "`n" +
                    "AUTO_ACCEPT=" + ($(if ($doAccept) { "1" } else { "0" })) + "`n" +
                    "TARGET_AID=" + ([string]$targetAid) + "`n" +
                    "NAME=" + $cName + "`n" +
                    "ABBR=" + $cAbbr + "`n" +
                    "DESC=" + $cDesc + "`n" +
                    "INVITE_PIDS=" + $invitePidsCsv + "`n"

        if ($script:AutoClanAppliedBoxes[$accName] -eq $cfgBody -and [System.IO.File]::Exists($flagFile) -and [System.IO.File]::Exists($cfgFile)) {
            return $true
        }

        Set-AsciiFileIfChanged $cfgFile $cfgBody
        Set-AsciiFileIfChanged $flagFile "1"
        $script:AutoClanAppliedBoxes[$accName] = $cfgBody
        return $true
    } catch {
        return $false
    }
}

function Disable-BoxDirectAutoClanSave([string]$accName) {
    $saveDir = Join-Path $AccountsRoot "$accName\save"
    if (-not [System.IO.Directory]::Exists($saveDir)) { return }
    [void]$script:AutoClanAppliedBoxes.Remove($accName)
    Remove-FlagFileIfExists (Join-Path $saveDir "autoclan.on")
}

function Disable-AllBoxesAutoClan {
    foreach ($bn in (Get-AllAccountBoxNamesFast)) {
        Disable-BoxDirectAutoClanSave $bn
    }
}

function Enable-BoxDirectAutoCaveSave([string]$accName) {
    if (Test-IsBoxPureManualMode $accName) {
        Disable-BoxDirectAutoCaveSave $accName
        return $false
    }
    $saveDir = Join-Path $AccountsRoot "$accName\save"
    if (-not (Test-Path $saveDir)) { return $false }
    try {
        $cLow   = if ($script:CaveConfig -and $null -ne $script:CaveConfig.CaveLow)   { [bool]$script:CaveConfig.CaveLow }   else { $true }
        $cMed   = if ($script:CaveConfig -and $null -ne $script:CaveConfig.CaveMed)   { [bool]$script:CaveConfig.CaveMed }   else { $true }
        $cHigh  = if ($script:CaveConfig -and $null -ne $script:CaveConfig.CaveHigh)  { [bool]$script:CaveConfig.CaveHigh }  else { $true }
        $cVil   = if ($script:CaveConfig -and $null -ne $script:CaveConfig.ClaimVil)  { [bool]$script:CaveConfig.ClaimVil }  else { $true }
        $cMail  = if ($script:CaveConfig -and $null -ne $script:CaveConfig.ClaimMail) { [bool]$script:CaveConfig.ClaimMail } else { $true }
        $maxSc  = if ($script:CaveConfig -and $null -ne $script:CaveConfig.MaxScouts) { [int]$script:CaveConfig.MaxScouts }  else { 0 }
        if ($maxSc -lt 0 -or $maxSc -gt 3) { $maxSc = 0 }

        $anyActive = ($cLow -or $cMed -or $cHigh -or $cVil -or $cMail)
        $flagFile  = Join-Path $saveDir "autocave.on"
        $cfgFile   = Join-Path $saveDir "autocave_cfg.txt"
        $sig       = "$cLow|$cMed|$cHigh|$cVil|$cMail|$maxSc"
        if ($script:AutoCaveAppliedBoxes[$accName] -eq $sig -and ([System.IO.File]::Exists($flagFile) -eq $anyActive) -and ((-not $anyActive) -or [System.IO.File]::Exists($cfgFile))) {
            return $true
        }

        if ($anyActive) {
            $cfgLines = @(
                "MAX_SCOUTS=$maxSc",
                ("CAVE_HIGH="  + $(if ($cHigh) { "1" } else { "0" })),
                ("CAVE_MED="   + $(if ($cMed)  { "1" } else { "0" })),
                ("CAVE_LOW="   + $(if ($cLow)  { "1" } else { "0" })),
                ("CLAIM_VIL="  + $(if ($cVil)  { "1" } else { "0" })),
                ("CLAIM_MAIL=" + $(if ($cMail) { "1" } else { "0" }))
            )
            $caveBody = ($cfgLines -join "`r`n") + "`r`n"
            $curCaveBody = if ([System.IO.File]::Exists($cfgFile)) { try { [System.IO.File]::ReadAllText($cfgFile, [System.Text.Encoding]::ASCII) } catch { "" } } else { "" }
            if ($curCaveBody -cne $caveBody) {
                $tmpCfg = $cfgFile + ".tmp"
                [System.IO.File]::WriteAllText($tmpCfg, $caveBody, [System.Text.Encoding]::ASCII)
                Move-Item -LiteralPath $tmpCfg -Destination $cfgFile -Force -ErrorAction Stop
            }
            Set-AsciiFileIfChanged $flagFile "1"
        } else {
            foreach ($rm in @($flagFile, $cfgFile, ($cfgFile + ".tmp"))) {
                Remove-FlagFileIfExists $rm
            }
        }

        $rFlags = @(
            @{ Index = 1; Enabled = $cLow },
            @{ Index = 2; Enabled = $cMed },
            @{ Index = 3; Enabled = $cHigh }
        )
        foreach ($rf in $rFlags) {
            $rfPath = Join-Path $saveDir ("autocave_r" + $rf.Index + ".on")
            if ($rf.Enabled -and $anyActive) {
                Set-AsciiFileIfChanged $rfPath "1"
            } else {
                Remove-FlagFileIfExists $rfPath
            }
        }

        $script:AutoCaveAppliedBoxes[$accName] = $sig
        return $true
    } catch {
        return $false
    }
}

function Disable-BoxDirectAutoCaveSave([string]$accName) {
    $saveDir = Join-Path $AccountsRoot "$accName\save"
    if (-not [System.IO.Directory]::Exists($saveDir)) { return }
    [void]$script:AutoCaveAppliedBoxes.Remove($accName)
    foreach ($fn in @("autocave.on", "autocave_cfg.txt", "autocave_cfg.txt.tmp", "autocave_r1.on", "autocave_r2.on", "autocave_r3.on")) {
        Remove-FlagFileIfExists (Join-Path $saveDir $fn)
    }
}

function Disable-AllBoxesAutoCave {
    foreach ($bn in (Get-AllAccountBoxNamesFast)) {
        Disable-BoxDirectAutoCaveSave $bn
    }
}

function Enable-BoxDirectAutoFogSave([string]$accName) {
    if (-not $accName) { return 0 }
    if (Test-IsBoxPureManualMode $accName) {
        Disable-BoxDirectAutoFogSave $accName
        return $false
    }
    $accDir  = Join-Path $AccountsRoot $accName
    $saveDir = Join-Path $accDir "save"
    if (-not (Test-Path $saveDir)) { return 0 }

    $flagFile = Join-Path $saveDir "autofog.on"
    if ($script:AutoFogAppliedBoxes.ContainsKey($accName) -and [System.IO.File]::Exists($flagFile)) {
        return 1
    }

    # 1. Ensure PCShortCutV3 and Scout-first QueueManagement exist in saveDir
    $boxGameDir = if (Get-Command Get-BoxGameDir -ErrorAction SilentlyContinue) { Get-BoxGameDir $accName } else { $BaseGameDir }
    if (-not $boxGameDir) { $boxGameDir = $BaseGameDir }
    if ($boxGameDir -and [System.IO.Directory]::Exists($boxGameDir)) {
        $baseSave = Join-Path $boxGameDir "save"
        foreach ($cfgName in @("PCShortCutV3", "PCShortCutTrackV3")) {
            $dstCfg = Join-Path $saveDir $cfgName
            $srcCfg = Join-Path $baseSave $cfgName
            if ((-not [System.IO.File]::Exists($dstCfg)) -and [System.IO.File]::Exists($srcCfg)) {
                try { Copy-Item -Path $srcCfg -Destination $dstCfg -Force -ErrorAction SilentlyContinue } catch {}
            }
        }
    }
    try {
        $qmFile = Join-Path $saveDir "QueueManagement"
        $qmBytes = [RoKWin32]::BuildScoutQueueManagementBytes()
        Set-BinaryFileIfChanged $qmFile $qmBytes
    } catch {}

    # 2. Discover all RoleIds in this Box's save folder + logs
    $roleIds = New-Object System.Collections.Generic.HashSet[string]
    Get-ChildItem -Path $saveDir -File -ErrorAction SilentlyContinue | ForEach-Object {
        $fn = $_.Name
        if ($fn -match '^StayAfterBattleSave([1-9]\d+)$') { [void]$roleIds.Add($matches[1]) }
        elseif ($fn -match '^ScoutFind_([1-9]\d+)_')      { [void]$roleIds.Add($matches[1]) }
        elseif ($fn -match '^mycitylvrecord([1-9]\d+)$')  { [void]$roleIds.Add($matches[1]) }
        elseif ($fn -match '^D_Info_([1-9]\d+)$')         { [void]$roleIds.Add($matches[1]) }
        elseif ($fn -match '^GameSetting_player_([1-9]\d+)$') { [void]$roleIds.Add($matches[1]) }
        elseif ($fn -match '^Persistent\.DirectOwnHero_([1-9]\d+)$') { [void]$roleIds.Add($matches[1]) }
    }

    $logTxt = Join-Path $saveDir "log.txt"
    if (Test-Path $logTxt) {
        $tail = [RoKWin32]::ReadFileTailLinesShared($logTxt, 120)
        foreach ($ln in $tail) {
            if ($ln -match '"E"\s*:\s*"(role_login|role_create)"' -and $ln -match '"2"\s*:\s*"([1-9]\d+)"') {
                [void]$roleIds.Add($matches[2])
            }
        }
    }
    foreach ($lf in @((Join-Path $saveDir "limpc.log"), (Join-Path $saveDir "limpc-prev.log"))) {
        if (Test-Path $lf) {
            $tail = [RoKWin32]::ReadFileTailLinesShared($lf, 100)
            foreach ($ln in $tail) {
                if ($ln -match '"role_id"\s*:\s*"([1-9]\d+)"') {
                    [void]$roleIds.Add($matches[1])
                }
            }
        }
    }

    # 3. Write Master Controller flag save\autofog.on
    Set-AsciiFileIfChanged $flagFile "1"

    # 4. Write signed StayAfterBattleSave<RoleId> (stayAfterBattle = 1, stayAfterFogExplore = 1)
    $signedBytes = [RoKWin32]::BuildStayAfterBattleSaveBytes($true, $true)
    $patchedCount = 0
    foreach ($rId in $roleIds) {
        $stayFile = Join-Path $saveDir ("StayAfterBattleSave" + $rId)
        try {
            $needWrite = $true
            if ([System.IO.File]::Exists($stayFile)) {
                $cur = [RoKWin32]::ReadFileBytesShared($stayFile)
                if ($cur.Length -eq $signedBytes.Length) {
                    $same = $true
                    for ($k = 0; $k -lt $signedBytes.Length; $k++) {
                        if ($cur[$k] -ne $signedBytes[$k]) { $same = $false; break }
                    }
                    if ($same) { $needWrite = $false }
                }
            }
            if ($needWrite) {
                [System.IO.File]::WriteAllBytes($stayFile, $signedBytes)
            }
            $patchedCount++
        } catch {}
    }
    $script:AutoFogAppliedBoxes[$accName] = $true
    [void]$script:AutoFogDisabledBoxes.Remove($accName)
    return $patchedCount
}

function Disable-BoxDirectAutoFogSave([string]$accName) {
    $saveDir = Join-Path $AccountsRoot "$accName\save"
    if (-not [System.IO.Directory]::Exists($saveDir)) { return }
    $flagFile = Join-Path $saveDir "autofog.on"
    $hadFlag = [System.IO.File]::Exists($flagFile)
    if ($hadFlag) { Remove-FlagFileIfExists $flagFile }
    [void]$script:AutoFogAppliedBoxes.Remove($accName)
    if ($hadFlag -or (-not $script:AutoFogDisabledBoxes.ContainsKey($accName))) {
        try {
            $offBytes = [RoKWin32]::BuildStayAfterBattleSaveBytes($true, $false)
            foreach ($sfPath in [System.IO.Directory]::GetFiles($saveDir, "StayAfterBattleSave*")) {
                Set-BinaryFileIfChanged $sfPath $offBytes
            }
        } catch {}
        $script:AutoFogDisabledBoxes[$accName] = $true
    }
}

function Disable-AllBoxesAutoFog {
    foreach ($bn in (Get-AllAccountBoxNamesFast)) {
        Disable-BoxDirectAutoFogSave $bn
    }
}

function Get-AutoFarmPeerSyncInfo([string]$accName) {
    $allBoxes = @(Get-AllAccountBoxNamesFast)
    if ($allBoxes.Count -eq 0 -and $accName) { $allBoxes = @($accName) }
    $sorted = @($allBoxes | Where-Object { $_ } | Sort-Object {
        if ($_ -match '(\d+)$') { [int]$matches[1] } else { 999999 }
    }, { $_ })
    $idx = 0
    $peers = New-Object System.Collections.Generic.List[string]
    for ($i = 0; $i -lt $sorted.Count; $i++) {
        $bn = [string]$sorted[$i]
        if ($bn -ieq $accName) {
            $idx = $i
        } else {
            [void]$peers.Add($bn)
        }
    }
    $accDirFwd = (([string]$AccountsRoot).Replace('\', '/').TrimEnd('/')) + "/"
    return @{
        MyBox       = $accName
        BoxIndex    = $idx
        BoxCount    = [Math]::Max(1, $sorted.Count)
        StaggerMs   = ($idx * 1500)
        PeerList    = ($peers -join ",")
        AccountsDir = $accDirFwd
    }
}

$script:LastPeerClaimsSyncTick = 0
function Sync-AutoFarmPeerClaimsFiles([bool]$Force = $false) {
    try {
        $nowTick = [Environment]::TickCount
        if ((-not $Force) -and $script:LastPeerClaimsSyncTick -ne 0 -and ([Math]::Abs($nowTick - $script:LastPeerClaimsSyncTick) -lt 400)) {
            return
        }
        $script:LastPeerClaimsSyncTick = $nowTick
        $boxes = @(Get-AllAccountBoxNamesFast)
        if ($boxes.Count -lt 2) { return }
        $nowSec = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
        $claimsByBox = @{}
        foreach ($bn in $boxes) {
            $cPath = Join-Path $AccountsRoot "$bn\save\autofarm_claims.txt"
            if ([System.IO.File]::Exists($cPath)) {
                $validLines = New-Object System.Collections.Generic.List[string]
                try {
                    foreach ($ln in [System.IO.File]::ReadAllLines($cPath)) {
                        if ([string]::IsNullOrWhiteSpace($ln)) { continue }
                        $parts = $ln.Split('|')
                        if ($parts.Count -ge 5) {
                            $expVal = 0L
                            if ([long]::TryParse($parts[4], [ref]$expVal) -and $expVal -gt $nowSec) {
                                [void]$validLines.Add($ln)
                            }
                        }
                    }
                } catch {}
                if ($validLines.Count -gt 0) {
                    $claimsByBox[$bn] = $validLines
                }
            }
        }
        foreach ($bn in $boxes) {
            $svDir = Join-Path $AccountsRoot "$bn\save"
            if (-not [System.IO.Directory]::Exists($svDir)) { continue }
            if (-not [System.IO.File]::Exists((Join-Path $svDir "autofarm.on"))) { continue }
            $sb = New-Object System.Text.StringBuilder
            foreach ($k in $claimsByBox.Keys) {
                if ($k -ieq $bn) { continue }
                foreach ($cl in $claimsByBox[$k]) {
                    [void]$sb.Append($cl).Append("`n")
                }
            }
            Set-AsciiFileIfChanged (Join-Path $svDir "autofarm_peer_claims.txt") ($sb.ToString())
        }
    } catch {}
}

function Enable-BoxDirectAutoFarmSave([string]$accName) {
    if (Test-IsBoxPureManualMode $accName) {
        Disable-BoxDirectAutoFarmSave $accName
        return $false
    }
    $saveDir = Join-Path $AccountsRoot "$accName\save"
    if (-not (Test-Path $saveDir)) { return $false }
    try {
        [void](Enable-BoxDirectAutoTutorialSave $accName)
        $fFood     = if ($script:FarmConfig -and $null -ne $script:FarmConfig.FarmFood)        { [bool]$script:FarmConfig.FarmFood }        else { $true }
        $fWood     = if ($script:FarmConfig -and $null -ne $script:FarmConfig.FarmWood)        { [bool]$script:FarmConfig.FarmWood }        else { $true }
        $fStone    = if ($script:FarmConfig -and $null -ne $script:FarmConfig.FarmStone)       { [bool]$script:FarmConfig.FarmStone }       else { $true }
        $fGold     = if ($script:FarmConfig -and $null -ne $script:FarmConfig.FarmGold)        { [bool]$script:FarmConfig.FarmGold }        else { $true }
        $fAlliance = if ($script:FarmConfig -and $null -ne $script:FarmConfig.FarmAllianceRss) { [bool]$script:FarmConfig.FarmAllianceRss } else { $true }
        $tMode     = if ($script:FarmConfig -and $null -ne $script:FarmConfig.TerritoryMode)   { [int]$script:FarmConfig.TerritoryMode }    else { 1 }
        $maxKm     = if ($script:FarmConfig -and $null -ne $script:FarmConfig.MaxDistKm -and [int]$script:FarmConfig.MaxDistKm -gt 0) { [int]$script:FarmConfig.MaxDistKm } else { 50 }
        $minRss    = if ($script:FarmConfig -and $null -ne $script:FarmConfig.MinRssRemain -and [int]$script:FarmConfig.MinRssRemain -ge 0) { [int]$script:FarmConfig.MinRssRemain } else { 100 }
        $peerInfo  = Get-AutoFarmPeerSyncInfo $accName

        $anyRes   = ($fFood -or $fWood -or $fStone -or $fGold)
        $flagFile = Join-Path $saveDir "autofarm.on"
        $allyFlag = Join-Path $saveDir "autofarm_alliance.on"
        $cfgFile  = Join-Path $saveDir "autofarm_cfg.txt"
        $sig      = "$fFood|$fWood|$fStone|$fGold|$fAlliance|$tMode|$maxKm|$minRss|$($peerInfo.BoxIndex)|$($peerInfo.BoxCount)|$($peerInfo.StaggerMs)|$($peerInfo.PeerList)|$($peerInfo.AccountsDir)"
        if ($script:AutoFarmAppliedBoxes[$accName] -eq $sig -and ([System.IO.File]::Exists($flagFile) -eq $anyRes) -and ([System.IO.File]::Exists($allyFlag) -eq $fAlliance) -and [System.IO.File]::Exists($cfgFile)) {
            return $true
        }

        $fAllyVal = if ($fAlliance) { 1 } else { 0 }
        $cfgBody = "MAX_KM=$maxKm`nMIN_RSS=$minRss`nFARM_ALLIANCE=$fAllyVal`nMY_BOX=$($peerInfo.MyBox)`nBOX_INDEX=$($peerInfo.BoxIndex)`nBOX_COUNT=$($peerInfo.BoxCount)`nFARM_STAGGER_MS=$($peerInfo.StaggerMs)`nPEER_BOXES=$($peerInfo.PeerList)`nACCOUNTS_DIR=$($peerInfo.AccountsDir)`n"
        Set-AsciiFileIfChanged $cfgFile $cfgBody

        $resFlags = @(
            @{ Index = 1; Enabled = $fFood },
            @{ Index = 2; Enabled = $fWood },
            @{ Index = 3; Enabled = $fStone },
            @{ Index = 4; Enabled = $fGold }
        )
        foreach ($rf in $resFlags) {
            $rfPath = Join-Path $saveDir ("autofarm_r" + $rf.Index + ".on")
            if ($rf.Enabled) {
                Set-AsciiFileIfChanged $rfPath "1"
            } else {
                Remove-FlagFileIfExists $rfPath
            }
        }

        if ($fAlliance) {
            Set-AsciiFileIfChanged $allyFlag "1"
        } else {
            Remove-FlagFileIfExists $allyFlag
        }

        $terrFlag = Join-Path $saveDir "autofarm_territory.on"
        if ($tMode -eq 2) {
            Set-AsciiFileIfChanged $terrFlag "1"
        } else {
            Remove-FlagFileIfExists $terrFlag
        }

        if ($anyRes) {
            Set-AsciiFileIfChanged $flagFile "1"
        } else {
            Remove-FlagFileIfExists $flagFile
        }
        $script:AutoFarmAppliedBoxes[$accName] = $sig
        return $true
    } catch {
        return $false
    }
}

function Disable-BoxDirectAutoFarmSave([string]$accName) {
    $saveDir = Join-Path $AccountsRoot "$accName\save"
    if (-not [System.IO.Directory]::Exists($saveDir)) { return }
    [void]$script:AutoFarmAppliedBoxes.Remove($accName)
    foreach ($fn in @("autofarm.on", "autofarm_alliance.on", "autofarm_territory.on", "autofarm_cfg.txt", "autofarm_claims.txt", "autofarm_peer_claims.txt", "autofarm_r1.on", "autofarm_r2.on", "autofarm_r3.on", "autofarm_r4.on")) {
        Remove-FlagFileIfExists (Join-Path $saveDir $fn)
    }
}

function Disable-AllBoxesAutoFarm {
    foreach ($bn in (Get-AllAccountBoxNamesFast)) {
        Disable-BoxDirectAutoFarmSave $bn
    }
}

function Enable-BoxDirectAutoBarbSave([string]$accName) {
    if (Test-IsBoxPureManualMode $accName) {
        Disable-BoxDirectAutoBarbSave $accName
        return $false
    }
    $saveDir = Join-Path $AccountsRoot "$accName\save"
    if (-not (Test-Path $saveDir)) { return $false }
    try {
        [void](Enable-BoxDirectAutoTutorialSave $accName)
        $cfg = $script:BarbConfig
        $tgtLv   = if ($cfg -and $null -ne $cfg.TargetLv)    { [Math]::Max(0, [Math]::Min(55, [int]$cfg.TargetLv)) }    else { 0 }
        $maxM    = if ($cfg -and $null -ne $cfg.MaxMarches)  { [Math]::Max(1, [Math]::Min(5,  [int]$cfg.MaxMarches)) }  else { 1 }
        $maxKm   = if ($cfg -and $null -ne $cfg.MaxDistKm)   { [Math]::Max(5, [Math]::Min(200,[int]$cfg.MaxDistKm)) }   else { 40 }
        $safePct = if ($cfg -and $null -ne $cfg.SafetyPct)   { [Math]::Max(105,[Math]::Min(250,[int]$cfg.SafetyPct)) }  else { 125 }
        $stayAft = if ($cfg -and $null -ne $cfg.StayAfter)   { [bool]$cfg.StayAfter }   else { $true }
        $useVice = if ($cfg -and $null -ne $cfg.UseVice)     { [bool]$cfg.UseVice }     else { $true }
        $useAp   = if ($cfg -and $null -ne $cfg.UseApItem)   { [bool]$cfg.UseApItem }   else { $false }
        $claimRw = if ($cfg -and $null -ne $cfg.ClaimReward) { [bool]$cfg.ClaimReward } else { $true }

        $cfgLines = @(
            "TARGET_LV=$tgtLv",
            "MAX_MARCHES=$maxM",
            "MAX_KM=$maxKm",
            "SAFETY_PCT=$safePct",
            ("STAY_AFTER="   + ($(if ($stayAft) { "1" } else { "0" }))),
            ("USE_VICE="     + ($(if ($useVice) { "1" } else { "0" }))),
            ("USE_AP_ITEM="  + ($(if ($useAp)   { "1" } else { "0" }))),
            ("CLAIM_REWARD=" + ($(if ($claimRw) { "1" } else { "0" })))
        )
        $cfgBody  = ($cfgLines -join "`n") + "`n"
        $flagFile = Join-Path $saveDir "autobarb.on"
        $cfgFile  = Join-Path $saveDir "autobarb_cfg.txt"
        if ($script:AutoBarbAppliedBoxes[$accName] -eq $cfgBody -and [System.IO.File]::Exists($flagFile) -and [System.IO.File]::Exists($cfgFile)) {
            return $true
        }

        Set-AsciiFileIfChanged $cfgFile $cfgBody
        Set-AsciiFileIfChanged $flagFile "1"
        $script:AutoBarbAppliedBoxes[$accName] = $cfgBody
        return $true
    } catch {
        return $false
    }
}

function Disable-BoxDirectAutoBarbSave([string]$accName) {
    $saveDir = Join-Path $AccountsRoot "$accName\save"
    if (-not [System.IO.Directory]::Exists($saveDir)) { return }
    [void]$script:AutoBarbAppliedBoxes.Remove($accName)
    foreach ($fn in @("autobarb.on", "autobarb_cfg.txt")) {
        Remove-FlagFileIfExists (Join-Path $saveDir $fn)
    }
}

function Disable-AllBoxesAutoBarb {
    foreach ($bn in (Get-AllAccountBoxNamesFast)) {
        Disable-BoxDirectAutoBarbSave $bn
    }
}

function Enable-BoxDirectAutoHarvestSave([string]$accName) {
    if (Test-IsBoxPureManualMode $accName) {
        Disable-BoxDirectAutoHarvestSave $accName
        return $false
    }
    $saveDir = Join-Path $AccountsRoot "$accName\save"
    if (-not (Test-Path $saveDir)) { return $false }
    try {
        $hFood  = if ($script:HarvestConfig -and $null -ne $script:HarvestConfig.HarvestFood)  { [bool]$script:HarvestConfig.HarvestFood }  else { $true }
        $hWood  = if ($script:HarvestConfig -and $null -ne $script:HarvestConfig.HarvestWood)  { [bool]$script:HarvestConfig.HarvestWood }  else { $true }
        $hStone = if ($script:HarvestConfig -and $null -ne $script:HarvestConfig.HarvestStone) { [bool]$script:HarvestConfig.HarvestStone } else { $true }
        $hGold  = if ($script:HarvestConfig -and $null -ne $script:HarvestConfig.HarvestGold)  { [bool]$script:HarvestConfig.HarvestGold }  else { $true }

        $anyRes   = ($hFood -or $hWood -or $hStone -or $hGold)
        $flagFile = Join-Path $saveDir "autoharvest.on"
        $sig      = "$hFood|$hWood|$hStone|$hGold"
        if ($script:AutoHarvestAppliedBoxes[$accName] -eq $sig -and ([System.IO.File]::Exists($flagFile) -eq $anyRes)) {
            return $true
        }

        if ($anyRes) {
            Set-AsciiFileIfChanged $flagFile "1"
        } else {
            Remove-FlagFileIfExists $flagFile
        }

        $resFlags = @(
            @{ Index = 1; Enabled = $hFood },
            @{ Index = 2; Enabled = $hWood },
            @{ Index = 3; Enabled = $hStone },
            @{ Index = 4; Enabled = $hGold }
        )
        foreach ($rf in $resFlags) {
            $rfPath = Join-Path $saveDir ("autoharvest_r" + $rf.Index + ".on")
            if ($rf.Enabled) {
                Set-AsciiFileIfChanged $rfPath "1"
            } else {
                Remove-FlagFileIfExists $rfPath
            }
        }

        $script:AutoHarvestAppliedBoxes[$accName] = $sig
        return $true
    } catch {
        return $false
    }
}

function Disable-BoxDirectAutoHarvestSave([string]$accName) {
    $saveDir = Join-Path $AccountsRoot "$accName\save"
    if (-not [System.IO.Directory]::Exists($saveDir)) { return }
    [void]$script:AutoHarvestAppliedBoxes.Remove($accName)
    foreach ($fn in @("autoharvest.on", "autoharvest_r1.on", "autoharvest_r2.on", "autoharvest_r3.on", "autoharvest_r4.on")) {
        Remove-FlagFileIfExists (Join-Path $saveDir $fn)
    }
}

function Disable-AllBoxesAutoHarvest {
    foreach ($bn in (Get-AllAccountBoxNamesFast)) {
        Disable-BoxDirectAutoHarvestSave $bn
    }
}

function Enable-BoxDirectAutoTrainSave([string]$accName) {
    if (Test-IsBoxPureManualMode $accName) {
        Disable-BoxDirectAutoTrainSave $accName
        return $false
    }
    $saveDir = Join-Path $AccountsRoot "$accName\save"
    if (-not (Test-Path $saveDir)) { return $false }
    try {
        $tInf    = if ($script:TrainConfig -and $null -ne $script:TrainConfig.TrainInfantry)    { [bool]$script:TrainConfig.TrainInfantry }    else { $true }
        $tArc    = if ($script:TrainConfig -and $null -ne $script:TrainConfig.TrainArcher)      { [bool]$script:TrainConfig.TrainArcher }      else { $true }
        $tCav    = if ($script:TrainConfig -and $null -ne $script:TrainConfig.TrainCavalry)     { [bool]$script:TrainConfig.TrainCavalry }     else { $true }
        $tSiege  = if ($script:TrainConfig -and $null -ne $script:TrainConfig.TrainSiege)       { [bool]$script:TrainConfig.TrainSiege }       else { $true }
        $maxTr   = if ($script:TrainConfig -and $null -ne $script:TrainConfig.PreferMaxTier)    { [bool]$script:TrainConfig.PreferMaxTier }    else { $true }
        $aHeal   = if ($script:TrainConfig -and $null -ne $script:TrainConfig.AutoHeal)         { [bool]$script:TrainConfig.AutoHeal }         else { $true }
        $hBatch  = if ($script:TrainConfig -and $null -ne $script:TrainConfig.HealBatchSize)    { [Math]::Max(0, [int]$script:TrainConfig.HealBatchSize) } else { 0 }
        $tSpd    = if ($script:TrainConfig -and $null -ne $script:TrainConfig.AutoSpeedup)      { [bool]$script:TrainConfig.AutoSpeedup }      else { $false }
        $hSpd    = if ($script:TrainConfig -and $null -ne $script:TrainConfig.AutoSpeedupHeal)  { [bool]$script:TrainConfig.AutoSpeedupHeal }  else { $false }
        $tUniv   = if ($script:TrainConfig -and $null -ne $script:TrainConfig.SpeedupUniversal) { [bool]$script:TrainConfig.SpeedupUniversal } else { $false }

        $anyTr      = ($tInf -or $tArc -or $tCav -or $tSiege -or $aHeal -or $hSpd)
        $noHealFlag = ($anyTr -and (-not $aHeal))
        $flagFile   = Join-Path $saveDir "autotrain.on"
        $healFile   = Join-Path $saveDir "autotrain_heal.on"
        $noHealFile = Join-Path $saveDir "autotrain_noheal.on"
        $sig        = "$tInf|$tArc|$tCav|$tSiege|$maxTr|$aHeal|$hBatch|$tSpd|$hSpd|$tUniv"
        if ($script:AutoTrainAppliedBoxes[$accName] -eq $sig -and ([System.IO.File]::Exists($flagFile) -eq $anyTr) -and ([System.IO.File]::Exists($healFile) -eq $aHeal) -and ([System.IO.File]::Exists($noHealFile) -eq $noHealFlag)) {
            return $true
        }

        if ($anyTr) {
            Set-AsciiFileIfChanged $flagFile "1"
        } else {
            Remove-FlagFileIfExists $flagFile
        }

        $bFlags = @(
            @{ Name = "autotrain_b1.on";       Enabled = $tInf },
            @{ Name = "autotrain_b2.on";       Enabled = $tArc },
            @{ Name = "autotrain_b3.on";       Enabled = $tCav },
            @{ Name = "autotrain_b4.on";       Enabled = $tSiege },
            @{ Name = "autotrain_heal.on";     Enabled = $aHeal },
            @{ Name = "autotrain_noheal.on";   Enabled = $noHealFlag },
            @{ Name = "autotrain_spd.on";      Enabled = $tSpd },
            @{ Name = "autotrain_spd_heal.on"; Enabled = $hSpd },
            @{ Name = "autotrain_spd_univ.on"; Enabled = $tUniv }
        )
        foreach ($bf in $bFlags) {
            $bfPath = Join-Path $saveDir $bf.Name
            if ($bf.Enabled) {
                Set-AsciiFileIfChanged $bfPath "1"
            } else {
                Remove-FlagFileIfExists $bfPath
            }
        }

        $hBatchPath = Join-Path $saveDir "autotrain_heal_batch.txt"
        if ($aHeal -and $hBatch -gt 0) {
            Set-AsciiFileIfChanged $hBatchPath "$hBatch`r`n"
        } else {
            Remove-FlagFileIfExists $hBatchPath
        }

        $t1Flag = Join-Path $saveDir "autotrain_t1.on"
        if (-not $maxTr) {
            Set-AsciiFileIfChanged $t1Flag "1"
        } else {
            Remove-FlagFileIfExists $t1Flag
        }

        $script:AutoTrainAppliedBoxes[$accName] = $sig
        return $true
    } catch {
        return $false
    }
}

function Disable-BoxDirectAutoTrainSave([string]$accName) {
    $saveDir = Join-Path $AccountsRoot "$accName\save"
    if (-not [System.IO.Directory]::Exists($saveDir)) { return }
    [void]$script:AutoTrainAppliedBoxes.Remove($accName)
    foreach ($fn in @("autotrain.on", "autotrain_t1.on", "autotrain_b1.on", "autotrain_b2.on", "autotrain_b3.on", "autotrain_b4.on", "autotrain_heal.on", "autotrain_noheal.on", "autotrain_heal_batch.txt", "autotrain_spd.on", "autotrain_spd_heal.on", "autotrain_spd_univ.on")) {
        Remove-FlagFileIfExists (Join-Path $saveDir $fn)
    }
}

function Disable-AllBoxesAutoTrain {
    foreach ($bn in (Get-AllAccountBoxNamesFast)) {
        Disable-BoxDirectAutoTrainSave $bn
    }
}

function Enable-BoxDirectAutoMarketSave([string]$accName) {
    if (Test-IsBoxPureManualMode $accName) {
        Disable-BoxDirectAutoMarketSave $accName
        return $false
    }
    $saveDir = Join-Path $AccountsRoot "$accName\save"
    if (-not (Test-Path $saveDir)) { return $false }
    try {
        [void](Enable-BoxDirectAutoTutorialSave $accName)
        $cfg = $script:MarketConfig
        $buyRss    = if ($cfg -and $null -ne $cfg.BuyWithRss)    { [bool]$cfg.BuyWithRss }    else { $true }
        $buyGem    = if ($cfg -and $null -ne $cfg.BuyWithGem)    { [bool]$cfg.BuyWithGem }    else { $false }
        $freeRef   = if ($cfg -and $null -ne $cfg.FreeRefresh)   { [bool]$cfg.FreeRefresh }   else { $true }
        $useFood   = if ($cfg -and $null -ne $cfg.UseFood)       { [bool]$cfg.UseFood }       else { $true }
        $useWood   = if ($cfg -and $null -ne $cfg.UseWood)       { [bool]$cfg.UseWood }       else { $true }
        $useStone  = if ($cfg -and $null -ne $cfg.UseStone)      { [bool]$cfg.UseStone }      else { $true }
        $useCoin   = if ($cfg -and $null -ne $cfg.UseCoin)       { [bool]$cfg.UseCoin }       else { $true }
        $minGemRes = if ($cfg -and $null -ne $cfg.MinGemReserve) { [Math]::Max(0, [int]$cfg.MinGemReserve) } else { 5000 }

        $cfgLines = New-Object System.Collections.Generic.List[string]
        $cfgLines.Add("BUY_RSS=" + ($(if ($buyRss) { "1" } else { "0" })))
        $cfgLines.Add("BUY_GEM=" + ($(if ($buyGem) { "1" } else { "0" })))
        $cfgLines.Add("FREE_REFRESH=" + ($(if ($freeRef) { "1" } else { "0" })))
        $cfgLines.Add("USE_FOOD=" + ($(if ($useFood) { "1" } else { "0" })))
        $cfgLines.Add("USE_WOOD=" + ($(if ($useWood) { "1" } else { "0" })))
        $cfgLines.Add("USE_STONE=" + ($(if ($useStone) { "1" } else { "0" })))
        $cfgLines.Add("USE_COIN=" + ($(if ($useCoin) { "1" } else { "0" })))
        $cfgLines.Add("MIN_GEM_RESERVE=" + $minGemRes)

        $anyGroupActive = $false
        foreach ($gd in $script:MarketGroupDefs) {
            $code   = [string]$gd.Code
            $catIdx = [int]$gd.CatIdx
            $rMode  = [int]$gd.DefRssMode
            $gMode  = [int]$gd.DefGemMode
            if ($cfg -and $cfg.Groups -and $cfg.Groups.ContainsKey($code)) {
                $gn = $cfg.Groups[$code]
                if ($null -ne $gn.RssMode) { $rMode = [Math]::Max(0, [Math]::Min(2, [int]$gn.RssMode)) }
                if ($null -ne $gn.GemMode) { $gMode = [Math]::Max(0, [Math]::Min(2, [int]$gn.GemMode)) }
            }
            if (($buyRss -and $rMode -gt 0) -or ($buyGem -and $gMode -gt 0)) {
                $anyGroupActive = $true
            }
            $cfgLines.Add(("CAT={0}:{1}:{2}" -f $catIdx, $rMode, $gMode))
        }

        if ($script:MarketBuffFamilies) {
            foreach ($bf in $script:MarketBuffFamilies) {
                $bk = [string]$bf.Key
                $capVal = [int]$bf.DefCap
                if ($cfg -and $cfg.BuffCaps -and $cfg.BuffCaps.ContainsKey($bk)) {
                    $capVal = [Math]::Max(0, [Math]::Min(999, [int]$cfg.BuffCaps[$bk]))
                }
                if ($bf.Ids -and $bf.Ids.Count -gt 0) {
                    $idCsv = (@($bf.Ids | ForEach-Object { [int]$_ }) -join ",")
                    $cfgLines.Add(("CAP_GRP={0}:{1}" -f $idCsv, $capVal))
                }
            }
        }

        $cfgBody  = ($cfgLines -join "`n") + "`n"
        $flagFile = Join-Path $saveDir "automarket.on"
        $cfgFile  = Join-Path $saveDir "automarket_cfg.txt"
        $tmpFile  = $cfgFile + ".tmp"
        $anyActive = ($anyGroupActive -or $freeRef)

        if ($script:AutoMarketAppliedBoxes[$accName] -eq $cfgBody -and ([System.IO.File]::Exists($flagFile) -eq $anyActive) -and [System.IO.File]::Exists($cfgFile)) {
            return $true
        }

        $curMktBody = if ([System.IO.File]::Exists($cfgFile)) { try { [System.IO.File]::ReadAllText($cfgFile, [System.Text.Encoding]::ASCII) } catch { "" } } else { "" }
        if ($curMktBody -cne $cfgBody) {
            [System.IO.File]::WriteAllText($tmpFile, $cfgBody, [System.Text.Encoding]::ASCII)
            try {
                Move-Item -Path $tmpFile -Destination $cfgFile -Force
            } catch {
                [System.IO.File]::WriteAllText($cfgFile, $cfgBody, [System.Text.Encoding]::ASCII)
                Remove-FlagFileIfExists $tmpFile
            }
        }

        if ($anyActive) {
            Set-AsciiFileIfChanged $flagFile "1"
        } else {
            Remove-FlagFileIfExists $flagFile
        }

        $script:AutoMarketAppliedBoxes[$accName] = $cfgBody
        return $true
    } catch {
        return $false
    }
}

function Disable-BoxDirectAutoMarketSave([string]$accName) {
    $saveDir = Join-Path $AccountsRoot "$accName\save"
    if (-not [System.IO.Directory]::Exists($saveDir)) { return }
    [void]$script:AutoMarketAppliedBoxes.Remove($accName)
    foreach ($fn in @("automarket.on", "automarket_cfg.txt", "automarket_cfg.txt.tmp")) {
        Remove-FlagFileIfExists (Join-Path $saveDir $fn)
    }
}

function Disable-AllBoxesAutoMarket {
    foreach ($bn in (Get-AllAccountBoxNamesFast)) {
        Disable-BoxDirectAutoMarketSave $bn
    }
}

$script:AutoEventAppliedBoxes = [hashtable]::Synchronized(@{})

function Enable-BoxDirectAutoEventSave([string]$accName) {
    if (Test-IsBoxPureManualMode $accName) {
        Disable-BoxDirectAutoEventSave $accName
        return $false
    }
    $saveDir = Join-Path $AccountsRoot "$accName\save"
    if (-not [System.IO.Directory]::Exists($saveDir)) { return $false }
    try {
        [void](Enable-BoxDirectAutoTutorialSave $accName)
        $flagFile = Join-Path $saveDir "autoevent.on"
        if ($script:AutoEventAppliedBoxes[$accName] -eq $true -and [System.IO.File]::Exists($flagFile)) {
            return $true
        }
        Set-AsciiFileIfChanged $flagFile "1"
        $script:AutoEventAppliedBoxes[$accName] = $true
        return $true
    } catch {
        return $false
    }
}

function Disable-BoxDirectAutoEventSave([string]$accName) {
    $saveDir = Join-Path $AccountsRoot "$accName\save"
    if (-not [System.IO.Directory]::Exists($saveDir)) { return }
    [void]$script:AutoEventAppliedBoxes.Remove($accName)
    Remove-FlagFileIfExists (Join-Path $saveDir "autoevent.on")
}

function Disable-AllBoxesAutoEvent {
    foreach ($bn in (Get-AllAccountBoxNamesFast)) {
        Disable-BoxDirectAutoEventSave $bn
    }
}

$script:AutoUseAppliedBoxes = [hashtable]::Synchronized(@{})

function Enable-BoxDirectAutoUseSave([string]$accName) {
    if (Test-IsBoxPureManualMode $accName) {
        Disable-BoxDirectAutoUseSave $accName
        return $false
    }
    $saveDir = Join-Path $AccountsRoot "$accName\save"
    if (-not (Test-Path $saveDir)) { return $false }
    try {
        [void](Enable-BoxDirectAutoTutorialSave $accName)
        $c = $script:AutoUseConfig
        $vChest     = if ($c -and $null -ne $c.UseChest)        { if ($c.UseChest)        { "1" } else { "0" } } else { "1" }
        $vResSelect = if ($c -and $null -ne $c.UseSelectResBox) { if ($c.UseSelectResBox) { "1" } else { "0" } } else { "1" }
        $vResBox    = if ($c -and $null -ne $c.UseResPackBox)   { if ($c.UseResPackBox)   { "1" } else { "0" } } else { "1" }
        $vResChest  = if ($c -and $null -ne $c.UseResChest)     { if ($c.UseResChest)     { "1" } else { "0" } } else { "1" }
        $vKeySilver = if ($c -and $null -ne $c.UseSilverKey)    { if ($c.UseSilverKey)    { "1" } else { "0" } } else { "1" }
        $vKeyGold   = if ($c -and $null -ne $c.UseGoldKey)      { if ($c.UseGoldKey)      { "1" } else { "0" } } else { "1" }
        $vFood      = if ($c -and $null -ne $c.UseFood)         { if ($c.UseFood)         { "1" } else { "0" } } else { "1" }
        $vWood      = if ($c -and $null -ne $c.UseWood)         { if ($c.UseWood)         { "1" } else { "0" } } else { "1" }
        $vStone     = if ($c -and $null -ne $c.UseStone)        { if ($c.UseStone)        { "1" } else { "0" } } else { "1" }
        $vGold      = if ($c -and $null -ne $c.UseGold)         { if ($c.UseGold)         { "1" } else { "0" } } else { "1" }
        $vGem       = if ($c -and $null -ne $c.UseGem)          { if ($c.UseGem)          { "1" } else { "0" } } else { "1" }
        $vB2        = if ($c -and $null -ne $c.UseBuilder2)     { if ($c.UseBuilder2)     { "1" } else { "0" } } else { "1" }
        $vVip       = if ($c -and $null -ne $c.UseVip)          { if ($c.UseVip)          { "1" } else { "0" } } else { "1" }
        $vGather    = if ($c -and $null -ne $c.BuffGather)      { if ($c.BuffGather)      { "1" } else { "0" } } else { "1" }
        $vPFood     = if ($c -and $null -ne $c.BuffProdFood)    { if ($c.BuffProdFood)    { "1" } else { "0" } } else { "0" }
        $vPWood     = if ($c -and $null -ne $c.BuffProdWood)    { if ($c.BuffProdWood)    { "1" } else { "0" } } else { "0" }
        $vPStone    = if ($c -and $null -ne $c.BuffProdStone)   { if ($c.BuffProdStone)   { "1" } else { "0" } } else { "0" }
        $vPGold     = if ($c -and $null -ne $c.BuffProdGold)    { if ($c.BuffProdGold)    { "1" } else { "0" } } else { "0" }
        $vShield    = if ($c -and $null -ne $c.BuffShield)      { if ($c.BuffShield)      { "1" } else { "0" } } else { "0" }
        $vAtk       = if ($c -and $null -ne $c.BuffAttack)      { if ($c.BuffAttack)      { "1" } else { "0" } } else { "0" }
        $vDef       = if ($c -and $null -ne $c.BuffDefense)     { if ($c.BuffDefense)     { "1" } else { "0" } } else { "0" }
        $vCap       = if ($c -and $null -ne $c.BuffArmyCap)     { if ($c.BuffArmyCap)     { "1" } else { "0" } } else { "0" }
        $vAntiScout = if ($c -and $null -ne $c.BuffAntiScout)   { if ($c.BuffAntiScout)   { "1" } else { "0" } } else { "0" }

        $cfgLine = "CHEST=$vChest,RES_SELECT=$vResSelect,RES_BOX=$vResBox,RES_CHEST=$vResChest,KEY_SILVER=$vKeySilver,KEY_GOLD=$vKeyGold,FOOD=$vFood,WOOD=$vWood,STONE=$vStone,GOLD=$vGold,GEM=$vGem,B_BUILDER2=$vB2,B_VIP=$vVip,B_GATHER=$vGather,B_PFOOD=$vPFood,B_PWOOD=$vPWood,B_PSTONE=$vPStone,B_PGOLD=$vPGold,B_SHIELD=$vShield,B_ATK=$vAtk,B_DEF=$vDef,B_CAP=$vCap,B_ANTISCOUT=$vAntiScout"
        $flagFile = Join-Path $saveDir "autouse.on"
        $cfgFile  = Join-Path $saveDir "autouse_cfg.txt"
        if ($script:AutoUseAppliedBoxes[$accName] -eq $cfgLine -and [System.IO.File]::Exists($flagFile) -and [System.IO.File]::Exists($cfgFile)) {
            return $true
        }
        Set-AsciiFileIfChanged $cfgFile ($cfgLine + "`r`n")
        Set-AsciiFileIfChanged $flagFile "1"
        $script:AutoUseAppliedBoxes[$accName] = $cfgLine
        return $true
    } catch {
        return $false
    }
}

function Disable-BoxDirectAutoUseSave([string]$accName) {
    $saveDir = Join-Path $AccountsRoot "$accName\save"
    if (-not [System.IO.Directory]::Exists($saveDir)) { return }
    [void]$script:AutoUseAppliedBoxes.Remove($accName)
    foreach ($fn in @("autouse.on", "autouse_cfg.txt")) {
        Remove-FlagFileIfExists (Join-Path $saveDir $fn)
    }
}

function Disable-AllBoxesAutoUse {
    foreach ($bn in (Get-AllAccountBoxNamesFast)) {
        Disable-BoxDirectAutoUseSave $bn
    }
}

function Enable-BoxDirectAutoRotateSave([string]$accName) {
    if (Test-IsBoxPureManualMode $accName) {
        Disable-BoxDirectAutoRotateSave $accName
        return $false
    }
    $saveDir = Join-Path $AccountsRoot "$accName\save"
    if (-not [System.IO.Directory]::Exists($saveDir)) { return $false }
    try {
        Set-AsciiFileIfChanged (Join-Path $saveDir "autorotate.on") "1"
        return $true
    } catch {
        return $false
    }
}

function Disable-BoxDirectAutoRotateSave([string]$accName) {
    $saveDir = Join-Path $AccountsRoot "$accName\save"
    if (-not [System.IO.Directory]::Exists($saveDir)) { return }
    Remove-FlagFileIfExists (Join-Path $saveDir "autorotate.on")
}

function Sync-AllBoxesAutoRotateSave([bool]$enabled) {
    foreach ($bn in (Get-AllAccountBoxNamesFast)) {
        if (Test-IsBoxPureManualMode $bn) {
            Disable-BoxDirectAutoRotateSave $bn
        } elseif ($enabled) {
            [void](Enable-BoxDirectAutoRotateSave $bn)
        } else {
            Disable-BoxDirectAutoRotateSave $bn
        }
    }
}

function Sync-BoxAutoFarmHarvestSave([string]$accName, [bool]$enabled) {
    if (-not $accName) { return }
    if (Test-IsBoxPureManualMode $accName) {
        Disable-BoxDirectAutoFarmSave $accName
        Disable-BoxDirectAutoHarvestSave $accName
        return $false
    }
    if ($enabled) {
        $fEn = if ($script:FarmConfig    -and $null -ne $script:FarmConfig.Enabled)    { [bool]$script:FarmConfig.Enabled }    else { $true }
        $hEn = if ($script:HarvestConfig -and $null -ne $script:HarvestConfig.Enabled) { [bool]$script:HarvestConfig.Enabled } else { $true }
        if ((-not $fEn) -and (-not $hEn)) { $fEn = $true }
        if ($fEn) { [void](Enable-BoxDirectAutoFarmSave $accName) } else { Disable-BoxDirectAutoFarmSave $accName }
        if ($hEn) { [void](Enable-BoxDirectAutoHarvestSave $accName) } else { Disable-BoxDirectAutoHarvestSave $accName }
    } else {
        Disable-BoxDirectAutoFarmSave $accName
        Disable-BoxDirectAutoHarvestSave $accName
    }
}

function Sync-AllBoxesAutoFarmHarvestSave([bool]$enabled) {
    foreach ($bn in (Get-AllAccountBoxNamesFast)) {
        if (Test-IsBoxPureManualMode $bn) {
            Disable-BoxDirectAutoFarmSave $bn
            Disable-BoxDirectAutoHarvestSave $bn
        } else {
            Sync-BoxAutoFarmHarvestSave $bn $enabled
        }
    }
}

function Sync-BoxAutoUseGiftSave([string]$accName, [bool]$enabled) {
    if (-not $accName) { return }
    if (Test-IsBoxPureManualMode $accName) {
        Disable-BoxDirectAutoGiftSave $accName
        Disable-BoxDirectAutoUseSave $accName
        return $false
    }
    if ($enabled) {
        $uEn = if ($script:AutoUseConfig -and $null -ne $script:AutoUseConfig.Enabled) { [bool]$script:AutoUseConfig.Enabled } else { $true }
        $gEn = if ($script:GiftConfig    -and $null -ne $script:GiftConfig.Enabled)    { [bool]$script:GiftConfig.Enabled }    else { $true }
        if ((-not $uEn) -and (-not $gEn)) { $uEn = $true }
        if ($gEn) { [void](Enable-BoxDirectAutoGiftSave $accName) } else { Disable-BoxDirectAutoGiftSave $accName }
        if ($uEn) { [void](Enable-BoxDirectAutoUseSave $accName) } else { Disable-BoxDirectAutoUseSave $accName }
    } else {
        Disable-BoxDirectAutoGiftSave $accName
        Disable-BoxDirectAutoUseSave $accName
    }
}

function Sync-AllBoxesAutoUseGiftSave([bool]$enabled) {
    foreach ($bn in (Get-AllAccountBoxNamesFast)) {
        if (Test-IsBoxPureManualMode $bn) {
            Disable-BoxDirectAutoGiftSave $bn
            Disable-BoxDirectAutoUseSave $bn
        } else {
            Sync-BoxAutoUseGiftSave $bn $enabled
        }
    }
}

function Sync-BoxAutoFogCaveSave([string]$accName, [bool]$enabled) {
    if (-not $accName) { return }
    if (Test-IsBoxPureManualMode $accName) {
        Disable-BoxDirectAutoFogSave $accName
        Disable-BoxDirectAutoCaveSave $accName
        return $false
    }
    if ($enabled) {
        $sEn = if ($script:ScoutConfig -and $null -ne $script:ScoutConfig.Enabled) { [bool]$script:ScoutConfig.Enabled } else { $true }
        $cEn = if ($script:CaveConfig  -and $null -ne $script:CaveConfig.Enabled)  { [bool]$script:CaveConfig.Enabled }  else { $true }
        if ((-not $sEn) -and (-not $cEn)) { $sEn = $true }
        if ($sEn) { [void](Enable-BoxDirectAutoFogSave $accName) } else { Disable-BoxDirectAutoFogSave $accName }
        if ($cEn) { [void](Enable-BoxDirectAutoCaveSave $accName) } else { Disable-BoxDirectAutoCaveSave $accName }
    } else {
        Disable-BoxDirectAutoFogSave $accName
        Disable-BoxDirectAutoCaveSave $accName
    }
}

function Sync-AllBoxesAutoFogCaveSave([bool]$enabled) {
    foreach ($bn in (Get-AllAccountBoxNamesFast)) {
        if (Test-IsBoxPureManualMode $bn) {
            Disable-BoxDirectAutoFogSave $bn
            Disable-BoxDirectAutoCaveSave $bn
        } else {
            Sync-BoxAutoFogCaveSave $bn $enabled
        }
    }
}

function Get-ActiveAutomationFeatureState([hashtable]$uiOverrides = $null) {
    $readUi = {
        param([string]$varName)
        $v = Get-Variable -Name $varName -ValueOnly -ErrorAction SilentlyContinue
        return [bool]($null -ne $v -and $v.Checked)
    }
    $resolveSimple = {
        param([string]$directKey, [string]$uiKey, [string]$varName)
        if ($uiOverrides -and $uiOverrides.ContainsKey($directKey)) { return [bool]$uiOverrides[$directKey] }
        if ($uiOverrides -and $uiOverrides.ContainsKey($uiKey))     { return [bool]$uiOverrides[$uiKey] }
        return (& $readUi $varName)
    }

    $farmUiOn    = if ($uiOverrides -and $uiOverrides.ContainsKey("AutoFarm"))       { [bool]$uiOverrides["AutoFarm"] }       else { (& $readUi "chkAutoFarm") }
    $useUiOn     = if ($uiOverrides -and $uiOverrides.ContainsKey("AutoUse"))        { [bool]$uiOverrides["AutoUse"] }        else { (& $readUi "chkAutoUse") }
    $fogCaveUiOn = if ($uiOverrides -and $uiOverrides.ContainsKey("ExploreFogCave")) { [bool]$uiOverrides["ExploreFogCave"] } else { (& $readUi "chkExploreFogCave") }

    $farmSubOn    = if ($script:FarmConfig    -and $null -ne $script:FarmConfig.Enabled)    { [bool]$script:FarmConfig.Enabled }    else { $true }
    $harvestSubOn = if ($script:HarvestConfig -and $null -ne $script:HarvestConfig.Enabled) { [bool]$script:HarvestConfig.Enabled } else { $true }
    $useSubOn     = if ($script:AutoUseConfig -and $null -ne $script:AutoUseConfig.Enabled) { [bool]$script:AutoUseConfig.Enabled } else { $true }
    $giftSubOn    = if ($script:GiftConfig    -and $null -ne $script:GiftConfig.Enabled)    { [bool]$script:GiftConfig.Enabled }    else { $true }
    $fogSubOn     = if ($script:ScoutConfig   -and $null -ne $script:ScoutConfig.Enabled)   { [bool]$script:ScoutConfig.Enabled }   else { $true }
    $caveSubOn    = if ($script:CaveConfig    -and $null -ne $script:CaveConfig.Enabled)    { [bool]$script:CaveConfig.Enabled }    else { $true }

    $hasFarmOvr    = ($uiOverrides -and $uiOverrides.ContainsKey("Farm"))
    $hasHarvestOvr = ($uiOverrides -and $uiOverrides.ContainsKey("Harvest"))
    $effFarm       = if ($hasFarmOvr)    { [bool]$uiOverrides["Farm"] }    else { ($farmUiOn -and $farmSubOn) }
    $effHarvest    = if ($hasHarvestOvr) { [bool]$uiOverrides["Harvest"] } else { ($farmUiOn -and $harvestSubOn) }
    if ($farmUiOn -and (-not $hasFarmOvr) -and (-not $hasHarvestOvr) -and (-not $farmSubOn) -and (-not $harvestSubOn)) {
        $effFarm = $true
    }

    $hasUseOvr  = ($uiOverrides -and $uiOverrides.ContainsKey("Use"))
    $hasGiftOvr = ($uiOverrides -and $uiOverrides.ContainsKey("Gift"))
    $effUse     = if ($hasUseOvr)  { [bool]$uiOverrides["Use"] }  else { ($useUiOn -and $useSubOn) }
    $effGift    = if ($hasGiftOvr) { [bool]$uiOverrides["Gift"] } else { ($useUiOn -and $giftSubOn) }
    if ($useUiOn -and (-not $hasUseOvr) -and (-not $hasGiftOvr) -and (-not $useSubOn) -and (-not $giftSubOn)) {
        $effUse = $true
    }

    $hasFogOvr  = ($uiOverrides -and $uiOverrides.ContainsKey("Fog"))
    $hasCaveOvr = ($uiOverrides -and $uiOverrides.ContainsKey("Cave"))
    $effFog     = if ($hasFogOvr)  { [bool]$uiOverrides["Fog"] }  else { ($fogCaveUiOn -and $fogSubOn) }
    $effCave    = if ($hasCaveOvr) { [bool]$uiOverrides["Cave"] } else { ($fogCaveUiOn -and $caveSubOn) }
    if ($fogCaveUiOn -and (-not $hasFogOvr) -and (-not $hasCaveOvr) -and (-not $fogSubOn) -and (-not $caveSubOn)) {
        $effFog = $true
    }

    return @{
        Fog       = $effFog
        Cave      = $effCave
        Farm      = $effFarm
        Harvest   = $effHarvest
        Barb      = (& $resolveSimple "Barb"      "AutoBarb"      "chkAutoBarb")
        Train     = (& $resolveSimple "Train"     "AutoTrain"     "chkAutoTrain")
        Build     = (& $resolveSimple "Build"     "AutoBuild"     "chkAutoBuild")
        Research  = (& $resolveSimple "Research"  "AutoResearch"  "chkAutoResearch")
        Commander = (& $resolveSimple "Commander" "AutoCommander" "chkAutoCommander")
        Rift      = (& $resolveSimple "Rift"      "AutoRift"      "chkAutoRift")
        Gift          = $effGift
        Alliance      = (& $resolveSimple "Alliance"      "AutoAlliance"      "chkAutoAlliance")
        AllianceBuild = (& $resolveSimple "AllianceBuild" "AutoAllianceBuild" "chkAutoAllianceBuild")
        Clan          = (& $resolveSimple "Clan"          "AutoClan"          "chkAutoClan")
        Market    = (& $resolveSimple "Market"    "AutoMarket"    "chkAutoMarket")
        Use       = $effUse
        Event     = (& $resolveSimple "Event"     "AutoEvent"     "chkAutoEvent")
        Rotate    = (& $resolveSimple "Rotate"    "RotateChars"   "chkRotateChars")
    }
}

function Sync-BoxAllAutomationFlags {
    param(
        [string]$accName,
        [hashtable]$featureStates = $null,
        [bool]$initializeScoutOnStart = $false,
        [bool]$rotateFallbackFromSysOpt = $false,
        $preloadedMeta = $null,
        $preloadedClanGroups = $null,
        $preloadedAlliBuildAllowMap = $null
    )
    if (-not $accName) { return }
    if (Test-IsBoxPureManualMode $accName) {
        Disable-BoxAllPureManualAutomationFlags $accName
        return $false
    }
    $st = Get-ActiveAutomationFeatureState $featureStates
    $wantRot = [bool]$st.Rotate
    if ($rotateFallbackFromSysOpt -and ($script:SysOptConfig -and $script:SysOptConfig.RotateCharacters)) {
        $wantRot = $true
    }
    $orchVar = Get-Variable -Name "Orch" -ValueOnly -ErrorAction SilentlyContinue
    if ($orchVar -and $orchVar.OnboardingOneShot) {
        $wantRot = $false
    }

    $metaSync = if ($null -ne $preloadedMeta) { $preloadedMeta } elseif (Get-Command Get-AccountMeta -ErrorAction SilentlyContinue) { Get-AccountMeta } else { $null }

    [void](Enable-BoxDirectAutoTutorialSave $accName)
    if ($wantRot) { [void](Enable-BoxDirectAutoRotateSave $accName) } else { Disable-BoxDirectAutoRotateSave $accName }

    if ($st.Fog) {
        if ($initializeScoutOnStart -and (Get-Command Initialize-BoxScoutState -ErrorAction SilentlyContinue)) {
            [void](Initialize-BoxScoutState $accName)
        } else {
            [void](Enable-BoxDirectAutoFogSave $accName)
        }
    } else {
        Disable-BoxDirectAutoFogSave $accName
    }

    if ($st.Cave)      { [void](Enable-BoxDirectAutoCaveSave $accName) }                    else { Disable-BoxDirectAutoCaveSave $accName }
    if ($st.Farm)      { [void](Enable-BoxDirectAutoFarmSave $accName) }                    else { Disable-BoxDirectAutoFarmSave $accName }
    if ($st.Harvest)   { [void](Enable-BoxDirectAutoHarvestSave $accName) }                 else { Disable-BoxDirectAutoHarvestSave $accName }
    if ($st.Barb)      { [void](Enable-BoxDirectAutoBarbSave $accName) }                    else { Disable-BoxDirectAutoBarbSave $accName }
    if ($st.Train)     { [void](Enable-BoxDirectAutoTrainSave $accName) }                   else { Disable-BoxDirectAutoTrainSave $accName }
    if ($st.Build)     { [void](Enable-BoxDirectAutoBuildSave $accName) }                   else { Disable-BoxDirectAutoBuildSave $accName }
    if ($st.Research)  { [void](Enable-BoxDirectAutoResearchSave $accName) }                else { Disable-BoxDirectAutoResearchSave $accName }
    if ($st.Commander) { [void](Enable-BoxDirectAutoCommanderSave $accName $metaSync) }     else { Disable-BoxDirectAutoCommanderSave $accName }
    if ($st.Rift)      { [void](Enable-BoxDirectAutoRiftSave $accName) }                    else { Disable-BoxDirectAutoRiftSave $accName }
    if ($st.Gift)      { [void](Enable-BoxDirectAutoGiftSave $accName) }                    else { Disable-BoxDirectAutoGiftSave $accName }
    if ($st.Alliance)  { [void](Enable-BoxDirectAutoAllianceSave $accName) }                else { Disable-BoxDirectAutoAllianceSave $accName }
    if ($st.AllianceBuild) {
        $acAb = if ($null -ne $preloadedAlliBuildAllowMap) {
            [bool]($preloadedAlliBuildAllowMap.ContainsKey($accName) -and $preloadedAlliBuildAllowMap[$accName])
        } else { $null }
        [void](Enable-BoxDirectAutoAllianceBuildSave $accName $acAb)
    } else {
        Disable-BoxDirectAutoAllianceBuildSave $accName
    }

    if ($st.Clan) {
        if ($null -ne $preloadedClanGroups -or (Get-Command Get-ClanServerGroups -ErrorAction SilentlyContinue)) {
            try {
                $cGrps = if ($null -ne $preloadedClanGroups) { $preloadedClanGroups } else { Get-ClanServerGroups $false }
                foreach ($srv in $cGrps.Keys) {
                    $g = $cGrps[$srv]
                    foreach ($b in $g.Boxes) {
                        if ($b.BoxName -eq $accName) {
                            $rStr = if ($accName -eq $g.LeaderBox) { "LEADER" } else { "MEMBER" }
                            $inv  = if ($rStr -eq "LEADER") { $g.InvitePidsCsv } else { "" }
                            [void](Enable-BoxDirectAutoClanSave $accName $rStr $g.AllianceId $inv)
                            break
                        }
                    }
                }
            } catch {}
        } else {
            [void](Enable-BoxDirectAutoClanSave $accName)
        }
    } else {
        Disable-BoxDirectAutoClanSave $accName
    }

    if ($st.Market) { [void](Enable-BoxDirectAutoMarketSave $accName) } else { Disable-BoxDirectAutoMarketSave $accName }
    if ($st.Use)    { [void](Enable-BoxDirectAutoUseSave $accName) }    else { Disable-BoxDirectAutoUseSave $accName }
    if ($st.Event)  { [void](Enable-BoxDirectAutoEventSave $accName) }  else { Disable-BoxDirectAutoEventSave $accName }

    if (Get-Command Test-IsBoxAssignedToActiveOrder -ErrorAction SilentlyContinue) {
        $hasActiveOrd = $false
        try { $hasActiveOrd = [bool](Test-IsBoxAssignedToActiveOrder $accName) } catch { $hasActiveOrd = $false }
        if (-not $hasActiveOrd) {
            Disable-BoxDirectAutoOrderSave $accName
        } elseif (Get-Command Get-ActiveOrderForBox -ErrorAction SilentlyContinue) {
            try {
                $actOrdSync = Get-ActiveOrderForBox $accName
                if ($null -ne $actOrdSync) {
                    $saveDirOrdChk = Join-Path $AccountsRoot "$accName\save"
                    $onOrdChk  = Join-Path $saveDirOrdChk "autoorder.on"
                    $cfgOrdChk = Join-Path $saveDirOrdChk "autoorder_cfg.txt"
                    if ((-not [System.IO.File]::Exists($onOrdChk)) -or (-not [System.IO.File]::Exists($cfgOrdChk))) {
                        $bpMatch = $null
                        if ($actOrdSync.PerBoxDetails) {
                            foreach ($bpItem in @($actOrdSync.PerBoxDetails)) {
                                if ($bpItem -and [string]$bpItem.Box -ieq $accName) { $bpMatch = $bpItem; break }
                            }
                        }
                        if ($null -ne $bpMatch) {
                            [void](Sync-BoxDirectAutoOrderSave $accName $actOrdSync $bpMatch)
                        }
                    }
                }
            } catch {}
        }
    }

    try {
        $saveDirSync = Join-Path $AccountsRoot "$accName\save"
        if ([System.IO.Directory]::Exists($saveDirSync)) {
            $pauseOnPath = Join-Path $saveDirSync "pause_tasks.on"
            $isPausedMeta = $false
            if ($metaSync -and $metaSync.ContainsKey($accName)) {
                $enSync = if (Get-Command Ensure-AccountMetaEntry -ErrorAction SilentlyContinue) {
                    Ensure-AccountMetaEntry $metaSync $accName
                } else {
                    $metaSync[$accName]
                }
                if ($enSync -and $null -ne $enSync.TasksPaused) {
                    $isPausedMeta = [bool]$enSync.TasksPaused
                }
            }
            if ($isPausedMeta) {
                Set-AsciiFileIfChanged $pauseOnPath "1"
            } else {
                Remove-FlagFileIfExists $pauseOnPath
            }
        }
    } catch {}
}

function Sync-BoxTasksPausedFlag([string]$accName, [bool]$paused) {
    if (-not $accName) { return $false }
    $accDir = Join-Path $AccountsRoot $accName
    if (-not [System.IO.Directory]::Exists($accDir)) { return $false }
    $saveDir = Join-Path $accDir "save"
    try {
        if (-not [System.IO.Directory]::Exists($saveDir)) {
            New-Item -ItemType Directory -Path $saveDir -Force | Out-Null
        }
        if ((Get-Command Get-AccountMeta -ErrorAction SilentlyContinue) -and (Get-Command Save-AccountMeta -ErrorAction SilentlyContinue)) {
            $meta = Get-AccountMeta
            $entry = if (Get-Command Ensure-AccountMetaEntry -ErrorAction SilentlyContinue) {
                Ensure-AccountMetaEntry $meta $accName
            } else {
                $meta[$accName]
            }
            if ($null -ne $entry) {
                $entry.TasksPaused = $paused
                $meta[$accName] = $entry
                Save-AccountMeta $meta
            }
        }
        $flagFile = Join-Path $saveDir "pause_tasks.on"
        if ($paused) {
            Set-AsciiFileIfChanged $flagFile "1"
        } else {
            Remove-FlagFileIfExists $flagFile
            Sync-BoxAllAutomationFlags $accName
        }
        return $true
    } catch {
        return $false
    }
}

function Build-RoKBoxFlagPlanForFeature {
    param(
        [string]$BoxName,
        [string]$Feature,
        [bool]$Enabled,
        [hashtable]$StateMap,
        $MetaMap = $null,
        $ClanGroups = $null,
        [bool]$AssumeManual = $false,
        [bool]$AssumeNormal = $false,
        [bool]$DeferWin32Bytes = $false,
        $AlliBuildAllowMap = $null
    )
    $saveDir = Join-Path $AccountsRoot "$BoxName\save"
    $isManual = if ($AssumeNormal) { $false } elseif ($AssumeManual) { $true } else { Test-IsBoxPureManualMode $BoxName }
    $wPaths = New-Object System.Collections.Generic.List[string]
    $wTexts = New-Object System.Collections.Generic.List[string]
    $wBinPaths = New-Object System.Collections.Generic.List[string]
    $wBins = New-Object System.Collections.Generic.List[byte[]]
    $dPaths = New-Object System.Collections.Generic.List[string]
    $fogMode = 0
    $fogBytes = $null
    $wantScoutQ = $false

    if ($isManual) {
        foreach ($fn in @(
            "autotut.on", "autoserver.cfg", "autociv.cfg", "autorotate.on",
            "autobuild.on", "autobuild_pre.on", "autobuild_new.on", "autobuild_help.on", "autospeedup.on", "autospeedup_cfg.txt",
            "autoresearch.on", "autocommander.on", "autorift.on", "autorift_push.on",
            "autogift.on", "autogift_cfg.marker", "autogift_c1.on", "autogift_c2.on", "autogift_c3.on", "autogift_c4.on", "autogift_c5.on", "autogift_c6.on",
            "autoalliance.on", "autoalli_build.on", "autoalli_build_cfg.txt", "autoclan.on", "autocave.on", "autocave_cfg.txt", "autocave_cfg.txt.tmp", "autocave_r1.on", "autocave_r2.on", "autocave_r3.on",
            "autofog.on", "autofarm.on", "autofarm_alliance.on", "autofarm_territory.on", "autofarm_cfg.txt", "autofarm_r1.on", "autofarm_r2.on", "autofarm_r3.on", "autofarm_r4.on",
            "autobarb.on", "autobarb_cfg.txt", "autoharvest.on", "autoharvest_r1.on", "autoharvest_r2.on", "autoharvest_r3.on", "autoharvest_r4.on",
            "autotrain.on", "autotrain_t1.on", "autotrain_b1.on", "autotrain_b2.on", "autotrain_b3.on", "autotrain_b4.on", "autotrain_heal.on", "autotrain_noheal.on", "autotrain_heal_batch.txt", "autotrain_spd.on", "autotrain_spd_heal.on", "autotrain_spd_univ.on",
            "automarket.on", "automarket_cfg.txt", "automarket_cfg.txt.tmp", "autouse.on", "autouse_cfg.txt", "autoevent.on"
        )) { [void]$dPaths.Add($fn) }
        for ($lv = 2; $lv -le 25; $lv++) { [void]$dPaths.Add(("autobuild_lv" + $lv + ".on")) }
        $fogMode = -1
        if (-not $DeferWin32Bytes) {
            $fogBytes = [RoKWin32]::BuildStayAfterBattleSaveBytes($true, $false)
        }
    } else {
        $addWrite = { param([string]$f, [string]$c) [void]$wPaths.Add($f); [void]$wTexts.Add($c) }
        $addDel = { param([string]$f) [void]$dPaths.Add($f) }
        $effFeat = if ($Feature) { $Feature } else { "All" }

        $doAll = ($effFeat -ieq "All")
        if ($doAll) {
            & $addWrite "autotut.on" "1"
            if ($StateMap.Rotate) { & $addWrite "autorotate.on" "1" } else { & $addDel "autorotate.on" }
        }

        if ($effFeat -ieq "Tutorial") {
            if ($Enabled) { & $addWrite "autotut.on" "1" } else { & $addDel "autotut.on" }
        }
        if ($effFeat -ieq "Rotate") {
            if ($Enabled) { & $addWrite "autorotate.on" "1" } else { & $addDel "autorotate.on" }
        }
        if ($doAll -or $effFeat -ieq "Fog" -or $effFeat -ieq "FogCave") {
            $wantFog = if ($doAll) { [bool]$StateMap.Fog } elseif ($effFeat -ieq "FogCave") { $Enabled -and ([bool]$StateMap.Fog) } else { $Enabled }
            if ($wantFog) {
                [void]$wPaths.Add("autofog.on"); [void]$wTexts.Add("1")
                $fogMode = 1
                if ($DeferWin32Bytes) {
                    $wantScoutQ = $true
                } else {
                    [void]$wBinPaths.Add("QueueManagement")
                    [void]$wBins.Add([RoKWin32]::BuildScoutQueueManagementBytes())
                    $fogBytes = [RoKWin32]::BuildStayAfterBattleSaveBytes($true, $true)
                }
            } else {
                [void]$dPaths.Add("autofog.on")
                $fogMode = -1
                if (-not $DeferWin32Bytes) {
                    $fogBytes = [RoKWin32]::BuildStayAfterBattleSaveBytes($true, $false)
                }
            }
        }
        if ($doAll -or $effFeat -ieq "Cave" -or $effFeat -ieq "FogCave") {
            $wantCave = if ($doAll) { [bool]$StateMap.Cave } elseif ($effFeat -ieq "FogCave") { $Enabled -and ([bool]$StateMap.Cave) } else { $Enabled }
            if ($wantCave) {
                $cLow = if ($script:CaveConfig -and $null -ne $script:CaveConfig.CaveLow) { [bool]$script:CaveConfig.CaveLow } else { $true }
                $cMed = if ($script:CaveConfig -and $null -ne $script:CaveConfig.CaveMed) { [bool]$script:CaveConfig.CaveMed } else { $true }
                $cHigh = if ($script:CaveConfig -and $null -ne $script:CaveConfig.CaveHigh) { [bool]$script:CaveConfig.CaveHigh } else { $true }
                $cVil = if ($script:CaveConfig -and $null -ne $script:CaveConfig.ClaimVil) { [bool]$script:CaveConfig.ClaimVil } else { $true }
                $cMail = if ($script:CaveConfig -and $null -ne $script:CaveConfig.ClaimMail) { [bool]$script:CaveConfig.ClaimMail } else { $true }
                $maxSc = if ($script:CaveConfig -and $null -ne $script:CaveConfig.MaxScouts) { [Math]::Max(0, [Math]::Min(3, [int]$script:CaveConfig.MaxScouts)) } else { 0 }
                $anyCv = ($cLow -or $cMed -or $cHigh -or $cVil -or $cMail)
                if ($anyCv) {
                    $cvBody = ("MAX_SCOUTS=$maxSc`r`nCAVE_HIGH=" + ($(if ($cHigh) { "1" } else { "0" })) + "`r`nCAVE_MED=" + ($(if ($cMed) { "1" } else { "0" })) + "`r`nCAVE_LOW=" + ($(if ($cLow) { "1" } else { "0" })) + "`r`nCLAIM_VIL=" + ($(if ($cVil) { "1" } else { "0" })) + "`r`nCLAIM_MAIL=" + ($(if ($cMail) { "1" } else { "0" })) + "`r`n")
                    [void]$wPaths.Add("autocave_cfg.txt"); [void]$wTexts.Add($cvBody)
                    [void]$wPaths.Add("autocave.on"); [void]$wTexts.Add("1")
                } else {
                    [void]$dPaths.Add("autocave.on"); [void]$dPaths.Add("autocave_cfg.txt")
                }
                if ($cLow -and $anyCv) { [void]$wPaths.Add("autocave_r1.on"); [void]$wTexts.Add("1") } else { [void]$dPaths.Add("autocave_r1.on") }
                if ($cMed -and $anyCv) { [void]$wPaths.Add("autocave_r2.on"); [void]$wTexts.Add("1") } else { [void]$dPaths.Add("autocave_r2.on") }
                if ($cHigh -and $anyCv) { [void]$wPaths.Add("autocave_r3.on"); [void]$wTexts.Add("1") } else { [void]$dPaths.Add("autocave_r3.on") }
            } else {
                foreach ($cf in @("autocave.on", "autocave_cfg.txt", "autocave_cfg.txt.tmp", "autocave_r1.on", "autocave_r2.on", "autocave_r3.on")) { [void]$dPaths.Add($cf) }
            }
        }
        if ($doAll -or $effFeat -ieq "Farm" -or $effFeat -ieq "FarmHarvest") {
            $wantFarm = if ($doAll) { [bool]$StateMap.Farm } elseif ($effFeat -ieq "FarmHarvest") { $Enabled -and ([bool]$StateMap.Farm) } else { $Enabled }
            if ($wantFarm) {
                $fFood = if ($script:FarmConfig -and $null -ne $script:FarmConfig.FarmFood) { [bool]$script:FarmConfig.FarmFood } else { $true }
                $fWood = if ($script:FarmConfig -and $null -ne $script:FarmConfig.FarmWood) { [bool]$script:FarmConfig.FarmWood } else { $true }
                $fStone = if ($script:FarmConfig -and $null -ne $script:FarmConfig.FarmStone) { [bool]$script:FarmConfig.FarmStone } else { $true }
                $fGold = if ($script:FarmConfig -and $null -ne $script:FarmConfig.FarmGold) { [bool]$script:FarmConfig.FarmGold } else { $true }
                $fAlliance = if ($script:FarmConfig -and $null -ne $script:FarmConfig.FarmAllianceRss) { [bool]$script:FarmConfig.FarmAllianceRss } else { $true }
                $tMode = if ($script:FarmConfig -and $null -ne $script:FarmConfig.TerritoryMode) { [int]$script:FarmConfig.TerritoryMode } else { 1 }
                $maxKm = if ($script:FarmConfig -and $null -ne $script:FarmConfig.MaxDistKm -and [int]$script:FarmConfig.MaxDistKm -gt 0) { [int]$script:FarmConfig.MaxDistKm } else { 50 }
                $minRss = if ($script:FarmConfig -and $null -ne $script:FarmConfig.MinRssRemain -and [int]$script:FarmConfig.MinRssRemain -ge 0) { [int]$script:FarmConfig.MinRssRemain } else { 100 }
                $fAllyVal = if ($fAlliance) { 1 } else { 0 }
                $peerInfo = Get-AutoFarmPeerSyncInfo $BoxName
                [void]$wPaths.Add("autofarm_cfg.txt"); [void]$wTexts.Add("MAX_KM=$maxKm`nMIN_RSS=$minRss`nFARM_ALLIANCE=$fAllyVal`nMY_BOX=$($peerInfo.MyBox)`nBOX_INDEX=$($peerInfo.BoxIndex)`nBOX_COUNT=$($peerInfo.BoxCount)`nFARM_STAGGER_MS=$($peerInfo.StaggerMs)`nPEER_BOXES=$($peerInfo.PeerList)`nACCOUNTS_DIR=$($peerInfo.AccountsDir)`n")
                if ($fFood) { [void]$wPaths.Add("autofarm_r1.on"); [void]$wTexts.Add("1") } else { [void]$dPaths.Add("autofarm_r1.on") }
                if ($fWood) { [void]$wPaths.Add("autofarm_r2.on"); [void]$wTexts.Add("1") } else { [void]$dPaths.Add("autofarm_r2.on") }
                if ($fStone) { [void]$wPaths.Add("autofarm_r3.on"); [void]$wTexts.Add("1") } else { [void]$dPaths.Add("autofarm_r3.on") }
                if ($fGold) { [void]$wPaths.Add("autofarm_r4.on"); [void]$wTexts.Add("1") } else { [void]$dPaths.Add("autofarm_r4.on") }
                if ($fAlliance) { [void]$wPaths.Add("autofarm_alliance.on"); [void]$wTexts.Add("1") } else { [void]$dPaths.Add("autofarm_alliance.on") }
                if ($tMode -eq 2) { [void]$wPaths.Add("autofarm_territory.on"); [void]$wTexts.Add("1") } else { [void]$dPaths.Add("autofarm_territory.on") }
                if ($fFood -or $fWood -or $fStone -or $fGold) { [void]$wPaths.Add("autofarm.on"); [void]$wTexts.Add("1") } else { [void]$dPaths.Add("autofarm.on") }
            } else {
                foreach ($ff in @("autofarm.on", "autofarm_alliance.on", "autofarm_territory.on", "autofarm_cfg.txt", "autofarm_claims.txt", "autofarm_peer_claims.txt", "autofarm_r1.on", "autofarm_r2.on", "autofarm_r3.on", "autofarm_r4.on")) { [void]$dPaths.Add($ff) }
            }
        }
        if ($doAll -or $effFeat -ieq "Harvest" -or $effFeat -ieq "FarmHarvest") {
            $wantH = if ($doAll) { [bool]$StateMap.Harvest } elseif ($effFeat -ieq "FarmHarvest") { $Enabled -and ([bool]$StateMap.Harvest) } else { $Enabled }
            if ($wantH) {
                $hFood = if ($script:HarvestConfig -and $null -ne $script:HarvestConfig.HarvestFood) { [bool]$script:HarvestConfig.HarvestFood } else { $true }
                $hWood = if ($script:HarvestConfig -and $null -ne $script:HarvestConfig.HarvestWood) { [bool]$script:HarvestConfig.HarvestWood } else { $true }
                $hStone = if ($script:HarvestConfig -and $null -ne $script:HarvestConfig.HarvestStone) { [bool]$script:HarvestConfig.HarvestStone } else { $true }
                $hGold = if ($script:HarvestConfig -and $null -ne $script:HarvestConfig.HarvestGold) { [bool]$script:HarvestConfig.HarvestGold } else { $true }
                if ($hFood -or $hWood -or $hStone -or $hGold) { [void]$wPaths.Add("autoharvest.on"); [void]$wTexts.Add("1") } else { [void]$dPaths.Add("autoharvest.on") }
                if ($hFood) { [void]$wPaths.Add("autoharvest_r1.on"); [void]$wTexts.Add("1") } else { [void]$dPaths.Add("autoharvest_r1.on") }
                if ($hWood) { [void]$wPaths.Add("autoharvest_r2.on"); [void]$wTexts.Add("1") } else { [void]$dPaths.Add("autoharvest_r2.on") }
                if ($hStone) { [void]$wPaths.Add("autoharvest_r3.on"); [void]$wTexts.Add("1") } else { [void]$dPaths.Add("autoharvest_r3.on") }
                if ($hGold) { [void]$wPaths.Add("autoharvest_r4.on"); [void]$wTexts.Add("1") } else { [void]$dPaths.Add("autoharvest_r4.on") }
            } else {
                foreach ($hf in @("autoharvest.on", "autoharvest_r1.on", "autoharvest_r2.on", "autoharvest_r3.on", "autoharvest_r4.on")) { [void]$dPaths.Add($hf) }
            }
        }
        if ($doAll -or $effFeat -ieq "Barb") {
            $wantBarb = if ($doAll) { [bool]$StateMap.Barb } else { $Enabled }
            if ($wantBarb) {
                $cfgB = $script:BarbConfig
                $tgtLv = if ($cfgB -and $null -ne $cfgB.TargetLv) { [Math]::Max(0, [Math]::Min(55, [int]$cfgB.TargetLv)) } else { 0 }
                $maxM = if ($cfgB -and $null -ne $cfgB.MaxMarches) { [Math]::Max(1, [Math]::Min(5, [int]$cfgB.MaxMarches)) } else { 1 }
                $maxKmB = if ($cfgB -and $null -ne $cfgB.MaxDistKm) { [Math]::Max(5, [Math]::Min(200, [int]$cfgB.MaxDistKm)) } else { 40 }
                $safePct = if ($cfgB -and $null -ne $cfgB.SafetyPct) { [Math]::Max(105, [Math]::Min(250, [int]$cfgB.SafetyPct)) } else { 125 }
                $stayAft = if ($cfgB -and $null -ne $cfgB.StayAfter) { [bool]$cfgB.StayAfter } else { $true }
                $useVice = if ($cfgB -and $null -ne $cfgB.UseVice) { [bool]$cfgB.UseVice } else { $true }
                $useAp = if ($cfgB -and $null -ne $cfgB.UseApItem) { [bool]$cfgB.UseApItem } else { $false }
                $claimRw = if ($cfgB -and $null -ne $cfgB.ClaimReward) { [bool]$cfgB.ClaimReward } else { $true }
                $bBody = ("TARGET_LV=$tgtLv`nMAX_MARCHES=$maxM`nMAX_KM=$maxKmB`nSAFETY_PCT=$safePct`nSTAY_AFTER=" + ($(if ($stayAft) { "1" } else { "0" })) + "`nUSE_VICE=" + ($(if ($useVice) { "1" } else { "0" })) + "`nUSE_AP_ITEM=" + ($(if ($useAp) { "1" } else { "0" })) + "`nCLAIM_REWARD=" + ($(if ($claimRw) { "1" } else { "0" })) + "`n")
                & $addWrite "autobarb_cfg.txt" $bBody
                & $addWrite "autobarb.on" "1"
            } else {
                & $addDel "autobarb.on"; & $addDel "autobarb_cfg.txt"
            }
        }
        if ($doAll -or $effFeat -ieq "Train") {
            $wantTrain = if ($doAll) { [bool]$StateMap.Train } else { $Enabled }
            if ($wantTrain) {
                $tCfg = $script:TrainConfig
                $tInf = if ($tCfg -and $null -ne $tCfg.TrainInfantry) { [bool]$tCfg.TrainInfantry } else { $true }
                $tArc = if ($tCfg -and $null -ne $tCfg.TrainArcher) { [bool]$tCfg.TrainArcher } else { $true }
                $tCav = if ($tCfg -and $null -ne $tCfg.TrainCavalry) { [bool]$tCfg.TrainCavalry } else { $true }
                $tSiege = if ($tCfg -and $null -ne $tCfg.TrainSiege) { [bool]$tCfg.TrainSiege } else { $true }
                $maxTr = if ($tCfg -and $null -ne $tCfg.PreferMaxTier) { [bool]$tCfg.PreferMaxTier } else { $true }
                $aHeal = if ($tCfg -and $null -ne $tCfg.AutoHeal) { [bool]$tCfg.AutoHeal } else { $true }
                $hBatch = if ($tCfg -and $null -ne $tCfg.HealBatchSize) { [Math]::Max(0, [int]$tCfg.HealBatchSize) } else { 0 }
                $tSpd = if ($tCfg -and $null -ne $tCfg.AutoSpeedup) { [bool]$tCfg.AutoSpeedup } else { $false }
                $hSpd = if ($tCfg -and $null -ne $tCfg.AutoSpeedupHeal) { [bool]$tCfg.AutoSpeedupHeal } else { $false }
                $tUniv = if ($tCfg -and $null -ne $tCfg.SpeedupUniversal) { [bool]$tCfg.SpeedupUniversal } else { $false }
                $anyTr = ($tInf -or $tArc -or $tCav -or $tSiege -or $aHeal -or $hSpd)
                $noHealFlag = ($anyTr -and (-not $aHeal))
                if ($anyTr) { & $addWrite "autotrain.on" "1" } else { & $addDel "autotrain.on" }
                foreach ($bf in @(
                    @{ N = "autotrain_b1.on"; E = $tInf }, @{ N = "autotrain_b2.on"; E = $tArc },
                    @{ N = "autotrain_b3.on"; E = $tCav }, @{ N = "autotrain_b4.on"; E = $tSiege },
                    @{ N = "autotrain_heal.on"; E = $aHeal }, @{ N = "autotrain_noheal.on"; E = $noHealFlag },
                    @{ N = "autotrain_spd.on"; E = $tSpd }, @{ N = "autotrain_spd_heal.on"; E = $hSpd },
                    @{ N = "autotrain_spd_univ.on"; E = $tUniv }
                )) {
                    if ($bf.E) { & $addWrite $bf.N "1" } else { & $addDel $bf.N }
                }
                if ($aHeal -and $hBatch -gt 0) { & $addWrite "autotrain_heal_batch.txt" "$hBatch`r`n" } else { & $addDel "autotrain_heal_batch.txt" }
                if (-not $maxTr) { & $addWrite "autotrain_t1.on" "1" } else { & $addDel "autotrain_t1.on" }
            } else {
                foreach ($tf in @("autotrain.on", "autotrain_t1.on", "autotrain_b1.on", "autotrain_b2.on", "autotrain_b3.on", "autotrain_b4.on", "autotrain_heal.on", "autotrain_noheal.on", "autotrain_heal_batch.txt", "autotrain_spd.on", "autotrain_spd_heal.on", "autotrain_spd_univ.on")) { & $addDel $tf }
            }
        }
        if ($doAll -or $effFeat -ieq "Build") {
            $wantBuild = if ($doAll) { [bool]$StateMap.Build } else { $Enabled }
            if ($wantBuild) {
                if (Test-Path function:Sync-BuildTargetsFromEnabledAndLevels) { Sync-BuildTargetsFromEnabledAndLevels }
                $bCfg = $script:BuildConfig
                $autoFull = if ($bCfg -and $null -ne $bCfg.AutoFullNew) { [bool]$bCfg.AutoFullNew } else { $true }
                $allowPre = if ($bCfg -and $null -ne $bCfg.AutoPreUpgrade) { [bool]$bCfg.AutoPreUpgrade } else { $true }
                $allowNew = if ($bCfg -and $null -ne $bCfg.AutoBuildNewPre) { [bool]$bCfg.AutoBuildNewPre } else { $true }
                $allowHelp = if ($bCfg -and $null -ne $bCfg.AutoHelpAndUnveil) { [bool]$bCfg.AutoHelpAndUnveil } else { $true }
                $autoLayout = if ($bCfg -and $null -ne $bCfg.AutoLayout) { [bool]$bCfg.AutoLayout } else { $true }
                $hireB2Gem = if ($bCfg -and $null -ne $bCfg.AutoHireBuilder2Gem) { [bool]$bCfg.AutoHireBuilder2Gem } else { $true }
                $autoSpd = if ($bCfg -and $null -ne $bCfg.AutoSpeedup) { [bool]$bCfg.AutoSpeedup } else { $false }
                $spdUniv = if ($bCfg -and $null -ne $bCfg.SpeedupUniversal) { [bool]$bCfg.SpeedupUniversal } else { $false }
                $autoRss = if ($bCfg -and $null -ne $bCfg.AutoUseRss) { [bool]$bCfg.AutoUseRss } else { $true }
                $sideEn = if ($bCfg -and $null -ne $bCfg.EnableSideBuildings) { [bool]$bCfg.EnableSideBuildings } else { $true }
                $helpGate = if ($bCfg -and $null -ne $bCfg.SpeedupHelpGate) { [bool]$bCfg.SpeedupHelpGate } else { $true }
                $helpPct = if ($bCfg -and $null -ne $bCfg.SpeedupHelpPct) { [int]$bCfg.SpeedupHelpPct } else { 100 }
                if (-not $helpGate) { $helpPct = 0 }
                $chThresOn = if ($bCfg -and $null -ne $bCfg.SpeedupChThresholdEnabled) { [bool]$bCfg.SpeedupChThresholdEnabled } else { $false }
                $chThresLv = if ($chThresOn -and $bCfg -and $null -ne $bCfg.SpeedupChLevel) { [int]$bCfg.SpeedupChLevel } else { 0 }
                $chItemSec = if ($chThresOn -and $bCfg -and $null -ne $bCfg.SpeedupChItemSec) { [int]$bCfg.SpeedupChItemSec } else { 0 }
                $bLines = New-Object System.Collections.Generic.List[string]
                $bLines.Add("FULL=" + ($(if ($autoFull) { "1" } else { "0" })))
                $bLines.Add("PRE=" + ($(if ($allowPre) { "1" } else { "0" })))
                $bLines.Add("NEW=" + ($(if ($allowNew) { "1" } else { "0" })))
                $bLines.Add("HELP=" + ($(if ($allowHelp) { "1" } else { "0" })))
                $bLines.Add("LAYOUT=" + ($(if ($autoLayout) { "1" } else { "0" })))
                $bLines.Add("HIRE_B2_GEM=" + ($(if ($hireB2Gem) { "1" } else { "0" })))
                $bLines.Add("AUTO_RSS=" + ($(if ($autoRss) { "1" } else { "0" })))
                $bLines.Add("SPD=" + ($(if ($autoSpd) { "1" } else { "0" })))
                $bLines.Add("SPD_UNIV=" + ($(if ($spdUniv) { "1" } else { "0" })))
                $bLines.Add("SPD_HELP_PCT=" + $helpPct)
                $bLines.Add("SPD_CH_LV=" + $chThresLv)
                $bLines.Add("SPD_CH_SEC=" + $chItemSec)
                if ($script:BuildingCatalog -and $bCfg -and $bCfg.Targets) {
                    foreach ($b in $script:BuildingCatalog) {
                        $k = [string]$b.Key
                        if ((-not $sideEn) -and ($k -ne "TownCenter")) { continue }
                        $v = if ($bCfg.Targets.ContainsKey($k)) { [int]$bCfg.Targets[$k] } else { 0 }
                        if ($v -gt 0) {
                            if ($v -gt [int]$b.MaxLv) { $v = [int]$b.MaxLv }
                            $bLines.Add("$k=$v")
                        }
                    }
                } else { $bLines.Add("TownCenter=25") }
                [void]$wPaths.Add("autobuild_cfg.txt"); [void]$wTexts.Add(($bLines -join "`n") + "`n")
                [void]$wPaths.Add("autobuild.on"); [void]$wTexts.Add("1")
            } else {
                foreach ($bf in @("autobuild.on", "autobuild_pre.on", "autobuild_new.on", "autobuild_help.on", "autospeedup.on", "autospeedup_cfg.txt")) { [void]$dPaths.Add($bf) }
                for ($lv = 2; $lv -le 25; $lv++) { [void]$dPaths.Add(("autobuild_lv" + $lv + ".on")) }
            }
        }
        if ($doAll -or $effFeat -ieq "Research") {
            $wantRes = if ($doAll) { [bool]$StateMap.Research } else { $Enabled }
            if ($wantRes) {
                $rCfg = $script:ResearchConfig
                $autoPre = if ($rCfg -and $null -ne $rCfg.AutoPreTech) { [bool]$rCfg.AutoPreTech } else { $true }
                $skipBlk = if ($rCfg -and $null -ne $rCfg.SkipBlocked) { [bool]$rCfg.SkipBlocked } else { $true }
                $autoHelpR = if ($rCfg -and $null -ne $rCfg.AutoHelp) { [bool]$rCfg.AutoHelp } else { $true }
                $autoSpdR = if ($rCfg -and $null -ne $rCfg.AutoSpeedup) { [bool]$rCfg.AutoSpeedup } else { $false }
                $spdUnivR = if ($rCfg -and $null -ne $rCfg.SpeedupUniversal) { [bool]$rCfg.SpeedupUniversal } else { $false }
                $planPairs = New-Object System.Collections.Generic.List[string]
                if ($rCfg -and $rCfg.Schedule) {
                    foreach ($step in @($rCfg.Schedule)) {
                        if ($null -eq $step) { continue }
                        $tt = 0; $tl = 0
                        try { $tt = [int]$step.Type } catch {}
                        try { $tl = [int]$step.TargetLv } catch {}
                        if ($tt -gt 0 -and $tl -gt 0) { $planPairs.Add("${tt}:${tl}") }
                    }
                }
                $rBody = ("PRE=" + ($(if ($autoPre) { "1" } else { "0" })) + "`nSKIP=" + ($(if ($skipBlk) { "1" } else { "0" })) + "`nHELP=" + ($(if ($autoHelpR) { "1" } else { "0" })) + "`nSPD=" + ($(if ($autoSpdR) { "1" } else { "0" })) + "`nSPD_UNIV=" + ($(if ($spdUnivR) { "1" } else { "0" })) + "`nPLAN=" + ($planPairs -join ",") + "`n")
                [void]$wPaths.Add("autoresearch_cfg.txt"); [void]$wTexts.Add($rBody)
                if ($planPairs.Count -gt 0) { [void]$wPaths.Add("autoresearch.on"); [void]$wTexts.Add("1") } else { [void]$dPaths.Add("autoresearch.on") }
            } else { [void]$dPaths.Add("autoresearch.on") }
        }
        if ($doAll -or $effFeat -ieq "Commander") {
            $wantCmd = if ($doAll) { [bool]$StateMap.Commander } else { $Enabled }
            if ($wantCmd) {
                $cCfg = $script:CommanderConfig
                $freeRec = if ($cCfg -and $null -ne $cCfg.FreeRecruit) { [bool]$cCfg.FreeRecruit } else { $true }
                $autoCmp = if ($cCfg -and $null -ne $cCfg.AutoCompose) { [bool]$cCfg.AutoCompose } else { $false }
                $defEn = if ($cCfg -and $null -ne $cCfg.DefaultEnabled) { [bool]$cCfg.DefaultEnabled } else { $false }
                $defLv = if ($cCfg -and $cCfg.DefaultTargetLv) { [Math]::Max(1, [Math]::Min(60, [int]$cCfg.DefaultTargetLv)) } else { 10 }
                $defStar = if ($cCfg -and $cCfg.DefaultTargetStar) { [Math]::Max(1, [Math]::Min(6, [int]$cCfg.DefaultTargetStar)) } else { 1 }
                $defSk = if ($cCfg -and $null -ne $cCfg.DefaultUpSkill) { [bool]$cCfg.DefaultUpSkill } else { $true }
                $defTal = if ($cCfg -and $cCfg.DefaultTalentMode) { [string]$cCfg.DefaultTalentMode } else { "NONE" }
                if ($defTal -notmatch '^[A-Za-z0-9_]+$') { $defTal = "NONE" }
                $cLines = New-Object System.Collections.Generic.List[string]
                $cLines.Add("FREE_RECRUIT=" + ($(if ($freeRec) { "1" } else { "0" })))
                $cLines.Add("AUTO_COMPOSE=" + ($(if ($autoCmp) { "1" } else { "0" })))
                $cLines.Add(("DEFAULT={0}:{1}:{2}:{3}:{4}" -f ($(if ($defEn) { "1" } else { "0" })), $defLv, $defStar, ($(if ($defSk) { "1" } else { "0" })), $defTal))
                $anyHeroEn = $false
                if ($cCfg -and $cCfg.Heroes) {
                    $selRole = if ($MetaMap -and $MetaMap.ContainsKey($BoxName) -and $MetaMap[$BoxName].SelectedRoleId) { [string]$MetaMap[$BoxName].SelectedRoleId } else { "" }
                    $mergedRules = @{}; $ruleOrder = New-Object System.Collections.Generic.List[int]
                    foreach ($hRule in @($cCfg.Heroes)) {
                        if ($null -eq $hRule) { continue }
                        $sc = if ($hRule.Scope) { [string]$hRule.Scope } else { "ALL" }
                        if ($sc -eq "ALL") {
                            $hid = 0; try { $hid = [int]$hRule.HeroId } catch {}
                            if ($hid -gt 0) { $mergedRules[$hid] = $hRule; if (-not $ruleOrder.Contains($hid)) { $ruleOrder.Add($hid) } }
                        }
                    }
                    foreach ($hRule in @($cCfg.Heroes)) {
                        if ($null -eq $hRule) { continue }
                        $sc = if ($hRule.Scope) { [string]$hRule.Scope } else { "ALL" }
                        if ($sc -eq $BoxName -or ($selRole -and $sc -eq "$BoxName|$selRole")) {
                            $hid = 0; try { $hid = [int]$hRule.HeroId } catch {}
                            if ($hid -gt 0) { $mergedRules[$hid] = $hRule; if (-not $ruleOrder.Contains($hid)) { $ruleOrder.Add($hid) } }
                        }
                    }
                    foreach ($hid in $ruleOrder) {
                        $r = $mergedRules[$hid]
                        $hEn = if ($null -ne $r.Enabled) { [bool]$r.Enabled } else { $false }
                        $hLv = if ($r.TargetLv) { [Math]::Max(1, [Math]::Min(60, [int]$r.TargetLv)) } else { 10 }
                        $hStar = if ($r.TargetStar) { [Math]::Max(1, [Math]::Min(6, [int]$r.TargetStar)) } else { 1 }
                        $hSk = if ($null -ne $r.UpSkill) { [bool]$r.UpSkill } else { $true }
                        $hTal = if ($r.TalentMode) { [string]$r.TalentMode } else { "NONE" }
                        if ($hTal -notmatch '^[A-Za-z0-9_]+$') { $hTal = "NONE" }
                        if ($hEn) { $anyHeroEn = $true }
                        $cLines.Add(("HERO={0}:{1}:{2}:{3}:{4}:{5}" -f $hid, ($(if ($hEn) { "1" } else { "0" })), $hLv, $hStar, ($(if ($hSk) { "1" } else { "0" })), $hTal))
                    }
                }
                & $addWrite "autocommander_cfg.txt" (($cLines -join "`n") + "`n")
                if ($freeRec -or $autoCmp -or $defEn -or $anyHeroEn) { & $addWrite "autocommander.on" "1" } else { & $addDel "autocommander.on" }
            } else { & $addDel "autocommander.on" }
        }
        if ($doAll -or $effFeat -ieq "Rift") {
            $wantRift = if ($doAll) { [bool]$StateMap.Rift } else { $Enabled }
            if ($wantRift) {
                $rfCfg = $script:RiftConfig
                $pushEn = if ($rfCfg -and $null -ne $rfCfg.PushStages) { [bool]$rfCfg.PushStages } else { $true }
                $claimEn = if ($rfCfg -and $null -ne $rfCfg.ClaimRewards) { [bool]$rfCfg.ClaimRewards } else { $true }
                $maxStg = if ($rfCfg -and $rfCfg.MaxStage) { [Math]::Max(1, [Math]::Min(500, [int]$rfCfg.MaxStage)) } else { 500 }
                $retryMin = if ($rfCfg -and $rfCfg.RetryMinutes) { [Math]::Max(1, [Math]::Min(120, [int]$rfCfg.RetryMinutes)) } else { 5 }
                $rfBody = ("PUSH=" + ($(if ($pushEn) { "1" } else { "0" })) + "`nCLAIM=" + ($(if ($claimEn) { "1" } else { "0" })) + "`nMAX_STAGE=" + $maxStg + "`nRETRY_SEC=" + ($retryMin * 60) + "`n")
                & $addWrite "autorift_cfg.txt" $rfBody
                if ($pushEn -or $claimEn) { & $addWrite "autorift.on" "1" } else { & $addDel "autorift.on" }
                if ($pushEn) { & $addWrite "autorift_push.on" "1" } else { & $addDel "autorift_push.on" }
            } else { & $addDel "autorift.on"; & $addDel "autorift_push.on" }
        }
        if ($doAll -or $effFeat -ieq "Gift" -or $effFeat -ieq "UseGift") {
            $wantGift = if ($doAll) { [bool]$StateMap.Gift } elseif ($effFeat -ieq "UseGift") { $Enabled -and ([bool]$StateMap.Gift) } else { $Enabled }
            if ($wantGift) {
                $gCfg = $script:GiftConfig
                $c1 = if ($gCfg -and $null -ne $gCfg.ClaimMain) { [bool]$gCfg.ClaimMain } else { $true }
                $c2 = if ($gCfg -and $null -ne $gCfg.ClaimSide) { [bool]$gCfg.ClaimSide } else { $true }
                $c3 = if ($gCfg -and $null -ne $gCfg.ClaimDaily) { [bool]$gCfg.ClaimDaily } else { $true }
                $c4 = if ($gCfg -and $null -ne $gCfg.ClaimVip) { [bool]$gCfg.ClaimVip } else { $true }
                & $addWrite "autogift_cfg.marker" "1"
                if ($c1 -or $c2 -or $c3 -or $c4) { & $addWrite "autogift.on" "1" } else { & $addDel "autogift.on" }
                if ($c1) { & $addWrite "autogift_c1.on" "1" } else { & $addDel "autogift_c1.on" }
                if ($c2) { & $addWrite "autogift_c2.on" "1" } else { & $addDel "autogift_c2.on" }
                if ($c3) { & $addWrite "autogift_c3.on" "1" } else { & $addDel "autogift_c3.on" }
                if ($c4) { & $addWrite "autogift_c4.on" "1" } else { & $addDel "autogift_c4.on" }
                & $addDel "autogift_c5.on"; & $addDel "autogift_c6.on"
            } else {
                foreach ($gf in @("autogift.on", "autogift_cfg.marker", "autogift_c1.on", "autogift_c2.on", "autogift_c3.on", "autogift_c4.on", "autogift_c5.on", "autogift_c6.on")) { & $addDel $gf }
            }
        }
        if ($doAll -or $effFeat -ieq "Alliance") {
            $wantAlli = if ($doAll) { [bool]$StateMap.Alliance } else { $Enabled }
            if ($wantAlli) {
                $aCfg = $script:AllianceConfig
                $doHelp = if ($aCfg -and $null -ne $aCfg.AutoHelp) { [bool]$aCfg.AutoHelp } else { $true }
                $doTech = if ($aCfg -and $null -ne $aCfg.AutoDonateTech) { [bool]$aCfg.AutoDonateTech } else { $true }
                $doGift = if ($aCfg -and $null -ne $aCfg.AutoClaimGifts) { [bool]$aCfg.AutoClaimGifts } else { $true }
                & $addWrite "autoalliance_cfg.txt" ("HELP=" + ($(if ($doHelp) { "1" } else { "0" })) + "`nTECH=" + ($(if ($doTech) { "1" } else { "0" })) + "`nGIFT=" + ($(if ($doGift) { "1" } else { "0" })) + "`n")
                if ($doHelp -or $doTech -or $doGift) { & $addWrite "autoalliance.on" "1" } else { & $addDel "autoalliance.on" }
            } else { & $addDel "autoalliance.on" }
        }
        if ($doAll -or $effFeat -ieq "AllianceBuild") {
            $wantAb = if ($doAll) { [bool]$StateMap.AllianceBuild } else { $Enabled }
            if ($wantAb) {
                $abCfg = if (Get-Command Get-EffectiveAllianceBuildConfigForBox -ErrorAction SilentlyContinue) {
                    Get-EffectiveAllianceBuildConfigForBox $BoxName
                } else { $null }
                $abAllow = [bool]($null -ne $AlliBuildAllowMap -and $AlliBuildAllowMap.ContainsKey($BoxName) -and $AlliBuildAllowMap[$BoxName])
                $abBody = Build-AutoAllianceBuildCfgText $BoxName $abAllow
                $abAny = if ($abCfg) {
                    ([bool]$abCfg.BuildFlag -or [bool]$abCfg.BuildFortress -or [bool]$abCfg.BuildMine -or [bool]$abCfg.AutoBuildMine)
                } else { $true }
                & $addWrite "autoalli_build_cfg.txt" $abBody
                if ($abAny) { & $addWrite "autoalli_build.on" "1" } else { & $addDel "autoalli_build.on" }
            } else {
                & $addDel "autoalli_build.on"
                & $addDel "autoalli_build_cfg.txt"
            }
        }
        if ($doAll -or $effFeat -ieq "Clan") {
            $wantClan = if ($doAll) { [bool]$StateMap.Clan } else { $Enabled }
            if ($wantClan) {
                $cCfg = $script:ClanConfig
                $doCreate = [bool]($cCfg -and $cCfg.AutoCreate)
                $doInvite = [bool]($cCfg -and $cCfg.AutoInvite)
                $doAccept = [bool]($cCfg -and $cCfg.AutoAccept)
                $cName = if ($cCfg -and $cCfg.NamePrefix) { ([string]$cCfg.NamePrefix).Trim() } else { "Zigp Clan" }
                $cAbbr = if ($cCfg -and $cCfg.AbbrPrefix) { ([string]$cCfg.AbbrPrefix).Trim().ToUpper() } else { "ZP" }
                $cDesc = if ($cCfg -and $cCfg.Desc) { ([string]$cCfg.Desc).Trim() } else { "Auto Alliance" }
                $cName = ($cName -replace '[\r\n]', ' ')
                $cAbbr = ($cAbbr -replace '[^A-Z0-9]', ''); if ($cAbbr.Length -lt 2) { $cAbbr = "ZP" }
                $cDesc = ($cDesc -replace '[\r\n]', ' ')
                $effRole = "MEMBER"; $targetAid = 0L; $invCsv = ""
                if ($null -ne $ClanGroups) {
                    foreach ($srv in $ClanGroups.Keys) {
                        $g = $ClanGroups[$srv]
                        foreach ($b in $g.Boxes) {
                            if ($b.BoxName -eq $BoxName) {
                                $effRole = if ($BoxName -eq $g.LeaderBox) { "LEADER" } else { "MEMBER" }
                                $targetAid = [long]$g.AllianceId
                                $invCsv = if ($effRole -eq "LEADER") { [string]$g.InvitePidsCsv } else { "" }
                                break
                            }
                        }
                    }
                }
                $clBody = ("ROLE=$effRole`nAUTO_CREATE=" + ($(if ($doCreate) { "1" } else { "0" })) + "`nAUTO_INVITE=" + ($(if ($doInvite) { "1" } else { "0" })) + "`nAUTO_ACCEPT=" + ($(if ($doAccept) { "1" } else { "0" })) + "`nTARGET_AID=$targetAid`nNAME=$cName`nABBR=$cAbbr`nDESC=$cDesc`nINVITE_PIDS=$invCsv`n")
                & $addWrite "autoclan_cfg.txt" $clBody
                & $addWrite "autoclan.on" "1"
            } else { & $addDel "autoclan.on" }
        }
        if ($doAll -or $effFeat -ieq "Market") {
            $wantMkt = if ($doAll) { [bool]$StateMap.Market } else { $Enabled }
            if ($wantMkt) {
                $mCfg = $script:MarketConfig
                $buyRss = if ($mCfg -and $null -ne $mCfg.BuyWithRss) { [bool]$mCfg.BuyWithRss } else { $true }
                $buyGem = if ($mCfg -and $null -ne $mCfg.BuyWithGem) { [bool]$mCfg.BuyWithGem } else { $false }
                $freeRef = if ($mCfg -and $null -ne $mCfg.FreeRefresh) { [bool]$mCfg.FreeRefresh } else { $true }
                $useFood = if ($mCfg -and $null -ne $mCfg.UseFood) { [bool]$mCfg.UseFood } else { $true }
                $useWood = if ($mCfg -and $null -ne $mCfg.UseWood) { [bool]$mCfg.UseWood } else { $true }
                $useStone = if ($mCfg -and $null -ne $mCfg.UseStone) { [bool]$mCfg.UseStone } else { $true }
                $useCoin = if ($mCfg -and $null -ne $mCfg.UseCoin) { [bool]$mCfg.UseCoin } else { $true }
                $minGemRes = if ($mCfg -and $null -ne $mCfg.MinGemReserve) { [Math]::Max(0, [int]$mCfg.MinGemReserve) } else { 5000 }
                $mLines = New-Object System.Collections.Generic.List[string]
                $mLines.Add("BUY_RSS=" + ($(if ($buyRss) { "1" } else { "0" })))
                $mLines.Add("BUY_GEM=" + ($(if ($buyGem) { "1" } else { "0" })))
                $mLines.Add("FREE_REFRESH=" + ($(if ($freeRef) { "1" } else { "0" })))
                $mLines.Add("USE_FOOD=" + ($(if ($useFood) { "1" } else { "0" })))
                $mLines.Add("USE_WOOD=" + ($(if ($useWood) { "1" } else { "0" })))
                $mLines.Add("USE_STONE=" + ($(if ($useStone) { "1" } else { "0" })))
                $mLines.Add("USE_COIN=" + ($(if ($useCoin) { "1" } else { "0" })))
                $mLines.Add("MIN_GEM_RESERVE=" + $minGemRes)
                $anyGrpAct = $false
                foreach ($gd in $script:MarketGroupDefs) {
                    $code = [string]$gd.Code; $catIdx = [int]$gd.CatIdx; $rMode = [int]$gd.DefRssMode; $gMode = [int]$gd.DefGemMode
                    if ($mCfg -and $mCfg.Groups -and $mCfg.Groups.ContainsKey($code)) {
                        $gn = $mCfg.Groups[$code]
                        if ($null -ne $gn.RssMode) { $rMode = [Math]::Max(0, [Math]::Min(2, [int]$gn.RssMode)) }
                        if ($null -ne $gn.GemMode) { $gMode = [Math]::Max(0, [Math]::Min(2, [int]$gn.GemMode)) }
                    }
                    if (($buyRss -and $rMode -gt 0) -or ($buyGem -and $gMode -gt 0)) { $anyGrpAct = $true }
                    $mLines.Add(("CAT={0}:{1}:{2}" -f $catIdx, $rMode, $gMode))
                }
                if ($script:MarketBuffFamilies) {
                    foreach ($bf in $script:MarketBuffFamilies) {
                        $bk = [string]$bf.Key; $capVal = [int]$bf.DefCap
                        if ($mCfg -and $mCfg.BuffCaps -and $mCfg.BuffCaps.ContainsKey($bk)) { $capVal = [Math]::Max(0, [Math]::Min(999, [int]$mCfg.BuffCaps[$bk])) }
                        if ($bf.Ids -and $bf.Ids.Count -gt 0) {
                            $idCsv = (@($bf.Ids | ForEach-Object { [int]$_ }) -join ",")
                            $mLines.Add(("CAP_GRP={0}:{1}" -f $idCsv, $capVal))
                        }
                    }
                }
                & $addWrite "automarket_cfg.txt" (($mLines -join "`n") + "`n")
                if ($anyGrpAct -or $freeRef) { & $addWrite "automarket.on" "1" } else { & $addDel "automarket.on" }
            } else {
                foreach ($mf in @("automarket.on", "automarket_cfg.txt", "automarket_cfg.txt.tmp")) { & $addDel $mf }
            }
        }
        if ($doAll -or $effFeat -ieq "Use" -or $effFeat -ieq "UseGift") {
            $wantUse = if ($doAll) { [bool]$StateMap.Use } elseif ($effFeat -ieq "UseGift") { $Enabled -and ([bool]$StateMap.Use) } else { $Enabled }
            if ($wantUse) {
                $uc = $script:AutoUseConfig
                $vChest     = if ($uc -and $null -ne $uc.UseChest)        { if ($uc.UseChest)        { "1" } else { "0" } } else { "1" }
                $vResSelect = if ($uc -and $null -ne $uc.UseSelectResBox) { if ($uc.UseSelectResBox) { "1" } else { "0" } } else { "1" }
                $vResBox    = if ($uc -and $null -ne $uc.UseResPackBox)   { if ($uc.UseResPackBox)   { "1" } else { "0" } } else { "1" }
                $vResChest  = if ($uc -and $null -ne $uc.UseResChest)     { if ($uc.UseResChest)     { "1" } else { "0" } } else { "1" }
                $vKeySilver = if ($uc -and $null -ne $uc.UseSilverKey)    { if ($uc.UseSilverKey)    { "1" } else { "0" } } else { "1" }
                $vKeyGold   = if ($uc -and $null -ne $uc.UseGoldKey)      { if ($uc.UseGoldKey)      { "1" } else { "0" } } else { "1" }
                $vFood      = if ($uc -and $null -ne $uc.UseFood)         { if ($uc.UseFood)         { "1" } else { "0" } } else { "1" }
                $vWood      = if ($uc -and $null -ne $uc.UseWood)         { if ($uc.UseWood)         { "1" } else { "0" } } else { "1" }
                $vStone     = if ($uc -and $null -ne $uc.UseStone)        { if ($uc.UseStone)        { "1" } else { "0" } } else { "1" }
                $vGold      = if ($uc -and $null -ne $uc.UseGold)         { if ($uc.UseGold)         { "1" } else { "0" } } else { "1" }
                $vGem       = if ($uc -and $null -ne $uc.UseGem)          { if ($uc.UseGem)          { "1" } else { "0" } } else { "1" }
                $vB2        = if ($uc -and $null -ne $uc.UseBuilder2)     { if ($uc.UseBuilder2)     { "1" } else { "0" } } else { "1" }
                $vVip       = if ($uc -and $null -ne $uc.UseVip)          { if ($uc.UseVip)          { "1" } else { "0" } } else { "1" }
                $vGather    = if ($uc -and $null -ne $uc.BuffGather)      { if ($uc.BuffGather)      { "1" } else { "0" } } else { "1" }
                $vPFood     = if ($uc -and $null -ne $uc.BuffProdFood)    { if ($uc.BuffProdFood)    { "1" } else { "0" } } else { "0" }
                $vPWood     = if ($uc -and $null -ne $uc.BuffProdWood)    { if ($uc.BuffProdWood)    { "1" } else { "0" } } else { "0" }
                $vPStone    = if ($uc -and $null -ne $uc.BuffProdStone)   { if ($uc.BuffProdStone)   { "1" } else { "0" } } else { "0" }
                $vPGold     = if ($uc -and $null -ne $uc.BuffProdGold)    { if ($uc.BuffProdGold)    { "1" } else { "0" } } else { "0" }
                $vShield    = if ($uc -and $null -ne $uc.BuffShield)      { if ($uc.BuffShield)      { "1" } else { "0" } } else { "0" }
                $vAtk       = if ($uc -and $null -ne $uc.BuffAttack)      { if ($uc.BuffAttack)      { "1" } else { "0" } } else { "0" }
                $vDef       = if ($uc -and $null -ne $uc.BuffDefense)     { if ($uc.BuffDefense)     { "1" } else { "0" } } else { "0" }
                $vCap       = if ($uc -and $null -ne $uc.BuffArmyCap)     { if ($uc.BuffArmyCap)     { "1" } else { "0" } } else { "0" }
                $vAntiScout = if ($uc -and $null -ne $uc.BuffAntiScout)   { if ($uc.BuffAntiScout)   { "1" } else { "0" } } else { "0" }
                $uLine = "CHEST=$vChest,RES_SELECT=$vResSelect,RES_BOX=$vResBox,RES_CHEST=$vResChest,KEY_SILVER=$vKeySilver,KEY_GOLD=$vKeyGold,FOOD=$vFood,WOOD=$vWood,STONE=$vStone,GOLD=$vGold,GEM=$vGem,B_BUILDER2=$vB2,B_VIP=$vVip,B_GATHER=$vGather,B_PFOOD=$vPFood,B_PWOOD=$vPWood,B_PSTONE=$vPStone,B_PGOLD=$vPGold,B_SHIELD=$vShield,B_ATK=$vAtk,B_DEF=$vDef,B_CAP=$vCap,B_ANTISCOUT=$vAntiScout"
                & $addWrite "autouse_cfg.txt" ($uLine + "`r`n")
                & $addWrite "autouse.on" "1"
            } else { & $addDel "autouse.on"; & $addDel "autouse_cfg.txt" }
        }
        if ($doAll -or $effFeat -ieq "Event") {
            $wantEv = if ($doAll) { [bool]$StateMap.Event } else { $Enabled }
            if ($wantEv) { & $addWrite "autoevent.on" "1" } else { & $addDel "autoevent.on" }
        }
        if ($doAll) {
            $isPausedMeta = $false
            if ($MetaMap -and $MetaMap.ContainsKey($BoxName) -and $null -ne $MetaMap[$BoxName].TasksPaused) {
                $isPausedMeta = [bool]$MetaMap[$BoxName].TasksPaused
            }
            if ($isPausedMeta) { & $addWrite "pause_tasks.on" "1" } else { & $addDel "pause_tasks.on" }
        }
    }

    $plan = New-Object RoKFlagSyncNative+BoxFlagPlan
    $plan.BoxName = $BoxName
    $plan.SaveDir = $saveDir
    $plan.IsPureManual = $isManual
    $plan.WriteRelPaths = $wPaths.ToArray()
    $plan.WriteAsciiContents = $wTexts.ToArray()
    $plan.WriteBinRelPaths = $wBinPaths.ToArray()
    $plan.WriteBinaryContents = $wBins.ToArray()
    $plan.DeleteRelPaths = $dPaths.ToArray()
    $plan.FogStayMode = $fogMode
    $plan.FogStayBytes = $fogBytes
    $plan.WantScoutQueue = $wantScoutQ
    return $plan
}

if (-not (Test-Path variable:script:FlagSyncCallbacks)) {
    $script:FlagSyncCallbacks = [hashtable]::Synchronized(@{})
}
if (-not (Test-Path variable:script:FlagSyncActiveIdByTaskKey)) {
    $script:FlagSyncActiveIdByTaskKey = [hashtable]::Synchronized(@{})
}

function Sync-BoxFeatureFlags {
    param(
        [string]$Feature = "All",
        [string[]]$BoxNames = @(),
        [hashtable]$FeatureStates = $null,
        [bool]$Enabled = $true,
        [bool]$InitializeScoutOnStart = $false,
        [bool]$RotateFallbackFromSysOpt = $false,
        [switch]$Async,
        [scriptblock]$OnComplete = $null,
        [System.Windows.Forms.Control]$Control = $null
    )
    $effFeat = if ($Feature) { $Feature.Trim() } else { "All" }
    $usePureCSharpAsync = ($Async -and (-not (Test-ZigpShouldRunSync)))
    $isBoxSpecific = ($effFeat -ieq "All" -or $effFeat -ieq "Clan" -or $effFeat -ieq "Commander" -or $effFeat -ieq "AllianceBuild")
    $hasExplicitBoxes = ($BoxNames -and $BoxNames.Count -gt 0)
    $targetBoxes = if ($hasExplicitBoxes) {
        @($BoxNames | Where-Object { $_ })
    } elseif ($usePureCSharpAsync -and (-not $isBoxSpecific)) {
        @()
    } else {
        @(Get-AllAccountBoxNamesFast)
    }
    $st = if ($effFeat -ieq "All") {
        $fullSt = Get-ActiveAutomationFeatureState $FeatureStates
        $wantRot = [bool]$fullSt.Rotate
        if ($RotateFallbackFromSysOpt -and ($script:SysOptConfig -and $script:SysOptConfig.RotateCharacters)) { $wantRot = $true }
        $orchVar = Get-Variable -Name "Orch" -ValueOnly -ErrorAction SilentlyContinue
        if ($orchVar -and $orchVar.OnboardingOneShot) { $wantRot = $false }
        $fullSt["Rotate"] = $wantRot
        $fullSt
    } elseif ($effFeat -ieq "FarmHarvest") {
        $fOn = if ($FeatureStates -and $FeatureStates.ContainsKey("Farm")) { [bool]$FeatureStates["Farm"] } elseif ($script:FarmConfig -and $null -ne $script:FarmConfig.Enabled) { [bool]$script:FarmConfig.Enabled } else { $true }
        $hOn = if ($FeatureStates -and $FeatureStates.ContainsKey("Harvest")) { [bool]$FeatureStates["Harvest"] } elseif ($script:HarvestConfig -and $null -ne $script:HarvestConfig.Enabled) { [bool]$script:HarvestConfig.Enabled } else { $true }
        if ((-not $fOn) -and (-not $hOn)) { $fOn = $true }
        @{ Farm = $fOn; Harvest = $hOn }
    } elseif ($effFeat -ieq "FogCave") {
        $fgOn = if ($FeatureStates -and $FeatureStates.ContainsKey("Fog")) { [bool]$FeatureStates["Fog"] } elseif ($script:ScoutConfig -and $null -ne $script:ScoutConfig.Enabled) { [bool]$script:ScoutConfig.Enabled } else { $true }
        $cvOn = if ($FeatureStates -and $FeatureStates.ContainsKey("Cave")) { [bool]$FeatureStates["Cave"] } elseif ($script:CaveConfig -and $null -ne $script:CaveConfig.Enabled) { [bool]$script:CaveConfig.Enabled } else { $true }
        if ((-not $fgOn) -and (-not $cvOn)) { $fgOn = $true }
        @{ Fog = $fgOn; Cave = $cvOn }
    } elseif ($effFeat -ieq "UseGift") {
        $uOn = if ($FeatureStates -and $FeatureStates.ContainsKey("Use")) { [bool]$FeatureStates["Use"] } elseif ($script:AutoUseConfig -and $null -ne $script:AutoUseConfig.Enabled) { [bool]$script:AutoUseConfig.Enabled } else { $true }
        $gOn = if ($FeatureStates -and $FeatureStates.ContainsKey("Gift")) { [bool]$FeatureStates["Gift"] } elseif ($script:GiftConfig -and $null -ne $script:GiftConfig.Enabled) { [bool]$script:GiftConfig.Enabled } else { $true }
        if ((-not $uOn) -and (-not $gOn)) { $uOn = $true }
        @{ Use = $uOn; Gift = $gOn }
    } else {
        @{}
    }

    $needMeta = ($effFeat -ieq "All" -or $effFeat -ieq "Commander")
    $metaSnap = if ($needMeta -and (Test-Path function:Get-AccountMeta)) { try { Get-AccountMeta } catch { $null } } else { $null }
    $clanGrps = if (($effFeat -ieq "All" -and $st.Clan) -or ($effFeat -ieq "Clan" -and $Enabled)) {
        if (Test-Path function:Get-ClanServerGroups) { try { Get-ClanServerGroups $false } catch { $null } } else { $null }
    } else { $null }
    $needAlliBuild = (($effFeat -ieq "All" -and $st.AllianceBuild) -or ($effFeat -ieq "AllianceBuild" -and $Enabled))
    $alliBuildAllowMap = if ($needAlliBuild -and (Get-Command Resolve-AutoAllianceMineCreatorBox -ErrorAction SilentlyContinue)) {
        try {
            $allBoxesAb = @(Get-AllAccountBoxNamesFast)
            if ($targetBoxes -and $targetBoxes.Count -gt 0) {
                $seenAb = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
                $mergedAb = New-Object System.Collections.Generic.List[string]
                foreach ($bAb in $allBoxesAb) { if ($bAb -and $seenAb.Add($bAb)) { [void]$mergedAb.Add($bAb) } }
                foreach ($bAb in $targetBoxes) { if ($bAb -and $seenAb.Add($bAb)) { [void]$mergedAb.Add($bAb) } }
                $allBoxesAb = @($mergedAb.ToArray())
            }
            Resolve-AutoAllianceMineCreatorBox $allBoxesAb
        } catch { @{} }
    } else { $null }

    if ($usePureCSharpAsync) {
        $taskKey = "flag_sync:" + $effFeat
        if ($script:FlagSyncActiveIdByTaskKey.ContainsKey($taskKey)) {
            $prevCbId = [string]$script:FlagSyncActiveIdByTaskKey[$taskKey]
            if ($prevCbId -and $script:FlagSyncCallbacks.ContainsKey($prevCbId)) {
                [void]$script:FlagSyncCallbacks.Remove($prevCbId)
            }
            [void]$script:FlagSyncActiveIdByTaskKey.Remove($taskKey)
        }
        if ($script:FlagSyncCallbacks.Count -gt 64) {
            $cutoffUtc = [DateTime]::UtcNow.AddMinutes(-2)
            foreach ($oldKey in @($script:FlagSyncCallbacks.Keys)) {
                $oe = $script:FlagSyncCallbacks[$oldKey]
                if ($null -eq $oe -or (-not $oe.CreatedUtc) -or $oe.CreatedUtc -lt $cutoffUtc) {
                    [void]$script:FlagSyncCallbacks.Remove($oldKey)
                }
            }
        }
        $cbId = $taskKey + ":" + ([Guid]::NewGuid().ToString("N"))

        if ($isBoxSpecific) {
            $planList = New-Object System.Collections.Generic.List[RoKFlagSyncNative+BoxFlagPlan]
            foreach ($bn in $targetBoxes) {
                [void]$planList.Add((Build-RoKBoxFlagPlanForFeature -BoxName $bn -Feature $effFeat -Enabled $Enabled -StateMap $st -MetaMap $metaSnap -ClanGroups $clanGrps -DeferWin32Bytes $true -AlliBuildAllowMap $alliBuildAllowMap))
            }
            $bgWork = [RoKFlagSyncNative]::CreateApplyPlansWork($planList.ToArray(), $cbId)
            $boxCount = $targetBoxes.Count
        } else {
            $normTpl = Build-RoKBoxFlagPlanForFeature -BoxName "__TPL__" -Feature $effFeat -Enabled $Enabled -StateMap $st -MetaMap $null -ClanGroups $null -AssumeNormal $true -DeferWin32Bytes $true
            $manualArr = New-Object System.Collections.Generic.List[string]
            if ($script:PureManualBoxes) {
                foreach ($mk in @($script:PureManualBoxes.Keys)) {
                    $me = $script:PureManualBoxes[$mk]
                    if ($null -ne $me -and $me.Enabled) { [void]$manualArr.Add([string]$mk) }
                }
            }
            $manTpl = if ($manualArr.Count -gt 0) {
                Build-RoKBoxFlagPlanForFeature -BoxName "__MAN__" -Feature $effFeat -Enabled $Enabled -StateMap $st -MetaMap $null -ClanGroups $null -AssumeManual $true -DeferWin32Bytes $true
            } else { $null }
            $explicitArr = if ($hasExplicitBoxes) { [string[]]$targetBoxes } else { $null }
            $bgWork = [RoKFlagSyncNative]::CreateApplyTemplatePlansWork($normTpl, $manTpl, $explicitArr, $AccountsRoot, $manualArr.ToArray(), $cbId)
            $boxCount = if ($hasExplicitBoxes) { $targetBoxes.Count } elseif ($AccountsRoot -and [System.IO.Directory]::Exists($AccountsRoot)) { [System.IO.Directory]::GetDirectories($AccountsRoot).Length } else { 0 }
        }
        $cbWrap = $null
        if ($null -ne $OnComplete) {
            $script:FlagSyncActiveIdByTaskKey[$taskKey] = $cbId
            $script:FlagSyncCallbacks[$cbId] = @{
                OnComplete = $OnComplete
                Feature    = $effFeat
                Count      = $boxCount
                TaskKey    = $taskKey
                CreatedUtc = [DateTime]::UtcNow
            }
            $cbWrap = {
                param($payload)
                $cbKey = if ($payload -and $payload.CallbackId) { [string]$payload.CallbackId } else { "" }
                $touchedVal = if ($payload -and $null -ne $payload.Touched) { $payload.Touched } else { $payload }
                $stEntry = $null
                if ($cbKey -and $script:FlagSyncCallbacks.ContainsKey($cbKey)) {
                    $stEntry = $script:FlagSyncCallbacks[$cbKey]
                    [void]$script:FlagSyncCallbacks.Remove($cbKey)
                }
                if ($stEntry -and $stEntry.TaskKey -and $script:FlagSyncActiveIdByTaskKey.ContainsKey($stEntry.TaskKey)) {
                    if ([string]$script:FlagSyncActiveIdByTaskKey[$stEntry.TaskKey] -eq $cbKey) {
                        [void]$script:FlagSyncActiveIdByTaskKey.Remove($stEntry.TaskKey)
                    }
                }
                if ($stEntry -and $stEntry.OnComplete) {
                    & $stEntry.OnComplete @{ Ok = $true; Feature = $stEntry.Feature; Count = $stEntry.Count; Touched = $touchedVal }
                }
            }
        }
        [void](Invoke-ZigpAsyncOrSync -Key $taskKey -BackgroundWork $bgWork -OnComplete $cbWrap -Control $Control -ReplacePending)
        return @{ Ok = $true; Feature = $effFeat; Count = $boxCount; Async = $true }
    }

    $syncExec = {
        foreach ($bn in $targetBoxes) {
            switch ($effFeat.ToLowerInvariant()) {
                "all"           { [void](Sync-BoxAllAutomationFlags $bn $st $InitializeScoutOnStart $RotateFallbackFromSysOpt $metaSnap $clanGrps $alliBuildAllowMap) }
                "tutorial"    { if ($Enabled) { [void](Enable-BoxDirectAutoTutorialSave $bn) } else { Disable-BoxDirectAutoTutorialSave $bn } }
                "rotate"      { if ($Enabled) { [void](Enable-BoxDirectAutoRotateSave $bn) } else { Disable-BoxDirectAutoRotateSave $bn } }
                "fog"         { if ($Enabled) { [void](Enable-BoxDirectAutoFogSave $bn) } else { Disable-BoxDirectAutoFogSave $bn } }
                "cave"        { if ($Enabled) { [void](Enable-BoxDirectAutoCaveSave $bn) } else { Disable-BoxDirectAutoCaveSave $bn } }
                "fogcave"     { [void](Sync-BoxAutoFogCaveSave $bn $Enabled) }
                "farm"        { if ($Enabled) { [void](Enable-BoxDirectAutoFarmSave $bn) } else { Disable-BoxDirectAutoFarmSave $bn } }
                "harvest"     { if ($Enabled) { [void](Enable-BoxDirectAutoHarvestSave $bn) } else { Disable-BoxDirectAutoHarvestSave $bn } }
                "farmharvest" { [void](Sync-BoxAutoFarmHarvestSave $bn $Enabled) }
                "barb"        { if ($Enabled) { [void](Enable-BoxDirectAutoBarbSave $bn) } else { Disable-BoxDirectAutoBarbSave $bn } }
                "train"       { if ($Enabled) { [void](Enable-BoxDirectAutoTrainSave $bn) } else { Disable-BoxDirectAutoTrainSave $bn } }
                "build"       { if ($Enabled) { [void](Enable-BoxDirectAutoBuildSave $bn) } else { Disable-BoxDirectAutoBuildSave $bn } }
                "research"    { if ($Enabled) { [void](Enable-BoxDirectAutoResearchSave $bn) } else { Disable-BoxDirectAutoResearchSave $bn } }
                "commander"   { if ($Enabled) { [void](Enable-BoxDirectAutoCommanderSave $bn $metaSnap) } else { Disable-BoxDirectAutoCommanderSave $bn } }
                "rift"        { if ($Enabled) { [void](Enable-BoxDirectAutoRiftSave $bn) } else { Disable-BoxDirectAutoRiftSave $bn } }
                "gift"        { if ($Enabled) { [void](Enable-BoxDirectAutoGiftSave $bn) } else { Disable-BoxDirectAutoGiftSave $bn } }
                "alliance"      { if ($Enabled) { [void](Enable-BoxDirectAutoAllianceSave $bn) } else { Disable-BoxDirectAutoAllianceSave $bn } }
                "alliancebuild" {
                    if ($Enabled) {
                        $acAb = if ($null -ne $alliBuildAllowMap) {
                            [bool]($alliBuildAllowMap.ContainsKey($bn) -and $alliBuildAllowMap[$bn])
                        } else { $null }
                        [void](Enable-BoxDirectAutoAllianceBuildSave $bn $acAb)
                    } else {
                        Disable-BoxDirectAutoAllianceBuildSave $bn
                    }
                }
                "clan"        {
                    if ($Enabled) {
                        if ($null -ne $clanGrps) {
                            $matchedClan = $false
                            foreach ($srv in $clanGrps.Keys) {
                                $g = $clanGrps[$srv]
                                foreach ($b in $g.Boxes) {
                                    if ($b.BoxName -eq $bn) {
                                        $rStr = if ($bn -eq $g.LeaderBox) { "LEADER" } else { "MEMBER" }
                                        $inv  = if ($rStr -eq "LEADER") { $g.InvitePidsCsv } else { "" }
                                        [void](Enable-BoxDirectAutoClanSave $bn $rStr $g.AllianceId $inv)
                                        $matchedClan = $true
                                        break
                                    }
                                }
                                if ($matchedClan) { break }
                            }
                            if (-not $matchedClan) { [void](Enable-BoxDirectAutoClanSave $bn) }
                        } else {
                            [void](Enable-BoxDirectAutoClanSave $bn)
                        }
                    } else {
                        Disable-BoxDirectAutoClanSave $bn
                    }
                }
                "market"      { if ($Enabled) { [void](Enable-BoxDirectAutoMarketSave $bn) } else { Disable-BoxDirectAutoMarketSave $bn } }
                "use"         { if ($Enabled) { [void](Enable-BoxDirectAutoUseSave $bn) } else { Disable-BoxDirectAutoUseSave $bn } }
                "usegift"     { [void](Sync-BoxAutoUseGiftSave $bn $Enabled) }
                "event"       { if ($Enabled) { [void](Enable-BoxDirectAutoEventSave $bn) } else { Disable-BoxDirectAutoEventSave $bn } }
                default       { [void](Sync-BoxAllAutomationFlags $bn $st $InitializeScoutOnStart $RotateFallbackFromSysOpt $metaSnap $clanGrps $alliBuildAllowMap) }
            }
        }
        return @{ Ok = $true; Feature = $effFeat; Count = $targetBoxes.Count }
    }

    if ($Async -and (-not (Test-ZigpShouldRunSync))) {
        return (Invoke-ZigpAsyncOrSync -Key ("flag_sync:" + $effFeat) -Work $syncExec -OnComplete $OnComplete -Control $Control -ReplacePending)
    }
    $res = & $syncExec
    if ($null -ne $OnComplete) { & $OnComplete $res }
    return $res
}

function Enable-BoxBindEmailSave([string]$accName, [string]$email, [string]$password = "") {
    if (-not $accName -or [string]::IsNullOrWhiteSpace($email)) { return $false }
    $cleanEmail = ($email -replace '[\r\n|]', '').Trim()
    if (-not $cleanEmail -or ($cleanEmail -notmatch '^[^@\s]+@[^@\s]+\.[^@\s]+$')) {
        throw (New-Object System.ArgumentException("Invalid email format."))
    }
    $accDir = Join-Path $AccountsRoot $accName
    if (-not (Test-Path $accDir)) { return $false }
    $saveDir = Join-Path $accDir "save"
    try {
        if (-not (Test-Path $saveDir)) {
            New-Item -ItemType Directory -Path $saveDir -Force | Out-Null
        }
        $cleanPwd = if ($password) { ($password -replace '[\r\n|]', '') } else { "" }
        $cfgFile  = Join-Path $saveDir "autobind_mail_cfg.txt"
        $flagFile = Join-Path $saveDir "autobind_mail.on"
        Set-Utf8NoBomFileIfChanged $cfgFile "$cleanEmail|$cleanPwd`n"
        Set-AsciiFileIfChanged $flagFile "1"
        return $true
    } catch {
        return $false
    }
}

function Enable-BoxSetPasswordSave([string]$accName, [string]$mode, [string]$newPwd, [string]$oldPwd = "") {
    if (-not $accName) { return $false }
    $effMode = if ($mode -and $mode.Trim().ToUpperInvariant() -eq "ACCOUNT") { "ACCOUNT" } else { "SECOND" }
    $cleanNew = if ($newPwd) { ($newPwd -replace '[\r\n|]', '') } else { "" }
    $cleanOld = if ($oldPwd) { ($oldPwd -replace '[\r\n|]', '') } else { "" }
    if ($effMode -eq "SECOND" -and (-not ($cleanNew -match '^[0-9a-zA-Z]{6,12}$'))) {
        throw (New-Object System.ArgumentException("Second password must be 6-12 alphanumeric characters."))
    }
    $accDir = Join-Path $AccountsRoot $accName
    if (-not [System.IO.Directory]::Exists($accDir)) { return $false }
    $saveDir = Join-Path $accDir "save"
    try {
        if (-not [System.IO.Directory]::Exists($saveDir)) {
            New-Item -ItemType Directory -Path $saveDir -Force | Out-Null
        }
        $cfgFile  = Join-Path $saveDir "autoset_pwd_cfg.txt"
        $flagFile = Join-Path $saveDir "autoset_pwd.on"
        Set-Utf8NoBomFileIfChanged $cfgFile "$effMode|$cleanNew|$cleanOld`n"
        Set-AsciiFileIfChanged $flagFile "1"
        return $true
    } catch {
        return $false
    }
}

function Enable-BoxRenameSave([string]$accName, [string]$targetName, [bool]$allowGem = $false, [bool]$autoSuffix = $true) {
    if (-not $accName -or [string]::IsNullOrWhiteSpace($targetName)) { return $false }
    $accDir = Join-Path $AccountsRoot $accName
    if (-not [System.IO.Directory]::Exists($accDir)) { return $false }
    $saveDir = Join-Path $accDir "save"
    try {
        $cleanName = ($targetName -replace '[\r\n|]', '').Trim()
        if (-not $cleanName) { return $false }
        if (-not [System.IO.Directory]::Exists($saveDir)) {
            New-Item -ItemType Directory -Path $saveDir -Force | Out-Null
        }
        $gemBit = if ($allowGem) { "1" } else { "0" }
        $sufBit = if ($autoSuffix) { "1" } else { "0" }
        $cfgFile  = Join-Path $saveDir "autorename_cfg.txt"
        $flagFile = Join-Path $saveDir "autorename.on"
        Set-Utf8NoBomFileIfChanged $cfgFile "$cleanName|$gemBit|$sufBit`n"
        Set-AsciiFileIfChanged $flagFile "1"
        return $true
    } catch {
        return $false
    }
}

function Enable-BoxCityEditSave([string]$accName, [string]$mode, [int]$slotIdx = 1) {
    if (-not $accName) { return $false }
    $accDir = Join-Path $AccountsRoot $accName
    if (-not [System.IO.Directory]::Exists($accDir)) { return $false }
    $saveDir = Join-Path $accDir "save"
    try {
        $effMode = if ($mode) { $mode.Trim().ToUpperInvariant() } else { "AUTO_ARRANGE" }
        if ($effMode -notin @("AUTO_ARRANGE", "ENABLE_SLOT", "OPEN_UI")) {
            $effMode = "AUTO_ARRANGE"
        }
        $effSlot = [Math]::Max(1, [Math]::Min(6, $slotIdx))
        if (-not [System.IO.Directory]::Exists($saveDir)) {
            New-Item -ItemType Directory -Path $saveDir -Force | Out-Null
        }
        $cfgFile  = Join-Path $saveDir "autocity_edit_cfg.txt"
        $flagFile = Join-Path $saveDir "autocity_edit.on"
        Set-Utf8NoBomFileIfChanged $cfgFile "$effMode|$effSlot`n"
        Set-AsciiFileIfChanged $flagFile "1"
        return $true
    } catch {
        return $false
    }
}

function Enable-BoxBirthdayGiftSave([string]$accName, [bool]$claimInGame = $true, [string]$cdKey = "", [bool]$openVipWeb = $false) {
    if (-not $accName) { return $false }
    $accDir = Join-Path $AccountsRoot $accName
    if (-not [System.IO.Directory]::Exists($accDir)) { return $false }
    $saveDir = Join-Path $accDir "save"
    try {
        if (-not [System.IO.Directory]::Exists($saveDir)) {
            New-Item -ItemType Directory -Path $saveDir -Force | Out-Null
        }
        $claimBit = if ($claimInGame) { "1" } else { "0" }
        $cleanKey = if ($cdKey) { ($cdKey -replace '[\r\n|]', '').Trim() } else { "" }
        $webBit   = if ($openVipWeb) { "1" } else { "0" }
        $cfgFile  = Join-Path $saveDir "autobirthday_gift_cfg.txt"
        $flagFile = Join-Path $saveDir "autobirthday_gift.on"
        Set-Utf8NoBomFileIfChanged $cfgFile "$claimBit|$cleanKey|$webBit`n"
        Set-AsciiFileIfChanged $flagFile "1"
        return $true
    } catch {
        return $false
    }
}

function Clear-BoxAccountOpFlags([string]$accName) {
    if (-not $accName) { return }
    $saveDir = Join-Path $AccountsRoot "$accName\save"
    if (-not [System.IO.Directory]::Exists($saveDir)) { return }
    $opFiles = @(
        "autobind_mail.on", "autobind_mail_cfg.txt",
        "autoset_pwd.on", "autoset_pwd_cfg.txt",
        "autorename.on", "autorename_cfg.txt",
        "autocity_edit.on", "autocity_edit_cfg.txt",
        "autobirthday_gift.on", "autobirthday_gift_cfg.txt",
        "pause_tasks.on"
    )
    foreach ($fn in $opFiles) {
        Remove-FlagFileIfExists (Join-Path $saveDir $fn)
    }
}

function Sync-BoxDirectAutoOrderSave([string]$BoxName, [hashtable]$Order, [hashtable]$BoxPlanEntry) {
    if (-not $BoxName -or $null -eq $Order -or $null -eq $BoxPlanEntry) { return $false }
    $accDir = Join-Path $AccountsRoot $BoxName
    if (-not [System.IO.Directory]::Exists($accDir)) { return $false }
    $saveDir = Join-Path $accDir "save"
    try {
        if (-not [System.IO.Directory]::Exists($saveDir)) {
            New-Item -ItemType Directory -Path $saveDir -Force | Out-Null
        }

        $planF = if ($null -ne $BoxPlanEntry.PlanFood)  { [double]$BoxPlanEntry.PlanFood }  else { 0.0 }
        $planW = if ($null -ne $BoxPlanEntry.PlanWood)  { [double]$BoxPlanEntry.PlanWood }  else { 0.0 }
        $planS = if ($null -ne $BoxPlanEntry.PlanStone) { [double]$BoxPlanEntry.PlanStone } else { 0.0 }
        $planG = if ($null -ne $BoxPlanEntry.PlanGold)  { [double]$BoxPlanEntry.PlanGold }  else { 0.0 }

        $delF = if ($null -ne $BoxPlanEntry.DeliveredFood)  { [double]$BoxPlanEntry.DeliveredFood }  else { 0.0 }
        $delW = if ($null -ne $BoxPlanEntry.DeliveredWood)  { [double]$BoxPlanEntry.DeliveredWood }  else { 0.0 }
        $delS = if ($null -ne $BoxPlanEntry.DeliveredStone) { [double]$BoxPlanEntry.DeliveredStone } else { 0.0 }
        $delG = if ($null -ne $BoxPlanEntry.DeliveredGold)  { [double]$BoxPlanEntry.DeliveredGold }  else { 0.0 }

        $remF = [long][Math]::Max(0L, [Math]::Round(($planF - $delF) * 1000000.0))
        $remW = [long][Math]::Max(0L, [Math]::Round(($planW - $delW) * 1000000.0))
        $remS = [long][Math]::Max(0L, [Math]::Round(($planS - $delS) * 1000000.0))
        $remG = [long][Math]::Max(0L, [Math]::Round(($planG - $delG) * 1000000.0))

        $flagFile = Join-Path $saveDir "autoorder.on"
        $cfgFile  = Join-Path $saveDir "autoorder_cfg.txt"
        if (($remF + $remW + $remS + $remG) -le 0L) {
            Remove-FlagFileIfExists $flagFile
            Remove-FlagFileIfExists $cfgFile
            return $false
        }

        $ordId  = if ($Order.Id) { ([string]$Order.Id -replace '[\r\n|]', '').Trim() } else { "" }
        $runTok = if ($BoxPlanEntry.RunToken) { ([string]$BoxPlanEntry.RunToken -replace '[\r\n|]', '').Trim() } else { "" }
        $sndPid = if ($BoxPlanEntry.RoleId -and ([string]$BoxPlanEntry.RoleId -match '^\d+$')) { [string]$BoxPlanEntry.RoleId } else { "0" }
        $tgtX   = 0; [void][int]::TryParse([string]$Order.CoordX, [ref]$tgtX)
        $tgtY   = 0; [void][int]::TryParse([string]$Order.CoordY, [ref]$tgtY)
        $tgtPid = 0L
        if ($null -ne $Order.RecipientPlayerId) {
            try { $tgtPid = [Math]::Max(0L, [long]$Order.RecipientPlayerId) } catch { $tgtPid = 0L }
        }
        $rawSrv = if ($Order.Server) { [string]$Order.Server } elseif ($BoxPlanEntry.Server) { [string]$BoxPlanEntry.Server } else { "" }
        $tgtSrvStr = ""
        if ($rawSrv) {
            if (Get-Command Convert-RoKKingdomCodeToRealServer -ErrorAction SilentlyContinue) {
                $tgtSrvStr = Convert-RoKKingdomCodeToRealServer $rawSrv
            } else {
                $tgtSrvStr = ($rawSrv -replace '[^0-9]', '').Trim()
            }
        }
        $tgtSrv = 0L
        if ($tgtSrvStr) { [void][long]::TryParse($tgtSrvStr, [ref]$tgtSrv) }
        $resvM = if ($null -ne $Order.ReserveM) { [Math]::Max(0.0, [double]$Order.ReserveM) } else { 1.0 }
        $resvRaw = [long][Math]::Max(0L, [Math]::Round($resvM * 1000000.0))
        $recallMs = 120000
        if ($null -ne $Order.RecallTimeoutMs) {
            try {
                $tmpMs = [int]$Order.RecallTimeoutMs
                if ($tmpMs -gt 0) { $recallMs = $tmpMs }
            } catch {}
        }
        $restoreFarm = 1
        if ($null -ne $Order.RestoreFarm) {
            $rfRaw = ([string]$Order.RestoreFarm).Trim().ToLowerInvariant()
            if ($rfRaw -eq "0" -or $rfRaw -eq "false") { $restoreFarm = 0 }
        }

        $lines = @(
            "ORDER_ID=$ordId",
            "RUN_TOKEN=$runTok",
            "SENDER_PID=$sndPid",
            "TARGET_X=$tgtX",
            "TARGET_Y=$tgtY",
            "TARGET_PID=$tgtPid",
            "TARGET_SRV=$tgtSrv",
            "RESERVE=$resvRaw",
            "FOOD=$remF",
            "WOOD=$remW",
            "STONE=$remS",
            "GOLD=$remG",
            "RECALL_TIMEOUT_MS=$recallMs",
            "RESTORE_FARM=$restoreFarm"
        )
        $cfgBody = ($lines -join "`n") + "`n"
        Set-Utf8NoBomFileIfChanged $cfgFile $cfgBody
        Set-AsciiFileIfChanged $flagFile "1"
        return $true
    } catch {
        return $false
    }
}

function Disable-BoxDirectAutoOrderSave([string]$BoxName) {
    if (-not $BoxName) { return }
    $saveDir = Join-Path $AccountsRoot "$BoxName\save"
    if (-not [System.IO.Directory]::Exists($saveDir)) { return }
    foreach ($fn in @("autoorder.on", "autoorder_cfg.txt")) {
        Remove-FlagFileIfExists (Join-Path $saveDir $fn)
    }
    $resumePath = Join-Path $saveDir "autoorder_farm_resume.txt"
    if ([System.IO.File]::Exists($resumePath)) {
        try {
            [System.IO.File]::SetLastWriteTimeUtc($resumePath, [DateTime]::UtcNow)
        } catch {}
    }
}

function Disable-AllBoxesAllAutomationFlags {
    Disable-AllBoxesAutoFog
    Disable-AllBoxesAutoCave
    Disable-AllBoxesAutoFarm
    Disable-AllBoxesAutoBarb
    Disable-AllBoxesAutoHarvest
    Disable-AllBoxesAutoTrain
    Disable-AllBoxesAutoBuild
    Disable-AllBoxesAutoResearch
    Disable-AllBoxesAutoCommander
    Disable-AllBoxesAutoRift
    Disable-AllBoxesAutoGift
    Disable-AllBoxesAutoAlliance
    Disable-AllBoxesAutoAllianceBuild
    Disable-AllBoxesAutoClan
    Disable-AllBoxesAutoMarket
    Disable-AllBoxesAutoUse
    Disable-AllBoxesAutoEvent
    Sync-AllBoxesAutoRotateSave $false
    foreach ($bn in (Get-AllAccountBoxNamesFast)) {
        Disable-BoxDirectAutoClanSave $bn
        Disable-BoxDirectAutoEventSave $bn
        Disable-BoxDirectAutoRotateSave $bn
        Disable-BoxDirectAutoTutorialSave $bn
        Disable-BoxDirectAutoOrderSave $bn
    }
}
