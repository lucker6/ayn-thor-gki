#!/system/bin/sh
# Device-side zram scenario model (run as root, no app needs to run): builds 512 MiB samples
# that mix real data sources in the proportions of typical workloads and measures lzo-rle,
# zstd and lzo-rle + zstd recompression on a temporary zram device.
# Sources: real app memory (/data/adb/zbench/sample.bin from zram_bench.sh, keeps its own
# zero pages), x86/ARM64EC code (Winlator DXVK/Wine DLLs), ARM64 code (/system/lib64),
# already-compressed assets (worst case, modelled with /dev/urandom).
# mksh arithmetic is 32-bit: nanosecond differences are computed in awk.
# Usage: [VARIANTS="lzo-rle,zstd,lzo-rle zstd"] sh zram_scenarios.sh [rounds]
# VARIANTS: comma-separated, each "primary [recompression]".
ROUNDS=${1:-2}; VARIANTS=${VARIANTS:-lzo-rle,zstd,lzo-rle zstd}
S=/data/adb/zbench; APP=$S/sample.bin; SAMPLE=$S/scenario.bin
[ -s $APP ] || { echo "run zram_bench.sh first (creates $APP)"; exit 1; }
WINE=/data/data/com.winlator.vanilla/files
RAM_KB=$(awk '/^MemTotal:/{print $2}' /proc/meminfo); ZSIZE_GIB=6
ID=$(cat /sys/class/zram-control/hot_add); D=/dev/block/zram$ID; Z=/sys/block/zram$ID
ns() { date +%s%N; }
x86() { find $WINE -iname '*.dll' 2>/dev/null | xargs cat 2>/dev/null; }
arm() { cat /system/lib64/*.so 2>/dev/null; }
# add <MiB> <source> [skip MiB for app memory]
add() {
  case $2 in
    app) dd if=$APP bs=1M skip=${3:-0} count=$1 2>/dev/null ;;
    x86) x86 | head -c $(($1 * 1048576)) ;;
    arm) arm | head -c $(($1 * 1048576)) ;;
    packed) dd if=/dev/urandom bs=1M count=$1 2>/dev/null ;;
  esac >> $SAMPLE
}
run() {
  echo 1 > $Z/reset; echo "$1" > $Z/comp_algorithm
  if [ -n "$2" ]; then echo "algo=$2" > $Z/recomp_algorithm || return 1; fi
  echo 1G > $Z/disksize
  t0=$(ns); dd if=$SAMPLE of=$D bs=1M 2>/dev/null; sync; t1=$(ns); rc=0
  if [ -n "$2" ]; then echo all > $Z/idle; r0=$(ns); echo type=idle > $Z/recompress; r1=$(ns); rc=$(awk -v a=$r0 -v b=$r1 'BEGIN{printf "%.0f", (b-a)/1e6}'); fi
  echo 3 > /proc/sys/vm/drop_caches
  t2=$(ns); dd if=$D of=/dev/null bs=1M count=$MB 2>/dev/null; t3=$(ns)
  awk -v a="$1${2:++$2}" -v t0=$t0 -v t1=$t1 -v t2=$t2 -v t3=$t3 -v rc=$rc -v ram=$RAM_KB -v zs=$ZSIZE_GIB '{
    ratio=$1/($3+1); used=zs/ratio; lim=ram/1048576/2; eff=ram/1048576 + zs - used; if (used>lim) eff=ram/1048576 - lim + lim*ratio
    printf "  %-13s zero %2.0f%% %4.0f->%3.0f MiB x%-4.1f write %5.0f recomp %4d read %4.0f ms  RAM+zram %.1f GiB\n",
      a, $6*4096*100/$1, $1/1048576, $3/1048576, ratio, (t1-t0)/1e6, rc, (t3-t2)/1e6, eff }' $Z/mm_stat
}
scenario() { # name, then pairs "MiB source[:skip]"
  name=$1; shift; : > $SAMPLE; chmod 600 $SAMPLE
  for p in "$@"; do set -- $p; src=${2%%:*}; sk=; [ "$src" != "$2" ] && sk=${2#*:}; add $1 $src $sk; done
  MB=$(( $(stat -c %s $SAMPLE) / 1048576 ))
  echo "$name (${MB} MiB)"
  oifs=$IFS; IFS=,
  for v in $VARIANTS; do
    IFS=$oifs; i=1; while [ $i -le "$ROUNDS" ]; do run $v; i=$((i+1)); done
  done
  IFS=$oifs
}
echo "kernel $(uname -r)"
scenario "A PC game in Winlator/DroidDeck (Wine+FEX, DXVK)" "256 app:0" "128 x86" "128 packed"
scenario "B Switch game in Eden" "192 app:128" "64 arm" "256 packed"
scenario "C PS2/3DS/RetroArch" "384 app:64" "64 arm" "64 packed"
scenario "D Android game (Unity/Unreal)" "256 app:256" "64 arm" "192 packed"
scenario "E background apps on the 2nd screen" "512 app:0"
scenario "F worst case (mostly packed data)" "64 app:0" "448 packed"
echo 1 > $Z/reset; echo "$ID" > /sys/class/zram-control/hot_remove
rm -f $SAMPLE
