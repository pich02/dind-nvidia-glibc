# Changelog

All notable changes to this project are documented in this file.

## [Unreleased]

### Documentation
- Add a Forgejo runner compose/config example to the README (#2).
- Translate `README.md` and `AGENTS.md` to English (#3).
- Document the release process in `AGENTS.md` (tag + Forgejo release + changelog update).

## [v1.0.1] - 2026-12-30

### Fixed
- Run `ldconfig` after host-library symlinks so `nvidia-container-cli` discovery works reliably (`239f050`).

## [v1.0.0] - 2026-12-30

### Changed
- Build the image on every push (all branches and tags); publish to Docker Hub only on `v*` tag pushes (publishes the version tag + `latest`) (#1).

### Added
- Initial tagged release of the glibc DinD + NVIDIA Container Toolkit image.
