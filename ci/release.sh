#!/bin/bash
# usage: release.sh green|plan|tag|notify <source dir>
# .github/release of a repo, one line each:  "rpm"  and/or  "flatpak <app id>"
set -euo pipefail
step=$1
cd "$2"
file=.github/release

case $step in
  green)
    # What the next run of a repo with .github/new-code-coverage compares against. Never moves backwards.
    [ -f .github/new-code-coverage ] || exit 0
    git push origin "$GITHUB_SHA:refs/ci/green" || echo "refs/ci/green is already past $GITHUB_SHA"
    ;;
  plan)
    rpm=false flatpak=
    if [ -f "$file" ]; then
      grep -qxE 'rpm' "$file" && rpm=true
      flatpak=$(sed -n 's/^flatpak \([A-Za-z0-9._-]*\)$/\1/p' "$file" | head -1)
    fi
    { echo "rpm=$rpm"; echo "flatpak=$flatpak"; } | tee -a "$GITHUB_OUTPUT"
    ;;
  tag)
    pattern='^[0-9]+\.[0-9]+-[0-9]+$'
    # Already released, by this commit or a later one
    if git tag --contains "$GITHUB_SHA" | grep -qE "$pattern"; then
      echo "already tagged: $(git tag --contains "$GITHUB_SHA" | grep -E "$pattern" | sort -V | head -1)"
      exit 0
    fi
    series=$(git tag -l | grep -E "$pattern" | sort -V | tail -1 | cut -d- -f1 || true)
    series=${series:-27.0}
    last=$(git tag -l "$series-*" | sed -n "s/^.*-\([0-9][0-9]*\)$/\1/p" | sort -n | tail -1)
    tag=$series-$((${last:-0} + 1))
    git tag "$tag" "$GITHUB_SHA"
    git push origin "refs/tags/$tag"
    echo "tagged $tag"
    ;;
  notify)
    repo=${GITHUB_REPOSITORY#*/}
    if [ "$RPM" = true ]; then
      gh api repos/oculus-desktop/packages/dispatches \
        -f event_type=upstream-fork-updated -F "client_payload[repo]=$repo"
    fi
    if [ -n "$FLATPAK" ]; then
      gh api repos/oculus-desktop/flatpak-remote/dispatches \
        -f event_type=app-updated -F "client_payload[app]=$FLATPAK" -F "client_payload[repo]=$repo"
    fi
    ;;
  *)
    echo "unknown step $step" >&2; exit 2 ;;
esac
