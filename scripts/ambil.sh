#!/bin/bash

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BASE_DIR="$(dirname "$SCRIPT_DIR")"

HOST="${HOST:-www.bmkg.go.id}"
PORT="${PORT:-443}"
BASE_URL="${BASE_URL:-https://www.bmkg.go.id/publik}"

DATASETS=(
    	"autogempa:gempa"
    	"gempaterkini:gempa/m5"
    	"gempadirasakan:gempa/dirasakan"
)

APACHE_LOG="/var/log/apache2/access.log"
UA="Mozilla/5.0 (X11; Linux x86_64) mini-project-pipeline"

DATE=$(date +%F)
TIME=$(date +%H%M%S)
RAW_DIR="$BASE_DIR/data/raw/$DATE"
LOG_FILE="$BASE_DIR/logs/ambil.log"

mkdir -p "$RAW_DIR" "$BASE_DIR/logs"

log() {
   	echo "[$(date '+%F %T')] $1" | tee -a "$LOG_FILE"
}

cek_alat() {
    	local hilang=0
	for alat in curl nc jq ping; do
	        if ! command -v "$alat" >/dev/null 2>&1; then
            		log "ERROR alat '$alat' belum terpasang"
            		hilang=1
        	fi
    	done
    	return $hilang
}

cek_jaringan() {
    	if ping -c 2 -W 3 "$HOST" >/dev/null 2>&1; then
        	log "INFO  ping ke $HOST berhasil"
    	else
        	log "WARN  ping ke $HOST gagal (bisa jadi ICMP diblokir), lanjut cek port"
    	fi

    	if nc -z -w 3 "$HOST" "$PORT"; then
        	log "INFO  port $PORT di $HOST terbuka"
        	return 0
    	else
        	log "ERROR port $PORT di $HOST tertutup atau tidak terjangkau"
        	return 1
    	fi
}

tarik_data() {
    	local item="$1"
    	local nama="${item%%:*}"
    	local jalur="${item##*:}"
    	local url="$BASE_URL/$jalur"
    	local tujuan="$RAW_DIR/${nama}_$TIME.json"
    	local tmp kode
    	tmp=$(mktemp)

    	kode=$(curl -sL --max-time 30 --retry 2 -A "$UA" -o "$tmp" -w "%{http_code}" "$url")

    	if [ "$kode" != "200" ]; then
        	log "ERROR $nama: $url dibalas HTTP $kode"
        	rm -f "$tmp"
        	return 1
    	fi

    	if ! jq empty "$tmp" 2>/dev/null; then
        	cp "$tmp" "$RAW_DIR/error_${nama}_$TIME.txt"
        	log "ERROR $nama bukan JSON valid, balasan disimpan di error_${nama}_$TIME.txt"
        	log "INFO  awal balasan: $(head -c 120 "$tmp" | tr '\n' ' ')"
        	rm -f "$tmp"
        	return 1
    	fi

    	mv "$tmp" "$tujuan"
    	chmod 644 "$tujuan"
    	ln -sf "$(basename "$tujuan")" "$RAW_DIR/$nama.json"
    	log "OK    $nama tersimpan di $tujuan"
    	return 0
}

salin_access_log() {
    	if [ -r "$APACHE_LOG" ]; then
        	cp "$APACHE_LOG" "$RAW_DIR/access_$TIME.log"
        	log "OK    access log Apache disalin ke $RAW_DIR/access_$TIME.log"
    	else
        	log "WARN  access log $APACHE_LOG tidak ada atau tidak bisa dibaca"
        	log "WARN  coba: sudo usermod -aG adm \$USER (lalu login ulang)"
    	fi
}

log "===== memulai scrapping ====="

cek_alat || { log "ERROR berhenti: pasang alat yang kurang dulu"; exit 1; }
cek_jaringan || { log "ERROR berhenti: jaringan tidak siap, data tidak ditarik"; exit 1; }

gagal=0
for item in "${DATASETS[@]}"; do
    	tarik_data "$item" || gagal=$((gagal + 1))
done

salin_access_log

if [ "$gagal" -gt 0 ]; then
    	log "ERROR ingest selesai dengan $gagal dataset gagal"
    	exit 1
fi

log "===== scrapping selesai tanpa masalah ====="
exit 0
