#!/bin/bash

set -uo pipefail

export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:$PATH"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BASE_DIR="$(dirname "$SCRIPT_DIR")"

LOG_DIR="$BASE_DIR/logs"
LOG_FILE="$LOG_DIR/pipeline.log"
RES_LOG="$LOG_DIR/resource.log"
LOCK_FILE="$LOG_DIR/.pipeline.lock"

export WEB_DIR="${WEB_DIR:-/var/www/dashboard}"

LANGKAH=(
    	"ambil:wajib"
    	"transform:wajib"
    	"summary:wajib"
    	"dashboard:wajib"
    	"archive:opsional"
    	"backup:opsional"
)

mkdir -p "$LOG_DIR"

log() {
    	echo "[$(date '+%F %T')] $1" | tee -a "$LOG_FILE"
}

tulis_status() {
    	if [ -d "$WEB_DIR" ] && [ -w "$WEB_DIR" ]; then
        	echo "$1 $(date '+%F %T')" > "$WEB_DIR/status.txt"
        	chmod 644 "$WEB_DIR/status.txt"
    	fi
}

catat_resource() {
    	local kode=$?
    	{
        	echo "=== $(date '+%F %T') | exit=$kode | durasi=${SECONDS} detik | user=$(whoami) ==="
        	echo "-- ps: proses pipeline ini --"
        	ps -o pid,ppid,user,%cpu,%mem,rss,etime,cmd -p $$ 2>/dev/null
        	echo "-- ps: 5 proses terberat saat ini (CPU) --"
        	ps -eo pid,user,%cpu,%mem,comm --sort=-%cpu 2>/dev/null | head -6
        	echo "-- top: ringkasan sistem --"
        	TERM=dumb top -bn1 2>/dev/null | head -5
        	echo "-- memori (MB) --"
        	free -m 2>/dev/null | head -2
        	echo "-- ukuran folder data --"
        	du -sh "$BASE_DIR/data" 2>/dev/null
        	echo
    	} >> "$RES_LOG"
}

exec 9>"$LOCK_FILE"
if ! flock -n 9; then
    	log "WARN  pipeline sebelumnya masih berjalan, eksekusi ini dilewati"
    	exit 0
fi

trap catat_resource EXIT

log "===== pipeline mulai ====="
peringatan=0

for item in "${LANGKAH[@]}"; do
    	nama="${item%%:*}"
    	jenis="${item##*:}"
    	mulai=$SECONDS

    	# tiap script sudah punya log sendiri di folder logs/, jadi stdout dibuang
    	if bash "$SCRIPT_DIR/$nama.sh" >/dev/null 2>>"$LOG_FILE"; then
        	log "OK    $nama selesai ($((SECONDS - mulai)) detik)"
    	else
        	kode=$?
        	if [ "$jenis" = "wajib" ]; then
            		log "ERROR $nama gagal (exit $kode), pipeline dihentikan, rincian ada di folder logs/"
            		tulis_status "GAGAL ($nama)"
            	exit 1
        	else
            		log "WARN  $nama gagal (exit $kode), tidak fatal, pipeline lanjut"
            		peringatan=$((peringatan + 1))
        	fi
    	fi
done

log "===== pipeline selesai dalam ${SECONDS} detik ($peringatan peringatan) ====="
exit 0
