#!/usr/bin/env bash
# Idempotent superuser bootstrap for the wc database. Runs once from the
# official postgres image's /docker-entrypoint-initdb.d hook on a fresh volume.
#
# Roles, the database, and schema usage are superuser bootstrap concerns, not
# Liquibase. Table grants live in db/changelog/wc.sql.
set -euo pipefail

: "${POSTGRES_USER:=postgres}"
: "${DATABASE_NAME:=wc}"
: "${DATABASE_MIGRATOR_USERNAME:?DATABASE_MIGRATOR_USERNAME is required}"
: "${DATABASE_MIGRATOR_PASSWORD:?DATABASE_MIGRATOR_PASSWORD is required}"
: "${DATABASE_APP_USERNAME:?DATABASE_APP_USERNAME is required}"
: "${DATABASE_APP_PASSWORD:?DATABASE_APP_PASSWORD is required}"

psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname postgres \
	-v migrator_user="$DATABASE_MIGRATOR_USERNAME" \
	-v migrator_password="$DATABASE_MIGRATOR_PASSWORD" \
	-v app_user="$DATABASE_APP_USERNAME" \
	-v app_password="$DATABASE_APP_PASSWORD" \
	-v db_name="$DATABASE_NAME" <<'SQL'
SELECT format('CREATE ROLE %I LOGIN PASSWORD %L', :'migrator_user', :'migrator_password')
WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = :'migrator_user');
\gexec
SELECT format('ALTER ROLE %I WITH LOGIN PASSWORD %L', :'migrator_user', :'migrator_password')
\gexec

SELECT format('CREATE ROLE %I LOGIN PASSWORD %L', :'app_user', :'app_password')
WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = :'app_user');
\gexec
SELECT format('ALTER ROLE %I WITH LOGIN PASSWORD %L', :'app_user', :'app_password')
\gexec

SELECT format('CREATE DATABASE %I OWNER %I', :'db_name', :'migrator_user')
WHERE NOT EXISTS (SELECT 1 FROM pg_database WHERE datname = :'db_name');
\gexec

SELECT format('GRANT CONNECT ON DATABASE %I TO %I', :'db_name', :'app_user')
\gexec
SQL

# The public schema is per-database. Grant usage here; table DML is granted by
# the Liquibase grants changeset.
psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname "$DATABASE_NAME" \
	-v app_user="$DATABASE_APP_USERNAME" <<'SQL'
SELECT format('GRANT USAGE ON SCHEMA public TO %I', :'app_user')
\gexec
SQL
