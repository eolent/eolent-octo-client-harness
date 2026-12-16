#!/usr/bin/env bash
# Runs the agent for one stage, headless, in a folder of its own, and records the run under agent/runs/<id>/.
# Usage: agent/run.sh <stage> [--model <id>] [--budget <usd>] [--timeout <seconds>]
#   stage    oc2 ... oc6 (agent/stages/<stage>.md, and agent/stages/<stage>.files: the contract suite's files that decide)
# The client is Claude Code in print mode (CLAUDE_BIN or `claude`); settings of the user, skills and memory are off; the tools are the
# shell, the file tools and the eolent MCP server. The agent's network goes through agent/lib/allow-proxy.mjs (the package feeds, the
# model, the documentation; not the supplier). The proxy is a fence for tools that honour it, not what protects the key: the key is
# protected by NOT BEING READABLE on this machine while the agent runs. The run refuses to start while the key file exists (move it to a
# password manager or another machine for the run; bring it back for agent/live.sh), and the agent gets a HOME of its own.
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
key_file="${OCTO_API_KEY_FILE:-$HOME/.config/octo/sandbox-key}"
if [[ -e "$key_file" ]]; then
  echo "The sandbox key file $key_file exists: the agent could read it. Move it off this machine (or out of reach of this user) for the run."; exit 1
fi
[[ -n "${CLAUDE_CODE_OAUTH_TOKEN:-}${ANTHROPIC_API_KEY:-}" ]] || { echo "The agent has a HOME of its own: give it CLAUDE_CODE_OAUTH_TOKEN (claude setup-token) or ANTHROPIC_API_KEY."; exit 1; }

id="$stage-$(date -u +%Y%m%dT%H%M%SZ)"
run="$root/agent/runs/$id"; raw="$root/agent/raw/$id"
base="${OC_WORK_BASE:-${TMPDIR:-/tmp}}/octo-$id"
work="$base/work"; inputs="$base/inputs"
mkdir -p "$run" "$raw" "$work" "$base/bin" "$base/home"
# Docker Desktop finds its socket through the user's ~/.docker; the agent's HOME has none, so the endpoint is given directly.
docker_host="${DOCKER_HOST:-$(docker context inspect --format '{{.Endpoints.docker.Host}}' 2>/dev/null || true)}"

"$root/build/fetch-inputs.sh" "$inputs"
# The Eolent tool of the pinned version, installed into the run's folder (not the machine's tools).
dotnet tool install Eolent.Cli --version "$version" --tool-path "$base/tools" >/dev/null
if [[ "$stage" != oc2 ]]; then
  app="${APP_DIR:-$root/../eolent-dotnet-octo-client}"
  [[ -d "$app" ]] || { echo "No application folder $app: set APP_DIR."; exit 1; }
  rsync -a --exclude /.git --exclude /.github --exclude bin --exclude obj --exclude node_modules "$app/" "$work/"
fi
ln -sf "$root/agent/oracle.sh" "$base/bin/oracle"
ln -sf "$root/fake-supplier/fake-supplier.sh" "$base/bin/fake-supplier"

files="$(cat "$root/agent/stages/$stage.files" 2>/dev/null | tr '\n' ' ')"
printf '{ "mcpServers": { "eolent": { "command": "%s", "args": ["mcp"] } } }\n' "$base/tools/eolent" > "$base/mcp.json"
{ echo "INPUTS: $inputs"; echo "STAGE: $stage"; echo "ORACLE FILES: $files"; echo; cat "$root/agent/brief.md"; echo; cat "$root/agent/stages/$stage.md"; } > "$run/prompt.md"

# The allow-list proxy, logged into the run's folder.
proxy_log="$run/network.jsonl"; : > "$proxy_log"
node "$root/agent/lib/allow-proxy.mjs" --port 0 --log "$proxy_log" > "$raw/proxy.out" 2>&1 &
proxy_pid=$!
trap 'kill $proxy_pid 2>/dev/null || true' EXIT
for _ in $(seq 50); do grep -q '^listening' "$raw/proxy.out" 2>/dev/null && break; sleep 0.1; done
proxy_port="$(sed -n 's/^listening //p' "$raw/proxy.out")"
[[ -n "$proxy_port" ]] || { echo "The allow-list proxy did not start."; exit 1; }

{
  echo "# Provenance of run $id"
  echo
  echo "- Stage: $stage"
  echo "- Started: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
  echo "- Client: $("$claude" --version 2>&1 | head -n 1), print mode, settings of the user off (--setting-sources project), skills off, memory off"
  echo "- Model: $model (budget limit $budget USD, wall-clock limit $timeout s)"
  echo "- Eolent: $version from nuget.org and npm"
  echo "- Inputs: build/inputs.txt of the repository commit below (each file's SHA-256 checked)"
  echo "- Repository commit the run started from: $(git -C "$root" rev-parse HEAD 2>/dev/null || echo none)"
  echo "- Tools offered: Bash, Read, Write, Edit, Glob, Grep, and the MCP server eolent (stdio, eolent mcp)"
  echo "- Network: through the allow-list proxy (agent/lib/allow-proxy.mjs), every attempt in network.jsonl; the sandbox key is not in the agent's environment"
  echo "- The run's files: transcript.jsonl (redacted), metrics.json, oracle.jsonl, network.jsonl, network-audit.json, final-message.md, interventions.md"
} > "$run/PROVENANCE.md"
echo "None recorded. (A human edit of the application, or a hint to the agent that the brief and Eolent's documents do not hold, is written here with its reason.)" > "$run/interventions.md"

echo "Run $id: working in $work"
# env -i: the agent starts from a known environment; the key and every other variable of this shell stay out.
env -i HOME="$base/home" USER="${USER:-}" DOCKER_HOST="$docker_host" DOTNET_CLI_TELEMETRY_OPTOUT=1 TMPDIR="${TMPDIR:-/tmp}" LANG="${LANG:-en_US.UTF-8}" TERM=dumb \
  PATH="$base/bin:$base/tools:$PATH" \
  HTTPS_PROXY="http://127.0.0.1:$proxy_port" HTTP_PROXY="http://127.0.0.1:$proxy_port" \
  https_proxy="http://127.0.0.1:$proxy_port" http_proxy="http://127.0.0.1:$proxy_port" \
  NO_PROXY="localhost,127.0.0.1,::1" no_proxy="localhost,127.0.0.1,::1" \
  ANTHROPIC_API_KEY="${ANTHROPIC_API_KEY:-}" CLAUDE_CODE_OAUTH_TOKEN="${CLAUDE_CODE_OAUTH_TOKEN:-}" \
  CLAUDE_CODE_DISABLE_AUTO_MEMORY=1 DISABLE_TELEMETRY=1 \
  OC_INPUTS="$inputs" ORACLE_APP="$work" ORACLE_LOG="$run/oracle.jsonl" ORACLE_FILES="$files" OC_SUITES="$root/suites" \
  python3 "$root/agent/lib/harness.py" drive --raw "$raw" --cwd "$work" --timeout "$timeout" -- \
  "$claude" -p "$(cat "$run/prompt.md")" --model "$model" --output-format stream-json --verbose \
  --mcp-config "$base/mcp.json" --strict-mcp-config --setting-sources project --disable-slash-commands \
  --tools "Bash,Read,Write,Edit,Glob,Grep" --allowedTools "Bash" "Read" "Write" "Edit" "Glob" "Grep" "mcp__eolent" \
  --permission-mode bypassPermissions --add-dir "$inputs" --max-budget-usd "$budget" || true
python3 "$root/agent/lib/harness.py" finish --run "$run" --raw "$raw"
tar -C "$base" --exclude=bin --exclude=obj --exclude=node_modules --exclude=.git --exclude=dist -czf "$run/work.tar.gz" work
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
