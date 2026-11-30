#!/usr/bin/env bash
# Detiene el bot, el tokener y Lavalink. Usa los PID de run/*.pid (preciso);
# si faltan, cae al patrón de la línea de comandos. Espera el cierre elegante
# (que desconecta la voz de Discord al instante) y solo fuerza con SIGKILL si
# el proceso no sale en ~2 segundos.
cd "$(dirname "$0")"

RUN_DIR="run"

# Imprime un PID vivo de run/<nombre>.pid (vacío si no hay o ya murió).
pid_from_file() {
  local f="$RUN_DIR/$1.pid" pid
  [ -f "$f" ] || return 1
  pid="$(tr -d '\r' < "$f")"
  [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null || return 1
  printf '%s' "$pid"
}

detener() {
  local archivo="$1" patron="$2" nombre="$3" pid i
  pid="$(pid_from_file "$archivo" || pgrep -f "$patron" | head -1)"
  if [ -z "$pid" ]; then
    echo "[stop] $nombre no estaba corriendo."
    rm -f "$RUN_DIR/$archivo.pid"
    return
  fi
  kill -TERM "$pid" 2>/dev/null || pkill -TERM -f "$patron" 2>/dev/null
  for i in $(seq 1 20); do
    if ! kill -0 "$pid" 2>/dev/null; then
      echo "[stop] $nombre detenido."
      rm -f "$RUN_DIR/$archivo.pid"
      return
    fi
    sleep 0.1
  done
  kill -KILL "$pid" 2>/dev/null || pkill -9 -f "$patron" 2>/dev/null
  echo "[stop] $nombre forzado (SIGKILL)."
  rm -f "$RUN_DIR/$archivo.pid"
}

detener "bot" 'python -m bot\.main' "Bot"
detener "tokener" 'spotify_tokener\.py' "Tokener de Spotify"
detener "lavalink" 'java.*Lavalink\.jar' "Lavalink"
