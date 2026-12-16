# eolent-octo-client-harness

The harness of an experiment: **an agent builds an [OCTO](https://docs.ventrata.com/) client on [Eolent](https://github.com/eolent/eolent)** (.NET), from the public OCTO documentation and Eolent's own agent surface, and the harness records and judges the run. The client mirrors a supplier's products and availability into its entities and sends bookings to the supplier. The application the accepted run produces goes to [eolent-dotnet-octo-client](https://github.com/eolent/eolent-dotnet-octo-client). This is the second such experiment after [RealWorld](https://github.com/eolent/eolent-realworld); this one exercises Eolent's integration features: typed outgoing clients, secret settings, scheduled jobs.

**The point is the findings**: what the agent could not do with Eolent's documents and tools becomes a fix in Eolent, and the stage is run again.

## What is here

| Path | What it is |
| --- | --- |
| `agent/brief.md` | The brief the agent gets (with a stage text from `agent/stages/`). |
| `build/inputs.txt`, `build/fetch-inputs.sh` | The OCTO documentation pages and OpenAPI file a run reads, pinned by SHA-256 and fetched at run time (not committed: it is Ventrata's text). |
| `fake-supplier/` | A small OCTO supplier with made-up products, the booking lifecycle as the sandbox behaves, a request log and failures on request (an error, a timeout, a lost answer). No dependencies; its own tests. |
| `suites/contract/` | Hurl scenarios against the application and the fake supplier: they decide a stage. No key needed. |
| `suites/live/` | The same scenarios against Ventrata's sandbox, with the key, after the agent has finished. |
| `agent/run.sh` | Runs the agent headless in an empty folder and records the run under `agent/runs/<id>/`. |
| `agent/oracle.sh`, `agent/live.sh` | The contract suite (the agent's `oracle` command) and the live suite. |
| `agent/lib/allow-proxy.mjs` | The run's network allow-list (package feeds, the model, the documentation; not the supplier), every attempt logged. |
| `agent/lib/harness.py` | Drives the client, redacts the transcript, writes metrics and a network audit. |
| `agent/lib/leak_check.py`, `agent/hooks/pre-commit` | The leak check of the sandbox key. |

## The sandbox key

The key of Ventrata's sandbox is private and is never written into this repository, a run, a transcript or a log. It is a secret of the environment `octo-sandbox` (only `main` may use it). **The agent never holds it**: its environment starts empty, the supplier is not on its allow-list, and a stage is judged by the contract suite against the fake supplier. The leak check looks for the key's value (not its shape) on every pull request, through `pull_request_target`, which reads the changed files through the API and never runs a pull request's code, and on `main` in the whole tree and history. Transcripts replace it with `[OCTO_API_KEY]` before they are written.

## Running

```bash
agent/test/harness.test.sh            # the scripts' own tests
agent/run.sh oc2                      # a stage (needs Claude Code, dotnet, node, hurl, docker)
agent/live.sh --app <work folder>     # the live suite, with OCTO_API_KEY or ~/.config/octo/sandbox-key
```

The plan, the decisions and the spikes' findings are in Eolent's strategy repository (`OCTO-CLIENT-PLAN.md`).

## Licence

Apache-2.0. OCTO is an open specification; the documentation a run reads is Ventrata's and is not redistributed here.
