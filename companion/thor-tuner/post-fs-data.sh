#!/system/bin/sh
# AYN Thor Tuner, early boot: optional lmkd values of Qualcomm's perf HAL. QTI lmkd takes its
# "new strategy" thresholds from the perf HAL, which reads /vendor/etc/perf/perfconfigstore.xml
# once when it starts (after post-fs-data). A changed copy is bind-mounted over the vendor file
# here; with both keys empty nothing is mounted and the stock file stays (FINDINGS.md).
MODDIR=${0%/*}
CONF=/data/adb/thor-tuner.conf
SRC=/vendor/etc/perf/perfconfigstore.xml
OUT=$MODDIR/perfconfigstore.xml
LMKD_WMARK_BOOST_FACTOR=$(sed -n 's/^LMKD_WMARK_BOOST_FACTOR=//p' "$CONF" 2>/dev/null | tail -n 1)
LMKD_SCRIT_STALL_MS=$(sed -n 's/^LMKD_SCRIT_STALL_MS=//p' "$CONF" 2>/dev/null | tail -n 1)
rm -f "$OUT"
case "$LMKD_WMARK_BOOST_FACTOR" in ''|*[!0-9]*) LMKD_WMARK_BOOST_FACTOR="" ;; esac
case "$LMKD_SCRIT_STALL_MS" in ''|*[!0-9]*) LMKD_SCRIT_STALL_MS="" ;; esac
[ -n "$LMKD_WMARK_BOOST_FACTOR$LMKD_SCRIT_STALL_MS" ] && [ -f "$SRC" ] || exit 0
cp "$SRC" "$OUT.tmp" || exit 0
[ -n "$LMKD_WMARK_BOOST_FACTOR" ] && sed -i \
  "s/\(Name=\"ro.lmk.nstrat_wmark_boost_factor\" Value=\"\)[0-9]*\"/\1$LMKD_WMARK_BOOST_FACTOR\"/" "$OUT.tmp"
[ -n "$LMKD_SCRIT_STALL_MS" ] && sed -i \
  "s/\(Name=\"ro.lmk.psi_scrit_complete_stall_ms\" Value=\"\)[0-9]*\"/\1$LMKD_SCRIT_STALL_MS\"/" "$OUT.tmp"
# mount only if the file really changed (another firmware may name the keys differently)
if cmp -s "$SRC" "$OUT.tmp"; then rm -f "$OUT.tmp"; exit 0; fi
mv "$OUT.tmp" "$OUT"
chmod 0644 "$OUT"
chcon u:object_r:vendor_configs_file:s0 "$OUT"
mount -o bind "$OUT" "$SRC" || rm -f "$OUT"
