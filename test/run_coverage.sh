#!/usr/bin/env bash
# Runs the unit test suite under luacov and prints a per-file coverage
# report. Requires plenary.nvim (see run_unit_tests.sh) plus luacov
# (`luarocks install luacov`) on LUA_PATH.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PLENARY_DIR="$(find "$HOME/.local/share/nvim/site/pack" -maxdepth 3 -type d -name plenary.nvim 2>/dev/null | head -n1 || true)"
if [[ -z "$PLENARY_DIR" ]]; then
  echo "plenary.nvim not found under ~/.local/share/nvim/site/pack (see README: Unit tests)" >&2
  exit 1
fi

cd "$ROOT"
# Tests must not depend on your Redmine credentials or time zone.
unset $(env | grep -o '^REDMINE_[A-Z_]*')
export TZ=UTC
rm -f luacov.stats.out luacov.report.out luacov.report.html

if command -v luarocks >/dev/null 2>&1; then
  eval "$(luarocks path)"
fi

nvim --headless --noplugin -u NONE \
  -c "set rtp+=${ROOT}" \
  -c "set rtp+=${PLENARY_DIR}" \
  -c "runtime plugin/plenary.vim" \
  -c "lua require('plenary.busted')" \
  -c "PlenaryBustedDirectory test/unit { minimal_init = 'test/coverage_init.lua', sequential = true }"

# .luacov's reportfile is shared by every reporter; run the html one
# first and move its output aside before the default (plain-text)
# reporter writes over the same file for the terminal summary below.
luacov -r html
mv luacov.report.out luacov.report.html
luacov

echo
awk '/^Summary$/{p=1} p' luacov.report.out
echo
echo "HTML report: luacov.report.html"
