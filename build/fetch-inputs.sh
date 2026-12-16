#!/usr/bin/env bash
# Fetches the pinned OCTO documentation (build/inputs.txt) into a folder and checks each file's SHA-256.
# Usage: build/fetch-inputs.sh <folder>          exit 1 when a file is missing or changed (the run is refused)
#        build/fetch-inputs.sh --pin              fetches again and rewrites the hashes of build/inputs.txt (read the change first)
# The documentation is Ventrata's text: it is fetched at run time and never committed.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
list="$root/build/inputs.txt"
pin=0
if [[ "${1:-}" == --pin ]]; then pin=1; dest="$(mktemp -d)"; else dest="${1:?usage: build/fetch-inputs.sh <folder> | --pin}"; fi
mkdir -p "$dest/docs"
changed=0
tmp_list="$(mktemp)"
while IFS= read -r line; do
  if [[ -z "$line" || "$line" == \#* ]]; then echo "$line" >> "$tmp_list"; continue; fi
  read -r name sha url <<< "$line"
  if ! curl -sfL --retry 2 "$url" -o "$dest/$name"; then echo "fetch-inputs: cannot fetch $name"; exit 1; fi
  got="$(shasum -a 256 "$dest/$name" | cut -d' ' -f1)"
  if [[ "$got" != "$sha" ]]; then
    changed=$((changed + 1))
    echo "fetch-inputs: $name changed since it was pinned"
  fi
  echo "$name $got $url" >> "$tmp_list"
done < "$list"
if [[ $pin -eq 1 ]]; then
  mv "$tmp_list" "$list"
  echo "fetch-inputs: $changed file(s) pinned again; the fetched files are in $dest for reading"
  exit 0
fi
rm -f "$tmp_list"
if [[ $changed -gt 0 ]]; then echo "fetch-inputs: $changed file(s) changed: read the change, then build/fetch-inputs.sh --pin"; exit 1; fi
chmod -R a-w "$dest"
echo "fetch-inputs: $(grep -cv '^#' "$list") file(s) in $dest"
