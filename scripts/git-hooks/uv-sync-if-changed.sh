#!/usr/bin/env bash
set -euo pipefail

# After merge/checkout, if pyproject.toml or uv.lock differ from previous HEAD,
# re-sync the environment to avoid silent dependency drift.
changed=$(git diff --name-only HEAD@{1} HEAD 2>/dev/null | grep -E '^(pyproject\.toml|uv\.lock)$' || true)
if [ -n "$changed" ]; then
  echo "[hook] pyproject.toml or uv.lock changed -> running 'uv sync'"
  uv sync
fi
