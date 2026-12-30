#!/usr/bin/env bash
# Install or roll back a configurable EAIDK-310 RK3328 CPU overclock DTB.
# Usage: sudo ./install.sh [--freq MHZ] [--voltage V] [--reboot]
#        sudo ./install.sh --list
#        sudo ./install.sh --rollback [--reboot]

set -Eeuo pipefail

DTB=/boot/dtb/rockchip/rk3328-eaidk-310.dtb
CONF=/boot/extlinux/extlinux.conf
BACKUP="${DTB}.bak-stock"
ALLOWED_FREQS="1392 1400 1416 1488 1512"

MODE=install
FREQ=1416
VOLTAGE=1.30
REBOOT=0

usage() {
    cat <<EOF
Usage: sudo $0 [--freq MHZ] [--voltage V] [--reboot]
       sudo $0 --list
       sudo $0 --rollback [--reboot]

Defaults: --freq 1416 --voltage 1.30

  --freq MHZ      CPU speed: $ALLOWED_FREQS
  --voltage V     1.3000 to 1.4000 V in 0.0125 V steps
  --list          Show supported speeds and voltage range
  --rollback      Restore the stock DTB backup
  --reboot        Reboot after install or rollback
EOF
}

list_options() {
    cat <<'EOF'
Supported CPU speeds:
  1392 MHz  Standard RK3328 clock step (not tested)
  1400 MHz  Tested stable at 1.30 V
  1416 MHz  Recommended default; tested stable at 1.30 V
  1488 MHz  Higher overclock (not tested; use with care)
  1512 MHz  Not stable on our test board; experimental (use with care)
  1440 MHz  Not supported by the RK3328 CPU clock driver

Voltage: 1.3000 V to 1.4000 V in 0.0125 V steps.
Default: --freq 1416 --voltage 1.30
EOF
}

while [ $# -gt 0 ]; do
    case "$1" in
        --freq)
            [ $# -ge 2 ] || { echo "Missing value for --freq" >&2; exit 1; }
            FREQ="$2"; shift 2 ;;
        --voltage)
            [ $# -ge 2 ] || { echo "Missing value for --voltage" >&2; exit 1; }
            VOLTAGE="$2"; shift 2 ;;
        --rollback) MODE=rollback; shift ;;
        --reboot) REBOOT=1; shift ;;
        --list) list_options; exit 0 ;;
        -h|--help) usage; exit 0 ;;
        *) echo "Unknown option: $1" >&2; usage >&2; exit 1 ;;
    esac
done

if [ "$(id -u)" -ne 0 ]; then
    echo "Run with sudo: sudo $0 $*" >&2
    exit 1
fi

for cmd in dtc fdtget python3 sha256sum install sync; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
        echo "Missing command: $cmd" >&2
        echo "Install with: sudo apt install device-tree-compiler python3" >&2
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

if [ ! -f "$CONF" ] || ! grep -q 'fdt /dtb/rockchip/rk3328-eaidk-310.dtb' "$CONF"; then
    echo "Boot config does not use /dtb/rockchip/rk3328-eaidk-310.dtb" >&2
    exit 1
fi

has_oc_opp() {
    dtc -I dtb -O dts "$1" 2>/dev/null |
        grep -oE 'opp-[0-9]+' |
        awk -F- '{ if ($2 + 0 > 1296000000) found = 1 } END { exit(found ? 0 : 1) }'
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
    if has_oc_opp "$BACKUP"; then
        echo "Backup contains an overclock OPP; refusing: $BACKUP" >&2
        exit 1
    fi
    install -m 755 "$BACKUP" "${DTB}.new"
    mv -f "${DTB}.new" "$DTB"
    echo "Restored stock DTB: $DTB"
    finish
    exit 0
fi

case " $ALLOWED_FREQS " in
    *" $FREQ "*) ;;
    *) echo "Unsupported CPU speed: $FREQ MHz" >&2; echo "Run with --list to see supported speeds." >&2; exit 1 ;;
esac

UV="$(python3 - "$VOLTAGE" <<'PY'
import sys
try:
    v = float(sys.argv[1])
except ValueError:
    raise SystemExit(1)
uv = int(round(v * 1000000))
if uv < 1300000 or uv > 1400000 or uv % 12500 != 0:
    raise SystemExit(1)
print(uv)
PY
)" || { echo "Invalid voltage: $VOLTAGE V (use 1.3000-1.4000 in 0.0125 V steps)" >&2; exit 1; }

HZ=$((FREQ * 1000000))
HEXHZ="$(printf '%x' "$HZ")"
HEXUV="$(printf '%x' "$UV")"

if [ ! -f "$BACKUP" ]; then
    if has_oc_opp "$DTB"; then
        echo "Current DTB already has an overclock OPP and no stock backup was found." >&2
        echo "Restore a stock DTB first; refusing to overwrite $DTB." >&2
        exit 1
    fi
    cp -a "$DTB" "$BACKUP"
    echo "Saved stock DTB: $BACKUP"
elif has_oc_opp "$BACKUP"; then
    echo "Stock backup contains an overclock OPP; refusing: $BACKUP" >&2
    exit 1
fi

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

dtc -I dtb -O dts "$BACKUP" > "$TMP/base.dts" 2>/dev/null
python3 - "$TMP/base.dts" "$TMP/oc.dts" "$HZ" "$HEXHZ" "$HEXUV" <<'PY'
import re
import sys

base_path, out_path, hz, hexhz, hexuv = sys.argv[1:]
dts = open(base_path).read()

match = re.search(r'^([ \t]*)opp-1296000000 \{\s*$', dts, re.M)
if not match:
    raise SystemExit("opp-1296000000 not found in stock DTB")
indent = match.group(1)
end_match = re.search(r'^' + re.escape(indent) + r'\};\s*$',
                      dts[match.end():], re.M)
if not end_match:
    raise SystemExit("end of opp-1296000000 not found in stock DTB")
end = match.end() + end_match.end()
if dts[end:end + 1] == '\n':
    end += 1

block = (
    f"{indent}opp-{hz} {{\n"
    f"{indent}\topp-hz = <0x00 0x{hexhz}>;\n"
    f"{indent}\topp-microvolt = <0x{hexuv}>;\n"
    f"{indent}\tclock-latency-ns = <0x9c40>;\n"
    f"{indent}}};\n"
)
open(out_path, "w").write(dts[:end] + block + dts[end:])
PY

dtc -I dts -O dtb -o "$TMP/oc.dtb" "$TMP/oc.dts" 2>/dev/null
NODE="/opp-table-0/opp-${HZ}"
if [ "$(fdtget -t x "$TMP/oc.dtb" "$NODE" opp-hz 2>/dev/null || true)" != "0 ${HEXHZ}" ]; then
    echo "DTB validation failed (${FREQ} MHz OPP)." >&2
    exit 1
fi
if [ "$(fdtget -t x "$TMP/oc.dtb" "$NODE" opp-microvolt 2>/dev/null || true)" != "${HEXUV}" ]; then
    echo "DTB validation failed (voltage OPP)." >&2
    exit 1
fi
COMPAT="$(fdtget -t s "$TMP/oc.dtb" / compatible 2>/dev/null || true)"
case "$COMPAT" in
    *rockchip,rk3328*) ;;
    *) echo "DTB validation failed (not RK3328)." >&2; exit 1 ;;
esac
if ! has_oc_opp "$TMP/oc.dtb"; then
    echo "DTB validation failed (OC OPP missing)." >&2
    exit 1
fi

install -m 755 "$TMP/oc.dtb" "${DTB}.new"
mv -f "${DTB}.new" "$DTB"
echo "Installed ${FREQ} MHz at ${VOLTAGE} V: $DTB"
case "$FREQ" in
    1488|1512) echo "WARNING: ${FREQ} MHz is not validated stable on this board." >&2 ;;
esac
finish
