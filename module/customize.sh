#!/system/bin/sh
# Arkael Gaming AI — customize.sh (jalan saat instalasi)
# Deteksi perangkat dan siapkan direktori data.
# Di-source oleh update-binary; MODPATH dan ui_print sudah tersedia.
MODPATH=${MODPATH:-${0%/*}}
DATA_DIR=/data/adb/arkael_gaming
ui_print "- Arkael Gaming AI: mendeteksi perangkat..."
mkdir -p "$DATA_DIR"
# --- Deteksi perangkat ---
MODEL=$(getprop ro.product.model 2>/dev/null)
[ -z "$MODEL" ] && MODEL="unknown"
SOC=$(getprop ro.board.platform 2>/dev/null)
[ -z "$SOC" ] && SOC=$(getprop ro.hardware 2>/dev/null)
[ -z "$SOC" ] && SOC=$(grep -m1 -i "hardware" /proc/cpuinfo 2>/dev/null | cut -d: -f2 | tr -d ' ')
[ -z "$SOC" ] && SOC="unknown"
ANDROID=$(getprop ro.build.version.release 2>/dev/null)
[ -z "$ANDROID" ] && ANDROID="unknown"
SDK=$(getprop ro.build.version.sdk 2>/dev/null)
[ -z "$SDK" ] && SDK="0"
CORES=$(ls -d /sys/devices/system/cpu/cpu[0-9]* 2>/dev/null | wc -l)
[ "$CORES" -eq 0 ] && CORES=$(nproc 2>/dev/null || echo 0)
MEM_KB=$(grep MemTotal /proc/meminfo 2>/dev/null | awk '{print $2}')
[ -z "$MEM_KB" ] && MEM_KB=0
RAM_GB=$((MEM_KB / 1024 / 1024))
GPU=$(getprop ro.hardware.egl 2>/dev/null)
[ -z "$GPU" ] && GPU="unknown"
# Governor yang tersedia (dari policy pertama yang ada)
GOVS=""
for p in /sys/devices/system/cpu/cpufreq/policy*; do
  if [ -f "$p/scaling_available_governors" ]; then GOVS=$(cat "$p/scaling_available_governors"); break; fi
done
CPU_MIN=$(cat /sys/devices/system/cpu/cpu0/cpufreq/cpuinfo_min_freq 2>/dev/null)
CPU_MAX=$(cat /sys/devices/system/cpu/cpu0/cpufreq/cpuinfo_max_freq 2>/dev/null)
[ -z "$CPU_MIN" ] && CPU_MIN=0
[ -z "$CPU_MAX" ] && CPU_MAX=0
# --- Tulis device.json ---
{
  echo "{"
  echo "  \"model\": \"$MODEL\","
  echo "  \"soc\": \"$SOC\","
  echo "  \"ram_gb\": $RAM_GB,"
  echo "  \"android\": \"$ANDROID\","
  echo "  \"sdk\": \"$SDK\","
  echo "  \"cores\": $CORES,"
  echo "  \"gpu\": \"$GPU\","
  echo "  \"governors\": \"$GOVS\","
  echo "  \"cpu_min_freq\": $CPU_MIN,"
  echo "  \"cpu_max_freq\": $CPU_MAX"
  echo "}"
} > "$DATA_DIR/device.json"
chmod 644 "$DATA_DIR/device.json"
# Mode default bila belum ada (jangan timpa mode lama saat update modul)
[ -f "$DATA_DIR/mode" ] || echo "seimbang" > "$DATA_DIR/mode"
# Hak akses skrip
chmod 755 "$MODPATH/scripts/tune.sh" "$MODPATH/scripts/daemon.sh" "$MODPATH/scripts/lib.sh" "$MODPATH/service.sh" "$MODPATH/action.sh" "$MODPATH/uninstall.sh" 2>/dev/null
chmod 755 "$MODPATH/webroot/cgi-bin/api.sh" 2>/dev/null
chmod 644 "$MODPATH/res/ic_gamepad.png" 2>/dev/null
ui_print "- Perangkat: $MODEL ($SOC, RAM ${RAM_GB}GB, Android $ANDROID)"
ui_print "- Buka WebUI modul untuk pilih mode (AI Arkael, gratis tanpa token)"
