#!/usr/bin/env bash
# Phase 6 benchmark, identical on stock and custom kernel (no root needed).
# Usage: bench_thor.sh <adb-serial> <label> [rounds] [hog-GB]
# hog-GB: incompressible memory held by dd (oom_score_adj -1000 via adb) during each round, like a
# big game in the background; default 2 (3 evicts every app, no difference visible).
# Measures: boot time, memory pressure (apps kept in RAM after launching a set of heavy apps),
# lmkd kills, swap/refault counters, app cold-start times. Raw log -> device/bench/<label>.txt
set -euo pipefail
SERIAL="${1:?adb serial}"; LABEL="${2:?label}"; ROUNDS="${3:-2}"; HOG="${4:-2}"
OUTDIR="$(dirname "$0")/../device/bench"; mkdir -p "$OUTDIR"
OUT="$OUTDIR/$LABEL.txt"
APPS="org.mozilla.firefox com.retroarch.aarch64 org.ppsspp.ppsspp com.github.stenzek.duckstation
com.armsx2 dev.eden.eden_emulator.nightly com.TeamCherry.HollowKnight eu.pokemmo.client
com.lonelycatgames.Xplore bin.mt.plus com.aurora.store dev.imranr.obtainium pup.app.mimir
com.winlator.vanilla"

DEV=$(cat <<'DEVSCRIPT'
APPS="$1"; ROUNDS="$2"; HOG="$3"
# each hog: subshell running "dd | sleep"; dd blocks writing to the pipe and keeps its 1000M buffer.
# Stop by parent PID only (pkill -f would match this script text itself).
HOGPIDS=""
hog_start() { i=0; while [ $i -lt "$HOG" ]; do (dd if=/dev/urandom bs=1000M count=1 2>/dev/null | sleep 3600) & HOGPIDS="$HOGPIDS $!"; i=$((i+1)); done; sleep 15; }
hog_stop() { for h in $HOGPIDS; do pkill -P "$h"; done; HOGPIDS=""; wait; }
input keyevent WAKEUP; wm dismiss-keyguard  # launches without a lit display report no TotalTime
counters() {
  awk '/^(pswpin|pswpout|pgmajfault|workingset_refault_anon|workingset_refault_file) /{printf "%s=%s ", $1, $2}' /proc/vmstat
  awk '{printf "zram_orig_mb=%d zram_compr_mb=%d\n", $1/1048576, $2/1048576}' /sys/block/zram0/mm_stat
}
comp() { cmd package resolve-activity --brief "$1" | tail -1; }
launch() { input keyevent WAKEUP; am start -W -n "$(comp "$1")" 2>/dev/null | awk -v p="$1" '/LaunchState/{s=$2} /TotalTime/{t=$2} END{printf "%s %s %s\n", p, s, t}'; }
echo "kernel $(uname -r)"
echo "boot_enable_screen_ms $(logcat -b events -d | sed -n 's/.*boot_progress_enable_screen: //p' | head -1)"
echo "uptime_s $(cut -d' ' -f1 /proc/uptime)"
grep -E '^(MemTotal|MemAvailable|SwapTotal)' /proc/meminfo | tr -s ' ' | tr '\n' ' '; echo
echo "swaps: $(tail -n +2 /proc/swaps | awk '{printf "%s(%s,prio %s) ", $1, $3, $5}')"
echo "hog_gb $HOG"
echo "max_map_count $(cat /proc/sys/vm/max_map_count) zram_alg $(cat /sys/block/zram0/comp_algorithm)"
r=1
while [ $r -le "$ROUNDS" ]; do
  for p in $APPS; do am force-stop "$p"; done
  input keyevent WAKEUP; wm dismiss-keyguard; input keyevent HOME; sleep 10
  logcat -c
  echo "== round $r start: $(counters)"
  hog_start; echo "== round $r hog ${HOG}G held, memavail_mb=$(($(awk '/MemAvailable/{print $2}' /proc/meminfo)/1024))"
  for p in $APPS; do echo "cold $(launch "$p")"; sleep 8; input keyevent HOME; sleep 2; done
  echo "== round $r after load: $(counters) memavail_mb=$(($(awk '/MemAvailable/{print $2}' /proc/meminfo)/1024))"
  for p in $APPS; do echo "relaunch $(launch "$p")"; sleep 3; input keyevent HOME; sleep 1; done
  echo "== round $r end: $(counters)"
  hog_stop
  echo "== round $r lmkd_kills $(logcat -d | grep -c 'lowmemorykiller: Kill') am_kills $(logcat -b events -d | grep -c 'am_kill')"
  r=$((r+1))
done
for p in $APPS; do am force-stop "$p"; done; input keyevent HOME
DEVSCRIPT
)
trap 'adb -s "$SERIAL" shell "settings put global stay_on_while_plugged_in 0"' EXIT
adb -s "$SERIAL" shell "settings put global stay_on_while_plugged_in 7"
adb -s "$SERIAL" shell "sh -c '$(printf '%s' "$DEV" | sed "s/'/'\\\\''/g")' bench \"$(echo $APPS)\" $ROUNDS $HOG" | tr -d '\r' | tee "$OUT"
adb -s "$SERIAL" shell "settings put global stay_on_while_plugged_in 0"
echo "--- summary $LABEL"
awk '/^relaunch/{n++; if($3=="HOT"||$3=="WARM") k++} /^cold/{c+=$4; cn++} /lmkd_kills/{l+=$5; a+=$7}
     END{printf "kept_in_ram %d/%d  lmkd_kills %d  am_kills %d  avg_cold_start_ms %.0f\n", k, n, l, a, c/cn}' "$OUT"
