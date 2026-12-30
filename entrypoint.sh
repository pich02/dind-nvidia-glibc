#!/bin/sh
set -e

if [ -f /host-cdi/nvidia.yaml ]; then
  cp /host-cdi/nvidia.yaml /etc/cdi/nvidia.yaml
fi

exec dockerd \
  --host=tcp://0.0.0.0:2375 \
  --host=unix:///var/run/docker.sock \
  --add-runtime nvidia=/usr/bin/nvidia-container-runtime
