#!/usr/bin/env bash
# Seed deterministic test data into the running local Redmine container.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REDMINE_DIR="$(dirname "$SCRIPT_DIR")"
ENV_FILE="$REDMINE_DIR/.env"

# shellcheck disable=SC1090
[[ -f "$ENV_FILE" ]] && source "$ENV_FILE"

cd "$REDMINE_DIR"

OUTPUT="$(docker compose -f compose.yml exec -T \
  -e REDMINE_TEST_DEV_PASSWORD="${REDMINE_TEST_DEV_PASSWORD:-RedmineNvimDev123!}" \
  -e REDMINE_TEST_OTHER_PASSWORD="${REDMINE_TEST_OTHER_PASSWORD:-RedmineNvimOther123!}" \
  redmine /docker-entrypoint.sh bundle exec rails runner /seed/seed.rb)"

echo "$OUTPUT"

API_KEY="$(echo "$OUTPUT" | grep '^DEVELOPER_API_KEY=' | cut -d= -f2)"

if [[ -z "$API_KEY" ]]; then
  echo "Failed to extract API key from seed output." >&2
  exit 1
fi

# Persist the derived integration-test config (not committed; see .gitignore).
cat > "$REDMINE_DIR/.env.integration" <<EOF
REDMINE_URL=http://localhost:${REDMINE_PORT:-3000}
REDMINE_USER=developer
REDMINE_PASSWORD=${REDMINE_TEST_DEV_PASSWORD:-RedmineNvimDev123!}
REDMINE_API_KEY=${API_KEY}
EOF

echo "Seed complete. Integration test config written to test/redmine/.env.integration"
