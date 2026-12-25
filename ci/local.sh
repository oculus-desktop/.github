#!/bin/bash
# usage: local.sh image [packages checkout]  |  local.sh run <repo dir> [command...]  |  local.sh clean <repo dir>
# Runs ci/test.sh in a container set up like CI's, with the build dependencies of every spec installed.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
image=localhost/oculus-ci:latest
# Layers do not fit in a tmpfs /tmp
export TMPDIR=${OCULUS_CI_TMPDIR:-/var/tmp}

case ${1:-} in
  image)
    packages=$(cd "${2:-$here/../../packages}" && pwd)
    name=oculus-ci-image-$$
    podman run --name "$name" --cgroups=disabled --security-opt label=disable \
      -v "$here":/ci:ro -v "$packages":/packages:ro quay.io/fedora/fedora:45 bash -c '
        set -e
        /ci/setup.sh
        for spec in /packages/specs/*/*.spec; do
          dnf -y -q builddep "$spec" >/dev/null 2>&1 || echo "skipped deps of ${spec##*/}"
        done
        dnf clean all >/dev/null'
    podman commit -q "$name" "$image"
    podman rm "$name" >/dev/null
    ;;
  clean)
    # Exactly what CI does, in a fresh container: slow, but it catches a missing line in .github/test-deps.txt
    src=$(cd "$2" && pwd)
    packages=$(cd "${3:-$here/../../packages}" && pwd)
    exec podman run --rm --cgroups=disabled --security-opt label=disable \
      -v "$here":/ci:ro -v "$src":/src -v "$packages":/packages:ro -w /src quay.io/fedora/fedora:45 \
      bash -c '/ci/setup.sh && /ci/install-deps.sh "$1" /src /packages && /ci/test.sh /src' _ "$(basename "$src")"
    ;;
  run)
    src=$(cd "$2" && pwd); shift 2
    [ $# -gt 0 ] || set -- bash -c '[ ! -f /src/.github/test-deps.txt ] \
      || grep -vE "^[[:space:]]*(#|$)" /src/.github/test-deps.txt | xargs -r -d "\n" dnf -y -q install
      exec /ci/test.sh /src'
    exec podman run --rm --cgroups=disabled --security-opt label=disable \
      -e MIN_COVERAGE -e BUILD_DIR -e NEW_CODE_BASE -v "$here":/ci:ro -v "$src":/src -w /src "$image" "$@"
    ;;
  *)
    sed -n '2,3p' "$0"; exit 2 ;;
esac
