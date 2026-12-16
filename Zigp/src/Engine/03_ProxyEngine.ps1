# ==============================================================================
# ENGINE 03: PER-BOX SOCKS5/HTTP PROXY, PROXIFIER & PROXIFYRE NDIS ENGINE
# ==============================================================================
if (-not ("RoKSocksBridge" -as [type])) {
    $bridgeCs = @"
using System;
using System.Collections;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Net;
using System.Net.Sockets;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Security;
using System.Security.Cryptography;
using System.Security.Principal;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;

public static class RoKSocksBridge
{
    private class BridgeInstance
    {
        public int LocalPort;
        public string UpHost;
        public int UpPort;
        public string UpUser;
        public string UpPass;
        public TcpListener Listener;
        public volatile bool Running;
    }

    private static readonly ConcurrentDictionary<int, BridgeInstance> _bridges = new ConcurrentDictionary<int, BridgeInstance>();

    public static int EnsureBridge(int localPort, string upHost, int upPort, string upUser, string upPass)
    {
        try { ThreadPool.SetMinThreads(256, 256); ServicePointManager.DefaultConnectionLimit = 512; } catch { }
        BridgeInstance existing;
        if (_bridges.TryGetValue(localPort, out existing))
        {
            if (existing.Running && existing.UpHost == upHost && existing.UpPort == upPort && existing.UpUser == upUser && existing.UpPass == upPass)
            {
                return localPort;
            }
            try { existing.Running = false; existing.Listener.Stop(); } catch { }
        }

        try
        {
            TcpListener listener = new TcpListener(IPAddress.Loopback, localPort);
            listener.Start();
            BridgeInstance inst = new BridgeInstance
            {
                LocalPort = localPort,
                UpHost = upHost,
                UpPort = upPort,
                UpUser = upUser ?? "",
                UpPass = upPass ?? "",
                Listener = listener,
                Running = true
            };
            _bridges[localPort] = inst;
            Thread t = new Thread(() => AcceptLoop(inst));
            t.IsBackground = true;
            t.Start();
            return localPort;
        }
        catch
        {
            return 0;
        }
    }

    private static void AcceptLoop(BridgeInstance inst)
    {
        while (inst.Running)
        {
            try
            {
                TcpClient client = inst.Listener.AcceptTcpClient();
                ThreadPool.QueueUserWorkItem(_ => HandleClient(client, inst));
            }
            catch
            {
                if (!inst.Running) break;
                Thread.Sleep(50);
            }
        }
    }

    private static int ReadExact(NetworkStream s, byte[] buf, int offset, int count)
    {
        int total = 0;
        while (total < count)
        {
            int r = s.Read(buf, offset + total, count - total);
            if (r <= 0) return total;
            total += r;
        }
        return total;
    }

    private static void HandleClient(TcpClient client, BridgeInstance inst)
    {
        TcpClient upstream = null;
        try
        {
            client.NoDelay = true;
            client.ReceiveTimeout = 15000;
            client.SendTimeout = 15000;
            NetworkStream cs = client.GetStream();

            byte[] hdr = new byte[2];
            if (ReadExact(cs, hdr, 0, 2) < 2 || hdr[0] != 0x05) return;
            int nMethods = hdr[1];
            byte[] methods = new byte[nMethods];
            if (ReadExact(cs, methods, 0, nMethods) < nMethods) return;
            cs.Write(new byte[] { 0x05, 0x00 }, 0, 2);

            byte[] req = new byte[4];
            if (ReadExact(cs, req, 0, 4) < 4 || req[0] != 0x05 || req[1] != 0x01) return;

            string targetHost = "";
            int atyp = req[3];
            if (atyp == 0x01)
            {
                byte[] ip4 = new byte[4];
                if (ReadExact(cs, ip4, 0, 4) < 4) return;
                targetHost = new IPAddress(ip4).ToString();
            }
            else if (atyp == 0x03)
            {
                int dLen = cs.ReadByte();
                if (dLen <= 0) return;
                byte[] dom = new byte[dLen];
                if (ReadExact(cs, dom, 0, dLen) < dLen) return;
                targetHost = Encoding.ASCII.GetString(dom);
            }
            else if (atyp == 0x04)
            {
                byte[] ip6 = new byte[16];
                if (ReadExact(cs, ip6, 0, 16) < 16) return;
                targetHost = "[" + new IPAddress(ip6).ToString() + "]";
            }
            else return;

            byte[] pBuf = new byte[2];
            if (ReadExact(cs, pBuf, 0, 2) < 2) return;
            int targetPort = (pBuf[0] << 8) | pBuf[1];

            // Direct bypass for loopback (e.g. local CEF SDK WebSocket 127.0.0.1) so localhost IPC never hits remote HTTP proxy
            if (targetHost == "127.0.0.1" || targetHost == "localhost" || targetHost.StartsWith("127."))
            {
                upstream = new TcpClient();
                upstream.NoDelay = true;
                upstream.Connect("127.0.0.1", targetPort);
                NetworkStream ls = upstream.GetStream();
                cs.Write(new byte[] { 0x05, 0x00, 0x00, 0x01, 0, 0, 0, 0, 0, 0 }, 0, 10);
                client.ReceiveTimeout = 0;
                client.SendTimeout = 0;
                ManualResetEvent lDone = new ManualResetEvent(false);
                Thread lt = new Thread((ThreadStart)delegate
                {
                    try { Pump(cs, ls); } catch { }
                    try { upstream.Close(); } catch { }
                    lDone.Set();
                }, 262144);
                lt.IsBackground = true;
                lt.Start();
                try { Pump(ls, cs); } catch { }
                try { client.Close(); } catch { }
                lDone.WaitOne(1000);
                return;
            }

            Exception lastConnEx = null;
            for (int attempt = 0; attempt < 2; attempt++)
            {
                try
                {
                    upstream = new TcpClient();
                    upstream.NoDelay = true;
                    upstream.ReceiveTimeout = 12000;
                    upstream.SendTimeout = 12000;
                    upstream.Connect(inst.UpHost, inst.UpPort);
                    lastConnEx = null;
                    break;
                }
                catch (Exception ex)
                {
                    lastConnEx = ex;
                    try { if (upstream != null) upstream.Close(); } catch { }
                    upstream = null;
                    if (attempt == 0) Thread.Sleep(120);
                }
            }
            if (lastConnEx != null || upstream == null)
            {
                cs.Write(new byte[] { 0x05, 0x04, 0x00, 0x01, 0, 0, 0, 0, 0, 0 }, 0, 10);
                return;
            }
            NetworkStream us = upstream.GetStream();

            StringBuilder sb = new StringBuilder();
            sb.AppendFormat("CONNECT {0}:{1} HTTP/1.1\r\n", targetHost, targetPort);
            sb.AppendFormat("Host: {0}:{1}\r\n", targetHost, targetPort);
            if (!string.IsNullOrEmpty(inst.UpUser))
            {
                string rawAuth = inst.UpUser + ":" + inst.UpPass;
                string b64 = Convert.ToBase64String(Encoding.UTF8.GetBytes(rawAuth));
                sb.AppendFormat("Proxy-Authorization: Basic {0}\r\n", b64);
            }
            sb.Append("Proxy-Connection: Keep-Alive\r\n\r\n");
            byte[] connBytes = Encoding.ASCII.GetBytes(sb.ToString());
            us.Write(connBytes, 0, connBytes.Length);

            StringBuilder respHdr = new StringBuilder();
            int matched = 0;
            while (respHdr.Length < 8192)
            {
                int b = us.ReadByte();
                if (b < 0) break;
                char c = (char)b;
                respHdr.Append(c);
                if ((matched == 0 || matched == 2) && c == '\r') matched++;
                else if ((matched == 1 || matched == 3) && c == '\n') matched++;
                else matched = 0;
                if (matched == 4) break;
            }

            string statusLine = respHdr.ToString();
            if (!statusLine.StartsWith("HTTP/1.1 200") && !statusLine.StartsWith("HTTP/1.0 200"))
            {
                cs.Write(new byte[] { 0x05, 0x05, 0x00, 0x01, 0, 0, 0, 0, 0, 0 }, 0, 10);
                return;
            }

            cs.Write(new byte[] { 0x05, 0x00, 0x00, 0x01, 0, 0, 0, 0, 0, 0 }, 0, 10);
            client.ReceiveTimeout = 0;
            client.SendTimeout = 0;
            upstream.ReceiveTimeout = 0;
            upstream.SendTimeout = 0;

            ManualResetEvent done = new ManualResetEvent(false);
            Thread pumpThread = new Thread((ThreadStart)delegate
            {
                try { Pump(cs, us); } catch { }
                try { upstream.Close(); } catch { }
                done.Set();
            }, 262144);
            pumpThread.IsBackground = true;
            pumpThread.Start();
            try { Pump(us, cs); } catch { }
            try { client.Close(); } catch { }
            done.WaitOne(2000);
        }
        catch { }
        finally
        {
            try { if (upstream != null) upstream.Close(); } catch { }
            try { client.Close(); } catch { }
        }
    }

    private static void Pump(Stream src, Stream dst)
    {
        byte[] buf = new byte[16384];
        int r;
        while ((r = src.Read(buf, 0, buf.Length)) > 0)
        {
            dst.Write(buf, 0, r);
        }
    }

    public static void LoadConfigFile(string cfgPath)
    {
        if (string.IsNullOrEmpty(cfgPath) || !File.Exists(cfgPath)) return;
        try
        {
            string[] lines = File.ReadAllLines(cfgPath, Encoding.UTF8);
            foreach (string raw in lines)
            {
                string ln = (raw ?? "").Trim();
                if (ln.Length == 0 || ln.StartsWith("#")) continue;
                string[] p = ln.Split('|');
                if (p.Length >= 3)
                {
                    int lPort, uPort;
                    if (int.TryParse(p[0], out lPort) && int.TryParse(p[2], out uPort))
                    {
                        string uHost = p[1].Trim();
                        string uUser = p.Length >= 4 ? p[3] : "";
                        string uPass = p.Length >= 5 ? p[4] : "";
                        EnsureBridge(lPort, uHost, uPort, uUser, uPass);
                    }
                }
            }
        }
        catch { }
    }

    public static void Main(string[] args)
    {
        try { ThreadPool.SetMinThreads(256, 256); ServicePointManager.DefaultConnectionLimit = 512; } catch { }
        string cfgPath = (args != null && args.Length > 0) ? args[0] : Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "http_bridges.txt");
        string normDir = "";
        try { normDir = Path.GetFullPath(Path.GetDirectoryName(Path.GetFullPath(cfgPath)) ?? AppDomain.CurrentDomain.BaseDirectory).TrimEnd('\\', '/').ToLowerInvariant(); }
        catch { normDir = (AppDomain.CurrentDomain.BaseDirectory ?? "").TrimEnd('\\', '/').ToLowerInvariant(); }
        string sha8 = "default";
        try
        {
            using (var sha = System.Security.Cryptography.SHA256.Create())
            {
                byte[] h = sha.ComputeHash(Encoding.UTF8.GetBytes(normDir));
                StringBuilder hs = new StringBuilder(8);
                for (int i = 0; i < 4; i++) hs.Append(h[i].ToString("x2"));
                sha8 = hs.ToString();
            }
        }
        catch { }
        string mtxName = "Local\\Zigp_RoKSocksBridgeDaemon_" + sha8;
        bool createdNew = false;
        using (Mutex mtx = new Mutex(true, mtxName, out createdNew))
        {
            if (!createdNew) return;
            DateTime lastWrite = DateTime.MinValue;
            while (true)
            {
                try
                {
                    if (File.Exists(cfgPath))
                    {
                        DateTime curWrite = File.GetLastWriteTimeUtc(cfgPath);
                        if (curWrite != lastWrite)
                        {
                            lastWrite = curWrite;
                            LoadConfigFile(cfgPath);
                        }
                    }
                }
                catch { }
                Thread.Sleep(1500);
            }
        }
    }

    // Fast in-process SOCKS5 + HTTP CONNECT handshake & upstream tunnel probe to rocdir.lilithgame.com:443
    // Returns "OK|socks5", "OK|http", or "ERR|<reason>" in ~200-2200ms without spawning curl.exe.
    public static string ProbeUpstreamProxy(string host, int port, string user, string pass, string explicitScheme, int timeoutMs)
    {
        if (string.IsNullOrEmpty(host) || port <= 0 || port > 65535) return "ERR|InvalidEndpoint";
        int tmo = timeoutMs > 300 ? timeoutMs : 2200;
        string targetDom = "rocdir.lilithgame.com";
        int targetPort = 443;

        string[] order;
        if (string.Equals(explicitScheme, "http", StringComparison.OrdinalIgnoreCase))
            order = new string[] { "http" };
        else if (string.Equals(explicitScheme, "socks5", StringComparison.OrdinalIgnoreCase))
            order = new string[] { "socks5" };
        else
            order = new string[] { "socks5", "http" };

        string lastErr = "Timeout";
        for (int i = 0; i < order.Length; i++)
        {
            string sc = order[i];
            if (sc == "socks5")
            {
                string r5 = TryProbeSocks5(host, port, user ?? "", pass ?? "", targetDom, targetPort, tmo);
                if (r5 == "OK") return "OK|socks5";
                if (r5 == "TCP_TIMEOUT" || r5 == "SOCKS5_EOF" || r5 == "SOCKS5_CONN_EOF")
                {
                    Thread.Sleep(180);
                    string r5b = TryProbeSocks5(host, port, user ?? "", pass ?? "", targetDom, targetPort, tmo);
                    if (r5b == "OK") return "OK|socks5";
                    r5 = r5b;
                }
                if (r5.StartsWith("TCP_")) return "ERR|" + r5;
                lastErr = r5;
            }
            else
            {
                string rh = TryProbeHttpConnect(host, port, user ?? "", pass ?? "", targetDom, targetPort, tmo);
                if (rh == "OK") return "OK|http";
                lastErr = rh;
            }
        }
        return "ERR|" + lastErr;
    }

    public static string[] ProbeManyParallel(string[] hosts, int[] ports, string[] users, string[] passes, string[] schemes, int timeoutMs)
    {
        if (hosts == null || hosts.Length == 0) return new string[0];
        int count = hosts.Length;
        string[] results = new string[count];
        System.Threading.Tasks.ParallelOptions opts = new System.Threading.Tasks.ParallelOptions();
        opts.MaxDegreeOfParallelism = 16;
        System.Threading.Tasks.Parallel.For(0, count, opts, delegate(int idx)
        {
            try
            {
                string h = hosts[idx] ?? "";
                int p = (ports != null && idx < ports.Length) ? ports[idx] : 0;
                string u = (users != null && idx < users.Length) ? (users[idx] ?? "") : "";
                string pw = (passes != null && idx < passes.Length) ? (passes[idx] ?? "") : "";
                string sc = (schemes != null && idx < schemes.Length) ? (schemes[idx] ?? "") : "";
                results[idx] = ProbeUpstreamProxy(h, p, u, pw, sc, timeoutMs);
            }
            catch (Exception ex)
            {
                results[idx] = "ERR|" + ex.GetType().Name;
            }
        });
        return results;
    }

    private static string TryProbeSocks5(string host, int port, string user, string pass, string targetDom, int targetPort, int timeoutMs)
    {
        TcpClient tcp = null;
        try
        {
            tcp = new TcpClient();
            tcp.NoDelay = true;
            IAsyncResult ar = tcp.BeginConnect(host, port, null, null);
            if (!ar.AsyncWaitHandle.WaitOne(timeoutMs, false) || !tcp.Connected)
                return "TCP_TIMEOUT";
            try { tcp.EndConnect(ar); } catch (Exception ex) { return "TCP_ERR:" + ex.GetType().Name; }
            tcp.ReceiveTimeout = timeoutMs;
            tcp.SendTimeout = timeoutMs;
            NetworkStream ns = tcp.GetStream();

            bool hasAuth = !string.IsNullOrEmpty(user);
            byte[] greet = hasAuth ? new byte[] { 0x05, 0x02, 0x00, 0x02 } : new byte[] { 0x05, 0x01, 0x00 };
            ns.Write(greet, 0, greet.Length);

            byte[] gResp = new byte[2];
            if (ReadExact(ns, gResp, 0, 2) < 2) return "SOCKS5_EOF";
            if (gResp[0] != 0x05) return "NOT_SOCKS5";
            if (gResp[1] == 0xFF) return "SOCKS5_AUTH_UNSUPPORTED";
            if (gResp[1] == 0x02)
            {
                byte[] uBytes = Encoding.UTF8.GetBytes(user);
                byte[] pBytes = Encoding.UTF8.GetBytes(pass ?? "");
                if (uBytes.Length > 255 || pBytes.Length > 255) return "SOCKS5_AUTH_LEN";
                byte[] authPkt = new byte[3 + uBytes.Length + pBytes.Length];
                authPkt[0] = 0x01;
                authPkt[1] = (byte)uBytes.Length;
                Buffer.BlockCopy(uBytes, 0, authPkt, 2, uBytes.Length);
                authPkt[2 + uBytes.Length] = (byte)pBytes.Length;
                Buffer.BlockCopy(pBytes, 0, authPkt, 3 + uBytes.Length, pBytes.Length);
                ns.Write(authPkt, 0, authPkt.Length);

                byte[] aResp = new byte[2];
                if (ReadExact(ns, aResp, 0, 2) < 2 || aResp[1] != 0x00)
                    return "SOCKS5_AUTH_REJECTED";
            }
            else if (gResp[1] != 0x00)
            {
                return "SOCKS5_METHOD_" + gResp[1];
            }

            byte[] domBytes = Encoding.ASCII.GetBytes(targetDom);
            byte[] cReq = new byte[7 + domBytes.Length];
            cReq[0] = 0x05;
            cReq[1] = 0x01; // CONNECT
            cReq[2] = 0x00;
            cReq[3] = 0x03; // DOMAINNAME
            cReq[4] = (byte)domBytes.Length;
            Buffer.BlockCopy(domBytes, 0, cReq, 5, domBytes.Length);
            cReq[5 + domBytes.Length] = (byte)((targetPort >> 8) & 0xFF);
            cReq[6 + domBytes.Length] = (byte)(targetPort & 0xFF);
            ns.Write(cReq, 0, cReq.Length);

            byte[] cResp = new byte[4];
            if (ReadExact(ns, cResp, 0, 4) < 4) return "SOCKS5_CONN_EOF";
            if (cResp[0] != 0x05 || cResp[1] != 0x00)
                return "SOCKS5_CONN_FAIL_" + cResp[1];
            return "OK";
        }
        catch (Exception ex)
        {
            return "SOCKS5_EX:" + ex.GetType().Name;
        }
        finally
        {
            try { if (tcp != null) tcp.Close(); } catch { }
        }
    }

    private static string TryProbeHttpConnect(string host, int port, string user, string pass, string targetDom, int targetPort, int timeoutMs)
    {
        TcpClient tcp = null;
        try
        {
            tcp = new TcpClient();
            tcp.NoDelay = true;
            IAsyncResult ar = tcp.BeginConnect(host, port, null, null);
            if (!ar.AsyncWaitHandle.WaitOne(timeoutMs, false) || !tcp.Connected)
                return "HTTP_TCP_TIMEOUT";
            try { tcp.EndConnect(ar); } catch (Exception ex) { return "HTTP_TCP_ERR:" + ex.GetType().Name; }
            tcp.ReceiveTimeout = timeoutMs;
            tcp.SendTimeout = timeoutMs;
            NetworkStream ns = tcp.GetStream();

            StringBuilder sb = new StringBuilder();
            sb.AppendFormat("CONNECT {0}:{1} HTTP/1.1\r\nHost: {0}:{1}\r\n", targetDom, targetPort);
            if (!string.IsNullOrEmpty(user))
            {
                string b64 = Convert.ToBase64String(Encoding.UTF8.GetBytes(user + ":" + (pass ?? "")));
                sb.AppendFormat("Proxy-Authorization: Basic {0}\r\n", b64);
            }
            sb.Append("Proxy-Connection: close\r\n\r\n");
            byte[] reqBytes = Encoding.ASCII.GetBytes(sb.ToString());
            ns.Write(reqBytes, 0, reqBytes.Length);

            byte[] rBuf = new byte[128];
            int n = ns.Read(rBuf, 0, rBuf.Length);
            if (n <= 0) return "HTTP_EOF";
            string firstLine = Encoding.ASCII.GetString(rBuf, 0, n);
            if (firstLine.StartsWith("HTTP/1.1 200") || firstLine.StartsWith("HTTP/1.0 200"))
                return "OK";
            int nl = firstLine.IndexOf('\r');
            if (nl > 0) firstLine = firstLine.Substring(0, nl);
            return "HTTP_REJECT:" + firstLine.Trim();
        }
        catch (Exception ex)
        {
            return "HTTP_EX:" + ex.GetType().Name;
        }
        finally
        {
            try { if (tcp != null) tcp.Close(); } catch { }
        }
    }

    public static bool WaitForLocalPortsReady(int[] ports, int timeoutMs)
    {
        if (ports == null || ports.Length == 0) return true;
        Stopwatch sw = Stopwatch.StartNew();
        using (ManualResetEventSlim waiter = new ManualResetEventSlim(false))
        {
            while (sw.ElapsedMilliseconds < timeoutMs)
            {
                bool allReady = true;
                for (int i = 0; i < ports.Length; i++)
                {
                    int p = ports[i];
                    if (p <= 0) continue;
                    TcpClient tc = null;
                    try
                    {
                        tc = new TcpClient();
                        IAsyncResult iar = tc.BeginConnect("127.0.0.1", p, null, null);
                        if (iar.AsyncWaitHandle.WaitOne(60, false) && tc.Connected)
                        {
                            tc.EndConnect(iar);
                        }
                        else
                        {
                            allReady = false;
                        }
                    }
                    catch
                    {
                        allReady = false;
                    }
                    finally
                    {
                        if (tc != null) { try { tc.Close(); } catch { } }
                    }
                    if (!allReady) break;
                }
                if (allReady) return true;
                waiter.Wait(60);
            }
        }
        return false;
    }

    private static readonly Regex _ipv4Rx = new Regex(@"^\d{1,3}(?:\.\d{1,3}){3}$", RegexOptions.Compiled);

    private static string QuoteCmdArg(string val)
    {
        if (val == null) return "\"\"";
        return "\"" + val.Replace("\"", "\\\"") + "\"";
    }

    private static int RunCurlProcess(string curlExe, string arguments, int timeoutMs, CancellationToken token, out string stdOut)
    {
        stdOut = "";
        Process proc = null;
        try
        {
            ProcessStartInfo psi = new ProcessStartInfo();
            psi.FileName = string.IsNullOrEmpty(curlExe) ? "curl.exe" : curlExe;
            psi.Arguments = arguments;
            psi.UseShellExecute = false;
            psi.CreateNoWindow = true;
            psi.RedirectStandardOutput = true;
            psi.RedirectStandardError = true;

            StringBuilder outSb = new StringBuilder();
            proc = new Process();
            proc.StartInfo = psi;
            proc.OutputDataReceived += delegate(object s, DataReceivedEventArgs e)
            {
                if (e.Data != null) outSb.AppendLine(e.Data);
            };
            proc.ErrorDataReceived += delegate(object s, DataReceivedEventArgs e) { };
            if (!proc.Start()) return 99;
            proc.BeginOutputReadLine();
            proc.BeginErrorReadLine();

            int waited = 0;
            while (!proc.WaitForExit(100))
            {
                waited += 100;
                if (token.IsCancellationRequested || waited >= timeoutMs)
                {
                    try { proc.Kill(); } catch { }
                    return token.IsCancellationRequested ? 99 : 28;
                }
            }
            try { proc.WaitForExit(); } catch { }
            stdOut = outSb.ToString().Trim();
            return proc.ExitCode;
        }
        catch
        {
            return 99;
        }
        finally
        {
            if (proc != null) { try { proc.Dispose(); } catch { } }
        }
    }

    public static Hashtable[] CheckExitIpsParallel(
        string curlExe,
        string[] accNames,
        string[] modes,
        string[] bindIps,
        string[] displayShorts,
        string[] hpKeys,
        string[] tryUrl1,
        string[] trySc1,
        string[] tryUrl2,
        string[] trySc2,
        string msgInvalid,
        string msgFailPrefix,
        string msgOrigNet,
        BlockingCollection<int[]> progressQueue,
        SynchronizationContext syncCtx,
        SendOrPostCallback syncCallback,
        CancellationToken token)
    {
        int n = accNames != null ? accNames.Length : 0;
        Hashtable[] results = new Hashtable[n];
        if (n == 0)
        {
            if (progressQueue != null) { try { progressQueue.CompleteAdding(); } catch { } }
            return results;
        }

        try { ThreadPool.SetMinThreads(64, 64); } catch { }
        int maxConc = Math.Min(10, Math.Max(2, n));
        int doneCnt = 0;

        using (SemaphoreSlim sem = new SemaphoreSlim(maxConc, maxConc))
        {
            Task[] tasks = new Task[n];
            for (int i = 0; i < n; i++)
            {
                int idx = i;
                tasks[i] = Task.Run(delegate()
                {
                    bool entered = false;
                    try
                    {
                        sem.Wait(token);
                        entered = true;

                        string accName = accNames[idx] ?? "";
                        string mode = (modes != null && idx < modes.Length && modes[idx] != null) ? modes[idx] : "INVALID";
                        string bindIp = (bindIps != null && idx < bindIps.Length && bindIps[idx] != null) ? bindIps[idx] : "";
                        string dispShort = (displayShorts != null && idx < displayShorts.Length && displayShorts[idx] != null) ? displayShorts[idx] : "";
                        string hpKey = (hpKeys != null && idx < hpKeys.Length && hpKeys[idx] != null) ? hpKeys[idx] : "";

                        if (mode == "INVALID")
                        {
                            Hashtable htInv = new Hashtable(StringComparer.OrdinalIgnoreCase);
                            htInv["AccName"] = accName;
                            htInv["Ok"] = false;
                            htInv["Mode"] = "INVALID";
                            htInv["ExitIp"] = "";
                            htInv["LatencyMs"] = 0;
                            htInv["DetectedSc"] = "";
                            htInv["HpKey"] = "";
                            htInv["Message"] = msgInvalid;
                            results[idx] = htInv;
                            return;
                        }

                        Stopwatch sw = Stopwatch.StartNew();
                        if (mode == "PROXY")
                        {
                            int lastCode = 28;
                            string[] uCands = new string[] {
                                (tryUrl1 != null && idx < tryUrl1.Length) ? tryUrl1[idx] : "",
                                (tryUrl2 != null && idx < tryUrl2.Length) ? tryUrl2[idx] : ""
                            };
                            string[] sCands = new string[] {
                                (trySc1 != null && idx < trySc1.Length) ? trySc1[idx] : "",
                                (trySc2 != null && idx < trySc2.Length) ? trySc2[idx] : ""
                            };

                            for (int c = 0; c < 2; c++)
                            {
                                string cUrl = uCands[c];
                                string cSc = sCands[c];
                                if (string.IsNullOrEmpty(cUrl) || token.IsCancellationRequested) continue;
                                string cArgs = "-s --connect-timeout 4 --max-time 6 -x " + QuoteCmdArg(cUrl) + " \"https://api.ipify.org\"";
                                string outIp;
                                lastCode = RunCurlProcess(curlExe, cArgs, 7500, token, out outIp);
                                if (lastCode == 0 && !string.IsNullOrEmpty(outIp) && _ipv4Rx.IsMatch(outIp))
                                {
                                    sw.Stop();
                                    string modeTag = cSc + "://" + hpKey;
                                    Hashtable htOk = new Hashtable(StringComparer.OrdinalIgnoreCase);
                                    htOk["AccName"] = accName;
                                    htOk["Ok"] = true;
                                    htOk["Mode"] = "PROXY";
                                    htOk["ExitIp"] = outIp;
                                    htOk["LatencyMs"] = (int)sw.ElapsedMilliseconds;
                                    htOk["DetectedSc"] = cSc;
                                    htOk["HpKey"] = hpKey;
                                    htOk["Message"] = "OK -> IP: " + outIp + " (" + ((int)sw.ElapsedMilliseconds) + " ms | " + modeTag + ")";
                                    results[idx] = htOk;
                                    return;
                                }
                            }
                            sw.Stop();
                            Hashtable htFail = new Hashtable(StringComparer.OrdinalIgnoreCase);
                            htFail["AccName"] = accName;
                            htFail["Ok"] = false;
                            htFail["Mode"] = "PROXY";
                            htFail["ExitIp"] = "";
                            htFail["LatencyMs"] = (int)sw.ElapsedMilliseconds;
                            htFail["DetectedSc"] = "";
                            htFail["HpKey"] = hpKey;
                            htFail["Message"] = msgFailPrefix + lastCode + ").";
                            results[idx] = htFail;
                            return;
                        }

                        string nArgs = "-s --max-time 7 ";
                        if (mode == "BIND" && !string.IsNullOrEmpty(bindIp))
                        {
                            nArgs += "--interface " + QuoteCmdArg(bindIp) + " ";
                        }
                        nArgs += "\"https://api.ipify.org\"";
                        string nOut;
                        int nCode = RunCurlProcess(curlExe, nArgs, 8500, token, out nOut);
                        sw.Stop();
                        if (nCode == 0 && !string.IsNullOrEmpty(nOut) && _ipv4Rx.IsMatch(nOut))
                        {
                            string mTag = (mode == "NONE") ? msgOrigNet : dispShort;
                            Hashtable htOkN = new Hashtable(StringComparer.OrdinalIgnoreCase);
                            htOkN["AccName"] = accName;
                            htOkN["Ok"] = true;
                            htOkN["Mode"] = mode;
                            htOkN["ExitIp"] = nOut;
                            htOkN["LatencyMs"] = (int)sw.ElapsedMilliseconds;
                            htOkN["DetectedSc"] = "";
                            htOkN["HpKey"] = "";
                            htOkN["Message"] = "OK -> IP: " + nOut + " (" + ((int)sw.ElapsedMilliseconds) + " ms | " + mTag + ")";
                            results[idx] = htOkN;
                            return;
                        }
                        Hashtable htFailN = new Hashtable(StringComparer.OrdinalIgnoreCase);
                        htFailN["AccName"] = accName;
                        htFailN["Ok"] = false;
                        htFailN["Mode"] = mode;
                        htFailN["ExitIp"] = "";
                        htFailN["LatencyMs"] = (int)sw.ElapsedMilliseconds;
                        htFailN["DetectedSc"] = "";
                        htFailN["HpKey"] = "";
                        htFailN["Message"] = msgFailPrefix + nCode + ").";
                        results[idx] = htFailN;
                    }
                    catch (Exception ex)
                    {
                        Hashtable htErr = new Hashtable(StringComparer.OrdinalIgnoreCase);
                        htErr["AccName"] = (accNames != null && idx < accNames.Length) ? (accNames[idx] ?? "") : "";
                        htErr["Ok"] = false;
                        htErr["Mode"] = (modes != null && idx < modes.Length && modes[idx] != null) ? modes[idx] : "INVALID";
                        htErr["ExitIp"] = "";
                        htErr["LatencyMs"] = 0;
                        htErr["DetectedSc"] = "";
                        htErr["HpKey"] = "";
                        htErr["Message"] = ex.Message;
                        results[idx] = htErr;
                    }
                    finally
                    {
                        if (entered) { try { sem.Release(); } catch { } }
                        int curDone = Interlocked.Increment(ref doneCnt);
                        if (progressQueue != null)
                        {
                            try { progressQueue.Add(new int[] { curDone, n }); } catch { }
                        }
                        if (syncCtx != null && syncCallback != null)
                        {
                            try { syncCtx.Post(syncCallback, new int[] { curDone, n }); } catch { }
                        }
                    }
                });
            }
            try { Task.WaitAll(tasks); } catch { }
        }
        if (progressQueue != null)
        {
            try { progressQueue.CompleteAdding(); } catch { }
        }
        return results;
    }

    public static Func<CancellationToken, object> CreateCheckExitIpsWork(
        string curlExe,
        string[] accNames,
        string[] modes,
        string[] bindIps,
        string[] displayShorts,
        string[] hpKeys,
        string[] tryUrl1,
        string[] trySc1,
        string[] tryUrl2,
        string[] trySc2,
        string msgInvalid,
        string msgFailPrefix,
        string msgOrigNet,
        SynchronizationContext syncCtx,
        SendOrPostCallback syncCallback)
    {
        return delegate(CancellationToken token)
        {
            return (object)CheckExitIpsParallel(
                curlExe, accNames, modes, bindIps, displayShorts, hpKeys,
                tryUrl1, trySc1, tryUrl2, trySc2,
                msgInvalid, msgFailPrefix, msgOrigNet,
                null, syncCtx, syncCallback, token);
        };
    }

    public static Func<CancellationToken, object> CreateCheckExitIpsWork(
        string curlExe,
        string[] accNames,
        string[] modes,
        string[] bindIps,
        string[] displayShorts,
        string[] hpKeys,
        string[] tryUrl1,
        string[] trySc1,
        string[] tryUrl2,
        string[] trySc2,
        string msgInvalid,
        string msgFailPrefix,
        string msgOrigNet,
        SynchronizationContext syncCtx,
        SendOrPostCallback syncCallback,
        string callbackId)
    {
        return CreateCheckExitIpsWork(
            curlExe, accNames, modes, bindIps, displayShorts, hpKeys,
            tryUrl1, trySc1, tryUrl2, trySc2,
            msgInvalid, msgFailPrefix, msgOrigNet,
            syncCtx, syncCallback, null, callbackId);
    }

    public static Func<CancellationToken, object> CreateCheckExitIpsWork(
        string curlExe,
        string[] accNames,
        string[] modes,
        string[] bindIps,
        string[] displayShorts,
        string[] hpKeys,
        string[] tryUrl1,
        string[] trySc1,
        string[] tryUrl2,
        string[] trySc2,
        string msgInvalid,
        string msgFailPrefix,
        string msgOrigNet,
        SynchronizationContext syncCtx,
        SendOrPostCallback syncCallback,
        ConcurrentQueue<int[]> uiProgQueue,
        string callbackId)
    {
        SendOrPostCallback wrappedProg = null;
        if (syncCtx != null && syncCallback != null && !string.IsNullOrEmpty(callbackId))
        {
            wrappedProg = delegate(object state)
            {
                int[] arr = state as int[];
                if (arr != null && arr.Length >= 2)
                {
                    syncCallback(new object[] { callbackId, arr[0], arr[1] });
                }
            };
        }
        else
        {
            wrappedProg = syncCallback;
        }
        return delegate(CancellationToken token)
        {
            Hashtable[] res = null;
            if (uiProgQueue != null)
            {
                using (BlockingCollection<int[]> bc = new BlockingCollection<int[]>())
                {
                    Task forwarder = Task.Run(delegate()
                    {
                        try
                        {
                            foreach (int[] p in bc.GetConsumingEnumerable())
                            {
                                uiProgQueue.Enqueue(p);
                            }
                        }
                        catch { }
                    });
                    res = CheckExitIpsParallel(
                        curlExe, accNames, modes, bindIps, displayShorts, hpKeys,
                        tryUrl1, trySc1, tryUrl2, trySc2,
                        msgInvalid, msgFailPrefix, msgOrigNet,
                        bc, null, null, token);
                    try { forwarder.Wait(1000); } catch { }
                }
            }
            else
            {
                res = CheckExitIpsParallel(
                    curlExe, accNames, modes, bindIps, displayShorts, hpKeys,
                    tryUrl1, trySc1, tryUrl2, trySc2,
                    msgInvalid, msgFailPrefix, msgOrigNet,
                    null, syncCtx, wrappedProg, token);
            }
            Hashtable wrap = new Hashtable(StringComparer.OrdinalIgnoreCase);
            wrap["CallbackId"] = callbackId ?? "";
            wrap["Results"] = res;
            return (object)wrap;
        };
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct SERVICE_STATUS
    {
        public uint dwServiceType;
        public uint dwCurrentState;
        public uint dwControlsAccepted;
        public uint dwWin32ExitCode;
        public uint dwServiceSpecificExitCode;
        public uint dwCheckPoint;
        public uint dwWaitHint;
    }

    [DllImport("advapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern IntPtr OpenSCManagerW(string lpMachineName, string lpDatabaseName, uint dwDesiredAccess);

    [DllImport("advapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern IntPtr OpenServiceW(IntPtr hSCManager, string lpServiceName, uint dwDesiredAccess);

    [DllImport("advapi32.dll", SetLastError = true)]
    private static extern bool QueryServiceStatus(IntPtr hService, out SERVICE_STATUS lpServiceStatus);

    [DllImport("advapi32.dll", SetLastError = true)]
    private static extern bool CloseServiceHandle(IntPtr hSCObject);

    private static void QueryServiceStateCSharp(string svcName, out bool installed, out bool running)
    {
        installed = false;
        running = false;
        IntPtr scm = IntPtr.Zero;
        IntPtr svc = IntPtr.Zero;
        try
        {
            scm = OpenSCManagerW(null, null, 0x0001);
            if (scm == IntPtr.Zero) return;
            svc = OpenServiceW(scm, svcName, 0x0004);
            if (svc == IntPtr.Zero) return;
            installed = true;
            SERVICE_STATUS st;
            if (QueryServiceStatus(svc, out st))
            {
                running = (st.dwCurrentState == 4);
            }
        }
        catch { }
        finally
        {
            if (svc != IntPtr.Zero) { try { CloseServiceHandle(svc); } catch { } }
            if (scm != IntPtr.Zero) { try { CloseServiceHandle(scm); } catch { } }
        }
    }

    private static bool IsCurrentProcessAdminCSharp()
    {
        try
        {
            using (WindowsIdentity id = WindowsIdentity.GetCurrent())
            {
                WindowsPrincipal pr = new WindowsPrincipal(id);
                return pr.IsInRole(WindowsBuiltInRole.Administrator);
            }
        }
        catch { return false; }
    }

    private static object GetComProp(object target, string propName)
    {
        return target.GetType().InvokeMember(propName, BindingFlags.GetProperty, null, target, null);
    }

    private static void InspectFirewallCSharp(string pfExePath, HashSet<string> preVerified, bool isTestMode, bool enableInTest, out bool fwAllowed, out bool explicitBlocked)
    {
        fwAllowed = false;
        explicitBlocked = false;
        if (string.IsNullOrEmpty(pfExePath) || !File.Exists(pfExePath)) return;
        string normPath = pfExePath;
        try { normPath = Path.GetFullPath(pfExePath); } catch { }
        if (isTestMode && !enableInTest)
        {
            fwAllowed = true;
            explicitBlocked = false;
            return;
        }
        bool cachedAllow = (preVerified != null && preVerified.Contains(normPath));
        try
        {
            Type fwType = Type.GetTypeFromProgID("HNetCfg.FwPolicy2");
            if (fwType == null) { fwAllowed = cachedAllow; return; }
            object fw = Activator.CreateInstance(fwType);
            int activeProfiles = Convert.ToInt32(GetComProp(fw, "CurrentProfileTypes"));
            if (activeProfiles <= 0 || activeProfiles == 2147483647) activeProfiles = 6;
            int reqMask = activeProfiles & 7;
            if (reqMask <= 0) reqMask = 6;
            int[] pts = new int[] { 1, 2, 4 };
            for (int i = 0; i < pts.Length; i++)
            {
                if ((reqMask & pts[i]) != 0)
                {
                    try
                    {
                        bool blkAll = Convert.ToBoolean(fwType.InvokeMember("BlockAllInboundTraffic", BindingFlags.GetProperty, null, fw, new object[] { pts[i] }));
                        if (blkAll)
                        {
                            explicitBlocked = true;
                            fwAllowed = false;
                            return;
                        }
                    }
                    catch { }
                }
            }
            IEnumerable rules = GetComProp(fw, "Rules") as IEnumerable;
            int coveredTcpProfiles = 0;
            if (rules != null)
            {
                foreach (object r in rules)
                {
                    if (r == null) continue;
                    try
                    {
                        if (!Convert.ToBoolean(GetComProp(r, "Enabled"))) continue;
                        object appObj = GetComProp(r, "ApplicationName");
                        string app = appObj != null ? appObj.ToString() : "";
                        if (string.IsNullOrEmpty(app)) continue;
                        string appExp = Environment.ExpandEnvironmentVariables(app);
                        if (!string.Equals(appExp, normPath, StringComparison.OrdinalIgnoreCase)) continue;
                        int dir = Convert.ToInt32(GetComProp(r, "Direction"));
                        if (dir == 1)
                        {
                            int act = Convert.ToInt32(GetComProp(r, "Action"));
                            if (act == 0)
                            {
                                explicitBlocked = true;
                                fwAllowed = false;
                                return;
                            }
                            if (act == 1 && !cachedAllow)
                            {
                                int proto = Convert.ToInt32(GetComProp(r, "Protocol"));
                                if (proto == 6 || proto == 256)
                                {
                                    int prof = Convert.ToInt32(GetComProp(r, "Profiles"));
                                    if (prof == 2147483647) coveredTcpProfiles |= 7;
                                    else coveredTcpProfiles |= (prof & 7);
                                }
                            }
                        }
                    }
                    catch { }
                }
            }
            fwAllowed = cachedAllow || ((coveredTcpProfiles & reqMask) == reqMask);
        }
        catch
        {
            fwAllowed = cachedAllow;
        }
    }

    private static void RunNetshHidden(string args)
    {
        try
        {
            ProcessStartInfo psi = new ProcessStartInfo();
            psi.FileName = "netsh.exe";
            psi.Arguments = args;
            psi.UseShellExecute = false;
            psi.CreateNoWindow = true;
            using (Process p = Process.Start(psi))
            {
                if (p != null) p.WaitForExit(3500);
            }
        }
        catch { }
    }

    private static void ApplyFirewallRulesSilentCSharp(string normPf, string brExe)
    {
        RunNetshHidden("advfirewall firewall delete rule name=all program=\"" + normPf + "\"");
        RunNetshHidden("advfirewall firewall delete rule name=\"Zigp ProxiFyre Engine (TCP-In)\"");
        RunNetshHidden("advfirewall firewall delete rule name=\"Zigp ProxiFyre Engine (UDP-In)\"");
        RunNetshHidden("advfirewall firewall add rule name=\"Zigp ProxiFyre Engine (TCP-In)\" dir=in action=allow program=\"" + normPf + "\" protocol=TCP profile=any enable=yes");
        RunNetshHidden("advfirewall firewall add rule name=\"Zigp ProxiFyre Engine (UDP-In)\" dir=in action=allow program=\"" + normPf + "\" protocol=UDP profile=any enable=yes");
        RunNetshHidden("advfirewall firewall add rule name=\"Zigp ProxiFyre Engine (Out)\" dir=out action=allow program=\"" + normPf + "\" protocol=any profile=any enable=yes");
        if (!string.IsNullOrEmpty(brExe) && File.Exists(brExe))
        {
            RunNetshHidden("advfirewall firewall delete rule name=all program=\"" + brExe + "\"");
            RunNetshHidden("advfirewall firewall add rule name=\"Zigp RoKSocksBridge (TCP-In)\" dir=in action=allow program=\"" + brExe + "\" protocol=TCP profile=any enable=yes");
        }
        try
        {
            Process[] ps = Process.GetProcessesByName("ProxiFyre");
            for (int i = 0; i < ps.Length; i++)
            {
                try { ps[i].Kill(); ps[i].WaitForExit(300); } catch { }
                finally { try { ps[i].Dispose(); } catch { } }
            }
        }
        catch { }
    }

    private static string ComputeFileSha256Hex(string path)
    {
        using (SHA256 sha = SHA256.Create())
        using (FileStream fs = File.Open(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
        {
            byte[] h = sha.ComputeHash(fs);
            StringBuilder sb = new StringBuilder(64);
            for (int i = 0; i < h.Length; i++) sb.Append(h[i].ToString("X2"));
            return sb.ToString();
        }
    }

    private sealed class ProxyJsonMiniParser
    {
        private readonly string _s;
        private int _i;
        public ProxyJsonMiniParser(string s) { _s = s ?? ""; _i = 0; }
        private void SkipWs() { while (_i < _s.Length && char.IsWhiteSpace(_s[_i])) _i++; }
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
            return _s.Substring(start, _i - start);
        }
        private Hashtable ParseObject()
        {
            Hashtable ht = new Hashtable(StringComparer.OrdinalIgnoreCase);
            _i++; SkipWs();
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
            _i++; SkipWs();
            if (_i < _s.Length && _s[_i] == ']') { _i++; return arr; }
            while (_i < _s.Length)
            {
                SkipWs();
                if (_i >= _s.Length) break;
                if (_s[_i] == ']') { _i++; break; }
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

    private sealed class ParsedPxSpec
    {
        public bool IsProxy;
        public string Mode;
        public string BindIp;
        public string DisplayShort;
        public string CurlProxyUrl;
        public string AltCurlUrl;
        public string Scheme;
        public bool ExplicitScheme;
        public string Host;
        public int Port;
        public string User;
        public string Pass;
        public string HpKey;
    }

    private static bool IsValidIpv4CSharp(string ip)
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

    private static ParsedPxSpec ParseProxySpecCSharp(string rawProxy, Dictionary<string, string> schemeCache)
    {
        ParsedPxSpec sp = new ParsedPxSpec();
        string s = rawProxy != null ? rawProxy.Trim() : "";
        if (string.IsNullOrEmpty(s) || s == "--" || s.Equals("Local", StringComparison.OrdinalIgnoreCase) || s.Equals("Direct", StringComparison.OrdinalIgnoreCase) || s.Equals("Off", StringComparison.OrdinalIgnoreCase) || s.Equals("None", StringComparison.OrdinalIgnoreCase))
        {
            sp.Mode = "NONE";
            sp.DisplayShort = "";
            return sp;
        }
        Match mb = Regex.Match(s, @"^(?i)bind\s*:\s*(\d+(?:\.\d+){3})$");
        if (mb.Success)
        {
            string bip = mb.Groups[1].Value;
            if (!IsValidIpv4CSharp(bip))
            {
                sp.Mode = "INVALID";
                sp.DisplayShort = s;
                return sp;
            }
            sp.Mode = "BIND";
            sp.BindIp = bip;
            sp.DisplayShort = "bind:" + bip;
            return sp;
        }

        string scheme = "socks5";
        bool explicitScheme = false;
        string body = s;
        Match ms = Regex.Match(s, @"^(?i)(socks5h?|https?|socks)\s*://\s*(.+)$");
        if (ms.Success)
        {
            string scRaw = ms.Groups[1].Value.ToLowerInvariant();
            scheme = scRaw.StartsWith("http") ? "http" : "socks5";
            explicitScheme = true;
            body = ms.Groups[2].Value.Trim();
        }
        string hostPart = "";
        int portNum = 0;
        string userPart = "";
        string passPart = "";
        Match ma = Regex.Match(body, @"^([^@]+)@([^:@\s]+):(\d{1,5})$");
        if (ma.Success)
        {
            string auth = ma.Groups[1].Value;
            hostPart = ma.Groups[2].Value;
            int.TryParse(ma.Groups[3].Value, out portNum);
            int idx = auth.IndexOf(':');
            if (idx >= 0) { userPart = auth.Substring(0, idx); passPart = auth.Substring(idx + 1); }
            else userPart = auth;
        }
        else
        {
            string[] parts = body.Split(':');
            int pn;
            if (parts.Length >= 2 && Regex.IsMatch(parts[1], @"^\d{1,5}$") && int.TryParse(parts[1], out pn))
            {
                hostPart = parts[0].Trim();
                portNum = pn;
                if (parts.Length >= 3) userPart = parts[2];
                if (parts.Length >= 4) passPart = string.Join(":", parts, 3, parts.Length - 3);
            }
        }
        if (string.IsNullOrEmpty(hostPart) || Regex.IsMatch(hostPart, @"\s") || portNum < 1 || portNum > 65535)
        {
            sp.Mode = "INVALID";
            sp.DisplayShort = s;
            return sp;
        }
        if (Regex.IsMatch(hostPart, @"^\d+(?:\.\d+){3}$") && !IsValidIpv4CSharp(hostPart))
        {
            sp.Mode = "INVALID";
            sp.DisplayShort = s;
            return sp;
        }

        string hpKey = hostPart + ":" + portNum;
        string cachedSc;
        if (!explicitScheme && schemeCache != null && schemeCache.TryGetValue(hpKey, out cachedSc) && (cachedSc == "socks5" || cachedSc == "http"))
        {
            scheme = cachedSc;
        }
        string curlSc = (scheme == "socks5") ? "socks5h" : "http";
        string altSc = (scheme == "socks5") ? "http" : "socks5h";
        string authSeg = "";
        if (!string.IsNullOrEmpty(userPart))
        {
            authSeg = Uri.EscapeDataString(userPart) + ":" + Uri.EscapeDataString(passPart ?? "") + "@";
        }
        sp.IsProxy = true;
        sp.Mode = "PROXY";
        sp.Scheme = scheme;
        sp.ExplicitScheme = explicitScheme;
        sp.Host = hostPart;
        sp.Port = portNum;
        sp.User = userPart ?? "";
        sp.Pass = passPart ?? "";
        sp.HpKey = hpKey;
        sp.CurlProxyUrl = curlSc + "://" + authSeg + hostPart + ":" + portNum;
        sp.AltCurlUrl = altSc + "://" + authSeg + hostPart + ":" + portNum;
        sp.DisplayShort = scheme + "://" + hostPart + ":" + portNum;
        return sp;
    }

    private static void ReadBoxItemFields(object rawItem, out string accName, out string rawProxy)
    {
        accName = "";
        rawProxy = "";
        if (rawItem == null) return;
        object item = rawItem;
        Type rt = item.GetType();
        if (rt.FullName == "System.Management.Automation.PSObject")
        {
            try
            {
                PropertyInfo bp = rt.GetProperty("BaseObject");
                if (bp != null)
                {
                    object bo = bp.GetValue(item, null);
                    if (bo != null && bo.GetType().FullName != "System.Management.Automation.PSCustomObject")
                    {
                        item = bo;
                    }
                    else
                    {
                        // PSCustomObject: read Properties["AccName"].Value and Properties["Proxy"].Value
                        PropertyInfo propsInfo = rt.GetProperty("Properties");
                        object propsObj = propsInfo != null ? propsInfo.GetValue(rawItem, null) : null;
                        if (propsObj != null)
                        {
                            PropertyInfo itemProp = propsObj.GetType().GetProperty("Item", new Type[] { typeof(string) });
                            if (itemProp != null)
                            {
                                object pAcc = itemProp.GetValue(propsObj, new object[] { "AccName" });
                                if (pAcc != null) { object v = pAcc.GetType().GetProperty("Value").GetValue(pAcc, null); if (v != null) accName = v.ToString(); }
                                object pPx = itemProp.GetValue(propsObj, new object[] { "Proxy" });
                                if (pPx != null) { object v = pPx.GetType().GetProperty("Value").GetValue(pPx, null); if (v != null) rawProxy = v.ToString(); }
                            }
                        }
                        return;
                    }
                }
            }
            catch { }
        }
        IDictionary dict = item as IDictionary;
        if (dict != null)
        {
            if (dict.Contains("AccName") && dict["AccName"] != null) accName = dict["AccName"].ToString();
            if (dict.Contains("Proxy") && dict["Proxy"] != null) rawProxy = dict["Proxy"].ToString();
        }
    }

    public static Func<CancellationToken, object> CreateCheckExitIpsFromItemsWork(
        string curlExe,
        object[] boxItems,
        Hashtable schemeCacheHt,
        string msgInvalid,
        string msgFailPrefix,
        string msgOrigNet,
        ConcurrentQueue<int[]> uiProgQueue,
        string callbackId)
    {
        return delegate(CancellationToken token)
        {
            int cnt = boxItems != null ? boxItems.Length : 0;
            Dictionary<string, string> scMap = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
            if (schemeCacheHt != null)
            {
                lock (schemeCacheHt.SyncRoot)
                {
                    foreach (DictionaryEntry de in schemeCacheHt)
                    {
                        if (de.Key != null && de.Value != null) scMap[de.Key.ToString()] = de.Value.ToString();
                    }
                }
            }
            string[] accNames = new string[cnt];
            string[] modes = new string[cnt];
            string[] bindIps = new string[cnt];
            string[] displayShorts = new string[cnt];
            string[] hpKeys = new string[cnt];
            string[] tryUrl1 = new string[cnt];
            string[] trySc1 = new string[cnt];
            string[] tryUrl2 = new string[cnt];
            string[] trySc2 = new string[cnt];
            for (int i = 0; i < cnt; i++)
            {
                string accN, rawPx;
                ReadBoxItemFields(boxItems[i], out accN, out rawPx);
                ParsedPxSpec sp = ParseProxySpecCSharp(rawPx, scMap);
                accNames[i] = accN ?? "";
                modes[i] = sp.Mode ?? "NONE";
                bindIps[i] = sp.BindIp ?? "";
                displayShorts[i] = sp.DisplayShort ?? "";
                if (sp.Mode == "PROXY")
                {
                    hpKeys[i] = sp.HpKey ?? "";
                    if (sp.ExplicitScheme)
                    {
                        tryUrl1[i] = sp.CurlProxyUrl ?? "";
                        trySc1[i] = sp.Scheme ?? "";
                        tryUrl2[i] = ""; trySc2[i] = "";
                    }
                    else
                    {
                        trySc1[i] = "socks5";
                        tryUrl1[i] = (sp.Scheme == "socks5") ? (sp.CurlProxyUrl ?? "") : (sp.AltCurlUrl ?? "");
                        trySc2[i] = "http";
                        tryUrl2[i] = (sp.Scheme == "http") ? (sp.CurlProxyUrl ?? "") : (sp.AltCurlUrl ?? "");
                    }
                }
                else
                {
                    hpKeys[i] = ""; tryUrl1[i] = ""; trySc1[i] = ""; tryUrl2[i] = ""; trySc2[i] = "";
                }
            }
            return CreateCheckExitIpsWork(
                curlExe, accNames, modes, bindIps, displayShorts, hpKeys,
                tryUrl1, trySc1, tryUrl2, trySc2,
                msgInvalid, msgFailPrefix, msgOrigNet,
                null, null, uiProgQueue, callbackId)(token);
        };
    }

    private static string JsonEscCSharp(string s)
    {
        if (string.IsNullOrEmpty(s)) return "";
        StringBuilder sb = new StringBuilder(s.Length + 8);
        for (int i = 0; i < s.Length; i++)
        {
            char c = s[i];
            if (c == '\\') sb.Append("\\\\");
            else if (c == '"') sb.Append("\\\"");
            else if (c == '\r') sb.Append("\\r");
            else if (c == '\n') sb.Append("\\n");
            else if (c == '\t') sb.Append("\\t");
            else if (c < 32) sb.Append("\\u").Append(((int)c).ToString("x4"));
            else sb.Append(c);
        }
        return sb.ToString();
    }

    private static void WriteUtf8NoBomIfChanged(string path, string text)
    {
        try
        {
            string parent = Path.GetDirectoryName(path);
            if (!string.IsNullOrEmpty(parent) && !Directory.Exists(parent)) Directory.CreateDirectory(parent);
            UTF8Encoding enc = new UTF8Encoding(false);
            if (File.Exists(path))
            {
                string old = File.ReadAllText(path, enc);
                if (string.Equals(old, text, StringComparison.Ordinal)) return;
            }
            File.WriteAllText(path, text, enc);
        }
        catch { }
    }

    public sealed class ProxiFyreSyncContext
    {
        public string AccountsRoot;
        public string ConfigRoot;
        public string MetaFile;
        public string EnvUserName;
        public string BridgeCsSource;
        public string[] DisabledBoxes;
        public Hashtable SchemeCache;
        public string[] QuarantinedHostPorts;
        public string[] VerifiedFwPaths;
        public object MetaSyncLock;
        public Hashtable MetaCacheRef;
        public string MetaCacheFile;
        public long MetaDiskTicks;
        public bool MetaDirtyPending;
        public bool SkipLiveProbe;
        public bool IsTestMode;
        public bool EnableProxyLogicInTest;
        public string CurExportSig;
        public string CallbackId;
    }

    private static Dictionary<string, string> LoadBoxProxyMapCSharp(ProxiFyreSyncContext ctx)
    {
        Dictionary<string, string> map = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
        bool loadedFromMem = false;
        if (ctx.MetaCacheRef != null && !string.IsNullOrEmpty(ctx.MetaFile) && string.Equals(ctx.MetaCacheFile, ctx.MetaFile, StringComparison.OrdinalIgnoreCase))
        {
            long diskTicks = 0L;
            try { if (File.Exists(ctx.MetaFile)) diskTicks = File.GetLastWriteTimeUtc(ctx.MetaFile).Ticks; } catch { diskTicks = 0L; }
            if (ctx.MetaDirtyPending || ctx.MetaDiskTicks == diskTicks || diskTicks == 0L)
            {
                object lk = ctx.MetaSyncLock ?? new object();
                Monitor.Enter(lk);
                try
                {
                    foreach (DictionaryEntry de in ctx.MetaCacheRef)
                    {
                        string k = de.Key != null ? de.Key.ToString() : "";
                        Hashtable ht = de.Value as Hashtable;
                        if (!string.IsNullOrEmpty(k) && ht != null && ht["Proxy"] != null)
                        {
                            map[k] = ht["Proxy"].ToString();
                        }
                    }
                    loadedFromMem = true;
                }
                finally { Monitor.Exit(lk); }
            }
        }
        if (!loadedFromMem && !string.IsNullOrEmpty(ctx.MetaFile) && File.Exists(ctx.MetaFile))
        {
            try
            {
                string raw = File.ReadAllText(ctx.MetaFile, new UTF8Encoding(false));
                Hashtable parsed = new ProxyJsonMiniParser(raw).ParseValue() as Hashtable;
                if (parsed != null)
                {
                    foreach (DictionaryEntry de in parsed)
                    {
                        string k = de.Key != null ? de.Key.ToString() : "";
                        Hashtable ht = de.Value as Hashtable;
                        if (!string.IsNullOrEmpty(k) && ht != null && ht["Proxy"] != null)
                        {
                            map[k] = ht["Proxy"].ToString();
                        }
                    }
                }
            }
            catch { }
        }
        return map;
    }

    private static void ExecuteProxiFyreSyncCore(
        Hashtable res,
        string exePath,
        string toolsDir,
        string defaultJsonPath,
        string localCfgPath,
        bool isDaemonOrSvcRunning,
        bool isSvcOnlyRunning,
        bool ndisRunning,
        bool exeAvailable,
        bool cfgFilesSynced,
        bool explicitFwBlocked,
        bool skipLiveProbe,
        bool allowStopDaemon,
        int[] bridgePorts,
        string probeExePath,
        string sysCurlPath,
        string probeTargetUrl,
        bool isTestMode,
        CancellationToken token)
    {
        if (bridgePorts != null && bridgePorts.Length > 0 && !isTestMode)
        {
            WaitForLocalPortsReady(bridgePorts, 2500);
        }
        if (token.IsCancellationRequested)
        {
            res["StatusCode"] = "CANCELLED";
            return;
        }

        int livePid = 0;
        bool pfRunningNow = false;
        if (isDaemonOrSvcRunning && cfgFilesSynced && !explicitFwBlocked)
        {
            pfRunningNow = true;
            try
            {
                Process[] ps = Process.GetProcessesByName("ProxiFyre");
                if (ps != null && ps.Length > 0)
                {
                    livePid = ps[0].Id;
                    for (int i = 0; i < ps.Length; i++) { try { ps[i].Dispose(); } catch { } }
                }
            }
            catch { }
            res["StatusCode"] = "PRESERVED_SYNCED";
        }
        else if (ndisRunning && exeAvailable && !isSvcOnlyRunning && !isTestMode)
        {
            bool needStart = true;
            if (allowStopDaemon)
            {
                try
                {
                    Process[] cur = Process.GetProcessesByName("ProxiFyre");
                    for (int i = 0; i < cur.Length; i++)
                    {
                        try
                        {
                            cur[i].Kill();
                            cur[i].WaitForExit(300);
                        }
                        catch
                        {
                            needStart = false;
                        }
                        finally { try { cur[i].Dispose(); } catch { } }
                    }
                }
                catch { }
            }
            if (needStart && !string.IsNullOrEmpty(defaultJsonPath) && !string.IsNullOrEmpty(localCfgPath) && File.Exists(defaultJsonPath))
            {
                try { File.Copy(defaultJsonPath, localCfgPath, true); } catch { }
                Process started = null;
                try
                {
                    ProcessStartInfo psi = new ProcessStartInfo();
                    psi.FileName = exePath;
                    psi.Arguments = "--allow-not-admin";
                    psi.WorkingDirectory = toolsDir;
                    psi.WindowStyle = ProcessWindowStyle.Hidden;
                    psi.UseShellExecute = true;
                    started = Process.Start(psi);
                }
                catch { }

                if (started != null)
                {
                    try { started.WaitForExit(250); } catch { }
                    using (ManualResetEventSlim waiter = new ManualResetEventSlim(false))
                    {
                        for (int poll = 0; poll < 3; poll++)
                        {
                            if (token.IsCancellationRequested) break;
                            try
                            {
                                Process[] alive = Process.GetProcessesByName("ProxiFyre");
                                if (alive != null && alive.Length > 0)
                                {
                                    livePid = alive[0].Id;
                                    pfRunningNow = true;
                                    for (int j = 0; j < alive.Length; j++) { try { alive[j].Dispose(); } catch { } }
                                    break;
                                }
                            }
                            catch { }
                            waiter.Wait(150, token);
                        }
                    }
                    if (!pfRunningNow)
                    {
                        try
                        {
                            if (started.HasExited)
                            {
                                res["DaemonExitCode"] = started.ExitCode;
                                res["StatusCode"] = "DAEMON_EXITED";
                            }
                            else
                            {
                                res["StatusCode"] = "DAEMON_SLOW";
                            }
                        }
                        catch { res["StatusCode"] = "DAEMON_ERR"; }
                    }
                    else
                    {
                        res["StatusCode"] = "STARTED_AUTO";
                    }
                    try { started.Dispose(); } catch { }
                }
                else
                {
                    res["StatusCode"] = "START_NULL";
                }
            }
        }
        else if (isSvcOnlyRunning)
        {
            pfRunningNow = true;
            res["StatusCode"] = "SVC_RUNNING";
        }

        res["LivePid"] = livePid;
        if (pfRunningNow && !skipLiveProbe && !string.IsNullOrEmpty(probeExePath) && !string.IsNullOrEmpty(probeTargetUrl) && !token.IsCancellationRequested)
        {
            res["ProbeAttempted"] = true;
            if (isTestMode)
            {
                res["ProbeOk"] = true;
                res["ProbeHttpCode"] = "200";
                res["ProbeExitCode"] = 0;
            }
            else if (!string.IsNullOrEmpty(sysCurlPath) && File.Exists(sysCurlPath))
            {
                int exitCode = 99;
                string httpCode = "";
                try
                {
                    File.Copy(sysCurlPath, probeExePath, true);
                    string cArgs = "-4 -s -o NUL -w \"%{http_code}\" --connect-timeout 4 --max-time 6 " + QuoteCmdArg(probeTargetUrl);
                    exitCode = RunCurlProcess(probeExePath, cArgs, 7000, token, out httpCode);
                    if (!(exitCode == 0 && httpCode.Length == 3 && (httpCode[0] == '2' || httpCode[0] == '3' || httpCode[0] == '4')) && (exitCode == 7 || exitCode == 28))
                    {
                        using (ManualResetEventSlim w2 = new ManualResetEventSlim(false)) { w2.Wait(150, token); }
                        exitCode = RunCurlProcess(probeExePath, cArgs, 7000, token, out httpCode);
                    }
                }
                catch { exitCode = 98; }
                finally
                {
                    try { if (File.Exists(probeExePath)) File.Delete(probeExePath); } catch { }
                }
                bool pOk = (exitCode == 0 && !string.IsNullOrEmpty(httpCode) && httpCode.Length == 3 && (httpCode[0] == '2' || httpCode[0] == '3' || httpCode[0] == '4'));
                res["ProbeOk"] = pOk;
                res["ProbeHttpCode"] = httpCode ?? "";
                res["ProbeExitCode"] = exitCode;
            }
        }

        res["Ok"] = pfRunningNow;
    }

    public static Func<CancellationToken, object> CreateProxiFyreSyncWork(
        string exePath,
        string toolsDir,
        string defaultJsonPath,
        string localCfgPath,
        bool isDaemonOrSvcRunning,
        bool isSvcOnlyRunning,
        bool ndisRunning,
        bool exeAvailable,
        bool cfgFilesSynced,
        bool explicitFwBlocked,
        bool skipLiveProbe,
        bool allowStopDaemon,
        int[] bridgePorts,
        string probeExePath,
        string sysCurlPath,
        string probeTargetUrl,
        bool isTestMode,
        string callbackId)
    {
        return delegate(CancellationToken token)
        {
            Hashtable res = new Hashtable(StringComparer.OrdinalIgnoreCase);
            res["CallbackId"] = callbackId ?? "";
            res["Ok"] = false;
            res["LivePid"] = 0;
            res["ProbeAttempted"] = false;
            res["ProbeOk"] = true;
            res["ProbeHttpCode"] = "";
            res["ProbeExitCode"] = 0;
            res["StatusCode"] = "FAIL";
            res["DaemonExitCode"] = 0;
            try
            {
                ExecuteProxiFyreSyncCore(
                    res, exePath, toolsDir, defaultJsonPath, localCfgPath,
                    isDaemonOrSvcRunning, isSvcOnlyRunning, ndisRunning, exeAvailable,
                    cfgFilesSynced, explicitFwBlocked, skipLiveProbe, allowStopDaemon,
                    bridgePorts, probeExePath, sysCurlPath, probeTargetUrl, isTestMode, token);
            }
            catch (Exception ex)
            {
                res["Ok"] = false;
                res["StatusCode"] = "EX:" + ex.Message;
            }
            return (object)res;
        };
    }

    public static Func<CancellationToken, object> CreateProxiFyreAsyncFullWork(ProxiFyreSyncContext ctx)
    {
        return delegate(CancellationToken token)
        {
            Hashtable res = new Hashtable(StringComparer.OrdinalIgnoreCase);
            res["CallbackId"] = ctx.CallbackId ?? "";
            res["Ok"] = false;
            res["NoProxyBoxes"] = false;
            res["ActiveCount"] = 0;
            res["LivePid"] = 0;
            res["ProbeAttempted"] = false;
            res["ProbeOk"] = true;
            res["ProbeHttpCode"] = "";
            res["ProbeExitCode"] = 0;
            res["StatusCode"] = "FAIL";
            res["DaemonExitCode"] = 0;
            res["ExportSig"] = ctx.CurExportSig ?? "";
            res["DefaultJson"] = Path.Combine(ctx.ConfigRoot ?? "", "app-config.json");

            try
            {
                Dictionary<string, string> schemeCache = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
                if (ctx.SchemeCache != null)
                {
                    foreach (DictionaryEntry de in ctx.SchemeCache)
                    {
                        if (de.Key != null && de.Value != null) schemeCache[de.Key.ToString()] = de.Value.ToString();
                    }
                }
                HashSet<string> disabledSet = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
                if (ctx.DisabledBoxes != null)
                {
                    for (int i = 0; i < ctx.DisabledBoxes.Length; i++)
                        if (!string.IsNullOrEmpty(ctx.DisabledBoxes[i])) disabledSet.Add(ctx.DisabledBoxes[i]);
                }
                HashSet<string> quarSet = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
                if (ctx.QuarantinedHostPorts != null)
                {
                    for (int i = 0; i < ctx.QuarantinedHostPorts.Length; i++)
                        if (!string.IsNullOrEmpty(ctx.QuarantinedHostPorts[i])) quarSet.Add(ctx.QuarantinedHostPorts[i]);
                }
                HashSet<string> fwCacheSet = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
                if (ctx.VerifiedFwPaths != null)
                {
                    for (int i = 0; i < ctx.VerifiedFwPaths.Length; i++)
                        if (!string.IsNullOrEmpty(ctx.VerifiedFwPaths[i])) fwCacheSet.Add(ctx.VerifiedFwPaths[i]);
                }

                Dictionary<string, string> proxyByBox = LoadBoxProxyMapCSharp(ctx);
                List<string> dirList = new List<string>();
                if (!string.IsNullOrEmpty(ctx.AccountsRoot) && Directory.Exists(ctx.AccountsRoot))
                {
                    dirList.AddRange(Directory.GetDirectories(ctx.AccountsRoot));
                }
                dirList.Sort(delegate(string a, string b)
                {
                    string na = Path.GetFileName(a);
                    string nb = Path.GetFileName(b);
                    Match ma = Regex.Match(na, @"(\d+)$");
                    Match mb = Regex.Match(nb, @"(\d+)$");
                    int va = ma.Success ? int.Parse(ma.Groups[1].Value) : 9999;
                    int vb = mb.Success ? int.Parse(mb.Groups[1].Value) : 9999;
                    int cmp = va.CompareTo(vb);
                    return cmp != 0 ? cmp : string.Compare(na, nb, StringComparison.OrdinalIgnoreCase);
                });

                // Parallel scheme probe for uncached proxies when enabled
                if (!ctx.IsTestMode || ctx.EnableProxyLogicInTest)
                {
                    List<ParsedPxSpec> toProbe = new List<ParsedPxSpec>();
                    HashSet<string> seenRaw = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
                    for (int i = 0; i < dirList.Count; i++)
                    {
                        string bn = Path.GetFileName(dirList[i]);
                        string rawPx;
                        if (!proxyByBox.TryGetValue(bn, out rawPx) || string.IsNullOrEmpty(rawPx)) continue;
                        ParsedPxSpec sp = ParseProxySpecCSharp(rawPx, schemeCache);
                        if (!sp.IsProxy || seenRaw.Contains(rawPx.Trim())) continue;
                        if (quarSet.Contains(sp.HpKey)) continue;
                        if (!sp.ExplicitScheme && !schemeCache.ContainsKey(sp.HpKey))
                        {
                            seenRaw.Add(rawPx.Trim());
                            toProbe.Add(sp);
                        }
                    }
                    if (toProbe.Count > 0 && !token.IsCancellationRequested)
                    {
                        int nP = toProbe.Count;
                        string[] hA = new string[nP]; int[] pA = new int[nP];
                        string[] uA = new string[nP]; string[] pwA = new string[nP]; string[] sA = new string[nP];
                        for (int i = 0; i < nP; i++)
                        {
                            hA[i] = toProbe[i].Host; pA[i] = toProbe[i].Port;
                            uA[i] = toProbe[i].User; pwA[i] = toProbe[i].Pass;
                            sA[i] = toProbe[i].ExplicitScheme ? toProbe[i].Scheme : "";
                        }
                        string[] pOut = ProbeManyParallel(hA, pA, uA, pwA, sA, 2400);
                        Hashtable detMap = new Hashtable(StringComparer.OrdinalIgnoreCase);
                        for (int i = 0; i < nP; i++)
                        {
                            if (pOut != null && i < pOut.Length && pOut[i] != null && pOut[i].StartsWith("OK|"))
                            {
                                string dSc = pOut[i].Substring(3).Trim();
                                if (dSc == "socks5" || dSc == "http")
                                {
                                    schemeCache[toProbe[i].HpKey] = dSc;
                                    detMap[toProbe[i].HpKey] = dSc;
                                }
                            }
                        }
                        if (detMap.Count > 0) res["DetectedSchemes"] = detMap;
                    }
                }
                if (token.IsCancellationRequested) { res["StatusCode"] = "CANCELLED"; return (object)res; }

                // Export Proxifier .ppx & ProxiFyre app-config.json
                StringBuilder pxXml = new StringBuilder();
                StringBuilder rlXml = new StringBuilder();
                rlXml.AppendLine("    <Rule enabled=\"true\">");
                rlXml.AppendLine("      <Name>Localhost</Name>");
                rlXml.AppendLine("      <Targets>localhost; 127.0.0.1; %ComputerName%; ::1</Targets>");
                rlXml.AppendLine("      <Action type=\"Direct\" />");
                rlXml.AppendLine("    </Rule>");
                int nextPpxId = 101;
                for (int i = 0; i < dirList.Count; i++)
                {
                    string accDir = dirList[i];
                    string accName = Path.GetFileName(accDir);
                    string rawPx;
                    if (!proxyByBox.TryGetValue(accName, out rawPx)) continue;
                    ParsedPxSpec sp = ParseProxySpecCSharp(rawPx, schemeCache);
                    if (!sp.IsProxy) continue;
                    string pxType = sp.Scheme == "http" ? "HTTPS" : "SOCKS5";
                    int pxId = nextPpxId++;
                    pxXml.AppendLine("    <Proxy id=\"" + pxId + "\" type=\"" + pxType + "\">");
                    pxXml.AppendLine("      <Address>" + SecurityElement.Escape(sp.Host) + "</Address>");
                    pxXml.AppendLine("      <Port>" + sp.Port + "</Port>");
                    pxXml.AppendLine("      <Options>0</Options>");
                    if (!string.IsNullOrEmpty(sp.User))
                    {
                        pxXml.AppendLine("      <Authentication enabled=\"true\">");
                        pxXml.AppendLine("        <Username>" + SecurityElement.Escape(sp.User) + "</Username>");
                        pxXml.AppendLine("        <Password>" + SecurityElement.Escape(sp.Pass) + "</Password>");
                        pxXml.AppendLine("      </Authentication>");
                    }
                    pxXml.AppendLine("    </Proxy>");
                    string exeP = SecurityElement.Escape(Path.Combine(accDir, "MASS.exe"));
                    string profG = SecurityElement.Escape(Path.Combine(accDir, @"Profile\*"));
                    string rNm = SecurityElement.Escape("RoK " + accName + " (" + sp.Host + ":" + sp.Port + ")");
                    rlXml.AppendLine("    <Rule enabled=\"true\">");
                    rlXml.AppendLine("      <Name>" + rNm + "</Name>");
                    rlXml.AppendLine("      <Applications>\"" + exeP + "\"; \"" + profG + "\"</Applications>");
                    rlXml.AppendLine("      <Action type=\"Proxy\">" + pxId + "</Action>");
                    rlXml.AppendLine("    </Rule>");
                }
                rlXml.AppendLine("    <Rule enabled=\"true\">");
                rlXml.AppendLine("      <Name>Default</Name>");
                rlXml.AppendLine("      <Action type=\"Direct\" />");
                rlXml.AppendLine("    </Rule>");

                StringBuilder ppxFull = new StringBuilder();
                ppxFull.AppendLine("<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>");
                ppxFull.AppendLine("<ProxifierProfile version=\"102\" platform=\"Windows\" product_id=\"0\" product_minver=\"400\">");
                ppxFull.AppendLine("  <Options>");
                ppxFull.AppendLine("    <Resolve>");
                ppxFull.AppendLine("      <AutoModeDetection enabled=\"true\" />");
                ppxFull.AppendLine("      <ViaProxy enabled=\"true\" />");
                ppxFull.AppendLine("      <ExclusionList OnlyFromListMode=\"false\">%ComputerName%; localhost; *.local</ExclusionList>");
                ppxFull.AppendLine("    </Resolve>");
                ppxFull.AppendLine("    <Encryption mode=\"basic\" />");
                ppxFull.AppendLine("    <ConnectionLoopDetection enabled=\"true\" resolve=\"true\" />");
                ppxFull.AppendLine("    <HandleDirectConnections enabled=\"false\" />");
                ppxFull.AppendLine("    <HttpProxiesSupport enabled=\"true\" />");
                ppxFull.AppendLine("  </Options>");
                ppxFull.AppendLine("  <ProxyList>");
                ppxFull.AppendLine(pxXml.ToString().TrimEnd());
                ppxFull.AppendLine("  </ProxyList>");
                ppxFull.AppendLine("  <ChainList />");
                ppxFull.AppendLine("  <RuleList>");
                ppxFull.AppendLine(rlXml.ToString().TrimEnd());
                ppxFull.AppendLine("  </RuleList>");
                ppxFull.Append("</ProxifierProfile>");
                WriteUtf8NoBomIfChanged(Path.Combine(ctx.ConfigRoot ?? "", "RoK_PerBox_Proxies.ppx"), ppxFull.ToString());

                // Build ProxiFyre app-config.json & HTTP bridges
                string toolRoot = !string.IsNullOrEmpty(ctx.AccountsRoot) ? Path.GetDirectoryName(ctx.AccountsRoot) : "";
                string pxTools = Path.Combine(toolRoot, @"tools\proxifyre");
                string brTools = Path.Combine(toolRoot, @"tools\socks_bridge");
                List<string> bridgeLines = new List<string>();
                List<int> bridgePorts = new List<int>();
                List<string> proxyJsonBlocks = new List<string>();
                string firstRuleId = "";
                string firstBoxDir = "";
                string envUser = !string.IsNullOrEmpty(ctx.EnvUserName) ? ctx.EnvUserName : Environment.UserName;

                for (int i = 0; i < dirList.Count; i++)
                {
                    string accDir = dirList[i];
                    string accName = Path.GetFileName(accDir);
                    if (disabledSet.Contains(accName)) continue;
                    string rawPx;
                    if (!proxyByBox.TryGetValue(accName, out rawPx)) continue;
                    ParsedPxSpec sp = ParseProxySpecCSharp(rawPx, schemeCache);
                    if (!sp.IsProxy) continue;
                    string cleanNm = Regex.Replace(accName, @"[^a-zA-Z0-9_]", "_");
                    string ruleId = "box_" + cleanNm;
                    if (string.IsNullOrEmpty(firstRuleId)) { firstRuleId = ruleId; firstBoxDir = accDir; }
                    string epHostPort = sp.Host + ":" + sp.Port;
                    string epUser = sp.User ?? "";
                    string epPass = sp.Pass ?? "";
                    if (sp.Scheme == "http")
                    {
                        Match mn = Regex.Match(accName, @"(\d+)$");
                        int boxNum = mn.Success ? int.Parse(mn.Groups[1].Value) : (proxyJsonBlocks.Count + 1);
                        int locPort = 24800 + boxNum;
                        bridgeLines.Add(locPort + "|" + sp.Host + "|" + sp.Port + "|" + epUser + "|" + epPass);
                        bridgePorts.Add(locPort);
                        epHostPort = "127.0.0.1:" + locPort;
                        epUser = ""; epPass = "";
                    }
                    string appPath1 = accDir.TrimEnd('\\') + "\\";
                    string appPath2 = "\\Sandbox\\" + envUser + "\\" + cleanNm + "\\";
                    StringBuilder pb = new StringBuilder();
                    pb.AppendLine("        {");
                    pb.AppendLine("            \"id\": \"" + JsonEscCSharp(ruleId) + "\",");
                    pb.AppendLine("            \"appNames\": [");
                    pb.AppendLine("                \"" + JsonEscCSharp(appPath1) + "\",");
                    pb.AppendLine("                \"" + JsonEscCSharp(appPath2) + "\"");
                    pb.AppendLine("            ],");
                    pb.AppendLine("            \"socks5ProxyEndpoint\": \"" + JsonEscCSharp(epHostPort) + "\",");
                    pb.AppendLine("            \"username\": \"" + JsonEscCSharp(epUser) + "\",");
                    pb.AppendLine("            \"password\": \"" + JsonEscCSharp(epPass) + "\",");
                    pb.AppendLine("            \"socks5Transport\": \"TCP\",");
                    pb.AppendLine("            \"tlsServerName\": \"\",");
                    pb.AppendLine("            \"tlsPinnedSha256\": \"\",");
                    pb.AppendLine("            \"tlsAllowInvalidCertificate\": false,");
                    pb.AppendLine("            \"supportedProtocols\": [ \"TCP\" ],");
                    pb.AppendLine("            \"supportedAddressFamilies\": [ \"IPv4\" ]");
                    pb.Append("        }");
                    proxyJsonBlocks.Add(pb.ToString());
                }

                // Ensure HTTP bridge daemon if needed
                if (Directory.Exists(pxTools))
                {
                    string[] legFiles = new string[] { "RoKSocksBridgeDaemon.exe", "RoKSocksBridgeDaemon.ver", "RoKSocksBridgeDaemon.cs", "http_bridges.txt" };
                    for (int li = 0; li < legFiles.Length; li++)
                    {
                        string lp = Path.Combine(pxTools, legFiles[li]);
                        if (File.Exists(lp)) { try { File.Delete(lp); } catch { } }
                    }
                }
                string brExePath = Path.Combine(brTools, "RoKSocksBridgeDaemon.exe");
                try { if (!Directory.Exists(brTools)) Directory.CreateDirectory(brTools); } catch { }
                if (Directory.Exists(brTools))
                {
                    string brFile = Path.Combine(brTools, "http_bridges.txt");
                    WriteUtf8NoBomIfChanged(brFile, string.Join("\r\n", bridgeLines.ToArray()));
                    if (!ctx.IsTestMode)
                    {
                        string normBr = brExePath;
                        try { normBr = Path.GetFullPath(brExePath); } catch { }
                        string brVerFile = Path.Combine(brTools, "RoKSocksBridgeDaemon.ver");
                        string curBrVer = "v5_isolated_bridge_hash_mtx";
                        string diskBrVer = File.Exists(brVerFile) ? File.ReadAllText(brVerFile, Encoding.ASCII).Trim() : "";
                        if ((!File.Exists(brExePath) || diskBrVer != curBrVer) && !string.IsNullOrEmpty(ctx.BridgeCsSource))
                        {
                            try
                            {
                                Process[] oldB = Process.GetProcessesByName("RoKSocksBridgeDaemon");
                                for (int bi = 0; bi < oldB.Length; bi++)
                                {
                                    try
                                    {
                                        string bPath = oldB[bi].MainModule != null ? Path.GetFullPath(oldB[bi].MainModule.FileName) : "";
                                        if (string.Equals(bPath, normBr, StringComparison.OrdinalIgnoreCase)) { oldB[bi].Kill(); oldB[bi].WaitForExit(500); }
                                    }
                                    catch { }
                                    finally { try { oldB[bi].Dispose(); } catch { } }
                                }
                                string csc = @"C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe";
                                if (!File.Exists(csc)) csc = @"C:\Windows\Microsoft.NET\Framework\v4.0.30319\csc.exe";
                                string tmpCs = Path.Combine(brTools, "RoKSocksBridgeDaemon.cs");
                                File.WriteAllText(tmpCs, ctx.BridgeCsSource, new UTF8Encoding(false));
                                ProcessStartInfo csi = new ProcessStartInfo(csc, "/nologo /target:winexe /optimize+ \"/out:" + brExePath + "\" \"" + tmpCs + "\"");
                                csi.UseShellExecute = false; csi.CreateNoWindow = true;
                                using (Process cp = Process.Start(csi)) { if (cp != null) cp.WaitForExit(10000); }
                                try { File.Delete(tmpCs); } catch { }
                                if (File.Exists(brExePath)) File.WriteAllText(brVerFile, curBrVer, Encoding.ASCII);
                            }
                            catch { }
                        }
                        if (bridgeLines.Count > 0 && File.Exists(brExePath))
                        {
                            bool brAlive = false;
                            try
                            {
                                Process[] runB = Process.GetProcessesByName("RoKSocksBridgeDaemon");
                                for (int bi = 0; bi < runB.Length; bi++)
                                {
                                    try
                                    {
                                        string bPath = runB[bi].MainModule != null ? Path.GetFullPath(runB[bi].MainModule.FileName) : "";
                                        if (string.Equals(bPath, normBr, StringComparison.OrdinalIgnoreCase)) brAlive = true;
                                    }
                                    catch { }
                                    finally { try { runB[bi].Dispose(); } catch { } }
                                }
                            }
                            catch { }
                            if (!brAlive)
                            {
                                try
                                {
                                    ProcessStartInfo bpsi = new ProcessStartInfo(brExePath, "\"" + brFile + "\"");
                                    bpsi.WorkingDirectory = brTools; bpsi.WindowStyle = ProcessWindowStyle.Hidden; bpsi.UseShellExecute = true;
                                    using (Process bp = Process.Start(bpsi)) { }
                                }
                                catch { }
                            }
                        }
                    }
                }

                StringBuilder cfgSb = new StringBuilder();
                cfgSb.AppendLine("{");
                cfgSb.AppendLine("    \"logLevel\": \"Error\",");
                cfgSb.AppendLine("    \"bypassLan\": true,");
                cfgSb.AppendLine("    \"proxies\": [");
                if (proxyJsonBlocks.Count > 0) cfgSb.AppendLine(string.Join(",\r\n", proxyJsonBlocks.ToArray()));
                cfgSb.AppendLine("    ],");
                cfgSb.AppendLine("    \"excludes\": [],");
                cfgSb.AppendLine("    \"dns\": {");
                cfgSb.AppendLine("        \"mode\": \"Direct\",");
                cfgSb.AppendLine("        \"proxyId\": \"" + JsonEscCSharp(firstRuleId) + "\",");
                cfgSb.AppendLine("        \"serverOverride\": null");
                cfgSb.AppendLine("    }");
                cfgSb.Append("}");
                string defaultJsonPath = Path.Combine(ctx.ConfigRoot ?? "", "app-config.json");
                WriteUtf8NoBomIfChanged(defaultJsonPath, cfgSb.ToString());

                int activeCount = proxyJsonBlocks.Count;
                res["ActiveCount"] = activeCount;
                if (activeCount <= 0)
                {
                    if (!ctx.IsTestMode)
                    {
                        try
                        {
                            Process[] cur = Process.GetProcessesByName("ProxiFyre");
                            for (int i = 0; i < cur.Length; i++)
                            {
                                try { cur[i].Kill(); cur[i].WaitForExit(300); } catch { }
                                finally { try { cur[i].Dispose(); } catch { } }
                            }
                        }
                        catch { }
                    }
                    res["NoProxyBoxes"] = true;
                    res["Ok"] = false;
                    res["StatusCode"] = "NO_PROXY";
                    return (object)res;
                }

                // Inspect Proxifier, services, ProxiFyre daemon, firewall, and config hash on background thread
                if (!ctx.IsTestMode)
                {
                    try
                    {
                        Process[] pxProcs = Process.GetProcessesByName("Proxifier");
                        if (pxProcs != null && pxProcs.Length > 0)
                        {
                            for (int i = 0; i < pxProcs.Length; i++) { try { pxProcs[i].Dispose(); } catch { } }
                            res["Ok"] = true;
                            res["StatusCode"] = "PROXIFIER_RUNNING";
                            return (object)res;
                        }
                    }
                    catch { }
                }

                bool pfSvcInst, pfSvcRun, ndisInst, ndisRun;
                QueryServiceStateCSharp("ProxiFyreService", out pfSvcInst, out pfSvcRun);
                QueryServiceStateCSharp("ndisrd", out ndisInst, out ndisRun);

                string pfExe = Path.Combine(pxTools, "ProxiFyre.exe");
                string localCfgPath = Path.Combine(pxTools, "app-config.json");
                string progCfgPath = @"C:\Program Files\ProxiFyre\app-config.json";
                bool exeAvailable = File.Exists(pfExe);

                string normPfExe = pfExe;
                try { normPfExe = Path.GetFullPath(pfExe); } catch { }
                string normRoot = toolRoot;
                try { normRoot = Path.GetFullPath(toolRoot).TrimEnd('\\') + "\\"; } catch { }

                List<int> pfPids = new List<int>();
                bool singleMatchingProc = true;
                try
                {
                    Process[] rawPf = Process.GetProcessesByName("ProxiFyre");
                    for (int i = 0; i < rawPf.Length; i++)
                    {
                        try
                        {
                            string pPath = "";
                            try { pPath = rawPf[i].MainModule != null ? Path.GetFullPath(rawPf[i].MainModule.FileName) : ""; } catch { }
                            if (ctx.IsTestMode)
                            {
                                if (!string.IsNullOrEmpty(pPath) && pPath.StartsWith(normRoot, StringComparison.OrdinalIgnoreCase))
                                    pfPids.Add(rawPf[i].Id);
                            }
                            else
                            {
                                pfPids.Add(rawPf[i].Id);
                            }
                            if (!pfSvcRun && !string.IsNullOrEmpty(pPath) && !string.Equals(pPath, normPfExe, StringComparison.OrdinalIgnoreCase))
                                singleMatchingProc = false;
                        }
                        finally { try { rawPf[i].Dispose(); } catch { } }
                    }
                }
                catch { }
                if (!pfSvcRun && pfPids.Count != 1) singleMatchingProc = false;

                bool fwAllowed = false, explicitFwBlocked = false;
                if (exeAvailable)
                {
                    InspectFirewallCSharp(pfExe, fwCacheSet, ctx.IsTestMode, ctx.EnableProxyLogicInTest, out fwAllowed, out explicitFwBlocked);
                    if (!fwAllowed && IsCurrentProcessAdminCSharp() && !ctx.IsTestMode)
                    {
                        ApplyFirewallRulesSilentCSharp(normPfExe, brExePath);
                        fwCacheSet.Remove(normPfExe);
                        InspectFirewallCSharp(pfExe, fwCacheSet, ctx.IsTestMode, ctx.EnableProxyLogicInTest, out fwAllowed, out explicitFwBlocked);
                    }
                    if (fwAllowed) res["FirewallVerifiedPath"] = normPfExe;
                }

                if (!ndisRun || !exeAvailable)
                {
                    res["Ok"] = false;
                    res["StatusCode"] = "FAIL";
                    return (object)res;
                }

                string activeCfgPath = (pfSvcRun && File.Exists(progCfgPath)) ? progCfgPath : localCfgPath;
                bool cfgFilesSynced = false;
                if (singleMatchingProc && File.Exists(activeCfgPath) && File.Exists(defaultJsonPath))
                {
                    try { cfgFilesSynced = string.Equals(ComputeFileSha256Hex(activeCfgPath), ComputeFileSha256Hex(defaultJsonPath), StringComparison.OrdinalIgnoreCase); } catch { }
                }

                string probeExePath = (!ctx.SkipLiveProbe && !string.IsNullOrEmpty(firstBoxDir) && Directory.Exists(firstBoxDir))
                    ? Path.Combine(firstBoxDir, "zigp_ndis_probe.exe") : "";
                string sysCurlPath = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows), @"System32\curl.exe");

                ExecuteProxiFyreSyncCore(
                    res, pfExe, pxTools, defaultJsonPath, localCfgPath,
                    (pfSvcRun || pfPids.Count > 0), pfSvcRun, ndisRun, exeAvailable,
                    cfgFilesSynced, explicitFwBlocked, ctx.SkipLiveProbe, true,
                    bridgePorts.ToArray(), probeExePath, sysCurlPath, "https://rocdir.lilithgame.com/", ctx.IsTestMode, token);
            }
            catch (Exception ex)
            {
                res["Ok"] = false;
                res["StatusCode"] = "EX:" + ex.Message;
            }
            return (object)res;
        };
    }
}
"@
    Add-Type -TypeDefinition $bridgeCs -Language CSharp
}
$script:BridgeCsSource = $bridgeCs

$script:ProxyDetectedSchemeCache = [hashtable]::Synchronized(@{})
if (-not (Test-Path variable:script:ProxyAsyncCallbacks)) {
    $script:ProxyAsyncCallbacks = [hashtable]::Synchronized(@{})
}
if (-not (Test-Path variable:script:ProxyAsyncActiveIdByKey)) {
    $script:ProxyAsyncActiveIdByKey = [hashtable]::Synchronized(@{})
}
if (-not (Test-Path variable:script:ProxyProgActiveIds)) {
    $script:ProxyProgActiveIds = New-Object 'System.Collections.Concurrent.ConcurrentQueue[string]'
}
$script:ProxyProgDrainAction = [System.Action]{
    foreach ($pk in @($script:ProxyAsyncCallbacks.Keys)) {
        $entry = $script:ProxyAsyncCallbacks[$pk]
        if ($null -eq $entry -or $entry.Done) { continue }
        $q = $entry.ProgQueue
        if ($null -ne $q -and $entry.OnProgress) {
            $pair = $null
            while ($q.TryDequeue([ref]$pair)) {
                if ($pair -and $pair.Length -ge 2) {
                    try { & $entry.OnProgress ([int]$pair[0]) ([int]$pair[1]) } catch {}
                }
            }
        }
    }
}
if ((-not (Test-Path variable:script:ProxySharedProgTimer)) -or ($null -eq $script:ProxySharedProgTimer)) {
    $script:ProxySharedProgTimer = $null
    if ("System.Windows.Forms.Timer" -as [type]) {
        try {
            $script:ProxySharedProgTimer = New-Object System.Windows.Forms.Timer
            $script:ProxySharedProgTimer.Interval = 35
            $script:ProxySharedProgTimer.Add_Tick({
                try {
                    if ("RoKAsyncEngine" -as [type]) { [RoKAsyncEngine]::PostToUi($null, $script:ProxyProgDrainAction) }
                    else { & $script:ProxyProgDrainAction }
                } catch {}
            })
        } catch { $script:ProxySharedProgTimer = $null }
    }
}

function Test-ValidIpv4Octets([string]$ip) {
    if (-not $ip -or $ip -notmatch '^\d{1,3}(?:\.\d{1,3}){3}$') { return $false }
    foreach ($oct in $ip.Split('.')) {
        $n = 0
        if (-not [int]::TryParse($oct, [ref]$n) -or $n -lt 0 -or $n -gt 255) { return $false }
    }
    return $true
}

function Parse-BoxProxySpec([string]$rawProxy) {
    $s = if ($null -ne $rawProxy) { $rawProxy.Trim() } else { "" }
    if (-not $s -or $s -eq "--" -or $s -ieq "Local" -or $s -ieq "Direct" -or $s -ieq "Off" -or $s -ieq "None") {
        return @{ Mode = "NONE"; Raw = ""; DisplayShort = "" }
    }

    if ($s -match '^(?i)bind\s*:\s*(\d+(?:\.\d+){3})$') {
        $bip = $matches[1]
        if (-not (Test-ValidIpv4Octets $bip)) {
            return @{ Mode = "INVALID"; Raw = $s; DisplayShort = $s }
        }
        return @{
            Mode         = "BIND"
            BindIp       = $bip
            Raw          = "bind:$bip"
            DisplayShort = "bind:$bip"
        }
    }

    $scheme = "socks5"
    $explicitScheme = $false
    $body   = $s
    if ($s -match '^(?i)(socks5h?|https?|socks)\s*://\s*(.+)$') {
        $scRaw = $matches[1].ToLowerInvariant()
        $scheme = if ($scRaw.StartsWith("http")) { "http" } else { "socks5" }
        $explicitScheme = $true
        $body = $matches[2].Trim()
    }

    $hostPart = ""
    $portNum  = 0
    $userPart = ""
    $passPart = ""

    if ($body -match '^([^@]+)@([^:@\s]+):(\d{1,5})$') {
        $auth     = $matches[1]
        $hostPart = $matches[2]
        $portNum  = [int]$matches[3]
        $idx      = $auth.IndexOf(":")
        if ($idx -ge 0) {
            $userPart = $auth.Substring(0, $idx)
            $passPart = $auth.Substring($idx + 1)
        } else {
            $userPart = $auth
        }
    } else {
        $parts = $body.Split(":")
        if ($parts.Count -ge 2 -and $parts[1] -match '^\d{1,5}$') {
            $hostPart = $parts[0].Trim()
            $portNum  = [int]$parts[1]
            if ($parts.Count -ge 3) { $userPart = $parts[2] }
            if ($parts.Count -ge 4) { $passPart = ($parts[3..($parts.Count - 1)] -join ":") }
        }
    }

    if (-not $hostPart -or ($hostPart -match '\s') -or $portNum -lt 1 -or $portNum -gt 65535) {
        return @{ Mode = "INVALID"; Raw = $s; DisplayShort = $s }
    }
    if ($hostPart -match '^\d+(?:\.\d+){3}$' -and (-not (Test-ValidIpv4Octets $hostPart))) {
        return @{ Mode = "INVALID"; Raw = $s; DisplayShort = $s }
    }

    $hpKey = "${hostPart}:${portNum}"
    if ((-not $explicitScheme) -and $script:ProxyDetectedSchemeCache.ContainsKey($hpKey)) {
        $scheme = $script:ProxyDetectedSchemeCache[$hpKey]
    }

    $curlScheme = if ($scheme -eq "socks5") { "socks5h" } else { "http" }
    $authSeg    = ""
    if ($userPart) {
        $uEnc = [System.Uri]::EscapeDataString($userPart)
        $pEnc = [System.Uri]::EscapeDataString($passPart)
        $authSeg = "${uEnc}:${pEnc}@"
    }
    $curlUrl     = "${curlScheme}://${authSeg}${hostPart}:${portNum}"
    $altScheme   = if ($scheme -eq "socks5") { "http" } else { "socks5h" }
    $altCurlUrl  = "${altScheme}://${authSeg}${hostPart}:${portNum}"
    $envUrl      = "${scheme}://${authSeg}${hostPart}:${portNum}"

    return @{
        Mode           = "PROXY"
        Scheme         = $scheme
        ExplicitScheme = $explicitScheme
        Host           = $hostPart
        Port           = $portNum
        User           = $userPart
        Pass           = $passPart
        CurlProxyUrl   = $curlUrl
        AltCurlUrl     = $altCurlUrl
        EnvProxyUrl    = $envUrl
        DisplayShort   = "${scheme}://${hostPart}:${portNum}"
        Raw            = $s
    }
}

if (-not (Test-Path variable:script:EnableProxyLogicInTestMode)) {
    $script:EnableProxyLogicInTestMode = $false
}
$script:ProxyHealthCache = [hashtable]::Synchronized(@{})
$script:BadProxiesSession = [hashtable]::Synchronized(@{})
$script:DisabledProxyBoxes = [hashtable]::Synchronized(@{})
$script:DisabledProxyRawByBox = [hashtable]::Synchronized(@{})
$script:BoxProxySwapAlerts = [hashtable]::Synchronized(@{})
if (-not (Test-Path variable:script:LastPfLaunchSyncUtc)) { $script:LastPfLaunchSyncUtc = [DateTime]::MinValue }
if (-not (Test-Path variable:script:LastProxiFyreSyncOkUtc)) { $script:LastProxiFyreSyncOkUtc = [DateTime]::MinValue }
if (-not (Test-Path variable:script:LastBatchProxySyncUtc)) { $script:LastBatchProxySyncUtc = [DateTime]::MinValue }
if (-not (Test-Path variable:script:LastBatchProxySyncedBoxes)) { $script:LastBatchProxySyncedBoxes = [hashtable]::Synchronized(@{}) }
if (-not (Test-Path variable:script:LastProxiFyreSyncStamp)) { $script:LastProxiFyreSyncStamp = "" }
$script:ProxyPoolFileCache = @{ Path = ""; Stamp = ""; Entries = @() }

function Get-BoxProxyCachedHealthState([string]$accName, [string]$rawProxy, [string]$fallbackIp = "", [string]$fallbackRegion = "") {
    $rawTrim = if ($null -ne $rawProxy) { ([string]$rawProxy).Trim() } else { "" }
    if (-not $rawTrim -or $rawTrim -eq "--" -or $rawTrim -ieq "Local" -or $rawTrim -ieq "Direct" -or $rawTrim -ieq "Off" -or $rawTrim -ieq "None") {
        $dispDir = if ($fallbackIp) {
            if ($fallbackRegion) { "$fallbackRegion | $fallbackIp" } else { $fallbackIp }
        } else {
            (U "M\u1ea1ng g\u1ed1c")
        }
        return @{
            State       = "DIRECT"
            HasProxy    = $false
            IsError     = $false
            IsWarning   = $false
            DisplayText = $dispDir
            BadgeTag    = (U "M\u1ea1ng g\u1ed1c")
            DetailText  = (U "Ch\u1ea1y m\u1ea1ng g\u1ed1c tr\u1ef1c ti\u1ebfp (Kh\u00f4ng g\u00e1n Proxy)")
        }
    }

    $spec = Parse-BoxProxySpec $rawTrim
    if ($spec.Mode -eq "INVALID") {
        return @{
            State       = "ERROR"
            HasProxy    = $true
            IsError     = $true
            IsWarning   = $false
            DisplayText = (U "L\u1ed7i c\u00fa ph\u00e1p")
            BadgeTag    = (U "L\u1ed7i Proxy")
            DetailText  = ((U "Sai \u0111\u1ecbnh d\u1ea1ng Proxy: ") + $rawTrim)
        }
    }

    if ($spec.Mode -eq "BIND") {
        return @{
            State       = "OK"
            HasProxy    = $true
            IsError     = $false
            IsWarning   = $false
            DisplayText = $spec.DisplayShort
            BadgeTag    = "Bind IP"
            DetailText  = ((U "G\u1eafn giao di\u1ec7n m\u1ea1ng IP: ") + $spec.BindIp)
        }
    }

    $hpKey = "$($spec.Host):$($spec.Port)"
    $scUpper = if ($spec.Scheme) { ([string]$spec.Scheme).ToUpperInvariant() } else { "SOCKS5" }

    if ($accName -and (Test-IsBoxProxyTemporarilyDisabled $accName)) {
        return @{
            State       = "BYPASSED"
            HasProxy    = $true
            IsError     = $false
            IsWarning   = $true
            DisplayText = ((U "T\u1ea1m g\u1ed1c (") + ":" + $spec.Port + ")")
            BadgeTag    = (U "L\u1ed7i Proxy -> G\u1ed1c")
            DetailText  = ((U "Proxy [") + $hpKey + (U "] b\u1ecb l\u1ed7i & h\u1ebft Proxy d\u1ef1 ph\u00f2ng -> \u0110ang t\u1ea1m ch\u1ea1y M\u1ea1ng g\u1ed1c"))
        }
    }

    if (Test-IsProxyEndpointQuarantined $hpKey) {
        return @{
            State       = "ERROR"
            HasProxy    = $true
            IsError     = $true
            IsWarning   = $false
            DisplayText = $hpKey
            BadgeTag    = (U "L\u1ed7i Proxy")
            DetailText  = ((U "Proxy ch\u1ebft / m\u1ea5t k\u1ebft n\u1ed1i: ") + "${scUpper}://$hpKey")
        }
    }

    if ($script:ProxyHealthCache -and $script:ProxyHealthCache.ContainsKey($spec.Raw)) {
        $ce = $script:ProxyHealthCache[$spec.Raw]
        if ($ce -and $ce.Result) {
            if (-not $ce.Result.Ok) {
                $errMsg = if ($ce.Result.Message) { [string]$ce.Result.Message } else { (U "Kh\u00f4ng ph\u1ea3n h\u1ed3i") }
                return @{
                    State       = "ERROR"
                    HasProxy    = $true
                    IsError     = $true
                    IsWarning   = $false
                    DisplayText = $hpKey
                    BadgeTag    = (U "L\u1ed7i Proxy")
                    DetailText  = ("${scUpper}://$hpKey -> " + $errMsg)
                }
            }
            if ($accName -and $script:BoxProxySwapAlerts -and $script:BoxProxySwapAlerts.ContainsKey($accName)) {
                $swInfo = $script:BoxProxySwapAlerts[$accName]
                if ($swInfo -and (([DateTime]::UtcNow - [DateTime]$swInfo.AtUtc).TotalSeconds -lt 180)) {
                    return @{
                        State       = "SWAPPED"
                        HasProxy    = $true
                        IsError     = $false
                        IsWarning   = $false
                        DisplayText = $hpKey
                        BadgeTag    = (U "\u0110\u00e3 \u0111\u1ed5i Proxy")
                        DetailText  = ((U "\u0110\u00e3 t\u1ef1 \u0111\u1ed5i t\u1eeb [") + $swInfo.OldHp + (U "] sang Proxy d\u1ef1 ph\u00f2ng [") + $hpKey + "]")
                    }
                }
            }
            return @{
                State       = "OK"
                HasProxy    = $true
                IsError     = $false
                IsWarning   = $false
                DisplayText = $hpKey
                BadgeTag    = "Proxy OK"
                DetailText  = ("${scUpper}://$hpKey (" + (U "Ho\u1ea1t \u0111\u1ed9ng t\u1ed1t") + ")")
            }
        }
    }

    if ($accName -and $script:BoxProxySwapAlerts -and $script:BoxProxySwapAlerts.ContainsKey($accName)) {
        $swInfo2 = $script:BoxProxySwapAlerts[$accName]
        if ($swInfo2 -and (([DateTime]::UtcNow - [DateTime]$swInfo2.AtUtc).TotalSeconds -lt 180)) {
            return @{
                State       = "SWAPPED"
                HasProxy    = $true
                IsError     = $false
                IsWarning   = $false
                DisplayText = $hpKey
                BadgeTag    = (U "\u0110\u00e3 \u0111\u1ed5i Proxy")
                DetailText  = ((U "\u0110\u00e3 t\u1ef1 \u0111\u1ed5i t\u1eeb [") + $swInfo2.OldHp + (U "] sang Proxy d\u1ef1 ph\u00f2ng [") + $hpKey + "]")
            }
        }
    }

    return @{
        State       = "READY"
        HasProxy    = $true
        IsError     = $false
        IsWarning   = $false
        DisplayText = $hpKey
        BadgeTag    = "$scUpper"
        DetailText  = ((U "\u0110\u00e3 g\u00e1n Proxy: ") + "${scUpper}://$hpKey")
    }
}

function Test-IsBoxProxyTemporarilyDisabled([string]$accName) {
    if (-not $accName -or (-not $script:DisabledProxyBoxes.ContainsKey($accName))) { return $false }
    $at = $script:DisabledProxyBoxes[$accName]
    if (([DateTime]::UtcNow - $at).TotalSeconds -lt 600) { return $true }
    [void]$script:DisabledProxyBoxes.Remove($accName)
    if ($script:DisabledProxyRawByBox) { [void]$script:DisabledProxyRawByBox.Remove($accName) }
    return $false
}

function Test-IsProxyEndpointQuarantined([string]$hostPortKey) {
    if (-not $hostPortKey -or (-not $script:BadProxiesSession.ContainsKey($hostPortKey))) { return $false }
    $at = $script:BadProxiesSession[$hostPortKey]
    if (([DateTime]::UtcNow - $at).TotalSeconds -lt 900) { return $true }
    [void]$script:BadProxiesSession.Remove($hostPortKey)
    return $false
}

function Test-BoxProxyQuickCached([string]$rawProxy, [int]$ttlSeconds = 180) {
    $spec = Parse-BoxProxySpec $rawProxy
    if ($spec.Mode -ne "PROXY") {
        return @{ Ok = $true; Mode = $spec.Mode; Message = "Direct" }
    }
    if ($env:ZIGP_TEST_MODE -eq "1" -and (-not $script:EnableProxyLogicInTestMode)) {
        return @{ Ok = $true; Mode = "PROXY"; Scheme = $spec.Scheme; ExitIp = $spec.Host; Message = "TEST_OK" }
    }
    $hpKey = "$($spec.Host):$($spec.Port)"
    if (Test-IsProxyEndpointQuarantined $hpKey) {
        return @{ Ok = $false; Mode = "PROXY"; ExitIp = ""; Message = (U "Proxy \u0111ang l\u1ed7i/t\u1ea1m c\u00e1ch ly (") + "$hpKey)" }
    }
    $key = $spec.Raw
    $now = [DateTime]::UtcNow
    if ($script:ProxyHealthCache.ContainsKey($key)) {
        $ce = $script:ProxyHealthCache[$key]
        $effTtl = if ($ce.Result -and (-not $ce.Result.Ok)) { [Math]::Min(45, $ttlSeconds) } else { $ttlSeconds }
        if (($now - $ce.At).TotalSeconds -lt $effTtl) {
            return $ce.Result
        }
    }

    # Real SOCKS5 / HTTP CONNECT handshake + auth + upstream tunnel check to rocdir.lilithgame.com:443 (~200-2200ms, 0 curl spawn)
    $expSc = if ($spec.ExplicitScheme) { $spec.Scheme } else { "" }
    $probeStr = [RoKSocksBridge]::ProbeUpstreamProxy($spec.Host, [int]$spec.Port, [string]$spec.User, [string]$spec.Pass, $expSc, 2200)
    $res = @{ Ok = $false; Mode = "PROXY"; ExitIp = ""; Message = $probeStr }
    if ($probeStr -and $probeStr.StartsWith("OK|")) {
        $detSc = $probeStr.Substring(3).Trim()
        if ($detSc -eq "socks5" -or $detSc -eq "http") {
            $script:ProxyDetectedSchemeCache[$hpKey] = $detSc
        }
        $res = @{ Ok = $true; Mode = "PROXY"; Scheme = $detSc; ExitIp = $spec.Host; Message = "OK ($detSc`://$hpKey)" }
    } else {
        $errDetail = if ($probeStr -and $probeStr.StartsWith("ERR|")) { $probeStr.Substring(4) } else { $probeStr }
        $res = @{ Ok = $false; Mode = "PROXY"; ExitIp = ""; Message = (U "Proxy l\u1ed7i (") + "$errDetail)" }
    }
    $script:ProxyHealthCache[$key] = @{ At = $now; Result = $res }
    return $res
}

function Switch-BoxToHealthySpareProxy([string]$accName, [string]$failedReason = "", [bool]$deferProxiFyreSync = $false) {
    if (-not $accName -or ($env:ZIGP_TEST_MODE -eq "1" -and (-not $script:EnableProxyLogicInTestMode))) { return @{ Swapped = $false; NewProxy = "" } }
    $meta = Get-AccountMeta
    $entry = Ensure-AccountMetaEntry $meta $accName
    $oldRaw = [string]$entry.Proxy
    $oldHpRec = ""
    if ($oldRaw) {
        $oldSp = Parse-BoxProxySpec $oldRaw
        if ($oldSp.Mode -eq "PROXY") {
            $oldHp = "$($oldSp.Host):$($oldSp.Port)"
            $oldHpRec = $oldHp
            $script:BadProxiesSession[$oldHp] = [DateTime]::UtcNow
            $script:ProxyHealthCache[$oldSp.Raw] = @{
                At     = [DateTime]::UtcNow
                Result = @{ Ok = $false; Mode = "PROXY"; ExitIp = ""; Message = $(if ($failedReason) { $failedReason } else { "Failed" }) }
            }
        }
    }

    $poolPath = Join-Path $ConfigRoot "proxy_pool.txt"
    if (Test-Path $poolPath) {
        $usedHp = @{}
        foreach ($k in $meta.Keys) {
            if ($k -eq $accName) { continue }
            $enK = $meta[$k]
            if ($enK -and $enK.Proxy) {
                $spK = Parse-BoxProxySpec ([string]$enK.Proxy)
                if ($spK.Mode -eq "PROXY") { $usedHp["$($spK.Host):$($spK.Port)"] = $true }
            }
        }

        $lines = @(Get-Content -Path $poolPath -Encoding UTF8 -ErrorAction SilentlyContinue | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne "" -and (-not $_.StartsWith("#")) })
        $probedCnt = 0
        foreach ($candLn in $lines) {
            $spC = Parse-BoxProxySpec $candLn
            if ($spC.Mode -ne "PROXY") { continue }
            $hpC = "$($spC.Host):$($spC.Port)"
            if ($usedHp.ContainsKey($hpC)) { continue }
            if (Test-IsProxyEndpointQuarantined $hpC) { continue }

            $probedCnt++
            if ($probedCnt -gt 12) { break }
            $chkC = Test-BoxProxyQuickCached $candLn 30
            if ($chkC.Ok) {
                [void]$script:DisabledProxyBoxes.Remove($accName)
                if ($script:DisabledProxyRawByBox) { [void]$script:DisabledProxyRawByBox.Remove($accName) }
                $entry.Proxy = $candLn
                $meta[$accName] = $entry
                Save-AccountMeta $meta
                if (-not $script:BoxProxySwapAlerts) { $script:BoxProxySwapAlerts = @{} }
                $script:BoxProxySwapAlerts[$accName] = @{
                    OldHp  = $oldHpRec
                    NewHp  = $hpC
                    Reason = $failedReason
                    AtUtc  = [DateTime]::UtcNow
                }
                if (-not $deferProxiFyreSync) {
                    try { [void](Install-OrSyncProxiFyreService $false) } catch {}
                }
                return @{ Swapped = $true; NewProxy = $candLn; Scheme = $chkC.Scheme; DisplayShort = "$($chkC.Scheme)://$hpC" }
            } else {
                $script:BadProxiesSession[$hpC] = [DateTime]::UtcNow
            }
        }
    }

    # No healthy spare proxy found -> temporarily bypass proxy for ONLY this box (keeping ProxiFyre alive for other boxes!)
    if (-not $script:DisabledProxyBoxes) { $script:DisabledProxyBoxes = @{} }
    if (-not $script:DisabledProxyRawByBox) { $script:DisabledProxyRawByBox = @{} }
    $script:DisabledProxyBoxes[$accName] = [DateTime]::UtcNow
    $script:DisabledProxyRawByBox[$accName] = $oldRaw
    if (-not $deferProxiFyreSync) {
        try { [void](Install-OrSyncProxiFyreService $false) } catch {}
    }
    return @{ Swapped = $false; NewProxy = "" }
}

function Ensure-BatchProxiesReadyAndSynced([string[]]$targetBoxes) {
    if (-not $targetBoxes -or $targetBoxes.Count -eq 0) {
        return @{ Ok = $true; ActiveCount = 0; SyncMessage = ""; BypassedBoxes = @() }
    }
    if ($env:ZIGP_TEST_MODE -eq "1" -and (-not $script:EnableProxyLogicInTestMode)) { return }

    if (-not $script:DisabledProxyBoxes) { $script:DisabledProxyBoxes = @{} }
    if (-not $script:DisabledProxyRawByBox) { $script:DisabledProxyRawByBox = @{} }
    if (-not $script:LastBatchProxySyncedBoxes) { $script:LastBatchProxySyncedBoxes = @{} }

    $meta = Get-AccountMeta
    $toProbe = @()
    foreach ($bn in $targetBoxes) {
        if (-not $bn) { continue }
        if ($script:DisabledProxyBoxes.ContainsKey($bn)) {
            [void]$script:DisabledProxyBoxes.Remove($bn)
        }
        if ($script:DisabledProxyRawByBox.ContainsKey($bn)) {
            [void]$script:DisabledProxyRawByBox.Remove($bn)
        }
        $en = Ensure-AccountMetaEntry $meta $bn
        if ($en.Proxy) {
            $sp = Parse-BoxProxySpec ([string]$en.Proxy)
            if ($sp.Mode -eq "PROXY") { $toProbe += [string]$en.Proxy }
        }
    }

    $anyProxyActive = $false
    $anyDisabledOrSwapped = $false
    $activeProxyBoxCount = 0
    $bypassedBoxes = @()

    if ($toProbe.Count -gt 0) {
        # 1. Parallel probe all target proxies in native C# (0 PowerShell Runspace issues!)
        Resolve-BoxProxySchemesParallel $toProbe 180

        # 2. Pre-swap any dead proxies ONCE before any game window launches so ProxiFyre NEVER restarts mid-flight!
        foreach ($bn in $targetBoxes) {
            if (-not $bn) { continue }
            $metaCur = Get-AccountMeta
            $enCur = Ensure-AccountMetaEntry $metaCur $bn
            if (-not $enCur.Proxy) { continue }
            $spCur = Parse-BoxProxySpec ([string]$enCur.Proxy)
            if ($spCur.Mode -ne "PROXY") { continue }

            $chk = Test-BoxProxyQuickCached ([string]$enCur.Proxy) 180
            if ($chk.Ok) {
                $anyProxyActive = $true
                $activeProxyBoxCount++
            } else {
                $anyDisabledOrSwapped = $true
                $oldDisp = $spCur.DisplayShort
                $sw = Switch-BoxToHealthySpareProxy $bn $chk.Message $true
                if ($sw.Swapped) {
                    $anyProxyActive = $true
                    $activeProxyBoxCount++
                    if (Get-Command Write-AppLog -ErrorAction SilentlyContinue) {
                        Write-AppLog $bn ((U "\u26a0 Proxy c\u0169 [") + $oldDisp + (U "] l\u1ed7i (") + $chk.Message + (U ") -> \u0110\u00e3 t\u1ef1 \u0111\u1ed5i s\u1eb5n sang Proxy d\u1ef1 ph\u00f2ng [") + $sw.DisplayShort + "]!")
                    }
                } else {
                    $bypassedBoxes += $bn
                    if (Get-Command Write-AppLog -ErrorAction SilentlyContinue) {
                        Write-AppLog $bn ((U "\u26a0 Proxy [") + $oldDisp + (U "] l\u1ed7i (") + $chk.Message + (U ") & h\u1ebft Proxy d\u1ef1 ph\u00f2ng -> T\u1ea1m b\u1ecf qua Proxy cho Box n\u00e0y."))
                    }
                }
            }
        }
    }

    $needStaleCleanup = $false
    if ((-not $anyProxyActive) -and (-not $anyDisabledOrSwapped)) {
        if ($script:LastProxiFyreExportSig -or (@(Get-ProxiFyreProcessList).Count -gt 0)) {
            $needStaleCleanup = $true
        }
    }

    $syncOk = $true
    $syncMsg = ""
    if ($anyProxyActive -or $anyDisabledOrSwapped -or $needStaleCleanup) {
        try {
            $pfRes = Install-OrSyncProxiFyreService $false
            if ($pfRes) {
                $syncMsg = [string]$pfRes.Message
                if ($pfRes.NoProxyBoxes) {
                    $syncOk = $true
                    $activeProxyBoxCount = 0
                } elseif ($pfRes.Ok) {
                    $syncOk = $true
                } else {
                    $syncOk = $false
                }
            }
        } catch {
            $syncOk = $false
            $syncMsg = $_.Exception.Message
        }
    }

    $script:LastBatchProxySyncUtc = [DateTime]::UtcNow
    if ($null -eq $script:LastBatchProxySyncedBoxes -or (-not $script:LastBatchProxySyncedBoxes.IsSynchronized)) {
        $script:LastBatchProxySyncedBoxes = [hashtable]::Synchronized(@{})
    } else {
        $script:LastBatchProxySyncedBoxes.Clear()
    }
    foreach ($bn in $targetBoxes) {
        if ($bn) { $script:LastBatchProxySyncedBoxes[$bn] = $true }
    }

    return @{
        Ok            = $syncOk
        ActiveCount   = $activeProxyBoxCount
        SyncMessage   = $syncMsg
        BypassedBoxes = $bypassedBoxes
    }
}

function Test-BoxProxyConnection([string]$rawProxy) {
    $spec = Parse-BoxProxySpec $rawProxy
    if ($spec.Mode -eq "INVALID") {
        return @{
            Ok        = $false
            Mode      = "INVALID"
            ExitIp    = ""
            LatencyMs = 0
            Message   = (U "Sai \u0111\u1ecbnh d\u1ea1ng! Nh\u1eadp ip:port ho\u1eb7c ip:port:user:pass ho\u1eb7c bind:IP.")
        }
    }

    $curlExe = Join-Path $env:SystemRoot "System32\curl.exe"
    if (-not (Test-Path $curlExe)) { $curlExe = "curl.exe" }

    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    try {
        if ($spec.Mode -eq "PROXY") {
            $hpKey = "$($spec.Host):$($spec.Port)"
            $tryUrls = if ($spec.ExplicitScheme) {
                @(@{ Sc = $spec.Scheme; Url = $spec.CurlProxyUrl })
            } else {
                @(
                    @{ Sc = "socks5"; Url = $(if ($spec.Scheme -eq "socks5") { $spec.CurlProxyUrl } else { $spec.AltCurlUrl }) },
                    @{ Sc = "http";   Url = $(if ($spec.Scheme -eq "http") { $spec.CurlProxyUrl } else { $spec.AltCurlUrl }) }
                )
            }
            $code = 28
            foreach ($cand in $tryUrls) {
                $out = & $curlExe -s --max-time 6 -x $cand.Url "https://api.ipify.org" 2>&1
                $code = $LASTEXITCODE
                $ipText = if ($out) { ([string]($out -join "")).Trim() } else { "" }
                if ($code -eq 0 -and $ipText -match '^\d{1,3}(?:\.\d{1,3}){3}$') {
                    $sw.Stop()
                    $script:ProxyDetectedSchemeCache[$hpKey] = $cand.Sc
                    $modeTag = "$($cand.Sc)://$($spec.Host):$($spec.Port)"
                    return @{
                        Ok        = $true
                        Mode      = $spec.Mode
                        ExitIp    = $ipText
                        LatencyMs = [int]$sw.ElapsedMilliseconds
                        Message   = "OK -> IP: $ipText ($($sw.ElapsedMilliseconds) ms | $modeTag)"
                    }
                }
            }
            $sw.Stop()
            return @{
                Ok        = $false
                Mode      = $spec.Mode
                ExitIp    = ""
                LatencyMs = [int]$sw.ElapsedMilliseconds
                Message   = (U "Kh\u00f4ng k\u1ebft n\u1ed1i \u0111\u01b0\u1ee3c Proxy (curl code ") + "$code)."
            }
        }

        $argsList = @("-s", "--max-time", "8")
        if ($spec.Mode -eq "BIND") {
            $argsList += @("--interface", $spec.BindIp)
        }
        $argsList += "https://api.ipify.org"

        $out = & $curlExe @argsList 2>&1
        $code = $LASTEXITCODE
        $sw.Stop()
        $ipText = if ($out) { ([string]($out -join "")).Trim() } else { "" }
        if ($code -eq 0 -and $ipText -match '^\d{1,3}(?:\.\d{1,3}){3}$') {
            $modeTag = if ($spec.Mode -eq "NONE") { (U "M\u1ea1ng g\u1ed1c") } else { $spec.DisplayShort }
            return @{
                Ok        = $true
                Mode      = $spec.Mode
                ExitIp    = $ipText
                LatencyMs = [int]$sw.ElapsedMilliseconds
                Message   = "OK -> IP: $ipText ($($sw.ElapsedMilliseconds) ms | $modeTag)"
            }
        }
        return @{
            Ok        = $false
            Mode      = $spec.Mode
            ExitIp    = ""
            LatencyMs = [int]$sw.ElapsedMilliseconds
            Message   = (U "Kh\u00f4ng k\u1ebft n\u1ed1i \u0111\u01b0\u1ee3c Proxy (curl code ") + "$code)."
        }
    } catch {
        $sw.Stop()
        return @{
            Ok        = $false
            Mode      = $spec.Mode
            ExitIp    = ""
            LatencyMs = [int]$sw.ElapsedMilliseconds
            Message   = (U "L\u1ed7i ki\u1ec3m tra Proxy: ") + $_.Exception.Message
        }
    }
}

function Test-BoxProxyConnectionAsync {
    param(
        [string]$RawProxy,
        [scriptblock]$OnComplete = $null,
        [System.Windows.Forms.Control]$Control = $null,
        [string]$TaskKey = "ProxyTestSingle"
    )
    $shouldSync = if (Test-Path function:Test-ZigpShouldRunSync) { Test-ZigpShouldRunSync } else { ($env:ZIGP_TEST_MODE -eq "1") }
    if ($shouldSync -or (-not (Test-Path function:Invoke-ZigpAsyncOrSync))) {
        $resSync = Test-BoxProxyConnection $RawProxy
        if ($OnComplete) { try { & $OnComplete $resSync } catch {} }
        return $resSync
    }

    $spec = Parse-BoxProxySpec $RawProxy
    if ($spec.Mode -eq "INVALID") {
        $invRes = @{
            Ok        = $false
            Mode      = "INVALID"
            ExitIp    = ""
            LatencyMs = 0
            Message   = (U "Sai \u0111\u1ecbnh d\u1ea1ng! Nh\u1eadp ip:port ho\u1eb7c ip:port:user:pass ho\u1eb7c bind:IP.")
        }
        if ($OnComplete) { try { & $OnComplete $invRes } catch {} }
        return $invRes
    }

    $curlExe = Join-Path $env:SystemRoot "System32\curl.exe"
    if (-not [System.IO.File]::Exists($curlExe)) { $curlExe = "curl.exe" }

    $accNames = [string[]]@("__SINGLE__")
    $modes = [string[]]@([string]$spec.Mode)
    $bindIps = [string[]]@($(if ($spec.BindIp) { [string]$spec.BindIp } else { "" }))
    $displayShorts = [string[]]@($(if ($spec.DisplayShort) { [string]$spec.DisplayShort } else { "" }))
    $hpKey = if ($spec.Mode -eq "PROXY") { "$($spec.Host):$($spec.Port)" } else { "" }
    $hpKeys = [string[]]@($hpKey)
    $u1 = ""; $s1 = ""; $u2 = ""; $s2 = ""
    if ($spec.Mode -eq "PROXY") {
        if ($spec.ExplicitScheme) {
            $u1 = [string]$spec.CurlProxyUrl
            $s1 = [string]$spec.Scheme
        } else {
            $s1 = "socks5"
            $u1 = if ($spec.Scheme -eq "socks5") { [string]$spec.CurlProxyUrl } else { [string]$spec.AltCurlUrl }
            $s2 = "http"
            $u2 = if ($spec.Scheme -eq "http") { [string]$spec.CurlProxyUrl } else { [string]$spec.AltCurlUrl }
        }
    }
    $msgInvalid    = U "Sai \u0111\u1ecbnh d\u1ea1ng! Nh\u1eadp ip:port ho\u1eb7c ip:port:user:pass ho\u1eb7c bind:IP."
    $msgFailPrefix = U "Kh\u00f4ng k\u1ebft n\u1ed1i \u0111\u01b0\u1ee3c Proxy (curl code "
    $msgOrigNet    = U "M\u1ea1ng g\u1ed1c"

    if ($script:ProxyAsyncActiveIdByKey.ContainsKey($TaskKey)) {
        $prevS = [string]$script:ProxyAsyncActiveIdByKey[$TaskKey]
        if ($prevS -and $script:ProxyAsyncCallbacks.ContainsKey($prevS)) { [void]$script:ProxyAsyncCallbacks.Remove($prevS) }
        [void]$script:ProxyAsyncActiveIdByKey.Remove($TaskKey)
    }
    $cbId = $TaskKey + ":" + ([Guid]::NewGuid().ToString("N"))
    $script:ProxyAsyncActiveIdByKey[$TaskKey] = $cbId
    $script:ProxyAsyncCallbacks[$cbId] = @{ OnComplete = $OnComplete; TaskKey = $TaskKey; CreatedUtc = [DateTime]::UtcNow }

    $bgWork = [RoKSocksBridge]::CreateCheckExitIpsWork(
        $curlExe, $accNames, $modes, $bindIps, $displayShorts, $hpKeys,
        [string[]]@($u1), [string[]]@($s1), [string[]]@($u2), [string[]]@($s2),
        $msgInvalid, $msgFailPrefix, $msgOrigNet,
        $null, $null, $null, $cbId
    )
    $onSingleDone = {
        param($payload)
        $cbKey = if ($payload -and $payload.CallbackId) { [string]$payload.CallbackId } else { "" }
        $rawOut = if ($payload -and ($payload -is [hashtable]) -and $payload.ContainsKey("Results")) { $payload.Results } else { $payload }
        $stEntry = $null
        if ($cbKey -and $script:ProxyAsyncCallbacks.ContainsKey($cbKey)) {
            $stEntry = $script:ProxyAsyncCallbacks[$cbKey]
            [void]$script:ProxyAsyncCallbacks.Remove($cbKey)
        }
        if ($stEntry -and $stEntry.TaskKey -and $script:ProxyAsyncActiveIdByKey.ContainsKey($stEntry.TaskKey)) {
            if ([string]$script:ProxyAsyncActiveIdByKey[$stEntry.TaskKey] -eq $cbKey) {
                [void]$script:ProxyAsyncActiveIdByKey.Remove($stEntry.TaskKey)
            }
        }
        $r0 = if ($rawOut -and @($rawOut).Count -gt 0) { @($rawOut)[0] } else { @{ Ok = $false; Mode = "INVALID"; ExitIp = ""; LatencyMs = 0; Message = "Empty result" } }
        if ($r0.Ok -and $r0.DetectedSc -and $r0.HpKey) {
            $script:ProxyDetectedSchemeCache[$r0.HpKey] = $r0.DetectedSc
        }
        if ($stEntry -and $stEntry.OnComplete) {
            try { & $stEntry.OnComplete $r0 } catch {}
        }
    }
    [void](Invoke-ZigpAsyncOrSync -Key $TaskKey -BackgroundWork $bgWork -OnComplete $onSingleDone -Control $Control -ReplacePending)
    return $null
}

function Export-BoxesProxifierProfile([string]$outPath) {
    $meta = Get-AccountMeta
    $dirs = @(Get-ChildItem -Path $AccountsRoot -Directory -ErrorAction SilentlyContinue | Sort-Object {
        if ($_.Name -match '(\d+)$') { [int]$matches[1] } else { 9999 }
    })

    $proxyXml = New-Object System.Text.StringBuilder
    $ruleXml  = New-Object System.Text.StringBuilder

    [void]$ruleXml.AppendLine('    <Rule enabled="true">')
    [void]$ruleXml.AppendLine('      <Name>Localhost</Name>')
    [void]$ruleXml.AppendLine('      <Targets>localhost; 127.0.0.1; %ComputerName%; ::1</Targets>')
    [void]$ruleXml.AppendLine('      <Action type="Direct" />')
    [void]$ruleXml.AppendLine('    </Rule>')

    $nextId = 101
    $count  = 0
    $toProbe = @()
    foreach ($d in $dirs) {
        $enProbe = Ensure-AccountMetaEntry $meta $d.Name
        if ($enProbe.Proxy) { $toProbe += [string]$enProbe.Proxy }
    }
    if ($toProbe.Count -gt 1) { Resolve-BoxProxySchemesParallel $toProbe }
    foreach ($d in $dirs) {
        $accName = $d.Name
        $entry   = Ensure-AccountMetaEntry $meta $accName
        $spec    = Parse-BoxProxySpec $entry.Proxy
        if ($spec.Mode -ne "PROXY") { continue }
        $hc = Test-BoxProxyQuickCached $entry.Proxy
        $spec = Parse-BoxProxySpec $entry.Proxy

        $pxType  = if ($spec.Scheme -eq "http") { "HTTPS" } else { "SOCKS5" }
        $addrEsc = [System.Security.SecurityElement]::Escape($spec.Host)
        $pxId    = $nextId
        $nextId++
        $count++

        [void]$proxyXml.AppendLine("    <Proxy id=`"$pxId`" type=`"$pxType`">")
        [void]$proxyXml.AppendLine("      <Address>$addrEsc</Address>")
        [void]$proxyXml.AppendLine("      <Port>$($spec.Port)</Port>")
        [void]$proxyXml.AppendLine("      <Options>0</Options>")
        if ($spec.User) {
            $uEsc = [System.Security.SecurityElement]::Escape($spec.User)
            $pEsc = [System.Security.SecurityElement]::Escape($spec.Pass)
            [void]$proxyXml.AppendLine('      <Authentication enabled="true">')
            [void]$proxyXml.AppendLine("        <Username>$uEsc</Username>")
            [void]$proxyXml.AppendLine("        <Password>$pEsc</Password>")
            [void]$proxyXml.AppendLine('      </Authentication>')
        }
        [void]$proxyXml.AppendLine('    </Proxy>')

        $exePath  = [System.Security.SecurityElement]::Escape((Join-Path $d.FullName "MASS.exe"))
        $profGlob = [System.Security.SecurityElement]::Escape((Join-Path $d.FullName "Profile\*"))
        $ruleName = [System.Security.SecurityElement]::Escape("RoK $accName ($($spec.Host):$($spec.Port))")

        [void]$ruleXml.AppendLine('    <Rule enabled="true">')
        [void]$ruleXml.AppendLine("      <Name>$ruleName</Name>")
        [void]$ruleXml.AppendLine("      <Applications>`"$exePath`"; `"$profGlob`"</Applications>")
        [void]$ruleXml.AppendLine("      <Action type=`"Proxy`">$pxId</Action>")
        [void]$ruleXml.AppendLine('    </Rule>')
    }

    [void]$ruleXml.AppendLine('    <Rule enabled="true">')
    [void]$ruleXml.AppendLine('      <Name>Default</Name>')
    [void]$ruleXml.AppendLine('      <Action type="Direct" />')
    [void]$ruleXml.AppendLine('    </Rule>')

    $fullXml = @"
<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<ProxifierProfile version="102" platform="Windows" product_id="0" product_minver="400">
  <Options>
    <Resolve>
      <AutoModeDetection enabled="true" />
      <ViaProxy enabled="true" />
      <ExclusionList OnlyFromListMode="false">%ComputerName%; localhost; *.local</ExclusionList>
    </Resolve>
    <Encryption mode="basic" />
    <ConnectionLoopDetection enabled="true" resolve="true" />
    <HandleDirectConnections enabled="false" />
    <HttpProxiesSupport enabled="true" />
  </Options>
  <ProxyList>
$($proxyXml.ToString().TrimEnd())
  </ProxyList>
  <ChainList />
  <RuleList>
$($ruleXml.ToString().TrimEnd())
  </RuleList>
</ProxifierProfile>
"@
    $parentDir = Split-Path -Parent $outPath
    if ($parentDir -and (-not [System.IO.Directory]::Exists($parentDir))) {
        New-Item -ItemType Directory -Path $parentDir -Force | Out-Null
    }
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    $needWritePpx = $true
    if ([System.IO.File]::Exists($outPath)) {
        try {
            $oldPpx = [System.IO.File]::ReadAllText($outPath, $utf8NoBom)
            if ($oldPpx -eq $fullXml) { $needWritePpx = $false }
        } catch {}
    }
    if ($needWritePpx) {
        [System.IO.File]::WriteAllText($outPath, $fullXml, $utf8NoBom)
    }
    return @{ Count = $count; Path = $outPath }
}

function Export-BoxesProxiFyreConfig([string]$outPath) {
    $meta = Get-AccountMeta
    $dirs = @(Get-ChildItem -Path $AccountsRoot -Directory -ErrorAction SilentlyContinue | Sort-Object {
        if ($_.Name -match '(\d+)$') { [int]$matches[1] } else { 9999 }
    })

    $proxiesArr  = @()
    $firstRuleId = ""
    $firstBoxDir = ""
    $bridgeLines = @()
    $bridgePorts = @()
    $toProbeFyre = @()
    foreach ($d in $dirs) {
        if (Test-IsBoxProxyTemporarilyDisabled $d.Name) { continue }
        $enProbe = Ensure-AccountMetaEntry $meta $d.Name
        if ($enProbe.Proxy) { $toProbeFyre += [string]$enProbe.Proxy }
    }
    if ($toProbeFyre.Count -ge 1) { Resolve-BoxProxySchemesParallel $toProbeFyre 300 }
    foreach ($d in $dirs) {
        $accName = $d.Name
        if (Test-IsBoxProxyTemporarilyDisabled $accName) { continue }
        $entry   = Ensure-AccountMetaEntry $meta $accName
        $spec    = Parse-BoxProxySpec $entry.Proxy
        if ($spec.Mode -ne "PROXY") { continue }
        # Keep app-config.json 100% deterministic across per-box launches so ProxiFyre SHA-256 never fluctuates mid-flight!
        $spec = Parse-BoxProxySpec $entry.Proxy

        $ruleId  = "box_" + ($accName -replace '[^a-zA-Z0-9_]', '_')
        if (-not $firstRuleId) {
            $firstRuleId = $ruleId
            $firstBoxDir = $d.FullName
        }
        $boxName = $accName -replace '[^a-zA-Z0-9_]', '_'

        $epHostPort = "$($spec.Host):$($spec.Port)"
        $epUser     = if ($spec.User) { $spec.User } else { "" }
        $epPass     = if ($spec.Pass) { $spec.Pass } else { "" }
        # Route IPv4 TCP only: prevents ProxiFyre IPv6 local SYN-ACK spoofing (which breaks Happy Eyeballs on IPv6 ISP routers -> Error 2[-1])
        # and avoids sending unsupported SOCKS5 UDP ASSOCIATE to 4G/residential proxies.
        $supProtos  = @("TCP")
        $supFams    = @("IPv4")
        if ($spec.Scheme -eq "http") {
            $boxNum = if ($accName -match '(\d+)$') { [int]$matches[1] } else { ($proxiesArr.Count + 1) }
            $localSocksPort = 24800 + $boxNum
            $bridgeLines += "$localSocksPort|$($spec.Host)|$($spec.Port)|$epUser|$epPass"
            $bridgePorts += $localSocksPort
            $epHostPort = "127.0.0.1:$localSocksPort"
            $epUser     = ""
            $epPass     = ""
        }

        $ruleObj = [ordered]@{
            id                         = $ruleId
            appNames                   = @(
                ($d.FullName.TrimEnd('\') + "\"),
                ("\Sandbox\" + $env:USERNAME + "\" + $boxName + "\")
            )
            socks5ProxyEndpoint        = $epHostPort
            username                   = $epUser
            password                   = $epPass
            socks5Transport            = "TCP"
            tlsServerName              = ""
            tlsPinnedSha256            = ""
            tlsAllowInvalidCertificate = $false
            supportedProtocols         = $supProtos
            supportedAddressFamilies   = $supFams
        }
        $proxiesArr += [PSCustomObject]$ruleObj
    }

    $toolRoot = Split-Path -Parent $AccountsRoot
    $pxTools  = Join-Path $toolRoot "tools\proxifyre"
    $brTools  = Join-Path $toolRoot "tools\socks_bridge"
    # Keep tools\proxifyre free of extra .exe files so ProxiFyre EngineServiceInstallLocationPolicy stays clean!
    if (Test-Path $pxTools) {
        foreach ($legacyFn in @("RoKSocksBridgeDaemon.exe", "RoKSocksBridgeDaemon.ver", "RoKSocksBridgeDaemon.cs", "http_bridges.txt")) {
            $legPath = Join-Path $pxTools $legacyFn
            if (Test-Path $legPath) {
                try {
                    if ($legacyFn -eq "RoKSocksBridgeDaemon.exe" -and $env:ZIGP_TEST_MODE -ne "1") {
                        $legProcs = @(Get-Process -Name "RoKSocksBridgeDaemon" -ErrorAction SilentlyContinue | Where-Object { $_.Path -ieq $legPath })
                        foreach ($lp in $legProcs) {
                            try { $lp.Kill(); [void]$lp.WaitForExit(500) } catch {}
                        }
                    }
                    Remove-Item -LiteralPath $legPath -Force -ErrorAction SilentlyContinue
                } catch {}
            }
        }
    }
    if (-not (Test-Path $brTools)) {
        try { New-Item -ItemType Directory -Path $brTools -Force | Out-Null } catch {}
    }
    if ([System.IO.Directory]::Exists($brTools)) {
        $brFile = Join-Path $brTools "http_bridges.txt"
        $utf8NB = New-Object System.Text.UTF8Encoding($false)
        $brText = ($bridgeLines -join "`r`n")
        $needWriteBr = $true
        if ([System.IO.File]::Exists($brFile)) {
            try {
                $oldBrText = [System.IO.File]::ReadAllText($brFile, $utf8NB)
                if ($oldBrText -eq $brText) { $needWriteBr = $false }
            } catch {}
        }
        if ($needWriteBr) {
            [System.IO.File]::WriteAllText($brFile, $brText, $utf8NB)
        }
        $brExe = Join-Path $brTools "RoKSocksBridgeDaemon.exe"
        $normBrExe = try { [System.IO.Path]::GetFullPath($brExe) } catch { $brExe }
        $brVerFile = Join-Path $brTools "RoKSocksBridgeDaemon.ver"
        $curBrVer = "v5_isolated_bridge_hash_mtx"
        $diskBrVer = if ([System.IO.File]::Exists($brVerFile)) { try { ([System.IO.File]::ReadAllText($brVerFile, [System.Text.Encoding]::ASCII)).Trim() } catch { "" } } else { "" }
        if ($env:ZIGP_TEST_MODE -ne "1") {
            if (((-not [System.IO.File]::Exists($brExe)) -or ($diskBrVer -ne $curBrVer)) -and $script:BridgeCsSource) {
                try {
                    $oldBrProcs = @(Get-Process -Name "RoKSocksBridgeDaemon" -ErrorAction SilentlyContinue | Where-Object { $_.Path -and ([System.IO.Path]::GetFullPath($_.Path) -ieq $normBrExe) })
                    foreach ($obp in $oldBrProcs) {
                        try { $obp.Kill(); [void]$obp.WaitForExit(500) } catch {}
                    }
                    $csc = "C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
                    if (-not [System.IO.File]::Exists($csc)) { $csc = "C:\Windows\Microsoft.NET\Framework\v4.0.30319\csc.exe" }
                    $tmpCs = Join-Path $brTools "RoKSocksBridgeDaemon.cs"
                    [System.IO.File]::WriteAllText($tmpCs, $script:BridgeCsSource, $utf8NB)
                    & $csc /nologo /target:winexe /optimize+ "/out:$brExe" $tmpCs | Out-Null
                    Remove-Item $tmpCs -Force -ErrorAction SilentlyContinue
                    if ([System.IO.File]::Exists($brExe)) {
                        [System.IO.File]::WriteAllText($brVerFile, $curBrVer, [System.Text.Encoding]::ASCII)
                    }
                } catch {}
            }
            if ($bridgeLines.Count -gt 0 -and [System.IO.File]::Exists($brExe)) {
                $runBr = @(Get-Process -Name "RoKSocksBridgeDaemon" -ErrorAction SilentlyContinue | Where-Object { $_.Path -and ([System.IO.Path]::GetFullPath($_.Path) -ieq $normBrExe) })
                if ($runBr.Count -eq 0) {
                    [void](Start-Process -FilePath $brExe -ArgumentList "`"$brFile`"" -WorkingDirectory $brTools -WindowStyle Hidden -PassThru)
                }
                if ($bridgePorts.Count -gt 0) {
                    $bpArr = New-Object int[] $bridgePorts.Count
                    for ($bpi = 0; $bpi -lt $bridgePorts.Count; $bpi++) { $bpArr[$bpi] = [int]$bridgePorts[$bpi] }
                    [void]([RoKSocksBridge]::WaitForLocalPortsReady($bpArr, 2500))
                }
            }
        }
    }

    $cfgObj = [ordered]@{
        logLevel  = "Error"
        bypassLan = $true
        proxies   = $proxiesArr
        excludes  = @()
        dns       = [PSCustomObject]([ordered]@{
            mode           = "Direct"
            proxyId        = $firstRuleId
            serverOverride = $null
        })
    }
    $jsonText = ($cfgObj | ConvertTo-Json -Depth 6)
    $parentDir = Split-Path -Parent $outPath
    if ($parentDir -and (-not [System.IO.Directory]::Exists($parentDir))) {
        New-Item -ItemType Directory -Path $parentDir -Force | Out-Null
    }
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    $needWriteJson = $true
    if ([System.IO.File]::Exists($outPath)) {
        try {
            $oldJsonText = [System.IO.File]::ReadAllText($outPath, $utf8NoBom)
            if ($oldJsonText -eq $jsonText) { $needWriteJson = $false }
        } catch {}
    }
    if ($needWriteJson) {
        [System.IO.File]::WriteAllText($outPath, $jsonText, $utf8NoBom)
    }
    return @{ Count = $proxiesArr.Count; Path = $outPath; FirstBoxDir = $firstBoxDir }
}

function Resolve-BoxProxySchemesParallel([string[]]$rawProxies, [int]$ttlSeconds = 120) {
    if (-not $rawProxies -or $rawProxies.Count -eq 0 -or ($env:ZIGP_TEST_MODE -eq "1" -and (-not $script:EnableProxyLogicInTestMode))) { return }
    $now = [DateTime]::UtcNow
    $workItems = @()
    $seenRaw = @{}
    foreach ($rp in $rawProxies) {
        if (-not $rp) { continue }
        $spec = Parse-BoxProxySpec $rp
        if ($spec.Mode -ne "PROXY") { continue }
        if ($seenRaw.ContainsKey($spec.Raw)) { continue }
        $seenRaw[$spec.Raw] = $true
        $hpKey = "$($spec.Host):$($spec.Port)"
        if (Test-IsProxyEndpointQuarantined $hpKey) { continue }
        if ($script:ProxyHealthCache.ContainsKey($spec.Raw)) {
            $ce = $script:ProxyHealthCache[$spec.Raw]
            $effTtl = if ($ce.Result -and (-not $ce.Result.Ok)) { [Math]::Min(45, $ttlSeconds) } else { $ttlSeconds }
            if (($now - $ce.At).TotalSeconds -lt $effTtl) { continue }
        }
        $expSc = if ($spec.ExplicitScheme) { $spec.Scheme } else { "" }
        $workItems += @{ Raw = $spec.Raw; HpKey = $hpKey; Host = $spec.Host; Port = [int]$spec.Port; User = [string]$spec.User; Pass = [string]$spec.Pass; ExpSc = $expSc }
    }
    if ($workItems.Count -eq 0) { return }

    # Parallel in-process pure C# socket probes (0 PowerShell Runspace dependency, 0 curl.exe processes, finishes 20 proxies in < 2.2s!)
    try {
        $cnt = $workItems.Count
        $hostsArr = New-Object string[] $cnt
        $portsArr = New-Object int[] $cnt
        $usersArr = New-Object string[] $cnt
        $passArr  = New-Object string[] $cnt
        $schArr   = New-Object string[] $cnt
        for ($idx = 0; $idx -lt $cnt; $idx++) {
            $wi = $workItems[$idx]
            $hostsArr[$idx] = [string]$wi.Host
            $portsArr[$idx] = [int]$wi.Port
            $usersArr[$idx] = [string]$wi.User
            $passArr[$idx]  = [string]$wi.Pass
            $schArr[$idx]   = [string]$wi.ExpSc
        }
        $probeResults = [RoKSocksBridge]::ProbeManyParallel($hostsArr, $portsArr, $usersArr, $passArr, $schArr, 2400)
        for ($idx = 0; $idx -lt $cnt; $idx++) {
            $wi = $workItems[$idx]
            $pRes = if ($probeResults -and $idx -lt $probeResults.Length) { [string]$probeResults[$idx] } else { "ERR|EmptyResult" }
            if ($pRes -and $pRes.StartsWith("OK|")) {
                $detSc = $pRes.Substring(3).Trim()
                if ($detSc -eq "socks5" -or $detSc -eq "http") {
                    $script:ProxyDetectedSchemeCache[$wi.HpKey] = $detSc
                }
                $script:ProxyHealthCache[$wi.Raw] = @{
                    At     = [DateTime]::UtcNow
                    Result = @{ Ok = $true; Mode = "PROXY"; Scheme = $detSc; ExitIp = $wi.Host; Message = "OK ($detSc`://$($wi.HpKey))" }
                }
            } else {
                $errD = if ($pRes -and $pRes.StartsWith("ERR|")) { $pRes.Substring(4) } elseif ($pRes) { $pRes } else { "Timeout" }
                $script:ProxyHealthCache[$wi.Raw] = @{
                    At     = [DateTime]::UtcNow
                    Result = @{ Ok = $false; Mode = "PROXY"; ExitIp = ""; Message = (U "Proxy ch\u1ebft/h\u1ebft h\u1ea1n (") + "$errD)" }
                }
            }
        }
    } catch {
        foreach ($wi in $workItems) {
            [void](Test-BoxProxyQuickCached $wi.Raw $ttlSeconds)
        }
    }
}

function Test-AllBoxesProxyParallel {
    param(
        [array]$boxItems,
        [scriptblock]$onProgress = $null,
        [scriptblock]$onComplete = $null,
        [System.Windows.Forms.Control]$control = $null,
        [switch]$Async,
        [string]$TaskKey = "ProxyCheckAll"
    )
    if (-not $boxItems -or $boxItems.Count -eq 0) {
        if ($onComplete) {
            try { & $onComplete @() } catch {}
        }
        return @()
    }
    $curlExe = Join-Path $env:SystemRoot "System32\curl.exe"
    if (-not [System.IO.File]::Exists($curlExe)) { $curlExe = "curl.exe" }
    $msgInvalid    = U "Sai \u0111\u1ecbnh d\u1ea1ng! Nh\u1eadp ip:port ho\u1eb7c ip:port:user:pass ho\u1eb7c bind:IP."
    $msgFailPrefix = U "Kh\u00f4ng k\u1ebft n\u1ed1i \u0111\u01b0\u1ee3c Proxy (curl code "
    $msgOrigNet    = U "M\u1ea1ng g\u1ed1c"

    $shouldRunSync = if (Test-Path function:Test-ZigpShouldRunSync) { Test-ZigpShouldRunSync } else { ($env:ZIGP_TEST_MODE -eq "1") }
    $runAsyncMode = ($Async -or ($null -ne $onComplete)) -and (-not $shouldRunSync)

    if ($runAsyncMode -and (Test-Path function:Invoke-ZigpAsyncOrSync)) {
        if ($script:ProxyAsyncActiveIdByKey.ContainsKey($TaskKey)) {
            $prevId = [string]$script:ProxyAsyncActiveIdByKey[$TaskKey]
            if ($prevId -and $script:ProxyAsyncCallbacks.ContainsKey($prevId)) {
                [void]$script:ProxyAsyncCallbacks.Remove($prevId)
            }
            [void]$script:ProxyAsyncActiveIdByKey.Remove($TaskKey)
        }
        if ($script:ProxyAsyncCallbacks.Count -gt 64) {
            $cutoffPx = [DateTime]::UtcNow.AddMinutes(-2)
            foreach ($okKey in @($script:ProxyAsyncCallbacks.Keys)) {
                $oe = $script:ProxyAsyncCallbacks[$okKey]
                if ($null -eq $oe -or (-not $oe.CreatedUtc) -or $oe.CreatedUtc -lt $cutoffPx) {
                    [void]$script:ProxyAsyncCallbacks.Remove($okKey)
                }
            }
        }
        $cbId = $TaskKey + ":" + ([Guid]::NewGuid().ToString("N"))
        $progQueue = if ($onProgress) { New-Object 'System.Collections.Concurrent.ConcurrentQueue[int[]]' } else { $null }
        if ($null -ne $progQueue) {
            if ($null -eq $script:ProxySharedProgTimer -and ("System.Windows.Forms.Timer" -as [type])) {
                try {
                    $script:ProxySharedProgTimer = New-Object System.Windows.Forms.Timer
                    $script:ProxySharedProgTimer.Interval = 35
                    $script:ProxySharedProgTimer.Add_Tick({
                        try {
                            if ("RoKAsyncEngine" -as [type]) { [RoKAsyncEngine]::PostToUi($null, $script:ProxyProgDrainAction) }
                            else { & $script:ProxyProgDrainAction }
                        } catch {}
                    })
                } catch { $script:ProxySharedProgTimer = $null }
            }
            if ($script:ProxySharedProgTimer) { $script:ProxySharedProgTimer.Start() }
        }
        $script:ProxyAsyncActiveIdByKey[$TaskKey] = $cbId
        $script:ProxyAsyncCallbacks[$cbId] = @{
            OnComplete = $onComplete
            OnProgress = $onProgress
            BoxItems   = $boxItems
            ProgQueue  = $progQueue
            ProgTimer  = $null
            TaskKey    = $TaskKey
            Done       = $false
            CreatedUtc = [DateTime]::UtcNow
        }
        $bgWork = [RoKSocksBridge]::CreateCheckExitIpsFromItemsWork(
            $curlExe, [object[]]$boxItems, $script:ProxyDetectedSchemeCache,
            $msgInvalid, $msgFailPrefix, $msgOrigNet,
            $progQueue, $cbId
        )
        $onDoneWrapper = {
            param($payload)
            $cbKey = if ($payload -and $payload.CallbackId) { [string]$payload.CallbackId } else { "" }
            $rawOut = if ($payload -and ($payload -is [hashtable]) -and $payload.ContainsKey("Results")) { $payload.Results } else { $payload }
            $cbEntry = $null
            if ($cbKey -and $script:ProxyAsyncCallbacks.ContainsKey($cbKey)) {
                $cbEntry = $script:ProxyAsyncCallbacks[$cbKey]
                $cbEntry.Done = $true
                [void]$script:ProxyAsyncCallbacks.Remove($cbKey)
            }
            if ($cbEntry -and $cbEntry.TaskKey -and $script:ProxyAsyncActiveIdByKey.ContainsKey($cbEntry.TaskKey)) {
                if ([string]$script:ProxyAsyncActiveIdByKey[$cbEntry.TaskKey] -eq $cbKey) {
                    [void]$script:ProxyAsyncActiveIdByKey.Remove($cbEntry.TaskKey)
                }
            }
            if ($cbEntry -and $cbEntry.ProgTimer) {
                try { $cbEntry.ProgTimer.Stop(); $cbEntry.ProgTimer.Dispose() } catch {}
            }
            if ($script:ProxySharedProgTimer -and $script:ProxyAsyncCallbacks.Count -eq 0) {
                try { $script:ProxySharedProgTimer.Stop() } catch {}
            }
            if ($cbEntry -and $cbEntry.ProgQueue -and $cbEntry.OnProgress) {
                $pairRem = $null
                while ($cbEntry.ProgQueue.TryDequeue([ref]$pairRem)) {
                    if ($pairRem -and $pairRem.Length -ge 2) {
                        try { & $cbEntry.OnProgress ([int]$pairRem[0]) ([int]$pairRem[1]) } catch {}
                    }
                }
            }
            $resultsByAcc = @{}
            if ($rawOut) {
                foreach ($r in @($rawOut)) {
                    if ($null -eq $r) { continue }
                    if ($r.Ok -and $r.DetectedSc -and $r.HpKey) {
                        $script:ProxyDetectedSchemeCache[$r.HpKey] = $r.DetectedSc
                    }
                    if ($r.AccName) { $resultsByAcc[[string]$r.AccName] = $r }
                }
            }
            $orderedOut = @()
            $uItems = if ($cbEntry -and $cbEntry.BoxItems) { $cbEntry.BoxItems } else { @() }
            foreach ($bi in $uItems) {
                if ($resultsByAcc.ContainsKey($bi.AccName)) {
                    $orderedOut += $resultsByAcc[$bi.AccName]
                }
            }
            if ($cbEntry -and $cbEntry.OnComplete) {
                try { & $cbEntry.OnComplete $orderedOut } catch {}
            }
        }

        [void](Invoke-ZigpAsyncOrSync -Key $TaskKey -BackgroundWork $bgWork -OnComplete $onDoneWrapper -Control $control -ReplacePending)
        return @()
    }

    $cnt = $boxItems.Count
    $accNames      = New-Object string[] $cnt
    $modes         = New-Object string[] $cnt
    $bindIps       = New-Object string[] $cnt
    $displayShorts = New-Object string[] $cnt
    $hpKeys        = New-Object string[] $cnt
    $tryUrl1       = New-Object string[] $cnt
    $trySc1        = New-Object string[] $cnt
    $tryUrl2       = New-Object string[] $cnt
    $trySc2        = New-Object string[] $cnt
    $prepped       = New-Object System.Collections.Generic.List[hashtable] $cnt

    for ($i = 0; $i -lt $cnt; $i++) {
        $bi = $boxItems[$i]
        $accN = [string]$bi.AccName
        $sp = Parse-BoxProxySpec $bi.Proxy
        $accNames[$i]      = $accN
        $modes[$i]         = [string]$sp.Mode
        $bindIps[$i]       = if ($sp.BindIp) { [string]$sp.BindIp } else { "" }
        $displayShorts[$i] = if ($sp.DisplayShort) { [string]$sp.DisplayShort } else { "" }
        $hpKey = ""
        $u1 = ""; $s1 = ""; $u2 = ""; $s2 = ""
        if ($sp.Mode -eq "PROXY") {
            $hpKey = "$($sp.Host):$($sp.Port)"
            if ($sp.ExplicitScheme) {
                $u1 = [string]$sp.CurlProxyUrl
                $s1 = [string]$sp.Scheme
            } else {
                $s1 = "socks5"
                $u1 = if ($sp.Scheme -eq "socks5") { [string]$sp.CurlProxyUrl } else { [string]$sp.AltCurlUrl }
                $s2 = "http"
                $u2 = if ($sp.Scheme -eq "http") { [string]$sp.CurlProxyUrl } else { [string]$sp.AltCurlUrl }
            }
        }
        $hpKeys[$i]  = $hpKey
        $tryUrl1[$i] = $u1
        $trySc1[$i]  = $s1
        $tryUrl2[$i] = $u2
        $trySc2[$i]  = $s2
        [void]$prepped.Add(@{ AccName = $accN; Proxy = $bi.Proxy; Spec = $sp; HpKey = $hpKey })
    }

    $resultsByAcc = @{}
    $progQueue = $null
    try {
        $tokenNone = [System.Threading.CancellationToken]::None
        $rawResults = $null
        if ($onProgress) {
            $progQueue = New-Object 'System.Collections.Concurrent.BlockingCollection[int[]]'
            $workTask = [System.Threading.Tasks.Task[hashtable[]]]::Run([System.Func[hashtable[]]]{
                [RoKSocksBridge]::CheckExitIpsParallel(
                    $curlExe, $accNames, $modes, $bindIps, $displayShorts, $hpKeys,
                    $tryUrl1, $trySc1, $tryUrl2, $trySc2,
                    $msgInvalid, $msgFailPrefix, $msgOrigNet,
                    $progQueue, $null, $null, $tokenNone
                )
            })
            foreach ($pPair in $progQueue.GetConsumingEnumerable()) {
                if ($pPair -and $pPair.Length -ge 2) {
                    try { & $onProgress $pPair[0] $pPair[1] } catch {}
                }
            }
            $rawResults = $workTask.GetAwaiter().GetResult()
        } else {
            $rawResults = [RoKSocksBridge]::CheckExitIpsParallel(
                $curlExe, $accNames, $modes, $bindIps, $displayShorts, $hpKeys,
                $tryUrl1, $trySc1, $tryUrl2, $trySc2,
                $msgInvalid, $msgFailPrefix, $msgOrigNet,
                $null, $null, $null, $tokenNone
            )
        }
        if ($rawResults) {
            foreach ($r in $rawResults) {
                if ($null -eq $r) { continue }
                if ($r.Ok -and $r.DetectedSc -and $r.HpKey) {
                    $script:ProxyDetectedSchemeCache[$r.HpKey] = $r.DetectedSc
                }
                if ($r.AccName) { $resultsByAcc[[string]$r.AccName] = $r }
            }
        }
    } catch {
        $seqDone = 0
        foreach ($pi in $prepped) {
            $seqDone++
            $rSeq = Test-BoxProxyConnection $pi.Proxy
            if ($rSeq -is [hashtable]) { $rSeq["AccName"] = $pi.AccName }
            elseif ($null -ne $rSeq) { $rSeq | Add-Member -NotePropertyName "AccName" -NotePropertyValue $pi.AccName -Force }
            $resultsByAcc[$pi.AccName] = $rSeq
            if ($onProgress) { try { & $onProgress $seqDone $prepped.Count } catch {} }
        }
    } finally {
        if ($progQueue) { try { $progQueue.Dispose() } catch {} }
    }

    $orderedOut = @()
    foreach ($bi in $boxItems) {
        if ($resultsByAcc.ContainsKey($bi.AccName)) {
            $orderedOut += $resultsByAcc[$bi.AccName]
        } else {
            $rFallback = Test-BoxProxyConnection $bi.Proxy
            if ($rFallback -is [hashtable]) { $rFallback["AccName"] = $bi.AccName }
            elseif ($null -ne $rFallback) { $rFallback | Add-Member -NotePropertyName "AccName" -NotePropertyValue $bi.AccName -Force }
            $orderedOut += $rFallback
        }
    }
    if ($onComplete) {
        try { & $onComplete $orderedOut } catch {}
    }
    return $orderedOut
}

function Expand-ProxyPoolInputLines([string[]]$inputLines, [bool]$allowUrlFetch = $true) {
    $validPool = @()
    $invalidLines = @()
    $seenKeys = @{}

    foreach ($rawLn in $inputLines) {
        if ($null -eq $rawLn) { continue }
        $ln = $rawLn.Trim()
        if ($ln -eq "" -or $ln.StartsWith("#")) { continue }

        if ($ln -match '^Acc_\d+\s*\|\s*(.*)$') {
            $ln = $matches[1].Trim()
            if ($ln -eq "" -or $ln -eq "Local") { continue }
        }

        if ($allowUrlFetch -and $ln -match '^(?i)https?://\S+$' -and $ln -notmatch ':\d{2,5}(:|$)') {
            $curlBin = Join-Path $env:SystemRoot "System32\curl.exe"
            if (-not (Test-Path $curlBin)) { $curlBin = "curl.exe" }
            $tmpDl = Join-Path $AccountsRoot "proxy_dl_tmp.txt"
            & $curlBin -sL --max-time 12 $ln -o $tmpDl 2>$null
            if (Test-Path $tmpDl) {
                $dlLines = @(Get-Content -Path $tmpDl -Encoding UTF8 -ErrorAction SilentlyContinue | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne "" -and (-not $_.StartsWith("#")) })
                Remove-Item -Path $tmpDl -Force -ErrorAction SilentlyContinue
                foreach ($dl in $dlLines) {
                    $spDl = Parse-BoxProxySpec $dl
                    if ($spDl.Mode -eq "PROXY" -or $spDl.Mode -eq "BIND") {
                        $dedupKey = if ($spDl.Mode -eq "PROXY") { "$($spDl.Host):$($spDl.Port)" } else { "bind:$($spDl.BindIp)" }
                        if (-not $seenKeys.ContainsKey($dedupKey)) {
                            $seenKeys[$dedupKey] = $true
                            $validPool += $dl
                        }
                    }
                }
            } else {
                $invalidLines += $ln
            }
            continue
        }

        $sp = Parse-BoxProxySpec $ln
        if ($sp.Mode -eq "PROXY" -or $sp.Mode -eq "BIND") {
            $dedupKey = if ($sp.Mode -eq "PROXY") { "$($sp.Host):$($sp.Port)" } else { "bind:$($sp.BindIp)" }
            if (-not $seenKeys.ContainsKey($dedupKey)) {
                $seenKeys[$dedupKey] = $true
                $validPool += $ln
            }
        } elseif ($sp.Mode -eq "INVALID") {
            $invalidLines += $ln
        }
    }

    return @{
        ValidPool    = $validPool
        InvalidLines = $invalidLines
    }
}

function Get-SavedProxyPoolLines {
    $poolPath = Join-Path $ConfigRoot "proxy_pool.txt"
    $collected = @()
    $seen = @{}
    if (Test-Path $poolPath) {
        $diskLines = @(Get-Content -Path $poolPath -Encoding UTF8 -ErrorAction SilentlyContinue | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne "" -and (-not $_.StartsWith("#")) })
        foreach ($ln in $diskLines) {
            $sp = Parse-BoxProxySpec $ln
            if ($sp.Mode -eq "PROXY" -or $sp.Mode -eq "BIND") {
                $dk = if ($sp.Mode -eq "PROXY") { "$($sp.Host):$($sp.Port)" } else { "bind:$($sp.BindIp)" }
                if (-not $seen.ContainsKey($dk)) {
                    $seen[$dk] = $true
                    $collected += $ln
                }
            }
        }
    }
    $meta = Get-AccountMeta
    $dirs = @(Get-ChildItem -Path $AccountsRoot -Directory -ErrorAction SilentlyContinue | Sort-Object {
        if ($_.Name -match '(\d+)$') { [int]$matches[1] } else { 9999 }
    })
    foreach ($d in $dirs) {
        $en = Ensure-AccountMetaEntry $meta $d.Name
        if ($en.Proxy -and $en.Proxy -ne "Local") {
            $sp = Parse-BoxProxySpec $en.Proxy
            if ($sp.Mode -eq "PROXY" -or $sp.Mode -eq "BIND") {
                $dk = if ($sp.Mode -eq "PROXY") { "$($sp.Host):$($sp.Port)" } else { "bind:$($sp.BindIp)" }
                if (-not $seen.ContainsKey($dk)) {
                    $seen[$dk] = $true
                    $collected += [string]$en.Proxy
                }
            }
        }
    }
    return $collected
}

function Save-ProxyPoolLines([string[]]$poolLines) {
    $poolPath = Join-Path $ConfigRoot "proxy_pool.txt"
    $parentDir = Split-Path -Parent $poolPath
    if ($parentDir -and (-not (Test-Path $parentDir))) {
        New-Item -ItemType Directory -Path $parentDir -Force | Out-Null
    }
    $utf8NB = New-Object System.Text.UTF8Encoding($false)
    if ($poolLines -and $poolLines.Count -gt 0) {
        [System.IO.File]::WriteAllText($poolPath, (($poolLines -join "`r`n") + "`r`n"), $utf8NB)
    } else {
        [System.IO.File]::WriteAllText($poolPath, "", $utf8NB)
    }
}

function Build-AutoSplitProxyLines([string[]]$poolLines, [string[]]$boxNames, [bool]$wrapAround = $false) {
    $outLines = @()
    $assignedCnt = 0
    $pCount = if ($poolLines) { $poolLines.Count } else { 0 }
    for ($i = 0; $i -lt $boxNames.Count; $i++) {
        $bName = $boxNames[$i]
        $px = ""
        if ($i -lt $pCount) {
            $px = $poolLines[$i]
            $assignedCnt++
        } elseif ($wrapAround -and $pCount -gt 0) {
            $px = $poolLines[$i % $pCount]
            $assignedCnt++
        }
        $outLines += "$bName|$px"
    }
    $spareCnt = if ($pCount -gt $boxNames.Count) { ($pCount - $boxNames.Count) } else { 0 }
    return @{
        MapLines      = $outLines
        PoolCount     = $pCount
        AssignedCount = $assignedCnt
        TotalBoxes    = $boxNames.Count
        SpareCount    = $spareCnt
    }
}

function Get-NextUnusedPoolProxy($meta = $null, [string[]]$ExtraUsedProxies = @(), [bool]$RoundRobinFallback = $false) {
    $poolPath = Join-Path $ConfigRoot "proxy_pool.txt"
    if (-not [System.IO.File]::Exists($poolPath)) { return "" }

    $usageCounts = @{}
    $addUsage = {
        param([string]$rawPx)
        if (-not $rawPx) { return }
        $sp = Parse-BoxProxySpec $rawPx
        if ($sp.Mode -eq "PROXY") {
            $hp = "$($sp.Host):$($sp.Port)"
            $curCnt = if ($usageCounts.ContainsKey($hp)) { [int]$usageCounts[$hp] } else { 0 }
            $usageCounts[$hp] = $curCnt + 1
        } elseif ($sp.Mode -eq "BIND") {
            $bk = "bind:$($sp.BindIp)"
            $curCnt = if ($usageCounts.ContainsKey($bk)) { [int]$usageCounts[$bk] } else { 0 }
            $usageCounts[$bk] = $curCnt + 1
        }
    }

    if ($null -ne $meta) {
        foreach ($k in $meta.Keys) {
            $entry = $meta[$k]
            if ($null -ne $entry -and $entry.Proxy) {
                & $addUsage ([string]$entry.Proxy)
            }
        }
    }
    foreach ($ep in @($ExtraUsedProxies)) {
        if ($ep) { & $addUsage ([string]$ep) }
    }

    $poolStamp = if ("RoKWin32" -as [type]) { [RoKWin32]::GetFileStampFast($poolPath) } else { try { [string][System.IO.File]::GetLastWriteTimeUtc($poolPath).Ticks } catch { "" } }
    if ($script:ProxyPoolFileCache.Path -ne $poolPath -or $script:ProxyPoolFileCache.Stamp -ne $poolStamp) {
        $parsedPool = @()
        try {
            $rawLines = [System.IO.File]::ReadAllLines($poolPath, [System.Text.Encoding]::UTF8)
            foreach ($rawLn in $rawLines) {
                $ln = if ($rawLn) { $rawLn.Trim() } else { "" }
                if (-not $ln -or $ln.StartsWith("#")) { continue }
                $sp = Parse-BoxProxySpec $ln
                if ($sp.Mode -eq "PROXY") {
                    $parsedPool += @{ Line = $ln; Key = "$($sp.Host):$($sp.Port)" }
                } elseif ($sp.Mode -eq "BIND") {
                    $parsedPool += @{ Line = $ln; Key = "bind:$($sp.BindIp)" }
                }
            }
        } catch {}
        $script:ProxyPoolFileCache = @{ Path = $poolPath; Stamp = $poolStamp; Entries = $parsedPool }
    }

    $poolEntries = @()
    foreach ($pe in $script:ProxyPoolFileCache.Entries) {
        $cnt = if ($usageCounts.ContainsKey($pe.Key)) { [int]$usageCounts[$pe.Key] } else { 0 }
        if ($cnt -eq 0) {
            return $pe.Line
        }
        $poolEntries += @{ Line = $pe.Line; Count = $cnt }
    }

    if ($RoundRobinFallback -and $poolEntries.Count -gt 0) {
        $best = $poolEntries[0]
        for ($i = 1; $i -lt $poolEntries.Count; $i++) {
            if ($poolEntries[$i].Count -lt $best.Count) {
                $best = $poolEntries[$i]
            }
        }
        return [string]$best.Line
    }
    return ""
}

$script:VerifiedProxiFyreFwPaths = [hashtable]::Synchronized(@{})

function Get-NdisrdServiceObj {
    return (Get-Service -Name "ndisrd" -ErrorAction SilentlyContinue)
}

function Get-ProxiFyreServiceObj {
    return (Get-Service -Name "ProxiFyreService" -ErrorAction SilentlyContinue)
}

function Test-ProxiFyreProcessAliveById([int]$targetPid) {
    if ($targetPid -le 0) { return $false }
    try {
        $p = [System.Diagnostics.Process]::GetProcessById($targetPid)
        return ($null -ne $p -and (-not $p.HasExited))
    } catch {
        return $false
    }
}

function Get-ProxiFyreProcessList {
    $procs = @(Get-Process -Name "ProxiFyre" -ErrorAction SilentlyContinue)
    if ($env:ZIGP_TEST_MODE -eq "1") {
        $toolRoot = if ($AccountsRoot) { Split-Path -Parent $AccountsRoot } else { "" }
        if ($toolRoot) {
            $normRoot = try { [System.IO.Path]::GetFullPath($toolRoot).TrimEnd('\') + "\" } catch { $toolRoot }
            return @($procs | Where-Object {
                try {
                    $_.Path -and ([System.IO.Path]::GetFullPath($_.Path)).StartsWith($normRoot, [System.StringComparison]::OrdinalIgnoreCase)
                } catch { $false }
            })
        }
        return @()
    }
    return $procs
}

function Stop-ProxiFyreProcessList($procs) {
    $arr = @($procs | Where-Object { $null -ne $_ })
    if ($arr.Count -eq 0) { return $true }
    if ($env:ZIGP_TEST_MODE -eq "1") { return $true }
    $allStopped = $true
    foreach ($p in $arr) {
        try {
            Stop-Process -Id $p.Id -Force -ErrorAction Stop
        } catch {
            $allStopped = $false
        }
    }
    return $allStopped
}

function Start-ProxiFyreDaemonProcess([string]$exePath, [string]$workDir) {
    if ($env:ZIGP_TEST_MODE -eq "1") { return $null }
    if (-not $exePath -or (-not (Test-Path -LiteralPath $exePath))) { return $null }
    return (Start-Process -FilePath $exePath -ArgumentList "--allow-not-admin" -WorkingDirectory $workDir -WindowStyle Hidden -PassThru)
}

function Invoke-ProxiFyreCurlProbe([string]$probeExe, [string]$targetUrl) {
    if ($env:ZIGP_TEST_MODE -eq "1") {
        return @{ ExitCode = 0; HttpCode = "200" }
    }
    $out = & $probeExe -4 -s -o NUL -w "%{http_code}" --connect-timeout 4 --max-time 6 $targetUrl 2>$null
    $ec = $LASTEXITCODE
    $hc = if ($null -ne $out) { ([string]($out -join "")).Trim() } else { "" }
    return @{ ExitCode = $ec; HttpCode = $hc }
}

function Invoke-ProxiFyreAdminElevation([string]$scriptPath) {
    if ($env:ZIGP_TEST_MODE -eq "1") { return $false }
    if (-not $scriptPath -or (-not (Test-Path -LiteralPath $scriptPath))) { return $false }
    try {
        Start-Process -FilePath "powershell.exe" -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$scriptPath`"" -Verb RunAs -WindowStyle Hidden -Wait -ErrorAction Stop
        return $true
    } catch {
        return $false
    }
}

function Test-ProxiFyreFirewallExplicitBlock([string]$pfExePath) {
    if (-not $pfExePath -or (-not (Test-Path -LiteralPath $pfExePath))) { return $false }
    if ($env:ZIGP_TEST_MODE -eq "1") { return $false }
    $normPath = [System.IO.Path]::GetFullPath($pfExePath)
    try {
        $fw = New-Object -ComObject HNetCfg.FwPolicy2
        $activeProfiles = [int]$fw.CurrentProfileTypes
        if ($activeProfiles -le 0 -or $activeProfiles -eq 2147483647) { $activeProfiles = 6 }
        $reqMask = ($activeProfiles -band 7)
        if ($reqMask -le 0) { $reqMask = 6 }
        foreach ($pt in @(1, 2, 4)) {
            if (($reqMask -band $pt) -ne 0) {
                try { if ($fw.BlockAllInboundTraffic($pt)) { return $true } } catch {}
            }
        }
        foreach ($r in $fw.Rules) {
            if (-not $r.Enabled) { continue }
            $app = [string]$r.ApplicationName
            if (-not $app) { continue }
            $appExpanded = [Environment]::ExpandEnvironmentVariables($app)
            if ($appExpanded -ieq $normPath -and [int]$r.Direction -eq 1 -and [int]$r.Action -eq 0) {
                return $true
            }
        }
    } catch {}
    return $false
}

function Test-ProxiFyreFirewallAllowed([string]$pfExePath) {
    if (-not $pfExePath -or (-not (Test-Path -LiteralPath $pfExePath))) { return $false }
    if ($env:ZIGP_TEST_MODE -eq "1" -and (-not $script:EnableProxyLogicInTestMode)) { return $true }
    $normPath = [System.IO.Path]::GetFullPath($pfExePath)
    if ($script:VerifiedProxiFyreFwPaths.ContainsKey($normPath)) { return $true }
    try {
        $fw = New-Object -ComObject HNetCfg.FwPolicy2
        $activeProfiles = [int]$fw.CurrentProfileTypes
        if ($activeProfiles -le 0 -or $activeProfiles -eq 2147483647) { $activeProfiles = 6 }
        $reqMask = ($activeProfiles -band 7)
        if ($reqMask -le 0) { $reqMask = 6 }
        foreach ($pt in @(1, 2, 4)) {
            if (($reqMask -band $pt) -ne 0) {
                try { if ($fw.BlockAllInboundTraffic($pt)) { return $false } } catch {}
            }
        }
        $hasTcpAllowAll = $false
        $coveredTcpProfiles = 0
        foreach ($r in $fw.Rules) {
            if (-not $r.Enabled) { continue }
            $app = [string]$r.ApplicationName
            if (-not $app) { continue }
            $appExpanded = [Environment]::ExpandEnvironmentVariables($app)
            if ($appExpanded -ieq $normPath) {
                if ([int]$r.Direction -eq 1) {
                    # Any enabled Inbound BLOCK rule (Action == 0) overrides Allow rules in Windows Firewall!
                    if ([int]$r.Action -eq 0) {
                        return $false
                    }
                    if ([int]$r.Action -eq 1) {
                        $proto = [int]$r.Protocol
                        if ($proto -eq 6 -or $proto -eq 256) {
                            $prof = [int]$r.Profiles
                            if ($prof -eq 2147483647) {
                                $coveredTcpProfiles = ($coveredTcpProfiles -bor 7)
                            } else {
                                $coveredTcpProfiles = ($coveredTcpProfiles -bor ($prof -band 7))
                            }
                        }
                    }
                }
            }
        }
        if (($coveredTcpProfiles -band $reqMask) -eq $reqMask) {
            $hasTcpAllowAll = $true
        }
        if ($hasTcpAllowAll) {
            $script:VerifiedProxiFyreFwPaths[$normPath] = $true
            return $true
        }
    } catch {}
    return $false
}

function Ensure-ProxiFyreFirewallAllowed([string]$pfExePath, [string]$toolsDir, [bool]$allowElevation = $false) {
    if (-not $pfExePath -or (-not (Test-Path -LiteralPath $pfExePath))) { return $false }
    if (Test-ProxiFyreFirewallAllowed $pfExePath) { return $true }
    $isAdmin = $false
    try {
        $curId = [System.Security.Principal.WindowsIdentity]::GetCurrent()
        $curPrinc = New-Object System.Security.Principal.WindowsPrincipal($curId)
        $isAdmin = $curPrinc.IsInRole([System.Security.Principal.WindowsBuiltInRole]::Administrator)
    } catch {}
    if ((-not $isAdmin) -and (-not $allowElevation)) {
        return $false
    }
    if ($env:ZIGP_TEST_MODE -eq "1" -and $isAdmin) {
        return $false
    }

    $normPf = [System.IO.Path]::GetFullPath($pfExePath)
    $toolRoot = Split-Path -Parent (Split-Path -Parent $toolsDir)
    $brExe = Join-Path $toolRoot "tools\socks_bridge\RoKSocksBridgeDaemon.exe"
    $fwPs1 = Join-Path $env:TEMP "zigp_apply_proxifyre_fw.ps1"
    $fwScript = @"
`$ErrorActionPreference = 'SilentlyContinue'
& netsh.exe advfirewall firewall delete rule name=all program="$normPf" | Out-Null
& netsh.exe advfirewall firewall delete rule name="Zigp ProxiFyre Engine (TCP-In)" | Out-Null
& netsh.exe advfirewall firewall delete rule name="Zigp ProxiFyre Engine (UDP-In)" | Out-Null
& netsh.exe advfirewall firewall add rule name="Zigp ProxiFyre Engine (TCP-In)" dir=in action=allow program="$normPf" protocol=TCP profile=any enable=yes | Out-Null
& netsh.exe advfirewall firewall add rule name="Zigp ProxiFyre Engine (UDP-In)" dir=in action=allow program="$normPf" protocol=UDP profile=any enable=yes | Out-Null
& netsh.exe advfirewall firewall add rule name="Zigp ProxiFyre Engine (Out)" dir=out action=allow program="$normPf" protocol=any profile=any enable=yes | Out-Null
if (Test-Path -LiteralPath "$brExe") {
    & netsh.exe advfirewall firewall delete rule name=all program="$brExe" | Out-Null
    & netsh.exe advfirewall firewall add rule name="Zigp RoKSocksBridge (TCP-In)" dir=in action=allow program="$brExe" protocol=TCP profile=any enable=yes | Out-Null
}
& taskkill.exe /F /IM ProxiFyre.exe 2>`$null | Out-Null
"@
    try {
        [System.IO.File]::WriteAllText($fwPs1, $fwScript, [System.Text.Encoding]::UTF8)
        if ($isAdmin) {
            & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $fwPs1 | Out-Null
        } else {
            [void](Invoke-ProxiFyreAdminElevation $fwPs1)
        }
    } catch {}
    finally {
        Remove-Item -LiteralPath $fwPs1 -Force -ErrorAction SilentlyContinue
    }
    [void]$script:VerifiedProxiFyreFwPaths.Remove($normPf)
    return (Test-ProxiFyreFirewallAllowed $normPf)
}

function Get-ProxiFyreEngineState {
    $proxifierProc = if ($env:ZIGP_TEST_MODE -eq "1") { $null } else { Get-Process -Name "Proxifier" -ErrorAction SilentlyContinue }
    $pfSvc         = Get-ProxiFyreServiceObj
    $pfProcs       = @(Get-ProxiFyreProcessList)
    $ndisSvc       = Get-NdisrdServiceObj
    $toolRoot      = Split-Path -Parent $AccountsRoot
    $pxTools       = Join-Path $toolRoot "tools\proxifyre"
    $pfExe         = Join-Path $pxTools "ProxiFyre.exe"
    $pfCfgLocal    = Join-Path $pxTools "app-config.json"
    $pfCfgProg     = "C:\Program Files\ProxiFyre\app-config.json"
    $stagedCfgPath = Join-Path $ConfigRoot "app-config.json"

    $svcRunning        = ($null -ne $pfSvc -and $pfSvc.Status -eq "Running")
    $procRunning       = ($pfProcs.Count -gt 0)
    $ndisRunning       = ($null -ne $ndisSvc -and $ndisSvc.Status -eq "Running")
    $exeAvailable      = (Test-Path -LiteralPath $pfExe)
    $fwAllowed         = if ($exeAvailable) { Test-ProxiFyreFirewallAllowed $pfExe } else { $false }
    $explicitFwBlocked = if ($exeAvailable) { Test-ProxiFyreFirewallExplicitBlock $pfExe } else { $false }

    $singleMatchingProc = $true
    if (-not $svcRunning) {
        if ($pfProcs.Count -ne 1) {
            $singleMatchingProc = $false
        } else {
            try {
                if ($pfProcs[0].Path -and ($pfProcs[0].Path -ine ([System.IO.Path]::GetFullPath($pfExe)))) {
                    $singleMatchingProc = $false
                }
            } catch {}
        }
    }

    $activeCfgPath = if ($svcRunning -and (Test-Path -LiteralPath $pfCfgProg)) { $pfCfgProg } else { $pfCfgLocal }
    $configFilesSynced = $false
    if ($singleMatchingProc -and (Test-Path -LiteralPath $activeCfgPath) -and (Test-Path -LiteralPath $stagedCfgPath)) {
        try {
            $h1 = (Get-FileHash -Path $activeCfgPath -Algorithm SHA256).Hash
            $h2 = (Get-FileHash -Path $stagedCfgPath -Algorithm SHA256).Hash
            $configFilesSynced = ($h1 -eq $h2)
        } catch {}
    }
    $cfgSynced = ($fwAllowed -and $configFilesSynced)

    return @{
        ProxifierRunning        = ($null -ne $proxifierProc)
        NdisInstalled           = ($null -ne $ndisSvc)
        NdisRunning             = $ndisRunning
        FirewallAllowed         = $fwAllowed
        ExplicitFirewallBlocked = $explicitFwBlocked
        ExeAvailable            = $exeAvailable
        ExePath                 = $pfExe
        ToolsDir                = $pxTools
        LocalCfgPath            = $pfCfgLocal
        ServiceInstalled        = ($null -ne $pfSvc)
        ServiceRunning          = ($svcRunning -or $procRunning)
        DaemonRunning           = $procRunning
        SvcOnlyRunning          = $svcRunning
        ConfigFilesSynced       = $configFilesSynced
        ConfigSynced            = $cfgSynced
    }
}

function Stop-ProxiFyreBackgroundDaemon([bool]$allowElevation = $false) {
    $procs = @(Get-ProxiFyreProcessList)
    if ($procs.Count -eq 0) { return $true }
    [void](Stop-ProxiFyreProcessList $procs)
    foreach ($p in $procs) {
        try {
            if ($p -is [System.Diagnostics.Process] -and (-not $p.HasExited)) {
                [void]$p.WaitForExit(300)
            }
        } catch {}
    }
    $rem = @(Get-ProxiFyreProcessList)
    if ($rem.Count -eq 0) { return $true }
    if (-not $allowElevation) {
        return $false
    }
    if ($env:ZIGP_TEST_MODE -ne "1") {
        try {
            Start-Process -FilePath "taskkill.exe" -ArgumentList "/F /IM ProxiFyre.exe" -Verb RunAs -WindowStyle Hidden -Wait -ErrorAction SilentlyContinue
        } catch {}
    }
    $remAfter = @(Get-ProxiFyreProcessList)
    return ($remAfter.Count -eq 0)
}

$script:VerifiedProxiFyreLivePid = 0
$script:LastProxiFyreExportSig = ""
$script:LastProxiFyreSyncMsg = ""

function Test-ProxiFyreEndToEndRouting([string]$preferredBoxDir = "") {
    if ($env:ZIGP_TEST_MODE -eq "1" -and (-not $script:EnableProxyLogicInTestMode)) { return @{ Ok = $true; Code = "200"; ExitCode = 0 } }
    $pfProcs = @(Get-ProxiFyreProcessList)
    $pfPid = if ($pfProcs.Count -gt 0) { [int]$pfProcs[0].Id } else { -1 }
    if ($env:ZIGP_TEST_MODE -ne "1" -and $pfPid -le 0) {
        $pfSvcChk = Get-ProxiFyreServiceObj
        if ($null -eq $pfSvcChk -or $pfSvcChk.Status -ne "Running") {
            return @{ Ok = $false; Code = "PF_NOT_RUNNING"; ExitCode = 1 }
        }
    }
    if ($pfPid -gt 0 -and $script:VerifiedProxiFyreLivePid -eq $pfPid) {
        return @{ Ok = $true; Code = "CACHED"; ExitCode = 0 }
    }
    $sysCurl = Join-Path $env:SystemRoot "System32\curl.exe"
    if ((-not (Test-Path -LiteralPath $sysCurl)) -and ($env:ZIGP_TEST_MODE -ne "1")) { return @{ Ok = $true; Code = "SKIP"; ExitCode = 0 } }

    $targetDir = ""
    $meta = Get-AccountMeta
    if ($preferredBoxDir -and (Test-Path -LiteralPath $preferredBoxDir)) {
        $bName = Split-Path -Leaf $preferredBoxDir
        $en = Ensure-AccountMetaEntry $meta $bName
        if ($en.Proxy) {
            $chk = Test-BoxProxyQuickCached ([string]$en.Proxy) 120
            if ($chk -and $chk.Ok) { $targetDir = $preferredBoxDir }
        }
    }
    if (-not $targetDir) {
        $dirs = @(Get-ChildItem -Path $AccountsRoot -Directory -ErrorAction SilentlyContinue)
        foreach ($d in $dirs) {
            if (Test-IsBoxProxyTemporarilyDisabled $d.Name) { continue }
            $en = Ensure-AccountMetaEntry $meta $d.Name
            if (-not $en.Proxy) { continue }
            $chk = Test-BoxProxyQuickCached ([string]$en.Proxy) 120
            if ($chk -and $chk.Ok) {
                $targetDir = $d.FullName
                break
            }
        }
    }
    if (-not $targetDir) { return @{ Ok = $true; Code = "NO_LIVE_BOX"; ExitCode = 0 } }

    $probeExe = Join-Path $targetDir "zigp_ndis_probe.exe"
    $targetUrl = "https://rocdir.lilithgame.com/"
    $httpCode = ""
    $exitCode = 99
    try {
        if ($env:ZIGP_TEST_MODE -ne "1") {
            Copy-Item -LiteralPath $sysCurl -Destination $probeExe -Force -ErrorAction Stop
        }
        $probeRes = Invoke-ProxiFyreCurlProbe $probeExe $targetUrl
        $exitCode = if ($null -ne $probeRes -and $null -ne $probeRes.ExitCode) { [int]$probeRes.ExitCode } else { 99 }
        $httpCode = if ($null -ne $probeRes -and $null -ne $probeRes.HttpCode) { ([string]$probeRes.HttpCode).Trim() } else { "" }
        if ((-not ($exitCode -eq 0 -and $httpCode -match '^[234]\d\d$')) -and ($exitCode -eq 7 -or $exitCode -eq 28)) {
            if ($env:ZIGP_TEST_MODE -ne "1" -and (-not (Test-Path function:Test-ZigpIsUiThread) -or (-not (Test-ZigpIsUiThread)))) {
                [System.Threading.Thread]::Sleep(150)
            }
            $probeRes2 = Invoke-ProxiFyreCurlProbe $probeExe $targetUrl
            $exitCode = if ($null -ne $probeRes2 -and $null -ne $probeRes2.ExitCode) { [int]$probeRes2.ExitCode } else { 99 }
            $httpCode = if ($null -ne $probeRes2 -and $null -ne $probeRes2.HttpCode) { ([string]$probeRes2.HttpCode).Trim() } else { "" }
        }
    } catch {
        $exitCode = 98
    } finally {
        Remove-Item -LiteralPath $probeExe -Force -ErrorAction SilentlyContinue
    }
    if ($exitCode -eq 0 -and $httpCode -match '^[234]\d\d$') {
        if ($env:ZIGP_TEST_MODE -ne "1") {
            try {
                if (-not $script:CachedHostPublicIp) {
                    $hIpRaw = (& $sysCurl -4 -s --max-time 4 "https://api.ipify.org" 2>$null | Out-String).Trim()
                    if ($hIpRaw -match '^\d{1,3}(?:\.\d{1,3}){3}$') { $script:CachedHostPublicIp = $hIpRaw }
                }
                if ($script:CachedHostPublicIp) {
                    Copy-Item -LiteralPath $sysCurl -Destination $probeExe -Force -ErrorAction SilentlyContinue
                    $pIpRaw = (& $probeExe -4 -s --max-time 5 "https://api.ipify.org" 2>$null | Out-String).Trim()
                    Remove-Item -LiteralPath $probeExe -Force -ErrorAction SilentlyContinue
                    if ($pIpRaw -match '^\d{1,3}(?:\.\d{1,3}){3}$' -and $pIpRaw -eq $script:CachedHostPublicIp) {
                        $script:LastProxiFyreIpLeakUtc = [DateTime]::UtcNow
                        $script:VerifiedProxiFyreLivePid = 0
                        if (Get-Command Write-AppLog -ErrorAction SilentlyContinue) {
                            [void](Write-AppLog "PROXY" ((U "\u26d4 C\u1ea2NH B\u00c1O L\u1ed8 IP TH\u1eacT: Box \u0111ang ra \u0111\u00fang IP m\u00e1y th\u1eadt (") + $pIpRaw + (U ") -> ProxiFyre ch\u01b0a \u0111\u1ecbnh tuy\u1ebfn \u0111\u01b0\u1ee3c!")))
                        }
                        return @{ Ok = $false; Code = "IP_LEAK"; ExitCode = 97 }
                    }
                    elseif ($pIpRaw -match '^\d{1,3}(?:\.\d{1,3}){3}$') {
                        $script:LastProxiFyreIpLeakUtc = [DateTime]::MinValue
                        if ($pfPid -gt 0) { $script:VerifiedProxiFyreLivePid = $pfPid }
                        if (Get-Command Write-AppLog -ErrorAction SilentlyContinue) {
                            [void](Write-AppLog "PROXY" ((U "X\u00e1c th\u1ef1c \u0111\u1ecbnh tuy\u1ebfn NDIS ProxiFyre th\u1ef1c t\u1ebf: OK (IP Proxy: ") + $pIpRaw + (U " != IP m\u00e1y th\u1eadt ") + $script:CachedHostPublicIp + ")!"))
                        }
                        return @{ Ok = $true; Code = $pIpRaw; ExitCode = 0 }
                    }
                }
            } catch {}
        }
        if ($pfPid -gt 0) { $script:VerifiedProxiFyreLivePid = $pfPid }
        if (Get-Command Write-AppLog -ErrorAction SilentlyContinue) {
            [void](Write-AppLog "PROXY" ((U "X\u00e1c th\u1ef1c \u0111\u1ecbnh tuy\u1ebfn NDIS ProxiFyre th\u1ef1c t\u1ebf: OK (HTTP ") + $httpCode + ")!"))
        }
        return @{ Ok = $true; Code = $httpCode; ExitCode = 0 }
    }
    return @{ Ok = $false; Code = $httpCode; ExitCode = $exitCode }
}

function Get-ProxiFyreSyncStamp([string]$cfgPath) {
    if (-not $cfgPath -or (-not [System.IO.File]::Exists($cfgPath))) { return "" }
    $cfgStamp = if ("RoKWin32" -as [type]) { [RoKWin32]::GetFileStampFast($cfgPath) } else { try { [string][System.IO.File]::GetLastWriteTimeUtc($cfgPath).Ticks } catch { "0" } }
    $mStamp = if ($MetaFile -and [System.IO.File]::Exists($MetaFile)) {
        if ("RoKWin32" -as [type]) { [RoKWin32]::GetFileStampFast($MetaFile) } else { try { [string][System.IO.File]::GetLastWriteTimeUtc($MetaFile).Ticks } catch { "0" } }
    } else { "0" }
    return ($cfgStamp + "|" + $mStamp)
}

function Install-OrSyncProxiFyreService([bool]$promptBeforeAdmin = $false, [bool]$forceSync = $false, [bool]$skipLiveProbe = $false) {
    $nowPf = [DateTime]::UtcNow
    $defaultPpx  = Join-Path $ConfigRoot "RoK_PerBox_Proxies.ppx"
    $defaultJson = Join-Path $ConfigRoot "app-config.json"
    $cfgExistsPf = [System.IO.File]::Exists($defaultJson)
    $metaTicksPf = if ($MetaFile -and [System.IO.File]::Exists($MetaFile)) { try { [System.IO.File]::GetLastWriteTimeUtc($MetaFile).Ticks } catch { 0L } } else { 0L }
    $disSigPf = if ($script:DisabledProxyBoxes -and $script:DisabledProxyBoxes.Count -gt 0) { (($script:DisabledProxyBoxes.Keys | Sort-Object) -join ",") } else { "" }
    $curExportSig = "$metaTicksPf|$disSigPf"
    $curSyncStamp = if ($cfgExistsPf -and ($env:ZIGP_TEST_MODE -ne "1")) { Get-ProxiFyreSyncStamp $defaultJson } else { "" }

    # Ultra-fast O(1) path (< 0.1ms): strictly enforce F5 (never skip when forceSync, ZIGP_TEST_MODE=1, or app-config.json is absent)
    if ((-not $forceSync) -and ($env:ZIGP_TEST_MODE -ne "1") -and $cfgExistsPf -and $curSyncStamp -and ($script:LastProxiFyreSyncStamp -eq $curSyncStamp) -and ($script:LastProxiFyreExportSig -eq $curExportSig) -and ($script:VerifiedProxiFyreLivePid -gt 0)) {
        $pfFastAlive = Test-ProxiFyreProcessAliveById $script:VerifiedProxiFyreLivePid
        if ($pfFastAlive) {
            $script:LastProxiFyreSyncOkUtc = $nowPf
            $script:LastPfLaunchSyncUtc = $nowPf
            $fastMsg = if ($script:LastProxiFyreSyncMsg) { $script:LastProxiFyreSyncMsg } else { (U "ProxiFyre \u0111ang ch\u1ea1y ng\u1ea7m & \u0111\u00e3 \u0111\u1ed3ng b\u1ed9.") }
            return @{ Ok = $true; Message = $fastMsg }
        }
        $script:VerifiedProxiFyreLivePid = 0
    }

    [void](Export-BoxesProxifierProfile $defaultPpx)
    $expFyre = Export-BoxesProxiFyreConfig $defaultJson
    if ($expFyre.Count -le 0) {
        $script:LastProxiFyreExportSig = ""
        $script:LastProxiFyreSyncStamp = ""
        $script:VerifiedProxiFyreLivePid = 0
        $script:LastProxiFyreSyncMsg = ""
        $script:LastPfLaunchSyncUtc = [DateTime]::MinValue
        [void](Stop-ProxiFyreBackgroundDaemon $false)
        return @{
            Ok           = $false
            NoProxyBoxes = $true
            ActiveCount  = 0
            Message      = (U "Ch\u01b0a c\u00f3 Box n\u00e0o \u0111\u01b0\u1ee3c g\u00e1n Proxy ho\u1ea1t \u0111\u1ed9ng.")
        }
    }

    $st = Get-ProxiFyreEngineState
    if ($st.ProxifierRunning) {
        $doneUtc = [DateTime]::UtcNow
        $script:LastProxiFyreSyncOkUtc = $doneUtc
        $script:LastPfLaunchSyncUtc = $doneUtc
        $script:LastProxiFyreExportSig = $curExportSig
        $script:LastProxiFyreSyncStamp = Get-ProxiFyreSyncStamp $defaultJson
        $script:LastProxiFyreSyncMsg = "Proxifier is running."
        return @{ Ok = $true; ActiveCount = [int]$expFyre.Count; Message = "Proxifier is running." }
    }
    if ($st.ExeAvailable -and (-not $st.FirewallAllowed)) {
        [void](Ensure-ProxiFyreFirewallAllowed $st.ExePath $st.ToolsDir $promptBeforeAdmin)
        $st = Get-ProxiFyreEngineState
    }

    # Preserve healthy running ProxiFyre.exe when config files match and no explicit firewall block exists
    if (($st.SvcOnlyRunning -or $st.DaemonRunning) -and $st.ConfigFilesSynced -and (-not $st.ExplicitFirewallBlocked)) {
        if ($skipLiveProbe) {
            $doneUtc = [DateTime]::UtcNow
            $script:LastProxiFyreSyncOkUtc = $doneUtc
            $script:LastPfLaunchSyncUtc = $doneUtc
            $script:LastProxiFyreExportSig = $curExportSig
            $script:LastProxiFyreSyncStamp = Get-ProxiFyreSyncStamp $defaultJson
            $msgOk = (U "ProxiFyre \u0111ang ch\u1ea1y ng\u1ea7m & \u0111\u00e3 \u0111\u1ed3ng b\u1ed9.")
            $script:LastProxiFyreSyncMsg = $msgOk
            return @{ Ok = $true; ActiveCount = [int]$expFyre.Count; Message = $msgOk }
        }
        $e2e = Test-ProxiFyreEndToEndRouting $expFyre.FirstBoxDir
        if ($e2e.Ok) {
            $doneUtc = [DateTime]::UtcNow
            $script:LastProxiFyreSyncOkUtc = $doneUtc
            $script:LastPfLaunchSyncUtc = $doneUtc
            $script:LastProxiFyreExportSig = $curExportSig
            $script:LastProxiFyreSyncStamp = Get-ProxiFyreSyncStamp $defaultJson
            $msgOk = (U "ProxiFyre \u0111ang ch\u1ea1y ng\u1ea7m & \u0111\u00e3 \u0111\u1ed3ng b\u1ed9.")
            $script:LastProxiFyreSyncMsg = $msgOk
            return @{ Ok = $true; ActiveCount = [int]$expFyre.Count; Message = $msgOk }
        }
        if ($st.NdisRunning -or $st.SvcOnlyRunning) {
            if (Get-Command Write-AppLog -ErrorAction SilentlyContinue) {
                [void](Write-AppLog "PROXY" ((U "\u26a0 C\u1ea3nh b\u00e1o: ProxiFyre \u0111ang ch\u1ea1y nh\u01b0ng ki\u1ec3m tra curl t\u1ea1m l\u1ed7i (exit=") + $e2e.ExitCode + (U "). Gi\u1eef nguy\u00ean ti\u1ebfn tr\u00ecnh hi\u1ec7n t\u1ea1i.")))
            }
            $doneUtc = [DateTime]::UtcNow
            $script:LastProxiFyreSyncOkUtc = $doneUtc
            $script:LastPfLaunchSyncUtc = $doneUtc
            $script:LastProxiFyreExportSig = $curExportSig
            $script:LastProxiFyreSyncStamp = Get-ProxiFyreSyncStamp $defaultJson
            $msgWarnOk = (U "ProxiFyre \u0111ang ch\u1ea1y ng\u1ea7m (C\u1ea3nh b\u00e1o: probe t\u1ea1m l\u1ed7i).")
            $script:LastProxiFyreSyncMsg = $msgWarnOk
            return @{ Ok = $true; ActiveCount = [int]$expFyre.Count; Message = $msgWarnOk }
        }
    }

    $pfStartDetail = ""
    if (-not $st.ExeAvailable) {
        $pfStartDetail = U "Thi\u1ebfu ProxiFyre.exe trong tools\\proxifyre (c\u00f3 th\u1ec3 b\u1ecb Windows Defender / Antivirus x\u00f3a)."
    }

    $isCurrentAdminPf = ($env:ZIGP_TEST_MODE -eq "1")
    if (-not $isCurrentAdminPf) {
        try {
            $idPf = [System.Security.Principal.WindowsIdentity]::GetCurrent()
            $prPf = New-Object System.Security.Principal.WindowsPrincipal($idPf)
            $isCurrentAdminPf = $prPf.IsInRole([System.Security.Principal.WindowsBuiltInRole]::Administrator)
        } catch {}
    }

    if ($isCurrentAdminPf -and $env:ZIGP_TEST_MODE -ne "1" -and $st.ToolsDir) {
        try {
            $sys32Up = if ([Environment]::Is64BitOperatingSystem -and (-not [Environment]::Is64BitProcess)) { Join-Path $env:WINDIR "Sysnative" } else { Join-Path $env:WINDIR "System32" }
            foreach ($vcDll in @("msvcp140.dll", "msvcp140_atomic_wait.dll", "vcruntime140.dll", "vcruntime140_1.dll")) {
                $srcVc = Join-Path $st.ToolsDir $vcDll
                $dstVc = Join-Path $sys32Up $vcDll
                if (-not (Test-Path -LiteralPath $srcVc)) { continue }
                $needVcCopy = (-not (Test-Path -LiteralPath $dstVc))
                $oldVerStr = ""
                $newVerStr = ""
                if (-not $needVcCopy) {
                    try {
                        $sVi = [System.Diagnostics.FileVersionInfo]::GetVersionInfo($srcVc)
                        $dVi = [System.Diagnostics.FileVersionInfo]::GetVersionInfo($dstVc)
                        $sVer = New-Object System.Version($sVi.FileMajorPart, $sVi.FileMinorPart, $sVi.FileBuildPart, $sVi.FilePrivatePart)
                        $dVer = New-Object System.Version($dVi.FileMajorPart, $dVi.FileMinorPart, $dVi.FileBuildPart, $dVi.FilePrivatePart)
                        if ($dVer -lt $sVer) {
                            $needVcCopy = $true
                            $oldVerStr = $dVer.ToString()
                            $newVerStr = $sVer.ToString()
                        }
                    } catch {}
                }
                if ($needVcCopy) {
                    try {
                        Copy-Item -LiteralPath $srcVc -Destination $dstVc -Force -ErrorAction Stop
                    } catch {
                        try {
                            $bakVc = "$dstVc.zigp_old_$([DateTime]::UtcNow.Ticks)"
                            Move-Item -LiteralPath $dstVc -Destination $bakVc -Force -ErrorAction Stop
                            Copy-Item -LiteralPath $srcVc -Destination $dstVc -Force -ErrorAction Stop
                        } catch {}
                    }
                    if ($oldVerStr -and (Get-Command Write-AppLog -ErrorAction SilentlyContinue)) {
                        Write-AppLog "PROXY" ((U "\u0110\u00e3 t\u1ef1 n\u00e2ng c\u1ea5p VC++ Runtime System32 [") + $vcDll + ": " + $oldVerStr + " -> " + $newVerStr + (U "] \u0111\u1ec3 ProxiFyre kh\u00f4ng b\u1ecb crash!"))
                    }
                }
            }
        } catch {}
    }

    # Zero-Popup / Zero-UAC Fast Path: ndisrd kernel driver requires Administrator privileges to open \\.\NDISRD!
    # Only start ProxiFyre directly when already running elevated (or updating an already-running daemon);
    # otherwise fall through to elevated apply_proxifyre_admin.ps1 so ProxiFyre never silently leaks the host IP.
    if ($st.NdisRunning -and $st.ExeAvailable -and (-not $st.SvcOnlyRunning) -and ($isCurrentAdminPf -or $st.DaemonRunning)) {
        try {
            if ($st.DaemonRunning) {
                $stopped = Stop-ProxiFyreBackgroundDaemon $promptBeforeAdmin
                if (-not $stopped) {
                    $cfgMatchesNow = $false
                    if ((Test-Path -LiteralPath $st.LocalCfgPath) -and (Test-Path -LiteralPath $defaultJson)) {
                        try {
                            $hLoc = (Get-FileHash -Path $st.LocalCfgPath -Algorithm SHA256).Hash
                            $hDef = (Get-FileHash -Path $defaultJson -Algorithm SHA256).Hash
                            $cfgMatchesNow = ($hLoc -eq $hDef)
                        } catch {}
                    }
                    if ($cfgMatchesNow) {
                        $doneUtc = [DateTime]::UtcNow
                        $script:LastProxiFyreSyncOkUtc = $doneUtc
                        $script:LastPfLaunchSyncUtc = $doneUtc
                        $script:LastProxiFyreExportSig = $curExportSig
                        $script:LastProxiFyreSyncStamp = Get-ProxiFyreSyncStamp $defaultJson
                        $msgElevOk = (U "ProxiFyre (Admin) \u0111ang ch\u1ea1y ng\u1ea7m & kh\u1edbp c\u1ea5u h\u00ecnh.")
                        $script:LastProxiFyreSyncMsg = $msgElevOk
                        return @{ Ok = $true; ActiveCount = [int]$expFyre.Count; Message = $msgElevOk }
                    }
                    return @{
                        Ok          = $false
                        ActiveCount = [int]$expFyre.Count
                        Message     = (U "ProxiFyre \u0111ang ch\u1ea1y v\u1edbi quy\u1ec1n Admin v\u00e0 c\u1ea5u h\u00ecnh \u0111\u00e3 thay \u0111\u1ed5i. H\u00e3y m\u1edf qu\u1ea3n l\u00fd Proxy \u0111\u1ec3 c\u1ea5p quy\u1ec1n c\u1eadp nh\u1eadt.")
                    }
                }
            }
            if (@(Get-ProxiFyreProcessList).Count -eq 0) {
                $isInteractive = ($env:ZIGP_TEST_MODE -eq "1") -or [Environment]::UserInteractive
                if (-not $isInteractive) {
                    return @{
                        Ok          = $false
                        ActiveCount = [int]$expFyre.Count
                        Message     = (U "Phi\u00ean ch\u1ea1y kh\u00f4ng t\u01b0\u01a1ng t\u00e1c (Non-Interactive), kh\u00f4ng th\u1ec3 kh\u1edfi \u0111\u1ed9ng ProxiFyre --allow-not-admin.")
                    }
                }
                Copy-Item -Path $defaultJson -Destination $st.LocalCfgPath -Force -ErrorAction Stop
                $pfProc = Start-ProxiFyreDaemonProcess $st.ExePath $st.ToolsDir
                if ($pfProc -is [System.Diagnostics.Process]) {
                    try { [void]$pfProc.WaitForExit(250) } catch {}
                }
                $pfStartedAlive = $false
                $curProcs = @(Get-ProxiFyreProcessList)
                if ($curProcs.Count -gt 0) {
                    $pfStartedAlive = $true
                } elseif ($env:ZIGP_TEST_MODE -ne "1" -and (-not (Test-Path function:Test-ZigpIsUiThread) -or (-not (Test-ZigpIsUiThread)))) {
                    for ($pollIdx = 0; $pollIdx -lt 3; $pollIdx++) {
                        [System.Threading.Thread]::Sleep(150)
                        if (@(Get-ProxiFyreProcessList).Count -gt 0) {
                            $pfStartedAlive = $true
                            break
                        }
                    }
                }
                if ($pfStartedAlive) {
                    if (-not $skipLiveProbe) {
                        $e2eNew = Test-ProxiFyreEndToEndRouting $expFyre.FirstBoxDir
                        if ($e2eNew -and (-not $e2eNew.Ok) -and ($e2eNew.Code -eq "IP_LEAK")) {
                            return @{ Ok = $false; ActiveCount = [int]$expFyre.Count; Message = (U "Ph\u00e1t hi\u1ec7n l\u1ed9 IP m\u00e1y th\u1eadt (IP_LEAK) - Ch\u1eb7n m\u1edf Game \u0111\u1ec3 b\u1ea3o v\u1ec7 t\u00e0i kho\u1ea3n!") }
                        }
                        if (-not $e2eNew.Ok -and (Get-Command Write-AppLog -ErrorAction SilentlyContinue)) {
                            [void](Write-AppLog "PROXY" ((U "\u26a0 C\u1ea3nh b\u00e1o: Ki\u1ec3m tra NDIS ProxiFyre t\u1ea1m th\u1ea5t b\u1ea1i (curl exit=") + $e2eNew.ExitCode + (U "). Gi\u1eef nguy\u00ean ti\u1ebfn tr\u00ecnh & c\u1ea5u h\u00ecnh hi\u1ec7n t\u1ea1i.")))
                        }
                    }
                    $doneUtc = [DateTime]::UtcNow
                    $script:LastProxiFyreSyncOkUtc = $doneUtc
                    $script:LastPfLaunchSyncUtc = $doneUtc
                    $script:LastProxiFyreExportSig = $curExportSig
                    $script:LastProxiFyreSyncStamp = Get-ProxiFyreSyncStamp $defaultJson
                    $msgAuto = (U "ProxiFyre \u0111ang ch\u1ea1y t\u1ef1 \u0111\u1ed9ng ng\u1ea7m (Kh\u00f4ng c\u1ea7n x\u00e1c nh\u1eadn Admin)")
                    $script:LastProxiFyreSyncMsg = $msgAuto
                    return @{ Ok = $true; ActiveCount = [int]$expFyre.Count; Message = $msgAuto }
                }
                if ($null -eq $pfProc) {
                    $pfStartDetail = U "Kh\u00f4ng t\u1ea1o \u0111\u01b0\u1ee3c ti\u1ebfn tr\u00ecnh ProxiFyre.exe."
                } elseif ($pfProc.HasExited) {
                    $ecPf = [int]$pfProc.ExitCode
                    if ($ecPf -eq 126) {
                        $socksDll = Join-Path $st.ToolsDir "socksify.dll"
                        if (-not (Test-Path -LiteralPath $socksDll)) {
                            $pfStartDetail = U "Thi\u1ebfu socksify.dll trong tools\\proxifyre (c\u00f3 th\u1ec3 b\u1ecb Antivirus x\u00f3a, ExitCode=126)."
                        } else {
                            $pfStartDetail = U "ProxiFyre.exe thi\u1ebfu Microsoft Visual C++ 2015-2022 x64 ho\u1eb7c b\u1ecb ch\u1eb7n DLL (ExitCode=126)."
                        }
                    } else {
                        $pfStartDetail = (U "ProxiFyre.exe (--allow-not-admin) t\u1ef1 tho\u00e1t (ExitCode=") + $ecPf + ")."
                    }
                } else {
                    $pfStartDetail = U "ProxiFyre.exe kh\u1edfi \u0111\u1ed9ng ch\u1eadm ho\u1eb7c b\u1ecb ch\u1eb7n."
                }
            }
        } catch {
            $pfStartDetail = (U "L\u1ed7i kh\u1edfi ch\u1ea1y ProxiFyre.exe: ") + $_.Exception.Message
        }
    }

    if ($st.SvcOnlyRunning) {
        $doneUtc = [DateTime]::UtcNow
        $script:LastProxiFyreSyncOkUtc = $doneUtc
        $script:LastPfLaunchSyncUtc = $doneUtc
        $script:LastProxiFyreExportSig = $curExportSig
        $script:LastProxiFyreSyncStamp = Get-ProxiFyreSyncStamp $defaultJson
        $msgSvc = (U "ProxiFyreService \u0110ANG CH\u1ea0Y!")
        $script:LastProxiFyreSyncMsg = $msgSvc
        return @{ Ok = $true; ActiveCount = [int]$expFyre.Count; Message = $msgSvc }
    }

    # In test mode (or when ProxiFyre.exe is missing), do not pop UAC when ndisrd is already running
    if ($st.NdisRunning -and (-not $promptBeforeAdmin) -and (($env:ZIGP_TEST_MODE -eq "1") -or (-not $st.ExeAvailable))) {
        $failReason = if ($pfStartDetail) { $pfStartDetail } else { (U "Ch\u01b0a th\u1ec3 kh\u1edfi \u0111\u1ed9ng ProxiFyre. Ki\u1ec3m tra tools\\proxifyre.") }
        return @{ Ok = $false; ActiveCount = [int]$expFyre.Count; Message = $failReason }
    }

    if ($promptBeforeAdmin -and ($env:ZIGP_TEST_MODE -ne "1")) {
        $msg = U "M\u00e1y ch\u01b0a b\u1eadt driver Windows Packet Filter (ndisrd) cho Proxy.`nB\u1ea5m [Yes] \u0111\u1ec3 c\u00e0i 1 l\u1ea7n duy nh\u1ea5t!"
        $ans = [System.Windows.Forms.MessageBox]::Show($msg, (U "K\u00edch ho\u1ea1t Driver Proxy"), [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Information)
        if ($ans -ne [System.Windows.Forms.DialogResult]::Yes) {
            return @{ Ok = $false; ActiveCount = [int]$expFyre.Count; Message = "Cancelled by user." }
        }
    }

    $pxTools  = $st.ToolsDir
    $ndisMsi  = Join-Path $InstallersRoot "Windows.Packet.Filter.3.6.2.1.x64.msi"
    if (-not (Test-Path $ndisMsi)) { $ndisMsi = Join-Path $pxTools "Windows.Packet.Filter.3.6.2.1.x64.msi" }
    $pfExe    = $st.ExePath
    $localCfg = $st.LocalCfgPath
    $setupPs1 = Join-Path $pxTools "apply_proxifyre_admin.ps1"

    $adminScript = @"
`$ErrorActionPreference = 'SilentlyContinue'
`$sys32Dir = if ([Environment]::Is64BitOperatingSystem -and (-not [Environment]::Is64BitProcess)) { Join-Path `$env:WINDIR 'Sysnative' } else { Join-Path `$env:WINDIR 'System32' }
foreach (`$vcDll in @('msvcp140.dll','msvcp140_atomic_wait.dll','vcruntime140.dll','vcruntime140_1.dll')) {
    `$srcVc = Join-Path '$pxTools' `$vcDll
    `$dstVc = Join-Path `$sys32Dir `$vcDll
    if (-not (Test-Path `$srcVc)) { continue }
    `$needVc = (-not (Test-Path `$dstVc))
    if (-not `$needVc) {
        try {
            `$sVi = [System.Diagnostics.FileVersionInfo]::GetVersionInfo(`$srcVc)
            `$dVi = [System.Diagnostics.FileVersionInfo]::GetVersionInfo(`$dstVc)
            `$sV = New-Object System.Version(`$sVi.FileMajorPart, `$sVi.FileMinorPart, `$sVi.FileBuildPart, `$sVi.FilePrivatePart)
            `$dV = New-Object System.Version(`$dVi.FileMajorPart, `$dVi.FileMinorPart, `$dVi.FileBuildPart, `$dVi.FilePrivatePart)
            if (`$dV -lt `$sV) { `$needVc = `$true }
        } catch {}
    }
    if (`$needVc) {
        try { Copy-Item -Path `$srcVc -Destination `$dstVc -Force -ErrorAction Stop } catch {
            try {
                Move-Item -Path `$dstVc -Destination ("`$dstVc.zigp_old_" + [DateTime]::UtcNow.Ticks) -Force -ErrorAction Stop
                Copy-Item -Path `$srcVc -Destination `$dstVc -Force -ErrorAction Stop
            } catch {}
        }
    }
}
if (-not (Get-Service -Name 'ndisrd' -ErrorAction SilentlyContinue)) {
    if (Test-Path '$ndisMsi') {
        Start-Process -FilePath 'msiexec.exe' -ArgumentList '/i `"$ndisMsi`" /qn /norestart' -Wait
    }
}
Start-Service -Name 'ndisrd' -ErrorAction SilentlyContinue
if (Test-Path '$pfExe') {
    & netsh.exe advfirewall firewall delete rule name=all program="$pfExe" | Out-Null
    & netsh.exe advfirewall firewall add rule name="Zigp ProxiFyre Engine (TCP-In)" dir=in action=allow program="$pfExe" protocol=TCP profile=any enable=yes | Out-Null
    & netsh.exe advfirewall firewall add rule name="Zigp ProxiFyre Engine (UDP-In)" dir=in action=allow program="$pfExe" protocol=UDP profile=any enable=yes | Out-Null
    & netsh.exe advfirewall firewall add rule name="Zigp ProxiFyre Engine (Out)" dir=out action=allow program="$pfExe" protocol=any profile=any enable=yes | Out-Null
    & taskkill.exe /F /IM ProxiFyre.exe 2>`$null | Out-Null
    Copy-Item -Path '$defaultJson' -Destination '$localCfg' -Force
    `$svcPf = Get-Service -Name 'ProxiFyreService' -ErrorAction SilentlyContinue
    if (`$svcPf) {
        if (Test-Path 'C:\Program Files\ProxiFyre') {
            Copy-Item -Path '$defaultJson' -Destination 'C:\Program Files\ProxiFyre\app-config.json' -Force
        }
        Restart-Service -Name 'ProxiFyreService' -Force -ErrorAction SilentlyContinue
    } else {
        Start-Process -FilePath '$pfExe' -WorkingDirectory '$pxTools' -WindowStyle Hidden
    }
}
"@
    New-Item -ItemType Directory -Path $pxTools -Force | Out-Null
    [System.IO.File]::WriteAllText($setupPs1, $adminScript, [System.Text.Encoding]::ASCII)

    if (-not (Invoke-ProxiFyreAdminElevation $setupPs1)) {
        return @{ Ok = $false; ActiveCount = [int]$expFyre.Count; Message = (U "\u0110\u00e3 h\u1ee7y c\u1ea5p quy\u1ec1n Admin cho ProxiFyre.") }
    }

    if ($env:ZIGP_TEST_MODE -ne "1" -and (-not (Test-Path function:Test-ZigpIsUiThread) -or (-not (Test-ZigpIsUiThread)))) { [System.Threading.Thread]::Sleep(250) }
    $stAfter = Get-ProxiFyreEngineState
    if ($stAfter.ServiceRunning -and ($stAfter.SvcOnlyRunning -or $stAfter.ConfigFilesSynced)) {
        $doneUtc = [DateTime]::UtcNow
        $script:LastProxiFyreSyncOkUtc = $doneUtc
        $script:LastPfLaunchSyncUtc = $doneUtc
        $script:LastProxiFyreExportSig = $curExportSig
        $script:LastProxiFyreSyncStamp = Get-ProxiFyreSyncStamp $defaultJson
        $msgSvcAfter = (U "ProxiFyreService \u0110ANG CH\u1ea0Y (T\u1ef1 \u0111\u1ed9ng \u0111\u1ecbnh tuy\u1ebfn SOCKS5 ri\u00eang t\u1eebng Box)!")
        $script:LastProxiFyreSyncMsg = $msgSvcAfter
        return @{ Ok = $true; ActiveCount = [int]$expFyre.Count; Message = $msgSvcAfter }
    }
    if ($stAfter.NdisRunning -and $stAfter.ExeAvailable) {
        if (@(Get-ProxiFyreProcessList).Count -eq 0) {
            $isInteractiveAfter = ($env:ZIGP_TEST_MODE -eq "1") -or [Environment]::UserInteractive
            if ($isInteractiveAfter) {
                Copy-Item -Path $defaultJson -Destination $stAfter.LocalCfgPath -Force -ErrorAction SilentlyContinue
                $pfAfterProc = Start-ProxiFyreDaemonProcess $stAfter.ExePath $stAfter.ToolsDir
                if ($pfAfterProc -is [System.Diagnostics.Process]) {
                    try { [void]$pfAfterProc.WaitForExit(250) } catch {}
                }
                if ($env:ZIGP_TEST_MODE -ne "1" -and @(Get-ProxiFyreProcessList).Count -eq 0 -and (-not (Test-Path function:Test-ZigpIsUiThread) -or (-not (Test-ZigpIsUiThread)))) {
                    for ($pollAfter = 0; $pollAfter -lt 3; $pollAfter++) {
                        [System.Threading.Thread]::Sleep(150)
                        if (@(Get-ProxiFyreProcessList).Count -gt 0) { break }
                    }
                }
            }
        }
        if (@(Get-ProxiFyreProcessList).Count -gt 0) {
            if (-not $skipLiveProbe) {
                $e2eFinal = Test-ProxiFyreEndToEndRouting $expFyre.FirstBoxDir
                if (-not $e2eFinal.Ok -and (Get-Command Write-AppLog -ErrorAction SilentlyContinue)) {
                    Write-AppLog "PROXY" ((U "\u26a0 C\u1ea3nh b\u00e1o: \u0110\u1ecbnh tuy\u1ebfn NDIS ProxiFyre v\u1eabn b\u1ecb ch\u1eb7n (curl exit=") + $e2eFinal.ExitCode + (U "). Vui l\u00f2ng ki\u1ec3m tra Antivirus / T\u01b0\u1eddng l\u1eeda c\u00f3 ch\u1eb7n ProxiFyre.exe kh\u00f4ng!"))
                }
            }
            $doneUtc = [DateTime]::UtcNow
            $script:LastProxiFyreSyncOkUtc = $doneUtc
            $script:LastPfLaunchSyncUtc = $doneUtc
            $script:LastProxiFyreExportSig = $curExportSig
            $script:LastProxiFyreSyncStamp = Get-ProxiFyreSyncStamp $defaultJson
            $msgFinal = (U "ProxiFyre \u0111ang ch\u1ea1y t\u1ef1 \u0111\u1ed9ng ng\u1ea7m!")
            $script:LastProxiFyreSyncMsg = $msgFinal
            return @{ Ok = $true; ActiveCount = [int]$expFyre.Count; Message = $msgFinal }
        }
    }
    $finalFailMsg = if ($pfStartDetail) { $pfStartDetail } else { (U "Ch\u01b0a th\u1ec3 kh\u1edfi \u0111\u1ed9ng ProxiFyre. Ki\u1ec3m tra tools\\proxifyre.") }
    return @{ Ok = $false; ActiveCount = [int]$expFyre.Count; Message = $finalFailMsg }
}

function Install-OrSyncProxiFyreServiceAsync {
    param(
        [bool]$PromptBeforeAdmin = $false,
        [bool]$ForceSync = $false,
        [bool]$SkipLiveProbe = $false,
        [scriptblock]$OnComplete = $null,
        [System.Windows.Forms.Control]$Control = $null,
        [string]$TaskKey = "ProxiFyreSync"
    )
    $shouldSync = if (Test-Path function:Test-ZigpShouldRunSync) { Test-ZigpShouldRunSync } else { ($env:ZIGP_TEST_MODE -eq "1") }
    if ($shouldSync -or $PromptBeforeAdmin -or (-not (Test-Path function:Invoke-ZigpAsyncOrSync))) {
        $syncRes = Install-OrSyncProxiFyreService $PromptBeforeAdmin $ForceSync $SkipLiveProbe
        if ($OnComplete) { try { & $OnComplete $syncRes } catch {} }
        return $syncRes
    }

    $nowPf = [DateTime]::UtcNow
    $defaultJson = Join-Path $ConfigRoot "app-config.json"
    $cfgExistsPf = [System.IO.File]::Exists($defaultJson)
    $metaTicksPf = if ($MetaFile -and [System.IO.File]::Exists($MetaFile)) { try { [System.IO.File]::GetLastWriteTimeUtc($MetaFile).Ticks } catch { 0L } } else { 0L }
    $disSigPf = if ($script:DisabledProxyBoxes -and $script:DisabledProxyBoxes.Count -gt 0) { (($script:DisabledProxyBoxes.Keys | Sort-Object) -join ",") } else { "" }
    $curExportSig = "$metaTicksPf|$disSigPf"
    $curSyncStamp = if ($cfgExistsPf -and ($env:ZIGP_TEST_MODE -ne "1")) { Get-ProxiFyreSyncStamp $defaultJson } else { "" }

    if ((-not $ForceSync) -and ($env:ZIGP_TEST_MODE -ne "1") -and $cfgExistsPf -and $curSyncStamp -and ($script:LastProxiFyreSyncStamp -eq $curSyncStamp) -and ($script:LastProxiFyreExportSig -eq $curExportSig) -and ($script:VerifiedProxiFyreLivePid -gt 0)) {
        if (Test-ProxiFyreProcessAliveById $script:VerifiedProxiFyreLivePid) {
            $script:LastProxiFyreSyncOkUtc = $nowPf
            $script:LastPfLaunchSyncUtc = $nowPf
            $fastMsg = if ($script:LastProxiFyreSyncMsg) { $script:LastProxiFyreSyncMsg } else { (U "ProxiFyre \u0111ang ch\u1ea1y ng\u1ea7m & \u0111\u00e3 \u0111\u1ed3ng b\u1ed9.") }
            $fastOut = @{ Ok = $true; Message = $fastMsg; Async = $false }
            if ($OnComplete) { try { & $OnComplete $fastOut } catch {} }
            return $fastOut
        }
        $script:VerifiedProxiFyreLivePid = 0
    }

    if ($script:ProxyAsyncActiveIdByKey.ContainsKey($TaskKey)) {
        $prevPfId = [string]$script:ProxyAsyncActiveIdByKey[$TaskKey]
        if ($prevPfId -and $script:ProxyAsyncCallbacks.ContainsKey($prevPfId)) { [void]$script:ProxyAsyncCallbacks.Remove($prevPfId) }
        [void]$script:ProxyAsyncActiveIdByKey.Remove($TaskKey)
    }
    $cbId = $TaskKey + ":" + ([Guid]::NewGuid().ToString("N"))
    $script:ProxyAsyncActiveIdByKey[$TaskKey] = $cbId
    $script:ProxyAsyncCallbacks[$cbId] = @{ OnComplete = $OnComplete; TaskKey = $TaskKey; CreatedUtc = $nowPf }

    $pfCtx = New-Object RoKSocksBridge+ProxiFyreSyncContext
    $pfCtx.AccountsRoot = $AccountsRoot
    $pfCtx.ConfigRoot = $ConfigRoot
    $pfCtx.MetaFile = $MetaFile
    $pfCtx.EnvUserName = $env:USERNAME
    $pfCtx.BridgeCsSource = $script:BridgeCsSource
    if ($script:DisabledProxyBoxes -and $script:DisabledProxyBoxes.Count -gt 0) {
        $disList = New-Object System.Collections.Generic.List[string]
        foreach ($dk in @($script:DisabledProxyBoxes.Keys)) {
            if (($nowPf - $script:DisabledProxyBoxes[$dk]).TotalSeconds -lt 600) { [void]$disList.Add([string]$dk) }
        }
        $pfCtx.DisabledBoxes = $disList.ToArray()
    }
    $pfCtx.SchemeCache = $script:ProxyDetectedSchemeCache
    if ($script:BadProxiesSession -and $script:BadProxiesSession.Count -gt 0) {
        $pfCtx.QuarantinedHostPorts = [string[]]@($script:BadProxiesSession.Keys)
    }
    if ($script:VerifiedProxiFyreFwPaths -and $script:VerifiedProxiFyreFwPaths.Count -gt 0) {
        $pfCtx.VerifiedFwPaths = [string[]]@($script:VerifiedProxiFyreFwPaths.Keys)
    }
    if (Test-Path variable:script:AccountMetaSyncLock) {
        $pfCtx.MetaSyncLock = $script:AccountMetaSyncLock
        $pfCtx.MetaCacheRef = $script:AccountMetaCache
        $pfCtx.MetaCacheFile = [string]$script:AccountMetaCacheFile
        $pfCtx.MetaDiskTicks = [long]$script:AccountMetaDiskTicks
        $pfCtx.MetaDirtyPending = [bool]$script:AccountMetaDirtyPending
    }
    $pfCtx.SkipLiveProbe = $SkipLiveProbe
    $pfCtx.IsTestMode = ($env:ZIGP_TEST_MODE -eq "1")
    $pfCtx.EnableProxyLogicInTest = [bool]$script:EnableProxyLogicInTestMode
    $pfCtx.CurExportSig = $curExportSig
    $pfCtx.CallbackId = $cbId

    $onPfDone = {
        param($payload)
        $cbKey = if ($payload -and $payload.CallbackId) { [string]$payload.CallbackId } else { "" }
        $stEntry = $null
        if ($cbKey -and $script:ProxyAsyncCallbacks.ContainsKey($cbKey)) {
            $stEntry = $script:ProxyAsyncCallbacks[$cbKey]
            [void]$script:ProxyAsyncCallbacks.Remove($cbKey)
        }
        if ($stEntry -and $stEntry.TaskKey -and $script:ProxyAsyncActiveIdByKey.ContainsKey($stEntry.TaskKey)) {
            if ([string]$script:ProxyAsyncActiveIdByKey[$stEntry.TaskKey] -eq $cbKey) {
                [void]$script:ProxyAsyncActiveIdByKey.Remove($stEntry.TaskKey)
            }
        }
        if ($null -eq $stEntry) { return }

        if ($payload -and $payload.DetectedSchemes) {
            foreach ($sk in @($payload.DetectedSchemes.Keys)) {
                $script:ProxyDetectedSchemeCache[$sk] = $payload.DetectedSchemes[$sk]
            }
        }
        if ($payload -and $payload.FirewallVerifiedPath) {
            $script:VerifiedProxiFyreFwPaths[[string]$payload.FirewallVerifiedPath] = $true
        }

        $okRes = [bool]($payload -and $payload.Ok)
        $noPx = [bool]($payload -and $payload.NoProxyBoxes)
        $actCnt = if ($payload -and $null -ne $payload.ActiveCount) { [int]$payload.ActiveCount } else { 0 }
        $livePid = if ($payload -and $payload.LivePid) { [int]$payload.LivePid } else { 0 }
        $sc = if ($payload -and $payload.StatusCode) { [string]$payload.StatusCode } else { "FAIL" }
        $msgOut = ""

        if ($noPx) {
            $script:LastProxiFyreExportSig = ""
            $script:LastProxiFyreSyncStamp = ""
            $script:VerifiedProxiFyreLivePid = 0
            $script:LastProxiFyreSyncMsg = ""
            $script:LastPfLaunchSyncUtc = [DateTime]::MinValue
            $msgOut = (U "Ch\u01b0a c\u00f3 Box n\u00e0o \u0111\u01b0\u1ee3c g\u00e1n Proxy ho\u1ea1t \u0111\u1ed9ng.")
            $finalNoPx = @{ Ok = $false; NoProxyBoxes = $true; ActiveCount = 0; Message = $msgOut }
            if ($stEntry.OnComplete) { try { & $stEntry.OnComplete $finalNoPx } catch {} }
            return
        }

        if ($okRes) {
            if ($livePid -gt 0) { $script:VerifiedProxiFyreLivePid = $livePid }
            if ($payload.ProbeAttempted -and (-not $payload.ProbeOk) -and (Test-Path function:Write-AppLog)) {
                [void](Write-AppLog "PROXY" ((U "\u26a0 C\u1ea3nh b\u00e1o: ProxiFyre \u0111ang ch\u1ea1y nh\u01b0ng ki\u1ec3m tra curl t\u1ea1m l\u1ed7i (exit=") + $payload.ProbeExitCode + (U "). Gi\u1eef nguy\u00ean ti\u1ebfn tr\u00ecnh hi\u1ec7n t\u1ea1i.")))
            }
            $doneUtc = [DateTime]::UtcNow
            $script:LastProxiFyreSyncOkUtc = $doneUtc
            $script:LastPfLaunchSyncUtc = $doneUtc
            $script:LastProxiFyreExportSig = [string]$payload.ExportSig
            $script:LastProxiFyreSyncStamp = Get-ProxiFyreSyncStamp ([string]$payload.DefaultJson)
            $msgOut = switch ($sc) {
                "PROXIFIER_RUNNING" { "Proxifier is running." }
                "SVC_RUNNING"       { U "ProxiFyreService \u0110ANG CH\u1ea0Y!" }
                "STARTED_AUTO"      { U "ProxiFyre \u0111ang ch\u1ea1y t\u1ef1 \u0111\u1ed9ng ng\u1ea7m (Kh\u00f4ng c\u1ea7n x\u00e1c nh\u1eadn Admin)" }
                default             {
                    if ($payload.ProbeAttempted -and (-not $payload.ProbeOk)) { U "ProxiFyre \u0111ang ch\u1ea1y ng\u1ea7m (C\u1ea3nh b\u00e1o: probe t\u1ea1m l\u1ed7i)." }
                    else { U "ProxiFyre \u0111ang ch\u1ea1y ng\u1ea7m & \u0111\u00e3 \u0111\u1ed3ng b\u1ed9." }
                }
            }
            $script:LastProxiFyreSyncMsg = $msgOut
        } else {
            $ecD = if ($payload -and $payload.DaemonExitCode) { [int]$payload.DaemonExitCode } else { 0 }
            $msgOut = if ($sc -eq "DAEMON_EXITED" -and $ecD -eq 126) {
                U "ProxiFyre.exe thi\u1ebfu Microsoft Visual C++ 2015-2022 x64 ho\u1eb7c b\u1ecb ch\u1eb7n DLL (ExitCode=126)."
            } elseif ($sc -eq "DAEMON_EXITED") {
                (U "ProxiFyre.exe (--allow-not-admin) t\u1ef1 tho\u00e1t (ExitCode=") + $ecD + ")."
            } else {
                U "Ch\u01b0a th\u1ec3 kh\u1edfi \u0111\u1ed9ng ProxiFyre. Ki\u1ec3m tra tools\\proxifyre."
            }
        }

        $finalRes = @{ Ok = $okRes; ActiveCount = $actCnt; Message = $msgOut }
        if ($stEntry.OnComplete) { try { & $stEntry.OnComplete $finalRes } catch {} }
    }

    $bgWork = [RoKSocksBridge]::CreateProxiFyreAsyncFullWork($pfCtx)
    [void](Invoke-ZigpAsyncOrSync -Key $TaskKey -BackgroundWork $bgWork -OnComplete $onPfDone -Control $Control -ReplacePending)
    return @{ Ok = $true; ActiveCount = 0; Async = $true; Message = "" }
}
