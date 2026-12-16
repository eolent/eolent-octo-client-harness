# Agent runs

One folder per run, `<stage>-<UTC time>`, as `agent/run.sh` writes it: `PROVENANCE.md`, `prompt.md`, the redacted `transcript.jsonl`, `metrics.json`, `oracle.jsonl`, `network.jsonl`, `network-audit.json`, `final-message.md`, `interventions.md`, `FINDINGS.md`, `NOTES.md` and `work.tar.gz`. The raw transcripts stay on the machine that ran the agent (`agent/raw/`, ignored).
