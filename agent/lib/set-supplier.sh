#!/usr/bin/env bash
# The harness, not the application's scripts, gives the running application its supplier connection: PUT /api/v1/settings/<name> with the
# token of dev/token.sh. The key is read from this script's own environment (SUPPLIER_KEY) and sent once, in the body, to the local host.
# SUPPLIER_CAPABILITIES, when set, goes to Octo.Supplier.Capabilities.
# Usage: SUPPLIER_KEY=... [SUPPLIER_CAPABILITIES=...] agent/lib/set-supplier.sh <host> <token> <base address>
set -euo pipefail
host="$1"; token="$2"; address="$3"
put() {
  local name="$1" body code
  body="$(jq -cn --arg v "$2" '{value: $v}')"
  code="$(curl -s -o /dev/null -w '%{http_code}' -X PUT "$host/api/v1/settings/$name" \
    -H "Authorization: Bearer $token" -H 'Content-Type: application/json' --data-binary @- <<< "$body")"
  [[ "$code" == 2* ]] || { echo "set-supplier: PUT /api/v1/settings/$name answered $code"; return 1; }
}
put Octo.Supplier.BaseAddress "$address"
put Octo.Supplier.ApiKey "${SUPPLIER_KEY:?SUPPLIER_KEY is not set}"
[[ -z "${SUPPLIER_CAPABILITIES:-}" ]] || put Octo.Supplier.Capabilities "$SUPPLIER_CAPABILITIES"
