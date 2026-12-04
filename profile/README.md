# Oculus Desktop

**Oculus Desktop** is an immutable, image-based Linux distribution built on **Fedora Image Mode (`fedora-bootc`)** with the **elementary OS Pantheon** desktop.

The whole OS is a single OCI container image. It is built in CI, signed, published to `ghcr.io`, and applied atomically with `bootc`. Updates and rollbacks are image swaps, so there is almost no post-install drift.

## Architecture

```mermaid
flowchart LR
  P[packages<br/>RPM specs, COPR] --> O[os-image<br/>Containerfile, rootfs overlays]
  F[Fedora fedora-bootc base<br/>+ Pantheon + RPM Fusion] --> O
  O -->|cosign-signed OCI| G[(ghcr.io/oculus-desktop/os-image)]
  G -->|bootc switch / upgrade| S[Installed systems]
  G --> I[installer<br/>bootc-image-builder]
  I --> A[ISO / QCOW2 / raw]
  D[docs<br/>ADRs] -.explains.-> O
  H[.github<br/>shared CI + templates] -.serves.-> O & I & P & D
```

```text
 packages ──► COPR RPMs ──┐
 Fedora bootc + Pantheon ─┼─► os-image ──► ghcr.io (signed) ──► bootc upgrade
                          │                    └──► installer ──► ISO / QCOW2 / raw
```

## Repositories

| Repository | Purpose |
|---|---|
| [`os-image`](https://github.com/oculus-desktop/os-image) | The `Containerfile`, rootfs overlays, dconf defaults and build/sign/publish CI |
| [`installer`](https://github.com/oculus-desktop/installer) | ISO, QCOW2 and raw disk images via `bootc-image-builder` |
| [`packages`](https://github.com/oculus-desktop/packages) | RPM specs, patches and branding built in COPR |
| [`docs`](https://github.com/oculus-desktop/docs) | Architecture Decision Records and documentation |
| [`.github`](https://github.com/oculus-desktop/.github) | This profile, issue templates, contribution rules, reusable workflows |

## Design principles

1. **Declarative and atomic.** The image is the source of truth. No package-by-package installs on the host.
2. **Upstream first.** Use Fedora packages as-is. Carry downstream patches only when needed, and try to upstream them.
3. **Curated defaults.** Pantheon, GNOME Web (Epiphany, installed from the Oculus Flatpak remote) with full GStreamer codecs, and PWAs. No Firefox or Chromium in the base image.
4. **Modern primitives.** `composefs`, `kmscon`, `ntsync`, `systemd-homed`, `oo7`, `malcontent`, `stratis`, `podman`.
5. **Reproducible and verifiable.** Everything is built in CI and signed with keyless `cosign`.
6. **Decisions are written down.** See the ADRs in [`docs`](https://github.com/oculus-desktop/docs).
