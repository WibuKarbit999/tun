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

mkdir -p /usr/local/lib /etc/tunnel/usage /var/log/xray
cp "$D/menu/tunnel-lib"  /usr/local/lib/tunnel-lib
cp "$D/menu/ssh-mgr"     /usr/local/bin/ssh-mgr
cp "$D/menu/xray-mgr"    /usr/local/bin/xray-mgr
cp "$D/menu/limit-guard" /usr/local/bin/limit-guard
cp "$D/menu/menu"        /usr/bin/menu
cp "$D/versi" /etc/tunnel/versi 2>/dev/null || true
chmod +x /usr/local/bin/ssh-mgr /usr/local/bin/xray-mgr /usr/local/bin/limit-guard /usr/bin/menu

# Tambahkan setting baru ke config lama (tanpa menimpa isinya)
CONF=/etc/tunnel/config.conf
if [[ -f "$CONF" ]]; then
    grep -q '^LOCK_HOURS=' "$CONF" || echo 'LOCK_HOURS=3' >> "$CONF"
    grep -q '^EXPIRED_PURGE_DAYS=' "$CONF" || echo 'EXPIRED_PURGE_DAYS=5' >> "$CONF"
    echo "Auto Lock saat ini: $(grep '^AUTO_KILL_LOCK=' "$CONF" || echo 'AUTO_KILL_LOCK=0') (1 = lock akun saat lewat Limit IP)."
fi

/usr/local/bin/xray-mgr ensure-config      # access log + outbound 'blocked'
/usr/local/bin/ssh-mgr ensure-openvpn      # status-version 2 + management socket
/usr/local/bin/ssh-mgr sync-iptables || true

cat > /etc/cron.d/tunnel-limit-guard << 'CRON'
SHELL=/bin/bash
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
* * * * * root flock -n /run/tunnel-guard.lock /usr/local/bin/limit-guard >/dev/null 2>&1
@reboot root /usr/local/bin/ssh-mgr sync-iptables >/dev/null 2>&1
CRON
echo "[+] Update selesai. Ketik: menu"
