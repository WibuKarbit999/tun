#!/usr/bin/env bash
set -euo pipefail

YELLOW="${YELLOW:-\033[0;33m}"
NC="${NC:-\033[0m}"

echo -e "${YELLOW}[6/7] Setup SSH UDP Custom (:36712)...${NC}"

case "$(uname -m)" in
    x86_64|amd64) ARCH="amd64" ;;
    aarch64|arm64) ARCH="arm64" ;;
    *)
        echo "[!] Arsitektur $(uname -m) tidak didukung untuk udp-custom, lewati."
        exit 0
        ;;
esac

mkdir -p /etc/udp-custom

if [[ ! -x /usr/local/bin/udp-custom ]]; then
    TMP_BIN=$(mktemp)
    DOWNLOADED=0
    if [[ "$ARCH" == "amd64" ]]; then
        URLS=(
            "https://raw.githubusercontent.com/http-custom/udp-custom/main/bin/udp-custom-linux-amd64"
            "https://github.com/Haris131/UDP-Custom/raw/main/udp-custom-linux-amd64"
        )
    else
        URLS=(
            "https://raw.githubusercontent.com/powermx/udp-custom-arm64/main/udp-custom-linux-arm64"
            "https://raw.githubusercontent.com/http-custom/udp-custom/main/bin/udp-custom-linux-arm64"
        )
    fi
    for url in "${URLS[@]}"; do
        if curl -fsSL --max-time 30 "$url" -o "$TMP_BIN" 2>/dev/null; then
            if [[ -s "$TMP_BIN" && "$(od -An -tx1 -N4 "$TMP_BIN" 2>/dev/null | tr -d ' \n')" == "7f454c46" ]]; then
                mv "$TMP_BIN" /usr/local/bin/udp-custom
                chmod +x /usr/local/bin/udp-custom
                DOWNLOADED=1
                break
            fi
        fi
    done
    rm -f "$TMP_BIN"
    if [[ "$DOWNLOADED" -ne 1 ]]; then
        echo "[!] Gagal mengunduh binary udp-custom (${ARCH}); lewati tanpa membatalkan instalasi."
        exit 0
    fi
fi

cat <<'EOF' > /etc/udp-custom/config.json
{
  "listen": ":36712",
  "stream_buffer": 33554432,
  "receive_buffer": 83886080,
  "auth": {
    "mode": "passwords"
  }
}
EOF
chmod 644 /etc/udp-custom/config.json

cat <<'EOF' > /etc/systemd/system/udp-custom.service
[Unit]
Description=UDP Custom Server (SSH UDP :36712)
After=network.target

[Service]
User=root
Type=simple
ExecStart=/usr/local/bin/udp-custom server -exclude 53,68,1194,7100,7200,7300,8388,36712
WorkingDirectory=/etc/udp-custom/
Restart=always
RestartSec=2s

[Install]
WantedBy=multi-user.target
EOF

DEFAULT_IFACE="${DEFAULT_IFACE:-$(ip route show default 2>/dev/null | awk '{print $5}' | head -n1)}"
[[ -z "$DEFAULT_IFACE" ]] && DEFAULT_IFACE="eth0"

if command -v iptables >/dev/null 2>&1; then
    iptables -t nat -N TUNNEL_UDP_REDIRECT 2>/dev/null || true
    iptables -t nat -F TUNNEL_UDP_REDIRECT
    for port in 53 68 1194 7100 7200 7300 8388 36712; do
        iptables -t nat -A TUNNEL_UDP_REDIRECT -p udp --dport "$port" -j RETURN
    done
    iptables -t nat -A TUNNEL_UDP_REDIRECT -p udp --dport 1:65535 -j REDIRECT --to-ports 36712
    iptables -t nat -C PREROUTING -i "$DEFAULT_IFACE" -p udp -j TUNNEL_UDP_REDIRECT 2>/dev/null || \
        iptables -t nat -A PREROUTING -i "$DEFAULT_IFACE" -p udp -j TUNNEL_UDP_REDIRECT
fi

systemctl daemon-reload
systemctl enable --now udp-custom > /dev/null 2>&1 || true
