#!/system/bin/sh
# Efficiency profile: caps CPU cluster and GPU maximum clocks at the measured performance-per-watt
# knee (FINDINGS.md). AYN's pservice rewrites the limits when the performance mode changes, so
# "run" re-applies them (only ever lowers a limit, a lower AYN mode stays) every EFFICIENCY_CHECK_S seconds (shell builtins only).
# Usage: efficiency.sh run|status|on|off|toggle
#   on/off = stored as EFFICIENCY_ACTIVE in the config (survives reboots; for a quick settings tile)
CONF=/data/adb/thor-tuner.conf
CPUF=/sys/devices/system/cpu/cpufreq
G=/sys/class/kgsl/kgsl-3d0
RUN=/dev/thor-tuner
ONFLAG=$RUN/efficiency_on

EFFICIENCY_CPU_MAX=""; EFFICIENCY_GPU_MAX_MHZ=""; EFFICIENCY_ACTIVE=0; EFFICIENCY_CHECK_S=5
[ -f "$CONF" ] && . "$CONF"

set_active() {
  if grep -q '^EFFICIENCY_ACTIVE=' "$CONF"; then
    sed -i "s/^EFFICIENCY_ACTIVE=.*/EFFICIENCY_ACTIVE=$1/" "$CONF"
  else
    [ -n "$(tail -c 1 "$CONF")" ] && echo >> "$CONF"
    echo "EFFICIENCY_ACTIVE=$1" >> "$CONF"
  fi
  mkdir -p "$RUN"
  if [ "$1" = 1 ]; then : > "$ONFLAG"; else rm -f "$ONFLAG"; fi
  EFFICIENCY_ACTIVE=$1
}
configured() { [ -n "$EFFICIENCY_CPU_MAX" ] || [ -n "$EFFICIENCY_GPU_MAX_MHZ" ]; }
status() {
  configured || { echo unconfigured; exit 3; }
  if [ "$EFFICIENCY_ACTIVE" = 1 ]; then echo on; else echo off; fi
}
# undo our caps: restore the limits AYN's performance mode had set before we overwrote them
release() {
  for pf in $EFFICIENCY_CPU_MAX; do
    p=${pf%%:*}
    [ -f "$RUN/orig_cpu$p" ] && read -r v < "$RUN/orig_cpu$p" && echo "$v" > "$CPUF/policy$p/scaling_max_freq"
  done
  [ -f "$RUN/orig_gpu" ] && read -r v < "$RUN/orig_gpu" && echo "$v" > "$G/max_clock_mhz"
  rm -f "$RUN"/orig_*
}

case "$1" in
  status) status ;;
  on) configured || { echo unconfigured; exit 3; }; set_active 1; status ;;
  off) set_active 0; release; status ;;
  toggle) if [ "$(status)" = on ]; then set_active 0; release; else set_active 1; fi; status ;;
  run) ;;
  *) echo "usage: $0 run|status|on|off|toggle" >&2; exit 2 ;;
esac
[ "$1" = run ] || exit 0
configured || exit 3
mkdir -p "$RUN"
if [ "$EFFICIENCY_ACTIVE" = 1 ]; then : > "$ONFLAG"; else rm -f "$ONFLAG"; fi

while :; do
  if [ -f "$ONFLAG" ]; then
    for pf in $EFFICIENCY_CPU_MAX; do
      f=$CPUF/policy${pf%%:*}/scaling_max_freq; want=${pf##*:}
      read -r cur < "$f"
      [ "$cur" -le "$want" ] || { echo "$cur" > "$RUN/orig_cpu${pf%%:*}"; echo "$want" > "$f"; }
    done
    if [ -n "$EFFICIENCY_GPU_MAX_MHZ" ]; then
      read -r cur < "$G/max_clock_mhz"
      [ "$cur" -le "$EFFICIENCY_GPU_MAX_MHZ" ] || { echo "$cur" > "$RUN/orig_gpu"; echo "$EFFICIENCY_GPU_MAX_MHZ" > "$G/max_clock_mhz"; }
    fi
  fi
  sleep "$EFFICIENCY_CHECK_S"
done
