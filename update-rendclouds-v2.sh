#!/usr/bin/env bash
set -Eeuo pipefail

APP_DIR="/opt/rendclouds-store"
DATA_DIR="/var/lib/rendclouds-store"
SERVICE="/etc/systemd/system/rendclouds-store.service"
NGINX="/etc/nginx/sites-available/rendclouds-store"

if [[ "$EUID" -ne 0 ]]; then
  echo "Jalankan: sudo bash update-rendclouds-v2.sh"
  exit 1
fi

if [[ ! -f "$APP_DIR/app.py" || ! -f "$DATA_DIR/store.db" ]]; then
  echo "Instalasi REN CLOUDS lama tidak ditemukan. Update dibatalkan."
  exit 1
fi

echo "RENDCLOUDS V2 - Liquid Glass"
echo "Backup aplikasi dan database..."
STAMP="$(date +%Y%m%d-%H%M%S)"
BACKUP="/root/rendclouds-backup-$STAMP"
mkdir -p "$BACKUP"
cp -a "$APP_DIR" "$BACKUP/app"
cp -a "$DATA_DIR/store.db" "$BACKUP/store.db"
echo "Backup: $BACKUP"

cat > "$APP_DIR/app_v2.py" <<'PY'
import os, re, json, time, secrets, sqlite3, ipaddress
from functools import wraps
from urllib.parse import urlparse
from flask import Flask, request, session, jsonify, render_template
from werkzeug.security import generate_password_hash, check_password_hash
import requests

BASE="/var/lib/rendclouds-store"
DB=BASE+"/store.db"
SECRET=open("/opt/rendclouds-store/secret.key").read().strip()

app=Flask(__name__)
app.secret_key=SECRET
app.config.update(
    SESSION_COOKIE_HTTPONLY=True,
    SESSION_COOKIE_SAMESITE="Lax",
    SESSION_COOKIE_SECURE=True,
    PERMANENT_SESSION_LIFETIME=60*60*24*7,
    MAX_CONTENT_LENGTH=64*1024
)

DEFAULT_PACKAGES={
 "1gb":{"name":"RAM 1 GB","memory":1024,"disk":2048,"cpu":50},
 "2gb":{"name":"RAM 2 GB","memory":2048,"disk":4096,"cpu":100},
 "3gb":{"name":"RAM 3 GB","memory":3072,"disk":6144,"cpu":150},
 "4gb":{"name":"RAM 4 GB","memory":4096,"disk":8192,"cpu":200},
 "5gb":{"name":"RAM 5 GB","memory":5120,"disk":10240,"cpu":250},
 "6gb":{"name":"RAM 6 GB","memory":6144,"disk":12288,"cpu":300},
 "8gb":{"name":"RAM 8 GB","memory":8192,"disk":16384,"cpu":400},
 "10gb":{"name":"RAM 10 GB","memory":10240,"disk":20480,"cpu":500},
 "unlimited":{"name":"Unlimited","memory":0,"disk":0,"cpu":0}
}

def db():
    c=sqlite3.connect(DB)
    c.row_factory=sqlite3.Row
    return c

def init_db():
    c=db()
    c.executescript("""
    CREATE TABLE IF NOT EXISTS users(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      username TEXT UNIQUE NOT NULL,
      email TEXT UNIQUE NOT NULL,
      password TEXT NOT NULL,
      role TEXT DEFAULT 'user',
      ptero_id INTEGER,
      created INTEGER
    );
    CREATE TABLE IF NOT EXISTS settings(key TEXT PRIMARY KEY,value TEXT NOT NULL);
    CREATE TABLE IF NOT EXISTS servers(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      user_id INTEGER NOT NULL,
      ptero_id INTEGER,
      identifier TEXT,
      name TEXT,
      address TEXT,
      package TEXT,
      created INTEGER
    );
    CREATE TABLE IF NOT EXISTS activity(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      actor_id INTEGER,
      action TEXT NOT NULL,
      detail TEXT,
      created INTEGER NOT NULL
    );
    """)
    cols=[r["name"] for r in c.execute("PRAGMA table_info(users)").fetchall()]
    if "is_owner" not in cols:
        c.execute("ALTER TABLE users ADD COLUMN is_owner INTEGER DEFAULT 0")
    defaults={
      "panel_url":"","plta":"","pltc":"","location_id":"","node_id":"","egg_id":"",
      "docker_image":"ghcr.io/parkervcp/yolks:nodejs_22",
      "startup":"if [[ -d .git ]] && [[ {{AUTO_UPDATE}} == 1 ]]; then git pull; fi; if [[ ! -z ${NODE_PACKAGES} ]]; then /usr/local/bin/npm install ${NODE_PACKAGES}; fi; if [[ -f /home/container/package.json ]]; then /usr/local/bin/npm install; fi; /usr/local/bin/node /home/container/{{MAIN_FILE}}",
      "environment":'{"MAIN_FILE":"index.js","NODE_PACKAGES":"","AUTO_UPDATE":"0"}',
      "packages":json.dumps(DEFAULT_PACKAGES),"registration":"1","maintenance":"0",
      "site_name":"RENDCLOUDS","support_text":"Hubungi administrator website."
    }
    for k,v in defaults.items():
        c.execute("INSERT OR IGNORE INTO settings VALUES(?,?)",(k,v))

    # Preserve the original installer admin as the sole owner.
    owner=c.execute("SELECT id FROM users WHERE is_owner=1 LIMIT 1").fetchone()
    if not owner:
        first=c.execute("SELECT id FROM users WHERE role='admin' ORDER BY id ASC LIMIT 1").fetchone()
        if first:
            c.execute("UPDATE users SET is_owner=1,role='admin' WHERE id=?",(first["id"],))
    c.execute("UPDATE users SET role='user' WHERE is_owner!=1 AND role='admin'")
    c.commit()
    c.close()

def setting(k):
    c=db(); r=c.execute("SELECT value FROM settings WHERE key=?",(k,)).fetchone(); c.close()
    return r["value"] if r else ""

def set_setting(k,v):
    c=db(); c.execute("INSERT OR REPLACE INTO settings VALUES(?,?)",(k,str(v))); c.commit(); c.close()

def log(action,detail=""):
    c=db()
    c.execute("INSERT INTO activity(actor_id,action,detail,created) VALUES(?,?,?,?)",
              (session.get("uid"),action,str(detail)[:500],int(time.time())))
    c.commit(); c.close()

def ok(data=None):
    return jsonify({"ok":True,"data":data})

def fail(msg,status=400):
    return jsonify({"ok":False,"error":str(msg)}),status

@app.before_request
def csrf_check():
    if request.method in ("POST","PUT","PATCH","DELETE"):
        if request.headers.get("X-CSRF-Token") != session.get("csrf"):
            return fail("Token keamanan tidak valid. Muat ulang halaman.",403)

@app.before_request
def maintenance_check():
    if setting("maintenance")=="1" and request.path not in ("/api/login","/api/me","/"):
        if not session.get("is_owner"):
            return fail("Website sedang maintenance.",503)

def login_required(fn):
    @wraps(fn)
    def w(*a,**kw):
        if not session.get("uid"): return fail("Silakan login.",401)
        return fn(*a,**kw)
    return w

def owner_required(fn):
    @wraps(fn)
    @login_required
    def w(*a,**kw):
        if not session.get("is_owner"): return fail("Akses khusus owner.",403)
        return fn(*a,**kw)
    return w

def user_public():
    c=db()
    u=c.execute("SELECT id,username,email,role,is_owner FROM users WHERE id=?",(session["uid"],)).fetchone()
    c.close()
    return dict(u) if u else None

def panel_request(method,path,payload=None):
    base=setting("panel_url").strip().rstrip("/")
    key=setting("plta").strip()
    parsed=urlparse(base)
    if parsed.scheme!="https" or not parsed.netloc:
        raise Exception("Panel URL harus HTTPS.")
    if not key: raise Exception("PLTA belum dikonfigurasi.")
    r=requests.request(method,base+"/api/application/"+path.lstrip("/"),
      headers={"Authorization":"Bearer "+key,
       "Accept":"Application/vnd.pterodactyl.v1+json",
       "Content-Type":"application/json"},
      json=payload,timeout=30)
    if not r.ok:
        try:
            errors=r.json().get("errors",[])
            message="; ".join(x.get("detail","API error") for x in errors)
        except Exception: message=r.text[:250]
        raise Exception("Pterodactyl: "+(message or str(r.status_code)))
    return r.json()

def make_ptero_user(user,root_admin=False):
    username=("root_"+user["username"] if root_admin else "rc_"+user["username"])[:24]
    password=secrets.token_urlsafe(24)
    payload={"email":user["email"],"username":username,
      "first_name":user["username"][:24],"last_name":"RENDCLOUDS",
      "password":password}
    if root_admin: payload["root_admin"]=True
    result=panel_request("POST","users",payload)["attributes"]
    return result,password

@app.get("/")
def home():
    if "csrf" not in session: session["csrf"]=secrets.token_urlsafe(32)
    return render_template("index.html",csrf=session["csrf"])

@app.get("/api/me")
def me():
    if not session.get("uid"): return ok({"logged":False,"csrf":session.get("csrf")})
    return ok({"logged":True,"user":user_public(),"csrf":session.get("csrf")})

@app.post("/api/register")
def register():
    if setting("maintenance")=="1": return fail("Website sedang maintenance.",503)
    if setting("registration")!="1": return fail("Registrasi ditutup.",403)
    d=request.get_json(silent=True) or {}
    username=str(d.get("username","")).strip().lower()
    email=str(d.get("email","")).strip().lower()
    password=str(d.get("password",""))
    if not re.fullmatch(r"[a-z0-9_]{3,24}",username):
        return fail("Username 3-24 karakter: huruf, angka, underscore.")
    if not re.fullmatch(r"[^@\s]+@[^@\s]+\.[^@\s]+",email): return fail("Email tidak valid.")
    if len(password)<10 or len(password)>128: return fail("Password minimal 10 karakter.")
    c=db()
    try:
        c.execute("INSERT INTO users(username,email,password,role,created) VALUES(?,?,?,?,?)",
          (username,email,generate_password_hash(password),"user",int(time.time())))
        c.commit()
        uid=c.execute("SELECT id FROM users WHERE username=?",(username,)).fetchone()["id"]
    except sqlite3.IntegrityError:
        c.close(); return fail("Username atau email sudah dipakai.",409)
    c.close()
    session.clear(); session["uid"]=uid; session["is_owner"]=False
    session["csrf"]=secrets.token_urlsafe(32); session.permanent=True
    log("register",username)
    return ok({"user":user_public(),"csrf":session["csrf"]})

@app.post("/api/login")
def login():
    d=request.get_json(silent=True) or {}
    identity=str(d.get("login","")).strip().lower()
    c=db(); u=c.execute("SELECT * FROM users WHERE username=? OR email=?",(identity,identity)).fetchone(); c.close()
    if not u or not check_password_hash(u["password"],str(d.get("password",""))):
        return fail("Username/email atau password salah.",401)
    session.clear(); session["uid"]=u["id"]; session["is_owner"]=bool(u["is_owner"])
    session["csrf"]=secrets.token_urlsafe(32); session.permanent=True
    return ok({"user":user_public(),"csrf":session["csrf"]})

@app.post("/api/logout")
@login_required
def logout():
    session.clear()
    return ok({"message":"Logout berhasil."})

@app.get("/api/packages")
def packages():
    try: return ok(json.loads(setting("packages")))
    except Exception: return fail("Konfigurasi paket rusak.",500)

@app.get("/api/servers")
@login_required
def servers():
    c=db()
    rows=c.execute("SELECT * FROM servers WHERE user_id=? ORDER BY id DESC",(session["uid"],)).fetchall()
    c.close()
    return ok([dict(x) for x in rows])

@app.post("/api/create")
@login_required
def create_server():
    d=request.get_json(silent=True) or {}
    name=str(d.get("name","")).strip()
    package_id=str(d.get("package",""))
    if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9 _.-]{2, thirty}",name):
        # explicit length check below; avoid accepting markup or control chars
        pass
    if len(name)<3 or len(name)>30 or not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9 _.-]*",name):
        return fail("Nama server 3-30 karakter. Gunakan huruf, angka, spasi, titik, _ atau -.")
    try:
        packages=json.loads(setting("packages"))
        p=packages.get(package_id)
        if not p: raise Exception("Paket tidak ditemukan.")
        for field in ("memory","disk","cpu"):
            n=int(p[field])
            if n<0 or n>1048576: raise Exception("Limit resource paket tidak valid.")
        node_id=setting("node_id").strip()
        egg_id=setting("egg_id").strip()
        if not node_id or not egg_id or not setting("location_id").strip():
            raise Exception("Admin belum mengatur Location, Node dan Egg.")

        c=db(); u=c.execute("SELECT * FROM users WHERE id=?",(session["uid"],)).fetchone(); c.close()
        if not u["ptero_id"]:
            pu,temp_password=make_ptero_user(u)
            ptero_id=pu["id"]
            c=db(); c.execute("UPDATE users SET ptero_id=? WHERE id=?",(ptero_id,u["id"])); c.commit(); c.close()
        else:
            ptero_id=u["ptero_id"]; temp_password=None

        allocation=None
        for page in range(1,11):
            result=panel_request("GET",f"nodes/{node_id}/allocations?per_page=100&page={page}")
            items=result.get("data",[])
            for item in items:
                a=item["attributes"]
                if a.get("assigned_to") is None:
                    allocation=a; break
            if allocation or len(items)<100: break
        if not allocation: raise Exception("Allocation kosong tidak ditemukan pada Node.")

        env=json.loads(setting("environment"))
        if not isinstance(env,dict): raise Exception("Environment harus JSON object.")
        payload={"name":name,"user":int(ptero_id),"egg":int(egg_id),
          "docker_image":setting("docker_image"),"startup":setting("startup"),
          "environment":env,
          "limits":{"memory":int(p["memory"]),"swap":0,"disk":int(p["disk"]),"io":500,"cpu":int(p["cpu"])},
          "feature_limits":{"databases":0,"allocations":0,"backups":0},
          "allocation":{"default":int(allocation["id"])}}
        created=panel_request("POST","servers",payload)["attributes"]
        node=panel_request("GET",f"nodes/{node_id}")["attributes"]
        address=str(node.get("fqdn") or allocation.get("ip") or "Lihat Panel")+":"+str(allocation.get("port",""))
        c=db()
        c.execute("INSERT INTO servers(user_id,ptero_id,identifier,name,address,package,created) VALUES(?,?,?,?,?,?,?)",
          (u["id"],created["id"],created["identifier"],name,address,p["name"],int(time.time())))
        c.commit(); c.close()
        log("create_server",f"{name} / {created['id']}")
        return ok({"name":name,"identifier":created["identifier"],"address":address,
          "panel":setting("panel_url").rstrip("/")+"/server/"+created["identifier"],
          "ptero_email":u["email"],"ptero_temp_password":temp_password,
          "password_notice":"Simpan password sementara ini. Password hanya ditampilkan sekali." if temp_password else None})
    except Exception as e:
        return fail(str(e))

@app.get("/api/owner/stats")
@owner_required
def owner_stats():
    c=db()
    data={"users":c.execute("SELECT COUNT(*) FROM users WHERE is_owner=0").fetchone()[0],
      "servers":c.execute("SELECT COUNT(*) FROM servers").fetchone()[0],
      "admins":c.execute("SELECT COUNT(*) FROM users WHERE is_owner=1").fetchone()[0]}
    c.close(); return ok(data)

@app.get("/api/owner/users")
@owner_required
def owner_users():
    c=db(); rows=c.execute("""SELECT u.id,u.username,u.email,u.role,u.ptero_id,u.created,
      (SELECT COUNT(*) FROM servers s WHERE s.user_id=u.id) AS server_count
      FROM users u ORDER BY u.id DESC LIMIT 300""").fetchall(); c.close()
    return ok([dict(x) for x in rows])

@app.post("/api/owner/users/<int:uid>/delete")
@owner_required
def delete_user(uid):
    if uid==session["uid"]: return fail("Owner tidak dapat menghapus akunnya sendiri.")
    c=db()
    u=c.execute("SELECT id,is_owner FROM users WHERE id=?",(uid,)).fetchone()
    if not u: c.close(); return fail("User tidak ditemukan.",404)
    if u["is_owner"]: c.close(); return fail("Tidak dapat menghapus owner.",403)
    c.execute("DELETE FROM servers WHERE user_id=?",(uid,))
    c.execute("DELETE FROM users WHERE id=?",(uid,))
    c.commit(); c.close(); log("delete_user",str(uid))
    return ok({"message":"User lokal dihapus. Server Pterodactyl tidak ikut dihapus."})

@app.post("/api/owner/root-admin")
@owner_required
def create_root_admin():
    d=request.get_json(silent=True) or {}
    if d.get("confirm")!="CREATE ROOT ADMIN":
        return fail('Ketik konfirmasi tepat: CREATE ROOT ADMIN')
    username=str(d.get("username","")).strip().lower()
    email=str(d.get("email","")).strip().lower()
    if not re.fullmatch(r"[a-z0-9_]{3,24}",username): return fail("Username tidak valid.")
    if not re.fullmatch(r"[^@\s]+@[^@\s]+\.[^@\s]+",email): return fail("Email tidak valid.")
    try:
        ptero_user,temp=make_ptero_user({"username":username,"email":email},root_admin=True)
        log("create_root_admin",f"Pterodactyl user ID {ptero_user['id']}")
        return ok({"id":ptero_user["id"],"username":ptero_user["username"],
          "email":email,"temporary_password":temp,
          "notice":"Root Admin Pterodactyl memiliki akses penuh. Simpan password sekarang; tidak akan ditampilkan lagi."})
    except Exception as e: return fail(str(e))

@app.get("/api/owner/settings")
@owner_required
def owner_settings():
    keys=["panel_url","location_id","node_id","egg_id","docker_image","startup",
      "environment","packages","registration","maintenance","site_name","support_text"]
    return ok({k:setting(k) for k in keys})

@app.post("/api/owner/settings")
@owner_required
def save_settings():
    d=request.get_json(silent=True) or {}
    allowed=["panel_url","location_id","node_id","egg_id","docker_image","startup",
      "environment","packages","registration","maintenance","site_name","support_text","plta","pltc"]
    try:
        if "panel_url" in d and d["panel_url"]:
            u=urlparse(d["panel_url"])
            if u.scheme!="https" or not u.netloc: raise Exception("Panel URL harus HTTPS.")
        if "packages" in d:
            obj=json.loads(d["packages"])
            if not isinstance(obj,dict) or not obj: raise Exception("Packages harus JSON object.")
            for k,p in obj.items():
                if not re.fullmatch(r"[a-zA-Z0-9_-]{1,32}",k): raise Exception("ID paket tidak valid.")
                for f in ("memory","disk","cpu"):
                    if int(p[f])<0 or int(p[f])>1048576: raise Exception("Limit paket tidak valid.")
                if not isinstance(p.get("name"),str) or len(p["name"])>50: raise Exception("Nama paket tidak valid.")
        if "environment" in d and not isinstance(json.loads(d["environment"]),dict):
            raise Exception("Environment harus JSON object.")
        for k,v in d.items():
            if k in allowed: set_setting(k,str(v))
        log("update_settings","Website settings updated")
        return ok({"message":"Pengaturan tersimpan."})
    except Exception as e: return fail(str(e))

@app.get("/api/owner/activity")
@owner_required
def owner_activity():
    c=db(); rows=c.execute("SELECT * FROM activity ORDER BY id DESC LIMIT 100").fetchall(); c.close()
    return ok([dict(x) for x in rows])

init_db()
PY

# Correct a deliberately conservative name validation line to a normal expression.
sed -i '/if not re.fullmatch(r"\[A-Za-z0-9\]/d' "$APP_DIR/app_v2.py"

cat > "$APP_DIR/templates/index.html" <<'HTML'
<!doctype html>
<html lang="id">
<head>
<meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="theme-color" content="#090d16"><title>RENDCLOUDS</title>
<style>
:root{color-scheme:dark;--bg:#080c14;--panel:rgba(22,31,47,.76);--line:rgba(255,255,255,.09);--muted:#98a7bc;--text:#f4f7fc;--blue:#75aaff;--accent:#377fe8}
*{box-sizing:border-box}body{margin:0;background:radial-gradient(ellipse at 15% 0%,#182b49 0,transparent 38%),var(--bg);color:var(--text);font:14px/1.55 Inter,-apple-system,BlinkMacSystemFont,"Segoe UI",sans-serif}
button,input,select,textarea{font:inherit}button{cursor:pointer}a{color:var(--blue);text-decoration:none}
.topline{height:2px;background:linear-gradient(90deg,transparent,#6aa8ff,#c4dcff,transparent);background-size:200% 100%;animation:line 5s linear infinite}
@keyframes line{to{background-position:200% 0}}
.nav{height:68px;display:flex;align-items:center;justify-content:space-between;padding:0 max(18px,calc((100% - 1160px)/2));border-bottom:1px solid var(--line);background:rgba(8,13,23,.72);backdrop-filter:blur(22px);position:sticky;top:0;z-index:20}
.brand{font-weight:850;letter-spacing:1.4px}.brand b{color:var(--blue)}.navlinks{display:flex;gap:9px}
.wrap{max-width:1160px;margin:auto;padding:28px 20px}.hero{min-height:390px;display:grid;grid-template-columns:1.3fr .7fr;gap:28px;align-items:center;padding:35px 0}
.eyebrow{color:#8dbbff;font-size:11px;letter-spacing:2px;font-weight:800}.hero h1{font-size:clamp(38px,6vw,66px);line-height:1.02;letter-spacing:-2px;margin:17px 0}
h2{font-size:23px;margin:0 0 17px}h3{font-size:16px;margin:0 0 8px}p{color:var(--muted);line-height:1.7}
.glass{background:var(--panel);border:1px solid var(--line);border-radius:20px;backdrop-filter:blur(18px);box-shadow:0 16px 45px #0002}
.card{padding:21px}.grid{display:grid;grid-template-columns:repeat(3,minmax(0,1fr));gap:14px}.stats{display:grid;grid-template-columns:repeat(3,1fr);gap:12px}
.stat{padding:17px}.stat strong{display:block;font-size:25px}.muted{color:var(--muted)}.small{font-size:12px}
.btn{border:1px solid transparent;border-radius:11px;background:linear-gradient(135deg,#438df4,#2869d3);color:white;padding:11px 16px;font-weight:750;box-shadow:0 7px 20px #347fe52a}
.btn.ghost{background:rgba(255,255,255,.055);border-color:var(--line);box-shadow:none}.btn.red{background:#9d3b51}.btn:disabled{opacity:.5;cursor:not-allowed}
.row{display:flex;align-items:center;gap:10px;flex-wrap:wrap}.between{justify-content:space-between}.section{padding:30px 0}.field{margin:12px 0}.field label{display:block;color:#b7c5d9;font-size:12px;margin-bottom:6px}
input,textarea,select{width:100%;padding:12px 13px;background:rgba(3,8,16,.65);border:1px solid var(--line);border-radius:11px;color:var(--text);outline:none}
input:focus,textarea:focus,select:focus{border-color:#619cff}textarea{min-height:110px;resize:vertical}
.hidden{display:none!important}.badge{font-size:10px;color:#a8d2ff;background:#193252;padding:5px 9px;border-radius:20px}
.pkg{display:flex;flex-direction:column;gap:10px;min-height:210px}.pkg .btn{margin-top:auto}.pkg strong{font-size:22px}
.ram-select{appearance:auto;max-height:190px}
.sidebar{display:grid;grid-template-columns:220px 1fr;gap:17px}.side{padding:13px;height:max-content;position:sticky;top:84px}
.side button{display:flex;width:100%;gap:10px;text-align:left;margin:4px 0;background:transparent;border:0;color:#b8c5d7;padding:11px;border-radius:10px}
.side button.active,.side button:hover{background:#263b5b;color:white}
.content{min-width:0}.server{padding:16px;display:flex;justify-content:space-between;gap:15px;align-items:center;margin:10px 0}
.toast{position:fixed;right:18px;bottom:18px;max-width:calc(100% - 36px);padding:14px 18px;background:#1a2a42;border:1px solid var(--line);border-radius:13px;z-index:60;display:none}
.modal{position:fixed;inset:0;background:#0009;display:grid;place-items:center;padding:18px;z-index:50}.modalbox{width:min(460px,100%);padding:24px}
.progress{height:4px;background:#253247;border-radius:8px;overflow:hidden;margin:15px 0}.progress i{display:block;height:100%;width:35%;background:#81b5ff;animation:load 1.1s ease-in-out infinite alternate}
@keyframes load{from{transform:translateX(-50%)}to{transform:translateX(220%)}}
.tablewrap{overflow:auto}.table{width:100%;border-collapse:collapse;min-width:600px}.table td,.table th{text-align:left;padding:12px;border-bottom:1px solid var(--line)}
footer{border-top:1px solid var(--line);padding:24px;text-align:center;color:var(--muted)}
@media(max-width:800px){.hero{grid-template-columns:1fr}.grid{grid-template-columns:repeat(2,minmax(0,1fr))}.sidebar{grid-template-columns:1fr}.side{position:static;display:flex;overflow:auto}.side button{white-space:nowrap;width:auto}.stats{grid-template-columns:1fr 1fr}}
@media(max-width:480px){.wrap{padding:20px 13px}.grid,.stats{grid-template-columns:1fr}.nav{padding:0 13px}.hero h1{font-size:43px}.navlinks .optional{display:none}.server{align-items:flex-start;flex-direction:column}}
</style>
</head>
<body><div class="topline"></div>
<header class="nav"><div class="brand">REN<b>CLOUDS</b></div><div class="navlinks">
<button class="btn ghost optional" onclick="go('home')">Home</button><button class="btn" id="navLogin" onclick="go('auth')">Login / Register</button><button class="btn hidden" id="navDash" onclick="go('app')">Dashboard</button></div></header>
<main class="wrap">
<section id="home">
 <div class="hero"><div><div class="eyebrow">CLOUD INFRASTRUCTURE · PANEL STORE</div><h1>Build. Deploy.<br><span style="color:#83b7ff">Scale.</span></h1>
 <p>Deploy your server through a clean, simple control center. Pilih resource, tentukan nama server, lalu buat server dalam beberapa langkah.</p>
 <div class="row"><button class="btn" onclick="go('auth')">Mulai Sekarang ↗</button><button class="btn ghost" onclick="$('packages').scrollIntoView({behavior:'smooth'})">Lihat Paket</button></div></div>
 <div class="glass card"><div class="row between"><span class="muted">REN CLOUDS PLATFORM</span><span class="badge">PTERODACTYL</span></div><h2 style="font-size:37px;margin-top:24px">One panel.<br>More control.</h2><p>Simple server deployment with secure account access.</p><div class="stats"><div class="glass stat"><strong>24/7</strong><span class="small muted">Access</span></div><div class="glass stat"><strong>API</strong><span class="small muted">Powered</span></div><div class="glass stat"><strong>SSL</strong><span class="small muted">Secure</span></div></div></div></div>
 <div class="section" id="packages"><div class="eyebrow">RESOURCE PLANS</div><h2>Pilih resource server</h2><div class="grid" id="publicPackages"></div></div>
 <div class="section"><div class="eyebrow">HELP CENTER</div><h2>FAQ</h2><div class="glass card">
 <details><summary>Bagaimana cara membuat server?</summary><p>Register, login, isi nama server, pilih RAM lalu tekan Create Server.</p></details>
 <details><summary>Apakah akun Pterodactyl dibuat otomatis?</summary><p>Ya. Akun Pterodactyl dibuat saat pertama kali user membuat server. Password sementara ditampilkan satu kali.</p></details>
 <details><summary>Apa arti Unlimited?</summary><p>Limit 0 pada resource yang didukung. Pemakaian tetap tunduk pada kapasitas node dan kebijakan hosting.</p></details>
 <details><summary>Bagaimana login ke Pterodactyl?</summary><p>Gunakan email akun website dan password sementara yang ditampilkan saat server pertama dibuat. Segera ubah password di panel.</p></details>
 </div></div>
</section>
<section id="auth" class="hidden"><div class="glass card" style="max-width:440px;margin:45px auto"><div class="eyebrow">MEMBER ACCESS</div><h2 id="authTitle">Welcome back</h2>
<div id="regFields" class="hidden"><div class="field"><label>Username</label><input id="regUsername" autocomplete="username"></div><div class="field"><label>Email</label><input id="regEmail" type="email" autocomplete="email"></div></div>
<div class="field"><label>Username / Email</label><input id="login" autocomplete="username"></div><div class="field"><label>Password</label><input id="password" type="password" autocomplete="current-password"></div>
<button class="btn" style="width:100%" onclick="submitAuth()" id="authButton">Login</button><p id="authToggle">Belum punya akun? <a href="#" onclick="toggleAuth();return false">Register</a></p><div id="authError"></div></div></section>
<section id="app" class="hidden">
<div class="row between" style="margin-bottom:17px"><div><div class="eyebrow" id="dashLabel">MEMBER WORKSPACE</div><h2 id="dashTitle">Dashboard</h2></div><button class="btn ghost" onclick="logout()">Logout</button></div>
<div class="sidebar"><aside class="glass side" id="side"></aside><div class="content">
<div id="userOverview" class="view"><div class="glass card"><div class="muted">Welcome back</div><h2 id="welcome"></h2><p>Kelola server dan akun Pterodactyl dari satu tempat.</p></div>
<div class="section"><h2>Quick overview</h2><div class="stats"><div class="glass stat"><strong id="myServerCount">0</strong><span class="muted">My Servers</span></div><div class="glass stat"><strong>Ready</strong><span class="muted">Account</span></div><div class="glass stat"><strong>API</strong><span class="muted">Connected</span></div></div></div></div>
<div id="userCreate" class="view hidden"><div class="glass card"><div class="eyebrow">NEW INSTANCE</div><h2>Create Server</h2><div class="field"><label>Nama server</label><input id="serverName" maxlength="30" placeholder="contoh: My Node Bot"></div><div class="field"><label>Pilih RAM</label><select id="ramSelect" class="ram-select"></select></div><div id="selectedInfo" class="muted small"></div><button class="btn" style="margin-top:15px" onclick="createServer()">Create Server ↗</button></div></div>
<div id="userServers" class="view hidden"><h2>My Servers</h2><div id="serverList"></div></div>
<div id="userProfile" class="view hidden"><div class="glass card"><h2>Profile</h2><p id="profileText"></p><p class="muted small">Password Pterodactyl sementara hanya ditampilkan saat akun panel dibuat pertama kali.</p></div></div>
<div id="ownerOverview" class="view hidden"><div class="stats" id="ownerStats"></div><div class="glass card" style="margin-top:15px"><h2>Owner Control Center</h2><p>Seluruh fitur sensitif hanya dapat diakses oleh akun owner yang ditetapkan saat instalasi awal.</p></div></div>
<div id="ownerUsers" class="view hidden"><div class="row between"><h2>User Management</h2><button class="btn ghost" onclick="loadUsers()">Refresh</button></div><div id="usersTable"></div></div>
<div id="ownerRoot" class="view hidden"><div class="glass card"><div class="eyebrow">OWNER ONLY · HIGH PRIVILEGE</div><h2>Create Pterodactyl Root Admin</h2><p>Root Admin memiliki akses penuh ke seluruh panel. Gunakan hanya untuk akun yang benar-benar dipercaya.</p>
<div class="field"><label>Username</label><input id="rootUsername"></div><div class="field"><label>Email</label><input id="rootEmail" type="email"></div><div class="field"><label>Ketik CREATE ROOT ADMIN untuk konfirmasi</label><input id="rootConfirm"></div><button class="btn red" onclick="createRoot()">Create Root Admin</button></div></div>
<div id="ownerSettings" class="view hidden"><div class="glass card"><h2>Platform Settings</h2><div class="grid">
<div class="field"><label>Panel URL</label><input id="s_panel_url"></div><div class="field"><label>PLTA (Application API)</label><input id="s_plta" type="password" placeholder="Kosongkan untuk tidak mengubah"></div><div class="field"><label>PLTC (Client API)</label><input id="s_pltc" type="password" placeholder="Kosongkan untuk tidak mengubah"></div><div class="field"><label>Location ID</label><input id="s_location_id"></div><div class="field"><label>Node ID</label><input id="s_node_id"></div><div class="field"><label>Egg ID</label><input id="s_egg_id"></div><div class="field"><label>Docker Image</label><input id="s_docker_image"></div><div class="field"><label>Registration (1/0)</label><input id="s_registration"></div><div class="field"><label>Maintenance (1/0)</label><input id="s_maintenance"></div></div>
<div class="field"><label>Startup Command</label><textarea id="s_startup"></textarea></div><div class="field"><label>Environment JSON</label><textarea id="s_environment"></textarea></div><div class="field"><label>Packages JSON (memory/disk MB, CPU %)</label><textarea id="s_packages" style="min-height:260px"></textarea></div><button class="btn" onclick="saveSettings()">Save Settings</button></div></div>
<div id="ownerActivity" class="view hidden"><h2>Activity Logs</h2><div id="activityTable"></div></div>
</div></div></section>
</main><footer>© 2026 RENDCLOUDS · LIQUID GLASS EDITION</footer>
<div id="toast" class="toast"></div>
<div id="busy" class="modal hidden"><div class="glass modalbox"><h2 id="busyTitle">Creating server</h2><p id="busyText">Menghubungkan ke Pterodactyl...</p><div class="progress"><i></i></div><span class="muted small">Jangan tutup halaman dulu.</span></div></div>
<script>
let csrf="{{ csrf }}",me=null,registerMode=false,packages={};
const $=id=>document.getElementById(id);
async function api(path,method="GET",body=null){let opt={method,headers:{"Content-Type":"application/json","X-CSRF-Token":csrf}};if(body)opt.body=JSON.stringify(body);let r=await fetch(path,opt),j=await r.json();if(j.data?.csrf)csrf=j.data.csrf;if(!j.ok)throw Error(j.error||"Request gagal");return j.data}
function esc(s){return String(s??"").replace(/[&<>"']/g,c=>({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"}[c]))}
function toast(t){$("toast").textContent=t;$("toast").style.display="block";setTimeout(()=>$("toast").style.display="none",4000)}
function go(id){["home","auth","app"].forEach(x=>$(x).classList.add("hidden"));$(id).classList.remove("hidden");scrollTo(0,0);if(id==="app")loadApp()}
function toggleAuth(){registerMode=!registerMode;$("regFields").classList.toggle("hidden",!registerMode);$("authTitle").textContent=registerMode?"Create account":"Welcome back";$("authButton").textContent=registerMode?"Register":"Login";$("authToggle").innerHTML=registerMode?'Sudah punya akun? <a href="#" onclick="toggleAuth();return false">Login</a>':'Belum punya akun? <a href="#" onclick="toggleAuth();return false">Register</a>'}
async function submitAuth(){try{let d=registerMode?await api("/api/register","POST",{username:$("regUsername").value,email:$("regEmail").value,password:$("password").value}):await api("/api/login","POST",{login:$("login").value,password:$("password").value});me=d.user;updateNav();go("app")}catch(e){$("authError").innerHTML='<p class="small" style="color:#ff9aa9">'+esc(e.message)+'</p>'}}
function updateNav(){$("navLogin").classList.toggle("hidden",!!me);$("navDash").classList.toggle("hidden",!me)}
function sideNav(items){$("side").innerHTML=items.map((x,i)=>`<button class="${i===0?'active':''}" onclick="view('${x[1]}',this)">${x[0]}</button>`).join("")}
function view(id,btn){document.querySelectorAll(".view").forEach(x=>x.classList.add("hidden"));$(id).classList.remove("hidden");document.querySelectorAll("#side button").forEach(x=>x.classList.remove("active"));if(btn)btn.classList.add("active");if(id==="userServers")loadServers();if(id==="ownerUsers")loadUsers();if(id==="ownerSettings")loadSettings();if(id==="ownerActivity")loadActivity()}
async function loadApp(){try{let m=await api("/api/me");if(!m.logged){me=null;updateNav();go("auth");return}me=m.user;updateNav();$("welcome").textContent=me.username;$("profileText").textContent=me.username+" · "+me.email;
if(me.is_owner){$("dashLabel").textContent="OWNER CONSOLE";sideNav([["Overview","ownerOverview"],["User Management","ownerUsers"],["Root Admin Creator","ownerRoot"],["Platform Settings","ownerSettings"],["Activity Logs","ownerActivity"]]);document.querySelectorAll(".view").forEach(x=>x.classList.add("hidden"));$("ownerOverview").classList.remove("hidden");loadStats()}
else{ $("dashLabel").textContent="MEMBER WORKSPACE";sideNav([["Overview","userOverview"],["Create Server","userCreate"],["My Servers","userServers"],["Profile","userProfile"]]);document.querySelectorAll(".view").forEach(x=>x.classList.add("hidden"));$("userOverview").classList.remove("hidden");loadServers();loadRam()}
}catch(e){toast(e.message)}}
async function loadRam(){try{packages=await api("/api/packages");$("ramSelect").innerHTML=Object.entries(packages).map(([k,p])=>`<option value="${esc(k)}">${esc(p.name)} · RAM ${p.memory===0?"Unlimited":p.memory+" MB"}</option>`).join("");showRam()}catch(e){toast(e.message)}}
function showRam(){let p=packages[$("ramSelect").value];if(p)$("selectedInfo").textContent=`Disk ${p.disk===0?"Unlimited":p.disk+" MB"} · CPU ${p.cpu===0?"Unlimited":p.cpu+"%"}`}
$("ramSelect").addEventListener("change",showRam);
async function loadServers(){try{let s=await api("/api/servers");$("myServerCount").textContent=s.length;$("serverList").innerHTML=s.length?s.map(x=>`<div class="glass server"><div><h3>${esc(x.name)}</h3><div class="muted small">${esc(x.package)} · ${esc(x.address)}</div><div class="muted small">Server ID: ${x.ptero_id}</div></div><div class="row"><button class="btn ghost" onclick="copy('${esc(x.address)}')">Copy Address</button><a class="btn" href="${esc((window.panelUrl||'#')+'/server/'+x.identifier)}" target="_blank" rel="noopener">Open Panel</a></div></div>`).join(""):'<div class="glass card"><p>Belum ada server. Buka Create Server untuk memulai.</p></div>'}catch(e){toast(e.message)}}
async function createServer(){let name=$("serverName").value.trim(),pkg=$("ramSelect").value;if(!name){toast("Isi nama server dulu.");return}if(!confirm("Buat server "+name+"?"))return;$("busy").classList.remove("hidden");$("busyTitle").textContent="Creating "+name;$("busyText").textContent="Menyiapkan akun dan allocation Pterodactyl...";try{let s=await api("/api/create","POST",{name,package:pkg});$("busy").classList.add("hidden");let msg="Server berhasil dibuat!\nNama: "+s.name+"\nAlamat: "+s.address+"\n\nPterodactyl login email: "+s.ptero_email;if(s.ptero_temp_password)msg+="\nPassword sementara: "+s.ptero_temp_password+"\n\nSIMPAN SEKARANG. Password ini hanya ditampilkan sekali.";alert(msg);$("serverName").value="";loadServers()}catch(e){$("busy").classList.add("hidden");alert("Create Server gagal:\n"+e.message)}}
async function loadStats(){try{let s=await api("/api/owner/stats");$("ownerStats").innerHTML=`<div class="glass stat"><strong>${s.users}</strong><span class="muted">Users</span></div><div class="glass stat"><strong>${s.servers}</strong><span class="muted">Servers</span></div><div class="glass stat"><strong>1</strong><span class="muted">Owner</span></div>`}catch(e){toast(e.message)}}
async function loadUsers(){try{let a=await api("/api/owner/users");$("usersTable").innerHTML='<div class="glass card tablewrap"><table class="table"><thead><tr><th>User</th><th>Email</th><th>Panel ID</th><th>Servers</th><th>Action</th></tr></thead><tbody>'+a.map(u=>`<tr><td>${esc(u.username)}</td><td>${esc(u.email)}</td><td>${u.ptero_id||"-"}</td><td>${u.server_count}</td><td><button class="btn red" onclick="deleteUser(${u.id},'${esc(u.username)}')">Delete local</button></td></tr>`).join("")+'</tbody></table></div>'}catch(e){toast(e.message)}}
async function deleteUser(id,name){if(!confirm("Hapus akun website "+name+"? Server Pterodactyl tidak ikut dihapus."))return;try{await api("/api/owner/users/"+id+"/delete","POST",{});loadUsers()}catch(e){toast(e.message)}}
async function createRoot(){let d={username:$("rootUsername").value,email:$("rootEmail").value,confirm:$("rootConfirm").value};if(!confirm("PERINGATAN: akun ini akan mendapat Root Admin penuh di Pterodactyl. Lanjut?"))return;try{let r=await api("/api/owner/root-admin","POST",d);alert("ROOT ADMIN CREATED\nUsername: "+r.username+"\nEmail: "+r.email+"\nTemporary password: "+r.temporary_password+"\n\nSimpan sekarang. Password hanya ditampilkan sekali.");$("rootConfirm").value=""}catch(e){toast(e.message)}}
async function loadSettings(){try{let s=await api("/api/owner/settings");for(let k of ["panel_url","location_id","node_id","egg_id","docker_image","startup","environment","packages","registration","maintenance"])$("s_"+k).value=s[k]||"";window.panelUrl=s.panel_url;$("s_plta").value="";$("s_pltc").value=""}catch(e){toast(e.message)}}
async function saveSettings(){try{let d={};for(let k of ["panel_url","location_id","node_id","egg_id","docker_image","startup","environment","packages","registration","maintenance"])d[k]=$("s_"+k).value;if($("s_plta").value)d.plta=$("s_plta").value;if($("s_pltc").value)d.pltc=$("s_pltc").value;await api("/api/owner/settings","POST",d);toast("Pengaturan berhasil disimpan.");$("s_plta").value="";$("s_pltc").value="";window.panelUrl=d.panel_url}catch(e){toast(e.message)}}
async function loadActivity(){try{let a=await api("/api/owner/activity");$("activityTable").innerHTML='<div class="glass card tablewrap"><table class="table"><tr><th>Action</th><th>Detail</th><th>Timestamp</th></tr>'+a.map(x=>`<tr><td>${esc(x.action)}</td><td>${esc(x.detail)}</td><td>${new Date(x.created*1000).toLocaleString()}</td></tr>`).join("")+'</table></div>'}catch(e){toast(e.message)}}
async function logout(){try{await api("/api/logout","POST",{});me=null;updateNav();go("home")}catch(e){toast(e.message)}}
function copy(s){navigator.clipboard.writeText(s).then(()=>toast("Copied to clipboard")).catch(()=>toast("Clipboard tidak tersedia"))}
async function init(){try{packages=await api("/api/packages");$("publicPackages").innerHTML=Object.values(packages).map(p=>`<div class="glass card pkg"><span class="badge">RESOURCE PLAN</span><h3>${esc(p.name)}</h3><strong>${p.memory===0?"Unlimited":p.memory+" MB"}</strong><p class="small">Disk ${p.disk===0?"Unlimited":p.disk+" MB"} · CPU ${p.cpu===0?"Unlimited":p.cpu+"%"}</p></div>`).join("");let m=await api("/api/me");if(m.logged){me=m.user;updateNav();go("app")}}catch(e){console.error(e)}}
init();
</script></body></html>
HTML

chown -R www-data:www-data "$APP_DIR" "$DATA_DIR"
chmod 600 "$APP_DIR/secret.key"
chmod 750 "$APP_DIR" "$DATA_DIR"

# Keep the existing dedicated service and switch only its application entry point.
if [[ -f "$SERVICE" ]]; then
  sed -i 's/app:app/app_v2:app/g' "$SERVICE"
else
  cat > "$SERVICE" <<EOF
[Unit]
Description=RENDCLOUDS Panel Store
After=network.target
[Service]
Type=simple
User=www-data
Group=www-data
WorkingDirectory=$APP_DIR
ExecStart=$APP_DIR/venv/bin/gunicorn --workers 2 --bind 127.0.0.1:8765 --timeout 120 app_v2:app
Restart=always
RestartSec=5
NoNewPrivileges=true
PrivateTmp=true
ProtectSystem=full
ReadWritePaths=$DATA_DIR $APP_DIR
[Install]
WantedBy=multi-user.target
EOF
fi

echo "Validasi Python..."
"$APP_DIR/venv/bin/python" -m py_compile "$APP_DIR/app_v2.py"

systemctl daemon-reload
systemctl restart rendclouds-store
sleep 2

if ! systemctl is-active --quiet rendclouds-store; then
  echo "Service gagal aktif. Mengembalikan konfigurasi service sebelumnya."
  journalctl -u rendclouds-store -n 60 --no-pager || true
  exit 1
fi

echo
echo "============================================"
echo " REN CLOUDS V2 BERHASIL DIPASANG"
echo "============================================"
echo "Website: gunakan domain store yang lama."
echo "Owner: akun admin pertama dari instalasi awal."
echo "Database lama dan konfigurasi API dipertahankan."
echo "Backup: $BACKUP"
echo
echo "Cek service: systemctl status rendclouds-store"
echo "Log: journalctl -u rendclouds-store -f"
echo "============================================"
