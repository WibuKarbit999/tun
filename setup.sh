#!/usr/bin/env bash
# =========================================================================
# MULTI-PROTOCOL TUNNELING SUITE (100% PURE BASH / ZERO PYTHON)
# Target: Ubuntu 20.04/22.04/24.04 | Debian 11/12/13
# =========================================================================
set -euo pipefail

export GREEN='\033[0;32m'
export CYAN='\033[0;36m'
export YELLOW='\033[0;33m'
export RED='\033[0;31m'
export NC='\033[0m'

[[ $EUID -ne 0 ]] && echo -e "${RED}Wajib dijalankan sebagai root!${NC}" && exit 1

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [[ -f "${SCRIPT_DIR}/install/system.sh" ]]; then
    export REPO_DIR="$SCRIPT_DIR"
else
    export REPO_DIR="/tmp/tun-install"
    rm -rf "$REPO_DIR" 2>/dev/null || find "$REPO_DIR" -depth -delete 2>/dev/null || true
    apt-get update -y >/dev/null 2>&1 || true
    DEBIAN_FRONTEND=noninteractive apt-get install -y git curl >/dev/null 2>&1
    git clone --depth 1 https://github.com/WibuKarbit999/tun.git "$REPO_DIR"
fi

export MY_IP
MY_IP=$(curl -s4 --max-time 5 icanhazip.com || curl -s4 --max-time 5 ifconfig.me)
export DEFAULT_IFACE
DEFAULT_IFACE=$(ip route show default | awk '{print $5}' | head -n1)
[[ -z "$DEFAULT_IFACE" ]] && DEFAULT_IFACE="eth0"

clear
echo -e "${CYAN}====================================================${NC}"
echo -e "${GREEN}   TUNNELING SERVER INSTALLER (100% PURE BASH)      ${NC}"
echo -e "${CYAN}====================================================${NC}"
echo -e "  IP Server : ${YELLOW}${MY_IP}${NC}"
echo -e "  Versi     : ${YELLOW}$(cat "${REPO_DIR}/versi" 2>/dev/null || echo 1.0.0)${NC}"
echo ""

bash "${REPO_DIR}/install/system.sh"
bash "${REPO_DIR}/install/badvpn.sh"
bash "${REPO_DIR}/install/nginx-haproxy.sh"
bash "${REPO_DIR}/install/vpn.sh"
bash "${REPO_DIR}/install/ohp.sh"
bash "${REPO_DIR}/install/udp-custom.sh"
bash "${REPO_DIR}/install/xray.sh"

netfilter-persistent save > /dev/null 2>&1 || true

DOMAIN=$(grep -oP 'server_name\s+\K[^;\s_]+' /etc/nginx/sites-available/tunneling 2>/dev/null | head -n1 || echo "$MY_IP")
DEFAULT_UUID=$(jq -r '.inbounds[0].settings.clients[0].id' /usr/local/etc/xray/config.json 2>/dev/null || echo "-")

clear
echo -e "${CYAN}====================================================${NC}"
echo -e "${GREEN}[V] INSTALASI BERHASIL! SEMUA SERVICE AKTIF!        ${NC}"
echo -e "${CYAN}====================================================${NC}"
echo -e "  IP Server    : ${YELLOW}${MY_IP}${NC}"
echo -e "  Domain       : ${YELLOW}${DOMAIN}${NC} (ganti via menu -> Features -> Change Domain)"
echo ""
echo -e "  OpenSSH      : ${CYAN}22 | 109 | 143 | 442${NC}"
echo -e "  SSH SSL      : ${CYAN}443 (Direct SSL/TLS -> OpenSSH)${NC}"
echo -e "  SSH-WS       : ${CYAN}80 / 443 (/, /ssh-ws, /trace, split CDN)${NC}"
echo -e "  SSH UDP      : ${CYAN}36712 (UDP Custom)${NC}"
echo -e "  OHP SSH      : ${CYAN}8181 (Open HTTP Puncher -> OpenSSH)${NC}"
echo -e "  OHP OpenVPN  : ${CYAN}8383 (Open HTTP Puncher -> OpenVPN TCP)${NC}"
echo -e "  BadVPN UDP   : ${CYAN}7100 | 7200 | 7300${NC}"
echo -e "  OpenVPN UDP  : ${CYAN}1194/UDP (/root/client-udp-1194.ovpn)${NC}"
echo -e "  OpenVPN TCP  : ${CYAN}1194/TCP (/root/client-tcp-1194.ovpn)${NC}"
echo -e "  OpenVPN SSL  : ${CYAN}990/TLS (/root/client-ssl-990.ovpn)${NC}"
echo -e "  OpenVPN WS   : ${CYAN}80/443 /ovpn (/root/client-ws-ssl.ovpn)${NC}"
echo ""
echo -e "  Xray WS      : ${CYAN}80/443 (/vless, /vmess, /trojan, /ss-ws)${NC}"
echo -e "  Xray gRPC    : ${CYAN}443 H2 (vless-grpc, vmess-grpc, trojan-grpc, ss-grpc)${NC}"
echo -e "  Xray HU      : ${CYAN}80/443 (/vless-hu, /vmess-hu, /trojan-hu)${NC}"
echo -e "  Xray XHTTP   : ${CYAN}80/443 (/vless-xhttp, /vmess-xhttp, /trojan-xhttp)${NC}"
echo -e "  Shadowsocks  : ${CYAN}8388 (Non-WS) | 80/443 (/ss-ws) | 443 H2 (ss-grpc)${NC}"
echo ""
echo -e "  UUID Default : ${YELLOW}${DEFAULT_UUID}${NC}"
echo -e "  Ketik ${GREEN}'menu'${NC} di terminal untuk panel kontrol!"
echo -e "${CYAN}====================================================${NC}"
