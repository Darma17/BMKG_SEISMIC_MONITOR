#!/bin/bash

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BASE_DIR="$(dirname "$SCRIPT_DIR")"

DATE=$(date +%F)
RAW_DIR="$BASE_DIR/data/raw/$DATE"
CLEAN_DIR="$BASE_DIR/data/clean/$DATE"
LOG_FILE="$BASE_DIR/logs/transform.log"
CSV="$CLEAN_DIR/gempa.csv"

HEADER="kategori,datetime_utc,lintang,bujur,magnitude,kedalaman_km,tanggal,jam,potensi,dirasakan,wilayah"

mkdir -p "$CLEAN_DIR" "$BASE_DIR/logs"

TMP_BARU=$(mktemp)
TMP_GABUNG=$(mktemp)
trap 'rm -f "$TMP_BARU" "$TMP_GABUNG"' EXIT

log() {
    	echo "[$(date '+%F %T')] $1" | tee -a "$LOG_FILE"
}

gagal() {
    	log "ERROR $1"
    	exit 1
}

cek_alat() {
    	for alat in jq sort tail wc; do
        	command -v "$alat" >/dev/null 2>&1 || gagal "alat '$alat' belum terpasang"
    	done
}

ekstrak() {
    	local file="$1" kategori="$2"
    	jq -r --arg kat "$kategori" '
        	def bersih: (. // "") | tostring | gsub(","; ";") | gsub("[\r\n]+"; " ");
        	(.Infogempa.gempa | if type == "array" then . else [.] end)[]
        	| ((.Coordinates // "") | split(",")) as $c
        	| [ $kat,
            		(.DateTime | bersih),
            		($c[0] | tonumber? // null),
            		($c[1] | tonumber? // null),
            		(.Magnitude | tonumber? // null),
            		((.Kedalaman // "") | sub(" km"; "") | tonumber? // null),
            		(.Tanggal | bersih),
            		(.Jam | bersih),
            		(.Potensi | bersih),
            		(.Dirasakan | bersih),
            		(.Wilayah | bersih)
          	] | @csv' "$file"
}

gabung_ke_csv() {
    	for pasangan in "autogempa:terbaru" "gempaterkini:m5plus" "gempadirasakan:dirasakan"; do
        	nama="${pasangan%%:*}"
        	kat="${pasangan##*:}"
        	src="$RAW_DIR/$nama.json"

        	if [ ! -s "$src" ]; then
            		log "WARN  $nama.json tidak ada, dilewati"
            		continue
        	fi
        	if ekstrak "$src" "$kat" >> "$TMP_BARU"; then
            		log "OK    $nama diubah ke baris CSV (kategori $kat)"
        	else
            		log "WARN  gagal memproses $nama.json"
        	fi
    	done

    	[ -s "$TMP_BARU" ] || gagal "tidak ada data yang berhasil diubah ke CSV"

    	{
        	cat "$TMP_BARU"
        	[ -s "$CSV" ] && tail -n +2 "$CSV"
    	} | sort -t, -k1,4 -u | sort -t, -k2,2r > "$TMP_GABUNG"

    	{ echo "$HEADER"; cat "$TMP_GABUNG"; } > "$CSV.tmp" && mv "$CSV.tmp" "$CSV"
    	log "OK    CSV bersih: $CSV ($(wc -l < "$TMP_GABUNG") baris data)"
}

log "===== memulai transform ====="

cek_alat
[ -d "$RAW_DIR" ] || gagal "folder $RAW_DIR belum ada, jalankan ingest.sh dulu"

gabung_ke_csv

log "===== transform selesai tanpa masalah ====="
exit 0
