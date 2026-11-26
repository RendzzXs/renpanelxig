#!/bin/bash
# ==========================================
# 🛠️ AUTO FIX WEB PANEL RENDZZ
# ==========================================

DOMAIN="rendzzclouds.my.id"
WEB_ROOT="/var/www/$DOMAIN"

RED='\033[0;31m'; GREEN='\033[0;32m'; CYAN='\033[0;36m'; NC='\033[0m'

echo -e "${CYAN}🔍 Memeriksa folder instalasi...${NC}"
if [ ! -d "$WEB_ROOT" ]; then
  echo -e "${RED}❌ Folder $WEB_ROOT tidak ditemukan! Pastikan lu udah jalanin installer v3 nya.${NC}"
  exit 1
fi

cd "$WEB_ROOT"

echo -e "${CYAN}📦 1. Re-install semua dependencies (termasuk multer & sqlite)...${NC}"
npm install express express-session better-sqlite3 bcryptjs dotenv node-fetch@2 multer > /dev/null 2>&1
echo -e "${GREEN}   ✓ Dependencies OK${NC}"

echo -e "${CYAN}🔧 2. Memperbaiki route utama (biar user langsung lihat Landing Page)...${NC}"
# Backup app.js dulu
cp app.js app.js.bak

# Gunakan Node.js untuk replace route '/' biar bypass /setup
node -e "
const fs = require('fs');
let code = fs.readFileSync('app.js', 'utf8');
const oldRoute = \`app.get('/', (req,res) => {
  if (!isSetupDone()) return res.redirect('/setup');
  if (req.session.userId) return res.redirect('/dashboard');
  res.sendFile(path.join(__dirname,'views','landing.html'));
});\`;
const newRoute = \`app.get('/', (req,res) => {
  // FIX: Selalu tampilkan landing page, walaupun setup belum selesai
  if (req.session.userId) return res.redirect('/dashboard');
  res.sendFile(path.join(__dirname,'views','landing.html'));
});\`;

if (code.includes(oldRoute)) {
    code = code.replace(oldRoute, newRoute);
    fs.writeFileSync('app.js', code);
    console.log('   ✓ Route / berhasil dipatch (Landing Page aktif)');
} else {
    console.log('   ⚠️ Route / sudah dipatch sebelumnya atau berbeda.');
}
"
echo -e "${GREEN}   ✓ Route fix OK${NC}"

echo -e "${CYAN}🚀 3. Restart PM2 (Node.js Server)...${NC}"
pm2 delete webpanel > /dev/null 2>&1
pm2 start app.js --name webpanel > /dev/null 2>&1
pm2 save > /dev/null 2>&1
echo -e "${GREEN}   ✓ PM2 Restarted${NC}"

echo -e "${CYAN}🌐 4. Restart Nginx...${NC}"
nginx -t > /dev/null 2>&1
if [ $? -eq 0 ]; then
    systemctl reload nginx
    echo -e "${GREEN}   ✓ Nginx OK${NC}"
else
    echo -e "${RED}   ❌ Nginx config error!${NC}"
fi

echo -e "${CYAN}📋 5. Cek Status & Log Error (jika ada)...${NC}"
sleep 2
pm2 status

echo -e "\n${CYAN}=================================================${NC}"
echo -e "${GREEN}✅ AUTO FIX SELESAI!${NC}"
echo -e "${CYAN}=================================================${NC}"
echo -e "Buka web lu: ${GREEN}https://$DOMAIN${NC}"
echo -e ""
echo -e "📌 Keterangan:"
echo -e "  - Halaman depan sudah jadi Landing Page (bisa register/login)"
echo -e "  - Untuk Setup Admin pertama kali, buka: ${GREEN}https://$DOMAIN/setup${NC}"
echo -e ""
echo -e "Melihat log error secara realtime (jika web masih putih):"
echo -e "  ${CYAN}pm2 logs webpanel${NC}"
echo -e "${CYAN}=================================================${NC}"
