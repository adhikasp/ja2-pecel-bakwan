"""Drive the production changed-lines lint gate against disposable Git diffs."""

import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest

from gittest import isolate_git, make_repo, require_git, run

ROOT = Path(__file__).resolve().parents[2]
TOOLS = ("bash", "clang-format", "git-clang-format", "clang-tidy")
CLEAN = "int* pointer = nullptr;\n"
FINDING = "int* pointer = 0;\n"
PARSE_ERROR = "int n = undeclared;\n"
BAD_FORMAT = "int*  pointer=nullptr;\n"


class CppLintFixtures(unittest.TestCase):
    def setUp(self):
        if not sys.platform.startswith("linux"):
            self.skipTest("the changed-lines C++ lint gate runs on Linux")
        missing = [tool for tool in TOOLS if not shutil.which(tool)]
        if missing:
            message = "C++ lint fixtures need: " + ", ".join(missing)
            if os.environ.get("JA2_REQUIRE_CPP_LINT_FIXTURES") == "1":
                self.fail(message)
            self.skipTest(message)
        require_git(self)
        isolate_git(self.addCleanup)
        tmp = tempfile.TemporaryDirectory(prefix="ja2-cpp-lint-")
        self.addCleanup(tmp.cleanup)
        self.repo, _ = make_repo(Path(tmp.name))
        self.build = Path(tmp.name) / "build"
        self.build.mkdir()
        for name in (".clang-format", ".clang-tidy"):
            shutil.copyfile(ROOT / name, self.repo / name)
        run("add", ".", cwd=self.repo)
        run("commit", "-qm", "lint configuration", cwd=self.repo)
        run("push", "-q", "origin", "master", cwd=self.repo)

    def change(self, **files):
        commands = []
        for name, content in files.items():
            file = self.repo / (name + ".cc")
            file.write_text("// line numbers are part of the fixture\n" + content, encoding="utf-8")
            commands.append({
                "directory": str(self.repo),
                "file": str(file),
                "arguments": ["c++", "-std=c++20", "-c", str(file)],
            })
        (self.build / "compile_commands.json").write_text(json.dumps(commands), encoding="utf-8")
        run("add", ".", cwd=self.repo)
        run("commit", "-qm", "fixture change", cwd=self.repo)

    def lint(self, expected):
        env = {**os.environ, "CI_BASE_REF": "master"}
        proc = subprocess.run(
            ["bash", str(ROOT / ".ci/ci-lint-cpp.sh"), str(self.repo), str(self.build)],
            env=env, capture_output=True, text=True, timeout=30,
        )
        output = proc.stdout + proc.stderr
        self.assertEqual(proc.returncode, expected, output)
        self.assertRegex(output, r"clang-format version 22\.1\.8\b")
        return output

    def test_clean_change(self):
        self.change(clean=CLEAN)
        output = self.lint(0)
        self.assertIn("clang-tidy on: clean.cc", output)
        self.assertNotIn("no tidy coverage", output)

    def test_format_change_names_line_and_converges(self):
        self.change(formatting=BAD_FORMAT)
        output = self.lint(1)
        self.assertIn("+++ b/formatting.cc", output)
        # The hunk's context can begin on line 1; assert the exact changed line at 2.
        self.assertRegex(output, r"@@ -1,2 \+1,2 @@")
        self.assertIn("-int*  pointer=nullptr;", output)
        self.assertIn("clang-format would change", output)
        # git-clang-format may return 1 when it successfully modifies a file.
        first = subprocess.run(
            ["git", "clang-format", "origin/master", "--", "formatting.cc"], cwd=self.repo,
            capture_output=True, text=True, timeout=30,
        )
        self.assertIn(first.returncode, (0, 1), first.stderr or first.stdout)
        self.assertIn("changed files:", first.stdout)
        self.assertEqual((self.repo / "formatting.cc").read_text().splitlines()[1], CLEAN.strip())
        residual = run("clang-format", "--diff", "origin/master", "--", "formatting.cc", cwd=self.repo)
        self.assertNotIn("diff --git", residual, residual)
        run("add", ".", cwd=self.repo)
        run("commit", "-qm", "format fixture", cwd=self.repo)
        self.lint(0)

    def test_enabled_finding_fails(self):
        self.change(finding=FINDING)
        output = self.lint(1)
        self.assertRegex(output, r"finding\.cc:2:\d+: .*\[modernize-use-nullptr(?:,[^\]]+)?\]")
        self.assertIn("clang-tidy findings", output)

    def test_compiler_diagnostic_does_not_gate(self):
        self.change(parse=PARSE_ERROR)
        output = self.lint(0)
        self.assertRegex(output, r"parse\.cc:2:\d+: .*\[clang-diagnostic-")
        self.assertIn("no tidy coverage", output)

    def test_finding_still_fails_with_a_compiler_diagnostic(self):
        self.change(finding=FINDING, parse=PARSE_ERROR)
        output = self.lint(1)
        self.assertRegex(output, r"finding\.cc:2:\d+: .*\[modernize-use-nullptr(?:,[^\]]+)?\]")
        self.assertRegex(output, r"parse\.cc:2:\d+: .*\[clang-diagnostic-")
        self.assertIn("no tidy coverage", output)
        self.assertIn("clang-tidy findings", output)
