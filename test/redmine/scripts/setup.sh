#!/usr/bin/env bash
# Start the local Redmine test environment and seed deterministic data.
# REDMINE_IMAGE picks the Redmine image (default redmine:6.1.4).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REDMINE_DIR="$(dirname "$SCRIPT_DIR")"
ENV_FILE="$REDMINE_DIR/.env"

if [[ ! -f "$ENV_FILE" ]]; then
  cat > "$ENV_FILE" <<EOF
# Local-only disposable test credentials. Never reuse in production.
REDMINE_PORT=3000
REDMINE_TEST_DEV_PASSWORD=RedmineNvimDev123!
REDMINE_TEST_OTHER_PASSWORD=RedmineNvimOther123!
EOF
fi

# shellcheck disable=SC1090
source "$ENV_FILE"

cd "$REDMINE_DIR"

# Generate the front-end HTTP Basic Auth credential file for the nginx proxy.
mkdir -p nginx
HASH="$(openssl passwd -apr1 "${REDMINE_TEST_DEV_PASSWORD:-RedmineNvimDev123!}")"
echo "developer:${HASH}" > nginx/htpasswd

docker compose -f compose.yml up -d

echo "Waiting for Redmine to become healthy..."
for _ in $(seq 1 60); do
  status="$(docker compose -f compose.yml ps --format '{{.Health}}' redmine 2>/dev/null || true)"
  if [[ "$status" == "healthy" ]]; then
    break
  fi
  sleep 5
done

status="$(docker compose -f compose.yml ps --format '{{.Health}}' redmine 2>/dev/null || true)"
if [[ "$status" != "healthy" ]]; then
  echo "Redmine did not become healthy in time." >&2
  docker compose -f compose.yml logs redmine | tail -n 100
  exit 1
fi

"$SCRIPT_DIR/seed.sh"

echo "Local ${REDMINE_IMAGE:-redmine:6.1.4} test environment is up at http://localhost:${REDMINE_PORT:-3000}"
