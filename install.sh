#!/usr/bin/env bash
# install.sh — install cuda-safe-suspend hook and default config.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# DESTDIR: set to override install prefix (e.g. /tmp/sandbox for testing)
DESTDIR="${DESTDIR:-}"

HOOK_SRC="$SCRIPT_DIR/hooks/99-cuda-services"
HOOK_DST="${DESTDIR}/usr/lib/systemd/system-sleep/99-cuda-services"

CONFIG_DIR="${DESTDIR}/etc/cuda-safe-suspend"
CONFIG_DST="$CONFIG_DIR/services.conf"
EXAMPLE_SRC="$SCRIPT_DIR/examples/services.conf"

if [ "$(id -u)" -ne 0 ] && [ -z "$DESTDIR" ]; then
    echo "ERROR: must run as root: sudo bash install.sh"
    echo "       or use DESTDIR=/tmp/sandbox for a test install."
    exit 1
fi

echo "=== cuda-safe-suspend installer ==="
echo ""

# 1. Install hook
echo "[1/3] Installing systemd-sleep hook → $HOOK_DST"
mkdir -p "$(dirname "$HOOK_DST")"
cp "$HOOK_SRC" "$HOOK_DST"
chmod +x "$HOOK_DST"
echo "       Done."

# 2. Create config directory
echo "[2/3] Creating config directory → $CONFIG_DIR"
mkdir -p "$CONFIG_DIR"

# 3. Install example config if none exists
if [ -f "$CONFIG_DST" ]; then
    echo "[3/3] Config exists: $CONFIG_DST — not overwriting."
else
    echo "[3/3] Installing default config → $CONFIG_DST"
    cp "$EXAMPLE_SRC" "$CONFIG_DST"
fi

echo ""
echo "=== Installation complete ==="
echo ""
echo "Next steps:"
echo "  1. Edit $CONFIG_DST — set TARGET_USER and list your CUDA-using services:"
echo "       sudo nano $CONFIG_DST"
echo ""
echo "  2. Verify the hook runs correctly:"
echo "       sudo /usr/lib/systemd/system-sleep/99-cuda-services pre suspend"
echo "       sudo /usr/lib/systemd/system-sleep/99-cuda-services post suspend"
echo ""
echo "  3. Check logs after next suspend/resume:"
echo "       journalctl -t cuda-safe-suspend"
echo ""
echo "Uninstall: sudo bash uninstall.sh"
