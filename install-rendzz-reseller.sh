#!/usr/bin/env bash
# Rendzz Reseller Pterodactyl - HTTPS installer
# Ubuntu 22.04 / 24.04. Run: sudo bash install.sh
set -Eeuo pipefail
trap 'echo; echo "[ERROR] Instalasi gagal pada baris $LINENO. Periksa pesan di atas."; exit 1' ERR

if [[ $EUID -ne 0 ]]; then echo "Jalankan: sudo bash install.sh"; exit 1; fi
if [[ -f /etc/pterodactyl/config.yml ]]; then
  echo "[INFO] Pterodactyl terdeteksi. Installer ini tidak mengubah file/databasenya."
fi

read -rp "Domain (contoh: reseller.domainkamu.com): " DOMAIN
read -rp "Email Let's Encrypt: " LE_EMAIL
DOMAIN="${DOMAIN,,}"
[[ "$DOMAIN" =~ ^([a-z0-9]([a-z0-9-]*[a-z0-9])?\.)+[a-z]{2,}$ ]] || { echo "Domain tidak valid."; exit 1; }
[[ "$LE_EMAIL" =~ ^[^@]+@[^@]+\.[^@]+$ ]] || { echo "Email tidak valid."; exit 1; }

WEBROOT="/var/www/reseller-ptero"
SITE="/etc/nginx/sites-available/reseller-ptero"
DB_NAME="reseller_ptero"
DB_USER="reseller_app"
DB_PASS="$(openssl rand -hex 24)"
ADMIN_PASS="$(openssl rand -hex 10)"
PHPV=""

echo "[1/7] Install paket..."
export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y nginx mysql-server php-fpm php-mysql php-curl php-mbstring php-xml php-zip php-gd php-cli certbot python3-certbot-nginx curl openssl

PHPV="$(php -r 'echo PHP_MAJOR_VERSION.".".PHP_MINOR_VERSION;')"
PHP_SOCK="/run/php/php${PHPV}-fpm.sock"
systemctl enable --now nginx mysql "php${PHPV}-fpm"

echo "[2/7] Siapkan database terpisah..."
mysql <<SQL
CREATE DATABASE IF NOT EXISTS \`${DB_NAME}\` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
CREATE USER IF NOT EXISTS '${DB_USER}'@'localhost' IDENTIFIED BY '${DB_PASS}';
ALTER USER '${DB_USER}'@'localhost' IDENTIFIED BY '${DB_PASS}';
GRANT SELECT,INSERT,UPDATE,DELETE,CREATE,ALTER,INDEX ON \`${DB_NAME}\`.* TO '${DB_USER}'@'localhost';
FLUSH PRIVILEGES;
SQL

echo "[3/7] Pasang aplikasi..."
if [[ -e "$WEBROOT" ]]; then
  BACKUP="${WEBROOT}.backup.$(date +%Y%m%d%H%M%S)"
  mv "$WEBROOT" "$BACKUP"
  echo "Web lama dipindah ke: $BACKUP"
fi
install -d -o www-data -g www-data -m 750 "$WEBROOT" "$WEBROOT/storage"
cat > "$WEBROOT/config.php" <<PHP
<?php
declare(strict_types=1);
session_set_cookie_params(['httponly'=>true,'secure'=>true,'samesite'=>'Lax']);
session_start();
const DB_HOST='localhost';
const DB_NAME='${DB_NAME}';
const DB_USER='${DB_USER}';
const DB_PASS='${DB_PASS}';
\$pdo=new PDO('mysql:host='.DB_HOST.';dbname='.DB_NAME.';charset=utf8mb4',DB_USER,DB_PASS,[
 PDO::ATTR_ERRMODE=>PDO::ERRMODE_EXCEPTION,
 PDO::ATTR_DEFAULT_FETCH_MODE=>PDO::FETCH_ASSOC,
 PDO::ATTR_EMULATE_PREPARES=>false
]);
function e(\$v): string { return htmlspecialchars((string)\$v,ENT_QUOTES|ENT_SUBSTITUTE,'UTF-8'); }
function csrf(): string { if(empty(\$_SESSION['csrf'])) \$_SESSION['csrf']=bin2hex(random_bytes(32)); return \$_SESSION['csrf']; }
function check_csrf(): void { if(!hash_equals(\$_SESSION['csrf']??'',\$_POST['csrf']??'')){http_response_code(403);exit('Permintaan tidak valid. Muat ulang halaman.');} }
function me(): ?array { return \$_SESSION['user']??null; }
function admin(): bool { return (me()['role']??'')==='admin'; }
function setting(string \$key,string \$default=''): string {
 global \$pdo; \$q=\$pdo->prepare('SELECT value FROM settings WHERE name=?');\$q->execute([\$key]);\$v=\$q->fetchColumn();return \$v===false?\$default:(string)\$v;
}
function ptero(string \$method,string \$endpoint,?array \$data=null): array {
 \$base=rtrim(setting('panel_url'),' /'); \$key=setting('api_key');
 if(!filter_var(\$base,FILTER_VALIDATE_URL)||!str_starts_with(\$base,'https://')||!\$key) return ['error'=>'URL panel HTTPS atau API key belum diatur.'];
 \$ch=curl_init(\$base.'/api/application/'.ltrim(\$endpoint,'/'));
 curl_setopt_array(\$ch,[CURLOPT_RETURNTRANSFER=>true,CURLOPT_CUSTOMREQUEST=>\$method,CURLOPT_CONNECTTIMEOUT=>10,CURLOPT_TIMEOUT=>30,CURLOPT_SSL_VERIFYPEER=>true,CURLOPT_SSL_VERIFYHOST=>2,CURLOPT_HTTPHEADER=>['Authorization: Bearer '.\$key,'Accept: Application/vnd.pterodactyl.v1+json','Content-Type: application/json']]);
 if(\$data!==null) curl_setopt(\$ch,CURLOPT_POSTFIELDS,json_encode(\$data));
 \$raw=curl_exec(\$ch); \$err=curl_error(\$ch); \$code=(int)curl_getinfo(\$ch,CURLINFO_HTTP_CODE);curl_close(\$ch);
 if(\$raw===false)return ['error'=>'Koneksi API gagal: '.\$err];
 \$out=json_decode(\$raw,true); if(\$code<200||\$code>=300)return ['error'=>'Pterodactyl HTTP '.\$code.': '.substr((string)\$raw,0,500)];
 return is_array(\$out)?\$out:[];
}
function go(string \$url): never { header('Location: '.$url);exit; }
PHP

cat > "$WEBROOT/index.php" <<'PHP'
<?php
require __DIR__.'/config.php';
$pdo->exec("CREATE TABLE IF NOT EXISTS users(id INT AUTO_INCREMENT PRIMARY KEY,username VARCHAR(40) UNIQUE NOT NULL,email VARCHAR(120) UNIQUE NOT NULL,password VARCHAR(255) NOT NULL,role ENUM('user','vip','reseller','admin') NOT NULL DEFAULT 'user',banned TINYINT NOT NULL DEFAULT 0,created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP) ENGINE=InnoDB");
$pdo->exec("CREATE TABLE IF NOT EXISTS servers(id INT AUTO_INCREMENT PRIMARY KEY,user_id INT NOT NULL,ptero_id INT NULL,name VARCHAR(100) NOT NULL,ram INT NOT NULL,status VARCHAR(20) NOT NULL DEFAULT 'active',created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP) ENGINE=InnoDB");
$pdo->exec("CREATE TABLE IF NOT EXISTS orders(id INT AUTO_INCREMENT PRIMARY KEY,user_id INT NOT NULL,amount INT NOT NULL,status ENUM('pending','approved','rejected') NOT NULL DEFAULT 'pending',created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP) ENGINE=InnoDB");
$pdo->exec("CREATE TABLE IF NOT EXISTS settings(name VARCHAR(60) PRIMARY KEY,value TEXT NOT NULL) ENGINE=InnoDB");
$pdo->exec("INSERT IGNORE INTO settings(name,value) VALUES ('site_name','Rendzz Reseller'),('panel_url',''),('api_key',''),('loc','1'),('nest','5'),('egg','15'),('vip_price','2000'),('announcement','')");
$notice=''; $page=$_GET['p']??'home';
if($_SERVER['REQUEST_METHOD']==='POST'){
 check_csrf(); $action=$_POST['action']??'';
 if($action==='register'){
  $u=trim($_POST['username']??'');$em=trim($_POST['email']??'');$pw=$_POST['password']??'';
  if(!preg_match('/^[a-zA-Z0-9_]{3,40}$/',$u)||!filter_var($em,FILTER_VALIDATE_EMAIL)||strlen($pw)<8)$notice='Data tidak valid. Password minimal 8 karakter.';
  else {try{$q=$pdo->prepare('INSERT INTO users(username,email,password) VALUES(?,?,?)');$q->execute([$u,$em,password_hash($pw,PASSWORD_DEFAULT)]);$notice='Pendaftaran berhasil. Silakan login.';}catch(Throwable $x){$notice='Username atau email sudah digunakan.';}}
 }
 if($action==='login'){
  $q=$pdo->prepare('SELECT * FROM users WHERE username=?');$q->execute([trim($_POST['username']??'')]);$u=$q->fetch();
  if($u&&!$u['banned']&&password_verify($_POST['password']??'',$u['password'])){session_regenerate_id(true);$_SESSION['user']=['id'=>$u['id'],'username'=>$u['username'],'role'=>$u['role']];go('?p=dashboard');}
  $notice='Login gagal atau akun dinonaktifkan.';
 }
 if($action==='logout'){$_SESSION=[];session_destroy();go('./');}
 if($action==='create_server'&&me()){
  $name=trim($_POST['name']??'');$ram=(int)($_POST['ram']??0);$isvip=in_array(me()['role'],['vip','reseller','admin'],true);
  $max=$isvip?1048576:1024;
  if(!preg_match('/^[a-zA-Z0-9 _.-]{3,40}$/',$name)||$ram<128||$ram>$max)$notice='Nama server atau RAM tidak valid. Free maksimal 1 GB.';
  else{
   $email='u'.me()['id'].'_'.bin2hex(random_bytes(3)).'@users.invalid';
   $uname='u'.me()['id'].'_'.bin2hex(random_bytes(3));
   $pass=bin2hex(random_bytes(12));
   $usr=ptero('POST','users',['email'=>$email,'username'=>$uname,'first_name'=>me()['username'],'last_name'=>'User','password'=>$pass]);
   if(isset($usr['attributes']['id'])){
    $uid=(int)$usr['attributes']['id'];
    $payload=['name'=>$name,'user'=>$uid,'egg'=>(int)setting('egg','15'),'docker_image'=>'ghcr.io/parkervcp/yolks:nodejs_20','startup'=>'npm start','environment'=>new stdClass(),'limits'=>['memory'=>$ram,'swap'=>0,'disk'=>5000,'io'=>500,'cpu'=>100],'feature_limits'=>['databases'=>0,'backups'=>1,'allocations'=>1],'deploy'=>['locations'=>[(int)setting('loc','1')],'dedicated_ip'=>false,'port_range'=>[]]];
    $payload['environment']=[];
    $sv=ptero('POST','servers',$payload);
    if(isset($sv['attributes']['id'])){$q=$pdo->prepare('INSERT INTO servers(user_id,ptero_id,name,ram) VALUES(?,?,?,?)');$q->execute([me()['id'],$sv['attributes']['id'],$name,$ram]);$notice='Server berhasil dibuat.';}
    else {$notice=$sv['error']??'Pembuatan server gagal.';}
   }else $notice=$usr['error']??'Gagal membuat user Pterodactyl.';
  }
 }
 if($action==='save_settings'&&admin()){
  foreach(['site_name','panel_url','api_key','loc','nest','egg','vip_price','announcement'] as $k){$q=$pdo->prepare('INSERT INTO settings(name,value) VALUES(?,?) ON DUPLICATE KEY UPDATE value=VALUES(value)');$q->execute([$k,trim($_POST[$k]??'')]);}
  $notice='Pengaturan disimpan.';
 }
 if($action==='role'&&admin()){$id=(int)$_POST['id'];$role=$_POST['role']??'user';if(in_array($role,['user','vip','reseller','admin'],true)){$q=$pdo->prepare('UPDATE users SET role=? WHERE id=?');$q->execute([$role,$id]);$notice='Role diperbarui.';}}
 if($action==='ban'&&admin()){$q=$pdo->prepare('UPDATE users SET banned=1-banned WHERE id=? AND role<>"admin"');$q->execute([(int)$_POST['id']]);$notice='Status akun diperbarui.';}
}
$me=me();$site=setting('site_name','Rendzz Reseller');$ann=setting('announcement');
function header_html(string $title,string $site):void { ?>
<!doctype html><html lang="id"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><meta name="theme-color" content="#080d19"><title><?=e($title)?> - <?=e($site)?></title><style>
:root{color-scheme:dark;--bg:#080d19;--panel:#101a2b;--line:#26364c;--txt:#eef5ff;--muted:#9aabc0;--blue:#38bdf8}*{box-sizing:border-box}body{margin:0;background:radial-gradient(ellipse at top,#142944 0,#080d19 55%);color:var(--txt);font:15px Inter,system-ui,sans-serif;min-height:100vh}a{color:inherit;text-decoration:none}.nav{position:sticky;top:0;background:#080d19ed;border-bottom:1px solid var(--line);padding:14px max(18px,calc((100% - 1100px)/2));display:flex;justify-content:space-between;gap:12px;align-items:center;z-index:3;backdrop-filter:blur(14px)}.brand{font-weight:900;font-size:19px}.brand b{color:var(--blue)}.links{display:flex;gap:14px;flex-wrap:wrap}.links a{color:var(--muted);font-size:13px}.wrap{max-width:1100px;margin:35px auto;padding:0 18px}.hero,.card{background:linear-gradient(145deg,#142238,#0d1728);border:1px solid var(--line);border-radius:18px;padding:24px;box-shadow:0 18px 50px #0003}.hero{padding:42px 28px;margin-bottom:18px}.hero h1{font-size:clamp(28px,6vw,48px);margin:0 0 12px}.muted{color:var(--muted)}.grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(210px,1fr));gap:14px}.btn{display:inline-block;border:0;border-radius:10px;background:linear-gradient(120deg,#38bdf8,#6366f1);color:#06111e;font-weight:800;padding:11px 16px;cursor:pointer}.btn.alt{background:#1d3049;color:#eaf4ff;border:1px solid var(--line)}input,select,textarea{width:100%;background:#080f1d;border:1px solid var(--line);border-radius:9px;color:white;padding:12px;margin:6px 0 14px}label{font-size:12px;color:var(--muted)}form{max-width:560px}.notice{padding:12px;border:1px solid #2563eb;border-radius:10px;margin-bottom:16px;background:#10284a}.stat{font-size:28px;font-weight:900;margin:8px 0}.table{overflow:auto}table{width:100%;border-collapse:collapse;min-width:520px}td,th{text-align:left;padding:12px;border-bottom:1px solid var(--line);font-size:13px}th{color:var(--blue)}.tag{font-size:11px;color:#7dd3fc;background:#12304a;padding:4px 8px;border-radius:6px}@media(max-width:650px){.nav{align-items:flex-start;flex-direction:column}.hero{padding:28px 20px}.wrap{margin:22px auto}}
</style></head><body><div class="nav"><a class="brand" href="./"><?=e($site)?><b>.</b></a><div class="links"><a href="./">Home</a><?php if(me()):?><a href="?p=dashboard">Dashboard</a><a href="?p=create">Buat Server</a><?php if(admin()):?><a href="?p=admin">Admin</a><?php endif;?><a href="?p=logout">Logout</a><?php else:?><a href="?p=login">Login</a><a href="?p=register">Daftar</a><?php endif;?></div></div><main class="wrap"><?php }
header_html($site,$site);
if($ann!=='')echo '<div class="notice">'.e($ann).'</div>';
if($notice!=='')echo '<div class="notice">'.e($notice).'</div>';
if($page==='logout'&&$me){$_SESSION=[];session_destroy();go('./');}
if($page==='home'){?>
<section class="hero"><span class="tag">RESELLER PTERODACTYL</span><h1>Kelola server game & aplikasi lebih mudah.</h1><p class="muted">Buat server otomatis, pantau layanan, dan kelola akun dalam satu dashboard.</p><a class="btn" href="?p=register">Mulai Gratis</a> <a class="btn alt" href="?p=login">Login</a></section>
<div class="grid"><?php foreach(['Free 1 GB','VIP 2 GB+','Dashboard Admin'] as $v):?><section class="card"><h3><?=e($v)?></h3><p class="muted">Pengelolaan server melalui panel Pterodactyl.</p></section><?php endforeach;?></div>
<?php }elseif($page==='register'){?><section class="card"><h2>Daftar akun</h2><form method="post"><input type="hidden" name="csrf" value="<?=e(csrf())?>"><input type="hidden" name="action" value="register"><label>Username</label><input name="username" required minlength="3" maxlength="40"><label>Email</label><input type="email" name="email" required><label>Password (min. 8 karakter)</label><input type="password" name="password" required minlength="8"><button class="btn">Daftar</button></form></section>
<?php }elseif($page==='login'){?><section class="card"><h2>Login</h2><form method="post"><input type="hidden" name="csrf" value="<?=e(csrf())?>"><input type="hidden" name="action" value="login"><label>Username</label><input name="username" required><label>Password</label><input type="password" name="password" required><button class="btn">Masuk</button></form></section>
<?php }elseif($page==='dashboard'&&$me){$q=$pdo->prepare('SELECT * FROM servers WHERE user_id=? ORDER BY id DESC');$q->execute([$me['id']]);$servers=$q->fetchAll();?>
<section class="hero"><span class="tag"><?=e(strtoupper($me['role']))?></span><h1>Halo, <?=e($me['username'])?></h1><p class="muted">Ringkasan akun dan server kamu.</p><div class="stat"><?=count($servers)?> server</div><a class="btn" href="?p=create">Buat Server</a></section><section class="card"><h2>Server saya</h2><div class="table"><table><tr><th>Nama</th><th>RAM</th><th>Pterodactyl ID</th><th>Status</th></tr><?php foreach($servers as $s):?><tr><td><?=e($s['name'])?></td><td><?=number_format($s['ram'])?> MB</td><td><?=e($s['ptero_id'])?></td><td><?=e($s['status'])?></td></tr><?php endforeach;?></table></div></section>
<?php }elseif($page==='create'&&$me){?><section class="card"><h2>Buat server baru</h2><p class="muted">Free maksimal 1024 MB. VIP/reseller/admin mengikuti batas resource node Pterodactyl.</p><form method="post"><input type="hidden" name="csrf" value="<?=e(csrf())?>"><input type="hidden" name="action" value="create_server"><label>Nama server</label><input name="name" required minlength="3" maxlength="40"><label>RAM (MB)</label><input type="number" name="ram" min="128" max="<?=in_array($me['role'],['vip','reseller','admin'],true)?1048576:1024?>" value="1024" required><button class="btn">Buat server</button></form></section>
<?php }elseif($page==='admin'&&admin()){$users=$pdo->query('SELECT id,username,email,role,banned,created_at FROM users ORDER BY id DESC LIMIT 200')->fetchAll();?>
<section class="card"><h2>Pengaturan panel</h2><form method="post"><input type="hidden" name="csrf" value="<?=e(csrf())?>"><input type="hidden" name="action" value="save_settings"><?php foreach(['site_name'=>'Nama website','panel_url'=>'URL panel Pterodactyl (HTTPS)','api_key'=>'Application API key','loc'=>'Location ID','nest'=>'Nest ID','egg'=>'Egg ID','vip_price'=>'Harga VIP','announcement'=>'Pengumuman'] as $k=>$label):?><label><?=e($label)?></label><input name="<?=e($k)?>" value="<?=e(setting($k))?>" <?= $k==='announcement'?'maxlength="500"':'' ?>><?php endforeach;?><button class="btn">Simpan pengaturan</button></form></section>
<section class="card" style="margin-top:16px"><h2>Pengguna (maks. 200 terbaru)</h2><div class="table"><table><tr><th>User</th><th>Email</th><th>Role</th><th>Status</th><th>Aksi</th></tr><?php foreach($users as $u):?><tr><td><?=e($u['username'])?></td><td><?=e($u['email'])?></td><td><form method="post"><input type="hidden" name="csrf" value="<?=e(csrf())?>"><input type="hidden" name="action" value="role"><input type="hidden" name="id" value="<?=$u['id']?>"><select name="role"><?php foreach(['user','vip','reseller','admin'] as $r):?><option <?=$u['role']===$r?'selected':''?>><?=$r?></option><?php endforeach;?></select><button class="btn alt">Set</button></form></td><td><?=$u['banned']?'Banned':'Aktif'?></td><td><form method="post"><input type="hidden" name="csrf" value="<?=e(csrf())?>"><input type="hidden" name="action" value="ban"><input type="hidden" name="id" value="<?=$u['id']?>"><button class="btn alt"><?=$u['banned']?'Unban':'Ban'?></button></form></td></tr><?php endforeach;?></table></div></section>
<?php }else{echo '<section class="card"><h2>Halaman tidak ditemukan</h2><a class="btn" href="./">Kembali</a></section>';}?>
</main><footer class="wrap muted">© <?=date('Y')?> <?=e($site)?> · Secure HTTPS</footer></body></html>
PHP
chown -R www-data:www-data "$WEBROOT"
find "$WEBROOT" -type d -exec chmod 750 {} \;
find "$WEBROOT" -type f -exec chmod 640 {} \;

echo "[4/7] Konfigurasi Nginx HTTP sementara untuk validasi domain..."
# Hanya membuat vhost sendiri; tidak menghapus default atau vhost Pterodactyl.
cat > "$SITE" <<NGINX
server {
    listen 80;
    listen [::]:80;
    server_name ${DOMAIN};
    root ${WEBROOT};
    index index.php;
    location /.well-known/acme-challenge/ { root ${WEBROOT}; }
    location / { try_files \$uri \$uri/ /index.php?\$query_string; }
    location ~ \.php\$ {
        include snippets/fastcgi-php.conf;
        fastcgi_pass unix:${PHP_SOCK};
    }
    location ~ /\. { deny all; }
}
NGINX
ln -sfn "$SITE" /etc/nginx/sites-enabled/reseller-ptero
nginx -t
systemctl reload nginx

echo "[5/7] Terbitkan sertifikat SSL. DNS A/AAAA harus mengarah ke VPS dan port 80/443 terbuka."
certbot --nginx --non-interactive --agree-tos --email "$LE_EMAIL" --redirect -d "$DOMAIN"

echo "[6/7] Paksa cookie aman dan HTTPS..."
# Certbot menambah blok TLS. Verifikasi bahwa sertifikat benar-benar tersedia.
test -s "/etc/letsencrypt/live/${DOMAIN}/fullchain.pem"
test -s "/etc/letsencrypt/live/${DOMAIN}/privkey.pem"
grep -q "listen 443" "$SITE" || {
  cat >> "$SITE" <<NGINX
server {
    listen 443 ssl http2;
    listen [::]:443 ssl http2;
    server_name ${DOMAIN};
    root ${WEBROOT};
    index index.php;
    ssl_certificate /etc/letsencrypt/live/${DOMAIN}/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/${DOMAIN}/privkey.pem;
    client_max_body_size 10M;
    location / { try_files \$uri \$uri/ /index.php?\$query_string; }
    location ~ \.php\$ { include snippets/fastcgi-php.conf; fastcgi_pass unix:${PHP_SOCK}; }
    location ~ /\. { deny all; }
}
NGINX
}
nginx -t
systemctl reload nginx
systemctl enable --now certbot.timer 2>/dev/null || true

echo "[7/7] Buat akun admin..."
# Buat schema sebelum insert akun awal (aplikasi juga memakai CREATE IF NOT EXISTS).
mysql "$DB_NAME" <<'SQL'
CREATE TABLE IF NOT EXISTS users(
 id INT AUTO_INCREMENT PRIMARY KEY,
 username VARCHAR(40) UNIQUE NOT NULL,
 email VARCHAR(120) UNIQUE NOT NULL,
 password VARCHAR(255) NOT NULL,
 role ENUM('user','vip','reseller','admin') NOT NULL DEFAULT 'user',
 banned TINYINT NOT NULL DEFAULT 0,
 created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
) ENGINE=InnoDB;
CREATE TABLE IF NOT EXISTS servers(
 id INT AUTO_INCREMENT PRIMARY KEY,
 user_id INT NOT NULL,
 ptero_id INT NULL,
 name VARCHAR(100) NOT NULL,
 ram INT NOT NULL,
 status VARCHAR(20) NOT NULL DEFAULT 'active',
 created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
) ENGINE=InnoDB;
CREATE TABLE IF NOT EXISTS orders(
 id INT AUTO_INCREMENT PRIMARY KEY,
 user_id INT NOT NULL,
 amount INT NOT NULL,
 status ENUM('pending','approved','rejected') NOT NULL DEFAULT 'pending',
 created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
) ENGINE=InnoDB;
CREATE TABLE IF NOT EXISTS settings(
 name VARCHAR(60) PRIMARY KEY,
 value TEXT NOT NULL
) ENGINE=InnoDB;
INSERT IGNORE INTO settings(name,value) VALUES
 ('site_name','Rendzz Reseller'),('panel_url',''),('api_key',''),
 ('loc','1'),('nest','5'),('egg','15'),('vip_price','2000'),('announcement','');
SQL
ADMIN_HASH="$(php -r 'echo password_hash($argv[1], PASSWORD_DEFAULT);' "$ADMIN_PASS")"
mysql "$DB_NAME" <<SQL
INSERT INTO users(username,email,password,role)
VALUES('admin','admin@${DOMAIN}','${ADMIN_HASH}','admin');
SQL
# Ensure upload dirs and app permissions are restrictive.
chown -R www-data:www-data "$WEBROOT"
chmod 750 "$WEBROOT" "$WEBROOT/storage"
cat > /root/reseller-ptero-credentials.txt <<EOF
URL: https://${DOMAIN}
Admin username: admin
Admin password: ${ADMIN_PASS}
Database: ${DB_NAME}
Database user: ${DB_USER}
Database password: ${DB_PASS}
Web root: ${WEBROOT}
EOF
chmod 600 /root/reseller-ptero-credentials.txt

echo
echo "======================================================"
echo " INSTALLATION SELESAI - HTTPS AKTIF"
echo " URL       : https://${DOMAIN}"
echo " Admin     : admin"
echo " Password  : ${ADMIN_PASS}"
echo " Login     : https://${DOMAIN}/?p=login"
echo " Admin     : https://${DOMAIN}/?p=admin"
echo " Kredensial: /root/reseller-ptero-credentials.txt"
echo "======================================================"
echo "PENTING:"
echo "- Simpan password admin dan database dengan aman."
echo "- Login admin, buka Admin, isi URL panel Pterodactyl (HTTPS),"
echo "  Application API Key, Location ID, Nest ID, dan Egg ID."
echo "- Pastikan Egg dan resource node cocok dengan konfigurasi server."
echo "- Jangan bagikan Application API Key."
