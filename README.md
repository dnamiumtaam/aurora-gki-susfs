# Xiaomi 14 Ultra (`aurora`) — GKI `android14-6.1` + KernelSU + SUSFS

Bộ workflow GitHub Actions và script build cho máy đã đo thực tế:
- **Model**: Xiaomi `24031PN0DC` (`aurora`), SoC `pineapple` (SM8650)
- **Kernel đang chạy**: `6.1.157-android14-11-g2b8d37d00a12-mi` (`aarch64`, GKI `android14-6.1`)
- **Android**: `16`

## Cấu trúc project
- `.github/workflows/build-gki-susfs.yml` — Workflow build kernel GKI qua **Kleaf/Bazel** (`common-android14-6.1-2025-12`).
- `scripts/apply_ksu_susfs.sh` — Tích hợp `KernelSU-Next` / `KernelSU` / `SukiSU-Ultra` + `simonpunk/susfs4ksu` (`gki-android14-6.1`) và ghi config vào `gki_defconfig`.
- `scripts/package_ak3.sh` — Đóng gói `Image` thành `AnyKernel3-*.zip` cho máy A/B (`is_slot_device=1`, `BLOCK=auto`).

## Cách chạy build trên GitHub Actions
1. Tạo 1 repository mới trên GitHub (public hoặc private).
2. Push toàn bộ thư mục này lên nhánh `main`:
   ```bash
   git init
   git add .
   git commit -m "Add GKI android14-6.1 KSU+SUSFS build workflow"
   git branch -M main
   git remote add origin https://github.com/<user>/<repo>.git
   git push -u origin main
   ```
3. Mở tab **Actions** → chọn **Build GKI android14-6.1 (KSU + SUSFS)** → bấm **Run workflow**.
   - `kernel_branch`: giữ mặc định `common-android14-6.1-2025-12` (sublevel `6.1.157`).
   - `ksu_variant`: `kernelsu-next` (khuyến nghị), `kernelsu`, hoặc `sukisu-ultra`.
   - `susfs_branch`: `gki-android14-6.1`.
4. Chờ build xong (~20–45 phút tùy cache/runner), tải artifact gồm:
   - `AnyKernel3-*.zip` + `.sha256`
   - `Image` + `Image.sha256`
   - `kernel_banner.txt` và `applied_patches.log`

## Backup & flash an toàn
> **Bắt buộc backup trước khi flash.** Máy phải đã **unlock bootloader**.

1. Trích `boot.img` gốc từ đúng bản ROM HyperOS đang cài (trên Android 16 / SM8650, GKI `Image` nằm ở phân vùng `boot`, không phải `init_boot`).
2. Kiểm tra `kernel_banner.txt` khớp nhánh `6.1.157-android14-*`.
3. Flash `AnyKernel3-*.zip` qua Kernel Flasher / Horizon Kernel Flasher / TWRP — hoặc đóng gói `Image` vào `boot.img` bằng `magiskboot` rồi flash bằng:
   ```bash
   fastboot flash boot patched_boot.img
   fastboot reboot
   ```
4. Nếu bootloop hoặc lỗi Wi-Fi/cảm biến (do khác KMI `-mi` của Xiaomi), vào fastboot khôi phục ngay:
   ```bash
   fastboot flash boot stock_boot.img
   fastboot reboot
   ```

## Cài đặt sau khi boot thành công
1. Cài app **KernelSU-Next** (hoặc app tương ứng với `ksu_variant` đã chọn).
2. Cài module user-space `sidex15/susfs4ksu-module` trong app KernelSU để bật/cấu hình ẩn mount, spoof `uname` (ví dụ spoof đúng `6.1.157-android14-11-g2b8d37d00a12-mi`), path ẩn, v.v.

## Lưu ý về `-mi` và bản prebuilt
- Kernel stock có hậu tố `-mi` (bản Xiaomi custom từ nhánh `android14-6.1`). Nếu bản GKI chuẩn từ AOSP thiếu symbol riêng của vendor `.ko` trên ROM HyperOS Android 16, bạn cần ghép với source Xiaomi (`MiCode/Xiaomi_Kernel_OpenSource`, nhánh `aurora-u-oss` — hiện chỉ mới kiểm tra sự tồn tại tên nhánh qua tìm kiếm, chưa xác nhận đã cập nhật tới `6.1.157`).
- **Tùy chọn nhanh nếu không muốn tự build**: tham khảo release có sẵn cho `android14-6.1` (`6.1.157-android14-2025-12`) trên `WildKernels/GKI_KernelSU_SUSFS` — kiểm tra SHA256 và backup `boot.img` trước khi thử.
