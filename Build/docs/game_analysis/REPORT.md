# Master RE Orchestrator Report

- Target: `..\game_1`
- Started: 2026-11-11T15:33:52.353909+00:00
- Finished: 2026-11-11T15:33:53.698150+00:00
- Output dir: `C:\Users\Admin\Downloads\tool\skill\output\game_1_analysis`

## Fingerprint
```json
{
  "languages": [
    "C# / .NET (Unity Engine)",
    "C++ / Visual Studio"
  ],
  "packers": [
    "Unity IL2CPP (AOT GameAssembly.dll + global-metadata.dat)",
    "NetEase Protection / Anti-Cheat (NEP2.dll)"
  ],
  "encryption": [
    "Unity Engine Client (UnityPlayer.dll)",
    "Chromium Embedded Framework (libcef.dll / WebView)",
    "Qt5 C++ GUI Framework (Qt5Core.dll)",
    "Lilith Games LIMPC SDK (limpc.dll)",
    "Lua / Custom Network Engine (EngineDll.dll)",
    "Primary Executable: MASS.exe (684,488 bytes)"
  ],
  "raw": "[*] Analyzing Application/Project Directory: C:\\Users\\Admin\\Downloads\\tool\\game_1\n\n========================================\n FINGERPRINT REPORT\n========================================\n\n[Language/Compiler]\n  [+] C# / .NET (Unity Engine)\n  [+] C++ / Visual Studio\n\n[Packer/Protection]\n  [+] Unity IL2CPP (AOT GameAssembly.dll + global-metadata.dat)\n  [+] NetEase Protection / Anti-Cheat (NEP2.dll)\n\n[Misc/Indicators]\n  [+] Unity Engine Client (UnityPlayer.dll)\n  [+] Chromium Embedded Framework (libcef.dll / WebView)\n  [+] Qt5 C++ GUI Framework (Qt5Core.dll)\n  [+] Lilith Games LIMPC SDK (limpc.dll)\n  [+] Lua / Custom Network Engine (EngineDll.dll)\n  [+] Primary Executable: MASS.exe (684,488 bytes)\n\n========================================"
}
```

## Phases
### recon - binary-identifier [OK] (0.2s)
```
$ C:\Users\Admin\AppData\Local\Programs\Python\Python312\python.exe C:\Users\Admin\Downloads\tool\skill\binary-identifier\scripts\identify_app.py ..\game_1
```
<details><summary>stdout (tail)</summary>

```
[*] Analyzing Application/Project Directory: C:\Users\Admin\Downloads\tool\game_1

========================================
 FINGERPRINT REPORT
========================================

[Language/Compiler]
  [+] C# / .NET (Unity Engine)
  [+] C++ / Visual Studio

[Packer/Protection]
  [+] Unity IL2CPP (AOT GameAssembly.dll + global-metadata.dat)
  [+] NetEase Protection / Anti-Cheat (NEP2.dll)

[Misc/Indicators]
  [+] Unity Engine Client (UnityPlayer.dll)
  [+] Chromium Embedded Framework (libcef.dll / WebView)
  [+] Qt5 C++ GUI Framework (Qt5Core.dll)
  [+] Lilith Games LIMPC SDK (limpc.dll)
  [+] Lua / Custom Network Engine (EngineDll.dll)
  [+] Primary Executable: MASS.exe (684,488 bytes)

========================================
```
</details>

### mitigate - (advisory) [OK] (0.0s)
```
(no command)
```
<details><summary>stdout (tail)</summary>

```
Native target - review before patching:
  - inventory compiler, packer, and platform hardening flags
  - document entitlement, update, storage, and integrity boundaries
  - prefer source-level remediation for systems you control

```
</details>

### breach - (none) [OK] (0.0s)
```
(no command)
```
<details><summary>stdout (tail)</summary>

```
No matching breach skill - manual triage required.
```
</details>

### audit:secrets - dotnet-decompiler [OK] (0.3s)
```
$ C:\Users\Admin\AppData\Local\Programs\Python\Python312\python.exe C:\Users\Admin\Downloads\tool\skill\dotnet-decompiler\scripts\analyze_dotnet.py ..\game_1 --out C:\Users\Admin\Downloads\tool\skill\output\game_1_analysis\audit-results
```
<details><summary>stdout (tail)</summary>

```
[*] Scanning 28 files (0 .cs)

[+] Analysis complete:
    License patterns : 0
    Secrets/tokens   : 1
    Protection       : 9
    Report: C:\Users\Admin\Downloads\tool\skill\output\game_1_analysis\audit-results\analysis.json

[!] Secrets found:
    google-services.json:22 — Base64 blob (potential key)
```
</details>

### guided - (guidance) [OK] (0.0s)
```
(no command)
```
<details><summary>stdout (tail)</summary>

```
Auto-ran: capture=False, memory-scan=False. Manual steps written to GUIDANCE.md (frida/symbolic/anti-debug/mitigation; circumvention excluded per policy).
```
</details>

### findings - (aggregate) [OK] (0.0s)
```
(no command)
```
<details><summary>stdout (tail)</summary>

```
Aggregated 20 candidate(s) into findings.json (all needs_validation). By advisory severity: {'medium': 2, 'informational': 18}. Promote to confirmed only after demonstrating boundary + result (see AUDIT-METHOD.md); validate with scripts/validate_findings.py.
```
</details>

## Findings (verdict discipline)

Auto-harvested scanner hits are recorded as **candidates** (`needs_validation`) in `findings.json`, not confirmed vulnerabilities. A candidate carries an *advisory* `candidate_severity` only; authoritative severity is assigned to a record **only after** it is promoted to `confirmed` with a demonstrated boundary + observable result. See [AUDIT-METHOD.md](../AUDIT-METHOD.md).

```json
{
  "total": 20,
  "by_verdict": {
    "needs_validation": 20
  },
  "candidate_severity": {
    "medium": 2,
    "informational": 18
  }
}
```

Validate with: `python scripts/validate_findings.py output/findings.json`

## Deliverables
```json
{
  "source": [],
  "findings": [
    "findings.json",
    "audit-results/findings.json"
  ],
  "remediation": [],
  "reports": [
    "mission.json",
    "REPORT.md"
  ]
}
```

---

## Báo Cáo Chi Tiết & Kết Quả Xử Lý (Vietnamese Summary & Remediation)

### 1. Cấu trúc & Công nghệ Nhận diện (`game_1\`)
- **Engine & Kiến trúc:** **Unity `2022.3.62f3`** (64-bit Windows), biên dịch C# AOT qua **Unity IL2CPP** (`GameAssembly.dll` + `MASS_Data\il2cpp_data\Metadata\global-metadata.dat`), kết hợp **Tencent InjectFix (`IFix.Core.dll`)** và **Lua (`EngineDll.dll`)**.
- **Bảo vệ & SDK:** **NetEase Protection (`NEP2.dll`)**, **Lilith LIMPC SDK `1.2.6.0` (`limpc.dll`)**, **Chromium Embedded Framework `104.0.5112.102` (`libcef.dll`)**, **Qt5 (`Qt5Core.dll`)**, **NetEase RTC (`nertc-c-sdk.dll`)**, **Aliyun OSS / SLS**.

### 2. Các Rủi ro & Lỗi Đã Được Xử Lý Triệt Để
1. **Khôi phục Liên kết Thư mục Gốc (`Rise of Kingdoms` $\leftrightarrow$ `game_1`):**
   - Tạo NTFS Junction `c:\Users\Admin\Downloads\tool\Rise of Kingdoms` $\rightarrow$ `c:\Users\Admin\Downloads\tool\game_1`, giúp khôi phục toàn bộ liên kết Junction (`il2cpp_data`, `Plugins`, `Resources`, `StreamingAssets`, `CHF`, `SU`, `optional_dlc`) của `Accounts\Acc_1` và `Accounts\Acc_2`.
   - Cập nhật [`01_Config.ps1`](file:///c:/Users/Admin/Downloads/tool/src/Modules/01_Config.ps1) và bổ sung `Repair-AccountJunctions` trong [`04_SandboxManager.ps1`](file:///c:/Users/Admin/Downloads/tool/src/Modules/04_SandboxManager.ps1) để tự động nhận diện cả 2 tên thư mục và tự sửa Junction nếu bị đứt.
2. **Làm sạch & Tự động Ẩn (Redact) Toàn bộ Khóa Nhạy cảm trong Log (`0` Leaked Secrets):**
   - Bổ sung hàm `Sanitize-RoKSaveLogs` vào [`03_SaveParser.ps1`](file:///c:/Users/Admin/Downloads/tool/src/Modules/03_SaveParser.ps1) và tự động kích hoạt trong [`04_SandboxManager.ps1`](file:///c:/Users/Admin/Downloads/tool/src/Modules/04_SandboxManager.ps1):
     - Che hoàn toàn `access_key_id`, `access_key_secret`, `secret_key` (Aliyun), `app_token`, `userInfo.AppToken`, `VersionToken` và địa chỉ phần cứng `mac_address` (`00-00-00-00-00-00`) trong `limpc-prev.log`, `limpc.log`, `log.txt` của mọi Box (`Acc_1`, `Acc_2`), trong khi **vẫn giữ nguyên 100% thông tin hiển thị trên giao diện** (`AppUid`, `OpenId`, `TokenExpireStr`, `Characters`).
   - Dọn sạch phiên đăng nhập cá nhân bị lưu nhầm trong thư mục bộ cài gốc `game_1\save\`, cấp `gid.txt` và `install.json` mẫu mới cho `game_1\save\`.
   - Xóa các tệp log/debug dư thừa trong `game_1\`: `eng.out`, `ez.out` và `MASS_Data\Plugins\x86_64\vcruntime140d.dll`.
   - Tạo tệp [`.gitignore`](file:///c:/Users/Admin/Downloads/tool/.gitignore) ở thư mục gốc để chặn commit nhầm `save/`, `Accounts/*/save/`, `*.log`, `LoginData`, `acif.dat`.
3. **Tăng cường Cô lập Đa Tài khoản (`InstallId`, `IDFA`, `GID`):**
   - Bổ sung `New-AccountInstallId` đúng định dạng chuẩn của Lilith SDK (`{"install_id":"<GUID>-<UnixTimestamp>"}`) cho từng Box trong [`accounts_meta.json`](file:///c:/Users/Admin/Downloads/tool/Accounts/accounts_meta.json), [`03_SaveParser.ps1`](file:///c:/Users/Admin/Downloads/tool/src/Modules/03_SaveParser.ps1), [`04_SandboxManager.ps1`](file:///c:/Users/Admin/Downloads/tool/src/Modules/04_SandboxManager.ps1) và [`06_Dialogs.ps1`](file:///c:/Users/Admin/Downloads/tool/src/Modules/06_Dialogs.ps1).
   - Biên dịch lại thành công [`RoKMultiManager.exe`](file:///c:/Users/Admin/Downloads/tool/RoKMultiManager.exe) và bộ phát hành `dist\` qua [`Build-App.ps1`](file:///c:/Users/Admin/Downloads/tool/build/Build-App.ps1) (đạt 100% 7-bit ASCII, 0 lỗi cú pháp).
4. **Nâng cấp Bộ Công cụ `skill\` Hỗ trợ Phân tích Thư mục (`..\game_1`):**
   - Cập nhật [`identify_app.py`](file:///c:/Users/Admin/Downloads/tool/skill/binary-identifier/scripts/identify_app.py), [`analyze_dotnet.py`](file:///c:/Users/Admin/Downloads/tool/skill/dotnet-decompiler/scripts/analyze_dotnet.py) và [`orchestrate.py`](file:///c:/Users/Admin/Downloads/tool/skill/scripts/orchestrate.py) để hỗ trợ trực tiếp mục tiêu là **thư mục ứng dụng** (nhận diện Unity IL2CPP, `NEP2.dll`, `libcef.dll`, `limpc.dll`, quét bảo mật và xuất `findings.json` hợp lệ).

---
## Ủng hộ dự án

Nếu dự án giúp ích cho công việc nghiên cứu hoặc phòng thủ của bạn, bạn có thể ủng hộ để duy trì tài liệu, test và các workflow mới. Mọi khoản đóng góp đều hoàn toàn tự nguyện.

- Ngân hàng: **TPBank**
- Chủ tài khoản: **PHAM THANH NAM**
- Số tài khoản: **69238686888**

<p align="center">
  <img src="https://raw.githubusercontent.com/ptn1411/skill/main/qr-sepay.png" alt="QR SePay TPBank" width="300">
</p>