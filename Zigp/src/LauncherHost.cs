using System;
using System.IO;
using System.Diagnostics;
using System.Reflection;
using System.Threading;
using System.Windows.Forms;

[assembly: AssemblyTitle("Tr\u1ee3 L\u00fd Zigp beta-0.0.1")]
[assembly: AssemblyDescription("Tr\u1ee3 L\u00fd Zigp beta-0.0.1 - Multi-Instance & Automation Suite")]
[assembly: AssemblyCompany("Zigp")]
[assembly: AssemblyProduct("Tr\u1ee3 L\u00fd Zigp beta-0.0.1")]
[assembly: AssemblyVersion("0.0.1.0")]
[assembly: AssemblyFileVersion("0.0.1.0")]
[assembly: AssemblyInformationalVersion("beta-0.0.1")]

namespace ZigpAssistant
{
    internal static class Program
    {
        [STAThread]
        private static int Main(string[] args)
        {
            bool createdHostMutex = false;
            using (Mutex hostMutex = new Mutex(true, "Local\\Zigp_Host_SingleInstance", out createdHostMutex))
            {
                if (!createdHostMutex)
                {
                    MessageBox.Show(
                        "Tr\u1ee3 L\u00fd Zigp beta-0.0.1 \u0111ang ch\u1ea1y s\u1eb5n tr\u00ean m\u00e1y!\nVui l\u00f2ng s\u1eed d\u1ee5ng c\u1eeda s\u1ed5 qu\u1ea3n l\u00fd \u0111ang m\u1edf.",
                        "Tr\u1ee3 L\u00fd Zigp beta-0.0.1",
                        MessageBoxButtons.OK,
                        MessageBoxIcon.Information
                    );
                    return 0;
                }

                try
                {
                    string exeDir = AppDomain.CurrentDomain.BaseDirectory.TrimEnd('\\', '/');
                    foreach (string oldFn in new string[] { "Zigp-0.0.1.exe.old", "RoKMultiManager.exe.old" })
                    {
                        string staleOldExe = Path.Combine(exeDir, oldFn);
                        if (File.Exists(staleOldExe))
                        {
                            try { File.Delete(staleOldExe); } catch { }
                        }
                    }

                    string mainScript = Path.Combine(exeDir, "src", "Main.ps1");

                    if (!File.Exists(mainScript))
                    {
                        DirectoryInfo parent = Directory.GetParent(exeDir);
                        if (parent != null)
                        {
                            string parentScript = Path.Combine(parent.FullName, "src", "Main.ps1");
                            if (File.Exists(parentScript))
                            {
                                mainScript = parentScript;
                                exeDir = parent.FullName;
                            }
                        }
                    }

                    if (!File.Exists(mainScript))
                    {
                        MessageBox.Show(
                            "Kh\u00f4ng t\u00ecm th\u1ea5y src\\Main.ps1 t\u1ea1i:\n" + mainScript,
                            "Tr\u1ee3 L\u00fd Zigp beta-0.0.1 - L\u1ed7i kh\u1edfi \u0111\u1ed9ng",
                            MessageBoxButtons.OK,
                            MessageBoxIcon.Error
                        );
                        return 1;
                    }

                    ProcessStartInfo psi = new ProcessStartInfo();
                    psi.FileName = "powershell.exe";
                    psi.Arguments = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -Sta -File \"" + mainScript + "\"";
                    psi.WorkingDirectory = exeDir;
                    psi.UseShellExecute = false;
                    psi.CreateNoWindow = true;

                    Process proc = Process.Start(psi);
                    if (proc != null)
                    {
                        proc.WaitForExit();
                        if (proc.ExitCode == 99)
                        {
                            return 0;
                        }
                    }
                    CleanupAutoFogFlags(exeDir);
                    return 0;
                }
                catch (Exception ex)
                {
                    MessageBox.Show(
                        "Kh\u00f4ng th\u1ec3 kh\u1edfi \u0111\u1ed9ng \u1ee9ng d\u1ee5ng:\n" + ex.Message,
                        "Tr\u1ee3 L\u00fd Zigp beta-0.0.1 - L\u1ed7i",
                        MessageBoxButtons.OK,
                        MessageBoxIcon.Error
                    );
                    return 1;
                }
            }
        }

        private static void CleanupAutoFogFlags(string exeDir)
        {
            try
            {
                string accountsDir = Path.Combine(exeDir, "Accounts");
                if (Directory.Exists(accountsDir))
                {
                    foreach (string acc in Directory.GetDirectories(accountsDir))
                    {
                        foreach (string fn in new string[] {
                            "autofog.on",
                            "autocave.on", "autocave_cfg.txt", "autocave_r1.on", "autocave_r2.on", "autocave_r3.on",
                            "autofarm.on", "autofarm_territory.on", "autofarm_alliance.on", "autofarm_cfg.txt",
                            "autofarm_r1.on", "autofarm_r2.on", "autofarm_r3.on", "autofarm_r4.on",
                            "autoharvest.on",
                            "autoharvest_r1.on", "autoharvest_r2.on", "autoharvest_r3.on", "autoharvest_r4.on",
                            "autotrain.on", "autotrain_t1.on", "autotrain_heal.on",
                            "autotrain_b1.on", "autotrain_b2.on", "autotrain_b3.on", "autotrain_b4.on",
                            "autobuild.on", "autobuild_pre.on", "autobuild_new.on", "autobuild_help.on", "autospeedup.on",
                            "autoresearch.on",
                            "autocommander.on",
                            "autorift.on", "autorift_push.on",
                            "autogift.on", "autogift_cfg.marker",
                            "autogift_c1.on", "autogift_c2.on", "autogift_c3.on", "autogift_c4.on",
                            "autoalliance.on",
                            "autoclan.on",
                            "autobarb.on",
                            "autoevent.on",
                            "autouse.on",
                            "autorotate.on",
                            "automarket.on", "automarket_cfg.txt",
                            "autoorder.on", "autoorder_cfg.txt"
                        })
                        {
                            string flagFile = Path.Combine(acc, "save", fn);
                            if (File.Exists(flagFile))
                            {
                                try { File.Delete(flagFile); } catch { }
                            }
                        }
                    }
                }
                string cfgDir = Path.Combine(exeDir, "config");
                if (Directory.Exists(cfgDir))
                {
                    foreach (string tmpDat in Directory.GetFiles(cfgDir, "ls_patched_tmp*.dat"))
                    {
                        try { File.Delete(tmpDat); } catch { }
                    }
                }
            }
            catch { }
        }
    }
}
