#!/usr/bin/env bash
set -euo pipefail

echo -e "${YELLOW}[4/5] Setup WireGuard (51820/UDP) & OpenVPN (1194/UDP PAM)...${NC}"
mkdir -p /etc/wireguard
cd /etc/wireguard
umask 077
if [[ ! -f server_private.key ]]; then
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

mkdir -p /etc/openvpn/easy-rsa /var/log/openvpn /etc/openvpn/server
cp -r /usr/share/easy-rsa/* /etc/openvpn/easy-rsa/
cd /etc/openvpn/easy-rsa
./easyrsa init-pki 2>/dev/null
printf "set_var EASYRSA_BATCH 1\nset_var EASYRSA_REQ_CN vpnserver\n" >> vars
./easyrsa --batch build-ca nopass 2>/dev/null
./easyrsa --batch build-server-full server nopass 2>/dev/null
./easyrsa gen-dh 2>/dev/null
openvpn --genkey secret /etc/openvpn/ta.key 2>/dev/null
cp pki/ca.crt pki/issued/server.crt pki/private/server.key pki/dh.pem /etc/openvpn/server/
cp /etc/openvpn/ta.key /etc/openvpn/server/

cat <<'EOF' > /etc/openvpn/server.conf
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
status /var/log/openvpn/openvpn-status.log 10
status-version 2
management /run/openvpn-server.sock unix
verb 3
plugin /usr/lib/openvpn/openvpn-plugin-auth-pam.so login
verify-client-cert none
username-as-common-name
EOF
iptables -t nat -C POSTROUTING -s 10.9.0.0/24 -o "$DEFAULT_IFACE" -j MASQUERADE 2>/dev/null || \
    iptables -t nat -A POSTROUTING -s 10.9.0.0/24 -o "$DEFAULT_IFACE" -j MASQUERADE 2>/dev/null || true
systemctl enable --now openvpn@server > /dev/null 2>&1

DOMAIN=$(grep -oP 'server_name\s+\K[^;\s_]+' /etc/nginx/sites-available/tunneling 2>/dev/null | head -n1 || true)
[[ "$DOMAIN" == "yourdomain.com" || -z "$DOMAIN" ]] && DOMAIN="$MY_IP"
cat > /root/client-udp-1194.ovpn << OVPNEOF
client
dev tun
proto udp
remote ${DOMAIN} 1194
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
