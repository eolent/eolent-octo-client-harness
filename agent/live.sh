#!/usr/bin/env bash
# The live suite: the same application against Ventrata's sandbox (Octo-Env: test). Run by a human or by CI on main, never by the agent,
# never on a pull request. The key comes from OCTO_API_KEY, else from the file OCTO_API_KEY_FILE (default ~/.config/octo/sandbox-key,
# outside every repository). The application's own scripts (dev/up.sh, dev/token.sh, written by the agent) never see it: they run with an
# environment without it, and the harness's agent/lib/set-supplier.sh sends it once to the application's settings API.
# Every booking the suite makes carries the reseller reference prefix "oc-live-"; whatever of them is still held or confirmed when the
# suite ends is cancelled through the application (cleanup below), so the sandbox keeps none.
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
# Ventrata refuses a request with an empty Octo-Capabilities header, the application's default: the suite asks for octo/pricing.
SUPPLIER_KEY="$key" SUPPLIER_CAPABILITIES="octo/pricing" "$root/agent/lib/set-supplier.sh" "$HOST" "$token" "https://api.ventrata.com/octo" || exit 1
unset key
paths=(); for f in "${files[@]}"; do paths+=("$suites/${f%.hurl}.hurl"); done
hurl --test --jobs 1 --error-format long --variable "host=$HOST" --secret "token=$token" --variable "uid=$(date +%s)$$" "${paths[@]}"
code=$?
# The cleanup runs even when a scenario failed: no booking of the suite is left on hold or confirmed at the sandbox.
# Every page of the bookings is read (cursor, nextCursor); a page that cannot be read fails the run, never skips the cleanup.
ids=(); cursor=""
while :; do
  page="$(curl -sf "$HOST/api/v1/bookings?limit=100${cursor:+&cursor=$cursor}" -H "Authorization: Bearer $token")" \
    && found="$(jq -r '.items[] | select((.resellerReference // "") | startswith("oc-live-")) | select(.status == "OnHold" or .status == "Confirmed") | .id' <<< "$page")" \
    || { echo "live: cleanup could not list the bookings"; exit 1; }
  # shellcheck disable=SC2206 # the ids are UUIDs, one a line
  ids+=($found)
  cursor="$(jq -r '.nextCursor // empty | @uri' <<< "$page")"
  [[ -n "$cursor" ]] || break
done
left=0
for id in ${ids[@]+"${ids[@]}"}; do
  status="$(curl -s -o /dev/null -w '%{http_code}' -X POST "$HOST/api/v1/bookings/$id/actions/cancel" -H "Authorization: Bearer $token" \
    -H 'Content-Type: application/json' -d '{"reason": "live suite cleanup"}')"
  [[ "$status" == 2* ]] || { echo "live: cleanup could not cancel booking $id ($status)"; left=1; }
done
[[ $code -eq 0 && $left -eq 0 ]] || exit 1
