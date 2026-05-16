#!/usr/bin/env bash
set -euo pipefail

# Reject any commit that stages files under secrets/
staged=$(git diff --cached --name-only | grep -E '^secrets/' || true)
if [ -n "$staged" ]; then
  echo "ERROR: refusing to commit files under secrets/:"
  echo "$staged" | sed 's/^/  - /'
  exit 1
fi
