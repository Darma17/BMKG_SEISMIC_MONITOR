# Pipeline Data Gempa BMKG

Pipeline otomatis berbasis Bash di Linux (Debian 13) yang menarik data gempa bumi dari API publik BMKG, membersihkannya menjadi CSV, menyajikannya sebagai dashboard web statis lewat Apache, dan mencadangkan hasilnya lewat rsync dengan SSH key. Seluruh kode dikelola dengan Git, dan pembaruan di branch `main` otomatis menjalankan ulang pipeline lewat hook `post-merge`.

Proyek mata kuliah Workshop Sistem Operasi dan Jaringan: *End-to-End Automated Data Pipeline & Self-Hosted Data Portal*.

## Fitur

- Cek konektivitas (ping dan netcat) sebelum menarik data, dengan validasi JSON dan pencatatan kode HTTP.
- Tiga sumber data BMKG: gempa terbaru, 15 gempa M 5.0 ke atas, dan 15 gempa dirasakan.
- Ketiganya digabung menjadi satu CSV bersih per hari tanpa baris kembar, ditambah ringkasan statistik.
- Data tersimpan terstruktur per tanggal, dan data berumur lebih dari 7 hari diarsipkan otomatis (tar.gz).
- Penjadwalan dengan cron tiap 5 menit, log eksekusi, dan catatan pemakaian resource (ps dan top).
- Hak akses ketat (chmod dan chown), kunci anti-eksekusi ganda (flock), dan backup lewat rsync dengan SSH key.
- Dashboard HTML yang dibuat oleh Bash: ringkasan, tabel gempa terbaru, tautan unduh CSV, dan status kesehatan pipeline.
- Git dengan branching (`main`, `dev`, `fitur/...`), tagging versi, `.gitignore`, dan hook auto-deploy.

## Alur kerja

```
BMKG
  | ingest.sh
  v
data/raw/TANGGAL/*.json
  | transform.sh
  v
data/clean/TANGGAL/gempa.csv ---- summary.sh ----> summary.txt
  |                                                    |
  +----------------- make_dashboard.sh ----------------+
                          |
                          v
             /var/www/dashboard  (dilayani Apache)

archive.sh  : raw dan clean yang lebih dari 7 hari -> data/archive/*.tar.gz
backup.sh   : clean dan archive -> backupuser (rsync lewat SSH key)
pipeline.sh : memanggil semuanya berurutan, dipicu cron tiap 5 menit
```

## Dependency

Diuji pada Debian 13. Semua paket tersedia di repositori resmi Debian.

| Paket Debian | Perintah | Dipakai oleh | Fungsi |
|---|---|---|---|
| bash | `bash` | semua script | interpreter |
| curl | `curl` | `ingest.sh` | mengunduh data dari API |
| jq | `jq` | `ingest.sh`, `transform.sh` | validasi dan pengolahan JSON |
| netcat-openbsd | `nc` | `ingest.sh` | cek port server |
| iputils-ping | `ping` | `ingest.sh` | cek konektivitas |
| coreutils | `date`, `sort`, `tail`, `cut`, `stat`, `du`, `mktemp`, `ln` | semua script | utilitas dasar |
| mawk (bawaan) atau gawk | `awk` | `summary.sh`, `make_dashboard.sh` | statistik dan tabel |
| sed dan grep | `sed`, `grep` | `make_dashboard.sh`, `backup.sh` | penyaring teks |
| findutils | `find`, `xargs` | `make_dashboard.sh`, `backup.sh` | pencarian dan pembersihan file |
| tar dan gzip | `tar` | `archive.sh` | pengarsipan |
| procps | `ps`, `top`, `free` | `pipeline.sh` | catatan resource |
| util-linux | `flock` | `pipeline.sh` | mencegah eksekusi ganda |
| rsync | `rsync` | `backup.sh` | backup |
| openssh-client | `ssh`, `ssh-keygen` | `backup.sh` | akses tanpa password |
| openssh-server | `sshd` | mesin tujuan backup | menerima koneksi SSH |
| apache2 | `apache2` | dashboard | web server |
| cron | `cron` | penjadwalan | menjalankan pipeline berkala |
| git | `git` | version control | riwayat, branch, dan hook |

Pemasangan sekaligus:

```bash
sudo apt update
sudo apt install -y curl jq netcat-openbsd iputils-ping rsync openssh-client openssh-server \
    apache2 cron git procps util-linux tar gzip
```

Cek versi yang terpasang:

```bash
bash --version | head -1; curl --version | head -1; jq --version
rsync --version | head -1; ssh -V; apache2 -v | head -1; git --version
```

Koneksi internet diperlukan untuk menarik data dari `https://www.bmkg.go.id/publik/`.

## Struktur direktori

```
mini_project/
├── .gitignore
├── README.md
├── hooks/
│   └── post-merge          hook auto-deploy
├── scripts/
│   ├── ingest.sh           tahap 1: tarik data dan access log
│   ├── transform.sh        tahap 2: JSON menjadi CSV bersih
│   ├── summary.sh          tahap 2: statistik ringkas
│   ├── make_dashboard.sh   tahap 4: bangun halaman web
│   ├── archive.sh          tahap 2: arsipkan data lama
│   ├── backup.sh           tahap 3: rsync lewat SSH key
│   └── pipeline.sh         tahap 3: orkestrasi, log, dan resource
├── data/                   tidak ikut Git
│   ├── raw/TANGGAL/        JSON mentah dan access log
│   ├── clean/TANGGAL/      gempa.csv dan summary.txt
│   └── archive/            arsip tar.gz
└── logs/                   tidak ikut Git
```

## Instalasi

1. Ambil kode.

```bash
git clone https://github.com/USERNAME/NAMA_REPO.git ~/mini_project
cd ~/mini_project
```

2. Atur hak akses. Hanya pemilik yang boleh membaca dan menjalankan script serta mengakses data.

```bash
chmod 700 ~/mini_project ~/mini_project/scripts ~/mini_project/scripts/*.sh
mkdir -p data logs
chmod -R go-rwx data logs
```

3. Siapkan folder dashboard.

```bash
sudo mkdir -p /var/www/dashboard/downloads
sudo chown -R $USER:www-data /var/www/dashboard
sudo find /var/www/dashboard -type d -exec chmod 755 {} +
sudo find /var/www/dashboard -type f -exec chmod 644 {} +
sudo usermod -aG adm $USER      # membaca access log Apache, login ulang setelahnya
```

4. Daftarkan folder dashboard ke Apache.

```bash
sudo tee /etc/apache2/conf-available/dashboard.conf >/dev/null <<'EOF'
Alias /dashboard /var/www/dashboard

<Directory /var/www/dashboard>
    Options -Indexes
    AllowOverride None
    Require all granted
</Directory>
EOF
sudo a2enconf dashboard
sudo apache2ctl configtest
sudo systemctl reload apache2
```

5. Siapkan tujuan backup dengan SSH key (contoh: user lain di mesin yang sama).

```bash
sudo adduser --disabled-password --gecos "" backupuser
sudo usermod -p '*' backupuser
ssh-keygen -t ed25519 -N "" -f ~/.ssh/id_ed25519_backup
sudo mkdir -p /home/backupuser/.ssh
sudo sh -c "cat $HOME/.ssh/id_ed25519_backup.pub >> /home/backupuser/.ssh/authorized_keys"
sudo chown -R backupuser:backupuser /home/backupuser/.ssh
sudo chmod 700 /home/backupuser/.ssh
sudo chmod 600 /home/backupuser/.ssh/authorized_keys
ssh -i ~/.ssh/id_ed25519_backup backupuser@localhost "echo berhasil"
```

Untuk backup ke VM lain, isi variabel `BACKUP_HOST` dengan alamat IP VM itu (lihat bagian Konfigurasi).

6. Aktifkan hook Git.

```bash
chmod +x hooks/post-merge
git config core.hooksPath hooks
```

7. Pasang jadwal cron. Ganti `USER` dengan nama pengguna.

```bash
crontab -e
```

```
*/5 * * * * /home/USER/mini_project/scripts/pipeline.sh >> /home/USER/mini_project/logs/cron.log 2>&1
```

## Penggunaan

Jalankan seluruh pipeline sekali secara manual:

```bash
~/mini_project/scripts/pipeline.sh
```

Atau jalankan per tahap untuk pengujian:

```bash
cd ~/mini_project/scripts
./ingest.sh && ./transform.sh && ./summary.sh && ./make_dashboard.sh
./archive.sh
./backup.sh
```

Setelah itu cron menjalankan pipeline otomatis tiap 5 menit. Dashboard dibuka di `http://localhost/dashboard/`.

Memeriksa hasil:

```bash
head ~/mini_project/data/clean/$(date +%F)/gempa.csv
cat  ~/mini_project/data/clean/$(date +%F)/summary.txt
tail ~/mini_project/logs/pipeline.log
tail ~/mini_project/logs/resource.log
cat  /var/www/dashboard/status.txt
```

## Penjelasan script

| Script | Tugas | Hasil |
|---|---|---|
| `ingest.sh` | Cek alat dan jaringan, tarik tiga JSON BMKG (dengan validasi), salin access log Apache | `data/raw/TANGGAL/*.json`, `logs/ingest.log` |
| `transform.sh` | Ubah JSON ke baris CSV, gabung dengan data hari itu, buang baris kembar, urutkan | `data/clean/TANGGAL/gempa.csv` |
| `summary.sh` | Hitung jumlah gempa unik, magnitudo rata-rata, terbesar, terkecil, dan kedalaman rata-rata | `summary.txt` |
| `make_dashboard.sh` | Salin CSV ke folder web, bangun `index.html` lewat heredoc, tulis status | `/var/www/dashboard/` |
| `archive.sh` | Bungkus folder tanggal berumur lebih dari 7 hari jadi tar.gz setelah diuji | `data/archive/*.tar.gz` |
| `backup.sh` | Sinkronkan `clean` dan `archive` lewat rsync dan SSH key, lalu verifikasi | folder backup di tujuan |
| `pipeline.sh` | Panggil semua langkah berurutan, catat log dan resource, cegah eksekusi ganda | `pipeline.log`, `resource.log`, `status.txt` |

Langkah `ingest`, `transform`, `summary`, dan `make_dashboard` bersifat wajib: kalau gagal, pipeline berhenti dan status dashboard menjadi `GAGAL`. Langkah `archive` dan `backup` bersifat opsional: kegagalannya hanya dicatat sebagai peringatan.

## Format data

File `gempa.csv` memiliki kolom berikut:

| Kolom | Isi |
|---|---|
| `kategori` | `terbaru`, `m5plus`, atau `dirasakan` |
| `datetime_utc` | waktu kejadian format ISO (UTC) |
| `lintang`, `bujur` | koordinat desimal |
| `magnitude` | magnitudo (angka) |
| `kedalaman_km` | kedalaman dalam kilometer |
| `tanggal`, `jam` | waktu menurut BMKG (WIB) |
| `potensi` | keterangan potensi tsunami |
| `dirasakan` | wilayah yang merasakan gempa |
| `wilayah` | lokasi pusat gempa |

Baris kembar (kategori, waktu, dan koordinat yang sama) dibuang, dan data terbaru menggantikan data lama. Koma di dalam teks diganti titik koma agar CSV aman diproses `awk`.

## Konfigurasi

Nilai berikut dapat ditimpa lewat variabel lingkungan tanpa mengedit script, misalnya `BACKUP_HOST=192.168.1.20 ./backup.sh`.

| Variabel | Script | Bawaan |
|---|---|---|
| `HOST`, `PORT`, `BASE_URL` | `ingest.sh` | `www.bmkg.go.id`, `443`, `https://www.bmkg.go.id/publik` |
| `WEB_DIR` | `pipeline.sh`, `make_dashboard.sh` | `/var/www/dashboard` |
| `BACKUP_USER`, `BACKUP_HOST`, `BACKUP_PORT` | `backup.sh` | `backupuser`, `localhost`, `22` |
| `BACKUP_DIR` | `backup.sh` | `/home/backupuser/backup_gempa` |
| `SSH_KEY` | `backup.sh` | `~/.ssh/id_ed25519_backup` |

Nilai yang diubah langsung di file: `UMUR_HARI` (bawaan 7) di `archive.sh`, dan `BATAS_MENIT` di `make_dashboard.sh` (batas usia status sebelum dashboard menandai BASI, disarankan sekitar tiga kali interval cron).

## Keamanan

- Folder proyek, script, data, dan log berizin 700 atau `go-rwx`, jadi hanya pemilik yang dapat membaca dan menjalankannya.
- Folder dashboard dimiliki pemilik pipeline dengan grup `www-data` dan berizin 755 (folder) dan 644 (file): Apache hanya dapat membaca.
- Backup memakai SSH key khusus tanpa password, dengan `BatchMode=yes` supaya tidak menggantung di cron.
- Data mentah dan log tidak masuk repositori Git (`.gitignore`).
- Kunci privat SSH tidak boleh disalin ke folder proyek.

## Alur Git

| Branch | Fungsi |
|---|---|
| `main` | versi stabil, merge ke sini memicu hook |
| `dev` | tempat penggabungan fitur sebelum rilis |
| `fitur/...` | satu branch untuk satu pekerjaan |

Contoh alur kerja:

```bash
git checkout dev
git checkout -b fitur/nama-fitur
# ubah kode, lalu:
git add -A && git commit -m "pesan commit"
git checkout dev  && git merge --no-ff fitur/nama-fitur -m "gabung fitur"
git checkout main && git merge --no-ff dev -m "rilis versi baru"
git tag -a vX.Y.Z -m "keterangan rilis"
```

Hook `hooks/post-merge` dipanggil Git setelah merge berhasil. Jika branch aktif adalah `main`, hook menjalankan `scripts/pipeline.sh`, sehingga data dan dashboard diperbarui otomatis. Jika bukan `main`, hook hanya mencatat kejadian di `logs/hook.log`. Hook juga menyala pada `git pull` di `main` yang membawa perubahan.

## Pemecahan masalah

| Gejala | Penyebab | Solusi |
|---|---|---|
| `ingest.sh` mencatat HTTP 404 atau 403 | alamat endpoint berubah atau permintaan ditolak | cek `logs/ingest.log` dan file `error_*.txt` di folder raw, sesuaikan `BASE_URL` |
| `bukan JSON valid` | server membalas halaman HTML | periksa file `error_*.txt`, kurangi frekuensi permintaan, tunggu lalu coba lagi |
| Dashboard menampilkan BASI | `status.txt` lebih tua dari batas | cek `crontab -l`, `systemctl status cron`, dan `logs/pipeline.log` |
| Access log tidak tersalin | user belum di grup `adm` | `sudo usermod -aG adm $USER`, lalu login ulang |
| `backup.sh` gagal login | kunci SSH belum terpasang atau `sshd` mati | tes `ssh -i ~/.ssh/id_ed25519_backup backupuser@localhost "echo ok"` |
| `sshd` tidak mau menyala | kunci host belum ada | `sudo ssh-keygen -A`, lalu `sudo systemctl restart ssh` |
| Hook tidak menyala | file tidak executable atau `core.hooksPath` belum diatur | `chmod +x hooks/post-merge` dan `git config core.hooksPath hooks` |
| `git checkout` ditolak | file data atau log ikut terlacak | pastikan `data/` dan `logs/` ada di `.gitignore`, lalu `git rm -r --cached data logs` |
| Script jalan manual tapi gagal di cron | `PATH` cron pendek | `pipeline.sh` sudah melengkapi `PATH`, pastikan baris cron memakai alamat lengkap |

## Batasan

- Dashboard menampilkan data hari berjalan. Riwayat tersedia lewat CSV harian yang dapat diunduh (7 hari terakhir), arsip, dan backup.
- Penggabungan data dilakukan per hari, sehingga gempa yang sama dapat muncul di dua CSV harian di sekitar pergantian hari.
- Pengambilan tiap 5 menit dapat melewatkan gempa kalau lebih dari 15 kejadian baru muncul dalam satu jeda. Dalam praktik hal ini jarang terjadi.

## Sumber data

Data gempa bumi bersumber dari BMKG (Badan Meteorologi, Klimatologi, dan Geofisika). Sumber data dicantumkan pada halaman dashboard sesuai ketentuan penggunaan data terbuka BMKG.

## Tim

| Nama | Peran | Tanggung jawab |
|---|---|---|
| Naufal Hardianta Al Hazmi | Data Engineer | ingest dan transform |
| Darma Sugiansyah Mustofa | SysAdmin | cron, hak akses, backup |
| Mayumi Ramos | DevOps | Apache, Git, dan hook |
