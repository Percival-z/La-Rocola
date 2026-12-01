#!/usr/bin/env bash
# Arranca el tokener de Spotify + Lavalink (si no están corriendo) y luego el
# bot de Discord. Escribe los PID en run/ para que stop.sh pueda pararlos con
# precisión, y reinicia el bot solo si se cae (no si lo paras tú con Ctrl+C).
set -euo pipefail
cd "$(dirname "$0")"

RUN_DIR="run"
mkdir -p "$RUN_DIR"

wait_port() {
  local i
  for i in $(seq 1 60); do
    if (exec 3<>/dev/tcp/127.0.0.1/2333) 2>/dev/null; then
      return 0
    fi
    sleep 1
  done
  return 1
}

# ¿Sigue vivo el proceso guardado en run/<nombre>.pid?
pid_alive() {
  local f="$RUN_DIR/$1.pid" pid
  [ -f "$f" ] || return 1
  pid="$(tr -d '\r' < "$f")"
  [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null
}

# Lee una clave de .env sin la posible \r final (archivos con CRLF de Windows).
read_env() {
  awk -F= -v key="$1" '$1 == key { sub(/^[^=]*=/, ""); print; exit }' .env 2>/dev/null | tr -d '\r'
}

# --- Configuración desde .env (Spotify, Lavalink, cipher) ---
if [ -f .env ]; then
  export SPOTIFY_CLIENT_ID="$(read_env SPOTIFY_CLIENT_ID)"
  export SPOTIFY_CLIENT_SECRET="$(read_env SPOTIFY_CLIENT_SECRET)"
  export LAVA_LINK_PASSWORD="$(read_env LAVA_LINK_PASSWORD)"
  cipher_url="$(read_env LAVALINK_CIPHER_URL)"
  # Solo se exporta si tiene valor: vacío dejaría el cipher sin URL.
  if [ -n "$cipher_url" ]; then
    export LAVALINK_CIPHER_URL="$cipher_url"
  fi
fi

# Tokener de Spotify (token anónimo para las playlists)
if pid_alive tokener || pgrep -f 'spotify_tokener\.py' >/dev/null 2>&1; then
  echo "[start] Tokener de Spotify ya está corriendo."
else
  echo "[start] Arrancando tokener de Spotify..."
  nohup .venv/bin/python tools/spotify_tokener.py >tools/tokener.log 2>&1 &
  echo $! >"$RUN_DIR/tokener.pid"
  sleep 2
fi

if pid_alive lavalink || pgrep -f 'java.*Lavalink\.jar' >/dev/null 2>&1; then
  echo "[start] Lavalink ya está corriendo."
else
  echo "[start] Arrancando Lavalink..."
  pushd lavalink >/dev/null
  nohup ../jdk/bin/java -Xmx512M -jar Lavalink.jar >lavalink.log 2>&1 &
  echo $! >"../$RUN_DIR/lavalink.pid"
  popd >/dev/null
  if wait_port; then
    echo "[start] Lavalink escuchando en 127.0.0.1:2333"
  else
    echo "[start] ERROR: Lavalink no abrió el puerto 2333. Revisa lavalink/lavalink.log" >&2
    exit 1
  fi
fi

# Guardia anti-doble instancia: dos bots con el mismo token se pisan las
# interacciones de Discord (404 Unknown interaction / error 10062).
if pid_alive bot || pgrep -f 'python -m bot\.main' >/dev/null 2>&1; then
  echo "[start] El bot de Discord ya está corriendo: no arranco una segunda copia."
  echo "        Para reiniciarlo: ./stop.sh && ./start.sh"
  exit 0
fi

echo "[start] Arrancando el bot..."
echo "        Para pararlo con cierre elegante: Ctrl+C."
echo "        Si el bot se cae, se reinicia solo en 5 s (Ctrl+C para pararlo)."

# Supervisión: reinicia el bot solo si muere con error. Ctrl+C/SIGTERM lo paran
# de forma limpia (el bot desconecta la voz al instante).
stop_requested=0
forward_stop() {
  stop_requested=1
  if [ -n "${bot_pid:-}" ]; then
    kill -TERM "$bot_pid" 2>/dev/null || true
  fi
}
trap forward_stop INT TERM

while true; do
  if [ "$stop_requested" -eq 1 ]; then
    break
  fi
  .venv/bin/python -m bot.main &
  bot_pid=$!
  echo "$bot_pid" >"$RUN_DIR/bot.pid"
  set +e
  wait "$bot_pid"
  code=$?
  set -e
  rm -f "$RUN_DIR/bot.pid"
  if [ "$stop_requested" -eq 1 ] || [ "$code" -eq 0 ]; then
    break
  fi
  echo "[start] El bot terminó con código $code. Reiniciando en 5 s... (Ctrl+C para parar)"
  sleep 5
done

echo "[start] Bot detenido."
