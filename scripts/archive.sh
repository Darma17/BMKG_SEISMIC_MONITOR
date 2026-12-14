#!/bin/bash

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BASE_DIR="$(dirname "$SCRIPT_DIR")"

DATA_DIR="$BASE_DIR/data"
ARSIP_DIR="$DATA_DIR/archive"
LOG_FILE="$BASE_DIR/logs/archive.log"

UMUR_HARI=7

mkdir -p "$ARSIP_DIR" "$BASE_DIR/logs"

log() {
    	echo "[$(date '+%F %T')] $1" | tee -a "$LOG_FILE"
}

arsipkan() {
    	local jenis="$1" tanggal="$2"
    	local sumber="$DATA_DIR/$jenis/$tanggal"
    	local tujuan="$ARSIP_DIR/${jenis}_${tanggal}.tar.gz"
    	local tmp="$tujuan.tmp"

    	if [ -e "$tujuan" ]; then
        	log "WARN  $tujuan sudah ada, $jenis/$tanggal dilewati (cek manual)"
        	return 2
    	fi

    	local sebelum
    	sebelum=$(du -sk "$sumber" | cut -f1)

    	# bungkus ke file sementara, lalu uji bisa dibaca atau tidak
    	if tar -czf "$tmp" -C "$DATA_DIR/$jenis" "$tanggal" && tar -tzf "$tmp" >/dev/null 2>&1; then
        	mv "$tmp" "$tujuan"
        	chmod 640 "$tujuan"
        	rm -rf -- "$sumber"
        	local sesudah
        	sesudah=$(( $(stat -c %s "$tujuan") / 1024 ))
        	log "OK    $jenis/$tanggal diarsipkan (${sebelum} KB -> ${sesudah} KB)"
        	return 0
    	else
        	rm -f "$tmp"
        	log "ERROR gagal membungkus $jenis/$tanggal, folder asli tidak disentuh"
        	return 1
    	fi
}

BATAS=$(date -d "$UMUR_HARI days ago" +%F)

log "===== archive mulai (lebih lama dari $UMUR_HARI hari, sebelum $BATAS) ====="

ok=0; lewat=0; err=0

for jenis in raw clean; do
    	dir="$DATA_DIR/$jenis"
    	[ -d "$dir" ] || continue

    	for folder in "$dir"/*/; do
        	[ -d "$folder" ] || continue
        	tanggal=$(basename "$folder")

        	# hanya folder bernama YYYY-MM-DD yang disentuh
        	[[ "$tanggal" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] || continue

        	if [[ "$tanggal" < "$BATAS" ]]; then
            		arsipkan "$jenis" "$tanggal"
            		case $? in
                	0) ok=$((ok + 1)) ;;
                	2) lewat=$((lewat + 1)) ;;
                	*) err=$((err + 1)) ;;
            	esac
        	fi
    	done
done

log "INFO  hasil: $ok diarsipkan, $lewat dilewati, $err gagal"

if [ "$err" -gt 0 ]; then
    	log "===== archive selesai dengan error ====="
    	exit 1
fi

log "===== archive selesai tanpa masalah ====="
exit 0
