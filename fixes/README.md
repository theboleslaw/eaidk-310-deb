# Fix: reboot stall on `sudo reboot`

On some boots, the Wi-Fi bring-up script unbinds `mmc1` while `brcmfmac` is
still loading firmware. That causes a kernel Oops and the board hangs during
boot instead of showing the login prompt.

## Apply the fix

Run these commands on the EAIDK-310:

```bash
curl -fL -o /tmp/eaidk-wifi-bringup.py \
  https://raw.githubusercontent.com/theboleslaw/eaidk-310-deb/main/fixes/eaidk-wifi-bringup.py
curl -fL -o /tmp/eaidk-wifi-bringup.service \
  https://raw.githubusercontent.com/theboleslaw/eaidk-310-deb/main/fixes/eaidk-wifi-bringup.service

sudo install -m 755 /tmp/eaidk-wifi-bringup.py /usr/local/sbin/eaidk-wifi-bringup.py
sudo install -m 644 /tmp/eaidk-wifi-bringup.service /etc/systemd/system/eaidk-wifi-bringup.service
sudo systemctl daemon-reload
sudo systemctl enable eaidk-wifi-bringup.service
sudo reboot
```

The patched script waits for `wlan0` to appear naturally and only rebinds
`mmc1` when it is safe, so reboot no longer stalls.
