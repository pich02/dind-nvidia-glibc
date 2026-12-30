# AGENTS.md — dind-nvidia-glibc

## Repository purpose

Provide a **glibc DinD + NVIDIA Container Toolkit** image for Forgejo runners that execute CI jobs requiring GPU/Vulkan (e.g. O3DE).

## Key files

- `Dockerfile`: Ubuntu 26.04, `docker.io`, `nvidia-container-toolkit`, upstream dind helpers.
- `entrypoint.sh`: critical init logic (host lib symlinks, ICD/EGL, NVIDIA runtime config, dockerd startup).
- `.forgejo/workflows/build.yml`: build + Docker Hub push (`pich02/dind-nvidia-glibc:latest`).

## Modification rules

- **Do not bundle NVIDIA driver libraries** in the image. They must come from the host `/host-libs` mount (driver-version independence).
- Keep the entrypoint **idempotent** and tolerant of missing mounts (`|| true` / `-f` / `-d` checks).
- Do not hardcode a driver version (`620.xx`).
- If you change expected mount paths, update `README.md` and the stack/runner that consumes the image.
- Prefer `dockerd-entrypoint.sh` (upstream dind TLS/env handling) when available.

## Validation

- Green Forgejo CI build.
- Real smoke test: a Forgejo job that runs a container with `--gpus all` + `NVIDIA_DRIVER_CAPABILITIES=graphics,compute,utility` and verifies `vulkaninfo --summary` detects the NVIDIA GPU (not only `llvmpipe`).

## Release process

- Every git tag creation (`v*`) must be accompanied by a Forgejo release/publication for that tag and an update to `CHANGELOG.md`.
- `CHANGELOG.md` must follow the [Keep a Changelog 1.1.0](https://keepachangelog.com/en/1.1.0/) format.

## Integration context (forgejo-runners / azza stack)

- DinD runs on azza (Dockhand 5 env), `forgejo-runners` stack.
- The `forgejo-runner-azza` runner creates job containers through the DinD daemon.
- Runner options and `valid_volumes` must explicitly allow ICD/vendor mounts; `valid_volumes` silently ignores paths that are not listed.
- For debugging: check `docker info` (nvidia runtime present), `nvidia-container-cli info`, ICD presence inside the job container, and runner logs (`invalid volume`).
