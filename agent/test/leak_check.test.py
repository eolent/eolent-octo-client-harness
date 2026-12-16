#!/usr/bin/env python3
"""The leak check and the redaction with a made-up value (never the key): files, folders, archives, no value, and the transcript redaction."""
import io, os, subprocess, sys, tarfile, tempfile, unittest

here = os.path.dirname(os.path.abspath(__file__))
lib = os.path.join(os.path.dirname(here), "lib")
VALUE = "MadeUpValue0123456789xyz"

def check(*args, value=VALUE, stdin=None):
    env = {**os.environ, "OCTO_API_KEY": value, "OCTO_API_KEY_FILE": "/nonexistent"}
    p = subprocess.run([sys.executable, os.path.join(lib, "leak_check.py"), *args], env=env, capture_output=True, text=True, input=stdin)
    return p.returncode, p.stdout

class LeakCheck(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.mkdtemp()
        os.makedirs(os.path.join(self.dir, "clean"))
        open(os.path.join(self.dir, "clean", "a.txt"), "w").write("nothing here")

    def test_a_clean_folder_passes(self):
        self.assertEqual(check(os.path.join(self.dir, "clean"))[0], 0)

    def test_a_file_with_the_value_fails_and_the_value_is_not_printed(self):
        p = os.path.join(self.dir, "appsettings.json")
        open(p, "w").write('{"Octo": {"ApiKey": "%s"}}' % VALUE)
        code, out = check(self.dir)
        self.assertEqual(code, 1)
        self.assertIn("appsettings.json", out)
        self.assertNotIn(VALUE, out)

    def test_a_member_of_an_archive_is_found(self):
        p = os.path.join(self.dir, "work.tar.gz")
        with tarfile.open(p, "w:gz") as t:
            data = ("key=" + VALUE).encode()
            info = tarfile.TarInfo("work/tests/Settings.cs"); info.size = len(data)
            t.addfile(info, io.BytesIO(data))
        code, out = check(p)
        self.assertEqual(code, 1)
        self.assertIn("work/tests/Settings.cs", out)

    def test_paths_on_standard_input(self):
        p = os.path.join(self.dir, "x.md"); open(p, "w").write(VALUE)
        self.assertEqual(check("--stdin-files", stdin=p + "\n")[0], 1)

    def test_without_a_value_the_check_does_not_pass(self):
        self.assertEqual(check(os.path.join(self.dir, "clean"), value="")[0], 2)

class Redaction(unittest.TestCase):
    def test_the_value_becomes_a_placeholder_in_a_transcript(self):
        os.environ["OCTO_API_KEY"] = VALUE
        sys.path.insert(0, lib)
        import harness
        harness.OCTO_KEY = None
        self.assertEqual(harness.redact("Authorization: Bearer " + VALUE), "Authorization: Bearer [redacted]")
        self.assertEqual(harness.redact('{"apiKey2": 1, "v": "%s"}' % VALUE), '{"apiKey2": 1, "v": "[OCTO_API_KEY]"}')

class AccountNames(unittest.TestCase):
    def test_whole_words_only(self):
        sys.path.insert(0, lib)
        import harness
        os.environ["REDACT_NAMES"] = "claude"
        self.assertEqual(harness.redact_account("claudeX -Users-claude-x /home/claude/a"), "claudeX -Users-user-x /home/user/a")

if __name__ == "__main__":
    unittest.main()
