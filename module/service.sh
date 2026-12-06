#!/system/bin/sh
# Arkael Gaming AI — service.sh (jalan saat boot, late_start)
# Terapkan profil tuning terakhir, lalu jalankan server WebUI lokal.
MODDIR=${MODDIR:-${0%/*}}
DATA_DIR=/data/adb/arkael_gaming
TUNE="$MODDIR/scripts/tune.sh"
LOG="$DATA_DIR/service.log"
mkdir -p "$DATA_DIR"
# Terapkan profil terakhir. Bila token Gemini ada tapi belum pernah ada
# profil, tune.sh akan memanggil Gemini sekali untuk membuat profil.
if [ -f "$TUNE" ]; then
  sh "$TUNE" >> "$LOG" 2>&1
fi
# Server WebUI (busybox httpd, hanya 127.0.0.1 port 8765)
BB=""
for b in /data/adb/magisk/busybox /data/adb/ksu/bin/busybox /data/adb/ap/bin/busybox; do
  [ -x "$b" ] && BB="$b" && break
done
[ -z "$BB" ] && BB=$(command -v busybox 2>/dev/null)
if [ -n "$BB" ] && [ -d "$MODDIR/webroot" ]; then
  # Matikan server lama bila masih jalan
  "$BB" pkill -f "httpd.*127.0.0.1:8765" 2>/dev/null
  "$BB" httpd -p 127.0.0.1:8765 -h "$MODDIR/webroot" >> "$LOG" 2>&1
  echo "$(date '+%Y-%m-%d %H:%M:%S') webui httpd jalan di 127.0.0.1:8765" >> "$LOG"
else
  echo "$(date '+%Y-%m-%d %H:%M:%S') webui httpd tidak jalan (busybox/webroot tidak ada)" >> "$LOG"
fi

# Daemon latar belakang: auto profil game, thermal guard, booster, data live untuk WebUI
DAEMON="$MODDIR/scripts/daemon.sh"
if [ -f "$DAEMON" ]; then
  chmod 755 "$DAEMON" 2>/dev/null
  nohup sh "$DAEMON" >> "$LOG" 2>&1 &
  echo "$(date '+%Y-%m-%d %H:%M:%S') daemon dijalankan" >> "$LOG"
fi
