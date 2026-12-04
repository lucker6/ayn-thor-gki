#!/system/bin/sh
# AYN Thor Tuner: applies only settings that were measured to help (see FINDINGS.md, Phase 5).
MODDIR=${0%/*}
CONF=/data/adb/thor-tuner.conf
# KernelSU runs this with busybox ash (standalone); its swapon has no -p, so use toybox explicitly.
TB=/system/bin/toybox
LOG=/data/adb/thor-tuner.log

log() { echo "[$(date '+%F %T')] $*" >> "$LOG"; }

[ -f "$CONF" ] || cp "$MODDIR/thor-tuner.conf" "$CONF"
MAX_MAP_COUNT=""; ZRAM_ALGORITHM=""
. "$CONF"

until [ "$(getprop sys.boot_completed)" = 1 ]; do sleep 2; done
: > "$LOG"
log "start, kernel $(uname -r)"

if [ -n "$MAX_MAP_COUNT" ]; then
  echo "$MAX_MAP_COUNT" > /proc/sys/vm/max_map_count && log "vm.max_map_count=$(cat /proc/sys/vm/max_map_count)"
fi

Z=/sys/block/zram0
if [ -n "$ZRAM_ALGORITHM" ] && [ -d "$Z" ]; then
  cur=$(sed -n 's/.*\[\(.*\)\].*/\1/p' "$Z/comp_algorithm")
  if [ "$cur" = "$ZRAM_ALGORITHM" ]; then
    log "zram0 already $cur"
  elif ! grep -qw "$ZRAM_ALGORITHM" "$Z/comp_algorithm"; then
    log "zram0: algorithm $ZRAM_ALGORITHM not available ($(cat "$Z/comp_algorithm"))"
  else
    size=$(cat "$Z/disksize")
    prio=$(awk '$1=="/dev/block/zram0"{print $5}' /proc/swaps)
    [ -n "$prio" ] || prio=32758
    # swapoff moves swapped pages back to RAM; right after boot that is little data
    if $TB swapoff /dev/block/zram0; then
      echo 1 > "$Z/reset"
      echo "$ZRAM_ALGORITHM" > "$Z/comp_algorithm"
      echo "$size" > "$Z/disksize"
      $TB mkswap /dev/block/zram0 >/dev/null && $TB swapon -p "$prio" /dev/block/zram0 || log "zram0: mkswap/swapon failed"
      log "zram0: $cur -> $(sed -n 's/.*\[\(.*\)\].*/\1/p' "$Z/comp_algorithm"), size $size, prio $prio, active: $(grep -c zram0 /proc/swaps)"
    else
      log "zram0: swapoff failed, left at $cur"
    fi
  fi
fi
log "done"
