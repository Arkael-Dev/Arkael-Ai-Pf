#!/system/bin/sh
# Arkael Gaming AI — action.sh (tombol Action di Magisk / KernelSU)
# Jalankan tuning ulang sekarang (pakai Arkael AI, gratis tanpa token).
MODDIR=${MODDIR:-${0%/*}}
ui_print() { echo "$1"; }
ui_print "Arkael Gaming AI: tuning ulang..."
sh "$MODDIR/scripts/tune.sh" force
ui_print "Selesai. Log: /data/adb/arkael_gaming/tune.log"
