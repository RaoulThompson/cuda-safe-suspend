# cuda-safe-suspend

**systemd-sleep hook that safely suspends NVIDIA GPUs with active CUDA workloads — stops services, unloads the driver, reloads on resume.**

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![shellcheck](https://img.shields.io/badge/shellcheck-passing-brightgreen)](https://github.com/koalaman/shellcheck)
[![Platform: Linux](https://img.shields.io/badge/platform-Linux-orange)](https://kernel.org)

## Problem

### Symptoms

After resuming from suspend (S3 sleep) on a Linux system with an NVIDIA dGPU:

- Black screen or frozen display
- dGPU disappears from `nvidia-smi` output
- CUDA errors: `"CUDA error: unknown error"`, `"all CUDA-capable devices are busy or unavailable"`
- Kernel log: `NVRM: GPU has fallen off the bus`, `NVRM: RmInitAdapter failed!`
- `lspci` still sees the device but it's non-functional until cold reboot

### Root Cause

When the kernel suspends, it calls each driver's suspend hook. NVIDIA's driver attempts to save/restore PCI configuration space and Video BIOS state. This works correctly when no GPU contexts are active.

**CUDA contexts pin GPU memory and hold references to the device.** If a userspace process (e.g., `llama-cpp-python` inference server) has an active CUDA context:

1. The NVIDIA kernel module cannot fully suspend the device because contexts are pinned
2. On resume, PCI config space restoration fails — the driver sees corrupted state
3. The GPU becomes unusable until the module is fully removed and reloaded

This is not an NVIDIA bug — it's a design constraint of any GPU driver: active hardware contexts cannot survive a PCI reset (which is what suspend/resume effectively is).

## Solution

`cuda-safe-suspend` is a systemd-sleep hook (`/usr/lib/systemd/system-sleep/99-cuda-services`) that runs before and after every suspend/resume cycle.

### How it works

```
 ┌─ PRE-SUSPEND ─────────────────────────────────────┐
 │                                                    │
 │  1. Stop listed user services (systemctl --user)    │
 │     ↓                                              │
 │  2. Wait for /dev/nvidia* release (timeout 10s)    │
 │     ↓                                              │
 │  3. modprobe -r nvidia_uvm nvidia_drm              │
 │               nvidia_modeset nvidia                │
 │                                                    │
 └────────────────────────────────────────────────────┘
                        ↓ suspend
                        ↓ resume
 ┌─ POST-RESUME ─────────────────────────────────────┐
 │                                                    │
 │  4. modprobe nvidia nvidia_modeset                 │
 │             nvidia_drm nvidia_uvm                  │
 │     ↓                                              │
 │  5. Verify /dev/nvidia0 exists                     │
 │     ↓                                              │
 │  6. Start listed user services                     │
 │                                                    │
 └────────────────────────────────────────────────────┘

 All steps logged to journald: journalctl -t cuda-safe-suspend
 Errors are non-fatal — always attempt service restart in post phase.
```

### Key design decisions

- **Not hardcoded to any specific services.** Reads service names from `/etc/cuda-safe-suspend/services.conf`.
- **User-level systemd.** Services run as a user (with `linger` enabled). The hook uses `sudo -u $TARGET_USER` + `XDG_RUNTIME_DIR` to manage them.
- **Fail-safe.** The hook uses a wrapper that catches all errors — it never blocks suspend, and always attempts to restart services in the post-resume phase.
- **Module unload order matters.** Child modules (`nvidia_uvm` → `nvidia_drm` → `nvidia_modeset` → `nvidia`) must be removed before the parent.

## Install

```bash
git clone https://github.com/YOUR_USER/cuda-safe-suspend.git
cd cuda-safe-suspend
sudo bash install.sh
```

### Configure

Edit `/etc/cuda-safe-suspend/services.conf`:

```ini
# User whose systemd user services are managed
TARGET_USER=myuser

# CUDA-using services to stop before suspend / start after resume
# (one per line — the actual systemd --user service names)
my-llm-server
my-voice-service
my-stable-diffusion-worker
```

Your services must be **user-level systemd services** with `linger` enabled:

```bash
# Enable linger (so user services survive logout)
sudo loginctl enable-linger myuser

# Your service unit files live here:
# ~/.config/systemd/user/my-llm-server.service

# Enable so they start on boot:
systemctl --user enable my-llm-server
```

### Verify

```bash
# Dry-run the hook:
sudo /usr/lib/systemd/system-sleep/99-cuda-services pre suspend
sudo /usr/lib/systemd/system-sleep/99-cuda-services post suspend

# Check logs after real suspend/resume:
journalctl -t cuda-safe-suspend -b
```

## Uninstall

```bash
sudo bash uninstall.sh

# Optionally remove config:
sudo rm -rf /etc/cuda-safe-suspend
```

## Troubleshooting

### Check the hook is running

```bash
journalctl -t cuda-safe-suspend -b -o short-iso
```

Expected output per suspend cycle:
```
cuda-safe-suspend: === PRE-SUSPEND ===
cuda-safe-suspend: Stopping services: my-llm-server
cuda-safe-suspend: /dev/nvidia* released after 2s
cuda-safe-suspend: Unloading NVIDIA modules...
cuda-safe-suspend:   unloaded: nvidia_uvm
...
cuda-safe-suspend: PRE-SUSPEND complete
--- (suspend) ---
cuda-safe-suspend: === POST-RESUME ===
cuda-safe-suspend: Loading NVIDIA modules...
cuda-safe-suspend:   loaded: nvidia
...
cuda-safe-suspend: OK: /dev/nvidia0 present
cuda-safe-suspend: Starting services: my-llm-server
cuda-safe-suspend: POST-RESUME complete
```

### "Service didn't stop in time" / module still in use

The hook waits 10 seconds for `/dev/nvidia*` to be released. If a CUDA process hangs during shutdown:

1. Increase the timeout: edit the `timeout=10` line in the hook.
2. Check what's still holding the device: `sudo lsof /dev/nvidia*`
3. Ensure your service's `ExecStop` and `TimeoutStopSec` are correctly configured.

### "Device nodes missing after resume" / nvidia-smi shows no devices

The module reload may have failed. Check:

```bash
# Were modules loaded successfully?
lsmod | grep nvidia

# Try manual reload:
sudo modprobe nvidia nvidia_modeset nvidia_drm nvidia_uvm
```

### Hook installed but not executing

systemd-sleep hooks must be:
- In `/usr/lib/systemd/system-sleep/` (not `/etc/systemd/system-sleep/`)
- Executable (`chmod +x`)
- Named without a `.sh` or `.py` extension (the filename *is* the hook name)

systemd runs all executables in that directory in lexicographic order. The `99-` prefix ensures this runs last (after NVIDIA's own hooks).

## Related: AMD DCN 3.1 PSR workaround

On **hybrid AMD + NVIDIA laptops** (common with Ryzen APU + RTX dGPU), there is a separate, unrelated suspend/resume bug in the AMDGPU driver's **DCN 3.1 Panel Self-Refresh (PSR)** implementation.

**Symptom:** display flicker or frozen framebuffer on the *integrated* display after resume (while the dGPU is managed by this hook).

**Fix:** add `amdgpu.dcdebugmask=0x10` to your kernel command line:

```bash
# Pop!_OS / systemd-boot:
sudo kernelstub -a amdgpu.dcdebugmask=0x10

# GRUB: add to GRUB_CMDLINE_LINUX in /etc/default/grub, then:
sudo update-grub
```

This disables PSR for DCN 3.1 only — negligible power impact. **This is independent of the NVIDIA/CUDA suspend issue**; include it only if you see AMD iGPU display problems after resume.

## License

MIT — see [LICENSE](LICENSE).
