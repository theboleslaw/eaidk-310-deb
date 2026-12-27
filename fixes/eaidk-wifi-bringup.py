#!/usr/bin/python3
"""Enable the RK805 LPO clock and re-probe the CYW43455 SDIO Wi-Fi host.

Debian's 6.8.4 kernel has CONFIG_COMMON_CLK_RK808 unset, so the RK805
CLKOUT2 32.768 kHz LPO output is never enabled during kernel boot.  The
kernel's first mmc1 probe therefore runs with the Wi-Fi module unclocked
and CMD5 fails.  Once userspace is up we turn CLKOUT2 on via I2C, make
sure brcmfmac is loaded, and rebind ff510000.mmc so the SDIO card is
enumerated and probed with LPO running.
"""
import ctypes
import os
import subprocess
import sys
import time

I2C_RDWR = 0x0707
RK805_ADDR = 0x18
REG_CLK32OUT = 0x20
CLK32KOUT2_EN = 0x01


class I2cMsg(ctypes.Structure):
    _fields_ = [
        ("addr", ctypes.c_uint16),
        ("flags", ctypes.c_uint16),
        ("len", ctypes.c_uint16),
        ("buf", ctypes.POINTER(ctypes.c_uint8)),
    ]


class I2cRdwr(ctypes.Structure):
    _fields_ = [
        ("msgs", ctypes.POINTER(I2cMsg)),
        ("nmsgs", ctypes.c_uint32),
    ]


_libc = ctypes.CDLL(None, use_errno=True)


def _ioctl(fd, data):
    rc = _libc.ioctl(fd, I2C_RDWR, ctypes.c_void_p(ctypes.addressof(data)))
    if rc < 0:
        err = ctypes.get_errno()
        raise OSError(err, os.strerror(err))


def read_reg(fd, reg):
    w = (ctypes.c_uint8 * 1)(reg)
    r = (ctypes.c_uint8 * 1)()
    msgs = (I2cMsg * 2)()
    msgs[0].addr = RK805_ADDR
    msgs[0].flags = 0
    msgs[0].len = 1
    msgs[0].buf = ctypes.cast(w, ctypes.POINTER(ctypes.c_uint8))
    msgs[1].addr = RK805_ADDR
    msgs[1].flags = 1  # I2C_M_RD
    msgs[1].len = 1
    msgs[1].buf = ctypes.cast(r, ctypes.POINTER(ctypes.c_uint8))
    data = I2cRdwr(msgs, 2)
    _ioctl(fd, data)
    return r[0]


def write_reg(fd, reg, val):
    b = (ctypes.c_uint8 * 2)(reg, val)
    msgs = (I2cMsg * 1)()
    msgs[0].addr = RK805_ADDR
    msgs[0].flags = 0
    msgs[0].len = 2
    msgs[0].buf = ctypes.cast(b, ctypes.POINTER(ctypes.c_uint8))
    data = I2cRdwr(msgs, 1)
    _ioctl(fd, data)


def enable_clkout2():
    dev = "/dev/i2c-1"
    for _ in range(100):
        if os.path.exists(dev):
            break
        time.sleep(0.05)
    else:
        raise RuntimeError("%s not found" % dev)

    fd = os.open(dev, os.O_RDWR)
    try:
        old = read_reg(fd, REG_CLK32OUT)
        if not (old & CLK32KOUT2_EN):
            write_reg(fd, REG_CLK32OUT, old | CLK32KOUT2_EN)
            time.sleep(0.01)
            now = read_reg(fd, REG_CLK32OUT)
        else:
            now = old
        if not (now & CLK32KOUT2_EN):
            raise RuntimeError("reg20 readback 0x%02x (was 0x%02x)" % (now, old))
        print("rk805-clkout2: reg20 0x%02x -> 0x%02x (LPO on)" % (old, now))
    finally:
        os.close(fd)


def find_mmc_device():
    for name in ("ff510000.mmc", "ff510000.dwmmc"):
        if os.path.exists("/sys/bus/platform/devices/" + name):
            return name
    return None


def rebind_mmc(dev):
    drv = "/sys/bus/platform/drivers/dwmmc_rockchip"
    if not os.path.isdir(drv):
        print("dwmmc_rockchip driver not found at %s" % drv)
        return False
    unbind = os.path.join(drv, "unbind")
    bind = os.path.join(drv, "bind")
    try:
        with open(unbind, "w") as f:
            f.write(dev)
        print("unbound %s" % dev)
    except OSError as e:
        print("unbind %s failed: %s" % (dev, e))
    time.sleep(0.5)
    try:
        with open(bind, "w") as f:
            f.write(dev)
        print("rebound %s" % dev)
    except OSError as e:
        print("bind %s failed: %s" % (dev, e))
        return False
    return True


def wait_for_wlan(timeout=25.0):
    deadline = time.time() + timeout
    while time.time() < deadline:
        if os.path.exists("/sys/class/net/wlan0"):
            return True
        time.sleep(0.1)
    return False


def main():
    lpo_only = "--lpo-only" in sys.argv[1:]
    try:
        enable_clkout2()
    except Exception as e:
        print("eaidk-wifi-bringup: LPO enable failed: %s" % e, file=sys.stderr)
        return 1
    if lpo_only:
        return 0

    r = subprocess.run(["/sbin/modprobe", "brcmfmac"],
                       stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                       universal_newlines=True)
    if r.returncode != 0 and not os.path.exists("/sys/module/brcmfmac"):
        print("modprobe brcmfmac rc=%d: %s" % (r.returncode, r.stdout.strip()))
        return 1
    if os.path.exists("/sys/module/brcmfmac"):
        print("brcmfmac driver is available (module or built-in)")
    else:
        print("brcmfmac module loaded")

    if os.path.exists("/sys/class/net/wlan0"):
        print("wlan0 already present; skipping mmc1 rebind")
    else:
        # The kernel probe may already have enumerated the SDIO card and
        # brcmfmac may be loading firmware right now.  Unbinding mmc1 in
        # that window races with the firmware callback and can Oops the
        # kernel, stalling boot.  Wait for wlan0 to appear naturally first.
        deadline = time.time() + 10.0
        while time.time() < deadline and not os.path.exists("/sys/class/net/wlan0"):
            time.sleep(0.2)
        if os.path.exists("/sys/class/net/wlan0"):
            print("wlan0 appeared naturally; skipping mmc1 rebind")
        else:
            sdio = "/sys/bus/sdio/devices/mmc1:0001:1"
            if os.path.exists(os.path.join(sdio, "driver")):
                # Driver is still bound; do not unbind a live/initialising
                # sdio function.  Better to boot without Wi-Fi than hang.
                print("brcmfmac still bound without wlan0; skipping unsafe mmc1 rebind", file=sys.stderr)
                return 1
            dev = find_mmc_device()
            if not dev:
                print("ff510000 mmc platform device not found", file=sys.stderr)
                return 1
            if not rebind_mmc(dev):
                return 1
            if not wait_for_wlan(timeout=15.0):
                print("wlan0 did not appear after mmc1 rebind", file=sys.stderr)
                return 1
            print("wlan0 present after mmc1 rebind")

    subprocess.run(["/usr/sbin/rfkill", "unblock", "wifi"],
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    print("eaidk-wifi-bringup: wlan0 ready")
    return 0


if __name__ == "__main__":
    sys.exit(main())
