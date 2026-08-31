#!/usr/bin/env bash
# Exercise the real Redmine REST API against the local test instance,
# verifying both the happy paths and expected failure modes.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REDMINE_DIR="$(dirname "$SCRIPT_DIR")"
ENV_FILE="$REDMINE_DIR/.env.integration"

if [[ ! -f "$ENV_FILE" ]]; then
  echo "Missing $ENV_FILE. Run scripts/setup.sh first." >&2
  exit 1
fi

# shellcheck disable=SC1090
source "$ENV_FILE"

PASS=0
FAIL=0

check() {
  local desc="$1"
  local expected="$2"
  local actual="$3"
  if [[ "$actual" == "$expected" ]]; then
    echo "PASS: $desc"
    PASS=$((PASS + 1))
  else
    echo "FAIL: $desc (expected $expected, got $actual)"
    FAIL=$((FAIL + 1))
  fi
}

auth_curl() {
  curl -s -o /dev/null -w '%{http_code}' \
    -u "$REDMINE_USER:$REDMINE_PASSWORD" \
    -H "X-Redmine-API-Key: $REDMINE_API_KEY" \
    "$@"
}

code=$(auth_curl "$REDMINE_URL/projects.json")
check "GET /projects.json" "200" "$code"

code=$(auth_curl "$REDMINE_URL/issues.json?project_id=redmine-nvim-test")
check "GET /issues.json (project filter)" "200" "$code"

code=$(auth_curl "$REDMINE_URL/issues.json?project_id=redmine-nvim-test&limit=1")
issue_id=$(curl -s -u "$REDMINE_USER:$REDMINE_PASSWORD" -H "X-Redmine-API-Key: $REDMINE_API_KEY" \
  "$REDMINE_URL/issues.json?project_id=redmine-nvim-test&limit=1" | grep -o '"id":[0-9]*' | head -n1 | cut -d: -f2)
if [[ -n "${issue_id:-}" ]]; then
  code=$(auth_curl "$REDMINE_URL/issues/$issue_id.json?include=journals")
  check "GET /issues/:id.json?include=journals" "200" "$code"
else
  echo "FAIL: could not determine an issue id to fetch"
  FAIL=$((FAIL + 1))
fi

code=$(curl -s -o /dev/null -w '%{http_code}' \
  "$REDMINE_URL/issues.json")
check "GET /issues.json with no credentials at all is rejected" "401" "$code"

code=$(curl -s -o /dev/null -w '%{http_code}' -u "wrong:wrong" \
  -H "X-Redmine-API-Key: $REDMINE_API_KEY" \
  "$REDMINE_URL/issues.json")
check "GET /issues.json with wrong Basic Auth is rejected" "401" "$code"

code=$(auth_curl "$REDMINE_URL/issues/999999.json")
check "GET nonexistent issue returns 404" "404" "$code"

code=$(auth_curl "$REDMINE_URL/issues.json?project_id=redmine-nvim-large&status_id=open&limit=100&offset=0")
check "GET large project issues page 1" "200" "$code"

code=$(auth_curl "$REDMINE_URL/issues.json?project_id=redmine-nvim-large&status_id=open&limit=100&offset=100")
check "GET large project issues page 2 (pagination offset)" "200" "$code"

echo ""
echo "Results: $PASS passed, $FAIL failed"
[[ "$FAIL" -eq 0 ]]
