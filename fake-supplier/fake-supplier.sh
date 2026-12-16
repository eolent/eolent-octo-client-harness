#!/usr/bin/env bash
# The fake supplier as a command (on the agent's path as `fake-supplier`): fake-supplier [--port N]. Key: fake-key.
here="$(cd "$(dirname "$(readlink -f "$0" 2>/dev/null || echo "$0")")" && pwd)"
exec node "$here/server.mjs" "$@"
