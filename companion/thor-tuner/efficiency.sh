#!/system/bin/sh
# Efficiency profiles: cap CPU cluster and GPU maximum clocks at measured performance-per-watt points
# (FINDINGS.md). AYN's pservice rewrites the limits when the performance mode changes, so "run"
# re-applies them every EFFICIENCY_CHECK_S seconds (only ever lowers a limit, a lower AYN mode stays;
# shell builtins only).
#   profile 1 "eco" = EFFICIENCY_CPU_MAX / EFFICIENCY_GPU_MAX_MHZ (knee: ~80-90 % performance)
#   profile 2 "max" = EFFICIENCY_MAX_CPU_MAX / EFFICIENCY_MAX_GPU_MAX_MHZ (best performance per watt)
# Usage: efficiency.sh run|status|off|on|max|toggle
#   on = profile 1, max = profile 2, toggle = off -> 1 -> 2 -> off (quick settings tile); the choice
#   is stored as EFFICIENCY_ACTIVE (0/1/2) in the config and survives reboots.
# Prints "off", "on eco" or "on max", or "unconfigured" (exit 3).
CONF=/data/adb/thor-tuner.conf
CPUF=/sys/devices/system/cpu/cpufreq
G=/sys/class/kgsl/kgsl-3d0
RUN=/dev/thor-tuner
FLAG=$RUN/efficiency_profile

EFFICIENCY_CPU_MAX=""; EFFICIENCY_GPU_MAX_MHZ=""; EFFICIENCY_MAX_CPU_MAX=""; EFFICIENCY_MAX_GPU_MAX_MHZ=""
EFFICIENCY_ACTIVE=0; EFFICIENCY_CHECK_S=5
[ -f "$CONF" ] && . "$CONF"

configured() {  # profile
  if [ "$1" = 2 ]; then [ -n "$EFFICIENCY_MAX_CPU_MAX$EFFICIENCY_MAX_GPU_MAX_MHZ" ]
  else [ -n "$EFFICIENCY_CPU_MAX$EFFICIENCY_GPU_MAX_MHZ" ]; fi
}
name() { if [ "$1" = 2 ]; then echo max; else echo eco; fi; }
status() {
  configured 1 || configured 2 || { echo unconfigured; exit 3; }
  case "$EFFICIENCY_ACTIVE" in 1|2) echo "on $(name "$EFFICIENCY_ACTIVE")" ;; *) echo off ;; esac
}
# restore the limits AYN's performance mode had set before we lowered them
release() {
  for f in "$RUN"/orig_cpu*; do
    [ -f "$f" ] || continue
    read -r v < "$f"; echo "$v" > "$CPUF/policy${f##*orig_cpu}/scaling_max_freq"
  done
  [ -f "$RUN/orig_gpu" ] && read -r v < "$RUN/orig_gpu" && echo "$v" > "$G/max_clock_mhz"
  rm -f "$RUN"/orig_*
}
# switch profile: stop applying, restore AYN's limits, then apply the new profile
set_active() {
  mkdir -p "$RUN"
  rm -f "$FLAG"; release
  if grep -q '^EFFICIENCY_ACTIVE=' "$CONF"; then
    sed -i "s/^EFFICIENCY_ACTIVE=.*/EFFICIENCY_ACTIVE=$1/" "$CONF"
  else
    [ -n "$(tail -c 1 "$CONF")" ] && echo >> "$CONF"
    echo "EFFICIENCY_ACTIVE=$1" >> "$CONF"
  fi
  EFFICIENCY_ACTIVE=$1
  [ "$1" = 0 ] || echo "$1" > "$FLAG"
}
# apply profile $1 once: lower each limit that is above the cap, remember the first value replaced
apply() {
  if [ "$1" = 2 ]; then cpu=$EFFICIENCY_MAX_CPU_MAX; gpu=$EFFICIENCY_MAX_GPU_MAX_MHZ
  else cpu=$EFFICIENCY_CPU_MAX; gpu=$EFFICIENCY_GPU_MAX_MHZ; fi
  for pf in $cpu; do
    p=${pf%%:*}; f=$CPUF/policy$p/scaling_max_freq; want=${pf##*:}
    read -r cur < "$f"
    if [ "$cur" -gt "$want" ]; then
      [ -f "$RUN/orig_cpu$p" ] || echo "$cur" > "$RUN/orig_cpu$p"
      echo "$want" > "$f"
    fi
  done
  if [ -n "$gpu" ]; then
    read -r cur < "$G/max_clock_mhz"
    if [ "$cur" -gt "$gpu" ]; then
      [ -f "$RUN/orig_gpu" ] || echo "$cur" > "$RUN/orig_gpu"
      echo "$gpu" > "$G/max_clock_mhz"
    fi
  fi
}

case "$1" in
  status) status; exit 0 ;;
  off) set_active 0 ;;
  on|max)
    p=1; [ "$1" = max ] && p=2
    configured $p || { echo unconfigured; exit 3; }
    set_active $p ;;
  toggle)
    case "$EFFICIENCY_ACTIVE" in
      1) if configured 2; then set_active 2; else set_active 0; fi ;;
      2) set_active 0 ;;
      *) if configured 1; then set_active 1; elif configured 2; then set_active 2; else echo unconfigured; exit 3; fi ;;
    esac ;;
  run) ;;
  *) echo "usage: $0 run|status|off|on|max|toggle" >&2; exit 2 ;;
esac
if [ "$1" != run ]; then
  # apply at once instead of waiting for the next check of the running loop
  [ -f "$FLAG" ] && { read -r p < "$FLAG"; apply "$p"; }
  status; exit 0
fi

configured 1 || configured 2 || exit 3
mkdir -p "$RUN"
case "$EFFICIENCY_ACTIVE" in 1|2) echo "$EFFICIENCY_ACTIVE" > "$FLAG" ;; *) rm -f "$FLAG" ;; esac
while :; do
  if [ -f "$FLAG" ]; then
    read -r p < "$FLAG"
    apply "$p"
  else
    # switched off while this loop was applying: undo
    for f in "$RUN"/orig_*; do [ -f "$f" ] && { release; break; }; done
  fi
  sleep "$EFFICIENCY_CHECK_S"
done
