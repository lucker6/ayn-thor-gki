#!/system/bin/sh
# Display saturation switch, used by service.sh at boot and by the quick settings tile.
# Usage: saturation.sh status|on|off|toggle|boot
#   on  = DISPLAY_SATURATION from the config, off = 1.0 (stock); the choice is stored as
#   DISPLAY_SATURATION_ACTIVE in the config, so it survives reboots.
#   boot = apply the configured value if active, else do nothing.
# Prints "on <value>", "off" or "unconfigured" (exit 3, DISPLAY_SATURATION empty or invalid).
CONF=/data/adb/thor-tuner.conf
PROP=persist.sys.sf.color_saturation

valid() { echo "$1" | awk '{exit !($1 ~ /^[0-9]*\.?[0-9]+$/ && $1 + 0 <= 2)}'; }
# SurfaceFlinger transaction 1022 = global saturation; the property is read by SurfaceFlinger at start
apply() { /system/bin/service call SurfaceFlinger 1022 f "$1" >/dev/null && setprop "$PROP" "$1"; }
set_active() {
  if grep -q '^DISPLAY_SATURATION_ACTIVE=' "$CONF"; then
    sed -i "s/^DISPLAY_SATURATION_ACTIVE=.*/DISPLAY_SATURATION_ACTIVE=$1/" "$CONF"
  else
    [ -n "$(tail -c 1 "$CONF")" ] && echo >> "$CONF"
    echo "DISPLAY_SATURATION_ACTIVE=$1" >> "$CONF"
  fi
}

DISPLAY_SATURATION=""; DISPLAY_SATURATION_ACTIVE=1
[ -f "$CONF" ] && . "$CONF"
if [ -z "$DISPLAY_SATURATION" ] || ! valid "$DISPLAY_SATURATION"; then
  echo unconfigured
  exit 3
fi

cmd=$1
if [ "$cmd" = toggle ]; then
  if [ "$DISPLAY_SATURATION_ACTIVE" = 0 ]; then cmd=on; else cmd=off; fi
fi
case "$cmd" in
  status) ;;
  boot) [ "$DISPLAY_SATURATION_ACTIVE" = 0 ] || apply "$DISPLAY_SATURATION" || exit 1 ;;
  on) apply "$DISPLAY_SATURATION" && set_active 1 && DISPLAY_SATURATION_ACTIVE=1 || exit 1 ;;
  off) apply 1.0 && set_active 0 && DISPLAY_SATURATION_ACTIVE=0 || exit 1 ;;
  *) echo "usage: $0 status|on|off|toggle|boot" >&2; exit 2 ;;
esac
if [ "$DISPLAY_SATURATION_ACTIVE" = 0 ]; then echo off; else echo "on $DISPLAY_SATURATION"; fi
