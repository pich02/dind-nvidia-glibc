# dind-nvidia-glibc

Docker-in-Docker image (glibc/Ubuntu) with the NVIDIA Container Toolkit, designed for Forgejo/act runners that need to run GPU/Vulkan CI jobs.

## Why

- `docker:dind` (Alpine/musl) makes NVIDIA/toolkit integration more fragile.
- Jobs (e.g. O3DE smoke) need Vulkan + an NVIDIA GPU inside containers launched **by** the DinD daemon.
- The host driver version changes (e.g. `620.73.04` -> `620.85.02`). The image must **not** bundle driver libraries: they are mounted from the host.

## How it works

The image installs `docker.io` + `nvidia-container-toolkit` + the `dockerd-entrypoint.sh` helpers.

On startup, `entrypoint.sh`:

1. Symlinks host NVIDIA libraries from `/host-libs` into `/usr/lib/x86_64-linux-gnu` (`libnvidia-*`, `libcuda*`, `libEGL_nvidia*`, `libGLX_nvidia*`, `libGLESv*_nvidia*`, `libnvoptix*`, `libcudadebugger*`) + `libtirpc` when present.
2. Copies Vulkan/EGL ICDs from the host mounts:
   - `/host-vulkan-icd/nvidia_icd.json` -> `/usr/share/vulkan/icd.d/` and `/etc/vulkan/icd.d/`
   - `/host-egl/10_nvidia.json` -> `/usr/share/glvnd/egl_vendor.d/`
3. Copies an optional CDI spec `/host-cdi/nvidia.yaml` -> `/etc/cdi/nvidia.yaml`.
4. Configures the NVIDIA runtime for Docker (`nvidia-ctk runtime configure`).
5. Starts `dockerd-entrypoint.sh` (or falls back to `dockerd`).

Result: the DinD Docker daemon has the NVIDIA runtime and sees the host driver libraries; job containers started with `--gpus all` receive the NVIDIA injection.

## Required mounts (DinD compose)

```yaml
services:
  dind:
    image: pich02/dind-nvidia-glibc:latest
    privileged: true
    environment:
      - DOCKER_TLS_CERTDIR=
    devices:
      - /dev/dri:/dev/dri
      - /dev/nvidia0:/dev/nvidia0
      - /dev/nvidiactl:/dev/nvidiactl
      - /dev/nvidia-uvm:/dev/nvidia-uvm
      - /dev/nvidia-uvm-tools:/dev/nvidia-uvm-tools
      - /dev/nvidia-modeset:/dev/nvidia-modeset
    volumes:
      - dind-data:/var/lib/docker
      - /usr/lib:/host-libs:ro
      - /usr/share/vulkan/icd.d:/host-vulkan-icd:ro
      - /usr/share/glvnd/egl_vendor.d:/host-egl:ro
```

> Do not override `command:` unless necessary: the image entrypoint handles init. `DOCKER_TLS_CERTDIR=` disables TLS (like classic dind on an internal network).

## Forgejo runner config (act_runner)

The runner creates job containers through the DinD Docker daemon. You must pass GPU capabilities **and** allow the mounts:

- `container.options` (example):
  ```
  --cpus=6 --gpus all -e NVIDIA_VISIBLE_DEVICES=all -e NVIDIA_DRIVER_CAPABILITIES=graphics,compute,utility --device /dev/dri --device /dev/nvidia0 --device /dev/nvidiactl --device /dev/nvidia-uvm --device /dev/nvidia-uvm-tools --device /dev/nvidia-modeset -v /var/run/docker.sock:/var/run/docker.sock -v /usr/share/vulkan/icd.d/nvidia_icd.json:/usr/share/vulkan/icd.d/nvidia_icd.json:ro -v /usr/share/glvnd/egl_vendor.d/10_nvidia.json:/usr/share/glvnd/egl_vendor.d/10_nvidia.json:ro
  ```
- `container.valid_volumes` must include at least: `/var/run`, `/var/run/docker.sock`, cache paths, **and** the two ICD/vendor files above (otherwise the runner silently ignores them).

### Example (compose + runner config, adapt as needed)

```yaml
services:
  dind:
    image: pich02/dind-nvidia-glibc:latest
    privileged: true
    environment:
      - DOCKER_TLS_CERTDIR=          # disables TLS on the DinD daemon
    devices:
      - /dev/dri:/dev/dri
      - /dev/nvidia0:/dev/nvidia0
      - /dev/nvidiactl:/dev/nvidiactl
      - /dev/nvidia-uvm:/dev/nvidia-uvm
      - /dev/nvidia-uvm-tools:/dev/nvidia-uvm-tools
      - /dev/nvidia-modeset:/dev/nvidia-modeset
    volumes:
      - dind-data:/var/lib/docker
      - /usr/lib:/host-libs:ro
      - /usr/share/vulkan/icd.d:/host-vulkan-icd:ro
      - /usr/share/glvnd/egl_vendor.d:/host-egl:ro

  runner:
    image: code.forgejo.org/forgejo/runner:<version>
    depends_on:
      - dind
    environment:
      - DOCKER_HOST=tcp://dind:2375  # runner talks to the DinD daemon
    volumes:
      - runner-data:/data
      - ./config.yml:/config.yml:ro
    command: forgejo-runner daemon --config /config.yml

volumes:
  dind-data:
  runner-data:
```

`config.yml` excerpt (act_runner):

```yaml
container:
  network: <compose_network_of_the_dind_service>   # e.g. forgejo-runners_default
  options: >-
    --gpus all
    -e NVIDIA_VISIBLE_DEVICES=all
    -e NVIDIA_DRIVER_CAPABILITIES=graphics,compute,utility
    --device /dev/dri
    --device /dev/nvidia0 --device /dev/nvidiactl
    --device /dev/nvidia-uvm --device /dev/nvidia-uvm-tools --device /dev/nvidia-modeset
    -v /var/run/docker.sock:/var/run/docker.sock
    -v /usr/share/vulkan/icd.d/nvidia_icd.json:/usr/share/vulkan/icd.d/nvidia_icd.json:ro
    -v /usr/share/glvnd/egl_vendor.d/10_nvidia.json:/usr/share/glvnd/egl_vendor.d/10_nvidia.json:ro
  valid_volumes:
    - /var/run
    - /var/run/docker.sock
    - /usr/share/vulkan/icd.d/nvidia_icd.json
    - /usr/share/glvnd/egl_vendor.d/10_nvidia.json
    # + any cache volumes
```

> Job containers are created by the DinD daemon (not the host Docker). The runner must therefore join the same Docker network as `dind`, and GPU/ICD options are applied to job containers via `container.options` + `valid_volumes`.

## Caveats

- `--gpus all` injects NVIDIA libraries, but automatic Vulkan ICD injection may not be sufficient depending on the environment: explicitly mounting the ICD/vendor files in the runner options is the reliable workaround.
- Driver libraries come from the host (`/host-libs` mount): no image rebuild is needed when the driver changes.
- If the **host Docker daemon's** NVIDIA runtime is out of sync (driver updated, missing libraries), avoid the `deploy.resources.devices driver=nvidia` reservation on the host side and prefer explicit devices + mounts.
- Runner `valid_volumes` silently filters unapproved volumes (`[...] is not a valid volume, will be ignored`).

## Build / publishing

Forgejo CI: `.forgejo/workflows/build.yml` builds the image on every push (all branches and tags). Publishing to Docker Hub (`pich02/dind-nvidia-glibc`) happens only on a `v*` tag push (publishes the version tag `${{ github.ref_name }}` + `latest`). Manual `workflow_dispatch` is available (publishes only when run on a `v*` tag ref). Required secret: `DOCKERHUB_TOKEN`.
