#!/usr/bin/env bash
# =====================================================================
# UNINSTALL — copot semua service, menu, config & paket tunneling
# Aman: mempertahankan /root/tun dan OpenSSH port 22 agar SSH tidak putus
#   bash /root/tun/uninstall.sh
# =====================================================================
set -u

RED='\033[0;31m'
GR='\033[0;32m'
YL='\033[0;33m'
NC='\033[0m'

[[ $EUID -ne 0 ]] && echo -e "${RED}Wajib dijalankan sebagai root!${NC}" && exit 1

echo -e "${YL}[!] Ini akan mencopot SEMUA service tunneling, menu, config, database akun, dan SSL.${NC}"
echo -e "${GR}[*] /root/tun dan OpenSSH port 22 tetap dipertahankan.${NC}"
read -rp "Lanjut uninstall bersih total? [y/N]: " ANS
[[ ! "$ANS" =~ ^[Yy]$ ]] && echo "Dibatalkan." && exit 0

echo "[1/5] Menghentikan & men-disable service tunneling..."
for svc in xray nginx haproxy openvpn@server openvpn@tcp openvpn \
           ssh-ws ovpn-ws ohp-ssh ohp-openvpn \
           badvpn-7100 badvpn-7200 badvpn-7300 \
           udp-custom slowdns vnstat; do
    systemctl stop "$svc" 2>/dev/null || true
    systemctl disable "$svc" 2>/dev/null || true
done

echo "[2/5] Menghapus user SSH tunnel dari sistem (selain root & UID < 1000)..."
if [[ -f /etc/tunnel/ssh-accounts.db ]]; then
    while IFS='|' read -r u _rest; do
        [[ -z "$u" || "$u" == "root" || ! "$u" =~ ^[a-zA-Z0-9_-]+$ ]] && continue
        if id "$u" >/dev/null 2>&1; then
            uid_n=$(id -u "$u" 2>/dev/null || echo 0)
            if (( uid_n >= 1000 )); then
                pkill -9 -u "$u" 2>/dev/null || true
                userdel -f "$u" 2>/dev/null || true
            fi
        fi
    done < /etc/tunnel/ssh-accounts.db
fi

echo "[3/5] Menghapus unit systemd, binary, menu, cron, dan config SSH tambahan..."
rm -f \
    /etc/systemd/system/ssh-ws.service \
    /etc/systemd/system/ovpn-ws.service \
    /etc/systemd/system/ohp-ssh.service \
    /etc/systemd/system/ohp-openvpn.service \
    /etc/systemd/system/badvpn-7100.service \
    /etc/systemd/system/badvpn-7200.service \
    /etc/systemd/system/badvpn-7300.service \
    /etc/systemd/system/udp-custom.service \
    /etc/systemd/system/slowdns.service \
    /etc/systemd/system/xray.service \
    /etc/systemd/system/xray@.service \
    /etc/systemd/journald.conf.d/99-tunnel-lowmem.conf \
    /usr/bin/menu \
    /usr/local/bin/ssh-mgr \
    /usr/local/bin/xray-mgr \
    /usr/local/bin/limit-guard \
    /usr/local/bin/tunnel-clean \
    /usr/local/bin/tunnel-backup \
    /usr/local/bin/tg-bot \
    /etc/systemd/system/tg-bot.service \
    /usr/local/bin/ssh-ws \
    /usr/local/bin/ovpn-ws \
    /usr/local/bin/ohp-handler \
    /usr/local/bin/badvpn-udpgw \
    /usr/local/bin/udp-custom \
    /usr/local/bin/dnstt-server \
    /usr/local/bin/xray \
    /usr/local/lib/tunnel-lib \
    /etc/cron.d/tunnel-limit-guard \
    /etc/cron.d/tunnel-auto-clean \
    /etc/cron.d/tunnel-auto-backup \
    /etc/cron.d/tunnel-auto-reboot \
    /etc/sysctl.d/99-tunnel.conf \
    /etc/ssh/sshd_config.d/99-tunnel.conf \
    /var/log/tunnel-limit.log \
    /var/log/tunnel-install.log \
    /root/client-*.ovpn \
    /var/www/html/ssh-*.txt 2>/dev/null || true

: > /etc/issue.net 2>/dev/null || true

echo "[4/5] Membersihkan rule iptables & purge paket nginx/haproxy/openvpn/vnstat/socat..."
if command -v iptables >/dev/null 2>&1; then
    iptables -D OUTPUT -j TUNNEL_BLOCK 2>/dev/null || true
    iptables -D OUTPUT -j TUNNEL_QUOTA 2>/dev/null || true
    iptables -D FORWARD -j TUNNEL_VPNBLOCK 2>/dev/null || true
    for ch in TUNNEL_BLOCK TUNNEL_QUOTA TUNNEL_VPNBLOCK; do
        iptables -F "$ch" 2>/dev/null || true
        iptables -X "$ch" 2>/dev/null || true
    done
    DEF_IF=$(ip route show default 2>/dev/null | awk '{print $5}' | head -n1 || echo eth0)
    iptables -t nat -D PREROUTING -i "$DEF_IF" -p udp -j TUNNEL_UDP_REDIRECT 2>/dev/null || true
    iptables -t nat -D PREROUTING -i "$DEF_IF" -p udp --dport 53 -j TUNNEL_SLOWDNS 2>/dev/null || true
    for ch in TUNNEL_UDP_REDIRECT TUNNEL_SLOWDNS; do
        iptables -t nat -F "$ch" 2>/dev/null || true
        iptables -t nat -X "$ch" 2>/dev/null || true
    done
    iptables -t nat -D POSTROUTING -s 10.9.0.0/24 -o "$DEF_IF" -j MASQUERADE 2>/dev/null || true
    iptables -t nat -D POSTROUTING -s 10.9.1.0/24 -o "$DEF_IF" -j MASQUERADE 2>/dev/null || true
    netfilter-persistent save >/dev/null 2>&1 || true
fi

export DEBIAN_FRONTEND=noninteractive
export NEEDRESTART_MODE=a
apt-get purge -y nginx nginx-common haproxy openvpn easy-rsa vnstat socat >/dev/null 2>&1 || true
apt-get autoremove -y >/dev/null 2>&1 || true

echo "[5/5] Menghapus folder config, data, log & SSL tunnel..."
for d in \
    /etc/systemd/system/xray.service.d \
    /usr/local/lib/tunnel-plus \
    /usr/local/share/xray \
    /etc/tunnel \
    /usr/local/etc/xray \
    /var/log/xray \
    /etc/nginx \
    /etc/haproxy \
    /etc/openvpn \
    /var/log/openvpn \
    /etc/slowdns \
    /etc/udp-custom \
    /var/www/backup \
    /root/.acme.sh; do
    [[ -d "$d" ]] && find "$d" -depth -delete 2>/dev/null || true
done

systemctl daemon-reload 2>/dev/null || true
systemctl reset-failed 2>/dev/null || true
sshd -t && (systemctl reload ssh 2>/dev/null || systemctl restart ssh 2>/dev/null || true)

echo ""
echo -e "${GR}[+] Uninstall selesai! Semua service & menu tunneling sudah dicopot bersih.${NC}"
echo -e "${GR}[+] /root/tun dan OpenSSH port 22 tetap aman.${NC}"
echo "    Siap untuk tes install ulang dari awal."
