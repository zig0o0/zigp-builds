# ==============================================================================
# ENGINE 06: LAN / SHARED-FOLDER AUTO-UPDATER & BUILT-IN TCP UPDATE SERVER
# ==============================================================================
if (-not ("ZigpLanUpdateServer" -as [type])) {
    $lanSrvCode = @"
using System;
using System.IO;
using System.Net;
using System.Net.Sockets;
using System.Text;
using System.Threading;

public static class ZigpLanUpdateServer
{
    private static TcpListener _listener;
    private static Thread _thread;
    private static volatile bool _running;
    private static string _rootDir = "";
    private static int _port = 8787;

    public static bool IsRunning { get { return _running; } }
    public static int Port { get { return _port; } }
    public static string RootDir { get { return _rootDir; } }

    public static string Start(int port, string rootDir)
    {
        try
        {
            Stop();
            _port = (port >= 1024 && port <= 65535) ? port : 8787;
            _rootDir = rootDir ?? "";
            _listener = new TcpListener(IPAddress.Any, _port);
            _listener.Start();
            _running = true;
            _thread = new Thread(AcceptLoop);
            _thread.IsBackground = true;
            _thread.Start();
            return "OK";
        }
        catch (Exception ex)
        {
            Stop();
            return "ERR:" + ex.Message;
        }
    }

    public static void Stop()
    {
        _running = false;
        try { if (_listener != null) _listener.Stop(); } catch { }
        _listener = null;
    }

    private static void AcceptLoop()
    {
        while (_running)
        {
            try
            {
                TcpClient client = _listener.AcceptTcpClient();
                ThreadPool.QueueUserWorkItem(HandleClient, client);
            }
            catch
            {
                if (!_running) break;
                Thread.Sleep(50);
            }
        }
    }

    private static void HandleClient(object state)
    {
        using (TcpClient client = (TcpClient)state)
        {
            try
            {
                client.ReceiveTimeout = 8000;
                client.SendTimeout = 30000;
                using (NetworkStream ns = client.GetStream())
                {
                    byte[] reqBuf = new byte[2048];
                    int n = ns.Read(reqBuf, 0, reqBuf.Length);
                    if (n <= 0) return;
                    string reqStr = Encoding.ASCII.GetString(reqBuf, 0, n);
                    string firstLine = reqStr.Split(new[] { '\r', '\n' }, StringSplitOptions.RemoveEmptyEntries)[0];
                    string[] parts = firstLine.Split(' ');
                    string path = (parts.Length >= 2) ? parts[1].Trim() : "/";
                    int qIdx = path.IndexOf('?');
                    if (qIdx >= 0) path = path.Substring(0, qIdx);

                    if (path.Equals("/version.json", StringComparison.OrdinalIgnoreCase))
                    {
                        SendFile(ns, Path.Combine(_rootDir, "version.json"), "application/json; charset=utf-8");
                    }
                    else if (path.Equals("/zigp_update.zip", StringComparison.OrdinalIgnoreCase))
                    {
                        SendFile(ns, Path.Combine(_rootDir, "zigp_update.zip"), "application/zip");
                    }
                    else
                    {
                        byte[] body = Encoding.UTF8.GetBytes("Zigp LAN Update Server OK");
                        SendBytes(ns, "200 OK", "text/plain; charset=utf-8", body);
                    }
                }
            }
            catch { }
        }
    }

    private static void SendBytes(NetworkStream ns, string status, string ctype, byte[] body)
    {
        string hdr = "HTTP/1.1 " + status + "\r\nContent-Type: " + ctype + "\r\nContent-Length: " + body.Length + "\r\nConnection: close\r\n\r\n";
        byte[] hb = Encoding.ASCII.GetBytes(hdr);
        ns.Write(hb, 0, hb.Length);
        ns.Write(body, 0, body.Length);
        ns.Flush();
    }

    private static void SendFile(NetworkStream ns, string fullPath, string ctype)
    {
        if (!File.Exists(fullPath))
        {
            SendBytes(ns, "404 Not Found", "text/plain", Encoding.ASCII.GetBytes("Not Found"));
            return;
        }
        FileInfo fi = new FileInfo(fullPath);
        string hdr = "HTTP/1.1 200 OK\r\nContent-Type: " + ctype + "\r\nContent-Length: " + fi.Length + "\r\nConnection: close\r\n\r\n";
        byte[] hb = Encoding.ASCII.GetBytes(hdr);
        ns.Write(hb, 0, hb.Length);
        using (FileStream fs = new FileStream(fullPath, FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
        {
            byte[] buf = new byte[65536];
            int r;
            while ((r = fs.Read(buf, 0, buf.Length)) > 0)
            {
                ns.Write(buf, 0, r);
            }
        }
        ns.Flush();
    }
}
"@
    Add-Type -TypeDefinition $lanSrvCode -Language CSharp -ErrorAction SilentlyContinue
}

$script:UpdateConfigFile    = Join-Path $ConfigRoot "update_config.json"
$script:InstalledBuildFile  = Join-Path $ConfigRoot "installed_build.json"
$script:DefaultUpdateUrlTxt = Join-Path $ConfigRoot "default_update_url.txt"
$script:UpdateConfig = @{
    SourceUrl        = "zig0o0/zigp-updates"
    BuildSourceUrl   = "zig0o0/zigp-builds"
    GitHubToken      = ""
    ServerPort       = 8787
    AutoCheckOnStart = $true
    AutoHostOnStart  = $false
}

function Resolve-UpdateBaseUrl([string]$rawSrc) {
    if (-not $rawSrc) { return "" }
    $s = $rawSrc.Trim()
    # Allow shorthand "owner/repo" -> GitHub Releases latest download URL
    if ($s -match '^[A-Za-z0-9_.\-]+/[A-Za-z0-9_.\-]+$') {
        return "https://github.com/$s/releases/latest/download"
    }
    # Allow full repo URL "https://github.com/owner/repo"
    if ($s -match '^https?://github\.com/([A-Za-z0-9_.\-]+/[A-Za-z0-9_.\-]+)/?$') {
        return ("https://github.com/" + $matches[1] + "/releases/latest/download")
    }
    return $s
}

function Get-ZigpUpdaterAppRoot {
    if ($Global:ToolRoot -and (Test-Path -LiteralPath $Global:ToolRoot)) { return [string]$Global:ToolRoot }
    if ($ToolRoot -and (Test-Path -LiteralPath $ToolRoot)) { return [string]$ToolRoot }
    if ($ProjectRoot -and (Test-Path -LiteralPath $ProjectRoot)) { return [string]$ProjectRoot }
    return (Get-Location).Path
}

function Publish-UpdateToGitHubRelease([string]$repoOrUrl, [string]$token) {
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $repo = ""
        $s = if ($repoOrUrl) { $repoOrUrl.Trim() } else { "" }
        if ($s -match '^([A-Za-z0-9_.\-]+/[A-Za-z0-9_.\-]+)$') { $repo = $matches[1] }
        elseif ($s -match 'github\.com/([A-Za-z0-9_.\-]+/[A-Za-z0-9_.\-]+)') { $repo = $matches[1] }
        if (-not $repo) {
            return @{ Ok = $false; Message = (U "Vui l\u00f2ng nh\u1eadp \u0111\u00fang GitHub Repo d\u1ea1ng: ten_user/ten_repo") }
        }
        if (-not $token -or $token.Trim().Length -lt 10) {
            return @{ Ok = $false; Message = (U "Vui l\u00f2ng nh\u1eadp GitHub Personal Access Token (quy\u1ec1n Contents/Repo).") }
        }
        $appRoot = Get-ZigpUpdaterAppRoot
        $parentRoot = Split-Path -Parent $appRoot
        $instUpdDir = if ($parentRoot) { Join-Path $parentRoot "Installer\update" } else { "" }
        $updDir = if ($instUpdDir -and (Test-Path (Join-Path $instUpdDir "zigp_update.zip"))) { $instUpdDir } else { Join-Path $appRoot "dist\update" }
        $verPath = Join-Path $updDir "version.json"
        $zipPath = Join-Path $updDir "zigp_update.zip"
        if (-not (Test-Path $verPath) -or (-not (Test-Path $zipPath))) {
            return @{ Ok = $false; Message = (U "Ch\u01b0a c\u00f3 Installer\\update\\zigp_update.zip. H\u00e3y ch\u1ea1y Build-App.ps1 tr\u01b0\u1edbc!") }
        }

        $hdrs = @{
            "Authorization" = "Bearer " + $token.Trim()
            "Accept"        = "application/vnd.github+json"
            "User-Agent"    = "ZigpUpdater/1.0"
        }
        $tagName = "latest"
        $rel = $null
        try {
            $rel = Invoke-RestMethod -Uri "https://api.github.com/repos/$repo/releases/tags/$tagName" -Headers $hdrs -Method Get -ErrorAction Stop
        } catch { $rel = $null }

        $verInfo = ([System.IO.File]::ReadAllText($verPath, [System.Text.Encoding]::UTF8)) | ConvertFrom-Json
        $relBody = @{
            tag_name = $tagName
            name     = "Zigp Update " + $verInfo.BuildId
            body     = "Auto-published build " + $verInfo.BuildId + " (" + $verInfo.BuildTime + ")"
            draft    = $false
            prerelease = $false
        } | ConvertTo-Json

        if ($null -eq $rel) {
            try {
                $rel = Invoke-RestMethod -Uri "https://api.github.com/repos/$repo/releases" -Headers $hdrs -Method Post -Body $relBody -ContentType "application/json" -ErrorAction Stop
            } catch {
                # Repo may be brand-new with 0 commits -> create initial README.md then retry release creation
                $initBody = @{
                    message = "Initialize repository for Zigp releases"
                    content = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes("# Zigp Auto-Update Releases`n"))
                } | ConvertTo-Json
                try { Invoke-RestMethod -Uri "https://api.github.com/repos/$repo/contents/README.md" -Headers $hdrs -Method Put -Body $initBody -ContentType "application/json" -ErrorAction SilentlyContinue | Out-Null } catch {}
                Start-Sleep -Milliseconds 800
                $rel = Invoke-RestMethod -Uri "https://api.github.com/repos/$repo/releases" -Headers $hdrs -Method Post -Body $relBody -ContentType "application/json" -ErrorAction Stop
            }
        } else {
            $rel = Invoke-RestMethod -Uri ("https://api.github.com/repos/$repo/releases/" + $rel.id) -Headers $hdrs -Method Patch -Body $relBody -ContentType "application/json" -ErrorAction Stop
            # Delete old assets with same name before uploading new ones
            foreach ($a in @($rel.assets)) {
                if ($a.name -in @("version.json", "zigp_update.zip")) {
                    try { Invoke-RestMethod -Uri ("https://api.github.com/repos/$repo/releases/assets/" + $a.id) -Headers $hdrs -Method Delete -ErrorAction SilentlyContinue | Out-Null } catch {}
                }
            }
        }

        $uploadBase = ([string]$rel.upload_url) -replace '\{\?name,label\}$', ''
        foreach ($pair in @(
                @{ Path = $verPath; Name = "version.json"; CType = "application/json" },
                @{ Path = $zipPath; Name = "zigp_update.zip"; CType = "application/zip" }
            )) {
            $bytes = [System.IO.File]::ReadAllBytes($pair.Path)
            $uHdrs = @{
                "Authorization" = "Bearer " + $token.Trim()
                "Accept"        = "application/vnd.github+json"
                "User-Agent"    = "ZigpUpdater/1.0"
            }
            [void](Invoke-RestMethod -Uri ($uploadBase + "?name=" + $pair.Name) -Headers $uHdrs -Method Post -Body $bytes -ContentType $pair.CType -ErrorAction Stop)
        }
        return @{ Ok = $true; Message = ((U "\u0110\u00e3 \u0111\u1ea9y th\u00e0nh c\u00f4ng b\u1ea3n ") + $verInfo.BuildId + (U " l\u00ean GitHub (") + $repo + (U ")! M\u1ecdi PC kh\u00e1c c\u00f3 th\u1ec3 b\u1ea5m C\u1eadp nh\u1eadt ngay.")) }
    } catch {
        return @{ Ok = $false; Message = $_.Exception.Message }
    }
}

function Get-LocalLanIpv4 {
    try {
        $ifaces = [System.Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()
        foreach ($ni in $ifaces) {
            if ($ni.OperationalStatus -ne [System.Net.NetworkInformation.OperationalStatus]::Up) { continue }
            if ($ni.NetworkInterfaceType -eq [System.Net.NetworkInformation.NetworkInterfaceType]::Loopback) { continue }
            if ($ni.Description -match 'Virtual|Hyper-V|VMware|VirtualBox|Loopback|TAP|TUN|WSL|Bluetooth') { continue }
            $props = $ni.GetIPProperties()
            foreach ($ua in $props.UnicastAddresses) {
                if ($ua.Address.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork) {
                    $ip = $ua.Address.ToString()
                    if ($ip -match '^(192\.168\.|10\.|172\.(1[6-9]|2[0-9]|3[0-1])\.)') {
                        return $ip
                    }
                }
            }
        }
    } catch {}
    return "127.0.0.1"
}

function Load-UpdateConfigFromDisk {
    try {
        if (Test-Path $script:UpdateConfigFile) {
            $raw = [System.IO.File]::ReadAllText($script:UpdateConfigFile, [System.Text.Encoding]::UTF8)
            if ($raw) {
                $j = $raw | ConvertFrom-Json
                if ($null -ne $j.SourceUrl)        { $script:UpdateConfig.SourceUrl        = ([string]$j.SourceUrl).Trim() }
                if ($null -ne $j.BuildSourceUrl)   { $script:UpdateConfig.BuildSourceUrl   = ([string]$j.BuildSourceUrl).Trim() }
                if ($null -ne $j.GitHubToken)      { $script:UpdateConfig.GitHubToken      = ([string]$j.GitHubToken).Trim() }
                if ($null -ne $j.ServerPort)       { $script:UpdateConfig.ServerPort       = [Math]::Max(1024, [Math]::Min(65535, [int]$j.ServerPort)) }
                if ($null -ne $j.AutoCheckOnStart) { $script:UpdateConfig.AutoCheckOnStart = [bool]$j.AutoCheckOnStart }
                if ($null -ne $j.AutoHostOnStart)  { $script:UpdateConfig.AutoHostOnStart  = [bool]$j.AutoHostOnStart }
            }
        }
    } catch {}
    if (-not $script:UpdateConfig.SourceUrl -and (Test-Path $script:DefaultUpdateUrlTxt)) {
        try {
            $defU = ([System.IO.File]::ReadAllText($script:DefaultUpdateUrlTxt, [System.Text.Encoding]::UTF8)).Trim()
            if ($defU) { $script:UpdateConfig.SourceUrl = $defU }
        } catch {}
    }
    if (-not $script:UpdateConfig.BuildSourceUrl) {
        $script:UpdateConfig.BuildSourceUrl = "zig0o0/zigp-builds"
    }
}

function Save-UpdateConfigToDisk {
    try {
        if (-not (Test-Path $ConfigRoot)) { [void](New-Item -ItemType Directory -Path $ConfigRoot -Force) }
        $payload = [ordered]@{
            SourceUrl        = [string]$script:UpdateConfig.SourceUrl
            BuildSourceUrl   = [string]$script:UpdateConfig.BuildSourceUrl
            GitHubToken      = [string]$script:UpdateConfig.GitHubToken
            ServerPort       = [int]$script:UpdateConfig.ServerPort
            AutoCheckOnStart = [bool]$script:UpdateConfig.AutoCheckOnStart
            AutoHostOnStart  = [bool]$script:UpdateConfig.AutoHostOnStart
        }
        $json = $payload | ConvertTo-Json -Depth 3
        [System.IO.File]::WriteAllText($script:UpdateConfigFile, $json, (New-Object System.Text.UTF8Encoding($false)))
    } catch {}
}

function Get-LocalInstalledBuildInfo {
    $info = @{ Version = "0.0.1"; BuildId = ""; BuildTime = ""; Sha256 = "" }
    try {
        if (Test-Path $script:InstalledBuildFile) {
            $j = ([System.IO.File]::ReadAllText($script:InstalledBuildFile, [System.Text.Encoding]::UTF8)) | ConvertFrom-Json
            if ($j.Version)   { $info.Version   = [string]$j.Version }
            if ($j.BuildId)   { $info.BuildId   = [string]$j.BuildId }
            if ($j.BuildTime) { $info.BuildTime = [string]$j.BuildTime }
            if ($j.Sha256)    { $info.Sha256    = [string]$j.Sha256 }
        } else {
            $appRoot = Get-ZigpUpdaterAppRoot
            $parentRoot = Split-Path -Parent $appRoot
            $instVer = if ($parentRoot) { Join-Path $parentRoot "Installer\update\version.json" } else { "" }
            $localUpdVer = if ($instVer -and (Test-Path $instVer)) { $instVer } else { Join-Path $appRoot "dist\update\version.json" }
            if (Test-Path $localUpdVer) {
                $j = ([System.IO.File]::ReadAllText($localUpdVer, [System.Text.Encoding]::UTF8)) | ConvertFrom-Json
                if ($j.Version)   { $info.Version   = [string]$j.Version }
                if ($j.BuildId)   { $info.BuildId   = [string]$j.BuildId }
                if ($j.BuildTime) { $info.BuildTime = [string]$j.BuildTime }
                if ($j.Sha256)    { $info.Sha256    = [string]$j.Sha256 }
            }
        }
    } catch {}
    return $info
}

function Start-LanUpdateServer([int]$port = 0) {
    $p = if ($port -ge 1024 -and $port -le 65535) { $port } else { [int]$script:UpdateConfig.ServerPort }
    $appRoot = Get-ZigpUpdaterAppRoot
    $parentRoot = Split-Path -Parent $appRoot
    $instUpdDir = if ($parentRoot) { Join-Path $parentRoot "Installer\update" } else { "" }
    $updDir = if ($instUpdDir -and (Test-Path (Join-Path $instUpdDir "zigp_update.zip"))) { $instUpdDir } else { Join-Path $appRoot "dist\update" }
    if (-not (Test-Path (Join-Path $updDir "zigp_update.zip"))) {
        return @{ Ok = $false; Url = ""; Error = (U "Ch\u01b0a c\u00f3 g\u00f3i Installer\\update\\zigp_update.zip. H\u00e3y ch\u1ea1y Build-App.ps1 tr\u00ean PC ch\u00ednh tr\u01b0\u1edbc!") }
    }
    $res = [ZigpLanUpdateServer]::Start($p, $updDir)
    if ($res -eq "OK") {
        # Ensure Windows Firewall allows inbound LAN TCP on this port (one-time silent check)
        try {
            $hasFw = $false
            $fwOut = & netsh advfirewall firewall show rule name="Zigp LAN Update Server (TCP $p)" 2>&1
            if ($LASTEXITCODE -eq 0 -and ($fwOut -join "`n") -match "Zigp LAN Update Server") { $hasFw = $true }
            if (-not $hasFw) {
                Start-Process -FilePath "netsh.exe" -ArgumentList "advfirewall firewall add rule name=`"Zigp LAN Update Server (TCP $p)`" dir=in action=allow protocol=TCP localport=$p profile=private,domain" -Verb RunAs -WindowStyle Hidden -ErrorAction SilentlyContinue
            }
        } catch {}
        $ip = Get-LocalLanIpv4
        $url = "http://${ip}:${p}"
        return @{ Ok = $true; Url = $url; Port = $p; Error = "" }
    }
    return @{ Ok = $false; Url = ""; Error = $res }
}

function Stop-LanUpdateServer {
    try { [ZigpLanUpdateServer]::Stop() } catch {}
}

function Test-RemoteUpdateAvailable([string]$sourceOverride = "") {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $rawSrc = if ($sourceOverride) { $sourceOverride.Trim() } else { ([string]$script:UpdateConfig.SourceUrl).Trim() }
    $src = Resolve-UpdateBaseUrl $rawSrc
    if (-not $src) {
        return @{ Ok = $false; HasUpdate = $false; Error = (U "Ch\u01b0a nh\u1eadp GitHub Repo (user/repo) ho\u1eb7c URL c\u1eadp nh\u1eadt.") }
    }
    $local = Get-LocalInstalledBuildInfo
    try {
        $rawJson = ""
        if ($src -match '^https?://') {
            $base = $src.TrimEnd('/')
            $verUrl = if ($base -match 'version\.json$') { $base } else { "$base/version.json" }
            $req = [System.Net.HttpWebRequest]::Create($verUrl)
            $req.Timeout = 12000
            $req.ReadWriteTimeout = 15000
            $req.AllowAutoRedirect = $true
            $req.UserAgent = "ZigpUpdater/1.0"
            $resp = $req.GetResponse()
            try {
                $sr = New-Object System.IO.StreamReader($resp.GetResponseStream(), [System.Text.Encoding]::UTF8)
                $rawJson = $sr.ReadToEnd()
                $sr.Close()
            } finally { $resp.Close() }
        } else {
            $verFile = if ($src -match 'version\.json$') { $src } else { Join-Path $src "version.json" }
            if (-not (Test-Path $verFile)) {
                return @{ Ok = $false; HasUpdate = $false; Error = ((U "Kh\u00f4ng t\u00ecm th\u1ea5y file: ") + $verFile) }
            }
            $rawJson = [System.IO.File]::ReadAllText($verFile, [System.Text.Encoding]::UTF8)
        }
        $rem = $rawJson | ConvertFrom-Json
        $remId   = [string]$rem.BuildId
        $remSha  = ([string]$rem.Sha256).ToUpper()
        $remTime = [string]$rem.BuildTime
        $remSize = [long]$rem.SizeBytes
        $remPkg  = if ($null -ne $rem.PSObject.Properties["PackageFile"] -and $rem.PackageFile) { [string]$rem.PackageFile } else { "zigp_update.zip" }
        $locSha  = ([string]$local.Sha256).ToUpper()
        $hasNew  = ($remSha -and ($remSha -ne $locSha)) -or ($remId -and ($remId -ne $local.BuildId))
        return @{
            Ok              = $true
            HasUpdate       = $hasNew
            LocalBuildId    = $local.BuildId
            RemoteVersion   = [string]$rem.Version
            RemoteBuildId   = $remId
            RemoteBuildTime = $remTime
            RemoteSizeKB    = [Math]::Round($remSize / 1KB, 1)
            RemoteSha256    = $remSha
            PackageFile     = $remPkg
            Error           = ""
        }
    } catch {
        return @{ Ok = $false; HasUpdate = $false; Error = $_.Exception.Message }
    }
}

function Invoke-ApplyLanUpdate([string]$sourceOverride = "", [bool]$autoRestart = $true) {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $rawSrc = if ($sourceOverride) { $sourceOverride.Trim() } else { ([string]$script:UpdateConfig.SourceUrl).Trim() }
    $src = Resolve-UpdateBaseUrl $rawSrc
    $chk = Test-RemoteUpdateAvailable $src
    if (-not $chk.Ok) {
        return @{ Ok = $false; Message = $chk.Error }
    }

    $tmpZip = Join-Path $env:TEMP ("zigp_lan_upd_" + [Guid]::NewGuid().ToString("N").Substring(0, 8) + ".zip")
    try {
        if ($src -match '^https?://') {
            $base = $src.TrimEnd('/')
            if ($base -match '/version\.json$') { $base = $base.Substring(0, $base.Length - 13) }
            $zipUrl = "$base/zigp_update.zip"
            $req = [System.Net.HttpWebRequest]::Create($zipUrl)
            $req.Timeout = 25000
            $req.ReadWriteTimeout = 60000
            $req.AllowAutoRedirect = $true
            $req.UserAgent = "ZigpUpdater/1.0"
            $resp = $req.GetResponse()
            try {
                $rs = $resp.GetResponseStream()
                $fs = New-Object System.IO.FileStream($tmpZip, [System.IO.FileMode]::Create, [System.IO.FileAccess]::Write)
                try {
                    $buf = New-Object byte[] 65536
                    while (($n = $rs.Read($buf, 0, $buf.Length)) -gt 0) { $fs.Write($buf, 0, $n) }
                } finally { $fs.Close() }
            } finally { $resp.Close() }
        } else {
            $baseDir = if ($src -match 'version\.json$') { Split-Path -Parent $src } else { $src }
            $zipSrc = Join-Path $baseDir "zigp_update.zip"
            if (-not (Test-Path $zipSrc)) {
                return @{ Ok = $false; Message = ((U "Kh\u00f4ng t\u00ecm th\u1ea5y g\u00f3i c\u1eadp nh\u1eadt: ") + $zipSrc) }
            }
            Copy-Item -LiteralPath $zipSrc -Destination $tmpZip -Force
        }

        if ($chk.RemoteSha256) {
            $gotSha = (Get-FileHash -Path $tmpZip -Algorithm SHA256).Hash.ToUpper()
            if ($gotSha -ne $chk.RemoteSha256.ToUpper()) {
                return @{ Ok = $false; Message = (U "L\u1ed7i ki\u1ec3m tra SHA-256 g\u00f3i c\u1eadp nh\u1eadt kh\u00f4ng kh\u1edbp (file t\u1ea3i b\u1ecb l\u1ed7i m\u1ea1ng).") }
            }
        }

        $appRoot = Get-ZigpUpdaterAppRoot
        Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction SilentlyContinue
        $za = [System.IO.Compression.ZipFile]::OpenRead($tmpZip)
        try {
            $stoppedAuxForUpd = $false
            foreach ($entry in $za.Entries) {
                if ([string]::IsNullOrEmpty($entry.Name)) { continue }
                $rel = $entry.FullName.Replace('/', '\')
                # Safety guard: NEVER touch Accounts\, config\, logs\, or Rise of Kingdoms*\
                if ($rel -match '^(Accounts|config|logs|Rise of Kingdoms.*)\\') { continue }
                if ((-not $stoppedAuxForUpd) -and ($rel -like "tools\proxifyre\*")) {
                    $stoppedAuxForUpd = $true
                    try { & taskkill.exe /F /IM ProxiFyre.exe 2>$null | Out-Null } catch {}
                    Start-Sleep -Milliseconds 150
                }
                $dst = Join-Path $appRoot $rel
                $parent = Split-Path -Parent $dst
                if ($parent -and (-not (Test-Path $parent))) { [void](New-Item -ItemType Directory -Path $parent -Force) }
                if ($rel -ieq "Zigp-0.0.1.exe") {
                    $oldExe = "$dst.old"
                    if (Test-Path $oldExe) { Remove-Item -LiteralPath $oldExe -Force -ErrorAction SilentlyContinue }
                    if (Test-Path $dst) {
                        try { Move-Item -LiteralPath $dst -Destination $oldExe -Force -ErrorAction Stop } catch {}
                    }
                }
                try {
                    [System.IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $dst, $true)
                } catch {
                    if ($rel -like "tools\proxifyre\*") {
                        try {
                            Move-Item -LiteralPath $dst -Destination ($dst + ".old_" + [DateTime]::UtcNow.Ticks) -Force -ErrorAction SilentlyContinue
                            [System.IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $dst, $true)
                        } catch {}
                    } else { throw }
                }
            }
        } finally {
            $za.Dispose()
        }

        $instPayload = [ordered]@{
            Version   = $chk.RemoteVersion
            BuildId   = $chk.RemoteBuildId
            BuildTime = $chk.RemoteBuildTime
            Sha256    = $chk.RemoteSha256
            UpdatedAt = (Get-Date).ToString("yyyy-MM-dd HH:mm:ss")
        }
        [System.IO.File]::WriteAllText($script:InstalledBuildFile, ($instPayload | ConvertTo-Json -Depth 3), (New-Object System.Text.UTF8Encoding($false)))
        try {
            if (Get-Command Clear-LsDatVerifyStampCache -ErrorAction SilentlyContinue) {
                [void](Clear-LsDatVerifyStampCache)
            }
            if (Get-Command Sync-PendingLsDatPatch -ErrorAction SilentlyContinue) {
                if ($script:LastVerifiedLsDatStampByPath) { $script:LastVerifiedLsDatStampByPath.Clear() }
                [void](Sync-PendingLsDatPatch)
            }
        } catch {}

        if ($autoRestart) {
            Start-DeferredAppRelaunch $PID
        }
        return @{ Ok = $true; Message = ((U "\u0110\u00e3 c\u1eadp nh\u1eadt th\u00e0nh c\u00f4ng b\u1ea3n ") + $chk.RemoteBuildId + " (" + $chk.RemoteBuildTime + ")!") }
    } catch {
        return @{ Ok = $false; Message = $_.Exception.Message }
    } finally {
        if (Test-Path $tmpZip) { Remove-Item -LiteralPath $tmpZip -Force -ErrorAction SilentlyContinue }
    }
}

function Invoke-ApplyFullRebuild([string]$buildSourceOverride = "", [bool]$wipeUserData = $false, [bool]$autoRestart = $true) {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $rawSrc = if ($buildSourceOverride) { $buildSourceOverride.Trim() } else { ([string]$script:UpdateConfig.BuildSourceUrl).Trim() }
    if (-not $rawSrc) { $rawSrc = "zig0o0/zigp-builds" }
    $src = Resolve-UpdateBaseUrl $rawSrc
    $chk = Test-RemoteUpdateAvailable $src
    if (-not $chk.Ok) {
        return @{ Ok = $false; Message = $chk.Error }
    }

    $pkgName = if ($chk.PackageFile) { [string]$chk.PackageFile } else { "zigp_full_build.zip" }
    $tmpZip = Join-Path $env:TEMP ("zigp_full_bld_" + [Guid]::NewGuid().ToString("N").Substring(0, 8) + ".zip")
    try {
        if ($src -match '^https?://') {
            $base = $src.TrimEnd('/')
            if ($base -match '/version\.json$') { $base = $base.Substring(0, $base.Length - 13) }
            $zipUrl = "$base/$pkgName"
            $req = [System.Net.HttpWebRequest]::Create($zipUrl)
            $req.Timeout = 30000
            $req.ReadWriteTimeout = 90000
            $req.AllowAutoRedirect = $true
            $req.UserAgent = "ZigpUpdater/1.0"
            $resp = $req.GetResponse()
            try {
                $rs = $resp.GetResponseStream()
                $fs = New-Object System.IO.FileStream($tmpZip, [System.IO.FileMode]::Create, [System.IO.FileAccess]::Write)
                try {
                    $buf = New-Object byte[] 65536
                    while (($n = $rs.Read($buf, 0, $buf.Length)) -gt 0) { $fs.Write($buf, 0, $n) }
                } finally { $fs.Close() }
            } finally { $resp.Close() }
        } else {
            $baseDir = if ($src -match 'version\.json$') { Split-Path -Parent $src } else { $src }
            $zipSrc = Join-Path $baseDir $pkgName
            if (-not (Test-Path $zipSrc)) {
                return @{ Ok = $false; Message = ((U "Kh\u00f4ng t\u00ecm th\u1ea5y g\u00f3i Build: ") + $zipSrc) }
            }
            Copy-Item -LiteralPath $zipSrc -Destination $tmpZip -Force
        }

        if ($chk.RemoteSha256) {
            $gotSha = (Get-FileHash -Path $tmpZip -Algorithm SHA256).Hash.ToUpper()
            if ($gotSha -ne $chk.RemoteSha256.ToUpper()) {
                return @{ Ok = $false; Message = (U "L\u1ed7i SHA-256 g\u00f3i Build kh\u00f4ng kh\u1edbp (file t\u1ea3i b\u1ecb l\u1ed7i m\u1ea1ng).") }
            }
        }

        $appRoot = Get-ZigpUpdaterAppRoot
        # Stop background helper processes so tools\ files are unlocked for clean wipe
        try { & taskkill.exe /F /IM ProxiFyre.exe 2>$null | Out-Null } catch {}
        try { & taskkill.exe /F /IM RoKSocksBridgeDaemon.exe 2>$null | Out-Null } catch {}
        Start-Sleep -Milliseconds 250

        # Preserve ProxiFyre app-config.json if keeping user data
        $savedPfCfg = ""
        $pfCfgPath = Join-Path $appRoot "tools\proxifyre\app-config.json"
        if ((-not $wipeUserData) -and (Test-Path -LiteralPath $pfCfgPath)) {
            try { $savedPfCfg = [System.IO.File]::ReadAllText($pfCfgPath, [System.Text.Encoding]::UTF8) } catch {}
        }

        # Clean wipe runtime folders before extracting fresh build
        $dirsToWipe = @("src", "assets", "tools")
        if ($wipeUserData) {
            $dirsToWipe += @("Accounts", "config", "logs")
        }
        foreach ($dRel in $dirsToWipe) {
            $dFull = Join-Path $appRoot $dRel
            if (Test-Path -LiteralPath $dFull) {
                try { Remove-Item -LiteralPath $dFull -Recurse -Force -ErrorAction SilentlyContinue } catch {}
            }
        }
        # Clean stale *.old files at appRoot
        Get-ChildItem -Path $appRoot -Filter "*.old*" -File -ErrorAction SilentlyContinue | ForEach-Object {
            try { Remove-Item -LiteralPath $_.FullName -Force -ErrorAction SilentlyContinue } catch {}
        }

        Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction SilentlyContinue
        $za = [System.IO.Compression.ZipFile]::OpenRead($tmpZip)
        try {
            foreach ($entry in $za.Entries) {
                if ([string]::IsNullOrEmpty($entry.Name)) { continue }
                $rel = $entry.FullName.Replace('/', '\')
                if ((-not $wipeUserData) -and ($rel -match '^(Accounts|config|logs|Rise of Kingdoms.*)\\')) { continue }
                if ($rel -match '^Rise of Kingdoms.*\\') { continue }
                $dst = Join-Path $appRoot $rel
                $parent = Split-Path -Parent $dst
                if ($parent -and (-not (Test-Path $parent))) { [void](New-Item -ItemType Directory -Path $parent -Force) }
                if ($rel -ieq "Zigp-0.0.1.exe") {
                    $oldExe = "$dst.old"
                    if (Test-Path $oldExe) { Remove-Item -LiteralPath $oldExe -Force -ErrorAction SilentlyContinue }
                    if (Test-Path $dst) {
                        try { Move-Item -LiteralPath $dst -Destination $oldExe -Force -ErrorAction Stop } catch {}
                    }
                }
                [System.IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $dst, $true)
            }
        } finally {
            $za.Dispose()
        }

        if ($savedPfCfg) {
            try {
                $pfDirR = Split-Path -Parent $pfCfgPath
                if (-not (Test-Path $pfDirR)) { [void](New-Item -ItemType Directory -Path $pfDirR -Force) }
                [System.IO.File]::WriteAllText($pfCfgPath, $savedPfCfg, (New-Object System.Text.UTF8Encoding($false)))
            } catch {}
        }

        if (-not (Test-Path $ConfigRoot)) { [void](New-Item -ItemType Directory -Path $ConfigRoot -Force) }
        $instPayload = [ordered]@{
            Version   = $chk.RemoteVersion
            BuildId   = $chk.RemoteBuildId
            BuildTime = $chk.RemoteBuildTime
            Sha256    = $chk.RemoteSha256
            UpdatedAt = (Get-Date).ToString("yyyy-MM-dd HH:mm:ss")
            Mode      = "FULL_BUILD"
        }
        [System.IO.File]::WriteAllText($script:InstalledBuildFile, ($instPayload | ConvertTo-Json -Depth 3), (New-Object System.Text.UTF8Encoding($false)))
        Save-UpdateConfigToDisk
        try {
            if (Get-Command Clear-LsDatVerifyStampCache -ErrorAction SilentlyContinue) { [void](Clear-LsDatVerifyStampCache) }
            if (Get-Command Sync-PendingLsDatPatch -ErrorAction SilentlyContinue) {
                if ($script:LastVerifiedLsDatStampByPath) { $script:LastVerifiedLsDatStampByPath.Clear() }
                [void](Sync-PendingLsDatPatch)
            }
        } catch {}

        if ($autoRestart) {
            Start-DeferredAppRelaunch $PID
        }
        return @{ Ok = $true; Message = ((U "\u0110\u00e3 Build l\u1ea1i to\u00e0n b\u1ed9 b\u1ea3n ") + $chk.RemoteBuildId + " (" + $chk.RemoteBuildTime + ")!") }
    } catch {
        return @{ Ok = $false; Message = $_.Exception.Message }
    } finally {
        if (Test-Path $tmpZip) { Remove-Item -LiteralPath $tmpZip -Force -ErrorAction SilentlyContinue }
    }
}

function Start-DeferredAppRelaunch([int]$waitPid = $PID) {
    $appRoot = Get-ZigpUpdaterAppRoot
    $exePath = Join-Path $appRoot "Zigp-0.0.1.exe"
    if (-not (Test-Path $exePath)) { return }
    $oldExe = "$exePath.old"
    $cmd = "`$i = 0; while (`$i -lt 80 -and ((Get-Process -Id $waitPid -ErrorAction SilentlyContinue) -or (Get-Process -Name 'Zigp-0.0.1' -ErrorAction SilentlyContinue))) { Start-Sleep -Milliseconds 250; `$i++ }; Start-Sleep -Milliseconds 300; if (Test-Path '$oldExe') { Remove-Item -LiteralPath '$oldExe' -Force -ErrorAction SilentlyContinue }; Start-Process -FilePath '$exePath'"
    Start-Process -FilePath "powershell.exe" -ArgumentList "-NoProfile -WindowStyle Hidden -Command `"$cmd`"" -WindowStyle Hidden
}

Load-UpdateConfigFromDisk
if ($script:UpdateConfig.AutoHostOnStart) {
    [void](Start-LanUpdateServer $script:UpdateConfig.ServerPort)
}
