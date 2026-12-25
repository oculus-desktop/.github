#!/bin/bash
# Prepares a fedora:45 container for test.sh: the Oculus package repo and the tools every repo needs.
set -euo pipefail

dnf -y -q install skopeo dnf5-plugins git

# granite, wingpanel, marble, ... come from the Oculus Pantheon repo (a dnf repo inside an OCI image), not Fedora
skopeo copy -q docker://ghcr.io/oculus-desktop/pantheon-repo:latest dir:/tmp/pantheon-repo
mkdir -p /localrepo
for layer in /tmp/pantheon-repo/*; do tar -xf "$layer" -C /localrepo 2>/dev/null || true; done
rm -rf /tmp/pantheon-repo
printf '[oculus-pantheon]\nname=Oculus Pantheon\nbaseurl=file:///localrepo/repo\nenabled=1\ngpgcheck=0\npriority=10\n' \
  > /etc/yum.repos.d/oculus-pantheon.repo

dnf -y -q install meson ninja-build gcc gcc-c++ vala gettext python3 rpm-build gcovr desktop-file-utils \
  libappstream-glib appstream python3-diff-cover python3-coverage xorg-x11-server-Xvfb xorg-x11-xauth dbus-daemon mesa-dri-drivers dejavu-sans-fonts \
  findutils diffutils glib2-devel
