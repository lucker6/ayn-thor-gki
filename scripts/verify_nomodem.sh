#!/system/bin/sh
# Device-side check after flashing vendor_boot with the modem carve-outs disabled.
# Run as root: su -c 'sh /data/local/tmp/verify_nomodem.sh [fill_mib]'
# 1. reports MemTotal, modem reservations, remoteprocs, Wi-Fi/Bluetooth/display state
# 2. memory test: copies a random 256 MiB block into a tmpfs until fill_mib is reached
#    (default 5120), so that the allocator hands out most of the RAM including the
#    former modem carve-outs, then reads every copy back and compares the checksum.
FILL=${1:-5120}
echo "== memory"
grep -E '^(MemTotal|MemAvailable|CmaTotal):' /proc/meminfo
echo "== modem reservations (expected: none)"
dmesg | grep -E 'reserved mem: .*(mpss_region|mpss_dsm_region)' || echo "none"
echo "== remoteprocs"
for r in /sys/class/remoteproc/*; do echo "$(cat $r/name) $(cat $r/state)"; done
echo "== modem boot attempts (expected: none)"
dmesg | grep -E 'remoteproc-mss|modem\.mdt' || echo "none"
echo "== wifi / bluetooth / displays"
cmd wifi status 2>/dev/null | head -2
settings get global bluetooth_on
dumpsys display | grep -cE 'mBaseDisplayInfo=DisplayInfo\{"(Built-in Screen|Screen-2)"'
echo "== kernel errors since boot"
dmesg | grep -E 'Bad page|page allocation failure|Unable to handle|SError|smmu.*[Ff]ault|BUG: ' | head -5 || true

echo "== memory test ($FILL MiB)"
D=/data/local/tmp/memtest
mkdir -p $D/t && mount -t tmpfs -o size=$((FILL + 64))m memtest $D/t || exit 1
dd if=/dev/urandom of=$D/block bs=1048576 count=256 2>/dev/null
REF=$(sha256sum $D/block | cut -d' ' -f1)
n=0
while [ $(((n + 1) * 256)) -le "$FILL" ]; do
  cp $D/block $D/t/c$n || break
  n=$((n + 1))
done
grep -E '^(MemAvailable|SwapFree):' /proc/meminfo
bad=0
i=0
while [ $i -lt $n ]; do
  [ "$(sha256sum $D/t/c$i | cut -d' ' -f1)" = "$REF" ] || { echo "MISMATCH copy $i"; bad=$((bad + 1)); }
  i=$((i + 1))
done
umount $D/t; rm -rf $D
echo "copies $n x 256 MiB, mismatches $bad"
dmesg | grep -E 'Bad page|Unable to handle|SError|BUG: ' | head -5 || true
[ $bad -eq 0 ] && echo "MEMTEST PASS" || echo "MEMTEST FAIL"
