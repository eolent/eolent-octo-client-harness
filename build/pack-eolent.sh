#!/usr/bin/env bash
# SOURCE MODE: builds the Eolent packages, templates and command line tool of a commit of eolent-dotnet (build/eolent-dotnet-ref.txt) into
# .cache, for a stage that needs code that is not released yet. The packages get a version of their own, <released version>.<suffix>
# (default suffix: src), so they can never be mixed up with the published ones of the same release in a NuGet cache: the version in the
# clone's text (Directory.Build.props, the templates' default, the manifests) is replaced before the build.
# The templates are installed into a .NET home of their own (.cache/home), so the machine's own templates are not touched.
# Usage: build/pack-eolent.sh [--dotnet <40 character commit>] [--suffix <word>]
# Writes .cache/eolent-env.sh: `source` it for DOTNET_CLI_HOME, the feed (RestoreAdditionalProjectSources), the tools and EOLENT_* values.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
cache="$root/.cache"
ref=""; suffix="src"
while [[ $# -gt 0 ]]; do
  case "$1" in --dotnet) ref="${2:-}"; shift;; --suffix) suffix="${2:-}"; shift;; *) >&2 echo "Unknown argument $1."; exit 1;; esac
  shift
done
[[ -n "$ref" ]] || ref="$(tr -d '[:space:]' < "$root/build/eolent-dotnet-ref.txt")"
[[ "$ref" =~ ^[0-9a-f]{40}$ ]] || { >&2 echo "The eolent-dotnet commit must be 40 characters (build/eolent-dotnet-ref.txt or --dotnet)."; exit 1; }
[[ "$suffix" =~ ^[a-z0-9]+$ ]] || { >&2 echo "--suffix is lower-case letters and digits."; exit 1; }
if [[ -f "$cache/eolent-env.sh" && "$(cat "$cache/eolent.built" 2>/dev/null)" == "source $ref $suffix" ]]; then echo "Eolent $ref is already built in $cache."; exit 0; fi
src="$cache/eolent-dotnet"
rm -rf "$src" "$cache/hub" "$cache/feed" "$cache/tools" "$cache/home" "$cache/eolent.built" "$cache/eolent-env.sh"
mkdir -p "$cache/feed" "$cache/home"
git clone -q "${EOLENT_DOTNET_SOURCE:-https://github.com/eolent/eolent-dotnet.git}" "$src"
git -C "$src" checkout -q "$ref"
[[ "$(git -C "$src" rev-parse HEAD)" == "$ref" ]] || { >&2 echo "Checked out $(git -C "$src" rev-parse HEAD), not $ref."; exit 1; }
hubref="$(tr -d '[:space:]' < "$src/build/hub-ref.txt")"
git clone -q "${HUB_SOURCE:-https://github.com/eolent/eolent.git}" "$cache/hub"
git -C "$cache/hub" checkout -q "$hubref"
released=$(sed -n 's:.*<Version>\(.*\)</Version>.*:\1:p' "$src/Directory.Build.props" | head -n 1)
version="$released.$suffix"
# Every text file of the clone that names the released version names the build's version instead (the release pull requests change the same files).
(cd "$src" && git grep -l -F "$released" -- ':!*.lock.json' ':!CHANGELOG.md' ':!docs/**' | while IFS= read -r f; do
  python3 - "$f" "$released" "$version" <<'PY'
import sys
p, old, new = sys.argv[1:4]
s = open(p, encoding="utf-8").read()
open(p, "w", encoding="utf-8").write(s.replace(old, new))
PY
done)
# The SDK that the commit's global.json pins, in .cache/dotnet (Microsoft's install script; the machine's SDKs are not touched).
sdk="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["sdk"]["version"])' "$src/global.json")"
if [[ ! -x "$cache/dotnet/dotnet" ]] || ! "$cache/dotnet/dotnet" --list-sdks | grep -q "^$sdk "; then
  curl -sSfL https://dot.net/v1/dotnet-install.sh -o "$cache/dotnet-install.sh"
  bash "$cache/dotnet-install.sh" --version "$sdk" --install-dir "$cache/dotnet" >/dev/null
fi
export DOTNET_ROOT="$cache/dotnet" PATH="$cache/dotnet:$PATH"
export DOTNET_CLI_HOME="$cache/home" DOTNET_NOLOGO=1 DOTNET_CLI_TELEMETRY_OPTOUT=1
(cd "$src" && dotnet restore Eolent.sln >"$cache/pack.log" 2>&1 \
  && dotnet build Eolent.sln --no-restore -c Release -p:EolentHubPath="$cache/hub" >>"$cache/pack.log" 2>&1 \
  && dotnet pack Eolent.sln -c Release --no-build -p:EolentHubPath="$cache/hub" -o "$cache/feed" >>"$cache/pack.log" 2>&1) || { tail -n 30 "$cache/pack.log" >&2; exit 1; }
for t in "$src"/templates/*/; do dotnet new install "$t" >/dev/null; done
(cd "$(mktemp -d)" && dotnet tool install Eolent.Cli --tool-path "$cache/tools" --add-source "$cache/feed" --version "$version" >/dev/null)
cat > "$cache/eolent-env.sh" <<ENV
# Source this: the Eolent tools, the feed and the .NET home of the build.
export DOTNET_ROOT="$cache/dotnet"
export DOTNET_CLI_HOME="$cache/home" DOTNET_NOLOGO=1 DOTNET_CLI_TELEMETRY_OPTOUT=1
export RestoreAdditionalProjectSources="$cache/feed"
export PATH="$cache/tools:$cache/dotnet:\$PATH"
export EOLENT_FROM=source EOLENT_VERSION="$version" EOLENT_COMMIT="$ref" EOLENT_HUB_COMMIT="$hubref"
ENV
echo "source $ref $suffix" > "$cache/eolent.built"
echo "Eolent $version ($ref) is built in $cache."
