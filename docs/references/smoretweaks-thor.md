# Reference: S-moreo/SmoreTweaks-Thor

Notes for later use, written 2026-12-09 from
[S-moreo/SmoreTweaks-Thor @ 0865da6](https://github.com/S-moreo/SmoreTweaks-Thor/tree/0865da6a88e6c3933cc7d70b44987296068906cb)
(last commit 2026-03-29). The repository has **no licence**, so no code is copied here: these
are descriptions of the techniques with file pointers. Paths below are relative to
`app/src/main/java/net/smoreo/thortweaks/` unless they start with `module/` or `app/`.

## What is not useful (checked)

- `module/system/vendor/lib/modules/{gpucc-kalama,msm_lmh_dcvs,gpio5_pwm}.ko` and
  `module/system/vendor/firmware/gmu_gen70200.bin` are **byte-identical** to the stock files
  (sha256 compared with `device/stock_modules/vendor_boot/` and the device's firmware).
- `module/system/bin/pservice` differs from stock (`8a0b75b4...`) in 45 bytes, all inside the
  shell commands AYN runs per performance mode: the `scaling_max_freq` writes are commented out
  (`echo` -> `#cho`), `scaling_min_freq` floors are lowered to the lowest clocks and the GPU
  `min_pwrlevel` is set to 7. Same goal as thor-tuner's efficiency profile; the DDR floor
  (`bus_dcvs/DDR/hw_min_freq`, `memlat:ddr:gold/min_freq` = 4224000) is left as it is.
- GPU overclock to 692 MHz (`service/AutoRootSetup.kt`, `patchGpuFreq`): replaces every
  big-endian 680000000 in a raw vendor_boot dump and writes it back with dd. No DTB parsing, no
  check of what else matches; GPU tuning stays with KonaBess.
- One-click APatch rooting (`AutoRootSetup.kt`): downloads the *latest* KernelPatch/APatch
  release (moving target) and flashes boot through PServer. Not for us (KernelSU-Next is built in).

## Techniques worth keeping

### AYN PServer client (`util/PServerBinder.kt`)
- Gets the binder with reflection: `android.os.ServiceManager.getService("PServerBinder")`.
- Transaction code 0, data = `Parcel.writeStringArray({command, "1"})`; with "1" the reply
  holds the command's output as `createByteArray()`. No exit code; the app checks output.
- The comments in `AutoRootSetup.kt` note that long output is truncated, so they redirect
  output to a file and read it back with `cat`.
- Used by our Thor Tiles app since v0.2.2 (own implementation, `PServer.java` in
  lucker6/thor-speaker-eq), which appends `echo rc=$?` to get the exit code.

### Hotkeys from raw input (`service/InputEventReader.kt`, `service/HotkeyDetector.kt`)
- Runs `getevent -l` as root and parses lines; only two devices are accepted
  (`util/DeviceConfig.kt`): `/dev/input/event9` (AYN "Odin" controller) and `/dev/input/event0`
  (gpio-keys: volume up, F24). Event numbers can change with firmware: look them up by name.
- D-pad hat (ABS_HAT0X/Y) and sticks (threshold ~50 % of 32767) become virtual keys, so combos
  like "Select + D-pad up" or long presses can be bound.
- `service/ActionExecutor.kt` maps bindings to shell actions (`input keyevent`,
  `cmd statusbar expand-settings`, brightness via `settings put system screen_brightness`,
  `am stack remove`). After a combo it injects key-up events with sendevent so Android does not
  see stuck buttons.
- Idea for us: a hotkey to switch the efficiency profile or the fan curve without opening the
  quick settings.

### Task drawer (`ui/TaskDrawerActivity.kt`)
- Reads `dumpsys activity recents` (root) and draws its own recents list; closes tasks with
  `am stack remove <taskId>`. Sized for the Thor's second screen via `DENSITY_DEVICE_STABLE`.

### Entry in Android's Settings (`app/src/main/AndroidManifest.xml`)
- An activity with action `com.android.settings.action.EXTRA_SETTINGS` and meta-data
  `com.android.settings.category` = `com.android.settings.category.ia.homepage` (plus title and
  icon meta-data) shows up on the Settings home page. This only works for a privileged
  (priv-app) or system app; SmoreTweaks installs itself to `system/priv-app/ThorHotkeys` with a
  `privapp-permissions-thor-hotkeys.xml` through its KernelSU module.

### System info overlay (`service/SystemInfoOverlay.kt`)
- `TYPE_APPLICATION_OVERLAY` window on a chosen display, refreshed periodically from
  `/sys/class/kgsl/kgsl-3d0/gpuclk`, `gpu_busy_percentage`, `/proc/stat` (CPU load) and
  `/sys/devices/virtual/thermal/<zone>/temp`. Needs SYSTEM_ALERT_WINDOW.

### Display density persistence (`module/service.sh`)
- Stores the chosen smallest width in `/data/local/tmp/smore_display_density` and re-applies it
  at boot with `wm density`.

### Boot start without relying on the root manager (`service/BootReceiver.kt`, `module/service.sh`)
- BOOT_COMPLETED receiver starts the foreground service; the module's `service.sh` starts it
  again as a safety net (`am start-foreground-service`).
