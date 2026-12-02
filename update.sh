#!/usr/bin/env bash
# =====================================================================
# UPDATE — perbarui menu/manager TANPA install ulang (akun & config aman)
#   bash update.sh
# =====================================================================
set -euo pipefail
[[ $EUID -ne 0 ]] && echo "Wajib root!" && exit 1
D="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

export DEBIAN_FRONTEND=noninteractive
apt-get update -y >/dev/null 2>&1 || true
apt-get install -y jq socat cron util-linux procps iproute2 iptables ethtool >/dev/null 2>&1 || true

mkdir -p /usr/local/lib /usr/local/lib/tunnel-plus /etc/tunnel/usage /var/log/xray /var/www/backup
chmod 711 /var/www/backup
cp "$D/menu/tunnel-lib"  /usr/local/lib/tunnel-lib
cp "$D/plus/udp-custom.sh" /usr/local/lib/tunnel-plus/udp-custom.sh
cp "$D/plus/slowdns.sh"    /usr/local/lib/tunnel-plus/slowdns.sh
cp "$D/menu/ssh-mgr"     /usr/local/bin/ssh-mgr
cp "$D/menu/xray-mgr"    /usr/local/bin/xray-mgr
cp "$D/menu/limit-guard"  /usr/local/bin/limit-guard
cp "$D/menu/tunnel-clean" /usr/local/bin/tunnel-clean
cp "$D/sshws/ssh-ws"              /usr/local/bin/ssh-ws
cp "$D/sshws/ovpn-ws"             /usr/local/bin/ovpn-ws
cp "$D/sshws/ohp-handler"         /usr/local/bin/ohp-handler
cp "$D/menu/menu"                 /usr/bin/menu
cp "$D/versi" /etc/tunnel/versi 2>/dev/null || true
chmod +x /usr/local/lib/tunnel-plus/*.sh /usr/local/bin/ssh-mgr /usr/local/bin/xray-mgr /usr/local/bin/limit-guard /usr/local/bin/tunnel-clean /usr/local/bin/ssh-ws /usr/local/bin/ovpn-ws /usr/local/bin/ohp-handler /usr/bin/menu

cp "$D/sshws/ssh-ws.service"      /etc/systemd/system/ssh-ws.service
cp "$D/sshws/ovpn-ws.service"     /etc/systemd/system/ovpn-ws.service
cp "$D/sshws/ohp-ssh.service"     /etc/systemd/system/ohp-ssh.service
cp "$D/sshws/ohp-openvpn.service" /etc/systemd/system/ohp-openvpn.service

# Tambahkan frontend OpenVPN SSL (:990) ke HAProxy bila belum ada
HAP_CFG=/etc/haproxy/haproxy.cfg
if [[ -f "$HAP_CFG" ]] && ! grep -q 'ft_ovpn_ssl' "$HAP_CFG"; then
    cp "$HAP_CFG" "${HAP_CFG}.bak"
    cat <<'HAPEOF' >> "$HAP_CFG"

frontend ft_ovpn_ssl
    bind 0.0.0.0:990 ssl crt /etc/haproxy/hap.pem
    bind [::]:990 ssl crt /etc/haproxy/hap.pem
    mode tcp
    default_backend bk_ovpn_tcp

backend bk_ovpn_tcp
    mode tcp
    server ovpn_tcp_local 127.0.0.1:1194
HAPEOF
    if haproxy -c -f "$HAP_CFG" >/dev/null 2>&1; then
        systemctl reload haproxy 2>/dev/null || systemctl restart haproxy 2>/dev/null || true
        echo "[+] HAProxy diperbarui (OpenVPN SSL :990)."
    else
        mv "${HAP_CFG}.bak" "$HAP_CFG"
        echo "[!] Gagal validasi HAProxy; config lama dipertahankan."
    fi
fi

# Perbarui Nginx tunneling untuk /ovpn, /ss-ws, /ss-grpc, /backup/ tanpa menimpa domain custom
NGX_CFG=/etc/nginx/sites-available/tunneling
BAK_LOC_CNT=0
[[ -f "$NGX_CFG" ]] && BAK_LOC_CNT=$(grep -c 'location \^~ /backup/' "$NGX_CFG" 2>/dev/null || true)
[[ "$BAK_LOC_CNT" =~ ^[0-9]+$ ]] || BAK_LOC_CNT=0
if [[ -f "$NGX_CFG" ]] && { ! grep -q 'location /ovpn' "$NGX_CFG" || ! grep -q 'location = /ss-ws' "$NGX_CFG" || ! grep -q '/ss-grpc' "$NGX_CFG" || [[ "$BAK_LOC_CNT" -lt 3 ]]; }; then
    CUR_DOMAIN=$(grep -oP 'server_name\s+\K[^;\s_]+' "$NGX_CFG" 2>/dev/null | head -n1 || true)
    [[ -z "$CUR_DOMAIN" ]] && CUR_DOMAIN="yourdomain.com"
    cp "$NGX_CFG" "${NGX_CFG}.bak"
    sed "s/__DOMAIN__/${CUR_DOMAIN}/g" "$D/config/nginx-tunneling.conf" > "$NGX_CFG"
    NGX_ERR=$(nginx -t 2>&1 || true)
    if grep -qi 'unknown directive "http2"' <<< "$NGX_ERR"; then
        sed -i 's|listen 127\.0\.0\.1:8444 proxy_protocol;|listen 127.0.0.1:8444 http2 proxy_protocol;|; /^[[:space:]]*http2 on;/d' "$NGX_CFG"
    fi
    if nginx -t >/dev/null 2>&1; then
        systemctl reload nginx 2>/dev/null || systemctl restart nginx 2>/dev/null || true
        echo "[+] Nginx diperbarui (/ovpn, /ss-ws, /ss-grpc, /backup/) dengan domain: ${CUR_DOMAIN}"
    else
        mv "${NGX_CFG}.bak" "$NGX_CFG"
        echo "[!] Gagal validasi Nginx; config lama dipertahankan."
    fi
fi

# Tambahkan setting baru ke config lama (tanpa menimpa isinya)
CONF=/etc/tunnel/config.conf
if [[ -f "$CONF" ]]; then
    CUR_CLIENT=$(awk -F= '/^CLIENT_NAME=/{gsub(/^"|"$/,"",$2); print $2; exit}' "$CONF")
    CUR_CLIENT="${CUR_CLIENT:-wibukarbit}"
    grep -q '^SCRIPT_NAME=' "$CONF" || echo "SCRIPT_NAME=\"${CUR_CLIENT}\"" >> "$CONF"
    grep -q '^BUG_HOST=' "$CONF" || echo 'BUG_HOST="Masukan_Bug"' >> "$CONF"
    grep -q '^WS_RESPONSE=' "$CONF" || echo 'WS_RESPONSE="Switching Protocols"' >> "$CONF"
    grep -q '^WS_RESPONSE_COLOR=' "$CONF" || echo 'WS_RESPONSE_COLOR=""' >> "$CONF"
    grep -q '^BACKEND_URL=' "$CONF" || echo 'BACKEND_URL=""' >> "$CONF"
    grep -q '^LOCK_HOURS=' "$CONF" || echo 'LOCK_HOURS=3' >> "$CONF"
    grep -q '^EXPIRED_PURGE_DAYS=' "$CONF" || echo 'EXPIRED_PURGE_DAYS=5' >> "$CONF"
    grep -q '^IDLE_DISCONNECT_ENABLED=' "$CONF" || echo 'IDLE_DISCONNECT_ENABLED=0' >> "$CONF"
    grep -q '^IDLE_KICK_MINS=' "$CONF" || echo 'IDLE_KICK_MINS=5' >> "$CONF"
    grep -q '^AUTO_CLEAN_LOGS=' "$CONF" || echo 'AUTO_CLEAN_LOGS=1' >> "$CONF"
    grep -q '^AUTO_CLEAN_HOURS=' "$CONF" || echo 'AUTO_CLEAN_HOURS=6' >> "$CONF"
    grep -q '^LOW_RAM_MODE=' "$CONF" || echo 'LOW_RAM_MODE=0' >> "$CONF"
    echo "Auto Lock saat ini: $(grep '^AUTO_KILL_LOCK=' "$CONF" || echo 'AUTO_KILL_LOCK=0') (1 = lock akun saat lewat Limit IP)."
fi

/usr/local/bin/xray-mgr ensure-config      # access log + ss-ws + ss-grpc + outbound 'blocked'
/usr/local/bin/ssh-mgr ensure-openvpn      # OpenVPN UDP & TCP + status-version 2 + management socket
/usr/local/bin/ssh-mgr sync-iptables || true

cat > /etc/cron.d/tunnel-limit-guard << 'CRON'
SHELL=/bin/bash
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
* * * * * root flock -n /run/tunnel-guard.lock /usr/local/bin/limit-guard >/dev/null 2>&1
@reboot root /usr/local/bin/ssh-mgr sync-iptables >/dev/null 2>&1
CRON

cat > /etc/cron.d/tunnel-auto-clean << 'CRON'
SHELL=/bin/bash
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
0 */6 * * * root /usr/local/bin/tunnel-clean >/dev/null 2>&1
CRON
systemctl daemon-reload
systemctl enable --now ssh-ws ovpn-ws ohp-ssh ohp-openvpn >/dev/null 2>&1 || true
systemctl restart ssh-ws ovpn-ws ohp-ssh ohp-openvpn >/dev/null 2>&1 || true
[[ -f /etc/openvpn/tcp.conf ]] && systemctl enable --now openvpn@tcp >/dev/null 2>&1 || true
[[ -f /etc/systemd/system/udp-custom.service ]] && systemctl enable --now udp-custom >/dev/null 2>&1 || true
[[ -f /etc/systemd/system/slowdns.service ]] && systemctl enable --now slowdns >/dev/null 2>&1 || true
netfilter-persistent save >/dev/null 2>&1 || true
echo "[+] Update selesai. Ketik: menu"
