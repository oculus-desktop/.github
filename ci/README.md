# Tests and releases

Every repo calls `.github/workflows/vala-test.yml` with a copy of [`test.yml`](test.yml) as its
`.github/workflows/test.yml`. The copy is the same everywhere; what differs lives in optional files in the repo:

| File | Meaning |
|---|---|
| `.github/test-deps.txt` | dnf packages to build and test with, beyond what the repo's RPM specs require |
| `.github/meson-options.txt` | extra `meson setup` options, one per line |
| `.github/coverage` | the percentage of all Vala, C and C++ lines the tests must run (see below) |
| `.github/new-code-coverage` | the percentage of changed lines the tests must run (see below) |
| `.github/release` | what a green push to main releases: `rpm` and/or `flatpak <app id>` |

CI runs `meson test` under Xvfb and a private session bus, and fails below 10% line coverage of the repo's Vala.

## The whole component

A new component has `.github/coverage` (first line `80`, then any `exclude <glob>` lines, for code that is not the
repo's own). CI fails when less than that share of all its Vala, C and C++ lines was run, or when a source file is not
built by any test. QML is not measured, so keep logic in C++. A repo without a CMake-free way to test its Qt classes
builds them in `meson.build` for the tests, with Qt Test.

## New code

A repo with `.github/new-code-coverage` (first line a percentage, then any `exclude <glob>` lines) also fails when less
than that share of the lines changed since the last green commit on main (`refs/ci/green`), or since a pull request's
base, was run. A changed source file that no test builds or loads fails too.

* Vala, C and C++: from `meson test`, nothing to do.
* Rust: have `meson test` run `cargo test`; add `llvm` to `.github/test-deps.txt`.
* JavaScript and Python: the test writes an lcov report to `$COVERAGE_DIR`, for example
  `node --test --experimental-test-coverage --test-reporter=lcov --test-reporter-destination="$COVERAGE_DIR/page.lcov"`.
* A repo with no `meson.build` runs `tests/test_*.py` under `coverage`.

## Releases

* `rpm`: the tested commit is tagged `27.0-<N+1>` and `packages` follows the new tag.
* `flatpak <app id>`: `flatpak-remote` rebuilds the app.

A red main releases nothing, and whatever follows main by itself takes its newest green commit.

## Running it locally

```bash
ci/local.sh image          # build the container once (again when build dependencies change)
ci/local.sh run <repo dir> # the same build, tests and coverage check as CI
```
