#!/usr/bin/env bash
# Crea la base de la demo (estructura + datos ficticios) y el usuario de solo lectura que usa la aplicación.
# Uso: DATABASE_URL=<usuario administrador> DEMO_LECTOR_CLAVE=<clave nueva> ./scripts/crear_bd_demo.sh
# Luego la app se conecta con: postgresql://demo_lector:<clave>@<host>/<base>
set -euo pipefail
: "${DATABASE_URL:?Define DATABASE_URL (usuario administrador)}"
: "${DEMO_LECTOR_CLAVE:?Define DEMO_LECTOR_CLAVE (clave del usuario de solo lectura)}"
cd "$(dirname "$0")/.."
psql "$DATABASE_URL" -q -v ON_ERROR_STOP=1 -c "DROP SCHEMA IF EXISTS core, cs, dt, ingesta, legado, liq, ops, tarifas, tr, demo CASCADE"
psql "$DATABASE_URL" -q -v ON_ERROR_STOP=1 -f db/demo.sql > /dev/null
psql "$DATABASE_URL" -q -v ON_ERROR_STOP=1 -f db/protecciones_demo.sql
echo "ALTER ROLE demo_lector PASSWORD :'clave';" | psql "$DATABASE_URL" -q -v ON_ERROR_STOP=1 -v clave="$DEMO_LECTOR_CLAVE"
echo "Listo. Ejecuta: npm ci && DEMO_MODE=1 npm run dev"
