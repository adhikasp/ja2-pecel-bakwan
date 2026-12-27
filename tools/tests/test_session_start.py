#!/usr/bin/env python3
"""Unit tests for what `ja2ctl start` keeps, and for how it detaches the game (tools/ja2ctl.py).

Issue #453: starting a session that had stopped deleted its whole directory, saved games included,
without a word. Issue #454: on Windows a session started over ssh died with the connection, because
sshd keeps what a connection starts in a job object that it kills at logout.

    python -m unittest discover -s tools/tests
"""

import contextlib
import io
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

REPO = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO / "tools"))

import ja2ctl  # noqa: E402


class ClearSession(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.d = Path(tmp.name) / "session"
        saves = self.d / "home" / "SavedGames"
        saves.mkdir(parents=True)
        (saves / "Dec 27.sav").write_bytes(b"save")
        (self.d / "home" / "ja2.json").write_text("{}")
        (self.d / "session.json").write_text("{}")
        (self.d / "ja2.log").write_text("old")
        (self.d / "shots").mkdir()
        (self.d / "shots" / "a.png").write_bytes(b"png")

    def clear(self, fresh):
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            ja2ctl.clear_session(self.d, fresh)
        return out.getvalue()

    def test_keeps_the_saves(self):
        self.clear(fresh=False)
        left = sorted(p.relative_to(self.d).as_posix() for p in self.d.rglob("*"))
        self.assertEqual(left, ["home", "home/SavedGames", "home/SavedGames/Dec 27.sav"], "the settings and logs go")
        self.assertEqual(ja2ctl.saved_games(self.d / "home"), ["Dec 27.sav"])

    def test_fresh_deletes_them_and_says_so(self):
        self.assertIn("Dec 27.sav", self.clear(fresh=True))
        self.assertFalse(self.d.exists())

    def test_a_new_session_has_nothing_to_clear(self):
        ja2ctl.clear_session(self.d / "never-started", fresh=False)
        self.assertEqual(ja2ctl.saved_games(self.d / "never-started" / "home"), [])


class SpawnDetached(unittest.TestCase):
    # the Windows flags do not exist in subprocess on other systems
    FLAGS = {"CREATE_NEW_PROCESS_GROUP": 0x200, "DETACHED_PROCESS": 0x8, "CREATE_BREAKAWAY_FROM_JOB": 0x01000000}

    def spawn(self, windows, popen):
        err = io.StringIO()
        with mock.patch.object(ja2ctl, "IS_WINDOWS", windows), \
             mock.patch.multiple(subprocess, create=True, Popen=popen, **self.FLAGS), \
             contextlib.redirect_stderr(err):
            proc = ja2ctl.spawn_detached(["ja2"], cwd=".")
        return proc, err.getvalue()

    def test_leaves_the_job_on_windows(self):
        popen = mock.Mock(return_value="proc")
        proc, err = self.spawn(True, popen)
        self.assertEqual((proc, err), ("proc", ""))
        self.assertEqual(popen.call_args.kwargs["creationflags"], 0x01000208)

    def test_falls_back_and_says_so(self):
        popen = mock.Mock(side_effect=[PermissionError(5, "Access is denied"), "proc"])
        proc, err = self.spawn(True, popen)
        self.assertEqual(proc, "proc")
        self.assertEqual(popen.call_args.kwargs["creationflags"], 0x208)
        self.assertIn("ends with the connection", err)

    def test_another_error_is_not_hidden(self):
        with self.assertRaises(FileNotFoundError):
            self.spawn(True, mock.Mock(side_effect=FileNotFoundError(2, "no such file")))

    def test_a_new_session_elsewhere(self):
        popen = mock.Mock(return_value="proc")
        self.spawn(False, popen)
        self.assertEqual(popen.call_args.kwargs, {"start_new_session": True, "cwd": "."})


if __name__ == "__main__":
    unittest.main()
