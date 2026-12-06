#!/usr/bin/env bash
# Copy juloo.keyboard2_preferences.xml (compact QWERTZ setup) to a rooted device over adb
# and make Unexpected Keyboard the input method.
# Usage: apply.sh [adb serial]
# Requires: Unexpected Keyboard (juloo.keyboard2) installed and opened once, root via su.
# The previous settings are saved to /data/local/tmp/juloo.keyboard2_preferences.xml.bak.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
ADB=(adb)
[ $# -ge 1 ] && ADB=(adb -s "$1")
PKG=juloo.keyboard2
IME=$PKG/.Keyboard2
DIR=/data/user_de/0/$PKG/shared_prefs
FILE=$DIR/$PKG\_preferences.xml

"${ADB[@]}" shell pm path "$PKG" >/dev/null || { echo "$PKG is not installed"; exit 1; }
"${ADB[@]}" push "$HERE/juloo.keyboard2_preferences.xml" /data/local/tmp/uk_prefs.xml >/dev/null
"${ADB[@]}" shell "su -c '
set -e
[ -d /data/user_de/0/$PKG ] || { echo \"open Unexpected Keyboard once first\"; exit 1; }
OWNER=\$(stat -c %u:%g /data/user_de/0/$PKG)
ime enable $IME >/dev/null
am force-stop $PKG
mkdir -p $DIR
[ -f $FILE ] && cp $FILE /data/local/tmp/$PKG\_preferences.xml.bak
cat /data/local/tmp/uk_prefs.xml > $FILE
rm /data/local/tmp/uk_prefs.xml
chown \$OWNER $DIR $FILE
chmod 771 $DIR
chmod 660 $FILE
restorecon -R $DIR
ime set $IME
'"
echo "done: Unexpected Keyboard is the input method; open a text field to load the settings"
