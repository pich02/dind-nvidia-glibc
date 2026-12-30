# AGENTS.md — dind-nvidia-glibc

## But du dépôt

Fournir une image **DinD glibc + NVIDIA Container Toolkit** pour les runners Forgejo qui exécutent des jobs CI nécessitant GPU/Vulkan (ex: O3DE).

## Fichiers clés

- `Dockerfile` : Ubuntu 26.04, `docker.io`, `nvidia-container-toolkit`, helpers dind upstream.
- `entrypoint.sh` : logique d'init critique (symlinks libs hôte, ICD/EGL, config runtime nvidia, démarrage dockerd).
- `.forgejo/workflows/build.yml` : build + push Docker Hub (`pich02/dind-nvidia-glibc:latest`).

## Règles de modification

- **Ne pas embarquer les libs driver NVIDIA** dans l'image. Elles doivent venir du mount hôte `/host-libs` (indépendance version driver).
- Garder l'entrypoint **idempotent** et tolérant aux mounts absents (`|| true` / tests `-f` / `-d`).
- Ne pas hardcoder une version driver (`620.xx`).
- Si vous changez les chemins de mount attendus, mettre à jour `README.md` et la stack/runner qui consomme l'image.
- Préférer `dockerd-entrypoint.sh` (gestion TLS/env dind upstream) quand disponible.

## Validation

- Build CI vert sur Forgejo.
- Smoke test réel : job Forgejo qui lance un conteneur avec `--gpus all` + `NVIDIA_DRIVER_CAPABILITIES=graphics,compute,utility` et vérifie `vulkaninfo --summary` détecte le GPU NVIDIA (pas seulement `llvmpipe`).

## Contexte d'intégration (stack forgejo-runners / azza)

- Le DinD tourne sur azza (env Dockhand 5), stack `forgejo-runners`.
- Le runner `forgejo-runner-azza` crée les job containers via le daemon DinD.
- Les options runner et `valid_volumes` doivent autoriser explicitement les mounts ICD/vendor ; `valid_volumes` ignore silencieusement les chemins non listés.
- Pour le debug : vérifier `docker info` (runtime nvidia présent), `nvidia-container-cli info`, présence des ICD dans le job container, et les logs du runner (`invalid volume`).
