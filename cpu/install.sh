#!/usr/bin/env bash
# Install or roll back the EAIDK-310 1512 MHz CPU DTB.
# Usage: sudo ./install.sh [--reboot]
#        sudo ./install.sh --rollback [--reboot]

set -Eeuo pipefail

DTB=/boot/dtb/rockchip/rk3328-eaidk-310.dtb
DIR="$(cd "$(dirname "$0")" && pwd)"
NEW="$DIR/rk3328-eaidk-310-1512mhz.dtb"
BACKUP="${DTB}.bak-stock"
SHA256="f90c020b364eb6b4069569b14ee4c544e141072d3efb1a112679da09ec19a041"

MODE=install
REBOOT=0

usage() {
    cat <<EOF
Usage: sudo $0 [--rollback] [--reboot]

  (no flags)   Install the 1512 MHz DTB and keep a stock backup
  --rollback   Restore the stock DTB backup
  --reboot     Reboot after install or rollback
EOF
}

for arg in "$@"; do
    case "$arg" in
        --rollback) MODE=rollback ;;
        --reboot) REBOOT=1 ;;
        -h|--help) usage; exit 0 ;;
        *) echo "Unknown option: $arg" >&2; usage >&2; exit 1 ;;
    esac
done

if [ "$(id -u)" -ne 0 ]; then
    echo "Run with sudo: sudo $0 $*" >&2
    exit 1
fi

for cmd in sha256sum fdtget install sync; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
        echo "Missing command: $cmd" >&2
        echo "For fdtget: sudo apt install device-tree-compiler" >&2
        exit 1
    fi
done

COMPAT="$(tr '\0' ' ' < /proc/device-tree/compatible 2>/dev/null || true)"
case "$COMPAT" in
    *rockchip,rk3328*) ;;
    *) echo "This script is only for RK3328 EAIDK-310 boards." >&2; exit 1 ;;
esac

if [ ! -f "$DTB" ]; then
    echo "DTB not found: $DTB" >&2
    exit 1
fi

if [ ! -f /boot/extlinux/extlinux.conf ] ||
   ! grep -q 'fdt /dtb/rockchip/rk3328-eaidk-310.dtb' /boot/extlinux/extlinux.conf; then
    echo "Boot config does not use /dtb/rockchip/rk3328-eaidk-310.dtb" >&2
    exit 1
fi

has_1512() {
    fdtget -t x "$1" /opp-table-0/opp-1512000000 opp-hz >/dev/null 2>&1
}

finish() {
    sync
    if [ "$REBOOT" -eq 1 ]; then
        echo "Rebooting..."
        systemctl reboot
    else
        echo "Reboot to apply: sudo reboot"
    fi
}

if [ "$MODE" = rollback ]; then
    if [ ! -f "$BACKUP" ]; then
        echo "Stock backup not found: $BACKUP" >&2
        exit 1
    fi
    if ! fdtget -t s "$BACKUP" / compatible >/dev/null 2>&1; then
        echo "Backup is not a valid DTB: $BACKUP" >&2
        exit 1
    fi
    if has_1512 "$BACKUP"; then
        echo "Backup contains a 1512 MHz OPP; refusing: $BACKUP" >&2
        exit 1
    fi
    install -m 755 "$BACKUP" "${DTB}.new"
    mv -f "${DTB}.new" "$DTB"
    echo "Restored stock DTB: $DTB"
    finish
    exit 0
fi

if [ ! -f "$NEW" ]; then
    echo "DTB file not found: $NEW" >&2
    exit 1
fi

if ! echo "${SHA256}  ${NEW}" | sha256sum -c - >/dev/null 2>&1; then
    echo "Checksum failed: $NEW" >&2
    exit 1
fi

if [ "$(fdtget -t x "$NEW" /opp-table-0/opp-1512000000 opp-hz 2>/dev/null || true)" != "0 5a1f4a00" ] ||
   [ "$(fdtget -t x "$NEW" /opp-table-0/opp-1512000000 opp-microvolt 2>/dev/null || true)" != "14689c" ]; then
    echo "DTB validation failed (1512 MHz at 1.3375 V)." >&2
    exit 1
fi

COMPAT="$(fdtget -t s "$NEW" / compatible 2>/dev/null || true)"
case "$COMPAT" in
    *rockchip,rk3328*) ;;
    *) echo "DTB validation failed (not RK3328)." >&2; exit 1 ;;
esac

if [ "$(sha256sum "$DTB" | awk '{print $1}')" = "$SHA256" ]; then
    echo "1512 MHz DTB is already installed."
    if [ "$REBOOT" -eq 1 ]; then
        finish
    fi
    exit 0
fi

if has_1512 "$DTB"; then
    echo "A different 1512 MHz DTB is installed." >&2
    echo "Run --rollback first, then run this script again." >&2
    exit 1
fi

if [ -f "$BACKUP" ]; then
    if has_1512 "$BACKUP"; then
        echo "Backup contains a 1512 MHz OPP; refusing: $BACKUP" >&2
        exit 1
    fi
else
    cp -a "$DTB" "$BACKUP"
    echo "Saved stock DTB: $BACKUP"
fi

install -m 755 "$NEW" "${DTB}.new"
mv -f "${DTB}.new" "$DTB"
echo "Installed 1512 MHz DTB: $DTB"
finish
