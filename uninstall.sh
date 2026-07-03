#!/usr/bin/env bash
# uninstall.sh — remove cuda-safe-suspend hook (config is kept).
set -euo pipefail

DESTDIR="${DESTDIR:-}"
HOOK="${DESTDIR}/usr/lib/systemd/system-sleep/99-cuda-services"

if [ "$(id -u)" -ne 0 ] && [ -z "$DESTDIR" ]; then
    echo "ERROR: must run as root: sudo bash uninstall.sh"
    echo "       or use DESTDIR=/tmp/sandbox for a test install."
    exit 1
fi

echo "=== cuda-safe-suspend uninstaller ==="

if [ -f "$HOOK" ]; then
    rm -f "$HOOK"
    echo "Removed: $HOOK"
else
    echo "Hook not found: $HOOK — nothing to remove."
fi

echo ""
echo "Config at ${DESTDIR}/etc/cuda-safe-suspend/services.conf was NOT removed."
echo "To remove it as well: rm -rf ${DESTDIR}/etc/cuda-safe-suspend"
echo ""
echo "Done."
