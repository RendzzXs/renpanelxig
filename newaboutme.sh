
#!/bin/bash
set -e

# ==========================================
# FITAN RENDA | PORTFOLIO V2
# LIGHTWEIGHT ANIMATION EDITION
# UBUNTU 22.04+
# ==========================================

if [ "$EUID" -ne 0 ]; then
    echo "Jalankan sebagai root!"
    exit 1
fi

GREEN='\033[0;32m'
CYAN='\033[0;36m'
RED='\033[0;31m'
NC='\033[0m'

echo "=========================================="
echo "       FITAN RENDA PORTFOLIO V2"
echo "=========================================="

# Cari folder sebelumnya
WEB="/var/www/fitan-renda"

if [ ! -d "$WEB" ]; then
    echo "Mencari folder portfolio sebelumnya..."

    mapfile -t FOUND < <(
        grep -rlil "FITAN RENDA" /var/www \
        --include="index.html" 2>/dev/null |
        sed 's|/index.html$||' |
        sort -u
    )

    if [ "${#FOUND[@]}" -eq 1 ]; then
        WEB="${FOUND[0]}"
    elif [ "${#FOUND[@]}" -gt 1 ]; then
        echo "Ditemukan beberapa folder:"
        printf '%s\n' "${FOUND[@]}"
        read -rp "Masukkan folder yang ingin diperbarui: " WEB
    else
        mkdir -p "$WEB"
    fi
fi

if [ ! -d "$WEB" ]; then
    echo -e "${RED}Folder tidak ditemukan!${NC}"
    exit 1
fi

echo -e "${GREEN}Folder ditemukan: $WEB${NC}"

# Backup HTML sebelumnya
if [ -f "$WEB/index.html" ]; then
    cp "$WEB/index.html" \
       "$WEB/index.html.backup-$(date +%Y%m%d-%H%M%S)"
fi

echo "[1/3] Updating portfolio HTML..."

cat > "$WEB/index.html" <<'HTML'
<!DOCTYPE html>
<html lang="id">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="theme-color" content="#080b09">

<title>Fitan Renda | Personal Portfolio</title>

<meta name="description" content="Personal portfolio Fitan Renda - Technology, Programming and Digital Development.">

<link rel="preconnect" href="https://fonts.googleapis.com">
<link rel="preconnect" href="https://fonts.gstatic.com" crossorigin>

<link href="https://fonts.googleapis.com/css2?family=Inter:wght@400;500;600;700;800&family=Space+Grotesk:wght@400;500;600;700&display=swap" rel="stylesheet">

<link rel="stylesheet" href="https://cdnjs.cloudflare.com/ajax/libs/font-awesome/6.5.2/css/all.min.css">

<style>
:root {
    --bg: #080b09;
    --card: #101713;
    --green: #67ff9b;
    --text: #f2fff6;
    --muted: #91a398;
    --border: #23362a;
}

* {
    margin: 0;
    padding: 0;
    box-sizing: border-box;
}

html {
    scroll-behavior: smooth;
    scroll-padding-top: 90px;
}

body {
    background: var(--bg);
    color: var(--text);
    font-family: Inter, sans-serif;
    overflow-x: hidden;
}

body::before {
    content: "";
    position: fixed;
    width: 350px;
    height: 350px;
    top: 10%;
    left: -180px;
    background: #67ff9b;
    opacity: .045;
    filter: blur(110px);
    border-radius: 50%;
    pointer-events: none;
    z-index: -1;
}

body::after {
    content: "";
    position: fixed;
    width: 350px;
    height: 350px;
    right: -180px;
    bottom: 0;
    background: #00ff85;
    opacity: .035;
    filter: blur(110px);
    border-radius: 50%;
    pointer-events: none;
    z-index: -1;
}

a {
    text-decoration: none;
    color: inherit;
}

button {
    font-family: inherit;
}

/* NAVBAR */

nav {
    position: fixed;
    top: 0;
    left: 0;
    width: 100%;
    z-index: 100;
    display: flex;
    align-items: center;
    justify-content: space-between;
    padding: 20px 8%;
    background: rgba(8, 11, 9, .82);
    backdrop-filter: blur(18px);
    -webkit-backdrop-filter: blur(18px);
    border-bottom: 1px solid rgba(103,255,155,.09);
    transition: .3s ease;
}

nav.scrolled {
    padding-top: 14px;
    padding-bottom: 14px;
    background: rgba(8,11,9,.96);
}

.logo {
    font-family: "Space Grotesk", sans-serif;
    font-weight: 800;
    font-size: 19px;
    letter-spacing: -1px;
}

.logo span {
    color: var(--green);
}

.nav-status {
    color: var(--green);
    font-size: 10px;
    letter-spacing: 1px;
}

.nav-status i {
    font-size: 7px;
    margin-right: 6px;
    animation: blink 1.5s infinite;
}

@keyframes blink {
    50% { opacity: .25; }
}

/* CONTAINER */

.container {
    max-width: 1050px;
    margin: auto;
    padding: 120px 24px 65px;
}

/* HERO */

.hero {
    display: grid;
    grid-template-columns: 1.4fr .8fr;
    gap: 50px;
    align-items: center;
    min-height: 480px;
}

.tag {
    color: var(--green);
    font-size: 10px;
    letter-spacing: 3px;
    font-weight: 700;
    margin-bottom: 20px;
}

h1 {
    font-family: "Space Grotesk", sans-serif;
    font-size: clamp(43px, 7vw, 76px);
    line-height: 1.08;
    letter-spacing: -3px;
    margin-bottom: 22px;
}

h1 span,
.section-title span {
    color: var(--green);
}

.desc {
    color: var(--muted);
    font-size: 13px;
    line-height: 2;
    max-width: 500px;
}

.profile-wrap {
    position: relative;
    max-width: 290px;
    margin: auto;
}

.profile-wrap::before {
    content: "";
    position: absolute;
    inset: -12px;
    border: 1px solid rgba(103,255,155,.2);
    border-radius: 32px;
    transform: rotate(5deg);
}

.profile {
    position: relative;
    display: block;
    width: 100%;
    aspect-ratio: 1;
    object-fit: cover;
    border-radius: 24px;
    border: 1px solid var(--green);
    box-shadow: 0 0 55px #67ff9b20;
}

.buttons {
    display: flex;
    gap: 12px;
    margin-top: 28px;
    flex-wrap: wrap;
}

.btn {
    display: inline-flex;
    align-items: center;
    justify-content: center;
    gap: 9px;
    padding: 13px 19px;
    border-radius: 9px;
    font-size: 11px;
    font-weight: 800;
    background: var(--green);
    color: #061009;
    transition: .25s;
}

.btn:hover {
    transform: translateY(-4px);
    box-shadow: 0 8px 25px #67ff9b30;
}

.btn.secondary {
    color: var(--green);
    background: transparent;
    border: 1px solid var(--border);
}

.btn.secondary:hover {
    border-color: var(--green);
}

/* SECTIONS */

section {
    margin-top: 100px;
}

.section-title {
    font-family: "Space Grotesk", sans-serif;
    font-size: clamp(27px, 4vw, 36px);
    letter-spacing: -1px;
    margin-bottom: 13px;
}

.subtitle {
    color: var(--muted);
    font-size: 12px;
    line-height: 2;
    max-width: 600px;
}

/* GRID */

.grid {
    display: grid;
    grid-template-columns: repeat(2, 1fr);
    gap: 16px;
    margin-top: 30px;
}

.card {
    position: relative;
    overflow: hidden;
    background: linear-gradient(145deg, #111a14, #0d120f);
    border: 1px solid var(--border);
    padding: 27px;
    border-radius: 16px;
    transition: transform .3s ease, border-color .3s ease;
}

.card::before {
    content: "";
    position: absolute;
    width: 100px;
    height: 100px;
    right: -60px;
    top: -60px;
    background: var(--green);
    opacity: .04;
    filter: blur(35px);
    border-radius: 50%;
    transition: .3s;
}

.card:hover {
    transform: translateY(-6px);
    border-color: rgba(103,255,155,.55);
}

.card:hover::before {
    opacity: .2;
}

.card i {
    color: var(--green);
    font-size: 22px;
    margin-bottom: 19px;
}

.card h3 {
    font-size: 15px;
    margin-bottom: 12px;
}

.card p {
    color: var(--muted);
    font-size: 11px;
    line-height: 2;
}

/* SKILLS */

.skills {
    display: flex;
    flex-wrap: wrap;
    gap: 11px;
    margin-top: 27px;
}

.skill {
    display: flex;
    align-items: center;
    gap: 9px;
    background: var(--card);
    border: 1px solid var(--border);
    color: var(--green);
    padding: 13px 17px;
    border-radius: 9px;
    font-size: 11px;
    transition: .25s;
}

.skill:hover {
    transform: translateY(-4px);
    border-color: var(--green);
    background: #142019;
}

/* PROJECTS */

.project {
    min-height: 180px;
}

/* QUOTE */

.quote-card {
    border-left: 3px solid var(--green);
}

.quote-card .quote-text {
    font-family: "Space Grotesk", sans-serif;
    font-size: 17px;
    color: white;
    line-height: 1.9;
}

.quote-author {
    margin-top: 18px;
    color: var(--green) !important;
}

/* CONTACT */

.contact-card {
    margin-top: 25px;
    padding: 28px;
    border: 1px solid var(--border);
    background: var(--card);
    border-radius: 16px;
}

.contact-card i {
    color: var(--green);
    font-size: 25px;
    margin-bottom: 17px;
}

/* FOOTER */

footer {
    text-align: center;
    padding: 40px 15px;
    border-top: 1px solid var(--border);
    color: var(--muted);
    font-size: 10px;
    line-height: 2.3;
}

footer span {
    color: var(--green);
}

/* SCROLL REVEAL */

.reveal {
    opacity: 0;
    transition:
        opacity .65s ease,
        transform .75s cubic-bezier(.2,.7,.2,1);
    will-change: opacity, transform;
}

.reveal.left {
    transform: translateX(-65px);
}

.reveal.right {
    transform: translateX(65px);
}

.reveal.up {
    transform: translateY(35px);
}

.reveal.visible {
    opacity: 1;
    transform: translate(0, 0);
}

/* STAGGER */

.grid .card:nth-child(2) {
    transition-delay: .08s;
}

.grid .card:nth-child(3) {
    transition-delay: .12s;
}

.grid .card:nth-child(4) {
    transition-delay: .16s;
}

.grid .card:nth-child(5) {
    transition-delay: .20s;
}

.grid .card:nth-child(6) {
    transition-delay: .24s;
}

/* BACK TO TOP */

.back-top {
    position: fixed;
    right: 22px;
    bottom: 22px;
    width: 43px;
    height: 43px;
    display: flex;
    align-items: center;
    justify-content: center;
    border-radius: 12px;
    border: 1px solid var(--green);
    background: #101713;
    color: var(--green);
    cursor: pointer;
    opacity: 0;
    visibility: hidden;
    transform: translateY(12px);
    transition: .3s;
    z-index: 90;
}

.back-top.show {
    opacity: 1;
    visibility: visible;
    transform: translateY(0);
}

.back-top:hover {
    background: var(--green);
    color: #061009;
}

/* MOBILE */

@media(max-width: 700px) {
    nav {
        padding: 18px;
    }

    .container {
        padding: 105px 19px 50px;
    }

    .hero {
        grid-template-columns: 1fr;
        gap: 40px;
        min-height: auto;
    }

    .hero-content {
        order: 2;
    }

    .profile-wrap {
        max-width: 220px;
    }

    h1 {
        font-size: 49px;
    }

    section {
        margin-top: 75px;
    }

    .grid {
        grid-template-columns: 1fr;
    }

    .card {
        padding: 23px;
    }

    .nav-status {
        font-size: 8px;
    }

    .reveal.left {
        transform: translateX(-30px);
    }

    .reveal.right {
        transform: translateX(30px);
    }
}

/* ACCESSIBILITY */

@media(prefers-reduced-motion: reduce) {
    *,
    *::before,
    *::after {
        scroll-behavior: auto !important;
        animation-duration: .01ms !important;
        transition-duration: .01ms !important;
    }

    .reveal {
        opacity: 1;
        transform: none;
    }
}
</style>
</head>

<body>

<nav id="navbar">
    <div class="logo">
        FITAN <span>RENDA.</span>
    </div>

    <div class="nav-status">
        <i class="fa-solid fa-circle"></i>
        PORTFOLIO ONLINE
    </div>
</nav>

<main class="container">

    <!-- HERO -->

    <div class="hero">

        <div class="hero-content">

            <div class="tag reveal left">
                <i class="fa-solid fa-terminal"></i>
                PERSONAL PORTFOLIO
            </div>

            <h1 class="reveal left">
                Hello,<br>
                I'm <span>Fitan.</span>
            </h1>

            <p class="desc reveal left">
                Selamat datang di website personal saya.
                Saya Fitan Renda, berusia 18 tahun,
                berasal dari Semarang, Indonesia.
                Saya memiliki ketertarikan terhadap teknologi,
                dunia digital, dan pengembangan website.
            </p>

            <div class="buttons reveal left">

                <a href="#about" class="btn">
                    <i class="fa-solid fa-user"></i>
                    About Me
                </a>

                <a href="#projects" class="btn secondary">
                    <i class="fa-solid fa-code"></i>
                    My Projects
                </a>

            </div>

        </div>

        <div class="profile-wrap reveal right">
            <img
                class="profile"
                src="https://iili.io/oqLznHJ.jpg"
                alt="Fitan Renda profile"
                loading="eager"
                fetchpriority="high"
            >
        </div>

    </div>

    <!-- ABOUT -->

    <section id="about">

        <div class="tag reveal left">
            01 / INTRODUCTION
        </div>

        <h2 class="section-title reveal left">
            About <span>Ren?</span>
        </h2>

        <p class="subtitle reveal right">
            Kenali sedikit tentang perjalanan, pemikiran,
            minat, dan tujuan saya.
        </p>

        <div class="grid">

            <div class="card reveal left">
                <i class="fa-solid fa-user-astronaut"></i>
                <h3>Who Am I?</h3>
                <p>
                    Nama saya Fitan Renda. Saya adalah seseorang
                    yang tertarik untuk terus belajar, mencoba
                    hal baru, dan mengembangkan kemampuan
                    di bidang teknologi.
                </p>
            </div>

            <div class="card reveal right">
                <i class="fa-solid fa-location-dot"></i>
                <h3>My Origin</h3>
                <p>
                    Saya berasal dari Semarang, Indonesia.
                    Tempat di mana perjalanan dan berbagai
                    pengalaman hidup saya dimulai.
                </p>
            </div>

            <div class="card reveal left">
                <i class="fa-solid fa-laptop-code"></i>
                <h3>My Interest</h3>
                <p>
                    Saya menyukai dunia pemrograman,
                    pengembangan website, server management,
                    teknologi digital, dan eksplorasi software.
                </p>
            </div>

            <div class="card reveal right">
                <i class="fa-solid fa-lightbulb"></i>
                <h3>My Mindset</h3>
                <p>
                    Saya percaya bahwa belajar tidak selalu
                    harus dimulai dari tempat yang sempurna.
                    Konsistensi dan kemauan untuk berkembang
                    jauh lebih berarti.
                </p>
            </div>

            <div class="card reveal left">
                <i class="fa-solid fa-rocket"></i>
                <h3>My Goals</h3>
                <p>
                    Saya ingin terus mengembangkan kemampuan
                    di bidang teknologi, membangun karya digital,
                    dan menciptakan sesuatu yang bermanfaat.
                </p>
            </div>

            <div class="card reveal right">
                <i class="fa-solid fa-infinity"></i>
                <h3>Keep Learning</h3>
                <p>
                    Perjalanan masih panjang. Setiap kesalahan
                    adalah pengalaman dan setiap proses
                    adalah kesempatan untuk berkembang.
                </p>
            </div>

        </div>

    </section>

    <!-- SKILLS -->

    <section id="skills">

        <div class="tag reveal left">
            02 / TECHNOLOGY
        </div>

        <h2 class="section-title reveal left">
            My <span>Skills</span>
        </h2>

        <p class="subtitle reveal right">
            Beberapa teknologi yang saya pelajari dan
            eksplorasi dalam perjalanan digital.
        </p>

        <div class="skills">

            <div class="skill reveal left">
                <i class="fa-brands fa-node-js"></i>
                Node.js
            </div>

            <div class="skill reveal up">
                <i class="fa-brands fa-html5"></i>
                HTML
            </div>

            <div class="skill reveal right">
                <i class="fa-brands fa-css3-alt"></i>
                CSS
            </div>

            <div class="skill reveal left">
                <i class="fa-brands fa-js"></i>
                JavaScript
            </div>

            <div class="skill reveal up">
                <i class="fa-brands fa-linux"></i>
                Linux
            </div>

            <div class="skill reveal right">
                <i class="fa-solid fa-server"></i>
                VPS
            </div>

            <div class="skill reveal left">
                <i class="fa-solid fa-terminal"></i>
                Bash
            </div>

        </div>

    </section>

    <!-- PROJECTS -->

    <section id="projects">

        <div class="tag reveal left">
            03 / MY WORK
        </div>

        <h2 class="section-title reveal left">
            My <span>Projects</span>
        </h2>

        <p class="subtitle reveal right">
            Ruang untuk menampilkan karya, eksperimen,
            dan project digital yang saya bangun.
        </p>

        <div class="grid">

            <div class="card project reveal left">
                <i class="fa-solid fa-cloud"></i>
                <h3>Rendzz Clouds</h3>
                <p>
                    Personal branding dan ruang pengembangan
                    project teknologi berbasis cloud.
                </p>
            </div>

            <div class="card project reveal right">
                <i class="fa-solid fa-robot"></i>
                <h3>Automation Projects</h3>
                <p>
                    Eksperimen membuat bot dan otomatisasi
                    menggunakan JavaScript dan Node.js.
                </p>
            </div>

            <div class="card project reveal left">
                <i class="fa-solid fa-globe"></i>
                <h3>Web Development</h3>
                <p>
                    Mempelajari dan membangun website
                    menggunakan HTML, CSS, dan JavaScript.
                </p>
            </div>

            <div class="card project reveal right">
                <i class="fa-solid fa-server"></i>
                <h3>Server Management</h3>
                <p>
                    Eksplorasi server Linux, VPS,
                    konfigurasi layanan, dan deployment.
                </p>
            </div>

        </div>

    </section>

    <!-- PHILOSOPHY -->

    <section id="philosophy">

        <div class="tag reveal left">
            04 / PERSONAL QUOTE
        </div>

        <h2 class="section-title reveal left">
            My <span>Philosophy</span>
        </h2>

        <div class="card quote-card reveal right">

            <i class="fa-solid fa-quote-left"></i>

            <p class="quote-text">
                "Tidak harus menjadi yang paling hebat
                hari ini. Yang penting terus belajar,
                berkembang, dan tidak berhenti mencoba."
            </p>

            <p class="quote-author">
                — Fitan Renda
            </p>

        </div>

    </section>

    <!-- CONTACT -->

    <section id="contact">

        <div class="tag reveal left">
            05 / GET IN TOUCH
        </div>

        <h2 class="section-title reveal left">
            Let's <span>Connect.</span>
        </h2>

        <p class="subtitle reveal right">
            Terima kasih telah mengunjungi personal portfolio saya.
            Sampai bertemu di perjalanan digital berikutnya.
        </p>

        <div class="contact-card reveal up">
            <i class="fa-solid fa-paper-plane"></i>

            <h3>Thanks For Visiting!</h3>

            <p class="subtitle">
                Keep exploring. Keep creating.
                Keep learning.
            </p>
        </div>

    </section>

</main>

<!-- FOOTER -->

<footer>

    <i class="fa-solid fa-terminal"></i>

    <span>FITAN RENDA</span>

    <br>

    PERSONAL PORTFOLIO · SEMARANG, INDONESIA

    <br>

    © 2026 ALL RIGHTS RESERVED

    <br>

    <i class="fa-solid fa-heart" style="color:#67ff9b"></i>
    Built with passion.

</footer>

<!-- BACK TO TOP -->

<button class="back-top" id="backTop" aria-label="Back to top">
    <i class="fa-solid fa-arrow-up"></i>
</button>

<script>
"use strict";

// =====================================
// FITAN RENDA PORTFOLIO V2
// LIGHTWEIGHT SCROLL ANIMATION
// =====================================

const navbar = document.getElementById("navbar");
const backTop = document.getElementById("backTop");

const reducedMotion = window.matchMedia(
    "(prefers-reduced-motion: reduce)"
).matches;

// NAVBAR + BACK TO TOP

function updateScrollUI() {
    const position = window.scrollY;

    navbar.classList.toggle("scrolled", position > 40);
    backTop.classList.toggle("show", position > 400);
}

window.addEventListener("scroll", updateScrollUI, {
    passive: true
});

updateScrollUI();

// BACK TO TOP

backTop.addEventListener("click", () => {
    window.scrollTo({
        top: 0,
        behavior: reducedMotion ? "instant" : "smooth"
    });
});

// REVEAL ANIMATION

const revealElements = document.querySelectorAll(".reveal");

if ("IntersectionObserver" in window && !reducedMotion) {

    const observer = new IntersectionObserver((entries) => {

        entries.forEach((entry) => {

            if (entry.isIntersecting) {

                entry.target.classList.add("visible");

            } else {

                // Reset supaya animasi dapat diputar ulang
                // saat user kembali scroll ke arah elemen.

                entry.target.classList.remove("visible");

            }

        });

    }, {
        threshold: 0.12,
        rootMargin: "0px 0px -35px 0px"
    });

    revealElements.forEach((element) => {
        observer.observe(element);
    });

} else {

    revealElements.forEach((element) => {
        element.classList.add("visible");
    });

}

// IMAGE FALLBACK

const profile = document.querySelector(".profile");

profile.addEventListener("error", () => {
    profile.style.opacity = "0.3";
});

// YEAR

console.log(
    "%c FITAN RENDA PORTFOLIO V2 ",
    "background:#67ff9b;color:#061009;padding:8px;font-weight:bold;"
);

console.log("Website loaded successfully.");

</script>

</body>
</html>
HTML

echo "[2/3] Setting permissions..."

chown -R www-data:www-data "$WEB"
find "$WEB" -type d -exec chmod 755 {} \;
find "$WEB" -type f -exec chmod 644 {} \;

echo "[3/3] Checking Nginx..."

if command -v nginx >/dev/null 2>&1; then
    nginx -t
    systemctl reload nginx
else
    echo "Nginx tidak ditemukan. HTML berhasil diperbarui."
fi

echo ""
echo "=========================================="
echo "       UPDATE SUCCESSFUL!"
echo "=========================================="
echo -e "${GREEN}Portfolio V2 berhasil diperbarui!${NC}"
echo ""
echo "Folder   : $WEB"
echo "File     : index.html"
echo "Backup   : index.html.backup-*"
echo "Server   : NGINX"
echo "Animation: Scroll Reveal"
echo "=========================================="
