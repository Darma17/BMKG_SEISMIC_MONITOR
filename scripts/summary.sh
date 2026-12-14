#!/bin/bash
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BASE_DIR="$(dirname "$SCRIPT_DIR")"

DATE=$(date +%F)
CLEAN_DIR="$BASE_DIR/data/clean/$DATE"
CSV="$CLEAN_DIR/gempa.csv"
SUMMARY="$CLEAN_DIR/summary.txt"
LOG_FILE="$BASE_DIR/logs/summary.log"

mkdir -p "$BASE_DIR/logs"

log() {
    	echo "[$(date '+%F %T')] $1" | tee -a "$LOG_FILE"
}

gagal() {
    	log "ERROR $1"
    	exit 1
}

log "===== memulai summary ====="

command -v awk >/dev/null 2>&1 || gagal "alat 'awk' belum terpasang"
[ -s "$CSV" ] || gagal "file $CSV belum ada atau kosong, jalankan transform.sh dulu"

JUMLAH_DATA=$(( $(wc -l < "$CSV") - 1 ))
[ "$JUMLAH_DATA" -gt 0 ] || gagal "CSV hanya berisi header, tidak ada data untuk diringkas"

awk -F',' -v tgl="$DATE" -v waktu="$(date '+%F %T')" '
    	NR == 1 { next }
    	{
        	gsub(/"/, "")
        	kat[$1]++
        	baris++

        	key = $2 "|" $3 "|" $4
        	if (key in seen) next
        	seen[key] = 1
        	n++

        	if ($5 != "") {
            		mag = $5 + 0
            		nm++
            		sm += mag
            		if (nm == 1 || mag > max) { max = mag; wmax = $11; tmax = $7 " " $8 }
            		if (nm == 1 || mag < min) { min = mag }
            		if (mag >= 5) kuat++
        	}
        	if ($6 != "") {
            		nd++
            		sd += $6
        	}
    	}
    	END {
        	printf "RINGKASAN DATA GEMPA - %s\n", tgl
        	printf "Dibuat pada            : %s\n", waktu
        	print  "------------------------------------------"
        	printf "Jumlah baris di CSV    : %d\n", baris
        	printf "Jumlah gempa unik      : %d\n", n
        	if (nm > 0) {
            		printf "Magnitudo rata-rata    : %.2f\n", sm / nm
            		printf "Magnitudo terbesar     : %.1f\n", max
            		printf "  lokasi               : %s\n", wmax
            		printf "  waktu                : %s\n", tmax
            		printf "Magnitudo terkecil     : %.1f\n", min
            		printf "Gempa M 5.0 ke atas    : %d\n", kuat + 0
        	}
        	if (nd > 0) printf "Kedalaman rata-rata    : %.1f km\n", sd / nd
        	print  "Baris per kategori     :"
        	split("terbaru m5plus dirasakan", urut, " ")
        	for (i = 1; i <= 3; i++) printf "  - %-10s: %d\n", urut[i], kat[urut[i]] + 0
    	}
' "$CSV" > "$SUMMARY.tmp" && mv "$SUMMARY.tmp" "$SUMMARY" || gagal "gagal membuat ringkasan"

chmod 644 "$SUMMARY"
log "OK    ringkasan ditulis ke $SUMMARY"
log "===== summary selesai tanpa masalah ====="
exit 0
