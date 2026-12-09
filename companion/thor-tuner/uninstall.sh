#!/system/bin/sh
# Settings are runtime only and reset on reboot (lmkd protection lives in device_config: remove
# it); remove config and log.
sh "${0%/*}/lmkd.sh" off >/dev/null 2>&1
rm -f /data/adb/thor-tuner.conf /data/adb/thor-tuner.log
