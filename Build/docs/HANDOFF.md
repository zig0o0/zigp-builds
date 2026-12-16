# HANDOFF.md — Trợ Lý Zigp beta-0.0.1 (`Zigp-0.0.1.exe`)

Tài liệu bàn giao ngữ cảnh, danh sách các file đã chỉnh sửa, trạng thái build/test/OTA hiện tại và các đầu việc tiếp theo của dự án tại `c:\Users\Admin\Downloads\tool\`.

---

## 1. Tóm tắt Ngữ cảnh & Các Hạng mục Đã Hoàn Thành

Trong phiên làm việc này, hệ thống đã trải qua các đợt sửa lỗi, tinh gọn UI và tối ưu hành vi vận hành:

1. **Ổn định Đăng nhập, Cô lập Sandboxie & Tăng tốc Xây dựng**:
   - Sửa lỗi cô lập HWID/Sandboxie cho TK Khách, xử lý `11404 TOKEN_EXPIRED` & tự bấm `Reauthorize` ở `#/unauthorized`, hiển thị thân thiện mã ban `11006 ACCOUNT_BANNED`.
   - Sửa lỗi văng game (`Utils:Error` -> `GameRoot.ExitGame()`) ở `AutoSpeedupTick` bằng cách đọc trực tiếp `ItemData.MyItemList`.
   - Thêm giãn nhịp khởi động (boot stagger) và làm mượt nhịp gọi trong `p05_gift_and_alliance.py` & `p03_city_and_troops.py`.

2. **Thống nhất & Tinh gọn UI Cài đặt (chuẩn `RoKCheckRow` `18x18` checkbox + `22x22` icon)**:
   - **`Auto Đi Farm`** (`Show-FarmConfigDialog`): Bỏ chữ ở 4 ô tài nguyên (chỉ giữ icon), rút gọn nhãn (`Auto Đi Farm`, `Auto Thu hoạch`, `Ko Farm RSS LM khác`), đồng bộ kích thước ô tích & icon.
   - **`Auto Chợ`** (`Show-MarketConfigDialog`): Thiết kế lại tối giản bỏ banner/tab thừa, bỏ ô tích `Bật Auto Chợ` thừa, đổi `Mua bằng TN` -> `Mua Bằng RSS` (4 ô RSS chỉ giữ icon), bỏ đánh số `1. 2. 3. 4.` ở cột `NHÓM`, rút gọn tên 11 mục Buff kèm icon, xóa các nút `Chọn hết` / `Bỏ hết` / `Chạy ngay`, dọn mã chết trong `07_AutoMarketBot.ps1`.
   - **`Auto Sử Dụng & Nhận Quà`** (`Show-AutoUseConfigDialog`): Gom 4 nhóm (`Tài nguyên`, `Buff`, `Khác`, `Nhận Quà`) lên 1 màn hình duy nhất, bỏ ô tích `Kích hoạt` thừa, dùng `Height = 28` với `18x18` checkbox và `22x22` icon.

3. **Sửa Lỗi `Auto Đi Farm` (`p01_net_and_world.py`)**:
   - Bổ sung `RssSearchHandler:IsGatheringHero(hid)` quét `HeroHandler:GetHeroTags(hid)` (Tag `9` = Gathering, kèm fallback `GetHeroConfig` và danh sách 14 ID tướng Thu thập chuẩn).
   - `AutoFarmTick` xuất phát đủ các slot đạo quân mở khóa đang rảnh (`WorldMapHandler:GetTroopLimit()`), mỗi đạo **đúng 1 tướng Thu thập chính** (không tướng phụ, không dùng tướng chiến đấu thay thế).
   - `SelectBestAutoFarmPoint` & `AutoFarmTick` / `HandleAutoFarmSearchResult` quét đủ các cấp `1 .. maxLv` trong bán kính `0 .. MaxDistKm` và ưu tiên **bãi gần thành phố nhất trước (`distSq` tăng dần)**.

4. **Chế độ Mở Box Thuần Túy từ Menu Chuột Phải (`Mở N Box` / `Mở và Login N Box`)**:
   - Theo dõi phiên `$script:PureManualBoxes` (`Set-BoxPureManualMode`, `Test-IsBoxPureManualMode`, `Disable-BoxAllPureManualAutomationFlags`, v.v.).
   - Khi mở Box bằng chuột phải `Mở N Box` hoặc `Mở và Login N Box`, toàn bộ cờ `.on` (gồm `autotut.on`, `autorotate.on`, `autoserver.cfg`, `autociv.cfg` và tất cả bot gameplay) được gỡ/tắt và Orchestrator bỏ qua Box đó suốt phiên để người dùng tự do điều chỉnh. Riêng `Mở và Login N Box` vẫn thực hiện proxy + đăng nhập nếu cần rồi giữ nguyên chế độ thuần túy.

5. **Xóa Bỏ Toàn Bộ Tính Năng Hỗ Trợ / Chờ Captcha**:
   - Xóa `Expand-BoxWindowForManualCaptcha`, `Restore-BoxWindowAfterCaptcha` và biến `$script:CaptchaExpandedByBox` khỏi `04_SandboxManager.ps1`, `03_CityEconomyBot.ps1`, `05_SystemOptimizer.ps1`.
   - Xóa `$anyManualAuthInBatch` (đóng băng đồng hồ lô), xóa chặn `$shouldClose = $false` và bỏ timeout chờ 900s (`$sdkWaitCap`) trong `06_Orchestrator.ps1`.
   - Khi gặp Captcha (`HasCaptcha`), Box được đánh dấu ngay `FAILED` (`CAPTCHA`) để bỏ qua và không làm kẹt các Box khác trong lô.

---

## 2. Các File Chính Đã Chỉnh Sửa

- `build\lua_patches\p01_net_and_world.py` — Sửa `AutoFarmTick`, `HandleAutoFarmSearchResult`, `OnAutoFarmDispatchAck`, `SelectBestAutoFarmPoint`, `RssSearchHandler:IsGatheringHero`.
- `src\UI\01_UiComponents.ps1` — Nâng chuẩn `RoKCheckRow` (`Height >= 28` -> `18x18` checkbox, `22x22` icon).
- `src\UI\03_FeatureDialogs.ps1` — Thiết kế lại `Show-FarmConfigDialog` và `Show-AutoUseConfigDialog`.
- `src\UI\04_StrategyDialogs.ps1` — Thiết kế lại `Show-MarketConfigDialog`, `Sync-MktDialogUiState`, `Invoke-MarketDialogSave`.
- `src\Bots\07_AutoMarketBot.ps1` — Dọn mã chết, thêm guard null `$sv` và chuẩn hóa UTF-8 không BOM.
- `src\Bots\03_CityEconomyBot.ps1` — Bỏ mở rộng khung & tạm dừng chờ Captcha trong `Invoke-AutoLoginAndTapToStart`.
- `src\Engine\02_BoxFlagSync.ps1` — Helper tắt toàn bộ cờ `.on` cho chế độ mở thuần túy.
- `src\Engine\04_SandboxManager.ps1` — Xóa `Expand-BoxWindowForManualCaptcha` / `Restore-BoxWindowAfterCaptcha`, bỏ chờ `MANUAL_AUTH` khi gặp Captcha, hỗ trợ chế độ thuần túy.
- `src\Engine\05_SystemOptimizer.ps1` — Bỏ nhánh skip `$script:CaptchaExpandedByBox`.
- `src\UI\06_Orchestrator.ps1` — Tích hợp `$script:PureManualBoxes`, bỏ `$anyManualAuthInBatch` / `$sdkWaitCap` / giữ Box kẹt Captcha.
- `tests\MergedFeatures.Tests.ps1`, `tests\BulkAccountAndLogin.Tests.ps1`, `tests\BoxContextMenu.Tests.ps1` — Cập nhật & bổ sung test cho UI mới, Auto Farm đa đạo, Pure Manual mode và No-Captcha-Wait.
- `config\installed_build.json` — Đồng bộ thông tin bản build mới nhất.

---

## 3. Trạng thái Build, Test & Phát hành Hiện tại

- **Bản Build hiện tại**: `Version 0.0.1` | `BuildId: 20261213-230258` (`2026-12-13 23:02:58`)
- **Kiểm tra Build (`powershell -ExecutionPolicy Bypass -File .\build\Build-App.ps1`)**:
  - **PASS** (Exit code `0`): 28 file `.ps1` đạt **0 lỗi AST**, **100% 7-bit ASCII**, **0 UTF-8 BOM**.
  - `python .\build\patch_ls.py`: 20 module `.ls` đạt `EngineDll.luaL_loadbuffer OK`, đóng gói `tools\patch_bundle\ls_patch_bundle.zip`.
  - Xuất `Zigp-0.0.1.exe`, `dist\Zigp-0.0.1.exe` (`9.14 MB`), `dist\update\zigp_update.zip` (`7754.5 KB`).
- **Kiểm tra Pester**:
  - `tests\BoxContextMenu.Tests.ps1` & `tests\MergedFeatures.Tests.ps1`: **PASS 100%** ở lần chạy build `20261213-230258`.
  - `tests\BulkAccountAndLogin.Tests.ps1`: **66/66 Passed, 0 Failed** (chạy sau chỉnh sửa test cuối cùng).
- **Triển khai & OTA**:
  - Đã chép `dist\Zigp-0.0.1.exe` sang `C:\Users\Admin\Downloads\test\Zigp-0.0.1.exe`.
  - Đã đồng bộ `config\installed_build.json` (`BuildId: 20261213-230258`, `Sha256: C45A9AF7D19104EDC0D7DD60C61E654F0AE33DDCE1CBC13108836AEBE452687E`).
  - Đã đẩy OTA lên GitHub (`zig0o0/zigp-updates`) thành công (`Ok=True`).

---

## 4. Việc Cần Làm Tiếp Theo

1. **Kiểm thử thực tế trên tài khoản / Box đang chạy**:
   - Mở thử lô tài khoản gặp Captcha để xác nhận tool **bỏ qua ngay (`FAILED / CAPTCHA`)** và không còn kẹt cả lô hay phóng to cửa sổ.
   - Mở thử 1–2 Box có 3–5 đạo quân & nhiều tướng Thu thập để xác nhận **Auto Đi Farm** xuất quân đủ slot (1 tướng Thu thập/đạo) và ưu tiên bãi gần nhà trước.
   - Kiểm tra nhanh các hộp thoại **Auto Đi Farm**, **Auto Chợ**, **Auto Sử Dụng & Nhận Quà** và thao tác chuột phải **Mở N Box / Mở và Login N Box** (đảm bảo không chạy auto ngầm).
2. **Nếu có chỉnh sửa tiếp theo**:
   - Tuân thủ quy chuẩn 7-bit ASCII (`U "\uXXXX"`), chạy `.\build\Build-App.ps1` + Pester tests trước khi đóng gói và phát hành OTA.
