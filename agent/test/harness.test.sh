#!/usr/bin/env bash
# The scripts without an agent, a supplier or the internet: syntax, the pinned inputs (a changed page refuses the run, --pin takes it),
# and the unit tests of the fake supplier, the allow-list proxy and the leak check.
set -euo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
fail() { echo "FAIL: $*"; exit 1; }
for f in "$root"/agent/*.sh "$root"/build/*.sh "$root"/fake-supplier/*.sh "$root"/agent/hooks/pre-commit; do bash -n "$f"; done

# fetch-inputs against file:// copies of a made-up list
t="$(mktemp -d)"; trap 'chmod -R u+w "$t"; rm -rf "$t"' EXIT
mkdir -p "$t/repo/build" "$t/site"
cp "$root/build/fetch-inputs.sh" "$t/repo/build/"
echo "page one" > "$t/site/one.md"; echo "page two" > "$t/site/two.md"
sum() { shasum -a 256 "$1" | cut -d' ' -f1; }
{ echo "# test"; echo "docs/one.md $(sum "$t/site/one.md") file://$t/site/one.md"; echo "openapi.yaml $(sum "$t/site/two.md") file://$t/site/two.md"; } > "$t/repo/build/inputs.txt"
"$t/repo/build/fetch-inputs.sh" "$t/in1" >/dev/null || fail "unchanged inputs were refused"
[[ -f "$t/in1/docs/one.md" && -f "$t/in1/openapi.yaml" ]] || fail "inputs not where the brief says"
[[ ! -w "$t/in1/docs/one.md" ]] || fail "inputs are writable"
echo "page one, changed" > "$t/site/one.md"
if "$t/repo/build/fetch-inputs.sh" "$t/in2" >/dev/null; then fail "a changed page was not refused"; fi
"$t/repo/build/fetch-inputs.sh" --pin >/dev/null
grep -q "$(sum "$t/site/one.md")" "$t/repo/build/inputs.txt" || fail "--pin did not take the new hash"
"$t/repo/build/fetch-inputs.sh" "$t/in3" >/dev/null || fail "re-pinned inputs were refused"

(cd "$root/fake-supplier" && node --test server.test.mjs >/dev/null) || fail "fake supplier tests"
node --test "$root/agent/test/allow-proxy.test.mjs" >/dev/null || fail "allow-list proxy tests"
python3 "$root/agent/test/leak_check.test.py" >/dev/null 2>&1 || fail "leak check tests"
# the run files are redacted: the machine's temporary folder goes, the rest stays
printf 'INPUTS: /private/var/folders/ab/c_d123/T//octo-oc2-1/inputs\nClaude Code at /var/folders/ab/c_d123/T/x\nrule [/private/var/folders/ab/c_d123\\n end\n' > "$t/p.md"
OCTO_API_KEY=test-key-not-real python3 "$root/agent/lib/harness.py" redact "$t/p.md"
printf 'dotnet at %s/.cache/dotnet/dotnet and /private/tmp/claude-501/x/y\n' "$root" >> "$t/p.md"
OCTO_API_KEY=test-key-not-real python3 "$root/agent/lib/harness.py" redact "$t/p.md"
grep -q "$root" "$t/p.md" && fail "the harness's folder survived the redaction"
grep -q "claude-501" "$t/p.md" && fail "a per-user temporary folder survived the redaction"
grep -q "<harness>/.cache/dotnet/dotnet" "$t/p.md" || fail "the harness's folder was not replaced by <harness>"
grep -q "var/folders" "$t/p.md" && fail "a temporary folder survived the redaction"
grep -q 'INPUTS: $TMPDIR/octo-oc2-1/inputs' "$t/p.md" || fail "the redaction changed more than the folder"
grep -q "Claude Code" "$t/p.md" || fail "the redaction removed ordinary words"
echo "harness tests passed"
