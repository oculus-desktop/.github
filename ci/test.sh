#!/bin/bash
# usage: test.sh <source dir>
# Builds with coverage, runs meson test under a virtual display and a private session bus, installs to a staging
# folder, and fails when less than MIN_COVERAGE percent of the repo's Vala lines ran. A repo with
# .github/new-code-coverage also fails when too little of what changed ran (new_code.py), and one with .github/coverage
# when too little of all its Vala, C and C++ ran (total_coverage.py). CI and local runs use this.
#
# Tests of code gcovr does not see (the page scripts of a browser, Python) leave lcov reports in $COVERAGE_DIR.
# Rust tests run by `meson test` are covered by themselves.
set -euo pipefail
ci=$(cd "$(dirname "$0")" && pwd)
cd "$1"
MIN_COVERAGE=${MIN_COVERAGE:-50}
build=${BUILD_DIR:-_ci_build}
summary=${GITHUB_STEP_SUMMARY:-/dev/null}
gate=.github/new-code-coverage
total=.github/coverage
export COVERAGE_DIR="$PWD/$build/new-code"
# The checkout belongs to another user inside the container
export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=safe.directory GIT_CONFIG_VALUE_0='*'

# The commit the new code started from: the pull request's base, else the last commit of main that was green
new_code_base() {
  if [ -n "${NEW_CODE_BASE:-}" ]; then echo "$NEW_CODE_BASE"; return; fi
  if [ -n "${GITHUB_BASE_REF:-}" ]; then
    git fetch -q origin "$GITHUB_BASE_REF" && { git rev-parse FETCH_HEAD; return; }
  fi
  if git fetch -q origin refs/ci/green 2>/dev/null; then git rev-parse FETCH_HEAD; return; fi
  if git cat-file -e "${NEW_CODE_BEFORE:-none}^{commit}" 2>/dev/null; then echo "$NEW_CODE_BEFORE"; return; fi
  git rev-parse HEAD~1
}

check_new_code() {
  [ -f "$gate" ] || return 0
  local base
  base=$(new_code_base)
  echo "Checking the code changed since $base"
  python3 "$ci/new_code.py" --base "$base" "$COVERAGE_DIR"
}

# A repo of scripts has no build: its Python tests are all there is
if [ ! -f meson.build ]; then
  if [ ! -f "$gate" ] || [ ! -d tests ]; then echo "no meson.build: nothing to test"; exit 0; fi
  rm -rf "$build"
  mkdir -p "$COVERAGE_DIR"
  export COVERAGE_FILE="$PWD/$build/python.coverage"
  python3 -m coverage run --source=. -m unittest discover -s tests
  python3 -m coverage lcov -q -o "$COVERAGE_DIR/python.lcov"
  check_new_code
  exit
fi

options=()
if [ -f .github/meson-options.txt ]; then
  mapfile -t options < <(grep -vE '^[[:space:]]*(#|$)' .github/meson-options.txt)
fi

rm -rf "$build" _ci_destdir
mkdir -p "$COVERAGE_DIR"
rust=
if [ -f "$gate" ] && [ -n "$(git ls-files '*Cargo.toml')" ]; then
  rust=1
  export RUSTFLAGS='-C instrument-coverage' CARGO_TARGET_DIR="$PWD/$build/cargo"
  export LLVM_PROFILE_FILE="$PWD/$build/rust-profiles/%p-%m.profraw"
  # HOME is about to move, and cargo's settings with it
  export CARGO_HOME=${CARGO_HOME:-$HOME/.cargo}
fi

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

if [ -n "$rust" ] && compgen -G "$build/rust-profiles/*.profraw" >/dev/null; then
  llvm-profdata merge -sparse "$build"/rust-profiles/*.profraw -o "$build/rust.profdata"
  objects=()
  while IFS= read -r binary; do objects+=(-object "$binary"); done \
    < <(find "$CARGO_TARGET_DIR" -type f -executable ! -name '*.so' ! -name 'build-script-*' ! -name 'build_script_*' \
          ! -path '*/incremental/*')
  # The first object is positional
  llvm-cov export -format=lcov -instr-profile="$build/rust.profdata" \
    -ignore-filename-regex='(/\.cargo/|/usr/share/cargo/|/rustc/)' "${objects[@]:1}" > "$COVERAGE_DIR/rust.lcov"
fi

DESTDIR="$PWD/_ci_destdir" meson install -C "$build" --no-rebuild >/dev/null

# Test code and subprojects are not the program
exclude='(^|.*/)(tests?|subprojects|examples)/'
if [ -f "$gate" ] || [ -f "$total" ]; then
  # valac's C is gone by now, and the lcov writer wants every source it names
  gcovr --root . "$build" --filter '.*\.(vala|c|cpp)$' --exclude "$exclude" --exclude "(^|.*/)$build/" \
    --gcov-ignore-parse-errors --merge-mode-functions=separate --lcov "$COVERAGE_DIR/native.lcov"
fi
check_total_coverage() {
  [ -f "$total" ] || return 0
  python3 "$ci/total_coverage.py" "$COVERAGE_DIR/native.lcov" | tee "$build/total-coverage.txt"
  { echo "### Coverage of all Vala, C and C++ lines"; echo '```'; cat "$build/total-coverage.txt"; echo '```'; } \
    >> "$summary"
}
if [ -z "$(git ls-files '*.vala' | grep -vE '^(.*/)?(tests?|subprojects|examples)/' || true)" ]; then
  echo "no Vala: no coverage to check"
  check_total_coverage
  check_new_code
  exit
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
check_total_coverage
check_new_code
