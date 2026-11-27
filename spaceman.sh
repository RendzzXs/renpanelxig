
cat > install-rendzz-space.sh <<'BASH'
#!/usr/bin/env bash
set -e

APP="/var/www/rendzz-space"

echo "======================================"
echo "       RENDZZ SPACE INSTALLER"
echo "======================================"

if ! command -v node >/dev/null 2>&1; then
  echo "Node.js belum terpasang."
  echo "Install Node.js 22 terlebih dahulu."
  exit 1
fi

mkdir -p "$APP/public" "$APP/data"
cd "$APP"

if [ -f server.js ]; then
  cp server.js "server.js.backup-$(date +%Y%m%d-%H%M%S)"
fi

if [ -f .env ]; then
  cp .env ".env.backup-$(date +%Y%m%d-%H%M%S)"
else
  ADMIN_PASS="$(openssl rand -hex 12)"
  cat > .env <<EOF
PORT=3000
ADMIN_PASSWORD=$ADMIN_PASS
EOF
  echo "Password admin baru: $ADMIN_PASS"
fi

cat > package.json <<'EOF'
{
  "name": "rendzz-space",
  "version": "1.0.0",
  "description": "Virtual Crash Simulator",
  "main": "server.js",
  "scripts": {
    "start": "node server.js"
  },
  "dependencies": {
    "express": "^4.21.2",
    "dotenv": "^16.4.7"
  }
}
EOF

cat > server.js <<'EOF'
require("dotenv").config();
const express = require("express");
const fs = require("fs");
const path = require("path");
const crypto = require("crypto");

const app = express();
app.use(express.json());
app.use(express.static(path.join(__dirname, "public")));

const PORT = process.env.PORT || 3000;
const ADMIN_PASSWORD = process.env.ADMIN_PASSWORD;

const DATA = path.join(__dirname, "data", "database.json");

const defaults = {
  settings: {
    speed: 0.35,
    crashAt: 5,
    maxCrash: 100
  },
  players: {}
};

function loadDB() {
  try {
    return JSON.parse(fs.readFileSync(DATA, "utf8"));
  } catch {
    return structuredClone(defaults);
  }
}

let db = loadDB();

function saveDB() {
  fs.writeFileSync(DATA, JSON.stringify(db, null, 2));
}

function player(id) {
  if (!db.players[id]) {
    db.players[id] = {
      balance: 10000,
      wins: 0,
      rounds: 0,
      points: 0,
      current: null
    };
    saveDB();
  }
  return db.players[id];
}

function admin(req, res, next) {
  const password = req.headers["x-admin-password"];
  if (!ADMIN_PASSWORD || password !== ADMIN_PASSWORD) {
    return res.status(401).json({ error: "Password admin salah." });
  }
  next();
}

app.get("/api/state", (req, res) => {
  const id = String(req.query.id || "").slice(0, 80);
  if (!/^[a-zA-Z0-9_-]{1,80}$/.test(id)) {
    return res.status(400).json({ error: "ID tidak valid." });
  }

  const p = player(id);

  res.json({
    id,
    balance: p.balance,
    wins: p.wins,
    rounds: p.rounds,
    points: p.points,
    current: p.current,
    settings: {
      speed: db.settings.speed
    }
  });
});

app.post("/api/start", (req, res) => {
  const id = String(req.body.id || "").slice(0, 80);
  if (!/^[a-zA-Z0-9_-]{1,80}$/.test(id)) {
    return res.status(400).json({ error: "ID tidak valid." });
  }

  const p = player(id);

  if (p.current && p.current.status === "running") {
    return res.status(400).json({ error: "Ronde masih berjalan." });
  }

  p.current = {
    status: "running",
    multiplier: 1,
    startedAt: Date.now(),
    crashAt: Math.min(
      db.settings.crashAt,
      db.settings.maxCrash
    )
  };

  p.rounds++;
  saveDB();

  res.json({ ok: true });
});

app.post("/api/stop", (req, res) => {
  const id = String(req.body.id || "").slice(0, 80);
  const p = player(id);

  if (!p.current || p.current.status !== "running") {
    return res.status(400).json({ error: "Tidak ada ronde aktif." });
  }

  const multiplier = p.current.multiplier;
  const earned = Math.floor(multiplier * 100);

  p.current.status = "stopped";
  p.current.earned = earned;
  p.wins += earned;
  p.points += earned;

  saveDB();

  res.json({
    ok: true,
    multiplier,
    earned,
    wins: p.wins
  });
});

// Simulasi berjalan di server.
setInterval(() => {
  let changed = false;

  for (const p of Object.values(db.players)) {
    const r = p.current;

    if (!r || r.status !== "running") continue;

    const elapsed = (Date.now() - r.startedAt) / 1000;
    const next = Math.pow(1 + db.settings.speed, elapsed);

    r.multiplier = Math.min(
      Number(next.toFixed(2)),
      db.settings.maxCrash
    );

    if (r.multiplier >= r.crashAt) {
      r.multiplier = r.crashAt;
      r.status = "crashed";
    }

    changed = true;
  }

  if (changed) saveDB();
}, 100);

app.post("/admin/login", (req, res) => {
  if (req.body.password !== ADMIN_PASSWORD) {
    return res.status(401).json({ error: "Password salah." });
  }

  res.json({ ok: true });
});

app.get("/admin/data", admin, (req, res) => {
  res.json({
    settings: db.settings,
    players: Object.entries(db.players).map(([id, p]) => ({
      id,
      balance: p.balance,
      wins: p.wins,
      rounds: p.rounds,
      points: p.points,
      status: p.current?.status || "idle"
    }))
  });
});

app.post("/admin/settings", admin, (req, res) => {
  const speed = Number(req.body.speed);
  const crashAt = Number(req.body.crashAt);

  if (
    !Number.isFinite(speed) ||
    speed < 0.05 ||
    speed > 2 ||
    !Number.isFinite(crashAt) ||
    crashAt < 1.1 ||
    crashAt > 100
  ) {
    return res.status(400).json({ error: "Pengaturan tidak valid." });
  }

  db.settings.speed = speed;
  db.settings.crashAt = crashAt;

  saveDB();
  res.json({ ok: true });
});

app.post("/admin/credit", admin, (req, res) => {
  const id = String(req.body.id || "").slice(0, 80);
  const amount = Number(req.body.amount);

  if (
    !/^[a-zA-Z0-9_-]{1,80}$/.test(id) ||
    !Number.isInteger(amount) ||
    amount < 1 ||
    amount > 1000000
  ) {
    return res.status(400).json({ error: "Data kredit tidak valid." });
  }

  const p = player(id);
  p.balance += amount;

  saveDB();
  res.json({ ok: true, balance: p.balance });
});

app.get("/admin", (req, res) => {
  res.sendFile(path.join(__dirname, "public", "admin.html"));
});

app.get("*", (req, res) => {
  res.sendFile(path.join(__dirname, "public", "index.html"));
});

app.listen(PORT, "127.0.0.1", () => {
  console.log("RENDZZ SPACE aktif di port " + PORT);
});
EOF

cat > public/index.html <<'EOF'
<!DOCTYPE html>
<html lang="id">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>RENDZZ SPACE</title>
<link rel="stylesheet" href="style.css">
</head>
<body>
<div class="top">
  <b>🚀 RENDZZ SPACE</b>
  <span>VIRTUAL SIMULATOR</span>
</div>

<main>
  <section class="stats">
    <div class="stat">
      <small>KREDIT DEMO</small>
      <b id="balance">10.000 CR</b>
    </div>
    <div class="stat">
      <small>TOTAL WIN POINT</small>
      <b id="wins">0</b>
    </div>
  </section>

  <section class="game">
    <div class="gamehead">
      <span>LIVE ROUND</span>
      <span id="status">READY</span>
    </div>

    <div class="screen">
      <div class="rocket" id="rocket">🚀</div>
      <div class="multiplier" id="multiplier">1.00x</div>
      <div class="message" id="message">SIAP UNTUK MEMULAI?</div>
    </div>

    <div class="actions">
      <button id="start">MULAI SIMULASI</button>
      <button id="stop" disabled>STOP / AMANKAN POIN</button>
    </div>

    <div class="result" id="result">
      Pilih mulai untuk menjalankan simulasi.
    </div>
  </section>

  <section class="info">
    <h3>INFORMASI</h3>
    <p>Kredit demo tidak dipertaruhkan dan tidak dapat dicairkan. Poin hanya untuk simulasi dan hiburan.</p>
    <p>ID pemain: <b id="playerId"></b></p>
  </section>
</main>

<footer>RENDZZ OFFICIAL © 2026</footer>
<script src="game.js"></script>
</body>
</html>
EOF

cat > public/style.css <<'EOF'
@import url('https://fonts.googleapis.com/css2?family=Inter:wght@400;500;600;700;800;900&display=swap');

*{box-sizing:border-box}
body{
 margin:0;background:#070d0b;color:#eafff3;
 font-family:Inter,Arial,sans-serif;
 min-height:100vh;
 background-image:radial-gradient(ellipse at top,#123b2a 0%,#070d0b 55%);
}
.top{
 display:flex;justify-content:space-between;align-items:center;
 padding:22px 7%;border-bottom:1px solid #244536;
}
.top b{font-size:19px;letter-spacing:1px}
.top span{font-size:10px;color:#65e6a5;letter-spacing:2px}
main{width:min(700px,92%);margin:35px auto}
.stats{display:grid;grid-template-columns:1fr 1fr;gap:12px}
.stat,.game,.info{
 background:#0d1914;border:1px solid #244536;
 border-radius:16px;padding:20px;
}
.stat small{display:block;color:#91a99a;font-size:10px}
.stat b{display:block;font-size:23px;margin-top:9px;color:#65e6a5}
.game{margin-top:15px}
.gamehead{display:flex;justify-content:space-between;font-size:11px;color:#91a99a}
#status{color:#65e6a5}
.screen{
 height:290px;margin-top:18px;border-radius:13px;
 background:radial-gradient(ellipse at center,#163e2c,#07110c 70%);
 border:1px solid #28513c;display:flex;
 flex-direction:column;align-items:center;justify-content:center;
 position:relative;overflow:hidden;
}
.multiplier{font-size:56px;font-weight:900;color:#65e6a5}
.rocket{font-size:45px;transition:transform .2s}
.message{font-size:11px;color:#9ab5a5;margin-top:14px}
.actions{display:grid;grid-template-columns:1fr 1fr;gap:10px;margin-top:16px}
button{
 border:0;border-radius:10px;padding:16px 10px;
 font-weight:800;font-size:11px;cursor:pointer;
 background:#65e6a5;color:#062014;
}
button:disabled{opacity:.35;cursor:not-allowed}
#stop{background:#f5bd65;color:#261800}
.result{
 margin-top:15px;background:#07110c;border-radius:10px;
 padding:15px;text-align:center;color:#a9c2b3;font-size:12px;
}
.info{margin-top:15px}
.info h3{font-size:12px;color:#65e6a5}
.info p{font-size:12px;line-height:1.7;color:#a5b9ad}
footer{text-align:center;padding:30px;color:#64796c;font-size:10px}
@media(max-width:480px){
 .multiplier{font-size:44px}
 .screen{height:250px}
 .actions{grid-template-columns:1fr}
}
EOF

cat > public/game.js <<'EOF'
const $ = id => document.getElementById(id);

let id = localStorage.getItem("rendzz_space_id");

if (!id) {
  id = "player_" + Math.random().toString(36).slice(2, 12);
  localStorage.setItem("rendzz_space_id", id);
}

$("playerId").textContent = id;

let busy = false;
let lastStatus = "";

async function api(url, body) {
  const response = await fetch(url, {
    method: body ? "POST" : "GET",
    headers: {"Content-Type":"application/json"},
    body: body ? JSON.stringify(body) : undefined
  });

  const data = await response.json();
  if (!response.ok) throw new Error(data.error || "Terjadi kesalahan");
  return data;
}

function format(n) {
  return Number(n || 0).toLocaleString("id-ID");
}

async function refresh() {
  try {
    const data = await api("/api/state?id=" + encodeURIComponent(id));

    $("balance").textContent = format(data.balance) + " CR";
    $("wins").textContent = format(data.wins);
    $("multiplier").textContent =
      (data.current?.multiplier || 1).toFixed(2) + "x";

    const status = data.current?.status || "idle";

    $("start").disabled = status === "running";
    $("stop").disabled = status !== "running";

    if (status === "running") {
      $("status").textContent = "RUNNING";
      $("message").textContent = "MULTIPLIER SEDANG MENINGKAT";
      $("rocket").style.transform =
        `translate(${Math.min(data.current.multiplier * 3, 90)}px,-${Math.min(data.current.multiplier * 4, 100)}px)`;
    } else if (status === "crashed") {
      $("status").textContent = "CRASHED";
      $("message").textContent = "RONDE BERAKHIR";
      $("result").textContent = "Ronde berakhir. Coba simulasi lagi!";
      $("rocket").style.transform = "translate(0,0)";
    } else if (status === "stopped") {
      $("status").textContent = "STOPPED";
      $("message").textContent = "POIN BERHASIL DIKUNCI";
      $("result").textContent =
        "Poin ronde terakhir: " + format(data.current.earned);
      $("rocket").style.transform = "translate(0,0)";
    } else {
      $("status").textContent = "READY";
    }

    lastStatus = status;
  } catch (e) {
    console.error(e);
  }
}

$("start").onclick = async () => {
  try {
    await api("/api/start", {id});
    $("result").textContent = "Simulasi dimulai!";
    refresh();
  } catch (e) {
    alert(e.message);
  }
};

$("stop").onclick = async () => {
  try {
    const result = await api("/api/stop", {id});
    $("result").textContent =
      `Poin terkunci: ${format(result.earned)} | Multiplier: ${result.multiplier.toFixed(2)}x`;
    refresh();
  } catch (e) {
    alert(e.message);
  }
};

setInterval(refresh, 200);
refresh();
EOF

cat > public/admin.html <<'EOF'
<!DOCTYPE html>
<html lang="id">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>RENDZZ SPACE ADMIN</title>
<link rel="stylesheet" href="style.css">
<style>
input{width:100%;padding:13px;margin:7px 0 15px;background:#07110c;border:1px solid #31513f;border-radius:8px;color:white}
.panel{background:#0d1914;border:1px solid #244536;border-radius:14px;padding:20px;margin:15px 0}
h2{font-size:17px;color:#65e6a5}
small{color:#9ab5a5}
table{width:100%;font-size:11px;border-collapse:collapse}
td,th{text-align:left;padding:10px;border-bottom:1px solid #244536;word-break:break-all}
</style>
</head>
<body>
<div class="top"><b>RENDZZ ADMIN</b><a href="/" style="color:#65e6a5">GAME</a></div>
<main>
  <div class="panel" id="login">
    <h2>ADMIN LOGIN</h2>
    <input id="password" type="password" placeholder="Password admin">
    <button onclick="login()">LOGIN</button>
    <p id="loginMsg"></p>
  </div>

  <div id="dashboard" hidden>
    <div class="panel">
      <h2>GAME SETTINGS</h2>
      <small>Kecepatan multiplier (0.05 - 2)</small>
      <input id="speed" type="number" min=".05" max="2" step=".05">
      <small>Titik crash simulasi (1.1 - 100x)</small>
      <input id="crashAt" type="number" min="1.1" max="100" step=".1">
      <button onclick="saveSettings()">SIMPAN PENGATURAN</button>
    </div>

    <div class="panel">
      <h2>TAMBAH KREDIT DEMO</h2>
      <input id="player" placeholder="ID pemain">
      <input id="amount" type="number" min="1" max="1000000" placeholder="Jumlah kredit">
      <button onclick="addCredit()">TAMBAH KREDIT</button>
      <p id="creditMsg"></p>
    </div>

    <div class="panel">
      <h2>DAFTAR PEMAIN</h2>
      <button onclick="loadData()">REFRESH DATA</button>
      <div style="overflow:auto;margin-top:15px">
        <table>
          <thead><tr><th>ID</th><th>Kredit</th><th>Poin</th><th>Ronde</th><th>Status</th></tr></thead>
          <tbody id="players"></tbody>
        </table>
      </div>
    </div>
  </div>
</main>
<script>
let password = sessionStorage.getItem("rendzz_admin") || "";

async function request(url, body) {
  const r = await fetch(url, {
    method: body ? "POST" : "GET",
    headers: {
      "Content-Type":"application/json",
      "x-admin-password":password
    },
    body: body ? JSON.stringify(body) : undefined
  });
  const d = await r.json();
  if (!r.ok) throw new Error(d.error || "Request gagal");
  return d;
}

async function login() {
  password = document.getElementById("password").value;
  try {
    await request("/admin/data");
    sessionStorage.setItem("rendzz_admin", password);
    showDashboard();
  } catch(e) {
    document.getElementById("loginMsg").textContent = e.message;
  }
}

async function showDashboard() {
  document.getElementById("login").hidden = true;
  document.getElementById("dashboard").hidden = false;
  await loadData();
}

async function loadData() {
  try {
    const d = await request("/admin/data");
    document.getElementById("speed").value = d.settings.speed;
    document.getElementById("crashAt").value = d.settings.crashAt;
    document.getElementById("players").innerHTML = d.players.map(p =>
      `<tr><td>${safe(p.id)}</td><td>${p.balance}</td><td>${p.points}</td><td>${p.rounds}</td><td>${safe(p.status)}</td></tr>`
    ).join("");
  } catch(e) {
    alert(e.message);
  }
}

function safe(s) {
  return String(s).replace(/[&<>"']/g, c => ({
    "&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"
  }[c]));
}

async function saveSettings() {
  try {
    await request("/admin/settings", {
      speed:Number(document.getElementById("speed").value),
      crashAt:Number(document.getElementById("crashAt").value)
    });
    alert("Pengaturan berhasil disimpan.");
    loadData();
  } catch(e) { alert(e.message); }
}

async function addCredit() {
  try {
    const d = await request("/admin/credit", {
      id:document.getElementById("player").value,
      amount:Number(document.getElementById("amount").value)
    });
    document.getElementById("creditMsg").textContent =
      "Kredit demo sekarang: " + d.balance;
    loadData();
  } catch(e) { alert(e.message); }
}

if (password) {
  request("/admin/data").then(showDashboard).catch(() => {
    sessionStorage.removeItem("rendzz_admin");
    password = "";
  });
}
</script>
</body>
</html>
EOF

npm install --omit=dev

if command -v pm2 >/dev/null 2>&1; then
  pm2 delete rendzz-space >/dev/null 2>&1 || true
  pm2 start server.js --name rendzz-space
  pm2 save
else
  nohup npm start > "$APP/app.log" 2>&1 &
  echo $! > "$APP/app.pid"
fi

echo
echo "======================================"
echo " RENDZZ SPACE BERHASIL DIINSTALL"
echo "======================================"
echo "Game  : http://127.0.0.1:3000"
echo "Admin : http://127.0.0.1:3000/admin"
echo "Folder: $APP"
echo
echo "Jangan bagikan password admin."
BASH

chmod +x install-rendzz-space.sh
./install-rendzz-space.sh
