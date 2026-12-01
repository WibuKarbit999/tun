# Multi-Protocol Tunneling Suite (100% Pure Bash)

Autoscript tunneling server **100% pure Bash (tanpa Python)** untuk Ubuntu 20.04/22.04/24.04 & Debian 11/12/13.

## Struktur Folder
```text
.
├── setup.sh                  # Installer utama
├── versi                     # Versi script
├── update.sh                 # Update menu/manager tanpa install ulang (akun aman)
├── config/
│   ├── banner.txt            # Banner OpenSSH (/etc/issue.net)
│   ├── haproxy.cfg           # HAProxy ALPN (h2, http/1.1, SSH-SSL)
│   ├── nginx-tunneling.conf  # Nginx reverse proxy (:80, :8443, :8444)
│   └── sshd-tunnel.conf      # OpenSSH multi-port & legacy KEX
├── install/
│   ├── system.sh             # BBR, dependencies, vnstat, OpenSSH
│   ├── badvpn.sh             # BadVPN UDPGW (7100, 7200, 7300)
│   ├── nginx-haproxy.sh      # ssh-ws, acme.sh, Nginx, HAProxy
│   ├── vpn.sh                # WireGuard & OpenVPN PAM
│   └── xray.sh               # Xray-Core, managers, limit-guard, menu
├── sshws/
│   ├── ssh-ws                # Pure-Bash Enhanced SSH-WS proxy
│   └── ssh-ws.service        # Systemd unit ssh-ws
└── menu/
    ├── tunnel-lib            # Fungsi bersama (warna, tabel Check Users, helper kuota)
    ├── menu                  # Panel kontrol interaktif
    ├── ssh-mgr               # Pengelola akun SSH/OVPN + Limit IP & Kuota
    ├── xray-mgr              # Pengelola akun Xray per-UUID + Limit IP & Kuota
    └── limit-guard           # Penegak Limit IP & Kuota otomatis (cron 1m)
```

## Fitur Utama
- **OpenSSH Multi-Port (`22`, `109`, `143`, `442`)**: Banner + algoritma legacy (`diffie-hellman-group14-sha1`, `ssh-rsa`, `aes128-cbc`) untuk client Android.
- **Universal `ssh-ws` (`80` & `443`)**: Mendukung semua variasi payload (`/`, `/ssh-ws`, `/trace`, `/cdn-cgi/trace`, double/split payload CDN, `Upgrade: ws` maupun `websocket`).
- **HAProxy (`:443`) ALPN `h2,http/1.1` + Nginx (`:80`, `:8443`, `:8444` proxy_protocol)**: Real-IP forwarding untuk SSH-SSL Direct, HTTP/1.1, dan HTTP/2.
- **Xray Core (`WS`, `gRPC`, `HTTPUpgrade`, `XHTTP`, `Shadowsocks`)**:
  - WS (`80`/`443`): `/vless`, `/vmess`, `/trojan`
  - gRPC (`443` H2): `vless-grpc`, `vmess-grpc`, `trojan-grpc`
  - HTTPUpgrade (`80`/`443`): `/vless-hu`, `/vmess-hu`, `/trojan-hu`
  - XHTTP (`80`/`443`): `/vless-xhttp`, `/vmess-xhttp`, `/trojan-xhttp`
  - Shadowsocks (`8388` `chacha20-ietf-poly1305`)
- **OpenVPN (`1194/UDP` PAM Auth)** terpadu dengan akun SSH/WS/SSL (`/root/client-udp-1194.ovpn`) + **WireGuard (`51820/UDP`)** + **BadVPN (`7100/7200/7300`)**.
- **SSL Otomatis via `acme.sh`** (Let's Encrypt, pure shell) + verifikasi DNS 1–30x.
- **Limit IP & Limit Kuota GB (`0 = unlimited`)** + **Trial per Menit** untuk SSH/WS/OVPN dan Xray (VMess, VLESS, Trojan, Shadowsocks per-user).
- **Check Users**: tabel `Username | Kuota (pakai/limit) | Limit IP | Login IP` di menu SSH & Xray.
- **Limit IP**: melebihi batas => akun di-**lock `LOCK_HOURS` jam** (atur di menu *Auto Lock*), lalu dibuka otomatis.
- **Kuota habis**: akun **tidak di-lock**; koneksi tetap hidup tetapi internetnya diblokir (timeout).
  SSH = iptables per-UID (sesi SSH dibiarkan), OpenVPN = iptables per IP virtual, Xray = routing user -> blackhole.
- **Change Limit IP / Change Limit Kuota** (`50` = set 50GB, `+50` = tambah 50GB tanpa reset pemakaian), **Lock / Unlock**, **Renew** (kuota baru + reset 0 + masa aktif hari).

## Update dari versi lama
```bash
cd /tmp/tun && git pull   # atau salin file baru
bash update.sh
```
Catatan Login IP: Xray dihitung dari IP unik di access log (3 menit terakhir); SSH-WS/SSH-SSL terlihat dari `127.0.0.1` sehingga dihitung per koneksi.

## Instalasi
Jalankan sebagai `root` (otomatis `apt update`, install `curl wget git screen`, dan menjalankan installer di dalam `screen` agar aman jika SSH terputus):
```bash
apt update -y && apt install -y curl wget git screen && screen -S install git clone --depth 1 https://github.com/WibuKarbit999/tun.git /tmp/tun && chmod +x /tmp/tun/setup.sh && bash /tmp/tun/setup.sh; echo ''; echo 'Selesai. Tekan Enter untuk menutup screen.'; read"
```
Jika SSH terputus di tengah jalan, login ulang lalu sambung lagi ke proses instalasi dengan:
```bash
screen -r install
```
Setelah selesai, ketik `menu` untuk membuka panel kontrol.
