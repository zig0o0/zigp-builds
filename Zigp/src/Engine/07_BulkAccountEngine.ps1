# ==============================================================================
# ENGINE 07: BULK ACCOUNT PARSER, PREVIEW & AUTO BOX CREATION ENGINE
# ==============================================================================

if (-not ("RoKBulkEngineNative" -as [type])) {
    $bulkCs = @"
using System;
using System.Collections;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;

public static class RoKBulkEngineNative
{
    private const uint GENERIC_WRITE = 0x40000000;
    private const uint FILE_SHARE_READ = 0x00000001;
    private const uint FILE_SHARE_WRITE = 0x00000002;
    private const uint FILE_SHARE_DELETE = 0x00000004;
    private const uint OPEN_EXISTING = 3;
    private const uint FILE_FLAG_BACKUP_SEMANTICS = 0x02000000;
    private const uint FILE_FLAG_OPEN_REPARSE_POINT = 0x00200000;
    private const uint FSCTL_SET_REPARSE_POINT = 0x000900A4;
    private const uint IO_REPARSE_TAG_MOUNT_POINT = 0xA0000003;

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern bool CreateHardLinkW(string lpFileName, string lpExistingFileName, IntPtr lpSecurityAttributes);

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern IntPtr CreateFileW(
        string lpFileName,
        uint dwDesiredAccess,
        uint dwShareMode,
        IntPtr lpSecurityAttributes,
        uint dwCreationDisposition,
        uint dwFlagsAndAttributes,
        IntPtr hTemplateFile);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool DeviceIoControl(
        IntPtr hDevice,
        uint dwIoControlCode,
        byte[] lpInBuffer,
        int nInBufferSize,
        IntPtr lpOutBuffer,
        int nOutBufferSize,
        out int lpBytesReturned,
        IntPtr lpOverlapped);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool CloseHandle(IntPtr hObject);

    public static bool CreateJunctionFast(string linkPath, string targetPath)
    {
        if (string.IsNullOrEmpty(linkPath) || string.IsNullOrEmpty(targetPath)) return false;
        try
        {
            string fullTarget = Path.GetFullPath(targetPath).TrimEnd('\\');
            if (fullTarget.Length == 2 && fullTarget[1] == ':') fullTarget += "\\";
            if (!Directory.Exists(linkPath)) Directory.CreateDirectory(linkPath);

            IntPtr hDir = CreateFileW(
                linkPath,
                GENERIC_WRITE,
                FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
                IntPtr.Zero,
                OPEN_EXISTING,
                FILE_FLAG_BACKUP_SEMANTICS | FILE_FLAG_OPEN_REPARSE_POINT,
                IntPtr.Zero);

            if (hDir == IntPtr.Zero || hDir == new IntPtr(-1)) return false;
            try
            {
                byte[] subBytes = Encoding.Unicode.GetBytes(@"\??\" + fullTarget);
                byte[] prtBytes = Encoding.Unicode.GetBytes(fullTarget);
                int dataLen = 8 + subBytes.Length + 2 + prtBytes.Length + 2;
                int bufSize = 8 + dataLen;
                byte[] buf = new byte[bufSize];

                byte[] tagB = BitConverter.GetBytes(IO_REPARSE_TAG_MOUNT_POINT);
                Buffer.BlockCopy(tagB, 0, buf, 0, 4);
                byte[] rdlB = BitConverter.GetBytes((ushort)dataLen);
                Buffer.BlockCopy(rdlB, 0, buf, 4, 2);
                byte[] subLenB = BitConverter.GetBytes((ushort)subBytes.Length);
                Buffer.BlockCopy(subLenB, 0, buf, 10, 2);
                byte[] prtOffB = BitConverter.GetBytes((ushort)(subBytes.Length + 2));
                Buffer.BlockCopy(prtOffB, 0, buf, 12, 2);
                byte[] prtLenB = BitConverter.GetBytes((ushort)prtBytes.Length);
                Buffer.BlockCopy(prtLenB, 0, buf, 14, 2);

                Buffer.BlockCopy(subBytes, 0, buf, 16, subBytes.Length);
                Buffer.BlockCopy(prtBytes, 0, buf, 16 + subBytes.Length + 2, prtBytes.Length);

                int returned;
                return DeviceIoControl(hDir, FSCTL_SET_REPARSE_POINT, buf, bufSize, IntPtr.Zero, 0, out returned, IntPtr.Zero);
            }
            finally
            {
                CloseHandle(hDir);
            }
        }
        catch
        {
            return false;
        }
    }

    public static bool HardlinkOrCopyFast(string srcFile, string dstFile)
    {
        if (string.IsNullOrEmpty(srcFile) || string.IsNullOrEmpty(dstFile)) return false;
        try
        {
            if (File.Exists(dstFile)) return true;
            if (CreateHardLinkW(dstFile, srcFile, IntPtr.Zero)) return true;
            File.Copy(srcFile, dstFile, true);
            return true;
        }
        catch
        {
            return false;
        }
    }

    public static void PrepareBoxLayoutFast(string accDir, string srcBinDir, string targetGameDir)
    {
        if (string.IsNullOrEmpty(accDir) || string.IsNullOrEmpty(targetGameDir)) return;
        try
        {
            string effBinDir = (!string.IsNullOrEmpty(srcBinDir) && Directory.Exists(srcBinDir)) ? srcBinDir : targetGameDir;
            if (Directory.Exists(effBinDir))
            {
                foreach (string sf in Directory.GetFiles(effBinDir))
                {
                    string df = Path.Combine(accDir, Path.GetFileName(sf));
                    HardlinkOrCopyFast(sf, df);
                }
            }
            string baseMd = Path.Combine(targetGameDir, "MASS_Data");
            string accMd = Path.Combine(accDir, "MASS_Data");
            if (Directory.Exists(baseMd) && !Directory.Exists(accMd))
            {
                CreateJunctionFast(accMd, baseMd);
            }
            string baseSave = Path.Combine(targetGameDir, "save");
            string accSave = Path.Combine(accDir, "save");
            if (Directory.Exists(baseSave) && Directory.Exists(accSave))
            {
                string[] subFolders = new string[] { "CHF", "SU", "optional_dlc" };
                for (int i = 0; i < subFolders.Length; i++)
                {
                    string sfPath = Path.Combine(baseSave, subFolders[i]);
                    string dfPath = Path.Combine(accSave, subFolders[i]);
                    if (Directory.Exists(sfPath) && !Directory.Exists(dfPath))
                    {
                        CreateJunctionFast(dfPath, sfPath);
                    }
                }
            }
        }
        catch {}
    }

    public static Func<CancellationToken, object> CreateChunkedLoopWork(
        int totalCount,
        int chunkSize,
        SynchronizationContext syncCtx,
        SendOrPostCallback onChunk,
        ManualResetEventSlim chunkDoneEvent,
        CancellationTokenSource cancelSource)
    {
        return delegate(CancellationToken token)
        {
            if (totalCount <= 0 || syncCtx == null || onChunk == null || chunkDoneEvent == null)
            {
                return false;
            }
            int effChunk = chunkSize > 0 ? chunkSize : 5;
            for (int start = 0; start < totalCount; start += effChunk)
            {
                if (token.IsCancellationRequested || (cancelSource != null && cancelSource.IsCancellationRequested))
                {
                    return true;
                }
                int end = Math.Min(totalCount, start + effChunk);
                chunkDoneEvent.Reset();
                try
                {
                    syncCtx.Post(onChunk, new int[] { start, end });
                }
                catch
                {
                    return false;
                }
                try
                {
                    if (!chunkDoneEvent.Wait(15000, token))
                    {
                        return false;
                    }
                }
                catch (OperationCanceledException)
                {
                    return true;
                }
            }
            return (token.IsCancellationRequested || (cancelSource != null && cancelSource.IsCancellationRequested));
        };
    }

    public static Func<CancellationToken, object> CreateChunkedLoopWork(
        int totalCount,
        int chunkSize,
        SynchronizationContext syncCtx,
        SendOrPostCallback onChunk,
        ManualResetEventSlim chunkDoneEvent,
        CancellationTokenSource cancelSource,
        string callbackId)
    {
        return delegate(CancellationToken token)
        {
            bool cancelled = false;
            if (totalCount > 0 && syncCtx != null && onChunk != null && chunkDoneEvent != null)
            {
                int effChunk = chunkSize > 0 ? chunkSize : 5;
                for (int start = 0; start < totalCount; start += effChunk)
                {
                    if (token.IsCancellationRequested || (cancelSource != null && cancelSource.IsCancellationRequested))
                    {
                        cancelled = true;
                        break;
                    }
                    int end = Math.Min(totalCount, start + effChunk);
                    chunkDoneEvent.Reset();
                    try
                    {
                        syncCtx.Post(onChunk, new object[] { callbackId ?? "", start, end });
                    }
                    catch
                    {
                        break;
                    }
                    try
                    {
                        if (!chunkDoneEvent.Wait(15000, token))
                        {
                            break;
                        }
                    }
                    catch (OperationCanceledException)
                    {
                        cancelled = true;
                        break;
                    }
                }
                if (!cancelled && (token.IsCancellationRequested || (cancelSource != null && cancelSource.IsCancellationRequested)))
                {
                    cancelled = true;
                }
            }
            Hashtable wrap = new Hashtable(StringComparer.OrdinalIgnoreCase);
            wrap["CallbackId"] = callbackId ?? "";
            wrap["Cancelled"] = cancelled;
            return (object)wrap;
        };
    }

    public sealed class BulkBoxPlanItem
    {
        public string BoxName;
        public string AccDir;
        public string TargetGameDir;
        public string MasterBinDir;
        public string LaunchToken;
        public string GameVersion;
        public string Username;
        public string Password;
        public string BoundUsername;
        public string Label;
        public string OnboardingMode;
        public string Proxy;
        public string BindIp;
        public string LoginStatus;
        public int StarterCivId;
        public int TargetZone;
        public string TargetKingdom;
        public string RealServerId;
        public string DispKingdom;
        public int WinW;
        public int WinH;
        public int TargetFps;
        public bool KeepGameSize;
        public bool LowGpuPreset;
        public bool IsPureManual;
        public bool IsUpdate;
        public bool ClearSession;
        public bool PxChanged;
        public bool VerChanged;
        public string ExistingIdfa;
        public string ExistingGid;
        public string ExistingInstallId;
        public int LineNumber;
    }

    public sealed class BulkBatchContext
    {
        public string AccountsRoot;
        public string ConfigRoot;
        public string MetaFile;
        public string SandboxieIniPath;
        public string SbieIniExe;
        public string SbieStartExe;
        public string HostLimpcDir;
        public string EnvUserName;
        public bool IsTestMode;
        public bool IsGuestMode;
        public int ChunkSize;
        public int CheckpointInterval;
        public string CallbackId;
        public ConcurrentQueue<object[]> ProgressQueue;
        public ManualResetEventSlim ChunkAckEvent;
        public CancellationTokenSource UserCancelSource;
        public bool HasProgressHandler;
        public Hashtable InitialMetaMap;
        public BulkBoxPlanItem[] Items;
    }

    private static readonly object _metaFileLock = new object();
    private static readonly object _sbieIniLock = new object();

    private static string NewHex32()
    {
        return Guid.NewGuid().ToString("N").ToUpperInvariant();
    }

    private static string NewHex16()
    {
        return Guid.NewGuid().ToString("N").Substring(0, 16).ToLowerInvariant();
    }

    private static string ComputeMd5Hex(byte[] data)
    {
        using (MD5 md5 = MD5.Create())
        {
            byte[] h = md5.ComputeHash(data);
            StringBuilder sb = new StringBuilder(32);
            for (int i = 0; i < h.Length; i++) sb.Append(h[i].ToString("x2"));
            return sb.ToString();
        }
    }

    private static void ComputeHwProfile(string accName, string idfa, out string mac, out string disk, out string pcName)
    {
        string seed = string.IsNullOrEmpty(idfa) ? accName : (accName + "|" + idfa);
        byte[] bytes;
        using (SHA256 sha = SHA256.Create())
        {
            bytes = sha.ComputeHash(Encoding.UTF8.GetBytes(seed));
        }
        mac = string.Format("02-{0:X2}-{1:X2}-{2:X2}-{3:X2}-{4:X2}", bytes[0], bytes[1], bytes[2], bytes[3], bytes[4]);
        disk = string.Format("{0:X2}{1:X2}{2:X2}{3:X2}", bytes[5], bytes[6], bytes[7], bytes[8]);
        string pcHex = string.Format("{0:X2}{1:X2}{2:X2}{3:X2}", bytes[9], bytes[10], bytes[11], bytes[12]).Substring(0, 7);
        pcName = "DESKTOP-" + pcHex;
    }

    private static byte[] ComputeLimpcAcifBytes(string jsonText)
    {
        if (string.IsNullOrEmpty(jsonText)) return null;
        try
        {
            byte[] utf8 = Encoding.UTF8.GetBytes(jsonText);
            int rem = utf8.Length % 16;
            int padLen = (rem == 0) ? 0 : (16 - rem);
            byte[] padded = new byte[utf8.Length + padLen];
            Buffer.BlockCopy(utf8, 0, padded, 0, utf8.Length);
            using (Aes aes = Aes.Create())
            {
                aes.Mode = CipherMode.CBC;
                aes.Padding = PaddingMode.None;
                aes.Key = Encoding.ASCII.GetBytes("mnopaefghijnopqr");
                aes.IV = Encoding.ASCII.GetBytes("12aaFDSAkamfdsa1");
                using (ICryptoTransform enc = aes.CreateEncryptor())
                {
                    byte[] cipher = enc.TransformFinalBlock(padded, 0, padded.Length);
                    string b64 = Convert.ToBase64String(cipher);
                    if (b64.Length > 72) b64 = b64.Substring(0, 72) + "\r\n" + b64.Substring(72);
                    return Encoding.ASCII.GetBytes(b64);
                }
            }
        }
        catch
        {
            return null;
        }
    }

    private static string JsonEscape(string s)
    {
        if (s == null) return "";
        StringBuilder sb = new StringBuilder(s.Length + 8);
        for (int i = 0; i < s.Length; i++)
        {
            char c = s[i];
            if (c == '\\') sb.Append("\\\\");
            else if (c == '"') sb.Append("\\\"");
            else if (c == '\r') sb.Append("\\r");
            else if (c == '\n') sb.Append("\\n");
            else if (c == '\t') sb.Append("\\t");
            else if (c < 0x20 || c > 0x7E) sb.AppendFormat("\\u{0:X4}", (int)c);
            else sb.Append(c);
        }
        return sb.ToString();
    }

    private static string SerializeMetaDictJson(Dictionary<string, Hashtable> dict)
    {
        List<string> keys = new List<string>(dict.Keys);
        keys.Sort(StringComparer.Ordinal);
        StringBuilder sb = new StringBuilder(keys.Count * 512 + 16);
        sb.Append("{\r\n");
        for (int i = 0; i < keys.Count; i++)
        {
            string k = keys[i];
            Hashtable e = dict[k];
            if (e == null) continue;
            if (i > 0) sb.Append(",\r\n");
            sb.Append("  \"").Append(JsonEscape(k)).Append("\": {\r\n");
            AppendJsonStr(sb, "Label", e["Label"], true);
            AppendJsonStr(sb, "Username", e["Username"], true);
            AppendJsonStr(sb, "Password", e["Password"], true);
            AppendJsonStr(sb, "BoundUsername", e["BoundUsername"], true);
            AppendJsonStr(sb, "Phone", e["Phone"], true);
            AppendJsonBool(sb, "PhoneVerified", e["PhoneVerified"], true);
            AppendJsonStr(sb, "LastOtp", e["LastOtp"], true);
            AppendJsonStr(sb, "Proxy", e["Proxy"], true);
            AppendJsonStr(sb, "Idfa", e["Idfa"], true);
            AppendJsonStr(sb, "Gid", e["Gid"], true);
            AppendJsonStr(sb, "InstallId", e["InstallId"], true);
            AppendJsonStr(sb, "SelectedRoleId", e["SelectedRoleId"], true);
            AppendJsonStr(sb, "SelectedServerId", e["SelectedServerId"], true);
            AppendJsonStr(sb, "OnboardingMode", e["OnboardingMode"], true);
            AppendJsonInt(sb, "StarterCivId", e["StarterCivId"], true);
            AppendJsonStr(sb, "TargetKingdom", e["TargetKingdom"], true);
            AppendJsonInt(sb, "TargetZone", e["TargetZone"], true);
            AppendJsonStr(sb, "GameVersion", e["GameVersion"], true);
            AppendJsonStr(sb, "LoginStatus", e["LoginStatus"], true);
            AppendJsonStr(sb, "LoginStatusReason", e["LoginStatusReason"], true);
            AppendJsonStr(sb, "LastLoginUtc", e["LastLoginUtc"], true);
            AppendJsonBool(sb, "NoRun", e["NoRun"], true);
            AppendJsonBool(sb, "TasksPaused", e["TasksPaused"], true);
            AppendJsonBool(sb, "SecondPasswordSet", e["SecondPasswordSet"], false);
            sb.Append("  }");
        }
        sb.Append("\r\n}");
        return sb.ToString();
    }

    private static void AppendJsonStr(StringBuilder sb, string k, object v, bool comma)
    {
        sb.Append("    \"").Append(k).Append("\": \"").Append(JsonEscape(v != null ? v.ToString() : "")).Append(comma ? "\",\r\n" : "\"\r\n");
    }

    private static void AppendJsonBool(StringBuilder sb, string k, object v, bool comma)
    {
        bool b = (v is bool) ? (bool)v : false;
        sb.Append("    \"").Append(k).Append("\": ").Append(b ? "true" : "false").Append(comma ? ",\r\n" : "\r\n");
    }

    private static void AppendJsonInt(StringBuilder sb, string k, object v, bool comma)
    {
        int n = 0;
        if (v != null) { try { n = Convert.ToInt32(v); } catch { } }
        sb.Append("    \"").Append(k).Append("\": ").Append(n).Append(comma ? ",\r\n" : "\r\n");
    }

    private static void WriteMetaFileAtomicCSharp(string metaFile, Dictionary<string, Hashtable> dict)
    {
        if (string.IsNullOrEmpty(metaFile)) return;
        lock (_metaFileLock)
        {
            string parent = Path.GetDirectoryName(metaFile);
            if (!string.IsNullOrEmpty(parent) && !Directory.Exists(parent)) Directory.CreateDirectory(parent);
            string json = SerializeMetaDictJson(dict);
            string tmp = metaFile + ".tmp." + Process.GetCurrentProcess().Id + "." + Thread.CurrentThread.ManagedThreadId;
            File.WriteAllText(tmp, json, new UTF8Encoding(false));
            if (File.Exists(metaFile))
            {
                try { File.Replace(tmp, metaFile, null, true); }
                catch
                {
                    File.Copy(tmp, metaFile, true);
                    try { File.Delete(tmp); } catch { }
                }
            }
            else
            {
                File.Move(tmp, metaFile);
            }
        }
    }

    private sealed class JsonMiniParser
    {
        private readonly string _s;
        private int _i;
        public JsonMiniParser(string s) { _s = s ?? ""; _i = 0; }
        private void SkipWs()
        {
            while (_i < _s.Length && char.IsWhiteSpace(_s[_i])) _i++;
        }
        public object ParseValue()
        {
            SkipWs();
            if (_i >= _s.Length) return null;
            char c = _s[_i];
            if (c == '{') return ParseObject();
            if (c == '[') return ParseArray();
            if (c == '"') return ParseString();
            if (c == 't' && _i + 4 <= _s.Length && _s.Substring(_i, 4) == "true") { _i += 4; return true; }
            if (c == 'f' && _i + 5 <= _s.Length && _s.Substring(_i, 5) == "false") { _i += 5; return false; }
            if (c == 'n' && _i + 4 <= _s.Length && _s.Substring(_i, 4) == "null") { _i += 4; return null; }
            int start = _i;
            while (_i < _s.Length && (char.IsDigit(_s[_i]) || _s[_i] == '-' || _s[_i] == '+' || _s[_i] == '.' || _s[_i] == 'e' || _s[_i] == 'E')) _i++;
            if (_i == start) { _i++; return null; }
            string numStr = _s.Substring(start, _i - start);
            int iv;
            if (int.TryParse(numStr, out iv)) return iv;
            long lv;
            if (long.TryParse(numStr, out lv)) return lv;
            double dv;
            if (double.TryParse(numStr, System.Globalization.NumberStyles.Float, System.Globalization.CultureInfo.InvariantCulture, out dv)) return dv;
            return 0;
        }
        private Hashtable ParseObject()
        {
            Hashtable ht = new Hashtable(StringComparer.OrdinalIgnoreCase);
            _i++;
            SkipWs();
            if (_i < _s.Length && _s[_i] == '}') { _i++; return ht; }
            while (_i < _s.Length)
            {
                SkipWs();
                if (_i >= _s.Length) break;
                if (_s[_i] == '}') { _i++; break; }
                string key = ParseString();
                SkipWs();
                if (_i < _s.Length && _s[_i] == ':') _i++;
                object val = ParseValue();
                if (key != null) ht[key] = val;
                SkipWs();
                if (_i < _s.Length && _s[_i] == ',') { _i++; continue; }
                if (_i < _s.Length && _s[_i] == '}') { _i++; break; }
                break;
            }
            return ht;
        }
        private ArrayList ParseArray()
        {
            ArrayList arr = new ArrayList();
            _i++;
            SkipWs();
            if (_i < _s.Length && _s[_i] == ']') { _i++; return arr; }
            while (_i < _s.Length)
            {
                SkipWs();
                if (_i >= _s.Length) break;
                if (_i < _s.Length && _s[_i] == ']') { _i++; break; }
                arr.Add(ParseValue());
                SkipWs();
                if (_i < _s.Length && _s[_i] == ',') { _i++; continue; }
                if (_i < _s.Length && _s[_i] == ']') { _i++; break; }
                break;
            }
            return arr;
        }
        private string ParseString()
        {
            if (_i >= _s.Length || _s[_i] != '"') return "";
            _i++;
            StringBuilder sb = new StringBuilder();
            while (_i < _s.Length)
            {
                char c = _s[_i++];
                if (c == '"') return sb.ToString();
                if (c == '\\' && _i < _s.Length)
                {
                    char e = _s[_i++];
                    if (e == '"' || e == '\\' || e == '/') sb.Append(e);
                    else if (e == 'b') sb.Append('\b');
                    else if (e == 'f') sb.Append('\f');
                    else if (e == 'n') sb.Append('\n');
                    else if (e == 'r') sb.Append('\r');
                    else if (e == 't') sb.Append('\t');
                    else if (e == 'u' && _i + 4 <= _s.Length)
                    {
                        int code;
                        if (int.TryParse(_s.Substring(_i, 4), System.Globalization.NumberStyles.HexNumber, null, out code))
                        {
                            sb.Append((char)code);
                            _i += 4;
                        }
                    }
                }
                else sb.Append(c);
            }
            return sb.ToString();
        }
    }

    private static Hashtable ReadMetaFileCSharp(string metaFile, string accountsRoot)
    {
        Hashtable res = new Hashtable(StringComparer.OrdinalIgnoreCase);
        if (string.IsNullOrEmpty(metaFile) || !File.Exists(metaFile)) return res;
        string raw = null;
        lock (_metaFileLock)
        {
            try { raw = File.ReadAllText(metaFile, new UTF8Encoding(false)); } catch { raw = null; }
        }
        if (string.IsNullOrWhiteSpace(raw) || raw.Trim().Length <= 2) return res;
        try
        {
            Hashtable parsed = new JsonMiniParser(raw).ParseValue() as Hashtable;
            if (parsed == null) return res;
            bool hasAccRoot = !string.IsNullOrEmpty(accountsRoot) && Directory.Exists(accountsRoot);
            foreach (DictionaryEntry de in parsed)
            {
                string boxName = de.Key != null ? de.Key.ToString() : "";
                if (string.IsNullOrEmpty(boxName)) continue;
                if (hasAccRoot && !Directory.Exists(Path.Combine(accountsRoot, boxName))) continue;
                Hashtable src = de.Value as Hashtable;
                if (src == null)
                {
                    Hashtable h = new Hashtable(StringComparer.OrdinalIgnoreCase);
                    h["Label"] = de.Value != null ? de.Value.ToString() : "";
                    src = h;
                }
                res[boxName] = src;
            }
        }
        catch { }
        return res;
    }

    private static void RunHiddenExeWait(string exePath, string args, int timeoutMs)
    {
        if (string.IsNullOrEmpty(exePath) || !File.Exists(exePath)) return;
        try
        {
            ProcessStartInfo psi = new ProcessStartInfo();
            psi.FileName = exePath;
            psi.Arguments = args ?? "";
            psi.UseShellExecute = false;
            psi.CreateNoWindow = true;
            using (Process p = Process.Start(psi))
            {
                if (p != null) p.WaitForExit(timeoutMs);
            }
        }
        catch { }
    }

    private static void WriteTextIfChangedAscii(string path, string content)
    {
        try
        {
            if (File.Exists(path))
            {
                string old = File.ReadAllText(path, Encoding.ASCII);
                if (old == content) return;
            }
            File.WriteAllText(path, content, Encoding.ASCII);
        }
        catch { }
    }

    private static void WriteBytesIfMissing(string path, byte[] data)
    {
        if (data == null || string.IsNullOrEmpty(path)) return;
        try
        {
            string dir = Path.GetDirectoryName(path);
            if (!string.IsNullOrEmpty(dir) && !Directory.Exists(dir)) Directory.CreateDirectory(dir);
            if (!File.Exists(path)) File.WriteAllBytes(path, data);
        }
        catch { }
    }

    private static void FlushTestSandboxieIniBatch(string iniPath, List<string[]> secPairs)
    {
        if (string.IsNullOrEmpty(iniPath) || secPairs == null || secPairs.Count == 0) return;
        if (string.Equals(iniPath, @"C:\Windows\Sandboxie.ini", StringComparison.OrdinalIgnoreCase)) return;
        lock (_sbieIniLock)
        {
            try
            {
                string dir = Path.GetDirectoryName(iniPath);
                if (!string.IsNullOrEmpty(dir) && !Directory.Exists(dir)) Directory.CreateDirectory(dir);
                string curIni = File.Exists(iniPath) ? File.ReadAllText(iniPath) : "";
                for (int i = 0; i < secPairs.Count; i++)
                {
                    string boxClean = secPairs[i][0];
                    string newSec = secPairs[i][1];
                    string pat = @"(?msi)^\[" + Regex.Escape(boxClean) + @"\]\r?\n.*?(?=^\[|\z)";
                    if (Regex.IsMatch(curIni, pat))
                    {
                        curIni = Regex.Replace(curIni, pat, newSec);
                    }
                    else
                    {
                        curIni = curIni.TrimEnd() + (string.IsNullOrWhiteSpace(curIni) ? "" : "\r\n\r\n") + newSec;
                    }
                }
                File.WriteAllText(iniPath, curIni, new UTF8Encoding(false));
            }
            catch { }
        }
    }

    public static Func<CancellationToken, object> CreateBatchWork(BulkBatchContext ctx)
    {
        return delegate(CancellationToken engineToken)
        {
            bool cancelled = false;
            List<string> createdBoxes = new List<string>();
            List<string> updatedBoxes = new List<string>();
            bool hasAnyProxy = false;

            Dictionary<string, Hashtable> metaDict = new Dictionary<string, Hashtable>(StringComparer.OrdinalIgnoreCase);
            if (ctx.InitialMetaMap != null)
            {
                foreach (DictionaryEntry de in ctx.InitialMetaMap)
                {
                    string mk = de.Key != null ? de.Key.ToString() : "";
                    if (string.IsNullOrEmpty(mk)) continue;
                    Hashtable ht = de.Value as Hashtable;
                    if (ht != null) metaDict[mk] = (Hashtable)ht.Clone();
                }
            }

            if (!ctx.IsTestMode)
            {
                if (string.IsNullOrEmpty(ctx.SbieStartExe))
                {
                    string[] stCands = new string[] {
                        @"C:\Program Files\Sandboxie-Plus\Start.exe",
                        @"C:\Program Files\Sandboxie\Start.exe",
                        @"C:\Program Files (x86)\Sandboxie-Plus\Start.exe",
                        @"C:\Program Files (x86)\Sandboxie\Start.exe"
                    };
                    for (int si = 0; si < stCands.Length; si++) { if (File.Exists(stCands[si])) { ctx.SbieStartExe = stCands[si]; break; } }
                }
                if (string.IsNullOrEmpty(ctx.SbieIniExe))
                {
                    string[] iniCands = new string[] {
                        !string.IsNullOrEmpty(ctx.SbieStartExe) ? Path.Combine(Path.GetDirectoryName(ctx.SbieStartExe), "SbieIni.exe") : "",
                        @"C:\Program Files\Sandboxie-Plus\SbieIni.exe",
                        @"C:\Program Files\Sandboxie\SbieIni.exe",
                        @"C:\Program Files (x86)\Sandboxie-Plus\SbieIni.exe",
                        @"C:\Program Files (x86)\Sandboxie\SbieIni.exe"
                    };
                    for (int ii = 0; ii < iniCands.Length; ii++) { if (!string.IsNullOrEmpty(iniCands[ii]) && File.Exists(iniCands[ii])) { ctx.SbieIniExe = iniCands[ii]; break; } }
                }
            }
            List<string[]> pendingTestIni = new List<string[]>();
            List<string> pendingSbieCmds = new List<string>();
            if (!ctx.IsTestMode && !string.IsNullOrEmpty(ctx.SbieIniExe))
            {
                pendingSbieCmds.Add("set GlobalSettings HideMessage \"*\"");
            }

            CancellationToken userToken = ctx.UserCancelSource != null ? ctx.UserCancelSource.Token : CancellationToken.None;
            using (CancellationTokenSource linked = CancellationTokenSource.CreateLinkedTokenSource(engineToken, userToken))
            {
                CancellationToken ct = linked.Token;
                int total = ctx.Items != null ? ctx.Items.Length : 0;
                int effChunk = ctx.ChunkSize > 0 ? ctx.ChunkSize : 5;
                int effChkpt = ctx.CheckpointInterval > 0 ? ctx.CheckpointInterval : 25;
                UTF8Encoding utf8NoBom = new UTF8Encoding(false);

                for (int i = 0; i < total; i++)
                {
                    if (ct.IsCancellationRequested)
                    {
                        cancelled = true;
                        break;
                    }

                    BulkBoxPlanItem it = ctx.Items[i];
                    if (it == null) continue;

                    string saveDir = Path.Combine(it.AccDir, "save");
                    string profDir = Path.Combine(it.AccDir, "Profile");
                    if (!Directory.Exists(it.AccDir)) Directory.CreateDirectory(it.AccDir);
                    if (!Directory.Exists(saveDir)) Directory.CreateDirectory(saveDir);
                    string mailDir = Path.Combine(saveDir, "mailcache");
                    if (!Directory.Exists(mailDir)) Directory.CreateDirectory(mailDir);
                    string roamDir = Path.Combine(profDir, @"AppData\Roaming");
                    if (!Directory.Exists(roamDir)) Directory.CreateDirectory(roamDir);
                    string locDir = Path.Combine(profDir, @"AppData\Local");
                    if (!Directory.Exists(locDir)) Directory.CreateDirectory(locDir);
                    string lowDir = Path.Combine(profDir, @"LocalLow\LegouTech\Rise of Kingdoms");
                    if (!Directory.Exists(lowDir)) Directory.CreateDirectory(lowDir);

                    if (!it.IsUpdate || !Directory.Exists(Path.Combine(it.AccDir, "MASS_Data")))
                    {
                        PrepareBoxLayoutFast(it.AccDir, it.MasterBinDir, it.TargetGameDir);
                    }

                    string idfa = !string.IsNullOrEmpty(it.ExistingIdfa) ? it.ExistingIdfa : NewHex32();
                    string gid = !string.IsNullOrEmpty(it.ExistingGid) ? it.ExistingGid : NewHex16();
                    string instId = !string.IsNullOrEmpty(it.ExistingInstallId) ? it.ExistingInstallId : NewHex32();
                    string hwMac, hwDisk, hwPc;
                    ComputeHwProfile(it.BoxName, idfa, out hwMac, out hwDisk, out hwPc);

                    if (it.ClearSession)
                    {
                        foreach (string sf in new string[] { "LoginData", "playAppUid" })
                        {
                            string sp = Path.Combine(saveDir, sf);
                            try { if (File.Exists(sp)) File.Delete(sp); } catch { }
                        }
                        string sdkIdClr = string.Equals(it.GameVersion, "vn", StringComparison.OrdinalIgnoreCase) ? "6626468" : "2104267";
                        foreach (string acPath in new string[] {
                            Path.Combine(profDir, @".limpc\" + sdkIdClr + @"\prod\acif.dat"),
                            Path.Combine(saveDir, @"limpc\" + sdkIdClr + @"\prod\acif.dat")
                        })
                        {
                            try { if (File.Exists(acPath)) File.Delete(acPath); } catch { }
                        }
                    }

                    WriteTextIfChangedAscii(Path.Combine(saveDir, "gid.txt"), gid);
                    WriteTextIfChangedAscii(Path.Combine(saveDir, "install.json"), "{\"install_id\":\"" + instId + "\",\"idfa\":\"" + idfa + "\"}");

                    if (it.TargetFps >= 4 && it.TargetFps <= 240)
                    {
                        WriteTextIfChangedAscii(Path.Combine(saveDir, "fps_cap.txt"), it.TargetFps.ToString() + "\n");
                    }
                    if (!it.KeepGameSize && it.WinW >= 320 && it.WinH >= 180)
                    {
                        WriteTextIfChangedAscii(Path.Combine(saveDir, "win_size_lock.txt"), it.WinW + "|" + it.WinH + "\n");
                    }

                    if (!it.IsPureManual)
                    {
                        WriteTextIfChangedAscii(Path.Combine(saveDir, "autotut.on"), "1");
                        if (!string.Equals(it.OnboardingMode, "EXISTING", StringComparison.OrdinalIgnoreCase) || it.StarterCivId > 0)
                        {
                            int effCiv = it.StarterCivId > 0 ? it.StarterCivId : 6;
                            try { File.WriteAllText(Path.Combine(saveDir, "autociv.cfg"), effCiv.ToString() + "\n", utf8NoBom); } catch { }
                        }
                        if (!string.IsNullOrEmpty(it.RealServerId))
                        {
                            int effZone = (it.TargetZone >= 1 && it.TargetZone <= 6) ? it.TargetZone : 0;
                            string srvLine = it.RealServerId + "|" + effZone + "|" + it.DispKingdom + "\n";
                            WriteTextIfChangedAscii(Path.Combine(saveDir, "autoserver.cfg"), srvLine);
                        }
                    }

                    if (!it.IsUpdate)
                    {
                        string e6626 = "{\"auto_login\":1,\"confirmed_eula\":[\"{\\\"eula_id\\\":\\\"gamota_gl_vietnamese\\\",\\\"eula_version\\\":0}\"],\"device_id\":\"" + idfa + "\",\"historical_acc\":[],\"last_account\":{\"account\":\"\",\"app_token\":\"\",\"app_uid\":0,\"lilith_account\":\"\",\"lilith_type\":-1,\"login_type\":0,\"open_id\":\"\",\"qr_auto_login\":0,\"qr_mode\":0},\"ver\":1}";
                        string e2104 = "{\"auto_login\":1,\"confirmed_eula\":[\"{\\\"eula_id\\\":\\\"lilith_gl_en\\\",\\\"eula_version\\\":2022031101}\"],\"device_id\":\"" + idfa + "\",\"historical_acc\":[],\"last_account\":{\"account\":\"\",\"app_token\":\"\",\"app_uid\":0,\"lilith_account\":\"\",\"lilith_type\":-1,\"login_type\":0,\"open_id\":\"\",\"qr_auto_login\":0,\"qr_mode\":0},\"ver\":1}";
                        byte[] b6626 = ComputeLimpcAcifBytes(e6626);
                        byte[] b2104 = ComputeLimpcAcifBytes(e2104);
                        WriteBytesIfMissing(Path.Combine(profDir, @".limpc\6626468\prod\acif.dat"), b6626);
                        WriteBytesIfMissing(Path.Combine(saveDir, @"limpc\6626468\prod\acif.dat"), b6626);
                        WriteBytesIfMissing(Path.Combine(profDir, @".limpc\2104267\prod\acif.dat"), b2104);
                        WriteBytesIfMissing(Path.Combine(saveDir, @"limpc\2104267\prod\acif.dat"), b2104);
                    }

                    // Build .reg & .bat
                    StringBuilder regSb = new StringBuilder(1024);
                    regSb.Append("Windows Registry Editor Version 5.00\r\n\r\n");
                    regSb.Append("[HKEY_CURRENT_USER\\Software\\Microsoft\\lilith]\r\n\"InstallGuid\"=\"").Append(idfa).Append("\"\r\n\r\n");
                    regSb.Append("[HKEY_CURRENT_USER\\Software\\Microsoft\\lilith\\6626468]\r\n\"InstallGuid\"=\"").Append(idfa).Append("\"\r\n\r\n");
                    regSb.Append("[HKEY_CURRENT_USER\\Software\\Microsoft\\lilith\\2104267]\r\n\"InstallGuid\"=\"").Append(idfa).Append("\"\r\n\r\n");
                    regSb.Append("[HKEY_CURRENT_USER\\Software\\Microsoft\\lilith\\prodf98f4160e6f3f744828e5b57dfa1]\r\n\"gid\"=\"").Append(gid).Append("\"\r\n\r\n");
                    regSb.Append("[HKEY_CURRENT_USER\\Software\\Microsoft\\lilith\\prod95fa8d9f035da4e7f4ca8317b3e5]\r\n\"gid\"=\"").Append(gid).Append("\"\r\n\r\n");
                    regSb.Append("[HKEY_LOCAL_MACHINE\\SYSTEM\\CurrentControlSet\\Control\\ComputerName\\ComputerName]\r\n\"ComputerName\"=\"").Append(hwPc).Append("\"\r\n\r\n");
                    regSb.Append("[HKEY_LOCAL_MACHINE\\SYSTEM\\CurrentControlSet\\Control\\ComputerName\\ActiveComputerName]\r\n\"ComputerName\"=\"").Append(hwPc).Append("\"\r\n\r\n");
                    regSb.Append("[HKEY_CURRENT_USER\\Software\\LegouTech\\Rise of Kingdoms]\r\n\"Screenmanager Fullscreen mode_h3630240806\"=dword:00000003\r\n");
                    if (it.WinW > 0 && it.WinH > 0)
                    {
                        string wHex = it.WinW.ToString("x8");
                        string hHex = it.WinH.ToString("x8");
                        regSb.Append("\"Screenmanager Resolution Use Native_h1405027254\"=dword:00000000\r\n");
                        regSb.Append("\"Screenmanager Resolution Width_h182942802\"=dword:").Append(wHex).Append("\r\n");
                        regSb.Append("\"Screenmanager Resolution Window Width_h2524650974\"=dword:").Append(wHex).Append("\r\n");
                        regSb.Append("\"Screenmanager Resolution Height_h2627697771\"=dword:").Append(hHex).Append("\r\n");
                        regSb.Append("\"Screenmanager Resolution Window Height_h1684712807\"=dword:").Append(hHex).Append("\r\n");
                    }
                    if (it.LowGpuPreset) regSb.Append("\"UnityGraphicsQuality_h1669003810\"=dword:00000000\r\n");
                    string regCore = regSb.ToString();
                    string regHash = ComputeMd5Hex(Encoding.ASCII.GetBytes(regCore));
                    string regFull = regCore + "\r\n[HKEY_CURRENT_USER\\Software\\Zigp]\r\n\"BoxRegStamp\"=\"" + regHash + "\"\r\n";
                    WriteTextIfChangedAscii(Path.Combine(it.AccDir, "Chay_" + it.BoxName + ".reg"), regFull);

                    StringBuilder batSb = new StringBuilder(512);
                    batSb.Append("@echo off\r\nchcp 65001 >nul\r\nset \"ACC_DIR=%~dp0\"\r\n");
                    batSb.Append("if \"%ACC_DIR:~-1%\"==\"\\\" set \"ACC_DIR=%ACC_DIR:~0,-1%\"\r\n");
                    batSb.Append("set \"USERPROFILE=%ACC_DIR%\\Profile\"\r\n");
                    batSb.Append("set \"APPDATA=%ACC_DIR%\\Profile\\AppData\\Roaming\"\r\n");
                    batSb.Append("set \"LOCALAPPDATA=%ACC_DIR%\\Profile\\AppData\\Local\"\r\n");
                    batSb.Append("set \"COMPUTERNAME=").Append(hwPc).Append("\"\r\n\r\n");
                    batSb.Append("REM --- Clear Proxy Env Vars so ProxiFyre NDIS handles transparent TCP routing cleanly ---\r\n");
                    batSb.Append("set \"ALL_PROXY=\"\r\nset \"HTTP_PROXY=\"\r\nset \"HTTPS_PROXY=\"\r\n\r\n");
                    batSb.Append("REM --- Isolated Device ID, GID & Window Settings (").Append(it.BoxName).Append(") ---\r\n");
                    batSb.Append("reg import \"%ACC_DIR%\\Chay_").Append(it.BoxName).Append(".reg\" >nul 2>&1\r\n\r\n");
                    batSb.Append("cd /d \"%ACC_DIR%\"\r\nstart \"\" \"%ACC_DIR%\\MASS.exe\" ").Append(it.LaunchToken ?? "").Append("\r\n");
                    WriteTextIfChangedAscii(Path.Combine(it.AccDir, "Chay_" + it.BoxName + ".bat"), batSb.ToString());

                    // Sandboxie section
                    string boxClean = Regex.Replace(it.BoxName, @"[^a-zA-Z0-9_]", "_");
                    string sDir = it.AccDir + "\\save\\";
                    string pDir = it.AccDir + "\\Profile\\";
                    if (ctx.IsTestMode)
                    {
                        StringBuilder secSb = new StringBuilder(512);
                        secSb.Append("[").Append(boxClean).Append("]\r\n");
                        secSb.Append("ConfigLevel=10\r\nEnabled=y\r\nBorderColor=#00FFFF,ttl\r\nBoxNameTitle=y\r\nNotifyService=n\r\n");
                        secSb.Append("CopyLimitKb=524288\r\nCopyLimitSilent=y\r\n");
                        secSb.Append("OpenFilePath=").Append(sDir).Append("\r\n");
                        secSb.Append("OpenFilePath=").Append(pDir).Append("\r\n");
                        secSb.Append("ClosedFilePath=").Append(ctx.HostLimpcDir).Append("\r\n");
                        secSb.Append("ClosedFilePath=*\\nslookup.exe\r\n");
                        secSb.Append("HideNetworkAdapterMAC=y\r\nNetworkAdapterMAC=0,").Append(hwMac).Append("\r\n");
                        secSb.Append("HideDiskSerialNumber=y\r\nDiskSerialNumber=").Append(hwDisk).Append("\r\n");
                        secSb.Append("HideFirmwareInfo=y\r\nRandomRegUID=y\r\nHideHostProcess=y\r\nHideOtherBoxes=y\r\n");
                        if (!string.IsNullOrEmpty(it.BindIp)) secSb.Append("BindAdapterIP=").Append(it.BindIp).Append("\r\n");
                        pendingTestIni.Add(new string[] { boxClean, secSb.ToString() });
                    }
                    else if (!string.IsNullOrEmpty(ctx.SbieIniExe))
                    {
                        pendingSbieCmds.Add("set " + boxClean + " ConfigLevel 10");
                        pendingSbieCmds.Add("set " + boxClean + " Enabled y");
                        pendingSbieCmds.Add("set " + boxClean + " BorderColor \"#00FFFF,ttl\"");
                        pendingSbieCmds.Add("set " + boxClean + " BoxNameTitle y");
                        pendingSbieCmds.Add("set " + boxClean + " NotifyService n");
                        pendingSbieCmds.Add("set " + boxClean + " CopyLimitKb 524288");
                        pendingSbieCmds.Add("set " + boxClean + " CopyLimitSilent y");
                        pendingSbieCmds.Add("set " + boxClean + " OpenFilePath \"" + sDir + "\"");
                        pendingSbieCmds.Add("append " + boxClean + " OpenFilePath \"" + pDir + "\"");
                        pendingSbieCmds.Add("set " + boxClean + " ClosedFilePath \"" + ctx.HostLimpcDir + "\"");
                        pendingSbieCmds.Add("append " + boxClean + " ClosedFilePath \"*\\nslookup.exe\"");
                        pendingSbieCmds.Add("set " + boxClean + " HideNetworkAdapterMAC y");
                        pendingSbieCmds.Add("set " + boxClean + " NetworkAdapterMAC \"0," + hwMac + "\"");
                        pendingSbieCmds.Add("set " + boxClean + " HideDiskSerialNumber y");
                        pendingSbieCmds.Add("set " + boxClean + " DiskSerialNumber \"" + hwDisk + "\"");
                        pendingSbieCmds.Add("set " + boxClean + " HideFirmwareInfo y");
                        pendingSbieCmds.Add("set " + boxClean + " RandomRegUID y");
                        pendingSbieCmds.Add("set " + boxClean + " HideHostProcess y");
                        pendingSbieCmds.Add("set " + boxClean + " HideOtherBoxes y");
                        if (!string.IsNullOrEmpty(it.BindIp)) pendingSbieCmds.Add("set " + boxClean + " BindAdapterIP \"" + it.BindIp + "\"");
                    }

                    // Update metaDict
                    Hashtable entry = metaDict.ContainsKey(it.BoxName) ? metaDict[it.BoxName] : new Hashtable(StringComparer.OrdinalIgnoreCase);
                    entry["Label"] = it.Label ?? "";
                    entry["Username"] = it.Username ?? "";
                    entry["Password"] = it.Password ?? "";
                    entry["BoundUsername"] = it.BoundUsername ?? "";
                    if (!entry.ContainsKey("Phone")) entry["Phone"] = "";
                    if (!entry.ContainsKey("PhoneVerified")) entry["PhoneVerified"] = false;
                    if (!entry.ContainsKey("LastOtp")) entry["LastOtp"] = "";
                    entry["Proxy"] = it.Proxy ?? "";
                    if (!string.IsNullOrEmpty(it.Proxy)) hasAnyProxy = true;
                    entry["Idfa"] = idfa;
                    entry["Gid"] = gid;
                    entry["InstallId"] = instId;
                    if (!entry.ContainsKey("SelectedRoleId")) entry["SelectedRoleId"] = "";
                    if (!entry.ContainsKey("SelectedServerId")) entry["SelectedServerId"] = "";
                    entry["OnboardingMode"] = it.OnboardingMode ?? "EXISTING";
                    entry["StarterCivId"] = it.StarterCivId;
                    entry["TargetKingdom"] = it.TargetKingdom ?? "";
                    entry["TargetZone"] = it.TargetZone;
                    entry["GameVersion"] = it.GameVersion ?? "intl";
                    entry["LoginStatus"] = it.LoginStatus ?? "";
                    entry["LoginStatusReason"] = "";
                    if (!entry.ContainsKey("LastLoginUtc")) entry["LastLoginUtc"] = "";
                    if (!entry.ContainsKey("NoRun")) entry["NoRun"] = false;
                    if (!entry.ContainsKey("TasksPaused")) entry["TasksPaused"] = false;
                    if (!entry.ContainsKey("SecondPasswordSet")) entry["SecondPasswordSet"] = false;
                    metaDict[it.BoxName] = entry;

                    if (it.IsUpdate) updatedBoxes.Add(it.BoxName);
                    else createdBoxes.Add(it.BoxName);

                    if (ctx.ProgressQueue != null)
                    {
                        ctx.ProgressQueue.Enqueue(new object[] { i + 1, total, it.BoxName });
                    }

                    bool isChunkEdge = (((i + 1) % effChunk) == 0) || (i + 1 == total);
                    if (isChunkEdge)
                    {
                        if (((i + 1) % effChkpt) == 0)
                        {
                            WriteMetaFileAtomicCSharp(ctx.MetaFile, metaDict);
                        }
                        if (i + 1 < total && ctx.HasProgressHandler && ctx.ChunkAckEvent != null)
                        {
                            try
                            {
                                ctx.ChunkAckEvent.Reset();
                                ctx.ChunkAckEvent.Wait(120, ct);
                            }
                            catch (OperationCanceledException)
                            {
                                cancelled = true;
                                break;
                            }
                        }
                    }
                }

                if (!cancelled && ct.IsCancellationRequested) cancelled = true;
            }

            // Final atomic metadata & Sandboxie batch flush
            WriteMetaFileAtomicCSharp(ctx.MetaFile, metaDict);
            if (ctx.IsTestMode)
            {
                FlushTestSandboxieIniBatch(ctx.SandboxieIniPath, pendingTestIni);
            }
            else if (!string.IsNullOrEmpty(ctx.SbieIniExe) && File.Exists(ctx.SbieIniExe))
            {
                for (int c = 0; c < pendingSbieCmds.Count; c++)
                {
                    RunHiddenExeWait(ctx.SbieIniExe, pendingSbieCmds[c], 3000);
                }
                if (!string.IsNullOrEmpty(ctx.SbieStartExe) && File.Exists(ctx.SbieStartExe))
                {
                    RunHiddenExeWait(ctx.SbieStartExe, "/reload", 4000);
                }
            }

            Hashtable retMeta = new Hashtable(StringComparer.OrdinalIgnoreCase);
            foreach (KeyValuePair<string, Hashtable> kv in metaDict)
            {
                retMeta[kv.Key] = kv.Value;
            }
            Hashtable res = new Hashtable();
            res["CreatedBoxes"] = createdBoxes.ToArray();
            res["UpdatedBoxes"] = updatedBoxes.ToArray();
            res["UpdatedMetaMap"] = retMeta;
            res["HasAnyProxy"] = hasAnyProxy;
            res["Cancelled"] = cancelled;
            res["CallbackId"] = ctx.CallbackId ?? "";
            return (object)res;
        };
    }

    public sealed class BulkRawImportContext
    {
        public string RawText;
        public string DuplicatePolicy;
        public string DefaultLabel;
        public bool AutoAssignProxy;
        public bool UseRoundRobin;
        public int StarterCivId;
        public string TargetKingdom;
        public int TargetZone;
        public string ExplicitVer;
        public string CreateVer;
        public string TargetGameDir;
        public string MasterBinDir;
        public string LaunchToken;
        public string ExplicitTargetGameDir;
        public string ExplicitMasterBinDir;
        public string ExplicitLaunchToken;
        public int WinW;
        public int WinH;
        public int TargetFps;
        public bool KeepGameSize;
        public bool LowGpuPreset;
        public string[] ProxyPoolLines;
        public Hashtable KingdomServerMap;
        public string AccountsRoot;
        public string ConfigRoot;
        public string MetaFile;
        public string SandboxieIniPath;
        public string SbieIniExe;
        public string SbieStartExe;
        public string HostLimpcDir;
        public string EnvUserName;
        public bool IsTestMode;
        public int ChunkSize;
        public int CheckpointInterval;
        public string CallbackId;
        public ConcurrentQueue<object[]> ProgressQueue;
        public ManualResetEventSlim ChunkAckEvent;
        public CancellationTokenSource UserCancelSource;
        public bool HasProgressHandler;
        public Hashtable InitialMetaMap;
        public int GuestCount;
        public string GuestBaseLabel;
        public string FallbackBaseGameDir;
        public object MetaSyncLock;
        public Hashtable MetaCacheRef;
        public string MetaCacheFile;
        public long MetaDiskTicks;
        public bool MetaDirtyPending;

        public void InitAsync(string cbId, int chunkSize, bool hasProg, string accountsRoot, string configRoot, string metaFile, string sbieIni, bool isTest)
        {
            CallbackId = cbId;
            ChunkSize = chunkSize > 0 ? chunkSize : 5;
            CheckpointInterval = 25;
            HasProgressHandler = hasProg;
            ProgressQueue = new ConcurrentQueue<object[]>();
            ChunkAckEvent = new ManualResetEventSlim(false);
            UserCancelSource = new CancellationTokenSource();
            AccountsRoot = accountsRoot;
            ConfigRoot = configRoot;
            MetaFile = metaFile;
            SandboxieIniPath = string.IsNullOrEmpty(sbieIni) ? @"C:\Windows\Sandboxie.ini" : sbieIni;
            IsTestMode = isTest;
            HostLimpcDir = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), ".limpc\\");
            EnvUserName = Environment.UserName;
        }

        public static string NormVerCSharp(string v)
        {
            if (string.IsNullOrWhiteSpace(v)) return "intl";
            string s = v.Trim().ToLowerInvariant();
            if (s == "vn" || s == "gamota" || s == "rok_vn" || s == "vietnam") return "vn";
            return "intl";
        }
    }

    private static object UnwrapPs(object o)
    {
        if (o == null) return null;
        Type t = o.GetType();
        if (t.FullName == "System.Management.Automation.PSObject")
        {
            try
            {
                System.Reflection.PropertyInfo p = t.GetProperty("BaseObject");
                if (p != null) return p.GetValue(o, null);
            }
            catch { }
        }
        return o;
    }

    private static string AsStr(object o, string defVal)
    {
        object u = UnwrapPs(o);
        if (u == null) return defVal;
        string s = u.ToString();
        return s ?? defVal;
    }

    private static bool AsBool(object o, bool defVal)
    {
        object u = UnwrapPs(o);
        if (u == null) return defVal;
        try { return Convert.ToBoolean(u); } catch { return defVal; }
    }

    private static int AsInt(object o, int defVal)
    {
        object u = UnwrapPs(o);
        if (u == null) return defVal;
        try { return Convert.ToInt32(u); } catch { return defVal; }
    }

    private static BulkRawImportContext BuildContextFromPack(object[] a, bool isGuest)
    {
        string taskKey = AsStr(a[0], "Bulk");
        string cbId = taskKey + ":" + Guid.NewGuid().ToString("N");
        int chunkSz = AsInt(a[1], 5);
        bool hasProg = AsBool(a[2], false);
        bool isTm = AsBool(a[7], false);
        BulkRawImportContext rc = new BulkRawImportContext();
        rc.InitAsync(cbId, chunkSz, hasProg, AsStr(a[3], ""), AsStr(a[4], ""), AsStr(a[5], ""), AsStr(a[6], ""), isTm);

        string gameVerArg = AsStr(a[16], "");
        string expVer = !string.IsNullOrWhiteSpace(gameVerArg) ? BulkRawImportContext.NormVerCSharp(gameVerArg) : "";
        object createCfgObj = UnwrapPs(a[17]);
        string cfgVer = createCfgObj != null ? GetDictStrSafe(createCfgObj, "GameVersion") : "";
        string crVer = !string.IsNullOrEmpty(expVer) ? expVer : (!string.IsNullOrEmpty(cfgVer) ? BulkRawImportContext.NormVerCSharp(cfgVer) : "intl");
        rc.ExplicitVer = expVer;
        rc.CreateVer = crVer;

        bool autoPx = AsBool(a[11], false);
        string pxMode = AsStr(a[12], "ROUND_ROBIN");
        int civArg = AsInt(a[13], 0);
        string kdArg = AsStr(a[14], "__DEFAULT__");
        int zoneArg = AsInt(a[15], -1);
        if (isGuest)
        {
            rc.GuestCount = AsInt(a[8], 1);
            rc.GuestBaseLabel = AsStr(a[9], "Acc");
            if (string.IsNullOrWhiteSpace(rc.GuestBaseLabel)) rc.GuestBaseLabel = "Acc";
            int cfgCiv = createCfgObj != null ? GetDictIntSafe(createCfgObj, "StarterCivId", 0) : 0;
            string cfgKd = createCfgObj != null ? GetDictStrSafe(createCfgObj, "TargetKingdom") : "";
            int cfgZone = createCfgObj != null ? GetDictIntSafe(createCfgObj, "TargetZone", 0) : 0;
            string effKdRaw = (!string.IsNullOrEmpty(kdArg) && kdArg != "__DEFAULT__") ? kdArg : cfgKd;
            rc.StarterCivId = civArg > 0 ? civArg : cfgCiv;
            rc.TargetKingdom = !string.IsNullOrEmpty(effKdRaw) ? Regex.Replace(effKdRaw, "[^0-9]", "").Trim() : "";
            rc.TargetZone = zoneArg >= 0 ? zoneArg : cfgZone;
        }
        else
        {
            rc.RawText = AsStr(a[8], "");
            rc.DuplicatePolicy = AsStr(a[9], "SKIP");
            rc.DefaultLabel = AsStr(a[10], "");
            rc.StarterCivId = civArg;
            rc.TargetKingdom = string.IsNullOrEmpty(kdArg) ? "__DEFAULT__" : kdArg;
            rc.TargetZone = zoneArg;
        }
        rc.AutoAssignProxy = autoPx;
        rc.UseRoundRobin = string.Equals(pxMode, "ROUND_ROBIN", StringComparison.OrdinalIgnoreCase);

        IDictionary bCache = UnwrapPs(a[19]) as IDictionary;
        string gDirIntl = AsStr(a[20], "");
        string gDirVn = AsStr(a[21], "");
        string cGameDir = (crVer == "vn" && !string.IsNullOrEmpty(gDirVn)) ? gDirVn : gDirIntl;
        string cBin = "", cTok = "";
        if (bCache != null && bCache.Contains(crVer))
        {
            IDictionary ce = UnwrapPs(bCache[crVer]) as IDictionary;
            if (ce != null)
            {
                string gd = GetDictStrSafe(ce, "GameDir");
                if (!string.IsNullOrEmpty(gd)) cGameDir = gd;
                cBin = GetDictStrSafe(ce, "MasterBinDir");
                cTok = GetDictStrSafe(ce, "LaunchToken");
            }
        }
        rc.TargetGameDir = cGameDir; rc.MasterBinDir = cBin; rc.LaunchToken = cTok;
        if (!string.IsNullOrEmpty(expVer) && expVer != crVer)
        {
            string eGameDir = (expVer == "vn" && !string.IsNullOrEmpty(gDirVn)) ? gDirVn : gDirIntl;
            string eBin = "", eTok = "";
            if (bCache != null && bCache.Contains(expVer))
            {
                IDictionary ee = UnwrapPs(bCache[expVer]) as IDictionary;
                if (ee != null)
                {
                    string gd = GetDictStrSafe(ee, "GameDir");
                    if (!string.IsNullOrEmpty(gd)) eGameDir = gd;
                    eBin = GetDictStrSafe(ee, "MasterBinDir");
                    eTok = GetDictStrSafe(ee, "LaunchToken");
                }
            }
            rc.ExplicitTargetGameDir = eGameDir; rc.ExplicitMasterBinDir = eBin; rc.ExplicitLaunchToken = eTok;
        }
        else
        {
            rc.ExplicitTargetGameDir = cGameDir; rc.ExplicitMasterBinDir = cBin; rc.ExplicitLaunchToken = cTok;
        }
        rc.FallbackBaseGameDir = AsStr(a[22], "");

        object sysOpt = UnwrapPs(a[18]);
        string cmbSel = AsStr(a[23], "");
        if (!string.IsNullOrEmpty(cmbSel))
        {
            if (cmbSel.IndexOf("816x489", StringComparison.OrdinalIgnoreCase) >= 0) { rc.WinW = 800; rc.WinH = 450; rc.KeepGameSize = false; }
            else
            {
                Match mw = Regex.Match(cmbSel, @"(\d+)x(\d+)");
                if (mw.Success) { rc.WinW = int.Parse(mw.Groups[1].Value); rc.WinH = int.Parse(mw.Groups[2].Value); rc.KeepGameSize = false; }
                else { rc.WinW = 0; rc.WinH = 0; rc.KeepGameSize = true; }
            }
        }
        else
        {
            int idx = sysOpt != null ? GetDictIntSafe(sysOpt, "WinSizeIdx", 0) : 0;
            if (idx == 1) { rc.WinW = 960; rc.WinH = 540; rc.KeepGameSize = false; }
            else if (idx == 2) { rc.WinW = 1280; rc.WinH = 720; rc.KeepGameSize = false; }
            else if (idx == 3) { rc.WinW = 0; rc.WinH = 0; rc.KeepGameSize = true; }
            else if (idx == 4) { rc.WinW = 640; rc.WinH = 360; rc.KeepGameSize = false; }
            else if (idx == 5) { rc.WinW = 480; rc.WinH = 270; rc.KeepGameSize = false; }
            else { rc.WinW = 800; rc.WinH = 450; rc.KeepGameSize = false; }
        }
        if (sysOpt != null && GetDictBoolSafe(sysOpt, "Enabled", false))
        {
            rc.LowGpuPreset = GetDictBoolSafe(sysOpt, "LowGpuPreset", false);
            int fps = GetDictIntSafe(sysOpt, "TargetFps", 0);
            if (fps >= 4 && fps <= 240) rc.TargetFps = fps;
        }
        rc.KingdomServerMap = UnwrapPs(a[24]) as Hashtable;
        rc.MetaSyncLock = UnwrapPs(a[25]);
        rc.MetaCacheRef = UnwrapPs(a[26]) as Hashtable;
        rc.MetaCacheFile = AsStr(a[27], "");
        try { object dt = UnwrapPs(a[28]); rc.MetaDiskTicks = dt != null ? Convert.ToInt64(dt) : 0L; } catch { }
        rc.MetaDirtyPending = AsBool(a[29], false);
        rc.SbieIniExe = AsStr(a[30], "");
        rc.SbieStartExe = AsStr(a[31], "");
        return rc;
    }

    private static string GetDictStrSafe(object obj, string key)
    {
        IDictionary d = UnwrapPs(obj) as IDictionary;
        if (d != null && d.Contains(key) && d[key] != null) return AsStr(d[key], "");
        return "";
    }

    private static int GetDictIntSafe(object obj, string key, int defVal)
    {
        IDictionary d = UnwrapPs(obj) as IDictionary;
        if (d != null && d.Contains(key) && d[key] != null) { return AsInt(d[key], defVal); }
        return defVal;
    }

    private static bool GetDictBoolSafe(object obj, string key, bool defVal)
    {
        IDictionary d = UnwrapPs(obj) as IDictionary;
        if (d != null && d.Contains(key) && d[key] != null) { return AsBool(d[key], defVal); }
        return defVal;
    }

    public static object[] CreateRawImportPack(object[] a)
    {
        BulkRawImportContext rc = BuildContextFromPack(a, false);
        return new object[] { rc.CallbackId, rc.UserCancelSource, rc.ProgressQueue, rc.ChunkAckEvent, CreateRawImportWork(rc) };
    }

    public static object[] CreateGuestBatchPack(object[] a)
    {
        BulkRawImportContext rc = BuildContextFromPack(a, true);
        return new object[] { rc.CallbackId, rc.UserCancelSource, rc.ProgressQueue, rc.ChunkAckEvent, CreateGuestBatchWork(rc) };
    }

    private static string ComputeLaunchTokenCSharp(string targetGameDir, string fallbackBaseDir)
    {
        string[] cands = new string[] {
            !string.IsNullOrEmpty(targetGameDir) ? Path.Combine(targetGameDir, "version_map.txt") : "",
            (!string.IsNullOrEmpty(fallbackBaseDir) && !string.Equals(fallbackBaseDir, targetGameDir, StringComparison.OrdinalIgnoreCase)) ? Path.Combine(fallbackBaseDir, "version_map.txt") : ""
        };
        for (int i = 0; i < cands.Length; i++)
        {
            string vp = cands[i];
            if (string.IsNullOrEmpty(vp) || !File.Exists(vp)) continue;
            try
            {
                using (MD5 md5 = MD5.Create())
                using (FileStream fs = File.Open(vp, FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
                {
                    byte[] hash = md5.ComputeHash(fs);
                    StringBuilder sb = new StringBuilder(32);
                    for (int h = 0; h < hash.Length; h++) sb.Append(hash[h].ToString("X2"));
                    string hex = sb.ToString();
                    if (hex.Length == 32) return hex;
                }
            }
            catch { }
        }
        return "";
    }

    private static Hashtable SnapshotMetaIfFreshCSharp(object syncLock, Hashtable cache, string cacheFile, string metaFile, long cacheDiskTicks, bool dirtyPending)
    {
        if (cache == null || string.IsNullOrEmpty(metaFile) || !string.Equals(cacheFile, metaFile, StringComparison.OrdinalIgnoreCase))
            return null;
        long diskTicks = 0L;
        try { if (File.Exists(metaFile)) diskTicks = File.GetLastWriteTimeUtc(metaFile).Ticks; } catch { diskTicks = 0L; }
        if (!dirtyPending && cacheDiskTicks != diskTicks && diskTicks != 0L)
            return null;
        if (syncLock == null) syncLock = new object();
        Monitor.Enter(syncLock);
        try
        {
            Hashtable snap = new Hashtable(StringComparer.OrdinalIgnoreCase);
            foreach (DictionaryEntry de in cache)
            {
                Hashtable ht = de.Value as Hashtable;
                if (ht != null) snap[de.Key] = ht.Clone();
            }
            return snap;
        }
        finally
        {
            Monitor.Exit(syncLock);
        }
    }

    private static string MaskUserDisplay(string u)
    {
        if (string.IsNullOrEmpty(u)) return "";
        u = u.Trim();
        if (u.Length == 0) return "";
        int at = u.IndexOf('@');
        if (at > 0)
        {
            string loc = u.Substring(0, at);
            string dom = u.Substring(at + 1);
            string pfx = (loc.Length <= 2) ? (loc.Substring(0, 1) + "***") : (loc.Substring(0, 2) + "***");
            return pfx + "@" + dom;
        }
        if (u.Length <= 2) return u.Substring(0, 1) + "***";
        if (u.Length <= 5) return u.Substring(0, 2) + "***";
        return u.Substring(0, 2) + "***" + u.Substring(u.Length - 2);
    }

    private static bool IsValidIpv4Simple(string ip)
    {
        if (string.IsNullOrEmpty(ip)) return false;
        string[] parts = ip.Split('.');
        if (parts.Length != 4) return false;
        for (int i = 0; i < 4; i++)
        {
            int n;
            if (!int.TryParse(parts[i], out n) || n < 0 || n > 255) return false;
        }
        return true;
    }

    private static bool TryNormalizeProxyToken(string rawTok, out string normProxy, out string proxyKey, out string bindIp)
    {
        normProxy = "";
        proxyKey = "";
        bindIp = "";
        if (string.IsNullOrWhiteSpace(rawTok)) return false;
        string s = rawTok.Trim();
        if (s == "--" || s.Equals("local", StringComparison.OrdinalIgnoreCase) || s.Equals("direct", StringComparison.OrdinalIgnoreCase) || s.Equals("off", StringComparison.OrdinalIgnoreCase) || s.Equals("none", StringComparison.OrdinalIgnoreCase) || s == "-")
        {
            return false;
        }
        Match mb = Regex.Match(s, @"^(?i)bind\s*:\s*(\d+(?:\.\d+){3})$");
        if (mb.Success && IsValidIpv4Simple(mb.Groups[1].Value))
        {
            bindIp = mb.Groups[1].Value;
            normProxy = "bind:" + bindIp;
            proxyKey = normProxy;
            return true;
        }
        string tmp = s;
        int scIdx = tmp.IndexOf("://", StringComparison.Ordinal);
        string scheme = "";
        if (scIdx > 0)
        {
            scheme = tmp.Substring(0, scIdx).ToLowerInvariant();
            if (scheme != "socks5" && scheme != "socks5h" && scheme != "http" && scheme != "https" && scheme != "socks") return false;
            tmp = tmp.Substring(scIdx + 3);
        }
        if (tmp.Contains(" ") || tmp.Contains("\t")) return false;
        string host = "";
        string portStr = "";
        int atIdx = tmp.LastIndexOf('@');
        if (atIdx >= 0)
        {
            string hp = tmp.Substring(atIdx + 1);
            int c = hp.IndexOf(':');
            if (c <= 0) return false;
            host = hp.Substring(0, c);
            portStr = hp.Substring(c + 1);
        }
        else
        {
            string[] p = tmp.Split(':');
            if (p.Length < 2 || p.Length > 4) return false;
            host = p[0];
            portStr = p[1];
        }
        int port;
        if (string.IsNullOrEmpty(host) || !int.TryParse(portStr, out port) || port < 1 || port > 65535) return false;
        if (Regex.IsMatch(host, @"^\d+(?:\.\d+){3}$") && !IsValidIpv4Simple(host)) return false;
        normProxy = s;
        proxyKey = host + ":" + port;
        return true;
    }

    private static List<string> ParseCsvLineSimple(string ln, out bool ok)
    {
        ok = false;
        List<string> toks = new List<string>();
        if (string.IsNullOrEmpty(ln)) return toks;
        StringBuilder cur = new StringBuilder();
        bool inQ = false;
        for (int i = 0; i < ln.Length; i++)
        {
            char ch = ln[i];
            if (inQ)
            {
                if (ch == '"')
                {
                    if (i + 1 < ln.Length && ln[i + 1] == '"') { cur.Append('"'); i++; }
                    else inQ = false;
                }
                else cur.Append(ch);
            }
            else
            {
                if (ch == '"') inQ = true;
                else if (ch == ',' || ch == ';') { toks.Add(cur.ToString().Trim()); cur.Clear(); }
                else cur.Append(ch);
            }
        }
        if (inQ) return toks;
        toks.Add(cur.ToString().Trim());
        ok = true;
        return toks;
    }

    public static Func<CancellationToken, object> CreateRawImportWork(BulkRawImportContext rc)
    {
        return delegate(CancellationToken engineToken)
        {
            Dictionary<string, Hashtable> metaDict = new Dictionary<string, Hashtable>(StringComparer.OrdinalIgnoreCase);
            Dictionary<string, int> usageCounts = new Dictionary<string, int>(StringComparer.OrdinalIgnoreCase);
            Dictionary<string, string> existingByUser = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
            Dictionary<string, int> existingNumByUser = new Dictionary<string, int>(StringComparer.OrdinalIgnoreCase);

            if (string.IsNullOrEmpty(rc.LaunchToken)) rc.LaunchToken = ComputeLaunchTokenCSharp(rc.TargetGameDir, rc.FallbackBaseGameDir);
            if (!string.IsNullOrEmpty(rc.ExplicitTargetGameDir) && string.IsNullOrEmpty(rc.ExplicitLaunchToken)) rc.ExplicitLaunchToken = ComputeLaunchTokenCSharp(rc.ExplicitTargetGameDir, rc.FallbackBaseGameDir);
            Hashtable initMeta = rc.InitialMetaMap ?? SnapshotMetaIfFreshCSharp(rc.MetaSyncLock, rc.MetaCacheRef, rc.MetaCacheFile, rc.MetaFile, rc.MetaDiskTicks, rc.MetaDirtyPending) ?? ReadMetaFileCSharp(rc.MetaFile, rc.AccountsRoot);
            if (initMeta != null)
            {
                foreach (DictionaryEntry de in initMeta)
                {
                    string mk = de.Key != null ? de.Key.ToString() : "";
                    if (string.IsNullOrEmpty(mk)) continue;
                    Hashtable ht = de.Value as Hashtable;
                    if (ht == null) continue;
                    metaDict[mk] = (Hashtable)ht.Clone();

                    string px = ht["Proxy"] != null ? ht["Proxy"].ToString() : "";
                    if (!string.IsNullOrEmpty(px))
                    {
                        string np, pk, bi;
                        if (TryNormalizeProxyToken(px, out np, out pk, out bi))
                        {
                            int cnt;
                            usageCounts.TryGetValue(pk, out cnt);
                            usageCounts[pk] = cnt + 1;
                        }
                    }

                    string accDirChk = !string.IsNullOrEmpty(rc.AccountsRoot) ? Path.Combine(rc.AccountsRoot, mk) : "";
                    if (!string.IsNullOrEmpty(accDirChk) && Directory.Exists(accDirChk))
                    {
                        string u = ht["Username"] != null ? ht["Username"].ToString().Trim() : "";
                        if (!string.IsNullOrEmpty(u))
                        {
                            string nk = u.ToLowerInvariant();
                            Match mn = Regex.Match(mk, @"(\d+)$");
                            int bNum = mn.Success ? int.Parse(mn.Groups[1].Value) : 999999;
                            int prevN;
                            if (!existingNumByUser.TryGetValue(nk, out prevN) || bNum < prevN)
                            {
                                existingNumByUser[nk] = bNum;
                                existingByUser[nk] = mk;
                            }
                        }
                    }
                }
            }

            List<string[]> parsedPool = new List<string[]>();
            if (rc.AutoAssignProxy)
            {
                string[] rawPool = rc.ProxyPoolLines;
                if (rawPool == null && !string.IsNullOrEmpty(rc.ConfigRoot))
                {
                    string pp = Path.Combine(rc.ConfigRoot, "proxy_pool.txt");
                    if (File.Exists(pp)) { try { rawPool = File.ReadAllLines(pp, new UTF8Encoding(false)); } catch { rawPool = null; } }
                }
                if (rawPool != null)
                {
                    for (int pi = 0; pi < rawPool.Length; pi++)
                    {
                        string pl = rawPool[pi] != null ? rawPool[pi].Trim() : "";
                        if (string.IsNullOrEmpty(pl) || pl.StartsWith("#")) continue;
                        string np, pk, bi;
                        if (TryNormalizeProxyToken(pl, out np, out pk, out bi))
                        {
                            parsedPool.Add(new string[] { pl, pk });
                        }
                    }
                }
            }

            int maxNum = 0;
            if (!string.IsNullOrEmpty(rc.AccountsRoot) && Directory.Exists(rc.AccountsRoot))
            {
                foreach (string dp in Directory.GetDirectories(rc.AccountsRoot))
                {
                    string lf = Path.GetFileName(dp);
                    Match m = Regex.Match(lf, @"(\d+)$");
                    if (m.Success)
                    {
                        int nv = int.Parse(m.Groups[1].Value);
                        if (nv > maxNum) maxNum = nv;
                    }
                }
            }
            int nextNum = maxNum + 1;

            ArrayList skippedExisting = new ArrayList();
            ArrayList duplicateInBatch = new ArrayList();
            ArrayList invalidLines = new ArrayList();
            Dictionary<string, int> seenBatchUsers = new Dictionary<string, int>(StringComparer.OrdinalIgnoreCase);
            List<BulkBoxPlanItem> planItems = new List<BulkBoxPlanItem>();
            int assignedProxies = 0;

            string cleanRaw = rc.RawText ?? "";
            if (cleanRaw.Length > 0 && cleanRaw[0] == '\uFEFF') cleanRaw = cleanRaw.Substring(1);
            string[] lines = cleanRaw.Split(new string[] { "\r\n", "\n", "\r" }, StringSplitOptions.None);

            for (int li = 0; li < lines.Length; li++)
            {
                string rawLn = lines[li];
                if (rawLn == null) continue;
                string ln = rawLn.Trim();
                if (ln.Length > 0 && ln[0] == '\uFEFF') ln = ln.Substring(1).Trim();
                if (ln.Length == 0 || ln.StartsWith("#") || ln.StartsWith("//")) continue;

                List<string> cols = null;
                bool parseErr = false;
                if (ln.StartsWith("\"") || Regex.IsMatch(ln, "^\"(?:[^\"]|\"\")*\"\\s*[,;]"))
                {
                    bool csvOk;
                    cols = ParseCsvLineSimple(ln, out csvOk);
                    if (!csvOk || cols.Count < 2) parseErr = true;
                }
                else if (ln.Contains("\t")) cols = new List<string>(ln.Split('\t'));
                else if (ln.Contains("|") && !Regex.IsMatch(ln, @"^\S+\s+\S+\s*\|")) cols = new List<string>(ln.Split('|'));
                else if (ln.Contains(";") && !Regex.IsMatch(ln, @"^\S+:\S+\s*;") && !Regex.IsMatch(ln, @"^\S+\s+\S+\s*;")) cols = new List<string>(ln.Split(';'));
                else if (ln.Contains(",") && !Regex.IsMatch(ln, @"^\S+:\S+\s*,") && !Regex.IsMatch(ln, @"^\S+\s+\S+\s*,")) cols = new List<string>(ln.Split(','));
                else if (ln.IndexOf(':') < 0 || Regex.IsMatch(ln.Substring(0, ln.IndexOf(':')), @"\s"))
                {
                    string[] ws = Regex.Split(ln.Trim(), @"\s+");
                    if (ws.Length < 2) parseErr = true;
                    else if (ws.Length == 2) cols = new List<string> { ws[0], ws[1] };
                    else if (ws.Length == 3) cols = new List<string> { ws[0], ws[1], ws[2] };
                    else
                    {
                        string npLast, pkLast, biLast;
                        string np2, pk2, bi2;
                        if (TryNormalizeProxyToken(ws[2], out np2, out pk2, out bi2))
                        {
                            cols = new List<string> { ws[0], ws[1], string.Join(" ", ws, 3, ws.Length - 3), ws[2] };
                        }
                        else if (TryNormalizeProxyToken(ws[ws.Length - 1], out npLast, out pkLast, out biLast))
                        {
                            cols = new List<string> { ws[0], ws[1], string.Join(" ", ws, 2, ws.Length - 3), ws[ws.Length - 1] };
                        }
                        else
                        {
                            cols = new List<string> { ws[0], ws[1], string.Join(" ", ws, 2, ws.Length - 2) };
                        }
                    }
                }
                else
                {
                    cols = new List<string>(ln.Split(':'));
                }

                string uName = (!parseErr && cols != null && cols.Count >= 1) ? cols[0].Trim() : "";
                string uPass = (!parseErr && cols != null && cols.Count >= 2) ? cols[1] : "";
                if (parseErr || uName.Length < 2 || Regex.IsMatch(uName, @"\s") || string.IsNullOrWhiteSpace(uPass))
                {
                    Hashtable inv = new Hashtable(StringComparer.OrdinalIgnoreCase);
                    inv["LineNumber"] = li + 1;
                    inv["Reason"] = parseErr ? "INVALID_FORMAT" : "MISSING_CREDENTIALS";
                    inv["RawPreview"] = MaskUserDisplay(uName);
                    invalidLines.Add(inv);
                    continue;
                }

                string uNote = "";
                string uProxy = "";
                if (cols.Count >= 3)
                {
                    for (int ci = 2; ci < cols.Count; ci++)
                    {
                        string cVal = cols[ci] != null ? cols[ci].Trim() : "";
                        if (string.IsNullOrEmpty(cVal)) continue;
                        string np, pk, bi;
                        if (string.IsNullOrEmpty(uProxy) && TryNormalizeProxyToken(cVal, out np, out pk, out bi)) uProxy = np;
                        else if (string.IsNullOrEmpty(uNote)) uNote = cVal;
                    }
                }

                string nk = uName.ToLowerInvariant();
                if (seenBatchUsers.ContainsKey(nk))
                {
                    Hashtable dup = new Hashtable(StringComparer.OrdinalIgnoreCase);
                    dup["LineNumber"] = li + 1;
                    dup["Username"] = uName;
                    dup["FirstLine"] = seenBatchUsers[nk];
                    duplicateInBatch.Add(dup);
                    continue;
                }
                seenBatchUsers[nk] = li + 1;

                if (existingByUser.ContainsKey(nk))
                {
                    string exBox = existingByUser[nk];
                    if (string.Equals(rc.DuplicatePolicy, "UPDATE", StringComparison.OrdinalIgnoreCase))
                    {
                        Hashtable enCur = metaDict.ContainsKey(exBox) ? metaDict[exBox] : new Hashtable(StringComparer.OrdinalIgnoreCase);
                        string oldPass = enCur["Password"] != null ? enCur["Password"].ToString() : "";
                        string curVer = enCur["GameVersion"] != null ? enCur["GameVersion"].ToString() : "";
                        string effVer = !string.IsNullOrEmpty(rc.ExplicitVer) ? rc.ExplicitVer : (!string.IsNullOrEmpty(curVer) ? curVer : rc.CreateVer);
                        bool useExp = (!string.IsNullOrEmpty(rc.ExplicitVer) && effVer == rc.ExplicitVer && !string.IsNullOrEmpty(rc.ExplicitTargetGameDir));
                        string pxVal = !string.IsNullOrEmpty(uProxy) ? uProxy : (enCur["Proxy"] != null ? enCur["Proxy"].ToString() : "");
                        if (!string.IsNullOrEmpty(uProxy)) assignedProxies++;
                        string np, pk, bindIp;
                        TryNormalizeProxyToken(pxVal, out np, out pk, out bindIp);

                        BulkBoxPlanItem pi = new BulkBoxPlanItem();
                        pi.BoxName = exBox;
                        pi.AccDir = Path.Combine(rc.AccountsRoot, exBox);
                        pi.TargetGameDir = useExp ? rc.ExplicitTargetGameDir : rc.TargetGameDir;
                        pi.MasterBinDir = useExp ? rc.ExplicitMasterBinDir : rc.MasterBinDir;
                        pi.LaunchToken = useExp ? rc.ExplicitLaunchToken : rc.LaunchToken;
                        pi.GameVersion = effVer;
                        pi.Username = uName;
                        pi.Password = uPass;
                        pi.BoundUsername = (oldPass == uPass && enCur["BoundUsername"] != null) ? enCur["BoundUsername"].ToString() : "";
                        pi.Label = !string.IsNullOrEmpty(uNote) ? uNote : (!string.IsNullOrWhiteSpace(rc.DefaultLabel) ? rc.DefaultLabel.Trim() : (enCur["Label"] != null ? enCur["Label"].ToString() : ""));
                        pi.OnboardingMode = "EXISTING";
                        pi.Proxy = pxVal;
                        pi.BindIp = bindIp;
                        pi.LoginStatus = "PENDING";
                        pi.StarterCivId = enCur["StarterCivId"] != null ? Convert.ToInt32(enCur["StarterCivId"]) : 0;
                        pi.TargetZone = enCur["TargetZone"] != null ? Convert.ToInt32(enCur["TargetZone"]) : 0;
                        pi.TargetKingdom = enCur["TargetKingdom"] != null ? enCur["TargetKingdom"].ToString() : "";
                        pi.WinW = rc.WinW; pi.WinH = rc.WinH; pi.TargetFps = rc.TargetFps;
                        pi.KeepGameSize = rc.KeepGameSize; pi.LowGpuPreset = rc.LowGpuPreset;
                        pi.IsUpdate = true;
                        pi.ClearSession = (oldPass != uPass);
                        pi.PxChanged = !string.IsNullOrEmpty(uProxy);
                        pi.ExistingIdfa = enCur["Idfa"] != null ? enCur["Idfa"].ToString() : "";
                        pi.ExistingGid = enCur["Gid"] != null ? enCur["Gid"].ToString() : "";
                        pi.ExistingInstallId = enCur["InstallId"] != null ? enCur["InstallId"].ToString() : "";
                        pi.LineNumber = li + 1;
                        planItems.Add(pi);
                    }
                    else
                    {
                        Hashtable sk = new Hashtable(StringComparer.OrdinalIgnoreCase);
                        sk["LineNumber"] = li + 1;
                        sk["Username"] = uName;
                        sk["ExistingBox"] = exBox;
                        skippedExisting.Add(sk);
                    }
                    continue;
                }

                string boxName = "Acc_" + nextNum;
                nextNum++;
                string effLabel = !string.IsNullOrEmpty(uNote) ? uNote : (!string.IsNullOrWhiteSpace(rc.DefaultLabel) ? rc.DefaultLabel.Trim() : MaskUserDisplay(uName));
                string cleanKd = (rc.TargetKingdom != "__DEFAULT__" && !string.IsNullOrEmpty(rc.TargetKingdom)) ? Regex.Replace(rc.TargetKingdom, "[^0-9]", "").Trim() : "";
                string realSid = "";
                string dispKd = "";
                if (!string.IsNullOrEmpty(cleanKd) && rc.KingdomServerMap != null && rc.KingdomServerMap.ContainsKey(cleanKd))
                {
                    string[] kvS = rc.KingdomServerMap[cleanKd] as string[];
                    if (kvS != null && kvS.Length >= 2) { realSid = kvS[0]; dispKd = kvS[1]; }
                }

                string assignedPx = "";
                if (!string.IsNullOrEmpty(uProxy))
                {
                    assignedPx = uProxy;
                    string np, pk, bi;
                    if (TryNormalizeProxyToken(assignedPx, out np, out pk, out bi))
                    {
                        int c; usageCounts.TryGetValue(pk, out c); usageCounts[pk] = c + 1;
                    }
                    assignedProxies++;
                }
                else if (rc.AutoAssignProxy && parsedPool.Count > 0)
                {
                    string bestLn = "";
                    int bestCnt = int.MaxValue;
                    string bestKey = "";
                    for (int pIdx = 0; pIdx < parsedPool.Count; pIdx++)
                    {
                        int uCnt;
                        usageCounts.TryGetValue(parsedPool[pIdx][1], out uCnt);
                        if (uCnt == 0) { bestLn = parsedPool[pIdx][0]; bestKey = parsedPool[pIdx][1]; bestCnt = 0; break; }
                        if (rc.UseRoundRobin && uCnt < bestCnt) { bestLn = parsedPool[pIdx][0]; bestKey = parsedPool[pIdx][1]; bestCnt = uCnt; }
                    }
                    if (!string.IsNullOrEmpty(bestLn))
                    {
                        assignedPx = bestLn;
                        int c; usageCounts.TryGetValue(bestKey, out c); usageCounts[bestKey] = c + 1;
                        assignedProxies++;
                    }
                }
                string npA, pkA, bindIpA;
                TryNormalizeProxyToken(assignedPx, out npA, out pkA, out bindIpA);

                BulkBoxPlanItem npi = new BulkBoxPlanItem();
                npi.BoxName = boxName;
                npi.AccDir = Path.Combine(rc.AccountsRoot, boxName);
                npi.TargetGameDir = rc.TargetGameDir;
                npi.MasterBinDir = rc.MasterBinDir;
                npi.LaunchToken = rc.LaunchToken;
                npi.GameVersion = rc.CreateVer;
                npi.Username = uName;
                npi.Password = uPass;
                npi.BoundUsername = "";
                npi.Label = effLabel;
                npi.OnboardingMode = "EXISTING";
                npi.Proxy = assignedPx;
                npi.BindIp = bindIpA;
                npi.LoginStatus = "PENDING";
                npi.StarterCivId = rc.StarterCivId > 0 ? rc.StarterCivId : 0;
                npi.TargetZone = rc.TargetZone >= 0 ? rc.TargetZone : 0;
                npi.TargetKingdom = cleanKd;
                npi.RealServerId = realSid;
                npi.DispKingdom = dispKd;
                npi.WinW = rc.WinW; npi.WinH = rc.WinH; npi.TargetFps = rc.TargetFps;
                npi.KeepGameSize = rc.KeepGameSize; npi.LowGpuPreset = rc.LowGpuPreset;
                npi.IsUpdate = false;
                npi.LineNumber = li + 1;
                planItems.Add(npi);
                existingByUser[nk] = boxName;
            }

            BulkBatchContext bc = new BulkBatchContext();
            bc.AccountsRoot = rc.AccountsRoot;
            bc.ConfigRoot = rc.ConfigRoot;
            bc.MetaFile = rc.MetaFile;
            bc.SandboxieIniPath = rc.SandboxieIniPath;
            bc.SbieIniExe = rc.SbieIniExe;
            bc.SbieStartExe = rc.SbieStartExe;
            bc.HostLimpcDir = rc.HostLimpcDir;
            bc.EnvUserName = rc.EnvUserName;
            bc.IsTestMode = rc.IsTestMode;
            bc.IsGuestMode = false;
            bc.ChunkSize = rc.ChunkSize;
            bc.CheckpointInterval = rc.CheckpointInterval;
            bc.CallbackId = rc.CallbackId;
            bc.ProgressQueue = rc.ProgressQueue;
            bc.ChunkAckEvent = rc.ChunkAckEvent;
            bc.UserCancelSource = rc.UserCancelSource;
            bc.HasProgressHandler = rc.HasProgressHandler;
            bc.InitialMetaMap = initMeta;
            bc.Items = planItems.ToArray();

            Hashtable res = (Hashtable)CreateBatchWork(bc)(engineToken);
            res["SkippedExisting"] = skippedExisting.ToArray();
            res["DuplicateInBatch"] = duplicateInBatch.ToArray();
            res["InvalidLines"] = invalidLines.ToArray();
            res["AssignedProxies"] = assignedProxies;
            return (object)res;
        };
    }

    public static Func<CancellationToken, object> CreateGuestBatchWork(BulkRawImportContext rc)
    {
        return delegate(CancellationToken engineToken)
        {
            if (string.IsNullOrEmpty(rc.LaunchToken)) rc.LaunchToken = ComputeLaunchTokenCSharp(rc.TargetGameDir, rc.FallbackBaseGameDir);
            Dictionary<string, int> usageCounts = new Dictionary<string, int>(StringComparer.OrdinalIgnoreCase);
            Hashtable initGuestMeta = rc.InitialMetaMap ?? SnapshotMetaIfFreshCSharp(rc.MetaSyncLock, rc.MetaCacheRef, rc.MetaCacheFile, rc.MetaFile, rc.MetaDiskTicks, rc.MetaDirtyPending) ?? ReadMetaFileCSharp(rc.MetaFile, rc.AccountsRoot);
            if (initGuestMeta != null)
            {
                foreach (DictionaryEntry de in initGuestMeta)
                {
                    Hashtable ht = de.Value as Hashtable;
                    if (ht == null) continue;
                    string px = ht["Proxy"] != null ? ht["Proxy"].ToString() : "";
                    if (!string.IsNullOrEmpty(px))
                    {
                        string np, pk, bi;
                        if (TryNormalizeProxyToken(px, out np, out pk, out bi))
                        {
                            int cnt; usageCounts.TryGetValue(pk, out cnt); usageCounts[pk] = cnt + 1;
                        }
                    }
                }
            }

            List<string[]> parsedPool = new List<string[]>();
            if (rc.AutoAssignProxy)
            {
                string[] rawPoolG = rc.ProxyPoolLines;
                if (rawPoolG == null && !string.IsNullOrEmpty(rc.ConfigRoot))
                {
                    string ppG = Path.Combine(rc.ConfigRoot, "proxy_pool.txt");
                    if (File.Exists(ppG)) { try { rawPoolG = File.ReadAllLines(ppG, new UTF8Encoding(false)); } catch { rawPoolG = null; } }
                }
                if (rawPoolG != null)
                {
                    for (int pi = 0; pi < rawPoolG.Length; pi++)
                    {
                        string pl = rawPoolG[pi] != null ? rawPoolG[pi].Trim() : "";
                        if (string.IsNullOrEmpty(pl) || pl.StartsWith("#")) continue;
                        string np, pk, bi;
                        if (TryNormalizeProxyToken(pl, out np, out pk, out bi)) parsedPool.Add(new string[] { pl, pk });
                    }
                }
            }

            int maxNum = 0;
            if (!string.IsNullOrEmpty(rc.AccountsRoot) && Directory.Exists(rc.AccountsRoot))
            {
                foreach (string dp in Directory.GetDirectories(rc.AccountsRoot))
                {
                    string lf = Path.GetFileName(dp);
                    Match m = Regex.Match(lf, @"(\d+)$");
                    if (m.Success) { int nv = int.Parse(m.Groups[1].Value); if (nv > maxNum) maxNum = nv; }
                }
            }
            int nextNum = maxNum + 1;
            string cleanBase = !string.IsNullOrWhiteSpace(rc.GuestBaseLabel) ? rc.GuestBaseLabel.Trim() : "Acc";
            string cleanKd = (rc.TargetKingdom != "__DEFAULT__" && !string.IsNullOrEmpty(rc.TargetKingdom)) ? Regex.Replace(rc.TargetKingdom, "[^0-9]", "").Trim() : "";
            string realSid = "";
            string dispKd = "";
            if (!string.IsNullOrEmpty(cleanKd) && rc.KingdomServerMap != null && rc.KingdomServerMap.ContainsKey(cleanKd))
            {
                string[] kvS = rc.KingdomServerMap[cleanKd] as string[];
                if (kvS != null && kvS.Length >= 2) { realSid = kvS[0]; dispKd = kvS[1]; }
            }

            List<BulkBoxPlanItem> planItems = new List<BulkBoxPlanItem>(Math.Max(0, rc.GuestCount));
            int assignedProxies = 0;
            for (int i = 0; i < rc.GuestCount; i++)
            {
                string boxName = "Acc_" + nextNum;
                nextNum++;
                string effLabel = cleanBase + " " + nextNum;
                string assignedPx = "";
                if (rc.AutoAssignProxy && parsedPool.Count > 0)
                {
                    string bestLn = "";
                    int bestCnt = int.MaxValue;
                    string bestKey = "";
                    for (int pIdx = 0; pIdx < parsedPool.Count; pIdx++)
                    {
                        int uCnt;
                        usageCounts.TryGetValue(parsedPool[pIdx][1], out uCnt);
                        if (uCnt == 0) { bestLn = parsedPool[pIdx][0]; bestKey = parsedPool[pIdx][1]; bestCnt = 0; break; }
                        if (rc.UseRoundRobin && uCnt < bestCnt) { bestLn = parsedPool[pIdx][0]; bestKey = parsedPool[pIdx][1]; bestCnt = uCnt; }
                    }
                    if (!string.IsNullOrEmpty(bestLn))
                    {
                        assignedPx = bestLn;
                        int c; usageCounts.TryGetValue(bestKey, out c); usageCounts[bestKey] = c + 1;
                        assignedProxies++;
                    }
                }
                string npA, pkA, bindIpA;
                TryNormalizeProxyToken(assignedPx, out npA, out pkA, out bindIpA);

                BulkBoxPlanItem npi = new BulkBoxPlanItem();
                npi.BoxName = boxName;
                npi.AccDir = Path.Combine(rc.AccountsRoot, boxName);
                npi.TargetGameDir = rc.TargetGameDir;
                npi.MasterBinDir = rc.MasterBinDir;
                npi.LaunchToken = rc.LaunchToken;
                npi.GameVersion = rc.CreateVer;
                npi.Username = ""; npi.Password = ""; npi.BoundUsername = "";
                npi.Label = effLabel;
                npi.OnboardingMode = "GUEST";
                npi.Proxy = assignedPx;
                npi.BindIp = bindIpA;
                npi.LoginStatus = "";
                npi.StarterCivId = rc.StarterCivId;
                npi.TargetZone = rc.TargetZone;
                npi.TargetKingdom = cleanKd;
                npi.RealServerId = realSid;
                npi.DispKingdom = dispKd;
                npi.WinW = rc.WinW; npi.WinH = rc.WinH; npi.TargetFps = rc.TargetFps;
                npi.KeepGameSize = rc.KeepGameSize; npi.LowGpuPreset = rc.LowGpuPreset;
                npi.IsUpdate = false;
                planItems.Add(npi);
            }

            BulkBatchContext bc = new BulkBatchContext();
            bc.AccountsRoot = rc.AccountsRoot;
            bc.ConfigRoot = rc.ConfigRoot;
            bc.MetaFile = rc.MetaFile;
            bc.SandboxieIniPath = rc.SandboxieIniPath;
            bc.SbieIniExe = rc.SbieIniExe;
            bc.SbieStartExe = rc.SbieStartExe;
            bc.HostLimpcDir = rc.HostLimpcDir;
            bc.EnvUserName = rc.EnvUserName;
            bc.IsTestMode = rc.IsTestMode;
            bc.IsGuestMode = true;
            bc.ChunkSize = rc.ChunkSize;
            bc.CheckpointInterval = rc.CheckpointInterval;
            bc.CallbackId = rc.CallbackId;
            bc.ProgressQueue = rc.ProgressQueue;
            bc.ChunkAckEvent = rc.ChunkAckEvent;
            bc.UserCancelSource = rc.UserCancelSource;
            bc.HasProgressHandler = rc.HasProgressHandler;
            bc.InitialMetaMap = initGuestMeta;
            bc.Items = planItems.ToArray();

            Hashtable res = (Hashtable)CreateBatchWork(bc)(engineToken);
            res["AssignedProxies"] = assignedProxies;
            return (object)res;
        };
    }
}
"@
    Add-Type -TypeDefinition $bulkCs -Language CSharp
}

if (-not (Test-Path variable:script:AccountMetaSyncLock)) { $script:AccountMetaSyncLock = New-Object System.Object }
if (-not (Test-Path variable:script:AccountMetaBatchDeferDepth)) { $script:AccountMetaBatchDeferDepth = 0 }
if (-not (Test-Path variable:script:AccountMetaDirtyPending)) { $script:AccountMetaDirtyPending = $false }
if (-not (Test-Path variable:script:LastMetaPruneUtc)) { $script:LastMetaPruneUtc = [DateTime]::MinValue }
if (-not (Test-Path variable:script:BatchGameRootCache)) { $script:BatchGameRootCache = [hashtable]::Synchronized(@{}) }
if (-not (Test-Path variable:script:BulkAsyncStates)) { $script:BulkAsyncStates = [hashtable]::Synchronized(@{}) }
if (-not (Test-Path variable:script:BulkAsyncActiveIdByKey)) { $script:BulkAsyncActiveIdByKey = [hashtable]::Synchronized(@{}) }
if (-not (Test-Path variable:script:BulkBatchFastJunctionsDepth)) { $script:BulkBatchFastJunctionsDepth = 0 }

function ConvertTo-NormalizedAccountMetaEntry($val) {
    if ($val -is [hashtable]) {
        return $val
    }
    if ($val -is [string]) {
        return @{
            Label             = $val
            Username          = ""
            Password          = ""
            BoundUsername     = ""
            Phone             = ""
            PhoneVerified     = $false
            LastOtp           = ""
            Proxy             = ""
            Idfa              = (New-AccountDeviceId)
            Gid               = (New-AccountGid)
            InstallId         = (New-AccountInstallId)
            SelectedRoleId    = ""
            SelectedServerId  = ""
            OnboardingMode    = "GUEST"
            StarterCivId      = 0
            TargetKingdom     = ""
            TargetZone        = 0
            GameVersion       = ""
            LoginStatus       = ""
            LoginStatusReason = ""
            LastLoginUtc      = ""
            NoRun             = $false
            TasksPaused       = $false
            SecondPasswordSet = $false
        }
    }
    $gvRaw = if ($val -and $val.GameVersion -and ([string]$val.GameVersion).Trim() -ne "") { Normalize-RoKGameVersion ([string]$val.GameVersion) } else { "" }
    return @{
        Label             = if ($val -and $val.Label) { [string]$val.Label } else { (U "TK Kh\u00e1ch") }
        Username          = if ($val -and $val.Username) { [string]$val.Username } else { "" }
        Password          = if ($val -and $val.Password) { [string]$val.Password } else { "" }
        BoundUsername     = if ($val -and $val.BoundUsername) { [string]$val.BoundUsername } else { "" }
        Phone             = if ($val -and $val.Phone) { [string]$val.Phone } else { "" }
        PhoneVerified     = if ($val -and $null -ne $val.PhoneVerified) { [bool]$val.PhoneVerified } else { $false }
        LastOtp           = if ($val -and $val.LastOtp) { [string]$val.LastOtp } else { "" }
        Proxy             = if ($val -and $val.Proxy) { [string]$val.Proxy } else { "" }
        Idfa              = if ($val -and $val.Idfa) { [string]$val.Idfa } else { (New-AccountDeviceId) }
        Gid               = if ($val -and $val.Gid) { [string]$val.Gid } else { (New-AccountGid) }
        InstallId         = if ($val -and $val.InstallId) { [string]$val.InstallId } else { (New-AccountInstallId) }
        SelectedRoleId    = if ($val -and $val.SelectedRoleId) { [string]$val.SelectedRoleId } else { "" }
        SelectedServerId  = if ($val -and $val.SelectedServerId) { [string]$val.SelectedServerId } else { "" }
        OnboardingMode    = if ($val -and $val.OnboardingMode) { [string]$val.OnboardingMode } else { "GUEST" }
        StarterCivId      = if ($val -and $null -ne $val.StarterCivId) { [int]$val.StarterCivId } else { 0 }
        TargetKingdom     = if ($val -and $null -ne $val.TargetKingdom) { [string]$val.TargetKingdom } else { "" }
        TargetZone        = if ($val -and $null -ne $val.TargetZone) { [int]$val.TargetZone } else { 0 }
        GameVersion       = $gvRaw
        LoginStatus       = if ($val -and $val.LoginStatus) { [string]$val.LoginStatus } else { "" }
        LoginStatusReason = if ($val -and $val.LoginStatusReason) { [string]$val.LoginStatusReason } else { "" }
        LastLoginUtc      = if ($val -and $val.LastLoginUtc) { [string]$val.LastLoginUtc } else { "" }
        NoRun             = if ($val -and $null -ne $val.NoRun) { [bool]$val.NoRun } else { $false }
        TasksPaused       = if ($val -and $null -ne $val.TasksPaused) { [bool]$val.TasksPaused } else { $false }
        SecondPasswordSet = if ($val -and $null -ne $val.SecondPasswordSet) { [bool]$val.SecondPasswordSet } else { $false }
    }
}

function Get-AccountMeta {
    $diskTicks = if ($MetaFile -and [System.IO.File]::Exists($MetaFile)) { try { [System.IO.File]::GetLastWriteTimeUtc($MetaFile).Ticks } catch { 0L } } else { 0L }
    [System.Threading.Monitor]::Enter($script:AccountMetaSyncLock)
    try {
        if ($null -ne $script:AccountMetaCache -and $script:AccountMetaCacheFile -eq $MetaFile -and ($script:AccountMetaDirtyPending -or $script:AccountMetaDiskTicks -eq $diskTicks -or $diskTicks -eq 0)) {
            $nowMeta = [DateTime]::UtcNow
            if (($nowMeta - $script:LastMetaPruneUtc).TotalSeconds -ge 5.0) {
                $script:LastMetaPruneUtc = $nowMeta
                $prunedCached = $false
                if ($AccountsRoot -and [System.IO.Directory]::Exists($AccountsRoot)) {
                    foreach ($ck in @($script:AccountMetaCache.Keys)) {
                        if (-not [System.IO.Directory]::Exists((Join-Path $AccountsRoot $ck))) {
                            [void]$script:AccountMetaCache.Remove($ck)
                            $prunedCached = $true
                        }
                    }
                }
                if ($prunedCached) { Save-AccountMeta $script:AccountMetaCache }
            }
            return $script:AccountMetaCache
        }
        $meta = [hashtable]::Synchronized(@{})
        $prunedDisk = $false
        if ($MetaFile -and [System.IO.File]::Exists($MetaFile)) {
            try {
                $raw = [System.IO.File]::ReadAllText($MetaFile, [System.Text.Encoding]::UTF8)
                if ($raw -and $raw.Trim().Length -gt 2) {
                    $json = $raw | ConvertFrom-Json
                    if ($json -and $json.PSObject) {
                        foreach ($prop in $json.PSObject.Properties) {
                            $accName = $prop.Name
                            if ($AccountsRoot -and [System.IO.Directory]::Exists($AccountsRoot) -and (-not [System.IO.Directory]::Exists((Join-Path $AccountsRoot $accName)))) {
                                $prunedDisk = $true
                                continue
                            }
                            $meta[$accName] = ConvertTo-NormalizedAccountMetaEntry $prop.Value
                        }
                    }
                }
            } catch {}
        }
        $script:AccountMetaCache = $meta
        $script:AccountMetaCacheFile = $MetaFile
        $script:AccountMetaDiskTicks = $diskTicks
        $script:AccountMetaDirtyPending = $false
        try { $script:AccountMetaJsonLast = ($meta | ConvertTo-Json -Depth 5 -Compress) } catch {}
        if ($prunedDisk) {
            $script:AccountMetaJsonLast = ""
            Save-AccountMeta $meta
        }
        return $meta
    } finally {
        [System.Threading.Monitor]::Exit($script:AccountMetaSyncLock)
    }
}

function Get-AccountMetaCachedSnapshotFast {
    $diskTicks = if ($MetaFile -and [System.IO.File]::Exists($MetaFile)) { try { [System.IO.File]::GetLastWriteTimeUtc($MetaFile).Ticks } catch { 0L } } else { 0L }
    [System.Threading.Monitor]::Enter($script:AccountMetaSyncLock)
    try {
        if ($null -ne $script:AccountMetaCache -and $script:AccountMetaCacheFile -eq $MetaFile -and ($script:AccountMetaDirtyPending -or $script:AccountMetaDiskTicks -eq $diskTicks -or $diskTicks -eq 0)) {
            $snap = @{}
            foreach ($k in @($script:AccountMetaCache.Keys)) {
                $v = $script:AccountMetaCache[$k]
                if ($v -is [hashtable]) { $snap[$k] = $v.Clone() }
            }
            return $snap
        }
    } finally {
        [System.Threading.Monitor]::Exit($script:AccountMetaSyncLock)
    }
    return $null
}

function Get-AccountMetaSnapshot {
    $src = Get-AccountMeta
    $snap = @{}
    [System.Threading.Monitor]::Enter($script:AccountMetaSyncLock)
    try {
        foreach ($k in @($src.Keys)) {
            $v = $src[$k]
            if ($null -eq $v) { continue }
            if ($v -is [hashtable]) {
                $snap[$k] = $v.Clone()
            } elseif ($v -is [PSCustomObject]) {
                $snap[$k] = ConvertTo-NormalizedAccountMetaEntry $v
            } else {
                $snap[$k] = $v
            }
        }
    } finally {
        [System.Threading.Monitor]::Exit($script:AccountMetaSyncLock)
    }
    return $snap
}

function Write-AccountMetaAtomically($metaObj) {
    if (-not $MetaFile) { return }
    $parentDir = [System.IO.Path]::GetDirectoryName($MetaFile)
    if ($parentDir -and (-not [System.IO.Directory]::Exists($parentDir))) {
        [void][System.IO.Directory]::CreateDirectory($parentDir)
    }
    $plain = [ordered]@{}
    if ($null -ne $metaObj) {
        foreach ($k in @($metaObj.Keys | Sort-Object)) {
            $plain[$k] = $metaObj[$k]
        }
    }
    $compact = if ($plain.Count -eq 0) { "{}" } else { $plain | ConvertTo-Json -Depth 5 -Compress }
    if ($compact -eq $script:AccountMetaJsonLast -and [System.IO.File]::Exists($MetaFile)) {
        $script:AccountMetaDirtyPending = $false
        return
    }
    $script:AccountMetaJsonLast = $compact
    $json = if ($plain.Count -eq 0) { "{}" } else { $plain | ConvertTo-Json -Depth 5 }
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    $tmpPath = "$MetaFile.tmp.$PID.$([System.Threading.Thread]::CurrentThread.ManagedThreadId)"
    [System.IO.File]::WriteAllText($tmpPath, $json, $utf8NoBom)
    if ([System.IO.File]::Exists($MetaFile)) {
        try {
            [System.IO.File]::Replace($tmpPath, $MetaFile, $null, $true)
        } catch {
            [System.IO.File]::Copy($tmpPath, $MetaFile, $true)
            [System.IO.File]::Delete($tmpPath)
        }
    } else {
        [System.IO.File]::Move($tmpPath, $MetaFile)
    }
    $script:AccountMetaDiskTicks = try { [System.IO.File]::GetLastWriteTimeUtc($MetaFile).Ticks } catch { 0L }
    $script:AccountMetaDirtyPending = $false
}

function Save-AccountMeta {
    param(
        $meta,
        [switch]$DeferMetaSave
    )
    [System.Threading.Monitor]::Enter($script:AccountMetaSyncLock)
    try {
        if ($null -ne $meta) {
            if ($meta -is [hashtable] -and $meta.IsSynchronized) {
                $script:AccountMetaCache = $meta
            } elseif ($meta -is [hashtable]) {
                $syncMeta = [hashtable]::Synchronized(@{})
                foreach ($k in @($meta.Keys)) { $syncMeta[$k] = $meta[$k] }
                $script:AccountMetaCache = $syncMeta
            } else {
                $script:AccountMetaCache = $meta
            }
            $script:AccountMetaCacheFile = $MetaFile
        }
        if ($DeferMetaSave -or ($script:AccountMetaBatchDeferDepth -gt 0)) {
            $script:AccountMetaDirtyPending = $true
            return
        }
        Write-AccountMetaAtomically $script:AccountMetaCache
    } finally {
        [System.Threading.Monitor]::Exit($script:AccountMetaSyncLock)
    }
}

function Enter-AccountMetaBatchDefer {
    [System.Threading.Monitor]::Enter($script:AccountMetaSyncLock)
    try {
        $script:AccountMetaBatchDeferDepth++
    } finally {
        [System.Threading.Monitor]::Exit($script:AccountMetaSyncLock)
    }
}

function Flush-DeferredAccountMeta {
    [System.Threading.Monitor]::Enter($script:AccountMetaSyncLock)
    try {
        if ($script:AccountMetaDirtyPending -and $script:AccountMetaCache) {
            Write-AccountMetaAtomically $script:AccountMetaCache
        }
    } finally {
        [System.Threading.Monitor]::Exit($script:AccountMetaSyncLock)
    }
}

function Exit-AccountMetaBatchDefer([bool]$flush = $true) {
    [System.Threading.Monitor]::Enter($script:AccountMetaSyncLock)
    try {
        if ($script:AccountMetaBatchDeferDepth -gt 0) {
            $script:AccountMetaBatchDeferDepth--
        }
        if ($script:AccountMetaBatchDeferDepth -eq 0 -and $flush -and $script:AccountMetaDirtyPending -and $script:AccountMetaCache) {
            Write-AccountMetaAtomically $script:AccountMetaCache
        }
    } finally {
        [System.Threading.Monitor]::Exit($script:AccountMetaSyncLock)
    }
}

if ((Test-Path function:New-AccountBoxWithCredentials) -and (-not (Test-Path function:New-AccountBoxWithCredentials_Core))) {
    Copy-Item -Path function:New-AccountBoxWithCredentials -Destination function:New-AccountBoxWithCredentials_Core -Force
    function New-AccountBoxWithCredentials(
        [string]$username = "",
        [string]$password = "",
        [string]$phone = "",
        [string]$label = "",
        [string]$otpCode = "",
        [bool]$phoneVerified = $false,
        [string]$onboardingMode = "",
        [int]$starterCivId = 0,
        [string]$targetKingdom = "__DEFAULT__",
        [int]$targetZone = -1,
        [bool]$batchDeferSync = $false,
        [string]$explicitProxy = "__AUTO__",
        [bool]$autoAssignProxy = $true,
        [string[]]$extraUsedProxies = @(),
        [bool]$roundRobinFallback = $false,
        [string]$boxNameOverride = "",
        [string]$gameVersion = "",
        [switch]$DeferMetaSave
    ) {
        $didDefer = $false
        if ($DeferMetaSave) {
            Enter-AccountMetaBatchDefer
            $didDefer = $true
        }
        try {
            return New-AccountBoxWithCredentials_Core `
                -username $username `
                -password $password `
                -phone $phone `
                -label $label `
                -otpCode $otpCode `
                -phoneVerified $phoneVerified `
                -onboardingMode $onboardingMode `
                -starterCivId $starterCivId `
                -targetKingdom $targetKingdom `
                -targetZone $targetZone `
                -batchDeferSync $batchDeferSync `
                -explicitProxy $explicitProxy `
                -autoAssignProxy $autoAssignProxy `
                -extraUsedProxies $extraUsedProxies `
                -roundRobinFallback $roundRobinFallback `
                -boxNameOverride $boxNameOverride `
                -gameVersion $gameVersion
        } finally {
            if ($didDefer) { Exit-AccountMetaBatchDefer $false }
        }
    }
}

function Get-RoKBatchGameRootInfo([string]$GameVersion = "intl", [switch]$ForceRefresh, [switch]$SkipMasterCache) {
    $normVer = if (Test-Path function:Normalize-RoKGameVersion) { Normalize-RoKGameVersion $GameVersion } elseif ($GameVersion) { $GameVersion } else { "intl" }
    if ((-not $ForceRefresh) -and $script:BatchGameRootCache.ContainsKey($normVer)) {
        $cached = $script:BatchGameRootCache[$normVer]
        if ($cached -and $cached.GameDir -and [System.IO.Directory]::Exists($cached.GameDir)) {
            return $cached
        }
    }
    $gDir = if (Test-Path function:Get-RoKGameDirForVersion) { Get-RoKGameDirForVersion $normVer } else { $GameDir }
    if ($SkipMasterCache) {
        $lTok = if ($gDir -and (Test-Path function:Get-RoKLaunchToken) -and [System.IO.Directory]::Exists($gDir)) { try { [string](Get-RoKLaunchToken $gDir) } catch { "" } } else { "" }
        return @{
            GameVersion  = $normVer
            GameDir      = $gDir
            MasterBinDir = ""
            RootFiles    = @()
            RootDirs     = @()
            LaunchToken  = $lTok
            WarmedAtUtc  = [DateTime]::UtcNow
        }
    }
    $rootFiles = @()
    $rootDirs = @()
    $launchTok = ""
    $masterBin = ""
    if ($gDir -and [System.IO.Directory]::Exists($gDir)) {
        try { $rootFiles = @([System.IO.Directory]::GetFiles($gDir)) } catch {}
        try { $rootDirs  = @([System.IO.Directory]::GetDirectories($gDir)) } catch {}
        if (Test-Path function:Ensure-SharedBinaryMasterCache) {
            try { $masterBin = [string](Ensure-SharedBinaryMasterCache $normVer $false) } catch {}
        }
        if (Test-Path function:Get-RoKLaunchToken) {
            try { $launchTok = [string](Get-RoKLaunchToken $gDir) } catch {}
        }
    }
    $info = @{
        GameVersion  = $normVer
        GameDir      = $gDir
        MasterBinDir = $masterBin
        RootFiles    = $rootFiles
        RootDirs     = $rootDirs
        LaunchToken  = $launchTok
        WarmedAtUtc  = [DateTime]::UtcNow
    }
    $script:BatchGameRootCache[$normVer] = $info
    return $info
}

if ((Test-Path function:Repair-AccountJunctions) -and (-not (Test-Path function:Repair-AccountJunctions_Core))) {
    Copy-Item -Path function:Repair-AccountJunctions -Destination function:Repair-AccountJunctions_Core -Force
    function Repair-AccountJunctions($accDir, [string]$gameVersion = "") {
        if ($script:BulkBatchFastJunctionsDepth -gt 0 -and $accDir -and [System.IO.Directory]::Exists($accDir)) {
            $accNameFromDir = [System.IO.Path]::GetFileName($accDir)
            $effVer = if ($gameVersion -and $gameVersion.Trim()) { Normalize-RoKGameVersion $gameVersion } else { Resolve-BoxGameVersion $accNameFromDir }
            $bInfo = Get-RoKBatchGameRootInfo -GameVersion $effVer
            if ($bInfo -and $bInfo.GameDir -and [System.IO.Directory]::Exists($bInfo.GameDir)) {
                $accMd = [System.IO.Path]::Combine($accDir, "MASS_Data")
                if (-not [System.IO.Directory]::Exists($accMd)) {
                    $srcBin = if ($bInfo.MasterBinDir -and [System.IO.Directory]::Exists($bInfo.MasterBinDir)) { $bInfo.MasterBinDir } else { $bInfo.GameDir }
                    [RoKBulkEngineNative]::PrepareBoxLayoutFast($accDir, $srcBin, $bInfo.GameDir)
                }
            }
        }
        return Repair-AccountJunctions_Core $accDir $gameVersion
    }
}

function Get-MaskedUsernameDisplay([string]$Username) {
    if (-not $Username) { return "" }
    $u = $Username.Trim()
    if (-not $u) { return "" }
    $atIdx = $u.IndexOf('@')
    if ($atIdx -gt 0) {
        $local = $u.Substring(0, $atIdx)
        $dom = $u.Substring($atIdx + 1)
        $prefix = if ($local.Length -le 2) { $local.Substring(0, 1) + "***" } else { $local.Substring(0, 2) + "***" }
        return "$prefix@$dom"
    }
    if ($u.Length -le 2) { return $u.Substring(0, 1) + "***" }
    if ($u.Length -le 5) { return $u.Substring(0, 2) + "***" }
    return $u.Substring(0, 2) + "***" + $u.Substring($u.Length - 2)
}

function ConvertFrom-QuotedCsvLine([string]$Line, [ref]$IsValidOut) {
    $IsValidOut.Value = $false
    if (-not $Line) { return @() }
    $tokens = New-Object System.Collections.ArrayList
    $sb = New-Object System.Text.StringBuilder
    $inQuotes = $false
    $sepChar = [char]','
    $sepLocked = $false
    $i = 0
    $len = $Line.Length

    while ($i -lt $len) {
        $ch = $Line[$i]
        if ($inQuotes) {
            if ($ch -eq '"') {
                if (($i + 1) -lt $len -and $Line[$i + 1] -eq '"') {
                    [void]$sb.Append('"')
                    $i += 2
                    continue
                } else {
                    $inQuotes = $false
                    $i++
                    # Skip optional spaces before separator or EOL
                    while ($i -lt $len -and ($Line[$i] -eq ' ' -or $Line[$i] -eq "`t")) { $i++ }
                    if ($i -lt $len) {
                        $nextC = $Line[$i]
                        if (-not $sepLocked -and ($nextC -eq ',' -or $nextC -eq ';')) {
                            $sepChar = $nextC
                            $sepLocked = $true
                        }
                        if ($nextC -eq $sepChar) {
                            [void]$tokens.Add($sb.ToString())
                            $sb.Length = 0
                            $i++
                            while ($i -lt $len -and ($Line[$i] -eq ' ' -or $Line[$i] -eq "`t")) { $i++ }
                            if ($i -eq $len) {
                                [void]$tokens.Add("")
                            }
                            continue
                        } else {
                            return @()
                        }
                    } else {
                        [void]$tokens.Add($sb.ToString())
                        $sb.Length = 0
                        break
                    }
                }
            } else {
                [void]$sb.Append($ch)
                $i++
            }
        } else {
            if ($ch -eq '"' -and $sb.Length -eq 0) {
                $inQuotes = $true
                $i++
            } elseif (($sepLocked -and $ch -eq $sepChar) -or ((-not $sepLocked) -and ($ch -eq ',' -or $ch -eq ';'))) {
                if (-not $sepLocked) {
                    $sepChar = $ch
                    $sepLocked = $true
                }
                [void]$tokens.Add($sb.ToString().Trim())
                $sb.Length = 0
                $i++
                while ($i -lt $len -and ($Line[$i] -eq ' ' -or $Line[$i] -eq "`t")) { $i++ }
                if ($i -eq $len) {
                    [void]$tokens.Add("")
                }
            } else {
                [void]$sb.Append($ch)
                $i++
            }
        }
    }

    if ($inQuotes) { return @() }
    if ($sb.Length -gt 0 -or $tokens.Count -eq 0) {
        [void]$tokens.Add($sb.ToString().Trim())
    }
    $IsValidOut.Value = $true
    return @($tokens.ToArray())
}

function Test-HasLeadingUserPassColonBeforeSep([string]$Line, [char]$Sep) {
    $sepIdx = $Line.IndexOf($Sep)
    if ($sepIdx -le 0) { return $false }
    $left = $Line.Substring(0, $sepIdx)
    $colIdx = $left.IndexOf(':')
    if ($colIdx -le 0 -or $colIdx -ge ($left.Length - 1)) { return $false }
    $uCand = $left.Substring(0, $colIdx)
    $pCand = $left.Substring($colIdx + 1)
    if (-not $uCand -or -not $pCand) { return $false }
    if ($uCand -match '\s' -or $pCand.StartsWith(" ")) { return $false }
    if ($uCand.Contains("@") -or ($uCand.Length -ge 2 -and $uCand -match '^[a-zA-Z0-9._%+\-@]+$')) {
        return $true
    }
    return $false
}

function Test-HasLeadingUserPassSpaceBeforeSep([string]$Line, [char]$Sep) {
    $sepIdx = $Line.IndexOf($Sep)
    if ($sepIdx -le 0) { return $false }
    $left = $Line.Substring(0, $sepIdx).TrimEnd()
    if ($left -match '^(\S+)\s+(.+)$') {
        $uCand = $matches[1]
        $pCand = $matches[2]
        if ((-not $uCand.Contains("@")) -and $pCand.Contains("@")) {
            return $false
        }
        if ($uCand.Contains("@") -or ($uCand.Length -ge 2 -and $uCand -match '^[a-zA-Z0-9._%+\-@]+$')) {
            return $true
        }
    }
    return $false
}

function Get-MaskedBulkLinePreview([string]$Line, [string]$UsernameHint = "") {
    if ($UsernameHint) {
        $cleanHint = ($UsernameHint.Trim() -replace '\s.*$', '')
        if ($cleanHint) {
            return (Get-MaskedUsernameDisplay $cleanHint) + "|***"
        }
    }
    $t = if ($Line) { $Line.Trim() } else { "" }
    if (-not $t) { return "" }
    if ($t -match '^[\t|;,:\s].*$') { return "***" }
    if ($t -match '^([^\t|;,:\s]+)[\t|;,:\s].*$') {
        return (Get-MaskedUsernameDisplay $matches[1]) + "|***"
    }
    if ($t.Length -gt 16) { return $t.Substring(0, 6) + "***" }
    return "***"
}

function Parse-BulkAccountLines([string]$RawText) {
    $validItems       = New-Object System.Collections.ArrayList
    $duplicateInBatch = New-Object System.Collections.ArrayList
    $invalidLines     = New-Object System.Collections.ArrayList
    $seenUsers        = New-Object 'System.Collections.Generic.Dictionary[string, int]' ([System.StringComparer]::OrdinalIgnoreCase)

    if (-not $RawText) {
        return @{
            TotalNonEmptyLines = 0
            ValidItems         = $validItems
            DuplicateInBatch   = $duplicateInBatch
            InvalidLines       = $invalidLines
        }
    }

    $cleanText = $RawText
    if ($cleanText.Length -gt 0 -and [int]$cleanText[0] -eq 0xFEFF) {
        $cleanText = $cleanText.Substring(1)
    }

    $rawLines = $cleanText -split "\r?\n"
    $totalNonEmpty = 0
    $lineNum = 0

    foreach ($rawLn in $rawLines) {
        $lineNum++
        if ($null -eq $rawLn) { continue }
        $ln = $rawLn.Trim()
        if ($ln.Length -gt 0 -and [int]$ln[0] -eq 0xFEFF) {
            $ln = $ln.Substring(1).Trim()
        }
        if (-not $ln) { continue }
        if ($ln.StartsWith("#") -or $ln.StartsWith("//")) { continue }

        $totalNonEmpty++
        $uName = ""
        $uPass = ""
        $uNote = ""
        $uProxy = ""
        $uKd = ""
        $cols = $null
        $parseErr = ""

        # 1. Quoted CSV detection (including mixed unquoted+quoted fields)
        if ($ln.StartsWith('"') -or $ln -match '^"(?:[^"]|"")*"\s*[,;]' -or (($ln -match '[,;]\s*"') -and (-not (Test-HasLeadingUserPassColonBeforeSep $ln ([char]','))) -and (-not (Test-HasLeadingUserPassColonBeforeSep $ln ([char]';'))) -and (-not (Test-HasLeadingUserPassSpaceBeforeSep $ln ([char]','))) -and (-not (Test-HasLeadingUserPassSpaceBeforeSep $ln ([char]';'))))) {
            $csvOk = $false
            $cols = ConvertFrom-QuotedCsvLine $ln ([ref]$csvOk)
            if (-not $csvOk -or $cols.Count -lt 2) {
                $parseErr = "INVALID_CSV_FORMAT"
            }
        }
        # 2. Unambiguous primary delimiters (\t, |)
        elseif ($ln.Contains("`t")) {
            $cols = @($ln.Split([char]"`t"))
        }
        elseif ($ln.Contains("|") -and (-not (Test-HasLeadingUserPassSpaceBeforeSep $ln ([char]'|')))) {
            $cols = @($ln.Split([char]'|'))
        }
        # 3. Secondary structural delimiters (;, ,) with password-safe colon/space guard
        elseif ($ln.Contains(";") -and (-not (Test-HasLeadingUserPassColonBeforeSep $ln ([char]';'))) -and (-not (Test-HasLeadingUserPassSpaceBeforeSep $ln ([char]';')))) {
            $cols = @($ln.Split([char]';'))
        }
        elseif ($ln.Contains(",") -and (-not (Test-HasLeadingUserPassColonBeforeSep $ln ([char]','))) -and (-not (Test-HasLeadingUserPassSpaceBeforeSep $ln ([char]',')))) {
            $cols = @($ln.Split([char]','))
        }
        # 4. Whitespace-separated fallback (email password [note|proxy|direct] [proxy|note|direct])
        elseif (($ln.IndexOf(':') -lt 0) -or ($ln.Substring(0, $ln.IndexOf(':')) -match '\s')) {
            $wsTokens = @([regex]::Split($ln, '\s+') | Where-Object { $_ -ne '' })
            if ($wsTokens.Count -lt 2) {
                $parseErr = "MISSING_DELIMITER"
            } elseif ($wsTokens.Count -eq 2) {
                $cols = @($wsTokens[0], $wsTokens[1])
            } elseif ($wsTokens.Count -eq 3) {
                $cols = @($wsTokens[0], $wsTokens[1], $wsTokens[2])
            } else {
                $isWsProxyOrDirect = {
                    param([string]$tok)
                    if (-not $tok) { return $false }
                    if ($tok -match '^(?i)(?:direct|none|-)$') { return $true }
                    $spTok = Parse-BoxProxySpec $tok
                    return ($spTok.Mode -in @("PROXY", "BIND"))
                }
                $looksLikeWsProxyToken = {
                    param([string]$tok)
                    if (-not $tok) { return $false }
                    return ($tok -match '^(?:\d+(?:\.\d+){3}:\d+(?::|$)|(?i)(?:socks5h?|https?|socks)://|(?i)bind:)')
                }
                if (& $isWsProxyOrDirect $wsTokens[2]) {
                    $cols = @($wsTokens[0], $wsTokens[1], ($wsTokens[3..($wsTokens.Count - 1)] -join ' '), $wsTokens[2])
                } elseif (& $isWsProxyOrDirect $wsTokens[$wsTokens.Count - 1]) {
                    $cols = @($wsTokens[0], $wsTokens[1], ($wsTokens[2..($wsTokens.Count - 2)] -join ' '), $wsTokens[$wsTokens.Count - 1])
                } elseif (& $looksLikeWsProxyToken $wsTokens[$wsTokens.Count - 1]) {
                    $cols = @($wsTokens[0], $wsTokens[1], ($wsTokens[2..($wsTokens.Count - 2)] -join ' '), $wsTokens[$wsTokens.Count - 1])
                } elseif (& $looksLikeWsProxyToken $wsTokens[2]) {
                    $cols = @($wsTokens[0], $wsTokens[1], ($wsTokens[3..($wsTokens.Count - 1)] -join ' '), $wsTokens[2])
                } else {
                    $cols = @($wsTokens[0], $wsTokens[1], ($wsTokens[2..($wsTokens.Count - 1)] -join ' '))
                }
            }
        }

        if ($parseErr) {
            [void]$invalidLines.Add(@{
                LineNumber = $lineNum
                RawPreview = (Get-MaskedBulkLinePreview $ln)
                Reason     = $parseErr
            })
            continue
        }

        if ($null -ne $cols) {
            $trimmedCols = @()
            foreach ($c in $cols) { $trimmedCols += ([string]$c).Trim() }
            if ($trimmedCols.Count -lt 2) {
                [void]$invalidLines.Add(@{
                    LineNumber = $lineNum
                    RawPreview = (Get-MaskedBulkLinePreview $ln)
                    Reason     = "MISSING_PASSWORD"
                })
                continue
            }
            $uName = $trimmedCols[0]
            # Preserve exact password characters if unquoted, or trimmed CSV value
            $uPass = [string]$cols[1]
            if ($ln.StartsWith('"')) { $uPass = $trimmedCols[1] }

            if ($trimmedCols.Count -eq 3) {
                $c2 = $trimmedCols[2]
                if ($c2) {
                    if ($c2 -match '^(?i)(?:direct|none|-)$') {
                        $uProxy = ""
                        $uNote = ""
                    } else {
                        $sp2 = Parse-BoxProxySpec $c2
                        if ($sp2.Mode -in @("PROXY", "BIND")) {
                            $uProxy = $c2
                        } else {
                            $uNote = $c2
                        }
                    }
                }
            } elseif ($trimmedCols.Count -ge 4) {
                $uNote = $trimmedCols[2]
                $c3 = $trimmedCols[3]
                if ($c3) {
                    if ($c3 -match '^(?i)(?:direct|none|-)$') {
                        $uProxy = ""
                    } else {
                        $sp3 = Parse-BoxProxySpec $c3
                        if ($sp3.Mode -eq "INVALID") {
                            [void]$invalidLines.Add(@{
                                LineNumber = $lineNum
                                RawPreview = (Get-MaskedBulkLinePreview $ln $uName)
                                Reason     = "INVALID_PROXY"
                            })
                            continue
                        } elseif ($sp3.Mode -in @("PROXY", "BIND")) {
                            $uProxy = $c3
                        }
                    }
                }
                if ($trimmedCols.Count -ge 5 -and $trimmedCols[4] -match '^\d{1,5}$') {
                    $uKd = $trimmedCols[4]
                }
            }
        }
        else {
            # 5. Colon fallback with right-to-left proxy extraction
            $firstCol = $ln.IndexOf(':')
            if ($firstCol -le 0) {
                [void]$invalidLines.Add(@{
                    LineNumber = $lineNum
                    RawPreview = (Get-MaskedBulkLinePreview $ln)
                    Reason     = "MISSING_DELIMITER"
                })
                continue
            }

            $remPrefix = $ln
            if ($ln -match '^(.+?):((?:socks5h?|https?|socks)://\S+)$' -and $matches[1].Contains(':')) {
                $candPrefix = $matches[1]
                $candProxy = $matches[2]
                $spUrl = Parse-BoxProxySpec $candProxy
                if ($spUrl.Mode -eq "PROXY") {
                    $remPrefix = $candPrefix
                    $uProxy = $candProxy
                }
            }
            elseif ($ln -match '^(.+?):(bind:\d{1,3}(?:\.\d{1,3}){3})$' -and $matches[1].Contains(':')) {
                $candPrefix = $matches[1]
                $candProxy = $matches[2]
                $spBind = Parse-BoxProxySpec $candProxy
                if ($spBind.Mode -eq "BIND") {
                    $remPrefix = $candPrefix
                    $uProxy = $candProxy
                }
            }
            elseif ($ln -match '^(.+?):(\d{1,3}(?:\.\d{1,3}){3}:\d{1,5}(?::[^:\s]+:[^:\s]+)?)$' -and $matches[1].Contains(':')) {
                $candPrefix = $matches[1]
                $candProxy = $matches[2]
                $spIp = Parse-BoxProxySpec $candProxy
                if ($spIp.Mode -eq "PROXY") {
                    $remPrefix = $candPrefix
                    $uProxy = $candProxy
                }
            }

            $splitIdx = $remPrefix.IndexOf(':')
            if ($splitIdx -le 0 -or $splitIdx -ge ($remPrefix.Length - 1)) {
                [void]$invalidLines.Add(@{
                    LineNumber = $lineNum
                    RawPreview = (Get-MaskedBulkLinePreview $ln)
                    Reason     = "MISSING_PASSWORD"
                })
                continue
            }
            $uName = $remPrefix.Substring(0, $splitIdx).Trim()
            $uPass = $remPrefix.Substring($splitIdx + 1)
        }

        # Validation
        if (-not $uName -or $uName.Length -lt 2 -or ($uName -match '\s') -or ($uName -match '[\x00-\x1F\x7F]')) {
            [void]$invalidLines.Add(@{
                LineNumber = $lineNum
                RawPreview = (Get-MaskedBulkLinePreview $ln $uName)
                Reason     = "INVALID_USERNAME"
            })
            continue
        }
        if ([string]::IsNullOrWhiteSpace($uPass) -or ($uPass -match '[\x00-\x1F\x7F]')) {
            [void]$invalidLines.Add(@{
                LineNumber = $lineNum
                RawPreview = (Get-MaskedBulkLinePreview $ln $uName)
                Reason     = "INVALID_PASSWORD"
            })
            continue
        }

        $normKey = $uName.Trim().ToLowerInvariant()
        if ($seenUsers.ContainsKey($normKey)) {
            [void]$duplicateInBatch.Add(@{
                LineNumber      = $lineNum
                Username        = $uName
                FirstLineNumber = $seenUsers[$normKey]
            })
            continue
        }

        $seenUsers[$normKey] = $lineNum
        [void]$validItems.Add(@{
            LineNumber     = $lineNum
            Username       = $uName
            Password       = $uPass
            Note           = $uNote
            Proxy          = $uProxy
            TargetKingdom  = $uKd
            NormalizedUser = $normKey
        })
    }

    return @{
        TotalNonEmptyLines = $totalNonEmpty
        ValidItems         = $validItems
        DuplicateInBatch   = $duplicateInBatch
        InvalidLines       = $invalidLines
    }
}

function Get-AvailablePoolProxyCount($meta = $null) {
    $poolPath = Join-Path $ConfigRoot "proxy_pool.txt"
    if (-not (Test-Path $poolPath)) { return 0 }
    if ($null -eq $meta) { $meta = Get-AccountMeta }

    $used = @{}
    foreach ($k in $meta.Keys) {
        $px = $meta[$k].Proxy
        if ($px) {
            $sp = Parse-BoxProxySpec $px
            if ($sp.Mode -eq "PROXY") { $used["$($sp.Host):$($sp.Port)"] = $true }
            elseif ($sp.Mode -eq "BIND") { $used["bind:$($sp.BindIp)"] = $true }
        }
    }
    $cnt = 0
    $lines = @(Get-Content -Path $poolPath -Encoding UTF8 -ErrorAction SilentlyContinue | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne "" -and (-not $_.StartsWith("#")) })
    foreach ($ln in $lines) {
        $sp = Parse-BoxProxySpec $ln
        $key = if ($sp.Mode -eq "PROXY") { "$($sp.Host):$($sp.Port)" } elseif ($sp.Mode -eq "BIND") { "bind:$($sp.BindIp)" } else { "" }
        if ($key -and (-not $used.ContainsKey($key))) {
            $cnt++
        }
    }
    return $cnt
}

function Get-BulkImportPreview($ParsedResult, [string]$DuplicatePolicy = "SKIP", [bool]$AutoAssignProxy = $true, [string]$ProxyAssignMode = "ROUND_ROBIN") {
    $toCreate        = New-Object System.Collections.ArrayList
    $skippedExisting = New-Object System.Collections.ArrayList
    $toUpdate        = New-Object System.Collections.ArrayList

    $meta = Get-AccountMeta
    $existingByUser = New-Object 'System.Collections.Generic.Dictionary[string, string]' ([System.StringComparer]::OrdinalIgnoreCase)
    $sortedKeys = @($meta.Keys | Sort-Object {
        if ($_ -match '(\d+)$') { [int]$matches[1] } else { 999999 }
    })
    foreach ($accName in $sortedKeys) {
        $accDir = Join-Path $AccountsRoot $accName
        if (-not (Test-Path $accDir)) { continue }
        $u = [string]$meta[$accName].Username
        if ($u -and $u.Trim()) {
            $nk = $u.Trim().ToLowerInvariant()
            if (-not $existingByUser.ContainsKey($nk)) {
                $existingByUser[$nk] = $accName
            }
        }
    }

    if ($ParsedResult -and $ParsedResult.ValidItems) {
        foreach ($item in $ParsedResult.ValidItems) {
            $nk = [string]$item.NormalizedUser
            if ($existingByUser.ContainsKey($nk)) {
                $exBox = $existingByUser[$nk]
                if ($DuplicatePolicy -eq "UPDATE") {
                    [void]$toUpdate.Add(@{
                        LineNumber  = $item.LineNumber
                        Username    = $item.Username
                        ExistingBox = $exBox
                        Note        = $item.Note
                        Proxy       = $item.Proxy
                    })
                } else {
                    [void]$skippedExisting.Add(@{
                        LineNumber  = $item.LineNumber
                        Username    = $item.Username
                        ExistingBox = $exBox
                    })
                }
            } else {
                [void]$toCreate.Add($item)
            }
        }
    }

    $availProxies = Get-AvailablePoolProxyCount $meta
    return @{
        ToCreate             = @($toCreate.ToArray())
        SkippedExisting      = @($skippedExisting.ToArray())
        ToUpdate             = @($toUpdate.ToArray())
        DuplicateInBatch     = if ($ParsedResult -and $ParsedResult.DuplicateInBatch) { @($ParsedResult.DuplicateInBatch.ToArray()) } else { @() }
        InvalidLines         = if ($ParsedResult -and $ParsedResult.InvalidLines) { @($ParsedResult.InvalidLines.ToArray()) } else { @() }
        AvailablePoolProxies = $availProxies
    }
}

function Import-BulkAccountsAndCreateBoxes {
    param(
        [string]$RawText,
        [string]$DuplicatePolicy = "SKIP",
        [string]$DefaultLabel = "",
        [bool]$AutoAssignProxy = $true,
        [string]$ProxyAssignMode = "ROUND_ROBIN",
        [int]$StarterCivId = 0,
        [string]$TargetKingdom = "__DEFAULT__",
        [int]$TargetZone = -1,
        [string]$GameVersion = "",
        [scriptblock]$OnProgress = $null,
        [object]$CancellationToken = $null,
        [object]$CancelRequested = $null,
        [int]$CheckpointInterval = 25
    )

    $explicitVer = if ($GameVersion -and $GameVersion.Trim()) { Normalize-RoKGameVersion $GameVersion } else { "" }
    $createVer = if ($explicitVer) {
        $explicitVer
    } elseif ($script:CreateAccountConfig -and $script:CreateAccountConfig.GameVersion) {
        Normalize-RoKGameVersion ([string]$script:CreateAccountConfig.GameVersion)
    } else {
        "intl"
    }

    # Pre-resolve target game dir, base root file list & shared binary master cache ONCE per batch
    $batchGameInfo = Get-RoKBatchGameRootInfo -GameVersion $createVer

    $parsed = Parse-BulkAccountLines $RawText
    $meta = Get-AccountMeta
    $existingByUser = New-Object 'System.Collections.Generic.Dictionary[string, string]' ([System.StringComparer]::OrdinalIgnoreCase)
    $sortedKeys = @($meta.Keys | Sort-Object {
        if ($_ -match '(\d+)$') { [int]$matches[1] } else { 999999 }
    })
    foreach ($accName in $sortedKeys) {
        $accDir = Join-Path $AccountsRoot $accName
        if (-not [System.IO.Directory]::Exists($accDir)) { continue }
        $u = [string]$meta[$accName].Username
        if ($u -and $u.Trim()) {
            $nk = $u.Trim().ToLowerInvariant()
            if (-not $existingByUser.ContainsKey($nk)) {
                $existingByUser[$nk] = $accName
            }
        }
    }

    $maxNum = 0
    if ($AccountsRoot -and [System.IO.Directory]::Exists($AccountsRoot)) {
        $existingDirs = @([System.IO.Directory]::GetDirectories($AccountsRoot))
        foreach ($dPath in $existingDirs) {
            $dLeaf = [System.IO.Path]::GetFileName($dPath)
            if ($dLeaf -match '(\d+)$') {
                $nVal = [int]$matches[1]
                if ($nVal -gt $maxNum) { $maxNum = $nVal }
            }
        }
    }
    $nextNum = $maxNum + 1

    $createdBoxes     = New-Object System.Collections.Generic.List[string]
    $updatedBoxes     = New-Object System.Collections.Generic.List[string]
    $skippedExisting  = New-Object System.Collections.ArrayList
    $extraUsedProxies = New-Object System.Collections.Generic.List[string]
    $assignedProxies  = 0
    $useRoundRobin    = ($ProxyAssignMode -eq "ROUND_ROBIN")
    $runningMapCached = $null
    $totalItems       = $parsed.ValidItems.Count
    $processedCount   = 0
    $wasCancelled     = $false
    $effCheckpoint    = if ($CheckpointInterval -gt 0) { $CheckpointInterval } else { 25 }

    $script:BulkBatchFastJunctionsDepth++
    Enter-AccountMetaBatchDefer
    try {
        foreach ($item in $parsed.ValidItems) {
            $isCancelledFlag = $false
            if ($null -ne $CancelRequested) {
                if ($CancelRequested -is [System.Management.Automation.PSReference]) { $isCancelledFlag = [bool]$CancelRequested.Value }
                elseif ($CancelRequested -is [System.Threading.CancellationToken] -or $CancelRequested -is [System.Threading.CancellationTokenSource]) { $isCancelledFlag = $CancelRequested.IsCancellationRequested }
                elseif ($CancelRequested -is [hashtable] -and $CancelRequested.ContainsKey("Value")) { $isCancelledFlag = [bool]$CancelRequested["Value"] }
                else { $isCancelledFlag = [bool]$CancelRequested }
            }
            if ($isCancelledFlag -or ($null -ne $CancellationToken -and $CancellationToken.IsCancellationRequested)) {
                $wasCancelled = $true
                break
            }
            $processedCount++
            $nk = [string]$item.NormalizedUser
            if ($existingByUser.ContainsKey($nk)) {
                $exBox = $existingByUser[$nk]
                if ($DuplicatePolicy -eq "UPDATE") {
                    $metaNow = Get-AccountMeta
                    $en = Ensure-AccountMetaEntry $metaNow $exBox
                    $oldPass = [string]$en.Password
                    $en.Username = $item.Username
                    $en.Password = $item.Password
                    $en.OnboardingMode = "EXISTING"
                    if ($item.Note) {
                        $en.Label = $item.Note
                    } elseif ($DefaultLabel -and $DefaultLabel.Trim()) {
                        $en.Label = $DefaultLabel.Trim()
                    }
                    $pxChanged = $false
                    if ($item.Proxy) {
                        $en.Proxy = $item.Proxy
                        [void]$extraUsedProxies.Add($item.Proxy)
                        $assignedProxies++
                        $pxChanged = $true
                    }

                    $exBoxDir = Join-Path $AccountsRoot $exBox
                    $curVer = Resolve-BoxGameVersion $exBox
                    $verChanged = $false
                    if ($explicitVer -and ($explicitVer -ne $curVer)) {
                        $newVerDir = Get-RoKGameDirForVersion $explicitVer
                        if ($null -eq $runningMapCached) {
                            $runningMapCached = Get-RunningAccountProcesses $false
                        }
                        if (-not $newVerDir -or (-not [System.IO.Directory]::Exists($newVerDir))) {
                            if (Get-Command Write-AppLog -ErrorAction SilentlyContinue) {
                                Write-AppLog $exBox ((U "\u26a0 Gi\u1eef nguy\u00ean phi\u00ean b\u1ea3n [") + (Get-RoKGameVersionLabel $curVer $true) + (U "] v\u00ec ch\u01b0a c\u1ea5u h\u00ecnh th\u01b0 m\u1ee5c cho b\u1ea3n [") + (Get-RoKGameVersionLabel $explicitVer $true) + "].")
                            }
                            if (-not $en.GameVersion) { $en.GameVersion = $curVer }
                        } elseif ($runningMapCached.ContainsKey($exBox)) {
                            if (Get-Command Write-AppLog -ErrorAction SilentlyContinue) {
                                Write-AppLog $exBox ((U "\u26a0 Box \u0111ang ch\u1ea1y -> Gi\u1eef nguy\u00ean phi\u00ean b\u1ea3n [") + (Get-RoKGameVersionLabel $curVer $true) + "].")
                            }
                            if (-not $en.GameVersion) { $en.GameVersion = $curVer }
                        } else {
                            # Backup outgoing SDK session BEFORE mutating GameVersion so outgoing tokens are preserved safely
                            $preRep = Get-RealBoxSaveReport $exBox $exBoxDir $false
                            $preAppUid = if ($preRep -and $preRep.AppUid -match '^[1-9]\d+$') { [string]$preRep.AppUid } else { "" }
                            if (-not $preAppUid) {
                                $oldSdkId = (Get-BoxSdkIds $exBox).AppId
                                foreach ($oldAc in @(
                                    (Join-Path $exBoxDir "Profile\.limpc\$oldSdkId\prod\acif.dat"),
                                    (Join-Path $exBoxDir "save\limpc\$oldSdkId\prod\acif.dat")
                                )) {
                                    if ([System.IO.File]::Exists($oldAc)) {
                                        try {
                                            $decOld = ConvertFrom-LimpcAcifBytes ([System.IO.File]::ReadAllBytes($oldAc))
                                            if ($decOld -match '"app_uid"\s*:\s*([1-9]\d+)') {
                                                $preAppUid = $matches[1]
                                                break
                                            }
                                        } catch {}
                                    }
                                }
                            }
                            if ($preAppUid) {
                                [void](Backup-BoxSdkSession $exBox $preAppUid)
                            }
                            $en.GameVersion = $explicitVer
                            $verChanged = $true
                        }
                    } elseif (-not $en.GameVersion) {
                        $en.GameVersion = $curVer
                    }

                    $en.LoginStatus = "PENDING"
                    $en.LoginStatusReason = ""
                    $metaNow[$exBox] = $en
                    Save-AccountMeta $metaNow -DeferMetaSave
                    if ($script:LimpcTokenCache) {
                        foreach ($tk in @($script:LimpcTokenCache.Keys)) {
                            if ($tk -eq $exBox -or $tk.StartsWith("$exBox|", [System.StringComparison]::OrdinalIgnoreCase)) {
                                [void]$script:LimpcTokenCache.Remove($tk)
                            }
                        }
                    }

                    if ($verChanged) {
                        foreach ($staleSdkFile in @("LoginData", "playAppUid")) {
                            $spStale = Join-Path $exBoxDir ("save\" + $staleSdkFile)
                            if ([System.IO.File]::Exists($spStale)) {
                                [System.IO.File]::Delete($spStale)
                            }
                        }
                        [void](Repair-AccountJunctions $exBoxDir $en.GameVersion)
                        Update-AccountLauncherBat $exBox $en

                        $newSdkId = (Get-BoxSdkIds $exBox).AppId
                        $hasNewTok = Test-BoxHasSavedLimpcToken $exBox $item.Username
                        if ($oldPass -eq $item.Password -and (-not $hasNewTok)) {
                            $sessRootDir = Join-Path $exBoxDir "save\sdk_sessions"
                            if ([System.IO.Directory]::Exists($sessRootDir)) {
                                $expNormUpd = $item.Username.Trim().ToLowerInvariant()
                                $sessCands = @(Get-ChildItem -LiteralPath $sessRootDir -Directory -ErrorAction SilentlyContinue | Sort-Object LastWriteTimeUtc -Descending)
                                foreach ($sc in $sessCands) {
                                    $scAcif = Join-Path $sc.FullName "acif.dat"
                                    if (-not [System.IO.File]::Exists($scAcif)) { continue }
                                    $scTagFile = Join-Path $sc.FullName "sdk_app_id.txt"
                                    $scTagOk = $true
                                    if ([System.IO.File]::Exists($scTagFile)) {
                                        try {
                                            $tv = ([System.IO.File]::ReadAllText($scTagFile, [System.Text.Encoding]::ASCII)).Trim()
                                            if ($tv -and ($tv -ne $newSdkId)) { $scTagOk = $false }
                                        } catch {}
                                    } elseif ($newSdkId -eq "6626468") {
                                        $scTagOk = $false
                                    }
                                    if (-not $scTagOk) { continue }
                                    try {
                                        $decCand = ConvertFrom-LimpcAcifBytes ([System.IO.File]::ReadAllBytes($scAcif))
                                        if ($decCand -and (Test-AcifJsonMatchesUsername $decCand $expNormUpd "")) {
                                            if (Restore-BoxSdkSession $exBox $sc.Name) {
                                                break
                                            }
                                        }
                                    } catch {}
                                }
                            }
                        }

                        if ($oldPass -ne $item.Password) {
                            $en.BoundUsername = ""
                            $en.LoginStatus = "PENDING"
                            $metaNow[$exBox] = $en
                            Save-AccountMeta $metaNow -DeferMetaSave
                            Ensure-BoxEulaAgreedCache $exBox $true
                        } else {
                            Ensure-BoxEulaAgreedCache $exBox
                            if ($script:LimpcTokenCache) {
                                foreach ($tk in @($script:LimpcTokenCache.Keys)) {
                                    if ($tk -eq $exBox -or $tk.StartsWith("$exBox|", [System.StringComparison]::OrdinalIgnoreCase)) {
                                        [void]$script:LimpcTokenCache.Remove($tk)
                                    }
                                }
                            }
                            if (Test-BoxHasSavedLimpcToken $exBox $item.Username) {
                                $en.BoundUsername = $item.Username
                                $en.LoginStatus = "LOGGED_IN"
                            } else {
                                $en.BoundUsername = ""
                                $en.LoginStatus = "PENDING"
                            }
                            $metaNow[$exBox] = $en
                            Save-AccountMeta $metaNow -DeferMetaSave
                        }
                        Ensure-SandboxieBox $exBox $exBoxDir $true
                    } else {
                        $hasValidTok = Test-BoxHasSavedLimpcToken $exBox $item.Username
                        if ((-not $hasValidTok) -or ($oldPass -ne $item.Password)) {
                            [void](Clear-BoxStaleOrMismatchedSession $exBox)
                            $en.BoundUsername = ""
                            $en.LoginStatus = "PENDING"
                            $metaNow[$exBox] = $en
                            Save-AccountMeta $metaNow -DeferMetaSave
                        }
                        if ($pxChanged) {
                            Update-AccountLauncherBat $exBox $en
                            Ensure-SandboxieBox $exBox $exBoxDir $true
                        }
                    }
                    [void]$updatedBoxes.Add($exBox)
                } else {
                    [void]$skippedExisting.Add(@{
                        LineNumber  = $item.LineNumber
                        Username    = $item.Username
                        ExistingBox = $exBox
                    })
                }
                if ($OnProgress) { try { & $OnProgress $processedCount $totalItems $exBox } catch {} }
                if (($processedCount % $effCheckpoint) -eq 0) { Flush-DeferredAccountMeta }
                continue
            }

            $boxName = "Acc_$nextNum"
            $nextNum++
            $effLabel = if ($item.Note) {
                $item.Note
            } elseif ($DefaultLabel -and $DefaultLabel.Trim()) {
                $DefaultLabel.Trim()
            } else {
                Get-MaskedUsernameDisplay $item.Username
            }
            $effKd = if ($item.TargetKingdom) {
                $item.TargetKingdom
            } elseif ($TargetKingdom -ne "__DEFAULT__") {
                $TargetKingdom
            } else {
                "__DEFAULT__"
            }

            if ($item.Proxy) {
                $createdName = New-AccountBoxWithCredentials `
                    -username $item.Username `
                    -password $item.Password `
                    -label $effLabel `
                    -onboardingMode "EXISTING" `
                    -starterCivId $StarterCivId `
                    -targetKingdom $effKd `
                    -targetZone $TargetZone `
                    -batchDeferSync $true `
                    -explicitProxy $item.Proxy `
                    -autoAssignProxy $false `
                    -boxNameOverride $boxName `
                    -gameVersion $createVer
            } elseif ($AutoAssignProxy) {
                $createdName = New-AccountBoxWithCredentials `
                    -username $item.Username `
                    -password $item.Password `
                    -label $effLabel `
                    -onboardingMode "EXISTING" `
                    -starterCivId $StarterCivId `
                    -targetKingdom $effKd `
                    -targetZone $TargetZone `
                    -batchDeferSync $true `
                    -explicitProxy "__AUTO__" `
                    -autoAssignProxy $true `
                    -extraUsedProxies ($extraUsedProxies.ToArray()) `
                    -roundRobinFallback $useRoundRobin `
                    -boxNameOverride $boxName `
                    -gameVersion $createVer
            } else {
                $createdName = New-AccountBoxWithCredentials `
                    -username $item.Username `
                    -password $item.Password `
                    -label $effLabel `
                    -onboardingMode "EXISTING" `
                    -starterCivId $StarterCivId `
                    -targetKingdom $effKd `
                    -targetZone $TargetZone `
                    -batchDeferSync $true `
                    -explicitProxy "" `
                    -autoAssignProxy $false `
                    -boxNameOverride $boxName `
                    -gameVersion $createVer
            }

            if ($createdName) {
                $metaAfter = Get-AccountMeta
                if ($metaAfter.ContainsKey($createdName) -and $metaAfter[$createdName].Proxy) {
                    [void]$extraUsedProxies.Add([string]$metaAfter[$createdName].Proxy)
                    $assignedProxies++
                }
                $existingByUser[$nk] = $createdName
                [void]$createdBoxes.Add($createdName)
            }
            if ($OnProgress) { try { & $OnProgress $processedCount $totalItems $createdName } catch {} }
            if (($processedCount % $effCheckpoint) -eq 0) { Flush-DeferredAccountMeta }
        }
    }
    finally {
        $allTouched = @($createdBoxes.ToArray()) + @($updatedBoxes.ToArray())
        Exit-AccountMetaBatchDefer $false
        $metaFinal = Get-AccountMeta
        Save-AccountMeta $metaFinal
        if ($allTouched.Count -gt 0) {
            Complete-BatchAccountBoxSync $allTouched
        }
        if ($script:BulkBatchFastJunctionsDepth -gt 0) { $script:BulkBatchFastJunctionsDepth-- }
    }

    if (Get-Command Write-AppLog -ErrorAction SilentlyContinue) {
        Write-AppLog "BULK_IMPORT" ((U "\u0110\u00e3 nh\u1eadp danh s\u00e1ch TK: T\u1ea1o m\u1edbi ") + $createdBoxes.Count + (U ", C\u1eadp nh\u1eadt ") + $updatedBoxes.Count + (U ", B\u1ecf qua ") + $skippedExisting.Count + (U ", L\u1ed7i ") + $parsed.InvalidLines.Count + ".")
    }

    return @{
        CreatedBoxes     = @($createdBoxes.ToArray())
        UpdatedBoxes     = @($updatedBoxes.ToArray())
        SkippedExisting  = @($skippedExisting.ToArray())
        DuplicateInBatch = @($parsed.DuplicateInBatch.ToArray())
        InvalidLines     = @($parsed.InvalidLines.ToArray())
        AssignedProxies  = $assignedProxies
        Cancelled        = $wasCancelled
    }
}

function New-GuestBatchAccounts {
    param(
        [int]$Count = 1,
        [string]$BaseLabel = "Acc",
        [int]$StarterCivId = 0,
        [string]$TargetKingdom = "__DEFAULT__",
        [int]$TargetZone = -1,
        [bool]$AutoAssignProxy = $true,
        [string]$ProxyAssignMode = "ROUND_ROBIN",
        [string]$GameVersion = "",
        [scriptblock]$OnProgress = $null,
        [object]$CancellationToken = $null,
        [object]$CancelRequested = $null,
        [int]$CheckpointInterval = 25
    )

    if ($Count -lt 1) {
        return @{ CreatedBoxes = @(); AssignedProxies = 0; Cancelled = $false }
    }
    $explicitVer = if ($GameVersion -and $GameVersion.Trim()) { Normalize-RoKGameVersion $GameVersion } else { "" }
    $createVer = if ($explicitVer) {
        $explicitVer
    } elseif ($script:CreateAccountConfig -and $script:CreateAccountConfig.GameVersion) {
        Normalize-RoKGameVersion ([string]$script:CreateAccountConfig.GameVersion)
    } else {
        "intl"
    }

    [void](Get-RoKBatchGameRootInfo -GameVersion $createVer)

    $maxNum = 0
    if ($AccountsRoot -and [System.IO.Directory]::Exists($AccountsRoot)) {
        foreach ($dPath in @([System.IO.Directory]::GetDirectories($AccountsRoot))) {
            $dLeaf = [System.IO.Path]::GetFileName($dPath)
            if ($dLeaf -match '(\d+)$') {
                $nVal = [int]$matches[1]
                if ($nVal -gt $maxNum) { $maxNum = $nVal }
            }
        }
    }
    $nextNum = $maxNum + 1
    $createdBoxes     = New-Object System.Collections.Generic.List[string]
    $extraUsedProxies = New-Object System.Collections.Generic.List[string]
    $assignedProxies  = 0
    $useRoundRobin    = ($ProxyAssignMode -eq "ROUND_ROBIN")
    $wasCancelled     = $false
    $effCheckpoint    = if ($CheckpointInterval -gt 0) { $CheckpointInterval } else { 25 }
    $cleanLabelBase   = if ($BaseLabel -and $BaseLabel.Trim()) { $BaseLabel.Trim() } else { "Acc" }

    $script:BulkBatchFastJunctionsDepth++
    Enter-AccountMetaBatchDefer
    try {
        for ($i = 1; $i -le $Count; $i++) {
            $isCancelledFlag = $false
            if ($null -ne $CancelRequested) {
                if ($CancelRequested -is [System.Management.Automation.PSReference]) { $isCancelledFlag = [bool]$CancelRequested.Value }
                elseif ($CancelRequested -is [System.Threading.CancellationToken] -or $CancelRequested -is [System.Threading.CancellationTokenSource]) { $isCancelledFlag = $CancelRequested.IsCancellationRequested }
                elseif ($CancelRequested -is [hashtable] -and $CancelRequested.ContainsKey("Value")) { $isCancelledFlag = [bool]$CancelRequested["Value"] }
                else { $isCancelledFlag = [bool]$CancelRequested }
            }
            if ($isCancelledFlag -or ($null -ne $CancellationToken -and $CancellationToken.IsCancellationRequested)) {
                $wasCancelled = $true
                break
            }
            $boxName = "Acc_$nextNum"
            $nextNum++
            $effLabel = "$cleanLabelBase $nextNum"
            if ($AutoAssignProxy) {
                $createdName = New-AccountBoxWithCredentials `
                    -username "" `
                    -password "" `
                    -label $effLabel `
                    -onboardingMode "GUEST" `
                    -starterCivId $StarterCivId `
                    -targetKingdom $TargetKingdom `
                    -targetZone $TargetZone `
                    -batchDeferSync $true `
                    -explicitProxy "__AUTO__" `
                    -autoAssignProxy $true `
                    -extraUsedProxies ($extraUsedProxies.ToArray()) `
                    -roundRobinFallback $useRoundRobin `
                    -boxNameOverride $boxName `
                    -gameVersion $createVer
            } else {
                $createdName = New-AccountBoxWithCredentials `
                    -username "" `
                    -password "" `
                    -label $effLabel `
                    -onboardingMode "GUEST" `
                    -starterCivId $StarterCivId `
                    -targetKingdom $TargetKingdom `
                    -targetZone $TargetZone `
                    -batchDeferSync $true `
                    -explicitProxy "" `
                    -autoAssignProxy $false `
                    -boxNameOverride $boxName `
                    -gameVersion $createVer
            }
            if ($createdName) {
                $metaAfter = Get-AccountMeta
                if ($metaAfter.ContainsKey($createdName) -and $metaAfter[$createdName].Proxy) {
                    [void]$extraUsedProxies.Add([string]$metaAfter[$createdName].Proxy)
                    $assignedProxies++
                }
                [void]$createdBoxes.Add($createdName)
            }
            if ($OnProgress) { try { & $OnProgress $i $Count $createdName } catch {} }
            if (($i % $effCheckpoint) -eq 0) { Flush-DeferredAccountMeta }
        }
    } finally {
        Exit-AccountMetaBatchDefer $false
        $arrCreated = @($createdBoxes.ToArray())
        if ($arrCreated.Count -gt 0) {
            $metaFinal = Get-AccountMeta
            Save-AccountMeta $metaFinal
            Complete-BatchAccountBoxSync $arrCreated
        }
        if ($script:BulkBatchFastJunctionsDepth -gt 0) { $script:BulkBatchFastJunctionsDepth-- }
    }

    return @{
        CreatedBoxes    = @($createdBoxes.ToArray())
        AssignedProxies = $assignedProxies
        Cancelled       = $wasCancelled
    }
}

$script:BulkProgressTimerTick = {
    foreach ($bk in @($script:BulkAsyncStates.Keys)) {
        $st = $script:BulkAsyncStates[$bk]
        if ($null -eq $st -or $st.Completed) { continue }
        $q = $st.ProgressQueue
        if ($null -ne $q) {
            $pair = $null
            $drainedAny = $false
            while ($q.TryDequeue([ref]$pair)) {
                $drainedAny = $true
                if ($pair -and $pair.Length -ge 3 -and $st.OnProgress) {
                    try { & $st.OnProgress ([int]$pair[0]) ([int]$pair[1]) ([string]$pair[2]) } catch {}
                }
            }
            if ($drainedAny -and $st.ChunkAckEvent) {
                try { [void]$st.ChunkAckEvent.Set() } catch {}
            }
        }
    }
}

$script:BulkOnCompleteCb = {
    param($payload)
    $cbKey = if ($payload -and ($payload -is [hashtable]) -and $payload.ContainsKey("CallbackId")) { [string]$payload.CallbackId } else { "" }
    $st = if ($cbKey -and $script:BulkAsyncStates.ContainsKey($cbKey)) { $script:BulkAsyncStates[$cbKey] } else { $null }
    if ($cbKey -and $script:BulkAsyncStates.ContainsKey($cbKey)) { [void]$script:BulkAsyncStates.Remove($cbKey) }
    if ($st -and $st.TaskKey -and $script:BulkAsyncActiveIdByKey.ContainsKey($st.TaskKey)) {
        if ([string]$script:BulkAsyncActiveIdByKey[$st.TaskKey] -eq $cbKey) {
            [void]$script:BulkAsyncActiveIdByKey.Remove($st.TaskKey)
        }
    }
    if ($null -eq $st) { return }
    $st.Completed = $true

    if ($st.ProgTimer) {
        try { $st.ProgTimer.Stop(); $st.ProgTimer.Dispose() } catch {}
    }
    if ($script:BulkSharedProgTimer -and $script:BulkAsyncStates.Count -eq 0) {
        try { $script:BulkSharedProgTimer.Stop() } catch {}
    }
    if ($st.ProgressQueue -and $st.OnProgress) {
        $remPair = $null
        while ($st.ProgressQueue.TryDequeue([ref]$remPair)) {
            if ($remPair -and $remPair.Length -ge 3) {
                try { & $st.OnProgress ([int]$remPair[0]) ([int]$remPair[1]) ([string]$remPair[2]) } catch {}
            }
        }
    }

    if ($payload -and $payload.UpdatedMetaMap) {
        [System.Threading.Monitor]::Enter($script:AccountMetaSyncLock)
        try {
            $syncMeta = [hashtable]::Synchronized(@{})
            foreach ($mk in @($payload.UpdatedMetaMap.Keys)) {
                $syncMeta[$mk] = $payload.UpdatedMetaMap[$mk]
            }
            $script:AccountMetaCache = $syncMeta
            $script:AccountMetaCacheFile = $MetaFile
            $script:AccountMetaDiskTicks = if ($MetaFile -and [System.IO.File]::Exists($MetaFile)) { try { [System.IO.File]::GetLastWriteTimeUtc($MetaFile).Ticks } catch { 0L } } else { 0L }
            $script:AccountMetaDirtyPending = $false
            $script:AccountMetaJsonLast = ""
        } finally {
            [System.Threading.Monitor]::Exit($script:AccountMetaSyncLock)
        }
    }

    if ($payload -and $payload.HasAnyProxy) {
        if (Test-Path function:Export-BoxesProxifierProfile) {
            try { [void](Export-BoxesProxifierProfile (Join-Path $ConfigRoot "RoK_PerBox_Proxies.ppx")) } catch {}
        }
        if (Test-Path function:Export-BoxesProxiFyreConfig) {
            try { [void](Export-BoxesProxiFyreConfig (Join-Path $ConfigRoot "app-config.json")) } catch {}
        }
    }

    $createdArr = if ($payload -and $payload.CreatedBoxes) { @($payload.CreatedBoxes) } else { @() }
    $updatedArr = if ($payload -and $payload.UpdatedBoxes) { @($payload.UpdatedBoxes) } else { @() }
    $cancelledFlag = [bool]($payload -and $payload.Cancelled)
    $effAssigned = if ($payload -and ($payload -is [hashtable]) -and $payload.ContainsKey("AssignedProxies")) { [int]$payload.AssignedProxies } else { 0 }
    $effSkipped = if ($payload -and ($payload -is [hashtable]) -and $payload.ContainsKey("SkippedExisting")) { @($payload.SkippedExisting) } else { @() }
    $effDup = if ($payload -and ($payload -is [hashtable]) -and $payload.ContainsKey("DuplicateInBatch")) { @($payload.DuplicateInBatch) } else { @() }
    $effInv = if ($payload -and ($payload -is [hashtable]) -and $payload.ContainsKey("InvalidLines")) { @($payload.InvalidLines) } else { @() }

    $outRes = if ($st.Kind -eq "GUEST") {
        @{
            CreatedBoxes    = $createdArr
            AssignedProxies = $effAssigned
            Cancelled       = $cancelledFlag
        }
    } else {
        if (Test-Path function:Write-AppLog) {
            try {
                Write-AppLog "BULK_IMPORT" ((U "\u0110\u00e3 nh\u1eadp danh s\u00e1ch TK: T\u1ea1o m\u1edbi ") + $createdArr.Count + (U ", C\u1eadp nh\u1eadt ") + $updatedArr.Count + (U ", B\u1ecf qua ") + $effSkipped.Count + (U ", L\u1ed7i ") + $effInv.Count + ".")
            } catch {}
        }
        @{
            CreatedBoxes     = $createdArr
            UpdatedBoxes     = $updatedArr
            SkippedExisting  = $effSkipped
            DuplicateInBatch = $effDup
            InvalidLines     = $effInv
            AssignedProxies  = $effAssigned
            Cancelled        = $cancelledFlag
        }
    }

    if ($st.OnComplete) { try { & $st.OnComplete $outRes } catch {} }
    if ($st.ChunkAckEvent) { try { $st.ChunkAckEvent.Dispose() } catch {} }
    if ($st.CancelSource) { try { $st.CancelSource.Dispose() } catch {} }
}

if ((-not (Test-Path variable:script:BulkSharedProgTimer)) -or ($null -eq $script:BulkSharedProgTimer)) {
    $script:BulkSharedProgTimer = $null
    if ("System.Windows.Forms.Timer" -as [type]) {
        try {
            $script:BulkSharedProgTimer = New-Object System.Windows.Forms.Timer
            $script:BulkSharedProgTimer.Interval = 20
            $script:BulkSharedProgTimer.Add_Tick($script:BulkProgressTimerTick)
        } catch { $script:BulkSharedProgTimer = $null }
    }
}

function Start-BulkAccountsImportAsync {
    param(
        [string]$RawText,
        [string]$DuplicatePolicy = "SKIP",
        [string]$DefaultLabel = "",
        [bool]$AutoAssignProxy = $true,
        [string]$ProxyAssignMode = "ROUND_ROBIN",
        [int]$StarterCivId = 0,
        [string]$TargetKingdom = "__DEFAULT__",
        [int]$TargetZone = -1,
        [string]$GameVersion = "",
        [scriptblock]$OnProgress = $null,
        [scriptblock]$OnComplete = $null,
        [System.Windows.Forms.Control]$Control = $null,
        [string]$TaskKey = "BulkAccountImport",
        [int]$ChunkSize = 5
    )

    $shouldSync = if (Test-Path function:Test-ZigpShouldRunSync) { Test-ZigpShouldRunSync } else { ($env:ZIGP_TEST_MODE -eq "1") }
    if ($shouldSync -or (-not (Test-Path function:Invoke-ZigpAsyncOrSync))) {
        $resSync = Import-BulkAccountsAndCreateBoxes -RawText $RawText -DuplicatePolicy $DuplicatePolicy -DefaultLabel $DefaultLabel -AutoAssignProxy $AutoAssignProxy -ProxyAssignMode $ProxyAssignMode -StarterCivId $StarterCivId -TargetKingdom $TargetKingdom -TargetZone $TargetZone -GameVersion $GameVersion -OnProgress $OnProgress
        if ($OnComplete) { try { & $OnComplete $resSync } catch {} }
        return $resSync
    }
    if (-not $RawText -or -not $RawText.Trim()) {
        $emptyRes = @{ CreatedBoxes = @(); UpdatedBoxes = @(); SkippedExisting = @(); DuplicateInBatch = @(); InvalidLines = @(); AssignedProxies = 0; Cancelled = $false }
        if ($OnComplete) { try { & $OnComplete $emptyRes } catch {} }
        return $emptyRes
    }
    if ($script:BulkAsyncActiveIdByKey.ContainsKey($TaskKey)) {
        $prevId = [string]$script:BulkAsyncActiveIdByKey[$TaskKey]
        if ($prevId) { [void]$script:BulkAsyncStates.Remove($prevId) }
        [void]$script:BulkAsyncActiveIdByKey.Remove($TaskKey)
    }
    $cmbSelTxt = if ($cmbRunCfg -and $cmbRunCfg.SelectedItem) { [string]$cmbRunCfg.SelectedItem } else { "" }
    $kdSrvMap = $null
    if ($TargetKingdom -ne "__DEFAULT__" -and $TargetKingdom) {
        $ck = ($TargetKingdom -replace '[^0-9]', '').Trim()
        if ($ck -and (Test-Path function:Convert-RoKKingdomCodeToRealServer)) {
            $kdSrvMap = @{ $ck = [string[]]@(([string](Convert-RoKKingdomCodeToRealServer $ck)), ($(if ([int]$ck -lt 1000) { [string]([int]$ck + 1000) } else { $ck }))) }
        }
    }
    $pack = [RoKBulkEngineNative]::CreateRawImportPack([object[]]@(
        $TaskKey, $ChunkSize, ($null -ne $OnProgress), $AccountsRoot, $ConfigRoot, $MetaFile, $script:SandboxieIniPath, ($env:ZIGP_TEST_MODE -eq "1"),
        $RawText, $DuplicatePolicy, $DefaultLabel, $AutoAssignProxy, $ProxyAssignMode, $StarterCivId, $TargetKingdom, $TargetZone, $GameVersion,
        $script:CreateAccountConfig, $script:SysOptConfig, $script:BatchGameRootCache, [string]$GameDir, [string]$GameDirVN, [string]$BaseGameDir, $cmbSelTxt, $kdSrvMap,
        $script:AccountMetaSyncLock, $script:AccountMetaCache, [string]$script:AccountMetaCacheFile, [long]$script:AccountMetaDiskTicks, [bool]$script:AccountMetaDirtyPending,
        [string]$script:CachedSbieIni, [string]$script:CachedSbieStart
    ))
    if ($null -ne $OnProgress) {
        if ($null -eq $script:BulkSharedProgTimer -and ("System.Windows.Forms.Timer" -as [type])) {
            try {
                $script:BulkSharedProgTimer = New-Object System.Windows.Forms.Timer
                $script:BulkSharedProgTimer.Interval = 20
                $script:BulkSharedProgTimer.Add_Tick($script:BulkProgressTimerTick)
            } catch { $script:BulkSharedProgTimer = $null }
        }
        if ($script:BulkSharedProgTimer) { $script:BulkSharedProgTimer.Start() }
    }
    $cbId = [string]$pack[0]
    $script:BulkAsyncActiveIdByKey[$TaskKey] = $cbId
    $script:BulkAsyncStates[$cbId] = @{ Kind = "IMPORT"; TaskKey = $TaskKey; Completed = $false; OnProgress = $OnProgress; OnComplete = $OnComplete; ProgressQueue = $pack[2]; ChunkAckEvent = $pack[3]; CancelSource = $pack[1] }
    [void](Invoke-ZigpAsyncOrSync -Key $TaskKey -BackgroundWork $pack[4] -OnComplete $script:BulkOnCompleteCb -Control $Control -ReplacePending)
    return $pack[1]
}

function Start-GuestBatchAccountsAsync {
    param(
        [int]$Count = 1,
        [string]$BaseLabel = "Acc",
        [int]$StarterCivId = 0,
        [string]$TargetKingdom = "__DEFAULT__",
        [int]$TargetZone = -1,
        [bool]$AutoAssignProxy = $true,
        [string]$ProxyAssignMode = "ROUND_ROBIN",
        [string]$GameVersion = "",
        [scriptblock]$OnProgress = $null,
        [scriptblock]$OnComplete = $null,
        [System.Windows.Forms.Control]$Control = $null,
        [string]$TaskKey = "BulkGuestCreate",
        [int]$ChunkSize = 5
    )

    $shouldSync = if (Test-Path function:Test-ZigpShouldRunSync) { Test-ZigpShouldRunSync } else { ($env:ZIGP_TEST_MODE -eq "1") }
    if ($shouldSync -or ($Count -lt 1) -or (-not (Test-Path function:Invoke-ZigpAsyncOrSync))) {
        $resSync = New-GuestBatchAccounts -Count $Count -BaseLabel $BaseLabel -StarterCivId $StarterCivId -TargetKingdom $TargetKingdom -TargetZone $TargetZone -AutoAssignProxy $AutoAssignProxy -ProxyAssignMode $ProxyAssignMode -GameVersion $GameVersion -OnProgress $OnProgress
        if ($OnComplete) { try { & $OnComplete $resSync } catch {} }
        return $resSync
    }
    if ($script:BulkAsyncActiveIdByKey.ContainsKey($TaskKey)) {
        $prevId = [string]$script:BulkAsyncActiveIdByKey[$TaskKey]
        if ($prevId) { [void]$script:BulkAsyncStates.Remove($prevId) }
        [void]$script:BulkAsyncActiveIdByKey.Remove($TaskKey)
    }
    $cmbSelTxtG = if ($cmbRunCfg -and $cmbRunCfg.SelectedItem) { [string]$cmbRunCfg.SelectedItem } else { "" }
    $kdSrvMapG = $null
    if ($TargetKingdom -ne "__DEFAULT__" -and $TargetKingdom) {
        $ckG = ($TargetKingdom -replace '[^0-9]', '').Trim()
        if ($ckG -and (Test-Path function:Convert-RoKKingdomCodeToRealServer)) {
            $kdSrvMapG = @{ $ckG = [string[]]@(([string](Convert-RoKKingdomCodeToRealServer $ckG)), ($(if ([int]$ckG -lt 1000) { [string]([int]$ckG + 1000) } else { $ckG }))) }
        }
    }
    $pack = [RoKBulkEngineNative]::CreateGuestBatchPack([object[]]@(
        $TaskKey, $ChunkSize, ($null -ne $OnProgress), $AccountsRoot, $ConfigRoot, $MetaFile, $script:SandboxieIniPath, ($env:ZIGP_TEST_MODE -eq "1"),
        $Count, $BaseLabel, "", $AutoAssignProxy, $ProxyAssignMode, $StarterCivId, $TargetKingdom, $TargetZone, $GameVersion,
        $script:CreateAccountConfig, $script:SysOptConfig, $script:BatchGameRootCache, [string]$GameDir, [string]$GameDirVN, [string]$BaseGameDir, $cmbSelTxtG, $kdSrvMapG,
        $script:AccountMetaSyncLock, $script:AccountMetaCache, [string]$script:AccountMetaCacheFile, [long]$script:AccountMetaDiskTicks, [bool]$script:AccountMetaDirtyPending,
        [string]$script:CachedSbieIni, [string]$script:CachedSbieStart
    ))
    if ($null -ne $OnProgress) {
        if ($null -eq $script:BulkSharedProgTimer -and ("System.Windows.Forms.Timer" -as [type])) {
            try {
                $script:BulkSharedProgTimer = New-Object System.Windows.Forms.Timer
                $script:BulkSharedProgTimer.Interval = 20
                $script:BulkSharedProgTimer.Add_Tick($script:BulkProgressTimerTick)
            } catch { $script:BulkSharedProgTimer = $null }
        }
        if ($script:BulkSharedProgTimer) { $script:BulkSharedProgTimer.Start() }
    }
    $cbId = [string]$pack[0]
    $script:BulkAsyncActiveIdByKey[$TaskKey] = $cbId
    $script:BulkAsyncStates[$cbId] = @{ Kind = "GUEST"; TaskKey = $TaskKey; Completed = $false; OnProgress = $OnProgress; OnComplete = $OnComplete; ProgressQueue = $pack[2]; ChunkAckEvent = $pack[3]; CancelSource = $pack[1] }
    [void](Invoke-ZigpAsyncOrSync -Key $TaskKey -BackgroundWork $pack[4] -OnComplete $script:BulkOnCompleteCb -Control $Control -ReplacePending)
    return $pack[1]
}
