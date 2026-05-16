# default: show available recipes
default:
    @just --list

# install all deps incl. dev + Chromium browser
setup:
    uv sync
    uv run playwright install chromium

# run the fetch step (Python only, no Agent involved)
fetch:
    uv run python -m x_collector.fetch --out data/pending.json

# run the write step (consumes summarized.json -> output/*.md)
write:
    uv run python -m x_collector.write --in data/summarized.json

# regenerate the X login session (opens a browser, manual login)
relogin:
    uv run python scripts/generate_storage_state.py

# weekly heartbeat: light fetch to keep storageState alive even on quiet days
heartbeat:
    uv run python -m x_collector.fetch --out data/pending.json --heartbeat

# unit tests with coverage (no failure threshold for fast iteration)
test *ARGS:
    uv run pytest {{ARGS}}

# lint + format check
lint:
    uv run ruff check .
    uv run ruff format --check .

# format
fmt:
    uv run ruff format .
    uv run ruff check --fix .

# type check
typecheck:
    uv run mypy

# everything CI would run, with coverage gate
ci:
    uv run ruff check .
    uv run ruff format --check .
    uv run mypy
    uv run pytest --cov-fail-under=80
