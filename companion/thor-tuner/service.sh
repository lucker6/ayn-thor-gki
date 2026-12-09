#!/system/bin/sh
# AYN Thor Tuner: applies only settings that were measured or documented to help (FINDINGS.md).
MODDIR=${0%/*}
CONF=/data/adb/thor-tuner.conf
# KernelSU runs this with busybox ash (standalone); its swapon has no -p, so use toybox explicitly.
TB=/system/bin/toybox
LOG=/data/adb/thor-tuner.log
OLD_DEFAULT_MAX_MAP_COUNT=1048576

# started in this boot (by KernelSU, or by the Thor Tiles app through AYN's PServer without it)
[ "$(getprop sys.thortuner.started)" = 1 ] && exit 0
setprop sys.thortuner.started 1

log() { echo "[$(date '+%F %T')] $*" >> "$LOG"; }
cur_alg() { sed -n 's/.*\[\(.*\)\].*/\1/p' "$1/comp_algorithm"; }
# bytes of a size like 6G, 6144M, 512K or plain bytes (awk: shell arithmetic may be 32-bit)
to_bytes() { echo "$1" | awk '{n=$1+0; u=toupper(substr($1,length($1)))
  if(u=="G")n*=1073741824; else if(u=="M")n*=1048576; else if(u=="K")n*=1024; printf "%.0f\n", n}'; }

[ -f "$CONF" ] || cp "$MODDIR/thor-tuner.conf" "$CONF"
# editors may drop the final newline; without it appended keys would merge into the last line
[ -n "$(tail -c 1 "$CONF")" ] && echo >> "$CONF"
# append keys that older configs do not have yet (with the shipped defaults)
for k in ZRAM_SIZE ZRAM_MEM_LIMIT ZRAM_RECOMP_ALGORITHM ZRAM_RECOMP_INTERVAL DISPLAY_SATURATION \
         DISPLAY_SATURATION_ACTIVE FAN_CURVE FAN_OFF_BELOW FAN_HYSTERESIS_K FAN_HOLD_S \
         FAN_CONTROL_ACTIVE EFFICIENCY_CPU_MAX EFFICIENCY_GPU_MAX_MHZ EFFICIENCY_MAX_CPU_MAX \
         EFFICIENCY_MAX_GPU_MAX_MHZ EFFICIENCY_ACTIVE LMKD_PROTECT LMKD_WMARK_BOOST_FACTOR \
         LMKD_SCRIT_STALL_MS; do
  grep -q "^$k=" "$CONF" || grep "^$k=" "$MODDIR/thor-tuner.conf" >> "$CONF"
done
# raise the old shipped max_map_count default; user-chosen values stay untouched
sed -i "s/^MAX_MAP_COUNT=$OLD_DEFAULT_MAX_MAP_COUNT\$/MAX_MAP_COUNT=$(sed -n 's/^MAX_MAP_COUNT=//p' "$MODDIR/thor-tuner.conf")/" "$CONF"

MAX_MAP_COUNT=""; ZRAM_ALGORITHM=""; ZRAM_SIZE=""; ZRAM_MEM_LIMIT=""
ZRAM_RECOMP_ALGORITHM=""; ZRAM_RECOMP_INTERVAL=60; DISPLAY_SATURATION=""
FAN_CURVE=""; EFFICIENCY_CPU_MAX=""; EFFICIENCY_GPU_MAX_MHZ=""; EFFICIENCY_MAX_CPU_MAX=""
EFFICIENCY_MAX_GPU_MAX_MHZ=""
. "$CONF"

until [ "$(getprop sys.boot_completed)" = 1 ]; do sleep 2; done
: > "$LOG"
log "start, kernel $(uname -r)"

# Display saturation (what ThorTune did at boot), see saturation.sh. Android's
# ColorDisplayService writes 1.0/1.1 to SurfaceFlinger and persist.sys.sf.color_saturation when
# it applies the colour mode (DisplayTransformManager.applySaturation), so wait (property futex,
# no polling) up to 3 min after boot for such a reset and apply once more if still switched on.
if [ -n "$DISPLAY_SATURATION" ]; then
  st=$(sh "$MODDIR/saturation.sh" boot)
  log "display saturation: $st"
  case "$st" in
    on*)
      (
        if /data/adb/ksu/bin/resetprop --timeout 180 -w persist.sys.sf.color_saturation "$DISPLAY_SATURATION"; then
          old=$(getprop persist.sys.sf.color_saturation)
          log "display saturation reset to $old by Android: $(sh "$MODDIR/saturation.sh" boot)"
        fi
      ) </dev/null >/dev/null 2>&1 &
      ;;
  esac
fi

# lmkd: protection via device_config (lmkd.sh), perf HAL values via post-fs-data.sh
log "lmkd protection: $(sh "$MODDIR/lmkd.sh" boot)"
if [ -f "$MODDIR/perfconfigstore.xml" ]; then
  sh "$MODDIR/lmkd.sh" reload
  log "lmkd perf values: $(grep -o -E 'ro.lmk.(nstrat_wmark_boost_factor|psi_scrit_complete_stall_ms)" Value="[0-9]+' /vendor/etc/perf/perfconfigstore.xml | sed 's/" Value="/=/' | tr '\n' ' ')"
fi

if [ -n "$MAX_MAP_COUNT" ]; then
  echo "$MAX_MAP_COUNT" > /proc/sys/vm/max_map_count && log "vm.max_map_count=$(cat /proc/sys/vm/max_map_count)"
fi

Z=/sys/block/zram0
if [ -d "$Z" ]; then
  cur=$(cur_alg "$Z"); size=$(cat "$Z/disksize")
  want_alg=${ZRAM_ALGORITHM:-$cur}
  want_size=$size; [ -n "$ZRAM_SIZE" ] && want_size=$(to_bytes "$ZRAM_SIZE")
  if ! grep -qw "$want_alg" "$Z/comp_algorithm"; then
    log "zram0: algorithm $want_alg not available ($(cat "$Z/comp_algorithm")), left at $cur"
    want_alg=$cur
  fi
  # secondary (recompression) algorithm, only on kernels with zram multi-comp
  want_recomp=""; cur_recomp=""
  if [ -n "$ZRAM_RECOMP_ALGORITHM" ]; then
    if [ ! -e "$Z/recomp_algorithm" ]; then
      log "zram0: recompression not supported by this kernel"
    elif ! grep -qw "$ZRAM_RECOMP_ALGORITHM" "$Z/comp_algorithm"; then
      log "zram0: recompression algorithm $ZRAM_RECOMP_ALGORITHM not available"
    elif [ "$ZRAM_RECOMP_ALGORITHM" = "$want_alg" ]; then
      log "zram0: recompression skipped, $want_alg is already the primary algorithm"
    else
      want_recomp=$ZRAM_RECOMP_ALGORITHM
      cur_recomp=$(sed -n 's/.*\[\(.*\)\].*/\1/p' "$Z/recomp_algorithm")
    fi
  fi
  if [ "$want_alg" = "$cur" ] && [ "$want_size" = "$size" ] && [ "$want_recomp" = "$cur_recomp" ]; then
    log "zram0 already $cur, size $size"
  else
    prio=$(awk '$1=="/dev/block/zram0"{print $5}' /proc/swaps)
    [ -n "$prio" ] || prio=32758
    # swapoff moves swapped pages back to RAM; right after boot that is little data
    if $TB swapoff /dev/block/zram0; then
      echo 1 > "$Z/reset"
      echo "$want_alg" > "$Z/comp_algorithm"
      [ -n "$want_recomp" ] && echo "algo=$want_recomp" > "$Z/recomp_algorithm"
      echo "$want_size" > "$Z/disksize"
      $TB mkswap /dev/block/zram0 >/dev/null && $TB swapon -p "$prio" /dev/block/zram0 || log "zram0: mkswap/swapon failed"
      log "zram0: $cur/$size -> $(cur_alg "$Z")/$(cat "$Z/disksize"), recomp: ${want_recomp:-none}, prio $prio, active: $(grep -c zram0 /proc/swaps)"
    else
      log "zram0: swapoff failed, left at $cur/$size"
    fi
  fi
  limit=$ZRAM_MEM_LIMIT
  if [ "$limit" = auto ]; then
    limit=""
    [ -n "$ZRAM_SIZE" ] && limit=$(awk '/^MemTotal:/{printf "%.0f\n", $2*1024/2}' /proc/meminfo)
  fi
  if [ -n "$limit" ]; then
    echo "$limit" > "$Z/mem_limit" && log "zram0 mem_limit=$(to_bytes "$limit") bytes"
  fi
fi
# recompress pages that stayed unused for one interval (idle flag set at the previous run)
if [ -e "$Z/recompress" ] && [ -n "$(sed -n 's/.*\[\(.*\)\].*/\1/p' "$Z/recomp_algorithm" 2>/dev/null)" ]; then
  (
    n=0
    while sleep "$ZRAM_RECOMP_INTERVAL"; do
      before=$(awk '{print $3}' "$Z/mm_stat")
      echo "type=idle" > "$Z/recompress" 2>/dev/null
      echo all > "$Z/idle"
      n=$((n + 1))
      [ $n -le 3 ] && log "recompress run $n: zram RAM $((before / 1048576)) -> $(($(awk '{print $3}' "$Z/mm_stat") / 1048576)) MiB"
    done
  ) </dev/null >/dev/null 2>&1 &
  log "recompression every ${ZRAM_RECOMP_INTERVAL}s with $(sed -n 's/.*\[\(.*\)\].*/\1/p' "$Z/recomp_algorithm")"
fi
# fan controller and efficiency profile, each restarted by a watchdog if it dies; exit 3 means
# not configured. A dead fan controller hands the fan back to AYN until it runs again.
watchdog() {  # script name
  (
    while :; do
      sh "$MODDIR/$1" run; rc=$?
      [ $rc = 3 ] && break
      [ "$1" = fan.sh ] && chmod 0666 /sys/class/gpio5_pwm2/state /sys/class/gpio5_pwm2/duty
      log "$1 exited ($rc), restart in 10 s"
      sleep 10
    done
  ) </dev/null >/dev/null 2>&1 &
}
[ -n "$FAN_CURVE" ] && watchdog fan.sh && log "fan controller: $(sh "$MODDIR/fan.sh" status) ($FAN_CURVE)"
if [ -n "$EFFICIENCY_CPU_MAX$EFFICIENCY_GPU_MAX_MHZ$EFFICIENCY_MAX_CPU_MAX$EFFICIENCY_MAX_GPU_MAX_MHZ" ]; then
  watchdog efficiency.sh
  log "efficiency profile: $(sh "$MODDIR/efficiency.sh" status) (eco: cpu $EFFICIENCY_CPU_MAX, gpu ${EFFICIENCY_GPU_MAX_MHZ:-uncapped} MHz; max: cpu $EFFICIENCY_MAX_CPU_MAX, gpu ${EFFICIENCY_MAX_GPU_MAX_MHZ:-uncapped} MHz)"
fi
log "done"
