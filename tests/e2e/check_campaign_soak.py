#!/usr/bin/env python3
"""Exercise two weeks of the real campaign twice, comparing save checkpoints."""

import difflib
import itertools
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
JA2CTL = HERE.parent.parent / "tools" / "ja2ctl.py"


def run(out: Path) -> list[str]:
    out.mkdir()
    trace = out / "checkpoint.tsv"
    subprocess.run(
        [sys.executable, str(JA2CTL), "run", str(HERE / "campaign_soak.lua"),
         "--isolated", "--res", "1280x720", "--seed", "7", "--timeout", "360",
         "--out", str(out), "--arg", f"trace={trace}", "--", "-frame-ms", "500"],
        check=True,
    )
    rows = trace.read_text(encoding="utf-8").splitlines()
    if [row for row in rows if row.startswith("week\t")] != ["week\t1", "week\t2"]:
        raise RuntimeError("expected both weekly checkpoints in the campaign trace")
    return rows


def main() -> int:
    with tempfile.TemporaryDirectory(prefix="ja2-campaign-soak-") as directory:
        root = Path(directory)
        first, second = run(root / "first"), run(root / "second")
    if first != second:
        diff = difflib.unified_diff(first, second, fromfile="first run", tofile="second run", lineterm="")
        print("Campaign checkpoints diverged:\n" + "\n".join(itertools.islice(diff, 40)), file=sys.stderr)
        return 1
    print("Two weekly save/load checkpoints matched across two independent runs.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
