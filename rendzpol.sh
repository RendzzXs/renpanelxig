
#!/bin/bash
set -e

# ==========================================
# FITAN RENDA PORTFOLIO V3
# LUXURY DEVICE INFORMATION UPDATE
# ==========================================

if [ "$EUID" -ne 0 ]; then
    echo "Jalankan sebagai root!"
    exit 1
fi

WEB="/var/www/fitan-renda"

echo "======================================"
echo "   FITAN RENDA PORTFOLIO V3"
echo "======================================"

# Cari folder lama
if [ ! -f "$WEB/index.html" ]; then
    echo "Mencari portfolio sebelumnya..."

    mapfile -t FOUND < <(
        grep -rlil "FITAN RENDA" /var/www \
        --include="index.html" 2>/dev/null |
        sed 's|/index.html$||' |
        sort -u
    )

    if [ "${#FOUND[@]}" -eq 1 ]; then
        WEB="${FOUND[0]}"
    else
        echo "Folder portfolio tidak ditemukan."
        exit 1
    fi
fi

echo "Folder: $WEB"

# Backup
cp "$WEB/index.html" \
"$WEB/index.html.v2-backup-$(date +%Y%m%d-%H%M%S)"

echo "[1/3] Applying mobile CSS fixes..."

cat > /tmp/fitan-v3.py <<'PYTHON'
from pathlib import Path

file = Path("/var/www/fitan-renda/index.html")

# Folder bisa berbeda jika ditemukan otomatis
import os
file = Path(os.environ["WEB"]) / "index.html"

html = file.read_text(encoding="utf-8")

if "FITAN_V3_LUXURY" in html:
    print("V3 sudah terpasang. Tidak ada duplikasi.")
    raise SystemExit(0)

css = r"""
/* =====================================
   FITAN V3 LUXURY MOBILE FIX
===================================== */

/* Prevent horizontal clipping */
html, body {
    width: 100%;
    max-width: 100%;
    overflow-x: clip;
}

.container,
.hero,
.hero-content,
section,
.grid,
.card {
    min-width: 0;
    max-width: 100%;
}

h1, h2, h3, p {
    overflow-wrap: break-word;
    word-wrap: break-word;
}

h1 {
    letter-spacing: -1.5px;
    max-width: 100%;
}

/* No oversized horizontal movement */
.reveal.left,
.reveal.right {
    transform: translate3d(0, 18px, 0);
}

.reveal.up {
    transform: translate3d(0, 18px, 0);
}

.reveal.visible {
    transform: translate3d(0, 0, 0);
}

/* Keep image inside viewport */
.profile-wrap {
    width: min(100%, 290px);
}

.profile {
    max-width: 100%;
}

/* Luxury device panel */
.device-panel {
    position: relative;
    margin: 35px 0 25px;
    padding: 25px;
    overflow: hidden;
    border: 1px solid rgba(103,255,155,.17);
    border-radius: 18px;
    background:
        linear-gradient(145deg,
        rgba(19,30,23,.98),
        rgba(9,15,11,.98));
    box-shadow: 0 12px 45px rgba(0,0,0,.18);
}

.device-panel::before {
    content: "";
    position: absolute;
    top: -90px;
    right: -70px;
    width: 190px;
    height: 190px;
    border-radius: 50%;
    background: var(--green);
    filter: blur(90px);
    opacity: .09;
    pointer-events: none;
}

.device-heading {
    position: relative;
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 12px;
    margin-bottom: 23px;
}

.device-heading h3 {
    font-family: "Space Grotesk", sans-serif;
    font-size: 17px;
}

.device-heading h3 span {
    color: var(--green);
}

.device-live {
    color: var(--green);
    font-size: 9px;
    letter-spacing: 1px;
    white-space: nowrap;
}

.device-live i {
    font-size: 7px;
    margin-right: 5px;
}

.device-grid {
    position: relative;
    display: grid;
    grid-template-columns: repeat(3, minmax(0, 1fr));
    gap: 12px;
}

.device-item {
    min-width: 0;
    padding: 17px 13px;
    border-radius: 12px;
    border: 1px solid rgba(103,255,155,.10);
    background: rgba(255,255,255,.025);
}

.device-item i {
    display: block;
    color: var(--green);
    font-size: 17px;
    margin-bottom: 14px;
}

.device-label {
    color: var(--muted);
    font-size: 9px;
    letter-spacing: 1px;
    margin-bottom: 8px;
    text-transform: uppercase;
}

.device-value {
    color: var(--text);
    font-size: 12px;
    font-weight: 700;
    line-height: 1.6;
    overflow-wrap: anywhere;
}

.device-note {
    position: relative;
    margin-top: 18px;
    color: var(--muted);
    font-size: 10px;
    line-height: 1.8;
}

.device-note i {
    color: var(--green);
    margin-right: 5px;
}

.device-credit {
    position: relative;
    text-align: center;
    color: var(--muted);
    font-size: 9px;
    letter-spacing: 1px;
    margin-top: 20px;
}

.device-credit span {
    color: var(--green);
}

@media(max-width: 700px) {
    .container {
        padding-left: 19px;
        padding-right: 19px;
    }

    h1 {
        font-size: clamp(38px, 11vw, 49px);
        letter-spacing: -1.3px;
        line-height: 1.12;
    }

    .desc,
    .subtitle,
    .card p {
        max-width: 100%;
        overflow-wrap: anywhere;
    }

    .device-panel {
        padding: 19px 15px;
        margin-top: 25px;
    }

    .device-grid {
        grid-template-columns: 1fr;
        gap: 10px;
    }

    .device-item {
        display: grid;
        grid-template-columns: 30px 1fr;
        column-gap: 10px;
        align-items: center;
        padding: 13px;
    }

    .device-item i {
        grid-row: span 2;
        margin: 0;
        font-size: 19px;
    }

    .device-label {
        margin: 0 0 3px;
    }

    .device-value {
        font-size: 12px;
    }

    .device-heading h3 {
        font-size: 15px;
    }
}
"""

panel = r"""
<!-- FITAN V3 LUXURY DEVICE INFORMATION -->

<section class="device-panel reveal up" id="deviceInfo">

    <div class="device-heading">
        <h3>
            <i class="fa-solid fa-microchip"
               style="color:var(--green)"></i>
            Device <span>Information</span>
        </h3>

        <div class="device-live">
            <i class="fa-solid fa-circle"></i>
            LIVE SYSTEM
        </div>
    </div>

    <div class="device-grid">

        <div class="device-item">
            <i class="fa-solid fa-globe"></i>
            <div class="device-label">Your IP</div>
            <div class="device-value" id="visitorIP">
                Detecting...
            </div>
        </div>

        <div class="device-item">
            <i class="fa-solid fa-battery-half"></i>
            <div class="device-label">Your Battery</div>
            <div class="device-value" id="visitorBattery">
                Checking...
            </div>
        </div>

        <div class="device-item">
            <i class="fa-solid fa-mobile-screen-button"></i>
            <div class="device-label">Your Device</div>
            <div class="device-value" id="visitorDevice">
                Detecting...
            </div>
        </div>

    </div>

    <div class="device-note">
        <i class="fa-solid fa-shield-halved"></i>
        Informasi perangkat ditampilkan untuk sesi browser ini.
        Status baterai bergantung pada dukungan perangkat.
    </div>

    <div class="device-credit">
        POWERED BY <span>FITAN RENDA</span> · 2026
    </div>

</section>
"""

js = r"""
<!-- FITAN V3 DEVICE DETECTION -->

<script>
(() => {
    "use strict";

    const get = id => document.getElementById(id);

    const ipElement = get("visitorIP");
    const batteryElement = get("visitorBattery");
    const deviceElement = get("visitorDevice");

    // DEVICE DETECTION

    function detectDevice() {
        const ua = navigator.userAgent || "";

        if (/iPhone/i.test(ua)) return "Apple iPhone";
        if (/iPad/i.test(ua)) return "Apple iPad";
        if (/Android/i.test(ua)) {
            if (/Mobile/i.test(ua)) return "Android Phone";
            return "Android Tablet";
        }
        if (/Windows/i.test(ua)) return "Windows PC";
        if (/Macintosh|Mac OS X/i.test(ua)) return "Apple Mac";
        if (/Linux/i.test(ua)) return "Linux Device";

        return "Unknown Device";
    }

    deviceElement.textContent = detectDevice();

    // PUBLIC IP

    async function loadIP() {
        try {
            const response = await fetch(
                "https://api.ipify.org?format=json",
                { cache: "no-store" }
            );

            if (!response.ok) throw new Error("IP unavailable");

            const data = await response.json();

            ipElement.textContent = data.ip || "Unavailable";

        } catch (error) {
            ipElement.textContent = "Unavailable";
        }
    }

    // BATTERY

    async function loadBattery() {
        if (!navigator.getBattery) {
            batteryElement.textContent = "Not supported";
            return;
        }

        try {
            const battery = await navigator.getBattery();

            function updateBattery() {
                const percentage =
                    Math.round(battery.level * 100);

                const status = battery.charging
                    ? "Charging"
                    : "Not charging";

                batteryElement.textContent =
                    percentage + "% · " + status;
            }

            updateBattery();

            battery.addEventListener(
                "levelchange", updateBattery
            );

            battery.addEventListener(
                "chargingchange", updateBattery
            );

        } catch (error) {
            batteryElement.textContent = "Unavailable";
        }
    }

    loadIP();
    loadBattery();

})();
</script>
"""

# Insert CSS before closing style
if "</style>" not in html:
    raise SystemExit("Tag </style> tidak ditemukan!")

html = html.replace(
    "</style>",
    css + "\n</style>",
    1
)

# Insert panel before body closing
if "</body>" not in html:
    raise SystemExit("Tag </body> tidak ditemukan!")

html = html.replace(
    "</body>",
    panel + "\n" + js + "\n</body>",
    1
)

file.write_text(html, encoding="utf-8")

print("CSS V3 berhasil dipasang.")
print("Device panel berhasil dipasang.")
print("JavaScript device detection berhasil dipasang.")
PYTHON

export WEB
python3 /tmp/fitan-v3.py

echo "[2/3] Setting permissions..."

chown www-data:www-data "$WEB/index.html"
chmod 644 "$WEB/index.html"

echo "[3/3] Reloading Nginx..."

nginx -t
systemctl reload nginx

rm -f /tmp/fitan-v3.py

echo ""
echo "======================================"
echo "       FITAN RENDA V3 SUCCESS"
echo "======================================"
echo "Folder : $WEB"
echo "Mobile : FIXED"
echo "IP     : ENABLED"
echo "Battery: ENABLED"
echo "Device : ENABLED"
echo "Design : LUXURY DARK GLASS"
echo "======================================"
