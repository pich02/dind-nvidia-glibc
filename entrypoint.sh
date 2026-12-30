#!/bin/sh
set -e

# Symlink host NVIDIA driver libs when mounted at /host-libs (driver-version independent)
if [ -d /host-libs ]; then
  find /host-libs -maxdepth 1 \( -name 'libnvidia-*' -o -name 'libcuda*' -o -name 'libEGL_nvidia*' -o -name 'libGLESv*_nvidia*' -o -name 'libGLX_nvidia*' -o -name 'libnvoptix*' -o -name 'libcudadebugger*' \) -exec ln -sf {} /usr/lib/x86_64-linux-gnu/ \; 2>/dev/null || true
  # nvidia-container-cli may need libtirpc/libelf from host
  [ -e /host-libs/libtirpc.so.3 ] && ln -sf /host-libs/libtirpc.so.3 /usr/lib/x86_64-linux-gnu/libtirpc.so.3 || true
  [ -e /host-libs/libtirpc.so.3.0.0 ] && ln -sf /host-libs/libtirpc.so.3.0.0 /usr/lib/x86_64-linux-gnu/libtirpc.so.3.0.0 || true
  [ -e /host-libs/libelf.so.1 ] && ln -sf /host-libs/libelf.so.1 /usr/lib/x86_64-linux-gnu/libelf.so.1 || true
  for f in /host-libs/libelf-*.so; do [ -e "$f" ] && ln -sf "$f" /usr/lib/x86_64-linux-gnu/$(basename "$f") || true; done
  ldconfig 2>/dev/null || true
fi

# Vulkan/EGL ICD files (mount host dirs at /host-vulkan-icd and /host-egl)
mkdir -p /usr/share/vulkan/icd.d /etc/vulkan/icd.d /usr/share/glvnd/egl_vendor.d /etc/docker
if [ -f /host-vulkan-icd/nvidia_icd.json ]; then
  cp -f /host-vulkan-icd/nvidia_icd.json /usr/share/vulkan/icd.d/nvidia_icd.json
  cp -f /host-vulkan-icd/nvidia_icd.json /etc/vulkan/icd.d/nvidia_icd.json
fi
if [ -f /host-egl/10_nvidia.json ]; then
  cp -f /host-egl/10_nvidia.json /usr/share/glvnd/egl_vendor.d/10_nvidia.json
fi

# CDI spec (optional, if generated on host)
if [ -f /host-cdi/nvidia.yaml ]; then
  mkdir -p /etc/cdi
  cp -f /host-cdi/nvidia.yaml /etc/cdi/nvidia.yaml
fi

# Configure NVIDIA runtime for docker (idempotent)
if command -v nvidia-ctk >/dev/null 2>&1; then
  nvidia-ctk runtime configure --runtime=docker --set-as-default=false >/tmp/nvidia-ctk.log 2>&1 || true
fi

# Use dockerd-entrypoint.sh when available (handles TLS/certs), else dockerd
if command -v dockerd-entrypoint.sh >/dev/null 2>&1; then
  exec dockerd-entrypoint.sh "$@"
fi

exec dockerd \
  --host=tcp://0.0.0.0:2375 \
  --host=unix:///var/run/docker.sock
