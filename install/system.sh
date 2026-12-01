#!/usr/bin/env bash
set -euo pipefail

echo -e "${YELLOW}[1/5] Optimasi Kernel (BBR), Dependencies & OpenSSH...${NC}"
cat <<'EOF' > /etc/sysctl.d/99-tunnel.conf
net.ipv4.ip_forward=1
net.core.default_qdisc=fq
net.ipv4.tcp_congestion_control=bbr
EOF
sysctl --system > /dev/null 2>&1

apt-get update -y
DEBIAN_FRONTEND=noninteractive apt-get install -y curl wget git openvpn \
    wireguard qrencode jq socat vnstat netfilter-persistent iptables-persistent \
    cmake build-essential easy-rsa nginx haproxy openssl cron
systemctl enable --now vnstat > /dev/null 2>&1 || true

grep -qx '/bin/false' /etc/shells || echo '/bin/false' >> /etc/shells
cp "${REPO_DIR}/config/banner.txt" /etc/issue.net
cp "${REPO_DIR}/config/sshd-tunnel.conf" /etc/ssh/sshd_config.d/99-tunnel.conf
sshd -t && systemctl restart ssh
