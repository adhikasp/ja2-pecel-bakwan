#!/usr/bin/env python3
"""Unit tests for ja2ctl's output encoding (tools/ja2ctl.py, utf8_output).

On Windows, Python encodes piped output in the ANSI code page. `ja2ctl run` died with a
UnicodeEncodeError on the first line of game output with a character cp1252 lacks, and took the
test that ran it along. PYTHONIOENCODING gives a child process that code page on any platform.

    python -m unittest discover -s tools/tests
"""

import os
import subprocess
import sys
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
TEXT = "Иван 伊万 Müller"


def output_of(code: str) -> subprocess.CompletedProcess:
    env = {k: v for k, v in os.environ.items() if k != "PYTHONUTF8"}
    env.update(PYTHONIOENCODING="cp1252", PYTHONPATH=str(REPO / "tools"))
    return subprocess.run([sys.executable, "-c", code], capture_output=True, env=env)


class Utf8Output(unittest.TestCase):
    def test_a_code_page_pipe_cannot_carry_the_text(self):
        # The premise: without utf8_output() the same print fails.
        r = output_of(f"print({TEXT!r})")
        self.assertNotEqual(r.returncode, 0)
        self.assertIn(b"UnicodeEncodeError", r.stderr)

    def test_piped_output_is_utf8(self):
        r = output_of(f"import sys, ja2ctl; ja2ctl.utf8_output(); print({TEXT!r}); print({TEXT!r}, file=sys.stderr)")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(r.stdout.decode("utf-8").strip(), TEXT)
        self.assertEqual(r.stderr.decode("utf-8").strip(), TEXT)

    def test_the_command_line_uses_it(self):
        # The way every caller runs ja2ctl. An unknown command is echoed back in the usage error.
        env = dict(os.environ, PYTHONIOENCODING="cp1252:strict")
        env.pop("PYTHONUTF8", None)
        r = subprocess.run([sys.executable, str(REPO / "tools" / "ja2ctl.py"), "伊万"], capture_output=True, env=env)
        self.assertEqual(r.returncode, 2)
        self.assertIn("伊万", r.stderr.decode("utf-8"))


if __name__ == "__main__":
    unittest.main()
