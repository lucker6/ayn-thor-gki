#!/system/bin/sh
# lmkd pressure test (run as root): fills a tmpfs with incompressible data in 256 MiB steps and
# logs MemFree/MemAvailable/SwapFree and lmkd kills (killinfo events) after each step. Stops at
# MemAvailable < 700 MiB, SwapFree < 1.5 GiB or 7 GiB filled; the tmpfs is removed at the end.
# Used for the lmkd comparison in device/baseline/FINDINGS.md (2026-12-09).
# Usage: sh lmk_fill.sh <label>
L=${1:-run}; T=/data/local/tmp/lmktest; OUT=/data/local/tmp/lmk_$L.log
mkdir -p $T; mount -t tmpfs -o size=7G tmpfs $T || exit 1
k0=$(logcat -b events -d | grep -c killinfo)
mi() { awk '/^MemFree:/{f=$2}/^MemAvailable:/{a=$2}/^SwapFree:/{s=$2}END{print int(f/1024), int(a/1024), int(s/1024)}' /proc/meminfo; }
echo "label=$L start kills=$k0 $(date +%T)" > $OUT
# apps that lmkd must spare to keep them on screen (adj 0..200), kernel threads left out
for p in /proc/[0-9]*; do
  a=$(cat $p/oom_score_adj 2>/dev/null); n=$(cat $p/cmdline 2>/dev/null | tr '\0' ' ')
  [ -n "$n" ] && [ -n "$a" ] && [ "$a" -ge 0 ] && [ "$a" -le 200 ] && case "$n" in *.*) echo "visible adj=$a ${n%% *}" ;; esac
done >> $OUT
i=0
while [ $i -lt 28 ]; do
  set -- $(mi)
  [ $2 -lt 700 ] && { echo "stop: avail $2" >> $OUT; break; }
  [ $3 -lt 1536 ] && { echo "stop: swapfree $3" >> $OUT; break; }
  dd if=/dev/urandom of=$T/f$i bs=1048576 count=256 2>/dev/null
  i=$((i+1))
  set -- $(mi)
  k=$(logcat -b events -d | grep -c killinfo)
  echo "step=$i filled=$((i*256))MiB free=$1 avail=$2 swapfree=$3 kills=$((k-k0)) $(date +%T)" >> $OUT
done
sleep 3
umount $T; rmdir $T
logcat -b events -d | grep killinfo | tail -n +$((k0+1)) | awk -F'[][]' '{split($2,f,","); print "kill uid="f[2]" adj="f[3]" minadj="f[4]" rssMB="int(f[5]/1024)" reason="f[6]}' >> $OUT
echo "end $(date +%T)" >> $OUT
cat $OUT
