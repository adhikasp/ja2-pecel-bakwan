"""Exercise process exits locally without starting a real agent."""
import importlib.util
import json
import os
import signal
from pathlib import Path
import subprocess
import sys
import tempfile
import time
import unittest

import gittest

SPAWN = Path(__file__).resolve().parents[2] / ".agents" / "skills" / "orchestrate-issues" / "spawn.py"
SPEC = importlib.util.spec_from_file_location("orchestrator_spawn", SPAWN)
spawn = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(spawn)


class RunStatusTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.record = self.root / "agent.json"

    def prepare(self, timeout=0):
        run = {
            "worktree": str(self.root), "log": str(self.root / "agent.log"), "branch": "test",
            "base": "test-sha", "timeout_seconds": timeout,
        }
        spawn.store_run(self.record, run, state="STARTING")
        return run

    def invoke(self, *args, env=None):
        return subprocess.run(
            [sys.executable, str(SPAWN), *map(str, args)], capture_output=True,
            text=True, timeout=10, env=env,
        )

    def test_successful_exit_is_recorded(self):
        self.prepare()
        supervisor = self.invoke("--supervise", self.record, "--", sys.executable, "-c", "print('finished')")
        self.assertEqual(supervisor.returncode, 0, supervisor.stderr)
        status = self.invoke("--status", self.record)
        self.assertEqual(status.returncode, 0, status.stderr)
        self.assertIn("FINISHED", status.stdout)
        self.assertIn("finished", (self.root / "agent.log").read_text())

    def test_worker_launch_failure_is_recorded(self):
        self.prepare()
        result = self.invoke("--supervise", self.record, "--", self.root / "missing-cli")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.invoke("--status", self.record).returncode, 127)
        self.assertIn("Cannot start OpenCode", (self.root / "agent.log").read_text())

    @unittest.skipIf(os.name == "nt", "POSIX subprocess exit status")
    def test_worker_killed_by_signal_is_not_reported_as_success(self):
        self.prepare()
        result = self.invoke("--supervise", self.record, "--", sys.executable, "-c",
                             "import os, signal; os.kill(os.getpid(), signal.SIGTERM)")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.invoke("--status", self.record).returncode, 128 + signal.SIGTERM)
        self.assertEqual(spawn.load_run(self.record)["process_exit"], -signal.SIGTERM)

    def test_timeout_is_not_reported_as_success(self):
        self.prepare(timeout=0.25)
        supervisor = self.invoke("--supervise", self.record, "--", sys.executable, "-c", "import time; time.sleep(10)")
        self.assertEqual(supervisor.returncode, 0, supervisor.stderr)
        status = self.invoke("--status", self.record)
        self.assertEqual(status.returncode, 124)
        self.assertIn("TIMEOUT", status.stdout)

    def test_stale_run_is_not_reported_as_success(self):
        run = self.prepare()
        run.update(state="RUNNING", updated_at=time.time() - 60)
        self.record.write_text(json.dumps(run), encoding="utf-8")
        status = self.invoke("--status", self.record)
        self.assertEqual(status.returncode, 125)
        self.assertIn("STALE", status.stdout)

    @unittest.skipIf(os.name == "nt", "The full launcher fixture uses a POSIX executable script")
    def test_background_failure_keeps_work_and_exit_after_launcher_returns(self):
        gittest.require_git(self)
        gittest.isolate_git(self.addCleanup)
        worktree = self.root / "issue worktree"
        worktree.mkdir()
        gittest.run("init", "-b", "issue-363", cwd=worktree)
        gittest.run("commit", "--allow-empty", "-m", "start", cwd=worktree)
        prompt = self.root / "a prompt.md"
        prompt.write_text("fake task")
        fake = self.root / "fake opencode"
        # Gate the exit so the test proves the supervisor outlives the launcher.
        fake.write_text(
            "#!/usr/bin/env python3\n"
            "from pathlib import Path\n"
            "from time import monotonic, sleep\n"
            "Path('partial.txt').write_text('keep this edit')\n"
            "print('session ses_1234567890abcdef', flush=True)\n"
            "end = monotonic() + 4\n"
            "while not Path('stop').exists() and monotonic() < end: sleep(0.02)\n"
            "raise SystemExit(7)\n",
            encoding="utf-8",
        )
        fake.chmod(0o755)
        env = dict(os.environ, HOME=str(self.root), OPENCODE_CLI=str(fake))
        launched = self.invoke("--worktree", worktree, "--prompt", prompt, env=env)
        self.assertEqual(launched.returncode, 0, launched.stderr)
        self.assertIn("RUNNING", launched.stdout)
        (worktree / "stop").touch()
        records = list((self.root / ".ja2-orch" / "logs").glob("*.json"))
        self.assertEqual(len(records), 1)
        end = time.monotonic() + 6
        while time.monotonic() < end and spawn.load_run(records[0])["state"] == "RUNNING":
            time.sleep(0.05)
        status = self.invoke("--status", records[0])
        self.assertEqual(status.returncode, 7, status.stdout + status.stderr)
        self.assertIn("FAILED", status.stdout)
        self.assertIn("ses_1234567890abcdef", status.stdout)
        self.assertIn(str(worktree), status.stdout)
        self.assertEqual((worktree / "partial.txt").read_text(), "keep this edit")
        self.assertIn("?? partial.txt", gittest.run("status", "--short", cwd=worktree))
