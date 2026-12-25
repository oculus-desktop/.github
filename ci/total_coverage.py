#!/usr/bin/python3
"""Fails when the tests run less than the repo's minimum of all its native lines.

usage: total_coverage.py <lcov report of the Vala, C and C++>, from the repo's root.

.github/coverage holds the minimum percentage on its first line, then any number of "exclude <glob>" lines. A source
file the report does not mention was never built by a test, and fails: it would otherwise not count against the total.
"""
import argparse
import os
import sys
import tempfile

import new_code

CONFIG = ".github/coverage"
NATIVE = (".vala", ".c", ".cpp")


def sources(patterns):
    return sorted(path for path in new_code.git("ls-files").splitlines()
                  if path.endswith(NATIVE) and new_code.is_program(path, patterns))


def line_counts(report):
    """{(file, line): run} of an lcov report; a line several programs built is run if any of them ran it."""
    lines = {}
    path = None
    with open(report, encoding="utf-8") as records:
        for record in records:
            if record.startswith("SF:"):
                path = record[3:].strip()
            elif record.startswith("DA:"):
                number, hits = record[3:].strip().split(",")[:2]
                key = (path, int(number))
                lines[key] = lines.get(key, False) or int(hits) > 0
    return lines


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("report", help="lcov report of the tests")
    args = parser.parse_args(argv)

    root = os.getcwd()
    minimum, patterns = new_code.read_config(CONFIG)
    with tempfile.TemporaryDirectory() as reports:
        os.symlink(os.path.abspath(args.report), os.path.join(reports, "native.lcov"))
        merged = os.path.join(reports, "program.info")
        seen = new_code.merge_reports(reports, root, patterns, merged)
        lines = line_counts(merged)

    unbuilt = [path for path in sources(patterns) if path not in seen]
    for path in unbuilt:
        print(f"::error file={path}::No test builds {path}")

    run = sum(lines.values())
    percent = 100 * run / len(lines) if lines else 0.0
    print(f"Line coverage of the Vala, C and C++: {percent:.1f}% ({run} of {len(lines)} lines, minimum {minimum}%)")
    if percent < minimum:
        for path in sorted(seen):
            of_file = [hit for (name, _), hit in lines.items() if name == path]
            print(f"  {100 * sum(of_file) / max(len(of_file), 1):5.1f}%  {path}")
        print(f"::error::Line coverage is below {minimum}%")
        return 1
    return 1 if unbuilt else 0


if __name__ == "__main__":
    sys.exit(main())
