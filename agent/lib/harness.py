#!/usr/bin/env python3
"""The recording side of the agent harness (agent/run.sh).

  harness.py drive  --run DIR --raw DIR --cwd DIR --timeout SEC -- <claude command ...>
      runs the client, tees its JSON event stream to <raw>/stream.jsonl, stops it at the wall-clock limit.
  harness.py finish --run DIR --raw DIR
      redacts the stream into <run>/transcript.jsonl, writes metrics.json and the network audit.

The sandbox key's value (OCTO_API_KEY, else the file OCTO_API_KEY_FILE, as agent/lib/leak_check.py reads it) is replaced by [OCTO_API_KEY] first.
Secrets and what identifies the machine are removed from everything that is committed (JWTs, Authorization values, password/secret/key assignments, well-known token shapes, the home folder, the operating-system user name wherever it appears, for example in `ls -l` output and in paths of the form -Users-<name>-).
The raw stream stays in <raw> (git-ignored) on the machine that ran the agent.
"""
import getpass, json, os, re, subprocess, sys, time, argparse, threading

REDACTIONS = [
    (re.compile(r"eyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]*"), "[jwt]"),
    (re.compile(r"(?i)(authorization:\s*(?:token|bearer)\s+)\S+"), r"\1[redacted]"),
    (re.compile(r"(?i)\b(sk-[A-Za-z0-9_-]{20,}|gh[pousr]_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}|AKIA[0-9A-Z]{16})\b"), "[token]"),
    (re.compile(r"(?i)((?:password|passwd|secret|signing[_-]?key|api[_-]?key|private[_-]?key|client[_-]?secret)[A-Za-z0-9_.:\"']{0,12}\s*[:=]\s*\\?[\"']?)([^\s\"',}\\]{4,})"), r"\1[redacted]"),
]
HOME = os.path.expanduser("~")

def account_names():
    """The names that must not reach a committed file: the operating-system user, the name of the home folder, and any in REDACT_NAMES (comma separated; for a machine or an account that is not the current one). Shorter than four characters is too common a word to replace."""
    names = {os.path.basename(HOME.rstrip("/")), *filter(None, os.environ.get("REDACT_NAMES", "").split(","))}
    try:
        names.add(getpass.getuser())
    except Exception:
        pass
    return sorted((n for n in names if len(n) >= 4), key=len, reverse=True)

def redact_account(text: str) -> str:
    """Only what identifies the machine: the home folder and the account names."""
    # the machine's temporary folder (macOS /var/folders/<x>/<y>/T, with or without /private) names the machine too
    text = re.sub(r"(?:/private)?/var/folders/[^/\s\"'\\]+/[^/\s\"'\\]+(?:/T(?=[/\s\"'\\]|$))?/*", "$TMPDIR/", text)
    # the harness's own folder (its .cache holds the source build) and a per-user temporary folder such as /private/tmp/claude-<uid>
    harness = os.path.realpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
    for h in {harness, harness.replace("/private/", "/", 1) if harness.startswith("/private/") else harness}:
        text = text.replace(h + "/", "<harness>/")
    text = re.sub(r"(?:/private)?/tmp/claude-\d+/", "$TMPDIR/", text)
    tmp = os.environ.get("TMPDIR", "").rstrip("/")
    if len(tmp) > 4 and tmp not in ("/tmp", "/var/tmp"):
        text = text.replace(tmp + "/", "$TMPDIR/")
    # the home folder last: the harness may lie under it (a CI runner's /home/runner/work/...), and its own name comes first
    text = text.replace(HOME, "~")
    for name in account_names():
        # whole words only: an account called "claude" must not turn "Claude Code" or a model id into "user"; a path such as
        # -Users-<name>- or /home/<name>/ is still covered (the hyphen and the slash are not letters or digits)
        text = re.sub(r"(?<![A-Za-z0-9])" + re.escape(name) + r"(?![A-Za-z0-9])", "user", text, flags=re.IGNORECASE)
    return text

def octo_key() -> str:
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    import leak_check
    return leak_check.key()

OCTO_KEY = None

def redact(text: str) -> str:
    global OCTO_KEY
    if OCTO_KEY is None:
        OCTO_KEY = octo_key()
    if len(OCTO_KEY) >= 8:
        text = text.replace(OCTO_KEY, "[OCTO_API_KEY]")
    text = redact_account(text)
    for rx, repl in REDACTIONS:
        text = rx.sub(repl, text)
    return text

def redact_obj(o):
    if isinstance(o, str):
        return redact(o)
    if isinstance(o, list):
        return [redact_obj(x) for x in o]
    if isinstance(o, dict):
        return {k: redact_obj(v) for k, v in o.items()}
    return o

def drive(a, cmd):
    os.makedirs(a.raw, exist_ok=True)
    out = open(os.path.join(a.raw, "stream.jsonl"), "w")
    err = open(os.path.join(a.raw, "stderr.txt"), "w")
    start = time.time()
    p = subprocess.Popen(cmd, cwd=a.cwd, stdout=out, stderr=err, stdin=subprocess.DEVNULL)
    timed_out = False
    try:
        p.wait(timeout=a.timeout)
    except subprocess.TimeoutExpired:
        timed_out = True
        p.terminate()
        try:
            p.wait(30)
        except subprocess.TimeoutExpired:
            p.kill()
    out.close(); err.close()
    meta = {"exit_code": p.returncode, "timed_out": timed_out, "wall_seconds": round(time.time() - start)}
    json.dump(meta, open(os.path.join(a.raw, "drive.json"), "w"))
    print(json.dumps(meta))
    return 0

# The hosts a run may name; anything else, and above all the supplier (api.ventrata.com), is flagged for the reviewer. agent/lib/allow-proxy.mjs enforces the same list.
ALLOWED_HOSTS = re.compile(r"^https?://(localhost|127\.0\.0\.1|\[::1\]|([a-z0-9-]+\.)*(nuget\.org|npmjs\.org|npmjs\.com|mcr\.microsoft\.com|docker\.io|ghcr\.io|learn\.microsoft\.com)|docs\.ventrata\.com|221588849-files\.gitbook\.io|github\.com/eolent/|raw\.githubusercontent\.com/eolent/)([:/?#]|$)")
URL = re.compile(r"https?://[^\s\"'`)>\]]+")

def finish(a):
    src = os.path.join(a.raw, "stream.jsonl")
    events = []
    for line in open(src, errors="replace"):
        line = line.strip()
        if not line:
            continue
        try:
            events.append(json.loads(line))
        except json.JSONDecodeError:
            events.append({"type": "unparsed", "text": line})
    with open(os.path.join(a.run, "transcript.jsonl"), "w") as f:
        for e in events:
            f.write(json.dumps(redact_obj(e), ensure_ascii=False) + "\n")
    tools = {}
    flagged = []
    for e in events:
        if e.get("type") == "assistant":
            for c in (e.get("message", {}).get("content") or []):
                if isinstance(c, dict) and c.get("type") == "tool_use":
                    tools[c["name"]] = tools.get(c["name"], 0) + 1
                    blob = json.dumps(c.get("input", {}))
                    if c["name"] in ("WebFetch", "WebSearch"):
                        flagged.append({"tool": c["name"], "input": redact(blob)[:300]})
                    for u in URL.findall(blob):
                        if not ALLOWED_HOSTS.match(u):
                            flagged.append({"tool": c["name"], "url": redact(u)[:200]})
    result = next((e for e in reversed(events) if e.get("type") == "result"), {})
    init = next((e for e in events if e.get("type") == "system" and e.get("subtype") == "init"), {})
    drive_meta = {}
    p = os.path.join(a.raw, "drive.json")
    if os.path.exists(p):
        drive_meta = json.load(open(p))
    usage = result.get("usage", {})
    metrics = {
        "model": init.get("model"),
        "session_id": init.get("session_id"),
        "is_error": result.get("is_error"),
        "subtype": result.get("subtype"),
        "turns": result.get("num_turns"),
        "duration_ms": result.get("duration_ms"),
        "wall_seconds": drive_meta.get("wall_seconds"),
        "timed_out": drive_meta.get("timed_out"),
        "cost_usd": result.get("total_cost_usd"),
        "input_tokens": usage.get("input_tokens"),
        "output_tokens": usage.get("output_tokens"),
        "cache_read_input_tokens": usage.get("cache_read_input_tokens"),
        "cache_creation_input_tokens": usage.get("cache_creation_input_tokens"),
        "tool_calls": tools,
        "tool_calls_total": sum(tools.values()),
        "mcp_servers": init.get("mcp_servers"),
        "tools_offered": init.get("tools"),
    }
    json.dump(metrics, open(os.path.join(a.run, "metrics.json"), "w"), indent=2)
    json.dump({"flagged": flagged, "note": "Tool calls that name a URL outside the allowed hosts, or use a web tool. A non-empty list is read by the reviewer; it is not proof of a violation."},
              open(os.path.join(a.run, "network-audit.json"), "w"), indent=2)
    final = (result.get("result") or "")
    open(os.path.join(a.run, "final-message.md"), "w").write(redact(final) + "\n")
    print(json.dumps({k: metrics[k] for k in ("model", "turns", "cost_usd", "wall_seconds", "tool_calls_total")}))
    print(f"{len(flagged)} flagged network use(s).")
    return 0

def main():
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="cmd", required=True)
    d = sub.add_parser("drive"); d.add_argument("--run"); d.add_argument("--raw", required=True); d.add_argument("--cwd", required=True); d.add_argument("--timeout", type=int, default=7200)
    f = sub.add_parser("finish"); f.add_argument("--run", required=True); f.add_argument("--raw", required=True)
    r = sub.add_parser("redact"); r.add_argument("files", nargs="+")
    argv = sys.argv[1:]
    cmd = []
    if "--" in argv:
        i = argv.index("--"); cmd = argv[i + 1:]; argv = argv[:i]
    a = ap.parse_args(argv)
    if a.cmd == "redact":
        for p in a.files:
            s = open(p, encoding="utf-8").read()
            open(p, "w", encoding="utf-8").write(redact(s))
        return 0
    return drive(a, cmd) if a.cmd == "drive" else finish(a)

if __name__ == "__main__":
    sys.exit(main())
