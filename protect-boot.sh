#!/usr/bin/env bash
# Protect the custom EAIDK-310 SD boot/kernel stack from apt updates.
# Usage: sudo ./protect-boot.sh

set -Eeuo pipefail

if [ "$(id -u)" -ne 0 ]; then
    echo "Please run this script with sudo:" >&2
    echo "  sudo $0" >&2
    exit 1
fi

PREF=/etc/apt/preferences.d/99-eaidk-protect-boot

cat > "$PREF" <<'EOF'
Explanation: Protect custom EAIDK-310 SD boot/kernel setup from apt changes
Package: linux-image-* linux-headers-* linux-base initramfs-tools initramfs-tools-core flash-kernel u-boot-tools u-boot-*
Pin: release *
Pin-Priority: -1
EOF
chmod 644 "$PREF"
echo "Installed $PREF"

HOLD_PKGS=()
for pkg in linux-image-6.8.4-rk3328 linux-base initramfs-tools initramfs-tools-core u-boot-tools; do
    if dpkg-query -W -f='${Status}' "$pkg" 2>/dev/null | grep -q "install ok installed"; then
        HOLD_PKGS+=("$pkg")
    fi
done

if [ "${#HOLD_PKGS[@]}" -gt 0 ]; then
    apt-mark hold "${HOLD_PKGS[@]}"
fi

echo
echo "Boot/kernel packages are now protected from apt upgrades."
echo "Held packages:"
apt-mark showhold || true
