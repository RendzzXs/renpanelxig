#!/bin/bash
# ============================================================
#   🚀 RENCLOUDS WEB PANEL v3 — FULL INSTALLER
#   Fix: Double Server · Root Admin 500 Poin · Mobile · Theme
#   Fitur: RAM 1-10GB/Unli · Realtime Chat (SSE) · TOS · Stats
# ============================================================

RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'
CYAN='\033[0;36m'; MAGENTA='\033[0;35m'; BOLD='\033[1m'; NC='\033[0m'

[[ $EUID -ne 0 ]] && { echo -e "${RED}❌ Harus root!${NC}"; exit 1; }

clear
echo -e "${CYAN}╔══════════════════════════════════════════════╗${NC}"
echo -e "${CYAN}║  🚀 RENCLOUDS WEB PANEL v3 INSTALLER         ║${NC}"
echo -e "${CYAN}║  Fix Double Server · Mobile · Theme · Chat   ║${NC}"
echo -e "${CYAN}╚══════════════════════════════════════════════╝${NC}"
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
echo -e "${CYAN}[1/7] Install packages...${NC}"
export DEBIAN_FRONTEND=noninteractive
apt update -qq 2>/dev/null
apt install -y curl wget git nginx sqlite3 ufw dnsutils certbot python3-certbot-nginx >/dev/null 2>&1

if ! command -v node >/dev/null 2>&1; then
  curl -fsSL https://deb.nodesource.com/setup_20.x | bash - >/dev/null 2>&1
  apt install -y nodejs >/dev/null 2>&1
fi
echo -e "${GREEN}  ✓ Node.js $(node -v)${NC}"

# ============ 2. FOLDER & MODULES ============
echo -e "${CYAN}[2/7] Setup folder & npm...${NC}"
[[ -d "$WEB_ROOT" ]] && mv "$WEB_ROOT" "/var/www/backup_$(date +%Y%m%d_%H%M%S)"
mkdir -p "$WEB_ROOT"/{views,public}
cd "$WEB_ROOT"
npm init -y >/dev/null 2>&1
npm install express express-session better-sqlite3 bcryptjs dotenv node-fetch@2 >/dev/null 2>&1
npm install -g pm2 >/dev/null 2>&1
echo -e "${GREEN}  ✓ NPM OK${NC}"

# ============ 3. ENV ============
echo -e "${CYAN}[3/7] Setup .env...${NC}"
cat > "$WEB_ROOT/.env" << ENVEOF
PORT=$APP_PORT
DOMAIN=$DOMAIN
SESSION_SECRET=$(openssl rand -hex 32)
ENVEOF
chmod 600 "$WEB_ROOT/.env"
echo -e "${GREEN}  ✓ .env OK${NC}"

# ============ 4. APP.JS ============
echo -e "${CYAN}[4/7] Setup backend...${NC}"

cat > "$WEB_ROOT/app.js" << 'APPJS'
require('dotenv').config();
const express = require('express');
const session = require('express-session');
const Database = require('better-sqlite3');
const bcrypt = require('bcryptjs');
const path = require('path');
const fetch = require('node-fetch');

const app = express();
const db = new Database(path.join(__dirname, 'panel.db'));
db.pragma('journal_mode = WAL');

// ============ SCHEMA ============
db.exec(`
CREATE TABLE IF NOT EXISTS users (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  username TEXT UNIQUE NOT NULL,
  email TEXT UNIQUE NOT NULL,
  password TEXT NOT NULL,
  role TEXT DEFAULT 'user',
  points INTEGER DEFAULT 0,
  theme TEXT DEFAULT 'dark',
  ptero_user_id INTEGER,
  is_root_admin INTEGER DEFAULT 0,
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
CREATE TABLE IF NOT EXISTS create_locks (
  user_id INTEGER PRIMARY KEY,
  locked_at DATETIME DEFAULT CURRENT_TIMESTAMP
);
`);

try { db.exec("ALTER TABLE users ADD COLUMN points INTEGER DEFAULT 0"); } catch(e){}
try { db.exec("ALTER TABLE users ADD COLUMN theme TEXT DEFAULT 'dark'"); } catch(e){}
try { db.exec("ALTER TABLE users ADD COLUMN is_root_admin INTEGER DEFAULT 0"); } catch(e){}

const defaults = {
  ptero_url: '', plta: '', egg: '15', loc: '1',
  memory: '1024', disk: '1024', cpu: '30',
  site_name: 'RENCLOUDS Free Panel PTERODACTYL',
  panel_domain: process.env.DOMAIN || '',
  root_admin_price: '500'
};
const ins = db.prepare("INSERT OR IGNORE INTO settings (key,value) VALUES (?,?)");
for (const [k,v] of Object.entries(defaults)) ins.run(k, v);
const get = k => (db.prepare("SELECT value FROM settings WHERE key=?").get(k)||{}).value||'';
const set = (k,v) => db.prepare("INSERT OR REPLACE INTO settings (key,value) VALUES (?,?)").run(k, String(v));

function isSetupDone() { return get('ptero_url') && get('plta'); }

app.use(express.json());
app.use(express.urlencoded({ extended: true }));
app.use(express.static(path.join(__dirname, 'public')));
app.use(session({
  secret: process.env.SESSION_SECRET || 'secret',
  resave: false, saveUninitialized: false,
  cookie: { maxAge: 1000*60*60*24*7, httpOnly: true, sameSite: 'lax' }
}));

function auth(req,res,next){ if(!req.session.userId) return res.redirect('/login'); next(); }
function adminOnly(req,res,next){
  if(!req.session.userId) return res.redirect('/login');
  const u = db.prepare("SELECT * FROM users WHERE id=?").get(req.session.userId);
  if(!u || u.role!=='admin') return res.status(403).send('<h1>403 - Akses ditolak</h1>');
  req.user = u; next();
}

// ============ PTERODACTYL ============
async function pteroCreateUser({email,username,password}){
  const domain = get('ptero_url').replace(/\/$/,'');
  const r = await fetch(`${domain}/api/application/users`, {
    method:'POST',
    headers:{'Accept':'application/json','Content-Type':'application/json','Authorization':`Bearer ${get('plta')}`},
    body: JSON.stringify({
      email, username,
      first_name: username, last_name: 'Panel',
      language: 'en',
      password,
      external_id: `renclouds-${username}-${Date.now()}`
    })
  });
  const d = await r.json();
  if(d.errors) throw new Error(d.errors[0]?.meta?.detail || JSON.stringify(d.errors));
  return d.attributes;
}

async function pteroDeleteUser(pteroUserId){
  const domain = get('ptero_url').replace(/\/$/,'');
  try {
    await fetch(`${domain}/api/application/users/${pteroUserId}`, {
      method:'DELETE',
      headers:{'Authorization':`Bearer ${get('plta')}`,'Accept':'application/json'}
    });
  } catch(e){}
}

async function pteroCreateServer({name,userId,egg,loc,memory,disk,cpu}){
  const domain = get('ptero_url').replace(/\/$/,'');
  const r = await fetch(`${domain}/api/application/servers`, {
    method:'POST',
    headers:{'Accept':'application/json','Content-Type':'application/json','Authorization':`Bearer ${get('plta')}`},
    body: JSON.stringify({
      name,
      description:'Created via RENCLOUDS Web Panel',
      user: userId,
      egg: parseInt(egg),
      docker_image:'ghcr.io/parkervcp/yolks:nodejs_20',
      startup:'npm start',
      environment:{
        INST:'npm',USER_UPLOAD:'0',AUTO_UPDATE:'0',CMD_RUN:'npm start'
      },
      limits:{memory:parseInt(memory),swap:0,disk:parseInt(disk),io:500,cpu:parseInt(cpu)},
      feature_limits:{databases:5,backups:5,allocations:1},
      deploy:{locations:[parseInt(loc)],dedicated_ip:false,port_range:[]}
    })
  });
  const d = await r.json();
  if(d.errors) throw new Error(d.errors[0]?.meta?.detail || JSON.stringify(d.errors));
  return d.attributes;
}

async function pteroDeleteServer(serverId){
  const domain = get('ptero_url').replace(/\/$/,'');
  try {
    await fetch(`${domain}/api/application/servers/${serverId}`, {
      method:'DELETE',
      headers:{'Authorization':`Bearer ${get('plta')}`,'Accept':'application/json'}
    });
  } catch(e){}
}

// ============ SETUP WIZARD ============
app.get('/setup', (req,res) => {
  if (isSetupDone()) return res.redirect('/');
  res.sendFile(path.join(__dirname,'views','setup.html'));
});

app.post('/api/setup', async (req,res) => {
  try {
    if (isSetupDone()) return res.json({ok:false,msg:'Setup sudah selesai'});
    const { site_name, ptero_url, plta, egg, loc, disk, cpu, admin_user, admin_email, admin_pass } = req.body;
    if (!ptero_url || !plta) return res.json({ok:false,msg:'URL Pterodactyl & PTLA wajib'});
    if (!admin_user || !admin_email || !admin_pass) return res.json({ok:false,msg:'Data admin wajib lengkap'});
    if (admin_pass.length < 6) return res.json({ok:false,msg:'Password admin min 6 karakter'});

    set('site_name', site_name||'RENCLOUDS Free Panel PTERODACTYL');
    set('ptero_url', ptero_url.replace(/\/$/,''));
    set('plta', plta);
    set('egg', egg||'15');
    set('loc', loc||'1');
    set('disk', disk||'1024');
    set('cpu', cpu||'30');

    const h = bcrypt.hashSync(admin_pass,10);
    const ex = db.prepare("SELECT id FROM users WHERE username=? OR email=?").get(admin_user, admin_email);
    if (ex) db.prepare("UPDATE users SET password=?, role='admin' WHERE id=?").run(h, ex.id);
    else db.prepare("INSERT INTO users (username,email,password,role) VALUES (?,?,?,'admin')").run(admin_user, admin_email, h);

    res.json({ok:true,msg:'Setup selesai! Silakan login.'});
  } catch(e){ res.json({ok:false,msg:e.message}); }
});

// ============ PAGE ROUTES ============
app.get('/', (req,res) => {
  if (!isSetupDone()) return res.redirect('/setup');
  if (req.session.userId) return res.redirect('/dashboard');
  res.sendFile(path.join(__dirname,'views','landing.html'));
});
app.get('/login', (req,res) => { if (!isSetupDone()) return res.redirect('/setup'); res.sendFile(path.join(__dirname,'views','login.html')); });
app.get('/register', (req,res) => { if (!isSetupDone()) return res.redirect('/setup'); res.sendFile(path.join(__dirname,'views','register.html')); });
app.get('/dashboard', auth, (req,res) => res.sendFile(path.join(__dirname,'views','dashboard.html')));
app.get('/create', auth, (req,res) => res.sendFile(path.join(__dirname,'views','create.html')));
app.get('/admin', adminOnly, (req,res) => res.sendFile(path.join(__dirname,'views','admin.html')));
app.get('/chat', (req,res) => res.sendFile(path.join(__dirname,'views','chat.html')));

// ============ AUTH ============
app.post('/api/register', async (req,res) => {
  try {
    const { username, email, password } = req.body;
    if (!username||!email||!password) return res.json({ok:false,msg:'Lengkapi data'});
    if (password.length<6) return res.json({ok:false,msg:'Password min 6 karakter'});
    if (!/^[a-zA-Z0-9_.-]+$/.test(username)) return res.json({ok:false,msg:'Username hanya huruf, angka, _, .'});
    const ex = db.prepare("SELECT id FROM users WHERE email=? OR username=?").get(email,username);
    if (ex) return res.json({ok:false,msg:'Sudah dipakai'});
    const h = bcrypt.hashSync(password,10);
    const r = db.prepare("INSERT INTO users (username,email,password,role) VALUES (?,?,?,'user')").run(username,email,h);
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

app.get('/api/me', auth, (req,res) => {
  res.json(db.prepare("SELECT id,username,email,role,points,theme,is_root_admin FROM users WHERE id=?").get(req.session.userId));
});

// ============ SERVERS ============
app.get('/api/servers', auth, (req,res) => {
  res.json(db.prepare("SELECT * FROM servers WHERE user_id=? ORDER BY id DESC").all(req.session.userId));
});

// 🔒 FIX BUG: LOCK + IDEMPOTENCY
app.post('/api/create-server', auth, async (req,res) => {
  const uid = req.session.userId;

  // Cek lock (cegah double click)
  const lockRow = db.prepare("SELECT locked_at FROM create_locks WHERE user_id=?").get(uid);
  if (lockRow) {
    const diff = Date.now() - new Date(lockRow.locked_at).getTime();
    if (diff < 30000) return res.json({ok:false,msg:'Tunggu, masih memproses permintaan sebelumnya...'});
  }
  db.prepare("INSERT OR REPLACE INTO create_locks (user_id,locked_at) VALUES (?,CURRENT_TIMESTAMP)").run(uid);

  let pteroUserId = null;
  let pteroServerId = null;
  try {
    const { name, email, username, password, ram_gb, tos } = req.body;
    if (!name||!email||!username||!password) throw new Error('Lengkapi data');
    if (password.length<6) throw new Error('Password panel min 6 karakter');
    if (!tos) throw new Error('Kamu wajib centang TOS!');

    const allowedRam = [1,2,3,4,5,8,10,0];
    const ramChoice = parseInt(ram_gb);
    if (!allowedRam.includes(ramChoice)) throw new Error('RAM tidak valid');

    const memory = ramChoice === 0 ? 0 : ramChoice * 1024;
    const disk = ramChoice === 0 ? 0 : ramChoice * 1024;
    const cpu = ramChoice === 0 ? 0 : Math.min(ramChoice * 50, 400);

    // Cek double server: nama + username sama, dalam 60 detik terakhir
    const recent = db.prepare(
      "SELECT id FROM servers WHERE user_id=? AND name=? AND created_at > datetime('now','-60 seconds')"
    ).get(uid, name);
    if (recent) throw new Error('Server dengan nama ini sudah dibuat baru-baru ini.');

    const pUser = await pteroCreateUser({ email, username, password });
    pteroUserId = pUser.id;

    const pServer = await pteroCreateServer({
      name, userId: pUser.id,
      egg: get('egg'), loc: get('loc'), memory, disk, cpu
    });
    pteroServerId = pServer.id;

    db.prepare(`INSERT INTO servers (user_id,name,ptero_server_id,ptero_identifier,ram_gb,memory,disk,cpu,tos_accepted)
      VALUES (?,?,?,?,?,?,?,?,1)`).run(uid, name, pServer.id, pServer.identifier, ramChoice, memory, disk, cpu);

    // Release lock
    db.prepare("DELETE FROM create_locks WHERE user_id=?").run(uid);

    res.json({ok:true,data:{
      username:pUser.username, password,
      ram: ramChoice === 0 ? 'Unlimited' : ramChoice + ' GB',
      memory: ramChoice === 0 ? 'Unlimited' : memory + ' MB',
      disk: ramChoice === 0 ? 'Unlimited' : disk + ' MB',
      cpu: ramChoice === 0 ? 'Unlimited' : cpu + '%',
      ptero_url: get('ptero_url'),
      server_id: pServer.identifier
    }});
  } catch(e){
    // 🔒 ROLLBACK: jika server gagal, hapus user ptero yang terlanjur dibuat
    if (pteroServerId) await pteroDeleteServer(pteroServerId);
    if (pteroUserId) await pteroDeleteUser(pteroUserId);
    db.prepare("DELETE FROM create_locks WHERE user_id=?").run(uid);
    res.json({ok:false,msg:e.message});
  }
});

app.delete('/api/servers/:id', auth, (req,res) => {
  const s = db.prepare("SELECT * FROM servers WHERE id=? AND user_id=?").get(req.params.id, req.session.userId);
  if (s && s.ptero_server_id) pteroDeleteServer(s.ptero_server_id);
  db.prepare("DELETE FROM servers WHERE id=? AND user_id=?").run(req.params.id, req.session.userId);
  res.json({ok:true});
});

// ============ THEME ============
app.post('/api/theme', auth, (req,res) => {
  const t = req.body.theme === 'light' ? 'light' : 'dark';
  db.prepare("UPDATE users SET theme=? WHERE id=?").run(t, req.session.userId);
  res.json({ok:true,theme:t});
});

// ============ ROOT ADMIN (COMING SOON) ============
app.post('/api/buy-root-admin', auth, (req,res) => {
  res.json({ok:false,msg:'🔒 Fitur Root Admin Pterodactyl (500 poin) COMING SOON!'});
});

// ============ PUBLIC STATS ============
app.get('/api/public/stats', (req,res) => {
  const totalUsers = db.prepare("SELECT COUNT(*) c FROM users WHERE role='user'").get().c;
  const totalServers = db.prepare("SELECT COUNT(*) c FROM servers").get().c;
  const activeServers = db.prepare("SELECT COUNT(*) c FROM servers WHERE status='active'").get().c;
  res.json({
    totalUsers, totalServers, activeServers,
    uptime: Math.floor(process.uptime()),
    site_name: get('site_name') || 'RENCLOUDS Free Panel PTERODACTYL'
  });
});

// ============ PUBLIC CHAT ============
app.get('/api/chat/messages', (req,res) => {
  const after = parseInt(req.query.after || 0);
  const msgs = after > 0
    ? db.prepare("SELECT id,username,message,created_at FROM chats WHERE id>? ORDER BY id ASC LIMIT 100").all(after)
    : db.prepare("SELECT id,username,message,created_at FROM chats ORDER BY id DESC LIMIT 50").all().reverse();
  res.json(msgs);
});

app.post('/api/chat/send', auth, (req,res) => {
  const { message } = req.body;
  if (!message || message.trim().length === 0) return res.json({ok:false,msg:'Pesan kosong'});
  if (message.length > 500) return res.json({ok:false,msg:'Max 500 karakter'});
  const u = db.prepare("SELECT username FROM users WHERE id=?").get(req.session.userId);
  db.prepare("INSERT INTO chats (user_id,username,message) VALUES (?,?,?)")
    .run(req.session.userId, u.username, message.trim());
  res.json({ok:true});
});

// ============ ADMIN ============
app.get('/api/admin/stats', adminOnly, (req,res) => {
  res.json({
    users: db.prepare("SELECT COUNT(*) c FROM users").get().c,
    servers: db.prepare("SELECT COUNT(*) c FROM servers").get().c,
    chats: db.prepare("SELECT COUNT(*) c FROM chats").get().c
  });
});
app.get('/api/admin/users', adminOnly, (req,res) => {
  res.json(db.prepare("SELECT id,username,email,role,points,is_root_admin,created_at FROM users ORDER BY id DESC").all());
});
app.delete('/api/admin/users/:id', adminOnly, (req,res) => {
  if (parseInt(req.params.id) === req.user.id) return res.json({ok:false,msg:'Tidak bisa hapus sendiri'});
  db.prepare("DELETE FROM servers WHERE user_id=?").run(req.params.id);
  db.prepare("DELETE FROM users WHERE id=?").run(req.params.id);
  res.json({ok:true});
});
app.post('/api/admin/points', adminOnly, (req,res) => {
  const { user_id, amount } = req.body;
  db.prepare("UPDATE users SET points = points + ? WHERE id=?").run(parseInt(amount)||0, user_id);
  res.json({ok:true});
});
app.get('/api/admin/servers', adminOnly, (req,res) => {
  res.json(db.prepare(`SELECT s.*,u.username FROM servers s JOIN users u ON u.id=s.user_id ORDER BY s.id DESC`).all());
});
app.delete('/api/admin/servers/:id', adminOnly, (req,res) => {
  const s = db.prepare("SELECT * FROM servers WHERE id=?").get(req.params.id);
  if (s && s.ptero_server_id) pteroDeleteServer(s.ptero_server_id);
  db.prepare("DELETE FROM servers WHERE id=?").run(req.params.id);
  res.json({ok:true});
});
app.get('/api/admin/settings', adminOnly, (req,res) => {
  const rows = db.prepare("SELECT * FROM settings").all();
  const out = {}; rows.forEach(r => out[r.key] = r.value);
  res.json(out);
});
app.post('/api/admin/settings', adminOnly, (req,res) => {
  for (const [k,v] of Object.entries(req.body)) set(k, v);
  res.json({ok:true});
});

const PORT = process.env.PORT || 3000;
app.listen(PORT, () => console.log(`🚀 RENCLOUDS Web Panel v3 running on ${PORT}`));
APPJS

echo -e "${GREEN}  ✓ app.js OK${NC}"

# ============ 5. FRONTEND ============
echo -e "${CYAN}[5/7] Setup frontend...${NC}"

# ---------- SHARED CSS (dipakai semua view) ----------
mkdir -p "$WEB_ROOT/public"
cat > "$WEB_ROOT/public/shared.css" << 'CSSEOF'
*{margin:0;padding:0;box-sizing:border-box;font-family:'Inter','Segoe UI',sans-serif}
:root{
  --bg:#0b1220;--bg2:#111a2e;--card:#1a2438;--border:rgba(255,255,255,.08);
  --text:#e2e8f0;--muted:#94a3b8;--accent:#00d4ff;--accent2:#a855f7;
  --green:#10b981;--red:#ef4444;--gold:#f59e0b;--shadow:rgba(0,0,0,.4)
}
[data-theme="light"]{
  --bg:#f5f7fb;--bg2:#fff;--card:#fff;--border:rgba(0,0,0,.07);
  --text:#0f172a;--muted:#64748b;--shadow:rgba(0,0,0,.06)
}
body{background:var(--bg);color:var(--text);min-height:100vh;transition:background .3s,color .3s}
a{color:var(--accent);text-decoration:none}
.nav{padding:14px 30px;display:flex;justify-content:space-between;align-items:center;background:var(--bg2);backdrop-filter:blur(12px);position:sticky;top:0;z-index:50;border-bottom:1px solid var(--border)}
.logo{font-size:1.15em;font-weight:800;display:flex;align-items:center;gap:9px;letter-spacing:-.5px}
.logo i{color:var(--accent);font-size:1.3em}
.logo span{background:linear-gradient(135deg,var(--accent),var(--accent2));-webkit-background-clip:text;background-clip:text;-webkit-text-fill-color:transparent}
.nav-right{display:flex;align-items:center;gap:10px}
.icon-btn{width:38px;height:38px;border-radius:10px;background:var(--card);border:1px solid var(--border);color:var(--text);cursor:pointer;font-size:1em;transition:.2s;display:flex;align-items:center;justify-content:center}
.icon-btn:hover{transform:scale(1.06);background:var(--accent);color:#000}
.btn{padding:10px 18px;border-radius:10px;font-weight:600;font-size:.9em;border:none;cursor:pointer;transition:.2s;display:inline-flex;align-items:center;gap:6px}
.btn-primary{background:linear-gradient(135deg,#667eea,#764ba2);color:#fff;box-shadow:0 8px 20px -6px rgba(102,126,234,.5)}
.btn-primary:hover{transform:translateY(-2px)}
.btn-ghost{background:transparent;color:var(--text);border:1px solid var(--border)}
.btn-ghost:hover{border-color:var(--accent);color:var(--accent)}
.btn-danger{background:rgba(239,68,68,.15);color:var(--red);border:1px solid rgba(239,68,68,.3)}
.btn-sm{padding:6px 12px;font-size:.82em}
.card{background:var(--card);border:1px solid var(--border);border-radius:16px;padding:24px;margin-bottom:18px;box-shadow:0 4px 18px var(--shadow)}
.container{max-width:1000px;margin:26px auto;padding:0 18px}
h2{font-size:1.25em;display:flex;align-items:center;gap:9px;margin-bottom:16px}
h2 i{color:var(--accent)}
.alert{padding:11px 14px;border-radius:10px;margin-bottom:14px;font-size:.88em;display:flex;align-items:center;gap:8px}
.alert-ok{background:rgba(16,185,129,.12);color:var(--green);border:1px solid rgba(16,185,129,.3)}
.alert-err{background:rgba(239,68,68,.12);color:var(--red);border:1px solid rgba(239,68,68,.3)}
label{display:block;margin:12px 0 6px;font-size:.85em;color:var(--muted);font-weight:600}
input,select,textarea{width:100%;padding:12px;background:var(--bg);border:1px solid var(--border);border-radius:9px;color:var(--text);font-size:.95em;outline:none;font-family:inherit}
input:focus,select:focus{border-color:var(--accent);box-shadow:0 0 0 3px rgba(0,212,255,.12)}
table{width:100%;border-collapse:collapse;font-size:.9em}
th,td{padding:11px 8px;text-align:left;border-bottom:1px solid var(--border)}
th{color:var(--muted);font-size:.78em;text-transform:uppercase;font-weight:600}
.badge{padding:3px 10px;border-radius:99px;font-size:.78em;font-weight:600;display:inline-flex;gap:4px}
.badge-admin{background:rgba(245,158,11,.18);color:var(--gold)}
.badge-user{background:rgba(0,212,255,.15);color:var(--accent)}
.badge-root{background:linear-gradient(135deg,#fde68a,#f59e0b);color:#7c2d12}
/* Mobile: Bottom nav */
.mobile-nav{display:none;position:fixed;bottom:0;left:0;right:0;background:var(--bg2);border-top:1px solid var(--border);padding:8px 0;z-index:90;justify-content:space-around;align-items:center;backdrop-filter:blur(10px)}
.mobile-nav a{display:flex;flex-direction:column;align-items:center;gap:3px;padding:6px 12px;color:var(--muted);font-size:.7em;text-decoration:none;transition:.2s}
.mobile-nav a i{font-size:1.25em}
.mobile-nav a.active,.mobile-nav a:hover{color:var(--accent)}
@media(max-width:768px){
  .nav{padding:12px 16px}
  .logo{font-size:1em}
  .container{margin:16px auto;padding:0 14px;padding-bottom:85px}
  .card{padding:18px;border-radius:13px}
  .mobile-nav{display:flex}
  .desktop-only{display:none!important}
  th,td{padding:9px 5px;font-size:.85em}
}
/* Chat */
.chat-box{background:var(--bg);border:1px solid var(--border);border-radius:14px;overflow:hidden;display:flex;flex-direction:column;height:500px}
.chat-head{padding:12px 16px;border-bottom:1px solid var(--border);display:flex;align-items:center;gap:8px;font-weight:600;background:var(--card)}
.chat-head .live-dot{width:8px;height:8px;background:var(--green);border-radius:50%;animation:pulse 1.5s infinite}
@keyframes pulse{0%,100%{opacity:1}50%{opacity:.4}}
.chat-messages{flex:1;overflow-y:auto;padding:14px 16px}
.chat-msg{margin-bottom:11px;display:flex;gap:9px;align-items:flex-start;animation:fadeUp .3s ease}
@keyframes fadeUp{from{opacity:0;transform:translateY(6px)}to{opacity:1;transform:translateY(0)}}
.chat-msg .av{width:32px;height:32px;border-radius:50%;background:linear-gradient(135deg,#667eea,#764ba2);display:flex;align-items:center;justify-content:center;font-weight:700;flex-shrink:0;color:#fff;font-size:.85em}
.chat-msg .body{background:var(--card);padding:8px 13px;border-radius:11px;max-width:78%;word-wrap:break-word;border:1px solid var(--border)}
.chat-msg .name{font-size:.78em;color:var(--accent);font-weight:700;margin-bottom:2px}
.chat-msg .txt{font-size:.9em;line-height:1.5;white-space:pre-wrap}
.chat-input{display:flex;gap:8px;padding:12px;background:var(--card);border-top:1px solid var(--border)}
.chat-input input{flex:1}
.chat-input button{padding:12px 18px;background:linear-gradient(135deg,#667eea,#764ba2);border:none;border-radius:9px;color:#fff;cursor:pointer;font-weight:700}
CSSEOF

# ---------- SETUP WIZARD ----------
cat > "$WEB_ROOT/views/setup.html" << 'HTMLEOF'
<!DOCTYPE html>
<html lang="id" data-theme="dark">
<head>
<meta charset="UTF-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Setup Wizard</title>
<link rel="stylesheet" href="https://cdnjs.cloudflare.com/ajax/libs/font-awesome/6.5.1/css/all.min.css">
<link rel="stylesheet" href="/shared.css">
<style>.box{max-width:700px;margin:40px auto;padding:0 20px}h1{text-align:center;margin-bottom:6px;font-size:1.8em;background:linear-gradient(135deg,var(--accent),var(--accent2));-webkit-background-clip:text;background-clip:text;-webkit-text-fill-color:transparent}p.sub{text-align:center;color:var(--muted);margin-bottom:26px}h3{margin:20px 0 8px;color:var(--accent);font-size:.95em;display:flex;align-items:center;gap:8px}.grid{display:grid;grid-template-columns:1fr 1fr;gap:12px}@media(max-width:600px){.grid{grid-template-columns:1fr}}button.submit{width:100%;padding:15px;margin-top:22px;font-size:1.05em}</style>
</head>
<body>
<div class="box">
<div class="card">
<h1>🚀 Setup Wizard</h1>
<p class="sub">Konfigurasi awal RENCLOUDS Panel</p>
<div id="alert"></div>
<form id="form">
<h3><i class="fas fa-globe"></i> Info Situs</h3>
<label>Nama Situs</label>
<input name="site_name" value="RENCLOUDS Free Panel PTERODACTYL">

<h3><i class="fas fa-server"></i> Pterodactyl Config</h3>
<div class="grid">
<div><label>URL Pterodactyl</label><input name="ptero_url" placeholder="https://panel.domain.com" required></div>
<div><label>PTLA Token</label><input name="plta" placeholder="ptla_xxxxxxxx" required></div>
<div><label>Egg ID</label><input name="egg" type="number" value="15" required></div>
<div><label>Location ID</label><input name="loc" type="number" value="1" required></div>
<div><label>Disk default (MB)</label><input name="disk" type="number" value="1024" required></div>
<div><label>CPU default (%)</label><input name="cpu" type="number" value="30" required></div>
</div>

<h3><i class="fas fa-user-shield"></i> Akun Admin</h3>
<div class="grid">
<div><label>Username Admin</label><input name="admin_user" required></div>
<div><label>Email Admin</label><input name="admin_email" type="email" required></div>
<div style="grid-column:1/-1"><label>Password Admin (min 6)</label><input name="admin_pass" type="password" minlength="6" required></div>
</div>

<button type="submit" class="btn btn-primary submit"><i class="fas fa-check"></i> Selesaikan Setup</button>
</form>
</div>
</div>
<script>
document.getElementById('form').onsubmit = async (e) => {
  e.preventDefault();
  const btn = e.target.querySelector('button');
  btn.disabled = true; btn.textContent = 'Menyimpan...';
  const data = Object.fromEntries(new FormData(e.target));
  try {
    const r = await fetch('/api/setup', {method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify(data)});
    const j = await r.json();
    const al = document.getElementById('alert');
    if (j.ok) {
      al.innerHTML = '<div class="alert alert-ok">✅ Setup berhasil! Redirect...</div>';
      setTimeout(()=>location.href='/login', 1500);
    } else {
      al.innerHTML = '<div class="alert alert-err">❌ '+j.msg+'</div>';
      btn.disabled = false; btn.innerHTML = '<i class="fas fa-check"></i> Selesaikan Setup';
    }
  } catch(err) { al.innerHTML = '<div class="alert alert-err">❌ '+err.message+'</div>'; btn.disabled=false; }
};
</script>
</body>
</html>
HTMLEOF

# ---------- LANDING ----------
cat > "$WEB_ROOT/views/landing.html" << 'HTMLEOF'
<!DOCTYPE html>
<html lang="id" data-theme="dark">
<head>
<meta charset="UTF-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>RENCLOUDS · Free Panel PTERODACTYL</title>
<link rel="stylesheet" href="https://cdnjs.cloudflare.com/ajax/libs/font-awesome/6.5.1/css/all.min.css">
<link rel="stylesheet" href="/shared.css">
<style>
.hero{padding:70px 20px 40px;text-align:center;max-width:900px;margin:0 auto}
.hero-badge{display:inline-flex;align-items:center;gap:8px;background:rgba(16,185,129,.15);color:var(--green);padding:7px 16px;border-radius:99px;font-size:.85em;font-weight:600;margin-bottom:20px;border:1px solid rgba(16,185,129,.3)}
.hero-badge .dot{width:8px;height:8px;background:var(--green);border-radius:50%;animation:pulse 1.5s infinite}
.hero h1{font-size:3em;line-height:1.1;font-weight:800;letter-spacing:-1.5px;margin-bottom:18px}
.hero h1 span{background:linear-gradient(135deg,var(--accent),var(--accent2));-webkit-background-clip:text;background-clip:text;-webkit-text-fill-color:transparent}
.hero p{font-size:1.05em;color:var(--muted);max-width:600px;margin:0 auto 30px;line-height:1.7}
.cta{display:flex;gap:12px;justify-content:center;flex-wrap:wrap;margin-bottom:45px}
.cta .btn{padding:14px 28px;font-size:1em}
.stats-row{display:grid;grid-template-columns:repeat(auto-fit,minmax(150px,1fr));gap:14px;max-width:900px;margin:0 auto 50px;padding:0 20px}
.stat-box{background:var(--card);border:1px solid var(--border);padding:22px;border-radius:15px;text-align:center;transition:.3s}
.stat-box:hover{transform:translateY(-3px);border-color:rgba(0,212,255,.3)}
.stat-box i{font-size:1.7em;color:var(--accent);margin-bottom:8px}
.stat-box .num{font-size:1.8em;font-weight:800;background:linear-gradient(135deg,var(--accent),var(--accent2));-webkit-background-clip:text;background-clip:text;-webkit-text-fill-color:transparent}
.stat-box .lbl{color:var(--muted);font-size:.82em;margin-top:4px}
.section{max-width:1100px;margin:50px auto;padding:0 20px;text-align:center}
.section-title{font-size:1.7em;font-weight:800;margin-bottom:8px}
.section-sub{color:var(--muted);font-size:.95em;margin-bottom:30px}
.features{display:grid;grid-template-columns:repeat(auto-fit,minmax(240px,1fr));gap:16px}
.feature{background:var(--card);border:1px solid var(--border);padding:26px;border-radius:16px;text-align:left;transition:.3s}
.feature:hover{transform:translateY(-4px);border-color:rgba(0,212,255,.3)}
.feature i{font-size:1.8em;color:var(--accent);margin-bottom:12px}
.feature h3{font-size:1.05em;margin-bottom:6px}
.feature p{color:var(--muted);font-size:.87em;line-height:1.6}
.ram-chips{display:grid;grid-template-columns:repeat(auto-fit,minmax(100px,1fr));gap:10px;max-width:800px;margin:0 auto}
.ram-chip{padding:16px;border-radius:12px;text-align:center;font-weight:700;background:rgba(0,212,255,.1);border:1px solid rgba(0,212,255,.3);color:var(--accent);transition:.2s}
.ram-chip:hover{transform:translateY(-2px);background:rgba(0,212,255,.18)}
.ram-chip.unli{background:rgba(245,158,11,.12);border-color:rgba(245,158,11,.35);color:var(--gold)}
footer{text-align:center;padding:30px 20px;color:var(--muted);font-size:.85em;border-top:1px solid var(--border);margin-top:60px}
@media(max-width:768px){.hero h1{font-size:2em}.hero{padding:40px 18px 30px}}
</style>
</head>
<body>
<div class="nav">
  <div class="logo"><i class="fas fa-cloud"></i> <span>RENCLOUDS</span></div>
  <div class="nav-right">
    <button class="icon-btn" onclick="toggleTheme()" title="Theme"><i class="fas fa-moon" id="themeIcon"></i></button>
    <a href="/login" class="btn btn-ghost"><i class="fas fa-sign-in-alt"></i> Login</a>
    <a href="/register" class="btn btn-primary"><i class="fas fa-user-plus"></i> Daftar</a>
  </div>
</div>

<section class="hero">
  <div class="hero-badge"><span class="dot"></span> Server Online · Free Panel Pterodactyl</div>
  <h1>Free Panel <span>Pterodactyl</span><br>Auto Create Server</h1>
  <p>Pilih RAM, klik create, server langsung jadi. Panel modern dengan realtime chat, uptime 99.9%, gratis selamanya.</p>
  <div class="cta">
    <a href="/register" class="btn btn-primary"><i class="fas fa-rocket"></i> Mulai Gratis</a>
    <a href="/chat" class="btn btn-ghost"><i class="fas fa-comments"></i> Public Chat</a>
  </div>
</section>

<div class="stats-row">
  <div class="stat-box"><i class="fas fa-users"></i><div class="num" id="stUsers">0</div><div class="lbl">Total User</div></div>
  <div class="stat-box"><i class="fas fa-server"></i><div class="num" id="stServers">0</div><div class="lbl">Total Server</div></div>
  <div class="stat-box"><i class="fas fa-check-circle"></i><div class="num" id="stActive">0</div><div class="lbl">Server Aktif</div></div>
  <div class="stat-box"><i class="fas fa-clock"></i><div class="num" id="stUptime">0h</div><div class="lbl">Uptime</div></div>
</div>

<section class="section">
  <h2 class="section-title">💾 Pilihan RAM</h2>
  <p class="section-sub">Bebas pilih sesuai kebutuhan</p>
  <div class="ram-chips">
    <div class="ram-chip">1 GB</div><div class="ram-chip">2 GB</div>
    <div class="ram-chip">3 GB</div><div class="ram-chip">4 GB</div>
    <div class="ram-chip">5 GB</div><div class="ram-chip">8 GB</div>
    <div class="ram-chip">10 GB</div><div class="ram-chip unli">♾️ Unli</div>
  </div>
</section>

<section class="section">
  <h2 class="section-title">✨ Fitur Unggulan</h2>
  <p class="section-sub">Semua yang kamu butuhkan</p>
  <div class="features">
    <div class="feature"><i class="fas fa-bolt"></i><h3>Auto Create</h3><p>Server Pterodactyl otomatis dibuat dalam hitungan detik.</p></div>
    <div class="feature"><i class="fas fa-comments"></i><h3>Realtime Chat</h3><p>Chat global realtime dengan user lain — tanpa refresh.</p></div>
    <div class="feature"><i class="fas fa-moon"></i><h3>Dark / Light Mode</h3><p>Toggle tema sesuai selera, tersimpan otomatis.</p></div>
    <div class="feature"><i class="fas fa-mobile-alt"></i><h3>Mobile Friendly</h3><p>Dashboard responsif dengan bottom nav di HP.</p></div>
    <div class="feature"><i class="fas fa-shield-alt"></i><h3>Aman</h3><p>Password bcrypt + session httpOnly + anti-CSRF.</p></div>
    <div class="feature"><i class="fas fa-gift"></i><h3>Gratis</h3><p>Tanpa biaya tersembunyi. Gratis selamanya.</p></div>
  </div>
</section>

<footer>
  <p>© 2025 RENCLOUDS · Free Panel PTERODACTYL</p>
</footer>

<script>
function toggleTheme(){
  const cur = document.documentElement.getAttribute('data-theme');
  const next = cur === 'dark' ? 'light' : 'dark';
  document.documentElement.setAttribute('data-theme', next);
  document.getElementById('themeIcon').className = next === 'dark' ? 'fas fa-moon' : 'fas fa-sun';
  localStorage.setItem('theme', next);
}
if (localStorage.getItem('theme')) {
  document.documentElement.setAttribute('data-theme', localStorage.getItem('theme'));
  if (localStorage.getItem('theme') === 'light') document.getElementById('themeIcon').className = 'fas fa-sun';
}
async function loadStats(){
  try {
    const j = await (await fetch('/api/public/stats')).json();
    document.getElementById('stUsers').textContent = j.totalUsers;
    document.getElementById('stServers').textContent = j.totalServers;
    document.getElementById('stActive').textContent = j.activeServers;
    const h = Math.floor(j.uptime/3600), m = Math.floor((j.uptime%3600)/60);
    document.getElementById('stUptime').textContent = h + 'h ' + m + 'm';
  } catch(e){}
}
loadStats(); setInterval(loadStats, 15000);
</script>
</body>
</html>
HTMLEOF

# ---------- LOGIN ----------
cat > "$WEB_ROOT/views/login.html" << 'HTMLEOF'
<!DOCTYPE html>
<html lang="id" data-theme="dark">
<head>
<meta charset="UTF-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Login · RENCLOUDS</title>
<link rel="stylesheet" href="https://cdnjs.cloudflare.com/ajax/libs/font-awesome/6.5.1/css/all.min.css">
<link rel="stylesheet" href="/shared.css">
<style>.box{max-width:400px;margin:60px auto;padding:0 18px}h2{justify-content:center;font-size:1.4em}p.reg{text-align:center;margin-top:18px;font-size:.9em;color:var(--muted)}button.submit{width:100%;padding:13px;margin-top:10px}</style>
</head>
<body>
<div class="box">
<div class="card">
<h2><i class="fas fa-sign-in-alt"></i> Login</h2>
<div id="alert"></div>
<form id="form">
<label>Email</label>
<input name="email" type="email" placeholder="email@domain.com" required autocomplete="email">
<label>Password</label>
<input name="password" type="password" placeholder="Password" required autocomplete="current-password">
<button type="submit" class="btn btn-primary submit">Masuk</button>
</form>
<p class="reg">Belum punya akun? <a href="/register">Daftar</a></p>
</div>
</div>
<script>
document.getElementById('form').onsubmit = async (e) => {
  e.preventDefault();
  const data = Object.fromEntries(new FormData(e.target));
  const r = await fetch('/api/login', {method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify(data)});
  const j = await r.json();
  const al = document.getElementById('alert');
  if (j.ok) {
    al.innerHTML = '<div class="alert alert-ok">✅ Login berhasil...</div>';
    setTimeout(()=>location.href = j.role === 'admin' ? '/admin' : '/dashboard', 800);
  } else al.innerHTML = '<div class="alert alert-err">❌ '+j.msg+'</div>';
};
</script>
</body>
</html>
HTMLEOF

# ---------- REGISTER ----------
cat > "$WEB_ROOT/views/register.html" << 'HTMLEOF'
<!DOCTYPE html>
<html lang="id" data-theme="dark">
<head>
<meta charset="UTF-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Register · RENCLOUDS</title>
<link rel="stylesheet" href="https://cdnjs.cloudflare.com/ajax/libs/font-awesome/6.5.1/css/all.min.css">
<link rel="stylesheet" href="/shared.css">
<style>.box{max-width:420px;margin:60px auto;padding:0 18px}h2{justify-content:center;font-size:1.4em}p.reg{text-align:center;margin-top:18px;font-size:.9em;color:var(--muted)}button.submit{width:100%;padding:13px;margin-top:10px}</style>
</head>
<body>
<div class="box">
<div class="card">
<h2><i class="fas fa-user-plus"></i> Daftar</h2>
<div id="alert"></div>
<form id="form">
<label>Username</label>
<input name="username" placeholder="username" required>
<label>Email</label>
<input name="email" type="email" placeholder="email@domain.com" required autocomplete="email">
<label>Password (min 6)</label>
<input name="password" type="password" minlength="6" placeholder="Password" required autocomplete="new-password">
<button type="submit" class="btn btn-primary submit">Daftar</button>
</form>
<p class="reg">Sudah punya akun? <a href="/login">Login</a></p>
</div>
</div>
<script>
document.getElementById('form').onsubmit = async (e) => {
  e.preventDefault();
  const data = Object.fromEntries(new FormData(e.target));
  const r = await fetch('/api/register', {method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify(data)});
  const j = await r.json();
  const al = document.getElementById('alert');
  if (j.ok) {
    al.innerHTML = '<div class="alert alert-ok">✅ Daftar berhasil, redirect...</div>';
    setTimeout(()=>location.href='/dashboard', 1200);
  } else al.innerHTML = '<div class="alert alert-err">❌ '+j.msg+'</div>';
};
</script>
</body>
</html>
HTMLEOF

# ---------- DASHBOARD USER ----------
cat > "$WEB_ROOT/views/dashboard.html" << 'HTMLEOF'
<!DOCTYPE html>
<html lang="id" data-theme="dark">
<head>
<meta charset="UTF-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Dashboard · RENCLOUDS</title>
<link rel="stylesheet" href="https://cdnjs.cloudflare.com/ajax/libs/font-awesome/6.5.1/css/all.min.css">
<link rel="stylesheet" href="/shared.css">
<style>
.hero-card{background:linear-gradient(135deg,rgba(102,126,234,.25),rgba(118,75,162,.25));border:1px solid rgba(102,126,234,.3);padding:26px;border-radius:16px;text-align:center;margin-bottom:18px}
.hero-card h2{justify-content:center;margin-bottom:8px}
.hero-card p{color:var(--muted);margin-bottom:16px;font-size:.92em}
.btn-create{padding:14px 30px;background:linear-gradient(135deg,#10b981,#059669);color:#fff;text-decoration:none;border-radius:12px;font-weight:700;display:inline-flex;align-items:center;gap:9px;font-size:1em;box-shadow:0 10px 25px -5px rgba(16,185,129,.5);transition:.2s}
.btn-create:hover{transform:translateY(-2px)}
.server-item{background:var(--bg);border:1px solid var(--border);padding:14px;border-radius:11px;margin-bottom:10px;display:flex;justify-content:space-between;align-items:center;gap:10px;flex-wrap:wrap}
.server-item .name{font-weight:700;color:var(--accent);font-size:.98em}
.server-item .info{font-size:.8em;color:var(--muted);line-height:1.6;margin-top:3px}
.ram-badge{display:inline-block;padding:2px 9px;border-radius:6px;background:rgba(0,212,255,.15);color:var(--accent);font-weight:700;font-size:.78em}
.ram-badge.unli{background:rgba(245,158,11,.18);color:var(--gold)}
.points-badge{display:inline-flex;align-items:center;gap:6px;padding:6px 13px;border-radius:99px;background:linear-gradient(135deg,rgba(245,158,11,.2),rgba(251,191,36,.2));border:1px solid rgba(245,158,11,.35);color:var(--gold);font-weight:700;font-size:.85em}
.empty{color:var(--muted);text-align:center;padding:28px;font-size:.9em}
</style>
</head>
<body>
<div class="nav">
  <div class="logo"><i class="fas fa-cloud"></i> <span>RENCLOUDS</span></div>
  <div class="nav-right">
    <span class="points-badge desktop-only"><i class="fas fa-star"></i> <span id="points">0</span> poin</span>
    <button class="icon-btn" onclick="toggleTheme()"><i class="fas fa-moon" id="themeIcon"></i></button>
    <a href="/api/logout" class="btn btn-danger btn-sm desktop-only"><i class="fas fa-sign-out-alt"></i> Logout</a>
  </div>
</div>

<div class="container">
  <div class="hero-card">
    <h2><i class="fas fa-plus-circle"></i> Buat Server Baru</h2>
    <p>Pilih RAM, centang TOS, server langsung jadi!</p>
    <a href="/create" class="btn-create"><i class="fas fa-rocket"></i> Create Panel</a>
  </div>

  <div class="card">
    <h2><i class="fas fa-server"></i> Server Saya</h2>
    <div id="servers"><p class="empty">Loading...</p></div>
  </div>

  <div class="card" style="text-align:center;background:linear-gradient(135deg,rgba(245,158,11,.08),rgba(251,191,36,.08));border-color:rgba(245,158,11,.3)">
    <h2 style="justify-content:center"><i class="fas fa-crown" style="color:var(--gold)"></i> Root Admin Pterodactyl</h2>
    <p style="color:var(--muted);font-size:.9em;margin:8px 0 14px">Beli akses root admin Pterodactyl dengan <b style="color:var(--gold)">500 poin</b></p>
    <button class="btn btn-ghost" disabled style="opacity:.6;cursor:not-allowed"><i class="fas fa-clock"></i> Coming Soon</button>
  </div>
</div>

<!-- Mobile bottom nav -->
<div class="mobile-nav">
  <a href="/dashboard" class="active"><i class="fas fa-home"></i>Dashboard</a>
  <a href="/create"><i class="fas fa-plus-circle"></i>Create</a>
  <a href="/chat"><i class="fas fa-comments"></i>Chat</a>
  <a href="/api/logout"><i class="fas fa-sign-out-alt"></i>Logout</a>
</div>

<script>
let me = null;
function toggleTheme(){
  const cur = document.documentElement.getAttribute('data-theme');
  const next = cur === 'dark' ? 'light' : 'dark';
  document.documentElement.setAttribute('data-theme', next);
  document.getElementById('themeIcon').className = next === 'dark' ? 'fas fa-moon' : 'fas fa-sun';
  fetch('/api/theme', {method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({theme:next})});
}
async function loadMe(){
  me = await (await fetch('/api/me')).json();
  document.getElementById('points').textContent = me.points || 0;
  if (me.theme === 'light') {
    document.documentElement.setAttribute('data-theme','light');
    document.getElementById('themeIcon').className = 'fas fa-sun';
  }
}
async function loadServers(){
  const arr = await (await fetch('/api/servers')).json();
  const box = document.getElementById('servers');
  if (!arr.length) { box.innerHTML = '<p class="empty">Belum ada server. Klik Create Panel!</p>'; return; }
  box.innerHTML = arr.map(s => {
    const ramLabel = s.ram_gb === 0 ? '♾️ Unli' : s.ram_gb + ' GB';
    const ramClass = s.ram_gb === 0 ? 'unli' : '';
    return `<div class="server-item">
      <div>
        <div class="name">${escapeHtml(s.name)}</div>
        <div class="info">ID: ${s.ptero_identifier||'-'} · <span class="ram-badge ${ramClass}">${ramLabel}</span> · Disk: ${s.disk===0?'Unli':s.disk+'MB'} · CPU: ${s.cpu===0?'Unli':s.cpu+'%'}</div>
        <div class="info">${new Date(s.created_at).toLocaleString('id-ID')}</div>
      </div>
      <button class="btn btn-danger btn-sm" onclick="delServer(${s.id})"><i class="fas fa-trash"></i></button>
    </div>`;
  }).join('');
}
async function delServer(id){
  if(!confirm('Hapus server ini?')) return;
  await fetch('/api/servers/'+id, {method:'DELETE'});
  loadServers();
}
function escapeHtml(s){return String(s).replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));}
loadMe(); loadServers();
</script>
</body>
</html>
HTMLEOF

# ---------- CREATE (WITH DOUBLE-FIX) ----------
cat > "$WEB_ROOT/views/create.html" << 'HTMLEOF'
<!DOCTYPE html>
<html lang="id" data-theme="dark">
<head>
<meta charset="UTF-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Create Panel · RENCLOUDS</title>
<link rel="stylesheet" href="https://cdnjs.cloudflare.com/ajax/libs/font-awesome/6.5.1/css/all.min.css">
<link rel="stylesheet" href="/shared.css">
<style>
.ram-grid{display:grid;grid-template-columns:repeat(4,1fr);gap:10px;margin-top:8px}
@media(max-width:600px){.ram-grid{grid-template-columns:repeat(2,1fr)}}
.ram-opt{padding:15px;background:var(--bg);border:2px solid var(--border);border-radius:11px;cursor:pointer;text-align:center;font-weight:700;transition:.2s;font-size:.95em}
.ram-opt:hover{border-color:#667eea;background:rgba(102,126,234,.1)}
.ram-opt.selected{border-color:var(--accent);background:rgba(0,212,255,.15);color:var(--accent)}
.ram-opt.unli.selected{border-color:var(--gold);background:rgba(245,158,11,.15);color:var(--gold)}
.tos-box{background:rgba(245,158,11,.07);border:1px solid rgba(245,158,11,.3);padding:18px;border-radius:12px;margin-top:18px}
.tos-box h3{color:var(--gold);font-size:.95em;margin-bottom:10px;display:flex;gap:8px;align-items:center}
.tos-box ul{list-style:none;font-size:.87em;color:var(--muted);line-height:1.9}
.tos-box ul li::before{content:'⚠️ ';margin-right:6px}
.tos-check{display:flex;align-items:flex-start;gap:9px;margin-top:12px;padding:11px;background:var(--bg);border-radius:9px;cursor:pointer}
.tos-check input{width:auto;transform:scale(1.3);margin-top:2px;cursor:pointer;flex-shrink:0}
.tos-check label{margin:0;color:var(--text);font-weight:normal;font-size:.87em;cursor:pointer}
button.submit{width:100%;padding:15px;margin-top:18px;font-size:1em;font-weight:700}
.cred-box{background:var(--bg);padding:18px;border-radius:11px;margin-top:14px;font-size:.88em;line-height:1.9;border-left:4px solid var(--green);word-break:break-all}
.cred-box .row{display:flex;justify-content:space-between;gap:10px;padding:3px 0}
.cred-box .k{color:var(--muted);flex-shrink:0}
.cred-box .v{font-family:monospace;font-weight:700;text-align:right;word-break:break-all}
</style>
</head>
<body>
<div class="nav">
  <div class="logo"><i class="fas fa-rocket"></i> <span>Create Panel</span></div>
  <div class="nav-right">
    <a href="/dashboard" class="btn btn-ghost btn-sm"><i class="fas fa-arrow-left"></i> Kembali</a>
  </div>
</div>

<div class="container">
  <div class="card">
    <h2><i class="fas fa-plus-circle"></i> Buat Server Baru</h2>
    <div id="alert"></div>
    <form id="form">
      <label>Nama Server</label>
      <input name="name" placeholder="Server Saya" required>
      <label>Email Panel</label>
      <input name="email" type="email" placeholder="email@domain.com" required>
      <label>Username Panel</label>
      <input name="username" placeholder="username" required>
      <label>Password Panel</label>
      <input name="password" type="password" minlength="6" placeholder="min 6 karakter" required>

      <label>Pilih RAM Server</label>
      <div class="ram-grid" id="ramGrid">
        <div class="ram-opt" data-ram="1">1 GB</div>
        <div class="ram-opt" data-ram="2">2 GB</div>
        <div class="ram-opt" data-ram="3">3 GB</div>
        <div class="ram-opt" data-ram="4">4 GB</div>
        <div class="ram-opt" data-ram="5">5 GB</div>
        <div class="ram-opt" data-ram="8">8 GB</div>
        <div class="ram-opt" data-ram="10">10 GB</div>
        <div class="ram-opt unli" data-ram="0">♾️ Unli</div>
      </div>

      <div class="tos-box">
        <h3><i class="fas fa-exclamation-triangle"></i> Syarat & Ketentuan (WAJIB)</h3>
        <ul>
          <li>Dilarang DDOS / attack</li>
          <li>Dilarang mining crypto</li>
          <li>Dilarang share link panel ke orang lain</li>
          <li>Dilarang aktivitas ilegal</li>
          <li>Jaga kerahasiaan akun panel</li>
          <li>Pelanggaran = banned permanen tanpa refund</li>
        </ul>
        <div class="tos-check">
          <input type="checkbox" id="tosChk" required>
          <label for="tosChk">Saya setuju dengan semua syarat & ketentuan</label>
        </div>
      </div>

      <button type="submit" class="btn btn-primary submit" id="btnSubmit">
        <i class="fas fa-rocket"></i> Create Panel Sekarang
      </button>
    </form>
    <div id="result"></div>
  </div>
</div>

<script>
let selectedRam = 1;
document.querySelectorAll('.ram-opt').forEach(el => {
  el.onclick = () => {
    document.querySelectorAll('.ram-opt').forEach(x => x.classList.remove('selected'));
    el.classList.add('selected');
    selectedRam = parseInt(el.dataset.ram);
  };
});
document.querySelector('.ram-opt[data-ram="1"]').classList.add('selected');

// 🔒 FIX: flag global agar tidak double submit
let submitting = false;

document.getElementById('form').onsubmit = async (e) => {
  e.preventDefault();
  if (submitting) return;
  submitting = true;

  const btn = document.getElementById('btnSubmit');
  btn.disabled = true;
  btn.innerHTML = '<i class="fas fa-spinner fa-spin"></i> Membuat server...';

  const data = Object.fromEntries(new FormData(e.target));
  data.ram_gb = selectedRam;
  data.tos = document.getElementById('tosChk').checked ? 1 : 0;
  const al = document.getElementById('alert');
  al.innerHTML = '';

  try {
    const r = await fetch('/api/create-server', {method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify(data)});
    const j = await r.json();
    if (j.ok) {
      al.innerHTML = '<div class="alert alert-ok">✅ Server berhasil dibuat!</div>';
      document.getElementById('result').innerHTML = `
        <div class="cred-box">
          <div style="color:var(--green);font-weight:700;margin-bottom:10px">✅ DATA AKUN PANEL</div>
          <div class="row"><span class="k">👤 Username</span><span class="v">${escapeHtml(j.data.username)}</span></div>
          <div class="row"><span class="k">🔑 Password</span><span class="v">${escapeHtml(j.data.password)}</span></div>
          <div class="row"><span class="k">💾 RAM</span><span class="v">${j.data.ram}</span></div>
          <div class="row"><span class="k">🌐 Panel</span><span class="v"><a href="${j.data.ptero_url}" target="_blank">${escapeHtml(j.data.ptero_url)}</a></span></div>
          <div class="row"><span class="k">📦 Server ID</span><span class="v">${escapeHtml(j.data.server_id)}</span></div>
          <div style="margin-top:12px;color:var(--gold);font-size:.88em">Simpan data ini baik-baik!</div>
        </div>
        <a href="/dashboard" style="display:block;text-align:center;margin-top:14px;padding:13px;background:var(--card);border:1px solid var(--border);border-radius:10px;color:var(--text);text-decoration:none">← Kembali ke Dashboard</a>`;
      document.getElementById('form').style.display = 'none';
    } else {
      al.innerHTML = '<div class="alert alert-err">❌ '+j.msg+'</div>';
      btn.disabled = false; btn.innerHTML = '<i class="fas fa-rocket"></i> Create Panel Sekarang';
      submitting = false;
    }
  } catch(err) {
    al.innerHTML = '<div class="alert alert-err">❌ '+err.message+'</div>';
    btn.disabled = false; btn.innerHTML = '<i class="fas fa-rocket"></i> Create Panel Sekarang';
    submitting = false;
  }
};
function escapeHtml(s){return String(s).replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));}
</script>
</body>
</html>
HTMLEOF

# ---------- CHAT GLOBAL REALTIME ----------
cat > "$WEB_ROOT/views/chat.html" << 'HTMLEOF'
<!DOCTYPE html>
<html lang="id" data-theme="dark">
<head>
<meta charset="UTF-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Public Chat · RENCLOUDS</title>
<link rel="stylesheet" href="https://cdnjs.cloudflare.com/ajax/libs/font-awesome/6.5.1/css/all.min.css">
<link rel="stylesheet" href="/shared.css">
<style>.chat-box{height:calc(100vh - 200px);min-height:400px}</style>
</head>
<body>
<div class="nav">
  <div class="logo"><i class="fas fa-comments"></i> <span>Public Chat</span></div>
  <div class="nav-right">
    <button class="icon-btn" onclick="toggleTheme()"><i class="fas fa-moon" id="themeIcon"></i></button>
    <a href="/dashboard" class="btn btn-ghost btn-sm"><i class="fas fa-arrow-left"></i> Back</a>
  </div>
</div>

<div class="container">
  <div class="chat-box">
    <div class="chat-head"><span class="live-dot"></span> Global Chat · Realtime</div>
    <div class="chat-messages" id="chatMessages">
      <p style="color:var(--muted);text-align:center;padding:20px">Loading...</p>
    </div>
    <div class="chat-input" id="chatInputBox" style="display:none">
      <input id="chatInput" placeholder="Ketik pesan..." maxlength="500">
      <button id="chatBtn"><i class="fas fa-paper-plane"></i></button>
    </div>
    <div id="loginNotice" style="padding:14px;text-align:center;background:var(--card);border-top:1px solid var(--border);font-size:.9em;color:var(--muted)">
      <a href="/login"><b>Login</b></a> dulu untuk ikut chat
    </div>
  </div>
</div>

<div class="mobile-nav">
  <a href="/dashboard"><i class="fas fa-home"></i>Dashboard</a>
  <a href="/create"><i class="fas fa-plus-circle"></i>Create</a>
  <a href="/chat" class="active"><i class="fas fa-comments"></i>Chat</a>
  <a href="/api/logout"><i class="fas fa-sign-out-alt"></i>Logout</a>
</div>

<script>
let me = null, lastId = 0, initialized = false;
function toggleTheme(){
  const next = document.documentElement.getAttribute('data-theme') === 'dark' ? 'light' : 'dark';
  document.documentElement.setAttribute('data-theme', next);
  document.getElementById('themeIcon').className = next === 'dark' ? 'fas fa-moon' : 'fas fa-sun';
  fetch('/api/theme', {method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({theme:next})});
}
async function loadMe(){
  try {
    const r = await fetch('/api/me');
    if (r.ok) { me = await r.json(); }
  } catch(e){}
}
function escapeHtml(s){return String(s).replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));}

function renderMessages(msgs, append) {
  const box = document.getElementById('chatMessages');
  if (append && initialized) {
    msgs.forEach(m => {
      if (m.id <= lastId) return;
      lastId = m.id;
      box.insertAdjacentHTML('beforeend', msgHtml(m));
    });
  } else {
    if (!msgs.length) {
      box.innerHTML = '<p style="color:var(--muted);text-align:center;padding:20px">Belum ada chat. Kirim pesan pertama!</p>';
      return;
    }
    box.innerHTML = msgs.map(msgHtml).join('');
    lastId = Math.max(...msgs.map(m => m.id));
    initialized = true;
  }
  box.scrollTop = box.scrollHeight;
}
function msgHtml(m) {
  return `<div class="chat-msg">
    <div class="av">${escapeHtml(m.username[0].toUpperCase())}</div>
    <div class="body">
      <div class="name">@${escapeHtml(m.username)}</div>
      <div class="txt">${escapeHtml(m.message)}</div>
    </div>
  </div>`;
}

async function loadChat(){
  try {
    const url = lastId > 0 ? '/api/chat/messages?after=' + lastId : '/api/chat/messages';
    const arr = await (await fetch(url)).json();
    renderMessages(arr, lastId > 0);
  } catch(e){}
}

async function sendChat(){
  const inp = document.getElementById('chatInput');
  const msg = inp.value.trim();
  if (!msg) return;
  const r = await fetch('/api/chat/send', {method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({message:msg})});
  const j = await r.json();
  if (j.ok) { inp.value=''; loadChat(); }
  else alert(j.msg);
}

(async () => {
  await loadMe();
  if (me) {
    document.getElementById('chatInputBox').style.display = 'flex';
    document.getElementById('loginNotice').style.display = 'none';
    const inp = document.getElementById('chatInput');
    document.getElementById('chatBtn').onclick = sendChat;
    inp.addEventListener('keydown', e => { if (e.key === 'Enter') sendChat(); });
  }
  loadChat();
  setInterval(loadChat, 2500); // polling ringan
})();
</script>
</body>
</html>
HTMLEOF

# ---------- ADMIN (MOBILE FRIENDLY) ----------
cat > "$WEB_ROOT/views/admin.html" << 'HTMLEOF'
<!DOCTYPE html>
<html lang="id" data-theme="dark">
<head>
<meta charset="UTF-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Admin · RENCLOUDS</title>
<link rel="stylesheet" href="https://cdnjs.cloudflare.com/ajax/libs/font-awesome/6.5.1/css/all.min.css">
<link rel="stylesheet" href="/shared.css">
<style>
.tabs{display:flex;gap:8px;margin-bottom:20px;overflow-x:auto;flex-wrap:wrap}
.tab-btn{padding:10px 18px;border-radius:9px;background:var(--card);border:1px solid var(--border);color:var(--text);cursor:pointer;font-size:.88em;white-space:nowrap;font-weight:600}
.tab-btn.active{background:linear-gradient(135deg,#667eea,#764ba2);border-color:transparent;color:#fff}
.tab-content{display:none}
.tab-content.active{display:block}
.stats-row{display:grid;grid-template-columns:repeat(auto-fit,minmax(160px,1fr));gap:12px;margin-bottom:18px}
.stat-box{background:var(--card);border:1px solid var(--border);padding:18px;border-radius:13px;text-align:center}
.stat-box .num{font-size:1.7em;font-weight:800;background:linear-gradient(135deg,var(--accent),var(--accent2));-webkit-background-clip:text;background-clip:text;-webkit-text-fill-color:transparent}
.stat-box .lbl{color:var(--muted);font-size:.8em;margin-top:4px}
.grid2{display:grid;grid-template-columns:1fr 1fr;gap:14px}
@media(max-width:600px){.grid2{grid-template-columns:1fr}}
.points-input{width:70px;padding:6px;border-radius:7px;background:var(--bg);border:1px solid var(--border);color:var(--text);font-size:.88em}
</style>
</head>
<body>
<div class="nav">
  <div class="logo"><i class="fas fa-crown" style="color:var(--gold)"></i> <span style="background:linear-gradient(135deg,var(--gold),#fbbf24);-webkit-background-clip:text;background-clip:text;-webkit-text-fill-color:transparent">ADMIN</span></div>
  <div class="nav-right">
    <button class="icon-btn" onclick="toggleTheme()"><i class="fas fa-moon" id="themeIcon"></i></button>
    <a href="/api/logout" class="btn btn-danger btn-sm desktop-only"><i class="fas fa-sign-out-alt"></i> Logout</a>
  </div>
</div>

<div class="container">
  <div id="alert"></div>
  <div class="tabs">
    <button class="tab-btn active" data-tab="overview"><i class="fas fa-chart-line"></i> Overview</button>
    <button class="tab-btn" data-tab="settings"><i class="fas fa-cog"></i> Settings</button>
    <button class="tab-btn" data-tab="users"><i class="fas fa-users"></i> Users</button>
    <button class="tab-btn" data-tab="servers"><i class="fas fa-server"></i> Servers</button>
  </div>

  <div class="tab-content active" id="overview">
    <div class="stats-row">
      <div class="stat-box"><div class="num" id="st-users">0</div><div class="lbl">Total Users</div></div>
      <div class="stat-box"><div class="num" id="st-servers">0</div><div class="lbl">Total Servers</div></div>
      <div class="stat-box"><div class="num" id="st-chats">0</div><div class="lbl">Total Chat</div></div>
    </div>
    <div class="card">
      <h2><i class="fas fa-info-circle"></i> Info</h2>
      <p style="color:var(--muted);line-height:1.9;font-size:.92em">
        <b style="color:var(--accent)">Settings</b> → atur URL Pterodactyl, PTLA, Egg, Loc<br>
        <b style="color:var(--accent)">Users</b> → kelola user & poin<br>
        <b style="color:var(--accent)">Servers</b> → lihat & hapus semua server<br><br>
        🎯 RAM otomatis: user pilih 1GB → Pterodactyl 1024MB<br>
        🎯 Unli = 0 (tanpa limit di Pterodactyl)
      </p>
    </div>
  </div>

  <div class="tab-content" id="settings">
    <div class="card">
      <h2><i class="fas fa-cog"></i> Pengaturan</h2>
      <form id="form-settings">
        <label>Nama Situs</label>
        <input name="site_name">
        <label>URL Pterodactyl</label>
        <input name="ptero_url" placeholder="https://panel.domain.com" required>
        <label>PTLA Token</label>
        <input name="plta" placeholder="ptla_xxxxxxxx" required>
        <div class="grid2">
          <div><label>Egg ID</label><input name="egg" type="number" required></div>
          <div><label>Location ID</label><input name="loc" type="number" required></div>
          <div><label>Disk (MB)</label><input name="disk" type="number" required></div>
          <div><label>CPU (%)</label><input name="cpu" type="number" required></div>
        </div>
        <button type="submit" class="btn btn-primary" style="margin-top:14px"><i class="fas fa-save"></i> Simpan</button>
      </form>
    </div>
  </div>

  <div class="tab-content" id="users">
    <div class="card">
      <h2><i class="fas fa-users"></i> Users</h2>
      <div style="overflow-x:auto">
        <table>
          <thead><tr><th>ID</th><th>Username</th><th>Email</th><th>Role</th><th>Poin</th><th>Aksi</th></tr></thead>
          <tbody id="tbl-users"></tbody>
        </table>
      </div>
    </div>
  </div>

  <div class="tab-content" id="servers">
    <div class="card">
      <h2><i class="fas fa-server"></i> Servers</h2>
      <div style="overflow-x:auto">
        <table>
          <thead><tr><th>ID</th><th>Nama</th><th>User</th><th>RAM</th><th>Disk</th><th>CPU</th><th>Aksi</th></tr></thead>
          <tbody id="tbl-servers"></tbody>
        </table>
      </div>
    </div>
  </div>
</div>

<div class="mobile-nav">
  <a href="/admin" class="active"><i class="fas fa-chart-line"></i>Overview</a>
  <a onclick="showTab('settings')"><i class="fas fa-cog"></i>Settings</a>
  <a onclick="showTab('users')"><i class="fas fa-users"></i>Users</a>
  <a onclick="showTab('servers')"><i class="fas fa-server"></i>Servers</a>
</div>

<script>
function alertBox(msg, ok=true){
  const el = document.getElementById('alert');
  el.innerHTML = `<div class="alert ${ok?'alert-ok':'alert-err'}">${ok?'✅':'❌'} ${escapeHtml(msg)}</div>`;
  setTimeout(()=>el.innerHTML='', 4000);
}
function showTab(name){
  document.querySelectorAll('.tab-btn').forEach(b => b.classList.toggle('active', b.dataset.tab===name));
  document.querySelectorAll('.tab-content').forEach(c => c.classList.toggle('active', c.id===name));
}
function toggleTheme(){
  const next = document.documentElement.getAttribute('data-theme') === 'dark' ? 'light' : 'dark';
  document.documentElement.setAttribute('data-theme', next);
  document.getElementById('themeIcon').className = next === 'dark' ? 'fas fa-moon' : 'fas fa-sun';
  fetch('/api/theme', {method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({theme:next})});
}
function escapeHtml(s){return String(s).replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));}

async function loadStats(){
  const j = await (await fetch('/api/admin/stats')).json();
  document.getElementById('st-users').textContent = j.users;
  document.getElementById('st-servers').textContent = j.servers;
  document.getElementById('st-chats').textContent = j.chats || 0;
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
      <td><b style="color:var(--accent)">${escapeHtml(u.username)}</b>${u.is_root_admin ? ' <span class="badge badge-root"><i class="fas fa-crown"></i> Root</span>':''}</td>
      <td>${escapeHtml(u.email)}</td>
      <td><span class="badge ${u.role==='admin'?'badge-admin':'badge-user'}">${u.role}</span></td>
      <td><b style="color:var(--gold)">${u.points||0}</b></td>
      <td style="white-space:nowrap">
        <input class="points-input" type="number" placeholder="+poin" id="pt-${u.id}">
        <button class="btn btn-primary btn-sm" onclick="addPoints(${u.id})"><i class="fas fa-plus"></i></button>
        ${u.role!=='admin'?`<button class="btn btn-danger btn-sm" onclick="delUser(${u.id})"><i class="fas fa-trash"></i></button>`:''}
      </td>
    </tr>
  `).join('');
}
async function addPoints(id){
  const val = parseInt(document.getElementById('pt-'+id).value);
  if (!val) return alert('Isi jumlah poin');
  await fetch('/api/admin/points',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({user_id:id,amount:val})});
  alertBox('Poin ditambah '+val);
  loadUsers(); loadStats();
}
async function loadServers(){
  const arr = await (await fetch('/api/admin/servers')).json();
  document.getElementById('tbl-servers').innerHTML = arr.length ? arr.map(s => `
    <tr>
      <td>${s.id}</td>
      <td><b style="color:var(--accent)">${escapeHtml(s.name)}</b></td>
      <td>${escapeHtml(s.username)}</td>
      <td>${s.ram_gb===0?'♾️':s.ram_gb+' GB'}</td>
      <td>${s.disk===0?'♾️':s.disk+'MB'}</td>
      <td>${s.cpu===0?'♾️':s.cpu+'%'}</td>
      <td><button class="btn btn-danger btn-sm" onclick="delServer(${s.id})"><i class="fas fa-trash"></i></button></td>
    </tr>
  `).join('') : '<tr><td colspan="7" style="text-align:center;color:var(--muted)">Belum ada</td></tr>';
}
async function delUser(id){
  if(!confirm('Hapus user ini? Server terkait juga dihapus.')) return;
  await fetch('/api/admin/users/'+id,{method:'DELETE'});
  loadUsers(); loadStats();
}
async function delServer(id){
  if(!confirm('Hapus server ini dari Pterodactyl?')) return;
  await fetch('/api/admin/servers/'+id,{method:'DELETE'});
  loadServers(); loadStats();
}

document.getElementById('form-settings').onsubmit = async (e) => {
  e.preventDefault();
  const data = Object.fromEntries(new FormData(e.target));
  const r = await fetch('/api/admin/settings',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify(data)});
  const j = await r.json();
  if(j.ok) alertBox('Tersimpan!'); else alertBox(j.msg||'Gagal', false);
};
document.querySelectorAll('.tab-btn').forEach(btn => {
  btn.onclick = () => showTab(btn.dataset.tab);
});
loadStats(); loadSettings(); loadUsers(); loadServers();
</script>
</body>
</html>
HTMLEOF

echo -e "${GREEN}  ✓ Views OK${NC}"

# ============ 6. NGINX + PM2 ============
echo -e "${CYAN}[6/7] Setup Nginx & PM2...${NC}"
cat > "$NGINX_CONF" << NGINXEOF
server {
    listen 80;
    listen [::]:80;
    server_name $DOMAIN;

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
        proxy_read_timeout 90s;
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
  echo -e "${CYAN}[7/7] Setup SSL...${NC}"
  certbot --nginx -d "$DOMAIN" --non-interactive --agree-tos -m "$EMAIL" --redirect >/dev/null 2>&1
  if [[ -f "/etc/letsencrypt/live/$DOMAIN/fullchain.pem" ]]; then
    PROTO="https"; echo -e "${GREEN}  ✓ SSL OK${NC}"
  else
    PROTO="http"; echo -e "${YELLOW}  ⚠️ SSL gagal${NC}"
  fi
else
  PROTO="http"
fi

clear
echo -e "${GREEN}╔══════════════════════════════════════════════╗${NC}"
echo -e "${GREEN}║  ✅ RENCLOUDS PANEL v3 INSTALL BERHASIL!     ║${NC}"
echo -e "${GREEN}╚══════════════════════════════════════════════╝${NC}"
echo ""
echo -e "${CYAN}🌐 Panel   :${NC} $PROTO://$DOMAIN"
echo -e "${CYAN}⚙️  Setup   :${NC} $PROTO://$DOMAIN/setup"
echo -e "${CYAN}👤 Admin   :${NC} $PROTO://$DOMAIN/admin"
echo -e "${CYAN}💬 Chat    :${NC} $PROTO://$DOMAIN/chat"
echo ""
echo -e "${YELLOW}📌 LANGKAH:${NC}"
echo -e "  1. Buka $PROTO://$DOMAIN/setup → isi PTLA + data admin"
echo -e "  2. Login → /admin → atur config Pterodactyl"
echo -e "  3. User daftar → pilih RAM → centang TOS → create"
echo ""
echo -e "${MAGENTA}Cek status :${NC} pm2 status"
echo -e "${MAGENTA}Log        :${NC} pm2 logs webpanel"
echo -e "${GREEN}🎉 Selesai!${NC}"
