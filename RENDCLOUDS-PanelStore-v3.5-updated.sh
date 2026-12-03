
#!/usr/bin/env bash
set -Eeuo pipefail

APP="rendclouds-store"
DIR="/opt/$APP"
DATA="/var/lib/$APP"
SERVICE="/etc/systemd/system/$APP.service"
NGINX="/etc/nginx/sites-available/$APP"

if [[ $EUID -ne 0 ]]; then
  echo "Jalankan dengan sudo bash install-rendclouds.sh"
  exit 1
fi

echo "========================================="
echo "       RENDCLOUDS PANEL STORE"
echo "       Automatic Pterodactyl Store"
echo "========================================="

read -rp "Domain website (contoh: store.domain.com): " DOMAIN
read -rp "Email SSL: " EMAIL

DOMAIN="${DOMAIN,,}"
if [[ ! "$DOMAIN" =~ ^[a-z0-9.-]+\.[a-z]{2,}$ ]]; then
  echo "Domain tidak valid."
  exit 1
fi

EXISTING_INSTALL=0
if [[ -f "$DATA/store.db" && -f "$DIR/secret.key" ]]; then
  EXISTING_INSTALL=1
  echo "Instalasi REN CLOUDS terdeteksi. Mode UPDATE aman diaktifkan."
else
  if [[ -e "$NGINX" ]]; then
    echo "File Nginx sudah ada tetapi database aplikasi tidak ditemukan."
    echo "Installer dihentikan agar konfigurasi situs lain tidak tertimpa."
    exit 1
  fi
  read -rp "Username admin awal: " ADMIN_USER
fi

if [[ "$EXISTING_INSTALL" -eq 1 ]]; then
  if [[ -f "$NGINX" ]] && ! grep -Eq "server_name[[:space:]]+$DOMAIN([[:space:];]|$)" "$NGINX"; then
    echo "Domain berbeda dari konfigurasi instalasi lama."
    echo "Domain terpasang: $(awk '/server_name[[:space:]]/ {print $2; exit}' "$NGINX" | tr -d ';')"
    echo "Domain diminta   : $DOMAIN"
    echo "Installer dihentikan agar situs lama tidak salah konfigurasi."
    exit 1
  fi
  ADMIN_PASS=""
  SECRET="$(cat "$DIR/secret.key")"
else
  ADMIN_PASS="$(openssl rand -base64 18 | tr -d '/+=' | head -c 18)"
  SECRET="$(openssl rand -hex 48)"
fi

export DEBIAN_FRONTEND=noninteractive

echo "[1/7] Installing dependencies..."
apt-get update
apt-get install -y python3 python3-venv python3-pip nginx \
  certbot python3-certbot-nginx openssl curl

echo "[2/7] Preparing directories..."
mkdir -p "$DIR/templates" "$DATA"
python3 -m venv "$DIR/venv"

"$DIR/venv/bin/pip" install --upgrade pip
"$DIR/venv/bin/pip" install Flask requests gunicorn

echo "[3/7] Creating application..."

cat > "$DIR/app.py" <<'PY'
import os, json, re, sqlite3, secrets, time
from functools import wraps
from urllib.parse import urlparse
from flask import Flask, request, session, jsonify, render_template
from werkzeug.security import generate_password_hash, check_password_hash
import requests

BASE = "/var/lib/rendclouds-store"
DB = BASE + "/store.db"
SECRET = open("/opt/rendclouds-store/secret.key").read().strip()

app = Flask(__name__)
app.secret_key = SECRET
app.config.update(
    SESSION_COOKIE_HTTPONLY=True,
    SESSION_COOKIE_SAMESITE="Lax",
    PERMANENT_SESSION_LIFETIME=60 * 60 * 24 * 7
)

DEFAULT_PACKAGES = {
    "1gb": {"name":"RAM 1 GB","memory":1024,"disk":2048,"cpu":50,"price":"Custom"},
    "2gb": {"name":"RAM 2 GB","memory":2048,"disk":4096,"cpu":100,"price":"Custom"},
    "3gb": {"name":"RAM 3 GB","memory":3072,"disk":6144,"cpu":150,"price":"Custom"},
    "4gb": {"name":"RAM 4 GB","memory":4096,"disk":8192,"cpu":200,"price":"Custom"},
    "5gb": {"name":"RAM 5 GB","memory":5120,"disk":10240,"cpu":250,"price":"Custom"},
    "6gb": {"name":"RAM 6 GB","memory":6144,"disk":12288,"cpu":300,"price":"Custom"},
    "8gb": {"name":"RAM 8 GB","memory":8192,"disk":16384,"cpu":400,"price":"Custom"},
    "10gb": {"name":"RAM 10 GB","memory":10240,"disk":20480,"cpu":500,"price":"Custom"},
    "unlimited": {"name":"Unlimited","memory":0,"disk":0,"cpu":0,"price":"Custom"}
}

def db():
    c = sqlite3.connect(DB)
    c.row_factory = sqlite3.Row
    return c

def init_db():
    c = db()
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
    CREATE TABLE IF NOT EXISTS settings(
      key TEXT PRIMARY KEY,
      value TEXT NOT NULL
    );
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
    CREATE TABLE IF NOT EXISTS broadcasts(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      title TEXT NOT NULL,
      message TEXT NOT NULL,
      created_by INTEGER NOT NULL,
      created INTEGER NOT NULL
    );
    CREATE TABLE IF NOT EXISTS broadcast_reads(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      broadcast_id INTEGER NOT NULL,
      user_id INTEGER NOT NULL,
      read_at INTEGER NOT NULL,
      UNIQUE(broadcast_id,user_id)
    );
    """)
    defaults = {
      "panel_url":"",
      "plta":"",
      "pltc":"",
      "location_id":"",
      "node_id":"",
      "egg_id":"",
      "docker_image":"ghcr.io/parkervcp/yolks:nodejs_22",
      "startup":"if [[ -d .git ]] && [[ {{AUTO_UPDATE}} == 1 ]]; then git pull; fi; if [[ ! -z ${NODE_PACKAGES} ]]; then /usr/local/bin/npm install ${NODE_PACKAGES}; fi; if [[ -f /home/container/package.json ]]; then /usr/local/bin/npm install; fi; /usr/local/bin/node /home/container/{{MAIN_FILE}}",
      "environment":'{"MAIN_FILE":"index.js","NODE_PACKAGES":"","AUTO_UPDATE":"0"}',
      "packages":json.dumps(DEFAULT_PACKAGES),
      "registration":"1"
    }
    for k,v in defaults.items():
        c.execute("INSERT OR IGNORE INTO settings VALUES(?,?)",(k,v))

    if not c.execute("SELECT id FROM users WHERE role='admin'").fetchone():
        try:
            b = json.load(open("/opt/rendclouds-store/bootstrap.json"))
            c.execute(
              "INSERT INTO users(username,email,password,role,created) VALUES(?,?,?,?,?)",
              (b["username"],b["email"],generate_password_hash(b["password"]),"admin",int(time.time()))
            )
        except Exception as e:
            print("Bootstrap admin:",e)

    c.commit()
    c.close()

def setting(key):
    c=db()
    r=c.execute("SELECT value FROM settings WHERE key=?",(key,)).fetchone()
    c.close()
    return r["value"] if r else ""

def set_setting(key,value):
    c=db()
    c.execute("INSERT OR REPLACE INTO settings VALUES(?,?)",(key,str(value)))
    c.commit()
    c.close()

def response(data=None,error=None,status=200):
    return jsonify({"ok":error is None,"data":data,"error":error}),status

@app.before_request
def csrf_setup():
    if "csrf" not in session:
        session["csrf"] = secrets.token_hex(24)

@app.before_request
def csrf_check():
    if request.method in ("POST","PUT","PATCH","DELETE"):
        if request.headers.get("X-CSRF-Token") != session.get("csrf"):
            return response(error="Invalid security token. Refresh the page.",status=403)

def login_required(fn):
    @wraps(fn)
    def wrapper(*a,**kw):
        if not session.get("uid"):
            return response(error="Login required.",status=401)
        return fn(*a,**kw)
    return wrapper

def admin_required(fn):
    @wraps(fn)
    @login_required
    def wrapper(*a,**kw):
        if session.get("role") != "admin":
            return response(error="Admin access only.",status=403)
        return fn(*a,**kw)
    return wrapper

def current_user():
    c=db()
    u=c.execute("SELECT id,username,email,role FROM users WHERE id=?",
                (session["uid"],)).fetchone()
    c.close()
    return dict(u) if u else None

def panel_request(method,path,payload=None):
    base=setting("panel_url").strip().rstrip("/")
    key=setting("plta").strip()
    parsed=urlparse(base)

    if parsed.scheme != "https" or not parsed.netloc:
        raise Exception("Panel URL wajib HTTPS dan valid.")
    if not key:
        raise Exception("PLTA belum diatur admin.")

    r=requests.request(
        method,base+"/api/application/"+path.lstrip("/"),
        headers={
          "Authorization":"Bearer "+key,
          "Accept":"Application/vnd.pterodactyl.v1+json",
          "Content-Type":"application/json"
        },
        json=payload,timeout=25
    )
    if not r.ok:
        try:
            detail=r.json().get("errors",[])
            msg="; ".join(x.get("detail","API error") for x in detail)
        except Exception:
            msg=r.text[:300]
        raise Exception("Pterodactyl API: "+msg)
    return r.json()

@app.get("/")
def index():
    return render_template("index.html",csrf=session["csrf"])

@app.get("/api/me")
def me():
    if not session.get("uid"):
        return response({"logged":False})
    return response({"logged":True,"user":current_user()})

@app.post("/api/register")
def register():
    if setting("registration") != "1":
        return response(error="Registrasi sedang ditutup.",status=403)

    d=request.get_json(silent=True) or {}
    username=str(d.get("username","")).strip().lower()
    email=str(d.get("email","")).strip().lower()
    password=str(d.get("password",""))

    if not re.fullmatch(r"[a-z0-9_]{3,24}",username):
        return response(error="Username 3-24 karakter, huruf, angka, underscore.")
    if not re.fullmatch(r"[^@\s]+@[^@\s]+\.[^@\s]+",email):
        return response(error="Email tidak valid.")
    if len(password)<10 or len(password)>128:
        return response(error="Password minimal 10 karakter.")

    c=db()
    try:
        c.execute(
          "INSERT INTO users(username,email,password,created) VALUES(?,?,?,?)",
          (username,email,generate_password_hash(password),int(time.time()))
        )
        c.commit()
        uid=c.execute("SELECT id FROM users WHERE username=?",(username,)).fetchone()["id"]
    except sqlite3.IntegrityError:
        c.close()
        return response(error="Username atau email sudah digunakan.",status=409)
    c.close()

    session.clear()
    session["uid"]=uid
    session["role"]="user"
    session["csrf"]=secrets.token_hex(24)
    session.permanent=True
    return response({"user":current_user(),"csrf":session["csrf"]})

@app.post("/api/login")
def login():
    d=request.get_json(silent=True) or {}
    c=db()
    u=c.execute("SELECT * FROM users WHERE username=? OR email=?",
                (str(d.get("login","")).lower(),str(d.get("login","")).lower())).fetchone()
    c.close()
    if not u or not check_password_hash(u["password"],str(d.get("password",""))):
        return response(error="Login tidak valid.",status=401)
    session.clear()
    session["uid"]=u["id"]
    session["role"]=u["role"]
    session["csrf"]=secrets.token_hex(24)
    session.permanent=True
    return response({"user":current_user(),"csrf":session["csrf"]})

@app.post("/api/logout")
@login_required
def logout():
    session.clear()
    return response({"message":"Logged out."})

@app.get("/api/packages")
def packages():
    try:
        return response(json.loads(setting("packages")))
    except Exception:
        return response(error="Package configuration error.",status=500)

@app.get("/api/servers")
@login_required
def servers():
    c=db()
    rows=c.execute("SELECT * FROM servers WHERE user_id=? ORDER BY id DESC",
                   (session["uid"],)).fetchall()
    c.close()
    return response([dict(x) for x in rows])

@app.post("/api/create")
@login_required
def create_server():
    d=request.get_json(silent=True) or {}
    package_id=str(d.get("package",""))
    try:
        packages=json.loads(setting("packages"))
        p=packages.get(package_id)
        if not p:
            raise Exception("Paket tidak ditemukan.")

        required=["location_id","node_id","egg_id"]
        cfg={k:setting(k).strip() for k in required}
        if not all(cfg.values()):
            raise Exception("Admin belum mengatur Node, Location dan Egg.")

        c=db()
        u=c.execute("SELECT * FROM users WHERE id=?",(session["uid"],)).fetchone()
        c.close()

        ptero_id=u["ptero_id"]
        if not ptero_id:
            username="rc_"+u["username"][:18]
            pw=secrets.token_urlsafe(24)
            created=panel_request("POST","users",{
                "email":u["email"],
                "username":username,
                "first_name":u["username"][:24],
                "last_name":"Customer",
                "password":pw
            })
            ptero_id=created["attributes"]["id"]
            c=db()
            c.execute("UPDATE users SET ptero_id=? WHERE id=?",(ptero_id,u["id"]))
            c.commit()
            c.close()

        # Find an unused allocation on the selected node.
        allocation=None
        for page in range(1,11):
            result=panel_request(
              "GET",f"nodes/{cfg['node_id']}/allocations?per_page=100&page={page}"
            )
            items=result.get("data",[])
            for item in items:
                a=item["attributes"]
                if a.get("assigned_to") is None:
                    allocation=a
                    break
            if allocation or len(items)<100:
                break

        if not allocation:
            raise Exception("Tidak ada allocation kosong di Node ini.")

        env=json.loads(setting("environment"))
        if not isinstance(env,dict):
            raise Exception("Environment harus berupa JSON object.")

        name="REN-"+u["username"]+"-"+secrets.token_hex(2).upper()
        payload={
          "name":name,
          "user":int(ptero_id),
          "egg":int(cfg["egg_id"]),
          "docker_image":setting("docker_image"),
          "startup":setting("startup"),
          "environment":env,
          "limits":{
            "memory":int(p["memory"]),
            "swap":0,
            "disk":int(p["disk"]),
            "io":500,
            "cpu":int(p["cpu"])
          },
          "feature_limits":{"databases":0,"allocations":0,"backups":0},
          "allocation":{"default":int(allocation["id"])}
        }

        created=panel_request("POST","servers",payload)
        s=created["attributes"]

        # Resolve the connection hostname from the selected node.
        node=panel_request("GET",f"nodes/{cfg['node_id']}")["attributes"]
        address=str(node.get("fqdn") or allocation.get("ip") or "Check Panel")
        address+=":"+str(allocation.get("port",""))

        c=db()
        c.execute(
          """INSERT INTO servers(user_id,ptero_id,identifier,name,address,package,created)
          VALUES(?,?,?,?,?,?,?)""",
          (u["id"],s["id"],s["identifier"],name,address,p["name"],int(time.time()))
        )
        c.commit()
        c.close()

        return response({
          "name":name,
          "identifier":s["identifier"],
          "address":address,
          "panel":setting("panel_url").rstrip("/")+"/server/"+s["identifier"]
        })
    except Exception as e:
        return response(error=str(e),status=400)

@app.get("/api/admin/settings")
@admin_required
def admin_settings():
    keys=["panel_url","location_id","node_id","egg_id","docker_image",
          "startup","environment","packages","registration"]
    return response({k:setting(k) for k in keys})

@app.post("/api/admin/settings")
@admin_required
def save_settings():
    d=request.get_json(silent=True) or {}
    allowed=["panel_url","location_id","node_id","egg_id","docker_image",
             "startup","environment","packages","registration","plta","pltc"]

    try:
        if "packages" in d:
            parsed=json.loads(d["packages"])
            if not isinstance(parsed,dict) or not parsed:
                raise Exception("Packages harus berupa JSON object.")
            for key,p in parsed.items():
                if not re.fullmatch(r"[a-zA-Z0-9_-]{1,32}",key):
                    raise Exception("ID paket tidak valid.")
                for field in ("memory","disk","cpu"):
                    n=int(p[field])
                    if n<0 or n>1048576:
                        raise Exception("Limit paket tidak valid.")
        if "environment" in d:
            if not isinstance(json.loads(d["environment"]),dict):
                raise Exception("Environment harus berupa JSON object.")
        if "panel_url" in d and d["panel_url"]:
            parsed=urlparse(d["panel_url"])
            if parsed.scheme!="https" or not parsed.netloc:
                raise Exception("Panel URL harus HTTPS.")
        for k,v in d.items():
            if k in allowed:
                set_setting(k,str(v))
        return response({"message":"Settings saved."})
    except Exception as e:
        return response(error=str(e),status=400)

@app.get("/api/admin/stats")
@admin_required
def stats():
    c=db()
    result={
      "users":c.execute("SELECT COUNT(*) FROM users WHERE role='user'").fetchone()[0],
      "servers":c.execute("SELECT COUNT(*) FROM servers").fetchone()[0]
    }
    c.close()
    return response(result)

@app.get("/api/broadcasts")
@login_required
def get_broadcasts():
    c=db()
    rows=c.execute("""
      SELECT b.id,b.title,b.message,b.created,
             br.read_at
      FROM broadcasts b
      LEFT JOIN broadcast_reads br
        ON br.broadcast_id=b.id AND br.user_id=?
      ORDER BY b.id DESC
      LIMIT 100
    """,(session["uid"],)).fetchall()
    c.close()
    return response({"broadcasts":[
      {"id":r["id"],"title":r["title"],"message":r["message"],
       "created_at":time.strftime("%Y-%m-%d %H:%M",time.localtime(r["created"])),
       "is_read":bool(r["read_at"]),"read_at":r["read_at"]}
      for r in rows
    ]})

@app.post("/api/broadcasts/<int:broadcast_id>/read")
@login_required
def mark_broadcast_read(broadcast_id):
    c=db()
    exists=c.execute("SELECT id FROM broadcasts WHERE id=?",(broadcast_id,)).fetchone()
    if not exists:
        c.close()
        return response(error="Pesan tidak ditemukan.",status=404)
    c.execute("""
      INSERT INTO broadcast_reads(broadcast_id,user_id,read_at)
      VALUES(?,?,?)
      ON CONFLICT(broadcast_id,user_id) DO UPDATE SET read_at=excluded.read_at
    """,(broadcast_id,session["uid"],int(time.time())))
    c.commit()
    c.close()
    return response({"message":"Pesan ditandai sudah dibaca."})

@app.post("/api/admin/broadcast")
@admin_required
def create_broadcast():
    d=request.get_json(silent=True) or {}
    title=str(d.get("title","")).strip()
    message=str(d.get("message","")).strip()
    if not title or len(title)>120:
        return response(error="Judul wajib diisi (maksimal 120 karakter).",status=400)
    if not message or len(message)>5000:
        return response(error="Isi pesan wajib diisi (maksimal 5000 karakter).",status=400)
    c=db()
    cur=c.execute(
      "INSERT INTO broadcasts(title,message,created_by,created) VALUES(?,?,?,?)",
      (title,message,session["uid"],int(time.time()))
    )
    broadcast_id=cur.lastrowid
    c.commit()
    c.close()
    return response({"id":broadcast_id,"message":"Broadcast berhasil dikirim."})

@app.get("/api/admin/broadcasts")
@admin_required
def admin_broadcast_history():
    c=db()
    rows=c.execute("""
      SELECT b.id,b.title,b.message,b.created,
             u.username AS admin_name,
             (SELECT COUNT(*) FROM users WHERE role='user') AS user_count,
             (SELECT COUNT(*) FROM broadcast_reads WHERE broadcast_id=b.id) AS read_count
      FROM broadcasts b
      LEFT JOIN users u ON u.id=b.created_by
      ORDER BY b.id DESC LIMIT 50
    """).fetchall()
    c.close()
    return response({"broadcasts":[
      {"id":r["id"],"title":r["title"],"message":r["message"],
       "created_at":time.strftime("%Y-%m-%d %H:%M",time.localtime(r["created"])),
       "admin":r["admin_name"],"read_count":r["read_count"],
       "user_count":r["user_count"]}
      for r in rows
    ]})

init_db()
PY

echo "[4/7] Creating frontend..."

cat > "$DIR/templates/index.html" <<'HTML'
<!DOCTYPE html>
<html lang="id">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="theme-color" content="#090d17">
<title>RENDCLOUDS — Panel Store</title>
<script src="https://unpkg.com/lucide@latest"></script>
<style>
:root{--bg:#080c15;--card:#111827;--line:#263247;--muted:#94a3b8;--blue:#438cff;--white:#f8fafc}
*{box-sizing:border-box}body{margin:0;background:var(--bg);color:var(--white);font-family:Inter,system-ui,Arial,sans-serif}
button,input,textarea{font:inherit}button{cursor:pointer}
nav{height:70px;display:flex;align-items:center;justify-content:space-between;padding:0 max(5%,calc((100% - 1150px)/2));border-bottom:1px solid var(--line);background:#0a1020;position:sticky;top:0;z-index:10}
.logo{display:flex;gap:10px;align-items:center;font-weight:850;letter-spacing:1px}
.logo-icon{background:#19345c;color:#76b1ff;padding:10px;border-radius:12px}
.wrap{max-width:1100px;margin:auto;padding:35px 20px}
.hero{padding:65px 0 35px;display:grid;grid-template-columns:1.5fr 1fr;gap:30px;align-items:center}
h1{font-size:clamp(36px,6vw,58px);line-height:1.08;margin:15px 0}
h2{font-size:25px;margin:0 0 20px}h3{margin:0 0 12px}
p{color:var(--muted);line-height:1.7}
.eyebrow{color:#70aaff;font-size:12px;font-weight:800;letter-spacing:2px}
.btn{border:0;background:var(--blue);color:white;border-radius:10px;padding:12px 18px;font-weight:750}
.btn:hover{filter:brightness(1.15)}.btn.secondary{background:#202c40;border:1px solid var(--line)}
.btn.danger{background:#a83248}.btn.small{padding:9px 12px;font-size:13px}
.card{background:linear-gradient(145deg,#141e30,#101725);border:1px solid var(--line);border-radius:17px;padding:22px}
.grid{display:grid;grid-template-columns:repeat(3,1fr);gap:15px}
.stat{display:flex;gap:14px;align-items:center}.stat i{color:#6daaff}
.stat strong{display:block;font-size:22px}.stat span{color:var(--muted);font-size:13px}
.section{padding:38px 0}.section-head{margin-bottom:22px}
.package{display:flex;flex-direction:column;gap:12px}.package .btn{margin-top:auto}
.price{font-size:27px;font-weight:850}.muted{color:var(--muted)}
input,textarea{width:100%;padding:12px;background:#0a1220;color:white;border:1px solid #2b3a51;border-radius:9px;outline:none}
input:focus,textarea:focus{border-color:var(--blue)}
.field{margin:12px 0}.field label{display:block;font-size:13px;color:#b9c7da;margin-bottom:7px}
.hidden{display:none!important}.row{display:flex;gap:10px;align-items:center;flex-wrap:wrap}
.space{justify-content:space-between}.notice{padding:12px;border-radius:10px;background:#142b47;color:#a9ceff;margin:12px 0}
.error{background:#421d2b;color:#ffbdc8}.success{background:#14382c;color:#a8f1c9}
.server{display:flex;align-items:center;justify-content:space-between;gap:15px}
.faq details{padding:17px 0;border-bottom:1px solid var(--line);color:#e7edf7}
.faq summary{cursor:pointer;font-weight:700}.faq p{margin-bottom:0}
footer{border-top:1px solid var(--line);padding:25px;text-align:center;color:var(--muted);font-size:13px}
.admin-grid{display:grid;grid-template-columns:1fr 1fr;gap:15px}
textarea{min-height:110px;resize:vertical}
.badge{display:inline-block;padding:5px 9px;background:#183b30;color:#85e4b5;border-radius:20px;font-size:11px}
#toast{position:fixed;bottom:20px;right:20px;background:#1c2c43;padding:14px 20px;border-radius:10px;display:none;z-index:20;max-width:90vw}
@media(max-width:750px){.hero{grid-template-columns:1fr;padding-top:40px}.grid{grid-template-columns:1fr 1fr}.admin-grid{grid-template-columns:1fr}nav{padding:0 15px}.wrap{padding:25px 15px}}
@media(max-width:420px){.grid{grid-template-columns:1fr}.server{align-items:flex-start;flex-direction:column}}
/* REN CLOUDS V3.5 interface additions */
.auth-layout{display:grid;grid-template-columns:1fr 1fr;gap:24px;align-items:center;max-width:960px;margin:35px auto}
.auth-promo{padding:25px 10px}.auth-promo h1{font-size:clamp(34px,5vw,54px);letter-spacing:-2px}
.auth-card{background:radial-gradient(circle at 100% 0%,#315da933,transparent 38%),linear-gradient(145deg,#17243a,#101725);border:1px solid #314363;border-radius:22px;padding:clamp(22px,4vw,34px);box-shadow:0 25px 70px #0007}
.auth-card input{padding:13px;border-radius:11px}.auth-card .btn{padding:13px}
.auth-switch{display:flex;gap:6px;padding:4px;background:#0a1220;border:1px solid var(--line);border-radius:12px;margin:18px 0}
.auth-switch button{flex:1;background:transparent;border:0;color:var(--muted);padding:10px;border-radius:9px;font-weight:800}
.auth-switch button.active{background:linear-gradient(100deg,#438cff,#805dff);color:white}
.mail-button{position:relative;display:inline-flex;align-items:center;justify-content:center;width:40px;height:40px;border:1px solid var(--line);border-radius:11px;background:#152238;color:white}
.mail-count{position:absolute;right:-6px;top:-7px;min-width:18px;height:18px;padding:0 4px;border-radius:20px;background:#ef4444;color:white;font-size:10px;font-weight:900;display:grid;place-items:center;border:2px solid #0a1020}
.mail-item{border:1px solid var(--line);border-radius:13px;background:#0d1727;padding:16px;margin:10px 0}
.mail-item.unread{border-color:#438cff;background:#12223a}
.mail-item p{white-space:pre-wrap;overflow-wrap:anywhere}
.admin-broadcast{margin-top:18px;border:1px solid #36517a;background:#101d31;border-radius:16px;padding:20px}
@media(max-width:750px){.auth-layout{grid-template-columns:1fr;gap:8px;margin:15px auto}.auth-promo{padding:12px 4px}.auth-promo p{font-size:13px}}
</style>
</head>
<body>
<nav>
 <div class="logo"><span class="logo-icon"><i data-lucide="cloud"></i></span> RENDCLOUDS</div>
 <div class="row">
  <button class="btn secondary small" onclick="show('home')">Home</button>
  <button class="btn small" id="navAuth" onclick="show('auth')">Login / Register</button>
  <button class="mail-button hidden" id="navMail" onclick="show('inbox')" aria-label="Inbox" title="Mail">
   <i data-lucide="mail"></i><span class="mail-count hidden" id="mailCount">0</span>
  </button>
  <button class="btn secondary small hidden" id="navDash" onclick="show('dashboard')">Dashboard</button>
 </div>
</nav>

<main class="wrap">
<section id="home">
 <div class="hero">
  <div>
   <div class="eyebrow">NEXT GENERATION HOSTING</div>
   <h1>Power Your Digital World.</h1>
   <p>Kelola server game dan aplikasi dengan sistem otomatis. Pilih resource, buat server, dan mulai dalam beberapa langkah.</p>
   <div class="row">
    <button class="btn" onclick="show('auth')"><i data-lucide="rocket"></i> Get Started</button>
    <button class="btn secondary" onclick="document.getElementById('faq').scrollIntoView({behavior:'smooth'})">Learn More</button>
   </div>
  </div>
  <div class="card">
   <div class="row space"><span class="muted">Infrastructure</span><span class="badge">SYSTEM READY</span></div>
   <h2 style="font-size:34px;margin-top:24px">99.9%</h2>
   <p>Designed for reliable server management.</p>
   <div class="grid">
    <div><i data-lucide="zap"></i><p>Instant Create</p></div>
    <div><i data-lucide="shield-check"></i><p>Secure Access</p></div>
    <div><i data-lucide="server"></i><p>Panel API</p></div>
   </div>
  </div>
 </div>

 <div class="section">
  <div class="section-head"><div class="eyebrow">WHY RENDCLOUDS</div><h2>Simple. Fast. Reliable.</h2></div>
  <div class="grid">
   <div class="card"><i data-lucide="mouse-pointer-click"></i><h3>Easy Create</h3><p>Buat server langsung dari dashboard.</p></div>
   <div class="card"><i data-lucide="gauge"></i><h3>Flexible Resource</h3><p>Pilihan paket sesuai konfigurasi admin.</p></div>
   <div class="card"><i data-lucide="lock"></i><h3>Protected</h3><p>API key tetap berada di sisi server.</p></div>
  </div>
 </div>

 <div class="section">
  <div class="section-head"><div class="eyebrow">AVAILABLE PACKAGES</div><h2>Choose Your Power.</h2></div>
  <div class="grid" id="publicPackages"></div>
 </div>

 <div class="section faq" id="faq">
  <div class="eyebrow">HELP CENTER</div><h2>Frequently Asked Questions</h2>
  <details><summary>Bagaimana cara membuat server?</summary><p>Daftar akun, login, pilih paket, lalu tekan Create Server.</p></details>
  <details><summary>Apakah server dibuat otomatis?</summary><p>Ya. Website mengirim permintaan ke Pterodactyl melalui Application API.</p></details>
  <details><summary>Apa itu Unlimited?</summary><p>Paket dengan resource limit nol pada resource yang didukung. Penggunaannya tetap mengikuti kapasitas node dan kebijakan hosting.</p></details>
  <details><summary>Bagaimana mengetahui alamat server?</summary><p>Alamat koneksi ditampilkan setelah server berhasil dibuat.</p></details>
  <details><summary>Bagaimana jika server gagal dibuat?</summary><p>Hubungi admin dan sertakan pesan error yang tampil.</p></details>
 </div>
</section>

<section id="auth" class="hidden">
 <div class="auth-layout">
  <div class="auth-promo">
   <div class="eyebrow">REN CLOUDS • MEMBER AREA</div>
   <h1>Build your<br><span style="color:#70aaff">digital space.</span></h1>
   <p>Masuk ke workspace REN CLOUDS untuk membuat server, mengelola layanan, dan menerima pengumuman resmi dari Admin.</p>
   <div class="grid" style="grid-template-columns:1fr 1fr;margin-top:22px">
    <div class="card"><i data-lucide="shield-check"></i><h3>Secure Access</h3><p>Akses akun terlindungi.</p></div>
    <div class="card"><i data-lucide="server"></i><h3>Server Panel</h3><p>Kelola server dari satu tempat.</p></div>
   </div>
  </div>
  <div class="auth-card">
   <div class="eyebrow">MEMBER ACCESS</div><h2 id="authTitle">Welcome Back</h2>
   <p class="muted">Login atau buat akun baru untuk melanjutkan.</p>
   <div class="auth-switch">
    <button type="button" id="loginTab" class="active" onclick="setAuthMode(false)">Login</button>
    <button type="button" id="registerTab" onclick="setAuthMode(true)">Register</button>
   </div>
   <div id="registerFields" class="hidden">
    <div class="field"><label>USERNAME</label><input id="regUser" placeholder="username" autocomplete="username"></div>
    <div class="field"><label>EMAIL</label><input id="regEmail" type="email" placeholder="you@email.com" autocomplete="email"></div>
   </div>
   <div class="field" id="loginField"><label>USERNAME / EMAIL</label><input id="loginUser" placeholder="Username atau email" autocomplete="username"></div>
   <div class="field"><label>PASSWORD</label><input id="loginPass" type="password" placeholder="Minimal 10 karakter saat daftar" autocomplete="current-password"></div>
   <button class="btn" style="width:100%" id="authSubmit" onclick="authSubmit()">Login to Dashboard →</button>
   <p id="authSwitch" style="text-align:center;margin-top:17px">Belum punya akun? <a href="#" onclick="setAuthMode(true);return false">Register</a></p>
   <div id="authMessage"></div>
   <p class="muted" style="font-size:11px;text-align:center">Gunakan akun milikmu sendiri dan jaga password tetap rahasia.</p>
  </div>
 </div>
</section>

<section id="dashboard" class="hidden">
 <div class="row space"><div><div class="eyebrow">CONTROL CENTER</div><h2>Dashboard</h2></div><button class="btn secondary small" onclick="logout()">Logout</button></div>
 <div class="card">
  <div class="row space"><div><span class="muted">Welcome back</span><h3 id="welcome"></h3></div><span class="badge">MEMBER</span></div>
  <p>Manage your servers and create new instances.</p>
 </div>
 <div class="section">
  <div class="row space"><h2>Create Server</h2><i data-lucide="plus-circle"></i></div>
  <div class="grid" id="userPackages"></div>
 </div>
 <div class="section"><h2>Your Servers</h2><div id="serverList"></div></div>
 <div id="adminArea" class="section hidden">
  <div class="row space"><h2>Admin Control</h2><span class="badge">ADMIN</span></div>
  <div class="grid" id="adminStats"></div>
  <div class="card" style="margin-top:15px">
   <h3>Pterodactyl Configuration</h3>
   <p>API key disimpan di database server dan tidak pernah dikirim kembali ke browser.</p>
   <div class="admin-grid">
    <div class="field"><label>Panel URL (HTTPS)</label><input id="s_panel_url" placeholder="https://panel.domain.com"></div>
    <div class="field"><label>PLTA / Application API</label><input id="s_plta" type="password" placeholder="Application API key"></div>
    <div class="field"><label>PLTC / Client API</label><input id="s_pltc" type="password" placeholder="Client API key"></div>
    <div class="field"><label>Location ID</label><input id="s_location_id"></div>
    <div class="field"><label>Node ID</label><input id="s_node_id"></div>
    <div class="field"><label>Egg ID</label><input id="s_egg_id"></div>
    <div class="field"><label>Docker Image</label><input id="s_docker_image"></div>
    <div class="field"><label>Registrasi (1 = aktif, 0 = tutup)</label><input id="s_registration"></div>
   </div>
   <div class="field"><label>Startup Command</label><textarea id="s_startup"></textarea></div>
   <div class="field"><label>Environment JSON</label><textarea id="s_environment"></textarea></div>
   <div class="field"><label>Packages JSON (memory/disk MB, CPU %)</label><textarea id="s_packages" style="min-height:260px"></textarea></div>
   <button class="btn" onclick="saveSettings()">Save Configuration</button>
   <button class="btn secondary" onclick="loadSettings()">Reload</button>
   <div id="adminMessage"></div>
  </div>
  <div class="admin-broadcast">
   <div class="row space"><div><h3>Broadcast Mail</h3><p>Kirim pengumuman resmi ke inbox seluruh user.</p></div><span class="badge">ADMIN</span></div>
   <div class="field"><label>Judul Pengumuman</label><input id="broadcastTitle" maxlength="120" placeholder="Contoh: Informasi maintenance"></div>
   <div class="field"><label>Isi Pesan</label><textarea id="broadcastMessage" maxlength="5000" placeholder="Tulis pengumuman untuk semua pengguna..."></textarea></div>
   <div class="row"><button class="btn" onclick="sendBroadcast()">Kirim Broadcast</button><button class="btn secondary" onclick="loadBroadcastHistory()">Refresh Riwayat</button></div>
   <div id="broadcastStatus"></div>
   <h3 style="margin-top:20px">Riwayat Broadcast</h3><div id="broadcastHistory" class="muted">Belum dimuat.</div>
  </div>
 </div>
</section>
<section id="inbox" class="hidden">
 <div class="row space"><div><div class="eyebrow">MEMBER MESSAGES</div><h2>Inbox / Mail</h2><p>Pengumuman resmi dari Admin REN CLOUDS.</p></div><button class="btn secondary small" onclick="loadInbox()">Refresh</button></div>
 <div id="inboxList"><div class="card">Memuat pesan...</div></div>
</section>
</main>
<footer>© 2026 RENDCLOUDS · POWERED BY PTERODACTYL</footer>
<div id="toast"></div>

<script>
let csrf="{{ csrf }}",me=null,isRegister=false;
const $=id=>document.getElementById(id);
async function api(url,method="GET",body=null){
 const opt={method,headers:{"Content-Type":"application/json","X-CSRF-Token":csrf}};
 if(body)opt.body=JSON.stringify(body);
 const r=await fetch(url,opt);
 const j=await r.json();
 if(j.data?.csrf)csrf=j.data.csrf;
 if(!j.ok)throw Error(j.error||"Request failed");
 return j.data;
}
function toast(s){$("toast").textContent=s;$("toast").style.display="block";setTimeout(()=>$("toast").style.display="none",4000)}
function show(id){
 ["home","auth","dashboard","inbox"].forEach(x=>$(x).classList.add("hidden"));
 $(id).classList.remove("hidden");
 window.scrollTo(0,0);
 if(id==="dashboard")loadDashboard();
 if(id==="inbox")loadInbox();
 if(id==="auth")setAuthMode(false);
}
function money(p){return p.price||"Custom"}
function packageCard(id,p,create=false){
 return `<div class="card package"><div class="row space"><i data-lucide="server"></i><span class="badge">AVAILABLE</span></div><h3>${esc(p.name)}</h3><div class="price">${esc(money(p))}</div><p>RAM: ${p.memory===0?"Unlimited":p.memory+" MB"}<br>Disk: ${p.disk===0?"Unlimited":p.disk+" MB"}<br>CPU: ${p.cpu===0?"Unlimited":p.cpu+"%"}</p>${create?`<button class="btn" onclick="createServer('${esc(id)}')">Create Server</button>`:""}</div>`;
}
function esc(s){return String(s??"").replace(/[&<>"']/g,c=>({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"}[c]))}
async function loadPackages(){
 try{
  const p=await api("/api/packages");
  $("publicPackages").innerHTML=Object.entries(p).map(([k,v])=>packageCard(k,v)).join("");
  if(window.lucide)lucide.createIcons();
 }catch(e){console.error(e)}
}
function setAuthMode(register){
 isRegister=!!register;
 $("authTitle").textContent=isRegister?"Create Account":"Welcome Back";
 $("registerFields").classList.toggle("hidden",!isRegister);
 $("loginField").classList.toggle("hidden",isRegister);
 $("authSubmit").textContent=isRegister?"Create Account →":"Login to Dashboard →";
 $("loginTab").classList.toggle("active",!isRegister);
 $("registerTab").classList.toggle("active",isRegister);
 $("authSwitch").innerHTML=isRegister?'Sudah punya akun? <a href="#" onclick="setAuthMode(false);return false">Login</a>':'Belum punya akun? <a href="#" onclick="setAuthMode(true);return false">Register</a>';
 $("authMessage").innerHTML="";
}
function toggleAuth(){setAuthMode(!isRegister)}
async function authSubmit(){
 try{
  let data;
  if(isRegister){
   data=await api("/api/register","POST",{username:$("regUser").value,email:$("regEmail").value,password:$("loginPass").value});
  }else{
   data=await api("/api/login","POST",{login:$("loginUser").value,password:$("loginPass").value});
  }
  me=data.user;updateNav();show("dashboard");
 }catch(e){$("authMessage").innerHTML='<div class="notice error">'+esc(e.message)+'</div>'}
}
function updateNav(){
 $("navAuth").classList.toggle("hidden",!!me);
 $("navDash").classList.toggle("hidden",!me);
 $("navMail").classList.toggle("hidden",!me);
 if(me)loadUnreadCount();
}
async function loadDashboard(){
 try{
  const data=await api("/api/me");
  if(!data.logged){me=null;updateNav();show("auth");return}
  me=data.user;
  $("welcome").textContent=me.username;
  updateNav();
  const p=await api("/api/packages");
  $("userPackages").innerHTML=Object.entries(p).map(([k,v])=>packageCard(k,v,true)).join("");
  const servers=await api("/api/servers");
  $("serverList").innerHTML=servers.length?servers.map(s=>`<div class="card server" style="margin:10px 0"><div><h3>${esc(s.name)}</h3><p>${esc(s.package)} · ${esc(s.address)}</p><span class="muted">ID: ${s.ptero_id}</span></div><button class="btn secondary small" onclick="copyText('${esc(s.address)}')">Copy Address</button></div>`).join(""):'<div class="card"><p>Belum ada server. Pilih paket untuk memulai.</p></div>';
  $("adminArea").classList.toggle("hidden",me.role!=="admin");
  if(me.role==="admin"){await loadSettings();await loadStats();await loadBroadcastHistory()}
  await loadUnreadCount();
  if(window.lucide)lucide.createIcons();
 }catch(e){toast(e.message)}
}
async function createServer(pkg){
 if(!confirm("Buat server dengan paket ini?"))return;
 try{
  toast("Creating server...");
  const s=await api("/api/create","POST",{package:pkg});
  alert("SERVER BERHASIL DIBUAT\n\n"+s.name+"\n"+s.address+"\n"+s.panel);
  await loadDashboard();
 }catch(e){alert("Gagal membuat server:\n"+e.message)}
}
async function logout(){
 try{await api("/api/logout","POST");me=null;updateNav();show("home")}catch(e){toast(e.message)}
}
async function loadSettings(){
 const s=await api("/api/admin/settings");
 for(const k of ["panel_url","location_id","node_id","egg_id","docker_image","startup","environment","packages","registration"]){
  $("s_"+k).value=s[k]||"";
 }
 // Never expose existing secret values; blank means keep current key.
 $("s_plta").value="";
 $("s_pltc").value="";
}
async function saveSettings(){
 try{
  const d={};
  for(const k of ["panel_url","location_id","node_id","egg_id","docker_image","startup","environment","packages","registration"]){
   d[k]=$("s_"+k).value;
  }
  if($("s_plta").value)d.plta=$("s_plta").value;
  if($("s_pltc").value)d.pltc=$("s_pltc").value;
  await api("/api/admin/settings","POST",d);
  $("adminMessage").innerHTML='<div class="notice success">Configuration saved.</div>';
  $("s_plta").value="";$("s_pltc").value="";
 }catch(e){$("adminMessage").innerHTML='<div class="notice error">'+esc(e.message)+'</div>'}
}
async function loadStats(){
 const s=await api("/api/admin/stats");
 $("adminStats").innerHTML=`<div class="card"><i data-lucide="users"></i><h2>${s.users}</h2><p>Total Users</p></div><div class="card"><i data-lucide="server"></i><h2>${s.servers}</h2><p>Total Servers</p></div>`;
}
async function loadInbox(){
 try{
  const data=await api("/api/broadcasts");
  const list=data.broadcasts||[];
  $("inboxList").innerHTML=list.length?list.map(m=>`<article class="mail-item ${m.is_read?"":"unread"}"><div class="row space"><b>${esc(m.title)}</b><span class="muted" style="font-size:12px">${esc(m.created_at)}</span></div><p>${esc(m.message)}</p><div class="row space"><span class="muted" style="font-size:11px">${m.is_read?"Sudah dibaca":"Belum dibaca"}</span>${m.is_read?"":`<button class="btn secondary small" onclick="markBroadcastRead(${Number(m.id)})">Tandai dibaca</button>`}</div></article>`).join(""):'<div class="card"><p>Belum ada pengumuman dari Admin.</p></div>';
  updateMailCount(list.filter(m=>!m.is_read).length);
 }catch(e){$("inboxList").innerHTML='<div class="notice error">'+esc(e.message)+'</div>'}
}
function updateMailCount(n){
 const badge=$("mailCount");
 if(!badge)return;
 badge.textContent=n>9?"9+":String(n);
 badge.classList.toggle("hidden",!n);
}
async function loadUnreadCount(){
 try{const d=await api("/api/broadcasts");updateMailCount((d.broadcasts||[]).filter(m=>!m.is_read).length)}catch(e){}
}
async function markBroadcastRead(id){
 try{await api("/api/broadcasts/"+encodeURIComponent(id)+"/read","POST",{});await loadInbox()}catch(e){toast(e.message)}
}
async function sendBroadcast(){
 const title=$("broadcastTitle").value.trim(),message=$("broadcastMessage").value.trim();
 if(!title||!message){$("broadcastStatus").innerHTML='<div class="notice error">Judul dan isi pesan wajib diisi.</div>';return}
 if(!confirm("Kirim pengumuman ini ke seluruh user?"))return;
 try{
  await api("/api/admin/broadcast","POST",{title,message});
  $("broadcastTitle").value="";$("broadcastMessage").value="";
  $("broadcastStatus").innerHTML='<div class="notice success">Broadcast berhasil dikirim ke inbox user.</div>';
  await loadBroadcastHistory();
 }catch(e){$("broadcastStatus").innerHTML='<div class="notice error">'+esc(e.message)+'</div>'}
}
async function loadBroadcastHistory(){
 if(!me||me.role!=="admin"||!$("broadcastHistory"))return;
 try{
  const d=await api("/api/admin/broadcasts");
  const a=d.broadcasts||[];
  $("broadcastHistory").innerHTML=a.length?a.map(x=>`<div class="mail-item"><div class="row space"><b>${esc(x.title)}</b><span class="muted" style="font-size:11px">${esc(x.created_at)}</span></div><p>${esc(x.message)}</p><span class="muted" style="font-size:11px">Dibaca ${Number(x.read_count)||0} dari ${Number(x.user_count)||0} user</span></div>`).join(""):"Belum ada broadcast.";
 }catch(e){$("broadcastHistory").textContent=e.message}
}
function copyText(t){navigator.clipboard.writeText(t).then(()=>toast("Copied!")).catch(()=>toast("Clipboard tidak tersedia di browser ini."))}
async function init(){
 await loadPackages();
 try{
  const d=await api("/api/me");
  if(d.logged){me=d.user;updateNav();show("dashboard")}
  else updateNav();
 }catch(e){console.error("Session check:",e);updateNav()}
 if(window.lucide)lucide.createIcons();
}
setInterval(()=>{if(me)loadUnreadCount()},30000);
init();
</script>
</body>
</html>
HTML

echo "[5/7] Setting up credentials and service..."

if [[ "$EXISTING_INSTALL" -eq 0 ]]; then
  printf '%s\n' "$SECRET" > "$DIR/secret.key"
  cat > "$DIR/bootstrap.json" <<EOF
{"username":"$ADMIN_USER","email":"$EMAIL","password":"$ADMIN_PASS"}
EOF
  chmod 600 "$DIR/bootstrap.json"
else
  echo "Database, akun Admin, dan secret.key lama dipertahankan."
fi
chmod 600 "$DIR/secret.key"

chown -R www-data:www-data "$DIR" "$DATA"
chmod 750 "$DIR" "$DATA"

cat > "$SERVICE" <<EOF
[Unit]
Description=RENDCLOUDS Panel Store
After=network.target nginx.service

[Service]
Type=simple
User=www-data
Group=www-data
WorkingDirectory=$DIR
ExecStart=$DIR/venv/bin/gunicorn --workers 2 --bind 127.0.0.1:8765 --timeout 120 app:app
Restart=always
RestartSec=5
NoNewPrivileges=true
PrivateTmp=true
ProtectSystem=full
ReadWritePaths=$DATA $DIR

[Install]
WantedBy=multi-user.target
EOF

echo "[6/7] Configuring isolated Nginx site..."

cat > "$NGINX" <<EOF
server {
    listen 80;
    listen [::]:80;
    server_name $DOMAIN;

    client_max_body_size 5m;

    location / {
        proxy_pass http://127.0.0.1:8765;
        proxy_http_version 1.1;
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
        proxy_read_timeout 120;
    }

    location ~ /\. {
        deny all;
    }
}
EOF

ln -sfn "$NGINX" "/etc/nginx/sites-enabled/$APP"
nginx -t
systemctl daemon-reload
systemctl enable --now "$APP"
systemctl reload nginx

echo "[7/7] Configuring HTTPS..."
echo "Pastikan DNS A record $DOMAIN mengarah ke IP VPS."

if certbot --nginx --non-interactive --agree-tos \
    --redirect -m "$EMAIL" -d "$DOMAIN"; then
  echo "HTTPS enabled."
else
  echo "SSL belum berhasil. Cek DNS dan jalankan:"
  echo "certbot --nginx -d $DOMAIN"
fi

# Remove bootstrap password file after first startup has initialized the DB.
for i in {1..15}; do
  if systemctl is-active --quiet "$APP"; then
    sleep 2
    break
  fi
  sleep 1
done

if ! systemctl is-active --quiet "$APP"; then
  echo "Service gagal aktif. Cek: journalctl -u $APP -n 80"
  exit 1
fi

rm -f "$DIR/bootstrap.json"

echo
echo "========================================="
if [[ "$EXISTING_INSTALL" -eq 1 ]]; then
  echo "       RENDCLOUDS UPDATED!"
else
  echo "       RENDCLOUDS INSTALLED!"
fi
echo "========================================="
echo "Website    : https://$DOMAIN"
if [[ "$EXISTING_INSTALL" -eq 0 ]]; then
  echo "Admin      : $ADMIN_USER"
  echo "Password   : $ADMIN_PASS"
  echo "IMPORTANT: Simpan password admin sekarang!"
else
  echo "Admin      : akun lama tetap digunakan"
  echo "Password   : tidak diubah"
fi
echo "Panel API  : Configure from Admin Dashboard"
echo "Service    : systemctl status $APP"
echo "Logs       : journalctl -u $APP -f"
echo "========================================="
