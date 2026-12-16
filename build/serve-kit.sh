#!/usr/bin/env bash
# Serves the packed kit (.cache/kit, build/pack-kit.sh) from a local npm registry (Verdaccio, pinned) on 127.0.0.1:<port>: the @eolent/*
# packages from the kit only, every other package from npmjs.org (through HTTPS_PROXY when it is set, so the agent's allow-list proxy sees it).
# npm then runs as written: `npx @eolent/web@<version>`, `npm install`, `npm ci` with a lock file that names the kit's version.
# Usage: build/serve-kit.sh <port>    (runs in the foreground; the caller stops it)
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
cache="$root/.cache"; reg="$cache/registry"
port="${1:?usage: build/serve-kit.sh <port>}"
[[ -d "$cache/kit" ]] || { >&2 echo "No packed kit: run build/pack-kit.sh."; exit 1; }
if [[ ! -x "$reg/node_modules/.bin/verdaccio" ]]; then
  mkdir -p "$reg" && npm install --prefix "$reg" --no-audit --no-fund --silent verdaccio@7.2.0 >/dev/null
fi
fresh=0; [[ -d "$reg/storage" ]] || fresh=1
[[ $fresh == 1 ]] && rm -f "$reg/htpasswd"
mkdir -p "$reg/storage"
{
  echo "storage: $reg/storage"
  echo "auth: { htpasswd: { file: $reg/htpasswd, max_users: 1 } }"
  echo "uplinks: { npmjs: { url: https://registry.npmjs.org/ } }"
  echo "packages:"
  echo "  '@eolent/*': { access: \$all, publish: \$authenticated }"
  echo "  '**': { access: \$all, proxy: npmjs }"
  echo "server: { keepAliveTimeout: 60 }"
  [[ -n "${HTTPS_PROXY:-}" ]] && { echo "https_proxy: $HTTPS_PROXY"; echo "http_proxy: $HTTPS_PROXY"; }
  echo "log: { type: stdout, format: pretty, level: warn }"
} > "$reg/config.yaml"
"$reg/node_modules/.bin/verdaccio" --config "$reg/config.yaml" --listen "127.0.0.1:$port" &
pid=$!
trap 'kill $pid 2>/dev/null || true' EXIT INT TERM
for _ in $(seq 120); do curl -sf "http://127.0.0.1:$port/-/ping" >/dev/null && break; sleep 0.5; done
curl -sf "http://127.0.0.1:$port/-/ping" >/dev/null || { >&2 echo "The local registry did not start."; exit 1; }
if [[ $fresh == 1 ]]; then
  # one local user, only to publish the kit; the registry listens on 127.0.0.1 and lives as long as the run
  token=$(curl -sf -X PUT -H 'content-type: application/json' -d '{"name":"kit","password":"kit-local-only"}' \
    "http://127.0.0.1:$port/-/user/org.couchdb.user:kit" | python3 -c 'import json,sys; print(json.load(sys.stdin)["token"])')
  for t in "$cache"/kit/*.tgz; do
    npm publish "$t" --provenance=false --registry "http://127.0.0.1:$port/" --tag src --//127.0.0.1:"$port"/:_authToken="$token" >/dev/null 2>&1 \
      || { >&2 echo "Could not publish $(basename "$t") to the local registry."; exit 1; }
  done
fi
echo "serving $port"
wait $pid
