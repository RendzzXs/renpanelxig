
cat > update-rendzz-domain.sh <<'BASH'
#!/usr/bin/env bash
set -Eeuo pipefail

APP="/var/www/rendzz-space"
NGINX_AVAILABLE="/etc/nginx/sites-available"
NGINX_ENABLED="/etc/nginx/sites-enabled"

clear
echo "========================================"
echo "       RENDZZ SPACE DOMAIN SETUP"
echo "========================================"
echo

if [[ $EUID -ne 0 ]]; then
  echo "[ERROR] Jalankan sebagai root."
  exit 1
fi

if [[ ! -f "$APP/server.js" ]]; then
  echo "[ERROR] Aplikasi tidak ditemukan di $APP"
  echo "Install versi awal RENDZZ SPACE terlebih dahulu."
  exit 1
fi

read -rp "Masukkan domain target (contoh: game.domain.com): " DOMAIN
DOMAIN="${DOMAIN,,}"
DOMAIN="${DOMAIN#http://}"
DOMAIN="${DOMAIN#https://}"
DOMAIN="${DOMAIN%%/*}"

if [[ ! "$DOMAIN" =~ ^([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,}$ ]]; then
  echo "[ERROR] Format domain tidak valid."
  exit 1
fi

echo
echo "[INFO] Domain target: $DOMAIN"

if ! command -v nginx >/dev/null 2>&1; then
  echo "[ERROR] Nginx belum terpasang."
  exit 1
fi

if ! command -v node >/dev/null 2>&1; then
  echo "[ERROR] Node.js belum terpasang."
  exit 1
fi

if [[ ! -f "$APP/.env" ]]; then
  echo "[ERROR] File .env tidak ditemukan."
  exit 1
fi

if grep -R -E "server_name[[:space:]]+[^;]*\b${DOMAIN}\b" \
  "$NGINX_ENABLED" 2>/dev/null | grep -v "rendzz-space-${DOMAIN}"; then
  echo
  echo "[ERROR] Domain sudah digunakan konfigurasi Nginx lain."
  echo "Batalkan agar website yang sudah ada tidak tertimpa."
  exit 1
fi

echo
echo "[1/6] Memeriksa DNS domain..."
if ! getent ahostsv4 "$DOMAIN" >/dev/null 2>&1; then
  echo "[ERROR] Domain belum bisa di-resolve."
  echo "Periksa DNS A record terlebih dahulu."
  exit 1
fi

echo "[2/6] Memasang dependency..."
apt-get update -y
apt-get install -y nginx certbot python3-certbot-nginx

echo "[3/6] Menyiapkan service aplikasi..."
cd "$APP"
npm install --omit=dev

cat > /etc/systemd/system/rendzz-space.service <<EOF
[Unit]
Description=Rendzz Space Virtual Simulator
After=network.target

[Service]
Type=simple
WorkingDirectory=$APP
ExecStart=$(command -v node) $APP/server.js
Restart=always
RestartSec=5
Environment=NODE_ENV=production

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable rendzz-space
systemctl restart rendzz-space

echo "[4/6] Membuat konfigurasi Nginx..."
CONF="$NGINX_AVAILABLE/rendzz-space-${DOMAIN}"
LINK="$NGINX_ENABLED/rendzz-space-${DOMAIN}"

if [[ -f "$CONF" ]]; then
  cp "$CONF" "$CONF.backup-$(date +%Y%m%d-%H%M%S)"
fi

if [[ -L "$LINK" || -f "$LINK" ]]; then
  if [[ ! -L "$LINK" || "$(readlink -f "$LINK")" != "$CONF" ]]; then
    echo "[ERROR] File Nginx tujuan sudah ada dan bukan milik installer."
    exit 1
  fi
fi

cat > "$CONF" <<EOF
server {
    listen 80;
    listen [::]:80;
    server_name $DOMAIN;

    client_max_body_size 10M;

    location / {
        proxy_pass http://127.0.0.1:3000;
        proxy_http_version 1.1;
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
    }
}
EOF

ln -sfn "$CONF" "$LINK"

if ! nginx -t; then
  echo "[ERROR] Konfigurasi Nginx gagal."
  rm -f "$LINK"
  exit 1
fi

systemctl reload nginx

echo "[5/6] Meminta SSL Let's Encrypt..."
if certbot --nginx \
  -d "$DOMAIN" \
  --non-interactive \
  --agree-tos \
  --register-unsafely-without-email \
  --redirect; then
  echo "[OK] SSL berhasil dipasang."
else
  echo "[PERINGATAN] SSL gagal dipasang."
  echo "Periksa DNS, firewall, dan akses port 80/443."
  echo "Website sementara dapat diuji melalui HTTP."
fi

echo "[6/6] Memeriksa service..."
systemctl restart rendzz-space
systemctl reload nginx

echo
echo "========================================"
echo "       RENDZZ SPACE DOMAIN READY"
echo "========================================"
echo "Game  : https://$DOMAIN"
echo "Admin : https://$DOMAIN/admin"
echo "Port  : 3000 (internal localhost)"
echo "App   : $APP"
echo
systemctl --no-pager --full status rendzz-space || true
echo
echo "Database dan password admin dipertahankan."
echo "========================================"
BASH

chmod +x update-rendzz-domain.sh
./update-rendzz-domain.sh
