#!/usr/bin/env python3
"""Spawn one OpenCode agent session for the orchestrator skill.

Runs `opencode run` in a worktree with a prompt read from a file, streams the
session to a log, and records the exit code. Works on macOS and Windows without
shell quoting hazards -- the prompt is never passed through a shell.

    python spawn.py --worktree <dir> --prompt <file> [--agent researcher]
                    [--title T] [--wait] [--timeout-minutes N]

Without --wait it returns as soon as the process is launched (a background
session); with --wait it blocks until the agent finishes and then prints the
log's tail. A detached supervisor writes a local run record either way.
Inspect it later with python spawn.py --status <run.json>.
"""

from __future__ import annotations

import argparse
import json
import os
import re
import shutil
import subprocess
import sys
import time
from pathlib import Path
from uuid import uuid4

DEFAULT_MODEL = "opencode/space-bunny-free"
HEARTBEAT_SECONDS = 2
STALE_SECONDS = 20
ACTIVE = {"STARTING", "RUNNING"}

# Where the OpenCode CLI lives on each platform. `opencode` on PATH wins; the
# desktop app ships its own copy that is not on PATH.
WINDOWS_FALLBACK = (
    Path(os.environ.get("LOCALAPPDATA", "")) / "Programs" / "@opencodedesktop"
    / "resources" / "opencode-cli.exe"
)
DARWIN_FALLBACK = Path("/Applications/OpenCode.app/Contents/Resources/opencode-cli")


def find_cli() -> str:
    for name in ("opencode", "opencode-cli", "opencode-cli.exe"):
        found = shutil.which(name)
        if found:
            return found
    for candidate in (WINDOWS_FALLBACK, DARWIN_FALLBACK):
        if candidate.is_file():
            return str(candidate)
    sys.exit(
        "opencode CLI not found. Install it, or add it to PATH, or set "
        "OPENCODE_CLI to its full path."
    )


def git(worktree: str, *args: str) -> str:
    out = subprocess.run(
        ["git", *args], cwd=worktree, capture_output=True, text=True, check=True
    )
    return out.stdout.strip()


def session_id_from_log(log: Path) -> str | None:
    """Best-effort scrape of the session id OpenCode prints in its log."""
    try:
        text = log.read_text(encoding="utf-8", errors="replace")
    except OSError:
        return None
    match = re.search(r"\bses_[A-Za-z0-9]{16,}\b", text)
    return match.group(0) if match else None


def store_run(path: Path, run: dict, **update) -> None:
    # Same-directory replacement makes each record readable even while the
    # worker is updating it; the old complete record survives an interrupted write.
    run.update(update, updated_at=time.time())
    tmp = path.with_suffix(".tmp")
    tmp.write_text(json.dumps(run, indent=2) + "\n", encoding="utf-8")
    for attempt in range(5):
        try:
            tmp.replace(path)
            break
        except PermissionError:
            # Windows readers momentarily hold the destination open.
            if os.name != "nt" or attempt == 4:
                raise
            time.sleep(0.05)


def load_run(path: Path) -> dict:
    return json.loads(path.read_text(encoding="utf-8"))


def supervise(path: Path, command: list[str]) -> None:
    run = load_run(path)
    log = Path(run["log"])
    with log.open("a", encoding="utf-8", buffering=1) as output:
        try:
            proc = subprocess.Popen(
                command, cwd=run["worktree"], stdout=output,
                stderr=subprocess.STDOUT, stdin=subprocess.DEVNULL,
            )
        except OSError as exc:
            print(f"Cannot start OpenCode: {exc}", file=output)
            store_run(path, run, state="FAILED", exit_code=127)
            return

        store_run(path, run, state="RUNNING", pid=proc.pid)
        timeout = run["timeout_seconds"]
        deadline = time.monotonic() + timeout if timeout else None
        while True:
            now = time.monotonic()
            if deadline is not None and now >= deadline:
                if proc.poll() is None:
                    proc.kill()
                    proc.wait()
                    print(f"OpenCode timed out after {timeout} seconds.", file=output)
                    store_run(path, run, state="TIMEOUT", exit_code=124,
                              process_exit=proc.returncode, session=session_id_from_log(log))
                    return
                code = proc.returncode
                break
            interval = HEARTBEAT_SECONDS if deadline is None else min(HEARTBEAT_SECONDS, deadline - now)
            try:
                code = proc.wait(timeout=interval)
                break
            except subprocess.TimeoutExpired:
                store_run(path, run)

    store_run(path, run, state="FINISHED" if code == 0 else "FAILED",
              exit_code=code if code >= 0 else 128 - code, process_exit=code,
              session=session_id_from_log(log))


def inspect_run(path: Path, *, tail: bool = False) -> int:
    run = load_run(path)
    state = run["state"]
    if state in ACTIVE and time.time() - run["updated_at"] > STALE_SECONDS:
        # Also covers a killed supervisor or machine reboot. Don't claim the
        # worker died: it may have outlived its supervisor. Don't kill or retry it.
        state = "STALE"
    fields = {
        "state": state, "record": path, "worktree": run["worktree"], "branch": run["branch"],
        "base": run["base"], "log": run["log"], "pid": run.get("pid"), "exit": run.get("exit_code"),
        "session": run.get("session") or session_id_from_log(Path(run["log"])),
    }
    for label, value in fields.items():
        if value is not None:
            print(f"{label + ':':10}{value}")
    if state in {"STALE", "INTERRUPTED"}:
        print("Supervisor stopped reporting. Check the worker and inspect the worktree before retrying.")
        return 125
    if tail:
        try:
            lines = Path(run["log"]).read_text(encoding="utf-8", errors="replace").splitlines()
            print("--- log tail ---\n" + "\n".join(lines[-40:]))
        except OSError as exc:
            print(f"(could not read log: {exc})")
    return run.get("exit_code", 0)


def main() -> int:
    # Private entry point used by the detached supervisor, never by a shell.
    if len(sys.argv) >= 5 and sys.argv[1] == "--supervise" and sys.argv[3] == "--":
        supervise(Path(sys.argv[2]), sys.argv[4:])
        return 0
    # The log tail is agent output and may contain any character; a legacy
    # Windows console (cp1252) must not turn a finished run into a crash.
    for stream in (sys.stdout, sys.stderr):
        try:
            stream.reconfigure(encoding="utf-8", errors="replace")
        except (AttributeError, ValueError):
            pass

    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--status", type=Path, help="inspect a previous run record")
    parser.add_argument("--worktree", help="directory to run the agent in")
    parser.add_argument("--prompt", help="file holding the agent prompt")
    parser.add_argument("--agent", default=None, help="agent name (omit for the default build agent)")
    parser.add_argument("--model", default=os.environ.get("ORCHESTRATOR_MODEL", DEFAULT_MODEL))
    parser.add_argument("--title", default=None, help="session title")
    parser.add_argument("--wait", action="store_true", help="block until the agent finishes")
    parser.add_argument("--timeout-minutes", type=int, default=0, help="0 = no limit")
    args = parser.parse_args()
    if args.status:
        try:
            return inspect_run(args.status)
        except (OSError, ValueError, KeyError) as exc:
            parser.error(f"cannot read run record: {exc}")
    if not args.worktree or not args.prompt:
        parser.error("--worktree and --prompt are required unless inspecting --status")
    if args.timeout_minutes < 0:
        parser.error("--timeout-minutes cannot be negative")

    worktree = Path(args.worktree).resolve()
    prompt_file = Path(args.prompt).resolve()
    if not worktree.is_dir():
        sys.exit(f"worktree does not exist: {worktree}")
    if not prompt_file.is_file():
        sys.exit(f"prompt file does not exist: {prompt_file}")

    branch = git(str(worktree), "rev-parse", "--abbrev-ref", "HEAD")
    title = args.title or f"orchestrate {branch}"
    safe = re.sub(r"[^A-Za-z0-9._-]+", "-", title).strip("-")
    # Different launches must never share a record or overwrite a log.
    slug = f"{safe}-{uuid4().hex[:12]}"
    log_dir = Path.home() / ".ja2-orch" / "logs"
    log_dir.mkdir(parents=True, exist_ok=True)
    log = log_dir / f"{slug}.log"

    cli = os.environ.get("OPENCODE_CLI") or find_cli()

    # The prompt goes in a file the agent reads; only this short line is passed
    # on the command line, so no quoting or newline can corrupt it.
    message = f"Read {prompt_file} and carry out exactly what it says."

    argv = [cli, "run", "--model", args.model, "--auto", "--title", title]
    if args.agent:
        argv += ["--agent", args.agent]
    argv.append(message)

    with log.open("w", encoding="utf-8") as output:
        print(f"# {title}\n# worktree: {worktree}\n# argv: {argv}\n", file=output)

    record = log.with_suffix(".json")
    run = {
        "worktree": str(worktree), "log": str(log), "branch": branch,
        "base": git(str(worktree), "rev-parse", "HEAD"),
        "prompt_file": str(prompt_file), "timeout_seconds": args.timeout_minutes * 60,
    }
    store_run(record, run, state="STARTING")
    detach = ({"creationflags": subprocess.DETACHED_PROCESS | subprocess.CREATE_NEW_PROCESS_GROUP}
              if os.name == "nt" else {"start_new_session": True})
    try:
        worker = subprocess.Popen(
            [sys.executable, str(Path(__file__).resolve()), "--supervise", str(record), "--", *argv],
            stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
            **detach,
        )
    except OSError as exc:
        with log.open("a", encoding="utf-8") as output:
            print(f"Cannot start supervisor: {exc}", file=output)
        store_run(record, run, state="FAILED", exit_code=127)
        return inspect_run(record, tail=True)

    # Expose a launch failure immediately when possible, rather than claiming
    # the agent is running before the supervisor can start it.
    limit = time.monotonic() + 5
    while load_run(record)["state"] == "STARTING" and worker.poll() is None and time.monotonic() < limit:
        time.sleep(0.05)
    if args.wait and worker.poll() is None:
        print(f"record:   {record}", flush=True)
        worker.wait()
    if worker.poll() is not None:
        stopped = load_run(record)
        if stopped["state"] in ACTIVE:
            store_run(record, stopped, state="INTERRUPTED", exit_code=125)
    return inspect_run(record, tail=args.wait)


if __name__ == "__main__":
    sys.exit(main())
