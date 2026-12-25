"""Tests for total_coverage.py, against real git repos."""
import contextlib
import io
import os
import shutil
import subprocess
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import total_coverage  # noqa: E402


class Total(unittest.TestCase):
    def setUp(self):
        self.root = tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree, self.root)
        self.addCleanup(os.chdir, os.getcwd())
        os.chdir(self.root)
        self.write(".github/coverage", "80\nexclude vendored/*\n")
        for path in ("src/a.vala", "host/b.cpp", "tests/T.vala", "vendored/v.c"):
            self.write(path, "x\n")
        for arguments in (("init", "-q"), ("add", "-A")):
            subprocess.run(("git",) + arguments, check=True)

    def write(self, path, text):
        os.makedirs(os.path.dirname(path) or ".", exist_ok=True)
        with open(path, "w", encoding="utf-8") as file:
            file.write(text)

    def check(self, *records):
        report = ""
        for path, hits in records:
            lines = "".join(f"DA:{number},{count}\n" for number, count in enumerate(hits, 1))
            report += f"SF:{path}\n{lines}end_of_record\n"
        self.write("out/native.lcov", report)
        output = io.StringIO()
        with contextlib.redirect_stdout(output):
            status = total_coverage.main(["out/native.lcov"])
        return status, output.getvalue()

    def test_enough(self):
        status, output = self.check(("src/a.vala", [1, 1, 1, 1]), ("host/b.cpp", [0]), ("vendored/v.c", [0] * 9))
        self.assertEqual(status, 0, output)
        self.assertIn("80.0% (4 of 5 lines", output)

    def test_too_little(self):
        status, output = self.check(("src/a.vala", [1, 0]), ("host/b.cpp", [1]))
        self.assertEqual(status, 1)
        self.assertIn("50.0%  src/a.vala", output)
        self.assertIn("below 80%", output)

    def test_a_line_run_by_any_program_counts(self):
        status, output = self.check(("src/a.vala", [0, 1]), ("src/a.vala", [1, 0]), ("host/b.cpp", [1]))
        self.assertEqual(status, 0, output)

    def test_a_file_no_test_builds(self):
        status, output = self.check(("src/a.vala", [1]))
        self.assertEqual(status, 1)
        self.assertIn("No test builds host/b.cpp", output)

    def test_nothing_measured(self):
        status, output = self.check()
        self.assertEqual(status, 1)


if __name__ == "__main__":
    unittest.main()
