#!/bin/sh
# Cloud Run entrypoint of the gateway container.
#  1. resolve-env.sh: validates the Foundry upstream and secrets, exports LLM_UPSTREAM_*, removes the raw provider key
#  2. starts the proxy on :4000 (ONE process: rate-limit counters live in memory)
#  3. once it is ready, provisions the team + agent virtual keys from keys.yaml (idempotent, every start)
#  4. only then opens :4001, the port of Cloud Run's startup probe. So steps 2-3 run during start-up, when the instance
#     always has CPU (with request-based billing it would otherwise be throttled), and a failed provisioning fails
#     the deploy instead of leaving the agents with missing keys.
set -eu
. /etc/litellm/scripts/resolve-env.sh

export DATABASE_URL="$LITELLM_DATABASE_URL"   # Prisma reads DATABASE_URL; config.yaml reads LITELLM_DATABASE_URL
unset LITELLM_DB_PASSWORD

echo "litellm: upstream=${LLM_UPSTREAM} base=${LLM_UPSTREAM_API_BASE}" >&2
/app/docker-entrypoint.sh proxy --config /etc/litellm/config.yaml --host 0.0.0.0 --port 4000 --num_workers 1 &
proxy=$!
trap 'kill -TERM "$proxy" 2>/dev/null' TERM INT

i=0
until python -c "import urllib.request;urllib.request.urlopen('http://127.0.0.1:4000/health/readiness',timeout=3)" 2>/dev/null; do
  kill -0 "$proxy" 2>/dev/null || { echo "litellm: proxy exited during start-up" >&2; exit 1; }
  i=$((i + 1))
  if [ "$i" -gt 100 ]; then echo "litellm: not ready after ~8 min" >&2; kill -TERM "$proxy"; exit 1; fi
  sleep 5
done

if ! python /etc/litellm/scripts/provision_keys.py --config /etc/litellm/keys.yaml --base-url http://127.0.0.1:4000; then
  echo "litellm: key provisioning FAILED - stopping so the deploy fails visibly" >&2
  kill -TERM "$proxy"
  exit 1
fi

mkdir -p /tmp/ready
python -m http.server 4001 --bind 0.0.0.0 --directory /tmp/ready >/dev/null 2>&1 &
echo "litellm: ready (keys provisioned)" >&2

wait "$proxy"
