# v1.0.0 — Initial release

## Overview

`cuda-safe-suspend` solves the long-standing issue of NVIDIA GPU corruption after
suspend/resume cycles on Linux systems running CUDA workloads (LLM inference
servers, ML training, etc.).

The problem: pinned CUDA contexts prevent the NVIDIA kernel module from cleanly
suspending the GPU. On resume, PCI config space restoration fails and the GPU
becomes unusable until a cold reboot.

This hook stops CUDA-using services before suspend, unloads the NVIDIA module
stack, then reloads the driver and restarts services post-resume.

## Features

- **Config-driven** — reads service names from `/etc/cuda-safe-suspend/services.conf`; no hardcoded service names or users
- **Journald logging** — all steps logged via `logger -t cuda-safe-suspend`; monitor with `journalctl -t cuda-safe-suspend`
- **Fail-safe** — errors in pre/post phases never block suspend; post-resume always attempts service restart
- **CUDA release polling** — waits up to 10s for `/dev/nvidia*` to be released before unloading modules
- **Module ordering** — unloads child modules first (`nvidia_uvm` → `nvidia_drm` → `nvidia_modeset` → `nvidia`), loads in reverse order
- **User-level systemd** — manages services via `systemctl --user` with `XDG_RUNTIME_DIR` for correct DBus routing
- **No systemd unit changes required** — existing service units work as-is
- **Testable** — `DESTDIR` env var supports sandbox installs without root

## Requirements

- Linux with systemd
- NVIDIA proprietary driver
- User services managed by systemd `--user` with `linger` enabled
- Python or CUDA workloads that pin GPU memory (llama-cpp-python, PyTorch, TensorFlow, etc.)

## Tested on

- Pop!_OS 24.04 LTS with NVIDIA RTX 3070 Ti (8 GB VRAM)
- Hybrid AMD iGPU + NVIDIA dGPU laptops
- llama-cpp-python inference servers with KV-cache on GPU
- faster-whisper (CTranslate2) STT engines

## Known limitations

- Only one CUDA workload can fit in VRAM at a time (8 GB); the hook does not
  manage VRAM scheduling — it stops/starts services, not individual processes
- AMD DCN 3.1 PSR vblank issue on hybrid laptops is separate and requires
  `amdgpu.dcdebugmask=0x10` kernel parameter (documented in README)
- If a CUDA process is truly hung and ignores SIGTERM within the timeout,
  `modprobe -r nvidia` may still fail — increase the timeout in the hook if needed

## Installation

```bash
git clone https://github.com/YOUR_USER/cuda-safe-suspend.git
cd cuda-safe-suspend
sudo bash install.sh
# Edit /etc/cuda-safe-suspend/services.conf
```

See [README.md](README.md) for full documentation.
