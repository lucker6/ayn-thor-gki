# ayn-thor-gki

KMI-safe GKI 2.0 kernel (`android13-5.15`, KMI generation 8) for the **AYN Thor**
(Snapdragon 8 Gen 2 / SM8550 `kalama`) running **stock Android 13**, tuned for gaming,
emulation (Winlator, DroidDeck, console emulators) and game streaming.

> Status: early development – nothing to flash yet.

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
- `scripts/` – verification tools

## Disclaimer
Flashing custom kernels can brick your device. Use at your own risk; keep backups.
