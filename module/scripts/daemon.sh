#!/system/bin/sh
# Arkael Gaming AI — daemon.sh
# Berjalan di latar belakang sejak boot (dimulai oleh service.sh). Tugasnya:
#  1. Deteksi game di layar -> pindah ke profil game (profil AI khusus game bila ada) + booster.
#  2. Thermal guard: turunkan batas CPU bertahap bila HP panas.
#  3. Baterai kritis -> mode hemat otomatis.
#  4. Tulis live.json tiap beberapa detik untuk monitor di WebUI.
# Semua nilai yang ditulis ke sistem lewat fungsi allowlist di tune.sh.
MODDIR=${MODDIR:-$(cd "$(dirname "$0")/.." 2>/dev/null && pwd)}
DATA_DIR=${DATA_DIR:-/data/adb/arkael_gaming}
INTERVAL=${INTERVAL:-3}
. "$MODDIR/scripts/tune.sh"

mkdir -p "$DATA_DIR"
PIDF="$DATA_DIR/daemon.pid"
LIVE="$DATA_DIR/live.json"

# Hanya satu daemon yang boleh jalan
if [ -f "$PIDF" ]; then
  OLD=$(cat "$PIDF" 2>/dev/null)
  if [ -n "$OLD" ] && [ "$OLD" != "$$" ] && grep -q "daemon.sh" "/proc/$OLD/cmdline" 2>/dev/null; then
    exit 0
  fi
fi
echo $$ > "$PIDF"
trap 'rm -f "$PIDF"; exit 0' INT TERM

FG=""; IN_GAME=0; WAS_GAME=0; LEVEL=0; TICK=0; LAST_APPLY=0
LAST_KEY=""; EFF_MODE="seimbang"; ZEN_PREV=""; DND_BY_US=0; GPU_MHZ=0

read_gpu() {
  GPU_MHZ=0
  local f v
  f=$(find_gpu_file cur_freq) || return 0
  v=$(num_or_zero "$(cat "$f" 2>/dev/null)")
  if [ "$v" -gt 1000000 ]; then GPU_MHZ=$((v / 1000000)); else GPU_MHZ=$((v / 1000)); fi
}

boost_on() {
  log "booster: game $FG"
  if [ "$S_BOOSTER_RAM" = 1 ]; then
    sync
    w "${SYSFS_ROOT}/proc/sys/vm/drop_caches" 3
  fi
  if [ "$S_BOOSTER_KILL" = 1 ]; then
    am kill-all >/dev/null 2>&1
  fi
  if [ "$S_BOOSTER_DND" = 1 ] && command -v cmd >/dev/null 2>&1; then
    ZEN_PREV=$(settings get global zen_mode 2>/dev/null)
    if [ "$ZEN_PREV" = "0" ]; then
      cmd notification set_dnd priority >/dev/null 2>&1 && DND_BY_US=1
    fi
  fi
}

boost_off() {
  if [ "$DND_BY_US" = 1 ]; then
    cmd notification set_dnd off >/dev/null 2>&1
    DND_BY_US=0
  fi
}

# Terapkan profil sesuai keadaan sekarang
apply_state() {
  local prof
  if [ "$IN_GAME" = 1 ]; then
    if [ -s "$DATA_DIR/gprofile_$FG" ]; then
      prof="$DATA_DIR/gprofile_$FG"
    else
      ensure_profile performa
      prof="$DATA_DIR/profile_performa"
    fi
  else
    ensure_profile "$EFF_MODE"
    prof="$DATA_DIR/profile_$EFF_MODE"
  fi
  apply_profile "$prof"
  if [ "$LEVEL" -gt 0 ]; then
    local base=${APPLIED_MAX:-0} cap floor
    [ "$base" -le 0 ] && base=$CPU_MAX
    if [ "$base" -gt 0 ]; then
      cap=$((base * (100 - 10 * LEVEL) / 100))
      floor=$((CPU_MAX * 55 / 100))
      [ "$cap" -lt "$floor" ] && cap=$floor
      [ "$cap" -lt "$CPU_MIN" ] && cap=$CPU_MIN
      apply_cpu_freq min "$CPU_MIN"
      apply_cpu_freq max "$cap"
      log "thermal guard level=$LEVEL cpu_max=$cap"
    fi
  fi
  LAST_APPLY=$TICK
}

write_live() {
  local now
  now=$(date +%s)
  {
    printf '{"ts": %s, "battery": %s, "bat_temp": %s, "charging": %s, "soc_temp": %s, ' \
      "$now" "$BAT_LEVEL" "$BAT_TEMP" "$BAT_CHARGING" "$SOC_TEMP"
    printf '"ram_total": %s, "ram_avail": %s, "cpu_load": %s, "cpu_mhz": [%s], "gpu_mhz": %s, ' \
      "$RAM_TOTAL_MB" "$RAM_AVAIL_MB" "$CPU_LOAD" "$(printf '%s' "$CPU_FREQS" | tr ' ' ',')" "$GPU_MHZ"
    printf '"fg": "%s", "in_game": %s, "eff_mode": "%s", "thermal_level": %s, "temp_limit": %s, "guard": %s}' \
      "$FG" "$IN_GAME" "$EFF_MODE" "$LEVEL" "$S_TEMP_LIMIT" "$S_THERMAL_GUARD"
  } > "$LIVE.tmp" 2>/dev/null && mv "$LIVE.tmp" "$LIVE"
}

load_specs
log "daemon mulai (pid $$)"

while :; do
  TICK=$((TICK + 1))
  load_settings
  read_battery; read_soc_temp; read_ram; read_cpu; read_gpu
  MODE=$(get_mode)

  # --- Game di layar? ---
  IN_GAME=0
  if [ "$S_AUTO_GAME" = 1 ] && [ -s "$GAMES_FILE" ]; then
    P=$(fg_pkg)
    [ -n "$P" ] && FG=$P
    if [ -n "$FG" ] && grep -qx "$FG" "$GAMES_FILE" 2>/dev/null; then IN_GAME=1; fi
  fi

  # --- Mode efektif (baterai kritis -> hemat) ---
  EFF_MODE=$MODE
  if [ "$S_AUTO_HEMAT" = 1 ] && [ "$IN_GAME" = 0 ] && [ "$BAT_CHARGING" = 0 ] \
     && [ "$BAT_LEVEL" -gt 0 ] && [ "$BAT_LEVEL" -le 15 ]; then
    EFF_MODE=hemat
  fi

  # --- Thermal guard (tiap 2 siklus) ---
  if [ "$S_THERMAL_GUARD" = 1 ]; then
    if [ $((TICK % 2)) -eq 0 ]; then
      LIMIT10=$((S_TEMP_LIMIT * 10))
      if [ "$BAT_TEMP" -ge "$LIMIT10" ] || [ "$SOC_TEMP" -ge 900 ]; then
        [ "$LEVEL" -lt 3 ] && LEVEL=$((LEVEL + 1))
      elif [ "$BAT_TEMP" -le $((LIMIT10 - 30)) ] && [ "$SOC_TEMP" -lt 800 ]; then
        [ "$LEVEL" -gt 0 ] && LEVEL=$((LEVEL - 1))
      fi
    fi
  else
    LEVEL=0
  fi

  # --- Terapkan bila keadaan berubah (atau segarkan berkala saat main) ---
  KEY="$EFF_MODE|$IN_GAME|$FG|$LEVEL"
  [ "$IN_GAME" = 0 ] && KEY="$EFF_MODE|0||$LEVEL"
  if [ "$KEY" != "$LAST_KEY" ]; then
    if [ "$IN_GAME" = 1 ] && [ "$WAS_GAME" = 0 ]; then
      boost_on
      notify_msg "Game Mode aktif: $FG"
    elif [ "$IN_GAME" = 0 ] && [ "$WAS_GAME" = 1 ]; then
      boost_off
      notify_msg "Game Mode selesai, kembali ke mode $EFF_MODE"
    elif [ "$LEVEL" -gt 0 ] && [ "${LAST_LEVEL:-0}" -eq 0 ]; then
      notify_msg "HP panas ($((BAT_TEMP / 10)) C), performa dikurangi sementara"
    fi
    apply_state
    LAST_KEY=$KEY
    WAS_GAME=$IN_GAME
    LAST_LEVEL=$LEVEL
    log "state: mode=$EFF_MODE game=$IN_GAME fg=$FG level=$LEVEL"
  elif [ "$IN_GAME" = 1 ] && [ $((TICK - LAST_APPLY)) -ge 15 ]; then
    apply_state
  fi

  write_live
  [ -n "$DAEMON_ONCE" ] && break
  sleep "$INTERVAL"
done
