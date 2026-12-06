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
            nohup "$TUNE" force >> "$DATA_DIR/tune.log" 2>&1 &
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
        nohup "$TUNE" >> "$DATA_DIR/tune.log" 2>&1 &
        respond "{\"ok\": true, \"mode\": \"$(json_escape "$BODY")\", \"status\": \"tuning\"}"
        ;;
      *)
        respond '{"ok": false, "error": "mode tidak dikenal"}'
        ;;
    esac
    ;;
  tune-now)
    # Tuning ulang paksa (panggil Gemini bila token ada)
    nohup "$TUNE" force >> "$DATA_DIR/tune.log" 2>&1 &
    respond '{"ok": true, "status": "tuning"}'
    ;;
  *)
    respond '{"ok": false, "error": "aksi tidak dikenal"}'
    ;;
esac
exit 0
