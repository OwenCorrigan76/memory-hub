#!/usr/bin/env bash
# Run core and auth Alembic migrations against the configured PostgreSQL.
set -euo pipefail

: "${POSTGRES_USER:?POSTGRES_USER must come from the database Secret}"
: "${POSTGRES_PASSWORD:?POSTGRES_PASSWORD must come from the database Secret}"
: "${POSTGRES_DB:?POSTGRES_DB must come from the database Secret}"

DB_HOST="${MEMORYHUB_DB_HOST:-memoryhub-pg}"
DB_PORT="${MEMORYHUB_DB_PORT:-5432}"

export MEMORYHUB_DB_HOST="$DB_HOST"
export MEMORYHUB_DB_PORT="$DB_PORT"
export MEMORYHUB_DB_USER="$POSTGRES_USER"
export MEMORYHUB_DB_PASSWORD="$POSTGRES_PASSWORD"
export MEMORYHUB_DB_NAME="$POSTGRES_DB"

export AUTH_DB_HOST="$DB_HOST"
export AUTH_DB_PORT="$DB_PORT"
export AUTH_DB_USER="$POSTGRES_USER"
export AUTH_DB_PASSWORD="$POSTGRES_PASSWORD"
export AUTH_DB_NAME="$POSTGRES_DB"

echo "Running core database migrations..."
cd /opt/memoryhub/core
alembic -c alembic.ini upgrade head

echo "Running auth database migrations..."
cd /opt/memoryhub/auth
alembic -c alembic.ini upgrade head

echo "Both MemoryHub migration sets completed successfully."
