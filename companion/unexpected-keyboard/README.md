# Unexpected Keyboard: compact QWERTZ setup for the AYN Thor

Recommended on-screen keyboard for the Thor:
[Unexpected Keyboard](https://github.com/Julow/Unexpected-Keyboard) 2.2.1 from F-Droid
(`juloo.keyboard2`, APK `juloo.keyboard2_58_0fd96da.apk`, sha256
`14296902591e5e3c8f9040b3fc8a309d0071cd0fa4085c159f1187a48722881d`).

## Why

Measured on the Thor (2026-12-06/07, lower screen, right after typing; PSS / USS):

| Keyboard | RAM | Lower screen |
|---|---|---|
| Gboard | 108-222 MB PSS, 209 MB USS fresh | works |
| FlorisBoard 0.5.2 | 102 MB | works |
| Fossify Keyboard 1.9.1 | 93 MB | works |
| HeliBoard 4.2 | 46-54 MB | z-row and space bar do not react |
| Simple Keyboard 6.8 | 39 MB | same problem as HeliBoard |
| **Unexpected Keyboard 2.2.1** | **13-20 MB PSS, 15 MB USS** | works |

HeliBoard and Simple Keyboard derive from the AOSP keyboard. On the 1240x1080 lower screen
their touchable region ends at y = 644, so the lower key rows fall through to the app
behind. Unexpected Keyboard keeps Android's default touchable region.

The keyboard counts as a "perceptible" process, so Android keeps it while a game runs:
replacing Gboard frees about 95-200 MB that lmkd would otherwise not reclaim.

## The configuration

- `qwertz_compact.xml`: German QWERTZ layout with ü, ö, ä, no swipe symbols except ß (on s),
  and a normal bottom row: `?123` (swipe: emoji, settings), comma, space (swipe: cursor),
  period (swipe: `?` `!`), enter.
- `juloo.keyboard2_preferences.xml`: the complete app settings with this layout embedded,
  plus number row without symbols, no split layout, landscape height 38 %, landscape side
  margin 3 dp, and the default extra keys (Esc, Tab, clipboard, voice, compose, IME switch)
  removed.

## Install

1. Install Unexpected Keyboard from F-Droid, open it once, enable it as input method.
2. Either apply the settings by hand (no root):
   - Settings -> Layout -> Layout 1 -> Custom layout -> paste `qwertz_compact.xml`
   - Show number row: Number row without symbols
   - Split layout: Never
   - Keyboard height -> In landscape mode: 38 %
   - Horizontal margin -> In landscape mode: 3
   - Add keys to the keyboard: untick everything
3. Or copy the settings file with root over adb: `./apply.sh [adb-serial]`.
   It saves the previous file to `/data/local/tmp/juloo.keyboard2_preferences.xml.bak`
   and makes Unexpected Keyboard the input method.

Afterwards Gboard can be disabled (`pm disable-user --user 0 com.google.android.inputmethod.latin`,
undo with `pm enable`).
