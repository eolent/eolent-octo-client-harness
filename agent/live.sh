#!/usr/bin/env bash
# The live suite: the same application against Ventrata's sandbox (Octo-Env: test). Run by a human or by CI on main, never by the agent,
# never on a pull request. The key comes from OCTO_API_KEY, else from the file OCTO_API_KEY_FILE (default ~/.config/octo/sandbox-key,
# outside every repository). The application's own scripts (dev/up.sh, dev/token.sh, written by the agent) never see it: they run with an
# environment without it, and the harness's agent/lib/set-supplier.sh sends it once to the application's settings API.
# Every booking the suite makes carries the reseller reference prefix "oc-live-" and is cancelled before the suite ends (suites/live/zz-cleanup.hurl).
# Usage: agent/live.sh --app <folder> [file ...]
set -uo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
app=""; files=()
while [[ $# -gt 0 ]]; do
  case "$1" in --app) app="$2"; shift;; *) files+=("$1");; esac
  shift
done
[[ -n "$app" && -d "$app" ]] || { echo "usage: agent/live.sh --app <folder> [file ...]"; exit 1; }
key="${OCTO_API_KEY:-}"
if [[ -z "$key" ]]; then
  f="${OCTO_API_KEY_FILE:-$HOME/.config/octo/sandbox-key}"
  [[ -f "$f" ]] && key="$(tr -d '[:space:]' < "$f")"
fi
[[ -n "$key" ]] || { echo "live: no key (OCTO_API_KEY or OCTO_API_KEY_FILE)"; exit 1; }
suites="$root/suites/live"
if [[ ${#files[@]} -eq 0 ]]; then read -r -a files <<< "$(cd "$suites" && ls ./*.hurl 2>/dev/null | sed 's#^\./##; s/\.hurl$//' | tr '\n' ' ')"; fi
[[ ${#files[@]} -gt 0 ]] || { echo "live: no suite files yet"; exit 0; }
export HOST="${HOST:-http://localhost:8000}"
trap '(cd "$app" && env -u OCTO_API_KEY -u OCTO_API_KEY_FILE bash dev/down.sh) >/dev/null 2>&1' EXIT
(cd "$app" && env -u OCTO_API_KEY -u OCTO_API_KEY_FILE bash dev/up.sh) || { echo "live: dev/up.sh failed"; exit 1; }
token="$(cd "$app" && env -u OCTO_API_KEY -u OCTO_API_KEY_FILE bash dev/token.sh)"
SUPPLIER_KEY="$key" "$root/agent/lib/set-supplier.sh" "$HOST" "$token" "https://api.ventrata.com/octo" || exit 1
unset key
paths=(); for f in "${files[@]}"; do paths+=("$suites/${f%.hurl}.hurl"); done
# zz-cleanup runs last even when a scenario failed: no booking of the suite is left on hold or confirmed.
hurl --test --jobs 1 --error-format long --variable "host=$HOST" --secret "token=$token" --variable "uid=$(date +%s)$$" "${paths[@]}"
code=$?
[[ -f "$suites/zz-cleanup.hurl" ]] && hurl --test --variable "host=$HOST" --secret "token=$token" "$suites/zz-cleanup.hurl" >/dev/null 2>&1
exit $code
