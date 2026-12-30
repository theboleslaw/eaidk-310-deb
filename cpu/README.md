# EAIDK-310 CPU overclock

Choose the CPU speed and voltage when you install. This changes only the
SD-card DTB; eMMC is untouched. The governor stays at the default `schedutil`.

## Speeds

| Speed | Status |
|---:|---|
| 1392 MHz | Standard RK3328 step; not tested |
| 1400 MHz | Tested stable at 1.30 V |
| **1416 MHz** | **Recommended default; tested stable at 1.30 V** |
| 1488 MHz | Higher overclock; not tested |
| 1512 MHz | Not stable on our test board; experimental |

1416 MHz @ 1.30 V passed a 90-second all-core stress test and a 512 MB
memtest (18/18 tests, 0 failures). 1440 MHz is not supported by the RK3328
CPU clock driver.

## Voltage

- Allowed: **1.3000 V to 1.4000 V** in **0.0125 V** steps.
- Default: **1.30 V** (stock voltage; tested safe with 1416 MHz).
- Higher voltage means more heat and power. The hardware maximum is 1.45 V.

## Install

Copy this `cpu` folder to the EAIDK-310, then run:

```bash
cd cpu
sudo ./install.sh
sudo reboot
```

The default is **1416 MHz @ 1.30 V**. Choose other values with:

```bash
sudo ./install.sh --freq 1416 --voltage 1.30 --reboot
sudo ./install.sh --list
```

The script saves your stock DTB to
`/boot/dtb/rockchip/rk3328-eaidk-310.dtb.bak-stock`, builds the selected OPP,
validates it, then swaps the file. It needs `dtc`, `fdtget` and `python3`
(`sudo apt install device-tree-compiler python3`).

`1392`–`1512 MHz` are the supported overclock rates. `1512 MHz` passed short
tests but failed memtest on our board, so use it only if you accept the risk.

## Roll back

```bash
cd cpu
sudo ./install.sh --rollback
sudo reboot
```

## Change governor

The overclock does not change the governor. `schedutil` is recommended for
Klipper. Other choices: `ondemand`, `conservative`, `performance`, `powersave`,
`userspace`.

Test it now:

```bash
echo ondemand | sudo tee /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor
```

Make it survive reboot: edit `/boot/extlinux/extlinux.conf` and add or change
this on the main `append` line:

```text
cpufreq.default_governor=ondemand
```

Then reboot and check:

```bash
cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor
```

## Files

- `install.sh` — safe install and rollback script with speed/voltage options
