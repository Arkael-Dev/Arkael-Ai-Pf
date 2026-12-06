#!/system/bin/sh
# Arkael Gaming AI — lib.sh
# Pembaca metrik HP + pengaturan. Di-source oleh tune.sh, daemon.sh, api.sh.
# Sengaja tanpa awk/bash-ism supaya jalan di sh bawaan Android (mksh/ash).
DATA_DIR=${DATA_DIR:-/data/adb/arkael_gaming}
SYSFS_ROOT=${SYSFS_ROOT:-}
SETTINGS_FILE="$DATA_DIR/settings"
GAMES_FILE="$DATA_DIR/games.list"

# ---------- Pengaturan ----------
# Nilai bawaan + muat dari file (sekali jalan, tanpa fork per kunci)
load_settings() {
  S_AUTO_GAME=1; S_BOOSTER_RAM=1; S_BOOSTER_KILL=1; S_BOOSTER_DND=0
  S_THERMAL_GUARD=1; S_TEMP_LIMIT=44; S_AUTO_HEMAT=1; S_NOTIF=1
  [ -f "$SETTINGS_FILE" ] || return 0
  while IFS='=' read -r k v || [ -n "$k" ]; do
    v=$(printf '%s' "$v" | tr -d ' \r\t')
    case "$v" in ""|*[!0-9]*) continue ;; esac
    case "$k" in
      auto_game) S_AUTO_GAME=$v ;;
      booster_ram) S_BOOSTER_RAM=$v ;;
      booster_kill) S_BOOSTER_KILL=$v ;;
      booster_dnd) S_BOOSTER_DND=$v ;;
      thermal_guard) S_THERMAL_GUARD=$v ;;
      temp_limit) [ "$v" -ge 38 ] && [ "$v" -le 50 ] && S_TEMP_LIMIT=$v ;;
      auto_hemat) S_AUTO_HEMAT=$v ;;
      notif) S_NOTIF=$v ;;
    esac
  done < "$SETTINGS_FILE"
  [ -f "$DATA_DIR/no_notif" ] && S_NOTIF=0
  return 0
}

# Simpan satu pengaturan (hanya kunci & rentang yang diizinkan)
set_setting() {
  # $1 = kunci, $2 = nilai
  case "$1" in
    auto_game|booster_ram|booster_kill|booster_dnd|thermal_guard|auto_hemat|notif)
      case "$2" in 0|1) ;; *) return 1 ;; esac ;;
    temp_limit)
      case "$2" in ""|*[!0-9]*) return 1 ;; esac
      [ "$2" -ge 38 ] && [ "$2" -le 50 ] || return 1 ;;
    *) return 1 ;;
  esac
  mkdir -p "$DATA_DIR"
  { grep -v "^$1=" "$SETTINGS_FILE" 2>/dev/null; echo "$1=$2"; } > "$SETTINGS_FILE.tmp" 2>/dev/null \
    && mv "$SETTINGS_FILE.tmp" "$SETTINGS_FILE"
  [ "$1" = "notif" ] && [ "$2" = "1" ] && rm -f "$DATA_DIR/no_notif"
  return 0
}

# Validasi nama package Android
valid_pkg() {
  case "$1" in
    ""|*[!A-Za-z0-9_.]*) return 1 ;;
    [!A-Za-z]*) return 1 ;;
    *.*) [ ${#1} -le 150 ] ;;
    *) return 1 ;;
  esac
}

# ---------- Metrik ----------
num_or_zero() { case "$1" in ""|*[!0-9]*) echo 0 ;; *) echo "$1" ;; esac; }

# BAT_LEVEL (%), BAT_TEMP (derajat x10), BAT_CHARGING (0/1)
read_battery() {
  local b="${SYSFS_ROOT}/sys/class/power_supply/battery" st
  BAT_LEVEL=$(num_or_zero "$(cat "$b/capacity" 2>/dev/null)")
  BAT_TEMP=$(num_or_zero "$(cat "$b/temp" 2>/dev/null)")
  [ "$BAT_TEMP" -gt 1500 ] && BAT_TEMP=$((BAT_TEMP / 100))
  st=$(cat "$b/status" 2>/dev/null)
  case "$st" in Charging|Full) BAT_CHARGING=1 ;; *) BAT_CHARGING=0 ;; esac
}

# SOC_TEMP = suhu zona termal tertinggi (derajat x10)
read_soc_temp() {
  local m=0 t
  for t in $(cat ${SYSFS_ROOT}/sys/class/thermal/thermal_zone*/temp 2>/dev/null); do
    case "$t" in ""|*[!0-9]*) continue ;; esac
    [ "$t" -ge 1500 ] && t=$((t / 100))
    if [ "$t" -gt 150 ] && [ "$t" -le 1100 ] && [ "$t" -gt "$m" ]; then m=$t; fi
  done
  SOC_TEMP=$m
}

# RAM_TOTAL_MB, RAM_AVAIL_MB
read_ram() {
  RAM_TOTAL_MB=0; RAM_AVAIL_MB=0
  local k v u
  while read -r k v u; do
    case "$k" in
      MemTotal:) RAM_TOTAL_MB=$(( $(num_or_zero "$v") / 1024 )) ;;
      MemAvailable:) RAM_AVAIL_MB=$(( $(num_or_zero "$v") / 1024 )) ;;
    esac
  done < "${SYSFS_ROOT}/proc/meminfo"
}

PREV_CPU_TOTAL=0; PREV_CPU_IDLE=0
# CPU_FREQS (MHz per cluster, dipisah spasi), CPU_LOAD (%)
read_cpu() {
  CPU_FREQS=""
  local p f
  for p in ${SYSFS_ROOT}/sys/devices/system/cpu/cpufreq/policy*; do
    [ -d "$p" ] || continue
    f=$(num_or_zero "$(cat "$p/scaling_cur_freq" 2>/dev/null)")
    CPU_FREQS="$CPU_FREQS $((f / 1000))"
  done
  CPU_FREQS=${CPU_FREQS# }
  local c u n s i io irq sirq st rest tot idle dt di
  read -r c u n s i io irq sirq st rest < "${SYSFS_ROOT}/proc/stat"
  u=$(num_or_zero "$u"); n=$(num_or_zero "$n"); s=$(num_or_zero "$s"); i=$(num_or_zero "$i")
  io=$(num_or_zero "$io"); irq=$(num_or_zero "$irq"); sirq=$(num_or_zero "$sirq"); st=$(num_or_zero "$st")
  tot=$((u + n + s + i + io + irq + sirq + st)); idle=$((i + io))
  dt=$((tot - PREV_CPU_TOTAL)); di=$((idle - PREV_CPU_IDLE))
  if [ "$PREV_CPU_TOTAL" -gt 0 ] && [ "$dt" -gt 0 ]; then
    CPU_LOAD=$(( (dt - di) * 100 / dt ))
    [ "$CPU_LOAD" -lt 0 ] && CPU_LOAD=0
    [ "$CPU_LOAD" -gt 100 ] && CPU_LOAD=100
  else
    CPU_LOAD=0
  fi
  PREV_CPU_TOTAL=$tot; PREV_CPU_IDLE=$idle
}

# Package aplikasi yang sedang di layar (kosong bila tidak terdeteksi)
fg_pkg() {
  local l p
  l=$(dumpsys window 2>/dev/null | grep -m1 -E 'mCurrentFocus=Window|mFocusedApp=')
  p=$(printf '%s' "$l" | sed -n 's/.*[ {]\([A-Za-z][A-Za-z0-9_]*\(\.[A-Za-z0-9_]*\)\{1,\}\)\/.*/\1/p' | head -1)
  if [ -z "$p" ]; then
    l=$(dumpsys activity activities 2>/dev/null | grep -m1 -E 'topResumedActivity=|ResumedActivity:')
    p=$(printf '%s' "$l" | sed -n 's/.*[ {]\([A-Za-z][A-Za-z0-9_]*\(\.[A-Za-z0-9_]*\)\{1,\}\)\/.*/\1/p' | head -1)
  fi
  valid_pkg "$p" && echo "$p"
  return 0
}

# Escape string satu/multi baris untuk disisipkan di JSON
jesc_ml() {
  local e
  e=$(printf '%s' "$1" | tr '\t' ' ' | tr -d '\000-\010\013-\037' | sed 's/\\/\\\\/g; s/"/\\"/g' \
      | sed -e ':a' -e 'N' -e '$!ba' -e 's/\n/\\n/g')
  case "$e" in
    *"
"*) e=$(printf '%s' "$e" | tr '\n' ' ') ;;
  esac
  printf '%s' "$e"
}
