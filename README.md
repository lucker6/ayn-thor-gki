# ayn-thor-gki

KMI-safe GKI 2.0 kernel (`android13-5.15`, KMI generation 8) for the **AYN Thor**
(Snapdragon 8 Gen 2 / SM8550 `kalama`) running **stock Android 13**, tuned for gaming,
emulation (Winlator, DroidDeck, console emulators) and game streaming.

> Status: v1.0.0 – in daily use on the author's Thor (stock Android 13, slot a).

## What is in it
- ACK `android13-5.15` (5.15.223), built with AOSP Clang 24.0.1 (r639965), ThinLTO
- AYN compatibility: `struct mmc_host` field, wakeup.c CRCs, no of/address "default-flags" bus
  (needed for PCIe/Wi-Fi) – all stock vendor modules load unchanged
- KernelSU-Next v3.4.2 built in (manager: `KernelSU_Next_v3.4.2_33355-release.apk`)
- NTSync (`/dev/ntsync`) for Wine/Proton (remove `WINEESYNC` from the Winlator container env)
- MGLRU enabled by default
- Baseband-guard LSM (blocks writes to firmware/modem partitions from root shells)
- `thor-tuner` KernelSU module: `vm.max_map_count=1048576`, optional zram algorithm
  (`/data/adb/thor-tuner.conf`); everything else was measured and gave no gain (FINDINGS.md)

## Install (unlocked bootloader, stock Android 13 only)
1. Back up your own stock `boot` of the active slot first (keep it on your PC).
2. Check the download: `sha256sum -c SHA256SUMS`.
3. Test without writing anything: `adb reboot bootloader`, then `fastboot boot boot.img`.
4. If everything works: `fastboot getvar current-slot`, then `fastboot flash boot_<slot> boot.img`.
5. Install the KernelSU-Next manager, then `thor-tuner-*.zip` as a module.

Back to stock: `fastboot flash boot_<slot> <your-stock-boot.img>`. Only `boot` is changed;
`init_boot`, `vendor_boot`, `dtbo` and `vbmeta` stay stock.

## Approach
- Every assumption is measured on the device first (`device/baseline/`).
- Stock vendor modules must load unchanged: CI gates check the build against the CRCs
  imported by all 600 stock `.ko` files (`scripts/check_module_crcs.py`).
- Builds run only in GitHub Actions; every kernel is tested with `fastboot boot` (RAM only)
  before anything is flashed.

## Key finding
The AYN stock kernel is **not** a plain Google GKI: it extends `struct mmc_host` and has
different CRCs for the wakeup-source API. A stock Google GKI image therefore cannot load the
SD-card, Wi-Fi, USB and charger modules. See `device/baseline/FINDINGS.md`.

## Layout
- `device/baseline/` – stock kernel config, module lists, module CRC reference, findings
- `scripts/` – build, gate and benchmark tools
- `configs/` – config fragments and the config-gate allowlist
- `patches/` – vendored upstream patches with SHA256SUMS
- `companion/thor-tuner/` – KernelSU tuner module
- `.github/workflows/` – kernel build (`build.yml`), weekly upstream check (`update-check.yml`)

## Disclaimer
Flashing custom kernels can brick your device. Use at your own risk; keep backups.
