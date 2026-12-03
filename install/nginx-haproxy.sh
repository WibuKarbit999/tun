#!/usr/bin/env bash
set -euo pipefail

cp "${REPO_DIR}/sshws/ssh-ws" /usr/local/bin/ssh-ws
chmod +x /usr/local/bin/ssh-ws
cp "${REPO_DIR}/sshws/ssh-ws.service" /etc/systemd/system/ssh-ws.service
systemctl daemon-reload
systemctl enable --now ssh-ws

if [[ ! -x /root/.acme.sh/acme.sh ]]; then
    curl -fsSL https://get.acme.sh | sh > /dev/null 2>&1 || true
fi
[[ -x /root/.acme.sh/acme.sh ]] && /root/.acme.sh/acme.sh --set-default-ca --server letsencrypt > /dev/null 2>&1 || true

mkdir -p /etc/nginx/ssl /etc/haproxy /var/www/html /var/www/backup
chmod 711 /var/www/backup
DOMAIN="yourdomain.com"
[[ -n "${INSTALL_DOMAIN:-}" ]] && DOMAIN="$INSTALL_DOMAIN"
LE_DIR=$(find /etc/letsencrypt/live -maxdepth 1 -mindepth 1 -type d 2>/dev/null | head -n1 || true)
if [[ -z "${INSTALL_DOMAIN:-}" && -f /etc/haproxy/fullchain.pem && -f /etc/haproxy/privkey.pem ]]; then
    cat /etc/haproxy/fullchain.pem /etc/haproxy/privkey.pem > /etc/haproxy/hap.pem
    ACME_DOMAIN=$(openssl x509 -in /etc/haproxy/fullchain.pem -noout -subject 2>/dev/null | sed -n 's/.*CN *= *\([^,\/]*\).*/\1/p')
    [[ -n "$ACME_DOMAIN" ]] && DOMAIN="$ACME_DOMAIN"
elif [[ -z "${INSTALL_DOMAIN:-}" && -n "$LE_DIR" && -f "$LE_DIR/fullchain.pem" && -f "$LE_DIR/privkey.pem" ]]; then
    DOMAIN=$(basename "$LE_DIR")
    cp "$LE_DIR/fullchain.pem" /etc/haproxy/fullchain.pem
    cp "$LE_DIR/privkey.pem" /etc/haproxy/privkey.pem
    cat /etc/haproxy/fullchain.pem /etc/haproxy/privkey.pem > /etc/haproxy/hap.pem
else
    openssl req -x509 -nodes -days 3650 -newkey rsa:2048 \
        -keyout /etc/nginx/ssl/server.key \
        -out /etc/nginx/ssl/server.crt \
        -subj "/C=ID/ST=Jakarta/L=Jakarta/O=VPN/CN=${DOMAIN}" > /dev/null 2>&1
    cat /etc/nginx/ssl/server.crt /etc/nginx/ssl/server.key > /etc/haproxy/hap.pem
fi
chmod 600 /etc/haproxy/hap.pem

sed "s/__DOMAIN__/${DOMAIN}/g" "${REPO_DIR}/config/nginx-tunneling.conf" > /etc/nginx/sites-available/tunneling
ln -sf /etc/nginx/sites-available/tunneling /etc/nginx/sites-enabled/tunneling
rm -f /etc/nginx/sites-enabled/default
# Kompatibilitas Nginx < 1.25.1 (Ubuntu 20.04/22.04, Debian 11/12): 'http2 on;' -> 'listen ... http2'
NGX_ERR=$(nginx -t 2>&1 || true)
if grep -qi 'unknown directive "http2"' <<< "$NGX_ERR"; then
    sed -i 's|listen 127\.0\.0\.1:8444 proxy_protocol;|listen 127.0.0.1:8444 http2 proxy_protocol;|; /^[[:space:]]*http2 on;/d' /etc/nginx/sites-available/tunneling
fi
nginx -t
systemctl enable nginx && systemctl restart nginx

# Jika domain diberikan saat install, langsung terbitkan SSL Let's Encrypt via acme.sh
if [[ -n "${INSTALL_DOMAIN:-}" && "$INSTALL_DOMAIN" != "yourdomain.com" && -x /root/.acme.sh/acme.sh ]]; then
    if /root/.acme.sh/acme.sh --issue --server letsencrypt -d "$INSTALL_DOMAIN" -w /var/www/html --force >/dev/null 2>&1; then
        /root/.acme.sh/acme.sh --install-cert -d "$INSTALL_DOMAIN" \
            --fullchain-file /etc/haproxy/fullchain.pem \
            --key-file /etc/haproxy/privkey.pem \
            --reloadcmd "cat /etc/haproxy/fullchain.pem /etc/haproxy/privkey.pem > /etc/haproxy/hap.pem && chmod 600 /etc/haproxy/hap.pem && (systemctl reload haproxy 2>/dev/null || systemctl restart haproxy)" >/dev/null 2>&1 || true
        [[ -f /etc/haproxy/fullchain.pem && -f /etc/haproxy/privkey.pem ]] && \
            cat /etc/haproxy/fullchain.pem /etc/haproxy/privkey.pem > /etc/haproxy/hap.pem && chmod 600 /etc/haproxy/hap.pem
    else
        echo "[!] SSL otomatis untuk ${INSTALL_DOMAIN} gagal (cek DNS/port 80); sementara memakai self-signed."
    fi
fi

cp "${REPO_DIR}/config/haproxy.cfg" /etc/haproxy/haproxy.cfg
haproxy -c -f /etc/haproxy/haproxy.cfg
systemctl enable haproxy && systemctl restart haproxy
