# EAIDK-310 Debian 12 - Tested

Debian 12 (Bookworm) SD-card image for the OpenAILab
EAIDK-310 (RK3228H).

Boot from SD with the **old 2017.09 U-Boot** bootloader, the
combination that makes the onboard CYW43455 Wi-Fi actually work reliably.

Safe as the emmc is not modified, the Fedora 28 will work again if you remove the sdcard.

## What's here?

- Debian 12 Bookworm with Linux 6.8.4
- Working onboard Wi-Fi (CYW43455 / brcmfmac)
- Ethernet, SSH, HDMI and USB keyboard support
- First boot automatically expands the root partition to fill your SD card
- 1 GB ZRAM swap, compressed in RAM with zstd (no SD/eMMC writes)
- DNS set to 8.8.8.8
- Working `apt` sources (official Debian mirrors)

## Flash to SD card

1. Go to the **[Releases page](https://github.com/theboleslaw/eaidk-310-deb/releases/latest)** on GitHub and download:

   [eaidk-310-debian-bookworm.img.xz](https://github.com/theboleslaw/eaidk-310-deb/releases/latest/download/eaidk-310-debian-bookworm.img.xz)

   You can also download `SHA256SUMS` if you want to verify the file.

2. Open **balenaEtcher**.

3. Click **Flash from file** and pick the `.img.xz` file you downloaded.
   You do not need to unzip it first.

4. Click **Select target** and choose your SD card.

   Careful here: everything on the selected card will be erased.

5. Click **Flash!** and wait for Etcher to finish and verify the write.

6. Remove the SD card from your computer, put it into the EAIDK-310, and
   power the board on.

That's it. The first boot takes around 30–60 seconds.

## First login

- On the HDMI or serial console, the image logs in automatically as `root`.
- Over SSH, log in as:

  ```text
  user:     eaidk
  password: 1234
  ```

You can change password once login via:

```bash
passwd
sudo passwd root
```

## Setting up Wi-Fi

Connect display to hdmi and attached a keyboard:

Add your Wi-Fi network with:

```bash
sudo wpa_passphrase "Your WiFi Name" | sudo tee -a /etc/wpa_supplicant/wpa_supplicant.conf
sudo reboot
```

For hidden Wi-Fi, add `scan_ssid=1` inside the generated `network={ ... }`
block first:

```bash
sudo nano /etc/wpa_supplicant/wpa_supplicant.conf
```

After the reboot, check the IP address with:

```bash
ip -4 addr show wlan0
```

You can also edit the file manually and add:

```text
network={
    ssid="Your WiFi Name"
    psk="Your WiFi Password"
    scan_ssid=1
}
```

 Only testing using WPA2-PSK, restart network after adding SSID and Password:

```bash
sudo systemctl restart networking
```

## Using the serial console

If you prefer UART instead of HDMI:

```text
baud rate: 1500000
format:    8N1
```

Old-U-Boot warnings during boot. They are expected and can
be ignored.

## Installing packages

The `apt` sources point at the official Debian mirrors. If you have not
refreshed the package lists yet:

```bash
sudo apt update
```

Then install packages normally with `sudo apt install <package>`.

The root filesystem grows to fill the SD card automatically on first boot. You
can confirm with:

```bash
df -h /
```

If for some reason it does not expand, do a reboot, or check:

```bash
systemctl status eaidk-grow-root
```

## ZRAM swap

The image enables a 1 GB ZRAM swap:

Check it with:

```bash
zramctl
swapon --show
free -h
```

## DNS

DNS is set persistently to `8.8.8.8` through `/etc/dhcp/dhclient.conf`
(`supersede domain-name-servers 8.8.8.8;`) and `/etc/resolv.conf`.

If you want a different DNS server, edit those two files and reboot.

## Linux command-line installer

If you prefer not to use balenaEtcher on Linux, the included `install.sh`
downloads the latest release image, verifies its checksum, and writes it to
your SD card.

```bash
curl -fLO https://raw.githubusercontent.com/theboleslaw/eaidk-310-deb/main/install.sh
chmod +x install.sh
sudo ./install.sh /dev/sdX
```

Replace `/dev/sdX` with your SD card device (for example `/dev/sdb`). The
script lists the device before asking for confirmation and refuses to touch a
mounted filesystem.

You can also pass a local image file:

```bash
sudo ./install.sh /dev/sdX /path/to/eaidk-310-debian-bookworm.img.xz
```

## eMMC recovery

The image is only written on the SD card. If you remove
the SD card, the board should still boot whatever is on eMMC (for example a
Fedora recovery install).

## Optional: protect the boot kernel from `apt upgrade`

This image uses a custom 6.8.4 kernel and old U-Boot boot chain. Newer
Debian `linux-image-*`, `initramfs-tools` or `u-boot-*` packages could
replace them and stop the board from booting from SD.

`sudo apt update && sudo apt upgrade` is safe without this, but if you want
to lock the boot/kernel packages down permanently, run the included
`protect-boot.sh` script:

```bash
curl -fLO https://raw.githubusercontent.com/theboleslaw/eaidk-310-deb/main/protect-boot.sh
chmod +x protect-boot.sh
sudo ./protect-boot.sh
```

It installs `/etc/apt/preferences.d/99-eaidk-protect-boot` (pin priority `-1`
for kernel, initramfs and U-Boot packages) and marks the installed boot
packages as held:

```bash
cat /etc/apt/preferences.d/99-eaidk-protect-boot
apt-mark showhold
```

Do not use `sudo apt full-upgrade` or `sudo apt dist-upgrade` on this image.
To temporarily allow a held package again (for example `linux-base`):

```bash
sudo apt-mark unhold linux-base
```

Remove or edit `/etc/apt/preferences.d/99-eaidk-protect-boot` if you want to
lift the APT pin.

## Release files

Each release includes:

- `eaidk-310-debian-bookworm.img.xz` — the ready-to-flash SD image
- `SHA256SUMS` — checksums for the release files
- `install.sh` — Linux command-line flasher
- `README.md` — this guide

## Credits

Thanks to the EAIDK-310 community projects (yjdwbj/ljj13) and the original
OpenAILab Debian 12 image, plus the Armbian old U-Boot that makes the Wi-Fi
work properly. This is an unofficial community image and is not affiliated
with OpenAILab.
