#!/usr/bin/env bash
# SOURCE MODE, the web kit: packs the @eolent/* packages of a commit of eolent-react (build/eolent-react-ref.txt) into .cache/kit, with the
# version of the Eolent source build (<released>.<suffix>, the same as build/pack-eolent.sh), so `eolent web add` and npm find the kit of
# the application's own version. build/serve-kit.sh serves them from a local registry.
# Usage: build/pack-kit.sh [--react <40 character commit>] [--suffix <word>]
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
# eolent-react asks for a recent Node (its engines field): NODE_HOME, when set, is put first on PATH.
[[ -n "${NODE_HOME:-}" ]] && export PATH="$NODE_HOME:$PATH"
cache="$root/.cache"
ref=""; suffix="src"
while [[ $# -gt 0 ]]; do
  case "$1" in --react) ref="${2:-}"; shift;; --suffix) suffix="${2:-}"; shift;; *) >&2 echo "Unknown argument $1."; exit 1;; esac
  shift
done
[[ -n "$ref" ]] || ref="$(tr -d '[:space:]' < "$root/build/eolent-react-ref.txt")"
[[ "$ref" =~ ^[0-9a-f]{40}$ ]] || { >&2 echo "The eolent-react commit must be 40 characters (build/eolent-react-ref.txt or --react)."; exit 1; }
if [[ -d "$cache/kit" && "$(cat "$cache/kit.built" 2>/dev/null)" == "source $ref $suffix" ]]; then echo "The kit of $ref is already packed in $cache/kit."; exit 0; fi
src="$cache/eolent-react"
rm -rf "$src" "$cache/kit" "$cache/kit.built" "$cache/registry/storage"
git clone -q "${EOLENT_REACT_SOURCE:-https://github.com/eolent/eolent-react.git}" "$src"
git -C "$src" checkout -q "$ref"
[[ "$(git -C "$src" rev-parse HEAD)" == "$ref" ]] || { >&2 echo "Checked out $(git -C "$src" rev-parse HEAD), not $ref."; exit 1; }
released=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["version"])' "$src/packages/core/package.json")
version="$released.$suffix"
# The packages' own versions and the web template (its package.json and lock file name the kit's version) take the build's version.
(cd "$src" && git grep -l -F "\"$released\"" -- 'packages/*/package.json' 'packages/web/template/**' 'scripts/**' | while IFS= read -r f; do
  python3 - "$f" "$released" "$version" <<'PY'
import sys
p, old, new = sys.argv[1:4]
s = open(p, encoding="utf-8").read()
open(p, "w", encoding="utf-8").write(s.replace('"' + old + '"', '"' + new + '"'))
PY
done)
(cd "$src" && pnpm install --frozen-lockfile > "$cache/kit-build.log" 2>&1 && pnpm build >> "$cache/kit-build.log" 2>&1) || { >&2 echo "The kit did not build: $cache/kit-build.log"; exit 1; }
(true)
mkdir -p "$cache/kit"
for d in "$src"/packages/*/; do
  [[ "$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("private", False))' "$d/package.json")" == False ]] || continue
  (cd "$d" && pnpm pack --pack-destination "$cache/kit" >/dev/null)
done
ls "$cache"/kit/eolent-web-"$version".tgz >/dev/null || { >&2 echo "No @eolent/web $version was packed."; exit 1; }
echo "source $ref $suffix" > "$cache/kit.built"
echo "The kit $version ($ref) is packed in $cache/kit: $(ls "$cache/kit" | wc -l | tr -d ' ') packages."
