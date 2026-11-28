#!/usr/bin/env bash
# =========================================================================
# OPEN MULTI-PROTOCOL TUNNELING SUITE (NO LICENSE / 100% BEBAS KUNCI IP)
# Mendukung: SSH-WS, Dropbear, BadVPN, OpenVPN, WireGuard, Nginx TLS,
#            Xray (VLESS/VMess/Trojan/Shadowsocks)
# OS Target: Ubuntu 20.04/22.04/24.04 | Debian 11/12
# =========================================================================

set -e

GREEN='\033[0;32m'
CYAN='\033[0;36m'
YELLOW='\033[0;33m'
RED='\033[0;31m'
NC='\033[0m'

[[ $EUID -ne 0 ]] && echo -e "${RED}Wajib dijalankan sebagai root!${NC}" && exit 1

MY_IP=$(curl -s4 icanhazip.com || curl -s4 ifconfig.me)
DEFAULT_IFACE=$(ip route show default | awk '{print $5}' | head -n1)

clear
echo -e "${CYAN}====================================================${NC}"
echo -e "${GREEN}    AUTOSCRIPT TUNNELING SERVER (CLEAN / UNLOCKED)   ${NC}"
echo -e "${CYAN}====================================================${NC}"
echo -e "IP Server Anda : ${YELLOW}${MY_IP}${NC}"
echo ""

# ===========================================================
# 1. Update OS & BBR Optimization
# ===========================================================
echo -e "${YELLOW}[1/7] Optimasi Kernel & TCP BBR...${NC}"
cat <<EOF > /etc/sysctl.d/99-tunnel.conf
net.ipv4.ip_forward=1
net.core.default_qdisc=fq
net.ipv4.tcp_congestion_control=bbr
EOF
sysctl --system > /dev/null 2>&1

# ===========================================================
# 2. Install Paket Pendukung
# ===========================================================
echo -e "${YELLOW}[2/7] Menginstall paket dependencies...${NC}"
apt update -y
DEBIAN_FRONTEND=noninteractive apt install -y curl wget git openvpn \
    wireguard qrencode jq socat vnstat netfilter-persistent iptables-persistent \
    cmake build-essential easy-rsa nginx haproxy openssl cron
systemctl enable --now vnstat > /dev/null 2>&1 || true

# ===========================================================
# 3. Setup OpenSSH Multi-Port (22, 109, 143, 442) + Banner & Legacy KEX
# ===========================================================
echo -e "${YELLOW}[3/8] Mengonfigurasi OpenSSH (22/109/143/442) & SSH Banner...${NC}"
grep -qx '/bin/false' /etc/shells || echo '/bin/false' >> /etc/shells
cat <<'BANNER' > /etc/issue.net
================================================
   PREMIUM TUNNELING SERVER - SELAMAT MENIKMATI
================================================
BANNER
cat <<'SSHCFG' > /etc/ssh/sshd_config.d/99-tunnel.conf
Port 22
Port 109
Port 143
Port 442
Banner /etc/issue.net
AllowTcpForwarding yes
GatewayPorts yes
ClientAliveInterval 60
ClientAliveCountMax 3
KexAlgorithms +diffie-hellman-group14-sha1,diffie-hellman-group1-sha1,diffie-hellman-group-exchange-sha1,diffie-hellman-group-exchange-sha256
HostKeyAlgorithms +ssh-rsa
PubkeyAcceptedAlgorithms +ssh-rsa
Ciphers +aes128-cbc,aes192-cbc,aes256-cbc,3des-cbc
MACs +hmac-sha1,hmac-sha1-96
SSHCFG
sshd -t && systemctl restart ssh

# ===========================================================
# 4. Setup BadVPN udpgw (Support Game Online UDP)
# ===========================================================
echo -e "${YELLOW}[4/7] Mengompilasi BadVPN udpgw (Port 7100, 7200, 7300)...${NC}"
if [ ! -f /usr/local/bin/badvpn-udpgw ]; then
    cd /tmp
    git clone https://github.com/ambrop72/badvpn.git
    cd badvpn && mkdir build && cd build
    cmake .. -DBUILD_NOTHING_BY_DEFAULT=1 -DBUILD_UDPGW=1 > /dev/null
    make install > /dev/null
    cd /tmp && rm -rf badvpn
fi

for PORT in 7100 7200 7300; do
cat <<EOF > /etc/systemd/system/badvpn-${PORT}.service
[Unit]
Description=BadVPN UDP Gateway Port ${PORT}
After=network.target

[Service]
ExecStart=/usr/local/bin/badvpn-udpgw --listen-addr 127.0.0.1:${PORT} --max-clients 1000 --max-connections-for-client 100
Restart=always

[Install]
WantedBy=multi-user.target
EOF
systemctl enable --now badvpn-${PORT} > /dev/null 2>&1
done

# ===========================================================
# 5. Setup WebSocket Proxy (ssh-ws :2082), Nginx (:80 & :8443), HAProxy (:443 TLS)
#    Port 443 didemux oleh HAProxy: SSH Direct SSL → OpenSSH :143, HTTP/WS → Nginx :8443
#    Ganti "yourdomain.com" setelah install dengan: menu → [9]
# ===========================================================
echo -e "${YELLOW}[5/8] Mengonfigurasi ssh-ws (socat+Bash Enhanced), Nginx (:80/:8443) & HAProxy (:443 TLS)...${NC}"

cat <<'SSHWS' > /usr/local/bin/ssh-ws
#!/usr/bin/env bash
WS_KEY=""
while IFS= read -r -t 10 line; do
    line="${line%$'\r'}"
    [[ -z "$line" ]] && break
    if [[ "${line,,}" == sec-websocket-key:* ]]; then
        WS_KEY="${line#*:}"
        WS_KEY="${WS_KEY#"${WS_KEY%%[![:space:]]*}"}"
        WS_KEY="${WS_KEY%"${WS_KEY##*[![:space:]]}"}"
    fi
done

if [[ -n "$WS_KEY" ]]; then
    ACCEPT=$(printf '%s' "${WS_KEY}258EAFA5-E914-47DA-95CA-C5AB0DC85B11" | openssl dgst -sha1 -binary | base64)
    printf 'HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: %s\r\n\r\n' "$ACCEPT"
else
    printf 'HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n\r\n'
fi

exec 3<>/dev/tcp/127.0.0.1/143 || exit 1
IFS= read -r -t 5 srv_banner <&3 || exit 1
printf '%s\n' "$srv_banner"

first_ssh=""
for _ in $(seq 1 20); do
    IFS= read -r -t 10 cli_line || exit 0
    if [[ "$cli_line" == SSH-* ]]; then
        first_ssh="$cli_line"
        break
    fi
done
[[ -z "$first_ssh" ]] && exit 0
printf '%s\n' "$first_ssh" >&3

exec /usr/bin/socat -T 300 STDIO FD:3
SSHWS
chmod +x /usr/local/bin/ssh-ws

cat <<EOF > /etc/systemd/system/ssh-ws.service
[Unit]
Description=SSH WebSocket Enhanced Proxy (socat + Bash on 127.0.0.1:2082)
After=network.target

[Service]
ExecStart=/usr/bin/socat TCP-LISTEN:2082,bind=127.0.0.1,reuseaddr,fork EXEC:/usr/local/bin/ssh-ws
Restart=always

[Install]
WantedBy=multi-user.target
EOF
systemctl daemon-reload
systemctl enable --now ssh-ws

# Install acme.sh (100% pure shell, tanpa Python) dengan default CA Let's Encrypt
if [[ ! -x /root/.acme.sh/acme.sh ]]; then
    curl -fsSL https://get.acme.sh | sh -s email=admin@localhost > /dev/null 2>&1 || true
fi
[[ -x /root/.acme.sh/acme.sh ]] && /root/.acme.sh/acme.sh --set-default-ca --server letsencrypt > /dev/null 2>&1 || true

# Gunakan sertifikat yang sudah ada jika tersedia, fallback ke self-signed
mkdir -p /etc/nginx/ssl /etc/haproxy /var/www/html
DOMAIN="yourdomain.com"
LE_DIR=$(find /etc/letsencrypt/live -maxdepth 1 -mindepth 1 -type d 2>/dev/null | head -n1)
if [[ -f /etc/haproxy/fullchain.pem && -f /etc/haproxy/privkey.pem ]]; then
    cat /etc/haproxy/fullchain.pem /etc/haproxy/privkey.pem > /etc/haproxy/hap.pem
    ACME_DOMAIN=$(openssl x509 -in /etc/haproxy/fullchain.pem -noout -subject 2>/dev/null | sed -n 's/.*CN *= *\([^,\/]*\).*/\1/p')
    [[ -n "$ACME_DOMAIN" ]] && DOMAIN="$ACME_DOMAIN"
elif [[ -n "$LE_DIR" && -f "$LE_DIR/fullchain.pem" && -f "$LE_DIR/privkey.pem" ]]; then
    DOMAIN=$(basename "$LE_DIR")
    cp "$LE_DIR/fullchain.pem" /etc/haproxy/fullchain.pem
    cp "$LE_DIR/privkey.pem" /etc/haproxy/privkey.pem
    cat /etc/haproxy/fullchain.pem /etc/haproxy/privkey.pem > /etc/haproxy/hap.pem
else
    openssl req -x509 -nodes -days 3650 -newkey rsa:2048 \
        -keyout /etc/nginx/ssl/server.key \
        -out /etc/nginx/ssl/server.crt \
        -subj "/C=ID/ST=Jakarta/L=Jakarta/O=VPN/CN=yourdomain.com" > /dev/null 2>&1
    cat /etc/nginx/ssl/server.crt /etc/nginx/ssl/server.key > /etc/haproxy/hap.pem
fi
chmod 600 /etc/haproxy/hap.pem

cat > /etc/nginx/sites-available/tunneling << NGINXEOF
server {
    listen 80;
    listen [::]:80;
    server_name ${DOMAIN} _;

    location /.well-known/acme-challenge/ { root /var/www/html; }

    location /ssh-ws {
        proxy_pass http://127.0.0.1:2082;
        proxy_http_version 1.1;
        proxy_set_header Upgrade \$http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$remote_addr;
        proxy_read_timeout 86400s;
    }
    location = /vless {
        proxy_pass http://127.0.0.1:10086;
        proxy_http_version 1.1;
        proxy_set_header Upgrade \$http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$remote_addr;
        proxy_read_timeout 86400s;
    }
    location = /vmess {
        proxy_pass http://127.0.0.1:10087;
        proxy_http_version 1.1;
        proxy_set_header Upgrade \$http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$remote_addr;
        proxy_read_timeout 86400s;
    }
    location = /trojan {
        proxy_pass http://127.0.0.1:10088;
        proxy_http_version 1.1;
        proxy_set_header Upgrade \$http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$remote_addr;
        proxy_read_timeout 86400s;
    }
    location /vless-hu {
        proxy_pass http://127.0.0.1:10093;
        proxy_http_version 1.1;
        proxy_set_header Upgrade \$http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$remote_addr;
        proxy_read_timeout 86400s;
    }
    location /vmess-hu {
        proxy_pass http://127.0.0.1:10094;
        proxy_http_version 1.1;
        proxy_set_header Upgrade \$http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$remote_addr;
        proxy_read_timeout 86400s;
    }
    location /trojan-hu {
        proxy_pass http://127.0.0.1:10095;
        proxy_http_version 1.1;
        proxy_set_header Upgrade \$http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$remote_addr;
        proxy_read_timeout 86400s;
    }
    location ^~ /vless-xhttp {
        proxy_pass http://127.0.0.1:10096;
        proxy_http_version 1.1;
        proxy_buffering off;
        proxy_request_buffering off;
        client_max_body_size 0;
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$remote_addr;
        proxy_read_timeout 86400s;
    }
    location ^~ /vmess-xhttp {
        proxy_pass http://127.0.0.1:10097;
        proxy_http_version 1.1;
        proxy_buffering off;
        proxy_request_buffering off;
        client_max_body_size 0;
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$remote_addr;
        proxy_read_timeout 86400s;
    }
    location ^~ /trojan-xhttp {
        proxy_pass http://127.0.0.1:10098;
        proxy_http_version 1.1;
        proxy_buffering off;
        proxy_request_buffering off;
        client_max_body_size 0;
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$remote_addr;
        proxy_read_timeout 86400s;
    }
    location / {
        default_type text/html;
        if (\$http_upgrade !~* "websocket") { return 200 '<html><body><h2>Welcome</h2></body></html>'; }
        proxy_pass http://127.0.0.1:2082;
        proxy_http_version 1.1;
        proxy_set_header Upgrade \$http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$remote_addr;
        proxy_read_timeout 86400s;
    }
}

server {
    listen 127.0.0.1:8443 proxy_protocol;
    server_name ${DOMAIN} _;
    set_real_ip_from 127.0.0.1;
    real_ip_header proxy_protocol;

    location /ssh-ws {
        proxy_pass http://127.0.0.1:2082;
        proxy_http_version 1.1;
        proxy_set_header Upgrade \$http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$remote_addr;
        proxy_read_timeout 86400s;
    }
    location = /vless {
        proxy_pass http://127.0.0.1:10086;
        proxy_http_version 1.1;
        proxy_set_header Upgrade \$http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$remote_addr;
        proxy_read_timeout 86400s;
    }
    location = /vmess {
        proxy_pass http://127.0.0.1:10087;
        proxy_http_version 1.1;
        proxy_set_header Upgrade \$http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$remote_addr;
        proxy_read_timeout 86400s;
    }
    location = /trojan {
        proxy_pass http://127.0.0.1:10088;
        proxy_http_version 1.1;
        proxy_set_header Upgrade \$http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$remote_addr;
        proxy_read_timeout 86400s;
    }
    location /vless-hu {
        proxy_pass http://127.0.0.1:10093;
        proxy_http_version 1.1;
        proxy_set_header Upgrade \$http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$remote_addr;
        proxy_read_timeout 86400s;
    }
    location /vmess-hu {
        proxy_pass http://127.0.0.1:10094;
        proxy_http_version 1.1;
        proxy_set_header Upgrade \$http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$remote_addr;
        proxy_read_timeout 86400s;
    }
    location /trojan-hu {
        proxy_pass http://127.0.0.1:10095;
        proxy_http_version 1.1;
        proxy_set_header Upgrade \$http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$remote_addr;
        proxy_read_timeout 86400s;
    }
    location ^~ /vless-xhttp {
        proxy_pass http://127.0.0.1:10096;
        proxy_http_version 1.1;
        proxy_buffering off;
        proxy_request_buffering off;
        client_max_body_size 0;
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$remote_addr;
        proxy_read_timeout 86400s;
    }
    location ^~ /vmess-xhttp {
        proxy_pass http://127.0.0.1:10097;
        proxy_http_version 1.1;
        proxy_buffering off;
        proxy_request_buffering off;
        client_max_body_size 0;
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$remote_addr;
        proxy_read_timeout 86400s;
    }
    location ^~ /trojan-xhttp {
        proxy_pass http://127.0.0.1:10098;
        proxy_http_version 1.1;
        proxy_buffering off;
        proxy_request_buffering off;
        client_max_body_size 0;
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$remote_addr;
        proxy_read_timeout 86400s;
    }
    location / {
        default_type text/html;
        if (\$http_upgrade !~* "websocket") { return 200 '<html><body><h2>Welcome</h2></body></html>'; }
        proxy_pass http://127.0.0.1:2082;
        proxy_http_version 1.1;
        proxy_set_header Upgrade \$http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$remote_addr;
        proxy_read_timeout 86400s;
    }
}

server {
    listen 127.0.0.1:8444 proxy_protocol;
    http2 on;
    server_name ${DOMAIN} _;
    set_real_ip_from 127.0.0.1;
    real_ip_header proxy_protocol;

    location ^~ /vless-grpc {
        grpc_pass grpc://127.0.0.1:10090;
        grpc_set_header X-Real-IP \$remote_addr;
        grpc_read_timeout 86400s;
        client_max_body_size 0;
    }
    location ^~ /vmess-grpc {
        grpc_pass grpc://127.0.0.1:10091;
        grpc_set_header X-Real-IP \$remote_addr;
        grpc_read_timeout 86400s;
        client_max_body_size 0;
    }
    location ^~ /trojan-grpc {
        grpc_pass grpc://127.0.0.1:10092;
        grpc_set_header X-Real-IP \$remote_addr;
        grpc_read_timeout 86400s;
        client_max_body_size 0;
    }
    location ^~ /vless-xhttp {
        proxy_pass http://127.0.0.1:10096;
        proxy_http_version 1.1;
        proxy_buffering off;
        proxy_request_buffering off;
        client_max_body_size 0;
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$remote_addr;
        proxy_read_timeout 86400s;
    }
    location ^~ /vmess-xhttp {
        proxy_pass http://127.0.0.1:10097;
        proxy_http_version 1.1;
        proxy_buffering off;
        proxy_request_buffering off;
        client_max_body_size 0;
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$remote_addr;
        proxy_read_timeout 86400s;
    }
    location ^~ /trojan-xhttp {
        proxy_pass http://127.0.0.1:10098;
        proxy_http_version 1.1;
        proxy_buffering off;
        proxy_request_buffering off;
        client_max_body_size 0;
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$remote_addr;
        proxy_read_timeout 86400s;
    }
    location / {
        default_type text/html;
        return 200 '<html><body><h2>Welcome</h2></body></html>';
    }
}
NGINXEOF

ln -sf /etc/nginx/sites-available/tunneling /etc/nginx/sites-enabled/tunneling
rm -f /etc/nginx/sites-enabled/default
systemctl enable nginx && systemctl restart nginx

cat > /etc/haproxy/haproxy.cfg << 'HAPCFG'
global
    log /dev/log local0
    log /dev/log local1 notice
    chroot /var/lib/haproxy
    stats socket /run/haproxy/admin.sock mode 660 level admin
    stats timeout 30s
    user haproxy
    group haproxy
    daemon
    maxconn 4096
    tune.ssl.default-dh-param 2048
    ssl-default-bind-options no-sslv3 no-tlsv10 no-tlsv11

defaults
    log     global
    mode    tcp
    option  dontlognull
    timeout connect 5s
    timeout client  3600s
    timeout server  3600s
    timeout tunnel  3600s

frontend ft_tls_443
    bind 0.0.0.0:443 ssl crt /etc/haproxy/hap.pem alpn h2,http/1.1
    bind [::]:443 ssl crt /etc/haproxy/hap.pem alpn h2,http/1.1
    mode tcp
    tcp-request inspect-delay 2s
    acl is_h2   ssl_fc_alpn -i h2
    acl is_http req.proto_http
    acl is_ssh  payload(0,4) -m str SSH-
    tcp-request content accept if is_h2
    tcp-request content accept if is_http
    tcp-request content accept if is_ssh
    use_backend bk_nginx_h2 if is_h2
    use_backend bk_nginx_http if is_http
    default_backend bk_dropbear_ssh

backend bk_nginx_http
    mode tcp
    server nginx_local 127.0.0.1:8443 send-proxy-v2

backend bk_nginx_h2
    mode tcp
    server nginx_h2 127.0.0.1:8444 send-proxy-v2

backend bk_dropbear_ssh
    mode tcp
    server dropbear_local 127.0.0.1:143
HAPCFG
systemctl enable haproxy && systemctl restart haproxy

# ===========================================================
# 6. Setup WireGuard Server (Port 51820)
# ===========================================================
echo -e "${YELLOW}[6/8] Mengonfigurasi WireGuard (Port 51820/UDP)...${NC}"
mkdir -p /etc/wireguard
cd /etc/wireguard
umask 077
if [ ! -f server_private.key ]; then
    wg genkey | tee server_private.key | wg pubkey > server_public.key
fi
SERVER_PRIV=$(cat server_private.key)

cat <<EOF > /etc/wireguard/wg0.conf
[Interface]
Address = 10.8.0.1/24
ListenPort = 51820
PrivateKey = $SERVER_PRIV
PostUp   = iptables -A FORWARD -i wg0 -j ACCEPT; iptables -t nat -A POSTROUTING -o $DEFAULT_IFACE -j MASQUERADE
PostDown = iptables -D FORWARD -i wg0 -j ACCEPT; iptables -t nat -D POSTROUTING -o $DEFAULT_IFACE -j MASQUERADE
EOF
systemctl enable --now wg-quick@wg0

# ===========================================================
# 7. Setup OpenVPN Server (Port 1194/UDP)
# ===========================================================
echo -e "${YELLOW}[7/8] Mengonfigurasi OpenVPN (Port 1194/UDP)...${NC}"
mkdir -p /etc/openvpn/easy-rsa /var/log/openvpn
cp -r /usr/share/easy-rsa/* /etc/openvpn/easy-rsa/
cd /etc/openvpn/easy-rsa
./easyrsa init-pki 2>/dev/null
printf "set_var EASYRSA_BATCH 1\nset_var EASYRSA_REQ_CN vpnserver\n" >> vars
./easyrsa --batch build-ca nopass 2>/dev/null
./easyrsa --batch build-server-full server nopass 2>/dev/null
./easyrsa gen-dh 2>/dev/null
openvpn --genkey secret /etc/openvpn/ta.key 2>/dev/null
mkdir -p /etc/openvpn/server
cp pki/ca.crt pki/issued/server.crt pki/private/server.key pki/dh.pem /etc/openvpn/server/
cp /etc/openvpn/ta.key /etc/openvpn/server/

OVPN_IFACE=$(ip route show default | awk '{print $5}' | head -n1)
cat > /etc/openvpn/server.conf << EOF
port 1194
proto udp
dev tun
ca   /etc/openvpn/server/ca.crt
cert /etc/openvpn/server/server.crt
key  /etc/openvpn/server/server.key
dh   /etc/openvpn/server/dh.pem
tls-auth /etc/openvpn/server/ta.key 0
server 10.9.0.0 255.255.255.0
ifconfig-pool-persist /var/log/openvpn/ipp.txt
push "redirect-gateway def1 bypass-dhcp"
push "dhcp-option DNS 1.1.1.1"
push "dhcp-option DNS 8.8.8.8"
keepalive 10 120
cipher AES-256-CBC
user nobody
group nogroup
persist-key
persist-tun
status /var/log/openvpn/openvpn-status.log
verb 3
plugin /usr/lib/openvpn/openvpn-plugin-auth-pam.so login
verify-client-cert none
username-as-common-name
EOF
iptables -t nat -A POSTROUTING -s 10.9.0.0/24 -o $OVPN_IFACE -j MASQUERADE 2>/dev/null || true
systemctl enable --now openvpn@server > /dev/null 2>&1

OVPN_HOST="$DOMAIN"
[[ "$OVPN_HOST" == "yourdomain.com" || -z "$OVPN_HOST" ]] && OVPN_HOST="$MY_IP"
cat > /root/client-udp-1194.ovpn << OVPNEOF
client
dev tun
proto udp
remote $OVPN_HOST 1194
resolv-retry infinite
nobind
persist-key
persist-tun
auth-user-pass
cipher AES-256-CBC
remote-cert-tls server
key-direction 1
verb 3
<ca>
$(cat /etc/openvpn/server/ca.crt)
</ca>
<tls-auth>
$(cat /etc/openvpn/server/ta.key)
</tls-auth>
OVPNEOF

# ===========================================================
# 7. Setup Xray-Core (VLESS + VMess + Trojan + Shadowsocks via WS)
# ===========================================================
echo -e "${YELLOW}[8/8] Menginstall Xray-Core (VLESS/VMess/Trojan/Shadowsocks)...${NC}"
bash -c "$(curl -L https://github.com/XTLS/Xray-install/raw/main/install-release.sh)" @ install > /dev/null 2>&1

DEFAULT_UUID=$(xray uuid)
SS_PASS=$(cat /proc/sys/kernel/random/uuid | tr -d '-' | head -c 16)
cat <<EOF > /usr/local/etc/xray/config.json
{
  "log": { "loglevel": "none" },
  "stats": {},
  "api": {
    "tag": "api",
    "services": ["StatsService", "HandlerService"]
  },
  "policy": {
    "levels": {
      "0": {
        "statsUserUplink": true,
        "statsUserDownlink": true,
        "statsUserOnline": true
      }
    },
    "system": {
      "statsInboundUplink": true,
      "statsInboundDownlink": true
    }
  },
  "routing": {
    "rules": [
      { "type": "field", "inboundTag": ["api"], "outboundTag": "api" }
    ]
  },
  "inbounds": [
    { "port": 10086, "listen": "127.0.0.1", "protocol": "vless", "settings": { "clients": [{ "id": "$DEFAULT_UUID", "level": 0, "email": "vless_default" }], "decryption": "none" }, "streamSettings": { "network": "ws", "wsSettings": { "path": "/vless" } }, "tag": "vless-ws" },
    { "port": 10087, "listen": "127.0.0.1", "protocol": "vmess", "settings": { "clients": [{ "id": "$DEFAULT_UUID", "alterId": 0, "email": "vmess_default" }] }, "streamSettings": { "network": "ws", "wsSettings": { "path": "/vmess" } }, "tag": "vmess-ws" },
    { "port": 10088, "listen": "127.0.0.1", "protocol": "trojan", "settings": { "clients": [{ "password": "$DEFAULT_UUID", "level": 0, "email": "trojan_default" }] }, "streamSettings": { "network": "ws", "wsSettings": { "path": "/trojan" } }, "tag": "trojan-ws" },
    { "port": 10090, "listen": "127.0.0.1", "protocol": "vless", "settings": { "clients": [{ "id": "$DEFAULT_UUID", "level": 0, "email": "vless_default" }], "decryption": "none" }, "streamSettings": { "network": "grpc", "grpcSettings": { "serviceName": "vless-grpc" } }, "tag": "vless-grpc" },
    { "port": 10091, "listen": "127.0.0.1", "protocol": "vmess", "settings": { "clients": [{ "id": "$DEFAULT_UUID", "alterId": 0, "email": "vmess_default" }] }, "streamSettings": { "network": "grpc", "grpcSettings": { "serviceName": "vmess-grpc" } }, "tag": "vmess-grpc" },
    { "port": 10092, "listen": "127.0.0.1", "protocol": "trojan", "settings": { "clients": [{ "password": "$DEFAULT_UUID", "level": 0, "email": "trojan_default" }] }, "streamSettings": { "network": "grpc", "grpcSettings": { "serviceName": "trojan-grpc" } }, "tag": "trojan-grpc" },
    { "port": 10093, "listen": "127.0.0.1", "protocol": "vless", "settings": { "clients": [{ "id": "$DEFAULT_UUID", "level": 0, "email": "vless_default" }], "decryption": "none" }, "streamSettings": { "network": "httpupgrade", "httpupgradeSettings": { "path": "/vless-hu" } }, "tag": "vless-hu" },
    { "port": 10094, "listen": "127.0.0.1", "protocol": "vmess", "settings": { "clients": [{ "id": "$DEFAULT_UUID", "alterId": 0, "email": "vmess_default" }] }, "streamSettings": { "network": "httpupgrade", "httpupgradeSettings": { "path": "/vmess-hu" } }, "tag": "vmess-hu" },
    { "port": 10095, "listen": "127.0.0.1", "protocol": "trojan", "settings": { "clients": [{ "password": "$DEFAULT_UUID", "level": 0, "email": "trojan_default" }] }, "streamSettings": { "network": "httpupgrade", "httpupgradeSettings": { "path": "/trojan-hu" } }, "tag": "trojan-hu" },
    { "port": 10096, "listen": "127.0.0.1", "protocol": "vless", "settings": { "clients": [{ "id": "$DEFAULT_UUID", "level": 0, "email": "vless_default" }], "decryption": "none" }, "streamSettings": { "network": "xhttp", "xhttpSettings": { "path": "/vless-xhttp", "mode": "auto" } }, "tag": "vless-xhttp" },
    { "port": 10097, "listen": "127.0.0.1", "protocol": "vmess", "settings": { "clients": [{ "id": "$DEFAULT_UUID", "alterId": 0, "email": "vmess_default" }] }, "streamSettings": { "network": "xhttp", "xhttpSettings": { "path": "/vmess-xhttp", "mode": "auto" } }, "tag": "vmess-xhttp" },
    { "port": 10098, "listen": "127.0.0.1", "protocol": "trojan", "settings": { "clients": [{ "password": "$DEFAULT_UUID", "level": 0, "email": "trojan_default" }] }, "streamSettings": { "network": "xhttp", "xhttpSettings": { "path": "/trojan-xhttp", "mode": "auto" } }, "tag": "trojan-xhttp" },
    { "port": 8388, "listen": "0.0.0.0", "protocol": "shadowsocks", "settings": { "clients": [{ "password": "$SS_PASS", "method": "chacha20-ietf-poly1305" }], "network": "tcp,udp" }, "tag": "shadowsocks" },
    { "listen": "127.0.0.1", "port": 10085, "protocol": "dokodemo-door", "settings": { "address": "127.0.0.1" }, "tag": "api" }
  ],
  "outbounds": [{ "protocol": "freedom", "tag": "direct" }]
}
EOF
mkdir -p /etc/systemd/system/xray.service.d
cat <<'EOF' > /etc/systemd/system/xray.service.d/20-ratelimit.conf
[Unit]
StartLimitIntervalSec=0
EOF
systemctl daemon-reload
systemctl reset-failed xray 2>/dev/null || true; systemctl restart xray

# ===========================================================
# Simpan iptables rules
# ===========================================================
netfilter-persistent save > /dev/null 2>&1 || true

# ===========================================================
# Setup Tunneling State & Managers (Pure Bash — Zero Python)
# ===========================================================
mkdir -p /etc/tunnel/usage
if [[ ! -f /etc/tunnel/config.conf ]]; then
ISP_VAL=$(curl -s4 --max-time 4 https://ipinfo.io/org 2>/dev/null | sed 's/^AS[0-9]* //' || true)
cat <<CONFEOF > /etc/tunnel/config.conf
CLIENT_NAME="wibukarbit"
THEME="blue"
LIMIT_IP_ENABLED=1
LIMIT_QUOTA_ENABLED=1
AUTO_KILL_LOCK=0
ISP_CACHE="${ISP_VAL}"
CONFEOF
fi
touch /etc/tunnel/ssh-accounts.db /usr/local/etc/xray/accounts.db

cat <<'SSHMGR' > /usr/local/bin/ssh-mgr
#!/usr/bin/env bash
set -euo pipefail

DB_PATH="/etc/tunnel/ssh-accounts.db"
USAGE_DIR="/etc/tunnel/usage"
NGINX_CONF="/etc/nginx/sites-available/tunneling"

mkdir -p /etc/tunnel "$USAGE_DIR"
touch "$DB_PATH"

get_host() {
    local domain=""
    if [[ -f "$NGINX_CONF" ]]; then
        domain=$(grep -oP 'server_name\s+\K[^;\s_]+' "$NGINX_CONF" 2>/dev/null | head -n1 || true)
    fi
    if [[ -n "$domain" && "$domain" != "yourdomain.com" ]]; then
        echo "$domain"
        return
    fi
    curl -s4 --max-time 5 icanhazip.com 2>/dev/null || echo "127.0.0.1"
}

get_ip() {
    curl -s4 --max-time 5 icanhazip.com 2>/dev/null || echo "127.0.0.1"
}

fmt_bytes_gb() {
    awk -v bytes="${1:-0}" 'BEGIN { printf "%.2f", bytes / 1073741824 }'
}

get_usage_bytes() {
    local f="${USAGE_DIR}/ssh_${1}.bytes"
    [[ -f "$f" ]] && cat "$f" 2>/dev/null || echo 0
}

flush_ssh_counters() {
    local u bytes uf prev
    if iptables -L TUNNEL_QUOTA -n >/dev/null 2>&1; then
        while read -r u bytes; do
            [[ -z "$u" || -z "$bytes" || "$bytes" -eq 0 ]] && continue
            uf="${USAGE_DIR}/ssh_${u}.bytes"
            prev=0
            [[ -f "$uf" ]] && prev=$(cat "$uf" 2>/dev/null || echo 0)
            echo $((prev + bytes)) > "$uf"
        done < <(iptables -L TUNNEL_QUOTA -vnx -Z 2>/dev/null | awk '/\/\* quota:/ { b=$2; for(i=1;i<=NF;i++) if($i ~ /^quota:/){ u=$i; sub(/^quota:/,"",u); print u, b } }')
    fi
}

cmd_sync_iptables() {
    local user _ exp lip qgb st uid
    iptables -N TUNNEL_QUOTA 2>/dev/null || true
    iptables -C OUTPUT -j TUNNEL_QUOTA 2>/dev/null || iptables -I OUTPUT 1 -j TUNNEL_QUOTA
    flush_ssh_counters
    iptables -F TUNNEL_QUOTA
    while IFS='|' read -r user _ exp lip qgb st; do
        [[ -z "$user" ]] && continue
        if [[ "${st:-ACTIVE}" == "ACTIVE" && "${qgb:-0}" -gt 0 ]]; then
            uid=$(id -u "$user" 2>/dev/null || true)
            if [[ -n "$uid" ]]; then
                iptables -A TUNNEL_QUOTA -m owner --uid-owner "$uid" -m comment --comment "quota:${user}"
            fi
        fi
    done < "$DB_PATH"
}

print_detail() {
    local user="$1" pass="$2" dur="$3" exp_str="$4" lip="$5" qgb="$6" st="$7"
    local ip domain lip_lbl q_lbl used_gb
    ip=$(get_ip)
    domain=$(get_host)
    used_gb=$(fmt_bytes_gb "$(get_usage_bytes "$user")")
    lip_lbl=$([[ "$lip" -eq 0 ]] && echo "Unlimited" || echo "${lip} IP")
    q_lbl=$([[ "$qgb" -eq 0 ]] && echo "${used_gb} GB / Unlimited" || echo "${used_gb} GB / ${qgb} GB")

    echo "=========================================================="
    echo "     DETAIL AKUN SSH / WS / SSL / OPENVPN"
    echo "=========================================================="
    echo "  Host/IP      : ${ip}"
    echo "  Domain       : ${domain}"
    echo "  Username     : ${user}"
    echo "  Password     : ${pass}"
    echo "  Status       : ${st}"
    echo "  Limit IP     : ${lip_lbl}"
    echo "  Limit Kuota  : ${q_lbl}"
    echo "  Durasi       : ${dur}"
    echo "  Expired      : ${exp_str}"
    echo "----------------------------------------------------------"
    echo "  Port OpenSSH : 22 | 109 | 143 | 442"
    echo "  SSH SSL      : ${domain}:443 (Direct SSL/TLS)"
    echo "  SSH-WS HTTP  : ws://${domain}:80/ssh-ws (atau /)"
    echo "  SSH-WS SSL   : wss://${domain}:443/ssh-ws (atau /)"
    echo "  OpenVPN UDP  : ${domain}:1194 (/root/client-udp-1194.ovpn)"
    echo "  BadVPN UDP   : 7100 | 7200 | 7300"
    echo "=========================================================="
}

cmd_add() {
    local user="$1" pass="$2" val="$3" unit="$4" lip="${5:-0}" qgb="${6:-0}"
    [[ ! "$user" =~ ^[a-zA-Z0-9_-]+$ ]] && { echo "Username hanya boleh huruf, angka, _ dan -"; exit 1; }
    [[ ! "$val" =~ ^[0-9]+$ || "$val" -le 0 ]] && { echo "Durasi harus angka positif"; exit 1; }
    [[ ! "$lip" =~ ^[0-9]+$ ]] && lip=0
    [[ ! "$qgb" =~ ^[0-9]+$ ]] && qgb=0

    if id "$user" >/dev/null 2>&1 || grep -q "^${user}|" "$DB_PATH"; then
        echo "User '${user}' sudah ada!"
        exit 1
    fi

    local now exp exp_date_sys dur_lbl exp_str
    now=$(date +%s)
    if [[ "$unit" == "m" ]]; then
        exp=$((now + val * 60))
        exp_date_sys=$(date -d "+1 day" +"%Y-%m-%d")
        dur_lbl="${val} Menit (TRIAL)"
        exp_str=$(date -d "@${exp}" +"%Y-%m-%d %H:%M:%S")
    else
        exp=$((now + val * 86400))
        exp_date_sys=$(date -d "@${exp}" +"%Y-%m-%d")
        dur_lbl="${val} Hari"
        exp_str=$(date -d "@${exp}" +"%Y-%m-%d")
    fi

    useradd -e "$exp_date_sys" -s /bin/false -M "$user"
    echo "${user}:${pass}" | chpasswd
    echo 0 > "${USAGE_DIR}/ssh_${user}.bytes"
    echo "${user}|${pass}|${exp}|${lip}|${qgb}|ACTIVE" >> "$DB_PATH"
    cmd_sync_iptables

    if [[ "$unit" == "m" ]]; then
        systemd-run --on-active="${val}m" --unit="ssh-trial-${user}" /usr/local/bin/ssh-mgr del "$user" >/dev/null 2>&1 || true
    fi

    print_detail "$user" "$pass" "$dur_lbl" "$exp_str" "$lip" "$qgb" "ACTIVE"
}

cmd_del() {
    local user="$1"
    pkill -9 -u "$user" 2>/dev/null || true
    userdel -f "$user" 2>/dev/null || true
    rm -f "${USAGE_DIR}/ssh_${user}.bytes"
    local tmp_db
    tmp_db=$(mktemp)
    awk -F'|' -v u="$user" '$1 != u' "$DB_PATH" > "$tmp_db"
    mv "$tmp_db" "$DB_PATH"
    cmd_sync_iptables
    echo "[+] Akun SSH/OVPN '${user}' berhasil dihapus."
}

cmd_lock() {
    local user="$1" st="${2:-LOCKED}"
    if ! id "$user" >/dev/null 2>&1; then
        echo "[-] User '${user}' tidak ditemukan."
        exit 1
    fi
    passwd -l "$user" >/dev/null 2>&1 || true
    pkill -9 -u "$user" 2>/dev/null || true
    local tmp_db
    tmp_db=$(mktemp)
    awk -F'|' -v OFS='|' -v u="$user" -v s="$st" '{if($1==u) print $1,$2,$3,($4==""?0:$4),($5==""?0:$5),s; else print $0}' "$DB_PATH" > "$tmp_db"
    mv "$tmp_db" "$DB_PATH"
    cmd_sync_iptables
    echo "[+] Akun '${user}' dikunci (${st})."
}

cmd_unlock() {
    local user="$1"
    if ! id "$user" >/dev/null 2>&1; then
        echo "[-] User '${user}' tidak ditemukan."
        exit 1
    fi
    local cur_st
    cur_st=$(awk -F'|' -v u="$user" '$1==u {print $6; exit}' "$DB_PATH")
    [[ "$cur_st" == "LOCKED_QUOTA" ]] && echo 0 > "${USAGE_DIR}/ssh_${user}.bytes"
    passwd -u "$user" >/dev/null 2>&1 || true
    local tmp_db
    tmp_db=$(mktemp)
    awk -F'|' -v OFS='|' -v u="$user" '{if($1==u) print $1,$2,$3,($4==""?0:$4),($5==""?0:$5),"ACTIVE"; else print $0}' "$DB_PATH" > "$tmp_db"
    mv "$tmp_db" "$DB_PATH"
    cmd_sync_iptables
    echo "[+] Akun '${user}' dibuka kembali (ACTIVE)."
}

cmd_renew() {
    local user="$1" days="$2"
    [[ ! "$days" =~ ^[0-9]+$ || "$days" -le 0 ]] && { echo "Jumlah hari harus angka positif."; exit 1; }
    if ! id "$user" >/dev/null 2>&1; then
        echo "[-] User '${user}' tidak ditemukan."
        exit 1
    fi
    local row exp st now new_exp
    row=$(awk -F'|' -v u="$user" '$1==u {print; exit}' "$DB_PATH")
    IFS='|' read -r _ _ exp _ _ st <<< "$row"
    now=$(date +%s)
    [[ "${exp:-0}" -gt "$now" ]] && new_exp=$((exp + days * 86400)) || new_exp=$((now + days * 86400))
    [[ "${st:-ACTIVE}" == "LOCKED_QUOTA" ]] && echo 0 > "${USAGE_DIR}/ssh_${user}.bytes"
    chage -E "$(date -d "@${new_exp}" +"%Y-%m-%d")" "$user"
    passwd -u "$user" >/dev/null 2>&1 || true

    local tmp_db
    tmp_db=$(mktemp)
    awk -F'|' -v OFS='|' -v u="$user" -v ne="$new_exp" '{if($1==u) print $1,$2,ne,($4==""?0:$4),($5==""?0:$5),"ACTIVE"; else print $0}' "$DB_PATH" > "$tmp_db"
    mv "$tmp_db" "$DB_PATH"
    cmd_sync_iptables
    echo "[+] Akun '${user}' diperpanjang sampai $(date -d "@${new_exp}" +"%Y-%m-%d")."
}

cmd_edit_limit() {
    local user="$1" new_ip="$2" new_q="$3"
    [[ ! "$new_ip" =~ ^[0-9]+$ || ! "$new_q" =~ ^[0-9]+$ ]] && { echo "Limit harus angka (0 = unlimited)."; exit 1; }
    local row st used_b target_st
    row=$(awk -F'|' -v u="$user" '$1==u {print; exit}' "$DB_PATH")
    [[ -z "$row" ]] && { echo "[-] Akun '${user}' tidak ada di DB."; exit 1; }
    IFS='|' read -r _ _ _ _ _ st <<< "$row"
    used_b=$(get_usage_bytes "$user")
    target_st="${st:-ACTIVE}"
    if [[ "$target_st" == "LOCKED_QUOTA" ]]; then
        if [[ "$new_q" -eq 0 || "$used_b" -lt $((new_q * 1073741824)) ]]; then
            target_st="ACTIVE"
            passwd -u "$user" >/dev/null 2>&1 || true
        fi
    fi
    local tmp_db
    tmp_db=$(mktemp)
    awk -F'|' -v OFS='|' -v u="$user" -v ip="$new_ip" -v q="$new_q" -v s="$target_st" \
        '{if($1==u) print $1,$2,$3,ip,q,s; else print $0}' "$DB_PATH" > "$tmp_db"
    mv "$tmp_db" "$DB_PATH"
    cmd_sync_iptables
    echo "[+] Limit '${user}' diupdate: IP=${new_ip} (0=Unl), Kuota=${new_q} GB (0=Unl) [${target_st}]."
}

cmd_list() {
    if [[ ! -s "$DB_PATH" ]]; then
        echo "Belum ada akun SSH/OVPN terdaftar."
        return
    fi
    flush_ssh_counters
    local now
    now=$(date +%s)
    printf "%-14s %-8s %-15s %-13s %s\n" "USER" "IP_LIM" "QUOTA(USED/MAX)" "STATUS" "EXPIRED"
    printf -- "-----------------------------------------------------------------------\n"
    while IFS='|' read -r user _ exp lip qgb st; do
        [[ -z "$user" ]] && continue
        lip=${lip:-0}; qgb=${qgb:-0}; st=${st:-ACTIVE}
        local used_gb ip_str q_str exp_str
        used_gb=$(fmt_bytes_gb "$(get_usage_bytes "$user")")
        ip_str=$([[ "$lip" -eq 0 ]] && echo "Unl" || echo "${lip} IP")
        q_str=$([[ "$qgb" -eq 0 ]] && echo "${used_gb}G/Unl" || echo "${used_gb}/${qgb}G")
        exp_str=$(date -d "@${exp}" +"%Y-%m-%d %H:%M")
        [[ "$exp" -le "$now" ]] && st="EXPIRED"
        printf "%-14s %-8s %-15s %-13s %s\n" "$user" "$ip_str" "$q_str" "$st" "$exp_str"
    done < "$DB_PATH"
}

cmd_expired() {
    local purge="${1:-}" now found=0
    now=$(date +%s)
    printf "%-16s %-13s %s\n" "USER" "STATUS" "EXPIRED AT"
    printf -- "-----------------------------------------------------\n"
    while IFS='|' read -r user _ exp _ _ st; do
        [[ -z "$user" ]] && continue
        if [[ "$exp" -le "$now" ]]; then
            printf "%-16s %-13s %s\n" "$user" "${st:-EXPIRED}" "$(date -d "@${exp}" +"%Y-%m-%d %H:%M")"
            found=1
        fi
    done < "$DB_PATH"
    [[ $found -eq 0 ]] && { echo "Tidak ada akun expired."; return; }
    if [[ "$purge" == "purge" ]]; then
        while IFS='|' read -r user _ exp _ _ _; do
            [[ -z "$user" ]] && continue
            [[ "$exp" -le "$now" ]] && cmd_del "$user"
        done < <(cat "$DB_PATH")
    fi
}

cmd_details() {
    local user="$1"
    local row
    row=$(awk -F'|' -v u="$user" '$1==u {print; exit}' "$DB_PATH")
    [[ -z "$row" ]] && { echo "[-] Akun '${user}' tidak ditemukan."; exit 1; }
    IFS='|' read -r _ pass exp lip qgb st <<< "$row"
    flush_ssh_counters
    print_detail "$user" "$pass" "-" "$(date -d "@${exp}" +"%Y-%m-%d %H:%M")" "${lip:-0}" "${qgb:-0}" "${st:-ACTIVE}"
}

cmd_check_login() {
    echo "=== USER SSH SEDANG LOGIN (SESI AKTIF) ==="
    local ssh_found=0
    while IFS='|' read -r user _ _ lip _ _; do
        [[ -z "$user" ]] && continue
        local cnt
        cnt=$(pgrep -c -u "$user" sshd 2>/dev/null || echo 0)
        if [[ "$cnt" -gt 0 ]]; then
            local lim_lbl
            lim_lbl=$([[ "${lip:-0}" -eq 0 ]] && echo "Unl" || echo "$lip")
            printf "  %-16s : %s sesi aktif (Limit: %s IP)\n" "$user" "$cnt" "$lim_lbl"
            ssh_found=1
        fi
    done < "$DB_PATH"
    [[ $ssh_found -eq 0 ]] && echo "  Tidak ada user SSH yang sedang login."

    echo ""
    echo "=== USER OPENVPN AKTIF ==="
    if [[ -f /var/log/openvpn/openvpn-status.log ]]; then
        grep "^CLIENT_LIST," /var/log/openvpn/openvpn-status.log | awk -F',' '{printf "  %-16s : %s (%s)\n", $2, $3, $4}' || echo "  Tidak ada client OpenVPN aktif."
    else
        echo "  Log status OpenVPN tidak tersedia."
    fi
}

case "${1:-}" in
    add)
        [[ $# -lt 5 || $# -gt 7 ]] && { echo "Usage: ssh-mgr add <user> <pass> <val> <d|m> [limit_ip] [quota_gb]"; exit 1; }
        cmd_add "$2" "$3" "$4" "$5" "${6:-0}" "${7:-0}"
        ;;
    del)
        [[ $# -ne 2 ]] && { echo "Usage: ssh-mgr del <user>"; exit 1; }
        cmd_del "$2"
        ;;
    lock)
        [[ $# -lt 2 || $# -gt 3 ]] && { echo "Usage: ssh-mgr lock <user> [status]"; exit 1; }
        cmd_lock "$2" "${3:-LOCKED}"
        ;;
    unlock)
        [[ $# -ne 2 ]] && { echo "Usage: ssh-mgr unlock <user>"; exit 1; }
        cmd_unlock "$2"
        ;;
    renew)
        [[ $# -ne 3 ]] && { echo "Usage: ssh-mgr renew <user> <days>"; exit 1; }
        cmd_renew "$2" "$3"
        ;;
    edit-limit)
        [[ $# -ne 4 ]] && { echo "Usage: ssh-mgr edit-limit <user> <limit_ip> <quota_gb>"; exit 1; }
        cmd_edit_limit "$2" "$3" "$4"
        ;;
    list)
        cmd_list
        ;;
    expired)
        cmd_expired "${2:-}"
        ;;
    details)
        [[ $# -ne 2 ]] && { echo "Usage: ssh-mgr details <user>"; exit 1; }
        cmd_details "$2"
        ;;
    check-login)
        cmd_check_login
        ;;
    sync-iptables)
        cmd_sync_iptables
        ;;
    *)
        echo "Usage: ssh-mgr <add|del|lock|unlock|renew|edit-limit|list|expired|details|check-login|sync-iptables>"
        exit 1
        ;;
esac
SSHMGR
chmod +x /usr/local/bin/ssh-mgr
/usr/local/bin/ssh-mgr sync-iptables >/dev/null 2>&1 || true

cat <<'BASHMGR' > /usr/local/bin/xray-mgr
#!/usr/bin/env bash
set -euo pipefail

CONFIG_PATH="/usr/local/etc/xray/config.json"
DB_PATH="/usr/local/etc/xray/accounts.db"
NGINX_CONF="/etc/nginx/sites-available/tunneling"
USAGE_DIR="/etc/tunnel/usage"

mkdir -p "$USAGE_DIR"

get_tags() {
    case "$1" in
        vmess|vless|trojan) echo "${1}-ws ${1}-grpc ${1}-hu ${1}-xhttp" ;;
        *) echo "Protokol tidak valid: $1" >&2; exit 1 ;;
    esac
}

get_host() {
    local domain=""
    if [[ -f "$NGINX_CONF" ]]; then
        domain=$(grep -oP 'server_name\s+\K[^;\s_]+' "$NGINX_CONF" 2>/dev/null | head -n1 || true)
    fi
    if [[ -n "$domain" && "$domain" != "yourdomain.com" ]]; then
        echo "$domain"
        return
    fi
    local ip
    ip=$(curl -s4 --max-time 5 icanhazip.com 2>/dev/null || true)
    echo "${ip:-127.0.0.1}"
}

restart_xray() {
    systemctl reset-failed xray >/dev/null 2>&1 || true
    systemctl restart xray
}

fmt_bytes_gb() {
    awk -v bytes="${1:-0}" 'BEGIN { printf "%.2f", bytes / 1073741824 }'
}

get_usage_bytes() {
    local f="${USAGE_DIR}/xray_${1}_${2}.bytes"
    [[ -f "$f" ]] && cat "$f" 2>/dev/null || echo 0
}

add_to_config() {
    local proto="$1" user="$2" uid="$3"
    local tags_json email tmp
    tags_json=$(jq -cn --arg p "$proto" '[($p+"-ws"), ($p+"-grpc"), ($p+"-hu"), ($p+"-xhttp")]')
    email="${proto}_${user}"
    tmp=$(mktemp)
    case "$proto" in
        vless)
            jq --argjson tags "$tags_json" --arg uid "$uid" --arg email "$email" '
                .inbounds |= map(if (.tag as $t | $tags | index($t)) then .settings.clients = ([.settings.clients[] | select(.email != $email and .id != $uid)] + [{"id": $uid, "level": 0, "email": $email}]) else . end)
            ' "$CONFIG_PATH" > "$tmp"
            ;;
        vmess)
            jq --argjson tags "$tags_json" --arg uid "$uid" --arg email "$email" '
                .inbounds |= map(if (.tag as $t | $tags | index($t)) then .settings.clients = ([.settings.clients[] | select(.email != $email and .id != $uid)] + [{"id": $uid, "alterId": 0, "email": $email}]) else . end)
            ' "$CONFIG_PATH" > "$tmp"
            ;;
        trojan)
            jq --argjson tags "$tags_json" --arg uid "$uid" --arg email "$email" '
                .inbounds |= map(if (.tag as $t | $tags | index($t)) then .settings.clients = ([.settings.clients[] | select(.email != $email and .password != $uid)] + [{"password": $uid, "level": 0, "email": $email}]) else . end)
            ' "$CONFIG_PATH" > "$tmp"
            ;;
    esac
    mv "$tmp" "$CONFIG_PATH"
    chmod 644 "$CONFIG_PATH"
}

remove_from_config() {
    local proto="$1" uid="${2:-}" user="${3:-}"
    local tags_json email tmp
    tags_json=$(jq -cn --arg p "$proto" '[($p+"-ws"), ($p+"-grpc"), ($p+"-hu"), ($p+"-xhttp")]')
    email="${proto}_${user}"
    tmp=$(mktemp)
    if [[ "$proto" == "trojan" ]]; then
        jq --argjson tags "$tags_json" --arg uid "$uid" --arg email "$email" --arg user "$user" '
            .inbounds |= map(
                if (.tag as $t | $tags | index($t)) then
                    .settings.clients |= map(select(
                        (($uid == "" or .password != $uid) and ($user == "" or (.email != $email and .email != $user)))
                    ))
                else . end
            )
        ' "$CONFIG_PATH" > "$tmp"
    else
        jq --argjson tags "$tags_json" --arg uid "$uid" --arg email "$email" --arg user "$user" '
            .inbounds |= map(
                if (.tag as $t | $tags | index($t)) then
                    .settings.clients |= map(select(
                        (($uid == "" or .id != $uid) and ($user == "" or (.email != $email and .email != $user)))
                    ))
                else . end
            )
        ' "$CONFIG_PATH" > "$tmp"
    fi
    if ! cmp -s "$tmp" "$CONFIG_PATH"; then
        mv "$tmp" "$CONFIG_PATH"
        chmod 644 "$CONFIG_PATH"
        return 0
    fi
    rm -f "$tmp"
    return 1
}

vmess_b64() {
    local ps="$1" host="$2" port="$3" uid="$4" net="$5" path="$6" tls="$7"
    local j
    if [[ "$tls" == "tls" ]]; then
        j=$(jq -cn --arg ps "$ps" --arg add "$host" --arg port "$port" --arg id "$uid" --arg net "$net" --arg path "$path" \
            '{v:"2",ps:$ps,add:$add,port:$port,id:$id,aid:"0",scy:"auto",net:$net,type:"none",host:$add,path:$path,tls:"tls",sni:$add}')
    else
        j=$(jq -cn --arg ps "$ps" --arg add "$host" --arg port "$port" --arg id "$uid" --arg net "$net" --arg path "$path" \
            '{v:"2",ps:$ps,add:$add,port:$port,id:$id,aid:"0",scy:"auto",net:$net,type:"none",host:$add,path:$path,tls:""}')
    fi
    printf 'vmess://%s' "$(printf '%s' "$j" | base64 -w 0)"
}

build_links() {
    local proto="$1" user="$2" uid="$3" host="$4"
    local p_ws="/${proto}" p_grpc="${proto}-grpc" p_hu="/${proto}-hu" p_xhttp="/${proto}-xhttp"
    case "$proto" in
        vless)
            LINK_WS_TLS="vless://${uid}@${host}:443?type=ws&path=%2F${proto}&security=tls&sni=${host}#${user}-VLESS-WS-TLS"
            LINK_WS_HTTP="vless://${uid}@${host}:80?type=ws&path=%2F${proto}&security=none#${user}-VLESS-WS-HTTP"
            LINK_GRPC="vless://${uid}@${host}:443?type=grpc&serviceName=${p_grpc}&mode=gun&security=tls&sni=${host}#${user}-VLESS-gRPC"
            LINK_HU_TLS="vless://${uid}@${host}:443?type=httpupgrade&path=%2F${proto}-hu&security=tls&sni=${host}#${user}-VLESS-HU-TLS"
            LINK_HU_HTTP="vless://${uid}@${host}:80?type=httpupgrade&path=%2F${proto}-hu&security=none#${user}-VLESS-HU-HTTP"
            LINK_XHTTP_TLS="vless://${uid}@${host}:443?type=xhttp&path=%2F${proto}-xhttp&mode=auto&security=tls&sni=${host}#${user}-VLESS-XHTTP-TLS"
            LINK_XHTTP_HTTP="vless://${uid}@${host}:80?type=xhttp&path=%2F${proto}-xhttp&mode=auto&security=none#${user}-VLESS-XHTTP-HTTP"
            ;;
        trojan)
            LINK_WS_TLS="trojan://${uid}@${host}:443?type=ws&path=%2F${proto}&security=tls&sni=${host}#${user}-Trojan-WS-TLS"
            LINK_WS_HTTP="trojan://${uid}@${host}:80?type=ws&path=%2F${proto}&security=none#${user}-Trojan-WS-HTTP"
            LINK_GRPC="trojan://${uid}@${host}:443?type=grpc&serviceName=${p_grpc}&mode=gun&security=tls&sni=${host}#${user}-Trojan-gRPC"
            LINK_HU_TLS="trojan://${uid}@${host}:443?type=httpupgrade&path=%2F${proto}-hu&security=tls&sni=${host}#${user}-Trojan-HU-TLS"
            LINK_HU_HTTP="trojan://${uid}@${host}:80?type=httpupgrade&path=%2F${proto}-hu&security=none#${user}-Trojan-HU-HTTP"
            LINK_XHTTP_TLS="trojan://${uid}@${host}:443?type=xhttp&path=%2F${proto}-xhttp&mode=auto&security=tls&sni=${host}#${user}-Trojan-XHTTP-TLS"
            LINK_XHTTP_HTTP="trojan://${uid}@${host}:80?type=xhttp&path=%2F${proto}-xhttp&mode=auto&security=none#${user}-Trojan-XHTTP-HTTP"
            ;;
        vmess)
            LINK_WS_TLS=$(vmess_b64 "${user}-VMess-WS-TLS" "$host" "443" "$uid" "ws" "$p_ws" "tls")
            LINK_WS_HTTP=$(vmess_b64 "${user}-VMess-WS-HTTP" "$host" "80" "$uid" "ws" "$p_ws" "")
            LINK_GRPC=$(vmess_b64 "${user}-VMess-gRPC" "$host" "443" "$uid" "grpc" "$p_grpc" "tls")
            LINK_HU_TLS=$(vmess_b64 "${user}-VMess-HU-TLS" "$host" "443" "$uid" "httpupgrade" "$p_hu" "tls")
            LINK_HU_HTTP=$(vmess_b64 "${user}-VMess-HU-HTTP" "$host" "80" "$uid" "httpupgrade" "$p_hu" "")
            LINK_XHTTP_TLS=$(vmess_b64 "${user}-VMess-XHTTP-TLS" "$host" "443" "$uid" "xhttp" "$p_xhttp" "tls")
            LINK_XHTTP_HTTP=$(vmess_b64 "${user}-VMess-XHTTP-HTTP" "$host" "80" "$uid" "xhttp" "$p_xhttp" "")
            ;;
    esac
}

print_account_block() {
    local proto="$1" user="$2" uid="$3" host="$4" lip_lbl="$5" q_lbl="$6" dur_label="$7" exp_str="$8" st="$9"
    build_links "$proto" "$user" "$uid" "$host"
    echo "=========================================================="
    echo "  DETAIL AKUN XRAY (${proto^^})"
    echo "=========================================================="
    echo "  Username    : ${user}  [${st}]"
    echo "  Host/Domain : ${host}"
    echo "  UUID / Pass : ${uid}"
    echo "  Path WS     : /${proto} (80/443)"
    echo "  Service gRPC: ${proto}-grpc (443)"
    echo "  Path HU     : /${proto}-hu (80/443)"
    echo "  Path XHTTP  : /${proto}-xhttp (80/443)"
    echo "  Limit IP    : ${lip_lbl} | Kuota: ${q_lbl}"
    echo "  Durasi      : ${dur_label} | Exp: ${exp_str}"
    echo "----------------------------------------------------------"
    printf "  [WS TLS 443]\n  %s\n" "$LINK_WS_TLS"
    printf "  [WS HTTP 80]\n  %s\n" "$LINK_WS_HTTP"
    printf "  [gRPC TLS 443]\n  %s\n" "$LINK_GRPC"
    printf "  [HTTPUpgrade TLS 443]\n  %s\n" "$LINK_HU_TLS"
    printf "  [HTTPUpgrade HTTP 80]\n  %s\n" "$LINK_HU_HTTP"
    printf "  [XHTTP TLS 443]\n  %s\n" "$LINK_XHTTP_TLS"
    printf "  [XHTTP HTTP 80]\n  %s\n" "$LINK_XHTTP_HTTP"
    echo "=========================================================="
}

cmd_add() {
    local proto="$1" user="$2" val="$3" unit="$4" limit_ip="${5:-0}" quota_gb="${6:-0}"
    get_tags "$proto" >/dev/null
    [[ ! "$user" =~ ^[a-zA-Z0-9_-]+$ ]] && { echo "Username hanya boleh huruf, angka, _ dan -"; exit 1; }
    [[ ! "$val" =~ ^[0-9]+$ || "$val" -le 0 ]] && { echo "Durasi harus angka positif"; exit 1; }
    [[ ! "$limit_ip" =~ ^[0-9]+$ ]] && limit_ip=0
    [[ ! "$quota_gb" =~ ^[0-9]+$ ]] && quota_gb=0

    touch "$DB_PATH"
    grep -q "^${proto}|${user}|" "$DB_PATH" 2>/dev/null && { echo "Akun ${proto} '${user}' sudah ada!"; exit 1; }

    local now exp uid host exp_str dur_label lip_lbl q_lbl
    now=$(date +%s)
    [[ "$unit" == "m" ]] && exp=$((now + val * 60)) || exp=$((now + val * 86400))
    uid=$(xray uuid 2>/dev/null || cat /proc/sys/kernel/random/uuid)

    add_to_config "$proto" "$user" "$uid"
    restart_xray

    echo 0 > "${USAGE_DIR}/xray_${proto}_${user}.bytes"
    echo "${proto}|${user}|${uid}|${exp}|${limit_ip}|${quota_gb}|ACTIVE" >> "$DB_PATH"

    if [[ "$unit" == "m" ]]; then
        systemd-run --on-active="${val}m" --unit="xray-trial-${proto}-${user}" \
            /usr/local/bin/xray-mgr del "$proto" "$user" >/dev/null 2>&1 || true
    fi

    host=$(get_host)
    exp_str=$(date -d "@${exp}" +"%Y-%m-%d %H:%M:%S")
    dur_label=$([[ "$unit" == "m" ]] && echo "${val} Menit (TRIAL)" || echo "${val} Hari")
    lip_lbl=$([[ "$limit_ip" -eq 0 ]] && echo "Unlimited" || echo "${limit_ip} IP")
    q_lbl=$([[ "$quota_gb" -eq 0 ]] && echo "Unlimited" || echo "${quota_gb} GB")

    print_account_block "$proto" "$user" "$uid" "$host" "$lip_lbl" "$q_lbl" "$dur_label" "$exp_str" "ACTIVE"
}

cmd_del() {
    local proto="$1" user="$2"
    get_tags "$proto" >/dev/null
    local uid="" found=0 tmp_db
    if [[ -f "$DB_PATH" ]]; then
        uid=$(awk -F'|' -v p="$proto" -v u="$user" '$1==p && $2==u {print $3; exit}' "$DB_PATH")
        [[ -n "$uid" ]] && found=1
        tmp_db=$(mktemp)
        awk -F'|' -v p="$proto" -v u="$user" '!($1==p && $2==u)' "$DB_PATH" > "$tmp_db"
        mv "$tmp_db" "$DB_PATH"
    fi
    rm -f "${USAGE_DIR}/xray_${proto}_${user}.bytes"
    local changed=0
    if remove_from_config "$proto" "$uid" "$user"; then
        restart_xray
        changed=1
    fi
    [[ $found -eq 1 || $changed -eq 1 ]] && echo "[+] Akun ${proto} '${user}' berhasil dihapus." || echo "[-] Akun ${proto} '${user}' tidak ditemukan."
}

cmd_lock() {
    local proto="$1" user="$2" new_status="${3:-LOCKED}"
    get_tags "$proto" >/dev/null
    [[ ! -f "$DB_PATH" ]] && { echo "[-] Database kosong."; exit 1; }
    local row uid
    row=$(awk -F'|' -v p="$proto" -v u="$user" '$1==p && $2==u {print; exit}' "$DB_PATH")
    [[ -z "$row" ]] && { echo "[-] Akun ${proto} '${user}' tidak ditemukan."; exit 1; }
    IFS='|' read -r _ _ uid _ _ _ _ <<< "$row"

    local tmp_db
    tmp_db=$(mktemp)
    awk -F'|' -v OFS='|' -v p="$proto" -v u="$user" -v st="$new_status" \
        '{if($1==p && $2==u) print $1,$2,$3,$4,($5==""?0:$5),($6==""?0:$6),st; else print $0}' "$DB_PATH" > "$tmp_db"
    mv "$tmp_db" "$DB_PATH"
    if remove_from_config "$proto" "$uid" "$user"; then
        restart_xray
    fi
    echo "[+] Akun ${proto} '${user}' dikunci (${new_status})."
}

cmd_unlock() {
    local proto="$1" user="$2"
    get_tags "$proto" >/dev/null
    [[ ! -f "$DB_PATH" ]] && { echo "[-] Database kosong."; exit 1; }
    local row uid st
    row=$(awk -F'|' -v p="$proto" -v u="$user" '$1==p && $2==u {print; exit}' "$DB_PATH")
    [[ -z "$row" ]] && { echo "[-] Akun ${proto} '${user}' tidak ditemukan."; exit 1; }
    IFS='|' read -r _ _ uid _ _ _ st <<< "$row"
    [[ "$st" == "LOCKED_QUOTA" ]] && echo 0 > "${USAGE_DIR}/xray_${proto}_${user}.bytes"
    local tmp_db
    tmp_db=$(mktemp)
    awk -F'|' -v OFS='|' -v p="$proto" -v u="$user" \
        '{if($1==p && $2==u) print $1,$2,$3,$4,($5==""?0:$5),($6==""?0:$6),"ACTIVE"; else print $0}' "$DB_PATH" > "$tmp_db"
    mv "$tmp_db" "$DB_PATH"
    add_to_config "$proto" "$user" "$uid"
    restart_xray
    echo "[+] Akun ${proto} '${user}' diaktifkan kembali (ACTIVE)."
}

cmd_renew() {
    local proto="$1" user="$2" days="$3"
    get_tags "$proto" >/dev/null
    [[ ! "$days" =~ ^[0-9]+$ || "$days" -le 0 ]] && { echo "Jumlah hari harus angka positif."; exit 1; }
    local row uid exp st now new_exp
    row=$(awk -F'|' -v p="$proto" -v u="$user" '$1==p && $2==u {print; exit}' "$DB_PATH")
    [[ -z "$row" ]] && { echo "[-] Akun ${proto} '${user}' tidak ditemukan."; exit 1; }
    IFS='|' read -r _ _ uid exp _ _ st <<< "$row"
    now=$(date +%s)
    [[ "$exp" -gt "$now" ]] && new_exp=$((exp + days * 86400)) || new_exp=$((now + days * 86400))
    [[ "$st" == "LOCKED_QUOTA" ]] && echo 0 > "${USAGE_DIR}/xray_${proto}_${user}.bytes"
    local tmp_db
    tmp_db=$(mktemp)
    awk -F'|' -v OFS='|' -v p="$proto" -v u="$user" -v ne="$new_exp" \
        '{if($1==p && $2==u) print $1,$2,$3,ne,($5==""?0:$5),($6==""?0:$6),"ACTIVE"; else print $0}' "$DB_PATH" > "$tmp_db"
    mv "$tmp_db" "$DB_PATH"
    add_to_config "$proto" "$user" "$uid"
    restart_xray
    echo "[+] Akun ${proto} '${user}' diperpanjang sampai $(date -d "@${new_exp}" +"%Y-%m-%d %H:%M")."
}

cmd_edit_limit() {
    local proto="$1" user="$2" new_ip="$3" new_q="$4"
    get_tags "$proto" >/dev/null
    [[ ! "$new_ip" =~ ^[0-9]+$ || ! "$new_q" =~ ^[0-9]+$ ]] && { echo "Limit harus angka (0 = unlimited)."; exit 1; }
    local row uid st used_b target_st
    row=$(awk -F'|' -v p="$proto" -v u="$user" '$1==p && $2==u {print; exit}' "$DB_PATH")
    [[ -z "$row" ]] && { echo "[-] Akun ${proto} '${user}' tidak ditemukan."; exit 1; }
    IFS='|' read -r _ _ uid _ _ _ st <<< "$row"
    used_b=$(get_usage_bytes "$proto" "$user")
    target_st="$st"
    if [[ "$st" == "LOCKED_QUOTA" ]]; then
        if [[ "$new_q" -eq 0 || "$used_b" -lt $((new_q * 1073741824)) ]]; then
            target_st="ACTIVE"
            add_to_config "$proto" "$user" "$uid"
            restart_xray
        fi
    fi
    local tmp_db
    tmp_db=$(mktemp)
    awk -F'|' -v OFS='|' -v p="$proto" -v u="$user" -v ip="$new_ip" -v q="$new_q" -v st="$target_st" \
        '{if($1==p && $2==u) print $1,$2,$3,$4,ip,q,st; else print $0}' "$DB_PATH" > "$tmp_db"
    mv "$tmp_db" "$DB_PATH"
    echo "[+] Limit ${proto} '${user}' diupdate: IP=${new_ip} (0=Unl), Kuota=${new_q} GB (0=Unl) [${target_st}]."
}

cmd_list() {
    local filter_proto="${1:-}"
    [[ ! -s "$DB_PATH" ]] && { echo "Belum ada akun Xray terdaftar."; return; }
    local now printed=0
    now=$(date +%s)
    printf "%-7s %-14s %-8s %-15s %-13s %s\n" "PROTO" "USER" "IP_LIM" "QUOTA(USED/MAX)" "STATUS" "EXPIRED"
    printf -- "-------------------------------------------------------------------------------\n"
    while IFS='|' read -r proto user uid exp lip qgb st; do
        [[ -z "$proto" ]] && continue
        [[ -n "$filter_proto" && "$proto" != "$filter_proto" ]] && continue
        lip=${lip:-0}; qgb=${qgb:-0}; st=${st:-ACTIVE}
        local used_b used_gb ip_str q_str exp_str
        used_b=$(get_usage_bytes "$proto" "$user")
        used_gb=$(fmt_bytes_gb "$used_b")
        ip_str=$([[ "$lip" -eq 0 ]] && echo "Unl" || echo "${lip} IP")
        q_str=$([[ "$qgb" -eq 0 ]] && echo "${used_gb}G/Unl" || echo "${used_gb}/${qgb}G")
        exp_str=$(date -d "@${exp}" +"%Y-%m-%d %H:%M")
        [[ "$exp" -le "$now" ]] && st="EXPIRED"
        printf "%-7s %-14s %-8s %-15s %-13s %s\n" "$proto" "$user" "$ip_str" "$q_str" "$st" "$exp_str"
        printed=1
    done < "$DB_PATH"
    [[ $printed -eq 0 ]] && echo "Belum ada akun Xray terdaftar."
}

cmd_details() {
    local proto="$1" user="$2"
    get_tags "$proto" >/dev/null
    local row
    row=$(awk -F'|' -v p="$proto" -v u="$user" '$1==p && $2==u {print; exit}' "$DB_PATH")
    [[ -z "$row" ]] && { echo "[-] Akun ${proto} '${user}' tidak ditemukan."; exit 1; }
    IFS='|' read -r _ _ uid exp lip qgb st <<< "$row"
    lip=${lip:-0}; qgb=${qgb:-0}; st=${st:-ACTIVE}
    local host used_b used_gb ip_str q_str exp_str
    host=$(get_host)
    used_b=$(get_usage_bytes "$proto" "$user")
    used_gb=$(fmt_bytes_gb "$used_b")
    ip_str=$([[ "$lip" -eq 0 ]] && echo "Unlimited" || echo "${lip} IP")
    q_str=$([[ "$qgb" -eq 0 ]] && echo "${used_gb} GB / Unl" || echo "${used_gb} GB / ${qgb} GB")
    exp_str=$(date -d "@${exp}" +"%Y-%m-%d %H:%M:%S")
    print_account_block "$proto" "$user" "$uid" "$host" "$ip_str" "$q_str" "-" "$exp_str" "$st"
}

cmd_cleanup() {
    [[ ! -s "$DB_PATH" ]] && return 0
    local now tmp_db changed=0
    now=$(date +%s)
    tmp_db=$(mktemp)
    while IFS='|' read -r proto user uid exp lip qgb st; do
        [[ -z "$proto" ]] && continue
        if [[ "$exp" -le "$now" ]]; then
            remove_from_config "$proto" "$uid" "$user" && changed=1 || true
            rm -f "${USAGE_DIR}/xray_${proto}_${user}.bytes"
            echo "[*] Expired removed: ${proto} ${user}"
        else
            echo "${proto}|${user}|${uid}|${exp}|${lip:-0}|${qgb:-0}|${st:-ACTIVE}" >> "$tmp_db"
        fi
    done < "$DB_PATH"
    mv "$tmp_db" "$DB_PATH"
    [[ $changed -eq 1 ]] && restart_xray || true
}

case "${1:-}" in
    add) [[ $# -lt 5 || $# -gt 7 ]] && { echo "Usage: xray-mgr add <proto> <user> <val> <d|m> [limit_ip] [quota_gb]"; exit 1; }; cmd_add "$2" "$3" "$4" "$5" "${6:-0}" "${7:-0}" ;;
    del) [[ $# -ne 3 ]] && { echo "Usage: xray-mgr del <proto> <user>"; exit 1; }; cmd_del "$2" "$3" ;;
    lock) [[ $# -lt 3 || $# -gt 4 ]] && { echo "Usage: xray-mgr lock <proto> <user> [status]"; exit 1; }; cmd_lock "$2" "$3" "${4:-LOCKED}" ;;
    unlock) [[ $# -ne 3 ]] && { echo "Usage: xray-mgr unlock <proto> <user>"; exit 1; }; cmd_unlock "$2" "$3" ;;
    renew) [[ $# -ne 4 ]] && { echo "Usage: xray-mgr renew <proto> <user> <days>"; exit 1; }; cmd_renew "$2" "$3" "$4" ;;
    edit-limit) [[ $# -ne 5 ]] && { echo "Usage: xray-mgr edit-limit <proto> <user> <limit_ip> <quota_gb>"; exit 1; }; cmd_edit_limit "$2" "$3" "$4" "$5" ;;
    list) cmd_list "${2:-}" ;;
    details) [[ $# -ne 3 ]] && { echo "Usage: xray-mgr details <proto> <user>"; exit 1; }; cmd_details "$2" "$3" ;;
    cleanup) cmd_cleanup ;;
    *) echo "Usage: xray-mgr <add|del|lock|unlock|renew|edit-limit|list|details|cleanup> ..."; exit 1 ;;
esac
BASHMGR
chmod +x /usr/local/bin/xray-mgr

cat <<'GUARD' > /usr/local/bin/limit-guard
#!/usr/bin/env bash
set -uo pipefail

CONF="/etc/tunnel/config.conf"
SSH_DB="/etc/tunnel/ssh-accounts.db"
XRAY_DB="/usr/local/etc/xray/accounts.db"
USAGE_DIR="/etc/tunnel/usage"
LOG_FILE="/var/log/tunnel-limit.log"

[[ -f "$CONF" ]] && source "$CONF"
LIMIT_IP_ENABLED=${LIMIT_IP_ENABLED:-1}
LIMIT_QUOTA_ENABLED=${LIMIT_QUOTA_ENABLED:-1}
AUTO_KILL_LOCK=${AUTO_KILL_LOCK:-0}

mkdir -p "$USAGE_DIR"
touch "$SSH_DB" "$XRAY_DB" "$LOG_FILE"

log_event() {
    printf '[%s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$1" >> "$LOG_FILE"
}

NOW=$(date +%s)

# 1. SSH Quota Accounting + Enforcement
/usr/local/bin/ssh-mgr sync-iptables >/dev/null 2>&1 || true

while IFS='|' read -r user _ exp lip qgb st; do
    [[ -z "$user" ]] && continue
    lip=${lip:-0}; qgb=${qgb:-0}; st=${st:-ACTIVE}

    # Check expiry
    if [[ "$exp" -le "$NOW" && "$st" == "ACTIVE" ]]; then
        /usr/local/bin/ssh-mgr lock "$user" "EXPIRED" >/dev/null 2>&1 || true
        log_event "SSH EXPIRED locked: $user"
        continue
    fi

    [[ "$st" != "ACTIVE" ]] && continue

    # Quota check
    if [[ "$LIMIT_QUOTA_ENABLED" -eq 1 && "$qgb" -gt 0 ]]; then
        uf="${USAGE_DIR}/ssh_${user}.bytes"
        used=$([[ -f "$uf" ]] && cat "$uf" 2>/dev/null || echo 0)
        max_b=$((qgb * 1073741824))
        if [[ "$used" -ge "$max_b" ]]; then
            /usr/local/bin/ssh-mgr lock "$user" "LOCKED_QUOTA" >/dev/null 2>&1 || true
            log_event "SSH QUOTA EXCEEDED locked: $user (${used}/${max_b} bytes)"
            continue
        fi
    fi

    # IP limit check (SSH active processes + OpenVPN connected clients)
    if [[ "$LIMIT_IP_ENABLED" -eq 1 && "$lip" -gt 0 ]]; then
        ssh_cnt=$(pgrep -c -u "$user" sshd 2>/dev/null || echo 0)
        ovpn_cnt=0
        if [[ -f /var/log/openvpn/openvpn-status.log ]]; then
            ovpn_cnt=$(grep -c "^CLIENT_LIST,${user}," /var/log/openvpn/openvpn-status.log 2>/dev/null || echo 0)
        fi
        total_cnt=$((ssh_cnt + ovpn_cnt))
        if [[ "$total_cnt" -gt "$lip" ]]; then
            pkill -9 -u "$user" 2>/dev/null || true
            if [[ "$AUTO_KILL_LOCK" -eq 1 ]]; then
                /usr/local/bin/ssh-mgr lock "$user" "LOCKED_IP" >/dev/null 2>&1 || true
                log_event "SSH IP LIMIT EXCEEDED locked: $user (${total_cnt}/${lip})"
            else
                log_event "SSH IP LIMIT EXCEEDED kicked: $user (${total_cnt}/${lip})"
            fi
        fi
    fi
done < <(cat "$SSH_DB")

# 2. Xray Quota Accounting + Enforcement
/usr/local/bin/xray-mgr cleanup >/dev/null 2>&1 || true

if systemctl is-active xray >/dev/null 2>&1; then
    # Traffic stats query & reset
    STATS_JSON=$(xray api statsquery --server=127.0.0.1:10085 -pattern "user>>>" -reset 2>/dev/null || true)
    if [[ -n "$STATS_JSON" ]]; then
        while IFS='|' read -r email bytes; do
            [[ -z "$email" || -z "$bytes" || "$bytes" -eq 0 ]] && continue
            uf="${USAGE_DIR}/xray_${email}.bytes"
            prev=$([[ -f "$uf" ]] && cat "$uf" 2>/dev/null || echo 0)
            echo $((prev + bytes)) > "$uf"
        done < <(printf '%s' "$STATS_JSON" | jq -r '.stat[]? | select(.value != null) | "\(.name | split(">>>")[1])|\(.value)"' 2>/dev/null || true)
    fi

    # Online IP map per email
    ONLINE_JSON=$(xray api statsonlineiplist --server=127.0.0.1:10085 -all 2>/dev/null || true)
    NEED_XRAY_KICK=0

    while IFS='|' read -r proto user uid exp lip qgb st; do
        [[ -z "$proto" ]] && continue
        lip=${lip:-0}; qgb=${qgb:-0}; st=${st:-ACTIVE}
        [[ "$st" != "ACTIVE" ]] && continue
        email="${proto}_${user}"

        # Quota check
        if [[ "$LIMIT_QUOTA_ENABLED" -eq 1 && "$qgb" -gt 0 ]]; then
            uf="${USAGE_DIR}/xray_${email}.bytes"
            used=$([[ -f "$uf" ]] && cat "$uf" 2>/dev/null || echo 0)
            max_b=$((qgb * 1073741824))
            if [[ "$used" -ge "$max_b" ]]; then
                /usr/local/bin/xray-mgr lock "$proto" "$user" "LOCKED_QUOTA" >/dev/null 2>&1 || true
                log_event "XRAY QUOTA EXCEEDED locked: ${email} (${used}/${max_b} bytes)"
                continue
            fi
        fi

        # IP limit check
        if [[ "$LIMIT_IP_ENABLED" -eq 1 && "$lip" -gt 0 && -n "$ONLINE_JSON" ]]; then
            ip_cnt=$(printf '%s' "$ONLINE_JSON" | jq -r --arg em "$email" '([.users[]? | select(.email == $em) | (.ips // {} | length)] | add) // 0' 2>/dev/null || echo 0)
            if [[ "$ip_cnt" -gt "$lip" ]]; then
                if [[ "$AUTO_KILL_LOCK" -eq 1 ]]; then
                    /usr/local/bin/xray-mgr lock "$proto" "$user" "LOCKED_IP" >/dev/null 2>&1 || true
                    log_event "XRAY IP LIMIT EXCEEDED locked: ${email} (${ip_cnt}/${lip})"
                else
                    NEED_XRAY_KICK=1
                    log_event "XRAY IP LIMIT EXCEEDED kicked: ${email} (${ip_cnt}/${lip})"
                fi
            fi
        fi
    done < <(cat "$XRAY_DB")

    if [[ "$NEED_XRAY_KICK" -eq 1 ]]; then
        systemctl reset-failed xray >/dev/null 2>&1 || true
        systemctl restart xray >/dev/null 2>&1 || true
    fi
fi
GUARD
chmod +x /usr/local/bin/limit-guard

rm -f /etc/cron.d/xray-cleanup
cat <<'CRON' > /etc/cron.d/tunnel-limit-guard
* * * * * root /usr/local/bin/limit-guard >/dev/null 2>&1
@reboot root /usr/local/bin/ssh-mgr sync-iptables >/dev/null 2>&1
CRON

# ===========================================================
# Buat Menu Interaktif Global (/usr/bin/menu)
# ===========================================================
cat <<'MENUEOF' > /usr/bin/menu
#!/usr/bin/env bash
# =====================================================================
# VIP TUNNELING MANAGER — FULL BASH EDITION (NO PYTHON)
# =====================================================================

CONF_FILE="/etc/tunnel/config.conf"
SSH_DB="/etc/tunnel/ssh-accounts.db"
XRAY_DB="/usr/local/etc/xray/accounts.db"
NGINX_CONF="/etc/nginx/sites-available/tunneling"
USAGE_DIR="/etc/tunnel/usage"

mkdir -p /etc/tunnel "$USAGE_DIR"
touch "$SSH_DB" "$XRAY_DB"
if [[ ! -f "$CONF_FILE" ]]; then
    cat > "$CONF_FILE" << 'EOF'
CLIENT_NAME="wibukarbit"
THEME="blue"
LIMIT_IP_ENABLED=1
LIMIT_QUOTA_ENABLED=1
AUTO_KILL_LOCK=0
ISP_CACHE=""
EOF
fi
source "$CONF_FILE"

MY_IP=$(curl -s4 --max-time 3 icanhazip.com 2>/dev/null || ip -4 addr show scope global | awk '/inet /{print $2}' | cut -d/ -f1 | head -n1)
DEF_IFACE=$(ip route show default 2>/dev/null | awk '{print $5}' | head -n1)
[[ -z "$DEF_IFACE" ]] && DEF_IFACE="eth0"

if [[ -z "${ISP_CACHE:-}" ]]; then
    ISP_CACHE=$(curl -s4 --max-time 3 https://ipinfo.io/org 2>/dev/null | sed 's/^AS[0-9]* //' || true)
    [[ -n "$ISP_CACHE" ]] && sed -i "s|^ISP_CACHE=.*|ISP_CACHE=\"${ISP_CACHE}\"|" "$CONF_FILE" 2>/dev/null || true
fi

# Colors
WH='\033[1;37m'
GR='\033[0;32m'
RD='\033[0;31m'
YL='\033[0;33m'
BG_RD='\033[41;1;37m'
NC='\033[0m'

set_theme_colors() {
    case "${THEME:-blue}" in
        blue)   TH='\033[1;34m'; TH2='\033[0;34m' ;;
        cyan)   TH='\033[1;36m'; TH2='\033[0;36m' ;;
        purple) TH='\033[1;35m'; TH2='\033[0;35m' ;;
        green)  TH='\033[1;32m'; TH2='\033[0;32m' ;;
        red)    TH='\033[1;31m'; TH2='\033[0;31m' ;;
        yellow) TH='\033[1;33m'; TH2='\033[0;33m' ;;
        *)      TH='\033[1;34m'; TH2='\033[0;34m' ;;
    esac
}
set_theme_colors

save_conf() {
    cat > "$CONF_FILE" << EOF
CLIENT_NAME="${CLIENT_NAME}"
THEME="${THEME}"
LIMIT_IP_ENABLED=${LIMIT_IP_ENABLED}
LIMIT_QUOTA_ENABLED=${LIMIT_QUOTA_ENABLED}
AUTO_KILL_LOCK=${AUTO_KILL_LOCK}
ISP_CACHE="${ISP_CACHE}"
EOF
}

DBL="════════════════════════════════════════════════════════════"
SGL="────────────────────────────────────────────────────────────"

print_dbl() { echo -e "${TH}${DBL}${NC}"; }
print_sgl() { echo -e "${TH2}${SGL}${NC}"; }

print_center() {
    local txt="$1" col="${2:-$TH}"
    local len=${#txt}
    local pad=$(( (60 - len) / 2 ))
    [[ $pad -lt 0 ]] && pad=0
    printf "%b%*s%s%b\n" "$col" "$pad" "" "$txt" "$NC"
}

fmt_bytes_human() {
    local b="${1:-0}"
    awk -v bytes="$b" 'BEGIN {
        if (bytes >= 1099511627776) printf "%.2f TB", bytes/1099511627776;
        else if (bytes >= 1073741824) printf "%.2f GB", bytes/1073741824;
        else if (bytes >= 1048576) printf "%.2f MB", bytes/1048576;
        else if (bytes >= 1024) printf "%.2f KB", bytes/1024;
        else printf "%d B", bytes;
    }'
}

get_domain() {
    local d=""
    if [[ -f "$NGINX_CONF" ]]; then
        d=$(grep -oP 'server_name\s+\K[^;\s_]+' "$NGINX_CONF" 2>/dev/null | head -n1 || true)
    fi
    [[ -z "$d" || "$d" == "yourdomain.com" ]] && echo "$MY_IP" || echo "$d"
}

svc_on_off() {
    if systemctl is-active "$1" >/dev/null 2>&1; then
        echo -e "${GR}ON ${NC}"
    else
        echo -e "${RD}OFF${NC}"
    fi
}

pause_enter() {
    echo ""
    read -rp "Tekan Enter untuk kembali..." _
}

# =====================================================================
# MAIN MENU
# =====================================================================
show_main_menu() {
    clear
    local domain os_name ram_total uptime_str isp_str rx_b tx_b rx_h tx_h speed_str
    local today_b last_b month_b today_h last_h month_h
    local ssh_cnt xray_cnt st_overall

    domain=$(get_domain)
    os_name=$(awk -F= '/^PRETTY_NAME/{gsub(/"/,"",$2); print $2}' /etc/os-release 2>/dev/null | cut -c1-21)
    ram_total=$(free -m | awk '/Mem:/{print $2 " MB"}')
    uptime_str=$(uptime -p 2>/dev/null | sed 's/^up //' | cut -c1-21)
    isp_str="${ISP_CACHE:-Unknown}"
    isp_str="${isp_str:0:21}"

    rx_b=$(cat "/sys/class/net/${DEF_IFACE}/statistics/rx_bytes" 2>/dev/null || echo 0)
    tx_b=$(cat "/sys/class/net/${DEF_IFACE}/statistics/tx_bytes" 2>/dev/null || echo 0)
    rx_h=$(fmt_bytes_human "$rx_b")
    tx_h=$(fmt_bytes_human "$tx_b")
    speed_str=$(ethtool "$DEF_IFACE" 2>/dev/null | awk '/Speed:/{print $2}')
    [[ -z "$speed_str" || "$speed_str" == "Unknown!" ]] && speed_str="1000 Mbps"

    if command -v vnstat >/dev/null 2>&1; then
        local vj
        vj=$(vnstat -i "$DEF_IFACE" --json 2>/dev/null || true)
        today_b=$(printf '%s' "$vj" | jq -r '.interfaces[0].traffic.day[-1] | (.rx + .tx) // 0' 2>/dev/null || echo 0)
        last_b=$(printf '%s' "$vj" | jq -r '(.interfaces[0].traffic.day[-2] // empty) | (.rx + .tx) // 0' 2>/dev/null || echo 0)
        month_b=$(printf '%s' "$vj" | jq -r '.interfaces[0].traffic.month[-1] | (.rx + .tx) // 0' 2>/dev/null || echo 0)
    else
        today_b=0; last_b=0; month_b=0
    fi
    [[ -z "$today_b" || "$today_b" == "null" ]] && today_b=0
    [[ -z "$last_b" || "$last_b" == "null" ]] && last_b=0
    [[ -z "$month_b" || "$month_b" == "null" ]] && month_b=0
    today_h=$(fmt_bytes_human "$today_b")
    last_h=$(fmt_bytes_human "$last_b")
    month_h=$(fmt_bytes_human "$month_b")

    ssh_cnt=$(grep -c '[^[:space:]]' "$SSH_DB" 2>/dev/null || echo 0)
    xray_cnt=$(grep -c '[^[:space:]]' "$XRAY_DB" 2>/dev/null || echo 0)

    if systemctl is-active haproxy >/dev/null 2>&1 && systemctl is-active nginx >/dev/null 2>&1 && \
       systemctl is-active ssh >/dev/null 2>&1 && systemctl is-active xray >/dev/null 2>&1; then
        st_overall="${GR}GOOD${NC}"
    else
        st_overall="${RD}WARNING${NC}"
    fi

    print_dbl
    print_center ".::. ${CLIENT_NAME} .::." "$TH"
    print_dbl
    printf "${WH}%-8s${NC} : ${TH}%-19s${NC} ${WH}%-7s${NC} : ${TH}%-21s${NC}\n" "CLIENTS" "${CLIENT_NAME:0:18}" "OS" "$os_name"
    printf "${WH}%-8s${NC} : ${TH}%-19s${NC} ${WH}%-7s${NC} : ${TH}%-21s${NC}\n" "RAM" "$ram_total" "UPTIME" "$uptime_str"
    printf "${WH}%-8s${NC} : ${TH}%-19s${NC} ${WH}%-7s${NC} : ${TH}%-21s${NC}\n" "IP" "$MY_IP" "ISP" "$isp_str"
    printf "${WH}%-8s${NC} : ${RD}%-19s${NC} ${WH}%-7s${NC} : ${TH}%-21s${NC}\n" "EXPIRED" "Unlimited" "DOMAIN" "${domain:0:21}"
    printf "${WH}%-8s${NC} : ${TH}%-19s${NC} ${WH}%-7s${NC} : ${TH}%-21s${NC}\n" "RX" "$rx_h" "LAST" "$last_h"
    printf "${WH}%-8s${NC} : ${TH}%-19s${NC} ${WH}%-7s${NC} : ${TH}%-21s${NC}\n" "TX" "$tx_h" "TODAY" "$today_h"
    printf "${WH}%-8s${NC} : ${TH}%-19s${NC} ${WH}%-7s${NC} : ${BG_RD} %s ${NC}\n" "SPEED" "$speed_str" "MONTH" "$month_h"
    print_sgl
    echo -e "                 ${TH}[ SERVICE STATUS - ${st_overall} ${TH}]${NC}"
    print_sgl
    printf "${WH}%-6s${NC} : %b   ${WH}%-5s${NC} : %b   ${WH}%-8s${NC} : ${TH}%-5s${NC}\n" \
        "PROXY" "$(svc_on_off ssh-ws)" "SSH" "$(svc_on_off ssh)" "ACCOUNT" "$ssh_cnt"
    printf "${WH}%-6s${NC} : %b   ${WH}%-5s${NC} : %b   ${WH}%-8s${NC} : ${TH}%-5s${NC}\n" \
        "NGINX" "$(svc_on_off nginx)" "XRAY" "$(svc_on_off xray)" "ACCOUNT" "$xray_cnt"
    print_dbl
    printf "${TH}(1)${NC}  ${WH}%-24s${NC} ${TH}(6)${NC}  ${WH}%-24s${NC}\n" "SSH/OPENVPN" "SERVICE STATUS"
    printf "${TH}(2)${NC}  ${WH}%-24s${NC} ${TH}(7)${NC}  ${WH}%-24s${NC}\n" "XRAY MANAGER" "LIMIT MONITOR"
    printf "${TH}(3)${NC}  ${WH}%-24s${NC} ${TH}(8)${NC}  ${WH}%-24s${NC}\n" "CHANGE DOMAIN" "RESTART SERVICE"
    printf "${TH}(4)${NC}  ${WH}%-24s${NC} ${TH}(9)${NC}  ${WH}%-24s${NC}\n" "CHANGE WARNA" "BACKUP & RESTORE"
    printf "${TH}(5)${NC}  ${WH}%-24s${NC} ${TH}(10)${NC} ${WH}%-24s${NC}\n" "WIREGUARD" "BANNER & CLIENT"
    print_sgl
    printf "     ${RD}[ REBOOT SYSTEM (r) ]${NC}              ${WH}[ EXIT (x) ]${NC}\n"
    print_dbl
    echo -e "${TH2}╭──────────────────────────────────────────────────────────╮${NC}"
    echo -e "${TH2}│${NC}   ${TH}Kesuksesan datang bagi mereka yang bersabar.${NC}           ${TH2}│${NC}"
    echo -e "${TH2}╰──────────────────────────────────────────────────────────╯${NC}"
    echo ""
}

# =====================================================================
# SUBMENU 1: SSH - OPENSSH - OPENVPN
# =====================================================================
menu_ssh() {
    while true; do
        clear
        local ip_badge kill_badge
        [[ "$LIMIT_IP_ENABLED" -eq 1 ]] && ip_badge="${GR}ON ${NC}" || ip_badge="${RD}OFF${NC}"
        [[ "$AUTO_KILL_LOCK" -eq 1 ]] && kill_badge="${GR}ON ${NC}" || kill_badge="${RD}OFF${NC}"

        print_dbl
        print_center "[ SSH - OPENSSH - OPENVPN ]" "$TH"
        print_dbl
        print_sgl
        print_center "[ ACCOUNT MANAGEMENT ]" "$WH"
        print_sgl
        echo ""
        printf "${TH}(1)${NC}  ${WH}%-23s${NC} ${TH}(5)${NC}  ${WH}%-23s${NC}\n" "Check Users" "Trial Account"
        printf "${TH}(2)${NC}  ${WH}%-23s${NC} ${TH}(6)${NC}  ${WH}%-23s${NC}\n" "Create Account" "List Accounts"
        printf "${TH}(3)${NC}  ${WH}%-23s${NC} ${TH}(7)${NC}  ${WH}%-23s${NC}\n" "Delete Account" "Expired Accounts"
        printf "${TH}(4)${NC}  ${WH}%-23s${NC}\n" "Renew Account"
        echo ""
        print_sgl
        print_center "[ SECURITY & SETTINGS ]" "$WH"
        print_sgl
        echo ""
        printf "${TH}(8)${NC}  ${WH}%-23s${NC} ${TH}(11)${NC} ${WH}Toggle Limit IP  [%b]${NC}\n" "Lock Account" "$ip_badge"
        printf "${TH}(9)${NC}  ${WH}%-23s${NC} ${TH}(12)${NC} ${WH}Auto Kill Lock   [%b]${NC}\n" "Unlock Account" "$kill_badge"
        printf "${TH}(10)${NC} ${WH}%-23s${NC}\n" "Edit Limit IP & Quota"
        echo ""
        print_sgl
        print_center "[ OTHER OPTIONS ]" "$WH"
        print_sgl
        echo ""
        printf "${TH}(13)${NC} ${WH}%-23s${NC} ${TH}(14)${NC} ${WH}%-23s${NC}\n" "Account Details" "Check Login / Active"
        echo ""
        printf "   ${TH}(15)${NC} ${WH}%-23s${NC} ${RD}(x)${NC} ${WH}%-20s${NC}\n" "Back to Main Menu" "Exit"
        print_dbl
        echo ""
        read -rp "Select From Options [1-15 or x] : " SOPT
        case "$SOPT" in
            1|14)
                clear
                /usr/local/bin/ssh-mgr check-login
                pause_enter
                ;;
            2)
                clear
                print_center "[ CREATE SSH / WS / SSL / OPENVPN ]" "$TH"
                print_sgl
                read -rp "Username               : " U
                read -rp "Password               : " P
                read -rp "Masa Aktif (hari)      : " D
                read -rp "Limit IP (0=unlimited) : " LIP
                read -rp "Limit Kuota GB (0=unl) : " QGB
                clear
                /usr/local/bin/ssh-mgr add "$U" "$P" "${D:-30}" d "${LIP:-0}" "${QGB:-0}"
                pause_enter
                ;;
            3)
                clear
                /usr/local/bin/ssh-mgr list
                echo ""
                read -rp "Username yang dihapus  : " U
                [[ -n "$U" ]] && /usr/local/bin/ssh-mgr del "$U"
                pause_enter
                ;;
            4)
                clear
                /usr/local/bin/ssh-mgr list
                echo ""
                read -rp "Username               : " U
                read -rp "Tambah Hari            : " D
                [[ -n "$U" ]] && /usr/local/bin/ssh-mgr renew "$U" "${D:-30}"
                pause_enter
                ;;
            5)
                clear
                print_center "[ TRIAL SSH / WS / SSL / OPENVPN ]" "$TH"
                print_sgl
                read -rp "Durasi Trial (menit, default 60) : " M
                read -rp "Limit IP (0=unlimited)           : " LIP
                read -rp "Limit Kuota GB (0=unlimited)     : " QGB
                local RAND U
                RAND=$(tr -dc 'a-z0-9' </dev/urandom | head -c 4)
                U="trial-${RAND}"
                clear
                /usr/local/bin/ssh-mgr add "$U" "1234" "${M:-60}" m "${LIP:-1}" "${QGB:-0}"
                pause_enter
                ;;
            6)
                clear
                /usr/local/bin/ssh-mgr list
                pause_enter
                ;;
            7)
                clear
                /usr/local/bin/ssh-mgr expired
                echo ""
                read -rp "Hapus semua akun expired? [y/N]: " PRG
                [[ "$PRG" =~ ^[Yy]$ ]] && /usr/local/bin/ssh-mgr expired purge
                pause_enter
                ;;
            8)
                clear
                /usr/local/bin/ssh-mgr list
                echo ""
                read -rp "Username yang di-lock  : " U
                [[ -n "$U" ]] && /usr/local/bin/ssh-mgr lock "$U"
                pause_enter
                ;;
            9)
                clear
                /usr/local/bin/ssh-mgr list
                echo ""
                read -rp "Username yang di-unlock: " U
                [[ -n "$U" ]] && /usr/local/bin/ssh-mgr unlock "$U"
                pause_enter
                ;;
            10)
                clear
                /usr/local/bin/ssh-mgr list
                echo ""
                read -rp "Username               : " U
                read -rp "Limit IP (0=unlimited) : " LIP
                read -rp "Limit Kuota GB (0=unl) : " QGB
                [[ -n "$U" ]] && /usr/local/bin/ssh-mgr edit-limit "$U" "${LIP:-0}" "${QGB:-0}"
                pause_enter
                ;;
            11)
                LIMIT_IP_ENABLED=$(( 1 - LIMIT_IP_ENABLED ))
                save_conf
                ;;
            12)
                AUTO_KILL_LOCK=$(( 1 - AUTO_KILL_LOCK ))
                save_conf
                ;;
            13)
                clear
                /usr/local/bin/ssh-mgr list
                echo ""
                read -rp "Username               : " U
                clear
                [[ -n "$U" ]] && /usr/local/bin/ssh-mgr details "$U"
                pause_enter
                ;;
            15) return ;;
            x|X|0) exit 0 ;;
            *) echo "Pilihan tidak valid."; sleep 1 ;;
        esac
    done
}

# =====================================================================
# SUBMENU 2: XRAY MANAGER (VMESS / VLESS / TROJAN)
# =====================================================================
menu_xray() {
    while true; do
        clear
        local q_badge
        [[ "$LIMIT_QUOTA_ENABLED" -eq 1 ]] && q_badge="${GR}ON ${NC}" || q_badge="${RD}OFF${NC}"

        print_dbl
        print_center "[ XRAY - VMESS - VLESS - TROJAN ]" "$TH"
        print_dbl
        print_sgl
        print_center "[ ACCOUNT MANAGEMENT ]" "$WH"
        print_sgl
        echo ""
        printf "${TH}(1)${NC}  ${WH}%-23s${NC} ${TH}(6)${NC}  ${WH}%-23s${NC}\n" "Create VMess" "Trial Trojan (Menit)"
        printf "${TH}(2)${NC}  ${WH}%-23s${NC} ${TH}(7)${NC}  ${WH}%-23s${NC}\n" "Trial VMess (Menit)" "List Accounts"
        printf "${TH}(3)${NC}  ${WH}%-23s${NC} ${TH}(8)${NC}  ${WH}%-23s${NC}\n" "Create VLESS" "Delete Account"
        printf "${TH}(4)${NC}  ${WH}%-23s${NC} ${TH}(9)${NC}  ${WH}%-23s${NC}\n" "Trial VLESS (Menit)" "Renew Account"
        printf "${TH}(5)${NC}  ${WH}%-23s${NC}\n" "Create Trojan"
        echo ""
        print_sgl
        print_center "[ SECURITY & SETTINGS ]" "$WH"
        print_sgl
        echo ""
        printf "${TH}(10)${NC} ${WH}%-23s${NC} ${TH}(13)${NC} ${WH}%-23s${NC}\n" "Lock Account" "Account Details"
        printf "${TH}(11)${NC} ${WH}%-23s${NC} ${TH}(14)${NC} ${WH}Limit Quota      [%b]${NC}\n" "Unlock Account" "$q_badge"
        printf "${TH}(12)${NC} ${WH}%-23s${NC}\n" "Edit Limit IP & Quota"
        echo ""
        printf "   ${TH}(15)${NC} ${WH}%-23s${NC} ${RD}(x)${NC} ${WH}%-20s${NC}\n" "Back to Main Menu" "Exit"
        print_dbl
        echo ""
        read -rp "Select From Options [1-15 or x] : " XOPT
        case "$XOPT" in
            1|3|5)
                local P="vmess"
                [[ "$XOPT" == "3" ]] && P="vless"
                [[ "$XOPT" == "5" ]] && P="trojan"
                clear
                print_center "[ CREATE ${P^^} (PER UUID) ]" "$TH"
                print_sgl
                read -rp "Username               : " XUSER
                read -rp "Masa Aktif (hari)      : " XDAYS
                read -rp "Limit IP (0=unlimited) : " LIP
                read -rp "Limit Kuota GB (0=unl) : " QGB
                clear
                /usr/local/bin/xray-mgr add "$P" "$XUSER" "${XDAYS:-30}" d "${LIP:-0}" "${QGB:-0}"
                pause_enter
                ;;
            2|4|6)
                local P="vmess"
                [[ "$XOPT" == "4" ]] && P="vless"
                [[ "$XOPT" == "6" ]] && P="trojan"
                clear
                print_center "[ TRIAL ${P^^} (MENIT) ]" "$TH"
                print_sgl
                read -rp "Durasi Trial (menit, default 60) : " XMINS
                read -rp "Limit IP (0=unlimited)           : " LIP
                read -rp "Limit Kuota GB (0=unlimited)     : " QGB
                local XUSER="trial-$(tr -dc 'a-z0-9' </dev/urandom | head -c 4)"
                clear
                /usr/local/bin/xray-mgr add "$P" "$XUSER" "${XMINS:-60}" m "${LIP:-1}" "${QGB:-0}"
                pause_enter
                ;;
            7)
                clear
                /usr/local/bin/xray-mgr list
                pause_enter
                ;;
            8)
                clear
                /usr/local/bin/xray-mgr list
                echo ""
                read -rp "Protokol (vmess/vless/trojan): " P
                read -rp "Username                     : " XUSER
                [[ -n "$P" && -n "$XUSER" ]] && /usr/local/bin/xray-mgr del "$P" "$XUSER"
                pause_enter
                ;;
            9)
                clear
                /usr/local/bin/xray-mgr list
                echo ""
                read -rp "Protokol (vmess/vless/trojan): " P
                read -rp "Username                     : " XUSER
                read -rp "Tambah Hari                  : " XDAYS
                [[ -n "$P" && -n "$XUSER" ]] && /usr/local/bin/xray-mgr renew "$P" "$XUSER" "${XDAYS:-30}"
                pause_enter
                ;;
            10)
                clear
                /usr/local/bin/xray-mgr list
                echo ""
                read -rp "Protokol (vmess/vless/trojan): " P
                read -rp "Username                     : " XUSER
                [[ -n "$P" && -n "$XUSER" ]] && /usr/local/bin/xray-mgr lock "$P" "$XUSER"
                pause_enter
                ;;
            11)
                clear
                /usr/local/bin/xray-mgr list
                echo ""
                read -rp "Protokol (vmess/vless/trojan): " P
                read -rp "Username                     : " XUSER
                [[ -n "$P" && -n "$XUSER" ]] && /usr/local/bin/xray-mgr unlock "$P" "$XUSER"
                pause_enter
                ;;
            12)
                clear
                /usr/local/bin/xray-mgr list
                echo ""
                read -rp "Protokol (vmess/vless/trojan): " P
                read -rp "Username                     : " XUSER
                read -rp "Limit IP (0=unlimited)       : " LIP
                read -rp "Limit Kuota GB (0=unlimited) : " QGB
                [[ -n "$P" && -n "$XUSER" ]] && /usr/local/bin/xray-mgr edit-limit "$P" "$XUSER" "${LIP:-0}" "${QGB:-0}"
                pause_enter
                ;;
            13)
                clear
                /usr/local/bin/xray-mgr list
                echo ""
                read -rp "Protokol (vmess/vless/trojan): " P
                read -rp "Username                     : " XUSER
                clear
                [[ -n "$P" && -n "$XUSER" ]] && /usr/local/bin/xray-mgr details "$P" "$XUSER"
                pause_enter
                ;;
            14)
                LIMIT_QUOTA_ENABLED=$(( 1 - LIMIT_QUOTA_ENABLED ))
                save_conf
                ;;
            15) return ;;
            x|X|0) exit 0 ;;
            *) echo "Pilihan tidak valid."; sleep 1 ;;
        esac
    done
}

# =====================================================================
# OTHER MENUS (DOMAIN, WARNA, WIREGUARD, STATUS, LIMIT, BACKUP, BANNER)
# =====================================================================
menu_domain() {
    clear
    print_dbl
    print_center "[ CHANGE DOMAIN & SSL (ACME.SH) ]" "$TH"
    print_dbl
    read -rp "Masukkan domain baru: " NEWDOMAIN
    [[ -z "$NEWDOMAIN" ]] && echo "Domain kosong, dibatalkan." && sleep 1 && return

    echo "[*] Mengecek DNS pointing domain $NEWDOMAIN -> $MY_IP (maks 30 percobaan)..."
    local RESOLVED=0
    for i in $(seq 1 30); do
        local DNS_IP
        DNS_IP=$(getent ahostsv4 "$NEWDOMAIN" 2>/dev/null | awk '{print $1}' | head -n1)
        if [[ "$DNS_IP" == "$MY_IP" ]]; then
            echo -e "${GR}[+] Verifikasi DNS berhasil ($NEWDOMAIN -> $DNS_IP) pada percobaan ke-$i!${NC}"
            RESOLVED=1
            break
        fi
        echo "  [Percobaan $i/30] DNS terbaca: ${DNS_IP:-kosong} (target: $MY_IP), menunggu 2 detik..."
        sleep 2
    done

    if [[ $RESOLVED -eq 0 ]]; then
        echo -e "${YL}[!] DNS belum mengarah langsung ke $MY_IP (atau pakai Cloudflare proxy).${NC}"
        read -rp "Tetap lanjut update domain? [y/N]: " CONT
        [[ ! "$CONT" =~ ^[Yy]$ ]] && return
    fi

    sed -i "s/server_name [^;]*/server_name $NEWDOMAIN _/g" "$NGINX_CONF"
    if nginx -t && systemctl reload nginx; then
        echo -e "${GR}[+] Domain nginx diubah ke: $NEWDOMAIN${NC}"
    else
        echo -e "${RD}[-] Config nginx error!${NC}"
        pause_enter
        return
    fi

    if [[ -x /root/.acme.sh/acme.sh ]]; then
        echo "[*] Menerbitkan sertifikat SSL Let's Encrypt via acme.sh untuk $NEWDOMAIN..."
        mkdir -p /var/www/html /etc/haproxy
        if /root/.acme.sh/acme.sh --issue --server letsencrypt -d "$NEWDOMAIN" -w /var/www/html --force; then
            /root/.acme.sh/acme.sh --install-cert -d "$NEWDOMAIN" \
                --fullchain-file /etc/haproxy/fullchain.pem \
                --key-file /etc/haproxy/privkey.pem \
                --reloadcmd "cat /etc/haproxy/fullchain.pem /etc/haproxy/privkey.pem > /etc/haproxy/hap.pem && chmod 600 /etc/haproxy/hap.pem && (systemctl reload haproxy 2>/dev/null || systemctl restart haproxy)"
            systemctl reload nginx
            echo -e "${GR}[+] Sertifikat SSL berhasil diterbitkan dan dipasang ke HAProxy via acme.sh!${NC}"
        else
            echo -e "${YL}[!] acme.sh gagal (pastikan port 80 terbuka & DNS tidak diproxy Cloudflare saat issue).${NC}"
        fi
    else
        echo -e "${YL}[!] acme.sh belum terinstall.${NC}"
    fi
    pause_enter
}

menu_warna() {
    clear
    print_dbl
    print_center "[ CHANGE TEMA WARNA ]" "$TH"
    print_dbl
    echo "  (1) Blue   (Default)"
    echo "  (2) Cyan"
    echo "  (3) Purple"
    echo "  (4) Green"
    echo "  (5) Red"
    echo "  (6) Yellow"
    echo ""
    read -rp "Pilih warna [1-6]: " WOPT
    case "$WOPT" in
        1) THEME="blue" ;;
        2) THEME="cyan" ;;
        3) THEME="purple" ;;
        4) THEME="green" ;;
        5) THEME="red" ;;
        6) THEME="yellow" ;;
        *) return ;;
    esac
    save_conf
    set_theme_colors
}

menu_wireguard() {
    clear
    print_dbl
    print_center "[ WIREGUARD CONFIG GENERATOR ]" "$TH"
    print_dbl
    read -rp "Nama Client WireGuard: " CNAME
    [[ -z "$CNAME" ]] && return
    mkdir -p /root/wg-clients
    local CPREV CPUB SPUB LAST CIP CFG
    CPREV=$(wg genkey)
    CPUB=$(echo "$CPREV" | wg pubkey)
    SPUB=$(cat /etc/wireguard/server_public.key)
    LAST=$(grep -oP '10\.8\.0\.\K[0-9]+' /etc/wireguard/wg0.conf | sort -n | tail -1)
    CIP="10.8.0.$((LAST + 1))"
    cat >> /etc/wireguard/wg0.conf << PEERCFG

# Client: $CNAME
[Peer]
PublicKey = $CPUB
AllowedIPs = $CIP/32
PEERCFG
    wg syncconf wg0 <(wg-quick strip wg0)
    CFG="/root/wg-clients/${CNAME}.conf"
    cat > "$CFG" << WGCLIENT
[Interface]
PrivateKey = $CPREV
Address = $CIP/24
DNS = 1.1.1.1, 8.8.8.8

[Peer]
PublicKey = $SPUB
Endpoint = $MY_IP:51820
AllowedIPs = 0.0.0.0/0
PersistentKeepalive = 25
WGCLIENT
    clear
    echo "Config WireGuard: $CFG"
    echo ""
    qrencode -t ansiutf8 < "$CFG"
    pause_enter
}

menu_status_detail() {
    clear
    print_dbl
    print_center "[ DETAIL STATUS SEMUA SERVICE ]" "$TH"
    print_dbl
    for pair in \
        "ssh (OpenSSH :22/109/143/442)|ssh" \
        "ssh-ws (:2082->143)|ssh-ws" \
        "haproxy (:443 TLS/SSL)|haproxy" \
        "nginx (:80/:8443)|nginx" \
        "badvpn-7100|badvpn-7100" \
        "badvpn-7200|badvpn-7200" \
        "badvpn-7300|badvpn-7300" \
        "wg-quick@wg0 (:51820)|wg-quick@wg0" \
        "openvpn@server (:1194)|openvpn@server" \
        "vnstat (Bandwidth)|vnstat" \
        "xray|xray"; do
        local label="${pair%%|*}" svc="${pair##*|}" st_txt
        if systemctl is-active "$svc" >/dev/null 2>&1; then
            st_txt="${GR}RUNNING${NC}"
        else
            st_txt="${RD}STOPPED${NC}"
        fi
        printf "  %-32s : %b\n" "$label" "$st_txt"
    done
    print_dbl
    pause_enter
}

menu_limit_monitor() {
    clear
    print_dbl
    print_center "[ LIMIT IP & KUOTA MONITOR ]" "$TH"
    print_dbl
    echo -e "  Limit IP    : $([[ "$LIMIT_IP_ENABLED" -eq 1 ]] && echo -e "${GR}ON${NC}" || echo -e "${RD}OFF${NC}")"
    echo -e "  Limit Kuota : $([[ "$LIMIT_QUOTA_ENABLED" -eq 1 ]] && echo -e "${GR}ON${NC}" || echo -e "${RD}OFF${NC}")"
    echo -e "  Auto Lock   : $([[ "$AUTO_KILL_LOCK" -eq 1 ]] && echo -e "${GR}ON (Lock)${NC}" || echo -e "${YL}OFF (Kick only)${NC}")"
    print_sgl
    echo "  [ Jalankan pengecekan manual sekarang? ]"
    read -rp "  [1] Jalankan limit-guard  [2] Lihat log pelanggaran  [0] Kembali : " LOPT
    case "$LOPT" in
        1)
            /usr/local/bin/limit-guard
            echo -e "${GR}[+] Pengecekan limit selesai.${NC}"
            pause_enter
            ;;
        2)
            clear
            echo "=== LOG LIMIT (/var/log/tunnel-limit.log) ==="
            tail -n 30 /var/log/tunnel-limit.log 2>/dev/null || echo "Belum ada log."
            pause_enter
            ;;
        *) return ;;
    esac
}

menu_restart_all() {
    echo "[*] Merestart semua service..."
    sshd -t 2>/dev/null && systemctl restart ssh
    systemctl restart ssh-ws nginx haproxy badvpn-7100 badvpn-7200 badvpn-7300 vnstat 2>/dev/null || true
    systemctl reset-failed xray 2>/dev/null || true
    systemctl restart xray 2>/dev/null || true
    systemctl restart wg-quick@wg0 2>/dev/null || true
    systemctl restart openvpn@server 2>/dev/null || true
    echo -e "${GR}[+] Semua service selesai direstart!${NC}"
    sleep 1
}

menu_backup() {
    clear
    print_dbl
    print_center "[ BACKUP & RESTORE DATA ]" "$TH"
    print_dbl
    echo "  [1] Buat Backup (/root/backup-tunnel.tar.gz)"
    echo "  [2] Restore dari /root/backup-tunnel.tar.gz"
    echo "  [0] Kembali"
    echo ""
    read -rp "Pilih [0-2]: " BOPT
    case "$BOPT" in
        1)
            tar -czf /root/backup-tunnel.tar.gz /etc/tunnel /usr/local/etc/xray /etc/openvpn /etc/wireguard /etc/haproxy 2>/dev/null
            echo -e "${GR}[+] Backup tersimpan: /root/backup-tunnel.tar.gz${NC}"
            pause_enter
            ;;
        2)
            if [[ -f /root/backup-tunnel.tar.gz ]]; then
                tar -xzf /root/backup-tunnel.tar.gz -C /
                /usr/local/bin/ssh-mgr sync-iptables
                menu_restart_all
                echo -e "${GR}[+] Restore selesai!${NC}"
            else
                echo -e "${RD}[-] File /root/backup-tunnel.tar.gz tidak ditemukan.${NC}"
            fi
            pause_enter
            ;;
        *) return ;;
    esac
}

menu_banner_client() {
    clear
    print_dbl
    print_center "[ BANNER SSH & NAMA CLIENT ]" "$TH"
    print_dbl
    echo "  [1] Ubah Nama Client Header (sekarang: ${CLIENT_NAME})"
    echo "  [2] Ubah Banner SSH (/etc/issue.net)"
    echo "  [0] Kembali"
    echo ""
    read -rp "Pilih [0-2]: " COPT
    case "$COPT" in
        1)
            read -rp "Nama Client baru: " NCNAME
            if [[ -n "$NCNAME" ]]; then
                CLIENT_NAME="$NCNAME"
                save_conf
                echo -e "${GR}[+] Nama client diubah ke: $CLIENT_NAME${NC}"
            fi
            pause_enter
            ;;
        2)
            echo "Masukkan teks banner baru (1 baris atau ketik selesai, akhiri Ctrl+D):"
            cat > /etc/issue.net
            sshd -t 2>/dev/null && systemctl reload ssh
            echo -e "${GR}[+] Banner /etc/issue.net diperbarui!${NC}"
            pause_enter
            ;;
        *) return ;;
    esac
}

# =====================================================================
# MAIN LOOP
# =====================================================================
while true; do
    show_main_menu
    read -rp "Select From option [1-10, r, or x] : " OPT
    case "$OPT" in
        1) menu_ssh ;;
        2) menu_xray ;;
        3) menu_domain ;;
        4) menu_warna ;;
        5) menu_wireguard ;;
        6) menu_status_detail ;;
        7) menu_limit_monitor ;;
        8) menu_restart_all ;;
        9) menu_backup ;;
        10) menu_banner_client ;;
        r|R)
            read -rp "Yakin reboot server sekarang? [y/N]: " RB
            [[ "$RB" =~ ^[Yy]$ ]] && reboot
            ;;
        x|X|0) exit 0 ;;
        *) echo "Pilihan tidak valid."; sleep 1 ;;
    esac
done
MENUEOF
chmod +x /usr/bin/menu

# ===========================================================
# SELESAI
# ===========================================================
clear
echo -e "${CYAN}====================================================${NC}"
echo -e "${GREEN}[V] INSTALASI BERHASIL! SEMUA SERVICE AKTIF!        ${NC}"
echo -e "${CYAN}====================================================${NC}"
echo ""
echo -e "  IP Server    : ${YELLOW}${MY_IP}${NC}"
echo -e "  Domain       : ${YELLOW}${DOMAIN}${NC} (ganti via menu -> [9])"
echo ""
echo -e "  OpenSSH      : ${CYAN}22 | 109 | 143 | 442${NC}"
echo -e "  SSH SSL      : ${CYAN}443 (Direct SSL/TLS -> OpenSSH)${NC}"
echo -e "  SSH-WS HTTP  : ${CYAN}ws://${DOMAIN}:80/ssh-ws (atau /)${NC}"
echo -e "  SSH-WS TLS   : ${CYAN}wss://${DOMAIN}:443/ssh-ws (atau /)${NC}"
echo -e "  BadVPN UDP   : ${CYAN}7100 | 7200 | 7300${NC}"
echo -e "  OpenVPN      : ${CYAN}1194/UDP (config: /root/client-udp-1194.ovpn)${NC}"
echo -e "  WireGuard    : ${CYAN}51820/UDP${NC}"
echo ""
echo -e "  VLESS WS     : ${CYAN}:80/443 path /vless-ws${NC}"
echo -e "  VMess WS     : ${CYAN}:80/443 path /vmess-ws${NC}"
echo -e "  Trojan WS    : ${CYAN}:80/443 path /trojan-ws${NC}"
echo -e "  Shadowsocks  : ${CYAN}:8388 chacha20-ietf-poly1305${NC}"
echo ""
echo -e "  UUID Default : ${YELLOW}${DEFAULT_UUID}${NC}"
echo -e "  Ketik ${GREEN}'menu'${NC} di terminal untuk panel kontrol!"
echo -e "${CYAN}====================================================${NC}"
