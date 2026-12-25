#!/bin/bash
# usage: test.sh <source dir>
# Builds with coverage, runs meson test under a virtual display and a private session bus, installs to a staging
# folder, and fails when less than MIN_COVERAGE percent of the repo's Vala lines ran. CI and local runs use this.
set -euo pipefail
cd "$1"
MIN_COVERAGE=${MIN_COVERAGE:-10}
build=${BUILD_DIR:-_ci_build}
summary=${GITHUB_STEP_SUMMARY:-/dev/null}

[ -f meson.build ] || { echo "no meson.build: nothing to test"; exit 0; }

options=()
if [ -f .github/meson-options.txt ]; then
  mapfile -t options < <(grep -vE '^[[:space:]]*(#|$)' .github/meson-options.txt)
fi

rm -rf "$build" _ci_destdir
# debug: valac then writes #line directives, which is what makes coverage point at .vala files
meson setup "$build" --prefix=/usr --buildtype=debug -Db_coverage=true "${options[@]}"
meson compile -C "$build"

export HOME; HOME=$(mktemp -d)
export XDG_RUNTIME_DIR; XDG_RUNTIME_DIR=$(mktemp -d)
export LANG=C.UTF-8 NO_AT_BRIDGE=1 GTK_A11Y=none GSK_RENDERER=cairo GSETTINGS_BACKEND=memory GDK_BACKEND=x11
# WebKit's sandbox needs user namespaces, which the CI container may not create. Tests load only their own pages.
export WEBKIT_DISABLE_SANDBOX_THIS_IS_DANGEROUS=1
xvfb-run -a -s '-screen 0 1280x800x24' dbus-run-session -- \
  meson test -C "$build" --print-errorlogs --timeout-multiplier 3

DESTDIR="$PWD/_ci_destdir" meson install -C "$build" --no-rebuild >/dev/null

# Test code and subprojects are not the program
exclude='(^|.*/)(tests?|subprojects|examples)/'
if [ -z "$(git ls-files '*.vala' | grep -vE '^(.*/)?(tests?|subprojects|examples)/' || true)" ]; then
  echo "no Vala: no coverage to check"
  exit 0
fi

gcovr --root . "$build" --filter '.*\.vala$' --exclude "$exclude" \
  --gcov-ignore-parse-errors --merge-mode-functions=separate \
  --txt "$build/coverage.txt" --print-summary | tee "$build/coverage-summary.txt"
{
  echo "### Coverage of Vala lines (minimum $MIN_COVERAGE%)"
  echo '```'
  cat "$build/coverage-summary.txt"
  echo '```'
} >> "$summary"
percent=$(sed -n 's/^lines: \([0-9.]*\)%.*/\1/p' "$build/coverage-summary.txt")
awk -v p="$percent" -v m="$MIN_COVERAGE" 'BEGIN { exit !(p != "" && p+0 >= m+0) }' \
  || { cat "$build/coverage.txt"; echo "::error::Vala line coverage is ${percent:-unknown}%, below $MIN_COVERAGE%"; exit 1; }
echo "Vala line coverage: $percent%"
