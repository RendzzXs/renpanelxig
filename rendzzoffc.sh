
#!/bin/bash
set -Eeuo pipefail

# ==========================================
# FITAN RENDA PORTFOLIO V4 INSTALLER
# Backup + Replace HTML + Nginx Validation
# ==========================================

WEB_DIR="/var/www/fitan-renda"
HTML_FILE="$WEB_DIR/index.html"
BACKUP="$WEB_DIR/index.html.backup-$(date +%Y%m%d-%H%M%S)"
TEMP_FILE="$WEB_DIR/index.html.new"

if [[ $EUID -ne 0 ]]; then
  echo "[ERROR] Jalankan sebagai root!"
  exit 1
fi

if [[ ! -d "$WEB_DIR" ]]; then
  echo "[ERROR] Folder website tidak ditemukan: $WEB_DIR"
  exit 1
fi

if [[ ! -f "$HTML_FILE" ]]; then
  echo "[ERROR] index.html lama tidak ditemukan."
  exit 1
fi

echo "[1/5] Membuat backup..."
cp -a "$HTML_FILE" "$BACKUP"
echo "[OK] Backup: $BACKUP"

cleanup() {
  rm -f "$TEMP_FILE"
}
trap cleanup EXIT

echo "[2/5] Membuat HTML V4..."

cat > "$TEMP_FILE" <<'HTML'
<!DOCTYPE html>
<html lang="id">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="theme-color" content="#070b09">
<meta name="description" content="Fitan Renda — Personal Developer Portfolio">
<meta property="og:title" content="FITAN RENDA — Developer Portfolio">
<meta property="og:description" content="Building ideas into digital things.">
<meta property="og:type" content="website">
<title>FITAN RENDA — Developer Portfolio</title>

<link href="https://fonts.googleapis.com/css2?family=Inter:wght@400;500;600;700;800&family=Space+Grotesk:wght@400;500;600;700&display=swap" rel="stylesheet">
<link rel="stylesheet" href="https://cdnjs.cloudflare.com/ajax/libs/font-awesome/6.5.0/css/all.min.css">

<style>
:root {
 --bg:#070b09;--panel:#101813;--panel2:#141f18;
 --green:#65e6a5;--text:#eff8f1;--muted:#8c9d92;
 --border:rgba(255,255,255,.08);
}
*{margin:0;padding:0;box-sizing:border-box}
html{scroll-behavior:smooth}
body{background:var(--bg);color:var(--text);font-family:Inter,sans-serif;overflow-x:hidden}
body:before{content:"";position:fixed;width:500px;height:500px;background:rgba(40,180,100,.07);filter:blur(120px);top:-200px;left:-150px;pointer-events:none;z-index:-1}
a{text-decoration:none;color:inherit}
button{font:inherit}
#progress{position:fixed;top:0;left:0;height:3px;width:0;background:var(--green);z-index:999;box-shadow:0 0 15px var(--green)}
.container{width:min(1100px,91%);margin:auto}
nav{position:sticky;top:0;z-index:100;background:rgba(7,11,9,.85);backdrop-filter:blur(18px);border-bottom:1px solid var(--border)}
.nav{height:68px;display:flex;justify-content:space-between;align-items:center}
.logo{font-family:"Space Grotesk";font-weight:700;font-size:19px;letter-spacing:1px}
.logo span{color:var(--green)}
.links{display:flex;gap:22px}
.links a{font-size:12px;color:var(--muted);transition:.2s}
.links a:hover{color:var(--green)}
.nav-right{display:flex;align-items:center;gap:12px}
.clock{font-size:11px;color:var(--green);font-variant-numeric:tabular-nums}
.menu-btn{display:none;background:none;color:white;border:1px solid var(--border);border-radius:8px;padding:9px 12px}
.hero{min-height:520px;display:grid;grid-template-columns:1.4fr .8fr;align-items:center;gap:35px;padding:80px 0}
.eyebrow{color:var(--green);font-size:11px;letter-spacing:3px;margin-bottom:20px}
.hero h1{font-family:"Space Grotesk";font-size:clamp(40px,7vw,75px);line-height:1.05;letter-spacing:-3px}
.hero h1 span{color:var(--green)}
.hero p{color:var(--muted);font-size:13px;line-height:1.9;max-width:510px;margin-top:20px}
.actions{display:flex;gap:12px;flex-wrap:wrap;margin-top:28px}
.btn{border-radius:9px;padding:13px 17px;font-size:12px;font-weight:700;display:inline-flex;align-items:center;gap:9px;cursor:pointer;transition:.25s}
.primary{background:var(--green);color:#07120b}
.secondary{border:1px solid var(--border);color:white;background:transparent}
.btn:hover{transform:translateY(-3px)}
.profile-card{background:linear-gradient(145deg,#15251b,#0d1510);border:1px solid rgba(101,230,165,.18);border-radius:20px;padding:24px;position:relative;overflow:hidden}
.profile-card:after{content:"";position:absolute;width:180px;height:180px;background:rgba(101,230,165,.08);filter:blur(50px);right:-60px;top:-60px}
.avatar{width:75px;height:75px;border-radius:20px;object-fit:cover;border:2px solid rgba(101,230,165,.4)}
.status{display:inline-flex;align-items:center;gap:7px;color:var(--green);font-size:10px;margin:17px 0}
.status i{font-size:7px}
.profile-card h3{font-family:"Space Grotesk";font-size:20px}
.profile-card p{font-size:11px;color:var(--muted);margin-top:8px}
.profile-meta{border-top:1px solid var(--border);margin-top:20px;padding-top:17px;display:flex;justify-content:space-between;font-size:10px;color:var(--muted)}
section{padding:60px 0}
.label{color:var(--green);font-size:10px;letter-spacing:3px;margin-bottom:12px}
.heading{font-family:"Space Grotesk";font-size:clamp(26px,5vw,37px);margin-bottom:12px}
.desc{color:var(--muted);font-size:12px;line-height:1.9;max-width:570px;margin-bottom:28px}
.stats{display:grid;grid-template-columns:repeat(4,1fr);gap:13px}
.stat{background:var(--panel);border:1px solid var(--border);border-radius:13px;padding:20px}
.stat i{color:var(--green);font-size:17px}
.stat strong{display:block;font:700 27px "Space Grotesk";margin:13px 0 4px}
.stat small{font-size:10px;color:var(--muted)}
.grid{display:grid;grid-template-columns:repeat(3,1fr);gap:15px}
.card{background:linear-gradient(145deg,var(--panel2),var(--panel));border:1px solid var(--border);padding:22px;border-radius:15px;transition:.3s}
.card:hover{transform:translateY(-5px);border-color:rgba(101,230,165,.4)}
.card-icon{color:var(--green);font-size:22px;margin-bottom:18px}
.card h3{font:600 16px "Space Grotesk";margin-bottom:9px}
.card p{font-size:11px;color:var(--muted);line-height:1.8}
.techs{display:flex;flex-wrap:wrap;gap:10px}
.tech{background:var(--panel);border:1px solid var(--border);padding:11px 14px;border-radius:9px;font-size:11px;color:#d3e4d8;display:flex;align-items:center;gap:9px}
.tech i{color:var(--green)}
.skill-list{display:grid;gap:20px}
.skill-top{display:flex;justify-content:space-between;font-size:11px;margin-bottom:9px}
.skill-top span:last-child{color:var(--green)}
.track{height:6px;background:#1c2920;border-radius:20px;overflow:hidden}
.fill{height:100%;width:0;background:var(--green);border-radius:20px;transition:width 1.3s ease}
.project{overflow:hidden;padding:0}
.project-image{height:145px;display:flex;align-items:center;justify-content:center;background:linear-gradient(135deg,#1b3928,#0c1710);color:rgba(101,230,165,.7);font-size:40px}
.project-body{padding:19px}
.project-body small{color:var(--green);font-size:9px;letter-spacing:2px}
.project-body h3{margin:10px 0}
.project-body p{margin-bottom:15px}
.project-tags{display:flex;gap:6px;flex-wrap:wrap}
.project-tags span{font-size:9px;background:#1b2b20;padding:6px 8px;border-radius:5px;color:#a8c8b3}
.terminal{border:1px solid var(--border);border-radius:14px;overflow:hidden;background:#080e0a}
.term-head{padding:14px 17px;border-bottom:1px solid var(--border);display:flex;justify-content:space-between;color:var(--muted);font-size:10px}
.term-body{padding:20px;font:12px/2 monospace;min-height:180px;overflow-wrap:anywhere}
.term-green{color:var(--green)}
.term-input{display:flex;gap:9px;margin-top:8px}
.term-input span{color:var(--green)}
.term-input input{flex:1;min-width:0;background:none;border:0;outline:0;color:white;font:12px monospace}
.timeline{border-left:1px solid #315d43;margin-left:7px;padding-left:23px}
.event{position:relative;margin-bottom:27px}
.event:before{content:"";position:absolute;left:-28px;top:4px;width:9px;height:9px;border-radius:50%;background:var(--green);box-shadow:0 0 12px var(--green)}
.event small{color:var(--green);font-size:10px}
.event h3{font-size:14px;margin:8px 0}
.event p{font-size:11px;color:var(--muted);line-height:1.8}
.faq{display:grid;gap:10px}
.faq-item{border:1px solid var(--border);background:var(--panel);border-radius:11px;overflow:hidden}
.faq-question{padding:17px;display:flex;justify-content:space-between;cursor:pointer;font-size:12px}
.faq-answer{display:none;padding:0 17px 17px;color:var(--muted);font-size:11px;line-height:1.8}
.faq-item.active .faq-answer{display:block}
.faq-item.active .faq-question i{transform:rotate(180deg)}
.quote{text-align:center;border:1px solid var(--border);background:radial-gradient(ellipse at center,rgba(101,230,165,.08),transparent 70%);padding:35px 22px;border-radius:16px}
.quote i{font-size:23px;color:var(--green);margin-bottom:15px}
.quote p{font:600 19px "Space Grotesk";line-height:1.6}
.quote small{display:block;color:var(--muted);margin-top:13px;font-size:10px}
.contact{text-align:center;padding:40px 20px;border:1px solid rgba(101,230,165,.2);border-radius:18px;background:linear-gradient(145deg,#122319,#0b120d)}
.contact h2{font:700 30px "Space Grotesk";margin-bottom:12px}
.contact p{font-size:12px;color:var(--muted);margin-bottom:22px}
footer{border-top:1px solid var(--border);padding:25px 0;color:var(--muted);font-size:10px;text-align:center}
.reveal{opacity:0;transform:translateY(20px);transition:opacity .7s ease,transform .7s ease}
.reveal.visible{opacity:1;transform:translateY(0)}
#top{position:fixed;bottom:20px;right:18px;width:42px;height:42px;border:1px solid var(--border);background:var(--panel2);color:var(--green);border-radius:12px;cursor:pointer;opacity:0;pointer-events:none;transition:.3s;z-index:90}
#top.show{opacity:1;pointer-events:auto}
@media(max-width:760px){
 .hero{grid-template-columns:1fr;padding:60px 0;gap:30px}
 .profile-card{max-width:420px}
 .grid{grid-template-columns:repeat(2,1fr)}
 .stats{grid-template-columns:repeat(2,1fr)}
 .links{display:none;position:absolute;top:68px;left:0;right:0;background:#0b120e;padding:20px;flex-direction:column;border-bottom:1px solid var(--border)}
 .links.open{display:flex}
 .menu-btn{display:block}
}
@media(max-width:480px){
 .grid{grid-template-columns:1fr}
 .hero h1{letter-spacing:-1.7px}
 section{padding:45px 0}
 .stat{padding:16px}
 .stat strong{font-size:23px}
}
@media(prefers-reduced-motion:reduce){
 *,*::before,*::after{animation:none!important;transition:none!important}
 .reveal{opacity:1;transform:none}
}
</style>
</head>

<body>
<div id="progress"></div>

<nav>
 <div class="container nav">
  <a href="#" class="logo">FITAN<span>.</span>RENDA</a>
  <div class="links" id="links">
   <a href="#about">About</a>
   <a href="#skills">Skills</a>
   <a href="#projects">Projects</a>
   <a href="#terminal">Terminal</a>
   <a href="#contact">Contact</a>
  </div>
  <div class="nav-right">
   <div class="clock" id="clock">00:00:00</div>
   <button class="menu-btn" onclick="toggleMenu()" aria-label="Menu"><i class="fa-solid fa-bars"></i></button>
  </div>
 </div>
</nav>

<header class="container hero">
 <div>
  <div class="eyebrow">WELCOME TO MY DIGITAL SPACE</div>
  <h1>Turning ideas<br>into <span>digital things.</span></h1>
  <p>Halo, saya Fitan Renda. Seorang tech enthusiast yang terus belajar, bereksperimen, dan membangun project di dunia teknologi.</p>
  <div class="actions">
   <a href="#projects" class="btn primary">Explore Projects <i class="fa-solid fa-arrow-right"></i></a>
   <a href="#contact" class="btn secondary">Let's Connect</a>
  </div>
 </div>

 <div class="profile-card">
  <img class="avatar" src="https://iili.io/oqLznHJ.jpg" alt="Profile Fitan Renda">
  <div class="status"><i class="fa-solid fa-circle"></i> AVAILABLE FOR LEARNING</div>
  <h3>Fitan Renda</h3>
  <p>Web Developer · Technology Enthusiast</p>
  <div class="profile-meta">
   <span><i class="fa-solid fa-location-dot"></i> Indonesia</span>
   <span><i class="fa-solid fa-code"></i> Developer</span>
  </div>
 </div>
</header>

<main class="container">

<section class="reveal" id="about">
 <div class="label">01 / OVERVIEW</div>
 <h2 class="heading">Developer dashboard.</h2>
 <p class="desc">Sebuah gambaran singkat tentang perjalanan dan aktivitas saya di dunia teknologi.</p>
 <div class="stats">
  <div class="stat"><i class="fa-solid fa-code"></i><strong>HTML</strong><small>Web development</small></div>
  <div class="stat"><i class="fa-brands fa-node-js"></i><strong>Node.js</strong><small>Backend experiments</small></div>
  <div class="stat"><i class="fa-solid fa-server"></i><strong>Linux</strong><small>Server environment</small></div>
  <div class="stat"><i class="fa-solid fa-lightbulb"></i><strong>∞</strong><small>Learning mindset</small></div>
 </div>
</section>

<section class="reveal" id="skills">
 <div class="label">02 / TECHNOLOGY</div>
 <h2 class="heading">Tools I explore.</h2>
 <p class="desc">Teknologi yang menjadi bagian dari proses belajar dan eksperimen.</p>
 <div class="techs">
  <div class="tech"><i class="fa-brands fa-html5"></i> HTML5</div>
  <div class="tech"><i class="fa-brands fa-css3-alt"></i> CSS3</div>
  <div class="tech"><i class="fa-brands fa-js"></i> JavaScript</div>
  <div class="tech"><i class="fa-brands fa-node-js"></i> Node.js</div>
  <div class="tech"><i class="fa-brands fa-linux"></i> Linux</div>
  <div class="tech"><i class="fa-brands fa-github"></i> GitHub</div>
  <div class="tech"><i class="fa-solid fa-terminal"></i> Terminal</div>
  <div class="tech"><i class="fa-solid fa-database"></i> Database</div>
 </div>
</section>

<section class="reveal">
 <div class="label">03 / SKILL DEVELOPMENT</div>
 <h2 class="heading">Learning progress.</h2>
 <p class="desc">Contoh visual skill. Persentase ini hanya demo, bukan hasil penilaian kemampuan.</p>
 <div class="skill-list">
  <div><div class="skill-top"><span>HTML & CSS</span><span>Learning</span></div><div class="track"><div class="fill" data-width="82%"></div></div></div>
  <div><div class="skill-top"><span>JavaScript</span><span>Learning</span></div><div class="track"><div class="fill" data-width="65%"></div></div></div>
  <div><div class="skill-top"><span>Node.js</span><span>Learning</span></div><div class="track"><div class="fill" data-width="55%"></div></div></div>
  <div><div class="skill-top"><span>Linux & VPS</span><span>Learning</span></div><div class="track"><div class="fill" data-width="70%"></div></div></div>
 </div>
</section>

<section class="reveal" id="projects">
 <div class="label">04 / SELECTED WORKS</div>
 <h2 class="heading">Featured projects.</h2>
 <p class="desc">Tempat menampilkan karya yang pernah dibuat dan dikembangkan.</p>
 <div class="grid">
  <div class="card project">
   <div class="project-image"><i class="fa-solid fa-server"></i></div>
   <div class="project-body"><small>SERVER MANAGEMENT</small><h3>Hosting Management</h3><p>Konsep pengelolaan server dan layanan hosting berbasis web.</p><div class="project-tags"><span>Node.js</span><span>Linux</span><span>Web</span></div></div>
  </div>
  <div class="card project">
   <div class="project-image"><i class="fa-brands fa-telegram"></i></div>
   <div class="project-body"><small>AUTOMATION</small><h3>Telegram Bot</h3><p>Eksperimen bot untuk membantu aktivitas dan otomatisasi.</p><div class="project-tags"><span>JavaScript</span><span>API</span></div></div>
  </div>
  <div class="card project">
   <div class="project-image"><i class="fa-solid fa-globe"></i></div>
   <div class="project-body"><small>WEB DEVELOPMENT</small><h3>Personal Website</h3><p>Website personal dengan desain responsif dan pengalaman modern.</p><div class="project-tags"><span>HTML</span><span>CSS</span><span>JS</span></div></div>
  </div>
 </div>
</section>

<section class="reveal">
 <div class="label">05 / EXPERIENCE</div>
 <h2 class="heading">My journey.</h2>
 <p class="desc">Perjalanan belajar yang terus berkembang.</p>
 <div class="timeline">
  <div class="event"><small>THE BEGINNING</small><h3>Discovering Technology</h3><p>Mulai mengenal dunia komputer dan teknologi digital.</p></div>
  <div class="event"><small>EXPLORATION</small><h3>Learning Development</h3><p>Mengenal HTML, CSS, JavaScript, Node.js, dan Linux.</p></div>
  <div class="event"><small>BUILDING</small><h3>Creating Real Projects</h3><p>Mencoba membangun berbagai project dan belajar dari setiap kesalahan.</p></div>
 </div>
</section>

<section class="reveal" id="terminal">
 <div class="label">06 / INTERACTIVE TERMINAL</div>
 <h2 class="heading">Developer terminal.</h2>
 <p class="desc">Coba ketik <b>help</b> untuk melihat perintah demo.</p>
 <div class="terminal">
  <div class="term-head"><span><i class="fa-solid fa-terminal"></i> rendzz@portfolio</span><span>DEMO TERMINAL</span></div>
  <div class="term-body">
   <div id="output"><span class="term-green">Welcome to Fitan Renda terminal.</span><br>Type <b>help</b> to begin.</div>
   <div class="term-input"><span>visitor@site:~$</span><input id="command" placeholder="type a command..." autocomplete="off"></div>
  </div>
 </div>
</section>

<section class="reveal">
 <div class="label">07 / PROJECT CHANGELOG</div>
 <h2 class="heading">Latest updates.</h2>
 <p class="desc">Contoh catatan perkembangan website dan project.</p>
 <div class="grid">
  <div class="card"><div class="card-icon"><i class="fa-solid fa-wand-magic-sparkles"></i></div><h3>UI Enhancement</h3><p>Penyempurnaan tampilan dan pengalaman pengguna.</p></div>
  <div class="card"><div class="card-icon"><i class="fa-solid fa-mobile-screen"></i></div><h3>Responsive Layout</h3><p>Penyesuaian tampilan untuk berbagai ukuran layar.</p></div>
  <div class="card"><div class="card-icon"><i class="fa-solid fa-gauge-high"></i></div><h3>Performance</h3><p>Fokus pada animasi ringan dan loading yang efisien.</p></div>
 </div>
</section>

<section class="reveal">
 <div class="label">08 / FAQ</div>
 <h2 class="heading">Frequently asked questions.</h2>
 <div class="faq">
  <div class="faq-item"><div class="faq-question" onclick="toggleFaq(this)">Apa yang sedang dipelajari? <i class="fa-solid fa-chevron-down"></i></div><div class="faq-answer">Web development, JavaScript, Node.js, Linux, dan teknologi server.</div></div>
  <div class="faq-item"><div class="faq-question" onclick="toggleFaq(this)">Apakah menerima project? <i class="fa-solid fa-chevron-down"></i></div><div class="faq-answer">Bagian ini bisa diubah sesuai ketersediaan dan jenis project yang ingin diterima.</div></div>
  <div class="faq-item"><div class="faq-question" onclick="toggleFaq(this)">Apa prinsip dalam belajar? <i class="fa-solid fa-chevron-down"></i></div><div class="faq-answer">Terus belajar, mencoba, memperbaiki kesalahan, dan berkembang secara konsisten.</div></div>
 </div>
</section>

<section class="reveal">
 <div class="quote"><i class="fa-solid fa-quote-left"></i><p>"Tidak tamat sekolah gapapa, asal tidak berhenti belajar."</p><small>— PERSONAL PRINCIPLE</small></div>
</section>

<section class="reveal" id="contact">
 <div class="contact">
  <div class="label">09 / GET IN TOUCH</div>
  <h2>Let's create something.</h2>
  <p>Terbuka untuk ide, diskusi, dan kolaborasi project.</p>
  <button class="btn primary" onclick="copyEmail()"><i class="fa-regular fa-copy"></i> Copy Email</button>
  <div id="copyStatus" style="font-size:10px;color:#65e6a5;margin-top:12px"></div>
 </div>
</section>

</main>

<footer>
 <div class="container">
  <div style="font-family:'Space Grotesk';font-size:16px;color:white;margin-bottom:9px">FITAN<span style="color:#65e6a5">.</span>RENDA</div>
  © 2026 Fitan Renda. Built with curiosity and code.
 </div>
</footer>

<button id="top" onclick="window.scrollTo({top:0,behavior:'smooth'})" aria-label="Back to top"><i class="fa-solid fa-arrow-up"></i></button>

<script>
const observer = new IntersectionObserver(entries => {
 entries.forEach(entry => {
  if(entry.isIntersecting) {
   entry.target.classList.add("visible");
   entry.target.querySelectorAll(".fill").forEach(bar => {
    bar.style.width = bar.dataset.width;
   });
  } else {
   entry.target.classList.remove("visible");
   entry.target.querySelectorAll(".fill").forEach(bar => {
    bar.style.width = "0";
   });
  }
 });
},{threshold:.12});

document.querySelectorAll(".reveal").forEach(el=>observer.observe(el));

function updateClock() {
 document.getElementById("clock").textContent =
 new Intl.DateTimeFormat("id-ID",{
  timeZone:"Asia/Jakarta",
  hour:"2-digit",minute:"2-digit",second:"2-digit",
  hour12:false
 }).format(new Date());
}
updateClock();
setInterval(updateClock,1000);

window.addEventListener("scroll",()=>{
 const max=document.documentElement.scrollHeight-innerHeight;
 document.getElementById("progress").style.width =
 (max>0 ? scrollY/max*100 : 0)+"%";
 document.getElementById("top").classList.toggle("show",scrollY>400);
});

function toggleMenu(){
 document.getElementById("links").classList.toggle("open");
}

document.querySelectorAll(".links a").forEach(a=>{
 a.addEventListener("click",()=>document.getElementById("links").classList.remove("open"));
});

function toggleFaq(el){
 el.parentElement.classList.toggle("active");
}

const input=document.getElementById("command");
const output=document.getElementById("output");

function escapeHTML(text){
 return text.replace(/[&<>"']/g,c=>({
  "&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"
 }[c]));
}

input.addEventListener("keydown",e=>{
 if(e.key!=="Enter")return;
 const cmd=input.value.trim().toLowerCase();
 if(!cmd)return;

 if(cmd==="clear"){
  output.innerHTML="";
  input.value="";
  return;
 }

 const commands={
  help:"Commands: help, about, skills, projects, contact, clear",
  about:"I'm Fitan Renda — technology enthusiast.",
  skills:"Exploring HTML, CSS, JavaScript, Node.js and Linux.",
  projects:"Projects: Hosting Management, Telegram Bot, Personal Website.",
  contact:"Scroll down to the contact section to get in touch."
 };

 const response=commands[cmd]||"Command not found. Type help.";
 output.innerHTML += "<br><span class='term-green'>visitor@site:~$</span> "+escapeHTML(cmd)+"<br>"+escapeHTML(response);
 input.value="";
});

async function copyEmail(){
 const email="hello@example.com";
 try {
  await navigator.clipboard.writeText(email);
  document.getElementById("copyStatus").textContent="Email copied!";
 } catch {
  document.getElementById("copyStatus").textContent="Clipboard tidak tersedia di browser ini.";
 }
}
</script>
</body>
</html>
HTML

echo "[3/5] Memeriksa file HTML..."
if ! grep -q "FITAN RENDA" "$TEMP_FILE"; then
  echo "[ERROR] HTML tidak valid atau tidak lengkap."
  exit 1
fi

echo "[4/5] Memasang HTML baru..."
chmod --reference="$HTML_FILE" "$TEMP_FILE"
chown --reference="$HTML_FILE" "$TEMP_FILE"
mv "$TEMP_FILE" "$HTML_FILE"

echo "[5/5] Mengecek konfigurasi Nginx..."
if nginx -t; then
  systemctl reload nginx
  echo
  echo "=========================================="
  echo "[SUCCESS] FITAN RENDA V4 BERHASIL DIPASANG"
  echo "=========================================="
  echo "Website : $WEB_DIR"
  echo "Backup  : $BACKUP"
  echo "Nginx   : Reload berhasil"
else
  echo "[ERROR] Nginx test gagal. Mengembalikan HTML lama..."
  cp -a "$BACKUP" "$HTML_FILE"
  nginx -t || true
  exit 1
fi
