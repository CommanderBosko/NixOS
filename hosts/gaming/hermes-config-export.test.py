"""Tests for hermes-config-export.py: python3 hosts/gaming/hermes-config-export.test.py"""

import importlib.util
import os
import pathlib
import tempfile
import unittest

HERE = pathlib.Path(__file__).parent
spec = importlib.util.spec_from_file_location("export", HERE / "hermes-config-export.py")
assert spec is not None and spec.loader is not None
export = importlib.util.module_from_spec(spec)
spec.loader.exec_module(export)


class RedactTest(unittest.TestCase):
    def test_credential_keys_lose_their_value(self):
        for line, want in [
            ("  api_key: sk-abc123", "  api_key: <redacted>"),
            ("  - token: 'abc'", "  - token: <redacted>"),
            ("    Authorization: Bearer xyz", "    Authorization: <redacted>"),
            ("password: hunter2", "password: <redacted>"),
            ("  client_secret: \"s3\"", "  client_secret: <redacted>"),
        ]:
            self.assertEqual(export.redact_line(line), want, line)

    def test_harmless_values_and_names_stay(self):
        for line in [
            "  api_key: null",
            "  api_key: ~",
            "  max_tokens: 4096",
            "  use_token: true",
            "  headers: {}",
            "  - JELLYFIN_API_KEY",
            "  - tailscale_create_key",
            "  default: ~deepseek/deepseek-flash-latest",
            "  cwd: /workspace",
            "  # token: in a comment is still a comment",
        ]:
            self.assertEqual(export.redact_line(line), line, line)

    def test_env_pairs_in_commands(self):
        got = export.redact_line("  - set -a; MY_API_KEY=abc123 run; PATH=/bin run")
        self.assertEqual(got, "  - set -a; MY_API_KEY=<redacted> run; PATH=/bin run")

    def test_export_writes_header_and_redacts(self):
        with tempfile.TemporaryDirectory() as tmp:
            src = os.path.join(tmp, "config.yaml")
            dst = os.path.join(tmp, "out", "config.yaml")
            os.mkdir(os.path.join(tmp, "out"))
            with open(src, "w") as handle:
                handle.write("model:\n  api_key: sk-real\n  default: x\n")
            self.assertEqual(export.export(src, dst), 0)
            with open(dst) as handle:
                text = handle.read()
            self.assertTrue(text.startswith("# Read-only copy"))
            self.assertIn("api_key: <redacted>", text)
            self.assertNotIn("sk-real", text)
            self.assertEqual(os.stat(dst).st_mode & 0o777, 0o644)
            self.assertEqual(os.listdir(os.path.join(tmp, "out")), ["config.yaml"])

    def test_missing_source_is_not_an_error(self):
        with tempfile.TemporaryDirectory() as tmp:
            self.assertEqual(export.export(os.path.join(tmp, "nope"), os.path.join(tmp, "out")), 0)
            self.assertEqual(os.listdir(tmp), [])


if __name__ == "__main__":
    unittest.main()
