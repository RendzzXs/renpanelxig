#!/bin/bash
# ============================================================
#   🚀 PTERODACTYL WEB PANEL v3 — MEGA UPDATED
#   Fix: Double Dash, Create Bug, Profile Photo, Hamburger Menu
# ============================================================

RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'
CYAN='\033[0;36m'; MAGENTA='\033[0;35m'; BOLD='\033[1m'; NC='\033[0m'

[[ $EUID -ne 0 ]] && { echo -e "${RED}❌ Harus root!${NC}"; exit 1; }

clear
echo -e "${CYAN}╔════════════════════════════════════════════╗${NC}"
echo -e "${CYAN}║  🚀 PTERODACTYL WEB PANEL v3 INSTALLER     ║${NC}"
echo -e "${CYAN}║  Profile + Hamburger + Animasi + Fix Bugs  ║${NC}"
echo -e "${CYAN}╚════════════════════════════════════════════╝${NC}"
echo ""

read -p "👉 Domain panel (contoh: rendzzpanel.my.id): " DOMAIN
[[ -z "$DOMAIN" ]] && { echo -e "${RED}❌ Kosong!${NC}"; exit 1; }

read -p "👉 Email SSL: " EMAIL
[[ -z "$EMAIL" ]] && EMAIL="admin@$DOMAIN"

APP_PORT="3000"
WEB_ROOT="/var/www/$DOMAIN"
NGINX_CONF="/etc/nginx/sites-available/$DOMAIN"

DOMAIN_IP=$(dig +short A "$DOMAIN" @8.8.8.8 2>/dev/null | head -1)
SERVER_IP=$(curl -4 -s --max-time 5 ifconfig.me 2>/dev/null)
echo ""
echo -e "${CYAN}🌐 Domain IP :${NC} ${DOMAIN_IP:-'(belum resolve)'}"
echo -e "${CYAN}🖥️  Server IP:${NC} ${SERVER_IP:-'(unknown)'}"
echo ""

if [[ -n "$DOMAIN_IP" && -n "$SERVER_IP" && "$DOMAIN_IP" != "$SERVER_IP" ]]; then
  echo -e "${YELLOW}⚠️  DNS belum mengarah ke VPS!${NC}"
  read -p "Lanjut tanpa SSL? (y/n): " C
  [[ "$C" != "y" && "$C" != "Y" ]] && exit 0
  SKIP_SSL=1
fi

read -p "Lanjut install? (y/n): " C
[[ "$C" != "y" && "$C" != "Y" ]] && exit 0

# ============ 1. PACKAGES ============
echo ""
echo -e "${CYAN}[1/8] Install packages...${NC}"
export DEBIAN_FRONTEND=noninteractive
apt update -qq 2>/dev/null
apt install -y curl wget git nginx sqlite3 ufw dnsutils certbot python3-certbot-nginx >/dev/null 2>&1

if ! command -v node >/dev/null 2>&1; then
  curl -fsSL https://deb.nodesource.com/setup_20.x | bash - >/dev/null 2>&1
  apt install -y nodejs >/dev/null 2>&1
fi
echo -e "${GREEN}  ✓ Node.js $(node -v)${NC}"

# ============ 2. FOLDER & MODULES ============
echo -e "${CYAN}[2/8] Setup folder & npm...${NC}"
[[ -d "$WEB_ROOT" ]] && mv "$WEB_ROOT" "/var/www/backup_$(date +%Y%m%d_%H%M%S)"
mkdir -p "$WEB_ROOT"/{views,public,public/uploads}
cd "$WEB_ROOT"
npm init -y >/dev/null 2>&1
npm install express express-session better-sqlite3 bcryptjs dotenv node-fetch@2 multer >/dev/null 2>&1
npm install -g pm2 >/dev/null 2>&1
echo -e "${GREEN}  ✓ NPM OK (multer untuk upload foto)${NC}"

# ============ 3. ENV ============
echo -e "${CYAN}[3/8] Setup .env...${NC}"
cat > "$WEB_ROOT/.env" << ENVEOF
PORT=$APP_PORT
DOMAIN=$DOMAIN
SESSION_SECRET=$(openssl rand -hex 32)
ENVEOF
chmod 600 "$WEB_ROOT/.env"
echo -e "${GREEN}  ✓ .env OK${NC}"

# ============ 4. APP.JS (BACKEND) ============
echo -e "${CYAN}[4/8] Setup backend...${NC}"

cat > "$WEB_ROOT/app.js" << 'APPJS'
require('dotenv').config();
const express = require('express');
const session = require('express-session');
const Database = require('better-sqlite3');
const bcrypt = require('bcryptjs');
const path = require('path');
const fs = require('fs');
const multer = require('multer');
const fetch = require('node-fetch');

const app = express();
const db = new Database(path.join(__dirname, 'panel.db'));

// ============ DATABASE ============
db.exec(`
CREATE TABLE IF NOT EXISTS users (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  username TEXT UNIQUE NOT NULL,
  email TEXT UNIQUE NOT NULL,
  password TEXT NOT NULL,
  role TEXT DEFAULT 'user',
  display_name TEXT,
  avatar TEXT DEFAULT '',
  bio TEXT DEFAULT '',
  ptero_user_id INTEGER,
  created_at DATETIME DEFAULT CURRENT_TIMESTAMP
);
CREATE TABLE IF NOT EXISTS servers (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  user_id INTEGER NOT NULL,
  name TEXT NOT NULL,
  ptero_server_id INTEGER,
  ptero_identifier TEXT,
  ram_gb INTEGER DEFAULT 1,
  memory INTEGER DEFAULT 1024,
  disk INTEGER DEFAULT 1024,
  cpu INTEGER DEFAULT 30,
  tos_accepted INTEGER DEFAULT 1,
  status TEXT DEFAULT 'active',
  created_at DATETIME DEFAULT CURRENT_TIMESTAMP
);
CREATE TABLE IF NOT EXISTS settings (key TEXT PRIMARY KEY, value TEXT);
CREATE TABLE IF NOT EXISTS chats (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  user_id INTEGER NOT NULL,
  username TEXT NOT NULL,
  message TEXT NOT NULL,
  created_at DATETIME DEFAULT CURRENT_TIMESTAMP
);
CREATE TABLE IF NOT EXISTS links (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  name TEXT NOT NULL,
  url TEXT NOT NULL,
  icon TEXT DEFAULT 'fas fa-link',
  sort_order INTEGER DEFAULT 0
);
`);

// Migrations safe
try { db.exec("ALTER TABLE users ADD COLUMN display_name TEXT"); } catch(e){}
try { db.exec("ALTER TABLE users ADD COLUMN avatar TEXT DEFAULT ''"); } catch(e){}
try { db.exec("ALTER TABLE users ADD COLUMN bio TEXT DEFAULT ''"); } catch(e){}
try { db.exec("ALTER TABLE servers ADD COLUMN ram_gb INTEGER DEFAULT 1"); } catch(e){}
try { db.exec("ALTER TABLE servers ADD COLUMN tos_accepted INTEGER DEFAULT 1"); } catch(e){}

const defaults = {
  ptero_url: '', plta: '', egg: '15', loc: '1',
  memory: '1024', disk: '1024', cpu: '30',
  site_name: 'Web Panel', panel_domain: process.env.DOMAIN || '',
  hero_title: 'Buat Server Impianmu 🚀',
  hero_sub: 'Platform panel hosting otomatis dengan Pterodactyl.',
  footer_text: '© 2025 Web Panel — All rights reserved'
};
const ins = db.prepare("INSERT OR IGNORE INTO settings (key,value) VALUES (?,?)");
for (const [k,v] of Object.entries(defaults)) ins.run(k, v);
const get = k => (db.prepare("SELECT value FROM settings WHERE key=?").get(k)||{}).value||'';

function isSetupDone() { return get('ptero_url') && get('plta'); }

// ============ UPLOAD SETUP (max 50MB) ============
const storage = multer.diskStorage({
  destination: (req, file, cb) => {
    const dir = path.join(__dirname, 'public', 'uploads');
    if (!fs.existsSync(dir)) fs.mkdirSync(dir, { recursive: true });
    cb(null, dir);
  },
  filename: (req, file, cb) => {
    const ext = path.extname(file.originalname).toLowerCase();
    cb(null, `avatar_${req.session.userId}_${Date.now()}${ext}`);
  }
});
const upload = multer({
  storage,
  limits: { fileSize: 50 * 1024 * 1024 }, // 50MB
  fileFilter: (req, file, cb) => {
    const ok = /image\/(jpeg|png|gif|webp|jpg)/.test(file.mimetype);
    cb(ok ? null : new Error('Format gambar tidak didukung'), ok);
  }
});

app.use(express.json({ limit: '10mb' }));
app.use(express.urlencoded({ extended: true, limit: '10mb' }));
app.use(express.static(path.join(__dirname, 'public')));
app.use(session({
  secret: process.env.SESSION_SECRET || 'secret',
  resave: false, saveUninitialized: false,
  cookie: { maxAge: 1000*60*60*24*7 }
}));

function auth(req,res,next){ if(!req.session.userId) return res.redirect('/login'); next(); }
function authApi(req,res,next){ if(!req.session.userId) return res.status(401).json({ok:false,msg:'Login dulu'}); next(); }
function adminOnly(req,res,next){
  if(!req.session.userId) return res.redirect('/login');
  const u = db.prepare("SELECT * FROM users WHERE id=?").get(req.session.userId);
  if(!u || u.role!=='admin') return res.status(403).send('<h1>403 - Akses ditolak</h1>');
  req.user = u; next();
}
function adminApiOnly(req,res,next){
  if(!req.session.userId) return res.status(401).json({ok:false,msg:'Login dulu'});
  const u = db.prepare("SELECT * FROM users WHERE id=?").get(req.session.userId);
  if(!u || u.role!=='admin') return res.status(403).json({ok:false,msg:'Bukan admin'});
  req.user = u; next();
}

// ============ PTERODACTYL HELPERS ============
async function pteroCreateUser({email,username,password}){
  const domain = get('ptero_url').replace(/\/$/,'');
  const r = await fetch(`${domain}/api/application/users`, {
    method:'POST',
    headers:{'Accept':'application/json','Content-Type':'application/json','Authorization':`Bearer ${get('plta')}`},
    body: JSON.stringify({email,username,first_name:username,last_name:username,language:'en',password})
  });
  const d = await r.json();
  if(d.errors) throw new Error(JSON.stringify(d.errors[0]?.meta||d.errors));
  return d.attributes;
}

async function pteroCreateServer({name,userId,egg,loc,memory,disk,cpu}){
  const domain = get('ptero_url').replace(/\/$/,'');
  const spc = 'if [[ -d .git ]] && [[ {{AUTO_UPDATE}} == "1" ]]; then git pull; fi; if [[ ! -z ${NODE_PACKAGES} ]]; then /usr/local/bin/npm install ${NODE_PACKAGES}; fi; if [[ ! -z ${UNNODE_PACKAGES} ]]; then /usr/local/bin/npm uninstall ${UNNODE_PACKAGES}; fi; if [ -f /home/container/package.json ]; then /usr/local/bin/npm install; fi; /usr/local/bin/${CMD_RUN}';
  const r = await fetch(`${domain}/api/application/servers`, {
    method:'POST',
    headers:{'Accept':'application/json','Content-Type':'application/json','Authorization':`Bearer ${get('plta')}`},
    body: JSON.stringify({
      name, description:'Web Panel Auto Create',
      user: userId, egg: parseInt(egg),
      docker_image:'ghcr.io/parkervcp/yolks:nodejs_20',
      startup: spc,
      environment:{INST:'npm',USER_UPLOAD:'0',AUTO_UPDATE:'0',CMD_RUN:'npm start'},
      limits:{memory:parseInt(memory),swap:0,disk:parseInt(disk),io:500,cpu:parseInt(cpu)},
      feature_limits:{databases:5,backups:5,allocations:1},
      deploy:{locations:[parseInt(loc)],dedicated_ip:false,port_range:[]}
    })
  });
  const d = await r.json();
  if(d.errors) throw new Error(JSON.stringify(d.errors[0]?.meta||d.errors));
  return d.attributes;
}

// ============ SETUP WIZARD ============
app.get('/setup', (req,res) => {
  if (isSetupDone()) return res.redirect('/');
  res.sendFile(path.join(__dirname,'views','setup.html'));
});

app.post('/api/setup', async (req,res) => {
  try {
    if (isSetupDone()) return res.json({ok:false,msg:'Setup sudah selesai'});
    const { site_name, ptero_url, plta, egg, loc, memory, disk, cpu, admin_user, admin_email, admin_pass } = req.body;
    if (!ptero_url || !plta) return res.json({ok:false,msg:'URL Pterodactyl & PTLA wajib'});
    if (!admin_user || !admin_email || !admin_pass) return res.json({ok:false,msg:'Data admin wajib lengkap'});
    if (admin_pass.length < 6) return res.json({ok:false,msg:'Password admin min 6 karakter'});

    const upd = db.prepare("INSERT OR REPLACE INTO settings (key,value) VALUES (?,?)");
    upd.run('site_name', site_name||'Web Panel');
    upd.run('ptero_url', ptero_url.replace(/\/$/,''));
    upd.run('plta', plta);
    upd.run('egg', egg||'15');
    upd.run('loc', loc||'1');
    upd.run('memory', memory||'1024');
    upd.run('disk', disk||'1024');
    upd.run('cpu', cpu||'30');

    const h = bcrypt.hashSync(admin_pass,10);
    const ex = db.prepare("SELECT id FROM users WHERE username=? OR email=?").get(admin_user, admin_email);
    if (ex) db.prepare("UPDATE users SET password=?, role='admin', display_name=? WHERE id=?").run(h, admin_user, ex.id);
    else db.prepare("INSERT INTO users (username,email,password,role,display_name) VALUES (?,?,?,'admin',?)").run(admin_user, admin_email, h, admin_user);

    res.json({ok:true,msg:'Setup selesai! Silakan login.'});
  } catch(e){ res.json({ok:false,msg:e.message}); }
});

// ============ PAGE ROUTES ============
app.get('/', (req,res) => {
  if (!isSetupDone()) return res.redirect('/setup');
  if (req.session.userId) return res.redirect('/dashboard');
  res.sendFile(path.join(__dirname,'views','landing.html'));
});
app.get('/login', (req,res) => {
  if (!isSetupDone()) return res.redirect('/setup');
  res.sendFile(path.join(__dirname,'views','login.html'));
});
app.get('/register', (req,res) => {
  if (!isSetupDone()) return res.redirect('/setup');
  res.sendFile(path.join(__dirname,'views','register.html'));
});
app.get('/dashboard', auth, (req,res) => res.sendFile(path.join(__dirname,'views','dashboard.html')));
app.get('/create', auth, (req,res) => res.sendFile(path.join(__dirname,'views','create.html')));
app.get('/profile', auth, (req,res) => res.sendFile(path.join(__dirname,'views','profile.html')));
app.get('/admin', adminOnly, (req,res) => res.sendFile(path.join(__dirname,'views','admin.html')));

// ============ AUTH ============
app.post('/api/register', async (req,res) => {
  try {
    const { username, email, password } = req.body;
    if (!username||!email||!password) return res.json({ok:false,msg:'Lengkapi data'});
    if (password.length<6) return res.json({ok:false,msg:'Password min 6 karakter'});
    const ex = db.prepare("SELECT id FROM users WHERE email=? OR username=?").get(email,username);
    if (ex) return res.json({ok:false,msg:'Email/username sudah dipakai'});
    const h = bcrypt.hashSync(password,10);
    const r = db.prepare("INSERT INTO users (username,email,password,role,display_name) VALUES (?,?,?,'user',?)").run(username,email,h,username);
    req.session.userId = r.lastInsertRowid;
    res.json({ok:true,msg:'Berhasil'});
  } catch(e){ res.json({ok:false,msg:e.message}); }
});

app.post('/api/login', (req,res) => {
  const { email, password } = req.body;
  const u = db.prepare("SELECT * FROM users WHERE email=?").get(email);
  if (!u || !bcrypt.compareSync(password,u.password)) return res.json({ok:false,msg:'Email/password salah'});
  req.session.userId = u.id;
  res.json({ok:true,role:u.role});
});

app.get('/api/logout', (req,res) => { req.session.destroy(() => res.redirect('/')); });

app.get('/api/me', authApi, (req,res) => {
  res.json(db.prepare("SELECT id,username,email,role,display_name,avatar,bio FROM users WHERE id=?").get(req.session.userId));
});

// ============ PROFILE ============
app.post('/api/profile/update', authApi, (req,res) => {
  try {
    const { display_name, email, bio } = req.body;
    if (email) {
      const ex = db.prepare("SELECT id FROM users WHERE email=? AND id!=?").get(email, req.session.userId);
      if (ex) return res.json({ok:false,msg:'Email sudah dipakai'});
    }
    db.prepare("UPDATE users SET display_name=COALESCE(?,display_name), email=COALESCE(?,email), bio=COALESCE(?,bio) WHERE id=?")
      .run(display_name||null, email||null, bio!==undefined?bio:null, req.session.userId);
    res.json({ok:true,msg:'Profile diupdate'});
  } catch(e){ res.json({ok:false,msg:e.message}); }
});

app.post('/api/profile/password', authApi, (req,res) => {
  try {
    const { old_password, new_password } = req.body;
    if (!old_password||!new_password) return res.json({ok:false,msg:'Lengkapi'});
    if (new_password.length<6) return res.json({ok:false,msg:'Password baru min 6'});
    const u = db.prepare("SELECT * FROM users WHERE id=?").get(req.session.userId);
    if (!bcrypt.compareSync(old_password, u.password)) return res.json({ok:false,msg:'Password lama salah'});
    db.prepare("UPDATE users SET password=? WHERE id=?").run(bcrypt.hashSync(new_password,10), req.session.userId);
    res.json({ok:true,msg:'Password diubah'});
  } catch(e){ res.json({ok:false,msg:e.message}); }
});

app.post('/api/profile/avatar', authApi, upload.single('avatar'), (req,res) => {
  try {
    if (!req.file) return res.json({ok:false,msg:'No file'});
    const url = '/uploads/' + req.file.filename;
    // hapus avatar lama
    const old = db.prepare("SELECT avatar FROM users WHERE id=?").get(req.session.userId);
    if (old && old.avatar && old.avatar.startsWith('/uploads/')) {
      const p = path.join(__dirname, 'public', old.avatar);
      if (fs.existsSync(p)) { try { fs.unlinkSync(p); } catch(e){} }
    }
    db.prepare("UPDATE users SET avatar=? WHERE id=?").run(url, req.session.userId);
    res.json({ok:true,url,msg:'Foto diupdate'});
  } catch(e){ res.json({ok:false,msg:e.message}); }
}, (err, req, res, next) => {
  res.json({ok:false,msg:err.message});
});

// ============ SERVERS ============
app.get('/api/servers', authApi, (req,res) => {
  res.json(db.prepare("SELECT * FROM servers WHERE user_id=? ORDER BY id DESC").all(req.session.userId));
});

app.post('/api/create-server', authApi, async (req,res) => {
  try {
    const { name, email, username, password, ram_gb, tos } = req.body;
    if (!name||!email||!username||!password) return res.json({ok:false,msg:'Lengkapi data'});
    if (password.length<6) return res.json({ok:false,msg:'Password panel min 6 karakter'});
    if (!tos) return res.json({ok:false,msg:'Kamu wajib centang TOS!'});

    const allowedRam = [1,2,3,4,5,8,10,0];
    const ramChoice = parseInt(ram_gb);
    if (!allowedRam.includes(ramChoice)) return res.json({ok:false,msg:'RAM tidak valid'});

    if (!get('ptero_url') || !get('plta')) return res.json({ok:false,msg:'Admin belum setup Pterodactyl!'});

    const memory = ramChoice === 0 ? 0 : ramChoice * 1024;
    const disk = ramChoice === 0 ? 0 : ramChoice * 1024;
    const cpu = ramChoice === 0 ? 0 : Math.min(ramChoice * 50, 400);

    const pUser = await pteroCreateUser({ email, username, password });
    const pServer = await pteroCreateServer({
      name, userId: pUser.id,
      egg: get('egg'), loc: get('loc'), memory, disk, cpu
    });

    db.prepare(`INSERT INTO servers (user_id,name,ptero_server_id,ptero_identifier,ram_gb,memory,disk,cpu,tos_accepted)
      VALUES (?,?,?,?,?,?,?,?,1)`).run(req.session.userId, name, pServer.id, pServer.identifier, ramChoice, memory, disk, cpu);

    res.json({ok:true,data:{
      username:pUser.username, password,
      ram: ramChoice === 0 ? 'Unlimited' : ramChoice + ' GB',
      memory: ramChoice === 0 ? 'Unlimited' : memory + ' MB',
      disk: ramChoice === 0 ? 'Unlimited' : disk + ' MB',
      cpu: ramChoice === 0 ? 'Unlimited' : cpu + '%',
      ptero_url: get('ptero_url'),
      server_id: pServer.identifier
    }});
  } catch(e){ console.error('Create server error:', e.message); res.json({ok:false,msg:e.message}); }
});

app.delete('/api/servers/:id', authApi, (req,res) => {
  db.prepare("DELETE FROM servers WHERE id=? AND user_id=?").run(req.params.id, req.session.userId);
  res.json({ok:true});
});

// ============ PUBLIC STATS ============
app.get('/api/public/stats', (req,res) => {
  const totalUsers = db.prepare("SELECT COUNT(*) c FROM users WHERE role='user'").get().c;
  const totalServers = db.prepare("SELECT COUNT(*) c FROM servers").get().c;
  const activeServers = db.prepare("SELECT COUNT(*) c FROM servers WHERE status='active'").get().c;
  res.json({
    totalUsers, totalServers, activeServers,
    uptime: Math.floor(process.uptime()),
    site_name: get('site_name') || 'Web Panel',
    hero_title: get('hero_title'),
    hero_sub: get('hero_sub'),
    footer_text: get('footer_text')
  });
});

// ============ PUBLIC LINKS (HAMBURGER) ============
app.get('/api/public/links', (req,res) => {
  res.json(db.prepare("SELECT id,name,url,icon FROM links ORDER BY sort_order ASC, id ASC").all());
});

// ============ PUBLIC CHAT ============
app.get('/api/chat/messages', (req,res) => {
  const msgs = db.prepare("SELECT id,username,message,created_at FROM chats ORDER BY id DESC LIMIT 50").all().reverse();
  res.json(msgs);
});

app.post('/api/chat/send', authApi, (req,res) => {
  const { message } = req.body;
  if (!message || message.trim().length === 0) return res.json({ok:false,msg:'Pesan kosong'});
  if (message.length > 500) return res.json({ok:false,msg:'Max 500 karakter'});
  const u = db.prepare("SELECT username FROM users WHERE id=?").get(req.session.userId);
  db.prepare("INSERT INTO chats (user_id,username,message) VALUES (?,?,?)")
    .run(req.session.userId, u.username, message.trim());
  res.json({ok:true});
});

// ============ ADMIN API ============
app.get('/api/admin/stats', adminApiOnly, (req,res) => {
  const users = db.prepare("SELECT COUNT(*) c FROM users").get().c;
  const servers = db.prepare("SELECT COUNT(*) c FROM servers").get().c;
  const admins = db.prepare("SELECT COUNT(*) c FROM users WHERE role='admin'").get().c;
  const activeServers = db.prepare("SELECT COUNT(*) c FROM servers WHERE status='active'").get().c;
  res.json({users,servers,admins,activeServers});
});
app.get('/api/admin/users', adminApiOnly, (req,res) => {
  res.json(db.prepare("SELECT id,username,email,role,display_name,avatar,created_at FROM users ORDER BY id DESC").all());
});
app.delete('/api/admin/users/:id', adminApiOnly, (req,res) => {
  if (parseInt(req.params.id) === req.user.id) return res.json({ok:false,msg:'Tidak bisa hapus sendiri'});
  db.prepare("DELETE FROM servers WHERE user_id=?").run(req.params.id);
  db.prepare("DELETE FROM users WHERE id=?").run(req.params.id);
  res.json({ok:true});
});
app.get('/api/admin/servers', adminApiOnly, (req,res) => {
  res.json(db.prepare(`SELECT s.*,u.username FROM servers s JOIN users u ON u.id=s.user_id ORDER BY s.id DESC`).all());
});
app.delete('/api/admin/servers/:id', adminApiOnly, (req,res) => {
  db.prepare("DELETE FROM servers WHERE id=?").run(req.params.id);
  res.json({ok:true});
});
app.get('/api/admin/settings', adminApiOnly, (req,res) => {
  const rows = db.prepare("SELECT * FROM settings").all();
  const out = {}; rows.forEach(r => out[r.key] = r.value);
  res.json(out);
});
app.post('/api/admin/settings', adminApiOnly, (req,res) => {
  const u = db.prepare("INSERT OR REPLACE INTO settings (key,value) VALUES (?,?)");
  for (const [k,v] of Object.entries(req.body)) u.run(k, String(v));
  res.json({ok:true});
});

// ============ ADMIN LINKS (HAMBURGER MENU) ============
app.get('/api/admin/links', adminApiOnly, (req,res) => {
  res.json(db.prepare("SELECT * FROM links ORDER BY sort_order ASC, id ASC").all());
});
app.post('/api/admin/links', adminApiOnly, (req,res) => {
  const { name, url, icon, sort_order } = req.body;
  if (!name || !url) return res.json({ok:false,msg:'Nama & URL wajib'});
  db.prepare("INSERT INTO links (name,url,icon,sort_order) VALUES (?,?,?,?)")
    .run(name, url, icon||'fas fa-link', parseInt(sort_order)||0);
  res.json({ok:true});
});
app.put('/api/admin/links/:id', adminApiOnly, (req,res) => {
  const { name, url, icon, sort_order } = req.body;
  db.prepare("UPDATE links SET name=?,url=?,icon=?,sort_order=? WHERE id=?")
    .run(name, url, icon||'fas fa-link', parseInt(sort_order)||0, req.params.id);
  res.json({ok:true});
});
app.delete('/api/admin/links/:id', adminApiOnly, (req,res) => {
  db.prepare("DELETE FROM links WHERE id=?").run(req.params.id);
  res.json({ok:true});
});

const PORT = process.env.PORT || 3000;
app.listen(PORT, () => console.log(`🚀 Web Panel v3 running on port ${PORT}`));
APPJS

echo -e "${GREEN}  ✓ app.js OK${NC}"

# ============ 5. SHARED CSS/JS ============
echo -e "${CYAN}[5/8] Setup shared assets...${NC}"

cat > "$WEB_ROOT/public/common.css" << 'CSSEOF'
*{margin:0;padding:0;box-sizing:border-box;font-family:'Segoe UI',system-ui,-apple-system,sans-serif}
body{background:linear-gradient(135deg,#0a0820,#1a1440,#2a1a5e);color:#fff;min-height:100vh;overflow-x:hidden}
:root{--accent:#00d4ff;--accent2:#a855f7;--accent3:#f59e0b;--success:#10b981;--danger:#ef4444}
/* Navbar */
.navbar{padding:15px 25px;display:flex;justify-content:space-between;align-items:center;background:rgba(10,8,32,.75);backdrop-filter:blur(20px);position:sticky;top:0;z-index:100;border-bottom:1px solid rgba(255,255,255,.08)}
.nav-logo{font-size:1.25em;font-weight:800;display:flex;align-items:center;gap:10px;color:#fff;text-decoration:none}
.nav-logo i{color:var(--accent);font-size:1.3em;filter:drop-shadow(0 0 8px rgba(0,212,255,.6))}
.nav-right{display:flex;align-items:center;gap:12px}
.nav-link{color:#fff;text-decoration:none;padding:8px 16px;border-radius:10px;transition:.3s;font-size:.92em;display:inline-flex;align-items:center;gap:6px;background:rgba(255,255,255,.06)}
.nav-link:hover{background:rgba(255,255,255,.12)}
.nav-link.primary{background:linear-gradient(135deg,#667eea,#764ba2);border:none}
.nav-link.danger{background:rgba(239,68,68,.2);color:#fca5a5}
.avatar-nav{width:36px;height:36px;border-radius:50%;object-fit:cover;border:2px solid var(--accent);cursor:pointer}
.avatar-fallback{width:36px;height:36px;border-radius:50%;background:linear-gradient(135deg,#667eea,#764ba2);display:flex;align-items:center;justify-content:center;font-weight:bold;font-size:.9em;cursor:pointer}
/* Hamburger */
.hamburger-btn{width:44px;height:44px;border-radius:12px;background:rgba(255,255,255,.08);border:1px solid rgba(255,255,255,.12);color:#fff;font-size:1.15em;cursor:pointer;display:flex;align-items:center;justify-content:center;transition:.3s}
.hamburger-btn:hover{background:rgba(0,212,255,.15);border-color:var(--accent)}
.drawer-overlay{position:fixed;inset:0;background:rgba(0,0,0,.6);opacity:0;visibility:hidden;transition:.3s;z-index:200;backdrop-filter:blur(3px)}
.drawer-overlay.open{opacity:1;visibility:visible}
.drawer{position:fixed;top:0;right:-340px;width:340px;max-width:85vw;height:100vh;background:linear-gradient(180deg,#1a1440,#0f0c29);border-left:1px solid rgba(255,255,255,.1);z-index:201;transition:right .35s cubic-bezier(.4,0,.2,1);display:flex;flex-direction:column;box-shadow:-20px 0 60px rgba(0,0,0,.5)}
.drawer.open{right:0}
.drawer-head{padding:20px;display:flex;justify-content:space-between;align-items:center;border-bottom:1px solid rgba(255,255,255,.08)}
.drawer-head h3{font-size:1.05em;display:flex;align-items:center;gap:8px}
.drawer-head h3 i{color:var(--accent)}
.drawer-close{width:36px;height:36px;border-radius:10px;background:rgba(255,255,255,.08);border:none;color:#fff;cursor:pointer}
.drawer-body{padding:20px;flex:1;overflow-y:auto}
.drawer-link{display:flex;align-items:center;gap:14px;padding:14px 16px;border-radius:12px;color:#e0e0e0;text-decoration:none;margin-bottom:8px;background:rgba(255,255,255,.04);border:1px solid rgba(255,255,255,.06);transition:.25s}
.drawer-link:hover{background:rgba(0,212,255,.12);border-color:rgba(0,212,255,.4);color:var(--accent);transform:translateX(-4px)}
.drawer-link i{width:22px;text-align:center;font-size:1.05em;color:var(--accent)}
.drawer-link span{font-size:.92em;font-weight:600}
.drawer-empty{text-align:center;color:#666;padding:30px 10px;font-size:.85em}
/* Utility */
.container{max-width:1100px;margin:25px auto;padding:0 20px}
.card{background:rgba(255,255,255,.04);backdrop-filter:blur(15px);border:1px solid rgba(255,255,255,.1);padding:28px;border-radius:18px;margin-bottom:20px;box-shadow:0 8px 32px rgba(0,0,0,.2)}
h2.page-title{margin-bottom:22px;display:flex;align-items:center;gap:12px;font-size:1.4em}
h2.page-title i{color:var(--accent);filter:drop-shadow(0 0 6px rgba(0,212,255,.5))}
/* Scroll Animasi - dari samping ke tengah */
.reveal{opacity:0;transform:translateX(-60px);transition:opacity .8s cubic-bezier(.4,0,.2,1),transform .8s cubic-bezier(.4,0,.2,1)}
.reveal.reveal-right{transform:translateX(60px)}
.reveal.show{opacity:1;transform:translateX(0)}
/* Scrollbar */
::-webkit-scrollbar{width:8px;height:8px}
::-webkit-scrollbar-track{background:rgba(255,255,255,.03)}
::-webkit-scrollbar-thumb{background:rgba(0,212,255,.3);border-radius:4px}
::-webkit-scrollbar-thumb:hover{background:rgba(0,212,255,.5)}
/* Buttons */
.btn{display:inline-flex;align-items:center;justify-content:center;gap:8px;padding:12px 22px;border-radius:10px;font-weight:600;font-size:.92em;cursor:pointer;border:none;text-decoration:none;transition:.25s;color:#fff}
.btn-primary{background:linear-gradient(135deg,#667eea,#764ba2)}
.btn-primary:hover{transform:translateY(-2px);box-shadow:0 8px 25px rgba(102,126,234,.4)}
.btn-success{background:linear-gradient(135deg,#10b981,#059669)}
.btn-success:hover{transform:translateY(-2px);box-shadow:0 8px 25px rgba(16,185,129,.4)}
.btn-danger{background:rgba(239,68,68,.25);color:#fca5a5}
.btn-danger:hover{background:rgba(239,68,68,.4)}
.btn-sm{padding:7px 14px;font-size:.82em;border-radius:8px}
/* Alerts */
.alert{padding:13px 16px;border-radius:10px;margin-bottom:15px;font-size:.9em;display:flex;align-items:flex-start;gap:10px}
.alert-ok{background:rgba(16,185,129,.12);color:#6ee7b7;border:1px solid rgba(16,185,129,.3)}
.alert-err{background:rgba(239,68,68,.12);color:#fca5a5;border:1px solid rgba(239,68,68,.3)}
/* Form */
label.f{display:block;margin-bottom:7px;font-size:.85em;color:#b0b0c0;font-weight:600}
input.f, select.f, textarea.f{width:100%;padding:12px 14px;background:rgba(0,0,0,.35);border:1px solid rgba(255,255,255,.12);border-radius:10px;color:#fff;font-size:.95em;outline:none;transition:.25s}
input.f:focus, select.f:focus, textarea.f:focus{border-color:var(--accent);background:rgba(0,0,0,.5);box-shadow:0 0 0 3px rgba(0,212,255,.1)}
.field{margin-bottom:16px}
/* Stats cards */
.stats-grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(170px,1fr));gap:16px;margin-bottom:20px}
.stat-card{background:rgba(255,255,255,.05);border:1px solid rgba(255,255,255,.1);padding:22px;border-radius:16px;text-align:center;transition:.3s;position:relative;overflow:hidden}
.stat-card:hover{transform:translateY(-3px);background:rgba(255,255,255,.08);box-shadow:0 10px 30px rgba(0,0,0,.25)}
.stat-card .icon{font-size:2em;margin-bottom:10px;display:inline-block}
.stat-card .num{font-size:2em;font-weight:800;background:linear-gradient(135deg,#00d4ff,#a855f7);-webkit-background-clip:text;-webkit-text-fill-color:transparent}
.stat-card .lbl{color:#999;font-size:.82em;margin-top:6px;font-weight:500}
/* Table */
table{width:100%;border-collapse:collapse;font-size:.9em}
th,td{padding:13px 12px;text-align:left;border-bottom:1px solid rgba(255,255,255,.07)}
th{color:#888;font-size:.78em;text-transform:uppercase;letter-spacing:.5px;font-weight:700}
tbody tr{transition:.2s}
tbody tr:hover{background:rgba(255,255,255,.03)}
.table-wrap{overflow-x:auto;border-radius:12px}
/* Tabs */
.tabs{display:flex;gap:8px;margin-bottom:20px;overflow-x:auto;flex-wrap:wrap;padding-bottom:5px}
.tab-btn{padding:11px 22px;border-radius:11px;background:rgba(255,255,255,.05);border:1px solid rgba(255,255,255,.1);color:#fff;cursor:pointer;white-space:nowrap;font-size:.88em;font-weight:600;transition:.25s;display:inline-flex;align-items:center;gap:7px}
.tab-btn:hover{background:rgba(255,255,255,.1)}
.tab-btn.active{background:linear-gradient(135deg,#667eea,#764ba2);border-color:transparent;box-shadow:0 4px 15px rgba(102,126,234,.3)}
.tab-content{display:none}
.tab-content.active{display:block;animation:fadeIn .35s ease}
@keyframes fadeIn{from{opacity:0;transform:translateY(10px)}to{opacity:1;transform:translateY(0)}}
/* Responsive */
@media(max-width:640px){
  .navbar{padding:12px 15px}
  .nav-logo{font-size:1.05em}
  .container{padding:0 14px;margin:18px auto}
  .card{padding:20px;border-radius:15px}
  .stat-card .num{font-size:1.6em}
  .stats-grid{grid-template-columns:repeat(2,1fr);gap:12px}
  .nav-link span.hide-sm{display:none}
}
CSSEOF

cat > "$WEB_ROOT/public/common.js" << 'JSEOF'
// Scroll Reveal Animation - dari samping ke tengah
function initReveal(){
  const els = document.querySelectorAll('.reveal');
  const observer = new IntersectionObserver((entries) => {
    entries.forEach(entry => {
      if (entry.isIntersecting) {
        entry.target.classList.add('show');
        observer.unobserve(entry.target);
      }
    });
  }, { threshold: 0.15, rootMargin: '0px 0px -40px 0px' });
  els.forEach(el => observer.observe(el));
}

// Hamburger Drawer
async function initDrawer(){
  const btn = document.getElementById('hamburgerBtn');
  const overlay = document.getElementById('drawerOverlay');
  const drawer = document.getElementById('drawer');
  if (!btn || !drawer) return;
  const closeBtn = document.getElementById('drawerClose');

  async function open(){
    drawer.classList.add('open');
    overlay.classList.add('open');
    document.body.style.overflow = 'hidden';
    // load links
    try {
      const links = await (await fetch('/api/public/links')).json();
      const body = document.getElementById('drawerLinks');
      if (!links.length) {
        body.innerHTML = '<div class="drawer-empty"><i class="fas fa-inbox" style="font-size:2em;display:block;margin-bottom:8px"></i>Belum ada link.<br>Admin bisa tambah di panel admin.</div>';
      } else {
        body.innerHTML = links.map(l => `
          <a class="drawer-link" href="${escapeHtml(l.url)}" target="_blank" rel="noopener">
            <i class="${escapeHtml(l.icon || 'fas fa-link')}"></i>
            <span>${escapeHtml(l.name)}</span>
          </a>
        `).join('');
      }
    } catch(e){}
  }
  function close(){
    drawer.classList.remove('open');
    overlay.classList.remove('open');
    document.body.style.overflow = '';
  }
  btn.onclick = open;
  if (closeBtn) closeBtn.onclick = close;
  overlay.onclick = close;
  document.addEventListener('keydown', e => { if (e.key === 'Escape') close(); });
}

function escapeHtml(s){
  return String(s).replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
}

// Build avatar HTML
function avatarHtml(user, size=36){
  if (user && user.avatar) {
    return `<img src="${escapeHtml(user.avatar)}" alt="avatar" class="avatar-nav" style="width:${size}px;height:${size}px" onerror="this.style.display='none';this.nextElementSibling.style.display='flex'"><div class="avatar-fallback" style="display:none;width:${size}px;height:${size}px">${(user.display_name||user.username||'U')[0].toUpperCase()}</div>`;
  }
  return `<div class="avatar-fallback" style="width:${size}px;height:${size}px">${((user&&(user.display_name||user.username))||'U')[0].toUpperCase()}</div>`;
}

document.addEventListener('DOMContentLoaded', () => {
  initReveal();
  initDrawer();
});
JSEOF

echo -e "${GREEN}  ✓ Shared assets OK${NC}"

# ============ 6. VIEWS ============
echo -e "${CYAN}[6/8] Setup views...${NC}"

# ---------- SETUP WIZARD ----------
cat > "$WEB_ROOT/views/setup.html" << 'HTMLEOF'
<!DOCTYPE html>
<html lang="id">
<head>
<meta charset="UTF-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Setup Wizard</title>
<link rel="stylesheet" href="https://cdnjs.cloudflare.com/ajax/libs/font-awesome/6.5.1/css/all.min.css">
<link rel="stylesheet" href="/common.css">
<style>
body{display:flex;align-items:center;justify-content:center;padding:30px 15px}
.box{max-width:720px;width:100%;margin:auto;background:rgba(255,255,255,.05);backdrop-filter:blur(20px);padding:40px;border-radius:22px;border:1px solid rgba(255,255,255,.1);box-shadow:0 20px 60px rgba(0,0,0,.4)}
h1{text-align:center;margin-bottom:8px;font-size:1.8em;background:linear-gradient(135deg,#00d4ff,#a855f7);-webkit-background-clip:text;-webkit-text-fill-color:transparent}
p.sub{text-align:center;color:#999;margin-bottom:30px;font-size:.9em}
h3{margin:25px 0 14px;color:#00d4ff;font-size:.95em;display:flex;align-items:center;gap:8px;padding-bottom:8px;border-bottom:1px solid rgba(0,212,255,.2)}
.grid2{display:grid;grid-template-columns:1fr 1fr;gap:15px}
@media(max-width:600px){.grid2{grid-template-columns:1fr}.box{padding:25px}}
</style>
</head>
<body>
<div class="box">
<h1>🚀 Setup Wizard</h1>
<p class="sub">Konfigurasi pertama kali — v3</p>
<div id="alert"></div>
<form id="form">
<h3><i class="fas fa-globe"></i> Info Situs</h3>
<div class="field"><label class="f">Nama Situs</label><input class="f" name="site_name" placeholder="Rendzz Panel" value="Rendzz Panel"></div>

<h3><i class="fas fa-server"></i> Pterodactyl Config</h3>
<div class="grid2">
<div class="field"><label class="f">URL Pterodactyl</label><input class="f" name="ptero_url" placeholder="https://panel.domain.com" required></div>
<div class="field"><label class="f">PTLA Token</label><input class="f" name="plta" placeholder="ptla_xxxxxxxx" required></div>
<div class="field"><label class="f">Egg ID</label><input class="f" name="egg" type="number" value="15" required></div>
<div class="field"><label class="f">Location ID</label><input class="f" name="loc" type="number" value="1" required></div>
<div class="field"><label class="f">Disk default (MB)</label><input class="f" name="disk" type="number" value="1024" required></div>
<div class="field"><label class="f">CPU default (%)</label><input class="f" name="cpu" type="number" value="30" required></div>
</div>

<h3><i class="fas fa-user-shield"></i> Akun Admin</h3>
<div class="grid2">
<div class="field"><label class="f">Username Admin</label><input class="f" name="admin_user" required></div>
<div class="field"><label class="f">Email Admin</label><input class="f" name="admin_email" type="email" required></div>
<div class="field" style="grid-column:1/-1"><label class="f">Password Admin</label><input class="f" name="admin_pass" type="password" minlength="6" required></div>
</div>

<button type="submit" class="btn btn-primary" style="width:100%;padding:15px;margin-top:10px"><i class="fas fa-check"></i> Selesaikan Setup</button>
</form>
</div>
<script>
document.getElementById('form').onsubmit = async (e) => {
  e.preventDefault();
  const btn = e.target.querySelector('button');
  btn.disabled = true; btn.innerHTML = '<i class="fas fa-spinner fa-spin"></i> Menyimpan...';
  const data = Object.fromEntries(new FormData(e.target));
  try {
    const r = await fetch('/api/setup', {method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify(data)});
    const j = await r.json();
    const al = document.getElementById('alert');
    if (j.ok) {
      al.innerHTML = '<div class="alert alert-ok"><i class="fas fa-check-circle"></i> Setup berhasil! Redirect...</div>';
      setTimeout(()=>location.href='/login', 1500);
    } else {
      al.innerHTML = '<div class="alert alert-err"><i class="fas fa-times-circle"></i> '+j.msg+'</div>';
      btn.disabled = false; btn.innerHTML = '<i class="fas fa-check"></i> Selesaikan Setup';
    }
  } catch(err) { document.getElementById('alert').innerHTML = '<div class="alert alert-err">'+err.message+'</div>'; btn.disabled=false; }
};
</script>
</body>
</html>
HTMLEOF

# ---------- LOGIN ----------
cat > "$WEB_ROOT/views/login.html" << 'HTMLEOF'
<!DOCTYPE html>
<html lang="id">
<head>
<meta charset="UTF-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Login</title>
<link rel="stylesheet" href="https://cdnjs.cloudflare.com/ajax/libs/font-awesome/6.5.1/css/all.min.css">
<link rel="stylesheet" href="/common.css">
<style>
body{display:flex;align-items:center;justify-content:center;padding:20px;position:relative;overflow:hidden}
body::before,body::after{content:'';position:absolute;border-radius:50%;filter:blur(80px);opacity:.3;z-index:0;animation:float 8s ease-in-out infinite}
body::before{width:400px;height:400px;background:#00d4ff;top:-100px;left:-100px}
body::after{width:500px;height:500px;background:#a855f7;bottom:-150px;right:-150px;animation-delay:-4s}
@keyframes float{0%,100%{transform:translate(0,0) scale(1)}50%{transform:translate(30px,-30px) scale(1.1)}}
.box{position:relative;z-index:1;background:rgba(255,255,255,.06);backdrop-filter:blur(20px);padding:45px 38px;border-radius:22px;border:1px solid rgba(255,255,255,.12);width:400px;max-width:100%;box-shadow:0 20px 60px rgba(0,0,0,.5);animation:slideIn .6s cubic-bezier(.4,0,.2,1)}
@keyframes slideIn{from{opacity:0;transform:translateY(30px) scale(.96)}to{opacity:1;transform:translateY(0) scale(1)}}
.icon-wrap{width:70px;height:70px;margin:0 auto 18px;border-radius:50%;background:linear-gradient(135deg,#00d4ff,#a855f7);display:flex;align-items:center;justify-content:center;font-size:1.8em;box-shadow:0 10px 30px rgba(0,212,255,.4)}
h2{text-align:center;margin-bottom:8px;font-size:1.5em}
p.subtitle{text-align:center;color:#999;margin-bottom:28px;font-size:.9em}
.field{position:relative;margin-bottom:16px}
.field i.fi{position:absolute;left:15px;top:50%;transform:translateY(-50%);color:#a855f7;font-size:.95em}
.field input{padding-left:45px !important}
button.submit{width:100%;padding:14px;background:linear-gradient(135deg,#667eea,#764ba2);border:none;border-radius:11px;color:#fff;font-size:1.02em;font-weight:700;cursor:pointer;margin-top:8px;transition:.3s;display:flex;align-items:center;justify-content:center;gap:10px}
button.submit:hover{transform:translateY(-2px);box-shadow:0 10px 30px rgba(102,126,234,.4)}
button.submit:disabled{opacity:.7;transform:none}
p.reg{text-align:center;margin-top:22px;font-size:.88em;color:#999}
p.reg a{color:#00d4ff;text-decoration:none;font-weight:600}
p.reg a:hover{text-decoration:underline}
</style>
</head>
<body>
<div class="box">
<div class="icon-wrap"><i class="fas fa-sign-in-alt"></i></div>
<h2>Selamat Datang 👋</h2>
<p class="subtitle">Login ke panel Anda</p>
<div id="alert"></div>
<form id="form">
<div class="field"><i class="fas fa-envelope fi"></i><input class="f" name="email" type="email" placeholder="Email" required></div>
<div class="field"><i class="fas fa-lock fi"></i><input class="f" name="password" type="password" placeholder="Password" required></div>
<button type="submit" class="submit" id="btnSubmit"><i class="fas fa-arrow-right-to-bracket"></i> Masuk</button>
</form>
<p class="reg">Belum punya akun? <a href="/register">Daftar sekarang</a></p>
</div>
<script>
document.getElementById('form').onsubmit = async (e) => {
  e.preventDefault();
  const btn = document.getElementById('btnSubmit');
  btn.disabled = true; btn.innerHTML = '<i class="fas fa-spinner fa-spin"></i> Loading...';
  const data = Object.fromEntries(new FormData(e.target));
  try {
    const r = await fetch('/api/login', {method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify(data)});
    const j = await r.json();
    const al = document.getElementById('alert');
    if (j.ok) {
      al.innerHTML = '<div class="alert alert-ok"><i class="fas fa-check-circle"></i> Login berhasil...</div>';
      setTimeout(()=>location.href = j.role === 'admin' ? '/admin' : '/dashboard', 700);
    } else {
      al.innerHTML = '<div class="alert alert-err"><i class="fas fa-times-circle"></i> '+j.msg+'</div>';
      btn.disabled = false; btn.innerHTML = '<i class="fas fa-arrow-right-to-bracket"></i> Masuk';
    }
  } catch(err) { document.getElementById('alert').innerHTML = '<div class="alert alert-err">'+err.message+'</div>'; btn.disabled=false; btn.innerHTML='<i class="fas fa-arrow-right-to-bracket"></i> Masuk'; }
};
</script>
</body>
</html>
HTMLEOF

# ---------- REGISTER ----------
cat > "$WEB_ROOT/views/register.html" << 'HTMLEOF'
<!DOCTYPE html>
<html lang="id">
<head>
<meta charset="UTF-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Daftar</title>
<link rel="stylesheet" href="https://cdnjs.cloudflare.com/ajax/libs/font-awesome/6.5.1/css/all.min.css">
<link rel="stylesheet" href="/common.css">
<style>
body{display:flex;align-items:center;justify-content:center;padding:20px;position:relative;overflow:hidden}
body::before,body::after{content:'';position:absolute;border-radius:50%;filter:blur(80px);opacity:.3;z-index:0;animation:float 8s ease-in-out infinite}
body::before{width:400px;height:400px;background:#a855f7;top:-100px;right:-100px}
body::after{width:500px;height:500px;background:#00d4ff;bottom:-150px;left:-150px;animation-delay:-4s}
@keyframes float{0%,100%{transform:translate(0,0) scale(1)}50%{transform:translate(-30px,30px) scale(1.1)}}
.box{position:relative;z-index:1;background:rgba(255,255,255,.06);backdrop-filter:blur(20px);padding:45px 38px;border-radius:22px;border:1px solid rgba(255,255,255,.12);width:420px;max-width:100%;box-shadow:0 20px 60px rgba(0,0,0,.5);animation:slideIn .6s cubic-bezier(.4,0,.2,1)}
@keyframes slideIn{from{opacity:0;transform:translateY(30px) scale(.96)}to{opacity:1;transform:translateY(0) scale(1)}}
.icon-wrap{width:70px;height:70px;margin:0 auto 18px;border-radius:50%;background:linear-gradient(135deg,#a855f7,#00d4ff);display:flex;align-items:center;justify-content:center;font-size:1.8em;box-shadow:0 10px 30px rgba(168,85,247,.4)}
h2{text-align:center;margin-bottom:8px;font-size:1.5em}
p.subtitle{text-align:center;color:#999;margin-bottom:28px;font-size:.9em}
.field{position:relative;margin-bottom:16px}
.field i.fi{position:absolute;left:15px;top:50%;transform:translateY(-50%);color:#00d4ff;font-size:.95em}
.field input{padding-left:45px !important}
button.submit{width:100%;padding:14px;background:linear-gradient(135deg,#a855f7,#667eea);border:none;border-radius:11px;color:#fff;font-size:1.02em;font-weight:700;cursor:pointer;margin-top:8px;transition:.3s;display:flex;align-items:center;justify-content:center;gap:10px}
button.submit:hover{transform:translateY(-2px);box-shadow:0 10px 30px rgba(168,85,247,.4)}
button.submit:disabled{opacity:.7;transform:none}
p.reg{text-align:center;margin-top:22px;font-size:.88em;color:#999}
p.reg a{color:#00d4ff;text-decoration:none;font-weight:600}
</style>
</head>
<body>
<div class="box">
<div class="icon-wrap"><i class="fas fa-user-plus"></i></div>
<h2>Buat Akun Baru ✨</h2>
<p class="subtitle">Gratis & cepat</p>
<div id="alert"></div>
<form id="form">
<div class="field"><i class="fas fa-user fi"></i><input class="f" name="username" placeholder="Username" required></div>
<div class="field"><i class="fas fa-envelope fi"></i><input class="f" name="email" type="email" placeholder="Email" required></div>
<div class="field"><i class="fas fa-lock fi"></i><input class="f" name="password" type="password" minlength="6" placeholder="Password (min 6)" required></div>
<button type="submit" class="submit" id="btnSubmit"><i class="fas fa-user-plus"></i> Daftar Sekarang</button>
</form>
<p class="reg">Sudah punya akun? <a href="/login">Login di sini</a></p>
</div>
<script>
document.getElementById('form').onsubmit = async (e) => {
  e.preventDefault();
  const btn = document.getElementById('btnSubmit');
  btn.disabled = true; btn.innerHTML = '<i class="fas fa-spinner fa-spin"></i> Loading...';
  const data = Object.fromEntries(new FormData(e.target));
  try {
    const r = await fetch('/api/register', {method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify(data)});
    const j = await r.json();
    const al = document.getElementById('alert');
    if (j.ok) {
      al.innerHTML = '<div class="alert alert-ok"><i class="fas fa-check-circle"></i> Daftar berhasil, redirect...</div>';
      setTimeout(()=>location.href='/dashboard', 1000);
    } else {
      al.innerHTML = '<div class="alert alert-err"><i class="fas fa-times-circle"></i> '+j.msg+'</div>';
      btn.disabled = false; btn.innerHTML = '<i class="fas fa-user-plus"></i> Daftar Sekarang';
    }
  } catch(err) { document.getElementById('alert').innerHTML = '<div class="alert alert-err">'+err.message+'</div>'; btn.disabled=false; btn.innerHTML='<i class="fas fa-user-plus"></i> Daftar Sekarang'; }
};
</script>
</body>
</html>
HTMLEOF

echo -e "${GREEN}  ✓ Auth views OK${NC}"

# ---------- LANDING ----------
cat > "$WEB_ROOT/views/landing.html" << 'HTMLEOF'
<!DOCTYPE html>
<html lang="id">
<head>
<meta charset="UTF-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Web Panel - Auto Create Server</title>
<link rel="stylesheet" href="https://cdnjs.cloudflare.com/ajax/libs/font-awesome/6.5.1/css/all.min.css">
<link rel="stylesheet" href="/common.css">
<style>
.navbar{position:sticky;top:0}
.hero{padding:70px 20px 40px;text-align:center;position:relative;overflow:hidden}
.hero::before{content:'';position:absolute;width:600px;height:600px;background:radial-gradient(circle,rgba(0,212,255,.15),transparent 70%);top:-200px;left:50%;transform:translateX(-50%);pointer-events:none}
.hero h1{font-size:2.8em;margin-bottom:15px;background:linear-gradient(135deg,#00d4ff,#a855f7);-webkit-background-clip:text;-webkit-text-fill-color:transparent;line-height:1.2;position:relative}
.hero p{font-size:1.1em;opacity:.8;margin-bottom:35px;max-width:600px;margin-left:auto;margin-right:auto;position:relative}
.cta{display:flex;gap:15px;justify-content:center;flex-wrap:wrap;position:relative}
.cta a{padding:15px 35px;border-radius:12px;text-decoration:none;color:#fff;font-weight:700;display:inline-flex;align-items:center;gap:10px;font-size:1.02em;transition:.3s}
.cta a:hover{transform:translateY(-3px)}
.btn-outline{border:2px solid rgba(102,126,234,.6);background:transparent}
.btn-outline:hover{background:rgba(102,126,234,.15)}
.section{padding:35px 20px;max-width:1100px;margin:auto}
.section-title{text-align:center;font-size:1.7em;margin-bottom:10px;color:#fff}
.section-sub{text-align:center;color:#999;margin-bottom:30px;font-size:.95em}
.stats{display:grid;grid-template-columns:repeat(auto-fit,minmax(180px,1fr));gap:18px}
.stat{background:rgba(255,255,255,.05);border:1px solid rgba(255,255,255,.1);padding:26px 20px;border-radius:16px;text-align:center;transition:.3s}
.stat:hover{transform:translateY(-4px);background:rgba(255,255,255,.08);box-shadow:0 12px 35px rgba(0,0,0,.3)}
.stat i{font-size:2em;color:#00d4ff;margin-bottom:10px;display:block}
.stat .num{font-size:2em;font-weight:800;background:linear-gradient(135deg,#00d4ff,#a855f7);-webkit-background-clip:text;-webkit-text-fill-color:transparent}
.stat .lbl{color:#999;font-size:.85em;margin-top:5px}
.features{display:grid;grid-template-columns:repeat(auto-fit,minmax(240px,1fr));gap:18px}
.card{background:rgba(255,255,255,.05);padding:26px;border-radius:16px;border:1px solid rgba(255,255,255,.1);transition:.3s;text-align:left}
.card:hover{transform:translateY(-4px);background:rgba(255,255,255,.08);box-shadow:0 12px 35px rgba(0,0,0,.3)}
.card i{font-size:34px;color:#00d4ff;margin-bottom:14px;display:block}
.card h3{margin-bottom:8px;font-size:1.05em}
.card p{opacity:.7;font-size:.88em;line-height:1.65}
.ram-options{display:grid;grid-template-columns:repeat(auto-fit,minmax(110px,1fr));gap:12px}
.ram-pill{background:rgba(0,212,255,.1);border:1px solid rgba(0,212,255,.3);padding:16px;border-radius:12px;text-align:center;font-weight:700;color:#00d4ff;font-size:1.02em;transition:.3s}
.ram-pill:hover{transform:translateY(-3px);background:rgba(0,212,255,.18)}
.ram-pill.unli{background:rgba(245,158,11,.15);border-color:rgba(245,158,11,.4);color:#f59e0b}
.chat-box{background:rgba(255,255,255,.05);border:1px solid rgba(255,255,255,.1);border-radius:16px;overflow:hidden;max-width:800px;margin:auto}
.chat-head{padding:16px 20px;background:rgba(0,0,0,.3);border-bottom:1px solid rgba(255,255,255,.1);display:flex;align-items:center;gap:10px;font-weight:700}
.chat-head i{color:#10b981}
.chat-messages{height:340px;overflow-y:auto;padding:16px 20px}
.chat-msg{margin-bottom:12px;display:flex;gap:10px;align-items:flex-start;animation:msgIn .3s ease}
@keyframes msgIn{from{opacity:0;transform:translateY(8px)}to{opacity:1;transform:translateY(0)}}
.chat-msg .av{width:34px;height:34px;border-radius:50%;background:linear-gradient(135deg,#667eea,#764ba2);display:flex;align-items:center;justify-content:center;font-weight:700;flex-shrink:0;font-size:.85em}
.chat-msg .body{background:rgba(255,255,255,.05);padding:9px 13px;border-radius:11px;max-width:80%;word-wrap:break-word}
.chat-msg .name{font-size:.78em;color:#00d4ff;margin-bottom:3px;font-weight:700}
.chat-msg .txt{font-size:.9em;line-height:1.45}
.chat-input{display:flex;gap:8px;padding:12px;background:rgba(0,0,0,.3);border-top:1px solid rgba(255,255,255,.1)}
.chat-input input{flex:1;padding:11px 15px;background:rgba(0,0,0,.35);border:1px solid rgba(255,255,255,.15);border-radius:10px;color:#fff;outline:none}
.chat-input button{padding:11px 20px;background:linear-gradient(135deg,#667eea,#764ba2);border:none;border-radius:10px;color:#fff;cursor:pointer;font-weight:700}
footer{text-align:center;padding:35px 20px;color:#666;font-size:.85em;border-top:1px solid rgba(255,255,255,.06);margin-top:40px}
@media(max-width:640px){.hero h1{font-size:2em}.hero{padding:50px 15px 30px}.section{padding:25px 15px}}
</style>
</head>
<body>
<nav class="navbar">
  <a href="/" class="nav-logo"><i class="fas fa-rocket"></i> <span id="siteName">WebPanel</span></a>
  <div class="nav-right">
    <a href="/login" class="nav-link"><i class="fas fa-sign-in-alt"></i> <span class="hide-sm">Login</span></a>
    <a href="/register" class="nav-link primary"><i class="fas fa-user-plus"></i> <span class="hide-sm">Daftar</span></a>
    <button class="hamburger-btn" id="hamburgerBtn"><i class="fas fa-bars"></i></button>
  </div>
</nav>

<div class="drawer-overlay" id="drawerOverlay"></div>
<div class="drawer" id="drawer">
  <div class="drawer-head">
    <h3><i class="fas fa-compass"></i> Menu Navigasi</h3>
    <button class="drawer-close" id="drawerClose"><i class="fas fa-times"></i></button>
  </div>
  <div class="drawer-body" id="drawerLinks">
    <div class="drawer-empty"><i class="fas fa-spinner fa-spin"></i> Loading...</div>
  </div>
</div>

<div class="hero">
  <h1 id="heroTitle">Buat Server Impianmu 🚀</h1>
  <p id="heroSub">Platform panel hosting otomatis dengan Pterodactyl. Pilih RAM, klik create, server langsung jadi!</p>
  <div class="cta">
    <a href="/register" class="btn-primary"><i class="fas fa-rocket"></i> Mulai Sekarang</a>
    <a href="/login" class="btn-outline"><i class="fas fa-sign-in-alt"></i> Masuk</a>
  </div>
</div>

<div class="section reveal">
  <h2 class="section-title">📊 Statistik Live</h2>
  <p class="section-sub">Data real-time dari server kami</p>
  <div class="stats">
    <div class="stat"><i class="fas fa-users"></i><div class="num" id="stUsers">0</div><div class="lbl">Total User</div></div>
    <div class="stat"><i class="fas fa-server"></i><div class="num" id="stServers">0</div><div class="lbl">Total Server</div></div>
    <div class="stat"><i class="fas fa-check-circle"></i><div class="num" id="stActive">0</div><div class="lbl">Server Aktif</div></div>
    <div class="stat"><i class="fas fa-clock"></i><div class="num" id="stUptime">0h</div><div class="lbl">Uptime</div></div>
  </div>
</div>

<div class="section reveal reveal-right">
  <h2 class="section-title">💾 Pilihan RAM</h2>
  <p class="section-sub">Bebas pilih sesuai kebutuhan</p>
  <div class="ram-options">
    <div class="ram-pill">1 GB</div><div class="ram-pill">2 GB</div><div class="ram-pill">3 GB</div><div class="ram-pill">4 GB</div>
    <div class="ram-pill">5 GB</div><div class="ram-pill">8 GB</div><div class="ram-pill">10 GB</div><div class="ram-pill unli">♾️ Unli</div>
  </div>
</div>

<div class="section reveal">
  <h2 class="section-title">✨ Fitur Unggulan</h2>
  <div class="features">
    <div class="card"><i class="fas fa-bolt"></i><h3>Auto Create</h3><p>Server langsung dibuat otomatis setelah isi form</p></div>
    <div class="card"><i class="fas fa-memory"></i><h3>RAM Fleksibel</h3><p>Pilih RAM 1GB sampai Unlimited sesuai kebutuhan</p></div>
    <div class="card"><i class="fas fa-user-circle"></i><h3>Profile Custom</h3><p>Upload foto profil sendiri max 50MB + bio</p></div>
    <div class="card"><i class="fas fa-headset"></i><h3>Public Chat</h3><p>Diskusi realtime dengan user lain</p></div>
  </div>
</div>

<div class="section reveal reveal-right">
  <h2 class="section-title">💬 Public Chat</h2>
  <p class="section-sub">Login dulu untuk ikut chat</p>
  <div class="chat-box">
    <div class="chat-head"><i class="fas fa-comments"></i> Live Chat</div>
    <div class="chat-messages" id="chatMessages"><p style="color:#999;text-align:center;padding:20px">Loading...</p></div>
    <div class="chat-input">
      <input id="chatInput" placeholder="Login dulu untuk chat..." disabled>
      <button id="chatBtn" disabled><i class="fas fa-paper-plane"></i></button>
    </div>
  </div>
</div>

<footer><p id="footerText">© 2025 Web Panel — All rights reserved</p></footer>

<script src="/common.js"></script>
<script>
async function loadStats(){
  try {
    const j = await (await fetch('/api/public/stats')).json();
    document.getElementById('stUsers').textContent = j.totalUsers;
    document.getElementById('stServers').textContent = j.totalServers;
    document.getElementById('stActive').textContent = j.activeServers;
    const h = Math.floor(j.uptime/3600), m = Math.floor((j.uptime%3600)/60);
    document.getElementById('stUptime').textContent = h + 'h ' + m + 'm';
    if (j.site_name) document.getElementById('siteName').textContent = j.site_name;
    if (j.hero_title) document.getElementById('heroTitle').textContent = j.hero_title;
    if (j.hero_sub) document.getElementById('heroSub').textContent = j.hero_sub;
    if (j.footer_text) document.getElementById('footerText').textContent = j.footer_text;
  } catch(e){}
}

let me = null;
async function loadMe(){ try { const r = await fetch('/api/me'); if (r.ok) me = await r.json(); } catch(e){} }
async function loadChat(){
  try {
    const arr = await (await fetch('/api/chat/messages')).json();
    const box = document.getElementById('chatMessages');
    if (!arr.length) { box.innerHTML = '<p style="color:#999;text-align:center;padding:20px">Belum ada chat. Login & kirim pesan pertama!</p>'; return; }
    box.innerHTML = arr.map(m => `<div class="chat-msg"><div class="av">${escapeHtml(m.username[0].toUpperCase())}</div><div class="body"><div class="name">@${escapeHtml(m.username)}</div><div class="txt">${escapeHtml(m.message)}</div></div></div>`).join('');
    box.scrollTop = box.scrollHeight;
  } catch(e){}
}
async function sendChat(){
  const inp = document.getElementById('chatInput');
  const msg = inp.value.trim();
  if (!msg) return;
  const r = await fetch('/api/chat/send', {method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({message:msg})});
  const j = await r.json();
  if (j.ok) { inp.value=''; loadChat(); } else alert(j.msg);
}

(async () => {
  await loadMe();
  if (me) {
    const inp = document.getElementById('chatInput'), btn = document.getElementById('chatBtn');
    inp.disabled = false; inp.placeholder = 'Ketik pesan...'; btn.disabled = false;
    btn.onclick = sendChat;
    inp.addEventListener('keydown', e => { if (e.key === 'Enter') sendChat(); });
  }
  loadStats(); loadChat();
  setInterval(loadStats, 10000);
  setInterval(loadChat, 5000);
})();
</script>
</body>
</html>
HTMLEOF

echo -e "${GREEN}  ✓ Landing OK${NC}"

# ---------- DASHBOARD USER ----------
cat > "$WEB_ROOT/views/dashboard.html" << 'HTMLEOF'
<!DOCTYPE html>
<html lang="id">
<head>
<meta charset="UTF-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Dashboard</title>
<link rel="stylesheet" href="https://cdnjs.cloudflare.com/ajax/libs/font-awesome/6.5.1/css/all.min.css">
<link rel="stylesheet" href="/common.css">
<style>
.user-block{display:flex;align-items:center;gap:10px;padding:5px 10px;border-radius:10px;cursor:pointer;text-decoration:none;color:#fff;transition:.3s}
.user-block:hover{background:rgba(255,255,255,.08)}
.user-block .uname{font-size:.9em;font-weight:600}
.server-item{background:rgba(0,0,0,.25);border:1px solid rgba(255,255,255,.08);padding:16px 18px;border-radius:14px;margin-bottom:12px;display:flex;justify-content:space-between;align-items:center;flex-wrap:wrap;gap:12px;transition:.3s}
.server-item:hover{background:rgba(255,255,255,.04);border-color:rgba(0,212,255,.3)}
.server-item .name{font-weight:700;color:#00d4ff;font-size:1.05em;display:flex;align-items:center;gap:8px}
.server-item .info{font-size:.8em;color:#999;line-height:1.7;margin-top:5px}
.ram-badge{display:inline-block;padding:3px 10px;border-radius:7px;background:rgba(0,212,255,.15);color:#00d4ff;font-weight:700;font-size:.78em}
.ram-badge.unli{background:rgba(245,158,11,.15);color:#f59e0b}
.empty{color:#888;text-align:center;padding:40px 20px}
.empty i{font-size:3em;opacity:.3;display:block;margin-bottom:12px}
.btn-create{display:inline-flex;align-items:center;gap:10px;padding:16px 38px;background:linear-gradient(135deg,#10b981,#059669);color:#fff;text-decoration:none;border-radius:13px;font-weight:700;font-size:1.05em;transition:.3s;margin-top:10px}
.btn-create:hover{transform:translateY(-3px);box-shadow:0 12px 35px rgba(16,185,129,.4)}
</style>
</head>
<body>
<nav class="navbar">
  <a href="/dashboard" class="nav-logo"><i class="fas fa-rocket"></i> <span id="siteName">WebPanel</span></a>
  <div class="nav-right">
    <a href="/profile" class="user-block" id="userBlock">
      <div id="navAvatarWrap"></div>
      <span class="uname hide-sm" id="me">...</span>
    </a>
    <a href="/api/logout" class="nav-link danger"><i class="fas fa-sign-out-alt"></i> <span class="hide-sm">Logout</span></a>
    <button class="hamburger-btn" id="hamburgerBtn"><i class="fas fa-bars"></i></button>
  </div>
</nav>

<div class="drawer-overlay" id="drawerOverlay"></div>
<div class="drawer" id="drawer">
  <div class="drawer-head"><h3><i class="fas fa-compass"></i> Menu Navigasi</h3><button class="drawer-close" id="drawerClose"><i class="fas fa-times"></i></button></div>
  <div class="drawer-body" id="drawerLinks"><div class="drawer-empty"><i class="fas fa-spinner fa-spin"></i> Loading...</div></div>
</div>

<div class="container">
  <div class="card reveal" style="text-align:center;background:linear-gradient(135deg,rgba(16,185,129,.12),rgba(5,150,105,.08));border-color:rgba(16,185,129,.3)">
    <h2 style="justify-content:center;display:flex;gap:10px"><i class="fas fa-plus-circle" style="color:#10b981"></i> Buat Server Baru</h2>
    <p style="color:#aaa;margin-bottom:8px">Pilih RAM, centang TOS, langsung jadi!</p>
    <a href="/create" class="btn-create"><i class="fas fa-rocket"></i> Create Panel</a>
  </div>

  <div class="card reveal reveal-right">
    <h2 class="page-title"><i class="fas fa-server"></i> Server Saya</h2>
    <div id="servers"><div class="empty"><i class="fas fa-spinner fa-spin"></i>Loading...</div></div>
  </div>
</div>

<script src="/common.js"></script>
<script>
let meData = null;
async function loadMe(){
  meData = await (await fetch('/api/me')).json();
  document.getElementById('me').textContent = meData.display_name || meData.username;
  document.getElementById('navAvatarWrap').innerHTML = avatarHtml(meData, 36);
}
async function loadStats(){
  try { const j = await (await fetch('/api/public/stats')).json(); if(j.site_name) document.getElementById('siteName').textContent = j.site_name; } catch(e){}
}
async function loadServers(){
  const arr = await (await fetch('/api/servers')).json();
  const box = document.getElementById('servers');
  if (!arr.length) { box.innerHTML = '<div class="empty"><i class="fas fa-inbox"></i>Belum ada server. Klik Create Panel!</div>'; return; }
  box.innerHTML = arr.map(s => {
    const ramLabel = s.ram_gb === 0 ? 'Unlimited' : s.ram_gb + ' GB';
    const ramClass = s.ram_gb === 0 ? 'unli' : '';
    return `<div class="server-item">
      <div>
        <div class="name"><i class="fas fa-cube" style="font-size:.85em"></i>${escapeHtml(s.name)}</div>
        <div class="info">ID: ${s.ptero_identifier||'-'} | <span class="ram-badge ${ramClass}">${ramLabel}</span> | Disk: ${s.disk===0?'Unlimited':s.disk+'MB'} | CPU: ${s.cpu===0?'Unlimited':s.cpu+'%'}</div>
        <div class="info"><i class="far fa-calendar"></i> ${new Date(s.created_at).toLocaleString('id-ID')}</div>
      </div>
      <button class="btn btn-danger btn-sm" onclick="delServer(${s.id})"><i class="fas fa-trash"></i></button>
    </div>`;
  }).join('');
}
async function delServer(id){
  if(!confirm('Hapus data server ini dari web?')) return;
  await fetch('/api/servers/'+id, {method:'DELETE'});
  loadServers();
}
loadMe(); loadStats(); loadServers();
</script>
</body>
</html>
HTMLEOF

# ---------- PROFILE ----------
cat > "$WEB_ROOT/views/profile.html" << 'HTMLEOF'
<!DOCTYPE html>
<html lang="id">
<head>
<meta charset="UTF-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Profile</title>
<link rel="stylesheet" href="https://cdnjs.cloudflare.com/ajax/libs/font-awesome/6.5.1/css/all.min.css">
<link rel="stylesheet" href="/common.css">
<style>
.avatar-big{width:110px;height:110px;border-radius:50%;object-fit:cover;border:3px solid #00d4ff;box-shadow:0 8px 25px rgba(0,212,255,.3)}
.avatar-big-fallback{width:110px;height:110px;border-radius:50%;background:linear-gradient(135deg,#667eea,#764ba2);display:flex;align-items:center;justify-content:center;font-size:2.5em;font-weight:800;border:3px solid #00d4ff}
.avatar-row{display:flex;align-items:center;gap:22px;margin-bottom:10px;flex-wrap:wrap}
.upload-btn{position:relative;overflow:hidden;display:inline-block}
.upload-btn input[type=file]{position:absolute;inset:0;opacity:0;cursor:pointer;width:100%;height:100%}
.avatar-wrap{position:relative;display:inline-block}
.avatar-edit{position:absolute;bottom:0;right:0;width:34px;height:34px;border-radius:50%;background:linear-gradient(135deg,#667eea,#764ba2);display:flex;align-items:center;justify-content:center;cursor:pointer;border:2px solid #0a0820;font-size:.85em}
.grid2{display:grid;grid-template-columns:1fr 1fr;gap:16px}
@media(max-width:600px){.grid2{grid-template-columns:1fr}}
.tabs{display:flex;gap:8px;margin-bottom:20px;flex-wrap:wrap}
</style>
</head>
<body>
<nav class="navbar">
  <a href="/dashboard" class="nav-logo"><i class="fas fa-rocket"></i> WebPanel</a>
  <div class="nav-right">
    <a href="/dashboard" class="nav-link"><i class="fas fa-arrow-left"></i> <span class="hide-sm">Dashboard</span></a>
    <a href="/api/logout" class="nav-link danger"><i class="fas fa-sign-out-alt"></i> <span class="hide-sm">Logout</span></a>
    <button class="hamburger-btn" id="hamburgerBtn"><i class="fas fa-bars"></i></button>
  </div>
</nav>

<div class="drawer-overlay" id="drawerOverlay"></div>
<div class="drawer" id="drawer">
  <div class="drawer-head"><h3><i class="fas fa-compass"></i> Menu Navigasi</h3><button class="drawer-close" id="drawerClose"><i class="fas fa-times"></i></button></div>
  <div class="drawer-body" id="drawerLinks"><div class="drawer-empty"><i class="fas fa-spinner fa-spin"></i> Loading...</div></div>
</div>

<div class="container">
  <div class="card reveal">
    <h2 class="page-title"><i class="fas fa-user-circle"></i> Profile Saya</h2>
    <div class="avatar-row">
      <div class="avatar-wrap">
        <div id="avatarPreview"></div>
        <label class="avatar-edit"><i class="fas fa-camera"></i><input type="file" id="avatarInput" accept="image/*" style="position:absolute;inset:0;opacity:0;cursor:pointer"></label>
      </div>
      <div>
        <h3 style="margin-bottom:5px" id="displayName">...</h3>
        <p style="color:#999;font-size:.9em" id="userEmail">...</p>
        <p style="color:#666;font-size:.8em;margin-top:5px"><i class="fas fa-info-circle"></i> Klik ikon kamera untuk ganti foto (max 50MB)</p>
      </div>
    </div>
    <div id="uploadAlert"></div>
  </div>

  <div class="card reveal reveal-right">
    <h2 class="page-title" style="font-size:1.15em"><i class="fas fa-edit"></i> Edit Info</h2>
    <div id="infoAlert"></div>
    <form id="formInfo">
      <div class="grid2">
        <div class="field"><label class="f">Nama Tampilan</label><input class="f" name="display_name" placeholder="Nama kamu"></div>
        <div class="field"><label class="f">Email</label><input class="f" name="email" type="email" placeholder="email@domain.com"></div>
      </div>
      <div class="field"><label class="f">Bio</label><textarea class="f" name="bio" rows="3" placeholder="Tentang kamu..."></textarea></div>
      <button type="submit" class="btn btn-primary"><i class="fas fa-save"></i> Simpan Info</button>
    </form>
  </div>

  <div class="card reveal">
    <h2 class="page-title" style="font-size:1.15em"><i class="fas fa-lock"></i> Ganti Password</h2>
    <div id="passAlert"></div>
    <form id="formPass">
      <div class="grid2">
        <div class="field"><label class="f">Password Lama</label><input class="f" name="old_password" type="password" required></div>
        <div class="field"><label class="f">Password Baru</label><input class="f" name="new_password" type="password" minlength="6" required></div>
      </div>
      <button type="submit" class="btn btn-primary"><i class="fas fa-key"></i> Ganti Password</button>
    </form>
  </div>
</div>

<script src="/common.js"></script>
<script>
let me = null;

function renderAvatar(user){
  const wrap = document.getElementById('avatarPreview');
  if (user.avatar) {
    wrap.innerHTML = `<img src="${escapeHtml(user.avatar)}" class="avatar-big" onerror="this.style.display='none';this.nextElementSibling.style.display='flex'"><div class="avatar-big-fallback" style="display:none">${(user.display_name||user.username)[0].toUpperCase()}</div>`;
  } else {
    wrap.innerHTML = `<div class="avatar-big-fallback">${(user.display_name||user.username)[0].toUpperCase()}</div>`;
  }
}

async function loadMe(){
  me = await (await fetch('/api/me')).json();
  document.getElementById('displayName').textContent = me.display_name || me.username;
  document.getElementById('userEmail').textContent = me.email;
  const f = document.getElementById('formInfo');
  f.elements.display_name.value = me.display_name || '';
  f.elements.email.value = me.email || '';
  f.elements.bio.value = me.bio || '';
  renderAvatar(me);
}

document.getElementById('avatarInput').addEventListener('change', async (e) => {
  const file = e.target.files[0];
  if (!file) return;
  if (file.size > 50*1024*1024) { document.getElementById('uploadAlert').innerHTML = '<div class="alert alert-err"><i class="fas fa-times-circle"></i> File terlalu besar! Max 50MB</div>'; return; }
  const al = document.getElementById('uploadAlert');
  al.innerHTML = '<div class="alert alert-ok"><i class="fas fa-spinner fa-spin"></i> Mengupload...</div>';
  const fd = new FormData();
  fd.append('avatar', file);
  try {
    const r = await fetch('/api/profile/avatar', {method:'POST', body:fd});
    const j = await r.json();
    if (j.ok) {
      al.innerHTML = '<div class="alert alert-ok"><i class="fas fa-check-circle"></i> Foto berhasil diupdate!</div>';
      me.avatar = j.url;
      renderAvatar(me);
      setTimeout(()=>al.innerHTML='', 3000);
    } else {
      al.innerHTML = '<div class="alert alert-err"><i class="fas fa-times-circle"></i> '+j.msg+'</div>';
    }
  } catch(err) {
    al.innerHTML = '<div class="alert alert-err">'+err.message+'</div>';
  }
});

document.getElementById('formInfo').onsubmit = async (e) => {
  e.preventDefault();
  const data = Object.fromEntries(new FormData(e.target));
  const r = await fetch('/api/profile/update', {method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify(data)});
  const j = await r.json();
  const al = document.getElementById('infoAlert');
  if (j.ok) { al.innerHTML = '<div class="alert alert-ok"><i class="fas fa-check-circle"></i> Tersimpan!</div>'; loadMe(); }
  else al.innerHTML = '<div class="alert alert-err">'+j.msg+'</div>';
  setTimeout(()=>al.innerHTML='', 3000);
};

document.getElementById('formPass').onsubmit = async (e) => {
  e.preventDefault();
  const data = Object.fromEntries(new FormData(e.target));
  const r = await fetch('/api/profile/password', {method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify(data)});
  const j = await r.json();
  const al = document.getElementById('passAlert');
  if (j.ok) { al.innerHTML = '<div class="alert alert-ok"><i class="fas fa-check-circle"></i> Password diubah!</div>'; e.target.reset(); }
  else al.innerHTML = '<div class="alert alert-err">'+j.msg+'</div>';
  setTimeout(()=>al.innerHTML='', 3000);
};

loadMe();
</script>
</body>
</html>
HTMLEOF

echo -e "${GREEN}  ✓ Profile OK${NC}"

# ---------- CREATE PANEL ----------
cat > "$WEB_ROOT/views/create.html" << 'HTMLEOF'
<!DOCTYPE html>
<html lang="id">
<head>
<meta charset="UTF-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Create Panel</title>
<link rel="stylesheet" href="https://cdnjs.cloudflare.com/ajax/libs/font-awesome/6.5.1/css/all.min.css">
<link rel="stylesheet" href="/common.css">
<style>
.ram-grid{display:grid;grid-template-columns:repeat(4,1fr);gap:10px;margin-top:8px}
@media(max-width:600px){.ram-grid{grid-template-columns:repeat(2,1fr)}}
.ram-opt{padding:15px 8px;background:rgba(0,0,0,.3);border:2px solid rgba(255,255,255,.1);border-radius:11px;cursor:pointer;text-align:center;transition:.2s;font-weight:700;font-size:.95em}
.ram-opt:hover{border-color:#667eea;background:rgba(102,126,234,.1)}
.ram-opt.selected{border-color:#00d4ff;background:rgba(0,212,255,.15);color:#00d4ff;transform:scale(1.03)}
.ram-opt.unli.selected{border-color:#f59e0b;background:rgba(245,158,11,.15);color:#f59e0b}
.ram-opt small{display:block;font-size:.72em;color:#888;margin-top:4px;font-weight:normal}
.tos-box{background:rgba(245,158,11,.08);border:1px solid rgba(245,158,11,.3);padding:20px;border-radius:13px;margin-top:20px}
.tos-box h3{color:#f59e0b;margin-bottom:12px;font-size:1em;display:flex;align-items:center;gap:8px}
.tos-box ul{list-style:none;font-size:.88em;color:#ccc;line-height:1.9}
.tos-box ul li{margin-bottom:3px}
.tos-box ul li::before{content:'⚠️';margin-right:8px}
.tos-check{display:flex;align-items:flex-start;gap:10px;margin-top:15px;padding:13px;background:rgba(0,0,0,.25);border-radius:10px;cursor:pointer;border:1px solid rgba(255,255,255,.1)}
.tos-check input{width:auto;margin-top:2px;transform:scale(1.3);cursor:pointer;accent-color:#10b981}
.tos-check label{margin:0;cursor:pointer;font-size:.9em;color:#fff;font-weight:normal}
button.submit{width:100%;padding:16px;background:linear-gradient(135deg,#10b981,#059669);border:none;border-radius:13px;color:#fff;font-size:1.08em;font-weight:700;cursor:pointer;margin-top:20px;display:flex;align-items:center;justify-content:center;gap:10px;transition:.3s}
button.submit:hover{transform:translateY(-2px);box-shadow:0 12px 35px rgba(16,185,129,.4)}
button.submit:disabled{opacity:.6;cursor:not-allowed;transform:none}
.cred-box{background:rgba(0,0,0,.4);padding:22px;border-radius:13px;margin-top:15px;font-size:.9em;line-height:2;border-left:4px solid #10b981}
.cred-box .line{display:flex;gap:8px;align-items:center}
.grid2{display:grid;grid-template-columns:1fr 1fr;gap:14px}
@media(max-width:600px){.grid2{grid-template-columns:1fr}}
</style>
</head>
<body>
<nav class="navbar">
  <a href="/create" class="nav-logo"><i class="fas fa-rocket"></i> Create Panel</a>
  <div class="nav-right">
    <a href="/dashboard" class="nav-link"><i class="fas fa-arrow-left"></i> <span class="hide-sm">Dashboard</span></a>
    <button class="hamburger-btn" id="hamburgerBtn"><i class="fas fa-bars"></i></button>
  </div>
</nav>

<div class="drawer-overlay" id="drawerOverlay"></div>
<div class="drawer" id="drawer">
  <div class="drawer-head"><h3><i class="fas fa-compass"></i> Menu</h3><button class="drawer-close" id="drawerClose"><i class="fas fa-times"></i></button></div>
  <div class="drawer-body" id="drawerLinks"><div class="drawer-empty"><i class="fas fa-spinner fa-spin"></i> Loading...</div></div>
</div>

<div class="container">
  <div class="card reveal">
    <h2 class="page-title"><i class="fas fa-plus-circle"></i> Buat Server Baru</h2>
    <div id="alert"></div>
    <form id="form">
      <div class="grid2">
        <div class="field"><label class="f">Nama Server</label><input class="f" name="name" placeholder="Server Saya" required></div>
        <div class="field"><label class="f">Email Panel</label><input class="f" name="email" type="email" placeholder="email@domain.com" required></div>
        <div class="field"><label class="f">Username Panel</label><input class="f" name="username" placeholder="username" required></div>
        <div class="field"><label class="f">Password Panel</label><input class="f" name="password" type="password" minlength="6" placeholder="min 6 karakter" required></div>
      </div>

      <label class="f">Pilih RAM Server</label>
      <div class="ram-grid" id="ramGrid">
        <div class="ram-opt" data-ram="1">1 GB</div>
        <div class="ram-opt" data-ram="2">2 GB</div>
        <div class="ram-opt" data-ram="3">3 GB</div>
        <div class="ram-opt" data-ram="4">4 GB</div>
        <div class="ram-opt" data-ram="5">5 GB</div>
        <div class="ram-opt" data-ram="8">8 GB</div>
        <div class="ram-opt" data-ram="10">10 GB</div>
        <div class="ram-opt unli" data-ram="0">♾️ Unli<small>Tanpa batas</small></div>
      </div>
      <input type="hidden" name="ram_gb" id="ramVal" value="1" required>

      <div class="tos-box">
        <h3><i class="fas fa-exclamation-triangle"></i> Syarat & Ketentuan (WAJIB)</h3>
        <ul>
          <li>Dilarang menggunakan server untuk DDOS / attack</li>
          <li>Dilarang membuat script mining crypto</li>
          <li>Dilarang menyebar link panel ke orang lain</li>
          <li>Dilarang menggunakan server untuk aktivitas ilegal</li>
          <li>Jaga kerahasiaan akun panel Anda</li>
          <li>Masa berlaku panel 1 bulan (bisa diperpanjang)</li>
          <li>Pelanggaran = banned permanen tanpa refund</li>
        </ul>
        <div class="tos-check">
          <input type="checkbox" id="tosChk" required>
          <label for="tosChk">Saya sudah membaca dan menyetujui semua syarat & ketentuan di atas</label>
        </div>
      </div>

      <button type="submit" class="submit" id="btnSubmit"><i class="fas fa-rocket"></i> Create Panel Sekarang</button>
    </form>
    <div id="result"></div>
  </div>
</div>

<script src="/common.js"></script>
<script>
let selectedRam = 1;
document.querySelectorAll('.ram-opt').forEach(el => {
  el.onclick = () => {
    document.querySelectorAll('.ram-opt').forEach(x => x.classList.remove('selected'));
    el.classList.add('selected');
    selectedRam = parseInt(el.dataset.ram);
    document.getElementById('ramVal').value = selectedRam;
  };
});
document.querySelector('.ram-opt[data-ram="1"]').click();

document.getElementById('form').onsubmit = async (e) => {
  e.preventDefault();
  const btn = document.getElementById('btnSubmit');
  btn.disabled = true; btn.innerHTML = '<i class="fas fa-spinner fa-spin"></i> Membuat server...';
  const data = Object.fromEntries(new FormData(e.target));
  data.ram_gb = selectedRam;
  data.tos = document.getElementById('tosChk').checked ? 1 : 0;
  const al = document.getElementById('alert');
  al.innerHTML = '';
  try {
    const r = await fetch('/api/create-server', {method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify(data)});
    const j = await r.json();
    if (j.ok) {
      al.innerHTML = '<div class="alert alert-ok"><i class="fas fa-check-circle"></i> Server berhasil dibuat!</div>';
      document.getElementById('result').innerHTML = `
        <div class="cred-box">
          <div style="color:#10b981;font-weight:700;margin-bottom:12px"><i class="fas fa-check-circle"></i> DATA AKUN PANEL ANDA</div>
          <div class="line"><i class="fas fa-user" style="color:#00d4ff;width:20px"></i> <b>Username:</b> ${escapeHtml(j.data.username)}</div>
          <div class="line"><i class="fas fa-key" style="color:#00d4ff;width:20px"></i> <b>Password:</b> ${escapeHtml(j.data.password)}</div>
          <div class="line"><i class="fas fa-memory" style="color:#00d4ff;width:20px"></i> <b>RAM:</b> ${j.data.ram}</div>
          <div class="line"><i class="fas fa-globe" style="color:#00d4ff;width:20px"></i> <b>Panel:</b> <a href="${escapeHtml(j.data.ptero_url)}" target="_blank" style="color:#00d4ff">${escapeHtml(j.data.ptero_url)}</a></div>
          <div class="line"><i class="fas fa-cube" style="color:#00d4ff;width:20px"></i> <b>Server ID:</b> ${escapeHtml(j.data.server_id)}</div>
          <div style="margin-top:15px;color:#f59e0b;font-size:.85em"><i class="fas fa-exclamation-triangle"></i> Simpan data ini baik-baik!</div>
        </div>
        <a href="/dashboard" class="btn btn-primary" style="display:flex;text-align:center;margin-top:15px;justify-content:center"><i class="fas fa-arrow-left"></i> Kembali ke Dashboard</a>`;
      document.getElementById('form').style.display = 'none';
    } else {
      al.innerHTML = '<div class="alert alert-err"><i class="fas fa-times-circle"></i> '+j.msg+'</div>';
      btn.disabled = false; btn.innerHTML = '<i class="fas fa-rocket"></i> Create Panel Sekarang';
    }
  } catch(err) {
    al.innerHTML = '<div class="alert alert-err"><i class="fas fa-times-circle"></i> '+err.message+'</div>';
    btn.disabled = false; btn.innerHTML = '<i class="fas fa-rocket"></i> Create Panel Sekarang';
  }
};
</script>
</body>
</html>
HTMLEOF

echo -e "${GREEN}  ✓ Create OK${NC}"

# ---------- ADMIN ----------
cat > "$WEB_ROOT/views/admin.html" << 'HTMLEOF'
<!DOCTYPE html>
<html lang="id">
<head>
<meta charset="UTF-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Admin Panel</title>
<link rel="stylesheet" href="https://cdnjs.cloudflare.com/ajax/libs/font-awesome/6.5.1/css/all.min.css">
<link rel="stylesheet" href="/common.css">
<style>
.grid2{display:grid;grid-template-columns:1fr 1fr;gap:14px}
@media(max-width:600px){.grid2{grid-template-columns:1fr}}
</style>
</head>
<body>
<nav class="navbar">
  <a href="/admin" class="nav-logo"><i class="fas fa-shield-alt" style="color:#f59e0b"></i> Admin Panel</a>
  <div class="nav-right">
    <span style="color:#999;font-size:.88em" class="hide-sm"><i class="fas fa-user-shield"></i> <span id="me">...</span></span>
    <a href="/api/logout" class="nav-link danger"><i class="fas fa-sign-out-alt"></i> <span class="hide-sm">Logout</span></a>
    <button class="hamburger-btn" id="hamburgerBtn"><i class="fas fa-bars"></i></button>
  </div>
</nav>

<div class="drawer-overlay" id="drawerOverlay"></div>
<div class="drawer" id="drawer">
  <div class="drawer-head"><h3><i class="fas fa-compass"></i> Menu</h3><button class="drawer-close" id="drawerClose"><i class="fas fa-times"></i></button></div>
  <div class="drawer-body" id="drawerLinks"><div class="drawer-empty"><i class="fas fa-spinner fa-spin"></i> Loading...</div></div>
</div>

<div class="container">
  <div id="alert"></div>
  <div class="tabs">
    <button class="tab-btn active" data-tab="overview"><i class="fas fa-chart-line"></i> Overview</button>
    <button class="tab-btn" data-tab="settings"><i class="fas fa-cog"></i> Pengaturan</button>
    <button class="tab-btn" data-tab="links"><i class="fas fa-link"></i> Menu Links</button>
    <button class="tab-btn" data-tab="users"><i class="fas fa-users"></i> Users</button>
    <button class="tab-btn" data-tab="servers"><i class="fas fa-server"></i> Servers</button>
  </div>

  <div class="tab-content active" id="overview">
    <div class="stats-grid">
      <div class="stat-card"><div class="icon" style="color:#00d4ff"><i class="fas fa-users"></i></div><div class="num" id="st-users">0</div><div class="lbl">Total Users</div></div>
      <div class="stat-card"><div class="icon" style="color:#a855f7"><i class="fas fa-server"></i></div><div class="num" id="st-servers">0</div><div class="lbl">Total Servers</div></div>
      <div class="stat-card"><div class="icon" style="color:#f59e0b"><i class="fas fa-user-shield"></i></div><div class="num" id="st-admins">0</div><div class="lbl">Admin</div></div>
      <div class="stat-card"><div class="icon" style="color:#10b981"><i class="fas fa-check-circle"></i></div><div class="num" id="st-active">0</div><div class="lbl">Server Aktif</div></div>
    </div>
    <div class="card">
      <h2 class="page-title"><i class="fas fa-info-circle"></i> Info Admin</h2>
      <p style="color:#aaa;line-height:2">
        <i class="fas fa-cog" style="color:#00d4ff;width:20px"></i> <b>Pengaturan</b> — atur URL Pterodactyl, token, egg, location, disk, CPU, teks hero & footer<br>
        <i class="fas fa-link" style="color:#00d4ff;width:20px"></i> <b>Menu Links</b> — isi link yang muncul di hamburger menu user<br>
        <i class="fas fa-users" style="color:#00d4ff;width:20px"></i> <b>Users</b> — kelola user terdaftar<br>
        <i class="fas fa-server" style="color:#00d4ff;width:20px"></i> <b>Servers</b> — lihat & hapus semua server<br><br>
        🎯 <b style="color:#f59e0b">RAM otomatis</b>: user pilih 1GB → Pterodactyl dapat 1024MB<br>
        🎯 <b style="color:#f59e0b">Unlimited</b> = 0 (tanpa limit di Pterodactyl)
      </p>
    </div>
  </div>

  <div class="tab-content" id="settings">
    <div class="card">
      <h2 class="page-title"><i class="fas fa-cog"></i> Pengaturan Situs</h2>
      <form id="form-settings">
        <div class="grid2">
          <div class="field"><label class="f">Nama Situs</label><input class="f" name="site_name"></div>
          <div class="field"><label class="f">Footer Text</label><input class="f" name="footer_text"></div>
        </div>
        <div class="field"><label class="f">Judul Hero (Landing)</label><input class="f" name="hero_title"></div>
        <div class="field"><label class="f">Subjudul Hero</label><input class="f" name="hero_sub"></div>
        <h3 style="margin:20px 0 12px;color:#00d4ff;font-size:.95em"><i class="fas fa-server"></i> Pterodactyl</h3>
        <div class="field"><label class="f">URL Pterodactyl Panel</label><input class="f" name="ptero_url" placeholder="https://panel.domain.com"></div>
        <div class="field"><label class="f">PTLA Token</label><input class="f" name="plta" placeholder="ptla_xxxxxxxx"></div>
        <div class="grid2">
          <div class="field"><label class="f">Egg ID</label><input class="f" name="egg" type="number"></div>
          <div class="field"><label class="f">Location ID</label><input class="f" name="loc" type="number"></div>
          <div class="field"><label class="f">Disk default (MB)</label><input class="f" name="disk" type="number"></div>
          <div class="field"><label class="f">CPU default (%)</label><input class="f" name="cpu" type="number"></div>
        </div>
        <button type="submit" class="btn btn-primary"><i class="fas fa-save"></i> Simpan</button>
      </form>
    </div>
  </div>

  <div class="tab-content" id="links">
    <div class="card">
      <h2 class="page-title"><i class="fas fa-link"></i> Menu Hamburger (Links)</h2>
      <p style="color:#999;font-size:.88em;margin-bottom:15px">Link ini akan muncul di menu hamburger semua user.</p>
      <form id="form-link" style="margin-bottom:20px;padding:15px;background:rgba(0,0,0,.2);border-radius:12px">
        <div class="grid2">
          <div class="field"><label class="f">Nama Link</label><input class="f" name="name" placeholder="Discord Server" required></div>
          <div class="field"><label class="f">URL</label><input class="f" name="url" placeholder="https://discord.gg/xxx" required></div>
          <div class="field"><label class="f">Icon (FontAwesome class)</label><input class="f" name="icon" value="fas fa-link" placeholder="fas fa-link"></div>
          <div class="field"><label class="f">Urutan</label><input class="f" name="sort_order" type="number" value="0"></div>
        </div>
        <button type="submit" class="btn btn-success btn-sm" id="btnLink"><i class="fas fa-plus"></i> Tambah Link</button>
        <button type="button" class="btn btn-danger btn-sm" id="cancelEdit" style="display:none" onclick="cancelEditLink()"><i class="fas fa-times"></i> Batal Edit</button>
      </form>
      <div class="table-wrap"><table>
        <thead><tr><th>Icon</th><th>Nama</th><th>URL</th><th>Urutan</th><th>Aksi</th></tr></thead>
        <tbody id="tbl-links"></tbody>
      </table></div>
    </div>
  </div>

  <div class="tab-content" id="users">
    <div class="card">
      <h2 class="page-title"><i class="fas fa-users"></i> Users</h2>
      <div class="table-wrap"><table>
        <thead><tr><th>ID</th><th>User</th><th>Email</th><th>Role</th><th>Dibuat</th><th>Aksi</th></tr></thead>
        <tbody id="tbl-users"></tbody>
      </table></div>
    </div>
  </div>

  <div class="tab-content" id="servers">
    <div class="card">
      <h2 class="page-title"><i class="fas fa-server"></i> Servers</h2>
      <div class="table-wrap"><table>
        <thead><tr><th>ID</th><th>Nama</th><th>User</th><th>RAM</th><th>Disk</th><th>CPU</th><th>Aksi</th></tr></thead>
        <tbody id="tbl-servers"></tbody>
      </table></div>
    </div>
  </div>
</div>

<script src="/common.js"></script>
<script>
function alertBox(msg, ok=true){
  const el = document.getElementById('alert');
  el.innerHTML = `<div class="alert ${ok?'alert-ok':'alert-err'}"><i class="fas fa-${ok?'check-circle':'times-circle'}"></i> ${msg}</div>`;
  setTimeout(()=>el.innerHTML='', 3500);
}
let editingLinkId = null;

async function loadMe(){ const j = await (await fetch('/api/me')).json(); document.getElementById('me').textContent = j.username; }
async function loadStats(){
  const j = await (await fetch('/api/admin/stats')).json();
  document.getElementById('st-users').textContent = j.users;
  document.getElementById('st-servers').textContent = j.servers;
  document.getElementById('st-admins').textContent = j.admins;
  document.getElementById('st-active').textContent = j.activeServers;
}
async function loadSettings(){
  const j = await (await fetch('/api/admin/settings')).json();
  const f = document.getElementById('form-settings');
  for (const [k,v] of Object.entries(j)) if (f.elements[k]) f.elements[k].value = v;
}
async function loadUsers(){
  const arr = await (await fetch('/api/admin/users')).json();
  document.getElementById('tbl-users').innerHTML = arr.map(u => `
    <tr>
      <td>${u.id}</td>
      <td><b style="color:#00d4ff">${escapeHtml(u.display_name || u.username)}</b><br><span style="font-size:.78em;color:#888">@${escapeHtml(u.username)}</span></td>
      <td>${escapeHtml(u.email)}</td>
      <td><span style="padding:3px 9px;border-radius:7px;font-size:.78em;background:${u.role==='admin'?'rgba(245,158,11,.2);color:#f59e0b':'rgba(0,212,255,.2);color:#00d4ff'}">${u.role}</span></td>
      <td>${new Date(u.created_at).toLocaleDateString('id-ID')}</td>
      <td>${u.role!=='admin'?`<button class="btn btn-danger btn-sm" onclick="delUser(${u.id})"><i class="fas fa-trash"></i></button>`:'-'}</td>
    </tr>`).join('');
}
async function loadServers(){
  const arr = await (await fetch('/api/admin/servers')).json();
  document.getElementById('tbl-servers').innerHTML = arr.length ? arr.map(s => `
    <tr>
      <td>${s.id}</td>
      <td><b style="color:#00d4ff">${escapeHtml(s.name)}</b></td>
      <td>${escapeHtml(s.username)}</td>
      <td>${s.ram_gb===0?'♾️ Unli':s.ram_gb+' GB'}</td>
      <td>${s.disk===0?'♾️':s.disk+'MB'}</td>
      <td>${s.cpu===0?'♾️':s.cpu+'%'}</td>
      <td><button class="btn btn-danger btn-sm" onclick="delServer(${s.id})"><i class="fas fa-trash"></i></button></td>
    </tr>`).join('') : '<tr><td colspan="7" style="text-align:center;color:#888;padding:25px">Belum ada</td></tr>';
}
async function loadLinks(){
  const arr = await (await fetch('/api/admin/links')).json();
  document.getElementById('tbl-links').innerHTML = arr.length ? arr.map(l => `
    <tr>
      <td><i class="${escapeHtml(l.icon)}" style="color:#00d4ff"></i></td>
      <td>${escapeHtml(l.name)}</td>
      <td><a href="${escapeHtml(l.url)}" target="_blank" style="color:#00d4ff">${escapeHtml(l.url)}</a></td>
      <td>${l.sort_order}</td>
      <td>
        <button class="btn btn-primary btn-sm" onclick='editLink(${JSON.stringify(l).replace(/'/g,"&#39;")})'><i class="fas fa-edit"></i></button>
        <button class="btn btn-danger btn-sm" onclick="delLink(${l.id})"><i class="fas fa-trash"></i></button>
      </td>
    </tr>`).join('') : '<tr><td colspan="5" style="text-align:center;color:#888;padding:25px">Belum ada link. Tambah di atas.</td></tr>';
}
function editLink(l){
  editingLinkId = l.id;
  const f = document.getElementById('form-link');
  f.elements.name.value = l.name;
  f.elements.url.value = l.url;
  f.elements.icon.value = l.icon;
  f.elements.sort_order.value = l.sort_order;
  document.getElementById('btnLink').innerHTML = '<i class="fas fa-save"></i> Update Link';
  document.getElementById('cancelEdit').style.display = 'inline-flex';
  f.scrollIntoView({behavior:'smooth'});
}
function cancelEditLink(){
  editingLinkId = null;
  document.getElementById('form-link').reset();
  document.getElementById('btnLink').innerHTML = '<i class="fas fa-plus"></i> Tambah Link';
  document.getElementById('cancelEdit').style.display = 'none';
}

document.getElementById('form-settings').onsubmit = async (e) => {
  e.preventDefault();
  const data = Object.fromEntries(new FormData(e.target));
  const r = await fetch('/api/admin/settings',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify(data)});
  const j = await r.json();
  if(j.ok) alertBox('Pengaturan tersimpan!'); else alertBox(j.msg||'Gagal', false);
};

document.getElementById('form-link').onsubmit = async (e) => {
  e.preventDefault();
  const data = Object.fromEntries(new FormData(e.target));
  let url = '/api/admin/links', method = 'POST';
  if (editingLinkId) { url += '/' + editingLinkId; method = 'PUT'; }
  const r = await fetch(url,{method,headers:{'Content-Type':'application/json'},body:JSON.stringify(data)});
  const j = await r.json();
  if(j.ok){ alertBox(editingLinkId?'Link diupdate!':'Link ditambah!'); cancelEditLink(); loadLinks(); }
  else alertBox(j.msg||'Gagal', false);
};

async function delUser(id){ if(!confirm('Hapus user?')) return; await fetch('/api/admin/users/'+id,{method:'DELETE'}); loadUsers(); loadStats(); }
async function delServer(id){ if(!confirm('Hapus server?')) return; await fetch('/api/admin/servers/'+id,{method:'DELETE'}); loadServers(); loadStats(); }
async function delLink(id){ if(!confirm('Hapus link?')) return; await fetch('/api/admin/links/'+id,{method:'DELETE'}); loadLinks(); }

document.querySelectorAll('.tab-btn').forEach(btn => {
  btn.onclick = () => {
    document.querySelectorAll('.tab-btn').forEach(b => b.classList.remove('active'));
    document.querySelectorAll('.tab-content').forEach(c => c.classList.remove('active'));
    btn.classList.add('active');
    document.getElementById(btn.dataset.tab).classList.add('active');
  };
});
loadMe(); loadStats(); loadSettings(); loadUsers(); loadServers(); loadLinks();
</script>
</body>
</html>
HTMLEOF

echo -e "${GREEN}  ✓ Admin OK${NC}"

# ============ 7. NGINX + PM2 ============
echo -e "${CYAN}[7/8] Setup Nginx & PM2...${NC}"
cat > "$NGINX_CONF" << NGINXEOF
server {
    listen 80;
    listen [::]:80;
    server_name $DOMAIN;
    client_max_body_size 60M;

    location / {
        proxy_pass http://127.0.0.1:$APP_PORT;
        proxy_http_version 1.1;
        proxy_set_header Upgrade \$http_upgrade;
        proxy_set_header Connection 'upgrade';
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
        proxy_cache_bypass \$http_upgrade;
    }
}
NGINXEOF

ln -sf "$NGINX_CONF" /etc/nginx/sites-enabled/
[[ -f /etc/nginx/sites-enabled/default ]] && rm -f /etc/nginx/sites-enabled/default
nginx -t >/dev/null 2>&1 && systemctl reload nginx || { nginx -t; exit 1; }

cd "$WEB_ROOT"
pm2 delete webpanel >/dev/null 2>&1
pm2 start app.js --name webpanel >/dev/null 2>&1
pm2 save >/dev/null 2>&1
pm2 startup systemd -u root --hp /root >/dev/null 2>&1

ufw allow 22/tcp >/dev/null 2>&1
ufw allow 80/tcp >/dev/null 2>&1
ufw allow 443/tcp >/dev/null 2>&1
echo "y" | ufw enable >/dev/null 2>&1

if [[ -z "$SKIP_SSL" ]]; then
  echo -e "${CYAN}[8/8] Setup SSL...${NC}"
  certbot --nginx -d "$DOMAIN" --non-interactive --agree-tos -m "$EMAIL" --redirect >/dev/null 2>&1
  if [[ -f "/etc/letsencrypt/live/$DOMAIN/fullchain.pem" ]]; then PROTO="https"; echo -e "${GREEN}  ✓ SSL OK${NC}";
  else PROTO="http"; echo -e "${YELLOW}  ⚠️ SSL gagal${NC}"; fi
else
  PROTO="http"
fi

clear
echo -e "${GREEN}╔════════════════════════════════════════════╗${NC}"
echo -e "${GREEN}║  ✅ INSTALL v3 BERHASIL!                   ║${NC}"
echo -e "${GREEN}╚════════════════════════════════════════════╝${NC}"
echo ""
echo -e "${CYAN}🌐 Panel   :${NC} $PROTO://$DOMAIN"
echo -e "${CYAN}⚙️  Setup   :${NC} $PROTO://$DOMAIN/setup"
echo -e "${CYAN}👤 Admin   :${NC} $PROTO://$DOMAIN/admin"
echo ""
echo -e "${YELLOW}📌 FITUR BARU v3:${NC}"
echo -e "  ✅ Profile photo upload (max 50MB)"
echo -e "  ✅ Ganti nama, email, bio, password"
echo -e "  ✅ Hamburger menu (link custom dari admin)"
echo -e "  ✅ Animasi scroll dari samping ke tengah"
echo -e "  ✅ Fix double dash & create server bug"
echo -e "  ✅ Tampilan login/register baru keren"
echo ""
echo -e "${MAGENTA}Log    :${NC} pm2 logs webpanel"
echo -e "${MAGENTA}Status :${NC} pm2 status"
echo -e "${GREEN}🎉 Selesai!${NC}"
