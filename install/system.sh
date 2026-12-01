#!/usr/bin/env bash
set -euo pipefail

echo -e "${YELLOW}[1/5] Optimasi Kernel (BBR), Dependencies & OpenSSH...${NC}"
cat <<'EOF' > /etc/sysctl.d/99-tunnel.conf
net.ipv4.ip_forward=1
net.core.default_qdisc=fq
net.ipv4.tcp_congestion_control=bbr
EOF
sysctl --system > /dev/null 2>&1

export DEBIAN_FRONTEND=noninteractive
export NEEDRESTART_MODE=a
APT_OPTS=(-y -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold)

# iptables-persistent: jawab otomatis supaya tidak muncul dialog
echo iptables-persistent iptables-persistent/autosave_v4 boolean true | debconf-set-selections 2>/dev/null || true
echo iptables-persistent iptables-persistent/autosave_v6 boolean true | debconf-set-selections 2>/dev/null || true

apt-get update -y
apt-get upgrade "${APT_OPTS[@]}"

# Semua paket yang dipakai script (installer, menu, ssh-mgr, xray-mgr, limit-guard)
apt-get install "${APT_OPTS[@]}" \
    curl wget git ca-certificates openssl \
    jq socat cron util-linux procps iproute2 iptables ethtool \
    netfilter-persistent iptables-persistent \
    openvpn easy-rsa wireguard qrencode vnstat \
    nginx haproxy cmake build-essential
systemctl enable --now cron > /dev/null 2>&1 || true
systemctl enable --now vnstat > /dev/null 2>&1 || true

grep -qx '/bin/false' /etc/shells || echo '/bin/false' >> /etc/shells
cp "${REPO_DIR}/config/banner.txt" /etc/issue.net
cp "${REPO_DIR}/config/sshd-tunnel.conf" /etc/ssh/sshd_config.d/99-tunnel.conf
sshd -t && systemctl restart ssh
