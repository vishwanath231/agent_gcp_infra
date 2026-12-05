#!/bin/sh
# Cloud SQL version of the local database setup. Runs the repositories' scripts as the Cloud SQL admin user
# (PGHOST = the /cloudsql socket, PGUSER / PGPASSWORD from the job).
#
# Cloud SQL has no real superuser: the admin is a CREATEROLE member of cloudsqlsuperuser. On Cloud SQL (verified on
# PostgreSQL 18, 06-Dec-2026) CREATE ROLE does NOT make the admin a member of the new role (createrole_self_grant is
# accepted but has no effect; Cloud SQL records role grants under cloudsqladmin). CREATE DATABASE ... OWNER,
# ALTER SCHEMA public OWNER and CREATE SCHEMA ... AUTHORIZATION need the admin to be able to SET ROLE to that role, so
# the admin is granted SET + INHERIT on agents_migrator and litellm_gateway explicitly, after each role exists and
# before anything is owned by it.
#
# Idempotent and safe to re-run after a partial run: roles are created only when missing (statements taken verbatim
# from the repositories' scripts), passwords are re-applied, the databases are created only when missing, and the
# gateway script is idempotent itself.
set -eu
: "${PGHOST:?}" "${PGUSER:?}" "${PGPASSWORD:?}"
export PGDATABASE=postgres
export PGOPTIONS="-c createrole_self_grant=set,inherit" # honoured by plain PostgreSQL 16+; harmless on Cloud SQL
export POSTGRES_USER="$PGUSER"
APP_DB="${APP_DB_NAME:-manufacturing_agents}"
BACKEND=/dbinit/backend/01-roles-and-databases.sh
GATEWAY_SQL=/dbinit/gateway/init-litellm-db.sql

i=0
until pg_isready -q; do
  i=$((i + 1)); [ "$i" -gt 30 ] && { echo "dbinit: Cloud SQL not reachable at $PGHOST" >&2; exit 1; }
  sleep 2
done

q() { psql -v ON_ERROR_STOP=1 -tAc "$1"; }
# Membership with SET (ownership changes) and INHERIT (acting as owner, e.g. on schema public); grantor is Cloud SQL's.
can_set() { psql -v ON_ERROR_STOP=1 -qc "GRANT $1 TO CURRENT_USER WITH INHERIT TRUE, SET TRUE"; }

if [ "$(q "SELECT 1 FROM pg_roles WHERE rolname = 'agents_migrator'")" = "1" ]; then
  echo "dbinit: backend roles exist - re-applying passwords"
  psql -v ON_ERROR_STOP=1 -v mig_pw="$DB_MIGRATOR_PASSWORD" -v app_pw="$DB_APP_PASSWORD" -v ro_pw="$DB_READONLY_PASSWORD" <<'SQL'
ALTER ROLE agents_migrator PASSWORD :'mig_pw';
ALTER ROLE agents_app PASSWORD :'app_pw';
ALTER ROLE agents_readonly PASSWORD :'ro_pw';
SQL
else
  echo "dbinit: creating backend roles"
  sed -n '/^CREATE ROLE /p' "$BACKEND" | psql -v ON_ERROR_STOP=1 \
    -v mig_pw="$DB_MIGRATOR_PASSWORD" -v app_pw="$DB_APP_PASSWORD" -v ro_pw="$DB_READONLY_PASSWORD"
fi
can_set agents_migrator

if [ "$(q "SELECT 1 FROM pg_database WHERE datname = '$APP_DB'")" = "1" ]; then
  echo "dbinit: backend databases exist"
else
  echo "dbinit: creating backend databases, privileges and schema ownership"
  sed '/^CREATE ROLE /d' "$BACKEND" > /tmp/backend-databases.sh
  sh /tmp/backend-databases.sh
fi

echo "dbinit: gateway role and schema litellm"
sed -n '/^SELECT .CREATE ROLE litellm_gateway/,/gexec/p' "$GATEWAY_SQL" | psql -v ON_ERROR_STOP=1 -d "$APP_DB"
can_set litellm_gateway
LITELLM_APP_DB="$APP_DB" sh /dbinit/gateway/init-litellm-db.sh

echo "dbinit: done"
