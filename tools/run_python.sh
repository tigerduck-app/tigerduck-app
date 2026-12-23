#!/bin/sh
# Runs Python for this repository's tools: through uv where it is installed, else python3.
if command -v uv > /dev/null 2>&1; then
  exec uv run --no-project python "$@"
fi
exec python3 "$@"
