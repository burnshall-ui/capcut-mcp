#!/bin/sh
# Starts the CapCut MCP server on macOS/Linux (point your MCP client at this file).
#
# Prefers the prebuilt release (fast start, no compile step, no _build lock).
# Build or refresh it with:  MIX_ENV=prod mix release --overwrite
# Without a release it falls back to `mix run --no-halt`, which needs Elixir on PATH.
DIR="$(cd "$(dirname "$0")" && pwd)"
REL="$DIR/_build/prod/rel/capcut_mcp/bin/capcut_mcp"

if [ -x "$REL" ]; then
  exec "$REL" start
fi

echo "capcut-mcp: no release found, falling back to 'mix run' (slower start)." >&2
echo "capcut-mcp: build one with: MIX_ENV=prod mix release --overwrite" >&2
cd "$DIR" || exit 1
exec mix run --no-halt
