# dind-nvidia-glibc

Image Docker-in-Docker (glibc/Ubuntu) avec NVIDIA Container Toolkit, pensée pour les runners Forgejo/act qui doivent exécuter des jobs GPU/Vulkan.

## Pourquoi

- `docker:dind` (Alpine/musl) rend l'intégration NVIDIA/toolkit plus fragile.
- Les jobs (ex: O3DE smoke) ont besoin de Vulkan + GPU NVIDIA dans des conteneurs lancés **par** le daemon DinD.
- La version du driver hôte change (ex: `620.73.04` -> `620.85.02`). L'image ne doit **pas** embarquer les libs driver : elles sont montées depuis l'hôte.

## Comment ça marche

L'image installe `docker.io` + `nvidia-container-toolkit` + les helpers `dockerd-entrypoint.sh`.

Au démarrage, `entrypoint.sh` :

1. Symlink les libs NVIDIA de l'hôte depuis `/host-libs` vers `/usr/lib/x86_64-linux-gnu` (`libnvidia-*`, `libcuda*`, `libEGL_nvidia*`, `libGLX_nvidia*`, `libGLESv*_nvidia*`, `libnvoptix*`, `libcudadebugger*`) + `libtirpc` si présent.
2. Copie les ICD Vulkan/EGL depuis les mounts hôte :
   - `/host-vulkan-icd/nvidia_icd.json` -> `/usr/share/vulkan/icd.d/` et `/etc/vulkan/icd.d/`
   - `/host-egl/10_nvidia.json` -> `/usr/share/glvnd/egl_vendor.d/`
3. Copie un spec CDI optionnel `/host-cdi/nvidia.yaml` -> `/etc/cdi/nvidia.yaml`.
4. Configure le runtime NVIDIA pour Docker (`nvidia-ctk runtime configure`).
5. Lance `dockerd-entrypoint.sh` (ou `dockerd` en fallback).

Résultat : le daemon Docker du DinD dispose du runtime NVIDIA et voit les libs driver de l'hôte ; les conteneurs job lancés avec `--gpus all` reçoivent l'injection NVIDIA.

## Mounts requis (compose DinD)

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

> Ne pas forcer `command:` sauf besoin : l'entrypoint de l'image gère l'init. `DOCKER_TLS_CERTDIR=` désactive TLS (comme dind classique sur réseau interne).

## Config runner Forgejo (act_runner)

Le runner crée les conteneurs job via le Docker du DinD. Il faut passer les capacités GPU **et** autoriser les mounts :

- `container.options` (exemple) :
  ```
  --cpus=6 --gpus all -e NVIDIA_VISIBLE_DEVICES=all -e NVIDIA_DRIVER_CAPABILITIES=graphics,compute,utility --device /dev/dri --device /dev/nvidia0 --device /dev/nvidiactl --device /dev/nvidia-uvm --device /dev/nvidia-uvm-tools --device /dev/nvidia-modeset -v /var/run/docker.sock:/var/run/docker.sock -v /usr/share/vulkan/icd.d/nvidia_icd.json:/usr/share/vulkan/icd.d/nvidia_icd.json:ro -v /usr/share/glvnd/egl_vendor.d/10_nvidia.json:/usr/share/glvnd/egl_vendor.d/10_nvidia.json:ro
  ```
- `container.valid_volumes` doit inclure au minimum : `/var/run`, `/var/run/docker.sock`, les chemins de cache, **et** les deux fichiers ICD/vendor ci-dessus (sinon le runner les ignore silencieusement).

### Exemple (compose + config runner, à adapter)

```yaml
services:
  dind:
    image: pich02/dind-nvidia-glibc:latest
    privileged: true
    environment:
      - DOCKER_TLS_CERTDIR=          # désactive TLS sur le daemon DinD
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
      - DOCKER_HOST=tcp://dind:2375  # le runner pilote le daemon DinD
    volumes:
      - runner-data:/data
      - ./config.yml:/config.yml:ro
    command: forgejo-runner daemon --config /config.yml

volumes:
  dind-data:
  runner-data:
```

Extrait `config.yml` (act_runner) :

```yaml
container:
  network: <reseau_compose_du_service_dind>   # ex: forgejo-runners_default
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
    # + volumes de cache éventuels
```

> Les conteneurs job sont créés par le daemon DinD (pas par le Docker hôte). Le runner doit donc joindre le même réseau Docker que `dind`, et les options GPU/ICD sont appliquées aux conteneurs job via `container.options` + `valid_volumes`.

## Caveats

- `--gpus all` injecte les libs NVIDIA, mais l'injection automatique des ICD Vulkan peut ne pas suffire selon l'environnement : le mount explicite des ICD/vendor dans les options runner est le contournement fiable.
- Les libs driver viennent de l'hôte (mount `/host-libs`) : pas de rebuild d'image quand le driver change.
- Si le runtime NVIDIA du **démon Docker hôte** est désynchronisé (driver mis à jour, libs manquantes), éviter la réservation `deploy.resources.devices driver=nvidia` côté hôte et préférer les devices + mounts explicites.
- Le runner `valid_volumes` filtre silencieusement les volumes non autorisés (`[...] is not a valid volume, will be ignored`).

## Build / publication

CI Forgejo : `.forgejo/workflows/build.yml` build l'image sur chaque push (toutes branches et tags). La publication sur Docker Hub (`pich02/dind-nvidia-glibc`) se fait uniquement lors d'un push de tag `v*` (publie le tag de version `${{ github.ref_name }}` + `latest`). Le déclenchement manuel `workflow_dispatch` est disponible (publication uniquement si lancé sur une ref de tag `v*`). Secret requis : `DOCKERHUB_TOKEN`.
