#!/usr/bin/env bash
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PY="${DIR}/beydpi.py"

if ! command -v python3 >/dev/null 2>&1; then
  echo "[!] python3 bulunamadı. Fedora'da: sudo dnf install python3"
  exit 1
fi

ACT="${1:-}"
if [ -z "$ACT" ]; then
  echo "=== BEYDPI (Linux / Fedora) ==="
  echo "1) Kur / Onar (Discord + Roblox)"
  echo "2) Bağlantı testi"
  echo "3) Durum"
  echo "4) Başlat"
  echo "5) Durdur"
  echo "6) Kaldır"
  echo "7) Günlük (log)"
  read -rp "Seçimin (1-7): " ch
  case "$ch" in
    1) ACT="install" ;;
    2) ACT="test" ;;
    3) ACT="status" ;;
    4) ACT="start" ;;
    5) ACT="stop" ;;
    6) ACT="uninstall" ;;
    7) ACT="log" ;;
    *) echo "Geçersiz seçim."; exit 1 ;;
  esac
fi

if [[ "$ACT" =~ ^(install|uninstall|start|stop)$ ]] && [ "$(id -u)" -ne 0 ]; then
  exec sudo python3 "$PY" "$ACT" "${@:2}"
fi

exec python3 "$PY" "$ACT" "${@:2}"
