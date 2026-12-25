# Tests and releases

Every repo calls `.github/workflows/vala-test.yml` with a copy of [`test.yml`](test.yml) as its
`.github/workflows/test.yml`. The copy is the same everywhere; what differs lives in three optional files in the repo:

| File | Meaning |
|---|---|
| `.github/test-deps.txt` | dnf packages to build and test with, beyond what the repo's RPM specs require |
| `.github/meson-options.txt` | extra `meson setup` options, one per line |
| `.github/release` | what a green push to main releases: `rpm` and/or `flatpak <app id>` |

CI runs `meson test` under Xvfb and a private session bus, and fails below 10% line coverage of the repo's Vala.

* `rpm`: the tested commit is tagged `27.0-<N+1>` and `packages` follows the new tag.
* `flatpak <app id>`: `flatpak-remote` rebuilds the app.

A red main releases nothing, and whatever follows main by itself takes its newest green commit.

## Running it locally

```bash
ci/local.sh image          # build the container once (again when build dependencies change)
ci/local.sh run <repo dir> # the same build, tests and coverage check as CI
```
