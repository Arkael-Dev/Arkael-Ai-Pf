#!/system/bin/sh
# Arkael Gaming AI — uninstall.sh (jalan saat modul dihapus)
# Matikan server WebUI dan hapus data modul.
# Catatan: tweak sysfs tidak bertahan setelah reboot bila modul sudah dihapus.
BB=""
for b in /data/adb/magisk/busybox /data/adb/ksu/bin/busybox /data/adb/ap/bin/busybox; do
  [ -x "$b" ] && BB="$b" && break
done
[ -z "$BB" ] && BB=$(command -v busybox 2>/dev/null)
if [ -n "$BB" ]; then
  "$BB" pkill -f "httpd.*127.0.0.1:8765" 2>/dev/null
fi
# Matikan daemon
if [ -f /data/adb/arkael_gaming/daemon.pid ]; then
  kill "$(cat /data/adb/arkael_gaming/daemon.pid)" 2>/dev/null
fi
rm -rf /data/adb/arkael_gaming
