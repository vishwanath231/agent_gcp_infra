#!/bin/sh
# Cloud SQL version of the local database setup. Runs the repositories' scripts as the Cloud SQL admin user
# (PGHOST = the /cloudsql socket, PGUSER / PGPASSWORD from the job).
#
# Cloud SQL has no real superuser: the admin is a CREATEROLE member of cloudsqlsuperuser. createrole_self_grant makes
# the admin a member (SET + INHERIT) of each role it creates, which CREATE DATABASE ... OWNER agents_migrator,
# ALTER SCHEMA public OWNER and CREATE SCHEMA litellm AUTHORIZATION litellm_gateway need.
#
# Idempotent: the backend roles are created once; later runs re-apply their passwords. The gateway script is
# idempotent itself.
set -eu
: "${PGHOST:?}" "${PGUSER:?}" "${PGPASSWORD:?}"
export PGDATABASE=postgres
export PGOPTIONS="-c createrole_self_grant=set,inherit"
export POSTGRES_USER="$PGUSER"
APP_DB="${APP_DB_NAME:-manufacturing_agents}"

i=0
until pg_isready -q; do
  i=$((i + 1)); [ "$i" -gt 30 ] && { echo "dbinit: Cloud SQL not reachable at $PGHOST" >&2; exit 1; }
  sleep 2
done

if [ "$(psql -tAc "SELECT 1 FROM pg_roles WHERE rolname = 'agents_migrator'")" = "1" ]; then
  echo "dbinit: backend roles exist - re-applying passwords"
  psql -v ON_ERROR_STOP=1 -v mig_pw="$DB_MIGRATOR_PASSWORD" -v app_pw="$DB_APP_PASSWORD" -v ro_pw="$DB_READONLY_PASSWORD" <<'SQL'
ALTER ROLE agents_migrator PASSWORD :'mig_pw';
ALTER ROLE agents_app PASSWORD :'app_pw';
ALTER ROLE agents_readonly PASSWORD :'ro_pw';
SQL
else
  echo "dbinit: creating backend roles and databases"
  sh /dbinit/backend/01-roles-and-databases.sh
fi

echo "dbinit: gateway role and schema litellm"
LITELLM_APP_DB="$APP_DB" sh /dbinit/gateway/init-litellm-db.sh

echo "dbinit: done"
