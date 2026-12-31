#!/usr/bin/env bash
# Aplica 001_bootstrap.sql al contenedor `postgres-voley` del VPS (vía Coolify/Docker).
# Se ejecuta en el VPS como usuario `administrator`.
#
# Uso:
#   APP_RW_PASSWORD='...' SUDO_PASSWORD='...' ./apply_bootstrap.sh [ruta/al/001_bootstrap.sql]
#
# - APP_RW_PASSWORD: contraseña del rol app_rw (obligatoria; sin comillas simples).
# - SUDO_PASSWORD: contraseña de sudo; solo se usa si `administrator` no está en el grupo docker.
# - Imprime al final las credenciales del superusuario (POSTGRES_*) para guardarlas en el gestor de secretos.

set -euo pipefail

SQL_FILE="${1:-$(dirname "$0")/001_bootstrap.sql}"
: "${APP_RW_PASSWORD:?Falta APP_RW_PASSWORD}"
[ -f "$SQL_FILE" ] || { echo "No existe el archivo SQL: $SQL_FILE" >&2; exit 1; }

USE_SUDO=0
if ! docker ps >/dev/null 2>&1; then
  USE_SUDO=1
  [ -n "${SUDO_PASSWORD:-}" ] || { echo "Docker requiere sudo y no se recibió SUDO_PASSWORD" >&2; exit 1; }
fi

run_docker() {
  if [ "$USE_SUDO" = "1" ]; then
    printf '%s\n' "$SUDO_PASSWORD" | sudo -S -p '' docker "$@"
  else
    docker "$@"
  fi
}

CTR="$(run_docker ps --filter 'name=postgres-voley' --format '{{.Names}}' | head -n1)"
[ -n "$CTR" ] || { echo "No se encontró el contenedor postgres-voley en ejecución" >&2; exit 1; }
echo "container=$CTR"

run_docker cp "$SQL_FILE" "$CTR:/tmp/001_bootstrap.sql"
run_docker exec "$CTR" psql -U voley_admin -d voleyapp -v ON_ERROR_STOP=1 -v app_rw_password="$APP_RW_PASSWORD" -f /tmp/001_bootstrap.sql
run_docker exec "$CTR" rm -f /tmp/001_bootstrap.sql

echo "--- Credenciales del superusuario (guardar en el gestor de secretos) ---"
run_docker inspect "$CTR" --format '{{range .Config.Env}}{{println .}}{{end}}' | grep -E '^(POSTGRES_USER|POSTGRES_PASSWORD|POSTGRES_DB)=' || true
echo "--- Fin ---"
