#!/bin/bash
# usage: install-deps.sh <repo name> <source dir> <packages checkout>
# Build dependencies come from the specs of the packages built from the repo. A repo without a spec (most Flatpak
# apps), or one that needs more to test, lists packages in .github/test-deps.txt, one per line.
set -euo pipefail
repo=$1 src=$2 packages=$3

specs=()
while read -r component; do
  spec=$packages/specs/oculus-$component/oculus-$component.spec
  [ ! -f "$spec" ] || specs+=("$spec")
done < <(awk -F'\t' -v r="${repo#oculus-}" '($4 != "" ? $4 : $1) == r { print $1 }' "$packages/components.tsv")
[ ! -f "$packages/specs/$repo/$repo.spec" ] || specs+=("$packages/specs/$repo/$repo.spec")

if [ ${#specs[@]} -gt 0 ]; then
  printf '%s\n' "${specs[@]}" | sort -u | while read -r spec; do dnf -y -q builddep "$spec"; done
fi
if [ -f "$src/.github/test-deps.txt" ]; then
  grep -vE '^[[:space:]]*(#|$)' "$src/.github/test-deps.txt" | xargs -r -d '\n' dnf -y -q install
fi
