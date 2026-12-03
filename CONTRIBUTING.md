# Contributing to Oculus Desktop

## Commits
- Use [Conventional Commits](https://www.conventionalcommits.org/): `feat:`, `fix:`, `docs:`, `ci:`, `chore:`.
- Keep commits focused. One logical change per commit.
- Sign off commits (`git commit -s`).

## Where changes go
- OS contents, overlays, defaults: `os-image`
- Custom RPMs, branding, patches: `packages`
- Image/ISO generation: `installer`
- Design rationale: add or amend an ADR in `docs`

## Testing an image in a VM
1. Build locally: `podman build -t localhost/oculus:dev .` and run `podman run --rm localhost/oculus:dev bootc container lint`.
2. Build a disk image with `bootc-image-builder` (see the `installer` repo: `make qcow2`).
3. Boot it with `make run-vm`, then check: login, `bootc status`, the Pantheon session, Epiphany video playback.
4. For an existing bootc host, test with `sudo bootc switch <your-test-image>` and reboot. Roll back with `sudo bootc rollback`.

## Pull request checks
- CI builds the image and runs `bootc container lint`.
- Workflow and issue-template YAML must parse.
- Update docs or add an ADR when you change an architectural decision.
- Describe how you tested in the PR body (VM, hardware, image digest).
