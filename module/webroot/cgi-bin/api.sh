#!/system/bin/sh
# Arkael Gaming AI — CGI backend untuk WebUI (busybox httpd)
# Dijalankan oleh busybox httpd (file +x di bawah webroot dianggap CGI).
# Endpoint: ?action=status | save-token | set-mode | tune-now
# Body POST dikirim mentah (bukan form-encoded) supaya tidak perlu
# URL-decoding; semua input divalidasi di sini. Token TIDAK pernah
# ditulis ke log atau dikembalikan di respons.
MODDIR=$(cd "$(dirname "$0")/../.." 2>/dev/null && pwd)
DATA_DIR=/data/adb/arkael_gaming
TUNE="$MODDIR/scripts/tune.sh"
. "$MODDIR/scripts/lib.sh"

respond() {
  # $1 = body JSON
  printf 'Content-Type: application/json\r\nAccess-Control-Allow-Origin: *\r\n\r\n%s' "$1"
}

json_escape() { printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'; }

# CORS preflight
if [ "$REQUEST_METHOD" = "OPTIONS" ]; then
  printf 'Access-Control-Allow-Origin: *\r\nAccess-Control-Allow-Methods: GET, POST, OPTIONS\r\nAccess-Control-Allow-Headers: Content-Type\r\nContent-Length: 0\r\n\r\n'
  exit 0
fi

# Ambil action dari QUERY_STRING
ACTION=$(printf '%s' "$QUERY_STRING" | sed -n 's/.*action=\([a-z-]*\).*/\1/p')

# Baca body POST mentah
BODY=""
case "$CONTENT_LENGTH" in ""|*[!0-9]*) CONTENT_LENGTH=0 ;; esac
[ "$CONTENT_LENGTH" -gt 2000 ] && CONTENT_LENGTH=2000
if [ "$REQUEST_METHOD" = "POST" ] && [ -n "$CONTENT_LENGTH" ] && [ "$CONTENT_LENGTH" -gt 0 ] 2>/dev/null; then
  BODY=$(head -c "$CONTENT_LENGTH" 2>/dev/null)
fi

case "$ACTION" in
  status)
    # Status dari status.json (ditulis tune.sh); bila belum ada, susun minimal
    if [ -f "$MODDIR/webroot/status.json" ]; then
      respond "$(cat "$MODDIR/webroot/status.json")"
    else
      MODE="seimbang"
      [ -f "$DATA_DIR/mode" ] && MODE=$(tr -d ' \n\r\t' < "$DATA_DIR/mode" 2>/dev/null)
      case "$MODE" in performa|seimbang|hemat) ;; *) MODE="seimbang";; esac
      TOKEN_SET=false
      [ -s "$DATA_DIR/gemini_key" ] && TOKEN_SET=true
      respond "{\"device\": \"-\", \"soc\": \"-\", \"ram_gb\": 0, \"android\": \"-\", \"mode\": \"$MODE\", \"source\": \"default\", \"last_tune\": \"-\", \"token_set\": $TOKEN_SET, \"applied\": {}}"
    fi
    ;;
  save-token)
    # Token Gemini: 10-200 karakter, huruf/angka/_/-/. saja, tanpa baris baru
    # Tolak body multi-baris (newline/CR di tengah) sebelum stripping.
    NL_CHECK=$(printf '%s' "$BODY" | tr -d '\n\r')
    if [ "$NL_CHECK" != "$BODY" ]; then
      respond '{"ok": false, "error": "token tidak valid"}'
    else
      TOKEN=$(printf '%s' "$BODY" | tr -d ' \t')
      case "$TOKEN" in
        *[!A-Za-z0-9._-]*) respond '{"ok": false, "error": "token tidak valid"}' ;;
        *)
          if [ ${#TOKEN} -lt 10 ] || [ ${#TOKEN} -gt 200 ]; then
            respond '{"ok": false, "error": "panjang token tidak valid"}'
          else
            mkdir -p "$DATA_DIR"
            printf '%s' "$TOKEN" > "$DATA_DIR/gemini_key"
            chmod 600 "$DATA_DIR/gemini_key"
            # Langsung buat profil dari Gemini dengan token baru (latar belakang)
            nohup sh "$TUNE" force >> "$DATA_DIR/tune.log" 2>&1 &
            respond '{"ok": true}'
          fi
          ;;
      esac
    fi
    ;;
  set-mode)
    case "$BODY" in
      performa|seimbang|hemat)
        mkdir -p "$DATA_DIR"
        printf '%s' "$BODY" > "$DATA_DIR/mode"
        # Tuning jalan di latar belakang (bisa makan waktu bila panggil Gemini)
        nohup sh "$TUNE" >> "$DATA_DIR/tune.log" 2>&1 &
        respond "{\"ok\": true, \"mode\": \"$(json_escape "$BODY")\", \"status\": \"tuning\"}"
        ;;
      *)
        respond '{"ok": false, "error": "mode tidak dikenal"}'
        ;;
    esac
    ;;
  tune-now)
    # Tuning ulang paksa (panggil Gemini bila token ada)
    nohup sh "$TUNE" force >> "$DATA_DIR/tune.log" 2>&1 &
    respond '{"ok": true, "status": "tuning"}'
    ;;
  live)
    # Metrik langsung dari daemon (live.json); alive=false bila daemon mati / data basi
    if [ -s "$DATA_DIR/live.json" ]; then
      NOW=$(date +%s)
      TS=$(sed -n 's/.*"ts": *\([0-9]*\).*/\1/p' "$DATA_DIR/live.json" | head -1)
      ALIVE=false
      case "$TS" in ""|*[!0-9]*) ;; *) [ $((NOW - TS)) -le 15 ] && ALIVE=true ;; esac
      respond "{\"alive\": $ALIVE, \"data\": $(cat "$DATA_DIR/live.json")}"
    else
      respond '{"alive": false, "data": null}'
    fi
    ;;
  games)
    find "$DATA_DIR" -name 'gen_*.run' -mmin +3 -delete 2>/dev/null
    OUT=""
    if [ -s "$GAMES_FILE" ]; then
      while IFS= read -r PK || [ -n "$PK" ]; do
        valid_pkg "$PK" || continue
        PS=none; PN=""; BUSY=false
        if [ -s "$DATA_DIR/gprofile_$PK" ]; then
          PS=$(tr -d ' \r\n\t' < "$DATA_DIR/gprofile_$PK.source" 2>/dev/null)
          case "$PS" in gemini|default) ;; *) PS=default ;; esac
          PN=$(head -c 120 "$DATA_DIR/gprofile_$PK.note" 2>/dev/null | tr -d '\r\n')
        fi
        [ -f "$DATA_DIR/gen_$PK.run" ] && BUSY=true
        [ -n "$OUT" ] && OUT="$OUT, "
        OUT="$OUT{\"pkg\": \"$PK\", \"profile\": \"$PS\", \"note\": \"$(json_escape "$PN")\", \"busy\": $BUSY}"
      done < "$GAMES_FILE"
    fi
    respond "{\"games\": [$OUT]}"
    ;;
  add-game)
    if valid_pkg "$BODY"; then
      mkdir -p "$DATA_DIR"
      if [ -f "$GAMES_FILE" ] && grep -qx "$BODY" "$GAMES_FILE"; then
        respond '{"ok": true}'
      elif [ -f "$GAMES_FILE" ] && [ "$(wc -l < "$GAMES_FILE")" -ge 60 ]; then
        respond '{"ok": false, "error": "maksimal 60 game"}'
      else
        echo "$BODY" >> "$GAMES_FILE"
        respond '{"ok": true}'
      fi
    else
      respond '{"ok": false, "error": "nama package tidak valid"}'
    fi
    ;;
  del-game)
    if valid_pkg "$BODY"; then
      if [ -f "$GAMES_FILE" ]; then
        grep -vx "$BODY" "$GAMES_FILE" > "$GAMES_FILE.tmp" 2>/dev/null
        mv "$GAMES_FILE.tmp" "$GAMES_FILE"
      fi
      rm -f "$DATA_DIR/gprofile_$BODY" "$DATA_DIR/gprofile_$BODY.source" "$DATA_DIR/gprofile_$BODY.note"
      respond '{"ok": true}'
    else
      respond '{"ok": false, "error": "nama package tidak valid"}'
    fi
    ;;
  apps)
    OUT=""
    for PK in $(pm list packages -3 2>/dev/null | sed 's/^package://' | tr -d '\r' | sort); do
      valid_pkg "$PK" || continue
      [ -n "$OUT" ] && OUT="$OUT,"
      OUT="$OUT\"$PK\""
    done
    respond "{\"apps\": [$OUT]}"
    ;;
  gen-game)
    # Buat profil khusus game lewat AI (latar belakang)
    if valid_pkg "$BODY" && [ -f "$GAMES_FILE" ] && grep -qx "$BODY" "$GAMES_FILE"; then
      touch "$DATA_DIR/gen_$BODY.run"
      nohup sh "$TUNE" game "$BODY" >> "$DATA_DIR/tune.log" 2>&1 &
      respond '{"ok": true}'
    else
      respond '{"ok": false, "error": "game belum ada di daftar"}'
    fi
    ;;
  detect-start)
    nohup sh "$TUNE" detect >> "$DATA_DIR/tune.log" 2>&1 &
    respond '{"ok": true}'
    ;;
  detected)
    ST=$(tr -d ' \r\n\t' < "$DATA_DIR/detect.state" 2>/dev/null)
    case "$ST" in running|done|fail|nokey) ;; *) ST=idle ;; esac
    OUT=""
    if [ "$ST" = "done" ] && [ -s "$DATA_DIR/detected_games" ]; then
      while IFS= read -r PK || [ -n "$PK" ]; do
        valid_pkg "$PK" || continue
        [ -n "$OUT" ] && OUT="$OUT,"
        OUT="$OUT\"$PK\""
      done < "$DATA_DIR/detected_games"
    fi
    respond "{\"state\": \"$ST\", \"games\": [$OUT]}"
    ;;
  get-settings)
    load_settings
    TOKEN_SET=false
    [ -s "$DATA_DIR/gemini_key" ] && TOKEN_SET=true
    respond "{\"auto_game\": $S_AUTO_GAME, \"booster_ram\": $S_BOOSTER_RAM, \"booster_kill\": $S_BOOSTER_KILL, \"booster_dnd\": $S_BOOSTER_DND, \"thermal_guard\": $S_THERMAL_GUARD, \"temp_limit\": $S_TEMP_LIMIT, \"auto_hemat\": $S_AUTO_HEMAT, \"notif\": $S_NOTIF, \"token_set\": $TOKEN_SET}"
    ;;
  set-setting)
    SK=${BODY%%=*}
    SV=${BODY#*=}
    if [ "$SK" != "$BODY" ] && set_setting "$SK" "$SV"; then
      respond '{"ok": true}'
    else
      respond '{"ok": false, "error": "pengaturan tidak valid"}'
    fi
    ;;
  chat)
    # Tanya Gemini; modul menyertakan kondisi HP saat ini sebagai konteks (hanya baca)
    mkdir -p "$DATA_DIR"
    QF="$DATA_DIR/chat_q.$$"
    printf '%s' "$BODY" > "$QF"
    respond "$(sh "$TUNE" chat "$QF")"
    ;;
  *)
    respond '{"ok": false, "error": "aksi tidak dikenal"}'
    ;;
esac
exit 0
