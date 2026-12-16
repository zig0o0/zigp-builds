using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.IO.Compression;
using System.Net;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.ServiceProcess;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;
using System.Windows.Forms;
using Microsoft.Win32;

[assembly: AssemblyTitle("Tr\u1ee3 L\u00fd Zigp beta-0.0.1 - All-in-One Installer")]
[assembly: AssemblyDescription("Tr\u00ecnh c\u00e0i \u0111\u1eb7t t\u1ef1 \u0111\u1ed9ng A-Z Tr\u1ee3 L\u00fd Zigp beta-0.0.1")]
[assembly: AssemblyCompany("Zigp")]
[assembly: AssemblyProduct("Tr\u1ee3 L\u00fd Zigp beta-0.0.1")]
[assembly: AssemblyVersion("0.0.1.0")]
[assembly: AssemblyFileVersion("0.0.1.0")]
[assembly: AssemblyInformationalVersion("beta-0.0.1")]

namespace RoKSetup
{
    internal static class NativeDark
    {
        [DllImport("dwmapi.dll")]
        private static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int attrValue, int attrSize);

        [DllImport("user32.dll")]
        public static extern bool SetProcessDPIAware();

        public static void ApplyDarkTitleBar(IntPtr handle)
        {
            try
            {
                int val = 1;
                if (DwmSetWindowAttribute(handle, 20, ref val, sizeof(int)) != 0)
                {
                    DwmSetWindowAttribute(handle, 19, ref val, sizeof(int));
                }
            }
            catch { }
        }
    }

    internal sealed class SetupForm : Form
    {
        private TextBox txtInstallDir;
        private TextBox txtGameDir;
        private Label lblGameHint;
        private CheckBox chkAutoDownloadGame;
        private CheckBox chkDesktopShortcut;
        private CheckBox chkLaunchAfter;
        private ProgressBar progressBar;
        private Label lblStep;
        private TextBox txtLog;
        private Button btnInstall;
        private Button btnClose;
        private Button btnBrowseInstall;
        private Button btnBrowseGame;
        private volatile bool isInstalling = false;
        private volatile bool installDone = false;

        public SetupForm()
        {
            Text = "C\u00e0i \u0110\u1eb7t Tr\u1ee3 L\u00fd Zigp beta-0.0.1 (T\u1ef1 \u0110\u1ed9ng T\u1eeb A - Z)";
            ClientSize = new Size(628, 498);
            FormBorderStyle = FormBorderStyle.FixedSingle;
            MaximizeBox = false;
            StartPosition = FormStartPosition.CenterScreen;
            BackColor = Color.FromArgb(11, 15, 23);
            ForeColor = Color.FromArgb(241, 245, 249);
            Font = new Font("Segoe UI", 9f, FontStyle.Regular);

            try
            {
                Icon exeIcon = Icon.ExtractAssociatedIcon(Application.ExecutablePath);
                if (exeIcon != null) Icon = exeIcon;
            }
            catch { }

            HandleCreated += (s, e) => NativeDark.ApplyDarkTitleBar(Handle);

            Panel pnlHeader = new Panel
            {
                Location = new Point(16, 14),
                Size = new Size(596, 62),
                BackColor = Color.FromArgb(17, 24, 39),
                BorderStyle = BorderStyle.FixedSingle
            };
            Label lblTitle = new Label
            {
                Text = "Tr\u1ee3 L\u00fd Zigp beta-0.0.1",
                Font = new Font("Segoe UI", 12f, FontStyle.Bold),
                ForeColor = Color.FromArgb(248, 250, 252),
                Location = new Point(14, 9),
                Size = new Size(564, 24)
            };
            Label lblSub = new Label
            {
                Text = "T\u1ef1 \u0111\u1ed9ng c\u00e0i App, Sandboxie-Plus, Driver Proxy, Game RoK PC & Engine Auto Ng\u1ea7m (A - Z).",
                Font = new Font("Segoe UI", 8.5f, FontStyle.Regular),
                ForeColor = Color.FromArgb(148, 163, 184),
                Location = new Point(14, 35),
                Size = new Size(568, 18)
            };
            pnlHeader.Controls.Add(lblTitle);
            pnlHeader.Controls.Add(lblSub);
            Controls.Add(pnlHeader);

            Label lblInst = new Label
            {
                Text = "1. Th\u01b0 m\u1ee5c c\u00e0i \u0111\u1eb7t ph\u1ea7n m\u1ec1m:",
                Font = new Font("Segoe UI", 8.75f, FontStyle.Bold),
                ForeColor = Color.FromArgb(56, 189, 248),
                Location = new Point(16, 88),
                Size = new Size(340, 18)
            };
            txtInstallDir = new TextBox
            {
                Text = @"C:\Zigp",
                Location = new Point(16, 110),
                Size = new Size(502, 25),
                BackColor = Color.FromArgb(17, 22, 33),
                ForeColor = Color.FromArgb(241, 245, 249),
                BorderStyle = BorderStyle.FixedSingle,
                Font = new Font("Segoe UI", 9.25f)
            };
            btnBrowseInstall = CreateFlatButton("Ch\u1ecdn...", 526, 109, 86, 26, false);
            btnBrowseInstall.Click += (s, e) =>
            {
                using (FolderBrowserDialog fbd = new FolderBrowserDialog())
                {
                    fbd.Description = "Ch\u1ecdn th\u01b0 m\u1ee5c c\u00e0i \u0111\u1eb7t Tr\u1ee3 L\u00fd Zigp beta-0.0.1:";
                    fbd.SelectedPath = txtInstallDir.Text;
                    if (fbd.ShowDialog(this) == DialogResult.OK)
                    {
                        string p = fbd.SelectedPath.TrimEnd('\\');
                        if (!p.EndsWith("Zigp", StringComparison.OrdinalIgnoreCase))
                        {
                            p = Path.Combine(p, "Zigp");
                        }
                        txtInstallDir.Text = p;
                    }
                }
            };
            Controls.AddRange(new Control[] { lblInst, txtInstallDir, btnBrowseInstall });

            Label lblGame = new Label
            {
                Text = "2. Th\u01b0 m\u1ee5c Game Rise of Kingdoms PC (ch\u1ee9a MASS.exe):",
                Font = new Font("Segoe UI", 8.75f, FontStyle.Bold),
                ForeColor = Color.FromArgb(56, 189, 248),
                Location = new Point(16, 146),
                Size = new Size(440, 18)
            };
            txtGameDir = new TextBox
            {
                Text = "",
                Location = new Point(16, 168),
                Size = new Size(502, 25),
                BackColor = Color.FromArgb(17, 22, 33),
                ForeColor = Color.FromArgb(241, 245, 249),
                BorderStyle = BorderStyle.FixedSingle,
                Font = new Font("Segoe UI", 9.25f)
            };
            btnBrowseGame = CreateFlatButton("Ch\u1ecdn...", 526, 167, 86, 26, false);
            btnBrowseGame.Click += (s, e) =>
            {
                using (FolderBrowserDialog fbd = new FolderBrowserDialog())
                {
                    fbd.Description = "Ch\u1ecdn th\u01b0 m\u1ee5c c\u00e0i \u0111\u1eb7t Rise of Kingdoms PC (ch\u1ee9a file MASS.exe):";
                    if (Directory.Exists(txtGameDir.Text)) fbd.SelectedPath = txtGameDir.Text;
                    if (fbd.ShowDialog(this) == DialogResult.OK)
                    {
                        string v = InstallerEngine.ValidateGameFolder(fbd.SelectedPath);
                        txtGameDir.Text = v ?? fbd.SelectedPath;
                        RefreshGameHint();
                    }
                }
            };
            txtGameDir.TextChanged += (s, e) => RefreshGameHint();
            lblGameHint = new Label
            {
                Text = "",
                Font = new Font("Segoe UI", 8.25f, FontStyle.Regular),
                Location = new Point(16, 196),
                Size = new Size(596, 18)
            };
            Controls.AddRange(new Control[] { lblGame, txtGameDir, btnBrowseGame, lblGameHint });

            chkAutoDownloadGame = new CheckBox
            {
                Text = "T\u1ef1 \u0111\u1ed9ng t\u1ea3i & c\u00e0i b\u1ea3n Game Rise of Kingdoms PC ch\u00ednh th\u1ee9c (~5.5 GB) n\u1ebfu m\u00e1y ch\u01b0a c\u00f3",
                Checked = true,
                ForeColor = Color.FromArgb(56, 189, 248),
                Location = new Point(18, 220),
                Size = new Size(594, 22)
            };
            chkAutoDownloadGame.CheckedChanged += (s, e) => RefreshGameHint();
            Controls.Add(chkAutoDownloadGame);

            chkDesktopShortcut = new CheckBox
            {
                Text = "T\u1ea1o bi\u1ec3u t\u01b0\u1ee3ng ngo\u00e0i M\u00e0n h\u00ecnh ch\u00ednh (Desktop)",
                Checked = true,
                ForeColor = Color.FromArgb(226, 232, 240),
                Location = new Point(18, 246),
                Size = new Size(310, 22)
            };
            chkLaunchAfter = new CheckBox
            {
                Text = "M\u1edf ngay \u1ee9ng d\u1ee5ng sau khi c\u00e0i xong",
                Checked = true,
                ForeColor = Color.FromArgb(226, 232, 240),
                Location = new Point(340, 246),
                Size = new Size(272, 22)
            };
            Controls.Add(chkDesktopShortcut);
            Controls.Add(chkLaunchAfter);

            lblStep = new Label
            {
                Text = "S\u1eb5n s\u00e0ng c\u00e0i \u0111\u1eb7t t\u1ef1 \u0111\u1ed9ng.",
                Font = new Font("Segoe UI", 8.5f, FontStyle.Bold),
                ForeColor = Color.FromArgb(148, 163, 184),
                Location = new Point(16, 276),
                Size = new Size(596, 18)
            };
            progressBar = new ProgressBar
            {
                Location = new Point(16, 297),
                Size = new Size(596, 16),
                Minimum = 0,
                Maximum = 100,
                Value = 0
            };
            txtLog = new TextBox
            {
                Multiline = true,
                ReadOnly = true,
                ScrollBars = ScrollBars.Vertical,
                BackColor = Color.FromArgb(9, 12, 19),
                ForeColor = Color.FromArgb(203, 213, 225),
                BorderStyle = BorderStyle.FixedSingle,
                Font = new Font("Consolas", 8.5f),
                Location = new Point(16, 321),
                Size = new Size(596, 114)
            };
            Controls.AddRange(new Control[] { lblStep, progressBar, txtLog });

            btnInstall = CreateFlatButton("C\u00c0I \u0110\u1eb6T T\u1ef0 \u0110\u1ed8NG (A - Z)", 310, 448, 210, 34, true);
            btnClose = CreateFlatButton("Tho\u00e1t", 528, 448, 84, 34, false);

            btnInstall.Click += OnInstallClick;
            btnClose.Click += (s, e) =>
            {
                if (!isInstalling) Close();
            };
            FormClosing += (s, e) =>
            {
                if (isInstalling) e.Cancel = true;
            };
            Controls.Add(btnInstall);
            Controls.Add(btnClose);

            string detected = InstallerEngine.DetectRoKGameFolder();
            if (!string.IsNullOrEmpty(detected))
            {
                txtGameDir.Text = detected;
            }
            RefreshGameHint();
            AppendLog("H\u1ec7 th\u1ed1ng s\u1eb5n s\u00e0ng. B\u1ea5m [C\u00c0I \u0110\u1eb6T T\u1ef0 \u0110\u1ed8NG (A - Z)] \u0111\u1ec3 b\u1eaft \u0111\u1ea7u.");
        }

        private static Button CreateFlatButton(string text, int x, int y, int w, int h, bool primary)
        {
            Button b = new Button
            {
                Text = text,
                Location = new Point(x, y),
                Size = new Size(w, h),
                FlatStyle = FlatStyle.Flat,
                BackColor = primary ? Color.FromArgb(37, 99, 235) : Color.FromArgb(24, 31, 46),
                ForeColor = Color.FromArgb(248, 250, 252),
                Font = new Font("Segoe UI", 9f, primary ? FontStyle.Bold : FontStyle.Regular),
                Cursor = Cursors.Hand
            };
            b.FlatAppearance.BorderColor = primary ? Color.FromArgb(59, 130, 246) : Color.FromArgb(51, 65, 85);
            b.FlatAppearance.BorderSize = 1;
            return b;
        }

        private void RefreshGameHint()
        {
            string valid = InstallerEngine.ValidateGameFolder(txtGameDir.Text);
            if (!string.IsNullOrEmpty(valid))
            {
                lblGameHint.ForeColor = Color.FromArgb(74, 222, 128);
                lblGameHint.Text = "\u2714 \u0110\u00e3 nh\u1eadn di\u1ec7n Game h\u1ee3p l\u1ec7: " + valid;
            }
            else if (chkAutoDownloadGame != null && chkAutoDownloadGame.Checked)
            {
                string autoDst = Path.Combine(string.IsNullOrWhiteSpace(txtInstallDir.Text) ? @"C:\Zigp" : txtInstallDir.Text.Trim(), "Rise of Kingdoms Global");
                lblGameHint.ForeColor = Color.FromArgb(56, 189, 248);
                lblGameHint.Text = "\u2714 Ch\u01b0a c\u00f3 Game -> S\u1ebd t\u1ef1 \u0111\u1ed9ng t\u1ea3i & c\u00e0i Rise of Kingdoms PC v\u00e0o: " + autoDst;
            }
            else
            {
                lblGameHint.ForeColor = Color.FromArgb(250, 204, 21);
                lblGameHint.Text = "\u26A0 Ch\u01b0a th\u1ea5y MASS.exe (c\u00f3 th\u1ec3 ch\u1ecdn sau khi m\u1edf \u1ee9ng d\u1ee5ng n\u1ebfu m\u00e1y ch\u01b0a t\u1ea3i Game).";
            }
        }

        private void AppendLog(string msg)
        {
            if (InvokeRequired)
            {
                BeginInvoke(new Action<string>(AppendLog), msg);
                return;
            }
            string ts = DateTime.Now.ToString("HH:mm:ss");
            txtLog.AppendText("[" + ts + "] " + msg + "\r\n");
        }

        private void SetProgress(int pct, string stepMsg)
        {
            if (InvokeRequired)
            {
                BeginInvoke(new Action<int, string>(SetProgress), pct, stepMsg);
                return;
            }
            progressBar.Value = Math.Max(0, Math.Min(100, pct));
            lblStep.Text = stepMsg;
        }

        private void OnInstallClick(object sender, EventArgs e)
        {
            if (installDone)
            {
                if (chkLaunchAfter.Checked)
                {
                    InstallerEngine.LaunchInstalledAppNormalUser(Path.Combine(txtInstallDir.Text.Trim(), "Zigp-0.0.1.exe"));
                }
                Close();
                return;
            }
            if (isInstalling) return;

            string instDir = txtInstallDir.Text.Trim();
            if (string.IsNullOrEmpty(instDir))
            {
                MessageBox.Show(this, "Vui l\u00f2ng nh\u1eadp th\u01b0 m\u1ee5c c\u00e0i \u0111\u1eb7t!", "Th\u00f4ng b\u00e1o", MessageBoxButtons.OK, MessageBoxIcon.Warning);
                return;
            }

            string gameDir = InstallerEngine.ValidateGameFolder(txtGameDir.Text.Trim());
            bool autoDownloadGame = chkAutoDownloadGame.Checked;
            bool makeDesktop = chkDesktopShortcut.Checked;
            bool autoOpen = chkLaunchAfter.Checked;

            isInstalling = true;
            btnInstall.Enabled = false;
            btnClose.Enabled = false;
            btnBrowseInstall.Enabled = false;
            btnBrowseGame.Enabled = false;
            chkAutoDownloadGame.Enabled = false;
            txtInstallDir.ReadOnly = true;
            txtGameDir.ReadOnly = true;

            Thread worker = new Thread(() =>
            {
                try
                {
                    InstallerEngine.RunFullInstall(instDir, gameDir, autoDownloadGame, makeDesktop, SetProgress, AppendLog);
                    installDone = true;
                    isInstalling = false;
                    BeginInvoke(new Action(() =>
                    {
                        lblStep.ForeColor = Color.FromArgb(74, 222, 128);
                        btnClose.Enabled = true;
                        btnInstall.Enabled = true;
                        btnInstall.BackColor = Color.FromArgb(22, 163, 74);
                        btnInstall.Text = autoOpen ? "HO\u00c0N T\u1ea4T & M\u1ede NGAY" : "HO\u00c0N T\u1ea4T";
                        if (autoOpen)
                        {
                            InstallerEngine.LaunchInstalledAppNormalUser(Path.Combine(instDir, "Zigp-0.0.1.exe"));
                            Close();
                        }
                    }));
                }
                catch (Exception ex)
                {
                    isInstalling = false;
                    AppendLog("L\u1ed6I C\u00c0I \u0110\u1eb6T: " + ex.Message);
                    SetProgress(0, "C\u00e0i \u0111\u1eb7t g\u1eb7p s\u1ef1 c\u1ed1. Vui l\u00f2ng xem chi ti\u1ebft b\u00ean d\u01b0\u1edbi.");
                    BeginInvoke(new Action(() =>
                    {
                        lblStep.ForeColor = Color.FromArgb(248, 113, 113);
                        btnInstall.Enabled = true;
                        btnClose.Enabled = true;
                        btnBrowseInstall.Enabled = true;
                        btnBrowseGame.Enabled = true;
                        chkAutoDownloadGame.Enabled = true;
                        txtInstallDir.ReadOnly = false;
                        txtGameDir.ReadOnly = false;
                    }));
                }
            });
            worker.IsBackground = true;
            worker.Start();
        }
    }

    internal static class InstallerEngine
    {
        private static bool IsValidGameRoot(string dir)
        {
            return !string.IsNullOrEmpty(dir)
                && File.Exists(Path.Combine(dir, "MASS.exe"))
                && File.Exists(Path.Combine(dir, "GameAssembly.dll"))
                && File.Exists(Path.Combine(dir, @"MASS_Data\il2cpp_data\Metadata\global-metadata.dat"))
                && File.Exists(Path.Combine(dir, @"MASS_Data\StreamingAssets\ls.dat"));
        }

        public static string ValidateGameFolder(string path)
        {
            if (string.IsNullOrEmpty(path)) return null;
            path = path.Trim().Trim('"').TrimEnd('\\');
            if (!Directory.Exists(path)) return null;
            if (IsValidGameRoot(path)) return path;
            foreach (string subName in new string[] { "Rise of Kingdoms Game", "Rise of Kingdoms", "game" })
            {
                string sub = Path.Combine(path, subName);
                if (IsValidGameRoot(sub)) return sub;
            }
            return null;
        }

        public static string DetectGameVersion(string gameDir)
        {
            try
            {
                if (string.IsNullOrEmpty(gameDir)) return "intl";
                string cfgPath = Path.Combine(gameDir, @"MASS_Data\StreamingAssets\ConfigFile.json");
                if (File.Exists(cfgPath))
                {
                    string raw = File.ReadAllText(cfgPath, Encoding.UTF8);
                    if (Regex.IsMatch(raw, "\"VN\"\\s*:\\s*(?:\"true\"|true)", RegexOptions.IgnoreCase))
                    {
                        return "vn";
                    }
                }
            }
            catch { }
            return "intl";
        }

        private static string EscapeJsonString(string s)
        {
            if (string.IsNullOrEmpty(s)) return "";
            return s.Replace("\\", "\\\\").Replace("\"", "\\\"");
        }

        private static string ExtractJsonStringField(string json, string fieldName)
        {
            if (string.IsNullOrEmpty(json)) return "";
            Match m = Regex.Match(json, "\"" + Regex.Escape(fieldName) + "\"\\s*:\\s*\"((?:\\\\.|[^\"])*)\"");
            if (!m.Success) return "";
            return m.Groups[1].Value.Replace("\\\\", "\\").Replace("\\\"", "\"");
        }

        private static void SaveGamePathsConfig(string configDir, string detectedGameDir, string detectedVersion)
        {
            Directory.CreateDirectory(configDir);
            string jsonPath = Path.Combine(configDir, "game_paths.json");
            string vnDir = "";
            string intlDir = "";
            string defVer = "intl";

            if (File.Exists(jsonPath))
            {
                try
                {
                    string oldJson = File.ReadAllText(jsonPath, Encoding.UTF8);
                    vnDir = ValidateGameFolder(ExtractJsonStringField(oldJson, "VnGameDir")) ?? "";
                    intlDir = ValidateGameFolder(ExtractJsonStringField(oldJson, "IntlGameDir")) ?? "";
                    string oldDef = ExtractJsonStringField(oldJson, "DefaultGameVersion");
                    if (string.Equals(oldDef, "vn", StringComparison.OrdinalIgnoreCase)) defVer = "vn";
                }
                catch { }
            }

            if (string.Equals(detectedVersion, "vn", StringComparison.OrdinalIgnoreCase))
            {
                vnDir = detectedGameDir;
            }
            else
            {
                intlDir = detectedGameDir;
            }

            string newJson = "{\r\n" +
                "  \"VnGameDir\": \"" + EscapeJsonString(vnDir) + "\",\r\n" +
                "  \"IntlGameDir\": \"" + EscapeJsonString(intlDir) + "\",\r\n" +
                "  \"DefaultGameVersion\": \"" + defVer + "\"\r\n" +
                "}\r\n";
            File.WriteAllText(jsonPath, newJson, new UTF8Encoding(false));

            string compatPath = !string.IsNullOrEmpty(intlDir) ? intlDir : vnDir;
            if (!string.IsNullOrEmpty(compatPath))
            {
                File.WriteAllText(Path.Combine(configDir, "game_path.txt"), compatPath, new UTF8Encoding(false));
            }
        }

        public static string DetectRoKGameFolder()
        {
            try
            {
                Process[] procs = Process.GetProcessesByName("MASS");
                foreach (Process p in procs)
                {
                    try
                    {
                        string fn = p.MainModule.FileName;
                        if (!string.IsNullOrEmpty(fn) && fn.IndexOf("\\Accounts\\Acc_", StringComparison.OrdinalIgnoreCase) < 0)
                        {
                            string v = ValidateGameFolder(Path.GetDirectoryName(fn));
                            if (v != null) return v;
                        }
                    }
                    catch { }
                }
            }
            catch { }

            string[] uninstallRoots = new string[]
            {
                @"SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall",
                @"SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall"
            };
            foreach (RegistryKey hive in new RegistryKey[] { Registry.LocalMachine, Registry.CurrentUser })
            {
                foreach (string root in uninstallRoots)
                {
                    try
                    {
                        using (RegistryKey rk = hive.OpenSubKey(root))
                        {
                            if (rk == null) continue;
                            foreach (string subName in rk.GetSubKeyNames())
                            {
                                using (RegistryKey sk = rk.OpenSubKey(subName))
                                {
                                    if (sk == null) continue;
                                    string dn = Convert.ToString(sk.GetValue("DisplayName") ?? "");
                                    if (dn.IndexOf("Rise of Kingdoms", StringComparison.OrdinalIgnoreCase) >= 0)
                                    {
                                        string loc = Convert.ToString(sk.GetValue("InstallLocation") ?? "");
                                        string v1 = ValidateGameFolder(loc);
                                        if (v1 != null) return v1;

                                        string ico = Convert.ToString(sk.GetValue("DisplayIcon") ?? "").Trim('"');
                                        if (!string.IsNullOrEmpty(ico))
                                        {
                                            string v2 = ValidateGameFolder(Path.GetDirectoryName(ico));
                                            if (v2 != null) return v2;
                                        }
                                    }
                                }
                            }
                        }
                    }
                    catch { }
                }
            }

            string[] relPaths = new string[]
            {
                @"Rise of Kingdoms Global",
                @"Rise of Kingdoms VN\Rise of Kingdoms Game",
                @"Rise of Kingdoms VN",
                @"Rise of Kingdoms\Rise of Kingdoms Game",
                @"Rise of Kingdoms",
                @"Games\Rise of Kingdoms Global",
                @"Games\Rise of Kingdoms VN\Rise of Kingdoms Game",
                @"Games\Rise of Kingdoms\Rise of Kingdoms Game",
                @"Games\Rise of Kingdoms",
                @"Program Files\Rise of Kingdoms\Rise of Kingdoms Game",
                @"Program Files\Rise of Kingdoms",
                @"Program Files (x86)\Rise of Kingdoms\Rise of Kingdoms Game",
                @"Program Files (x86)\Rise of Kingdoms"
            };
            try
            {
                foreach (DriveInfo drv in DriveInfo.GetDrives())
                {
                    if (drv.DriveType != DriveType.Fixed || !drv.IsReady) continue;
                    foreach (string rel in relPaths)
                    {
                        string v = ValidateGameFolder(Path.Combine(drv.RootDirectory.FullName, rel));
                        if (v != null) return v;
                    }
                }
            }
            catch { }

            return null;
        }

        private const string SandboxieDownloadUrl = "https://github.com/sandboxie-plus/Sandboxie/releases/download/v1.18.8/Sandboxie-Plus-x64-v1.18.8.exe";
        private const string WinpkFilterDownloadUrl = "https://github.com/wiresock/ndisapi/releases/download/v3.6.2/Windows.Packet.Filter.3.6.2.1.x64.msi";
        private const string RoKDirUrl = "https://rocdirglobal.lilithgame.com/get/urls?key=WIN10_";

        private static void EnsureTls12()
        {
            try
            {
                ServicePointManager.SecurityProtocol = (SecurityProtocolType)3072 | SecurityProtocolType.Tls12;
                ServicePointManager.DefaultConnectionLimit = 16;
            }
            catch { }
        }

        private static bool DownloadFileSimple(string url, string destPath, Action<int, string> onProgress, int pctStart, int pctSpan, string label)
        {
            EnsureTls12();
            string parent = Path.GetDirectoryName(destPath);
            if (!string.IsNullOrEmpty(parent)) Directory.CreateDirectory(parent);
            string tmpPath = destPath + ".part";
            try
            {
                HttpWebRequest req = (HttpWebRequest)WebRequest.Create(url);
                req.UserAgent = "Mozilla/5.0 (Windows NT 10.0; Win64; x64)";
                req.Timeout = 30000;
                req.ReadWriteTimeout = 60000;
                using (HttpWebResponse resp = (HttpWebResponse)req.GetResponse())
                using (Stream rs = resp.GetResponseStream())
                using (FileStream fs = new FileStream(tmpPath, FileMode.Create, FileAccess.Write, FileShare.None))
                {
                    long total = resp.ContentLength;
                    byte[] buf = new byte[65536];
                    long readSum = 0;
                    int n;
                    DateTime lastUi = DateTime.MinValue;
                    while ((n = rs.Read(buf, 0, buf.Length)) > 0)
                    {
                        fs.Write(buf, 0, n);
                        readSum += n;
                        if (onProgress != null && (DateTime.UtcNow - lastUi).TotalMilliseconds >= 250)
                        {
                            lastUi = DateTime.UtcNow;
                            int p = total > 0 ? pctStart + (int)Math.Min(pctSpan, (readSum * pctSpan) / total) : pctStart;
                            string mbStr = (readSum / 1048576.0).ToString("0.0") + (total > 0 ? " / " + (total / 1048576.0).ToString("0.0") + " MB" : " MB");
                            onProgress(p, label + " (" + mbStr + ")...");
                        }
                    }
                }
                if (File.Exists(destPath)) File.Delete(destPath);
                File.Move(tmpPath, destPath);
                return true;
            }
            catch
            {
                try { if (File.Exists(tmpPath)) File.Delete(tmpPath); } catch { }
                return false;
            }
        }

        private static string DownloadStringSimple(string url)
        {
            EnsureTls12();
            HttpWebRequest req = (HttpWebRequest)WebRequest.Create(url);
            req.UserAgent = "Mozilla/5.0 (Windows NT 10.0; Win64; x64)";
            req.Timeout = 20000;
            using (HttpWebResponse resp = (HttpWebResponse)req.GetResponse())
            using (StreamReader sr = new StreamReader(resp.GetResponseStream(), Encoding.UTF8))
            {
                return sr.ReadToEnd();
            }
        }

        private static bool DownloadOfficialRoKGame(string targetGameDir, Action<int, string> onProgress, Action<string> onLog)
        {
            EnsureTls12();
            Directory.CreateDirectory(targetGameDir);
            onProgress(40, "[4/5] \u0110ang k\u1ebft n\u1ed1i CDN ch\u00ednh th\u1ee9c Lilith (Rise of Kingdoms PC)...");
            onLog("\u0110ang l\u1ea5y danh s\u00e1ch file Game t\u1eeb m\u00e1y ch\u1ee7 ch\u00ednh th\u1ee9c Lilith...");

            string dirJson = DownloadStringSimple(RoKDirUrl);
            List<string> cdns = new List<string>();
            Match mDlc = Regex.Match(dirJson, "\"DlcAddr\"\\s*:\\s*\\[(.*?)\\]", RegexOptions.Singleline);
            if (mDlc.Success)
            {
                foreach (Match u in Regex.Matches(mDlc.Groups[1].Value, "\"(https?://[^\"]+)\""))
                {
                    string baseUrl = u.Groups[1].Value;
                    if (!baseUrl.EndsWith("/")) baseUrl += "/";
                    cdns.Add(baseUrl);
                }
            }
            if (cdns.Count == 0)
            {
                throw new InvalidOperationException("Kh\u00f4ng l\u1ea5y \u0111\u01b0\u1ee3c \u0111\u1ecba ch\u1ec9 CDN t\u1ea3i Game t\u1eeb Lilith.");
            }
            // Prefer HTTPS CDN first
            cdns.Sort((a, b) => (b.StartsWith("https://") ? 1 : 0).CompareTo(a.StartsWith("https://") ? 1 : 0));

            string vmJson = null;
            foreach (string cdn in cdns)
            {
                try
                {
                    vmJson = DownloadStringSimple(cdn + "version_map.txt");
                    if (!string.IsNullOrEmpty(vmJson) && vmJson.Contains("MASS.exe")) break;
                }
                catch { }
            }
            if (string.IsNullOrEmpty(vmJson))
            {
                throw new InvalidOperationException("Kh\u00f4ng t\u1ea3i \u0111\u01b0\u1ee3c version_map.txt t\u1eeb CDN Lilith.");
            }
            File.WriteAllText(Path.Combine(targetGameDir, "version_map.txt"), vmJson, new UTF8Encoding(false));

            List<KeyValuePair<string, long>> entries = new List<KeyValuePair<string, long>>();
            long totalBytes = 0;
            foreach (Match fm in Regex.Matches(vmJson, "\"([^\"]+)\"\\s*:\\s*\\{\\s*\"size\"\\s*:\\s*(\\d+)"))
            {
                string rel = fm.Groups[1].Value;
                long sz = 0;
                long.TryParse(fm.Groups[2].Value, out sz);
                entries.Add(new KeyValuePair<string, long>(rel, sz));
                totalBytes += sz;
            }
            int totalFiles = entries.Count;
            if (totalFiles == 0)
            {
                throw new InvalidOperationException("Danh s\u00e1ch file version_map.txt r\u1ed7ng.");
            }

            onLog(string.Format("B\u1eaft \u0111\u1ea7u t\u1ea3i {0} file Game ({1:0.00} GB) b\u1eb1ng 8 lu\u1ed3ng song song (t\u1ef1 b\u1ecf qua file \u0111\u00e3 c\u00f3)...", totalFiles, totalBytes / 1073741824.0));

            long doneBytes = 0;
            int doneFiles = 0;
            int failedFiles = 0;
            object uiLock = new object();
            DateTime lastUi = DateTime.MinValue;
            int lastLogPct = -1;

            Parallel.ForEach(entries, new ParallelOptions { MaxDegreeOfParallelism = 8 }, item =>
            {
                string relUrl = item.Key.Replace('\\', '/');
                string relLocal = relUrl.Replace('/', '\\');
                // Lilith CDN stores these 2 space-containing Unity/Vuplex files with underscores
                if (relUrl.Equals("MASS_Data/Resources/unity_default_resources", StringComparison.OrdinalIgnoreCase))
                {
                    relLocal = @"MASS_Data\Resources\unity default resources";
                }
                else if (relUrl.Equals("MASS_Data/Plugins/x86_64/VuplexWebViewChromium/Vuplex_WebView.vuplex", StringComparison.OrdinalIgnoreCase))
                {
                    relLocal = @"MASS_Data\Plugins\x86_64\VuplexWebViewChromium\Vuplex WebView.vuplex";
                }
                string dstPath = Path.Combine(targetGameDir, relLocal);
                long expectedSz = item.Value;

                try
                {
                    if (File.Exists(dstPath) && new FileInfo(dstPath).Length == expectedSz && expectedSz > 0)
                    {
                        Interlocked.Add(ref doneBytes, expectedSz);
                        Interlocked.Increment(ref doneFiles);
                    }
                    else
                    {
                        string dir = Path.GetDirectoryName(dstPath);
                        if (!string.IsNullOrEmpty(dir)) Directory.CreateDirectory(dir);
                        bool ok = false;
                        for (int attempt = 0; attempt < 3 && !ok; attempt++)
                        {
                            string cdn = cdns[attempt % cdns.Count];
                            string tmp = dstPath + ".part";
                            try
                            {
                                HttpWebRequest req = (HttpWebRequest)WebRequest.Create(cdn + relUrl);
                                req.UserAgent = "Mozilla/5.0";
                                req.Timeout = 25000;
                                req.ReadWriteTimeout = 60000;
                                using (HttpWebResponse resp = (HttpWebResponse)req.GetResponse())
                                using (Stream rs = resp.GetResponseStream())
                                using (FileStream fs = new FileStream(tmp, FileMode.Create, FileAccess.Write, FileShare.None))
                                {
                                    byte[] buf = new byte[65536];
                                    int n;
                                    while ((n = rs.Read(buf, 0, buf.Length)) > 0)
                                    {
                                        fs.Write(buf, 0, n);
                                        Interlocked.Add(ref doneBytes, n);
                                    }
                                }
                                if (File.Exists(dstPath)) File.Delete(dstPath);
                                File.Move(tmp, dstPath);
                                ok = true;
                            }
                            catch
                            {
                                try { if (File.Exists(tmp)) File.Delete(tmp); } catch { }
                                Thread.Sleep(400 * (attempt + 1));
                            }
                        }
                        if (ok) Interlocked.Increment(ref doneFiles);
                        else Interlocked.Increment(ref failedFiles);
                    }
                }
                catch
                {
                    Interlocked.Increment(ref failedFiles);
                }

                lock (uiLock)
                {
                    if ((DateTime.UtcNow - lastUi).TotalMilliseconds >= 350 || doneFiles == totalFiles)
                    {
                        lastUi = DateTime.UtcNow;
                        double ratio = totalBytes > 0 ? Math.Min(1.0, (double)Interlocked.Read(ref doneBytes) / totalBytes) : ((double)doneFiles / totalFiles);
                        int barPct = 40 + (int)(ratio * 50.0);
                        int showPct = (int)(ratio * 100.0);
                        string msg = string.Format("[4/5] \u0110ang t\u1ea3i Game RoK PC: {0}/{1} file ({2:0.00}/{3:0.00} GB - {4}%)",
                            doneFiles, totalFiles, Interlocked.Read(ref doneBytes) / 1073741824.0, totalBytes / 1073741824.0, showPct);
                        onProgress(barPct, msg);
                        if (showPct >= lastLogPct + 10)
                        {
                            lastLogPct = showPct;
                            onLog(msg);
                        }
                    }
                }
            });

            if (failedFiles > 0)
            {
                onLog("L\u01b0u \u00fd: C\u00f3 " + failedFiles + " file t\u1ea3i ch\u01b0a xong. B\u1ea1n c\u00f3 th\u1ec3 ch\u1ea1y l\u1ea1i Setup \u0111\u1ec3 t\u1ea3i b\u00f9 (t\u1ef1 gi\u1eef file \u0111\u00e3 t\u1ea3i).");
            }
            bool massOk = File.Exists(Path.Combine(targetGameDir, "MASS.exe"));
            if (massOk)
            {
                onLog("\u0110\u00e3 t\u1ea3i & c\u00e0i \u0111\u1eb7t ho\u00e0n t\u1ea5t b\u1ea3n Game Rise of Kingdoms PC t\u1ea1i: " + targetGameDir);
            }
            return massOk;
        }

        public static void RunFullInstall(
            string installDir,
            string gameDir,
            bool autoDownloadGame,
            bool createDesktopShortcut,
            Action<int, string> onProgress,
            Action<string> onLog)
        {
            onProgress(5, "[1/5] \u0110ang chu\u1ea9n b\u1ecb th\u01b0 m\u1ee5c & gi\u1ea3i n\u00e9n b\u1ed9 ph\u1ea7n m\u1ec1m...");
            StopRunningProcessByName("Zigp-0.0.1");
            StopRunningProcessByName("RoKMultiManager");
            StopRunningProcessByName("ProxiFyre");
            StopRunningProcessByName("RoKSocksBridgeDaemon");
            Thread.Sleep(350);

            Directory.CreateDirectory(installDir);
            Directory.CreateDirectory(Path.Combine(installDir, "config"));
            Directory.CreateDirectory(Path.Combine(installDir, "logs"));
            Directory.CreateDirectory(Path.Combine(installDir, "Accounts"));

            using (Stream resStream = Assembly.GetExecutingAssembly().GetManifestResourceStream("RoKSetup.Payload.zip"))
            {
                if (resStream == null)
                {
                    throw new InvalidOperationException("Kh\u00f4ng t\u00ecm th\u1ea5y g\u00f3i d\u1eef li\u1ec7u nh\u00fang trong file Setup!");
                }
                using (ZipArchive zip = new ZipArchive(resStream, ZipArchiveMode.Read))
                {
                    int total = Math.Max(1, zip.Entries.Count);
                    int idx = 0;
                    foreach (ZipArchiveEntry entry in zip.Entries)
                    {
                        idx++;
                        string relPath = entry.FullName.Replace('/', '\\');
                        string fullDest = Path.Combine(installDir, relPath);
                        if (string.IsNullOrEmpty(entry.Name))
                        {
                            Directory.CreateDirectory(fullDest);
                            continue;
                        }
                        string parentDir = Path.GetDirectoryName(fullDest);
                        if (!string.IsNullOrEmpty(parentDir)) Directory.CreateDirectory(parentDir);
                        try
                        {
                            entry.ExtractToFile(fullDest, true);
                        }
                        catch (IOException)
                        {
                            // Fallback if a background binary is still releasing its handle
                            string oldBak = fullDest + ".old";
                            try { if (File.Exists(oldBak)) File.Delete(oldBak); } catch { }
                            try { if (File.Exists(fullDest)) File.Move(fullDest, oldBak); } catch { }
                            entry.ExtractToFile(fullDest, true);
                        }
                        if (idx % 10 == 0 || idx == total)
                        {
                            int pct = 5 + (int)((idx * 15.0) / total);
                            onProgress(pct, "[1/5] \u0110ang gi\u1ea3i n\u00e9n b\u1ed9 \u1ee9ng d\u1ee5ng (" + idx + "/" + total + ")...");
                        }
                    }
                }
            }
            onLog("\u0110\u00e3 gi\u1ea3i n\u00e9n \u0111\u1ea7y \u0111\u1ee7 \u1ee9ng d\u1ee5ng & c\u00f4ng c\u1ee5 v\u00e0o: " + installDir);

            onProgress(22, "[2/5] \u0110ang ki\u1ec3m tra & c\u00e0i \u0111\u1eb7t Sandboxie-Plus 1.18.8...");
            string sbieStart = FindSandboxieStart();
            bool needSbieInstall = (sbieStart == null);
            if (sbieStart != null)
            {
                try
                {
                    FileVersionInfo fv = FileVersionInfo.GetVersionInfo(sbieStart);
                    // Require Sandboxie 5.73+ (Sandboxie-Plus 1.18.8+) to avoid SBIE2224 crashes with MASS.exe / NEP2.dll
                    if (fv.FileMajorPart < 5 || (fv.FileMajorPart == 5 && fv.FileMinorPart < 73))
                    {
                        needSbieInstall = true;
                        onLog("Ph\u00e1t hi\u1ec7n Sandboxie-Plus b\u1ea3n c\u0169 (" + fv.FileVersion + ") d\u1ec5 g\u00e2y l\u1ed7i SBIE2224 -> \u0110ang t\u1ef1 \u0111\u1ed9ng n\u00e2ng c\u1ea5p l\u00ean v1.18.8 (5.73.8)...");
                    }
                    else
                    {
                        onLog("Sandboxie-Plus \u0111\u00e3 s\u1eb5n s\u00e0ng (" + fv.FileVersion + "): " + sbieStart);
                    }
                }
                catch
                {
                    onLog("Sandboxie-Plus \u0111\u00e3 c\u00f3 s\u1eb5n tr\u00ean m\u00e1y: " + sbieStart);
                }
            }
            if (needSbieInstall)
            {
                string sbieSetup = Path.Combine(installDir, @"tools\installers\CaiDat_Sandboxie.exe");
                try { if (File.Exists(sbieSetup)) File.Delete(sbieSetup); } catch { }
                onLog("\u0110ang t\u1ea3i b\u1ed9 c\u00e0i Sandboxie-Plus v1.18.8 x64 ch\u00ednh th\u1ee9c...");
                DownloadFileSimple(SandboxieDownloadUrl, sbieSetup, onProgress, 22, 8, "[2/5] \u0110ang t\u1ea3i Sandboxie-Plus v1.18.8");
                if (File.Exists(sbieSetup))
                {
                    onLog("\u0110ang c\u00e0i \u0111\u1eb7t ng\u1ea7m Sandboxie-Plus v1.18.8 (vui l\u00f2ng \u0111\u1ee3i 5-15 gi\u00e2y)...");
                    RunProcessWait(sbieSetup, "/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /SP-");
                    TryStartService("SbieSvc");
                    sbieStart = FindSandboxieStart();
                    if (sbieStart != null)
                    {
                        onLog("\u0110\u00e3 c\u00e0i \u0111\u1eb7t th\u00e0nh c\u00f4ng Sandboxie-Plus v1.18.8: " + sbieStart);
                    }
                    else
                    {
                        onLog("L\u01b0u \u00fd: Ch\u01b0a x\u00e1c nh\u1eadn \u0111\u01b0\u1ee3c Start.exe, \u1ee9ng d\u1ee5ng s\u1ebd t\u1ef1 ki\u1ec3m tra l\u1ea1i khi m\u1edf Box.");
                    }
                }
                else
                {
                    onLog("C\u1ea3nh b\u00e1o: Kh\u00f4ng t\u1ea3i \u0111\u01b0\u1ee3c Sandboxie-Plus v1.18.8 (ki\u1ec3m tra m\u1ea1ng Internet).");
                }
            }

            onProgress(32, "[3/5] \u0110ang ki\u1ec3m tra & c\u00e0i \u0111\u1eb7t Driver Proxy (WinpkFilter NDIS)...");
            if (IsServiceInstalled("ndisrd"))
            {
                TryStartService("ndisrd");
                onLog("Driver Proxy (ndisrd) \u0111\u00e3 s\u1eb5n s\u00e0ng tr\u00ean h\u1ec7 th\u1ed1ng.");
            }
            else
            {
                string ndisMsi = Path.Combine(installDir, @"tools\installers\Windows.Packet.Filter.3.6.2.1.x64.msi");
                if (!File.Exists(ndisMsi))
                {
                    onLog("\u0110ang t\u1ea3i Driver Windows Packet Filter (WinpkFilter NDIS)...");
                    DownloadFileSimple(WinpkFilterDownloadUrl, ndisMsi, onProgress, 32, 6, "[3/5] \u0110ang t\u1ea3i WinpkFilter NDIS");
                }
                if (File.Exists(ndisMsi))
                {
                    onLog("\u0110ang c\u00e0i \u0111\u1eb7t ng\u1ea7m Driver Windows Packet Filter (ndisrd)...");
                    RunProcessWait("msiexec.exe", "/i \"" + ndisMsi + "\" /qn /norestart");
                    TryStartService("ndisrd");
                    onLog("\u0110\u00e3 c\u00e0i \u0111\u1eb7t & k\u00edch ho\u1ea1t Driver Proxy theo t\u1eebng Box.");
                }
                else
                {
                    onLog("C\u1ea3nh b\u00e1o: Kh\u00f4ng t\u1ea3i \u0111\u01b0\u1ee3c Driver WinpkFilter NDIS.");
                }
            }
            try
            {
                string pfExePath = Path.Combine(installDir, @"tools\proxifyre\ProxiFyre.exe");
                if (File.Exists(pfExePath))
                {
                    RunProcessWait("netsh.exe", "advfirewall firewall delete rule name=all program=\"" + pfExePath + "\"");
                    RunProcessWait("netsh.exe", "advfirewall firewall add rule name=\"Zigp ProxiFyre Engine (TCP-In)\" dir=in action=allow program=\"" + pfExePath + "\" protocol=TCP profile=any enable=yes");
                    RunProcessWait("netsh.exe", "advfirewall firewall add rule name=\"Zigp ProxiFyre Engine (UDP-In)\" dir=in action=allow program=\"" + pfExePath + "\" protocol=UDP profile=any enable=yes");
                    RunProcessWait("netsh.exe", "advfirewall firewall add rule name=\"Zigp ProxiFyre Engine (Out)\" dir=out action=allow program=\"" + pfExePath + "\" protocol=any profile=any enable=yes");
                }
            }
            catch { }

            onProgress(40, "[4/5] \u0110ang ki\u1ec3m tra / t\u1ea3i b\u1ea3n Game Rise of Kingdoms PC...");
            if (string.IsNullOrEmpty(ValidateGameFolder(gameDir)) && autoDownloadGame)
            {
                string autoGameDir = Path.Combine(installDir, "Rise of Kingdoms Global");
                if (DownloadOfficialRoKGame(autoGameDir, onProgress, onLog))
                {
                    gameDir = autoGameDir;
                }
            }

            onProgress(91, "[4/5] \u0110ang li\u00ean k\u1ebft Game Rise of Kingdoms & t\u00edch h\u1ee3p Engine Auto...");
            string validGameDir = ValidateGameFolder(gameDir);
            if (!string.IsNullOrEmpty(validGameDir))
            {
                string detectedVer = DetectGameVersion(validGameDir);
                SaveGamePathsConfig(Path.Combine(installDir, "config"), validGameDir, detectedVer);
                string verLabel = string.Equals(detectedVer, "vn", StringComparison.OrdinalIgnoreCase) ? "Vi\u1ec7t Nam" : "Qu\u1ed1c t\u1ebf";
                onLog("\u0110\u00e3 k\u1ebft n\u1ed1i th\u01b0 m\u1ee5c Game [" + verLabel + "]: " + validGameDir);

                string bundleZip = Path.Combine(installDir, @"tools\patch_bundle\ls_patch_bundle.zip");
                string lsDat = Path.Combine(validGameDir, @"MASS_Data\StreamingAssets\ls.dat");
                if (File.Exists(bundleZip) && File.Exists(lsDat))
                {
                    bool patchedNow = ApplyLsPatchBundle(lsDat, bundleZip, detectedVer);
                    if (patchedNow)
                    {
                        onLog("\u0110\u00e3 t\u00edch h\u1ee3p 25 module Engine Auto Ng\u1ea7m v\u00e0o ls.dat th\u00e0nh c\u00f4ng!");
                    }
                    else if (File.Exists(lsDat + ".new"))
                    {
                        onLog("\u0110\u00e3 x\u1ebfp h\u00e0ng ls.dat.new (s\u1ebd t\u1ef1 \u0111\u1ed9ng \u00e1p d\u1ee5ng ngay khi \u0111\u00f3ng MASS.exe).");
                    }
                    else
                    {
                        onLog("[C\u1ea3nh b\u00e1o] B\u1ecf qua v\u00e1 ls.dat do sai phi\u00ean b\u1ea3n ho\u1eb7c MD5 ngu\u1ed3n kh\u00f4ng kh\u1edbp (" + detectedVer + ").");
                    }
                }
            }
            else
            {
                onLog("Ch\u01b0a ch\u1ecdn th\u01b0 m\u1ee5c MASS.exe -> Ph\u1ea7n m\u1ec1m s\u1ebd t\u1ef1 h\u1ecfi khi b\u1ea1n m\u1edf l\u1ea7n \u0111\u1ea7u.");
            }

            onProgress(95, "[5/5] \u0110ang t\u1ea1o bi\u1ec3u t\u01b0\u1ee3ng kh\u1edfi \u0111\u1ed9ng...");
            string installedExe = Path.Combine(installDir, "Zigp-0.0.1.exe");
            string startMenuDir = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.CommonPrograms), "Tr\u1ee3 L\u00fd Zigp");
            try
            {
                Directory.CreateDirectory(startMenuDir);
                CreateShortcut(Path.Combine(startMenuDir, "Tr\u1ee3 L\u00fd Zigp beta-0.0.1.lnk"), installedExe, installDir);
            }
            catch { }

            if (createDesktopShortcut)
            {
                try
                {
                    string deskDir = Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory);
                    CreateShortcut(Path.Combine(deskDir, "Tr\u1ee3 L\u00fd Zigp beta-0.0.1.lnk"), installedExe, installDir);
                    onLog("\u0110\u00e3 t\u1ea1o bi\u1ec3u t\u01b0\u1ee3ng [Tr\u1ee3 L\u00fd Zigp beta-0.0.1] ngo\u00e0i M\u00e0n h\u00ecnh ch\u00ednh (Desktop).");
                }
                catch { }
            }

            onProgress(100, "C\u00e0i \u0111\u1eb7t ho\u00e0n t\u1ea5t 100%! S\u1eb5n s\u00e0ng s\u1eed d\u1ee5ng.");
            onLog("HO\u00c0N T\u1ea4T C\u00c0I \u0110\u1eb6T T\u1eea A \u0110\u1ebeN Z!");
        }

        private static string ComputeFileMd5Hex(string path)
        {
            if (string.IsNullOrEmpty(path) || !File.Exists(path)) return "";
            try
            {
                using (MD5 md5 = MD5.Create())
                using (FileStream fs = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
                {
                    byte[] h = md5.ComputeHash(fs);
                    StringBuilder sb = new StringBuilder(32);
                    for (int i = 0; i < h.Length; i++) sb.Append(h[i].ToString("x2"));
                    return sb.ToString();
                }
            }
            catch { return ""; }
        }

        private static string ExtractJsonObjectBlock(string json, string key)
        {
            if (string.IsNullOrEmpty(json) || string.IsNullOrEmpty(key)) return "";
            Match m = Regex.Match(json, "\"" + Regex.Escape(key) + "\"\\s*:\\s*\\{");
            if (!m.Success) return "";
            int start = m.Index + m.Length - 1;
            int depth = 0;
            bool inStr = false;
            bool esc = false;
            for (int i = start; i < json.Length; i++)
            {
                char ch = json[i];
                if (esc) { esc = false; continue; }
                if (ch == '\\' && inStr) { esc = true; continue; }
                if (ch == '"') { inStr = !inStr; continue; }
                if (!inStr)
                {
                    if (ch == '{') depth++;
                    else if (ch == '}')
                    {
                        depth--;
                        if (depth == 0) return json.Substring(start, i - start + 1);
                    }
                }
            }
            return "";
        }

        private static bool ApplyLsPatchBundle(string lsDatPath, string bundleZipPath, string detectedVersion = "intl")
        {
            string edKey = string.Equals(detectedVersion, "vn", StringComparison.OrdinalIgnoreCase) ? "vn" : "global";
            string prefix = "";
            HashSet<string> allowedSourceMd5s = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            Dictionary<string, byte[]> patchEntries = new Dictionary<string, byte[]>(StringComparer.Ordinal);

            using (ZipArchive zb = ZipFile.OpenRead(bundleZipPath))
            {
                ZipArchiveEntry manifestEnt = zb.GetEntry("_manifest.json");
                if (manifestEnt != null)
                {
                    string manifestJson = "";
                    using (Stream ms = manifestEnt.Open())
                    using (StreamReader sr = new StreamReader(ms, Encoding.UTF8))
                    {
                        manifestJson = sr.ReadToEnd();
                    }
                    string editionsBlock = ExtractJsonObjectBlock(manifestJson, "editions");
                    string edBlock = ExtractJsonObjectBlock(string.IsNullOrEmpty(editionsBlock) ? manifestJson : editionsBlock, edKey);
                    if (!string.IsNullOrEmpty(edBlock))
                    {
                        string pfxRaw = ExtractJsonStringField(edBlock, "prefix");
                        if (!string.IsNullOrEmpty(pfxRaw))
                        {
                            prefix = pfxRaw.EndsWith("/") ? pfxRaw : (pfxRaw + "/");
                        }
                        Match mMd5Arr = Regex.Match(edBlock, "\"source_md5s\"\\s*:\\s*\\[(.*?)\\]", RegexOptions.Singleline);
                        if (mMd5Arr.Success)
                        {
                            foreach (Match hm in Regex.Matches(mMd5Arr.Groups[1].Value, "\"([0-9a-fA-F]{32})\""))
                            {
                                allowedSourceMd5s.Add(hm.Groups[1].Value.ToLowerInvariant());
                            }
                        }
                    }
                    if (string.IsNullOrEmpty(prefix)) prefix = edKey + "/";
                    foreach (ZipArchiveEntry e in zb.Entries)
                    {
                        if (string.IsNullOrEmpty(e.Name)) continue;
                        if (!e.FullName.StartsWith(prefix, StringComparison.OrdinalIgnoreCase)) continue;
                        string rel = e.FullName.Substring(prefix.Length);
                        if (string.IsNullOrEmpty(rel) || rel.StartsWith("_")) continue;
                        using (MemoryStream ms = new MemoryStream())
                        using (Stream s = e.Open())
                        {
                            s.CopyTo(ms);
                            patchEntries[rel] = ms.ToArray();
                        }
                    }
                }
                else
                {
                    bool hasPrefixed = false;
                    foreach (ZipArchiveEntry e in zb.Entries)
                    {
                        if (e.FullName.StartsWith("global/", StringComparison.OrdinalIgnoreCase) ||
                            e.FullName.StartsWith("vn/", StringComparison.OrdinalIgnoreCase))
                        {
                            hasPrefixed = true;
                            break;
                        }
                    }
                    string edPfx = edKey + "/";
                    foreach (ZipArchiveEntry e in zb.Entries)
                    {
                        if (string.IsNullOrEmpty(e.Name)) continue;
                        if (e.FullName == "_source_ls_md5.txt" || e.FullName == "_source_ls_md5s.txt")
                        {
                            using (Stream s = e.Open())
                            using (StreamReader sr = new StreamReader(s, Encoding.ASCII))
                            {
                                string rawM = sr.ReadToEnd();
                                foreach (Match hm in Regex.Matches(rawM, "[0-9a-fA-F]{32}"))
                                {
                                    allowedSourceMd5s.Add(hm.Value.ToLowerInvariant());
                                }
                            }
                            continue;
                        }
                        string rel = e.FullName;
                        if (hasPrefixed)
                        {
                            if (!e.FullName.StartsWith(edPfx, StringComparison.OrdinalIgnoreCase)) continue;
                            rel = e.FullName.Substring(edPfx.Length);
                        }
                        if (string.IsNullOrEmpty(rel) || rel.StartsWith("_")) continue;
                        using (MemoryStream ms = new MemoryStream())
                        using (Stream s = e.Open())
                        {
                            s.CopyTo(ms);
                            patchEntries[rel] = ms.ToArray();
                        }
                    }
                }
            }

            if (patchEntries.Count == 0) return true;

            if (edKey == "vn" && allowedSourceMd5s.Contains("11fda52ca31de20c5c44392bd33aee7f"))
            {
                allowedSourceMd5s.Add("5405e5f833f0a5b5bb3171b9f7b6a4ab");
            }
            if (edKey == "vn" && allowedSourceMd5s.Count == 0)
            {
                allowedSourceMd5s.Add("11fda52ca31de20c5c44392bd33aee7f");
                allowedSourceMd5s.Add("5405e5f833f0a5b5bb3171b9f7b6a4ab");
            }
            else if (edKey == "global" && allowedSourceMd5s.Count == 0)
            {
                allowedSourceMd5s.Add("03ac32c4505f10e215630f4949fa7662");
            }

            string bakPath = lsDatPath + ".bak";
            string lsMd5 = ComputeFileMd5Hex(lsDatPath);
            bool lsIsCleanMatch = (allowedSourceMd5s.Count == 0 || allowedSourceMd5s.Contains(lsMd5));
            if (!File.Exists(bakPath))
            {
                if (lsIsCleanMatch)
                {
                    File.Copy(lsDatPath, bakPath, false);
                }
            }

            string bakMd5 = File.Exists(bakPath) ? ComputeFileMd5Hex(bakPath) : "";
            bool bakMatches = File.Exists(bakPath) && (allowedSourceMd5s.Count == 0 || allowedSourceMd5s.Contains(bakMd5));
            if (!bakMatches && allowedSourceMd5s.Count > 0 && lsIsCleanMatch)
            {
                File.Copy(lsDatPath, bakPath, true);
                bakMatches = true;
            }
            if (allowedSourceMd5s.Count > 0 && !bakMatches)
            {
                // Clean backup/source MD5 does not match known edition source; refuse without creating poisoned .bak
                return false;
            }

            string sourceZipPath = File.Exists(bakPath) ? bakPath : lsDatPath;
            string tmpPath = lsDatPath + ".setup_tmp";
            if (File.Exists(tmpPath)) File.Delete(tmpPath);

            using (ZipArchive zIn = ZipFile.OpenRead(sourceZipPath))
            using (FileStream fsOut = new FileStream(tmpPath, FileMode.Create, FileAccess.Write))
            using (ZipArchive zOut = new ZipArchive(fsOut, ZipArchiveMode.Create, false))
            {
                byte[] copyBuf = new byte[65536];
                foreach (ZipArchiveEntry inEnt in zIn.Entries)
                {
                    ZipArchiveEntry outEnt = zOut.CreateEntry(inEnt.FullName, CompressionLevel.Fastest);
                    using (Stream outS = outEnt.Open())
                    {
                        byte[] customBytes;
                        if (patchEntries.TryGetValue(inEnt.FullName, out customBytes))
                        {
                            outS.Write(customBytes, 0, customBytes.Length);
                        }
                        else
                        {
                            using (Stream inS = inEnt.Open())
                            {
                                int read;
                                while ((read = inS.Read(copyBuf, 0, copyBuf.Length)) > 0)
                                {
                                    outS.Write(copyBuf, 0, read);
                                }
                            }
                        }
                    }
                }
            }

            try
            {
                File.Copy(tmpPath, lsDatPath, true);
                File.Delete(tmpPath);
                return true;
            }
            catch
            {
                string newPath = lsDatPath + ".new";
                File.Copy(tmpPath, newPath, true);
                File.Delete(tmpPath);
                return false;
            }
        }

        private static string FindSandboxieStart()
        {
            string[] candidates = new string[]
            {
                @"C:\Program Files\Sandboxie-Plus\Start.exe",
                @"C:\Program Files\Sandboxie\Start.exe",
                @"C:\Program Files (x86)\Sandboxie-Plus\Start.exe",
                @"C:\Program Files (x86)\Sandboxie\Start.exe"
            };
            foreach (string c in candidates)
            {
                if (File.Exists(c)) return c;
            }
            return null;
        }

        private static bool IsServiceInstalled(string serviceName)
        {
            try
            {
                foreach (ServiceController sc in ServiceController.GetServices())
                {
                    if (string.Equals(sc.ServiceName, serviceName, StringComparison.OrdinalIgnoreCase))
                        return true;
                }
                foreach (ServiceController sc in ServiceController.GetDevices())
                {
                    if (string.Equals(sc.ServiceName, serviceName, StringComparison.OrdinalIgnoreCase))
                        return true;
                }
            }
            catch { }
            return false;
        }

        private static void TryStartService(string serviceName)
        {
            try
            {
                RunProcessWait("sc.exe", "start " + serviceName);
            }
            catch { }
        }

        private static void StopRunningProcessByName(string procName)
        {
            try
            {
                int myPid = Process.GetCurrentProcess().Id;
                foreach (Process p in Process.GetProcessesByName(procName))
                {
                    if (p.Id == myPid) continue;
                    try { p.Kill(); p.WaitForExit(3000); } catch { }
                }
            }
            catch { }
        }

        private static void RunProcessWait(string fileName, string args)
        {
            ProcessStartInfo psi = new ProcessStartInfo
            {
                FileName = fileName,
                Arguments = args,
                UseShellExecute = false,
                CreateNoWindow = true,
                WindowStyle = ProcessWindowStyle.Hidden
            };
            using (Process p = Process.Start(psi))
            {
                if (p != null) p.WaitForExit(120000);
            }
        }

        private static void CreateShortcut(string lnkPath, string targetExe, string workDir)
        {
            Type shellType = Type.GetTypeFromProgID("WScript.Shell");
            if (shellType == null) return;
            object shell = Activator.CreateInstance(shellType);
            object sc = shellType.InvokeMember("CreateShortcut", BindingFlags.InvokeMethod, null, shell, new object[] { lnkPath });
            Type scType = sc.GetType();
            scType.InvokeMember("TargetPath", BindingFlags.SetProperty, null, sc, new object[] { targetExe });
            scType.InvokeMember("WorkingDirectory", BindingFlags.SetProperty, null, sc, new object[] { workDir });
            scType.InvokeMember("IconLocation", BindingFlags.SetProperty, null, sc, new object[] { targetExe + ",0" });
            scType.InvokeMember("Description", BindingFlags.SetProperty, null, sc, new object[] { "Tr\u1ee3 L\u00fd Zigp beta-0.0.1" });
            scType.InvokeMember("Save", BindingFlags.InvokeMethod, null, sc, null);
        }

        public static void LaunchInstalledAppNormalUser(string exePath)
        {
            if (!File.Exists(exePath)) return;
            try
            {
                Process.Start(new ProcessStartInfo
                {
                    FileName = "explorer.exe",
                    Arguments = "\"" + exePath + "\"",
                    UseShellExecute = true
                });
            }
            catch
            {
                try { Process.Start(exePath); } catch { }
            }
        }
    }

    internal static class Program
    {
        [STAThread]
        private static int Main(string[] args)
        {
            NativeDark.SetProcessDPIAware();
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);

            bool silent = false;
            string customDir = @"C:\Zigp";
            if (args != null)
            {
                for (int i = 0; i < args.Length; i++)
                {
                    string a = args[i] ?? "";
                    if (a.Equals("/silent", StringComparison.OrdinalIgnoreCase) || a.Equals("/S", StringComparison.OrdinalIgnoreCase))
                    {
                        silent = true;
                    }
                    else if (a.StartsWith("/dir=", StringComparison.OrdinalIgnoreCase))
                    {
                        customDir = a.Substring(5).Trim('"');
                    }
                }
            }

            if (silent)
            {
                try
                {
                    string gDir = InstallerEngine.DetectRoKGameFolder();
                    InstallerEngine.RunFullInstall(customDir, gDir, true, true, (p, m) => { }, m => { });
                    return 0;
                }
                catch
                {
                    return 1;
                }
            }

            Application.Run(new SetupForm());
            return 0;
        }
    }
}
