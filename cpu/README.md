# EAIDK-310 CPU overclock

Adds one faster CPU step to the boot DTB:

|           | Speed    | Voltage  |
|-----------|----------|----------|
| Stock     | 1296 MHz | 1.30 V   |
| Overclock | 1512 MHz | 1.3375 V |

- Governor stays at the default `schedutil`.
- Tested stable under a 90 second all-core load.
- At 85 °C the board throttles back to 1296 MHz to stay safe.
- 1.325 V was unstable, so 1.3375 V is the low safe point.
- Only changes the SD card DTB. eMMC is untouched.

## Apply

Copy this `cpu` folder to the EAIDK-310, then run:

```bash
cd cpu
sudo ./install.sh
sudo reboot
```

Or reboot right away:

```bash
sudo ./install.sh --reboot
```

The script verifies the DTB, saves your stock DTB to
`/boot/dtb/rockchip/rk3328-eaidk-310.dtb.bak-stock`, then swaps the file.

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

- `install.sh` — safe install and rollback script
- `rk3328-eaidk-310-1512mhz.dtb` — patched DTB
