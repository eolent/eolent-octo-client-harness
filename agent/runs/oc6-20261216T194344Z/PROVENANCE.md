# Provenance of run oc6-20261216T194344Z

> **Deviation from the brief.** The brief says not to read the source of the `oracle` and `fake-supplier` commands. At the start, the agent ran `oracle --help`. The oracle had no help option then, so this started a recorded run that failed at startup. While checking why, the agent printed the first 60 lines of `bin/oracle`, a link to `agent/oracle.sh`: its usage comment and its argument handling. The agent said so itself in NOTES.md and final-message.md. It did not read the Hurl files or the fake supplier. Those 60 lines name the suite files and the environment the oracle uses, not what the suites check. So the findings stand, read with this in mind. Since this run, `oracle --help` prints the usage and runs nothing.

- Stage: oc6
- Started: 2026-12-16T19:43:52Z
- Client: 2.1.341 (Claude Code), print mode, settings of the user off (--setting-sources project), skills off, memory off
- Model: claude-opus-5-5 (budget limit 40 USD, wall-clock limit 7200 s)
- Packages: source
- Eolent: 0.2.0-alpha.11.src, eolent-dotnet commit 247b289c4bb2b6c17b0435852a2333805ea1f914, hub documents commit 0b1a6c6fd1a4115e3c894ae5faf67cf871ff0475 (build/pack-eolent.sh); web kit eolent-react commit fbf7005c5e8518976c8271ebc57696e73bf4efc0 (build/pack-kit.sh, served by build/serve-kit.sh)
- Inputs: build/inputs.txt of the repository commit below (each file's SHA-256 checked)
- Repository commit the run started from: 5215cb9ed02a424dc69a739936a080c5a41d830c
- Tools offered: Bash, Read, Write, Edit, Glob, Grep, and the MCP server eolent (stdio, eolent mcp)
- Network: through the allow-list proxy (agent/lib/allow-proxy.mjs), every attempt in network.jsonl; the sandbox key is not in the agent's environment
- The run's files: transcript.jsonl (redacted), metrics.json, oracle.jsonl, network.jsonl, network-audit.json, final-message.md, interventions.md

## Checked after the run

The oracle was run again by hand on the finished work folder, outside the agent's session: the contract suite (`products`, `products-failures`, `availability`, `bookings`, `bookings-failures`: 5 files, 102 requests) passed, and so did `web` (`npm ci`, typecheck, tests, build) with the kit served again from the same pack. The application is in eolent-dotnet-octo-client, commit "Stage OC6".

The network audit's flags were checked against the transcript: the Bash commands that name the supplier's host write it into files (`dev/connect.sh`, the module's `AGENTS.md`). None of them calls it with curl, hurl or another client.
