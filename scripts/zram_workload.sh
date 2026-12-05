#!/system/bin/sh
# Device-side zram test with the memory of a real workload (run as root while the game runs):
# samples the anonymous memory of all processes of an app's UID (Wine/Box64/FEX children run
# under the same UID), then measures lzo-rle, zstd and lzo-rle + zstd recompression on a
# temporary zram device. Ratios count zero/same-filled pages like the live zram does.
# The sample holds private app memory: it stays on the device and is deleted at the end.
# mksh arithmetic is 32-bit: nanosecond differences are computed in awk.
# Usage: sh zram_workload.sh <package> [rounds]
PKG=${1:?package}; ROUNDS=${2:-3}
RAM_KB=$(awk '/^MemTotal:/{print $2}' /proc/meminfo)
ZSIZE_GIB=6; LIMIT=536870912
APPUID=$(stat -c %u "/data/data/$PKG" 2>/dev/null) || { echo "$PKG: not installed"; exit 1; }
S=/data/adb/zbench; SAMPLE=$S/workload.bin
mkdir -p $S; chmod 700 $S; rm -f $SAMPLE; : > $SAMPLE; chmod 600 $SAMPLE
PIDS=$(ps -A -o UID,RSS,PID 2>/dev/null | awk -v u="$APPUID" '$1==u' | sort -k2 -rn | awk '{print $3}')
[ -n "$PIDS" ] || { echo "$PKG: no running process (uid $APPUID)"; exit 1; }
rss=$(ps -A -o UID,RSS 2>/dev/null | awk -v u="$APPUID" '$1==u{s+=$2}END{printf "%.0f", s/1024}')
for pid in $PIDS; do
  grep -E ' rw-p 00000000 00:00 0 *(\[anon:.*\])?$' /proc/$pid/maps 2>/dev/null | while read -r range rest; do
    s=$((0x${range%-*})); e=$((0x${range#*-})); n=$(((e-s)/4096)); [ $n -gt 4096 ] && n=4096
    dd if=/proc/$pid/mem bs=4096 skip=$((s/4096)) count=$n 2>/dev/null >> $SAMPLE
    [ "$(stat -c %s $SAMPLE)" -ge $LIMIT ] && break
  done
  [ "$(stat -c %s $SAMPLE)" -ge $LIMIT ] && break
done
MB=$(( $(stat -c %s $SAMPLE) / 1048576 ))
echo "$PKG: $(echo $PIDS | wc -w) processes, RSS ${rss} MiB, sample ${MB} MiB, kernel $(uname -r)"
ID=$(cat /sys/class/zram-control/hot_add); D=/dev/block/zram$ID; Z=/sys/block/zram$ID
ns() { date +%s%N; }
run() { # $1 = primary algorithm, $2 = recompression algorithm or empty
  echo 1 > $Z/reset; echo "$1" > $Z/comp_algorithm
  if [ -n "$2" ]; then echo "algo=$2" > $Z/recomp_algorithm || return 1; fi
  echo 1G > $Z/disksize
  t0=$(ns); dd if=$SAMPLE of=$D bs=1M 2>/dev/null; sync; t1=$(ns); rc=0
  if [ -n "$2" ]; then echo all > $Z/idle; r0=$(ns); echo type=idle > $Z/recompress; r1=$(ns); rc=$(awk -v a=$r0 -v b=$r1 'BEGIN{printf "%.0f", (b-a)/1e6}'); fi
  echo 3 > /proc/sys/vm/drop_caches
  t2=$(ns); dd if=$D of=/dev/null bs=1M count=$MB 2>/dev/null; t3=$(ns)
  awk -v a="$1${2:++$2}" -v t0=$t0 -v t1=$t1 -v t2=$t2 -v t3=$t3 -v rc=$rc -v ram=$RAM_KB -v zs=$ZSIZE_GIB '{
    ratio=$1/($3+1); used=zs/ratio; lim=ram/1048576/2; eff=ram/1048576 + zs - used; if (used>lim) eff=ram/1048576 - lim + lim*ratio
    printf "  %-16s zero %3.0f%%  %4.0f MiB -> %3.0f MiB  x%.1f  write %5.0f ms  recomp %4d ms  read %4.0f ms  -> RAM+6G zram = %.1f GiB\n",
      a, $6*4096*100/$1, $1/1048576, $3/1048576, ratio, (t1-t0)/1e6, rc, (t3-t2)/1e6, eff }' $Z/mm_stat
}
for v in "lzo-rle" "zstd" "lzo-rle zstd"; do
  i=1; while [ $i -le "$ROUNDS" ]; do run $v; i=$((i+1)); done
done
echo 1 > $Z/reset; echo "$ID" > /sys/class/zram-control/hot_remove
rm -f $SAMPLE
