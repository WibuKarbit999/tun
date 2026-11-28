# Multi-Protocol Tunneling Autoscript (100% Pure Bash)

Autoscript tunneling server **100% pure Bash (tanpa Python)** untuk Ubuntu 20.04/22.04/24.04 & Debian 11/12/13.

## Fitur Utama
- **OpenSSH Multi-Port (`22`, `109`, `143`, `442`)**: Banner `/etc/issue.net` + algoritma legacy (`diffie-hellman-group14-sha1`, `ssh-rsa`, `aes128-cbc`, `hmac-sha1`) untuk client Android (`HTTP Custom`, `HTTP Injector`, dll).
- **HAProxy (`:443`) ALPN `h2,http/1.1` + Nginx (`:80`, `:8443`, `:8444` proxy_protocol)**: Demux SSH-SSL Direct, HTTP/1.1 WebSocket & HTTPUpgrade, serta HTTP/2 gRPC & XHTTP dengan Real-IP forwarding.
- **Pure-Bash `ssh-ws` (`socat` + Bash Enhanced)**: SSH over WebSocket (`80` & `443` di `/` dan `/ssh-ws`), auto-filter sisa header split payload.
- **Xray Core (`WS`, `gRPC`, `HTTPUpgrade`, `XHTTP`, `Shadowsocks`)**:
  - WS (`80`/`443`): `/vless`, `/vmess`, `/trojan`
  - gRPC (`443` H2): `vless-grpc`, `vmess-grpc`, `trojan-grpc`
  - HTTPUpgrade (`80`/`443`): `/vless-hu`, `/vmess-hu`, `/trojan-hu`
  - XHTTP (`80`/`443` H1.1 & H2): `/vless-xhttp`, `/vmess-xhttp`, `/trojan-xhttp`
  - Shadowsocks (`8388` `chacha20-ietf-poly1305`)
- **OpenVPN (`1194/UDP` PAM Auth)** terpadu dengan akun SSH/WS/SSL (`/root/client-udp-1194.ovpn`) + **WireGuard (`51820/UDP`)** + **BadVPN (`7100/7200/7300`)**.
- **SSL Otomatis via `acme.sh`** (Let's Encrypt, pure shell) + verifikasi DNS 1–30x.
- **Limit IP & Limit Kuota GB (`0 = unlimited`)** otomatis tiap menit via `/usr/local/bin/limit-guard` (`iptables TUNNEL_QUOTA` untuk SSH & Xray Stats API untuk Xray), plus **Trial per Menit** (`systemd-run`).
- **Menu Interaktif 2-Kolom (`/usr/bin/menu`)** dengan tema warna, monitor `vnstat`, backup/restore, lock/unlock, dan renew.

## Instalasi
```bash
chmod +x autoscript-open.sh
bash autoscript-open.sh
```
Setelah selesai, ketik `menu` untuk membuka panel kontrol.
