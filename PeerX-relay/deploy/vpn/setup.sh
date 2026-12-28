#!/bin/sh
# Sets up (or updates) a PeerX VPN server. Run as root on a fresh Debian 13,
# with gate.js next to it:
#   sh setup.sh "<Name>" <CC> <Pi public key, base64>
# Prints the server code to paste into PeerX › Admin › VPN › Add server.
# Nothing on this server writes logs about the people using it.
set -e
NAME="$1"; CC="$2"; PI="$3"
[ -n "$NAME" ] && [ -n "$CC" ] && [ -n "$PI" ] || { echo "usage: setup.sh <Name> <CC> <Pi key>"; exit 1; }
HERE=$(cd "$(dirname "$0")" && pwd)
export DEBIAN_FRONTEND=noninteractive

# ── Sign-in by key only ──
cat > /etc/ssh/sshd_config.d/00-peerx.conf <<EOF
PasswordAuthentication no
KbdInteractiveAuthentication no
PermitRootLogin prohibit-password
EOF
[ -f /etc/ssh/sshd_config.d/50-cloud-init.conf ] && sed -i "s/^PasswordAuthentication yes/PasswordAuthentication no/" /etc/ssh/sshd_config.d/50-cloud-init.conf
sshd -t && systemctl reload ssh
passwd -l root >/dev/null 2>&1 || true
mkdir -p /etc/systemd/resolved.conf.d
printf "[Resolve]\nLLMNR=no\nMulticastDNS=no\n" > /etc/systemd/resolved.conf.d/peerx.conf
systemctl restart systemd-resolved

apt-get update -qq
apt-get -y -qq upgrade >/dev/null
apt-get install -y -qq nftables unattended-upgrades wireguard-tools unbound nodejs openssl iproute2 >/dev/null
apt-get purge -y -qq qrencode >/dev/null 2>&1 || true
systemctl enable -q unattended-upgrades

# ── No logs: the journal in memory only, small, and nothing from our services ──
mkdir -p /etc/systemd/journald.conf.d
printf "[Journal]\nStorage=volatile\nRuntimeMaxUse=16M\nMaxRetentionSec=1day\n" > /etc/systemd/journald.conf.d/peerx.conf
systemctl restart systemd-journald
rm -rf /var/log/journal

# ── A little swap, so a busy moment never freezes the server ──
if ! swapon --show | grep -q /swapfile; then
  [ -f /swapfile ] || { fallocate -l 1G /swapfile && chmod 600 /swapfile && mkswap /swapfile >/dev/null; }
  swapon /swapfile
  grep -q "^/swapfile" /etc/fstab || echo "/swapfile none swap sw 0 0" >> /etc/fstab
fi
printf "vm.swappiness = 10\n" > /etc/sysctl.d/80-peerx-swap.conf

# ── Network ──
V4=$(ip -4 route show default | awk '{print $5; exit}')
V6=$(ip -6 route show default | awk '{print $5; exit}')
[ -n "$V6" ] || V6=$(ip -br -6 a | awk '$3 ~ /^2/ {print $1; exit}')
[ -n "$V6" ] || V6="$V4"
cat > /etc/sysctl.d/90-peerx-vpn.conf <<EOF
net.ipv4.ip_forward = 1
net.ipv6.conf.all.forwarding = 1
net.ipv6.conf.$V6.accept_ra = 2
EOF
sysctl -q --system

umask 077
mkdir -p /etc/wireguard /etc/peerx-vpn /var/lib/peerx-vpn /opt/peerx-vpn
[ -f /etc/wireguard/server.key ] || wg genkey > /etc/wireguard/server.key
wg pubkey < /etc/wireguard/server.key > /etc/wireguard/server.pub
cat > /etc/wireguard/wg0.conf <<EOF
[Interface]
Address = 10.77.0.1/16, 10.77.0.10/32, 10.77.0.11/32, 10.77.0.12/32, 10.77.0.13/32, fd77::1/64
ListenPort = 51820
MTU = 1420
PostUp = wg set %i private-key /etc/wireguard/server.key
SaveConfig = false
EOF

cat > /etc/nftables.conf <<EOF
#!/usr/sbin/nft -f
flush ruleset
table inet filter {
  chain input {
    type filter hook input priority 0; policy drop;
    iif lo accept
    ct state established,related accept
    ct state invalid drop
    meta l4proto { icmp, ipv6-icmp } accept
    tcp dport 22 ct state new limit rate 20/minute accept
    udp dport 51820 accept
    tcp dport 443 accept
    iifname "wg0" ip daddr { 10.77.0.10, 10.77.0.11, 10.77.0.12, 10.77.0.13 } udp dport 53 accept
    iifname "wg0" ip daddr { 10.77.0.10, 10.77.0.11, 10.77.0.12, 10.77.0.13 } tcp dport 53 accept
  }
  chain forward {
    type filter hook forward priority 0; policy drop;
    ct state established,related accept
    iifname "wg0" oifname "wg0" drop
    iifname "wg0" tcp dport 25 drop
    iifname "wg0" oifname { "$V4", "$V6" } accept
  }
  chain output { type filter hook output priority 0; policy accept; }
}
table inet nat {
  chain postrouting {
    type nat hook postrouting priority 100;
    ip saddr 10.77.0.0/16 oifname "$V4" masquerade
    ip6 saddr fd77::/64 oifname "$V6" masquerade
  }
}
EOF
nft -c -f /etc/nftables.conf
systemctl enable -q nftables
systemctl restart nftables

# ── The resolver behind the gatekeeper: local only, no logs ──
cat > /etc/unbound/unbound.conf.d/peerx.conf <<EOF
server:
  interface: 127.0.0.1@5335
  access-control: 127.0.0.0/8 allow
  verbosity: 0
  log-queries: no
  log-replies: no
  log-servfail: no
  hide-identity: yes
  hide-version: yes
  qname-minimisation: yes
  harden-glue: yes
  harden-dnssec-stripped: yes
  aggressive-nsec: yes
  prefetch: yes
  num-threads: 1
  msg-cache-size: 16m
  rrset-cache-size: 32m
EOF
rm -f /etc/unbound/peerx-block.conf
unbound-checkconf >/dev/null
systemctl restart unbound

# ── The gatekeeper ──
if [ ! -f /etc/peerx-vpn/gate.key ]; then
  openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes -days 3650 -subj "/CN=peerx-vpn" \
    -keyout /etc/peerx-vpn/gate.key -out /etc/peerx-vpn/gate.crt >/dev/null 2>&1
fi
FP=$(openssl x509 -in /etc/peerx-vpn/gate.crt -outform der | sha256sum | awk '{print $1}')
cp "$HERE/gate.js" /opt/peerx-vpn/gate.js
cat > /etc/peerx-vpn/config.json <<EOF
{"pi":"$PI","port":443,"wg":"wg0","key":"/etc/peerx-vpn/gate.key","cert":"/etc/peerx-vpn/gate.crt","dir":"/var/lib/peerx-vpn"}
EOF
cat > /etc/systemd/system/peerx-vpn.service <<EOF
[Unit]
Description=PeerX VPN gatekeeper
After=network-online.target wg-quick@wg0.service unbound.service
Wants=network-online.target
BindsTo=wg-quick@wg0.service

[Service]
ExecStart=/usr/bin/node --max-old-space-size=400 /opt/peerx-vpn/gate.js
MemoryMax=600M
Restart=always
RestartSec=2
StandardOutput=null
StandardError=null
LogLevelMax=0

[Install]
WantedBy=multi-user.target
EOF
systemctl daemon-reload
systemctl enable -q wg-quick@wg0
systemctl restart wg-quick@wg0
systemctl enable -q peerx-vpn
systemctl restart peerx-vpn

HOST=$(ip -4 -br a show "$V4" | awk '{print $3}' | cut -d/ -f1)
KEY=$(cat /etc/wireguard/server.pub)
CODE=$(printf '{"n":"%s","cc":"%s","h":"%s","p":51820,"k":"%s","g":443,"f":"%s"}' "$NAME" "$CC" "$HOST" "$KEY" "$FP" | base64 -w0 | tr '+/' '-_' | tr -d '=')
echo "PXVPN1:$CODE"
