#!/system/bin/sh
# Device-side zram algorithm benchmark (run as root): compresses a sample of real anonymous app
# memory into a temporary zram device and measures ratio, write (compress) and read (decompress)
# time. The sample is kept in /data/adb/zbench so before/after kernel comparisons use identical
# data; delete it with: rm -rf /data/adb/zbench
# Usage: sh zram_bench.sh [rounds] [algorithms...]   (default: 5 lzo-rle lz4 zstd)
ROUNDS=${1:-5}; [ $# -gt 0 ] && shift
ALGS=${*:-lzo-rle lz4 zstd}
S=/data/adb/zbench; SAMPLE=$S/sample.bin; LIMIT=536870912
mkdir -p $S; chmod 700 $S
if [ ! -s $SAMPLE ]; then
  for pid in $(ps -A -o RSS,PID --sort=-rss 2>/dev/null | awk 'NR>1&&NR<=9{print $2}'); do
    grep -E ' rw-p 00000000 00:00 0 *(\[anon:.*\])?$' /proc/$pid/maps | while read -r range rest; do
      s=$((0x${range%-*})); e=$((0x${range#*-})); n=$(((e-s)/4096)); [ $n -gt 4096 ] && n=4096
      dd if=/proc/$pid/mem bs=4096 skip=$((s/4096)) count=$n 2>/dev/null >> $SAMPLE
      [ "$(stat -c %s $SAMPLE)" -ge $LIMIT ] && break
    done
    [ "$(stat -c %s $SAMPLE)" -ge $LIMIT ] && break
  done
  chmod 600 $SAMPLE
fi
MB=$(( $(stat -c %s $SAMPLE) / 1048576 ))
echo "kernel $(uname -r), sample ${MB}MiB sha256 $(sha256sum $SAMPLE | cut -c1-16)"
ID=$(cat /sys/class/zram-control/hot_add); D=/dev/block/zram$ID; Z=/sys/block/zram$ID
ns() { date +%s%N; }
for alg in $ALGS; do
  grep -qw "$alg" $Z/comp_algorithm || { echo "$alg: not available"; continue; }
  r=1
  while [ $r -le "$ROUNDS" ]; do
    echo 1 > $Z/reset; echo "$alg" > $Z/comp_algorithm; echo 1G > $Z/disksize
    t0=$(ns); dd if=$SAMPLE of=$D bs=1M 2>/dev/null; sync; t1=$(ns)
    echo 3 > /proc/sys/vm/drop_caches
    t2=$(ns); dd if=$D of=/dev/null bs=1M count=$MB 2>/dev/null; t3=$(ns)
    awk -v a="$alg" -v r=$r -v t0=$t0 -v t1=$t1 -v t2=$t2 -v t3=$t3 '{
      same=$6*4096; data=$1-same
      printf "%s run%d: data %.0fMiB -> %.0fMiB (x%.2f), write %.0fms, read %.0fms\n",
        a, r, data/1048576, $2/1048576, data/($2+1), (t1-t0)/1e6, (t3-t2)/1e6 }' $Z/mm_stat
    r=$((r+1))
  done
done
echo 1 > $Z/reset; echo "$ID" > /sys/class/zram-control/hot_remove
