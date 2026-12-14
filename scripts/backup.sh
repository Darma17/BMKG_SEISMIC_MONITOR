#!/bin/bash

set -uo pipefail
export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:$PATH"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BASE_DIR="$(dirname "$SCRIPT_DIR")"
DATA_DIR="$BASE_DIR/data"
LOG_FILE="$BASE_DIR/logs/backup.log"

BACKUP_USER="${BACKUP_USER:-backupuser}"
BACKUP_HOST="${BACKUP_HOST:-localhost}"       # isi IP VM lain kalau backup ke VM berbeda
BACKUP_PORT="${BACKUP_PORT:-22}"
BACKUP_DIR="${BACKUP_DIR:-/home/$BACKUP_USER/backup_gempa}"
SSH_KEY="${SSH_KEY:-$HOME/.ssh/id_ed25519_backup}"

TARGET="$BACKUP_USER@$BACKUP_HOST"

SSH_OPTS=(-i "$SSH_KEY" -p "$BACKUP_PORT" -o BatchMode=yes -o IdentitiesOnly=yes \
          -o StrictHostKeyChecking=accept-new -o ConnectTimeout=10)
RSH="ssh ${SSH_OPTS[*]}"

mkdir -p "$BASE_DIR/logs"

log() {
    	echo "[$(date '+%F %T')] $1" | tee -a "$LOG_FILE"
}

gagal() {
    	log "ERROR $1"
    	exit 1
}

sinkron() {
    	local nama="$1"
    	local sumber="$DATA_DIR/$nama/"
    	local tujuan="$TARGET:$BACKUP_DIR/$nama/"

    	if [ ! -d "$sumber" ]; then
        	log "WARN  folder $sumber belum ada, dilewati"
        	return 0
    	fi

    	local hasil
    	if hasil=$(rsync -az --partial --stats -e "$RSH" "$sumber" "$tujuan" 2>&1); then
        	local baru
        	baru=$(echo "$hasil" | grep -E "^Number of (regular )?files transferred" | grep -oE '[0-9,.]+$' | head -1)
        	log "OK    $nama disinkronkan (${baru:-0} file baru atau berubah)"
    	else
        	log "ERROR rsync $nama gagal: $(echo "$hasil" | tail -2 | tr '\n' ' ')"
        	return 1
    	fi

    	local selisih
    	selisih=$(rsync -an --itemize-changes -e "$RSH" "$sumber" "$tujuan" 2>/dev/null | grep -c '^<f' || true)
    	if [ "${selisih:-0}" -gt 0 ]; then
        	log "WARN  verifikasi $nama: masih ada $selisih file yang belum sama di tujuan"
        	return 1
    	fi
    	log "OK    verifikasi $nama: isi sumber dan tujuan sama"
    	return 0
}

log "===== backup mulai (tujuan: $TARGET:$BACKUP_DIR) ====="

for alat in rsync ssh; do
    	command -v "$alat" >/dev/null 2>&1 || gagal "alat '$alat' belum terpasang"
done

[ -r "$SSH_KEY" ] || gagal "kunci SSH $SSH_KEY tidak ditemukan, buat dulu dengan ssh-keygen"

ssh "${SSH_OPTS[@]}" "$TARGET" "mkdir -p '$BACKUP_DIR/clean' '$BACKUP_DIR/archive'" 2>>"$LOG_FILE" \
    || gagal "tidak bisa login SSH ke $TARGET dengan kunci (cek authorized_keys dan layanan sshd)"
log "OK    login SSH tanpa password berhasil"

err=0
for nama in clean archive; do
    	sinkron "$nama" || err=$((err + 1))
done

total=$(ssh "${SSH_OPTS[@]}" "$TARGET" "find '$BACKUP_DIR' -type f | wc -l" 2>/dev/null || echo "?")
log "INFO  total file di tujuan backup: $total"

if [ "$err" -gt 0 ]; then
    	log "===== backup selesai dengan $err masalah ====="
    	exit 1
fi

log "===== backup selesai tanpa masalah ====="
exit 0
