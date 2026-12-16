# ==============================================================================
# CORE 02: WIN32 NATIVE P/INVOKE, DPI & GAME ASSET ICON LOADER
# ==============================================================================
#     Does NOT move the real mouse cursor and does NOT bring the game window
#     to the foreground. The game window may stay behind other windows
#     (it must not be minimized, because Unity stops rendering when minimized).
#   - Hardware mode (fallback): real cursor + CopyFromScreen (old behaviour).
# ==============================================================================
$Win32Code = @"
using System;
using System.IO;
using System.IO.Compression;
using System.Text;
using System.Drawing;
using System.Windows.Forms;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Collections.Generic;
using System.Collections.Concurrent;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Threading;

public class RoKWin32 {
    [StructLayout(LayoutKind.Sequential)]
    public struct RECT {
        public int Left;
        public int Top;
        public int Right;
        public int Bottom;
    }

    [StructLayout(LayoutKind.Sequential)]
    public struct POINT {
        public int X;
        public int Y;
    }

    public delegate bool EnumWindowsProc(IntPtr hWnd, IntPtr lParam);

    [DllImport("user32.dll")]
    public static extern bool SetProcessDPIAware();

    [DllImport("user32.dll")]
    public static extern bool EnumWindows(EnumWindowsProc lpEnumFunc, IntPtr lParam);

    [DllImport("user32.dll")]
    public static extern bool EnumChildWindows(IntPtr hWndParent, EnumWindowsProc lpEnumFunc, IntPtr lParam);

    [DllImport("user32.dll")]
    public static extern int GetWindowText(IntPtr hWnd, StringBuilder lpString, int nMaxCount);

    [DllImport("user32.dll")]
    public static extern int GetClassName(IntPtr hWnd, StringBuilder lpClassName, int nMaxCount);

    [DllImport("user32.dll")]
    public static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint lpdwProcessId);

    [DllImport("user32.dll")]
    public static extern bool IsWindow(IntPtr hWnd);

    [DllImport("user32.dll")]
    public static extern bool IsWindowVisible(IntPtr hWnd);

    [DllImport("user32.dll")]
    public static extern bool BringWindowToTop(IntPtr hWnd);

    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern IntPtr OpenProcess(uint dwDesiredAccess, bool bInheritHandle, int dwProcessId);

    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern bool CloseHandle(IntPtr hObject);

    [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Auto)]
    public static extern bool QueryFullProcessImageName(IntPtr hProcess, uint dwFlags, StringBuilder lpExeName, ref int lpdwSize);

    [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    public static extern bool CreateHardLink(string lpFileName, string lpExistingFileName, IntPtr lpSecurityAttributes);

    [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    public static extern bool RemoveDirectory(string lpPathName);

    [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    private static extern IntPtr CreateFileW(string lpFileName, uint dwDesiredAccess, uint dwShareMode, IntPtr lpSecurityAttributes, uint dwCreationDisposition, uint dwFlagsAndAttributes, IntPtr hTemplateFile);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool DeviceIoControl(IntPtr hDevice, uint dwIoControlCode, IntPtr lpInBuffer, uint nInBufferSize, byte[] lpOutBuffer, uint nOutBufferSize, out uint lpBytesReturned, IntPtr lpOverlapped);

    [StructLayout(LayoutKind.Sequential)]
    public struct MEMORYSTATUSEX {
        public uint dwLength;
        public uint dwMemoryLoad;
        public ulong ullTotalPhys;
        public ulong ullAvailPhys;
        public ulong ullTotalPageFile;
        public ulong ullAvailPageFile;
        public ulong ullTotalVirtual;
        public ulong ullAvailVirtual;
        public ulong ullAvailExtendedVirtual;
    }

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool GlobalMemoryStatusEx(ref MEMORYSTATUSEX lpBuffer);

    public static int GetTotalPhysicalMemoryMB() {
        try {
            var ms = new MEMORYSTATUSEX();
            ms.dwLength = (uint)Marshal.SizeOf(typeof(MEMORYSTATUSEX));
            if (GlobalMemoryStatusEx(ref ms) && ms.ullTotalPhys > 0) {
                return (int)(ms.ullTotalPhys / (1024UL * 1024UL));
            }
        } catch {}
        return 8192;
    }

    public static string GetReparseTargetFast(string path) {
        if (string.IsNullOrEmpty(path)) return "";
        IntPtr h = CreateFileW(path, 0u, 7u, IntPtr.Zero, 3u, 0x02200000u, IntPtr.Zero);
        if (h == IntPtr.Zero || h == new IntPtr(-1)) return "";
        try {
            byte[] buf = new byte[16384];
            uint ret = 0;
            if (!DeviceIoControl(h, 0x000900A8u, IntPtr.Zero, 0u, buf, (uint)buf.Length, out ret, IntPtr.Zero) || ret < 16) {
                return "";
            }
            uint tag = BitConverter.ToUInt32(buf, 0);
            ushort subOff = BitConverter.ToUInt16(buf, 8);
            ushort subLen = BitConverter.ToUInt16(buf, 10);
            int baseOff = (tag == 0xA0000003u) ? 16 : (tag == 0xA000000Cu ? 20 : -1);
            if (baseOff < 0 || subLen == 0 || (baseOff + subOff + subLen) > ret) return "";
            string raw = Encoding.Unicode.GetString(buf, baseOff + subOff, subLen);
            if (raw.StartsWith(@"\??\")) raw = raw.Substring(4);
            return raw.TrimEnd('\\');
        } catch {
            return "";
        } finally {
            CloseHandle(h);
        }
    }

    public static bool RunCmdHidden(string args, int timeoutMs = 8000) {
        return RunProcessHidden("cmd.exe", args, timeoutMs);
    }

    public static bool RunProcessHidden(string fileName, string args, int timeoutMs = 8000) {
        try {
            var psi = new System.Diagnostics.ProcessStartInfo();
            psi.FileName = fileName;
            psi.Arguments = args;
            psi.UseShellExecute = false;
            psi.CreateNoWindow = true;
            psi.WindowStyle = System.Diagnostics.ProcessWindowStyle.Hidden;
            using (var p = System.Diagnostics.Process.Start(psi)) {
                if (p == null) return false;
                p.WaitForExit(timeoutMs);
                return p.HasExited && p.ExitCode == 0;
            }
        } catch {
            return false;
        }
    }

    public static bool CreateJunctionSilent(string linkPath, string targetPath) {
        if (string.IsNullOrEmpty(linkPath) || string.IsNullOrEmpty(targetPath)) return false;
        RemoveJunctionSilent(linkPath);
        return RunCmdHidden("/c mklink /J \"" + linkPath + "\" \"" + targetPath + "\"");
    }

    public static bool RemoveJunctionSilent(string linkPath) {
        if (string.IsNullOrEmpty(linkPath)) return false;
        try {
            if (RemoveDirectory(linkPath)) return true;
        } catch {}
        return RunCmdHidden("/c rmdir \"" + linkPath + "\"");
    }

    public static string GetProcessImagePath(int pid) {
        if (pid <= 0) return "";
        IntPtr hProc = OpenProcess(0x1000, false, pid); // PROCESS_QUERY_LIMITED_INFORMATION
        if (hProc == IntPtr.Zero) return "";
        try {
            var sb = new StringBuilder(1024);
            int cap = sb.Capacity;
            if (QueryFullProcessImageName(hProc, 0, sb, ref cap)) {
                return sb.ToString();
            }
        } catch {}
        finally { CloseHandle(hProc); }
        return "";
    }

    [DllImport("user32.dll")]
    public static extern bool MoveWindow(IntPtr hWnd, int X, int Y, int nWidth, int nHeight, bool bRepaint);

    [DllImport("user32.dll")]
    public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);

    [DllImport("user32.dll")]
    public static extern bool SetForegroundWindow(IntPtr hWnd);

    [DllImport("user32.dll")]
    public static extern bool IsIconic(IntPtr hWnd);

    [DllImport("user32.dll")]
    public static extern bool IsZoomed(IntPtr hWnd);

    [DllImport("user32.dll")]
    public static extern bool GetClientRect(IntPtr hWnd, out RECT lpRect);

    [DllImport("user32.dll")]
    public static extern bool GetWindowRect(IntPtr hWnd, out RECT lpRect);

    [DllImport("user32.dll")]
    public static extern bool ShowWindowAsync(IntPtr hWnd, int nCmdShow);

    [DllImport("user32.dll", SetLastError = true)]
    public static extern bool SetWindowPos(IntPtr hWnd, IntPtr hWndInsertAfter, int X, int Y, int cx, int cy, uint uFlags);

    [DllImport("dwmapi.dll")]
    public static extern int DwmGetWindowAttribute(IntPtr hwnd, int dwAttribute, out RECT pvAttribute, int cbAttribute);

    // Returns "X|Y|W|H|FrameW|FrameH" or "" if invalid
    public static string GetWindowMetrics(IntPtr hWnd) {
        if (hWnd == IntPtr.Zero || !IsWindow(hWnd)) return "";
        RECT wr, cr;
        if (!GetWindowRect(hWnd, out wr)) return "";
        int ow = wr.Right - wr.Left;
        int oh = wr.Bottom - wr.Top;
        int fw = 16, fh = 39;
        if (GetClientRect(hWnd, out cr)) {
            int cw = cr.Right - cr.Left;
            int ch = cr.Bottom - cr.Top;
            if (cw > 0 && ch > 0 && ow >= cw && oh >= ch) {
                fw = ow - cw;
                fh = oh - ch;
            }
        }
        return wr.Left + "|" + wr.Top + "|" + ow + "|" + oh + "|" + fw + "|" + fh;
    }

    // Returns "WinL|WinT|WinW|WinH|VisL|VisT|VisW|VisH|CliW|CliH|PadL|PadT|PadR|PadB|VisChromeW|VisChromeH"
    public static string GetExtendedWindowMetrics(IntPtr hWnd) {
        if (hWnd == IntPtr.Zero || !IsWindow(hWnd)) return "";
        RECT wr, vr, cr;
        if (!GetWindowRect(hWnd, out wr)) return "";
        int ow = wr.Right - wr.Left;
        int oh = wr.Bottom - wr.Top;
        if (DwmGetWindowAttribute(hWnd, 9, out vr, Marshal.SizeOf(typeof(RECT))) != 0) {
            vr = wr;
        }
        int vw = vr.Right - vr.Left;
        int vh = vr.Bottom - vr.Top;
        if (vw <= 0 || vh <= 0 || vw > ow + 32 || vh > oh + 32) {
            vr = wr;
            vw = ow;
            vh = oh;
        }
        int padL = Math.Max(0, vr.Left - wr.Left);
        int padT = Math.Max(0, vr.Top - wr.Top);
        int padR = Math.Max(0, wr.Right - vr.Right);
        int padB = Math.Max(0, wr.Bottom - vr.Bottom);
        int cw = Math.Max(1, vw - 2);
        int ch = Math.Max(1, vh - 32);
        int visChromeW = 2;
        int visChromeH = 32;
        if (GetClientRect(hWnd, out cr)) {
            int rcw = cr.Right - cr.Left;
            int rch = cr.Bottom - cr.Top;
            if (rcw > 0 && rch > 0 && vw >= rcw && vh >= rch) {
                cw = rcw;
                ch = rch;
                visChromeW = vw - rcw;
                visChromeH = vh - rch;
            }
        }
        return wr.Left + "|" + wr.Top + "|" + ow + "|" + oh + "|"
             + vr.Left + "|" + vr.Top + "|" + vw + "|" + vh + "|"
             + cw + "|" + ch + "|"
             + padL + "|" + padT + "|" + padR + "|" + padB + "|"
             + visChromeW + "|" + visChromeH;
    }

    // Safely moves/resizes a Unity/Sandboxie game window ASYNCHRONOUSLY (SWP_ASYNCWINDOWPOS)
    // so heavy/loading Unity processes NEVER freeze the tool UI thread.
    // Returns "OK|L|T|W|H" or "MOVED_ONLY|L|T|W|H" or "ERR|<win32Code>"
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    public static extern int InternalGetWindowText(IntPtr hWnd, StringBuilder pString, int cchMaxCount);

    [DllImport("user32.dll", SetLastError = true, CharSet = CharSet.Auto)]
    public static extern IntPtr SendMessageTimeout(IntPtr hWnd, uint Msg, IntPtr wParam, IntPtr lParam, uint fuFlags, uint uTimeout, out IntPtr lpdwResult);

    public static string GetWindowTitleFast(IntPtr hWnd) {
        if (hWnd == IntPtr.Zero) return "";
        var sb = new StringBuilder(256);
        try {
            int len = InternalGetWindowText(hWnd, sb, 256);
            if (len > 0) return sb.ToString();
        } catch {}
        IntPtr dummy;
        if (SendMessageTimeout(hWnd, 0, IntPtr.Zero, IntPtr.Zero, 0x0002, 25, out dummy) != IntPtr.Zero) {
            GetWindowText(hWnd, sb, 256);
            return sb.ToString();
        }
        return "";
    }

    public static bool IsWindowResponsiveFast(IntPtr hWnd, uint timeoutMs = 45) {
        if (hWnd == IntPtr.Zero || !IsWindow(hWnd)) return false;
        IntPtr dummy;
        return SendMessageTimeout(hWnd, 0, IntPtr.Zero, IntPtr.Zero, 0x0002, timeoutMs, out dummy) != IntPtr.Zero;
    }

    [DllImport("user32.dll")]
    public static extern bool IsHungAppWindow(IntPtr hwnd);

    public static string PositionGameWindow(IntPtr hWnd, int x, int y, int w, int h, bool keepSize) {
        return PositionGameWindowZ(hWnd, IntPtr.Zero, x, y, w, h, keepSize, false);
    }

    public static string PositionGameWindowZ(IntPtr hWnd, IntPtr hWndInsertAfter, int x, int y, int w, int h, bool keepSize, bool useZOrder) {
        if (hWnd == IntPtr.Zero || !IsWindow(hWnd)) return "ERR|INVALID_HWND";
        if (IsIconic(hWnd) || IsZoomed(hWnd)) {
            ShowWindowAsync(hWnd, 4); // SW_SHOWNOACTIVATE (never blocks)
        }
        bool noSz = (keepSize || w <= 0 || h <= 0);
        bool ok = false;
        int err = 0;

        RECT cur;
        int cw = 0, ch = 0;
        bool hasRect = GetWindowRect(hWnd, out cur);
        if (hasRect) {
            cw = cur.Right - cur.Left;
            ch = cur.Bottom - cur.Top;
        }
        bool sizeMatches = (noSz || (hasRect && cw > 0 && ch > 0 && Math.Abs(cw - w) <= 6 && Math.Abs(ch - h) <= 6));
        bool posMatches  = (hasRect && cw > 0 && ch > 0 && Math.Abs(cur.Left - x) <= 6 && Math.Abs(cur.Top - y) <= 6);

        // Fast path for standard 816x489 (800x450 client): when size already matches, move with SWP_NOSIZE (0x0001) so Unity D3D11 never receives WM_SIZE!
        if (sizeMatches) {
            if (!posMatches) {
                if (IsWindowResponsiveFast(hWnd, 200)) {
                    ok = SetWindowPos(hWnd, IntPtr.Zero, x, y, 0, 0, 0x0415u); // SWP_NOSENDCHANGING | SWP_NOACTIVATE | SWP_NOZORDER | SWP_NOSIZE
                } else {
                    ok = SetWindowPos(hWnd, IntPtr.Zero, x, y, 0, 0, 0x4415u); // Async move-only when loading bundles
                }
                err = ok ? 0 : Marshal.GetLastWin32Error();
            } else {
                ok = true;
            }
            if (useZOrder) {
                uint zFlags = IsWindowResponsiveFast(hWnd, 150) ? 0x0413u : 0x4413u;
                SetWindowPos(hWnd, new IntPtr(1), 0, 0, 0, 0, zFlags);
            }
            RECT afterFast;
            if (GetWindowRect(hWnd, out afterFast)) {
                return "OK|" + afterFast.Left + "|" + afterFast.Top + "|" + (afterFast.Right - afterFast.Left) + "|" + (afterFast.Bottom - afterFast.Top);
            }
            return ok ? ("OK|" + x + "|" + y + "|" + cw + "|" + ch) : ("ERR|" + err);
        }

        // Resize + move path (when window size differs from target w x h)
        if (IsWindowResponsiveFast(hWnd, 1800)) {
            uint sFlags = 0x0414u; // SWP_NOSENDCHANGING | SWP_NOACTIVATE | SWP_NOZORDER
            if (noSz) sFlags |= 0x0001u;
            ok = SetWindowPos(hWnd, IntPtr.Zero, x, y, w, h, sFlags);
            err = ok ? 0 : Marshal.GetLastWin32Error();
            if (useZOrder) {
                SetWindowPos(hWnd, new IntPtr(1), 0, 0, 0, 0, 0x0413u);
            }
            RECT after;
            if (GetWindowRect(hWnd, out after)) {
                int aw = after.Right - after.Left;
                int ah = after.Bottom - after.Top;
                return "OK|" + after.Left + "|" + after.Top + "|" + aw + "|" + ah;
            }
        } else {
            if (w >= 816 && h >= 489) {
                ok = SetWindowPos(hWnd, IntPtr.Zero, x, y, w, h, 0x4414u);
                err = ok ? 0 : Marshal.GetLastWin32Error();
                if (useZOrder) {
                    SetWindowPos(hWnd, new IntPtr(1), 0, 0, 0, 0, 0x4413u);
                }
                return ok ? ("OK|" + x + "|" + y + "|" + w + "|" + h) : ("ERR|" + err);
            }
            return "BUSY|DEFERRED";
        }
        return ok ? ("OK|" + x + "|" + y + "|" + w + "|" + h) : ("ERR|" + err);
    }

    [DllImport("user32.dll")]
    public static extern bool ClientToScreen(IntPtr hWnd, ref POINT lpPoint);

    [DllImport("user32.dll")]
    public static extern bool GetCursorPos(out POINT lpPoint);

    [DllImport("user32.dll")]
    public static extern bool SetCursorPos(int X, int Y);

    [DllImport("user32.dll")]
    public static extern void mouse_event(uint dwFlags, uint dx, uint dy, uint dwData, UIntPtr dwExtraInfo);

    [DllImport("user32.dll")]
    public static extern bool PostMessage(IntPtr hWnd, uint Msg, IntPtr wParam, IntPtr lParam);

    [DllImport("user32.dll")]
    public static extern bool PrintWindow(IntPtr hWnd, IntPtr hdcBlt, uint nFlags);

    [DllImport("user32.dll")]
    public static extern uint MapVirtualKey(uint uCode, uint uMapType);

    [DllImport("psapi.dll")]
    public static extern bool EmptyWorkingSet(IntPtr hProcess);

    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern bool SetProcessWorkingSetSize(IntPtr hProcess, IntPtr dwMinimumWorkingSetSize, IntPtr dwMaximumWorkingSetSize);

    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern bool SetPriorityClass(IntPtr hProcess, uint dwPriorityClass);

    [StructLayout(LayoutKind.Sequential)]
    public struct PROCESS_POWER_THROTTLING_STATE {
        public uint Version;
        public uint ControlMask;
        public uint StateMask;
    }

    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern bool SetProcessInformation(IntPtr hProcess, int ProcessInformationClass, ref PROCESS_POWER_THROTTLING_STATE ProcessInformation, int ProcessInformationSize);

    public static bool TrimProcessMemory(int pid) {
        if (pid <= 0) return false;
        IntPtr hProc = OpenProcess(0x0100 | 0x0400, false, pid); // PROCESS_SET_QUOTA | PROCESS_QUERY_INFORMATION
        if (hProc == IntPtr.Zero) return false;
        try {
            SetProcessWorkingSetSize(hProc, new IntPtr(-1), new IntPtr(-1));
            return EmptyWorkingSet(hProc);
        } catch {
            return false;
        } finally {
            CloseHandle(hProc);
        }
    }

    public static bool SetProcessEcoMode(int pid, bool enable) {
        if (pid <= 0) return false;
        IntPtr hProc = OpenProcess(0x0200 | 0x0400, false, pid); // PROCESS_SET_INFORMATION | PROCESS_QUERY_INFORMATION
        if (hProc == IntPtr.Zero) return false;
        try {
            // 0x00004000 = BELOW_NORMAL_PRIORITY_CLASS, 0x00000020 = NORMAL_PRIORITY_CLASS
            // Keep full CPU clock speed (StateMask = 0) so game loading is fast, while BelowNormal keeps Windows & Zigp snappy!
            uint prio = enable ? 0x00004000u : 0x00000020u;
            SetPriorityClass(hProc, prio);
            try {
                PROCESS_POWER_THROTTLING_STATE state = new PROCESS_POWER_THROTTLING_STATE();
                state.Version = 1;
                state.ControlMask = 0x1u; // PROCESS_POWER_THROTTLING_EXECUTION_SPEED
                state.StateMask = 0x0u;   // Never throttle clock speed to E-cores/800MHz or game loading stalls
                SetProcessInformation(hProc, 4, ref state, Marshal.SizeOf(typeof(PROCESS_POWER_THROTTLING_STATE)));
            } catch {}
            return true;
        } catch {
            return false;
        } finally {
            CloseHandle(hProc);
        }
    }

    // true  = background mode (PostMessage + PrintWindow, mouse is never touched)
    // false = hardware mode (save/restore cursor + mouse_event so Unity 3D FogMgr raycast hits fog)
    public static bool UseBackgroundInput = true;

    public static IntPtr FindGameWindow(int targetPid, string boxName) {
        IntPtr foundByPid = IntPtr.Zero;
        IntPtr foundByBox = IntPtr.Zero;
        IntPtr foundUnity = IntPtr.Zero;
        EnumWindows((hWnd, lParam) => {
            if (!IsWindowVisible(hWnd)) return true;
            RECT rc;
            if (!GetClientRect(hWnd, out rc)) return true;
            bool iconic = IsIconic(hWnd);
            if (!iconic && ((rc.Right - rc.Left) < 200 || (rc.Bottom - rc.Top) < 150)) return true;

            uint pid = 0;
            GetWindowThreadProcessId(hWnd, out pid);
            string title = GetWindowTitleFast(hWnd);
            var sbClass = new StringBuilder(256);
            GetClassName(hWnd, sbClass, 256);
            string cls   = sbClass.ToString();

            if (targetPid > 0 && pid == (uint)targetPid) {
                foundByPid = hWnd;
                return false;
            }
            if (!string.IsNullOrEmpty(boxName) &&
                (title.IndexOf(boxName, StringComparison.OrdinalIgnoreCase) >= 0 ||
                 cls.IndexOf(boxName, StringComparison.OrdinalIgnoreCase) >= 0) &&
                (title.IndexOf("Rise of Kingdoms", StringComparison.OrdinalIgnoreCase) >= 0 ||
                 cls.IndexOf("UnityWndClass", StringComparison.OrdinalIgnoreCase) >= 0)) {
                foundByBox = hWnd;
            }
            if (string.IsNullOrEmpty(boxName) &&
                (cls.IndexOf("UnityWndClass", StringComparison.OrdinalIgnoreCase) >= 0 ||
                 title.IndexOf("Rise of Kingdoms", StringComparison.OrdinalIgnoreCase) >= 0)) {
                foundUnity = hWnd;
            }
            return true;
        }, IntPtr.Zero);

        if (foundByPid != IntPtr.Zero) return foundByPid;
        if (foundByBox != IntPtr.Zero) return foundByBox;
        if (string.IsNullOrEmpty(boxName) && targetPid <= 0) return foundUnity;
        return IntPtr.Zero;
    }

    // Fast non-blocking kernel enumeration of all visible Rise of Kingdoms game windows: returns "Acc_X|HwndInt64|Pid"
    public static string[] FindAllVisibleGameWindows() {
        var list = new System.Collections.Generic.List<string>();
        var seenBoxes = new System.Collections.Generic.HashSet<string>(StringComparer.OrdinalIgnoreCase);
        EnumWindows((hWnd, lParam) => {
            if (!IsWindowVisible(hWnd)) return true;
            var sbClass = new StringBuilder(256);
            GetClassName(hWnd, sbClass, 256);
            string cls = sbClass.ToString();
            if (cls.IndexOf("WindowsForms", StringComparison.OrdinalIgnoreCase) >= 0) return true;

            string title = GetWindowTitleFast(hWnd);

            bool isUnityClass = (cls.IndexOf("UnityWndClass", StringComparison.OrdinalIgnoreCase) >= 0);
            bool isRokTitle   = (title.IndexOf("Rise of Kingdoms", StringComparison.OrdinalIgnoreCase) >= 0);
            if (!isUnityClass && !isRokTitle) return true;

            if (!IsIconic(hWnd)) {
                RECT rc;
                if (!GetWindowRect(hWnd, out rc)) return true;
                if ((rc.Right - rc.Left) < 160 || (rc.Bottom - rc.Top) < 100) return true;
            }

            uint pid = 0;
            GetWindowThreadProcessId(hWnd, out pid);
            string acc = "";

            var mTitle = System.Text.RegularExpressions.Regex.Match(title, @"\[(Acc_\d+)\]", System.Text.RegularExpressions.RegexOptions.IgnoreCase);
            if (mTitle.Success) {
                acc = mTitle.Groups[1].Value;
            }
            if (string.IsNullOrEmpty(acc) && cls.StartsWith("Sandbox:", StringComparison.OrdinalIgnoreCase)) {
                var mCls = System.Text.RegularExpressions.Regex.Match(cls, @"Sandbox:(Acc_\d+):", System.Text.RegularExpressions.RegexOptions.IgnoreCase);
                if (mCls.Success) acc = mCls.Groups[1].Value;
            }
            if (string.IsNullOrEmpty(acc) && pid > 0) {
                string img = GetProcessImagePath((int)pid);
                if (!string.IsNullOrEmpty(img)) {
                    var mImg = System.Text.RegularExpressions.Regex.Match(img, @"\\(Acc_\d+)\\", System.Text.RegularExpressions.RegexOptions.IgnoreCase);
                    if (mImg.Success) acc = mImg.Groups[1].Value;
                }
            }
            if (!string.IsNullOrEmpty(acc) && !seenBoxes.Contains(acc)) {
                seenBoxes.Add(acc);
                list.Add(acc + "|" + hWnd.ToInt64() + "|" + pid);
            }
            return true;
        }, IntPtr.Zero);
        return list.ToArray();
    }

    // Dedicated background C# daemon thread that keeps game windows arranged every 250ms with ZERO UI blocking
    private static System.Threading.Thread _arrDaemon;
    private static volatile bool _arrEnabled = false;
    private static volatile string _arrMode = "HORIZONTAL";
    private static volatile int _arrTargetCliW = 800;
    private static volatile int _arrTargetCliH = 450;
    private static volatile bool _arrKeepSize = false;
    private static volatile string _arrSkipCsv = "";
    private static volatile int _arrForceSeq = 0;
    private static int _arrHandledSeq = 0;
    private static string _arrLastWinSig = "";

    private class WinSlotItem {
        public string Acc;
        public int Num;
        public IntPtr Hwnd;
        public int Ow, Oh, Vw, Vh, PadL, PadT;
        public int TargetX, TargetY, TargetW, TargetH;
    }

    public static void SyncAutoArranger(bool enabled, string mode, int cliW, int cliH, bool keepSize, string skipBoxesCsv, bool forceNow) {
        _arrEnabled    = enabled;
        _arrMode       = string.IsNullOrEmpty(mode) ? "HORIZONTAL" : mode.ToUpperInvariant();
        _arrTargetCliW = cliW;
        _arrTargetCliH = cliH;
        _arrKeepSize   = keepSize;
        _arrSkipCsv    = skipBoxesCsv ?? "";
        if (forceNow) System.Threading.Interlocked.Increment(ref _arrForceSeq);
        if (enabled && (_arrDaemon == null || !_arrDaemon.IsAlive)) {
            _arrDaemon = new System.Threading.Thread(AutoArrangerLoop);
            _arrDaemon.IsBackground = true;
            _arrDaemon.Name = "RoKAutoArrangerDaemon";
            _arrDaemon.Start();
        }
    }

    private static void AutoArrangerLoop() {
        while (true) {
            try {
                if (!_arrEnabled) {
                    System.Threading.Thread.Sleep(500);
                    continue;
                }
                RunAutoArrangerPass();
            } catch {}
            System.Threading.Thread.Sleep(400);
        }
    }

    public static int RunAutoArrangerPass() {
        string[] raw = FindAllVisibleGameWindows();
        if (raw == null || raw.Length == 0) return 0;

        string skip = _arrSkipCsv;
        var skipSet = new System.Collections.Generic.HashSet<string>(StringComparer.OrdinalIgnoreCase);
        if (!string.IsNullOrEmpty(skip)) {
            foreach (string s in skip.Split(',')) {
                if (!string.IsNullOrWhiteSpace(s)) skipSet.Add(s.Trim());
            }
        }

        var items = new System.Collections.Generic.List<WinSlotItem>();
        foreach (string line in raw) {
            string[] p = line.Split('|');
            if (p.Length < 3) continue;
            string acc = p[0];
            if (skipSet.Contains(acc)) continue;
            long hv = 0;
            if (!long.TryParse(p[1], out hv) || hv == 0) continue;
            IntPtr hwnd = new IntPtr(hv);
            if (!IsWindow(hwnd) || IsIconic(hwnd)) continue;

            int num = 9999;
            var mNum = System.Text.RegularExpressions.Regex.Match(acc, @"(\d+)$");
            if (mNum.Success) int.TryParse(mNum.Groups[1].Value, out num);

            items.Add(new WinSlotItem { Acc = acc, Num = num, Hwnd = hwnd });
        }
        if (items.Count == 0) return 0;
        items.Sort((a, b) => a.Num != b.Num ? a.Num.CompareTo(b.Num) : string.Compare(a.Acc, b.Acc, StringComparison.OrdinalIgnoreCase));

        var screen = System.Windows.Forms.Screen.PrimaryScreen.WorkingArea;
        bool keepOnly = _arrKeepSize || _arrTargetCliW < 320 || _arrTargetCliH < 180;
        int cfgW = _arrTargetCliW;
        int cfgH = _arrTargetCliH;

        int maxVisW = 240, maxVisH = 160;
        foreach (var it in items) {
            RECT wr, vr, cr;
            if (!GetWindowRect(it.Hwnd, out wr)) continue;
            int ow = wr.Right - wr.Left;
            int oh = wr.Bottom - wr.Top;
            if (DwmGetWindowAttribute(it.Hwnd, 9, out vr, Marshal.SizeOf(typeof(RECT))) != 0) vr = wr;
            int vw = vr.Right - vr.Left;
            int vh = vr.Bottom - vr.Top;
            if (vw <= 0 || vh <= 0 || vw > ow + 32 || vh > oh + 32) { vr = wr; vw = ow; vh = oh; }
            int padL = Math.Max(0, Math.Min(24, vr.Left - wr.Left));
            int padT = Math.Max(0, Math.Min(16, vr.Top - wr.Top));
            int padR = Math.Max(0, Math.Min(24, wr.Right - vr.Right));
            int padB = Math.Max(0, Math.Min(24, wr.Bottom - vr.Bottom));
            int vcw = 2, vch = 32;
            if (GetClientRect(it.Hwnd, out cr)) {
                int rcw = cr.Right - cr.Left;
                int rch = cr.Bottom - cr.Top;
                if (rcw > 0 && rch > 0 && vw >= rcw && vh >= rch) {
                    int candW = vw - rcw;
                    int candH = vh - rch;
                    if (candW >= 0 && candW <= 24) vcw = candW;
                    if (candH >= 18 && candH <= 64) vch = candH;
                }
            }
            if (!keepOnly) {
                vw = cfgW + vcw;
                vh = cfgH + vch;
                ow = vw + padL + padR;
                oh = vh + padT + padB;
            }
            it.Ow = ow; it.Oh = oh; it.Vw = vw; it.Vh = vh; it.PadL = padL; it.PadT = padT;
            if (vw > maxVisW) maxVisW = vw;
            if (vh > maxVisH) maxVisH = vh;
        }

        int count = items.Count;
        bool hasOverlap = false;
        if (_arrMode == "CASCADE") {
            hasOverlap = (count > 1);
            int stepX = 26, stepY = 32;
            int availDrop = Math.Max(0, screen.Height - maxVisH);
            int perCol = Math.Max(1, (availDrop / stepY) + 1);
            int colStride = Math.Max(220, maxVisW + 12);
            for (int i = 0; i < count; i++) {
                var wm = items[i];
                int colIdx = i / perCol;
                int rowInCol = i % perCol;
                int baseX = screen.X + (colIdx * colStride) + (rowInCol * stepX);
                int maxAllowedX = Math.Max(screen.X, screen.Right - wm.Vw);
                int visX = (baseX <= maxAllowedX) ? baseX : (screen.X + ((baseX - screen.X) % Math.Max(1, maxAllowedX - screen.X + 1)));
                int visY = Math.Min(screen.Bottom - wm.Vh, screen.Y + (rowInCol * stepY));
                wm.TargetX = visX - wm.PadL;
                wm.TargetY = visY - wm.PadT;
                wm.TargetW = wm.Ow;
                wm.TargetH = wm.Oh;
            }
        } else {
            int maxCols = Math.Max(1, (screen.Width + 12) / Math.Max(1, maxVisW));
            int cols = Math.Min(count, maxCols);
            int rows = (int)Math.Ceiling(count / (double)cols);
            int hGap = (cols > 1 && ((cols * maxVisW) + ((cols - 1) * 2)) <= screen.Width) ? 2 : 0;
            int vGap = (rows > 1 && ((rows * maxVisH) + ((rows - 1) * 2)) <= screen.Height) ? 2 : 0;
            bool overlapX = ((cols * maxVisW) > screen.Width);
            bool overlapY = ((rows * maxVisH) > screen.Height);
            hasOverlap = (overlapX || overlapY);

            for (int i = 0; i < count; i++) {
                var wm = items[i];
                int r = i / cols;
                int c = i % cols;
                int visX = (cols <= 1) ? screen.X
                         : (!overlapX) ? (screen.X + (c * (maxVisW + hGap)))
                         : (int)Math.Round(screen.X + (c * ((screen.Width - wm.Vw) / (double)(cols - 1))));
                int visY = (rows <= 1) ? screen.Y
                         : (!overlapY) ? (screen.Y + (r * (maxVisH + vGap)))
                         : (int)Math.Round(screen.Y + (r * ((screen.Height - wm.Vh) / (double)(rows - 1))));
                wm.TargetX = visX - wm.PadL;
                wm.TargetY = visY - wm.PadT;
                wm.TargetW = wm.Ow;
                wm.TargetH = wm.Oh;
            }
        }

        int curSeq = _arrForceSeq;
        bool forceAll = (curSeq != _arrHandledSeq);
        if (forceAll) _arrHandledSeq = curSeq;

        var sigSb = new StringBuilder();
        sigSb.Append(_arrMode).Append('|');
        foreach (var it in items) {
            sigSb.Append(it.Acc).Append(':').Append(it.Hwnd.ToInt64()).Append(';');
        }
        string curWinSig = sigSb.ToString();
        bool winSetChanged = (curWinSig != _arrLastWinSig);
        if (winSetChanged) _arrLastWinSig = curWinSig;

        bool needZStack = hasOverlap && count > 1 && (forceAll || winSetChanged);
        bool anyDrifted = forceAll || needZStack;
        if (!anyDrifted) {
            foreach (var wm in items) {
                RECT wr;
                if (!GetWindowRect(wm.Hwnd, out wr)) continue;
                int cw = wr.Right - wr.Left;
                int ch = wr.Bottom - wr.Top;
                bool posDrift  = (Math.Abs(wr.Left - wm.TargetX) > 12 || Math.Abs(wr.Top - wm.TargetY) > 12);
                bool sizeDrift = (!keepOnly && (Math.Abs(cw - wm.TargetW) > 10 || Math.Abs(ch - wm.TargetH) > 10));
                if (posDrift || sizeDrift) {
                    anyDrifted = true;
                    break;
                }
            }
        }
        if (!anyDrifted) return 0;

        int moved = 0;
        if (needZStack) {
            for (int i = count - 1; i >= 0; i--) {
                var wm = items[i];
                string res = PositionGameWindowZ(wm.Hwnd, new IntPtr(1), wm.TargetX, wm.TargetY, wm.TargetW, wm.TargetH, keepOnly, true);
                if (res.StartsWith("OK|") || res.StartsWith("MOVED_ONLY|")) moved++;
            }
        } else {
            for (int i = 0; i < count; i++) {
                var wm = items[i];
                RECT wr;
                if (!forceAll && GetWindowRect(wm.Hwnd, out wr)) {
                    int cw = wr.Right - wr.Left;
                    int ch = wr.Bottom - wr.Top;
                    if (Math.Abs(wr.Left - wm.TargetX) <= 12 && Math.Abs(wr.Top - wm.TargetY) <= 12 &&
                        (keepOnly || (Math.Abs(cw - wm.TargetW) <= 10 && Math.Abs(ch - wm.TargetH) <= 10))) {
                        continue;
                    }
                }
                string res = PositionGameWindow(wm.Hwnd, wm.TargetX, wm.TargetY, wm.TargetW, wm.TargetH, keepOnly);
                if (res.StartsWith("OK|") || res.StartsWith("MOVED_ONLY|")) moved++;
            }
        }
        return moved;
    }

    public static string GetSandboxClassPrefix(IntPtr hWnd) {
        if (hWnd == IntPtr.Zero) return "";
        try {
            var sb = new StringBuilder(256);
            GetClassName(hWnd, sb, 256);
            string cls = sb.ToString();
            if (cls.StartsWith("Sandbox:", StringComparison.OrdinalIgnoreCase)) {
                int secondColon = cls.IndexOf(':', 8);
                if (secondColon > 8) {
                    return cls.Substring(0, secondColon + 1);
                }
            }
        } catch {}
        return "";
    }

    public static bool IsCefOsrWindow(IntPtr hWnd) {
        if (hWnd == IntPtr.Zero || !IsWindow(hWnd)) return false;
        try {
            var sb = new StringBuilder(256);
            GetClassName(hWnd, sb, 256);
            string cls = sb.ToString();
            return (cls.IndexOf("Client_OsrWindow", StringComparison.OrdinalIgnoreCase) >= 0 ||
                    cls.IndexOf("Chrome_RenderWidgetHostHWND", StringComparison.OrdinalIgnoreCase) >= 0);
        } catch {
            return false;
        }
    }

    public static IntPtr FindOsrRenderChild(IntPtr rootHwnd) {
        if (rootHwnd == IntPtr.Zero || !IsWindow(rootHwnd)) return IntPtr.Zero;
        if (IsCefOsrWindow(rootHwnd)) {
            RECT sRc;
            if (GetClientRect(rootHwnd, out sRc) && (sRc.Right - sRc.Left) >= 200 && (sRc.Bottom - sRc.Top) >= 200) {
                return rootHwnd;
            }
        }
        IntPtr bestOsr = IntPtr.Zero;
        try {
            EnumChildWindows(rootHwnd, (hChild, lParam) => {
                if (!IsWindowVisible(hChild)) return true;
                if (IsCefOsrWindow(hChild)) {
                    RECT crc;
                    if (GetClientRect(hChild, out crc) && (crc.Right - crc.Left) >= 200 && (crc.Bottom - crc.Top) >= 200) {
                        bestOsr = hChild;
                        return false;
                    }
                }
                return true;
            }, IntPtr.Zero);
        } catch {}
        return bestOsr;
    }

    public static IntPtr FindCefOverlayWindow(IntPtr gameHwnd) {
        if (gameHwnd == IntPtr.Zero) return IntPtr.Zero;
        IntPtr directOsr = FindOsrRenderChild(gameHwnd);
        if (directOsr != IntPtr.Zero) return directOsr;

        string sbiePrefix = GetSandboxClassPrefix(gameHwnd);
        IntPtr foundChild = IntPtr.Zero;
        try {
            EnumChildWindows(gameHwnd, (hChild, lParam) => {
                if (!IsWindowVisible(hChild)) return true;
                var sbCls = new StringBuilder(256);
                GetClassName(hChild, sbCls, 256);
                string cls = sbCls.ToString();
                if (cls.IndexOf("LIMPCBrowser", StringComparison.OrdinalIgnoreCase) >= 0) {
                    RECT crc;
                    if (GetClientRect(hChild, out crc) && (crc.Right - crc.Left) >= 200 && (crc.Bottom - crc.Top) >= 200) {
                        IntPtr subOsr = FindOsrRenderChild(hChild);
                        foundChild = (subOsr != IntPtr.Zero) ? subOsr : hChild;
                        return false;
                    }
                }
                return true;
            }, IntPtr.Zero);
        } catch {}
        if (foundChild != IntPtr.Zero) return foundChild;

        RECT grc;
        if (!GetWindowRect(gameHwnd, out grc)) return gameHwnd;
        int gcx = (grc.Left + grc.Right) / 2;
        int gcy = (grc.Top + grc.Bottom) / 2;
        IntPtr foundPopup = IntPtr.Zero;
        try {
            EnumWindows((hTop, lParam) => {
                if (hTop == gameHwnd || !IsWindowVisible(hTop)) return true;
                var sbCls = new StringBuilder(256);
                GetClassName(hTop, sbCls, 256);
                string cls = sbCls.ToString();
                if (!string.IsNullOrEmpty(sbiePrefix) && !cls.StartsWith(sbiePrefix, StringComparison.OrdinalIgnoreCase)) {
                    return true;
                }
                if (cls.IndexOf("LIMPCBrowser", StringComparison.OrdinalIgnoreCase) >= 0 ||
                    cls.IndexOf("Client_OsrWindow", StringComparison.OrdinalIgnoreCase) >= 0 ||
                    cls.IndexOf("CefBrowserWindow", StringComparison.OrdinalIgnoreCase) >= 0) {
                    RECT prc;
                    if (GetWindowRect(hTop, out prc) && (prc.Right - prc.Left) >= 200 && (prc.Bottom - prc.Top) >= 200) {
                        if (!string.IsNullOrEmpty(sbiePrefix) ||
                            (gcx >= prc.Left - 60 && gcx <= prc.Right + 60 && gcy >= prc.Top - 60 && gcy <= prc.Bottom + 60)) {
                            IntPtr subOsr = FindOsrRenderChild(hTop);
                            foundPopup = (subOsr != IntPtr.Zero) ? subOsr : hTop;
                            return false;
                        }
                    }
                }
                return true;
            }, IntPtr.Zero);
        } catch {}
        return (foundPopup != IntPtr.Zero) ? foundPopup : gameHwnd;
    }

    public static bool HasVisibleCefOverlay(IntPtr gameHwnd, IntPtr cefHwndFromLog) {
        if (gameHwnd != IntPtr.Zero) {
            IntPtr ov = FindCefOverlayWindow(gameHwnd);
            if (ov != IntPtr.Zero && ov != gameHwnd && IsWindowVisible(ov)) return true;
        }
        if (cefHwndFromLog != IntPtr.Zero && cefHwndFromLog != gameHwnd && IsWindow(cefHwndFromLog) && IsWindowVisible(cefHwndFromLog)) {
            var sb = new StringBuilder(256);
            GetClassName(cefHwndFromLog, sb, 256);
            string cls = sb.ToString();
            if (cls.IndexOf("LIMPCBrowser", StringComparison.OrdinalIgnoreCase) >= 0 ||
                cls.IndexOf("Client_OsrWindow", StringComparison.OrdinalIgnoreCase) >= 0) {
                return true;
            }
        }
        return false;
    }

    public static bool ClickNormalizedClientPoint(IntPtr hWnd, double normX, double normY) {
        if (hWnd == IntPtr.Zero) return false;
        RECT rc;
        if (!GetClientRect(hWnd, out rc)) return false;
        int w = rc.Right - rc.Left;
        int h = rc.Bottom - rc.Top;
        if (w <= 20 || h <= 20) return false;
        int cx = Math.Max(2, Math.Min(w - 2, (int)Math.Round(w * normX)));
        int cy = Math.Max(2, Math.Min(h - 2, (int)Math.Round(h * normY)));
        return ClickClientPoint(hWnd, cx, cy);
    }

    [DllImport("user32.dll")]
    public static extern IntPtr ChildWindowFromPointEx(IntPtr hwndParent, POINT pt, uint uFlags);

    [DllImport("user32.dll")]
    public static extern IntPtr WindowFromPoint(POINT Point);

    [DllImport("user32.dll")]
    public static extern bool ScreenToClient(IntPtr hWnd, ref POINT lpPoint);

    [DllImport("user32.dll")]
    public static extern IntPtr GetWindow(IntPtr hWnd, uint uCmd);

    [DllImport("user32.dll")]
    public static extern IntPtr GetForegroundWindow();

    [DllImport("user32.dll")]
    public static extern bool AttachThreadInput(uint idAttach, uint idAttachTo, bool fAttach);

    [DllImport("kernel32.dll")]
    public static extern uint GetCurrentThreadId();

    public static IntPtr ResolveCefInputWindow(IntPtr gameHwnd, IntPtr cefHwndFromLog) {
        if (cefHwndFromLog != IntPtr.Zero && IsWindow(cefHwndFromLog) && IsWindowVisible(cefHwndFromLog)) {
            IntPtr osrFromLog = FindOsrRenderChild(cefHwndFromLog);
            if (osrFromLog != IntPtr.Zero) return osrFromLog;
        }
        if (gameHwnd != IntPtr.Zero) {
            IntPtr ov = FindCefOverlayWindow(gameHwnd);
            if (ov != IntPtr.Zero && ov != gameHwnd && IsWindowVisible(ov)) {
                return ov;
            }
        }
        if (cefHwndFromLog != IntPtr.Zero && IsWindow(cefHwndFromLog) && IsWindowVisible(cefHwndFromLog)) {
            RECT crc;
            if (GetClientRect(cefHwndFromLog, out crc) && (crc.Right - crc.Left) >= 200 && (crc.Bottom - crc.Top) >= 200) {
                return cefHwndFromLog;
            }
        }
        return gameHwnd;
    }

    public static void SendCefVirtualKey(IntPtr targetHwnd, int vk) {
        if (targetHwnd == IntPtr.Zero) return;
        uint sc = MapVirtualKey((uint)vk, 0);
        uint extBit = (vk >= 0x21 && vk <= 0x28) ? 0x01000000u : 0u;
        uint lDown = 1u | (sc << 16) | extBit;
        uint lUp   = 1u | (sc << 16) | extBit | 0xC0000000u;
        PostMessage(targetHwnd, 0x0007, IntPtr.Zero, IntPtr.Zero); // WM_SETFOCUS -> browser_host->SetFocus(true)
        PostMessage(targetHwnd, 0x0100, (IntPtr)vk, (IntPtr)unchecked((int)lDown));
        System.Threading.Thread.Sleep(24);
        PostMessage(targetHwnd, 0x0101, (IntPtr)vk, (IntPtr)unchecked((int)lUp));
    }

    public static bool ClickCefNormalizedPoint(IntPtr gameHwnd, IntPtr cefHwndFromLog, double normX, double normY) {
        IntPtr target = ResolveCefInputWindow(gameHwnd, cefHwndFromLog);
        if (target == IntPtr.Zero) return false;
        RECT rc;
        if (!GetClientRect(target, out rc)) return false;
        int w = rc.Right - rc.Left;
        int h = rc.Bottom - rc.Top;
        if (w <= 20 || h <= 20) return false;
        int cx = Math.Max(2, Math.Min(w - 2, (int)Math.Round(w * normX)));
        int cy = Math.Max(2, Math.Min(h - 2, (int)Math.Round(h * normY)));
        return ClickCefClientPoint(gameHwnd, target, cx, cy);
    }

    public static bool ClickCardPixel(IntPtr gameHwnd, IntPtr cefHwndFromLog, int dxFromCenter, int yFromTop) {
        IntPtr target = ResolveCefInputWindow(gameHwnd, cefHwndFromLog);
        if (target == IntPtr.Zero) return false;
        RECT rc;
        if (!GetClientRect(target, out rc)) return false;
        int w = rc.Right - rc.Left;
        int h = rc.Bottom - rc.Top;
        if (w <= 20 || h <= 20) return false;
        int cx = Math.Max(2, Math.Min(w - 2, (w / 2) + dxFromCenter));
        int cy = Math.Max(2, Math.Min(h - 2, yFromTop));
        return ClickCefClientPoint(gameHwnd, target, cx, cy);
    }

    public static bool ClickCefClientPoint(IntPtr gameHwnd, IntPtr targetHwnd, int clientX, int clientY) {
        if (targetHwnd == IntPtr.Zero) targetHwnd = gameHwnd;
        if (targetHwnd == IntPtr.Zero) return false;

        if (gameHwnd != IntPtr.Zero && IsIconic(gameHwnd)) {
            ShowWindow(gameHwnd, 4); // SW_SHOWNOACTIVATE
            System.Threading.Thread.Sleep(50);
        }

        IntPtr lParam = MakeLParam(clientX, clientY);
        if (IsCefOsrWindow(targetHwnd)) {
            // 100% pure background CEF OSR click: OsrWindowWin::OnMouseEvent forwards WM_MOUSEMOVE / WM_LBUTTONDOWN / WM_LBUTTONUP
            // directly to CefBrowserHost::SendMouseClickEvent without moving cursor or stealing foreground focus!
            PostMessage(targetHwnd, 0x0007, IntPtr.Zero, IntPtr.Zero); // WM_SETFOCUS
            PostMessage(targetHwnd, 0x0200, IntPtr.Zero, lParam);      // WM_MOUSEMOVE
            System.Threading.Thread.Sleep(30);
            PostMessage(targetHwnd, 0x0201, (IntPtr)1, lParam);        // WM_LBUTTONDOWN (MK_LBUTTON)
            System.Threading.Thread.Sleep(55);
            PostMessage(targetHwnd, 0x0202, IntPtr.Zero, lParam);      // WM_LBUTTONUP
            System.Threading.Thread.Sleep(40);
            return true;
        }

        return ClickClientPoint(targetHwnd, clientX, clientY);
    }

    public static bool ScrollCardAtCenter(IntPtr gameHwnd, IntPtr cefHwndFromLog, int wheelDelta) {
        if (wheelDelta == 0) return false;
        IntPtr target = ResolveCefInputWindow(gameHwnd, cefHwndFromLog);
        if (target == IntPtr.Zero) return false;
        RECT rc;
        if (!GetClientRect(target, out rc)) return false;
        int w = rc.Right - rc.Left;
        int h = rc.Bottom - rc.Top;
        if (w <= 20 || h <= 20) return false;

        if (gameHwnd != IntPtr.Zero && IsIconic(gameHwnd)) {
            ShowWindow(gameHwnd, 4); // SW_SHOWNOACTIVATE
            System.Threading.Thread.Sleep(50);
        }

        if (IsCefOsrWindow(target)) {
            // 100% pure background scroll inside .cardContent right padding (40px empty zone),
            // never inside .limTitleContainer (0..50px) so focus leaves <input> and lands on .cardContent.
            int cardW = (w >= 460) ? 460 : (w >= 371 ? (int)(w * 0.95) : w);
            int safeX = (w < 300) ? (w / 2) : Math.Max(4, Math.Min(w - 4, (w / 2) + (cardW / 2) - 18));
            int safeY = Math.Max(60, Math.Min(h - 40, h / 2));
            IntPtr lParamSafe = MakeLParam(safeX, safeY);

            PostMessage(target, 0x0007, IntPtr.Zero, IntPtr.Zero); // WM_SETFOCUS
            PostMessage(target, 0x0200, IntPtr.Zero, lParamSafe);  // WM_MOUSEMOVE
            System.Threading.Thread.Sleep(20);
            PostMessage(target, 0x0201, (IntPtr)1, lParamSafe);    // WM_LBUTTONDOWN
            System.Threading.Thread.Sleep(35);
            PostMessage(target, 0x0202, IntPtr.Zero, lParamSafe);  // WM_LBUTTONUP
            System.Threading.Thread.Sleep(40);

            // Send WM_MOUSEWHEEL (0x020A) with clamped 16-bit delta and screen coordinates
            short clampedDelta = (short)Math.Max(-32768, Math.Min(32767, wheelDelta));
            IntPtr wheelWParam = (IntPtr)(((int)clampedDelta) << 16);
            POINT pt = new POINT { X = w / 2, Y = h / 2 };
            ClientToScreen(target, ref pt);
            IntPtr wheelLParam = MakeLParam(pt.X, pt.Y);
            PostMessage(target, 0x020A, wheelWParam, wheelLParam);
            System.Threading.Thread.Sleep(25);

            // Follow with keyboard scroll inside .cardContent
            int jumpVk  = (wheelDelta < 0) ? 0x23 : 0x24; // VK_END / VK_HOME
            int pageVk  = (wheelDelta < 0) ? 0x22 : 0x21; // VK_NEXT / VK_PRIOR
            int arrowVk = (wheelDelta < 0) ? 0x28 : 0x26; // VK_DOWN / VK_UP
            SendCefVirtualKey(target, jumpVk);
            System.Threading.Thread.Sleep(30);
            for (int p = 0; p < 3; p++) {
                SendCefVirtualKey(target, pageVk);
                System.Threading.Thread.Sleep(30);
            }
            for (int a = 0; a < 6; a++) {
                SendCefVirtualKey(target, arrowVk);
                System.Threading.Thread.Sleep(22);
            }
            return true;
        }

        int cx = w / 2;
        int cy = h / 2;
        IntPtr lParamClient = MakeLParam(cx, cy);
        PostMessage(target, 0x0007, IntPtr.Zero, IntPtr.Zero);
        PostMessage(target, 0x0200, IntPtr.Zero, lParamClient);
        int stepVk = (wheelDelta < 0) ? 0x22 : 0x21;
        for (int s = 0; s < 3; s++) {
            SendCefVirtualKey(target, stepVk);
            System.Threading.Thread.Sleep(30);
        }
        return true;
    }

    private static Bitmap CaptureWindowBackgroundOnly(IntPtr h, int w, int hgt) {
        if (h == IntPtr.Zero || !IsWindow(h) || IsIconic(h) || w <= 20 || hgt <= 20) return null;
        Bitmap bmp = new Bitmap(w, hgt);
        bool ok = false;
        try {
            using (Graphics g = Graphics.FromImage(bmp)) {
                IntPtr hdc = g.GetHdc();
                try { ok = PrintWindow(h, hdc, 3); } // PW_CLIENTONLY | PW_RENDERFULLCONTENT
                finally { g.ReleaseHdc(hdc); }
            }
        } catch { ok = false; }
        if (ok && !IsMostlyBlack(bmp)) return bmp;
        bmp.Dispose();
        return null;
    }

    public static string InspectLoginCardState(IntPtr gameHwnd, IntPtr cefHwndFromLog) {
        const string unavailable = "UNAVAILABLE|UNKNOWN|0|0|0|0|0|0|0|0|0";
        try {
            if (gameHwnd != IntPtr.Zero && IsIconic(gameHwnd)) return unavailable;
            IntPtr target = ResolveCefInputWindow(gameHwnd, cefHwndFromLog);
            if (target == IntPtr.Zero || !IsWindow(target) || IsIconic(target)) return unavailable;

            RECT trc;
            if (!GetClientRect(target, out trc)) return unavailable;
            int tw = trc.Right - trc.Left;
            int th = trc.Bottom - trc.Top;
            if (tw < 200 || th < 200) return unavailable;

            Bitmap bmp = CaptureWindowBackgroundOnly(target, tw, th);
            if (bmp == null) {
                IntPtr[] fallbacks = new IntPtr[] { cefHwndFromLog, gameHwnd };
                for (int f = 0; f < fallbacks.Length; f++) {
                    IntPtr cand = fallbacks[f];
                    if (cand == IntPtr.Zero || cand == target || !IsWindow(cand) || IsIconic(cand)) continue;
                    RECT frc;
                    if (!GetClientRect(cand, out frc)) continue;
                    int fw = frc.Right - frc.Left;
                    int fh = frc.Bottom - frc.Top;
                    if (Math.Abs(fw - tw) <= 4 && Math.Abs(fh - th) <= 4 && fw >= 200 && fh >= 200) {
                        bmp = CaptureWindowBackgroundOnly(cand, fw, fh);
                        if (bmp != null) break;
                    }
                }
            }
            if (bmp == null) return unavailable;

            using (bmp) {
                int w = bmp.Width;
                int h = bmp.Height;
                if (w < 200 || h < 200) return unavailable;

                double scale = (w >= 460) ? 1.0 :
                               (w >= 371 ? (w * 0.95) / 460.0 :
                               (w >= 316 ? 0.9 :
                               (w >= 291 ? 0.8 :
                               (w >= 251 ? 0.7 :
                               (w >= 236 ? 0.66 : 0.56)))));

                byte[] px;
                int stride;
                BitmapData bd = bmp.LockBits(new Rectangle(0, 0, w, h), ImageLockMode.ReadOnly, PixelFormat.Format32bppArgb);
                try {
                    stride = bd.Stride;
                    px = new byte[stride * h];
                    Marshal.Copy(bd.Scan0, px, 0, px.Length);
                } finally {
                    bmp.UnlockBits(bd);
                }

                // 1. Detect white card bounding box around horizontal center (w / 2)
                int centerX = w / 2;
                int minSpanW = Math.Max(100, (int)Math.Round(140.0 * scale));
                var spanY = new List<int>();
                var spanL = new List<int>();
                var spanR = new List<int>();

                for (int y = 0; y < h; y++) {
                    int rowOff = y * stride;
                    int seedX = -1;
                    int cIdx = rowOff + centerX * 4;
                    if (px[cIdx + 2] >= 220 && px[cIdx + 1] >= 220 && px[cIdx] >= 220) {
                        seedX = centerX;
                    }
                    if (seedX < 0) continue;

                    int lx = seedX;
                    int gap = 0;
                    for (int x = seedX - 1; x >= 0; x--) {
                        int idx = rowOff + x * 4;
                        if (px[idx + 2] >= 220 && px[idx + 1] >= 220 && px[idx] >= 220) {
                            lx = x;
                            gap = 0;
                        } else {
                            gap++;
                            if (gap >= 2) break;
                        }
                    }

                    int rx = seedX;
                    gap = 0;
                    for (int x = seedX + 1; x < w; x++) {
                        int idx = rowOff + x * 4;
                        if (px[idx + 2] >= 220 && px[idx + 1] >= 220 && px[idx] >= 220) {
                            rx = x;
                            gap = 0;
                        } else {
                            gap++;
                            if (gap >= 2) break;
                        }
                    }

                    if ((rx - lx + 1) >= minSpanW && lx <= centerX && rx >= centerX) {
                        spanY.Add(y);
                        spanL.Add(lx);
                        spanR.Add(rx);
                    }
                }

                if (spanY.Count < 4) return unavailable;

                // Pick the largest vertical cluster of spanning white rows so external bright HUD pixels cannot skew bounds
                int bestStart = 0, bestEnd = 0;
                int curStart = 0;
                for (int i = 1; i <= spanY.Count; i++) {
                    if (i == spanY.Count || (spanY[i] - spanY[i - 1]) > 24) {
                        if ((i - 1 - curStart) > (bestEnd - bestStart)) {
                            bestStart = curStart;
                            bestEnd = i - 1;
                        }
                        curStart = i;
                    }
                }

                int clusterCount = bestEnd - bestStart + 1;
                if (clusterCount < 4) return unavailable;

                int maxClusterSpan = 0;
                for (int i = bestStart; i <= bestEnd; i++) {
                    int sw = spanR[i] - spanL[i] + 1;
                    if (sw > maxClusterSpan) maxClusterSpan = sw;
                }
                int widthFloor = (int)(maxClusterSpan * 0.85);
                var filtL = new List<int>();
                var filtR = new List<int>();
                for (int i = bestStart; i <= bestEnd; i++) {
                    if ((spanR[i] - spanL[i] + 1) >= widthFloor) {
                        filtL.Add(spanL[i]);
                        filtR.Add(spanR[i]);
                    }
                }
                if (filtL.Count == 0) return unavailable;
                filtL.Sort();
                filtR.Sort();
                int cardLeft = filtL[filtL.Count / 2];
                int cardRight = filtR[filtR.Count / 2];
                if ((cardRight - cardLeft) <= 100) return unavailable;

                int cardCenterX = (cardLeft + cardRight) / 2;
                double effScale = (cardRight - cardLeft) / 460.0;

                // Determine cardTop and cardBottom by walking outward from the cluster bounds using white card margin/coverage
                int marginW = Math.Max(6, (int)Math.Round(28.0 * effScale));
                int cardTop = spanY[bestStart];
                int missStreak = 0;
                for (int y = cardTop - 1; y >= 0; y--) {
                    int rowOff = y * stride;
                    int whiteCnt = 0, totalCnt = 0;
                    int lHits = 0, rHits = 0;
                    int rBoundL = Math.Min(cardRight, cardLeft + marginW);
                    int lBoundR = Math.Max(cardLeft, cardRight - marginW);
                    for (int x = cardLeft; x <= cardRight; x += 2) {
                        int idx = rowOff + x * 4;
                        bool isW = (px[idx + 2] >= 220 && px[idx + 1] >= 220 && px[idx] >= 220);
                        if (isW) {
                            whiteCnt++;
                            if (x <= rBoundL) lHits++;
                            if (x >= lBoundR) rHits++;
                        }
                        totalCnt++;
                    }
                    bool inCard = (totalCnt > 0 && ((whiteCnt * 100 / totalCnt) >= 30 || (lHits >= 2 && rHits >= 2)));
                    if (inCard) {
                        cardTop = y;
                        missStreak = 0;
                    } else {
                        missStreak++;
                        if (missStreak >= 3) break;
                    }
                }

                int cardBottom = spanY[bestEnd];
                missStreak = 0;
                for (int y = cardBottom + 1; y < h; y++) {
                    int rowOff = y * stride;
                    int whiteCnt = 0, totalCnt = 0;
                    int lHits = 0, rHits = 0;
                    int rBoundL = Math.Min(cardRight, cardLeft + marginW);
                    int lBoundR = Math.Max(cardLeft, cardRight - marginW);
                    for (int x = cardLeft; x <= cardRight; x += 2) {
                        int idx = rowOff + x * 4;
                        bool isW = (px[idx + 2] >= 220 && px[idx + 1] >= 220 && px[idx] >= 220);
                        if (isW) {
                            whiteCnt++;
                            if (x <= rBoundL) lHits++;
                            if (x >= lBoundR) rHits++;
                        }
                        totalCnt++;
                    }
                    bool inCard = (totalCnt > 0 && ((whiteCnt * 100 / totalCnt) >= 30 || (lHits >= 2 && rHits >= 2)));
                    if (inCard) {
                        cardBottom = y;
                        missStreak = 0;
                    } else {
                        missStreak++;
                        if (missStreak >= 3) break;
                    }
                }

                if ((cardBottom - cardTop) <= 100) return unavailable;

                // 2. Scan upper card band for active tab red underline (#d32f2f)
                int upperStart = Math.Max(0, cardTop + (int)Math.Round(52.0 * effScale));
                int upperEnd   = Math.Min(h - 1, cardTop + (int)Math.Round(255.0 * effScale));
                double minTabDx = 40.0 * effScale;
                double maxTabDx = 145.0 * effScale;
                int minUnderlineW = Math.Max(10, (int)Math.Round(14.0 * Math.Min(1.0, effScale)));
                int maxUnderlineW = Math.Max(60, (int)Math.Round(60.0 * Math.Max(1.0, effScale)));
                int maxUnderlineH = Math.Max(4, (int)Math.Round(4.0 * effScale));

                var ulMinY = new List<int>();
                var ulMaxY = new List<int>();
                var ulSumX = new List<double>();
                var ulSumW = new List<double>();
                var ulRows = new List<int>();

                for (int y = upperStart; y <= upperEnd; y++) {
                    int rowOff = y * stride;
                    int x = cardLeft;
                    while (x <= cardRight) {
                        int idx = rowOff + x * 4;
                        int r = px[idx + 2], g = px[idx + 1], b = px[idx];
                        if (r >= 175 && g <= 95 && b <= 95 && (r - g) >= 80) {
                            int runStart = x;
                            while (x + 1 <= cardRight) {
                                int nIdx = rowOff + (x + 1) * 4;
                                int nr = px[nIdx + 2], ng = px[nIdx + 1], nb = px[nIdx];
                                if (nr >= 175 && ng <= 95 && nb <= 95 && (nr - ng) >= 80) {
                                    x++;
                                } else {
                                    break;
                                }
                            }
                            int runEnd = x;
                            int runLen = runEnd - runStart + 1;
                            if (runLen >= minUnderlineW && runLen <= maxUnderlineW) {
                                double rCenterX = (runStart + runEnd) * 0.5;
                                double dxAbs = Math.Abs(rCenterX - cardCenterX);
                                if (dxAbs >= minTabDx && dxAbs <= maxTabDx) {
                                    int matched = -1;
                                    for (int c = ulRows.Count - 1; c >= 0; c--) {
                                        if ((y - ulMaxY[c]) <= 1) {
                                            double avgX = ulSumX[c] / ulRows[c];
                                            if (Math.Abs(avgX - rCenterX) <= 8.0 * effScale) {
                                                matched = c;
                                                break;
                                            }
                                        }
                                    }
                                    if (matched >= 0) {
                                        ulMaxY[matched] = y;
                                        ulSumX[matched] += rCenterX;
                                        ulSumW[matched] += runLen;
                                        ulRows[matched] += 1;
                                    } else {
                                        ulMinY.Add(y);
                                        ulMaxY.Add(y);
                                        ulSumX.Add(rCenterX);
                                        ulSumW.Add(runLen);
                                        ulRows.Add(1);
                                    }
                                }
                            }
                        }
                        x++;
                    }
                }

                bool foundUnderline = false;
                double bestUlCenterX = 0.0;
                double bestUlCenterY = 0.0;
                double bestScore = double.MaxValue;
                double targetUlW = 32.0 * effScale;

                for (int c = 0; c < ulRows.Count; c++) {
                    int ch = ulMaxY[c] - ulMinY[c] + 1;
                    if (ch >= 1 && ch <= maxUnderlineH) {
                        double avgW = ulSumW[c] / ulRows[c];
                        double score = Math.Abs(avgW - targetUlW);
                        if (!foundUnderline || score < bestScore) {
                            foundUnderline = true;
                            bestScore = score;
                            bestUlCenterX = ulSumX[c] / ulRows[c];
                            bestUlCenterY = (ulMinY[c] + ulMaxY[c]) * 0.5;
                        }
                    }
                }

                string activeTab = "UNKNOWN";
                int passTabDx = (int)Math.Round(95.0 * effScale);
                int passTabY = 0;
                if (foundUnderline) {
                    if (bestUlCenterX < cardCenterX) {
                        activeTab = "CODE_LOGIN";
                    } else if (bestUlCenterX > cardCenterX) {
                        activeTab = "PASS_LOGIN";
                    }
                    passTabDx = (int)Math.Round(Math.Abs(bestUlCenterX - cardCenterX));
                    passTabY = Math.Max(0, (int)Math.Round(bestUlCenterY) - (int)Math.Round(10.0 * effScale));
                }

                // 3. Scan lower card band for primary solid red [Start] button
                int lowerStart = Math.Max(0, cardTop + (int)Math.Round(250.0 * effScale));
                int lowerEnd   = Math.Min(h - 1, cardBottom);
                int minBtnW = Math.Max(40, (int)(140.0 * effScale));
                int minBtnH = Math.Max(10, (int)(26.0 * effScale));

                int submitY = 0;
                int btnCurTop = -1, btnCurBottom = -1;
                int btnMaxRunInCluster = 0;
                int bestBtnSpan = 0;

                for (int y = lowerStart; y <= lowerEnd; y++) {
                    int rowOff = y * stride;
                    int redTotal = 0;
                    int maxRedRun = 0;
                    int curRedRun = 0;
                    for (int x = cardLeft; x <= cardRight; x++) {
                        int idx = rowOff + x * 4;
                        int r = px[idx + 2], g = px[idx + 1], b = px[idx];
                        if (r >= 175 && g <= 95 && b <= 95 && (r - g) >= 80) {
                            redTotal++;
                            curRedRun++;
                            if (curRedRun > maxRedRun) maxRedRun = curRedRun;
                        } else {
                            curRedRun = 0;
                        }
                    }
                    bool isBtnRow = (redTotal >= minBtnW && maxRedRun >= (minBtnW / 3));
                    if (isBtnRow) {
                        if (btnCurTop < 0) {
                            btnCurTop = y;
                            btnMaxRunInCluster = maxRedRun;
                        } else if (maxRedRun > btnMaxRunInCluster) {
                            btnMaxRunInCluster = maxRedRun;
                        }
                        btnCurBottom = y;
                    } else if (btnCurTop >= 0) {
                        int ch = btnCurBottom - btnCurTop + 1;
                        if (ch >= minBtnH && btnMaxRunInCluster >= minBtnW && ch > bestBtnSpan) {
                            bestBtnSpan = ch;
                            submitY = (btnCurTop + btnCurBottom) / 2;
                        }
                        btnCurTop = -1;
                        btnCurBottom = -1;
                        btnMaxRunInCluster = 0;
                    }
                }
                if (btnCurTop >= 0) {
                    int ch = btnCurBottom - btnCurTop + 1;
                    if (ch >= minBtnH && btnMaxRunInCluster >= minBtnW && ch > bestBtnSpan) {
                        bestBtnSpan = ch;
                        submitY = (btnCurTop + btnCurBottom) / 2;
                    }
                }

                return "DETECTED|" + activeTab + "|" + cardLeft + "|" + cardTop + "|" + cardRight + "|" + cardBottom + "|" + passTabDx + "|" + passTabY + "|" + submitY + "|" + w + "|" + h;
            }
        } catch {
            return unavailable;
        }
    }

    public static void SendTextToWindow(IntPtr gameHwnd, IntPtr cefHwndFromLog, string text) {
        if (string.IsNullOrEmpty(text)) return;
        if (gameHwnd != IntPtr.Zero && IsIconic(gameHwnd)) {
            ShowWindow(gameHwnd, 4); // SW_SHOWNOACTIVATE
            System.Threading.Thread.Sleep(50);
        }
        IntPtr target = ResolveCefInputWindow(gameHwnd, cefHwndFromLog);
        if (target == IntPtr.Zero || !IsWindow(target)) return;
        RECT rc;
        if (!GetClientRect(target, out rc) || (rc.Right - rc.Left) < 200 || (rc.Bottom - rc.Top) < 200) return;

        PostMessage(target, 0x0007, IntPtr.Zero, IntPtr.Zero); // WM_SETFOCUS
        System.Threading.Thread.Sleep(18);

        uint scEnd = MapVirtualKey(0x23, 0);
        PostMessage(target, 0x0100, (IntPtr)0x23, (IntPtr)unchecked((int)(1u | (scEnd << 16) | 0x01000000u)));
        PostMessage(target, 0x0101, (IntPtr)0x23, (IntPtr)unchecked((int)(1u | (scEnd << 16) | 0xC1000000u)));

        uint scBack = MapVirtualKey(0x08, 0);
        IntPtr lBackDown = (IntPtr)unchecked((int)(1u | (scBack << 16)));
        IntPtr lBackUp   = (IntPtr)unchecked((int)(1u | (scBack << 16) | 0xC0000000u));
        for (int i = 0; i < 32; i++) {
            PostMessage(target, 0x0100, (IntPtr)0x08, lBackDown);
            PostMessage(target, 0x0101, (IntPtr)0x08, lBackUp);
            System.Threading.Thread.Sleep(2);
        }

        uint scHome = MapVirtualKey(0x24, 0);
        PostMessage(target, 0x0100, (IntPtr)0x24, (IntPtr)unchecked((int)(1u | (scHome << 16) | 0x01000000u)));
        PostMessage(target, 0x0101, (IntPtr)0x24, (IntPtr)unchecked((int)(1u | (scHome << 16) | 0xC1000000u)));

        uint scDel = MapVirtualKey(0x2E, 0);
        IntPtr lDelDown = (IntPtr)unchecked((int)(1u | (scDel << 16) | 0x01000000u));
        IntPtr lDelUp   = (IntPtr)unchecked((int)(1u | (scDel << 16) | 0xC1000000u));
        for (int i = 0; i < 16; i++) {
            PostMessage(target, 0x0100, (IntPtr)0x2E, lDelDown);
            PostMessage(target, 0x0101, (IntPtr)0x2E, lDelUp);
            System.Threading.Thread.Sleep(2);
        }

        System.Threading.Thread.Sleep(35);
        foreach (char ch in text) {
            PostMessage(target, 0x0102, (IntPtr)(int)ch, (IntPtr)1); // WM_CHAR
            System.Threading.Thread.Sleep(8);
        }
    }

    static IntPtr MakeLParam(int x, int y) {
        return (IntPtr)((y << 16) | (x & 0xFFFF));
    }

    public static bool ClickClientPoint(IntPtr hWnd, int clientX, int clientY) {
        if (hWnd == IntPtr.Zero) return false;
        IntPtr lParam = MakeLParam(clientX, clientY);

        if (UseBackgroundInput) {
            // Pure window messages: the real mouse cursor is NOT moved and
            // the game window is NOT brought to the foreground.
            PostMessage(hWnd, 0x0006, (IntPtr)1, IntPtr.Zero);      // WM_ACTIVATE (WA_ACTIVE)
            PostMessage(hWnd, 0x0200, IntPtr.Zero, lParam);         // WM_MOUSEMOVE
            System.Threading.Thread.Sleep(50);
            PostMessage(hWnd, 0x0201, (IntPtr)1, lParam);           // WM_LBUTTONDOWN
            System.Threading.Thread.Sleep(75);
            PostMessage(hWnd, 0x0200, (IntPtr)1, lParam);           // WM_MOUSEMOVE (button held)
            PostMessage(hWnd, 0x0202, IntPtr.Zero, lParam);         // WM_LBUTTONUP
            System.Threading.Thread.Sleep(60);
            return true;
        }

        // Hardware fallback (moves the real cursor)
        POINT pt = new POINT { X = 0, Y = 0 };
        ClientToScreen(hWnd, ref pt);
        int screenX = pt.X + clientX;
        int screenY = pt.Y + clientY;

        POINT oldPt;
        GetCursorPos(out oldPt);
        SetForegroundWindow(hWnd);
        System.Threading.Thread.Sleep(45);
        SetCursorPos(screenX, screenY);
        mouse_event(0x0001, 0, 0, 0, UIntPtr.Zero);
        System.Threading.Thread.Sleep(65);
        mouse_event(0x0002, 0, 0, 0, UIntPtr.Zero);
        System.Threading.Thread.Sleep(70);
        mouse_event(0x0004, 0, 0, 0, UIntPtr.Zero);
        System.Threading.Thread.Sleep(85);
        SetCursorPos(oldPt.X, oldPt.Y);
        return true;
    }

    public static void SendKey(IntPtr hWnd, int vk) {
        if (hWnd == IntPtr.Zero) return;
        uint sc = MapVirtualKey((uint)vk, 0);
        uint lDown = 1u | (sc << 16);
        uint lUp   = 1u | (sc << 16) | 0xC0000000u;
        PostMessage(hWnd, 0x0006, (IntPtr)1, IntPtr.Zero);
        PostMessage(hWnd, 0x0100, (IntPtr)vk, (IntPtr)unchecked((int)lDown));
        System.Threading.Thread.Sleep(45);
        PostMessage(hWnd, 0x0101, (IntPtr)vk, (IntPtr)unchecked((int)lUp));
    }

    public static void SendEscapeKey(IntPtr hWnd) { SendKey(hWnd, 0x1B); }
    public static void SendSpaceKey(IntPtr hWnd)  { SendKey(hWnd, 0x20); }
    public static void SendScoutCampKey(IntPtr hWnd) { SendKey(hWnd, 0x49); }

    public static bool ZoomAtClientPoint(IntPtr hWnd, int clientX, int clientY, int wheelSteps) {
        if (hWnd == IntPtr.Zero || wheelSteps == 0) return false;
        POINT pt = new POINT { X = 0, Y = 0 };
        ClientToScreen(hWnd, ref pt);
        int screenX = pt.X + clientX;
        int screenY = pt.Y + clientY;

        POINT oldPt;
        GetCursorPos(out oldPt);
        SetForegroundWindow(hWnd);
        System.Threading.Thread.Sleep(40);
        SetCursorPos(screenX, screenY);
        IntPtr lParamClient = MakeLParam(clientX, clientY);
        IntPtr lParamScreen = MakeLParam(screenX, screenY);
        PostMessage(hWnd, 0x0200, IntPtr.Zero, lParamClient);
        System.Threading.Thread.Sleep(45);

        int count = Math.Abs(wheelSteps);
        int delta = (wheelSteps > 0) ? 120 : -120;
        IntPtr wParam = (IntPtr)(delta << 16);
        for (int i = 0; i < count; i++) {
            mouse_event(0x0800, 0, 0, unchecked((uint)delta), UIntPtr.Zero);
            PostMessage(hWnd, 0x020A, wParam, lParamScreen);
            System.Threading.Thread.Sleep(55);
        }
        System.Threading.Thread.Sleep(60);
        SetCursorPos(oldPt.X, oldPt.Y);
        return true;
    }

    public static bool DragClientMap(IntPtr hWnd, int fromX, int fromY, int toX, int toY) {
        if (hWnd == IntPtr.Zero) return false;
        POINT pt = new POINT { X = 0, Y = 0 };
        ClientToScreen(hWnd, ref pt);

        POINT oldPt;
        GetCursorPos(out oldPt);
        SetForegroundWindow(hWnd);
        System.Threading.Thread.Sleep(35);

        int sx0 = pt.X + fromX, sy0 = pt.Y + fromY;
        SetCursorPos(sx0, sy0);
        PostMessage(hWnd, 0x0200, IntPtr.Zero, MakeLParam(fromX, fromY));
        System.Threading.Thread.Sleep(40);
        mouse_event(0x0002, 0, 0, 0, UIntPtr.Zero);
        PostMessage(hWnd, 0x0201, (IntPtr)1, MakeLParam(fromX, fromY));
        System.Threading.Thread.Sleep(45);

        int steps = 6;
        for (int i = 1; i <= steps; i++) {
            int cx = fromX + (toX - fromX) * i / steps;
            int cy = fromY + (toY - fromY) * i / steps;
            SetCursorPos(pt.X + cx, pt.Y + cy);
            mouse_event(0x0001, 0, 0, 0, UIntPtr.Zero);
            PostMessage(hWnd, 0x0200, (IntPtr)1, MakeLParam(cx, cy));
            System.Threading.Thread.Sleep(25);
        }

        mouse_event(0x0004, 0, 0, 0, UIntPtr.Zero);
        PostMessage(hWnd, 0x0202, IntPtr.Zero, MakeLParam(toX, toY));
        System.Threading.Thread.Sleep(65);
        SetCursorPos(oldPt.X, oldPt.Y);
        return true;
    }

    public static byte[] ReadFileBytesShared(string path) {
        if (string.IsNullOrEmpty(path) || !System.IO.File.Exists(path)) return new byte[0];
        try {
            using (var fs = new System.IO.FileStream(path, System.IO.FileMode.Open, System.IO.FileAccess.Read, System.IO.FileShare.ReadWrite | System.IO.FileShare.Delete)) {
                byte[] buf = new byte[fs.Length];
                int read = 0;
                while (read < buf.Length) {
                    int n = fs.Read(buf, read, buf.Length - read);
                    if (n <= 0) break;
                    read += n;
                }
                return buf;
            }
        } catch {
            return new byte[0];
        }
    }

    public static string[] ReadFileTailLinesShared(string path, int maxLines) {
        if (string.IsNullOrEmpty(path) || !System.IO.File.Exists(path) || maxLines <= 0) return new string[0];
        try {
            using (var fs = new System.IO.FileStream(path, System.IO.FileMode.Open, System.IO.FileAccess.Read, System.IO.FileShare.ReadWrite | System.IO.FileShare.Delete)) {
                long len = fs.Length;
                long seekPos = Math.Max(0L, len - (long)maxLines * 768L);
                fs.Seek(seekPos, System.IO.SeekOrigin.Begin);
                using (var sr = new System.IO.StreamReader(fs, Encoding.UTF8)) {
                    if (seekPos > 0) sr.ReadLine();
                    var list = new List<string>();
                    string line;
                    while ((line = sr.ReadLine()) != null) {
                        list.Add(line);
                    }
                    if (list.Count > maxLines) {
                        return list.GetRange(list.Count - maxLines, maxLines).ToArray();
                    }
                    return list.ToArray();
                }
            }
        } catch {
            return new string[0];
        }
    }

    public static string GetFileStampFast(string path) {
        try {
            if (string.IsNullOrEmpty(path) || !System.IO.File.Exists(path)) return "0";
            var fi = new System.IO.FileInfo(path);
            long liveLen = fi.Length;
            try {
                using (var fs = new System.IO.FileStream(path, System.IO.FileMode.Open, System.IO.FileAccess.Read, System.IO.FileShare.ReadWrite | System.IO.FileShare.Delete)) {
                    liveLen = fs.Length;
                }
            } catch {}
            return fi.LastWriteTimeUtc.Ticks.ToString() + "_" + liveLen.ToString();
        } catch {
            return "0";
        }
    }

    public static string GetDirStampFast(string path) {
        try {
            var di = new System.IO.DirectoryInfo(path);
            if (!di.Exists) return "0";
            return di.LastWriteTimeUtc.Ticks.ToString();
        } catch {
            return "0";
        }
    }

    public static double ReadBeDouble(byte[] bytes, int offset) {
        if (bytes == null || offset + 8 > bytes.Length) return 0.0;
        byte[] b = new byte[8];
        for (int k = 0; k < 8; k++) b[k] = bytes[offset + 7 - k];
        return BitConverter.ToDouble(b, 0);
    }

    public static System.Collections.Hashtable ParseSaveKeyValuesFast(string filePath) {
        var res = new System.Collections.Hashtable();
        byte[] bytes = ReadFileBytesShared(filePath);
        if (bytes == null || bytes.Length < 7) return res;
        int n = bytes.Length;
        int i = 0;
        while (i < n - 6) {
            if (bytes[i] == 0x04) {
                int len = BitConverter.ToInt32(bytes, i + 1);
                if (len > 0 && len < 128 && (i + 5 + len) < n) {
                    bool validKey = true;
                    for (int k = 0; k < len; k++) {
                        byte bVal = bytes[i + 5 + k];
                        if (bVal < 32 || bVal > 126) { validKey = false; break; }
                    }
                    if (validKey) {
                        string key = Encoding.UTF8.GetString(bytes, i + 5, len);
                        int valPos = i + 5 + len;
                        byte valType = bytes[valPos];
                        if (valType == 0x04 && (valPos + 5) <= n) {
                            int vLen = BitConverter.ToInt32(bytes, valPos + 1);
                            if (vLen >= 0 && vLen < 4000 && (valPos + 5 + vLen) <= n) {
                                res[key] = Encoding.UTF8.GetString(bytes, valPos + 5, vLen);
                                i = valPos + 5 + vLen;
                                continue;
                            }
                        } else if (valType == 0x03 && (valPos + 9) <= n) {
                            res[key] = ReadBeDouble(bytes, valPos + 1);
                            i = valPos + 9;
                            continue;
                        } else if (valType == 0x01 && (valPos + 2) <= n) {
                            res[key] = (bytes[valPos + 1] != 0);
                            i = valPos + 2;
                            continue;
                        }
                    }
                }
            }
            i++;
        }
        return res;
    }

    public static int[] DecodeHeroIdsFast(string filePath) {
        byte[] bytes = ReadFileBytesShared(filePath);
        if (bytes == null || bytes.Length < 9) return new int[0];
        var set = new HashSet<int>();
        var list = new List<int>();
        for (int i = 0; i < bytes.Length - 8; i++) {
            if (bytes[i] == 0x03) {
                double d = ReadBeDouble(bytes, i + 1);
                if (d >= 1.0 && d <= 2000.0 && Math.Floor(d) == d) {
                    int id = (int)d;
                    if (set.Add(id)) list.Add(id);
                }
                i += 8;
            }
        }
        return list.ToArray();
    }

    public static int CountQueueEntriesFast(string filePath) {
        byte[] bytes = ReadFileBytesShared(filePath);
        if (bytes == null || bytes.Length < 9) return 0;
        int cnt = 0;
        for (int i = 0; i < bytes.Length - 8; i++) {
            if (bytes[i] == 0x03) { cnt++; i += 8; }
        }
        return cnt;
    }

    public static byte[] SignRoKSaveBytes(byte[] data) {
        if (data == null || data.Length < 10 || data[0] != 0xFF) return data;
        byte[] res = (byte[])data.Clone();
        unchecked {
            ulong h = 5381UL;
            for (int i = 0; i < res.Length; i++) {
                byte b = (i >= 1 && i <= 8) ? (byte)0 : res[i];
                h = h * 33UL + b;
            }
            byte[] hb = BitConverter.GetBytes(h);
            Array.Copy(hb, 0, res, 1, 8);
        }
        return res;
    }

    public static byte[] BuildStayAfterBattleSaveBytes(bool stayBattle, bool stayFog) {
        byte[] raw = new byte[73] {
            0xFF, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x05,
            0x04, 0x0F, 0x00, 0x00, 0x00, 0x73, 0x74, 0x61, 0x79, 0x41, 0x66, 0x74, 0x65, 0x72, 0x42, 0x61, 0x74, 0x74, 0x6C, 0x65,
            0x03, (byte)(stayBattle ? 0x3F : 0x00), (byte)(stayBattle ? 0xF0 : 0x00), 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
            0x04, 0x13, 0x00, 0x00, 0x00, 0x73, 0x74, 0x61, 0x79, 0x41, 0x66, 0x74, 0x65, 0x72, 0x46, 0x6F, 0x67, 0x45, 0x78, 0x70, 0x6C, 0x6F, 0x72, 0x65,
            0x03, (byte)(stayFog ? 0x3F : 0x00), (byte)(stayFog ? 0xF0 : 0x00), 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
            0xFF
        };
        return SignRoKSaveBytes(raw);
    }

    public static byte[] BuildScoutQueueManagementBytes() {
        // Sets QueueType.Scout (10.0 = 0x4024...) = true (01 01), and collapses 1..9 = false (01 00)
        // so that in QueueMgmtList_Left, the Scout rows are always expanded at the very top!
        byte[] raw = new byte[136] {
            0xFF, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x05,
            0x04, 0x08, 0x00, 0x00, 0x00, 0x76, 0x69, 0x65, 0x77, 0x44, 0x61, 0x74, 0x61, 0x05,
            0x03, 0x40, 0x1C, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x01, 0x00, // 7 = Formation (collapsed)
            0x03, 0x3F, 0xF0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x01, 0x00, // 1 = Training (collapsed)
            0x03, 0x40, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x01, 0x00, // 2 = Heal (collapsed)
            0x03, 0x40, 0x10, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x01, 0x00, // 4 = Research (collapsed)
            0x03, 0x40, 0x20, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x01, 0x00, // 8 = CrystalTech (collapsed)
            0x03, 0x40, 0x22, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x01, 0x00, // 9 = CrystalFactory (collapsed)
            0x03, 0x40, 0x14, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x01, 0x00, // 5 = Donation (collapsed)
            0x03, 0x40, 0x24, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x01, 0x01, // 10 = Scout (EXPANDED!)
            0x03, 0x40, 0x08, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x01, 0x00, // 3 = Building (collapsed)
            0x03, 0x40, 0x18, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x01, 0x00, // 6 = Material (collapsed)
            0xFF, 0xFF
        };
        return SignRoKSaveBytes(raw);
    }

    public static bool ClickQueueMgmtButton(IntPtr hWnd) {
        if (hWnd == IntPtr.Zero) return false;
        RECT rc;
        if (!GetClientRect(hWnd, out rc)) return false;
        int w = rc.Right - rc.Left;
        int h = rc.Bottom - rc.Top;
        if (w < 200 || h < 150) return false;
        // Btn_QueueMgmt on middle-left HUD (above Quest panel)
        return ClickClientPoint(hWnd, (int)(w * 0.022), (int)(h * 0.255));
    }

    public static bool ClickCityMapSwitchButton(IntPtr hWnd) {
        if (hWnd == IntPtr.Zero) return false;
        RECT rc;
        if (!GetClientRect(hWnd, out rc)) return false;
        int w = rc.Right - rc.Left;
        int h = rc.Bottom - rc.Top;
        if (w < 200 || h < 150) return false;
        // Bottom-left City/World Map switch button
        return ClickClientPoint(hWnd, (int)(w * 0.052), (int)(h * 0.915));
    }

    static bool IsMostlyBlack(Bitmap bmp) {
        int dark = 0, total = 0;
        for (int y = 5; y < bmp.Height; y += Math.Max(1, bmp.Height / 12)) {
            for (int x = 5; x < bmp.Width; x += Math.Max(1, bmp.Width / 12)) {
                Color c = bmp.GetPixel(x, y);
                if (c.R + c.G + c.B < 18) dark++;
                total++;
            }
        }
        return total == 0 || dark * 100 / total >= 95;
    }

    // Returns null when the window cannot be captured in background mode.
    public static Bitmap CaptureClient(IntPtr hWnd, int w, int h) {
        Bitmap bmp = new Bitmap(w, h);
        bool ok = false;
        try {
            using (Graphics g = Graphics.FromImage(bmp)) {
                IntPtr hdc = g.GetHdc();
                try { ok = PrintWindow(hWnd, hdc, 3); }      // PW_CLIENTONLY | PW_RENDERFULLCONTENT
                finally { g.ReleaseHdc(hdc); }
            }
        } catch { ok = false; }
        if (ok && !IsMostlyBlack(bmp)) return bmp;

        if (UseBackgroundInput) {
            bmp.Dispose();
            return null;
        }
        POINT pt = new POINT { X = 0, Y = 0 };
        ClientToScreen(hWnd, ref pt);
        using (Graphics g2 = Graphics.FromImage(bmp)) {
            g2.CopyFromScreen(pt.X, pt.Y, 0, 0, new Size(w, h));
        }
        return bmp;
    }

    // Result formats:
    //   DISPATCH_BTN|x|y|idleCount
    //   EXPLORE_BTN|x|y|1
    //   FOG_PATCH|x|y|count|x1,y1;x2,y2;...   (sorted nearest -> farthest from screen center = own city)
    //   CAPTURE_FAIL|0|0|0
    //   NONE|0|0|0
    public static string ScanGameClientForScout(IntPtr hWnd, int stepIndex) {
        if (hWnd == IntPtr.Zero) return "NONE|0|0|0";
        if (IsIconic(hWnd)) return "MINIMIZED|0|0|0";
        RECT rc;
        if (!GetClientRect(hWnd, out rc)) return "NONE|0|0|0";
        int w = rc.Right - rc.Left;
        int h = rc.Bottom - rc.Top;
        if (w < 200 || h < 150) return "NONE|0|0|0";

        try {
            Bitmap bmp = CaptureClient(hWnd, w, h);
            if (bmp == null) return "CAPTURE_FAIL|0|0|0";
            using (bmp) {
                // 1. <Trai Trinh Sat> dispatch panel: count every idle scout button (1..3)
                var btnClusters = new List<POINT>();
                int curSumX = 0, curSumY = 0, curRows = 0, lastRowY = -100;
                for (int y = (int)(h * 0.24); y < (int)(h * 0.92); y += 2) {
                    int run = 0, rowX = 0;
                    for (int x = (int)(w * 0.58); x < (int)(w * 0.95); x += 2) {
                        Color c = bmp.GetPixel(x, y);
                        bool isOrange = (c.R >= 235 && c.G >= 150 && c.G <= 205 && c.B <= 28);
                        bool isCyan   = (c.R <= 55  && c.G >= 145 && c.G <= 215 && c.B >= 210);
                        if (isOrange || isCyan) { run++; rowX += x; }
                    }
                    if (run >= 11) {
                        if (lastRowY > 0 && (y - lastRowY) > 24) {
                            if (curRows >= 3) btnClusters.Add(new POINT { X = curSumX / curRows, Y = curSumY / curRows });
                            curSumX = 0; curSumY = 0; curRows = 0;
                        }
                        curSumX += (rowX / run);
                        curSumY += y;
                        curRows++;
                        lastRowY = y;
                    }
                }
                if (curRows >= 3) btnClusters.Add(new POINT { X = curSumX / curRows, Y = curSumY / curRows });
                if (btnClusters.Count > 0) {
                    POINT topBtn = btnClusters[0];
                    return string.Format("DISPATCH_BTN|{0}|{1}|{2}", topBtn.X, topBtn.Y, btnClusters.Count);
                }

                // 2. Orange [Tham do] button on the fog popup card or CityUIScoutsManagement
                int cSumX = 0, cSumY = 0, cRows = 0;
                for (int y = (int)(h * 0.25); y < (int)(h * 0.90); y += 2) {
                    int run = 0, rowX = 0;
                    for (int x = (int)(w * 0.18); x < (int)(w * 0.80); x += 2) {
                        Color c = bmp.GetPixel(x, y);
                        if (c.R >= 238 && c.G >= 150 && c.G <= 205 && c.B <= 25) { run++; rowX += x; }
                    }
                    if (run >= 11) { cSumX += (rowX / run); cSumY += y; cRows++; }
                }
                if (cRows >= 4) {
                    return string.Format("EXPLORE_BTN|{0}|{1}|1", cSumX / cRows, cSumY / cRows);
                }

                // 3. Fog cloud patches, sorted by distance from the screen center
                //    (skipping HUD panels at top-left Filter box, top-right minimap, bottom-left & bottom-right buttons).
                int cx = w / 2, cy = (int)(h * 0.48);
                var fogPts = new List<POINT>();
                for (int y = (int)(h * 0.14); y < (int)(h * 0.80); y += 22) {
                    for (int x = (int)(w * 0.10); x < (int)(w * 0.88); x += 24) {
                        // skip top-left Strategic Filter ("Loc") panel & avatar bar
                        if (x < w * 0.16 && y < h * 0.50) continue;
                        // skip top-right minimap
                        if (x > w * 0.78 && y < h * 0.28) continue;
                        // skip bottom-left HUD buttons
                        if (x < w * 0.22 && y > h * 0.74) continue;
                        // skip bottom-right UI badges (22 KM / mail / map buttons)
                        if (x > w * 0.62 && y > h * 0.70) continue;
                        int score = 0;
                        for (int dy = -8; dy <= 8; dy += 4) {
                            for (int dx = -8; dx <= 8; dx += 4) {
                                Color c = bmp.GetPixel(x + dx, y + dy);
                                if (c.R >= 190 && c.R <= 232 && c.G >= 216 && c.G <= 248 && c.B >= 232 && c.B > c.G) score++;
                            }
                        }
                        if (score >= 16) fogPts.Add(new POINT { X = x, Y = y });
                    }
                }
                if (fogPts.Count > 0) {
                    fogPts.Sort((a, b) => {
                        long da = (long)(a.X - cx) * (a.X - cx) + (long)(a.Y - cy) * (a.Y - cy);
                        long db = (long)(b.X - cx) * (b.X - cx) + (long)(b.Y - cy) * (b.Y - cy);
                        return da.CompareTo(db);
                    });
                    var sb = new StringBuilder();
                    int lim = Math.Min(40, fogPts.Count);
                    for (int i = 0; i < lim; i++) {
                        if (i > 0) sb.Append(';');
                        sb.Append(fogPts[i].X).Append(',').Append(fogPts[i].Y);
                    }
                    return string.Format("FOG_PATCH|{0}|{1}|{2}|{3}", fogPts[0].X, fogPts[0].Y, fogPts.Count, sb.ToString());
                }
            }
        } catch {}
        return "NONE|0|0|0";
    }

    public static string IconsDir = "";
    private static Dictionary<string, Bitmap> _rawIconCache = new Dictionary<string, Bitmap>(StringComparer.OrdinalIgnoreCase);
    private static Dictionary<string, Bitmap> _iconCache = new Dictionary<string, Bitmap>(StringComparer.OrdinalIgnoreCase);

    private static Bitmap TryLoadGameIconBitmap(string kind) {
        if (string.IsNullOrEmpty(kind) || string.IsNullOrEmpty(IconsDir)) return null;
        string k = kind.Trim().ToLowerInvariant();
        Bitmap raw;
        if (_rawIconCache.TryGetValue(k, out raw)) {
            return raw;
        }
        try {
            string p = Path.Combine(IconsDir, k + ".png");
            if (File.Exists(p)) {
                byte[] bytes = File.ReadAllBytes(p);
                using (MemoryStream ms = new MemoryStream(bytes)) {
                    using (Bitmap tmp = new Bitmap(ms)) {
                        raw = new Bitmap(tmp.Width, tmp.Height, PixelFormat.Format32bppArgb);
                        using (Graphics gr = Graphics.FromImage(raw)) {
                            gr.DrawImage(tmp, new Rectangle(0, 0, raw.Width, raw.Height));
                        }
                    }
                }
            }
        } catch {
            raw = null;
        }
        _rawIconCache[k] = raw;
        return raw;
    }

    public static Bitmap GetResourceIcon(string kind, int size, bool dimmed) {
        if (size < 12) size = 12;
        string key = (kind ?? "") + "|" + size.ToString() + "|" + (dimmed ? "1" : "0");
        Bitmap cached;
        if (_iconCache.TryGetValue(key, out cached) && cached != null) {
            return cached;
        }

        // First prefer authentic Rise of Kingdoms sprite PNG extracted from game_1 bundles
        Bitmap srcSprite = TryLoadGameIconBitmap(kind);
        if (srcSprite != null) {
            Bitmap spriteBmp = new Bitmap(size, size, PixelFormat.Format32bppArgb);
            using (Graphics gs = Graphics.FromImage(spriteBmp)) {
                gs.InterpolationMode = InterpolationMode.HighQualityBicubic;
                gs.SmoothingMode = SmoothingMode.HighQuality;
                gs.PixelOffsetMode = PixelOffsetMode.HighQuality;
                gs.CompositingQuality = CompositingQuality.HighQuality;
                gs.Clear(Color.Transparent);
                if (dimmed) {
                    ColorMatrix cmDim = new ColorMatrix(new float[][] {
                        new float[] {0.42f, 0.14f, 0.14f, 0, 0},
                        new float[] {0.14f, 0.42f, 0.14f, 0, 0},
                        new float[] {0.14f, 0.14f, 0.42f, 0, 0},
                        new float[] {0,     0,     0,     0.42f, 0},
                        new float[] {0,     0,     0,     0, 1}
                    });
                    using (ImageAttributes ia = new ImageAttributes()) {
                        ia.SetColorMatrix(cmDim);
                        gs.DrawImage(srcSprite, new Rectangle(0, 0, size, size), 0, 0, srcSprite.Width, srcSprite.Height, GraphicsUnit.Pixel, ia);
                    }
                } else {
                    gs.DrawImage(srcSprite, new Rectangle(0, 0, size, size), 0, 0, srcSprite.Width, srcSprite.Height, GraphicsUnit.Pixel);
                }
            }
            _iconCache[key] = spriteBmp;
            return spriteBmp;
        }

        // Fallback: render at 2x supersampled resolution then high-quality downscale
        int ss = size * 2;
        Bitmap hi = new Bitmap(ss, ss, PixelFormat.Format32bppArgb);
        using (Graphics g = Graphics.FromImage(hi)) {
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.PixelOffsetMode = PixelOffsetMode.HighQuality;
            g.Clear(Color.Transparent);

            float f = ss / 32f;
            Pen darkOutline = new Pen(Color.FromArgb(235, 8, 12, 20), Math.Max(1.6f, 2.0f * f));
            darkOutline.LineJoin = LineJoin.Round;

            string k = (kind ?? "").ToLowerInvariant();
            if (k == "pack_food" || k == "buff_food" || k == "harvest" || k == "buff_gather" || k == "buff_gather_24h") k = "food";
            else if (k == "pack_wood" || k == "buff_wood") k = "wood";
            else if (k == "pack_stone" || k == "buff_stone") k = "stone";
            else if (k == "pack_gold" || k == "buff_gold" || k == "key_gold" || k == "vip" || k == "vip_pts") k = "gold";
            else if (k == "key_silver" || k == "buff_shield" || k == "buff_def") k = "infantry";
            else if (k == "buff_atk" || k == "buff_cap") k = "barbarian";
            else if (k == "buff_antiscout") k = "archer";
            else if (k == "bag" || k == "item_chest" || k == "res_chest" || k == "res_select_box" || k == "res_pack_box" || k == "gift" || k == "quest_daily") k = "cave";
            else if (k == "builder_card" || k == "quest_main" || k == "quest_side") k = "cityhall";
            else if (k == "spd_univ" || k == "spd_build" || k == "spd_heal" || k == "spd_train" || k == "spd_tech") k = "speedup";
            if (k == "food") {
                // Rise of Kingdoms Corn Cob (Golden kernels + Green husk leaves)
                using (GraphicsPath cob = new GraphicsPath()) {
                    cob.AddEllipse(9f * f, 3f * f, 14f * f, 23f * f);
                    using (LinearGradientBrush br = new LinearGradientBrush(
                        new PointF(9f * f, 3f * f), new PointF(23f * f, 26f * f),
                        Color.FromArgb(254, 240, 138), Color.FromArgb(217, 119, 6))) {
                        g.FillPath(br, cob);
                    }
                    // Kernel grid lines
                    using (Pen kp = new Pen(Color.FromArgb(140, 161, 98, 7), 1.2f * f)) {
                        g.DrawLine(kp, 13.5f * f, 5f * f, 13.5f * f, 22f * f);
                        g.DrawLine(kp, 18.5f * f, 5f * f, 18.5f * f, 22f * f);
                        g.DrawLine(kp, 10f * f, 9.5f * f, 22f * f, 9.5f * f);
                        g.DrawLine(kp, 9.5f * f, 14f * f, 22.5f * f, 14f * f);
                        g.DrawLine(kp, 10f * f, 18.5f * f, 22f * f, 18.5f * f);
                    }
                    g.DrawPath(darkOutline, cob);
                }
                // Top shine dot
                using (SolidBrush sh = new SolidBrush(Color.FromArgb(190, 255, 255, 255))) {
                    g.FillEllipse(sh, 12f * f, 5.5f * f, 3.5f * f, 6f * f);
                }
                // Left & Right green husk leaves
                PointF[] leafL = new PointF[] {
                    new PointF(16f * f, 29f * f),
                    new PointF(7f * f, 24f * f),
                    new PointF(5f * f, 13f * f),
                    new PointF(12f * f, 19f * f),
                    new PointF(16f * f, 25f * f)
                };
                PointF[] leafR = new PointF[] {
                    new PointF(16f * f, 29f * f),
                    new PointF(25f * f, 24f * f),
                    new PointF(27f * f, 13f * f),
                    new PointF(20f * f, 19f * f),
                    new PointF(16f * f, 25f * f)
                };
                using (LinearGradientBrush lg = new LinearGradientBrush(
                    new PointF(5f * f, 12f * f), new PointF(27f * f, 29f * f),
                    Color.FromArgb(74, 222, 128), Color.FromArgb(21, 128, 61))) {
                    g.FillPolygon(lg, leafL);
                    g.FillPolygon(lg, leafR);
                }
                g.DrawPolygon(darkOutline, leafL);
                g.DrawPolygon(darkOutline, leafR);
            }
            else if (k == "wood") {
                // Rise of Kingdoms Cut Timber Log (Brown bark + Cream concentric cross-section)
                using (GraphicsPath bark = new GraphicsPath()) {
                    PointF[] body = new PointF[] {
                        new PointF(5f * f, 12f * f),
                        new PointF(20f * f, 6f * f),
                        new PointF(26f * f, 18f * f),
                        new PointF(11f * f, 25f * f)
                    };
                    bark.AddPolygon(body);
                    using (LinearGradientBrush bb = new LinearGradientBrush(
                        new PointF(8f * f, 6f * f), new PointF(18f * f, 26f * f),
                        Color.FromArgb(180, 83, 9), Color.FromArgb(69, 26, 3))) {
                        g.FillPath(bb, bark);
                    }
                    // Left rounded log end
                    g.FillEllipse(new SolidBrush(Color.FromArgb(120, 53, 15)), 2.5f * f, 11.5f * f, 8f * f, 13.5f * f);
                    g.DrawEllipse(darkOutline, 2.5f * f, 11.5f * f, 8f * f, 13.5f * f);
                    g.FillPath(new LinearGradientBrush(
                        new PointF(8f * f, 6f * f), new PointF(18f * f, 26f * f),
                        Color.FromArgb(180, 83, 9), Color.FromArgb(92, 36, 8)), bark);
                    // Bark grain lines
                    using (Pen gp = new Pen(Color.FromArgb(150, 50, 18, 4), 1.4f * f)) {
                        g.DrawLine(gp, 7f * f, 15f * f, 18f * f, 10.5f * f);
                        g.DrawLine(gp, 9f * f, 20f * f, 20f * f, 15.5f * f);
                    }
                    g.DrawLine(darkOutline, 5.5f * f, 12f * f, 21f * f, 6f * f);
                    g.DrawLine(darkOutline, 9.5f * f, 25f * f, 25f * f, 18.5f * f);
                }
                // Right cut wood face (cream-gold oval with tree ring)
                RectangleF faceRc = new RectangleF(18f * f, 6f * f, 10.5f * f, 13.5f * f);
                using (LinearGradientBrush fb = new LinearGradientBrush(
                    faceRc, Color.FromArgb(254, 243, 199), Color.FromArgb(245, 158, 11), 45f)) {
                    g.FillEllipse(fb, faceRc);
                }
                using (Pen ring = new Pen(Color.FromArgb(190, 146, 64, 14), 1.3f * f)) {
                    g.DrawEllipse(ring, 20.6f * f, 9.2f * f, 5.3f * f, 7.1f * f);
                }
                g.FillEllipse(new SolidBrush(Color.FromArgb(146, 64, 14)), 22.5f * f, 12f * f, 1.8f * f, 2f * f);
                g.DrawEllipse(darkOutline, faceRc);
            }
            else if (k == "stone") {
                // Rise of Kingdoms Faceted Chiseled Quarry Stone
                PointF[] topF = new PointF[] {
                    new PointF(15f * f, 4f * f),
                    new PointF(26f * f, 9f * f),
                    new PointF(18f * f, 15f * f),
                    new PointF(6f * f, 11f * f)
                };
                PointF[] leftF = new PointF[] {
                    new PointF(6f * f, 11f * f),
                    new PointF(18f * f, 15f * f),
                    new PointF(16f * f, 27f * f),
                    new PointF(4f * f, 21f * f)
                };
                PointF[] rightF = new PointF[] {
                    new PointF(18f * f, 15f * f),
                    new PointF(26f * f, 9f * f),
                    new PointF(28f * f, 20f * f),
                    new PointF(16f * f, 27f * f)
                };
                using (LinearGradientBrush bTop = new LinearGradientBrush(
                    new PointF(6f * f, 4f * f), new PointF(26f * f, 15f * f),
                    Color.FromArgb(241, 245, 249), Color.FromArgb(186, 198, 214))) {
                    g.FillPolygon(bTop, topF);
                }
                using (LinearGradientBrush bLeft = new LinearGradientBrush(
                    new PointF(4f * f, 11f * f), new PointF(18f * f, 27f * f),
                    Color.FromArgb(148, 163, 184), Color.FromArgb(100, 116, 139))) {
                    g.FillPolygon(bLeft, leftF);
                }
                using (LinearGradientBrush bRight = new LinearGradientBrush(
                    new PointF(16f * f, 9f * f), new PointF(28f * f, 27f * f),
                    Color.FromArgb(100, 116, 139), Color.FromArgb(51, 65, 85))) {
                    g.FillPolygon(bRight, rightF);
                }
                using (Pen hiEdge = new Pen(Color.FromArgb(210, 255, 255, 255), 1.5f * f)) {
                    g.DrawLine(hiEdge, 6.5f * f, 11.2f * f, 18f * f, 15f * f);
                    g.DrawLine(hiEdge, 18f * f, 15f * f, 25.5f * f, 9.3f * f);
                    g.DrawLine(hiEdge, 18f * f, 15f * f, 16.2f * f, 26.2f * f);
                }
                PointF[] hull = new PointF[] {
                    new PointF(15f * f, 4f * f),
                    new PointF(26f * f, 9f * f),
                    new PointF(28f * f, 20f * f),
                    new PointF(16f * f, 27f * f),
                    new PointF(4f * f, 21f * f),
                    new PointF(6f * f, 11f * f)
                };
                g.DrawPolygon(darkOutline, hull);
            }
            else if (k == "gold") {
                // Rise of Kingdoms Gleaming Gold Coin with Embossed Diamond Star
                RectangleF rimRc  = new RectangleF(4.5f * f, 5.5f * f, 23f * f, 23f * f);
                RectangleF coinRc = new RectangleF(4.5f * f, 3.5f * f, 23f * f, 23f * f);
                using (SolidBrush rimBr = new SolidBrush(Color.FromArgb(161, 98, 7))) {
                    g.FillEllipse(rimBr, rimRc);
                }
                g.DrawEllipse(darkOutline, rimRc);
                using (LinearGradientBrush cb = new LinearGradientBrush(
                    coinRc, Color.FromArgb(254, 249, 195), Color.FromArgb(234, 179, 8), 45f)) {
                    g.FillEllipse(cb, coinRc);
                }
                using (Pen innerRim = new Pen(Color.FromArgb(200, 180, 83, 9), 1.5f * f)) {
                    g.DrawEllipse(innerRim, 7.8f * f, 6.8f * f, 16.4f * f, 16.4f * f);
                }
                // Center diamond emblem
                PointF[] star = new PointF[] {
                    new PointF(16f * f, 9.5f * f),
                    new PointF(20.5f * f, 15f * f),
                    new PointF(16f * f, 20.5f * f),
                    new PointF(11.5f * f, 15f * f)
                };
                using (SolidBrush sb = new SolidBrush(Color.FromArgb(255, 251, 235))) {
                    g.FillPolygon(sb, star);
                }
                using (Pen sp = new Pen(Color.FromArgb(180, 161, 98, 7), 1.1f * f)) {
                    g.DrawPolygon(sp, star);
                }
                g.DrawEllipse(darkOutline, coinRc);
            }
            else if (k == "infantry") {
                // Rise of Kingdoms Infantry Emblem: Royal Blue Heater Shield + Diagonal Steel Broadsword
                PointF[] shield = new PointF[] {
                    new PointF(6f * f, 5f * f),
                    new PointF(24f * f, 5f * f),
                    new PointF(24f * f, 15.5f * f),
                    new PointF(15f * f, 27.5f * f),
                    new PointF(6f * f, 15.5f * f)
                };
                using (LinearGradientBrush sb = new LinearGradientBrush(
                    new PointF(6f * f, 5f * f), new PointF(24f * f, 27.5f * f),
                    Color.FromArgb(96, 165, 250), Color.FromArgb(29, 78, 216))) {
                    g.FillPolygon(sb, shield);
                }
                using (Pen goldRim = new Pen(Color.FromArgb(250, 204, 21), 2.1f * f)) {
                    goldRim.LineJoin = LineJoin.Round;
                    g.DrawPolygon(goldRim, shield);
                }
                g.DrawPolygon(darkOutline, shield);
                // Diagonal Steel Sword blade across right side
                PointF[] blade = new PointF[] {
                    new PointF(27.5f * f, 3.5f * f),
                    new PointF(28.5f * f, 7.5f * f),
                    new PointF(14.5f * f, 21.5f * f),
                    new PointF(11.5f * f, 18.5f * f)
                };
                using (LinearGradientBrush bb = new LinearGradientBrush(
                    new PointF(11f * f, 3.5f * f), new PointF(28.5f * f, 21.5f * f),
                    Color.FromArgb(248, 250, 252), Color.FromArgb(148, 163, 184))) {
                    g.FillPolygon(bb, blade);
                }
                g.DrawPolygon(darkOutline, blade);
                using (Pen hilt = new Pen(Color.FromArgb(251, 191, 36), 2.8f * f)) {
                    g.DrawLine(hilt, 9.5f * f, 16.5f * f, 16.5f * f, 23.5f * f);
                    g.DrawLine(hilt, 13f * f, 20f * f, 8.5f * f, 24.5f * f);
                }
            }
            else if (k == "archer") {
                // Rise of Kingdoms Archer Emblem: Emerald Recurve Bow + Bowstring + Gold-Tipped Arrow
                using (Pen strPen = new Pen(Color.FromArgb(220, 226, 232, 240), 1.6f * f)) {
                    g.DrawLine(strPen, 8f * f, 5.5f * f, 25.5f * f, 23f * f);
                }
                using (Pen bowOut = new Pen(Color.FromArgb(235, 8, 12, 20), 5.2f * f)) {
                    g.DrawArc(bowOut, 5f * f, 4.5f * f, 22f * f, 22f * f, 215f, 195f);
                }
                using (Pen bowBody = new Pen(Color.FromArgb(52, 211, 153), 3.2f * f)) {
                    g.DrawArc(bowBody, 5f * f, 4.5f * f, 22f * f, 22f * f, 215f, 195f);
                }
                // Diagonal Arrow shaft + fletching + golden arrowhead
                using (Pen shaftOut = new Pen(Color.FromArgb(235, 8, 12, 20), 3.6f * f)) {
                    g.DrawLine(shaftOut, 6.5f * f, 25.5f * f, 24.5f * f, 7.5f * f);
                }
                using (Pen shaft = new Pen(Color.FromArgb(253, 230, 138), 2.0f * f)) {
                    g.DrawLine(shaft, 6.5f * f, 25.5f * f, 24.5f * f, 7.5f * f);
                }
                PointF[] head = new PointF[] {
                    new PointF(28f * f, 4f * f),
                    new PointF(25.5f * f, 12.5f * f),
                    new PointF(22.5f * f, 9.5f * f),
                    new PointF(19.5f * f, 6.5f * f)
                };
                using (SolidBrush hb = new SolidBrush(Color.FromArgb(16, 185, 129))) {
                    g.FillPolygon(hb, head);
                }
                g.DrawPolygon(darkOutline, head);
            }
            else if (k == "cavalry") {
                // Rise of Kingdoms Cavalry Emblem: Amber Knight Lance + War Pennant + Golden Horseshoe Crest
                using (Pen hsOut = new Pen(Color.FromArgb(235, 8, 12, 20), 5.4f * f)) {
                    g.DrawArc(hsOut, 6f * f, 6f * f, 19f * f, 20f * f, 135f, 270f);
                }
                using (Pen hsGold = new Pen(Color.FromArgb(251, 146, 60), 3.3f * f)) {
                    g.DrawArc(hsGold, 6f * f, 6f * f, 19f * f, 20f * f, 135f, 270f);
                }
                // Diagonal Cavalry Lance + Fluttering Crimson/Amber Pennant
                PointF[] pennant = new PointF[] {
                    new PointF(20f * f, 9f * f),
                    new PointF(28.5f * f, 12.5f * f),
                    new PointF(23.5f * f, 15.5f * f),
                    new PointF(27f * f, 19f * f),
                    new PointF(15f * f, 14f * f)
                };
                using (LinearGradientBrush pb = new LinearGradientBrush(
                    new PointF(15f * f, 9f * f), new PointF(28.5f * f, 19f * f),
                    Color.FromArgb(251, 191, 36), Color.FromArgb(225, 29, 72))) {
                    g.FillPolygon(pb, pennant);
                }
                g.DrawPolygon(darkOutline, pennant);
                PointF[] lance = new PointF[] {
                    new PointF(27.5f * f, 3.5f * f),
                    new PointF(22f * f, 12f * f),
                    new PointF(19f * f, 9f * f)
                };
                using (SolidBrush lb = new SolidBrush(Color.FromArgb(254, 243, 199))) {
                    g.FillPolygon(lb, lance);
                }
                g.DrawPolygon(darkOutline, lance);
                using (Pen pole = new Pen(Color.FromArgb(253, 186, 116), 2.4f * f)) {
                    g.DrawLine(pole, 5.5f * f, 25.5f * f, 21f * f, 10f * f);
                }
            }
            else if (k == "barbarian") {
                // Rise of Kingdoms Barbarian Emblem: Crimson War Shield + Crossed Steel Blades + Gold Boss
                using (Pen bladeOut = new Pen(Color.FromArgb(235, 8, 12, 20), 4.6f * f)) {
                    bladeOut.StartCap = LineCap.Round;
                    bladeOut.EndCap = LineCap.Triangle;
                    g.DrawLine(bladeOut, 4.5f * f, 26.5f * f, 27.5f * f, 4.5f * f);
                    g.DrawLine(bladeOut, 27.5f * f, 26.5f * f, 4.5f * f, 4.5f * f);
                }
                using (Pen bladeSteel = new Pen(Color.FromArgb(226, 232, 240), 2.5f * f)) {
                    bladeSteel.StartCap = LineCap.Round;
                    bladeSteel.EndCap = LineCap.Triangle;
                    g.DrawLine(bladeSteel, 5f * f, 26f * f, 27f * f, 5f * f);
                    g.DrawLine(bladeSteel, 27f * f, 26f * f, 5f * f, 5f * f);
                }
                RectangleF shRc = new RectangleF(8f * f, 8f * f, 16f * f, 16f * f);
                using (LinearGradientBrush shBr = new LinearGradientBrush(
                    shRc, Color.FromArgb(248, 113, 113), Color.FromArgb(185, 28, 28), 45f)) {
                    g.FillEllipse(shBr, shRc);
                }
                using (Pen rimGold = new Pen(Color.FromArgb(251, 191, 36), 2.0f * f)) {
                    g.DrawEllipse(rimGold, shRc);
                }
                g.DrawEllipse(darkOutline, shRc);
                RectangleF bossRc = new RectangleF(13.2f * f, 13.2f * f, 5.6f * f, 5.6f * f);
                using (SolidBrush bossBr = new SolidBrush(Color.FromArgb(254, 240, 138))) {
                    g.FillEllipse(bossBr, bossRc);
                }
                g.DrawEllipse(darkOutline, bossRc);
            }
            else if (k == "siege") {
                // Rise of Kingdoms Siege Emblem: Heavy Bronze/Violet Spoked Siege Wheel + Iron Ram Hub
                RectangleF wheelRc = new RectangleF(5f * f, 5f * f, 22f * f, 22f * f);
                using (Pen wOut = new Pen(Color.FromArgb(235, 8, 12, 20), 5.6f * f)) {
                    g.DrawEllipse(wOut, wheelRc);
                }
                using (Pen spokePen = new Pen(Color.FromArgb(192, 132, 252), 2.3f * f)) {
                    g.DrawLine(spokePen, 16f * f, 5.5f * f, 16f * f, 26.5f * f);
                    g.DrawLine(spokePen, 5.5f * f, 16f * f, 26.5f * f, 16f * f);
                    g.DrawLine(spokePen, 8.6f * f, 8.6f * f, 23.4f * f, 23.4f * f);
                    g.DrawLine(spokePen, 23.4f * f, 8.6f * f, 8.6f * f, 23.4f * f);
                }
                using (Pen wRim = new Pen(Color.FromArgb(168, 85, 247), 3.4f * f)) {
                    g.DrawEllipse(wRim, wheelRc);
                }
                RectangleF hubRc = new RectangleF(11.5f * f, 11.5f * f, 9f * f, 9f * f);
                using (LinearGradientBrush hb = new LinearGradientBrush(
                    hubRc, Color.FromArgb(250, 232, 255), Color.FromArgb(126, 34, 206), 45f)) {
                    g.FillEllipse(hb, hubRc);
                }
                g.DrawEllipse(darkOutline, hubRc);
            }
            else if (k == "cave" || k == "cave_high" || k == "cave_med" || k == "cave_low") {
                // Rise of Kingdoms Mysterious Cave Emblem: Stone Cavern Arch + Glowing Treasure Chest (Crimson / Violet / Emerald)
                Color glowTop = Color.FromArgb(251, 113, 133);
                Color glowBot = Color.FromArgb(190, 18, 60);
                Color trimGold = Color.FromArgb(253, 224, 71);
                if (k == "cave_med") {
                    glowTop = Color.FromArgb(216, 180, 254);
                    glowBot = Color.FromArgb(126, 34, 206);
                } else if (k == "cave_low") {
                    glowTop = Color.FromArgb(110, 231, 183);
                    glowBot = Color.FromArgb(5, 150, 105);
                }
                PointF[] outerRock = new PointF[] {
                    new PointF(3f * f, 27f * f),
                    new PointF(5f * f, 12f * f),
                    new PointF(10f * f, 5f * f),
                    new PointF(16f * f, 3.5f * f),
                    new PointF(22f * f, 5f * f),
                    new PointF(27f * f, 12f * f),
                    new PointF(29f * f, 27f * f)
                };
                using (LinearGradientBrush rb = new LinearGradientBrush(
                    new PointF(16f * f, 3f * f), new PointF(16f * f, 28f * f),
                    Color.FromArgb(148, 163, 184), Color.FromArgb(51, 65, 85))) {
                    g.FillPolygon(rb, outerRock);
                }
                g.DrawPolygon(darkOutline, outerRock);

                PointF[] innerMouth = new PointF[] {
                    new PointF(7.5f * f, 27f * f),
                    new PointF(8.5f * f, 14f * f),
                    new PointF(12.5f * f, 9.5f * f),
                    new PointF(19.5f * f, 9.5f * f),
                    new PointF(23.5f * f, 14f * f),
                    new PointF(24.5f * f, 27f * f)
                };
                using (SolidBrush mb = new SolidBrush(Color.FromArgb(15, 23, 42))) {
                    g.FillPolygon(mb, innerMouth);
                }

                RectangleF chestRc = new RectangleF(10f * f, 15.5f * f, 12f * f, 9.5f * f);
                using (LinearGradientBrush cb = new LinearGradientBrush(chestRc, glowTop, glowBot, 90f)) {
                    g.FillRectangle(cb, chestRc);
                }
                using (Pen gp = new Pen(trimGold, 1.8f * f)) {
                    g.DrawRectangle(gp, chestRc.X, chestRc.Y, chestRc.Width, chestRc.Height);
                    g.DrawLine(gp, 10f * f, 19.8f * f, 22f * f, 19.8f * f);
                }
                using (SolidBrush lb = new SolidBrush(trimGold)) {
                    g.FillRectangle(lb, 14.6f * f, 18.2f * f, 2.8f * f, 3.4f * f);
                }
            }
            else if (k == "cityhall") {
                // Rise of Kingdoms Imperial City Hall ("cityhall" - Golden Palace Roof + Crimson Eaves + Marble Columns)
                PointF[] roof = new PointF[] {
                    new PointF(16f * f, 3.5f * f),
                    new PointF(28.5f * f, 11.5f * f),
                    new PointF(26.5f * f, 13.5f * f),
                    new PointF(5.5f * f, 13.5f * f),
                    new PointF(3.5f * f, 11.5f * f)
                };
                using (LinearGradientBrush rb = new LinearGradientBrush(
                    new PointF(16f * f, 3.5f * f), new PointF(16f * f, 14f * f),
                    Color.FromArgb(254, 240, 138), Color.FromArgb(217, 119, 6))) {
                    g.FillPolygon(rb, roof);
                }
                using (SolidBrush eb = new SolidBrush(Color.FromArgb(185, 28, 28))) {
                    g.FillRectangle(eb, 6.5f * f, 13.2f * f, 19f * f, 2.6f * f);
                }
                using (SolidBrush hallBg = new SolidBrush(Color.FromArgb(127, 29, 29))) {
                    g.FillRectangle(hallBg, 8.2f * f, 15.8f * f, 15.6f * f, 8.2f * f);
                }
                using (SolidBrush colBrush = new SolidBrush(Color.FromArgb(241, 245, 249))) {
                    g.FillRectangle(colBrush, 8.8f * f, 15.8f * f, 2.5f * f, 8.2f * f);
                    g.FillRectangle(colBrush, 14.75f * f, 15.8f * f, 2.5f * f, 8.2f * f);
                    g.FillRectangle(colBrush, 20.7f * f, 15.8f * f, 2.5f * f, 8.2f * f);
                }
                using (LinearGradientBrush stepB = new LinearGradientBrush(
                    new PointF(4f * f, 23.5f * f), new PointF(4f * f, 28.5f * f),
                    Color.FromArgb(203, 213, 225), Color.FromArgb(100, 116, 139))) {
                    g.FillRectangle(stepB, 6f * f, 23.8f * f, 20f * f, 2.2f * f);
                    g.FillRectangle(stepB, 4f * f, 25.8f * f, 24f * f, 2.4f * f);
                }
                g.DrawPolygon(darkOutline, roof);
                g.DrawRectangle(darkOutline, 4f * f, 25.8f * f, 24f * f, 2.4f * f);
            }
            else if (k == "commander") {
                // Rise of Kingdoms Commander Badge ("commander" - Golden Ring + Azure Shield + Spartan Crest Helmet)
                using (LinearGradientBrush ringBr = new LinearGradientBrush(
                    new PointF(3f * f, 3f * f), new PointF(29f * f, 29f * f),
                    Color.FromArgb(254, 240, 138), Color.FromArgb(180, 83, 9))) {
                    g.FillEllipse(ringBr, 3f * f, 3f * f, 26f * f, 26f * f);
                }
                using (LinearGradientBrush innerBr = new LinearGradientBrush(
                    new PointF(6f * f, 6f * f), new PointF(26f * f, 26f * f),
                    Color.FromArgb(56, 189, 248), Color.FromArgb(3, 105, 161))) {
                    g.FillEllipse(innerBr, 5.8f * f, 5.8f * f, 20.4f * f, 20.4f * f);
                }
                PointF[] helm = new PointF[] {
                    new PointF(12f * f, 9.5f * f),
                    new PointF(19.5f * f, 9.5f * f),
                    new PointF(22.5f * f, 14f * f),
                    new PointF(21.5f * f, 22.5f * f),
                    new PointF(18f * f, 20.5f * f),
                    new PointF(15f * f, 23f * f),
                    new PointF(10.5f * f, 19.5f * f),
                    new PointF(10.5f * f, 13f * f)
                };
                using (SolidBrush hb = new SolidBrush(Color.FromArgb(240, 249, 255))) {
                    g.FillPolygon(hb, helm);
                }
                g.DrawEllipse(darkOutline, 3f * f, 3f * f, 26f * f, 26f * f);
            }
            else if (k == "speedup") {
                // Rise of Kingdoms Universal Speedup Emblem: Azure-Gold Ring + Lightning Bolt
                using (LinearGradientBrush ringBr = new LinearGradientBrush(
                    new PointF(3f * f, 3f * f), new PointF(29f * f, 29f * f),
                    Color.FromArgb(253, 224, 71), Color.FromArgb(217, 119, 6))) {
                    g.FillEllipse(ringBr, 3f * f, 3f * f, 26f * f, 26f * f);
                }
                using (LinearGradientBrush bgBr = new LinearGradientBrush(
                    new PointF(5.5f * f, 5.5f * f), new PointF(26.5f * f, 26.5f * f),
                    Color.FromArgb(14, 165, 233), Color.FromArgb(30, 58, 138))) {
                    g.FillEllipse(bgBr, 5.6f * f, 5.6f * f, 20.8f * f, 20.8f * f);
                }
                PointF[] bolt = new PointF[] {
                    new PointF(18.5f * f, 5.5f * f),
                    new PointF(9.5f * f, 17f * f),
                    new PointF(15.2f * f, 17f * f),
                    new PointF(13f * f, 26.5f * f),
                    new PointF(22.5f * f, 14.5f * f),
                    new PointF(16.8f * f, 14.5f * f)
                };
                using (LinearGradientBrush bb = new LinearGradientBrush(
                    new PointF(16f * f, 5f * f), new PointF(16f * f, 27f * f),
                    Color.FromArgb(255, 251, 235), Color.FromArgb(251, 191, 36))) {
                    g.FillPolygon(bb, bolt);
                }
                g.DrawPolygon(darkOutline, bolt);
                g.DrawEllipse(darkOutline, 3f * f, 3f * f, 26f * f, 26f * f);
            }
            else if (k == "menu_copy") {
                Color cMain = Color.FromArgb(224, 232, 244);
                Color cBack = Color.FromArgb(148, 163, 184);
                using (SolidBrush brBack = new SolidBrush(cBack))
                using (SolidBrush brMain = new SolidBrush(cMain))
                using (Pen pOut = new Pen(Color.FromArgb(24, 30, 44), 1.6f * f))
                using (Pen pLine = new Pen(Color.FromArgb(51, 65, 85), 1.6f * f)) {
                    g.FillRectangle(brBack, 6f * f, 4f * f, 14f * f, 18f * f);
                    g.DrawRectangle(pOut, 6f * f, 4f * f, 14f * f, 18f * f);
                    g.FillRectangle(brMain, 11f * f, 9f * f, 15f * f, 19f * f);
                    g.DrawRectangle(pOut, 11f * f, 9f * f, 15f * f, 19f * f);
                    g.DrawLine(pLine, 14f * f, 14f * f, 23f * f, 14f * f);
                    g.DrawLine(pLine, 14f * f, 18.5f * f, 23f * f, 18.5f * f);
                    g.DrawLine(pLine, 14f * f, 23f * f, 20f * f, 23f * f);
                }
            }
            else if (k == "menu_wrench") {
                using (Pen pShaftOut = new Pen(Color.FromArgb(20, 26, 38), 6.2f * f))
                using (Pen pShaft = new Pen(Color.FromArgb(224, 232, 244), 3.8f * f))
                using (SolidBrush brHead = new SolidBrush(Color.FromArgb(224, 232, 244)))
                using (SolidBrush brCut = new SolidBrush(Color.FromArgb(26, 30, 42))) {
                    pShaftOut.StartCap = LineCap.Round;
                    pShaftOut.EndCap = LineCap.Round;
                    pShaft.StartCap = LineCap.Round;
                    pShaft.EndCap = LineCap.Round;
                    g.DrawLine(pShaftOut, 7f * f, 25f * f, 21f * f, 11f * f);
                    g.DrawLine(pShaft, 7f * f, 25f * f, 21f * f, 11f * f);
                    g.FillEllipse(brHead, 16f * f, 3.5f * f, 12.5f * f, 12.5f * f);
                    PointF[] jaw = new PointF[] {
                        new PointF(22.5f * f, 9.5f * f),
                        new PointF(29.5f * f, 2.5f * f),
                        new PointF(29.5f * f, 6.5f * f),
                        new PointF(25.5f * f, 10.5f * f)
                    };
                    g.FillPolygon(brCut, jaw);
                    g.FillEllipse(brCut, 20.5f * f, 5.5f * f, 6.5f * f, 6.5f * f);
                    g.FillEllipse(brCut, 5.8f * f, 23.8f * f, 2.6f * f, 2.6f * f);
                }
            }
            else if (k == "menu_read_data") {
                Color cSilver = Color.FromArgb(215, 224, 238);
                Color cShade = Color.FromArgb(148, 163, 184);
                using (SolidBrush brS = new SolidBrush(cShade))
                using (SolidBrush brT = new SolidBrush(cSilver))
                using (Pen pOut = new Pen(Color.FromArgb(20, 26, 38), 1.4f * f))
                using (Pen pGlass = new Pen(Color.FromArgb(235, 242, 252), 2.2f * f)) {
                    g.FillRectangle(brS, 4f * f, 7.5f * f, 16f * f, 16f * f);
                    g.FillEllipse(brT, 4f * f, 4.5f * f, 16f * f, 6f * f);
                    g.DrawEllipse(pOut, 4f * f, 4.5f * f, 16f * f, 6f * f);
                    g.DrawArc(pOut, 4f * f, 10.5f * f, 16f * f, 5f * f, 0f, 180f);
                    g.DrawArc(pOut, 4f * f, 16f * f, 16f * f, 5f * f, 0f, 180f);
                    g.DrawArc(pOut, 4f * f, 20.5f * f, 16f * f, 5f * f, 0f, 180f);
                    using (SolidBrush brLens = new SolidBrush(Color.FromArgb(220, 26, 30, 42))) {
                        g.FillEllipse(brLens, 14f * f, 14f * f, 11f * f, 11f * f);
                    }
                    g.DrawEllipse(pGlass, 14f * f, 14f * f, 11f * f, 11f * f);
                    pGlass.StartCap = LineCap.Round;
                    pGlass.EndCap = LineCap.Round;
                    g.DrawLine(pGlass, 23.5f * f, 23.5f * f, 28.5f * f, 28.5f * f);
                }
            }
            else if (k == "menu_play") {
                Color cRing = Color.FromArgb(224, 232, 244);
                using (Pen pRing = new Pen(cRing, 2.2f * f))
                using (SolidBrush brTri = new SolidBrush(cRing)) {
                    g.DrawEllipse(pRing, 3.5f * f, 3.5f * f, 25f * f, 25f * f);
                    PointF[] tri = new PointF[] {
                        new PointF(12.5f * f, 9.5f * f),
                        new PointF(23f * f, 16f * f),
                        new PointF(12.5f * f, 22.5f * f)
                    };
                    g.FillPolygon(brTri, tri);
                }
            }
            else if (k == "menu_link_mail") {
                Color cUser = Color.FromArgb(224, 232, 244);
                Color cKey = Color.FromArgb(250, 204, 21);
                using (SolidBrush brU = new SolidBrush(cUser))
                using (Pen pKey = new Pen(cKey, 2.1f * f)) {
                    g.FillEllipse(brU, 7.5f * f, 4.5f * f, 10f * f, 10f * f);
                    GraphicsPath bodyP = new GraphicsPath();
                    bodyP.AddArc(3.5f * f, 16f * f, 18f * f, 18f * f, 180f, 180f);
                    bodyP.CloseFigure();
                    g.FillPath(brU, bodyP);
                    bodyP.Dispose();
                    g.DrawEllipse(pKey, 18.5f * f, 11f * f, 8f * f, 8f * f);
                    g.DrawLine(pKey, 22.5f * f, 19f * f, 22.5f * f, 27.5f * f);
                    g.DrawLine(pKey, 22.5f * f, 23.5f * f, 26.5f * f, 23.5f * f);
                    g.DrawLine(pKey, 22.5f * f, 26.5f * f, 26f * f, 26.5f * f);
                }
            }
            else if (k == "menu_key") {
                Color cKey = Color.FromArgb(226, 234, 246);
                using (Pen pKey = new Pen(cKey, 2.6f * f)) {
                    pKey.StartCap = LineCap.Round;
                    pKey.EndCap = LineCap.Round;
                    g.DrawEllipse(pKey, 4f * f, 6f * f, 10.5f * f, 10.5f * f);
                    g.DrawLine(pKey, 13.5f * f, 13.5f * f, 27.5f * f, 24.5f * f);
                    g.DrawLine(pKey, 21f * f, 19.5f * f, 18.5f * f, 23f * f);
                    g.DrawLine(pKey, 25f * f, 22.5f * f, 22.5f * f, 26f * f);
                }
            }
            else if (k == "menu_gift") {
                Color cBox = Color.FromArgb(226, 234, 246);
                Color cChk = Color.FromArgb(110, 231, 183);
                using (Pen pBox = new Pen(cBox, 2.1f * f))
                using (Pen pChk = new Pen(cChk, 2.4f * f)) {
                    pBox.LineJoin = LineJoin.Round;
                    pChk.StartCap = LineCap.Round;
                    pChk.EndCap = LineCap.Round;
                    pChk.LineJoin = LineJoin.Round;
                    g.DrawRectangle(pBox, 4.5f * f, 7.5f * f, 21f * f, 19.5f * f);
                    g.DrawLine(pBox, 4.5f * f, 13f * f, 25.5f * f, 13f * f);
                    g.DrawLine(pBox, 10f * f, 4.5f * f, 10f * f, 9.5f * f);
                    g.DrawLine(pBox, 20f * f, 4.5f * f, 20f * f, 9.5f * f);
                    g.DrawLine(pChk, 9.5f * f, 19.5f * f, 13.5f * f, 23.5f * f);
                    g.DrawLine(pChk, 13.5f * f, 23.5f * f, 21.5f * f, 15.5f * f);
                }
            }
            else if (k == "menu_refresh") {
                Color cRef = Color.FromArgb(224, 232, 244);
                using (Pen pRef = new Pen(cRef, 2.6f * f))
                using (SolidBrush brRef = new SolidBrush(cRef)) {
                    pRef.StartCap = LineCap.Round;
                    pRef.EndCap = LineCap.Round;
                    g.DrawArc(pRef, 5f * f, 5f * f, 22f * f, 22f * f, 205f, 145f);
                    g.DrawArc(pRef, 5f * f, 5f * f, 22f * f, 22f * f, 25f, 145f);
                    PointF[] arr1 = new PointF[] {
                        new PointF(25.5f * f, 7f * f),
                        new PointF(28.5f * f, 13.5f * f),
                        new PointF(21.5f * f, 13f * f)
                    };
                    PointF[] arr2 = new PointF[] {
                        new PointF(6.5f * f, 25f * f),
                        new PointF(3.5f * f, 18.5f * f),
                        new PointF(10.5f * f, 19f * f)
                    };
                    g.FillPolygon(brRef, arr1);
                    g.FillPolygon(brRef, arr2);
                }
            }
            else if (k == "menu_stop") {
                Color cStop = Color.FromArgb(224, 232, 244);
                using (Pen pRing = new Pen(cStop, 2.2f * f))
                using (SolidBrush brSq = new SolidBrush(cStop)) {
                    g.DrawEllipse(pRing, 3.5f * f, 3.5f * f, 25f * f, 25f * f);
                    g.FillRectangle(brSq, 11f * f, 11f * f, 10f * f, 10f * f);
                }
            }
            else if (k == "menu_trash") {
                Color cTr = Color.FromArgb(224, 232, 244);
                using (SolidBrush brTr = new SolidBrush(cTr))
                using (Pen pTr = new Pen(cTr, 2.2f * f))
                using (Pen pCut = new Pen(Color.FromArgb(26, 30, 42), 1.6f * f)) {
                    pTr.StartCap = LineCap.Round;
                    pTr.EndCap = LineCap.Round;
                    g.DrawLine(pTr, 6f * f, 8.5f * f, 26f * f, 8.5f * f);
                    g.DrawRectangle(pTr, 12f * f, 4.5f * f, 8f * f, 3.8f * f);
                    PointF[] bin = new PointF[] {
                        new PointF(8f * f, 11f * f),
                        new PointF(24f * f, 11f * f),
                        new PointF(22.2f * f, 27.5f * f),
                        new PointF(9.8f * f, 27.5f * f)
                    };
                    g.FillPolygon(brTr, bin);
                    g.DrawLine(pCut, 13f * f, 14f * f, 13.3f * f, 24.5f * f);
                    g.DrawLine(pCut, 16f * f, 14f * f, 16f * f, 24.5f * f);
                    g.DrawLine(pCut, 19f * f, 14f * f, 18.7f * f, 24.5f * f);
                }
            }
            else if (k == "menu_pause") {
                Color cPause = Color.FromArgb(224, 232, 244);
                using (Pen pRing = new Pen(cPause, 2.2f * f))
                using (SolidBrush brBar = new SolidBrush(cPause)) {
                    g.DrawEllipse(pRing, 3.5f * f, 3.5f * f, 25f * f, 25f * f);
                    g.FillRectangle(brBar, 11.2f * f, 10f * f, 3.4f * f, 12f * f);
                    g.FillRectangle(brBar, 17.4f * f, 10f * f, 3.4f * f, 12f * f);
                }
            }
            else if (k == "menu_disable") {
                Color cX = Color.FromArgb(224, 232, 244);
                using (Pen pX = new Pen(cX, 3.0f * f)) {
                    pX.StartCap = LineCap.Round;
                    pX.EndCap = LineCap.Round;
                    g.DrawLine(pX, 7.5f * f, 7.5f * f, 24.5f * f, 24.5f * f);
                    g.DrawLine(pX, 24.5f * f, 7.5f * f, 7.5f * f, 24.5f * f);
                }
            }
            else {
                // Rise of Kingdoms Crimson Faceted Ruby Gem ("gem")
                PointF[] gemHull = new PointF[] {
                    new PointF(11f * f, 4f * f),
                    new PointF(21f * f, 4f * f),
                    new PointF(28f * f, 11f * f),
                    new PointF(16f * f, 28f * f),
                    new PointF(4f * f, 11f * f)
                };
                using (LinearGradientBrush gb = new LinearGradientBrush(
                    new PointF(6f * f, 4f * f), new PointF(24f * f, 28f * f),
                    Color.FromArgb(251, 113, 133), Color.FromArgb(159, 18, 57))) {
                    g.FillPolygon(gb, gemHull);
                }
                PointF[] topCrown = new PointF[] {
                    new PointF(11f * f, 4f * f),
                    new PointF(21f * f, 4f * f),
                    new PointF(24f * f, 11f * f),
                    new PointF(8f * f, 11f * f)
                };
                using (SolidBrush tb = new SolidBrush(Color.FromArgb(160, 254, 205, 211))) {
                    g.FillPolygon(tb, topCrown);
                }
                using (Pen fp = new Pen(Color.FromArgb(190, 255, 241, 242), 1.3f * f)) {
                    g.DrawLine(fp, 4.5f * f, 11f * f, 27.5f * f, 11f * f);
                    g.DrawLine(fp, 11f * f, 4.5f * f, 9.5f * f, 11f * f);
                    g.DrawLine(fp, 21f * f, 4.5f * f, 22.5f * f, 11f * f);
                    g.DrawLine(fp, 9.5f * f, 11f * f, 16f * f, 27f * f);
                    g.DrawLine(fp, 22.5f * f, 11f * f, 16f * f, 27f * f);
                }
                g.DrawPolygon(darkOutline, gemHull);
            }
            darkOutline.Dispose();
        }

        Bitmap finalBmp = new Bitmap(size, size, PixelFormat.Format32bppArgb);
        using (Graphics gf = Graphics.FromImage(finalBmp)) {
            gf.InterpolationMode = InterpolationMode.HighQualityBicubic;
            gf.SmoothingMode = SmoothingMode.HighQuality;
            gf.PixelOffsetMode = PixelOffsetMode.HighQuality;
            if (dimmed) {
                ColorMatrix cm = new ColorMatrix(new float[][] {
                    new float[] {0.35f, 0.35f, 0.35f, 0, 0},
                    new float[] {0.35f, 0.35f, 0.35f, 0, 0},
                    new float[] {0.35f, 0.35f, 0.35f, 0, 0},
                    new float[] {0,     0,     0,     0.38f, 0},
                    new float[] {0,     0,     0,     0, 1}
                });
                using (ImageAttributes ia = new ImageAttributes()) {
                    ia.SetColorMatrix(cm);
                    gf.DrawImage(hi, new Rectangle(0, 0, size, size), 0, 0, ss, ss, GraphicsUnit.Pixel, ia);
                }
            } else {
                gf.DrawImage(hi, new Rectangle(0, 0, size, size), 0, 0, ss, ss, GraphicsUnit.Pixel);
            }
        }
        hi.Dispose();
        _iconCache[key] = finalBmp;
        return finalBmp;
    }
}

public class RoKTechNode {
    public int TypeId;
    public int Branch;
    public int Col;
    public float RowY;
    public string Name;
    public string Pic;
    public int MaxLv;
    public int CampusLv;
    public int CurLv;
    public int TargetLv;
    public int OrderIndex;
    public int[] Parents;
    public Rectangle Bounds;
}

public class RoKTechClickEventArgs : EventArgs {
    public int TypeId;
    public MouseButtons Button;
    public bool IsDoubleClick;
}

public class RoKTechTreeView : Control {
    private List<RoKTechNode> _nodes = new List<RoKTechNode>();
    private Dictionary<int, RoKTechNode> _byId = new Dictionary<int, RoKTechNode>();
    private Dictionary<string, Bitmap> _picCache = new Dictionary<string, Bitmap>(StringComparer.OrdinalIgnoreCase);
    private Dictionary<string, Bitmap> _bakedColorCache = new Dictionary<string, Bitmap>(StringComparer.OrdinalIgnoreCase);
    private Dictionary<string, Bitmap> _bakedGrayCache = new Dictionary<string, Bitmap>(StringComparer.OrdinalIgnoreCase);
    private Bitmap _canvasCache = null;
    private bool _cacheDirty = true;
    private string _lastTipText = "";
    private HScrollBar _hScroll;
    private ToolTip _tip;
    private int _scrollX = 0;
    private int _contentWidth = 800;
    private bool _dragging = false;
    private bool _dragMoved = false;
    private int _dragStartX = 0;
    private int _dragStartScroll = 0;

    private static readonly ColorMatrix s_grayMatrix = new ColorMatrix(new float[][] {
        new float[] {0.32f, 0.32f, 0.32f, 0, 0},
        new float[] {0.52f, 0.52f, 0.52f, 0, 0},
        new float[] {0.16f, 0.16f, 0.16f, 0, 0},
        new float[] {0,     0,     0,     0.92f, 0},
        new float[] {0,     0,     0,     0, 1}
    });

    public string TechIconsDir = "";
    public int ActiveBranch = 1;
    public string HeaderTitle = "";
    public string SubHintText = "";
    public int SelectedTypeId = 0;
    public int HoveredTypeId = 0;
    public bool FitToView = true;

    public event EventHandler<RoKTechClickEventArgs> NodeClicked;

    private const int HeaderH = 30;
    private const int ScrollH = 16;
    private const int NodeW = 166;
    private const int NodeH = 54;
    private const int ColStep = 206;
    private const float RowStep = 66f;
    private const int LeftPad = 28;
    private const int TopPad = 44;

    public RoKTechTreeView() {
        this.DoubleBuffered = true;
        this.SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.UserPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw | ControlStyles.Selectable, true);
        this.SetStyle(ControlStyles.StandardDoubleClick, false);
        this.BackColor = Color.FromArgb(9, 58, 86);
        this.Cursor = Cursors.Hand;

        _hScroll = new HScrollBar();
        _hScroll.Dock = DockStyle.Bottom;
        _hScroll.Height = ScrollH;
        _hScroll.Minimum = 0;
        _hScroll.SmallChange = 48;
        _hScroll.LargeChange = 220;
        _hScroll.Visible = false;
        _hScroll.Scroll += delegate(object s, ScrollEventArgs e) {
            SetScrollX(e.NewValue);
        };
        this.Controls.Add(_hScroll);

        _tip = new ToolTip();
        _tip.InitialDelay = 140;
        _tip.ReshowDelay = 60;
    }

    public void SetFitToView(bool fit) {
        FitToView = fit;
        if (fit) _scrollX = 0;
        RecalcLayout();
        _cacheDirty = true;
        this.Invalidate();
    }

    public void ClearNodes() {
        _nodes.Clear();
        _byId.Clear();
        RecalcLayout();
        _cacheDirty = true;
        this.Invalidate();
    }

    public void AddNode(int typeId, int branch, int col, float rowY, string name, string pic, int maxLv, int campusLv, int[] parents) {
        RoKTechNode n = new RoKTechNode();
        n.TypeId = typeId;
        n.Branch = branch;
        n.Col = col;
        n.RowY = rowY;
        n.Name = name ?? ("Tech #" + typeId.ToString());
        n.Pic = pic ?? "";
        n.MaxLv = Math.Max(1, maxLv);
        n.CampusLv = Math.Max(1, campusLv);
        n.Parents = parents ?? new int[0];
        _nodes.Add(n);
        _byId[typeId] = n;
        _cacheDirty = true;
    }

    public void SetBranch(int branch, string title, string hint) {
        ActiveBranch = branch;
        HeaderTitle = title ?? "";
        SubHintText = hint ?? "";
        HoveredTypeId = 0;
        _scrollX = 0;
        RecalcLayout();
        _cacheDirty = true;
        this.Invalidate();
    }

    public void UpdateNodeState(int typeId, int curLv, int targetLv, int orderIdx) {
        RoKTechNode n;
        if (_byId.TryGetValue(typeId, out n)) {
            int newCur = Math.Max(0, curLv);
            int newTgt = Math.Max(0, Math.Min(n.MaxLv, targetLv));
            int newOrd = Math.Max(0, orderIdx);
            if (n.CurLv != newCur || n.TargetLv != newTgt || n.OrderIndex != newOrd) {
                n.CurLv = newCur;
                n.TargetLv = newTgt;
                n.OrderIndex = newOrd;
                _cacheDirty = true;
            }
        }
    }

    public void ResetAllPlanStates() {
        for (int i = 0; i < _nodes.Count; i++) {
            if (_nodes[i].TargetLv != 0 || _nodes[i].OrderIndex != 0) {
                _nodes[i].TargetLv = 0;
                _nodes[i].OrderIndex = 0;
                _cacheDirty = true;
            }
        }
    }

    public void RefreshTree() {
        _cacheDirty = true;
        this.Invalidate();
    }

    public void ScrollToNode(int typeId) {
        RoKTechNode n;
        if (!_byId.TryGetValue(typeId, out n)) return;
        if (n.Branch != ActiveBranch) return;
        if (!FitToView) {
            int viewW = Math.Max(100, this.ClientSize.Width);
            int worldX = n.Bounds.X;
            if (worldX < _scrollX + 20 || worldX + n.Bounds.Width > _scrollX + viewW - 20) {
                SetScrollX(worldX - (viewW - n.Bounds.Width) / 2);
                return;
            }
        }
        this.Invalidate();
    }

    private void SetScrollX(int val) {
        if (FitToView) {
            if (_scrollX != 0) {
                _scrollX = 0;
                _cacheDirty = true;
                this.Invalidate();
            }
            return;
        }
        int maxScroll = Math.Max(0, _contentWidth - Math.Max(100, this.ClientSize.Width));
        int clamped = Math.Max(0, Math.Min(maxScroll, val));
        if (clamped == _scrollX) return;
        _scrollX = clamped;
        if (_hScroll.Value != clamped && clamped <= _hScroll.Maximum) {
            try { _hScroll.Value = clamped; } catch {}
        }
        _cacheDirty = true;
        this.Invalidate();
    }

    protected override void OnResize(EventArgs e) {
        base.OnResize(e);
        RecalcLayout();
        _cacheDirty = true;
        this.Invalidate();
    }

    protected override void Dispose(bool disposing) {
        if (disposing) {
            if (_canvasCache != null) { _canvasCache.Dispose(); _canvasCache = null; }
            foreach (Bitmap b in _picCache.Values) { if (b != null) b.Dispose(); }
            _picCache.Clear();
            foreach (Bitmap b in _bakedColorCache.Values) { if (b != null) b.Dispose(); }
            _bakedColorCache.Clear();
            foreach (Bitmap b in _bakedGrayCache.Values) { if (b != null) b.Dispose(); }
            _bakedGrayCache.Clear();
            if (_tip != null) { _tip.Dispose(); _tip = null; }
        }
        base.Dispose(disposing);
    }

    private void RecalcLayout() {
        int cw = Math.Max(160, this.ClientSize.Width);
        int ch = Math.Max(120, this.ClientSize.Height);

        if (FitToView) {
            _scrollX = 0;
            if (_hScroll.Visible) _hScroll.Visible = false;

            int maxCol = 0;
            float minRowY = 999f;
            float maxRowY = -999f;
            Dictionary<int, List<float>> colRows = new Dictionary<int, List<float>>();

            for (int i = 0; i < _nodes.Count; i++) {
                RoKTechNode n = _nodes[i];
                if (n.Branch != ActiveBranch) continue;
                if (n.Col > maxCol) maxCol = n.Col;
                if (n.RowY < minRowY) minRowY = n.RowY;
                if (n.RowY > maxRowY) maxRowY = n.RowY;
                List<float> rlist;
                if (!colRows.TryGetValue(n.Col, out rlist)) {
                    rlist = new List<float>();
                    colRows[n.Col] = rlist;
                }
                rlist.Add(n.RowY);
            }
            if (minRowY > maxRowY) { minRowY = 0f; maxRowY = 4f; }

            float minDiff = 1.1f;
            foreach (KeyValuePair<int, List<float>> kv in colRows) {
                List<float> rlist = kv.Value;
                if (rlist.Count > 1) {
                    rlist.Sort();
                    for (int k = 1; k < rlist.Count; k++) {
                        float d = rlist[k] - rlist[k - 1];
                        if (d > 0.05f && d < minDiff) minDiff = d;
                    }
                }
            }

            int numCols = Math.Max(1, maxCol + 1);
            int padX = 10;
            float availW = Math.Max(200f, cw - padX * 2f);
            float colStepF = availW / (float)numCols;
            float gapX = Math.Max(8f, Math.Min(16f, colStepF * 0.16f));
            int cardW = Math.Max(48, (int)Math.Floor(colStepF - gapX));

            int topPad = HeaderH + 14;
            int botPad = 14;
            float availH = Math.Max(180f, ch - topPad - botPad);
            float rowSpan = Math.Max(1f, maxRowY - minRowY);
            float maxSafeH = (minDiff * availH - (rowSpan + minDiff) * 5f) / (rowSpan + minDiff);
            int cardH = Math.Max(60, Math.Min(98, (int)Math.Floor(maxSafeH)));
            float rowStepF = (availH - cardH) / rowSpan;

            for (int i = 0; i < _nodes.Count; i++) {
                RoKTechNode n = _nodes[i];
                if (n.Branch != ActiveBranch) continue;
                int wx = padX + (int)Math.Round(n.Col * colStepF + (colStepF - cardW) * 0.5f);
                int wy = topPad + (int)Math.Round((n.RowY - minRowY) * rowStepF);
                n.Bounds = new Rectangle(wx, wy, cardW, cardH);
            }
            _contentWidth = cw;
            return;
        }

        if (!_hScroll.Visible) _hScroll.Visible = true;
        int maxColZ = 0;
        float minRowZ = 999f;
        float maxRowZ = -999f;
        for (int i = 0; i < _nodes.Count; i++) {
            RoKTechNode n = _nodes[i];
            if (n.Branch != ActiveBranch) continue;
            if (n.Col > maxColZ) maxColZ = n.Col;
            if (n.RowY < minRowZ) minRowZ = n.RowY;
            if (n.RowY > maxRowZ) maxRowZ = n.RowY;
        }
        if (minRowZ > maxRowZ) { minRowZ = 0f; maxRowZ = 4f; }
        float availHZ = Math.Max(220f, ch - ScrollH - TopPad - 18f);
        float rowSpanZ = Math.Max(1f, maxRowZ - minRowZ);
        float effRowStep = Math.Max(RowStep, Math.Min(108f, (availHZ - NodeH) / rowSpanZ));

        for (int i = 0; i < _nodes.Count; i++) {
            RoKTechNode n = _nodes[i];
            if (n.Branch != ActiveBranch) continue;
            int wx = LeftPad + n.Col * ColStep;
            int wy = TopPad + (int)Math.Round((n.RowY - minRowZ) * effRowStep);
            n.Bounds = new Rectangle(wx, wy, NodeW, NodeH);
        }
        _contentWidth = LeftPad * 2 + maxColZ * ColStep + NodeW + 24;
        if (_contentWidth <= cw) {
            _scrollX = 0;
            _hScroll.Maximum = 100;
            _hScroll.LargeChange = 100;
            _hScroll.Value = 0;
            _hScroll.Enabled = false;
        } else {
            _hScroll.Enabled = true;
            _hScroll.LargeChange = cw;
            _hScroll.Maximum = _contentWidth - 1;
            int maxVal = Math.Max(0, _contentWidth - cw);
            if (_scrollX > maxVal) _scrollX = maxVal;
            try { _hScroll.Value = _scrollX; } catch {}
        }
    }

    private Bitmap GetTechPic(string picName) {
        if (string.IsNullOrEmpty(picName) || string.IsNullOrEmpty(TechIconsDir)) return null;
        Bitmap bmp;
        if (_picCache.TryGetValue(picName, out bmp)) return bmp;
        try {
            string p = Path.Combine(TechIconsDir, picName + ".png");
            if (File.Exists(p)) {
                byte[] rawBytes = File.ReadAllBytes(p);
                using (MemoryStream ms = new MemoryStream(rawBytes)) {
                    using (Bitmap tmp = new Bitmap(ms)) {
                        bmp = new Bitmap(tmp.Width, tmp.Height, PixelFormat.Format32bppArgb);
                        using (Graphics g = Graphics.FromImage(bmp)) {
                            g.DrawImage(tmp, new Rectangle(0, 0, bmp.Width, bmp.Height));
                        }
                    }
                }
            }
        } catch {
            bmp = null;
        }
        _picCache[picName] = bmp;
        return bmp;
    }

    private Bitmap GetBakedIcon(string picName, int sz, bool lit, float radius) {
        if (sz <= 0) return null;
        string key = (picName ?? "") + "|" + sz.ToString();
        Dictionary<string, Bitmap> dict = lit ? _bakedColorCache : _bakedGrayCache;
        Bitmap cached;
        if (dict.TryGetValue(key, out cached)) return cached;

        Bitmap src = GetTechPic(picName);
        Bitmap outBmp = new Bitmap(sz, sz, PixelFormat.Format32bppPArgb);
        using (Graphics g = Graphics.FromImage(outBmp)) {
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.InterpolationMode = InterpolationMode.HighQualityBicubic;
            g.Clear(Color.Transparent);
            using (GraphicsPath gp = CreateRoundedRect(new RectangleF(0f, 0f, sz, sz), radius)) {
                g.SetClip(gp);
                using (SolidBrush brBg = new SolidBrush(Color.FromArgb(24, 38, 54))) {
                    g.FillRectangle(brBg, 0, 0, sz, sz);
                }
                if (src != null) {
                    Rectangle dst = new Rectangle(0, 0, sz, sz);
                    if (lit) {
                        g.DrawImage(src, dst, 0, 0, src.Width, src.Height, GraphicsUnit.Pixel);
                    } else {
                        using (ImageAttributes ia = new ImageAttributes()) {
                            ia.SetColorMatrix(s_grayMatrix);
                            g.DrawImage(src, dst, 0, 0, src.Width, src.Height, GraphicsUnit.Pixel, ia);
                        }
                    }
                }
            }
        }
        dict[key] = outBmp;
        return outBmp;
    }

    private Rectangle GetNodeScreenRectPadded(int typeId) {
        RoKTechNode n;
        if (typeId <= 0 || !_byId.TryGetValue(typeId, out n) || n.Branch != ActiveBranch) return Rectangle.Empty;
        return new Rectangle(n.Bounds.X - _scrollX - 6, n.Bounds.Y - 8, n.Bounds.Width + 12, n.Bounds.Height + 16);
    }

    private static GraphicsPath CreateRoundedRect(RectangleF r, float rad) {
        GraphicsPath gp = new GraphicsPath();
        float d = rad * 2f;
        if (d > r.Width) d = r.Width;
        if (d > r.Height) d = r.Height;
        gp.AddArc(r.X, r.Y, d, d, 180, 90);
        gp.AddArc(r.Right - d, r.Y, d, d, 270, 90);
        gp.AddArc(r.Right - d, r.Bottom - d, d, d, 0, 90);
        gp.AddArc(r.X, r.Bottom - d, d, d, 90, 90);
        gp.CloseFigure();
        return gp;
    }

    private static void DrawConnector(Graphics g, float x1, float y1, float x2, float y2, Pen pen) {
        if (Math.Abs(y1 - y2) < 1.5f) {
            g.DrawLine(pen, x1, y1, x2, y2);
            return;
        }
        float midX = x1 + 20f;
        if (x2 - x1 <= 60f) midX = (x1 + x2) * 0.5f;
        float rad = Math.Min(8f, Math.Min(Math.Abs(y2 - y1) * 0.45f, Math.Abs(midX - x1) * 0.8f));
        if (rad < 2f) {
            g.DrawLines(pen, new PointF[] { new PointF(x1, y1), new PointF(midX, y1), new PointF(midX, y2), new PointF(x2, y2) });
            return;
        }
        using (GraphicsPath path = new GraphicsPath()) {
            if (y2 > y1) {
                path.AddLine(x1, y1, midX - rad, y1);
                path.AddArc(midX - rad * 2f, y1, rad * 2f, rad * 2f, 270f, 90f);
                path.AddLine(midX, y1 + rad, midX, y2 - rad);
                path.AddArc(midX, y2 - rad * 2f, rad * 2f, rad * 2f, 180f, -90f);
                path.AddLine(midX + rad, y2, x2, y2);
            } else {
                path.AddLine(x1, y1, midX - rad, y1);
                path.AddArc(midX - rad * 2f, y1 - rad * 2f, rad * 2f, rad * 2f, 90f, -90f);
                path.AddLine(midX, y1 - rad, midX, y2 + rad);
                path.AddArc(midX, y2, rad * 2f, rad * 2f, 180f, 90f);
                path.AddLine(midX + rad, y2, x2, y2);
            }
            g.DrawPath(pen, path);
        }
    }

    private void EnsureCanvasCache(int cw, int ch) {
        if (_canvasCache == null || _canvasCache.Width != cw || _canvasCache.Height != ch) {
            if (_canvasCache != null) _canvasCache.Dispose();
            _canvasCache = new Bitmap(cw, ch, PixelFormat.Format32bppPArgb);
            _cacheDirty = true;
        }
        if (!_cacheDirty) return;
        _cacheDirty = false;
        using (Graphics g = Graphics.FromImage(_canvasCache)) {
            RenderTreeBaseLayer(g, cw, ch);
        }
    }

    private void RenderTreeBaseLayer(Graphics g, int cw, int ch) {
        g.SmoothingMode = SmoothingMode.AntiAlias;
        g.InterpolationMode = InterpolationMode.Bilinear;
        g.TextRenderingHint = System.Drawing.Text.TextRenderingHint.ClearTypeGridFit;

        // 1. Royal Ocean-Teal Rise of Kingdoms Background
        Rectangle bodyRect = new Rectangle(0, HeaderH, cw, Math.Max(10, ch - HeaderH));
        using (LinearGradientBrush bgBr = new LinearGradientBrush(bodyRect, Color.FromArgb(14, 88, 126), Color.FromArgb(7, 46, 70), LinearGradientMode.Vertical)) {
            g.FillRectangle(bgBr, bodyRect);
        }
        Rectangle midGlow = new Rectangle(0, HeaderH + bodyRect.Height / 5, cw, Math.Max(10, bodyRect.Height * 3 / 5));
        using (LinearGradientBrush glowBr = new LinearGradientBrush(midGlow, Color.FromArgb(0, 32, 148, 198), Color.FromArgb(42, 48, 178, 228), LinearGradientMode.Vertical)) {
            g.FillRectangle(glowBr, midGlow);
        }

        // Decorative Greek-key meander border strips
        using (Pen patPen = new Pen(Color.FromArgb(26, 148, 224, 255), 1.1f)) {
            int topY = HeaderH + 3;
            int botY = ch - 12;
            for (int px = -(_scrollX % 24); px < cw; px += 24) {
                g.DrawRectangle(patPen, px, topY, 10, 7);
                g.DrawLine(patPen, px + 10, topY + 7, px + 18, topY + 7);
                g.DrawRectangle(patPen, px, botY, 10, 7);
                g.DrawLine(patPen, px + 10, botY + 7, px + 18, botY + 7);
            }
        }

        // 2. Top Stone/Silver Header Bar
        Rectangle hdrRect = new Rectangle(0, 0, cw, HeaderH);
        using (LinearGradientBrush hdrBr = new LinearGradientBrush(hdrRect, Color.FromArgb(224, 228, 230), Color.FromArgb(182, 190, 194), LinearGradientMode.Vertical)) {
            g.FillRectangle(hdrBr, hdrRect);
        }
        using (Pen hdrLine = new Pen(Color.FromArgb(88, 110, 122), 1.5f)) {
            g.DrawLine(hdrLine, 0, HeaderH - 1, cw, HeaderH - 1);
        }
        using (StringFormat sfL = new StringFormat())
        using (StringFormat sfR = new StringFormat())
        using (Font fHdr = new Font("Segoe UI", 10.0f, FontStyle.Bold))
        using (SolidBrush bHdrShadow = new SolidBrush(Color.FromArgb(90, 255, 255, 255)))
        using (SolidBrush bHdr = new SolidBrush(Color.FromArgb(72, 68, 60))) {
            sfL.Alignment = StringAlignment.Near;
            sfL.LineAlignment = StringAlignment.Center;
            sfR.Alignment = StringAlignment.Far;
            sfR.LineAlignment = StringAlignment.Center;
            g.DrawString(HeaderTitle, fHdr, bHdrShadow, new RectangleF(15f, 1f, cw * 0.45f, HeaderH), sfL);
            g.DrawString(HeaderTitle, fHdr, bHdr, new RectangleF(14f, 0f, cw * 0.45f, HeaderH), sfL);
            if (!string.IsNullOrEmpty(SubHintText)) {
                using (Font fHint = new Font("Segoe UI", 8.0f, FontStyle.Bold))
                using (SolidBrush bHint = new SolidBrush(Color.FromArgb(42, 66, 86))) {
                    g.DrawString(SubHintText, fHint, bHint, new RectangleF(cw * 0.30f, 0f, cw * 0.70f - 12f, HeaderH), sfR);
                }
            }
        }

        Region oldClip = g.Clip;
        g.SetClip(bodyRect);

        // 3. Orthogonal Rounded Connectors (Locked first, then Active glowing)
        float wLocked = FitToView ? 1.8f : 2.6f;
        float wGlow   = FitToView ? 4.4f : 6.8f;
        float wActive = FitToView ? 2.1f : 3.1f;
        using (Pen lockedPen = new Pen(Color.FromArgb(185, 12, 34, 52), wLocked))
        using (Pen glowPen   = new Pen(Color.FromArgb(72, 72, 208, 255), wGlow))
        using (Pen activePen = new Pen(Color.FromArgb(245, 190, 242, 255), wActive)) {
            lockedPen.DashStyle = DashStyle.Custom;
            lockedPen.DashPattern = new float[] { 3.2f, 2.5f };
            lockedPen.LineJoin = LineJoin.Round;
            glowPen.LineJoin = LineJoin.Round;
            activePen.LineJoin = LineJoin.Round;

            for (int pass = 0; pass < 2; pass++) {
                for (int i = 0; i < _nodes.Count; i++) {
                    RoKTechNode child = _nodes[i];
                    if (child.Branch != ActiveBranch || child.Parents == null) continue;
                    for (int p = 0; p < child.Parents.Length; p++) {
                        RoKTechNode par;
                        if (!_byId.TryGetValue(child.Parents[p], out par) || par.Branch != ActiveBranch) continue;
                        bool isLit = (par.TargetLv > 0);
                        if ((pass == 0 && isLit) || (pass == 1 && !isLit)) continue;

                        float x1 = par.Bounds.Right - _scrollX - 1f;
                        float y1 = par.Bounds.Top + par.Bounds.Height * 0.5f;
                        float x2 = child.Bounds.Left - _scrollX + 1f;
                        float y2 = child.Bounds.Top + child.Bounds.Height * 0.5f;
                        if (Math.Max(x1, x2) < -20f || Math.Min(x1, x2) > cw + 20f) continue;

                        if (isLit) {
                            DrawConnector(g, x1, y1, x2, y2, glowPen);
                            DrawConnector(g, x1, y1, x2, y2, activePen);
                        } else {
                            DrawConnector(g, x1, y1, x2, y2, lockedPen);
                        }
                    }
                }
            }
        }

        // 4. Tech Cards (reusing shared Fonts, Brushes, Pens & pre-baked icons)
        float titlePt = FitToView ? (cw >= 1120 ? 7.0f : 6.4f) : 8.0f;
        float progPt  = FitToView ? 7.2f : 7.3f;
        float badgePt = FitToView ? 6.6f : 7.2f;

        using (Font fTitle = new Font("Segoe UI", titlePt, FontStyle.Bold))
        using (Font fProg  = new Font("Segoe UI", progPt, FontStyle.Bold))
        using (Font fBadge = new Font("Segoe UI", badgePt, FontStyle.Bold))
        using (SolidBrush brShadow = new SolidBrush(Color.FromArgb(80, 3, 18, 30)))
        using (SolidBrush brTxtLit = new SolidBrush(Color.FromArgb(14, 38, 62)))
        using (SolidBrush brTxtDim = new SolidBrush(Color.FromArgb(232, 242, 250)))
        using (SolidBrush brBarLit = new SolidBrush(Color.FromArgb(24, 68, 104)))
        using (SolidBrush brBarDim = new SolidBrush(Color.FromArgb(22, 48, 72)))
        using (SolidBrush brWhite  = new SolidBrush(Color.White))
        using (SolidBrush brBadge  = new SolidBrush(Color.FromArgb(217, 119, 6)))
        using (Pen pCardLit = new Pen(Color.FromArgb(232, 250, 255), 1.1f))
        using (Pen pCardDim = new Pen(Color.FromArgb(86, 136, 170), 1.1f))
        using (Pen pIcoFr   = new Pen(Color.FromArgb(170, 24, 32, 42), 1.0f))
        using (Pen pBadge   = new Pen(Color.FromArgb(254, 240, 138), 1.0f))
        using (StringFormat sfWrap = new StringFormat())
        using (StringFormat sfNoWrap = new StringFormat())
        using (StringFormat sfCenter = new StringFormat()) {
            sfWrap.Alignment = StringAlignment.Center;
            sfWrap.LineAlignment = StringAlignment.Center;
            sfWrap.Trimming = StringTrimming.EllipsisCharacter;
            sfNoWrap.Alignment = StringAlignment.Center;
            sfNoWrap.LineAlignment = StringAlignment.Center;
            sfNoWrap.Trimming = StringTrimming.EllipsisCharacter;
            sfNoWrap.FormatFlags = StringFormatFlags.NoWrap;
            sfCenter.Alignment = StringAlignment.Center;
            sfCenter.LineAlignment = StringAlignment.Center;

            for (int i = 0; i < _nodes.Count; i++) {
                RoKTechNode n = _nodes[i];
                if (n.Branch != ActiveBranch) continue;
                int sx = n.Bounds.X - _scrollX;
                int sy = n.Bounds.Y;
                int nw = n.Bounds.Width;
                int nh = n.Bounds.Height;
                if (sx + nw < -10 || sx > cw + 10) continue;

                int dispLv = n.TargetLv;
                bool isScheduled = (n.TargetLv > 0);
                bool isLit = isScheduled;

                if (FitToView) {
                    RectangleF cardSh = new RectangleF(sx + 1.5f, sy + 2.5f, nw, nh);
                    using (GraphicsPath gpSh = CreateRoundedRect(cardSh, 6f)) {
                        g.FillPath(brShadow, gpSh);
                    }

                    RectangleF cardRect = new RectangleF(sx, sy, nw, nh);
                    using (GraphicsPath gpCard = CreateRoundedRect(cardRect, 6f)) {
                        Color cTop = isLit ? Color.FromArgb(206, 244, 255) : Color.FromArgb(52, 98, 132);
                        Color cBot = isLit ? Color.FromArgb(136, 210, 246) : Color.FromArgb(30, 68, 98);
                        using (LinearGradientBrush brCard = new LinearGradientBrush(cardRect, cTop, cBot, LinearGradientMode.Vertical)) {
                            g.FillPath(brCard, gpCard);
                        }
                        g.DrawPath(isLit ? pCardLit : pCardDim, gpCard);
                    }

                    int barH = 14;
                    int barY = sy + nh - barH - 3;
                    int icoSz = Math.Max(24, Math.Min(36, Math.Min(nw - 16, nh - 42)));
                    int icoX = sx + (nw - icoSz) / 2;
                    int icoY = sy + 4;
                    RectangleF icoFr = new RectangleF(icoX, icoY, icoSz, icoSz);
                    using (GraphicsPath gpIco = CreateRoundedRect(icoFr, 6f)) {
                        Color frTop = isLit ? Color.FromArgb(254, 240, 138) : Color.FromArgb(200, 210, 220);
                        Color frBot = isLit ? Color.FromArgb(180, 83, 9)    : Color.FromArgb(94, 110, 132);
                        using (LinearGradientBrush brFr = new LinearGradientBrush(icoFr, frTop, frBot, LinearGradientMode.Vertical)) {
                            g.FillPath(brFr, gpIco);
                        }
                        Bitmap baked = GetBakedIcon(n.Pic, icoSz - 4, isLit, 4f);
                        if (baked != null) {
                            g.DrawImageUnscaled(baked, icoX + 2, icoY + 2);
                        }
                        g.DrawPath(pIcoFr, gpIco);
                    }

                    float nameTop = icoY + icoSz + 1f;
                    float nameH = Math.Max(14f, barY - nameTop - 1f);
                    RectangleF nameRect = new RectangleF(sx + 2f, nameTop, nw - 4f, nameH);
                    g.DrawString(n.Name, fTitle, isLit ? brTxtLit : brTxtDim, nameRect, sfWrap);

                    RectangleF barBg = new RectangleF(sx + 4f, barY, nw - 8f, barH);
                    using (GraphicsPath gpBar = CreateRoundedRect(barBg, 4f)) {
                        g.FillPath(isLit ? brBarLit : brBarDim, gpBar);
                    }
                    if (dispLv > 0) {
                        float ratio = Math.Min(1f, (float)dispLv / (float)n.MaxLv);
                        float fw = Math.Max(8f, barBg.Width * ratio);
                        RectangleF barFill = new RectangleF(barBg.X, barBg.Y, fw, barBg.Height);
                        using (GraphicsPath gpFill = CreateRoundedRect(barFill, 4f)) {
                            Color f1 = (dispLv >= n.MaxLv) ? Color.FromArgb(56, 189, 248) : Color.FromArgb(34, 197, 94);
                            Color f2 = (dispLv >= n.MaxLv) ? Color.FromArgb(2, 132, 199)  : Color.FromArgb(21, 128, 61);
                            using (LinearGradientBrush brF = new LinearGradientBrush(barFill, f1, f2, LinearGradientMode.Vertical)) {
                                g.FillPath(brF, gpFill);
                            }
                        }
                    }
                    g.DrawString(dispLv.ToString() + "/" + n.MaxLv.ToString(), fProg, brWhite, barBg, sfCenter);

                    if (isScheduled && n.OrderIndex > 0) {
                        string bdgTxt = "#" + n.OrderIndex.ToString();
                        SizeF bsz = g.MeasureString(bdgTxt, fBadge);
                        float bw = Math.Max(20f, bsz.Width + 5f);
                        RectangleF bdgRect = new RectangleF(sx + nw - bw + 3f, sy - 5f, bw, 15f);
                        using (GraphicsPath gpB = CreateRoundedRect(bdgRect, 5f)) {
                            g.FillPath(brBadge, gpB);
                            g.DrawPath(pBadge, gpB);
                            g.DrawString(bdgTxt, fBadge, brWhite, bdgRect, sfCenter);
                        }
                    }
                    continue;
                }

                // Detailed Zoomed Pill Layout (166 x 54)
                RectangleF cardShadow = new RectangleF(sx + 2f, sy + 5f, NodeW, NodeH - 4f);
                using (GraphicsPath gpSh = CreateRoundedRect(cardShadow, 8f)) {
                    g.FillPath(brShadow, gpSh);
                }

                RectangleF pillRect = new RectangleF(sx + 38f, sy + 5f, NodeW - 38f, 44f);
                using (GraphicsPath gpPill = CreateRoundedRect(pillRect, 7f)) {
                    Color cTop = isLit ? Color.FromArgb(204, 242, 255) : Color.FromArgb(62, 112, 148);
                    Color cBot = isLit ? Color.FromArgb(138, 212, 246) : Color.FromArgb(38, 80, 112);
                    using (LinearGradientBrush brPill = new LinearGradientBrush(pillRect, cTop, cBot, LinearGradientMode.Vertical)) {
                        g.FillPath(brPill, gpPill);
                    }
                    g.DrawPath(isLit ? pCardLit : pCardDim, gpPill);
                }

                RectangleF nameRectZ = new RectangleF(sx + 53f, sy + 7f, NodeW - 56f, 22f);
                g.DrawString(n.Name, fTitle, isLit ? brTxtLit : brTxtDim, nameRectZ, sfNoWrap);

                RectangleF barBgZ = new RectangleF(sx + 54f, sy + 30f, NodeW - 60f, 13f);
                using (GraphicsPath gpBar = CreateRoundedRect(barBgZ, 5f)) {
                    g.FillPath(isLit ? brBarLit : brBarDim, gpBar);
                }
                if (dispLv > 0) {
                    float ratio = Math.Min(1f, (float)dispLv / (float)n.MaxLv);
                    float fw = Math.Max(10f, barBgZ.Width * ratio);
                    RectangleF barFill = new RectangleF(barBgZ.X, barBgZ.Y, fw, barBgZ.Height);
                    using (GraphicsPath gpFill = CreateRoundedRect(barFill, 5f)) {
                        Color f1 = (dispLv >= n.MaxLv) ? Color.FromArgb(56, 189, 248) : Color.FromArgb(34, 197, 94);
                        Color f2 = (dispLv >= n.MaxLv) ? Color.FromArgb(2, 132, 199)  : Color.FromArgb(21, 128, 61);
                        using (LinearGradientBrush brF = new LinearGradientBrush(barFill, f1, f2, LinearGradientMode.Vertical)) {
                            g.FillPath(brF, gpFill);
                        }
                    }
                }
                g.DrawString(dispLv.ToString() + "/" + n.MaxLv.ToString(), fProg, brWhite, barBgZ, sfCenter);

                RectangleF icoFrame = new RectangleF(sx, sy + 2f, 50f, 50f);
                using (GraphicsPath gpIco = CreateRoundedRect(icoFrame, 8f)) {
                    Color frTop = isLit ? Color.FromArgb(254, 240, 138) : Color.FromArgb(212, 220, 228);
                    Color frBot = isLit ? Color.FromArgb(180, 83, 9)    : Color.FromArgb(100, 116, 139);
                    using (LinearGradientBrush brFr = new LinearGradientBrush(icoFrame, frTop, frBot, LinearGradientMode.Vertical)) {
                        g.FillPath(brFr, gpIco);
                    }
                    Bitmap bakedZ = GetBakedIcon(n.Pic, 44, isLit, 6f);
                    if (bakedZ != null) {
                        g.DrawImageUnscaled(bakedZ, sx + 3, sy + 5);
                    }
                    g.DrawPath(pIcoFr, gpIco);
                }

                if (isScheduled && n.OrderIndex > 0) {
                    string bdgTxt = "#" + n.OrderIndex.ToString();
                    SizeF bsz = g.MeasureString(bdgTxt, fBadge);
                    float bw = Math.Max(24f, bsz.Width + 8f);
                    RectangleF bdgRect = new RectangleF(sx + NodeW - bw + 3f, sy - 3f, bw, 17f);
                    using (GraphicsPath gpB = CreateRoundedRect(bdgRect, 6f)) {
                        g.FillPath(brBadge, gpB);
                        g.DrawPath(pBadge, gpB);
                        g.DrawString(bdgTxt, fBadge, brWhite, bdgRect, sfCenter);
                    }
                }
            }
        }

        g.Clip = oldClip;
    }

    private void DrawNodeHighlight(Graphics g, int typeId, Color col, float width) {
        RoKTechNode n;
        if (typeId <= 0 || !_byId.TryGetValue(typeId, out n) || n.Branch != ActiveBranch) return;
        int sx = n.Bounds.X - _scrollX;
        int sy = n.Bounds.Y;
        RectangleF r = FitToView
            ? new RectangleF(sx, sy, n.Bounds.Width, n.Bounds.Height)
            : new RectangleF(sx + 38f, sy + 5f, NodeW - 38f, 44f);
        float rad = FitToView ? 6f : 7f;
        using (GraphicsPath gp = CreateRoundedRect(r, rad))
        using (Pen p = new Pen(col, width)) {
            g.DrawPath(p, gp);
        }
    }

    protected override void OnPaint(PaintEventArgs e) {
        int cw = Math.Max(10, this.ClientSize.Width);
        int effScrollH = FitToView ? 0 : ScrollH;
        int ch = Math.Max(40, this.ClientSize.Height - effScrollH);

        EnsureCanvasCache(cw, ch);

        Graphics g = e.Graphics;
        g.DrawImageUnscaled(_canvasCache, 0, 0);

        // Lightweight hover & selection highlight overlays (< 0.1 ms)
        if (HoveredTypeId > 0 || SelectedTypeId > 0) {
            g.SmoothingMode = SmoothingMode.AntiAlias;
            if (HoveredTypeId > 0 && HoveredTypeId != SelectedTypeId) {
                DrawNodeHighlight(g, HoveredTypeId, Color.White, 2.0f);
            }
            if (SelectedTypeId > 0) {
                DrawNodeHighlight(g, SelectedTypeId, Color.FromArgb(250, 204, 21), 2.2f);
            }
        }
    }

    private RoKTechNode HitTestNode(int mouseX, int mouseY) {
        int effScrollH = FitToView ? 0 : ScrollH;
        if (mouseY <= HeaderH || mouseY >= this.ClientSize.Height - effScrollH) return null;
        int wx = mouseX + _scrollX;
        int wy = mouseY;
        for (int i = _nodes.Count - 1; i >= 0; i--) {
            RoKTechNode n = _nodes[i];
            if (n.Branch != ActiveBranch) continue;
            if (n.Bounds.Contains(wx, wy)) return n;
        }
        return null;
    }

    private string BuildNodeTooltip(RoKTechNode hit) {
        if (hit == null) return "";
        string st = hit.TargetLv > 0
            ? ("L\u1ecbch: " + hit.TargetLv + "/" + hit.MaxLv + " (#" + hit.OrderIndex + ")")
            : ("Ch\u01b0a ch\u1ecdn (0/" + hit.MaxLv + ")");
        string curTxt = hit.CurLv > 0 ? (" | Trong Game: Lv " + hit.CurLv + "/" + hit.MaxLv) : "";
        return hit.Name + " [HV Lv" + hit.CampusLv + "] - " + st + curTxt + "\nChu\u1ed9t tr\u00e1i: +1 c\u1ea5p | Chu\u1ed9t ph\u1ea3i: -1 c\u1ea5p (Shift+Click: Max/H\u1ee7y)";
    }

    private void UpdateTooltipFast(RoKTechNode hit) {
        string t = BuildNodeTooltip(hit);
        if (t != _lastTipText) {
            _lastTipText = t;
            _tip.SetToolTip(this, t);
        }
    }

    protected override void OnMouseDown(MouseEventArgs e) {
        base.OnMouseDown(e);
        this.Focus();
        int effScrollH = FitToView ? 0 : ScrollH;
        if (!FitToView && _contentWidth > this.ClientSize.Width && e.Button == MouseButtons.Left && e.Y > HeaderH && e.Y < this.ClientSize.Height - effScrollH) {
            _dragging = true;
            _dragMoved = false;
            _dragStartX = e.X;
            _dragStartScroll = _scrollX;
        }
    }

    protected override void OnMouseMove(MouseEventArgs e) {
        base.OnMouseMove(e);
        if (_dragging) {
            int dx = e.X - _dragStartX;
            if (Math.Abs(dx) > 6) {
                _dragMoved = true;
                this.Cursor = Cursors.SizeWE;
                SetScrollX(_dragStartScroll - dx);
                return;
            }
        }
        RoKTechNode hit = HitTestNode(e.X, e.Y);
        int newHov = (hit != null) ? hit.TypeId : 0;
        if (newHov != HoveredTypeId) {
            int oldHov = HoveredTypeId;
            HoveredTypeId = newHov;
            this.Cursor = (hit != null) ? Cursors.Hand : Cursors.Default;
            UpdateTooltipFast(hit);
            Rectangle rOld = GetNodeScreenRectPadded(oldHov);
            Rectangle rNew = GetNodeScreenRectPadded(newHov);
            if (!rOld.IsEmpty) this.Invalidate(rOld);
            if (!rNew.IsEmpty) this.Invalidate(rNew);
        }
    }

    protected override void OnMouseLeave(EventArgs e) {
        base.OnMouseLeave(e);
        if (HoveredTypeId != 0) {
            int oldHov = HoveredTypeId;
            HoveredTypeId = 0;
            this.Cursor = Cursors.Default;
            UpdateTooltipFast(null);
            Rectangle rOld = GetNodeScreenRectPadded(oldHov);
            if (!rOld.IsEmpty) this.Invalidate(rOld);
        }
    }

    protected override void OnMouseUp(MouseEventArgs e) {
        base.OnMouseUp(e);
        bool wasDrag = _dragMoved;
        _dragging = false;
        _dragMoved = false;
        this.Cursor = (HoveredTypeId > 0) ? Cursors.Hand : Cursors.Default;
        if (wasDrag) return;
        if (e.Button != MouseButtons.Left && e.Button != MouseButtons.Right) return;

        RoKTechNode hit = HitTestNode(e.X, e.Y);
        if (hit != null) {
            int prevSel = SelectedTypeId;
            SelectedTypeId = hit.TypeId;
            if (NodeClicked != null) {
                RoKTechClickEventArgs args = new RoKTechClickEventArgs();
                args.TypeId = hit.TypeId;
                args.Button = e.Button;
                args.IsDoubleClick = false;
                NodeClicked(this, args);
            }
            UpdateTooltipFast(hit);
            if (!_cacheDirty && prevSel != SelectedTypeId) {
                Rectangle rOld = GetNodeScreenRectPadded(prevSel);
                Rectangle rNew = GetNodeScreenRectPadded(SelectedTypeId);
                if (!rOld.IsEmpty) this.Invalidate(rOld);
                if (!rNew.IsEmpty) this.Invalidate(rNew);
            }
        }
    }

    protected override void OnMouseWheel(MouseEventArgs e) {
        base.OnMouseWheel(e);
        if (!FitToView) {
            SetScrollX(_scrollX - (e.Delta * 2 / 3));
        }
    }
}

public class RoKTalentNode {
    public int Id;
    public int Tree;
    public int BranchIndex;
    public int Col;
    public float RowY;
    public string Name;
    public string Pic;
    public int MaxLv;
    public int CurLv;
    public int TargetLv;
    public int OrderIndex;
    public int[] Parents;
    public PointF Center;
    public float Radius;
    public RectangleF Bounds;
    public bool HasGamePos;
    public float GX;
    public float GY;
    public bool IsCore;
}

public class RoKRadialTalentTreeView : Control {
    private List<RoKTalentNode> _nodes = new List<RoKTalentNode>();
    private Dictionary<int, RoKTalentNode> _byId = new Dictionary<int, RoKTalentNode>();
    private Dictionary<string, Bitmap> _picCache = new Dictionary<string, Bitmap>(StringComparer.OrdinalIgnoreCase);
    private ToolTip _tip;

    private float _panX = 0f;
    private float _panY = 0f;
    private float _zoom = 1.0f;
    private bool _panning = false;
    private Point _panStart;
    private float _panStartX = 0f;
    private float _panStartY = 0f;

    public string TalentIconsDir = "";
    public int HeroId = 0;
    public string HeroName = "";
    public int HeroRare = 5;
    public int[] BranchTrees = new int[] { 1, 7, 11 };
    public string[] BranchNames = new string[] { "Nhanh 1", "Nhanh 2", "Nhanh 3" };
    public string[] BranchIcons = new string[] { "", "", "" };
    public string HeroPortraitPath = "";
    private Bitmap _portraitBmp = null;
    private string _portraitLoaded = null;

    private Bitmap GetPortrait() {
        if (_portraitLoaded == HeroPortraitPath) return _portraitBmp;
        _portraitLoaded = HeroPortraitPath;
        _portraitBmp = null;
        try {
            if (!string.IsNullOrEmpty(HeroPortraitPath) && File.Exists(HeroPortraitPath)) {
                byte[] raw = File.ReadAllBytes(HeroPortraitPath);
                using (MemoryStream ms = new MemoryStream(raw)) {
                    using (Bitmap tmp = new Bitmap(ms)) { _portraitBmp = new Bitmap(tmp); }
                }
            }
        } catch { _portraitBmp = null; }
        return _portraitBmp;
    }
    public Color[] BranchColors = new Color[] {
        Color.FromArgb(235, 78, 61),
        Color.FromArgb(245, 158, 11),
        Color.FromArgb(6, 182, 212)
    };

    public int SelectedNodeId = 0;
    public int HoveredNodeId = 0;
    public int HoveredSector = -1;

    public event EventHandler<RoKTechClickEventArgs> NodeClicked;
    public event EventHandler<int> SectorClicked;

    public RoKRadialTalentTreeView() {
        this.DoubleBuffered = true;
        this.SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.UserPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw | ControlStyles.Selectable, true);
        this.BackColor = Color.FromArgb(7, 16, 29);
        this.Cursor = Cursors.Hand;
        _tip = new ToolTip();
        _tip.InitialDelay = 150;
        _tip.ReshowDelay = 75;
    }

    public void ClearNodes() {
        _nodes.Clear();
        _byId.Clear();
        RecalcLayout();
        this.Invalidate();
    }

    public void AddNode(int id, int tree, int branchIndex, int col, float rowY, string name, string pic, int maxLv, int[] parents) {
        RoKTalentNode n = new RoKTalentNode();
        n.Id = id;
        n.Tree = tree;
        n.BranchIndex = Math.Max(0, Math.Min(2, branchIndex));
        n.Col = col;
        n.RowY = rowY;
        n.Name = name ?? ("Talent #" + id.ToString());
        n.Pic = pic ?? "";
        n.MaxLv = Math.Max(1, maxLv);
        n.Parents = parents ?? new int[0];
        _nodes.Add(n);
        _byId[id] = n;
    }

    public void SetHeroInfo(int heroId, string heroName, int rare, int[] branchTrees, string[] branchNames) {
        HeroId = heroId;
        HeroName = heroName ?? "";
        HeroRare = rare;
        if (branchTrees != null && branchTrees.Length >= 3) {
            BranchTrees = branchTrees;
        }
        if (branchNames != null && branchNames.Length >= 3) {
            BranchNames = branchNames;
        }
        ResetView();
    }

    public void ResetView() {
        _panX = 0f;
        _panY = 0f;
        _zoom = 1.0f;
        RecalcLayout();
        this.Invalidate();
    }

    public void UpdateNodeState(int id, int curLv, int targetLv, int orderIdx) {
        RoKTalentNode n;
        if (_byId.TryGetValue(id, out n)) {
            n.CurLv = Math.Max(0, curLv);
            n.TargetLv = Math.Max(0, Math.Min(n.MaxLv, targetLv));
            n.OrderIndex = Math.Max(0, orderIdx);
        }
    }

    public void ResetAllPlanStates() {
        for (int i = 0; i < _nodes.Count; i++) {
            _nodes[i].TargetLv = 0;
            _nodes[i].OrderIndex = 0;
        }
    }

    public void RefreshTree() {
        RecalcLayout();
        this.Invalidate();
    }

    protected override void OnResize(EventArgs e) {
        base.OnResize(e);
        RecalcLayout();
    }

    public void SetNodeGamePos(int id, float gx, float gy, bool isCore) {
        RoKTalentNode n;
        if (_byId.TryGetValue(id, out n)) {
            n.HasGamePos = true;
            n.GX = gx;
            n.GY = gy;
            n.IsCore = isCore;
        }
    }

    private float _ui = 1.0f;
    private float _hubX = 0f;
    private float _hubY = 0f;
    private bool _gameLayout = false;

    private void RecalcLayout() {
        int cw = Math.Max(10, this.ClientSize.Width);
        int ch = Math.Max(10, this.ClientSize.Height);

        // Authentic in-game layout (hero_talents.lb TalentPrefab coordinates)
        bool allGame = _nodes.Count > 0;
        float minX = -70f, maxX = 70f, minY = -70f, maxY = 70f;
        for (int i = 0; i < _nodes.Count; i++) {
            RoKTalentNode n = _nodes[i];
            if (!n.HasGamePos) { allGame = false; break; }
            if (n.GX - 30f < minX) minX = n.GX - 30f;
            if (n.GX + 30f > maxX) maxX = n.GX + 30f;
            if (n.GY - 30f < minY) minY = n.GY - 30f;
            if (n.GY + 36f > maxY) maxY = n.GY + 36f;
        }
        _gameLayout = allGame;

        if (allGame) {
            float availW = Math.Max(60f, cw - 24f);
            float availH = Math.Max(60f, ch - 64f);
            float fit = Math.Min(availW / (maxX - minX), availH / (maxY - minY));
            float sc = fit * _zoom;
            _ui = sc / 0.85f;
            _hubX = cw * 0.5f - ((minX + maxX) * 0.5f) * sc + _panX;
            _hubY = 30f + ch * 0.5f - 12f - ((minY + maxY) * 0.5f) * sc + _panY;
            for (int i = 0; i < _nodes.Count; i++) {
                RoKTalentNode n = _nodes[i];
                float nx = _hubX + n.GX * sc;
                float ny = _hubY + n.GY * sc;
                n.Center = new PointF(nx, ny);
                float r = (n.IsCore ? 23f : 17f) * sc;
                if (r < 7f) r = 7f;
                n.Radius = r;
                n.Bounds = new RectangleF(nx - r, ny - r, r * 2f, r * 2f);
            }
            return;
        }

        _ui = _zoom;
        _hubX = (float)cw * 0.5f + _panX;
        _hubY = (float)ch * 0.5f + 10f + _panY;
        float cx = _hubX;
        float cy = _hubY;

        float startR = 76f * _zoom;
        float stepCol = 32f * _zoom;
        float stepRow = 28f * _zoom;

        for (int i = 0; i < _nodes.Count; i++) {
            RoKTalentNode n = _nodes[i];
            int bIdx = n.BranchIndex;
            float angleDeg = (bIdx == 0) ? -90f : ((bIdx == 1) ? 150f : 30f);
            float rad = angleDeg * (float)Math.PI / 180f;
            float cosT = (float)Math.Cos(rad);
            float sinT = (float)Math.Sin(rad);

            float u = startR + n.Col * stepCol;
            float v = (n.RowY - 2.0f) * stepRow;

            float nx = cx + (u * cosT - v * sinT);
            float ny = cy + (u * sinT + v * cosT);

            n.Center = new PointF(nx, ny);
            float r = (n.Col == 7 || n.MaxLv == 1) ? (17f * _zoom) : (13.5f * _zoom);
            if (r < 8f) r = 8f;
            n.Radius = r;
            n.Bounds = new RectangleF(nx - r, ny - r, r * 2f, r * 2f);
        }
    }

    private Bitmap GetTalentPic(string picName) {
        if (string.IsNullOrEmpty(picName) || string.IsNullOrEmpty(TalentIconsDir)) return null;
        Bitmap bmp;
        if (_picCache.TryGetValue(picName, out bmp)) return bmp;
        try {
            string p = Path.Combine(TalentIconsDir, picName + ".png");
            if (File.Exists(p)) {
                byte[] rawBytes = File.ReadAllBytes(p);
                using (MemoryStream ms = new MemoryStream(rawBytes)) {
                    using (Bitmap tmp = new Bitmap(ms)) {
                        bmp = new Bitmap(tmp.Width, tmp.Height, PixelFormat.Format32bppArgb);
                        using (Graphics g = Graphics.FromImage(bmp)) {
                            g.DrawImage(tmp, new Rectangle(0, 0, bmp.Width, bmp.Height));
                        }
                    }
                }
            }
        } catch {
            bmp = null;
        }
        _picCache[picName] = bmp;
        return bmp;
    }

    private static GraphicsPath CreateRoundedRect(RectangleF r, float rad) {
        GraphicsPath gp = new GraphicsPath();
        float d = rad * 2f;
        if (d > r.Width) d = r.Width;
        if (d > r.Height) d = r.Height;
        gp.AddArc(r.X, r.Y, d, d, 180, 90);
        gp.AddArc(r.Right - d, r.Y, d, d, 270, 90);
        gp.AddArc(r.Right - d, r.Bottom - d, d, d, 0, 90);
        gp.AddArc(r.X, r.Bottom - d, d, d, 90, 90);
        gp.CloseFigure();
        return gp;
    }

    private RoKTalentNode HitTestNode(int x, int y) {
        for (int i = _nodes.Count - 1; i >= 0; i--) {
            RoKTalentNode n = _nodes[i];
            float dx = (float)x - n.Center.X;
            float dy = (float)y - n.Center.Y;
            float hitR = n.Radius + 4f * _ui;
            if ((dx * dx + dy * dy) <= (hitR * hitR)) {
                return n;
            }
        }
        return null;
    }

    private int HitTestSector(int x, int y) {
        float cx = _hubX;
        float cy = _hubY;
        float dx = (float)x - cx;
        float dy = (float)y - cy;
        float dist = (float)Math.Sqrt(dx * dx + dy * dy);
        float hexR = 54f * _ui;
        if (dist > hexR || dist < 18f * _ui) return -1;

        double ang = Math.Atan2(dy, dx) * 180.0 / Math.PI;
        if (ang >= -150.0 && ang < -30.0) return 0;
        if (ang >= -30.0 && ang < 90.0) return 2;
        return 1;
    }

    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics;
        g.SmoothingMode = SmoothingMode.AntiAlias;
        g.InterpolationMode = InterpolationMode.HighQualityBicubic;
        g.TextRenderingHint = System.Drawing.Text.TextRenderingHint.ClearTypeGridFit;

        int cw = Math.Max(10, this.ClientSize.Width);
        int ch = Math.Max(10, this.ClientSize.Height);

        float cx = _hubX;
        float cy = _hubY;
        float hexR = 54f * _ui;

        // 1. Celestial Deep Midnight Canvas Background
        Rectangle bgRect = new Rectangle(0, 0, cw, ch);
        using (LinearGradientBrush bgBr = new LinearGradientBrush(bgRect, Color.FromArgb(7, 15, 27), Color.FromArgb(10, 26, 44), LinearGradientMode.Vertical)) {
            g.FillRectangle(bgBr, bgRect);
        }

        // Nebula glow behind center hub
        float nebR = Math.Min(cw, ch) * 0.45f * _ui;
        if (nebR > 30f) {
            using (GraphicsPath nebPath = new GraphicsPath()) {
                nebPath.AddEllipse(cx - nebR, cy - nebR, nebR * 2f, nebR * 2f);
                using (PathGradientBrush pgb = new PathGradientBrush(nebPath)) {
                    pgb.CenterColor = Color.FromArgb(42, 14, 116, 144);
                    pgb.SurroundColors = new Color[] { Color.FromArgb(0, 7, 15, 27) };
                    g.FillPath(pgb, nebPath);
                }
            }
        }

        // Faint constellation guide rings
        float startR = 76f * _ui;
        float stepCol = 32f * _ui;
        using (Pen ringPen = new Pen(Color.FromArgb(18, 56, 189, 248), 1f)) {
            ringPen.DashStyle = DashStyle.Dash;
            int[] ringIndices = _gameLayout ? new int[] { 0, 3, 6, 9 } : new int[] { 0, 1, 3, 5, 7 };
            for (int ri = 0; ri < ringIndices.Length; ri++) {
                float rr = startR + ringIndices[ri] * stepCol;
                if (rr > 10f) {
                    g.DrawEllipse(ringPen, cx - rr, cy - rr, rr * 2f, rr * 2f);
                }
            }
        }

        // 3 Radial Axis Lines (120-degree symmetry)
        if (!_gameLayout) using (Pen axisPen = new Pen(Color.FromArgb(22, 56, 189, 248), 1.2f)) {
            axisPen.DashStyle = DashStyle.Dot;
            float maxAxisR = startR + 7f * stepCol + 20f * _ui;
            float[] axisAngles = new float[] { -90f, 150f, 30f };
            for (int a = 0; a < 3; a++) {
                float arad = axisAngles[a] * (float)Math.PI / 180f;
                g.DrawLine(axisPen, cx, cy, cx + maxAxisR * (float)Math.Cos(arad), cy + maxAxisR * (float)Math.Sin(arad));
            }
        }

        // 2. Connections between nodes (Inactive first, then Active Glowing on top)
        for (int pass = 0; pass < 2; pass++) {
            for (int i = 0; i < _nodes.Count; i++) {
                RoKTalentNode child = _nodes[i];
                if (child.Parents == null || child.Parents.Length == 0) {
                    if (child.Col == 0) {
                        bool isLit = (child.TargetLv > 0 || child.CurLv > 0);
                        if ((pass == 0 && isLit) || (pass == 1 && !isLit)) continue;

                        float angleDeg = (child.BranchIndex == 0) ? -90f : ((child.BranchIndex == 1) ? 150f : 30f);
                        float rad = angleDeg * (float)Math.PI / 180f;
                        float hx = cx + hexR * (float)Math.Cos(rad);
                        float hy = cy + hexR * (float)Math.Sin(rad);

                        if (isLit) {
                            Color bCol = BranchColors[child.BranchIndex];
                            using (Pen pGlow = new Pen(Color.FromArgb(70, bCol.R, bCol.G, bCol.B), 7.5f * _ui) { StartCap = LineCap.Round, EndCap = LineCap.Round })
                            using (Pen pLine = new Pen(Color.FromArgb(220, bCol.R, bCol.G, bCol.B), 3.2f * _ui) { StartCap = LineCap.Round, EndCap = LineCap.Round })
                            using (Pen pCore = new Pen(Color.FromArgb(255, 255, 255, 255), 1.2f * _ui) { StartCap = LineCap.Round, EndCap = LineCap.Round }) {
                                g.DrawLine(pGlow, hx, hy, child.Center.X, child.Center.Y);
                                g.DrawLine(pLine, hx, hy, child.Center.X, child.Center.Y);
                                g.DrawLine(pCore, hx, hy, child.Center.X, child.Center.Y);
                            }
                        } else {
                            using (Pen pDark = new Pen(_gameLayout ? Color.FromArgb(120, 120, 135, 150) : Color.FromArgb(150, 52, 78, 104), (_gameLayout ? 1.1f : 1.4f) * _ui)) {
                                g.DrawLine(pDark, hx, hy, child.Center.X, child.Center.Y);
                            }
                        }
                    }
                    continue;
                }

                for (int p = 0; p < child.Parents.Length; p++) {
                    RoKTalentNode par;
                    if (!_byId.TryGetValue(child.Parents[p], out par)) continue;

                    bool isLit = (par.TargetLv > 0 && child.TargetLv > 0);
                    if ((pass == 0 && isLit) || (pass == 1 && !isLit)) continue;

                    if (isLit) {
                        Color bCol = BranchColors[child.BranchIndex];
                        using (Pen pGlow = new Pen(Color.FromArgb(70, bCol.R, bCol.G, bCol.B), 7.5f * _ui) { StartCap = LineCap.Round, EndCap = LineCap.Round })
                        using (Pen pLine = new Pen(Color.FromArgb(220, bCol.R, bCol.G, bCol.B), 3.2f * _ui) { StartCap = LineCap.Round, EndCap = LineCap.Round })
                        using (Pen pCore = new Pen(Color.FromArgb(255, 255, 255, 255), 1.2f * _ui) { StartCap = LineCap.Round, EndCap = LineCap.Round }) {
                            g.DrawLine(pGlow, par.Center.X, par.Center.Y, child.Center.X, child.Center.Y);
                            g.DrawLine(pLine, par.Center.X, par.Center.Y, child.Center.X, child.Center.Y);
                            g.DrawLine(pCore, par.Center.X, par.Center.Y, child.Center.X, child.Center.Y);
                        }
                    } else {
                        using (Pen pDark = new Pen(_gameLayout ? Color.FromArgb(120, 120, 135, 150) : Color.FromArgb(150, 52, 78, 104), (_gameLayout ? 1.1f : 1.4f) * _ui)) {
                            g.DrawLine(pDark, par.Center.X, par.Center.Y, child.Center.X, child.Center.Y);
                        }
                    }
                }
            }
        }

        // 3. Central Hexagonal Hub (3 Colored Petal Sectors)
        PointF[] hexV = new PointF[6];
        float[] vAngles = new float[] { -150f, -90f, -30f, 30f, 90f, 150f };
        for (int v = 0; v < 6; v++) {
            float vrad = vAngles[v] * (float)Math.PI / 180f;
            hexV[v] = new PointF(cx + hexR * (float)Math.Cos(vrad), cy + hexR * (float)Math.Sin(vrad));
        }

        PointF[][] sectorPolys = new PointF[][] {
            new PointF[] { new PointF(cx, cy), hexV[0], hexV[1], hexV[2] },
            new PointF[] { new PointF(cx, cy), hexV[0], hexV[5], hexV[4] },
            new PointF[] { new PointF(cx, cy), hexV[2], hexV[3], hexV[4] }
        };

        int[] branchPts = new int[3];
        int totalPts = 0;
        for (int i = 0; i < _nodes.Count; i++) {
            int b = _nodes[i].BranchIndex;
            branchPts[b] += _nodes[i].TargetLv;
            totalPts += _nodes[i].TargetLv;
        }

        for (int s = 0; s < 3; s++) {
            Color bc = BranchColors[s];
            bool isHov = (HoveredSector == s);
            using (GraphicsPath sp = new GraphicsPath()) {
                sp.AddPolygon(sectorPolys[s]);
                Color cTop = isHov ? Color.FromArgb(240, Math.Min(255, bc.R + 40), Math.Min(255, bc.G + 40), Math.Min(255, bc.B + 40)) : Color.FromArgb(210, bc.R, bc.G, bc.B);
                Color cBot = Color.FromArgb(220, (int)(bc.R * 0.6f), (int)(bc.G * 0.6f), (int)(bc.B * 0.6f));
                using (LinearGradientBrush sbr = new LinearGradientBrush(new RectangleF(cx - hexR, cy - hexR, hexR * 2f, hexR * 2f), cTop, cBot, LinearGradientMode.Vertical)) {
                    g.FillPath(sbr, sp);
                }
                using (Pen spPen = new Pen(isHov ? Color.FromArgb(255, 255, 230) : Color.FromArgb(160, 25, 35, 45), 1.5f * _ui)) {
                    g.DrawPath(spPen, sp);
                }
            }

            float sAngle = (s == 0) ? -90f : ((s == 1) ? 150f : 30f);
            float srad = sAngle * (float)Math.PI / 180f;
            float tx = cx + (hexR * 0.62f) * (float)Math.Cos(srad);
            float ty = cy + (hexR * 0.62f) * (float)Math.Sin(srad);

            string sName = (s < BranchNames.Length) ? BranchNames[s] : ("Nhanh " + (s + 1));
            string sVal = branchPts[s].ToString();

            Bitmap brIco = (s < BranchIcons.Length) ? GetTalentPic(BranchIcons[s]) : null;
            if (brIco != null) {
                float isz = 13f * _ui;
                g.DrawImage(brIco, new RectangleF(tx - isz * 0.5f, ty - isz * 0.5f - 2f * _ui, isz, isz));
            }
            using (Font fVal = new Font("Segoe UI", Math.Max(7f, 9.5f * _ui), FontStyle.Bold))
            using (Font fLbl = new Font("Segoe UI", Math.Max(5.5f, 7.0f * _ui), FontStyle.Bold))
            using (SolidBrush bWhite = new SolidBrush(Color.White))
            using (SolidBrush bShadow = new SolidBrush(Color.FromArgb(180, 0, 0, 0))) {
                StringFormat sf = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center };
                float vOff = (brIco != null) ? 14f : 7f;
                g.DrawString(sVal, fVal, bShadow, tx + 1f, ty - (vOff * _ui) + 1f, sf);
                g.DrawString(sVal, fVal, bWhite, tx, ty - (vOff * _ui), sf);

                float nOff = (brIco != null) ? 10f : 7f;
                g.DrawString(sName, fLbl, bShadow, tx + 1f, ty + (nOff * _ui) + 1f, sf);
                g.DrawString(sName, fLbl, bWhite, tx, ty + (nOff * _ui), sf);
            }
        }

        using (Pen hexBorder = new Pen(Color.FromArgb(212, 175, 55), 2.2f * _ui)) {
            g.DrawPolygon(hexBorder, hexV);
        }

        // Center Hero Avatar Badge
        float cr = 21f * _ui;
        RectangleF cRect = new RectangleF(cx - cr, cy - cr, cr * 2f, cr * 2f);
        using (LinearGradientBrush cbr = new LinearGradientBrush(cRect, Color.FromArgb(250, 204, 21), Color.FromArgb(161, 98, 7), LinearGradientMode.Vertical)) {
            g.FillEllipse(cbr, cRect);
        }
        using (Pen cPen = new Pen(Color.FromArgb(254, 240, 138), 1.8f * _ui)) {
            g.DrawEllipse(cPen, cRect);
        }
        float inCr = cr * 0.85f;
        RectangleF inRect = new RectangleF(cx - inCr, cy - inCr, inCr * 2f, inCr * 2f);
        using (SolidBrush inBr = new SolidBrush(Color.FromArgb(20, 28, 42))) {
            g.FillEllipse(inBr, inRect);
        }
        using (Font fHeroInit = new Font("Segoe UI", Math.Max(7f, 10f * _ui), FontStyle.Bold))
        using (SolidBrush bGold = new SolidBrush(Color.FromArgb(250, 204, 21))) {
            StringFormat sf = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center };
            Bitmap port = GetPortrait();
            if (port != null) {
                using (GraphicsPath clip = new GraphicsPath()) {
                    clip.AddEllipse(inRect);
                    Region oldClip = g.Clip;
                    g.SetClip(clip);
                    g.DrawImage(port, inRect);
                    g.Clip = oldClip;
                }
            } else {
                string initChar = (!string.IsNullOrEmpty(HeroName)) ? HeroName.Substring(0, 1).ToUpper() : "H";
                g.DrawString(initChar, fHeroInit, bGold, cx, cy, sf);
            }
        }

        // 4. Draw Talent Nodes
        if (_gameLayout) {
            ColorMatrix gm = new ColorMatrix(new float[][] {
                new float[] {0.30f, 0.30f, 0.30f, 0, 0},
                new float[] {0.50f, 0.50f, 0.50f, 0, 0},
                new float[] {0.12f, 0.12f, 0.12f, 0, 0},
                new float[] {0,     0,     0,     0.85f, 0},
                new float[] {-0.08f, -0.08f, -0.08f, 0, 1}
            });
            using (ImageAttributes ga = new ImageAttributes()) {
                ga.SetColorMatrix(gm);
                float gsc = _ui * 0.85f;
                string[] litDots = new string[] { "img_iconTalentsPointRed", "img_iconTalentsPointOrange", "img_iconTalentsPointBlue" };
                for (int i = 0; i < _nodes.Count; i++) {
                    RoKTalentNode n = _nodes[i];
                    bool lit = (n.TargetLv > 0 || n.CurLv > 0);
                    bool full = (n.TargetLv >= n.MaxLv && n.TargetLv > 0);
                    bool hov = (HoveredNodeId == n.Id);
                    Color bc = BranchColors[n.BranchIndex];
                    float labelY;
                    if (n.IsCore) {
                        float sz = 40f * gsc;
                        RectangleF ir = new RectangleF(n.Center.X - sz * 0.5f, n.Center.Y - sz * 0.5f, sz, sz);
                        if (lit) {
                            float gr = sz * 0.85f;
                            using (GraphicsPath gp = new GraphicsPath()) {
                                gp.AddEllipse(n.Center.X - gr, n.Center.Y - gr, gr * 2f, gr * 2f);
                                using (PathGradientBrush pgb = new PathGradientBrush(gp)) {
                                    pgb.CenterColor = Color.FromArgb(150, bc.R, bc.G, bc.B);
                                    pgb.SurroundColors = new Color[] { Color.FromArgb(0, bc.R, bc.G, bc.B) };
                                    g.FillPath(pgb, gp);
                                }
                            }
                        }
                        Bitmap ic = GetTalentPic(n.Pic);
                        if (ic != null) {
                            if (lit) g.DrawImage(ic, ir);
                            else g.DrawImage(ic, new Rectangle((int)ir.X, (int)ir.Y, (int)ir.Width, (int)ir.Height), 0, 0, ic.Width, ic.Height, GraphicsUnit.Pixel, ga);
                        } else {
                            using (SolidBrush fb = new SolidBrush(lit ? bc : Color.FromArgb(90, 100, 115))) g.FillEllipse(fb, ir);
                        }
                        if (hov) {
                            using (Pen hp = new Pen(Color.FromArgb(230, 255, 255, 255), 1.8f)) g.DrawEllipse(hp, ir.X - 2f, ir.Y - 2f, ir.Width + 4f, ir.Height + 4f);
                        }
                        labelY = n.Center.Y + sz * 0.5f + 1f;
                    } else {
                        float sz = 34f * gsc;
                        RectangleF dr = new RectangleF(n.Center.X - sz * 0.5f, n.Center.Y - sz * 0.5f, sz, sz);
                        Bitmap dot = GetTalentPic(lit ? litDots[Math.Max(0, Math.Min(2, n.BranchIndex))] : "img_iconTalentsPointGrey");
                        if (dot != null) {
                            g.DrawImage(dot, dr);
                        } else {
                            float rr = sz * 0.2f;
                            using (SolidBrush fb = new SolidBrush(lit ? bc : Color.FromArgb(110, 120, 135))) g.FillEllipse(fb, n.Center.X - rr, n.Center.Y - rr, rr * 2f, rr * 2f);
                        }
                        if (hov) {
                            float hr = sz * 0.32f;
                            using (Pen hp = new Pen(Color.FromArgb(230, 255, 255, 255), 1.5f)) g.DrawEllipse(hp, n.Center.X - hr, n.Center.Y - hr, hr * 2f, hr * 2f);
                        }
                        labelY = n.Center.Y + sz * 0.22f;
                    }
                    string lv = n.TargetLv + "/" + n.MaxLv;
                    using (Font fl = new Font("Segoe UI", Math.Max(5.5f, 6.4f * _ui), FontStyle.Bold))
                    using (SolidBrush sh = new SolidBrush(Color.FromArgb(200, 0, 0, 0)))
                    using (SolidBrush tb = new SolidBrush(full ? Color.FromArgb(134, 239, 172) : (lit ? Color.White : Color.FromArgb(150, 160, 175)))) {
                        StringFormat sfl = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Near };
                        g.DrawString(lv, fl, sh, n.Center.X + 1f, labelY + 1f, sfl);
                        g.DrawString(lv, fl, tb, n.Center.X, labelY, sfl);
                    }
                }
            }
        }
        ColorMatrix grayMatrix = new ColorMatrix(new float[][] {
            new float[] {0.30f, 0.30f, 0.30f, 0, 0},
            new float[] {0.45f, 0.45f, 0.45f, 0, 0},
            new float[] {0.15f, 0.15f, 0.15f, 0, 0},
            new float[] {0,     0,     0,     0.45f, 0},
            new float[] {0,     0,     0,     0, 1}
        });
        ImageAttributes grayAttr = new ImageAttributes();
        grayAttr.SetColorMatrix(grayMatrix);

        for (int i = 0; i < (_gameLayout ? 0 : _nodes.Count); i++) {
            RoKTalentNode n = _nodes[i];
            bool isApex = _gameLayout ? (n.IsCore && n.MaxLv >= 5) : (n.Col == 7 || n.MaxLv == 1);
            bool isMax = (n.TargetLv >= n.MaxLv && n.TargetLv > 0);
            bool isPartial = (n.TargetLv > 0 && !isMax);
            bool isLit = (n.TargetLv > 0 || n.CurLv > 0);
            bool isHov = (HoveredNodeId == n.Id);
            Color bc = BranchColors[n.BranchIndex];

            if (isHov) {
                float haloR = n.Radius + 6f * _ui;
                using (Pen hPen = new Pen(Color.FromArgb(160, 255, 255, 255), 2.2f * _ui)) {
                    g.DrawEllipse(hPen, n.Center.X - haloR, n.Center.Y - haloR, haloR * 2f, haloR * 2f);
                }
            }

            if (isApex) {
                PointF[] nHex = new PointF[6];
                for (int k = 0; k < 6; k++) {
                    float a = (k * 60f + 30f) * (float)Math.PI / 180f;
                    nHex[k] = new PointF(n.Center.X + n.Radius * (float)Math.Cos(a), n.Center.Y + n.Radius * (float)Math.Sin(a));
                }
                using (GraphicsPath gp = new GraphicsPath()) {
                    gp.AddPolygon(nHex);
                    Color fillC = isMax ? Color.FromArgb(240, 22, 101, 52) : (isPartial ? Color.FromArgb(240, 20, 45, 65) : Color.FromArgb(210, 15, 22, 34));
                    using (SolidBrush sbr = new SolidBrush(fillC)) {
                        g.FillPath(sbr, gp);
                    }
                    Color ringC = isMax ? Color.FromArgb(74, 222, 128) : (isPartial ? bc : Color.FromArgb(140, 50, 75, 100));
                    using (Pen rpen = new Pen(ringC, (isMax || isPartial ? 2.6f : 1.6f) * _ui)) {
                        g.DrawPath(rpen, gp);
                    }
                }
            } else {
                RectangleF nRect = new RectangleF(n.Center.X - n.Radius, n.Center.Y - n.Radius, n.Radius * 2f, n.Radius * 2f);
                Color fillC = isMax ? Color.FromArgb(240, 22, 101, 52) : (isPartial ? Color.FromArgb(240, 20, 45, 65) : Color.FromArgb(210, 15, 22, 34));
                using (SolidBrush sbr = new SolidBrush(fillC)) {
                    g.FillEllipse(sbr, nRect);
                }
                Color ringC = isMax ? Color.FromArgb(74, 222, 128) : (isPartial ? bc : Color.FromArgb(140, 50, 75, 100));
                using (Pen rpen = new Pen(ringC, (isMax || isPartial ? 2.4f : 1.5f) * _ui)) {
                    g.DrawEllipse(rpen, nRect);
                }
            }

            Bitmap iconBmp = GetTalentPic(n.Pic);
            if (iconBmp != null) {
                float picPad = 3f * _ui;
                RectangleF picRect = new RectangleF(n.Center.X - n.Radius + picPad, n.Center.Y - n.Radius + picPad, (n.Radius - picPad) * 2f, (n.Radius - picPad) * 2f);
                if (isLit) {
                    g.DrawImage(iconBmp, picRect);
                } else {
                    g.DrawImage(iconBmp, new Rectangle((int)picRect.X, (int)picRect.Y, (int)picRect.Width, (int)picRect.Height), 0, 0, iconBmp.Width, iconBmp.Height, GraphicsUnit.Pixel, grayAttr);
                }
            }

            float bW = 26f * _ui;
            float bH = 12f * _ui;
            float bX = n.Center.X - bW * 0.5f;
            float bY = n.Center.Y + n.Radius - 3f * _ui;
            RectangleF bRect = new RectangleF(bX, bY, bW, bH);

            Color badgeBg = isMax ? Color.FromArgb(22, 163, 74) : (isPartial ? Color.FromArgb(2, 132, 199) : Color.FromArgb(200, 30, 41, 59));
            using (GraphicsPath bPath = CreateRoundedRect(bRect, 3f * _ui)) {
                using (SolidBrush bbr = new SolidBrush(badgeBg)) {
                    g.FillPath(bbr, bPath);
                }
                using (Pen bpen = new Pen(isMax ? Color.FromArgb(134, 239, 172) : (isPartial ? Color.FromArgb(125, 211, 252) : Color.FromArgb(71, 85, 105)), 1f)) {
                    g.DrawPath(bpen, bPath);
                }
            }
            using (Font fBdg = new Font("Segoe UI", Math.Max(5.5f, 6.8f * _ui), FontStyle.Bold))
            using (SolidBrush bTxt = new SolidBrush(isLit ? Color.White : Color.FromArgb(203, 213, 225))) {
                StringFormat sfB = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center };
                g.DrawString(n.TargetLv + "/" + n.MaxLv, fBdg, bTxt, bRect, sfB);
            }
        }
        grayAttr.Dispose();

        // 5. HUD Overlay: Total Points Bar (Top Left)
        float hudW = 240f;
        float hudH = 44f;
        RectangleF hudRect = new RectangleF(14f, 14f, hudW, hudH);
        using (GraphicsPath hp = CreateRoundedRect(hudRect, 6f)) {
            using (SolidBrush hbr = new SolidBrush(Color.FromArgb(210, 15, 23, 42))) {
                g.FillPath(hbr, hp);
            }
            using (Pen hpen = new Pen(Color.FromArgb(70, 148, 163, 184), 1.2f)) {
                g.DrawPath(hpen, hp);
            }
        }
        using (Font fHudT = new Font("Segoe UI", 9f, FontStyle.Bold))
        using (Font fHudSub = new Font("Segoe UI", 7.5f, FontStyle.Regular))
        using (SolidBrush bWhite = new SolidBrush(Color.White)) {
            string hTitle = (!string.IsNullOrEmpty(HeroName) ? HeroName : "Chi Huy") + " (#" + HeroId + ")";
            g.DrawString(hTitle, fHudT, bWhite, 24f, 18f);

            float barX = 24f;
            float barY = 38f;
            float barW = hudW - 20f;
            float barH = 10f;
            RectangleF barBg = new RectangleF(barX, barY, barW, barH);
            using (SolidBrush bgb = new SolidBrush(Color.FromArgb(30, 41, 59))) {
                g.FillRectangle(bgb, barBg);
            }
            float fillPct = Math.Max(0f, Math.Min(1f, (float)totalPts / 74f));
            if (fillPct > 0f) {
                RectangleF barFill = new RectangleF(barX, barY, barW * fillPct, barH);
                using (LinearGradientBrush fillBr = new LinearGradientBrush(barFill, Color.FromArgb(56, 189, 248), Color.FromArgb(250, 204, 21), LinearGradientMode.Horizontal)) {
                    g.FillRectangle(fillBr, barFill);
                }
            }
            using (Pen barBorder = new Pen(Color.FromArgb(51, 65, 85), 1f)) {
                g.DrawRectangle(barBorder, barX, barY, barW, barH);
            }
            StringFormat sfR = new StringFormat { Alignment = StringAlignment.Far, LineAlignment = StringAlignment.Center };
            g.DrawString(totalPts + " / 74 diem", fHudSub, bWhite, barX + barW, 23f, sfR);
        }

        // 6. Navigation Hint Overlay (Bottom Right)
        string navHint = "Chuot trai: +1 Diem | Chuot phai: -1 Diem | Shift+Trai: Max o | Cuon chuot: Zoom | Keo: Di chuyen";
        using (Font fNav = new Font("Segoe UI", 8.2f, FontStyle.Regular))
        using (SolidBrush bNavBg = new SolidBrush(Color.FromArgb(190, 15, 23, 42)))
        using (SolidBrush bNavTxt = new SolidBrush(Color.FromArgb(203, 213, 225))) {
            SizeF sz = g.MeasureString(navHint, fNav);
            RectangleF navRect = new RectangleF(cw - sz.Width - 28f, ch - 30f, sz.Width + 16f, 22f);
            using (GraphicsPath np = CreateRoundedRect(navRect, 4f)) {
                g.FillPath(bNavBg, np);
            }
            g.DrawString(navHint, fNav, bNavTxt, navRect.X + 8f, navRect.Y + 3f);
        }
    }

    protected override void OnMouseDown(MouseEventArgs e) {
        base.OnMouseDown(e);
        this.Focus();

        RoKTalentNode hit = HitTestNode(e.X, e.Y);
        if (hit != null) {
            SelectedNodeId = hit.Id;
            this.Invalidate();
            if (NodeClicked != null) {
                RoKTechClickEventArgs args = new RoKTechClickEventArgs();
                args.TypeId = hit.Id;
                args.Button = e.Button;
                args.IsDoubleClick = false;
                NodeClicked(this, args);
            }
            return;
        }

        int hitSec = HitTestSector(e.X, e.Y);
        if (hitSec >= 0) {
            if (SectorClicked != null) {
                SectorClicked(this, hitSec);
            }
            return;
        }

        if (e.Button == MouseButtons.Left || e.Button == MouseButtons.Middle) {
            _panning = true;
            _panStart = e.Location;
            _panStartX = _panX;
            _panStartY = _panY;
        }
    }

    protected override void OnMouseMove(MouseEventArgs e) {
        base.OnMouseMove(e);
        if (_panning) {
            int dx = e.X - _panStart.X;
            int dy = e.Y - _panStart.Y;
            if (Math.Abs(dx) > 3 || Math.Abs(dy) > 3) {
                this.Cursor = Cursors.SizeAll;
                _panX = _panStartX + dx;
                _panY = _panStartY + dy;
                RecalcLayout();
                this.Invalidate();
                return;
            }
        }

        RoKTalentNode hit = HitTestNode(e.X, e.Y);
        int newHov = (hit != null) ? hit.Id : 0;
        int newSec = (hit == null) ? HitTestSector(e.X, e.Y) : -1;

        if (newHov != HoveredNodeId || newSec != HoveredSector) {
            HoveredNodeId = newHov;
            HoveredSector = newSec;
            this.Cursor = (hit != null || newSec >= 0) ? Cursors.Hand : Cursors.Default;
            if (hit != null) {
                string bName = (hit.BranchIndex < BranchNames.Length) ? BranchNames[hit.BranchIndex] : "";
                string tip = hit.Name + " [" + bName + "] - Muc tieu: " + hit.TargetLv + "/" + hit.MaxLv;
                _tip.SetToolTip(this, tip);
            } else if (newSec >= 0) {
                string secName = (newSec < BranchNames.Length) ? BranchNames[newSec] : "";
                _tip.SetToolTip(this, "Nhanh: " + secName + " (Nhap de cong nhanh toan bo nhanh nay)");
            } else {
                _tip.SetToolTip(this, "");
            }
            this.Invalidate();
        }
    }

    protected override void OnMouseUp(MouseEventArgs e) {
        base.OnMouseUp(e);
        _panning = false;
        this.Cursor = (HoveredNodeId > 0 || HoveredSector >= 0) ? Cursors.Hand : Cursors.Default;
    }

    protected override void OnMouseWheel(MouseEventArgs e) {
        base.OnMouseWheel(e);
        float oldZoom = _zoom;
        if (e.Delta > 0) {
            _zoom = Math.Min(1.65f, _zoom + 0.08f);
        } else {
            _zoom = Math.Max(0.68f, _zoom - 0.08f);
        }
        if (Math.Abs(_zoom - oldZoom) > 0.001f) {
            RecalcLayout();
            this.Invalidate();
        }
    }
}
public class RoKBoxProcInfo {
    public string BoxName;
    public int PID;
    public IntPtr Handle;
    public int RamMB;
    public DateTime StartTimeLocal;
}

public class RoKProcSnapshot {
    public Dictionary<string, RoKBoxProcInfo> Boxes = new Dictionary<string, RoKBoxProcInfo>(StringComparer.OrdinalIgnoreCase);
    public int TotalCount;
    public int TotalRamMB;
    public double TotalCpuPct;
    public DateTime CapturedUtc = DateTime.MinValue;
}

public static class RoKAsyncEngine {
    private static volatile RoKProcSnapshot _snap = new RoKProcSnapshot();
    private static volatile bool _running = false;
    private static System.Threading.Thread _worker = null;
    private static System.Threading.AutoResetEvent _wakeEvt = new System.Threading.AutoResetEvent(false);
    private static string _accountsRoot = "";
    private static Dictionary<int, double> _lastCpuByPid = new Dictionary<int, double>();
    private static Dictionary<int, IntPtr> _hwndByPid = new Dictionary<int, IntPtr>();
    private static Dictionary<int, string> _boxByPid = new Dictionary<int, string>();
    private static DateTime _lastScanUtc = DateTime.MinValue;

    private static readonly System.Text.RegularExpressions.Regex _rxTitleAcc =
        new System.Text.RegularExpressions.Regex(@"\[(Acc_\d+)\]", System.Text.RegularExpressions.RegexOptions.Compiled | System.Text.RegularExpressions.RegexOptions.IgnoreCase);
    private static readonly System.Text.RegularExpressions.Regex _rxPathSbAcc =
        new System.Text.RegularExpressions.Regex(@"\\Sandbox\\[^\\]+\\(Acc_\d+)\\", System.Text.RegularExpressions.RegexOptions.Compiled | System.Text.RegularExpressions.RegexOptions.IgnoreCase);
    private static readonly System.Text.RegularExpressions.Regex _rxPathLeafAcc =
        new System.Text.RegularExpressions.Regex(@"\\(Acc_\d+)\\(?:Rise of Kingdoms\\)?MASS\.exe$", System.Text.RegularExpressions.RegexOptions.Compiled | System.Text.RegularExpressions.RegexOptions.IgnoreCase);

    private class LogHealthEntry {
        public string Stamp;
        public bool Disconnect;
        public string Reason;
    }
    private static readonly System.Collections.Concurrent.ConcurrentDictionary<string, LogHealthEntry> _logHealthCache =
        new System.Collections.Concurrent.ConcurrentDictionary<string, LogHealthEntry>(StringComparer.OrdinalIgnoreCase);
    private static readonly System.Text.RegularExpressions.Regex _rxHealthOk =
        new System.Text.RegularExpressions.Regex("\"E\"\\s*:\\s*\"AutoFog|PopupDisconnect_moveout|OnRestartGameClick|AUTO_RECONNECT_DISC|NetMessageMgr:OnConnectToServer|GameLoadingMgr:StartNextStep", System.Text.RegularExpressions.RegexOptions.Compiled);
    private static readonly System.Text.RegularExpressions.Regex _rxHealthDisc =
        new System.Text.RegularExpressions.Regex("PopupDisconnect_movein|PopupDisconnect\\.lua.*SetErrorCode|OnNetConnectError|OnNetFailed:|network_disconnect|socket_disconnect|server_disconnect|connect_error|LoginTimeout|GameReconnect|kick_out|NetError|DisconnectDialog|ReconnectPanel", System.Text.RegularExpressions.RegexOptions.Compiled);

    public static void StartBackgroundMonitor(string accountsRoot) {
        _accountsRoot = accountsRoot ?? "";
        if (_running) {
            RequestRefresh();
            return;
        }
        _running = true;
        _worker = new System.Threading.Thread(WorkerLoop);
        _worker.IsBackground = true;
        _worker.Priority = System.Threading.ThreadPriority.BelowNormal;
        _worker.Name = "RoKAsyncMonitor";
        _worker.Start();
    }

    public static void StopBackgroundMonitor() {
        _running = false;
        try { _wakeEvt.Set(); } catch {}
    }

    public static void RequestRefresh() {
        try { _wakeEvt.Set(); } catch {}
    }

    public static RoKProcSnapshot GetSnapshot() {
        return _snap;
    }

    public static RoKProcSnapshot RefreshNowSync() {
        ScanOnce();
        return _snap;
    }

    private static void WorkerLoop() {
        while (_running) {
            try { ScanOnce(); } catch {}
            try { _wakeEvt.WaitOne(1100); } catch { System.Threading.Thread.Sleep(1100); }
        }
    }

    private static void ScanOnce() {
        DateTime nowUtc = DateTime.UtcNow;
        double dtSec = (_lastScanUtc == DateTime.MinValue) ? 0.0 : (nowUtc - _lastScanUtc).TotalSeconds;

        // 1. Single fast EnumWindows pass to map PID -> (HWND, BoxNameFromTitle)
        var winByPid = new Dictionary<int, IntPtr>();
        var titleBoxByPid = new Dictionary<int, string>();
        try {
            RoKWin32.EnumWindows((hWnd, lParam) => {
                bool isVis = RoKWin32.IsWindowVisible(hWnd);
                uint wPid = 0;
                RoKWin32.GetWindowThreadProcessId(hWnd, out wPid);
                if (wPid == 0) return true;
                string title = RoKWin32.GetWindowTitleFast(hWnd);
                if (string.IsNullOrEmpty(title)) return true;
                if (title.IndexOf("Rise of Kingdoms", StringComparison.OrdinalIgnoreCase) >= 0 ||
                    title.IndexOf("[Acc_", StringComparison.OrdinalIgnoreCase) >= 0) {
                    int ipid = (int)wPid;
                    if (isVis && !winByPid.ContainsKey(ipid)) winByPid[ipid] = hWnd;
                    var m = _rxTitleAcc.Match(title);
                    if (m.Success) titleBoxByPid[ipid] = m.Groups[1].Value;
                }
                return true;
            }, IntPtr.Zero);
        } catch {}

        var nextSnap = new RoKProcSnapshot();
        nextSnap.CapturedUtc = nowUtc;
        var newCpuMap = new Dictionary<int, double>();
        var alivePids = new HashSet<int>();
        double cpuDeltaMs = 0.0;
        int totRam = 0;

        System.Diagnostics.Process[] procs = null;
        try { procs = System.Diagnostics.Process.GetProcessesByName("MASS"); } catch {}
        if (procs != null) {
            nextSnap.TotalCount = procs.Length;
            foreach (var p in procs) {
                try {
                    int pid = p.Id;
                    alivePids.Add(pid);
                    int ramMB = (int)Math.Round(p.WorkingSet64 / 1048576.0);
                    totRam += ramMB;
                    try {
                        double curMs = p.TotalProcessorTime.TotalMilliseconds;
                        newCpuMap[pid] = curMs;
                        double prevMs;
                        if (dtSec > 0.2 && _lastCpuByPid.TryGetValue(pid, out prevMs)) {
                            double diff = curMs - prevMs;
                            if (diff > 0) cpuDeltaMs += diff;
                        }
                    } catch {}

                    IntPtr hwnd = IntPtr.Zero;
                    if (!winByPid.TryGetValue(pid, out hwnd)) {
                        IntPtr cachedH;
                        if (_hwndByPid.TryGetValue(pid, out cachedH) && cachedH != IntPtr.Zero && RoKWin32.IsWindow(cachedH)) {
                            hwnd = cachedH;
                        }
                    }
                    if (hwnd != IntPtr.Zero) _hwndByPid[pid] = hwnd;

                    string boxName = "";
                    if (!titleBoxByPid.TryGetValue(pid, out boxName)) {
                        _boxByPid.TryGetValue(pid, out boxName);
                    }
                    if (string.IsNullOrEmpty(boxName)) {
                        string img = RoKWin32.GetProcessImagePath(pid);
                        if (!string.IsNullOrEmpty(img)) {
                            var msb = _rxPathSbAcc.Match(img);
                            if (msb.Success) boxName = msb.Groups[1].Value;
                            else {
                                var mlf = _rxPathLeafAcc.Match(img);
                                if (mlf.Success) boxName = mlf.Groups[1].Value;
                            }
                        }
                    }
                    if (!string.IsNullOrEmpty(boxName)) {
                        _boxByPid[pid] = boxName;
                        DateTime stLoc = DateTime.MinValue;
                        try { stLoc = p.StartTime.AddSeconds(-3); } catch {}
                        nextSnap.Boxes[boxName] = new RoKBoxProcInfo {
                            BoxName = boxName,
                            PID = pid,
                            Handle = hwnd,
                            RamMB = ramMB,
                            StartTimeLocal = stLoc
                        };
                    }
                } catch {}
                finally { try { p.Dispose(); } catch {} }
            }
        }

        // Clean dead PID caches
        if (_hwndByPid.Count > alivePids.Count) {
            var dead = new List<int>();
            foreach (var k in _hwndByPid.Keys) { if (!alivePids.Contains(k)) dead.Add(k); }
            foreach (var d in dead) { _hwndByPid.Remove(d); _boxByPid.Remove(d); }
        }

        int cores = Math.Max(1, Environment.ProcessorCount);
        double cpuPct = 0.0;
        if (dtSec > 0.2 && nextSnap.TotalCount > 0) {
            cpuPct = Math.Min(100.0, Math.Round((cpuDeltaMs / (dtSec * 1000.0 * cores)) * 100.0, 1));
        }
        nextSnap.TotalRamMB = totRam;
        nextSnap.TotalCpuPct = cpuPct;
        _lastCpuByPid = newCpuMap;
        _lastScanUtc = nowUtc;
        _snap = nextSnap;
    }

    public static void LaunchHiddenAsync(string filePath, string args, string workDir) {
        if (string.IsNullOrEmpty(filePath)) return;
        System.Threading.ThreadPool.QueueUserWorkItem(_ => {
            try {
                var psi = new System.Diagnostics.ProcessStartInfo(filePath, args ?? "");
                if (!string.IsNullOrEmpty(workDir) && Directory.Exists(workDir)) psi.WorkingDirectory = workDir;
                psi.UseShellExecute = false;
                psi.CreateNoWindow = true;
                psi.WindowStyle = System.Diagnostics.ProcessWindowStyle.Hidden;
                using (var p = System.Diagnostics.Process.Start(psi)) {}
            } catch {}
        });
    }

    [System.Runtime.InteropServices.DllImport("kernel32.dll", CharSet = System.Runtime.InteropServices.CharSet.Unicode, SetLastError = true)]
    private static extern IntPtr LoadLibraryW(string lpFileName);
    [System.Runtime.InteropServices.DllImport("kernel32.dll", CharSet = System.Runtime.InteropServices.CharSet.Ansi, ExactSpelling = true, SetLastError = true)]
    private static extern IntPtr GetProcAddress(IntPtr hModule, string procName);
    [System.Runtime.InteropServices.UnmanagedFunctionPointer(System.Runtime.InteropServices.CallingConvention.StdCall, CharSet = System.Runtime.InteropServices.CharSet.Unicode)]
    private delegate int SbieIsBoxEnabledDelegate(string boxName);

    private static readonly object _sbieDllLock = new object();
    private static bool _sbieDllResolved = false;
    private static SbieIsBoxEnabledDelegate _sbieIsBoxEnabledFn = null;

    // Returns true ONLY when SbieDrv.sys currently recognizes boxName as an enabled box in kernel memory
    // (returns false if box is missing, disabled, or Start.exe /reload has not loaded it yet).
    // If SbieDll.dll cannot be loaded at all, returns fallbackIfNoDll.
    public static bool IsSandboxieBoxDriverReady(string sbieStart, string boxName, bool fallbackIfNoDll = true) {
        if (string.IsNullOrEmpty(boxName)) return false;
        if (!_sbieDllResolved) {
            lock (_sbieDllLock) {
                if (!_sbieDllResolved) {
                    try {
                        string dir = !string.IsNullOrEmpty(sbieStart) ? Path.GetDirectoryName(sbieStart) : @"C:\Program Files\Sandboxie-Plus";
                        string dllPath = Path.Combine(dir ?? "", "SbieDll.dll");
                        if (!File.Exists(dllPath)) dllPath = @"C:\Program Files\Sandboxie-Plus\SbieDll.dll";
                        if (!File.Exists(dllPath)) dllPath = @"C:\Program Files\Sandboxie\SbieDll.dll";
                        if (File.Exists(dllPath)) {
                            IntPtr hMod = LoadLibraryW(dllPath);
                            if (hMod != IntPtr.Zero) {
                                IntPtr pFn = GetProcAddress(hMod, "SbieApi_IsBoxEnabled");
                                if (pFn != IntPtr.Zero) {
                                    _sbieIsBoxEnabledFn = (SbieIsBoxEnabledDelegate)System.Runtime.InteropServices.Marshal.GetDelegateForFunctionPointer(pFn, typeof(SbieIsBoxEnabledDelegate));
                                }
                            }
                        }
                    } catch {}
                    _sbieDllResolved = true;
                }
            }
        }
        if (_sbieIsBoxEnabledFn == null) return fallbackIfNoDll;
        try {
            return (_sbieIsBoxEnabledFn(boxName) == 0);
        } catch {
            return fallbackIfNoDll;
        }
    }

    public static void KillPidAndTerminateBoxAsync(int pid, string sbieStart, string boxName) {
        System.Threading.ThreadPool.QueueUserWorkItem(_ => {
            if (pid > 0) {
                try {
                    using (var p = System.Diagnostics.Process.GetProcessById(pid)) {
                        p.Kill();
                    }
                } catch {}
            }
            if (!string.IsNullOrEmpty(sbieStart) && !string.IsNullOrEmpty(boxName) && File.Exists(sbieStart) && IsSandboxieBoxDriverReady(sbieStart, boxName, false)) {
                try {
                    var psi = new System.Diagnostics.ProcessStartInfo(sbieStart, "/box:" + boxName + " /terminate");
                    psi.UseShellExecute = false;
                    psi.CreateNoWindow = true;
                    psi.WindowStyle = System.Diagnostics.ProcessWindowStyle.Hidden;
                    using (var p = System.Diagnostics.Process.Start(psi)) {}
                } catch {}
            }
            RequestRefresh();
        });
    }

    // Compiled C# log health check: returns "Stamp|Changed(0/1)|Disconnect(0/1)|Reason" in < 0.2ms
    public static string CheckBoxLogHealthFast(string logPath) {
        string stamp = RoKWin32.GetFileStampFast(logPath);
        LogHealthEntry cached;
        if (_logHealthCache.TryGetValue(logPath, out cached) && cached.Stamp == stamp) {
            return stamp + "|0|" + (cached.Disconnect ? "1" : "0") + "|" + cached.Reason;
        }
        bool disc = false;
        string reason = "";
        if (stamp != "0") {
            try {
                string[] tail = RoKWin32.ReadFileTailLinesShared(logPath, 28);
                for (int i = tail.Length - 1; i >= 0; i--) {
                    string ln = tail[i];
                    if (string.IsNullOrEmpty(ln)) continue;
                    if (_rxHealthOk.IsMatch(ln)) break;
                    var m = _rxHealthDisc.Match(ln);
                    if (m.Success) {
                        disc = true;
                        reason = m.Value;
                        break;
                    }
                }
            } catch {}
        }
        _logHealthCache[logPath] = new LogHealthEntry { Stamp = stamp, Disconnect = disc, Reason = reason };
        return stamp + "|1|" + (disc ? "1" : "0") + "|" + reason;
    }

    // ==========================================================================
    // M2: BOUNDED ASYNC DISPATCHER, THREAD-SAFE BRIDGES & FAST IO HELPERS
    // ==========================================================================
    private class AsyncWorkItem {
        public string Key;
        public Action<CancellationToken> Work;
        public CancellationTokenSource Cts;
        public bool IsRunning;
        public bool ReplaceRequested;
        public Action<CancellationToken> NextWork;
    }

    private static readonly object _queueLock = new object();
    private static readonly Queue<AsyncWorkItem> _taskQueue = new Queue<AsyncWorkItem>();
    private static readonly ConcurrentDictionary<string, AsyncWorkItem> _tasksByKey =
        new ConcurrentDictionary<string, AsyncWorkItem>(StringComparer.OrdinalIgnoreCase);
    private static readonly ManualResetEventSlim _idleEvt = new ManualResetEventSlim(true);
    private static readonly List<Thread> _workers = new List<Thread>();
    private static volatile bool _workersStarted = false;
    private static volatile bool _workersStopping = false;
    private static int _maxWorkers = Math.Max(2, Math.Min(6, Environment.ProcessorCount));
    private static int _pendingCount = 0;
    private static int _activeCount = 0;
    private const int MaxQueuedTasks = 256;

    private static readonly ConcurrentQueue<string> _logQueue = new ConcurrentQueue<string>();
    private const int MaxLogQueueSize = 4096;

    private static readonly ConcurrentDictionary<string, object> _sharedState =
        new ConcurrentDictionary<string, object>(StringComparer.OrdinalIgnoreCase);

    private static volatile Control _uiControl = null;
    private static readonly ConcurrentQueue<Action> _uiQueue = new ConcurrentQueue<Action>();
    private static readonly ConcurrentDictionary<string, Action> _uiKeyedPending =
        new ConcurrentDictionary<string, Action>(StringComparer.OrdinalIgnoreCase);
    private static readonly ConcurrentDictionary<string, int> _uiKeyedScheduled =
        new ConcurrentDictionary<string, int>(StringComparer.OrdinalIgnoreCase);
    private const int MaxUiQueueSize = 2048;

    private static readonly ConcurrentDictionary<int, bool> _ecoAppliedByPid = new ConcurrentDictionary<int, bool>();

    public static int MaxWorkers {
        get { return _maxWorkers; }
        set { _maxWorkers = Math.Max(1, Math.Min(16, value)); }
    }

    public static int PendingTaskCount { get { return Volatile.Read(ref _pendingCount); } }
    public static int ActiveTaskCount { get { return Volatile.Read(ref _activeCount); } }
    public static int PendingLogCount { get { return _logQueue.Count; } }
    public static int PendingUiCallbackCount { get { return _uiQueue.Count; } }

    private static void EnsureWorkersStarted() {
        if (_workersStarted && !_workersStopping) return;
        lock (_queueLock) {
            if (_workersStarted && !_workersStopping) return;
            _workersStopping = false;
            _workers.Clear();
            int n = Math.Max(2, Math.Min(16, _maxWorkers));
            for (int i = 0; i < n; i++) {
                var t = new Thread(TaskWorkerLoop);
                t.IsBackground = true;
                t.Priority = ThreadPriority.BelowNormal;
                t.Name = "RoKAsyncWorker_" + i;
                _workers.Add(t);
                t.Start();
            }
            _workersStarted = true;
        }
    }

    private static void TaskWorkerLoop() {
        while (!_workersStopping) {
            AsyncWorkItem item = null;
            Action<CancellationToken> workToRun = null;
            CancellationToken token = CancellationToken.None;
            lock (_queueLock) {
                while (!_workersStopping && _taskQueue.Count == 0) {
                    Monitor.Wait(_queueLock, 1000);
                }
                if (_workersStopping) break;
                if (_taskQueue.Count > 0) {
                    item = _taskQueue.Dequeue();
                    _pendingCount = Math.Max(0, _pendingCount - 1);
                    _activeCount++;
                    item.IsRunning = true;
                    workToRun = item.Work;
                    token = (item.Cts != null) ? item.Cts.Token : CancellationToken.None;
                }
            }
            if (item == null) continue;
            try {
                if (workToRun != null && !token.IsCancellationRequested) {
                    workToRun(token);
                }
            } catch {
            } finally {
                lock (_queueLock) {
                    _activeCount = Math.Max(0, _activeCount - 1);
                    item.IsRunning = false;
                    if (item.ReplaceRequested && item.NextWork != null && !_workersStopping) {
                        item.Work = item.NextWork;
                        item.NextWork = null;
                        item.ReplaceRequested = false;
                        item.Cts = new CancellationTokenSource();
                        _taskQueue.Enqueue(item);
                        _pendingCount++;
                        Monitor.Pulse(_queueLock);
                    } else {
                        AsyncWorkItem removed;
                        if (!string.IsNullOrEmpty(item.Key)) {
                            _tasksByKey.TryRemove(item.Key, out removed);
                        }
                        if (_pendingCount == 0 && _activeCount == 0) {
                            _idleEvt.Set();
                        }
                    }
                }
            }
        }
    }

    public static bool TryEnqueueSingleFlight(string key, Action<CancellationToken> work, bool replacePending = false) {
        if (work == null) return false;
        EnsureWorkersStarted();
        if (string.IsNullOrEmpty(key)) {
            return EnqueueTask(null, work) != null;
        }
        lock (_queueLock) {
            AsyncWorkItem existing;
            if (_tasksByKey.TryGetValue(key, out existing)) {
                if (!replacePending) return false;
                try { if (existing.Cts != null) existing.Cts.Cancel(); } catch {}
                if (!existing.IsRunning) {
                    existing.Work = work;
                    existing.Cts = new CancellationTokenSource();
                    existing.NextWork = null;
                    existing.ReplaceRequested = false;
                    return true;
                }
                existing.NextWork = work;
                existing.ReplaceRequested = true;
                return true;
            }
            if (_taskQueue.Count >= MaxQueuedTasks) return false;
            var item = new AsyncWorkItem {
                Key = key,
                Work = work,
                Cts = new CancellationTokenSource(),
                IsRunning = false
            };
            _tasksByKey[key] = item;
            _taskQueue.Enqueue(item);
            _pendingCount++;
            _idleEvt.Reset();
            Monitor.Pulse(_queueLock);
            return true;
        }
    }

    public static CancellationTokenSource EnqueueTask(string key, Action<CancellationToken> work) {
        if (work == null) return null;
        EnsureWorkersStarted();
        lock (_queueLock) {
            if (!string.IsNullOrEmpty(key)) {
                AsyncWorkItem existing;
                if (_tasksByKey.TryGetValue(key, out existing)) {
                    return existing.Cts;
                }
            }
            if (_taskQueue.Count >= MaxQueuedTasks) return null;
            var cts = new CancellationTokenSource();
            var item = new AsyncWorkItem {
                Key = string.IsNullOrEmpty(key) ? ("_anon_" + Guid.NewGuid().ToString("N")) : key,
                Work = work,
                Cts = cts,
                IsRunning = false
            };
            _tasksByKey[item.Key] = item;
            _taskQueue.Enqueue(item);
            _pendingCount++;
            _idleEvt.Reset();
            Monitor.Pulse(_queueLock);
            return cts;
        }
    }

    public static bool EnqueueAsyncWork(string key, Func<CancellationToken, object> backgroundWork, Action<object> onUiComplete, Control uiControl, bool replacePending = false) {
        if (backgroundWork == null) return false;
        return TryEnqueueSingleFlight(key, ct => {
            object res = null;
            try {
                if (ct.IsCancellationRequested) return;
                res = backgroundWork(ct);
            } catch (Exception ex) {
                EnqueueLog("[ASYNC_ERR] " + (key ?? "") + ": " + ex.Message + "\r\n");
                return;
            }
            if (!ct.IsCancellationRequested && onUiComplete != null) {
                object captured = res;
                PostToUi(uiControl, () => onUiComplete(captured));
            }
        }, replacePending);
    }

    public static bool IsTaskActive(string key) {
        if (string.IsNullOrEmpty(key)) return false;
        return _tasksByKey.ContainsKey(key);
    }

    public static void CancelTask(string key) {
        if (string.IsNullOrEmpty(key)) return;
        lock (_queueLock) {
            AsyncWorkItem item;
            if (_tasksByKey.TryGetValue(key, out item)) {
                item.ReplaceRequested = false;
                item.NextWork = null;
                try { if (item.Cts != null) item.Cts.Cancel(); } catch {}
            }
        }
    }

    public static void CancelAllTasks() {
        lock (_queueLock) {
            foreach (var kv in _tasksByKey) {
                kv.Value.ReplaceRequested = false;
                kv.Value.NextWork = null;
                try { if (kv.Value.Cts != null) kv.Value.Cts.Cancel(); } catch {}
            }
        }
    }

    public static bool WaitForAllTasks(int timeoutMs = 5000) {
        if (PendingTaskCount == 0 && ActiveTaskCount == 0) return true;
        try {
            return _idleEvt.Wait(Math.Max(0, timeoutMs));
        } catch {
            return false;
        }
    }

    public static void Shutdown() {
        StopBackgroundMonitor();
        List<Thread> workersSnapshot = null;
        lock (_queueLock) {
            _workersStopping = true;
            _taskQueue.Clear();
            _pendingCount = 0;
            foreach (var kv in _tasksByKey) {
                kv.Value.ReplaceRequested = false;
                kv.Value.NextWork = null;
                try { if (kv.Value.Cts != null) kv.Value.Cts.Cancel(); } catch {}
            }
            _tasksByKey.Clear();
            workersSnapshot = new List<Thread>(_workers);
            Monitor.PulseAll(_queueLock);
        }
        if (workersSnapshot != null && workersSnapshot.Count > 0) {
            var sw = System.Diagnostics.Stopwatch.StartNew();
            foreach (var t in workersSnapshot) {
                if (t == null || !t.IsAlive) continue;
                int rem = 1000 - (int)sw.ElapsedMilliseconds;
                if (rem <= 0) break;
                try { t.Join(rem); } catch {}
            }
        }
        lock (_queueLock) {
            _workers.Clear();
            _workersStarted = false;
            _pendingCount = 0;
            if (_activeCount == 0) {
                _idleEvt.Set();
            }
        }
    }

    public static void EnqueueLog(string formattedLine) {
        if (string.IsNullOrEmpty(formattedLine)) return;
        while (_logQueue.Count >= MaxLogQueueSize) {
            string dropped;
            if (!_logQueue.TryDequeue(out dropped)) break;
        }
        _logQueue.Enqueue(formattedLine);
    }

    public static string[] DrainLogs(int maxCount = 256) {
        int limit = (maxCount <= 0) ? int.MaxValue : maxCount;
        var list = new List<string>();
        string item;
        while (list.Count < limit && _logQueue.TryDequeue(out item)) {
            list.Add(item);
        }
        return list.ToArray();
    }

    public static void SetSharedState(string key, object value) {
        if (string.IsNullOrEmpty(key)) return;
        _sharedState[key] = value;
    }

    public static object GetSharedState(string key, object defaultValue = null) {
        if (string.IsNullOrEmpty(key)) return defaultValue;
        object val;
        return _sharedState.TryGetValue(key, out val) ? val : defaultValue;
    }

    public static bool TryGetSharedState(string key, out object value) {
        if (string.IsNullOrEmpty(key)) { value = null; return false; }
        return _sharedState.TryGetValue(key, out value);
    }

    public static bool RemoveSharedState(string key) {
        if (string.IsNullOrEmpty(key)) return false;
        object ignored;
        return _sharedState.TryRemove(key, out ignored);
    }

    public static Dictionary<string, object> GetSharedStateSnapshot() {
        var copy = new Dictionary<string, object>(StringComparer.OrdinalIgnoreCase);
        foreach (var kv in _sharedState) {
            copy[kv.Key] = kv.Value;
        }
        return copy;
    }

    public static void ClearSharedState() {
        _sharedState.Clear();
    }

    public static void RegisterUiControl(Control ctrl) {
        _uiControl = ctrl;
    }

    public static void PostToUi(Control ctrl, Action callback) {
        if (callback == null) return;
        Control target = ctrl ?? _uiControl;
        if (target != null && !target.IsDisposed && target.IsHandleCreated) {
            try {
                target.BeginInvoke(callback);
                return;
            } catch (ObjectDisposedException) {
            } catch (InvalidOperationException) {
            }
        }
        while (_uiQueue.Count >= MaxUiQueueSize) {
            Action dropped;
            if (!_uiQueue.TryDequeue(out dropped)) break;
        }
        _uiQueue.Enqueue(callback);
    }

    public static void PostToUiKeyed(string coalesceKey, Control ctrl, Action callback) {
        if (callback == null) return;
        if (string.IsNullOrEmpty(coalesceKey)) {
            PostToUi(ctrl, callback);
            return;
        }
        _uiKeyedPending[coalesceKey] = callback;
        if (_uiKeyedScheduled.TryAdd(coalesceKey, 1)) {
            string capturedKey = coalesceKey;
            PostToUi(ctrl, () => {
                int dummy;
                _uiKeyedScheduled.TryRemove(capturedKey, out dummy);
                Action latest;
                if (_uiKeyedPending.TryRemove(capturedKey, out latest) && latest != null) {
                    latest();
                }
            });
        }
    }

    public static void PostToUiWork(string coalesceKey, Control ctrl, Func<object> uiWork, Action<object> onComplete) {
        if (uiWork == null) return;
        Action runner = () => {
            object res = null;
            try { res = uiWork(); } catch (Exception ex) {
                EnqueueLog("[UI_WORK_ERR] " + (coalesceKey ?? "") + ": " + ex.Message + "\r\n");
                return;
            }
            if (onComplete != null) {
                try { onComplete(res); } catch (Exception ex2) {
                    EnqueueLog("[UI_CB_ERR] " + (coalesceKey ?? "") + ": " + ex2.Message + "\r\n");
                }
            }
        };
        if (!string.IsNullOrEmpty(coalesceKey)) {
            PostToUiKeyed(coalesceKey, ctrl, runner);
        } else {
            PostToUi(ctrl, runner);
        }
    }

    public static int DrainUiCallbacks(int maxCount = 512) {
        int limit = (maxCount <= 0) ? int.MaxValue : maxCount;
        int executed = 0;
        Action act;
        while (executed < limit && _uiQueue.TryDequeue(out act)) {
            executed++;
            try { if (act != null) act(); } catch {}
        }
        return executed;
    }

    public static string ComputeMd5Hex(string filePath) {
        if (string.IsNullOrEmpty(filePath) || !File.Exists(filePath)) return "";
        try {
            using (var md5 = MD5.Create())
            using (var fs = new FileStream(filePath, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete)) {
                byte[] hash = md5.ComputeHash(fs);
                var sb = new StringBuilder(32);
                for (int i = 0; i < hash.Length; i++) sb.Append(hash[i].ToString("x2"));
                return sb.ToString();
            }
        } catch {
            return "";
        }
    }

    public static string ComputeBytesMd5Hex(byte[] data) {
        if (data == null) return "";
        try {
            using (var md5 = MD5.Create()) {
                byte[] hash = md5.ComputeHash(data);
                var sb = new StringBuilder(32);
                for (int i = 0; i < hash.Length; i++) sb.Append(hash[i].ToString("x2"));
                return sb.ToString();
            }
        } catch {
            return "";
        }
    }

    public static string ComputeSha256Hex(string filePath) {
        if (string.IsNullOrEmpty(filePath) || !File.Exists(filePath)) return "";
        try {
            using (var sha = SHA256.Create())
            using (var fs = new FileStream(filePath, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete)) {
                byte[] hash = sha.ComputeHash(fs);
                var sb = new StringBuilder(64);
                for (int i = 0; i < hash.Length; i++) sb.Append(hash[i].ToString("x2"));
                return sb.ToString();
            }
        } catch {
            return "";
        }
    }

    public static Dictionary<string, string> ReadIniAllSections(string iniPath) {
        var map = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
        if (string.IsNullOrEmpty(iniPath) || !File.Exists(iniPath)) return map;
        try {
            string curSec = "";
            var sb = new StringBuilder();
            using (var fs = new FileStream(iniPath, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete))
            using (var sr = new StreamReader(fs, Encoding.UTF8)) {
                string line;
                while ((line = sr.ReadLine()) != null) {
                    string t = line.Trim();
                    if (t.Length >= 2 && t[0] == '[' && t[t.Length - 1] == ']') {
                        if (!string.IsNullOrEmpty(curSec)) {
                            map[curSec] = sb.ToString();
                        }
                        curSec = t.Substring(1, t.Length - 2).Trim();
                        sb.Clear();
                    } else if (!string.IsNullOrEmpty(curSec)) {
                        sb.AppendLine(line);
                    }
                }
            }
            if (!string.IsNullOrEmpty(curSec)) {
                map[curSec] = sb.ToString();
            }
        } catch {}
        return map;
    }

    public static string ReadIniSection(string iniPath, string sectionName) {
        if (string.IsNullOrEmpty(sectionName)) return "";
        var all = ReadIniAllSections(iniPath);
        string body;
        return all.TryGetValue(sectionName, out body) ? body : "";
    }

    public static int RunProcessBatchHidden(string fileName, string[] argsList, int timeoutEachMs = 4000) {
        if (string.IsNullOrEmpty(fileName) || argsList == null || argsList.Length == 0) return 0;
        int ok = 0;
        for (int i = 0; i < argsList.Length; i++) {
            string args = argsList[i];
            if (string.IsNullOrEmpty(args)) continue;
            if (RoKWin32.RunProcessHidden(fileName, args, timeoutEachMs)) ok++;
        }
        return ok;
    }

    public static bool RegImportSilent(string regFilePath, int timeoutMs = 6000) {
        if (string.IsNullOrEmpty(regFilePath) || !File.Exists(regFilePath)) return false;
        return RoKWin32.RunProcessHidden("reg.exe", "import \"" + regFilePath + "\"", timeoutMs);
    }

    public static bool VerifyBoxJunctionsFast(string accDir, string srcBinDir, string targetGameDir, string expectedToken) {
        if (string.IsNullOrEmpty(accDir) || string.IsNullOrEmpty(srcBinDir) || string.IsNullOrEmpty(targetGameDir)) return false;
        try {
            string accMassData = Path.Combine(accDir, "MASS_Data");
            string baseMassData = Path.Combine(targetGameDir, "MASS_Data");
            if (Directory.Exists(baseMassData)) {
                if (!Directory.Exists(accMassData)) return false;
                var diMd = new DirectoryInfo(accMassData);
                if ((diMd.Attributes & FileAttributes.ReparsePoint) == 0) return false;
                string tgt = RoKWin32.GetReparseTargetFast(accMassData);
                if (string.IsNullOrEmpty(tgt)) return false;
                string normTgt = Path.GetFullPath(tgt).TrimEnd('\\');
                string normBase = Path.GetFullPath(baseMassData).TrimEnd('\\');
                if (!string.Equals(normTgt, normBase, StringComparison.OrdinalIgnoreCase)) return false;
                if (!File.Exists(Path.Combine(accMassData, @"il2cpp_data\Metadata\global-metadata.dat"))) return false;
            }
            string[] srcFiles = Directory.GetFiles(srcBinDir);
            for (int i = 0; i < srcFiles.Length; i++) {
                string sf = srcFiles[i];
                string fn = Path.GetFileName(sf);
                string df = Path.Combine(accDir, fn);
                if (!File.Exists(df)) return false;
                var si = new FileInfo(sf);
                var di = new FileInfo(df);
                if (si.Length != di.Length || si.LastWriteTimeUtc != di.LastWriteTimeUtc) return false;
            }
            string baseSave = Path.Combine(targetGameDir, "save");
            string accSave = Path.Combine(accDir, "save");
            if (Directory.Exists(baseSave) && Directory.Exists(accSave)) {
                string[] subFolders = new string[] { "CHF", "SU", "optional_dlc" };
                for (int i = 0; i < subFolders.Length; i++) {
                    string srcF = Path.Combine(baseSave, subFolders[i]);
                    string dstF = Path.Combine(accSave, subFolders[i]);
                    bool srcExists = Directory.Exists(srcF);
                    bool dstExists = Directory.Exists(dstF);
                    if (srcExists != dstExists) return false;
                    if (srcExists) {
                        var subDi = new DirectoryInfo(dstF);
                        if ((subDi.Attributes & FileAttributes.ReparsePoint) == 0) return false;
                        string sTgt = RoKWin32.GetReparseTargetFast(dstF);
                        if (string.IsNullOrEmpty(sTgt)) return false;
                        if (!string.Equals(Path.GetFullPath(sTgt).TrimEnd('\\'), Path.GetFullPath(srcF).TrimEnd('\\'), StringComparison.OrdinalIgnoreCase)) return false;
                    }
                }
                if (!string.IsNullOrEmpty(expectedToken)) {
                    string tokFile = Path.Combine(accSave, "rok_client_token.txt");
                    if (!File.Exists(tokFile)) return false;
                    string curTok = File.ReadAllText(tokFile, Encoding.ASCII).Trim();
                    if (!string.Equals(curTok, expectedToken, StringComparison.Ordinal)) return false;
                }
            }
            return true;
        } catch {
            return false;
        }
    }

    public static void PruneStaleSandboxedLsDat(string sbRoot, string accName, string toolRoot, string userProfile) {
        if (string.IsNullOrEmpty(sbRoot) || !Directory.Exists(sbRoot)) return;
        try {
            var candidates = new List<string> {
                Path.Combine(sbRoot, @"user\current\Downloads\tool\Rise of Kingdoms\MASS_Data\StreamingAssets\ls.dat"),
                Path.Combine(sbRoot, @"user\current\Downloads\tool\Rise of Kingdoms Global\MASS_Data\StreamingAssets\ls.dat"),
                Path.Combine(sbRoot, @"user\current\Downloads\tool\Rise of Kingdoms VN\Rise of Kingdoms Game\MASS_Data\StreamingAssets\ls.dat"),
                Path.Combine(sbRoot, @"user\current\Downloads\tool\Accounts\" + accName + @"\MASS_Data\StreamingAssets\ls.dat"),
                Path.Combine(sbRoot, @"user\current\Downloads\tool\Zigp\Accounts\" + accName + @"\MASS_Data\StreamingAssets\ls.dat"),
                Path.Combine(sbRoot, @"drive\C\Zigp\Accounts\" + accName + @"\MASS_Data\StreamingAssets\ls.dat")
            };
            if (!string.IsNullOrEmpty(toolRoot) && !string.IsNullOrEmpty(userProfile) &&
                toolRoot.StartsWith(userProfile, StringComparison.OrdinalIgnoreCase)) {
                string rel = toolRoot.Substring(userProfile.Length).TrimStart('\\');
                if (!string.IsNullOrEmpty(rel)) {
                    candidates.Add(Path.Combine(sbRoot, @"user\current\" + rel + @"\Accounts\" + accName + @"\MASS_Data\StreamingAssets\ls.dat"));
                }
            }
            for (int i = 0; i < candidates.Count; i++) {
                if (File.Exists(candidates[i])) {
                    try { File.Delete(candidates[i]); } catch {}
                }
            }
        } catch {}
    }

    // Returns 0 = clean & up-to-date, 1 = needs patch or heal from .bak, -1 = error
    public static int InspectLsDatNeedsPatchOrHeal(string lsPath, string bakPath, Dictionary<string, byte[]> overrides) {
        if (string.IsNullOrEmpty(lsPath) || !File.Exists(lsPath) || overrides == null || overrides.Count == 0) return -1;
        try {
            bool hasValidBak = (!string.IsNullOrEmpty(bakPath) && File.Exists(bakPath));
            using (var zLs = ZipFile.OpenRead(lsPath)) {
                ZipArchive zBak = hasValidBak ? ZipFile.OpenRead(bakPath) : null;
                try {
                    if (zBak != null) {
                        if (zLs.Entries.Count != zBak.Entries.Count) return 1;
                        foreach (var be in zBak.Entries) {
                            if (overrides.ContainsKey(be.FullName)) continue;
                            var le = zLs.GetEntry(be.FullName);
                            if (le == null || le.Length != be.Length) return 1;
                        }
                    }
                    using (var md5 = MD5.Create()) {
                        foreach (var kv in overrides) {
                            var le = zLs.GetEntry(kv.Key);
                            if (le == null) {
                                if (zBak != null && zBak.GetEntry(kv.Key) != null) return 1;
                                continue;
                            }
                            if (le.Length != kv.Value.LongLength) return 1;
                            byte[] hExisting;
                            using (var s = le.Open()) {
                                hExisting = md5.ComputeHash(s);
                            }
                            byte[] hTarget = md5.ComputeHash(kv.Value);
                            for (int i = 0; i < hExisting.Length; i++) {
                                if (hExisting[i] != hTarget[i]) return 1;
                            }
                        }
                    }
                } finally {
                    if (zBak != null) zBak.Dispose();
                }
            }
            return 0;
        } catch {
            return -1;
        }
    }

    public static bool BuildPatchedLsDatZip(string srcZipPath, string dstTmpZipPath, Dictionary<string, byte[]> overrides) {
        if (string.IsNullOrEmpty(srcZipPath) || string.IsNullOrEmpty(dstTmpZipPath) || !File.Exists(srcZipPath)) return false;
        try {
            if (File.Exists(dstTmpZipPath)) File.Delete(dstTmpZipPath);
            using (var zIn = ZipFile.OpenRead(srcZipPath))
            using (var fsOut = new FileStream(dstTmpZipPath, FileMode.Create, FileAccess.Write, FileShare.None))
            using (var zOut = new ZipArchive(fsOut, ZipArchiveMode.Create, false)) {
                byte[] copyBuf = new byte[65536];
                foreach (var inEnt in zIn.Entries) {
                    var outEnt = zOut.CreateEntry(inEnt.FullName, CompressionLevel.Fastest);
                    using (var outStream = outEnt.Open()) {
                        byte[] customBytes;
                        if (overrides != null && overrides.TryGetValue(inEnt.FullName, out customBytes)) {
                            outStream.Write(customBytes, 0, customBytes.Length);
                        } else {
                            using (var inStream = inEnt.Open()) {
                                int read;
                                while ((read = inStream.Read(copyBuf, 0, copyBuf.Length)) > 0) {
                                    outStream.Write(copyBuf, 0, read);
                                }
                            }
                        }
                    }
                }
            }
            return true;
        } catch {
            try { if (File.Exists(dstTmpZipPath)) File.Delete(dstTmpZipPath); } catch {}
            return false;
        }
    }

    public class SystemOptPassResult {
        public int ProcCount;
        public int MaxSingleRamMB;
        public int BeforeMB;
        public int AfterMB;
        public int SavedMB;
    }

    public static SystemOptPassResult RunSystemOptimizationPassFast(bool wantEco, bool killCrashHelper, bool doTrim) {
        var res = new SystemOptPassResult();
        if (killCrashHelper) {
            foreach (string crashName in new string[] { "UnityCrashHandler64", "UnityCrashHandler32" }) {
                try {
                    foreach (var cp in System.Diagnostics.Process.GetProcessesByName(crashName)) {
                        try { cp.Kill(); } catch {}
                        finally { try { cp.Dispose(); } catch {} }
                    }
                } catch {}
            }
        }
        System.Diagnostics.Process[] procs = null;
        try { procs = System.Diagnostics.Process.GetProcessesByName("MASS"); } catch {}
        if (procs == null || procs.Length == 0) {
            _ecoAppliedByPid.Clear();
            return res;
        }
        res.ProcCount = procs.Length;
        var alive = new HashSet<int>();
        var pidList = new List<int>(procs.Length);
        int beforeMB = 0;
        int maxSingle = 0;
        for (int i = 0; i < procs.Length; i++) {
            var p = procs[i];
            try {
                int pid = p.Id;
                alive.Add(pid);
                pidList.Add(pid);
                int mb = (int)Math.Round(p.WorkingSet64 / 1048576.0);
                beforeMB += mb;
                if (mb > maxSingle) maxSingle = mb;
                bool curEco;
                if (!_ecoAppliedByPid.TryGetValue(pid, out curEco) || curEco != wantEco) {
                    if (RoKWin32.SetProcessEcoMode(pid, wantEco)) {
                        _ecoAppliedByPid[pid] = wantEco;
                    }
                }
            } catch {}
            finally { try { p.Dispose(); } catch {} }
        }
        foreach (int oldPid in _ecoAppliedByPid.Keys) {
            if (!alive.Contains(oldPid)) {
                bool removed;
                _ecoAppliedByPid.TryRemove(oldPid, out removed);
            }
        }
        res.MaxSingleRamMB = maxSingle;
        res.BeforeMB = beforeMB;
        if (!doTrim) {
            res.AfterMB = beforeMB;
            return res;
        }
        for (int i = 0; i < pidList.Count; i++) {
            try { RoKWin32.TrimProcessMemory(pidList[i]); } catch {}
        }
        int afterMB = 0;
        try {
            var afterProcs = System.Diagnostics.Process.GetProcessesByName("MASS");
            for (int i = 0; i < afterProcs.Length; i++) {
                try { afterMB += (int)Math.Round(afterProcs[i].WorkingSet64 / 1048576.0); } catch {}
                finally { try { afterProcs[i].Dispose(); } catch {} }
            }
        } catch {}
        res.AfterMB = afterMB;
        res.SavedMB = Math.Max(0, beforeMB - afterMB);
        return res;
    }

    public static int GetSystemMemoryMB() {
        return RoKWin32.GetTotalPhysicalMemoryMB();
    }
}
"@

if (-not ("RoKAsyncEngine" -as [type])) {
    Add-Type -TypeDefinition $Win32Code -ReferencedAssemblies @("System.Drawing", "System.Windows.Forms", "System.IO.Compression", "System.IO.Compression.FileSystem") -IgnoreWarnings -ErrorAction Stop
}
[void][RoKWin32]::SetProcessDPIAware()
try { [RoKWin32]::IconsDir = Join-Path $ToolRoot "assets\icons" } catch {}
if ($env:ZIGP_TEST_MODE -ne "1") {
    try { [RoKAsyncEngine]::StartBackgroundMonitor($AccountsRoot) } catch {}
}

function Register-ZigpUiControl([System.Windows.Forms.Control]$ctrl) {
    if ("RoKAsyncEngine" -as [type]) {
        [RoKAsyncEngine]::RegisterUiControl($ctrl)
    }
}

function Wait-ZigpBackgroundTasks {
    param([int]$TimeoutMs = 5000)
    if ("RoKAsyncEngine" -as [type]) {
        return [RoKAsyncEngine]::WaitForAllTasks($TimeoutMs)
    }
    return $true
}

function Invoke-ZigpUiDrain {
    param([int]$MaxCount = 512)
    if ("RoKAsyncEngine" -as [type]) {
        return [RoKAsyncEngine]::DrainUiCallbacks($MaxCount)
    }
    return 0
}

function Invoke-ZigpAsyncOrSync {
    param(
        [string]$Key = "",
        [scriptblock]$Work = $null,
        [System.Func[System.Threading.CancellationToken, object]]$BackgroundWork = $null,
        [scriptblock]$OnComplete = $null,
        [System.Windows.Forms.Control]$Control = $null,
        [switch]$ReplacePending,
        [object[]]$ArgumentList = @()
    )
    $runSync = ($env:ZIGP_TEST_MODE -eq "1" -and (-not $script:ForceAsyncInTest))
    if ($runSync) {
        $res = $null
        if ($null -ne $BackgroundWork) {
            $res = $BackgroundWork.Invoke([System.Threading.CancellationToken]::None)
        }
        elseif ($null -ne $Work) {
            if ($ArgumentList -and $ArgumentList.Count -gt 0) {
                $res = & $Work @ArgumentList
            } else {
                $res = & $Work
            }
        }
        if ($null -ne $OnComplete) {
            & $OnComplete $res
        }
        return $res
    }

    if ($null -ne $BackgroundWork) {
        $uiAct = if ($null -ne $OnComplete) { [System.Action[object]]$OnComplete } else { $null }
        return [RoKAsyncEngine]::EnqueueAsyncWork($Key, $BackgroundWork, $uiAct, $Control, [bool]$ReplacePending)
    }

    if ($null -ne $Work) {
        $uiWorkFn = if ($ArgumentList -and $ArgumentList.Count -gt 0) {
            $wCopy = $Work
            $aCopy = $ArgumentList
            [System.Func[object]]{ & $wCopy @aCopy }.GetNewClosure()
        } else {
            [System.Func[object]]$Work
        }
        $uiCb = if ($null -ne $OnComplete) { [System.Action[object]]$OnComplete } else { $null }
        $cKey = if ($Key) { "async:" + $Key } else { "" }
        [RoKAsyncEngine]::PostToUiWork($cKey, $Control, $uiWorkFn, $uiCb)
        return $true
    }

    return $false
}

function Enable-ControlDoubleBuffer($ctrl) {
    if (-not $ctrl) { return }
    try {
        $prop = $ctrl.GetType().GetProperty("DoubleBuffered", [System.Reflection.BindingFlags]"Instance,NonPublic,Public")
        if ($prop) { $prop.SetValue($ctrl, $true, $null) }
    }
    catch {}
}
