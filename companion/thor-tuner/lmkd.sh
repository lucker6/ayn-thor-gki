#!/system/bin/sh
# AYN Thor Tuner: lmkd protection of visible apps (the approach of iReported504/ayn-thor-guard).
# QTI lmkd's "new strategy" may kill down to oom_score_adj 0 (foreground and visible apps, e.g.
# the app on the second screen) under critical pressure. With use_new_strategy=false and
# critical=201, lmkd's critical level stops at adj 201: perceptible/visible apps (<= 200) are left
# alone, cached and background apps still go. Measured in FINDINGS.md (2026-12-09).
# Usage: lmkd.sh on|off|toggle|status   (on/off/toggle write LMKD_PROTECT to the config and apply
# at once; toggle is used by the quick settings tile)
CONF=/data/adb/thor-tuner.conf
NS=lmkd_native

prop() { getprop "persist.device_config.$NS.$1"; }
# lmkd reloads its properties only when a key it watches changes: toggle kill_timeout_ms
reload() {
  device_config put "$NS" kill_timeout_ms 101 >/dev/null
  device_config delete "$NS" kill_timeout_ms >/dev/null
}
status() {
  if [ "$(prop use_new_strategy)" = false ] && [ "$(prop critical)" = 201 ]; then echo on; else echo off; fi
}
apply_on() {
  device_config put "$NS" use_new_strategy false >/dev/null
  device_config put "$NS" critical 201 >/dev/null
  reload
}
apply_off() {
  # remove only values this script sets; anything else in lmkd_native stays
  [ "$(prop use_new_strategy)" = false ] && device_config delete "$NS" use_new_strategy >/dev/null
  [ "$(prop critical)" = 201 ] && device_config delete "$NS" critical >/dev/null
  reload
}
set_conf() {
  if grep -q '^LMKD_PROTECT=' "$CONF"; then sed -i "s/^LMKD_PROTECT=.*/LMKD_PROTECT=$1/" "$CONF"
  else echo "LMKD_PROTECT=$1" >> "$CONF"; fi
}

cmd=$1
if [ "$cmd" = toggle ]; then
  if [ "$(status)" = on ]; then cmd=off; else cmd=on; fi
fi
case "$cmd" in
  on) set_conf 1; apply_on; status ;;
  off) set_conf 0; [ "$(status)" = on ] && apply_off; status ;;
  boot)  # from service.sh: apply the config, report the result
    v=$(sed -n 's/^LMKD_PROTECT=//p' "$CONF")
    if [ "$v" = 1 ]; then apply_on; elif [ "$(status)" = on ]; then apply_off; fi
    status ;;
  reload) reload ;;  # service.sh: re-read the perf HAL values (lmkd starts before the perf HAL)
  status) status ;;
  *) echo "usage: lmkd.sh on|off|toggle|status" >&2; exit 2 ;;
esac
