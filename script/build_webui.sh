#!/bin/zsh
set -euo pipefail

cd "$(dirname "$0")/.."
if ! command -v bun >/dev/null 2>&1; then
  echo "bun is required to build WebUI." >&2
  exit 1
fi

cd WebUI
bun run typecheck
bun run build
