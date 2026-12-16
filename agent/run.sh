#!/usr/bin/env bash
# Runs the agent for one stage, headless, in a folder of its own, and records the run under agent/runs/<id>/.
# Usage: agent/run.sh <stage> [--model <id>] [--budget <usd>] [--timeout <seconds>]
#   stage    oc2 ... oc6 (agent/stages/<stage>.md, and agent/stages/<stage>.files: the contract suite's files that decide)
# The client is Claude Code in print mode (CLAUDE_BIN or `claude`); settings of the user, skills and memory are off; the tools are the
# shell, the file tools and the eolent MCP server. The agent's network goes through agent/lib/allow-proxy.mjs (the package feeds, the
# model, the documentation; not the supplier), its environment starts empty (no key), and a stage is judged against the fake supplier.
# The key's rule is that it never lands in a committed file: the run's files are scanned for it at the end.
# The work folder is ${OC_WORK_BASE:-$TMPDIR}/octo-<id>/work; for a stage after oc2 it starts as a copy of the application repository
# (APP_DIR, else the sibling ../eolent-dotnet-octo-client).
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
stage="${1:?usage: agent/run.sh <stage>}"; shift
model="${MODEL:-claude-opus-5-5}"; budget="${BUDGET_USD:-40}"; timeout="${TIMEOUT_SECONDS:-7200}"
while [[ $# -gt 0 ]]; do
  case "$1" in --model) model="$2"; shift;; --budget) budget="$2"; shift;; --timeout) timeout="$2"; shift;; esac
  shift
done
claude="${CLAUDE_BIN:-$(command -v claude || true)}"
[[ -x "$claude" ]] || { echo "No Claude Code binary: set CLAUDE_BIN."; exit 1; }
[[ -f "$root/agent/stages/$stage.md" ]] || { echo "No stage $stage (agent/stages/$stage.md)."; exit 1; }
version="$(tr -d '[:space:]' < "$root/build/eolent-version.txt")"


id="$stage-$(date -u +%Y%m%dT%H%M%SZ)"
run="$root/agent/runs/$id"; raw="$root/agent/raw/$id"
base="${OC_WORK_BASE:-${TMPDIR:-/tmp}}/octo-$id"
work="$base/work"; inputs="$base/inputs"
mkdir -p "$run" "$raw" "$work" "$base/bin"

"$root/build/fetch-inputs.sh" "$inputs"
# EOLENT_FROM=published (default): the tool of build/eolent-version.txt from nuget.org, installed into the run's folder.
# EOLENT_FROM=source: build/pack-eolent.sh builds the commit of build/eolent-dotnet-ref.txt with a version of its own, with its feed and templates.
source_env=()
if [[ "${EOLENT_FROM:-published}" == source ]]; then
  "$root/build/pack-eolent.sh" ${EOLENT_SUFFIX:+--suffix "$EOLENT_SUFFIX"}
  # the web kit of build/eolent-react-ref.txt with the same version, served by a local registry once the proxy is up (below)
  "$root/build/pack-kit.sh" ${EOLENT_SUFFIX:+--suffix "$EOLENT_SUFFIX"}
  # shellcheck disable=SC1091
  source "$root/.cache/eolent-env.sh"
  version="$EOLENT_VERSION"
  mkdir -p "$base/tools" && ln -sf "$root/.cache/tools/eolent" "$base/tools/eolent"
  source_env=(DOTNET_ROOT="$DOTNET_ROOT" DOTNET_CLI_HOME="$DOTNET_CLI_HOME" RestoreAdditionalProjectSources="$RestoreAdditionalProjectSources")
else
  dotnet tool install Eolent.Cli --version "$version" --tool-path "$base/tools" >/dev/null
fi
if [[ "$stage" != oc2 && "$stage" != oc6 ]]; then
  app="${APP_DIR:-$root/../eolent-dotnet-octo-client}"
  [[ -d "$app" ]] || { echo "No application folder $app: set APP_DIR."; exit 1; }
  rsync -a --exclude /.git --exclude /.github --exclude bin --exclude obj --exclude node_modules "$app/" "$work/"
fi
ln -sf "$root/agent/oracle.sh" "$base/bin/oracle"
ln -sf "$root/fake-supplier/fake-supplier.sh" "$base/bin/fake-supplier"

files="$(cat "$root/agent/stages/$stage.files" 2>/dev/null | tr '\n' ' ')"
printf '{ "mcpServers": { "eolent": { "command": "%s", "args": ["mcp"] } } }\n' "$base/tools/eolent" > "$base/mcp.json"
{ echo "INPUTS: $inputs"; echo "STAGE: $stage"; echo "ORACLE FILES: $files"; [[ "${EOLENT_FROM:-}" == source ]] && echo "EOLENT: $EOLENT_VERSION, built from an unreleased commit into a local package feed (already configured); it is not on nuget.org, and other Eolent versions in the NuGet cache are not the one you use. Its web kit (@eolent/*) of the same version comes from a local npm registry that npm is already set to use."; echo; cat "$root/agent/brief.md"; echo; cat "$root/agent/stages/$stage.md"; if [[ "$stage" == oc6 ]]; then for s in oc2 oc3 oc4 oc5; do echo; cat "$root/agent/stages/$s.md"; done; fi; } > "$run/prompt.md"

# The allow-list proxy, logged into the run's folder.
proxy_log="$run/network.jsonl"; : > "$proxy_log"
node "$root/agent/lib/allow-proxy.mjs" --port 0 --log "$proxy_log" > "$raw/proxy.out" 2>&1 &
proxy_pid=$!
trap 'kill $proxy_pid 2>/dev/null || true' EXIT
for _ in $(seq 50); do grep -q '^listening' "$raw/proxy.out" 2>/dev/null && break; sleep 0.1; done
proxy_port="$(sed -n 's/^listening //p' "$raw/proxy.out")"
[[ -n "$proxy_port" ]] || { echo "The allow-list proxy did not start."; exit 1; }
if [[ "${EOLENT_FROM:-published}" == source ]]; then
  kit_port="${KIT_PORT:-4873}"
  HTTPS_PROXY="http://127.0.0.1:$proxy_port" "$root/build/serve-kit.sh" "$kit_port" > "$raw/kit.out" 2>&1 &
  kit_pid=$!
  trap 'kill $proxy_pid $kit_pid 2>/dev/null || true' EXIT
  for _ in $(seq 240); do grep -q '^serving' "$raw/kit.out" 2>/dev/null && break; kill -0 $kit_pid 2>/dev/null || break; sleep 0.5; done
  grep -q '^serving' "$raw/kit.out" || { echo "The local registry of the kit did not start: $raw/kit.out"; exit 1; }
  source_env+=(NPM_CONFIG_REGISTRY="http://127.0.0.1:$kit_port/")
fi

{
  echo "# Provenance of run $id"
  echo
  echo "- Stage: $stage"
  echo "- Started: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
  echo "- Client: $("$claude" --version 2>&1 | head -n 1), print mode, settings of the user off (--setting-sources project), skills off, memory off"
  echo "- Model: $model (budget limit $budget USD, wall-clock limit $timeout s)"
  if [[ "${EOLENT_FROM:-published}" == source ]]; then echo "- Packages: source"; echo "- Eolent: $version, eolent-dotnet commit $EOLENT_COMMIT, hub documents commit $EOLENT_HUB_COMMIT (build/pack-eolent.sh); web kit eolent-react commit $(tr -d '[:space:]' < "$root/build/eolent-react-ref.txt") (build/pack-kit.sh, served by build/serve-kit.sh)"; else echo "- Packages: published"; echo "- Eolent: $version from nuget.org and npm"; fi
  echo "- Inputs: build/inputs.txt of the repository commit below (each file's SHA-256 checked)"
  echo "- Repository commit the run started from: $(git -C "$root" rev-parse HEAD 2>/dev/null || echo none)"
  echo "- Tools offered: Bash, Read, Write, Edit, Glob, Grep, and the MCP server eolent (stdio, eolent mcp)"
  echo "- Network: through the allow-list proxy (agent/lib/allow-proxy.mjs), every attempt in network.jsonl; the sandbox key is not in the agent's environment"
  echo "- The run's files: transcript.jsonl (redacted), metrics.json, oracle.jsonl, network.jsonl, network-audit.json, final-message.md, interventions.md"
} > "$run/PROVENANCE.md"
echo "None recorded. (A human edit of the application, or a hint to the agent that the brief and Eolent's documents do not hold, is written here with its reason.)" > "$run/interventions.md"

echo "Run $id: working in $work"
# env -i: the agent starts from a known environment; the key and every other variable of this shell stay out.
env -i HOME="$HOME" USER="${USER:-}" DOTNET_CLI_TELEMETRY_OPTOUT=1 TMPDIR="${TMPDIR:-/tmp}" LANG="${LANG:-en_US.UTF-8}" TERM=dumb \
  PATH="$base/bin:$base/tools:${NODE_HOME:+$NODE_HOME:}$PATH" \
  HTTPS_PROXY="http://127.0.0.1:$proxy_port" HTTP_PROXY="http://127.0.0.1:$proxy_port" \
  https_proxy="http://127.0.0.1:$proxy_port" http_proxy="http://127.0.0.1:$proxy_port" \
  NO_PROXY="localhost,127.0.0.1,::1" no_proxy="localhost,127.0.0.1,::1" \
  ANTHROPIC_API_KEY="${ANTHROPIC_API_KEY:-}" CLAUDE_CODE_OAUTH_TOKEN="${CLAUDE_CODE_OAUTH_TOKEN:-}" \
  CLAUDE_CODE_DISABLE_AUTO_MEMORY=1 DISABLE_TELEMETRY=1 ${source_env[@]+"${source_env[@]}"} \
  OC_INPUTS="$inputs" ORACLE_APP="$work" ORACLE_LOG="$run/oracle.jsonl" ORACLE_FILES="$files" OC_SUITES="$root/suites" \
  python3 "$root/agent/lib/harness.py" drive --raw "$raw" --cwd "$work" --timeout "$timeout" -- \
  "$claude" -p "$(cat "$run/prompt.md")" --model "$model" --output-format stream-json --verbose \
  --mcp-config "$base/mcp.json" --strict-mcp-config --setting-sources project --disable-slash-commands \
  --tools "Bash,Read,Write,Edit,Glob,Grep" --allowedTools "Bash" "Read" "Write" "Edit" "Glob" "Grep" "mcp__eolent" \
  --permission-mode bypassPermissions --add-dir "$inputs" --max-budget-usd "$budget" || true
python3 "$root/agent/lib/harness.py" finish --run "$run" --raw "$raw"
python3 "$root/agent/lib/harness.py" redact "$run/prompt.md"
# The work archive leaves out build output, dependencies, git, logs, and the dev scripts' state (.run, .dev: process ids, the generated development password).
tar -C "$base" --exclude=bin --exclude=obj --exclude=node_modules --exclude=.git --exclude=dist --exclude=.run --exclude='*.log' --exclude=.dev -czf "$run/work.tar.gz" work
for f in FINDINGS.md NOTES.md; do [[ -f "$work/$f" ]] && cp "$work/$f" "$run/$f"; done
# A run whose files hold the key is not kept: the scan reads the value from this shell, never from the agent's.
code=0; python3 "$root/agent/lib/leak_check.py" "$run" || code=$?
if [[ $code -eq 2 ]]; then
  echo "The run's files were not checked: no key on this machine. Check them (agent/lib/leak_check.py agent/runs/$id) before they are committed; CI checks the pull request."
elif [[ $code -ne 0 ]]; then
  echo "The key is in the run's files: the run is refused. Rotate the key if anything left this machine."
  exit 1
fi
echo "Finished $id. Then: agent/live.sh against the work folder, and the review of FINDINGS.md."
