#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
# Tests must not depend on your Redmine credentials or time zone.
unset $(env | grep -o '^REDMINE_[A-Z_]*')
export TZ=UTC
PLENARY_DIR="$(find "$HOME/.local/share/nvim/site/pack" -maxdepth 3 -type d -name plenary.nvim 2>/dev/null | head -n1 || true)"
if [[ -z "$PLENARY_DIR" ]]; then
  echo "plenary.nvim not found under ~/.local/share/nvim/site/pack (see README: Unit tests)" >&2
  exit 1
fi

nvim --headless --noplugin -u NONE \
  -c "set rtp+=${ROOT}" \
  -c "set rtp+=${PLENARY_DIR}" \
  -c "runtime plugin/plenary.vim" \
  -c "lua require('plenary.busted')" \
  -c "PlenaryBustedDirectory test/unit { minimal_init = '' }"
