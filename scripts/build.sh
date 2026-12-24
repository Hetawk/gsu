#!/usr/bin/env bash
# Assembles the single-file `gsu` from src/*.sh and completions/.
# gsu stays one file so install.sh and `gsu update` only ever fetch one thing.
#   scripts/build.sh          rebuild gsu
#   scripts/build.sh --check  fail if gsu is out of date
set -euo pipefail
cd "$(dirname "$0")/.."

emit_completion() {
  printf '_comp_%s() {\ncat <<'\''GSU_COMPLETION_EOF'\''\n' "$1"
  cat "completions/gsu.$1"
  printf 'GSU_COMPLETION_EOF\n}\n\n'
}

assemble() {
  local module number
  for module in src/[0-7]*.sh; do
    cat "$module"
  done
  printf '# ── Shell completions (generated from completions/) ──────────────────────────\n'
  for number in zsh bash fish; do
    emit_completion "$number"
  done
  cat src/[89]*.sh
}

tmp=$(mktemp)
trap 'rm -f "$tmp"' EXIT
assemble > "$tmp"

if [[ "${1:-}" == "--check" ]]; then
  cmp -s "$tmp" gsu || { echo "gsu is out of date; run scripts/build.sh" >&2; exit 1; }
else
  cat "$tmp" > gsu
  chmod 755 gsu
fi
