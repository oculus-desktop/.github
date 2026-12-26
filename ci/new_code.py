#!/usr/bin/python3
"""Fails when less than the repo's minimum of the lines changed since a base commit were run by the tests.

usage: new_code.py --base <commit> <directory of *.lcov reports>, from the repo's root.

.github/new-code-coverage holds the minimum percentage on its first line, then any number of "exclude <glob>" lines.
diff-cover does the line arithmetic. This adds what it cannot know: a changed source file that no report mentions was
never built or loaded by a test, and would otherwise pass unnoticed.
"""
import argparse
import fnmatch
import glob
import os
import subprocess
import sys

CONFIG = ".github/new-code-coverage"
SOURCES = (".vala", ".c", ".cpp", ".rs", ".py", ".js")
# Test code and other people's code are not the program
EXCLUDED = ("tests", "test", "subprojects", "examples", "vendor", "third-party")


def read_config(path):
    with open(path, encoding="utf-8") as config:
        lines = [line.strip() for line in config]
    lines = [line for line in lines if line and not line.startswith("#")]
    if not lines or not lines[0].isdigit() or int(lines[0]) > 100:
        raise ValueError(f"{path}: the first line has to be a percentage")
    patterns = []
    for line in lines[1:]:
        word, _, pattern = line.partition(" ")
        if word != "exclude" or not pattern.strip():
            raise ValueError(f"{path}: expected 'exclude <glob>', got {line!r}")
        patterns.append(pattern.strip())
    return int(lines[0]), patterns


def is_program(path, patterns):
    if not path.endswith(SOURCES):
        return False
    # _ci_*: what test.sh builds in the checkout, which a repo's .gitignore need not name
    if any(part in EXCLUDED or part.startswith("_ci_") for part in path.split("/")[:-1]):
        return False
    return not any(fnmatch.fnmatch(path, pattern) for pattern in patterns)


def git(*arguments):
    return subprocess.run(("git", "-c", "core.quotePath=false") + arguments, check=True, stdout=subprocess.PIPE,
                          text=True).stdout


def changed_files(base):
    """Files with added lines since the branch left `base`, committed or not."""
    start = git("merge-base", base, "HEAD").strip()
    changed = set()
    for line in git("diff", "--numstat", "--no-renames", start).splitlines():
        added, _, path = line.split("\t", 2)
        if added not in ("0", "-"):
            changed.add(path)
    changed.update(git("ls-files", "--others", "--exclude-standard").splitlines())
    return changed


def merge_reports(directory, root, patterns, output):
    """One report of the program's files, paths relative to the repo. Returns the files it mentions."""
    seen = set()
    with open(output, "w", encoding="utf-8") as merged:
        for report in sorted(glob.glob(os.path.join(directory, "*.lcov"))):
            record = None
            with open(report, encoding="utf-8") as lines:
                for line in lines:
                    line = line.rstrip("\n")
                    if line.startswith("SF:"):
                        path = os.path.relpath(os.path.join(root, line[3:]), root)
                        record = None
                        if not path.startswith("..") and is_program(path, patterns):
                            record = [f"SF:{path}"]
                            seen.add(path)
                    elif record is not None:
                        record.append(line)
                        if line == "end_of_record":
                            merged.write("\n".join(record) + "\n")
                            record = None
    return seen


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--base", required=True, help="commit the change started from")
    parser.add_argument("reports", help="directory holding the tests' *.lcov reports")
    args = parser.parse_args(argv)

    root = os.getcwd()
    minimum, patterns = read_config(CONFIG)
    changed = sorted(path for path in changed_files(args.base) if is_program(path, patterns))
    if not changed:
        print(f"No program code changed since {args.base}: nothing to check")
        return 0

    merged = os.path.join(args.reports, "merged.info")
    seen = merge_reports(args.reports, root, patterns, merged)

    unrun = [path for path in changed if path not in seen]
    for path in unrun:
        print(f"::error file={path}::No test builds or loads {path}")

    failed = bool(unrun)
    if seen:
        status = subprocess.run(["diff-cover", merged, f"--compare-branch={args.base}", "--include-untracked",
                                 f"--fail-under={minimum}"]).returncode
        if status != 0:
            print(f"::error::Less than {minimum}% of the changed lines are covered")
            failed = True
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
