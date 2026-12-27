#!/usr/bin/env bash
# Download and flash the latest EAIDK-310 Debian 12 image to an SD card.
# Usage: sudo ./install.sh /dev/sdX [path/to/image.img.xz]

set -Eeuo pipefail

REPO="theboleslaw/eaidk-310-deb"
ASSET="eaidk-310-debian-bookworm.img.xz"
RELEASE_URL="https://github.com/${REPO}/releases/latest/download"
IMAGE_BYTES=2684354560

usage() {
    cat <<EOF
Usage: sudo $0 /dev/sdX [path/to/image.img.xz]

  /dev/sdX  SD card device to erase and flash (not a partition like /dev/sdb1)

If no image path is given, the script downloads:
  ${RELEASE_URL}/${ASSET}
and verifies it against SHA256SUMS from the same release.
EOF
}

if [ "${1:-}" = "-h" ] || [ "${1:-}" = "--help" ] || [ $# -lt 1 ]; then
    usage
    exit 0
fi

if [ "$(id -u)" -ne 0 ]; then
    echo "Please run this script with sudo:" >&2
    echo "  sudo $0 $*" >&2
    exit 1
fi

DEV="$1"
LOCAL_IMAGE="${2:-}"

for cmd in curl xz sha256sum dd blockdev lsblk; do
    command -v "$cmd" >/dev/null 2>&1 || {
        echo "Missing required command: $cmd" >&2
        exit 1
    }
done

if [ ! -b "$DEV" ]; then
    echo "Not a block device: $DEV" >&2
    exit 1
fi

DEV_NAME="$(basename "$(readlink -f "$DEV")")"
if [ -e "/sys/class/block/${DEV_NAME}/partition" ]; then
    echo "$DEV is a partition. Pass the whole disk device instead (for example /dev/sdb, not /dev/sdb1)." >&2
    exit 1
fi

if lsblk -nr -o NAME,MOUNTPOINT "$DEV" | awk 'NF > 1 && $2 != "" { found = 1 } END { exit !found }'; then
    echo "$DEV (or one of its partitions) is mounted. Unmount it first." >&2
    exit 1
fi

DEV_BYTES="$(blockdev --getsize64 "$DEV")"
if [ "$DEV_BYTES" -lt "$IMAGE_BYTES" ]; then
    echo "$DEV is too small. The image needs at least 2.5 GB; use an SD card of 4 GB or more (8 GB recommended)." >&2
    exit 1
fi

echo "Target device:"
lsblk -o NAME,SIZE,MODEL,TRAN,MOUNTPOINT "$DEV"
echo
echo "This will ERASE EVERYTHING on $DEV."
read -r -p "Type YES to continue: " ANSWER
if [ "$ANSWER" != "YES" ]; then
    echo "Cancelled."
    exit 1
fi

TMPDIR="$(mktemp -d)"
trap 'rm -rf "$TMPDIR"' EXIT

cd "$TMPDIR"

echo "Fetching checksums..."
curl -fL --retry 3 -o SHA256SUMS "${RELEASE_URL}/SHA256SUMS"

if [ -n "$LOCAL_IMAGE" ]; then
    if [ ! -f "$LOCAL_IMAGE" ]; then
        echo "Image file not found: $LOCAL_IMAGE" >&2
        exit 1
    fi
    IMG="$LOCAL_IMAGE"
    BASE_NAME="$(basename "$IMG")"
    echo "Verifying $IMG..."
    grep -E "[[:space:]]${BASE_NAME}$" SHA256SUMS > expected.sha256
    if [ ! -s expected.sha256 ]; then
        echo "No checksum for ${BASE_NAME} in release SHA256SUMS." >&2
        exit 1
    fi
    (cd "$(dirname "$IMG")" && sha256sum -c "$TMPDIR/expected.sha256")
else
    echo "Downloading ${ASSET}..."
    curl -fL --retry 3 -C - -o "$ASSET" "${RELEASE_URL}/${ASSET}"
    echo "Verifying checksum..."
    grep -E "[[:space:]]${ASSET}$" SHA256SUMS | sha256sum -c -
    IMG="$TMPDIR/$ASSET"
fi

echo "Writing image to $DEV..."
xz -dc "$IMG" | dd of="$DEV" bs=4M conv=fsync status=progress
sync
command -v udevadm >/dev/null 2>&1 && udevadm settle || true

echo
echo "Done. You can remove the SD card and put it in your EAIDK-310."
