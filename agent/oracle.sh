#!/usr/bin/env bash
# The contract suite: starts the fake supplier and the application (dev/up.sh), points the application at the fake (agent/lib/set-supplier.sh), runs the
# Hurl files against it, stops both, and records the run. No key of a real supplier is used or needed.
# Usage: oracle [--running] [--app <folder>] [file ...]   (file: a name under suites/contract without .hurl; none: the stage's files)
#        The file name `web` is not a Hurl file: it runs the web project's own checks (npm ci, typecheck, tests, build) in <app>/web.
# Environment: ORACLE_APP (the application, default the current folder), ORACLE_FILES (the stage's files), ORACLE_LOG (jsonl to append to),
#              OC_SUITES (the suites folder), FAKE_PORT (default 8099), HOST (the application, default http://localhost:8000)
set -uo pipefail
here="$(cd "$(dirname "$(readlink -f "$0" 2>/dev/null || echo "$0")")" && pwd)"
root="$(cd "$here/.." && pwd)"
suites="${OC_SUITES:-$root/suites}/contract"
running=0; app="${ORACLE_APP:-$PWD}"; files=()
while [[ $# -gt 0 ]]; do
  case "$1" in
    -h|--help) sed -n '4,7s/^# \{0,1\}//p' "$0"; exit 0;;
    --running) running=1;; --app) app="$2"; shift;; -*) echo "oracle: unknown option $1 (oracle --help)"; exit 2;; *) files+=("$1");;
  esac
  shift
done
if [[ ${#files[@]} -eq 0 ]]; then read -r -a files <<< "${ORACLE_FILES:-$(cd "$suites" && ls ./*.hurl 2>/dev/null | sed 's#^\./##; s/\.hurl$//' | tr '\n' ' ')}"; fi
[[ ${#files[@]} -gt 0 ]] || { echo "oracle: no suite files"; exit 1; }
export HOST="${HOST:-http://localhost:8000}"
fake_port="${FAKE_PORT:-8099}"
fake="http://127.0.0.1:$fake_port"
start=$(date +%s); status=""; out="$(mktemp)"

PAGE_SIZE="${FAKE_PAGE_SIZE:-2}" node "$root/fake-supplier/server.mjs" --port "$fake_port" > "$out.fake" 2>&1 &
fake_pid=$!
cleanup() { kill "$fake_pid" 2>/dev/null || true; [[ $running -eq 1 ]] || (cd "$app" && bash dev/down.sh) >/dev/null 2>&1; rm -f "$out" "$out.fake"; }
trap cleanup EXIT
for _ in $(seq 50); do curl -sf "$fake/__fake/log" >/dev/null 2>&1 && break; sleep 0.1; done

if [[ $running -eq 0 ]]; then
  if ! (cd "$app" && bash dev/up.sh); then echo "oracle: dev/up.sh failed"; status=startup-failed; fi
fi
if [[ -z "$status" ]]; then
  token="$(cd "$app" && bash dev/token.sh 2>/dev/null)"
  if [[ -z "$token" ]]; then
    echo "oracle: dev/token.sh printed no token"; status=startup-failed
  elif ! SUPPLIER_KEY=fake-key "$root/agent/lib/set-supplier.sh" "$HOST" "$token" "$fake"; then
    status=startup-failed
  else
    paths=(); web=0; for f in "${files[@]}"; do if [[ "$f" == web ]]; then web=1; else paths+=("$suites/${f%.hurl}.hurl"); fi; done
    code=0
    if [[ ${#paths[@]} -gt 0 ]]; then
      hurl --test --jobs 1 --error-format long --variable "host=$HOST" --variable "fake=$fake" --secret "token=$token" \
        --variable "uid=$(date +%s)$$" "${paths[@]}" > "$out" 2>&1
      code=$?
    fi
    if [[ $web -eq 1 ]]; then
      if [[ ! -f "$app/web/package.json" ]]; then
        echo "oracle: web: there is no web project (web/package.json)" >> "$out"; code=1
      elif ! (cd "$app/web" && npm ci --no-audit --no-fund && npm run typecheck && npm test && npm run build) >> "$out.web" 2>&1; then
        { echo "oracle: web: the web project's checks failed (npm ci, typecheck, test, build):"; tail -n 60 "$out.web"; } >> "$out"; code=1
      else
        echo "oracle: web: npm ci, typecheck, tests and build passed" >> "$out"
      fi
      rm -f "$out.web"
    fi
    status=$([[ $code -eq 0 ]] && echo green || echo red)
    cat "$out"
  fi
fi
if [[ -n "${ORACLE_LOG:-}" ]]; then
  python3 - "$ORACLE_LOG" "$status" "$start" "$out" "${files[*]}" <<'PY'
import json, re, sys, time
log, status, start, out, files = sys.argv[1:6]
try:
    text = open(out, errors="replace").read()
except FileNotFoundError:
    text = ""
m = re.search(r"Executed files:\s+(\d+).*?Succeeded files:\s+(\d+).*?Failed files:\s+(\d+)", text, re.S)
rec = {"at": time.strftime("%Y-%m-%dT%H:%M:%S%z"), "files": files.split(), "status": status, "seconds": int(time.time()) - int(start)}
if m: rec.update(executed=int(m[1]), succeeded=int(m[2]), failed=int(m[3]))
open(log, "a").write(json.dumps(rec) + "\n")
PY
fi
[[ "$status" == green ]]
