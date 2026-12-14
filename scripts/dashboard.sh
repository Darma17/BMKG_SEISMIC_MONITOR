#!/bin/bash

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BASE_DIR="$(dirname "$SCRIPT_DIR")"

DATE=$(date +%F)
CLEAN_DIR="$BASE_DIR/data/clean/$DATE"
CSV="$CLEAN_DIR/gempa.csv"
SUMMARY="$CLEAN_DIR/summary.txt"
LOG_FILE="$BASE_DIR/logs/dashboard.log"

WEB_DIR="${WEB_DIR:-/var/www/dashboard}"
DL_DIR="$WEB_DIR/downloads"
SIMPAN_CSV=7

mkdir -p "$BASE_DIR/logs"

log() {
    	echo "[$(date '+%F %T')] $1" | tee -a "$LOG_FILE"
}

tulis_status() {
    	if [ -d "$WEB_DIR" ] && [ -w "$WEB_DIR" ]; then
        	echo "$1 $(date '+%F %T')" > "$WEB_DIR/status.txt"
        	chmod 644 "$WEB_DIR/status.txt"
    	fi
}

gagal() {
    	log "ERROR $1"
    	tulis_status "GAGAL"
    	exit 1
}

log "===== dashboard mulai ====="

[ -s "$CSV" ]     || gagal "$CSV belum ada, jalankan transform.sh dulu"
[ -s "$SUMMARY" ] || gagal "$SUMMARY belum ada, jalankan summary.sh dulu"
[ -d "$WEB_DIR" ] || gagal "folder $WEB_DIR belum ada (lihat langkah persiapan Apache)"
[ -w "$WEB_DIR" ] || gagal "folder $WEB_DIR tidak bisa ditulis oleh user $(whoami)"

mkdir -p "$DL_DIR" || gagal "gagal membuat $DL_DIR"

cp "$CSV" "$DL_DIR/gempa_$DATE.csv" || gagal "gagal menyalin CSV ke $DL_DIR"
cp "$CSV" "$DL_DIR/gempa_latest.csv"
chmod 644 "$DL_DIR"/*.csv

ls -1 "$DL_DIR"/gempa_20*.csv 2>/dev/null | sort -r | tail -n +"$((SIMPAN_CSV + 1))" | xargs -r rm -f --
log "OK    CSV disalin ke $DL_DIR"

ESCAPE='s/&/\&amp;/g; s/</\&lt;/g; s/>/\&gt;/g'

BARIS_HTML=$(tail -n +2 "$CSV" | sed "$ESCAPE" | awk -F',' '
    {
        gsub(/"/, "")
        key = $2 "|" $3 "|" $4
        if (!(key in kat)) {
            order[++n] = key
            waktu[key] = $7 " " $8
            mag[key]   = $5
            dep[key]   = $6
            wil[key]   = $11
            kat[key]   = $1
        } else if (index(kat[key], $1) == 0) {
            kat[key] = kat[key] " / " $1
        }
    }
    END {
        for (i = 1; i <= n && i <= 15; i++) {
            k = order[i]
            m = mag[k] + 0
            badge = (m >= 5.0) ? "badge-danger" : ((m >= 4.0) ? "badge-warn" : "badge-safe")
            printf "<tr><td>%s</td><td><span class=\"badge %s\">M %s</span></td><td>%s km</td><td>%s</td><td><span class=\"tag\">%s</span></td></tr>\n", waktu[k], badge, mag[k], dep[k], wil[k], kat[k]
        }
    }
')

RINGKASAN=$(sed "$ESCAPE" "$SUMMARY")
DATA_TERAKHIR=$(date -r "$CSV" '+%d-%m-%Y %H:%M:%S')
HALAMAN_DIBUAT=$(date '+%d-%m-%Y %H:%M:%S')

LINK_HARIAN=$(ls -1 "$DL_DIR"/gempa_20*.csv 2>/dev/null | sort -r | while read -r f; do
    n=$(basename "$f")
    echo "    <a class=\"dl-chip\" href=\"downloads/$n\">📄 $n</a>"
done)

cat > "$WEB_DIR/index.html.tmp" <<EOF
<!DOCTYPE html>
<html lang="id" data-theme="dark">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta http-equiv="refresh" content="300">
<title>BMKG Seismic Monitor — Dashboard Gempa Indonesia</title>

<!-- Leaflet CSS (Peta) -->
<link rel="stylesheet" href="https://unpkg.com/leaflet@1.9.4/dist/leaflet.css" crossorigin=""/>
<!-- Google Fonts -->
<link href="https://fonts.googleapis.com/css2?family=Inter:wght@400;500;600;700&display=swap" rel="stylesheet">

<style>
  :root {
    --bg: #0f172a;
    --surface: #1e293b;
    --surface-hover: #273549;
    --table-head: rgba(15, 23, 42, 0.45);
    --code-bg: #0f172a;
    --border: #334155;
    --text: #f8fafc;
    --text-muted: #94a3b8;
    --accent: #0284c7;
    --accent-link: #38bdf8;
    --danger: #ef4444;
    --warn: #f59e0b;
    --safe: #10b981;
    --badge-danger-bg: rgba(239, 68, 68, 0.2);
    --badge-danger-text: #fca5a5;
    --badge-danger-border: rgba(239, 68, 68, 0.4);
    --badge-warn-bg: rgba(245, 158, 11, 0.2);
    --badge-warn-text: #fcd34d;
    --badge-warn-border: rgba(245, 158, 11, 0.4);
    --badge-safe-bg: rgba(16, 185, 129, 0.15);
    --badge-safe-text: #6ee7b7;
    --badge-safe-border: rgba(16, 185, 129, 0.3);
    --tag-bg: #334155;
    --tag-text: #e2e8f0;
    --map-bg: #0b1120;
    --map-filter: brightness(0.82) contrast(1.08) saturate(0.9);
    --popup-bg: #1e293b;
    --popup-text: #f8fafc;
    --popup-subtext: #cbd5e1;
    --popup-border: #475569;
  }

  [data-theme="light"] {
    --bg: #f1f5f9;
    --surface: #ffffff;
    --surface-hover: #f8fafc;
    --table-head: #f8fafc;
    --code-bg: #f8fafc;
    --border: #cbd5e1;
    --text: #0f172a;
    --text-muted: #475569;
    --accent: #0284c7;
    --accent-link: #0369a1;
    --danger: #dc2626;
    --warn: #d97706;
    --safe: #059669;
    --badge-danger-bg: rgba(220, 38, 38, 0.12);
    --badge-danger-text: #b91c1c;
    --badge-danger-border: rgba(220, 38, 38, 0.3);
    --badge-warn-bg: rgba(217, 119, 6, 0.12);
    --badge-warn-text: #b45309;
    --badge-warn-border: rgba(217, 119, 6, 0.3);
    --badge-safe-bg: rgba(5, 150, 105, 0.12);
    --badge-safe-text: #047857;
    --badge-safe-border: rgba(5, 150, 105, 0.3);
    --tag-bg: #e2e8f0;
    --tag-text: #1e293b;
    --map-bg: #e2e8f0;
    --map-filter: brightness(1) contrast(1) saturate(1);
    --popup-bg: #ffffff;
    --popup-text: #0f172a;
    --popup-subtext: #475569;
    --popup-border: #cbd5e1;
  }

  * { box-sizing: border-box; }
  body {
    font-family: 'Inter', system-ui, sans-serif;
    margin: 0;
    padding: 0;
    background: var(--bg);
    color: var(--text);
    line-height: 1.5;
    transition: background-color 0.2s ease, color 0.2s ease;
  }

  .container {
    max-width: 1360px;
    margin: 0 auto;
    padding: 1.5rem;
  }

  /* Header */
  header {
    display: flex;
    flex-wrap: wrap;
    justify-content: space-between;
    align-items: center;
    gap: 1rem;
    padding-bottom: 1.25rem;
    border-bottom: 1px solid var(--border);
    margin-bottom: 1.5rem;
  }
  .brand h1 {
    margin: 0;
    font-size: 1.5rem;
    font-weight: 700;
    display: flex;
    align-items: center;
    gap: 0.6rem;
  }
  .pulse-dot {
    width: 10px;
    height: 10px;
    background: var(--danger);
    border-radius: 50%;
    box-shadow: 0 0 0 0 rgba(239, 68, 68, 0.7);
    animation: pulse 2s infinite;
  }
  @keyframes pulse {
    0% { box-shadow: 0 0 0 0 rgba(239, 68, 68, 0.7); }
    70% { box-shadow: 0 0 0 10px rgba(239, 68, 68, 0); }
    100% { box-shadow: 0 0 0 0 rgba(239, 68, 68, 0); }
  }
  .meta { color: var(--text-muted); font-size: 0.85rem; margin-top: 0.25rem; }

  .header-actions {
    display: flex;
    flex-wrap: wrap;
    align-items: center;
    gap: 0.65rem;
  }
  .theme-btn {
    background: var(--surface);
    color: var(--text);
    border: 1px solid var(--border);
    padding: 0.5rem 0.95rem;
    border-radius: 999px;
    font-family: inherit;
    font-size: 0.85rem;
    font-weight: 600;
    cursor: pointer;
    transition: 0.2s;
  }
  .theme-btn:hover {
    background: var(--surface-hover);
    border-color: var(--accent);
  }

  .status-pill {
    background: var(--surface);
    border: 1px solid var(--border);
    padding: 0.5rem 1rem;
    border-radius: 999px;
    font-size: 0.85rem;
    display: flex;
    align-items: center;
    gap: 0.5rem;
  }
  .ok { color: var(--safe); font-weight: 600; }
  .gagal { color: var(--danger); font-weight: 600; }

  /* KPI Cards */
  .kpi-grid {
    display: grid;
    grid-template-columns: repeat(auto-fit, minmax(220px, 1fr));
    gap: 1rem;
    margin-bottom: 1.5rem;
  }
  .kpi-card {
    background: var(--surface);
    border: 1px solid var(--border);
    border-radius: 12px;
    padding: 1.15rem 1.25rem;
  }
  .kpi-label { color: var(--text-muted); font-size: 0.8rem; text-transform: uppercase; letter-spacing: 0.05em; }
  .kpi-val { font-size: 1.75rem; font-weight: 700; margin: 0.25rem 0; color: var(--text); }
  .kpi-sub { font-size: 0.8rem; color: var(--text-muted); }

  /* Main Visual Grid (Map + Charts) */
  .visual-grid {
    display: grid;
    grid-template-columns: 1.4fr 1fr;
    gap: 1.25rem;
    margin-bottom: 1.5rem;
  }
  @media (max-width: 1024px) {
    .visual-grid { grid-template-columns: 1fr; }
  }

  .card {
    background: var(--surface);
    border: 1px solid var(--border);
    border-radius: 12px;
    padding: 1.25rem;
    display: flex;
    flex-direction: column;
  }
  .card-header {
    display: flex;
    flex-wrap: wrap;
    justify-content: space-between;
    align-items: center;
    gap: 0.75rem;
    margin-bottom: 1rem;
  }
  .card-title { font-size: 1rem; font-weight: 600; margin: 0; display: flex; align-items: center; gap: 0.5rem; }
  .card-sub { font-size: 0.8rem; color: var(--text-muted); }

  .count-pill {
    background: var(--code-bg);
    border: 1px solid var(--border);
    color: var(--accent-link);
    padding: 0.15rem 0.6rem;
    border-radius: 999px;
    font-size: 0.78rem;
    font-weight: 600;
  }

  /* Filter Controls */
  .table-controls {
    display: flex;
    flex-wrap: wrap;
    align-items: center;
    gap: 0.5rem;
  }
  .control-group {
    display: flex;
    align-items: center;
    gap: 0.35rem;
  }
  .control-label {
    font-size: 0.78rem;
    color: var(--text-muted);
    font-weight: 500;
  }
  .filter-select {
    background: var(--code-bg);
    color: var(--text);
    border: 1px solid var(--border);
    border-radius: 8px;
    padding: 0.35rem 0.65rem;
    font-family: inherit;
    font-size: 0.8rem;
    font-weight: 500;
    cursor: pointer;
    outline: none;
    transition: border-color 0.2s;
  }
  .filter-select:hover, .filter-select:focus {
    border-color: var(--accent);
  }

  #map {
    height: 440px;
    width: 100%;
    border-radius: 8px;
    z-index: 1;
    background: var(--map-bg);
    border: 1px solid var(--border);
  }
  .leaflet-tile-pane {
    filter: var(--map-filter);
    transition: filter 0.25s ease;
  }

  .charts-stack {
    display: flex;
    flex-direction: column;
    gap: 1.25rem;
  }
  .chart-box {
    position: relative;
    height: 190px;
    width: 100%;
  }

  /* Bottom Grid (Table + Summary) */
  .bottom-grid {
    display: grid;
    grid-template-columns: 2fr 1fr;
    gap: 1.25rem;
    margin-bottom: 1.5rem;
  }
  @media (max-width: 1024px) {
    .bottom-grid { grid-template-columns: 1fr; }
  }

  .table-wrap {
    overflow-x: auto;
    max-height: 560px;
    overflow-y: auto;
  }
  table { border-collapse: collapse; width: 100%; font-size: 0.88rem; }
  th, td { padding: 0.7rem 0.85rem; text-align: left; border-bottom: 1px solid var(--border); }
  th {
    color: var(--text-muted);
    font-weight: 600;
    font-size: 0.78rem;
    text-transform: uppercase;
    background: var(--surface);
    position: sticky;
    top: 0;
    z-index: 2;
    box-shadow: 0 1px 0 var(--border);
  }
  tr:hover td { background: var(--surface-hover); }

  .badge { padding: 0.2rem 0.55rem; border-radius: 6px; font-weight: 600; font-size: 0.8rem; display: inline-block; white-space: nowrap; }
  .badge-danger { background: var(--badge-danger-bg); color: var(--badge-danger-text); border: 1px solid var(--badge-danger-border); }
  .badge-warn { background: var(--badge-warn-bg); color: var(--badge-warn-text); border: 1px solid var(--badge-warn-border); }
  .badge-safe { background: var(--badge-safe-bg); color: var(--badge-safe-text); border: 1px solid var(--badge-safe-border); }
  .tag { background: var(--tag-bg); color: var(--tag-text); padding: 0.15rem 0.5rem; border-radius: 4px; font-size: 0.78rem; }

  pre {
    background: var(--code-bg);
    border: 1px solid var(--border);
    padding: 1rem;
    border-radius: 8px;
    font-size: 0.85rem;
    color: var(--text);
    overflow-x: auto;
    margin: 0;
    white-space: pre-wrap;
  }

  /* Download Section */
  .dl-list { display: flex; flex-wrap: wrap; gap: 0.6rem; margin-top: 0.5rem; }
  .dl-chip {
    background: var(--code-bg);
    border: 1px solid var(--border);
    color: var(--accent-link);
    text-decoration: none;
    padding: 0.45rem 0.85rem;
    border-radius: 8px;
    font-size: 0.84rem;
    transition: 0.2s;
  }
  .dl-chip:hover { border-color: var(--accent); background: rgba(56, 189, 248, 0.1); }

  /* Leaflet Popup Theme Override */
  .leaflet-popup-content-wrapper, .leaflet-popup-tip {
    background: var(--popup-bg);
    color: var(--popup-text);
    border: 1px solid var(--popup-border);
  }
  .popup-meta {
    font-size: 0.8rem;
    color: var(--popup-subtext);
  }
</style>
</head>
<body>
<div class="container">

  <header>
    <div class="brand">
      <h1><span class="pulse-dot"></span> BMKG Seismic Monitor</h1>
      <div class="meta">Sumber: BMKG Indonesia • Diperbarui: $DATA_TERAKHIR • Render: $HALAMAN_DIBUAT</div>
    </div>
    <div class="header-actions">
      <button type="button" id="themeToggle" class="theme-btn" aria-label="Ubah mode terang atau gelap">
        ☀️ Mode Terang
      </button>
      <div class="status-pill">
        <span>Pipeline:</span>
        <span id="status">memuat...</span>
      </div>
    </div>
  </header>

  <!--KPI Cards-->
  <div class="kpi-grid">
    <div class="kpi-card">
      <div class="kpi-label">Total Kejadian (Unik)</div>
      <div class="kpi-val" id="kpi-total">-</div>
      <div class="kpi-sub">Tercatat dalam dataset aktif</div>
    </div>
    <div class="kpi-card">
      <div class="kpi-label">Magnitudo Tertinggi</div>
      <div class="kpi-val" id="kpi-max-mag" style="color: var(--danger);">-</div>
      <div class="kpi-sub" id="kpi-max-wil">Memuat lokasi...</div>
    </div>
    <div class="kpi-card">
      <div class="kpi-label">Gempa Signifikan (≥ M 5.0)</div>
      <div class="kpi-val" id="kpi-sig">-</div>
      <div class="kpi-sub">Berpotensi dirasakan luas</div>
    </div>
    <div class="kpi-card">
      <div class="kpi-label">Rata-rata Kedalaman</div>
      <div class="kpi-val" id="kpi-avg-dep">-</div>
      <div class="kpi-sub">Kilometer di bawah permukaan</div>
    </div>
  </div>

  <!-- Peta & Grafik -->
  <div class="visual-grid">
    <div class="card">
      <div class="card-header">
        <div>
          <h2 class="card-title">Peta Sebaran Episenter Gempa</h2>
          <div class="card-sub">Radius & intensitas lingkaran merah menunjukkan besar magnitudo</div>
        </div>
      </div>
      <div id="map"></div>
    </div>

    <div class="charts-stack">
      <div class="card">
        <div class="card-header">
          <h2 class="card-title">Magnitudo 15 Kejadian Terbaru</h2>
        </div>
        <div class="chart-box">
          <canvas id="magChart"></canvas>
        </div>
      </div>

      <div class="card">
        <div class="card-header">
          <h2 class="card-title">Klasifikasi Kedalaman Hiposenter</h2>
        </div>
        <div class="chart-box">
          <canvas id="depthChart"></canvas>
        </div>
      </div>
    </div>
  </div>

  <!-- Tabel & Ringkasan -->
  <div class="bottom-grid">
    <div class="card">
      <div class="card-header">
        <h2 class="card-title">
          Jumlah Gempa
          <span class="count-pill" id="table-count-badge">memuat...</span>
        </h2>
        <div class="table-controls">
          <div class="control-group">
            <label for="limitSelect" class="control-label">Tampilkan:</label>
            <select id="limitSelect" class="filter-select" aria-label="Jumlah baris tabel">
              <option value="10">10 baris</option>
              <option value="15" selected>15 baris</option>
              <option value="all">Semua (All)</option>
            </select>
          </div>
          <div class="control-group">
            <label for="sortSelect" class="control-label">Urutkan:</label>
            <select id="sortSelect" class="filter-select" aria-label="Urutkan data gempa">
              <option value="terbaru" selected>Terbaru</option>
              <option value="terlama">Terlama</option>
              <option value="mag-desc">Magnitudo Terbesar</option>
              <option value="mag-asc">Magnitudo Terkecil</option>
              <option value="depth-desc">Paling Dalam</option>
              <option value="depth-asc">Paling Dangkal</option>
            </select>
          </div>
        </div>
      </div>
      <div class="table-wrap">
        <table>
          <thead>
            <tr><th>Waktu (WIB)</th><th>Magnitudo</th><th>Kedalaman</th><th>Wilayah</th><th>Kategori</th></tr>
          </thead>
          <tbody id="gempa-tbody">
$BARIS_HTML
          </tbody>
        </table>
      </div>
    </div>

    <div class="card">
      <div class="card-header">
        <h2 class="card-title">Ringkasan Analisis Hari Ini</h2>
      </div>
      <pre>$RINGKASAN</pre>
    </div>
  </div>

  <!-- Unduh CSV -->
  <div class="card">
    <div class="card-header">
      <h2 class="card-title">Arsip Dataset Bersih (CSV)</h2>
    </div>
    <div class="dl-list">
      <a class="dl-chip" href="downloads/gempa_latest.csv">⭐ <b>gempa_latest.csv</b> (Terbaru)</a>
$LINK_HARIAN
    </div>
  </div>

</div>

<!-- Scripts: Leaflet, Chart.js, PapaParse -->
<script src="https://unpkg.com/leaflet@1.9.4/dist/leaflet.js" crossorigin=""></script>
<script src="https://cdn.jsdelivr.net/npm/chart.js"></script>
<script src="https://cdn.jsdelivr.net/npm/papaparse@5.4.1/papaparse.min.js"></script>

<script>
// 1. Cek Status Pipeline
var BATAS_MENIT = 15;
function muatStatus() {
  fetch("status.txt?t=" + Date.now(), { cache: "no-store" })
    .then(function (r) {
      var lm = Date.parse(r.headers.get("Last-Modified"));
      var now = Date.parse(r.headers.get("Date"));
      var umur = (lm && now) ? (now - lm) / 60000 : null;
      return r.text().then(function (t) { return { teks: t.trim(), umur: umur }; });
    })
    .then(function (h) {
      var el = document.getElementById("status");
      var ok = h.teks.indexOf("OK") === 0;
      if (ok && h.umur !== null && h.umur > BATAS_MENIT) {
        el.textContent = "BASI (" + h.teks + ", " + Math.round(h.umur) + " mnt lalu)";
        el.className = "gagal";
      } else {
        el.textContent = h.teks;
        el.className = ok ? "ok" : "gagal";
      }
    })
    .catch(function () {
      var el = document.getElementById("status");
      el.textContent = "status tidak terbaca";
      el.className = "gagal";
    });
}
muatStatus();
setInterval(muatStatus, 60000);

// 2. Pengaturan Tema Terang / Gelap
const themeToggle = document.getElementById('themeToggle');
let magChartInstance = null;
let depthChartInstance = null;

function getSavedTheme() {
  const saved = localStorage.getItem('bmkg_theme');
  if (saved === 'light' || saved === 'dark') return saved;
  return window.matchMedia && window.matchMedia('(prefers-color-scheme: light)').matches ? 'light' : 'dark';
}

function updateChartsTheme(theme) {
  const isLight = theme === 'light';
  const tickColor = isLight ? '#475569' : '#94a3b8';
  const gridColor = isLight ? '#e2e8f0' : '#334155';
  const legendColor = isLight ? '#1e293b' : '#e2e8f0';

  if (magChartInstance) {
    magChartInstance.options.scales.x.ticks.color = tickColor;
    magChartInstance.options.scales.y.ticks.color = tickColor;
    magChartInstance.options.scales.y.grid.color = gridColor;
    magChartInstance.update();
  }

  if (depthChartInstance) {
    depthChartInstance.options.plugins.legend.labels.color = legendColor;
    depthChartInstance.update();
  }
}

function applyTheme(theme) {
  document.documentElement.setAttribute('data-theme', theme);
  localStorage.setItem('bmkg_theme', theme);
  themeToggle.textContent = theme === 'dark' ? '☀️ Mode Terang' : '🌙 Mode Gelap';
  updateChartsTheme(theme);
}

applyTheme(getSavedTheme());

themeToggle.addEventListener('click', function () {
  const current = document.documentElement.getAttribute('data-theme') || 'dark';
  applyTheme(current === 'dark' ? 'light' : 'dark');
});

// 3. Inisialisasi Peta Indonesia (OpenStreetMap - Tanpa API Key)
const map = L.map('map').setView([-2.5, 118.0], 5);
L.tileLayer('https://tile.openstreetmap.org/{z}/{x}/{y}.png', {
  attribution: '&copy; OpenStreetMap contributors',
  maxZoom: 19
}).addTo(map);

// Helper parsing koordinat (mendukung format angka desimal "-6.25" maupun teks BMKG "6.25 LS")
function parseKoordinat(val, isLat) {
  if (!val) return NaN;
  let str = String(val).trim().toUpperCase();
  let num = parseFloat(str.replace(/[^0-9.-]/g, ''));
  if (isNaN(num)) return NaN;
  if (isLat && str.includes('LS')) num = -Math.abs(num);
  if (isLat && str.includes('LU')) num = Math.abs(num);
  if (!isLat && str.includes('BB')) num = -Math.abs(num);
  if (!isLat && str.includes('BT')) num = Math.abs(num);
  return num;
}

function escapeHtml(str) {
  return String(str ?? '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;');
}

// Helper parsing waktu ke timestamp untuk pengurutan akurat
function parseWaktuMs(tglStr, jamStr, fallbackIdx) {
  const gabung = (String(tglStr || '') + ' ' + String(jamStr || '')).trim();
  const isoMatch = gabung.match(/(\d{4})[-\/](\d{1,2})[-\/](\d{1,2})[T\s]+(\d{1,2}):(\d{2})(?::(\d{2}))?/);
  if (isoMatch) {
    return new Date(+isoMatch[1], +isoMatch[2] - 1, +isoMatch[3], +isoMatch[4], +isoMatch[5], +(isoMatch[6] || 0)).getTime();
  }
  const dmyMatch = gabung.match(/(\d{1,2})[-\/](\d{1,2})[-\/](\d{4})[T\s]+(\d{1,2}):(\d{2})(?::(\d{2}))?/);
  if (dmyMatch) {
    return new Date(+dmyMatch[3], +dmyMatch[2] - 1, +dmyMatch[1], +dmyMatch[4], +dmyMatch[5], +(dmyMatch[6] || 0)).getTime();
  }
  const parsed = Date.parse(gabung);
  return isNaN(parsed) ? -fallbackIdx : parsed;
}

// 4. State & Render Tabel dengan Filter Baris & Pengurutan
let semuaDataGempa = [];
const limitSelect = document.getElementById('limitSelect');
const sortSelect = document.getElementById('sortSelect');
const tbodyEl = document.getElementById('gempa-tbody');
const countBadgeEl = document.getElementById('table-count-badge');

function renderTabelGempa() {
  if (semuaDataGempa.length === 0) return;

  const sortMode = sortSelect.value;
  const limitMode = limitSelect.value;

  const sorted = [...semuaDataGempa].sort((a, b) => {
    switch (sortMode) {
      case 'terlama':
        return a.timestamp - b.timestamp || b.urutanAsli - a.urutanAsli;
      case 'mag-desc':
        return b.mag - a.mag || b.timestamp - a.timestamp;
      case 'mag-asc':
        return a.mag - b.mag || b.timestamp - a.timestamp;
      case 'depth-desc':
        return b.depth - a.depth || b.timestamp - a.timestamp;
      case 'depth-asc':
        return a.depth - b.depth || b.timestamp - a.timestamp;
      case 'terbaru':
      default:
        return b.timestamp - a.timestamp || a.urutanAsli - b.urutanAsli;
    }
  });

  const sliced = limitMode === 'all' ? sorted : sorted.slice(0, parseInt(limitMode, 10));

  countBadgeEl.textContent = \`Menampilkan \${sliced.length} dari \${semuaDataGempa.length} gempa\`;

  tbodyEl.innerHTML = sliced.map(g => {
    const badgeCls = g.mag >= 5.0 ? 'badge-danger' : (g.mag >= 4.0 ? 'badge-warn' : 'badge-safe');
    return \`<tr>
      <td>\${escapeHtml(g.waktu)}</td>
      <td><span class="badge \${badgeCls}">M \${escapeHtml(g.magRaw)}</span></td>
      <td>\${escapeHtml(g.depthRaw)} km</td>
      <td>\${escapeHtml(g.wilayah)}</td>
      <td><span class="tag">\${escapeHtml(g.kategori)}</span></td>
    </tr>\`;
  }).join('');
}

limitSelect.addEventListener('change', renderTabelGempa);
sortSelect.addEventListener('change', renderTabelGempa);

// 5. Baca CSV & Render Peta + Grafik + KPI + Tabel
Papa.parse("downloads/gempa_latest.csv?t=" + Date.now(), {
  download: true,
  header: false,
  skipEmptyLines: true,
  complete: function(results) {
    const rows = results.data;
    if (rows.length <= 1) return;

    const header = rows[0].map(h => h.toLowerCase().trim());
    let idxLat = header.findIndex(h => h.includes('lat') || h.includes('lintang'));
    let idxLon = header.findIndex(h => h.includes('lon') || h.includes('bujur'));

    // Fallback ke kolom ke-9 (index 8) dan ke-10 (index 9)
    if (idxLat === -1) idxLat = 8;
    if (idxLon === -1) idxLon = 9;

    const unikMap = new Map();
    for (let i = 1; i < rows.length; i++) {
      const r = rows[i];
      if (r.length < 11) continue;
      const key = r[1] + "|" + r[2] + "|" + r[3];
      const katItem = String(r[0] || '').trim();
      if (!unikMap.has(key)) {
        unikMap.set(key, {
          urutanAsli: i,
          kategori: katItem,
          magRaw: String(r[4] || '').trim(),
          mag: parseFloat(r[4]) || 0,
          depthRaw: String(r[5] || '').trim(),
          depth: parseFloat(r[5]) || 0,
          waktu: (String(r[6] || '') + " " + String(r[7] || '')).trim(),
          timestamp: parseWaktuMs(r[6], r[7], i),
          lat: parseKoordinat(r[idxLat], true),
          lon: parseKoordinat(r[idxLon], false),
          wilayah: String(r[10] || '').trim()
        });
      } else {
        const existing = unikMap.get(key);
        if (katItem && !existing.kategori.includes(katItem)) {
          existing.kategori += " / " + katItem;
        }
      }
    }

    const dataGempa = Array.from(unikMap.values());
    if (dataGempa.length === 0) return;

    semuaDataGempa = dataGempa;
    renderTabelGempa();

    let maxMagObj = dataGempa[0];
    let sigCount = 0;
    let totalDepth = 0;
    let dangkal = 0, menengah = 0, dalam = 0;

    dataGempa.forEach(g => {
      if (g.mag > maxMagObj.mag) maxMagObj = g;
      if (g.mag >= 5.0) sigCount++;
      totalDepth += g.depth;

      if (g.depth < 60) dangkal++;
      else if (g.depth <= 300) menengah++;
      else dalam++;

      // Plot Lingkaran Merah ke Peta Indonesia
      if (!isNaN(g.lat) && !isNaN(g.lon)) {
        const radius = Math.max(6, Math.pow(g.mag, 1.8) * 1.4);
        L.circleMarker([g.lat, g.lon], {
          radius: radius,
          fillColor: "#ef4444",
          color: "#b91c1c",
          weight: 1.5,
          opacity: 0.95,
          fillOpacity: g.mag >= 5.0 ? 0.75 : 0.5
        })
        .bindPopup(\`
          <div style="font-family: Inter, sans-serif; min-width: 195px;">
            <div style="font-weight:700; color:var(--danger); font-size:1.05rem;">Magnitudo \${escapeHtml(g.magRaw)}</div>
            <div style="font-size:0.85rem; margin: 4px 0;"><b>\${escapeHtml(g.wilayah)}</b></div>
            <div class="popup-meta">
              🕒 \${escapeHtml(g.waktu)} WIB<br>
              📉 Kedalaman: \${escapeHtml(g.depthRaw)} km<br>
              📍 Koordinat: \${g.lat.toFixed(2)}, \${g.lon.toFixed(2)}<br>
              🏷️ Kategori: \${escapeHtml(g.kategori)}
            </div>
          </div>
        \`)
        .addTo(map);
      }
    });

    document.getElementById("kpi-total").textContent = dataGempa.length;
    document.getElementById("kpi-max-mag").textContent = "M " + maxMagObj.mag.toFixed(1);
    document.getElementById("kpi-max-wil").textContent = maxMagObj.wilayah;
    document.getElementById("kpi-sig").textContent = sigCount;
    document.getElementById("kpi-avg-dep").textContent = (totalDepth / dataGempa.length).toFixed(1) + " km";

    const currentTheme = document.documentElement.getAttribute('data-theme') || 'dark';
    const isLight = currentTheme === 'light';
    const tickColor = isLight ? '#475569' : '#94a3b8';
    const gridColor = isLight ? '#e2e8f0' : '#334155';
    const legendColor = isLight ? '#1e293b' : '#e2e8f0';

    // Grafik 1: Bar Chart Magnitudo 15 Gempa Terbaru
    const terbaru15 = dataGempa.slice(0, 15).reverse();
    if (magChartInstance) magChartInstance.destroy();
    magChartInstance = new Chart(document.getElementById('magChart'), {
      type: 'bar',
      data: {
        labels: terbaru15.map(g => g.waktu.split(' ')[1] || g.waktu),
        datasets: [{
          label: 'Magnitudo (M)',
          data: terbaru15.map(g => g.mag),
          backgroundColor: terbaru15.map(g => g.mag >= 5.0 ? '#ef4444' : (g.mag >= 4.0 ? '#f59e0b' : '#38bdf8')),
          borderRadius: 4
        }]
      },
      options: {
        responsive: true,
        maintainAspectRatio: false,
        plugins: {
          legend: { display: false },
          tooltip: {
            callbacks: {
              afterLabel: (ctx) => terbaru15[ctx.dataIndex].wilayah
            }
          }
        },
        scales: {
          x: { ticks: { color: tickColor, font: { size: 10 } }, grid: { display: false } },
          y: { ticks: { color: tickColor }, grid: { color: gridColor }, suggestedMin: 0, suggestedMax: 7 }
        }
      }
    });

    // Grafik 2: Doughnut Chart Klasifikasi Kedalaman
    if (depthChartInstance) depthChartInstance.destroy();
    depthChartInstance = new Chart(document.getElementById('depthChart'), {
      type: 'doughnut',
      data: {
        labels: ['Dangkal (< 60 km)', 'Menengah (60–300 km)', 'Dalam (> 300 km)'],
        datasets: [{
          data: [dangkal, menengah, dalam],
          backgroundColor: ['#f43f5e', '#f59e0b', '#38bdf8'],
          borderWidth: 0
        }]
      },
      options: {
        responsive: true,
        maintainAspectRatio: false,
        plugins: {
          legend: { position: 'right', labels: { color: legendColor, font: { size: 11 } } }
        }
      }
    });
  }
});
</script>
</body>
</html>
EOF

mv "$WEB_DIR/index.html.tmp" "$WEB_DIR/index.html" || gagal "gagal menulis index.html"
chmod 644 "$WEB_DIR/index.html"
log "OK    dashboard ditulis ke $WEB_DIR/index.html"

tulis_status "OK"
log "===== dashboard selesai tanpa masalah ====="
exit 0
