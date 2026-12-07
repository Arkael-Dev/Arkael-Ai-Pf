#!/system/bin/sh
# Arkael Gaming AI — tuning engine
# Dipanggil oleh service.sh (boot), action.sh, dan CGI (WebUI).
# Profil disimpan per mode di /data/adb/arkael_gaming/profile_<mode>.
# Sumber profil: arkael (Arkael AI, gratis tanpa token) atau default (profil bawaan).
#
# KEAMANAN: output Arkael AI TIDAK pernah dieksekusi. Hanya baris KEY=VALUE
# yang lolos allowlist + rentang nilai yang diterapkan, dan hanya ke path
# sysfs/proc yang benar-benar ada di perangkat.
DATA_DIR=${DATA_DIR:-/data/adb/arkael_gaming}
MODDIR=${MODDIR:-$(cd "$(dirname "$0")/.." 2>/dev/null && pwd)}
. "$MODDIR/scripts/lib.sh"
SYSFS_ROOT=${SYSFS_ROOT:-}
LOG="$DATA_DIR/tune.log"
MODE_FILE="$DATA_DIR/mode"
DEVICE_JSON="$DATA_DIR/device.json"
WEBROOT="$MODDIR/webroot"
APPLIED=""
GOVS=""; CPU_MIN=0; CPU_MAX=0; GPU_MAX=0; RAM_GB=0; SOC="unknown"; MODEL="unknown"; ANDROID="unknown"; CORES=0; GPU="unknown"

log() { echo "$(date '+%Y-%m-%d %H:%M:%S') $*" >> "$LOG" 2>/dev/null; }
now_iso() { date '+%Y-%m-%d %H:%M:%S'; }

json_escape() { printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'; }

# Ambil nilai dari device.json (string atau angka, tanpa kutip)
jget() {
  sed -n "s/.*\"$2\": *\"*\([^\",}]*\)\"*.*/\1/p" "$1" 2>/dev/null | head -1
}

get_mode() {
  if [ -f "$MODE_FILE" ]; then
    m=$(tr -d ' \n\r\t' < "$MODE_FILE" 2>/dev/null)
    case "$m" in performa|seimbang|hemat) echo "$m"; return 0;; esac
  fi
  echo "seimbang"
}

load_specs() {
  MODEL="unknown"; SOC="unknown"; RAM_GB=0; ANDROID="unknown"
  GOVS=""; CPU_MIN=0; CPU_MAX=0; GPU_MAX=0; CORES=0; GPU="unknown"
  if [ -f "$DEVICE_JSON" ]; then
    MODEL=$(jget "$DEVICE_JSON" model)
    SOC=$(jget "$DEVICE_JSON" soc)
    RAM_GB=$(jget "$DEVICE_JSON" ram_gb)
    ANDROID=$(jget "$DEVICE_JSON" android)
    GOVS=$(jget "$DEVICE_JSON" governors)
    CPU_MIN=$(jget "$DEVICE_JSON" cpu_min_freq)
    CPU_MAX=$(jget "$DEVICE_JSON" cpu_max_freq)
    GPU=$(jget "$DEVICE_JSON" gpu)
    CORES=$(jget "$DEVICE_JSON" cores)
  fi
  [ -z "$MODEL" ] && MODEL="unknown"
  [ -z "$SOC" ] && SOC="unknown"
  [ -z "$ANDROID" ] && ANDROID="unknown"
  [ -z "$GPU" ] && GPU="unknown"
  # Sanitasi angka (bila device.json rusak/aneh)
  case "$RAM_GB" in *[!0-9]*|"") RAM_GB=0;; esac
  case "$CPU_MIN" in *[!0-9]*|"") CPU_MIN=0;; esac
  case "$CPU_MAX" in *[!0-9]*|"") CPU_MAX=0;; esac
  case "$CORES" in *[!0-9]*|"") CORES=0;; esac
  # Fallback live bila device.json tidak ada / tidak lengkap
  if [ "$RAM_GB" = "0" ]; then
    MEM_KB=$(grep MemTotal /proc/meminfo 2>/dev/null | awk '{print $2}')
    case "$MEM_KB" in *[!0-9]*|"") ;; *) RAM_GB=$((MEM_KB / 1024 / 1024));; esac
  fi
  if [ -z "$GOVS" ]; then
    for p in ${SYSFS_ROOT}/sys/devices/system/cpu/cpufreq/policy*; do
      [ -f "$p/scaling_available_governors" ] && { GOVS=$(cat "$p/scaling_available_governors"); break; }
    done
  fi
  if [ "$CPU_MAX" = "0" ]; then
    CPU_MAX=$(cat ${SYSFS_ROOT}/sys/devices/system/cpu/cpu0/cpufreq/cpuinfo_max_freq 2>/dev/null)
    case "$CPU_MAX" in *[!0-9]*|"") CPU_MAX=0;; esac
  fi
  if [ "$CPU_MIN" = "0" ]; then
    CPU_MIN=$(cat ${SYSFS_ROOT}/sys/devices/system/cpu/cpu0/cpufreq/cpuinfo_min_freq 2>/dev/null)
    case "$CPU_MIN" in *[!0-9]*|"") CPU_MIN=0;; esac
  fi
  if [ "$CORES" = "0" ]; then
    CORES=$(ls -d ${SYSFS_ROOT}/sys/devices/system/cpu/cpu[0-9]* 2>/dev/null | wc -l)
    case "$CORES" in *[!0-9]*|"") CORES=0;; esac
  fi
  # Batas frekuensi GPU dari available_frequencies (nilai tertinggi)
  af=$(find_gpu_file available_frequencies)
  if [ -n "$af" ]; then
    GPU_MAX=$(tr ' ' '\n' < "$af" 2>/dev/null | sort -n | tail -1)
    case "$GPU_MAX" in *[!0-9]*|"") GPU_MAX=0;; esac
  fi
}

# Tulis ke satu file sysfs/proc hanya bila file-nya ada
w() {
  if [ -f "$1" ]; then
    echo "$2" > "$1" 2>/dev/null && return 0
  fi
  return 1
}

# Cari file GPU (kgsl/Adreno atau Mali) — kembalikan path pertama yang ada
find_gpu_file() {
  for d in ${SYSFS_ROOT}/sys/class/kgsl/kgsl-3d0/devfreq \
           ${SYSFS_ROOT}/sys/devices/platform/*.gpu/devfreq \
           ${SYSFS_ROOT}/sys/devices/platform/soc/*.gpu/devfreq \
           ${SYSFS_ROOT}/sys/devices/platform/*mali*/devfreq; do
    [ -f "$d/$1" ] && { echo "$d/$1"; return 0; }
  done
  return 1
}

pick_governor() {
  # $1 = daftar prioritas dipisah spasi; kembalikan yang pertama tersedia
  for g in $1; do
    case " $GOVS " in *" $g "*) echo "$g"; return 0;; esac
  done
  return 1
}

# Profil bawaan (tanpa token): tier RAM + penyesuaian mode
default_profile() {
  # $1 = file output
  case "$MODE" in
    performa) PREF="performance schedutil interactive ondemand" ;;
    hemat) PREF="powersave schedutil conservative ondemand" ;;
    *) PREF="schedutil interactive ondemand performance" ;;
  esac
  GOV=$(pick_governor "$PREF")
  MAXF=0; MINF=0
  if [ -n "$CPU_MAX" ] && [ "$CPU_MAX" -gt 0 ]; then
    case "$MODE" in
      performa) MAXF=$CPU_MAX; MINF=$((CPU_MAX / 2)) ;;
      hemat) MAXF=$((CPU_MAX * 70 / 100)); MINF=$CPU_MIN ;;
      *) MAXF=$((CPU_MAX * 90 / 100)); MINF=$((CPU_MAX / 4)) ;;
    esac
    [ "$MINF" -lt "$CPU_MIN" ] && MINF=$CPU_MIN
    [ "$MINF" -gt "$MAXF" ] && MINF=$MAXF
  fi
  if [ "$RAM_GB" -le 4 ]; then SW=60; DR=20; RA=1024;
  elif [ "$RAM_GB" -le 8 ]; then SW=40; DR=15; RA=2048;
  else SW=20; DR=10; RA=4096; fi
  {
    [ -n "$GOV" ] && echo "cpu_governor=$GOV"
    [ "$MAXF" -gt 0 ] && echo "cpu_max_freq=$MAXF"
    [ "$MINF" -gt 0 ] && echo "cpu_min_freq=$MINF"
    echo "swappiness=$SW"
    echo "dirty_ratio=$DR"
    echo "read_ahead_kb=$RA"
  } > "$1"
}

# Ambil field choices[0].message.content dari JSON mentah Arkael AI -> teks polos
extract_content() {
  # $1 = file JSON mentah, $2 = file teks keluar
  grep -oE '"content": *"([^"\\]|\\.)*"' "$1" 2>/dev/null | head -1 | sed 's/^"content": *"//; s/"$//' > "$2.raw"
  sed -e 's/\\n/\n/g' -e 's/\\"/"/g' -e 's/\\\\/\\/g' "$2.raw" > "$2" 2>/dev/null
  rm -f "$2.raw"
  [ -s "$2" ]
}

# Validasi balasan Arkael AI -> hanya baris KEY=VALUE yang lolos allowlist
# dan rentang nilai yang ditulis ke file profil. TIDAK ada eval di sini.
parse_profile() {
  # $1 = file teks balasan, $2 = file profil keluar
  [ -f "$1" ] || return 1
  : > "$2"
  while IFS= read -r line || [ -n "$line" ]; do
    line=$(printf '%s' "$line" | tr -d '\r' | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')
    [ -z "$line" ] && continue
    case "$line" in
      '```'*) continue ;;
      *'='*) ;;
      *) continue ;;
    esac
    k=${line%%=*}
    v=${line#*=}
    [ -z "$k" ] || [ -z "$v" ] && continue
    case "$k" in
      cpu_governor|cpu_max_freq|cpu_min_freq|gpu_governor|gpu_max_freq|swappiness|dirty_ratio|read_ahead_kb) ;;
      *) continue ;;
    esac
    case "$k" in
      cpu_governor|gpu_governor)
        case "$v" in *[!a-z0-9_-]*) continue ;; esac
        # cpu_governor harus ada di daftar perangkat (bila daftar diketahui)
        if [ "$k" = "cpu_governor" ] && [ -n "$GOVS" ]; then
          case " $GOVS " in *" $v "*) ;; *) continue ;; esac
        fi
        ;;
      *)
        case "$v" in *[!0-9]*) continue ;; esac
        case "$k" in
          swappiness|dirty_ratio)
            [ "$v" -gt 100 ] && continue
            ;;
          read_ahead_kb)
            [ "$v" -lt 128 ] || [ "$v" -gt 4096 ] && continue
            ;;
          cpu_max_freq|cpu_min_freq)
            if [ -n "$CPU_MIN" ] && [ "$CPU_MIN" -gt 0 ] && [ -n "$CPU_MAX" ] && [ "$CPU_MAX" -gt 0 ]; then
              [ "$v" -lt "$CPU_MIN" ] || [ "$v" -gt "$CPU_MAX" ] && continue
            fi
            ;;
          gpu_max_freq)
            if [ -n "$GPU_MAX" ] && [ "$GPU_MAX" -gt 0 ]; then
              [ "$v" -gt "$GPU_MAX" ] && continue
            fi
            ;;
        esac
        ;;
    esac
    echo "$k=$v" >> "$2"
  done < "$1"
  return 0
}

# Kirim prompt ke Arkael AI (gratis, tanpa token).
# Endpoint OpenAI-compatible, model arkael-ai.
# $1 = teks prompt, $2 = file untuk JSON balasan mentah. Return 0 bila ada balasan berisi content.
ARKAEL_URL="https://arkaelcliper.us.ci/v1/chat/completions"
arkael_request() {
  local ESC BODY ERR RC SZ
  ESC=$(jesc_ml "$1")
  BODY="{\"model\":\"arkael-ai\",\"messages\":[{\"role\":\"user\",\"content\":\"$ESC\"}]}"
  : > "$2"
  RC=0
  if command -v curl >/dev/null 2>&1; then
    curl -sS --max-time 120 -H "Authorization: Bearer ARKAEL-GRATIS" -H "Content-Type: application/json" -d "$BODY" "$ARKAEL_URL" -o "$2" 2>/dev/null; RC=$?
  elif command -v wget >/dev/null 2>&1; then
    wget -q --timeout=120 --header="Authorization: Bearer ARKAEL-GRATIS" --header="Content-Type: application/json" --post-data="$BODY" -O "$2" "$ARKAEL_URL" 2>/dev/null; RC=$?
  else
    log "arkael gagal: curl/wget tidak ada"
    return 1
  fi
  if grep -q '"content":' "$2" 2>/dev/null; then log "arkael ok"; return 0; fi
  SZ=$(wc -c < "$2" 2>/dev/null || echo 0)
  ERR=$(grep -o '"message": "[^"]*"' "$2" 2>/dev/null | head -1 | cut -c1-160)
  log "arkael gagal rc=$RC bytes=$SZ ${ERR}"
  return 1
}

# Panggil Arkael AI untuk profil tuning mode $1; hasil teks polos ke file $2.
ai_call() {
  local PROMPT RESP
  PROMPT="Kamu adalah tuner gaming Android. Perangkat: SoC $SOC, RAM ${RAM_GB}GB, CPU $CORES core, governor tersedia: $GOVS, frekuensi CPU $CPU_MIN-$CPU_MAX, GPU $GPU, mode $MODE. Buat profil tuning gaming. Balas HANYA baris KEY=VALUE, tanpa markdown, tanpa penjelasan, tanpa teks lain. Kunci yang boleh dipakai: cpu_governor, cpu_max_freq, cpu_min_freq, gpu_governor, gpu_max_freq, swappiness, dirty_ratio, read_ahead_kb. cpu_max_freq dan cpu_min_freq harus di antara $CPU_MIN dan $CPU_MAX. swappiness dan dirty_ratio 0-100. read_ahead_kb 128-4096."
  RESP=$(mktemp "${TMPDIR:-/tmp}/arkael-resp.XXXXXX" 2>/dev/null) || RESP="/tmp/arkael-resp.$$"
  if ! arkael_request "$PROMPT" "$RESP"; then rm -f "$RESP"; return 1; fi
  extract_content "$RESP" "$2"
  local rc=$?
  rm -f "$RESP"
  return $rc
}

apply_cpu_freq() {
  # $1 = max|min, $2 = nilai. Return 0 bila minimal satu policy berhasil.
  local ok=1
  for p in ${SYSFS_ROOT}/sys/devices/system/cpu/cpufreq/policy*; do
    [ -d "$p" ] || continue
    if [ "$1" = "max" ]; then f="$p/scaling_max_freq"; else f="$p/scaling_min_freq"; fi
    if w "$f" "$2"; then ok=0; fi
  done
  return $ok
}

apply_cpu_gov() {
  # $1 = governor; hanya bila ada di daftar tersedia perangkat
  case " $GOVS " in *" $1 "*) ;; *) return 1;; esac
  local ok=1
  for p in ${SYSFS_ROOT}/sys/devices/system/cpu/cpufreq/policy*; do
    [ -d "$p" ] || continue
    if w "$p/scaling_governor" "$1"; then ok=0; fi
  done
  return $ok
}

apply_gpu() {
  # $1 = gov|maxfreq, $2 = nilai
  local f ok=1
  if [ "$1" = "gov" ]; then
    f=$(find_gpu_file governor) || return 1
    ag=$(find_gpu_file available_governors)
    if [ -n "$ag" ]; then
      case " $(cat "$ag" 2>/dev/null) " in *" $2 "*) ;; *) return 1;; esac
    fi
    w "$f" "$2" && ok=0
  else
    f=$(find_gpu_file max_freq) || return 1
    if [ -n "$GPU_MAX" ] && [ "$GPU_MAX" -gt 0 ] && [ "$2" -gt "$GPU_MAX" ]; then
      w "$f" "$GPU_MAX" && ok=0
    else
      w "$f" "$2" && ok=0
    fi
  fi
  return $ok
}

apply_readahead() {
  # $1 = nilai KB; terapkan ke semua block device yang ada
  local ok=1
  for b in ${SYSFS_ROOT}/sys/block/mmcblk0 ${SYSFS_ROOT}/sys/block/sda ${SYSFS_ROOT}/sys/block/nvme0n1; do
    [ -f "$b/queue/read_ahead_kb" ] && { w "$b/queue/read_ahead_kb" "$1" && ok=0; }
  done
  return $ok
}

# Terapkan file profil (urutan tetap: max, min, governor, gpu, vm)
apply_profile() {
  # $1 = file profil
  APPLIED=""
  APPLIED_MAX=0
  for k in cpu_max_freq cpu_min_freq cpu_governor gpu_governor gpu_max_freq swappiness dirty_ratio read_ahead_kb; do
    v=$(grep "^$k=" "$1" 2>/dev/null | tail -1 | cut -d= -f2-)
    [ -z "$v" ] && continue
    case "$k" in
      cpu_max_freq)
        [ -n "$CPU_MAX" ] && [ "$CPU_MAX" -gt 0 ] && [ "$v" -gt "$CPU_MAX" ] && v=$CPU_MAX
        [ -n "$CPU_MIN" ] && [ "$CPU_MIN" -gt 0 ] && [ "$v" -lt "$CPU_MIN" ] && v=$CPU_MIN
        if apply_cpu_freq max "$v"; then APPLIED="$APPLIED $k=$v"; APPLIED_MAX=$v; fi
        ;;
      cpu_min_freq)
        [ -n "$CPU_MAX" ] && [ "$CPU_MAX" -gt 0 ] && [ "$v" -gt "$CPU_MAX" ] && v=$CPU_MAX
        [ -n "$CPU_MIN" ] && [ "$CPU_MIN" -gt 0 ] && [ "$v" -lt "$CPU_MIN" ] && v=$CPU_MIN
        [ "$APPLIED_MAX" -gt 0 ] && [ "$v" -gt "$APPLIED_MAX" ] && v=$APPLIED_MAX
        if apply_cpu_freq min "$v"; then APPLIED="$APPLIED $k=$v"; fi
        ;;
      cpu_governor)
        if apply_cpu_gov "$v"; then APPLIED="$APPLIED $k=$v"; fi
        ;;
      gpu_governor)
        if apply_gpu gov "$v"; then APPLIED="$APPLIED $k=$v"; fi
        ;;
      gpu_max_freq)
        if apply_gpu maxfreq "$v"; then APPLIED="$APPLIED $k=$v"; fi
        ;;
      swappiness)
        if w "${SYSFS_ROOT}/proc/sys/vm/swappiness" "$v"; then APPLIED="$APPLIED $k=$v"; fi
        ;;
      dirty_ratio)
        if w "${SYSFS_ROOT}/proc/sys/vm/dirty_ratio" "$v"; then APPLIED="$APPLIED $k=$v"; fi
        ;;
      read_ahead_kb)
        if apply_readahead "$v"; then APPLIED="$APPLIED $k=$v"; fi
        ;;
    esac
  done
  APPLIED=$(echo "$APPLIED" | sed 's/^ *//')
}

write_status() {
  # $1 = mode, $2 = source (arkael/default)
  # Tulis ke file sementara lalu pindah atomik, supaya WebUI tidak pernah
  # membaca status.json yang kosong/setengah tertulis saat dua tune jalan bersamaan.
  mkdir -p "$WEBROOT" 2>/dev/null
  local applied_json="" first=1
  for kv in $APPLIED; do
    k=${kv%%=*}; v=${kv#*=}
    if [ $first -eq 1 ]; then first=0; else applied_json="$applied_json, "; fi
    applied_json="$applied_json\"$k\": \"$v\""
  done
  {
    echo "{"
    echo "  \"device\": \"$(json_escape "$MODEL")\","
    echo "  \"soc\": \"$(json_escape "$SOC")\","
    echo "  \"ram_gb\": ${RAM_GB:-0},"
    echo "  \"android\": \"$(json_escape "$ANDROID")\","
    echo "  \"mode\": \"$1\","
    echo "  \"source\": \"$2\","
    echo "  \"last_tune\": \"$(now_iso)\","
    echo "  \"ai\": \"arkael\","
    echo "  \"applied\": { $applied_json }"
    echo "}"
  } > "$WEBROOT/status.json.tmp" 2>/dev/null || { log "status.json gagal ditulis"; return 1; }
  mv "$WEBROOT/status.json.tmp" "$WEBROOT/status.json" 2>/dev/null || log "status.json gagal dipindah"
}

# Notifikasi kecil dengan ikon gamepad monokrom (ikon sistem otomatis diwarnai).
# Bisa dimatikan dari tab Setelan di WebUI.
notify_msg() {
  # $1 = teks notifikasi
  load_settings
  [ "$S_NOTIF" = "1" ] || return 0
  command -v cmd >/dev/null 2>&1 || return 0
  local msg="$1"
  local icon="$MODDIR/res/ic_gamepad.png"
  (
    # Tunggu sistem siap (maks ~90 detik) supaya notifikasi saat boot tidak gagal
    n=0
    while [ "$(getprop sys.boot_completed 2>/dev/null)" != "1" ] && [ $n -lt 45 ]; do
      sleep 2; n=$((n + 1))
    done
    if [ -f "$icon" ]; then
      cmd notification post -i "file://$icon" -t "Arkael Gaming AI" arkael_gaming "$msg" >/dev/null 2>&1 \
        || cmd notification post -t "Arkael Gaming AI" arkael_gaming "$msg" >/dev/null 2>&1
    else
      cmd notification post -t "Arkael Gaming AI" arkael_gaming "$msg" >/dev/null 2>&1
    fi
  ) >/dev/null 2>&1 &
}

notify() { notify_msg "Mode $1 aktif, profil $2"; }

# Pastikan file profil bawaan untuk mode $1 ada (hemat|seimbang|performa)
ensure_profile() {
  local f="$DATA_DIR/profile_$1" old="$MODE"
  [ -s "$f" ] && return 0
  MODE=$1
  default_profile "$f"
  echo default > "$f.source"
  MODE=$old
}

# Profil khusus satu game (Arkael AI, kalau gagal profil performa bawaan)
cmd_game() {
  local pkg="$1" out RESP SRC note old="$MODE"
  valid_pkg "$pkg" || { log "game: package tidak valid"; return 1; }
  mkdir -p "$DATA_DIR"
  load_specs
  MODE=performa
  out="$DATA_DIR/gprofile_$pkg"
  SRC=default; note=""
  local PROMPT="Kamu adalah tuner gaming Android. Game: $pkg (nama package; tebak game apa, genre, dan apakah lebih berat di CPU atau GPU). Perangkat: SoC $SOC, RAM ${RAM_GB}GB, CPU $CORES core, governor tersedia: $GOVS, frekuensi CPU $CPU_MIN-$CPU_MAX, GPU $GPU. Buat profil tuning khusus game ini untuk performa stabil. Baris pertama: JENIS: GPU-berat atau CPU-berat atau seimbang atau ringan, lalu tanda minus dan alasan singkat maksimal 80 karakter tanpa tanda kutip. Baris berikutnya HANYA baris KEY=VALUE, tanpa markdown. Kunci yang boleh dipakai: cpu_governor, cpu_max_freq, cpu_min_freq, gpu_governor, gpu_max_freq, swappiness, dirty_ratio, read_ahead_kb. cpu_max_freq dan cpu_min_freq harus di antara $CPU_MIN dan $CPU_MAX. swappiness dan dirty_ratio 0-100. read_ahead_kb 128-4096."
  RESP=$(mktemp "${TMPDIR:-/tmp}/arkael-resp.XXXXXX" 2>/dev/null) || RESP="/tmp/arkael-resp.$$"
  if arkael_request "$PROMPT" "$RESP" && extract_content "$RESP" "$RESP.txt" \
     && parse_profile "$RESP.txt" "$out.new" && [ -s "$out.new" ]; then
    mv "$out.new" "$out"
    SRC=arkael
    note=$(grep -m1 '^JENIS:' "$RESP.txt" | cut -c8- | tr -cd 'A-Za-z0-9 .,()/+_-' | cut -c1-100)
  fi
  rm -f "$RESP" "$RESP.txt" "$out.new"
  [ "$SRC" = "default" ] && default_profile "$out"
  echo "$SRC" > "$out.source"
  echo "$note" > "$out.note"
  rm -f "$DATA_DIR/gen_$pkg.run"
  MODE=$old
  log "game profil $pkg source=$SRC"
}

# Minta Arkael AI memilih mana yang game dari aplikasi terpasang
cmd_detect() {
  mkdir -p "$DATA_DIR"
  : > "$DATA_DIR/detected_games"
  echo running > "$DATA_DIR/detect.state"
  local list RESP line ok
  list=$(pm list packages -3 2>/dev/null | sed 's/^package://' | tr -d '\r' | sort | head -n 200)
  if [ -z "$list" ]; then echo fail > "$DATA_DIR/detect.state"; return 1; fi
  local PROMPT="Dari daftar package Android berikut, pilih HANYA yang merupakan game (bukan aplikasi biasa). Balas hanya nama package persis seperti di daftar, satu per baris, tanpa penjelasan dan tanpa markdown. Jika tidak ada game, balas kata KOSONG.
$list"
  RESP=$(mktemp "${TMPDIR:-/tmp}/arkael-resp.XXXXXX" 2>/dev/null) || RESP="/tmp/arkael-resp.$$"
  ok=0
  if arkael_request "$PROMPT" "$RESP"; then ok=1; else log "detect: percobaan 1 gagal, coba lagi"; sleep 3; arkael_request "$PROMPT" "$RESP" && ok=1; fi
  if [ "$ok" = 1 ] && extract_content "$RESP" "$RESP.txt"; then
    while IFS= read -r line || [ -n "$line" ]; do
      line=$(printf '%s' "$line" | tr -d '\r' | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')
      valid_pkg "$line" || continue
      printf '%s\n' "$list" | grep -Fxq "$line" && echo "$line" >> "$DATA_DIR/detected_games"
    done < "$RESP.txt"
    echo done > "$DATA_DIR/detect.state"
  else
    echo fail > "$DATA_DIR/detect.state"
  fi
  rm -f "$RESP" "$RESP.txt"
}

jnum() { sed -n "s/.*\"$1\": *\([0-9]*\).*/\1/p" "$2" 2>/dev/null | head -1; }

# Chat: Arkael AI membaca kondisi HP (hanya baca, tidak ada yang dieksekusi)
cmd_chat() {
  local qf="$1" q RESP PROMPT ctx ans p n
  local CLANG="${2:-id}"
  local ERR_EMPTY='balasan kosong' ERR_NORESP='Arkael AI tidak merespons. Cek koneksi internet.'
  [ "$CLANG" = "en" ] && ERR_EMPTY='empty reply' && ERR_NORESP='Arkael AI did not respond. Check your internet connection.'
  q=$(head -c 1000 "$qf" 2>/dev/null | tr -d '\000-\010\013-\037')
  rm -f "$qf"
  if [ -z "$q" ]; then echo '{"ok": false, "error": "pertanyaan kosong"}'; return 0; fi
  mkdir -p "$DATA_DIR"
  load_specs; MODE=$(get_mode); load_settings
  read_battery; read_soc_temp; read_ram; read_cpu; sleep 1; read_cpu
  local FG LV INGAME SRC
  FG=$(fg_pkg)
  LV=$(jnum thermal_level "$DATA_DIR/live.json"); INGAME=$(jnum in_game "$DATA_DIR/live.json")
  SRC=default; [ -f "$DATA_DIR/profile_$MODE.source" ] && SRC=$(tr -d ' \n\r\t' < "$DATA_DIR/profile_$MODE.source")
  ctx="DATA HP SAAT INI (dibaca langsung dari sistem):
Perangkat: $MODEL, SoC $SOC, Android $ANDROID, $CORES core CPU, GPU $GPU
RAM: total ${RAM_TOTAL_MB}MB, tersedia ${RAM_AVAIL_MB}MB
CPU: beban ${CPU_LOAD}%, frekuensi saat ini (MHz per cluster): $CPU_FREQS
Baterai: ${BAT_LEVEL}%, suhu baterai $((BAT_TEMP / 10)).$((BAT_TEMP % 10)) C, mengisi daya: $([ "$BAT_CHARGING" = 1 ] && echo ya || echo tidak)
Suhu zona termal tertinggi: $((SOC_TEMP / 10)).$((SOC_TEMP % 10)) C
Mode aktif: $MODE (sumber profil: $SRC)
Profil diterapkan: $(tr '\n' ' ' < "$DATA_DIR/profile_$MODE" 2>/dev/null)
Aplikasi di layar: ${FG:-tidak diketahui}
Game terdaftar: $(tr '\n' ' ' < "$GAMES_FILE" 2>/dev/null)
Game Mode sedang aktif: $([ "$INGAME" = 1 ] && echo ya || echo tidak)
Thermal guard: $([ "$S_THERMAL_GUARD" = 1 ] && echo aktif || echo mati), batas ${S_TEMP_LIMIT} C, level pembatasan saat ini ${LV:-0} dari 3
Pengaturan lain: auto hemat baterai=$S_AUTO_HEMAT, booster RAM=$S_BOOSTER_RAM, tutup app latar=$S_BOOSTER_KILL, jangan ganggu=$S_BOOSTER_DND"
  for p in ${SYSFS_ROOT}/sys/devices/system/cpu/cpufreq/policy*; do
    [ -d "$p" ] || continue
    ctx="$ctx
$(basename "$p"): governor $(cat "$p/scaling_governor" 2>/dev/null), batas $(( $(num_or_zero "$(cat "$p/scaling_min_freq" 2>/dev/null)") / 1000 ))-$(( $(num_or_zero "$(cat "$p/scaling_max_freq" 2>/dev/null)") / 1000 )) MHz"
  done
  ctx="$ctx
Proses teratas:
$(top -b -n 1 -m 8 2>/dev/null | head -n 14 | cut -c1-100)
Log modul terakhir:
$(tail -n 6 "$LOG" 2>/dev/null | cut -c1-140)"
  if [ "$CLANG" = "en" ]; then
    PROMPT="You are Arkael AI, a gaming tuning assistant embedded in the user's Android phone. Answer in casual, concise English (max 8 sentences), based only on the phone data below. If the needed data is missing, say you don't know — don't make things up. You cannot change settings yourself; point the user to the Home tab (pick a mode), the Game tab (game list and AI profiles), or the Settings tab (thermal guard, booster, notifications).

$ctx

USER QUESTION: $q"
  else
    PROMPT="Kamu adalah Arkael AI, asisten tuning gaming yang tertanam di HP Android pengguna. Jawab dalam Bahasa Indonesia yang santai dan ringkas (maksimal 8 kalimat), hanya berdasarkan data HP di bawah. Jika data yang dibutuhkan tidak ada, bilang tidak tahu, jangan mengarang. Kamu tidak bisa mengubah pengaturan sendiri; arahkan pengguna ke tab Beranda (pilih mode), tab Game (daftar game dan profil AI), atau tab Setelan (thermal guard, booster, notifikasi).

$ctx

PERTANYAAN PENGGUNA: $q"
  fi
  RESP=$(mktemp "${TMPDIR:-/tmp}/arkael-resp.XXXXXX" 2>/dev/null) || RESP="/tmp/arkael-resp.$$"
  if ! arkael_request "$PROMPT" "$RESP"; then
    rm -f "$RESP"
    printf '{"ok": false, "error": "%s"}' "$ERR_NORESP"
    return 0
  fi
  if ! extract_content "$RESP" "$RESP.txt"; then
    rm -f "$RESP" "$RESP.txt"
    printf '{"ok": false, "error": "%s"}' "$ERR_EMPTY"
    return 0
  fi
  ans=$(jesc_ml "$(cat "$RESP.txt" 2>/dev/null)")
  rm -f "$RESP" "$RESP.txt"
  if [ -z "$ans" ]; then printf '{"ok": false, "error": "%s"}' "$ERR_EMPTY"; return 0; fi
  printf '{"ok": true, "answer": "%s"}' "$ans"
}

main() {
  local FORCE=${1:-}
  mkdir -p "$DATA_DIR"
  MODE=$(get_mode)
  load_specs
  PROFILE="$DATA_DIR/profile_$MODE"
  SOURCE="default"
  if [ "$FORCE" = "force" ] || [ ! -f "$PROFILE" ]; then
    # Buat profil baru: Arkael AI dulu, kalau gagal pakai bawaan
    if ai_call "$MODE" "$DATA_DIR/ai_raw.txt"; then
      if parse_profile "$DATA_DIR/ai_raw.txt" "$DATA_DIR/profile_new" && [ -s "$DATA_DIR/profile_new" ]; then
        mv "$DATA_DIR/profile_new" "$PROFILE"
        SOURCE="arkael"
      else
        default_profile "$PROFILE"
        SOURCE="default"
      fi
      rm -f "$DATA_DIR/ai_raw.txt"
    else
      default_profile "$PROFILE"
      SOURCE="default"
    fi
    echo "$SOURCE" > "$PROFILE.source"
  else
    # Pakai profil tersimpan; sumbernya dibaca dari file .source
    if [ -f "$PROFILE.source" ]; then
      SOURCE=$(tr -d ' \n\r\t' < "$PROFILE.source" 2>/dev/null)
      [ "$SOURCE" != "arkael" ] && SOURCE="default"
    fi
  fi
  apply_profile "$PROFILE"
  write_status "$MODE" "$SOURCE"
  log "tune mode=$MODE source=$SOURCE applied:$APPLIED"
  notify "$MODE" "$SOURCE"
}

# Jalankan hanya bila dieksekusi langsung, bukan saat di-source (untuk tes / daemon)
case "$0" in
  *tune.sh)
    case "$1" in
      game) cmd_game "$2" ;;
      detect) cmd_detect ;;
      chat) cmd_chat "$2" "$3" ;;
      *) main "$@" ;;
    esac
    ;;
esac
