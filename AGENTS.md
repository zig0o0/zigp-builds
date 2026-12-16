# AGENTS.md — Trợ Lý Zigp beta-0.0.1 (`Zigp-0.0.1.exe`)

Tài liệu định hướng kiến trúc phân tầng, quy chuẩn mã nguồn và kho **AI Agent Skills thống nhất** cho dự án **Trợ Lý Zigp beta-0.0.1** (Quản lý đa tài khoản & Tự động hóa **Rise of Kingdoms PC — `MASS.exe`**).

---

## 1. Kiến trúc Dự án Phân tầng Chuẩn (Clean Layered Architecture)

Dự án được tổ chức khoa học theo các tầng trách nhiệm rõ ràng, tách biệt hoàn toàn giữa **Game (`Rise of Kingdoms VN\`, `Rise of Kingdoms Global\`)**, **Ứng dụng & Vận hành (`Zigp\`)**, **Phát triển & Kiểm thử (`Build\`)**, và **Bộ cài đặt (`Installer\`)**:

```text
c:\Users\Admin\Downloads\tool\
├── AGENTS.md                        # Tài liệu kiến trúc & điều phối AI Agent
├── .agents\                         # Kho AI Agent Skills duy nhất
├── Rise of Kingdoms VN\             # Game Rise of Kingdoms bản Việt Nam (Gamota, MASS.exe trong Rise of Kingdoms Game\)
├── Rise of Kingdoms Global\         # Game Rise of Kingdoms bản Quốc tế (Global, MASS.exe)
├── Zigp\                            # Thư mục ứng dụng & vận hành (1:1 với C:\Zigp\)
│   ├── Zigp-0.0.1.exe               # Ứng dụng thực thi chính (Trợ Lý Zigp beta-0.0.1)
│   ├── Accounts\                    # Thư mục cô lập riêng từng Box tài khoản (Acc_1, Acc_2, Acc_3, ...)
│   ├── assets\icons\                # Bộ Icon PNG gốc trích xuất 100% từ AssetBundle của Game
│   ├── config\                      # Cấu hình người dùng (accounts_meta.json, game_paths.json, *.json, *.ppx)
│   ├── logs\bot_activity.log        # Nhật ký hoạt động tự động xoay vòng dung lượng (giới hạn 2MB)
│   ├── tools\                       # installers\, patch_bundle\ (ls_patch_bundle.zip), proxifyre\, socks_bridge\
│   └── src\                         # Mã nguồn 4 tầng + Host + SetupInstaller
│       ├── Main.ps1                 # Điểm vào (Entry Point) nạp tuần tự 4 tầng Module
│       ├── LauncherHost.cs          # C# Native Windows Host biên dịch thành Zigp\Zigp-0.0.1.exe
│       ├── SetupInstaller.cs        # Trình cài đặt All-in-One xuất ra Installer\Zigp-0.0.1.exe
│       ├── SetupInstaller.manifest  # UAC Manifest cấp quyền cài đặt ngầm Sandboxie & NDIS Driver
│       ├── Core\                    # [Tầng 1] 01_Config.ps1, 02_Win32Native.ps1
│       ├── Engine\                  # [Tầng 2] 01_SaveParser..07_BulkAccountEngine
│       ├── Bots\                    # [Tầng 3] 01_TelemetryState..08_AccountOpsBot
│       └── UI\                      # [Tầng 4] 01_UiComponents..08_BoxContextDialogs
├── Build\                           # Công cụ build, Lua bytecode, kiểm thử & tài liệu
│   ├── Build-App.ps1                # Kiểm định AST + 7-bit ASCII toàn bộ dự án & biên dịch Zigp\Zigp-0.0.1.exe + Installer\
│   ├── patch_ls.py                  # Điểm vào biên dịch & đóng gói kho Lua 5.1 Bytecode (ls.dat)
│   ├── extract_game_icons.py        # Trích xuất bộ Icon PNG gốc vào Zigp\assets\icons\
│   ├── lua_patches\                 # Gói module Python Lua 5.1 Bytecode (core_codec.py, p01..p08)
│   ├── tests\                       # Bộ kiểm thử tự động Pester 3.4.0 & pytest
│   ├── docs\                        # Tài liệu phân tích kỹ thuật (game_analysis\, HANDOFF.md)
│   └── archive\                     # Lưu trữ tham khảo (beta001\)
└── Installer\                       # Sản phẩm phát hành cho khách hàng
    ├── Zigp-0.0.1.exe               # FILE .EXE DUY NHẤT GỬI KHÁCH HÀNG (Cài đặt Trợ Lý Zigp beta-0.0.1 từ A-Z)
    └── update\                      # Gói cập nhật LAN/GitHub (zigp_update.zip + version.json)
```

---

## 2. Quy chuẩn Kỹ thuật Bắt buộc

1. **Mã hóa 100% 7-bit ASCII cho toàn bộ file `.ps1`**:
   - Mọi chuỗi tiếng Việt hiển thị trên giao diện phải đi qua hàm `U "\uXXXX"` định nghĩa tại [`01_Config.ps1`](file:///c:/Users/Admin/Downloads/tool/Zigp/src/Core/01_Config.ps1) để không bao giờ xảy ra lỗi lệch bảng mã UTF-8/ANSI trên Windows PowerShell 5.1.
2. **Dữ liệu Thực tế 100% & Chạy Ngầm 0 Tốn Gem**:
   - Mọi thông số trên bảng **`BOX / CẤU HÌNH`**, **`NHÂN VẬT`**, **`THÔNG TIN NHÂN VẬT`** đều đọc trực tiếp từ file nhị phân trong `Zigp\Accounts\Acc_X\save` qua [`01_SaveParser.ps1`](file:///c:/Users/Admin/Downloads/tool/Zigp/src/Engine/01_SaveParser.ps1) và [`01_TelemetryState.ps1`](file:///c:/Users/Admin/Downloads/tool/Zigp/src/Bots/01_TelemetryState.ps1).
   - Tuyệt đối không chiếm chuột/bàn phím, không bật popup trong game và không tiêu tốn Gem của người chơi.
3. **Biên dịch Bytecode & Đóng gói Phát hành**:
   - Biên dịch Lua Bytecode: `python .\Build\patch_ls.py` (tất cả 15 module `.ls` phải đạt `EngineDll.luaL_loadbuffer OK`).
   - Đóng gói ứng dụng: `powershell -ExecutionPolicy Bypass -File .\Build\Build-App.ps1` để kiểm định cú pháp AST + 7-bit ASCII toàn bộ các tầng và xuất [`Zigp\Zigp-0.0.1.exe`](file:///c:/Users/Admin/Downloads/tool/Zigp/Zigp-0.0.1.exe) + [`Installer\Zigp-0.0.1.exe`](file:///c:/Users/Admin/Downloads/tool/Installer/Zigp-0.0.1.exe).
