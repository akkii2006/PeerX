# Adding the Pi Zero W as a second server

The Zero runs the same relay with PeerZ switched off and a smaller queue.
PeerZ stays on the Pi 4. Do all of this at home before moving it.

## 1. Card and system
1. Raspberry Pi Imager: **Raspberry Pi OS Lite (32-bit)**.
2. In the imager's settings: set a hostname (`peerx-zero`), your user, Wi-Fi and SSH.
3. The Zero W only does 2.4 GHz Wi-Fi.

## 2. Node
The Zero W is ARMv6, so the usual Node packages don't work.
Get the latest LTS build named `linux-armv6l` from
`https://unofficial-builds.nodejs.org/download/release/` (Node 18 or newer), then:

    sudo tar -xJf node-v*-linux-armv6l.tar.xz -C /usr/local --strip-components=1
    node -v

## 3. Tailscale (public address and remote access)
    curl -fsSL https://tailscale.com/install.sh | sh
    sudo tailscale up --ssh
    sudo tailscale funnel --bg 9001

`tailscale funnel status` shows the address. In the Tailscale admin page,
turn **key expiry off** for this machine, or it drops off after some months.

## 4. The relay
Build on the Mac (the Zero is far too slow for it) and copy it over:

    cd PeerX-relay && npm run build
    rsync -av dist package.json node_modules peerx-zero.local:~/PeerX-relay/

## 5. Settings
Create `/etc/peerx-relay.env`. Copy the push lines (FCM_* and APNS_*) from the
Pi 4's file yourself, and the APNs key file it points to. Then add:

    PORT=9001
    PEERZ=off
    QUEUE_PEER_MB=60
    QUEUE_TOTAL_MB=80
    INFLIGHT_MB=60
    STATE_FILE=/var/lib/peerx-relay/state.json
    SERVER_LOCATION=Second server

    sudo mkdir -p /var/lib/peerx-relay && sudo chown $USER /var/lib/peerx-relay
    sudo chmod 600 /etc/peerx-relay.env

## 6. Start at boot, restart after power cuts
`/etc/systemd/system/peerx-relay.service` (change the user name):

    [Unit]
    Description=PeerX relay
    After=network-online.target tailscaled.service
    Wants=network-online.target

    [Service]
    User=akhil
    WorkingDirectory=/home/akhil/PeerX-relay
    EnvironmentFile=/etc/peerx-relay.env
    ExecStart=/usr/local/bin/node --max-old-space-size=256 dist/server.js
    Restart=always
    RestartSec=5

    [Install]
    WantedBy=multi-user.target

    sudo systemctl enable --now peerx-relay
    curl -s http://localhost:9001/health      # should show "pz":false

## 7. Tell everyone's app about it
On the Zero:

    STATE_FILE=/var/lib/peerx-relay/state.json node dist/migrate.js show-key

On the Pi 4, in its relay folder, with the Zero's address and that key:

    STATE_FILE=/var/lib/peerx-relay/state.json node dist/migrate.js backup wss://ADDRESS --new-key KEY

Updated phones add it by themselves. "backup" here means "also use this one".

## 8. Before it leaves the house
- Unplug the Pi 4: send a message, a photo, and make a call.
- Plug it back, unplug the Zero, and check again.
- Pull the Zero's power and put it back: it should come up on its own.
