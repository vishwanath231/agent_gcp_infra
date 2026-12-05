# One-shot database setup job (Cloud Run job agents-dbinit): roles, databases, schema litellm.
# Uses the repositories' own scripts unchanged:
#
#   docker build -f docker/dbinit.Dockerfile \
#     --build-context initdb=../agent-backend/deploy/postgres/initdb \
#     --build-context gwscripts=../litellm-gateway/scripts docker
FROM postgres:18-alpine

COPY --from=initdb 01-roles-and-databases.sh /dbinit/backend/
COPY --from=gwscripts init-litellm-db.sh init-litellm-db.sql /dbinit/gateway/
COPY db-init.sh /dbinit/db-init.sh
# A Windows checkout (core.autocrlf) gives the scripts CRLF endings, which sh rejects ("set: illegal option -").
RUN sed -i 's/\r$//' /dbinit/db-init.sh /dbinit/backend/*.sh /dbinit/gateway/*.sh /dbinit/gateway/*.sql

# Cloud SQL's admin is not a superuser, and naming SUPERUSER/REPLICATION in ALTER ROLE needs one even when nothing
# changes. Drop those two words from the gateway script's ALTER ROLE line (CREATE ROLE keeps them; the role is still
# created NOSUPERUSER NOREPLICATION). The build fails if the line ever changes, so this patch cannot silently go stale.
RUN f=/dbinit/gateway/init-litellm-db.sql \
 && grep -q '^ALTER ROLE litellm_gateway WITH LOGIN NOSUPERUSER .* NOREPLICATION ' "$f" \
 && sed -i '/^ALTER ROLE litellm_gateway WITH/{s/ NOSUPERUSER//;s/ NOREPLICATION//}' "$f" \
 && ! grep -q '^ALTER ROLE litellm_gateway WITH.*\(NOSUPERUSER\|NOREPLICATION\)' "$f"

USER postgres
ENTRYPOINT ["sh", "/dbinit/db-init.sh"]
