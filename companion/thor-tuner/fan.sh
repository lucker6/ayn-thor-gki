#!/system/bin/sh
# Fan controller for the AYN Thor (zcfan-style, https://github.com/cdown/zcfan logic, Thor values).
# Usage: fan.sh run|status|on|off|toggle
#   run    = control loop (started by service.sh under a watchdog)
#   on/off = switch our controller on / hand the fan back to AYN; stored as FAN_CONTROL_ACTIVE in
#            the config, so it survives reboots (for a quick settings tile)
# Logic (zcfan): the hottest CPU/GPU sensor selects a discrete level; up at once, down only when
# the temperature is FAN_HYSTERESIS_K below the current level's trip point AND the level was held
# FAN_HOLD_S seconds; off only below FAN_OFF_BELOW (on again at the first trip point). A sensor
# that cannot be read gives full speed. Everything uses shell builtins (one sleep per tick).
CONF=/data/adb/thor-tuner.conf
P=/sys/class/gpio5_pwm2
RUN=/dev/thor-tuner
OFFFLAG=$RUN/fan_off

FAN_CURVE=""; FAN_OFF_BELOW=48; FAN_HYSTERESIS_K=4; FAN_HOLD_S=15; FAN_CONTROL_ACTIVE=1
[ -f "$CONF" ] && . "$CONF"

set_active() {
  if grep -q '^FAN_CONTROL_ACTIVE=' "$CONF"; then
    sed -i "s/^FAN_CONTROL_ACTIVE=.*/FAN_CONTROL_ACTIVE=$1/" "$CONF"
  else
    [ -n "$(tail -c 1 "$CONF")" ] && echo >> "$CONF"
    echo "FAN_CONTROL_ACTIVE=$1" >> "$CONF"
  fi
  mkdir -p "$RUN"
  if [ "$1" = 1 ]; then rm -f "$OFFFLAG"; else : > "$OFFFLAG"; fi
  FAN_CONTROL_ACTIVE=$1
}
status() {
  if [ -z "$FAN_CURVE" ]; then echo unconfigured; exit 3; fi
  if [ "$FAN_CONTROL_ACTIVE" = 0 ]; then echo off; else echo on; fi
}

case "$1" in
  status) status ;;
  on) [ -n "$FAN_CURVE" ] || { echo unconfigured; exit 3; }; set_active 1; status ;;
  off) set_active 0; status ;;
  toggle) if [ "$(status)" = on ]; then set_active 0; else set_active 1; fi; status ;;
  run) ;;
  *) echo "usage: $0 run|status|on|off|toggle" >&2; exit 2 ;;
esac
[ "$1" = run ] || exit 0
[ -n "$FAN_CURVE" ] && [ -w $P/duty ] || exit 3
mkdir -p "$RUN"
if [ "$FAN_CONTROL_ACTIVE" = 0 ]; then : > "$OFFFLAG"; else rm -f "$OFFFLAG"; fi

# sensors: CPU cores/clusters and GPU (xo-therm is the board, it lags by minutes)
ZONES=""
for z in /sys/class/thermal/thermal_zone*; do
  read -r t < "$z/type"
  case "$t" in cpu-0-*|cpu-1-*|cpuss-*|gpuss-*) ZONES="$ZONES $z/temp" ;; esac
done
# curve "55:15 62:25 ..." -> trip temperatures (m°C) and duties (of period 50000)
n=0
for p in $FAN_CURVE; do
  n=$((n + 1))
  eval "TRIP$n=$(( ${p%%:*} * 1000 ))"; eval "DUTY$n=$(( ${p##*:} * 500 ))"
done
OFF=$((FAN_OFF_BELOW * 1000)); HYS=$((FAN_HYSTERESIS_K * 1000))

handback() { chmod 0666 $P/state $P/duty; }   # AYN's settings app (system uid) writes again
trap 'handback; exit 0' INT TERM

lvl=0; held=$FAN_HOLD_S; prev=0; mine=0; ws=-1; wd=-1; tick=0
while :; do
  if [ -f "$OFFFLAG" ]; then
    [ $mine = 1 ] && { handback; mine=0; lvl=0; ws=-1; }
    sleep 5; continue
  fi
  # hottest sensor; unreadable -> 999 °C (full speed)
  hot=0
  for f in $ZONES; do
    read -r t < "$f" 2>/dev/null || t=999000
    case "$t" in ''|*[!0-9-]*) t=999000 ;; esac
    [ "$t" -gt "$hot" ] && hot=$t
  done
  # one-sample spikes of the CPU hotspot sensors (+30 K for 1 s, measured) must not start the
  # fan: decide on the lower of this and the previous reading
  eff=$hot; [ "$prev" -lt "$eff" ] && eff=$prev; prev=$hot
  # target = highest level whose trip point is reached
  tgt=0; i=1
  while [ $i -le $n ]; do
    eval "tr=\$TRIP$i"; [ "$eff" -ge "$tr" ] && tgt=$i; i=$((i + 1))
  done
  [ "$hot" -ge 999000 ] && tgt=$n
  held=$((held + 1))
  if [ $tgt -gt $lvl ]; then
    lvl=$tgt; held=0
  elif [ $tgt -lt $lvl ] && [ $held -ge "$FAN_HOLD_S" ]; then
    if [ $lvl = 1 ]; then
      [ "$eff" -lt "$OFF" ] && { lvl=0; held=0; }
    else
      eval "tr=\$TRIP$lvl"
      if [ "$eff" -le $((tr - HYS)) ]; then
        # step down to the level the temperature asks for, never below level 1 here
        lvl=$tgt; [ $lvl -lt 1 ] && lvl=1; held=0
      fi
    fi
  fi
  if [ $lvl = 0 ]; then s=0; d=0; else s=1; eval "d=\$DUTY$lvl"; fi
  # write on change, and re-assert when something else (AYN app, lid/screen events) changed it
  read -r cs < $P/state; read -r cd < $P/duty
  if [ "$s" != "$ws" ] || [ "$d" != "$wd" ] || [ "$cs" != "$s" ] || [ "$cd" != "$d" ] || [ $mine = 0 ]; then
    chmod 0644 $P/state $P/duty
    if [ "$s" = 0 ]; then echo 0 > $P/duty; echo 0 > $P/state
    else echo 1 > $P/state; echo "$d" > $P/duty; fi
    ws=$s; wd=$d; mine=1
  fi
  # AYN makes the files writable again on lid/screen events
  tick=$((tick + 1)); [ $((tick % 10)) = 0 ] && chmod 0644 $P/state $P/duty
  sleep 1
done
