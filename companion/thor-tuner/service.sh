#!/system/bin/sh
# AYN Thor Tuner: applies only settings that were measured or documented to help (FINDINGS.md).
MODDIR=${0%/*}
CONF=/data/adb/thor-tuner.conf
# KernelSU runs this with busybox ash (standalone); its swapon has no -p, so use toybox explicitly.
TB=/system/bin/toybox
LOG=/data/adb/thor-tuner.log
OLD_DEFAULT_MAX_MAP_COUNT=1048576

log() { echo "[$(date '+%F %T')] $*" >> "$LOG"; }
cur_alg() { sed -n 's/.*\[\(.*\)\].*/\1/p' "$1/comp_algorithm"; }
# bytes of a size like 6G, 6144M, 512K or plain bytes (awk: shell arithmetic may be 32-bit)
to_bytes() { echo "$1" | awk '{n=$1+0; u=toupper(substr($1,length($1)))
  if(u=="G")n*=1073741824; else if(u=="M")n*=1048576; else if(u=="K")n*=1024; printf "%.0f\n", n}'; }

[ -f "$CONF" ] || cp "$MODDIR/thor-tuner.conf" "$CONF"
# editors may drop the final newline; without it appended keys would merge into the last line
[ -n "$(tail -c 1 "$CONF")" ] && echo >> "$CONF"
# append keys that older configs do not have yet (with the shipped defaults)
for k in ZRAM_SIZE ZRAM_MEM_LIMIT; do
  grep -q "^$k=" "$CONF" || grep "^$k=" "$MODDIR/thor-tuner.conf" >> "$CONF"
done
# raise the old shipped max_map_count default; user-chosen values stay untouched
sed -i "s/^MAX_MAP_COUNT=$OLD_DEFAULT_MAX_MAP_COUNT\$/MAX_MAP_COUNT=$(sed -n 's/^MAX_MAP_COUNT=//p' "$MODDIR/thor-tuner.conf")/" "$CONF"

MAX_MAP_COUNT=""; ZRAM_ALGORITHM=""; ZRAM_SIZE=""; ZRAM_MEM_LIMIT=""
. "$CONF"

until [ "$(getprop sys.boot_completed)" = 1 ]; do sleep 2; done
: > "$LOG"
log "start, kernel $(uname -r)"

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
  if [ "$want_alg" = "$cur" ] && [ "$want_size" = "$size" ]; then
    log "zram0 already $cur, size $size"
  else
    prio=$(awk '$1=="/dev/block/zram0"{print $5}' /proc/swaps)
    [ -n "$prio" ] || prio=32758
    # swapoff moves swapped pages back to RAM; right after boot that is little data
    if $TB swapoff /dev/block/zram0; then
      echo 1 > "$Z/reset"
      echo "$want_alg" > "$Z/comp_algorithm"
      echo "$want_size" > "$Z/disksize"
      $TB mkswap /dev/block/zram0 >/dev/null && $TB swapon -p "$prio" /dev/block/zram0 || log "zram0: mkswap/swapon failed"
      log "zram0: $cur/$size -> $(cur_alg "$Z")/$(cat "$Z/disksize"), prio $prio, active: $(grep -c zram0 /proc/swaps)"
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
log "done"
