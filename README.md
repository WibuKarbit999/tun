<div align="center">

# ✦ Multi-Protocol Tunneling Suite ✦

**Autoscript Tunneling Server — 100% Pure Bash (Zero Python)**

![Version](https://img.shields.io/badge/version-1.4.0-0ea5e9?style=for-the-badge)
![Shell](https://img.shields.io/badge/100%25-Pure%20Bash-22c55e?style=for-the-badge)
![OS](https://img.shields.io/badge/Ubuntu%2020--26%20%7C%20Debian%2011--13-6366f1?style=for-the-badge)
![Telegram Bot](https://img.shields.io/badge/Telegram%20Bot-Interactive%20Panel-26A5E4?style=for-the-badge)

*Ringan, cepat, tanpa ketergantungan Python — lengkap dengan Panel CLI, Limit IP & Kuota otomatis, Backup terenkripsi AES-256, dan Bot Telegram interaktif.*

---

[Instalasi](#-instalasi) • [Fitur & Port](#-protokol--port) • [Bot Telegram](#-bot-telegram-interaktif) • [Update](#-update-tanpa-install-ulang) • [Struktur](#-struktur-folder)

</div>

---

## ⚡ Instalasi

> **Syarat:** VPS fresh/bersih, akses **`root`**, OS **Ubuntu 20.04 / 22.04 / 24.04 / 26.04** atau **Debian 11 / 12 / 13**, dan domain yang sudah diarahkan (A record) ke IP VPS untuk SSL otomatis.

### Opsi 1 — 1 Perintah Langsung *(otomatis masuk `screen`)*
```bash
apt update -y && apt install -y wget screen && wget -qO handler-install.sh https://raw.githubusercontent.com/WibuKarbit999/tun/main/setup.sh && chmod +x handler-install.sh && screen -S install bash ./handler-install.sh <namaClient> <yourdomain.com>
```

### Opsi 2 — Masuk `screen` Secara Manual
```bash
apt update -y && apt install -y wget screen && screen -S install
```
Lalu di dalam sesi `screen`, jalankan:
```bash
wget -qO handler-install.sh https://raw.githubusercontent.com/WibuKarbit999/tun/main/setup.sh && chmod +x handler-install.sh && bash ./handler-install.sh <namaClient> <yourdomain.com>
```

> *Parameter `<namaClient>` dan `<yourdomain.com>` bersifat **opsional**:*
> - *Jika diisi, nama client langsung terpasang dan SSL Let's Encrypt langsung diterbitkan untuk domain tersebut.*
> - *Jika dikosongkan (mis. `bash ./handler-install.sh`), instalasi langsung lanjut dengan nama default dan SSL di-skip (bisa diatur nanti via menu `[02] Change Domain`). Gunakan `-` jika hanya ingin mengisi salah satu, mis. `bash ./handler-install.sh - vpn.example.com`.*
> - *Cukup install `wget` dan `screen` saja — paket lain seperti `ca-certificates`, `curl`, `git`, dan seluruh dependensi akan diinstall otomatis oleh `handler-install.sh`.*

### Jika Koneksi SSH Terputus di Tengah Instalasi
Login ulang ke VPS lalu sambungkan kembali ke sesi `screen`:
```bash
screen -r install
```
Setelah instalasi selesai, buka panel kontrol kapan saja dengan mengetik:
```bash
menu
```

---

## 🌐 Protokol & Port

| Layanan | Protokol / Transport | Port / Path |
| :--- | :--- | :--- |
| **OpenSSH** | Multi-Port + Banner + Legacy KEX Android | `22`, `109`, `143`, `442` |
| **SSH WebSocket** | Universal `ssh-ws` (CDN / Split / Double Payload) | `80`, `443` (backend `:2082`) |
| **SSH SSL / TLS** | HAProxy ALPN (`h2`, `http/1.1`, SSH-SSL Direct) | `443` |
| **OHP Server** | Open HTTP Puncher (SSH & OpenVPN) | `8181` (SSH), `8383` (OVPN) |
| **OpenVPN (PAM)** | UDP, TCP, SSL, WS-SSL | `1194/UDP`, `1194/TCP`, `990/TLS`, `443 /ovpn` |
| **Xray — WS** | VMess, VLESS, Trojan, Shadowsocks | `80`, `443` (`/vmess`, `/vless`, `/trojan`, `/ss-ws`) |
| **Xray — gRPC** | VMess, VLESS, Trojan, Shadowsocks (H2) | `443` (`vmess-grpc`, `vless-grpc`, `trojan-grpc`, `ss-grpc`) |
| **Xray — HTTPUpgrade** | VMess, VLESS, Trojan | `80`, `443` (`/vmess-hu`, `/vless-hu`, `/trojan-hu`) |
| **Xray — XHTTP** | VMess, VLESS, Trojan | `80`, `443` (`/vmess-xhttp`, `/vless-xhttp`, `/trojan-xhttp`) |
| **Shadowsocks** | Non-WS (`chacha20-ietf-poly1305`) | `8388` |
| **BadVPN UDPGW** | UDP Forwarding (Gaming / VoIP) | `7100`, `7200`, `7300` |
| **Extra (`plus/`)** | SSH UDP Custom & SlowDNS (DNSTT) *(opsional)* | `36712/UDP` (1–65535 redirect), `53/5300/UDP` |

---

## 🛡️ Fitur Unggulan

- **Auto Swapfile 2GB & Optimasi Sistem:** BBR congestion control, `gotop` monitor sistem, serta pembersihan log otomatis (`tunnel-clean`).
- **SSL Otomatis via `acme.sh`:** Let's Encrypt pure shell dengan verifikasi DNS otomatis.
- **Limit IP Otomatis (`limit-guard`):** Akun yang melebihi batas login IP otomatis di-kick dan di-lock selama `LOCK_HOURS` jam, lalu dibuka kembali secara otomatis setelah masa lock habis.
- **Limit Kuota GB (`0 = unlimited`):** Saat kuota habis, akun **tidak di-lock**; koneksi tetap hidup tetapi akses internet diblokir (timeout) via iptables per-UID (SSH), iptables IP virtual (OpenVPN), dan routing blackhole (Xray).
- **Manajemen Akun Lengkap:** Create, Trial per menit, Renew (reset kuota + tambah hari), Delete, Detail, Lock/Unlock, Change Limit IP, dan Change Limit Quota (`50` = set 50GB, `+50` = tambah 50GB tanpa reset pemakaian).
- **Backup & Restore Terenkripsi:** Enkripsi **AES-256-CBC (PBKDF2)** dengan URL download sementara + password custom, aman untuk migrasi antar VPS tanpa menimpa domain/SSL server tujuan.
- **Extra Packages (`[09] Extra Packages`):** Pasang/copot **SSH UDP Custom** dan **SlowDNS (DNSTT)** langsung dari menu tanpa instalasi ulang.

---

## 🤖 Bot Telegram Interaktif

Bot berjalan sebagai systemd service (`tg-bot.service`) dalam **100% Pure Bash** tanpa Python/Node.js, dan hanya melayani **Admin ID** yang terdaftar.

### Cara Aktivasi
1. Buat bot baru di `@BotFather` dan salin **Bot Token**.
2. Buka `menu` → **`[05] Bot Telegram`**.
3. Pilih **`[1] Atur Bot Token`** (otomatis diverifikasi ke Telegram).
4. Pilih **`[2] Atur Admin ID`** — isi manual (bisa multi-admin dipisah koma) atau pilih **Auto-deteksi** lalu kirim `/start` ke bot Anda.
5. Bot langsung aktif. Ketik `/menu` di Telegram untuk membuka panel.

### Kemampuan Bot
- **Dashboard Panel:** Menampilkan Host, IP, ISP, Lokasi, OS, Uptime, RAM, serta total akun **SSH·OVPN** dan **Xray** lengkap dengan rincian VMess, VLESS, Trojan, Shadowsocks.
- **Tombol Cepat Bawah Chat:** `☰ Menu`, `📊 Status`, `🚀 Speedtest`, dan `⚙️ Other Setting`.
- **Manajemen SSH & Xray:** Create bertahap (wizard dengan timeout 60 detik + progress bar), Trial per menit (default Limit IP 1 & Kuota 1GB), Renew, Delete, Detail, Lock, Unlock, Change Limit IP, Change Limit Quota, Daftar Akun, Tabel, dan **Check Login** teks ringkas (`Waktu | Username | Quota | Login/Limit IP`).
- **Status Server Lengkap:** Sinkron dengan menu `Running Service` (Core, OpenVPN, Xray 18 transport, Extra Packages, dan Traffic).
- **Speedtest Ookla:** Jalankan uji kecepatan langsung dari Telegram dengan progress bar.
- **Other Setting:** Backup Data (langsung membuat file lokal, URL, dan mengirim file `.tar.gz` terenkripsi + **ID Telegram**, ID File & Password ke Telegram), **Auto Backup Harian** ke Telegram (default **22:00 WIB**, jam bisa diatur bebas, dengan **ID Telegram, ID File & Password acak** di caption), **Restore Data terpisah** (`URL` / `Telegram File` / `File Lokal`), Restart semua service, dan Reboot server dengan konfirmasi.
- **Notifikasi Otomatis:** Memberi peringatan real-time saat akun **Expired**, **Kuota Habis**, **Melebihi Limit IP (Lock)**, dan **Auto-Unlock** *(akun `trial-*` tidak dinotifikasi agar tidak spam)*.

---

## 🔄 Update Tanpa Install Ulang

Memperbarui seluruh skrip menu, manager, dan bot Telegram **tanpa menghapus akun, config, maupun SSL**.

**Opsi 1 — Dari Menu:**
Buka `menu` → pilih **`[08] Update Script`**.

**Opsi 2 — 1 Perintah dari Terminal:**
```bash
rm -rf /tmp/tun-update && git clone --depth 1 https://github.com/WibuKarbit999/tun.git /tmp/tun-update && bash /tmp/tun-update/update.sh && rm -rf /tmp/tun-update
```

> **Catatan Login IP:** Xray dihitung dari IP aktif real-time (`statsonlineiplist`) + access log 3 menit terakhir; SSH-WS/SSH-SSL masuk melalui `127.0.0.1` sehingga dihitung per sesi koneksi.

---

## 📁 Struktur Folder

```text
.
├── setup.sh                  # Installer utama (8 tahap)
├── update.sh                 # Updater aman tanpa hapus akun/config
├── uninstall.sh              # Penghapus bersih seluruh komponen
├── versi                     # Nomor versi script
├── bot/
│   ├── tg-bot                # Bot Telegram interaktif (100% Pure Bash)
│   └── tg-bot.service        # Systemd unit bot Telegram
├── config/
│   ├── banner.txt            # Banner OpenSSH (/etc/issue.net)
│   ├── haproxy.cfg           # HAProxy ALPN (:443 h2/http1.1/SSH-SSL) & OVPN SSL (:990)
│   ├── nginx-tunneling.conf  # Nginx reverse proxy (:80, :8443, :8444)
│   └── sshd-tunnel.conf      # OpenSSH multi-port & legacy KEX
├── install/
│   ├── ui.sh                 # Komponen UI progress installer/updater
│   ├── swap.sh               # Auto swapfile 2GB
│   ├── system.sh             # BBR, dependencies, vnStat, OpenSSH
│   ├── gotop.sh              # Monitor sistem ringan gotop
│   ├── badvpn.sh             # BadVPN UDPGW (7100, 7200, 7300)
│   ├── nginx-haproxy.sh      # ssh-ws, acme.sh, Nginx, HAProxy
│   ├── vpn.sh                # OpenVPN (UDP/TCP/SSL/WS-SSL PAM)
│   ├── ohp.sh                # OpenVPN-WS (:2083) & OHP Server (:8181, :8383)
│   ├── udp-custom.sh         # Installer SSH UDP Custom (:36712)
│   └── xray.sh               # Xray-Core, managers, limit-guard, bot, menu
├── sshws/
│   ├── ssh-ws                # Pure-Bash Enhanced SSH-WS proxy
│   ├── ssh-ws.service        # Systemd unit ssh-ws (:2082)
│   ├── ovpn-ws               # Pure-Bash OpenVPN WebSocket proxy
│   ├── ovpn-ws.service       # Systemd unit ovpn-ws (:2083)
│   ├── ohp-handler           # Pure-Bash Open HTTP Puncher handler
│   ├── ohp-ssh.service       # Systemd unit OHP SSH (:8181 -> :22)
│   └── ohp-openvpn.service   # Systemd unit OHP OpenVPN (:8383 -> :1194)
├── plus/
│   ├── udp-custom.sh         # Add-on SSH UDP Custom (menu Extra Packages)
│   └── slowdns.sh            # Add-on SlowDNS / DNSTT (menu Extra Packages)
└── menu/
    ├── tunnel-lib            # Fungsi bersama (warna, kuota, tabel, tg_send)
    ├── menu                  # Panel kontrol utama interaktif
    ├── ssh-mgr               # Pengelola akun SSH/OVPN + Limit IP & Kuota
    ├── xray-mgr              # Pengelola akun Xray per-UUID + Limit IP & Kuota
    ├── limit-guard           # Penegak Limit IP, Kuota & Expired (cron 1 menit)
    ├── tunnel-backup         # Backup/Restore terenkripsi & Auto-Backup 22:00 WIB -> TG
    └── tunnel-clean          # Pembersih log & cache otomatis (cron 6 jam)
```
