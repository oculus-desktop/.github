"""Tests for new_code.py, against real git repos. Those that compare lines need diff-cover."""
import contextlib
import io
import os
import shutil
import subprocess
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import new_code  # noqa: E402


class Repo(unittest.TestCase):
    def setUp(self):
        self.root = tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree, self.root)
        previous = os.getcwd()
        self.addCleanup(os.chdir, previous)
        os.chdir(self.root)
        self.git("init", "-q", "-b", "main")
        self.write(".github/new-code-coverage", "80\n# generated\nexclude src/gen/*\n")
        self.write("src/old.vala", "void old () {\n}\n")
        self.write(".gitignore", "reports/\n")
        self.commit()
        self.base = self.git("rev-parse", "HEAD").strip()
        os.mkdir("reports")

    def git(self, *arguments):
        return subprocess.run(("git", "-c", "user.name=t", "-c", "user.email=t@localhost") + arguments, check=True,
                              stdout=subprocess.PIPE, text=True).stdout

    def write(self, path, text):
        os.makedirs(os.path.dirname(path) or ".", exist_ok=True)
        with open(path, "w", encoding="utf-8") as file:
            file.write(text)

    def commit(self):
        self.git("add", "-A")
        self.git("commit", "-q", "-m", "c")

    def report(self, name, path, hits):
        lines = "".join(f"DA:{number},{count}\n" for number, count in enumerate(hits, 1))
        self.write(f"reports/{name}.lcov", f"TN:\nSF:{path}\n{lines}end_of_record\n")

    def run_gate(self):
        output = io.StringIO()
        with contextlib.redirect_stdout(output):
            status = new_code.main(["--base", self.base, "reports"])
        return status, output.getvalue()


class ConfigTest(Repo):
    def test_reads_minimum_and_exclusions(self):
        self.assertEqual(new_code.read_config(new_code.CONFIG), (80, ["src/gen/*"]))

    def test_refuses_what_it_does_not_understand(self):
        for text in ("", "eighty\n", "101\n", "80\nignore x\n", "80\nexclude\n"):
            self.write("bad", text)
            with self.assertRaises(ValueError, msg=repr(text)):
                new_code.read_config("bad")

    def test_what_counts_as_the_program(self):
        for path in ("src/a.vala", "helper/src/lib.rs", "data/page.js", "scripts/x.py", "pam/x.c"):
            self.assertTrue(new_code.is_program(path, []), path)
        for path in ("tests/a.vala", "helper/tests/a.rs", "third-party/x.c", "README.md", "src/x.vapi"):
            self.assertFalse(new_code.is_program(path, []), path)
        self.assertFalse(new_code.is_program("src/gen/a.vala", ["src/gen/*"]))


class ChangedFilesTest(Repo):
    def test_committed_uncommitted_and_untracked_additions(self):
        self.write("src/committed.vala", "int a;\n")
        self.commit()
        self.write("src/old.vala", "void old () {\n    int b;\n}\n")
        self.write("src/untracked.vala", "int c;\n")
        self.assertEqual(new_code.changed_files(self.base),
                         {"src/committed.vala", "src/old.vala", "src/untracked.vala"})

    def test_what_the_build_leaves_behind_is_not_new_code(self):
        self.write("_ci_build/meson-private/sanity.c", "int a;\n")
        self.write("_ci_destdir/usr/share/app/page.js", "a();\n")
        status, output = self.run_gate()
        self.assertEqual(status, 0, output)

    def test_deletions_are_not_new_code(self):
        self.write("src/old.vala", "void old () {\n")
        self.assertEqual(new_code.changed_files(self.base), set())


class GateTest(Repo):
    def test_nothing_changed_passes_without_reports(self):
        self.write("tests/t.vala", "int t;\n")
        status, output = self.run_gate()
        self.assertEqual(status, 0, output)

    def test_file_no_test_loads_fails(self):
        self.write("src/unrun.vala", "int a;\n")
        status, output = self.run_gate()
        self.assertEqual(status, 1)
        self.assertIn("No test builds or loads src/unrun.vala", output)

    @unittest.skipUnless(shutil.which("diff-cover"), "needs diff-cover")
    def test_covered_change_passes(self):
        self.write("src/new.vala", "int a;\nint b;\n")
        self.report("native", os.path.join(self.root, "src/new.vala"), [1, 1])
        status, output = self.run_gate()
        self.assertEqual(status, 0, output)

    @unittest.skipUnless(shutil.which("diff-cover"), "needs diff-cover")
    def test_too_little_covered_fails(self):
        self.write("src/new.vala", "int a;\nint b;\nint c;\nint d;\nint e;\n")
        self.report("native", "src/new.vala", [1, 1, 1, 0, 0])
        status, output = self.run_gate()
        self.assertEqual(status, 1)
        self.assertIn("Less than 80%", output)

    @unittest.skipUnless(shutil.which("diff-cover"), "needs diff-cover")
    def test_only_changed_lines_count(self):
        self.write("src/old.vala", "void old () {\n    int added;\n}\n")
        self.report("native", "src/old.vala", [0, 1, 0])
        status, output = self.run_gate()
        self.assertEqual(status, 0, output)


if __name__ == "__main__":
    unittest.main()
