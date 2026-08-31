#!/usr/bin/env bash
# Tear down the local Redmine test environment, including its data volumes,
# and bring up a fresh instance with deterministic seed data.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REDMINE_DIR="$(dirname "$SCRIPT_DIR")"

cd "$REDMINE_DIR"
docker compose -f compose.yml down -v

"$SCRIPT_DIR/setup.sh"
