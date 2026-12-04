#!/usr/bin/env bash
# =====================================================================
#  SUPABASE CLI ALL-IN-ONE MANAGER (versi diperbaiki)
#  - Backup/Restore memakai pg_dump/psql langsung (tanpa Docker)
#  - Supabase CLI dipasang lokal via npm (global install tidak didukung)
#  - Multi-akun (token) & multi-database per akun, disimpan di ~/.supabase-manager
# =====================================================================

# Warna untuk tampilan terminal
HIJAU='\033[0;32m'
KUNING='\033[1;33m'
MERAH='\033[0;31m'
BIRU='\033[0;34m'
NC='\033[0m'

# ---------------------------------------------------------------------
# Tampilan ringkas (gaya menu Termux): garis, judul, kv, item, keys
# ---------------------------------------------------------------------
TB=$'\e[1m'; TD=$'\e[2m'; TG=$'\e[32m'; TR=$'\e[31m'; TY=$'\e[33m'; TC=$'\e[36m'; TN=$'\e[0m'
W="$(tput cols 2>/dev/null)"
case "$W" in ''|*[!0-9]*) W=40 ;; esac
[ "$W" -gt 40 ] && W=40
[ "$W" -lt 30 ] && W=30

garis()  { local x; printf -v x '%*s' "$W" ''; printf '%s\n' "${TC}${x// /=}${TN}"; }
tengah() { local t="$1" p; p=$(( (W - ${#t}) / 2 )); [ "$p" -lt 0 ] && p=0; printf '%*s%s%s%s\n' "$p" '' "$TB$TY" "$t" "$TN"; }
kv()     { printf '%-7s : %s%s%s\n' "$1" "$TG" "$2" "$TN"; }
item() { # item NO "Label"  ->  "  [1] Label"
    local w=$((3-${#1})); [ "$w" -lt 1 ] && w=1
    printf '  %s[%s]%s%*s%s\n' "$TC" "$1" "$TN" "$w" '' "$2"
}
keys() { # keys "angka=pilih" "0=keluar"
    local k out=""
    for k in "$@"; do out+="${TC}[${k%%=*}]${TN} ${k#*=}   "; done
    printf '  %s\n' "$out"
}
kategori() { printf ' %s%s%s\n' "$TB$TY" "[ $1 ]" "$TN"; }
pendek()   { printf '%s' "${1/#$HOME/~}"; }

nama_menu() {
    case "$1" in
        1) echo "Install CLI & Tools" ;;
        2) echo "Manajemen Akun" ;;
        3) echo "Manajemen Database" ;;
        4) echo "Init & Link Proyek" ;;
        5) echo "Daftar Proyek" ;;
        6) echo "Backup Struktur" ;;
        7) echo "Backup Data" ;;
        8) echo "Backup Full" ;;
        9) echo "Backup Roles" ;;
        10) echo "Restore File SQL" ;;
        11) echo "Push Migrasi" ;;
        12) echo "Query SQL" ;;
        13) echo "Generate Types TS" ;;
        14) echo "Edge Functions" ;;
        15) echo "Secrets / Env" ;;
        16) echo "Clone Database" ;;
        17) echo "Pengaturan Backup" ;;
        18) echo "Ekspor / Impor CSV" ;;
        19) echo "Logout Akun" ;;
    esac
}

teks_menu() {
    case "$1" in
        1) echo "Pasang Supabase CLI, psql dan pg_dump. Cukup sekali di awal, butuh internet." ;;
        2) echo "Simpan Access Token tiap akun (dashboard > Account > Access Tokens). Pilih akun aktif; semua perintah CLI memakai token akun itu." ;;
        3) echo "Simpan URI database per akun (dashboard > Connect > URI). Database yang aktif dipakai menu backup, restore, query, clone dan CSV." ;;
        4) echo "Buat folder supabase/ di folder ini dan hubungkan ke proyek (Project Ref). Dibutuhkan untuk migrasi dan Edge Functions." ;;
        5) echo "Tampilkan semua proyek milik akun aktif beserta Reference ID-nya." ;;
        6) echo "Simpan STRUKTUR tabel (tanpa isi data) schema public ke folder backups/. Memakai database aktif." ;;
        7) echo "Simpan ISI data schema public ke backups/. Saat restore, struktur harus sudah ada." ;;
        8) echo "Struktur + data semua schema user. Ada opsi menyertakan data Auth (users) dan metadata Storage." ;;
        9) echo "Simpan daftar role database (tanpa password) ke backups/." ;;
        10) echo "Muat file .sql / .sql.gz ke database aktif. Pakai database KOSONG/baru. Jika ada error, semuanya dibatalkan (rollback)." ;;
        11) echo "Kirim file di supabase/migrations ke database. Disarankan dry run dulu. Butuh database aktif atau folder yang sudah di-link." ;;
        12) echo "Jalankan satu query SQL, atau buka terminal psql interaktif (keluar dengan \\q)." ;;
        13) echo "Buat file database.types.ts dari skema database, untuk proyek TypeScript." ;;
        14) echo "Buat, deploy, atau lihat daftar Edge Functions. Butuh folder supabase/ (menu 4)." ;;
        15) echo "Lihat, tambah (KEY=VALUE) atau hapus secret untuk Edge Functions." ;;
        16) echo "Salin satu database ke database lain: pilih SUMBER lalu TUJUAN. Tujuan harus kosong. Ketik KLON untuk konfirmasi." ;;
        17) echo "Atur kompresi (.gz) dan rotasi backup lama, lihat atau hapus file backup." ;;
        18) echo "Ekspor tabel/query ke CSV (folder exports/) atau impor CSV ke tabel. Ekspor hanya-baca; impor hanya menambah data." ;;
        19) echo "Nonaktifkan akun aktif. Token tetap tersimpan, bisa diaktifkan lagi di menu 2." ;;
    esac
}

status_ringkas() {
    kv Akun "${AKUN_AKTIF:-${TY}(belum ada)${TN}}"
    if [ -n "$DB_ALIAS" ]; then
        kv DB "$DB_ALIAS"
        kv Host "$(host_dari_uri "$DB_URI")"
    elif [ -n "$DB_URI" ]; then
        kv DB "${TY}URI sesi${TN}"
        kv Host "$(host_dari_uri "$DB_URI")"
    else
        kv DB "${TY}(belum dipilih) menu 3${TN}"
    fi
}

# Header tiap menu: judul + cara pakai + status akun/database
judul_menu() { # nomor [noclear]
    [ "$2" = "noclear" ] || clear
    garis; tengah "$1. $(nama_menu "$1")"; garis
    printf ' %sCara pakai:%s\n' "$TB" "$TN"
    if ada fold; then
        teks_menu "$1" | fold -s -w $((W-2)) | sed "s/^/ ${TD}/; s/\$/${TN}/"
    else
        printf ' %s%s%s\n' "$TD" "$(teks_menu "$1")" "$TN"
    fi
    garis
    status_ringkas
    garis
}

LOCAL_CLI_DIR="$HOME/.supabase-cli"
if [ -n "$TERMUX_VERSION" ] || [[ "$PREFIX" == *com.termux* ]]; then
    ES_TERMUX=1
    # Termux: paket npm supabase TIDAK mendukung platform android -> pakai binary
    export PATH="$LOCAL_CLI_DIR/bin:$PATH"
else
    ES_TERMUX=0
    export PATH="$LOCAL_CLI_DIR/node_modules/.bin:$LOCAL_CLI_DIR/bin:$PATH"
fi

BACKUP_DIR="backups"
DB_URI=""

# Schema bawaan Supabase yang dikelola platform (tidak ikut di Full Backup)
SCHEMA_SISTEM=(auth storage extensions graphql graphql_public realtime vault
               pgsodium pgsodium_masks pgbouncer supabase_functions
               supabase_migrations _realtime _analytics net cron pg_net)

# ---------------------------------------------------------------------
# Fungsi bantu
# ---------------------------------------------------------------------
pause() {
    echo ""
    read -r -p "Tekan [Enter] untuk kembali ke menu..." _ || true
}

ada() { command -v "$1" >/dev/null 2>&1; }

butuh() {
    local c
    for c in "$@"; do
        if ! ada "$c"; then
            echo -e "${MERAH}Perintah '$c' tidak ditemukan. Jalankan menu 1 terlebih dahulu.${NC}"
            return 1
        fi
    done
    return 0
}

sudah_link() { [ -f "supabase/.temp/project-ref" ]; }

ref_tertaut() { sudah_link && tr -d '[:space:]' < supabase/.temp/project-ref; }

valid_ref() { [[ "$1" =~ ^[a-z0-9]{15,25}$ ]]; }

valid_nama() { [[ "$1" =~ ^[A-Za-z][A-Za-z0-9_-]*$ ]]; }

# Meminta Database URI (disimpan selama sesi). Hasil di variabel DB_URI.
ambil_uri() {
    if [ -n "$DB_ALIAS" ] && [ -n "$DB_URI" ]; then
        echo -e "${HIJAU}Database aktif: $DB_ALIAS (akun: ${AKUN_AKTIF:-?})${NC}"
        return 0
    fi
    echo -e "${KUNING}Belum ada database aktif (menu 3). Memakai input manual untuk sesi ini.${NC}"
    if [ -z "$DB_URI" ] && [ -n "$SUPABASE_DB_URL" ]; then
        DB_URI="$SUPABASE_DB_URL"
    fi
    if [ -n "$DB_URI" ]; then
        read -r -p "Pakai Database URI yang tersimpan di sesi ini? [Y/n]: " jawab
        case "$jawab" in n|N) DB_URI="" ;; esac
    fi
    if [ -z "$DB_URI" ]; then
        echo "Dapatkan URI di Dashboard Supabase > Connect > Connection string (URI)."
        echo "Gunakan 'Session pooler' bila jaringan Anda hanya IPv4 (misal Termux/seluler)."
        echo "Ganti [YOUR-PASSWORD] dengan password database (karakter khusus harus di-URL-encode)."
        read -r -s -p "Masukkan Database URI (input disembunyikan): " DB_URI
        echo ""
    fi
    DB_URI="${DB_URI//[$'\r\n ']/}"
    if [[ "$DB_URI" != postgres://* && "$DB_URI" != postgresql://* ]]; then
        echo -e "${MERAH}URI tidak valid. Harus diawali postgresql:// atau postgres://${NC}"
        DB_URI=""
        return 1
    fi
    if [[ "$DB_URI" == *"[YOUR-PASSWORD]"* ]]; then
        echo -e "${MERAH}URI masih berisi [YOUR-PASSWORD]. Ganti dengan password asli.${NC}"
        DB_URI=""
        return 1
    fi
    saran_ipv6 "$DB_URI"
    return 0
}

# Menjalankan dump: jalankan_dump <prefix_file> <perintah dump...>
# File hanya disimpan jika dump benar-benar sukses.
jalankan_dump() {
    local prefix="$1"; shift
    mkdir -p "$BACKUP_DIR"
    local file="$BACKUP_DIR/${prefix}_$(date +%Y%m%d_%H%M%S).sql"
    if "$@" -f "$file" && [ -s "$file" ]; then
        if [ "$KOMPRES" = "y" ]; then
            if ada gzip; then
                if gzip -f "$file" && gzip -t "$file.gz"; then
                    file="$file.gz"
                else
                    echo -e "${KUNING}Kompresi gagal; file .sql asli dipertahankan.${NC}"
                fi
            else
                echo -e "${KUNING}gzip tidak ditemukan; file disimpan tanpa kompresi.${NC}"
            fi
        fi
        echo -e "${HIJAU}Berhasil disimpan ke: ${file} ($(du -h "$file" | cut -f1))${NC}"
        rotasi_backup "$prefix"
    else
        rm -f "$file"
        echo -e "${MERAH}Backup GAGAL. Periksa pesan error di atas (URI, password, atau versi pg_dump).${NC}"
        saran_ipv6 "$DB_URI"
        echo "Catatan: versi pg_dump harus sama/lebih baru dari versi PostgreSQL server."
    fi
}

# Mengisi array REF_ARGS untuk perintah yang butuh project-ref
siapkan_ref() {
    REF_ARGS=()
    if [ -n "$DB_REF" ]; then
        REF_ARGS=(--project-ref "$DB_REF")
        echo -e "${HIJAU}Proyek: $DB_ALIAS ($DB_REF)${NC}"
        return 0
    fi
    if sudah_link; then
        return 0
    fi
    echo -e "${KUNING}Belum ada database aktif dengan Project Ref (menu 3) dan folder belum terhubung (menu 4).${NC}"
    read -r -p "Masukkan Project Reference ID: " ref
    if ! valid_ref "$ref"; then
        echo -e "${MERAH}Project Reference ID tidak valid.${NC}"
        return 1
    fi
    REF_ARGS=(--project-ref "$ref")
}


# Mencari cara menjalankan binary supabase di Termux. Mencetak nama metode yang berhasil.
pilih_metode() {
    local b="$1"
    if ada termux-chroot && termux-chroot "$b" --version >/dev/null 2>&1; then echo chroot; return 0; fi
    if "$b" --version >/dev/null 2>&1; then echo direct; return 0; fi
    if ada grun; then
        if ada termux-chroot && termux-chroot grun "$b" --version >/dev/null 2>&1; then echo chroot-grun; return 0; fi
        if grun "$b" --version >/dev/null 2>&1; then echo grun; return 0; fi
    fi
    return 1
}

pasang_cli_termux() {
    echo "Terdeteksi lingkungan Termux."
    pkg update -y
    pkg install -y git postgresql curl tar proot file
    local arch_cli
    case "$(uname -m)" in
        aarch64|arm64) arch_cli="arm64" ;;
        x86_64)        arch_cli="amd64" ;;
        *)             arch_cli="" ;;
    esac
    rm -rf "$LOCAL_CLI_DIR/node_modules" "$LOCAL_CLI_DIR/package.json" "$LOCAL_CLI_DIR/package-lock.json"
    mkdir -p "$LOCAL_CLI_DIR/bin" "$LOCAL_CLI_DIR/real"
    local real="$LOCAL_CLI_DIR/real/supabase"
    rm -f "$real" "$LOCAL_CLI_DIR/bin/supabase"
    local metode=""

    # --- Cara 1: binary resmi Linux ---
    if [ -n "$arch_cli" ]; then
        local url="https://github.com/supabase/cli/releases/latest/download/supabase_linux_${arch_cli}.tar.gz"
        echo "Mengunduh: $url"
        if curl -fL "$url" -o "$LOCAL_CLI_DIR/supabase.tar.gz" \
           && tar -xzf "$LOCAL_CLI_DIR/supabase.tar.gz" -C "$LOCAL_CLI_DIR/real" supabase; then
            chmod +x "$real"
            rm -f "$LOCAL_CLI_DIR/supabase.tar.gz"
            echo "Jenis binary: $(file -b "$real" 2>/dev/null | cut -c1-120)"
            metode="$(pilih_metode "$real")"
            if [ -z "$metode" ]; then
                echo -e "${KUNING}Binary tidak bisa jalan langsung. Memasang glibc-runner...${NC}"
                pkg install -y glibc-repo && pkg install -y glibc-runner
                metode="$(pilih_metode "$real")"
            fi
        else
            echo -e "${MERAH}Gagal mengunduh binary resmi.${NC}"
        fi
    fi

    # --- Cara 2: build dari source dengan Go (native Android) ---
    if [ -z "$metode" ]; then
        echo -e "${KUNING}Mencoba build dari source (Go). Ini bisa memakan beberapa menit...${NC}"
        pkg install -y golang
        local src="$LOCAL_CLI_DIR/src"
        rm -rf "$src"
        if git clone --depth 1 https://github.com/supabase/cli "$src" \
           && (cd "$src" && go build -o "$real" .); then
            chmod +x "$real"
            metode="$(pilih_metode "$real")"
        else
            echo -e "${MERAH}Build dari source gagal.${NC}"
        fi
        rm -rf "$src"
    fi

    if [ -z "$metode" ]; then
        echo -e "${MERAH}Semua metode gagal menjalankan Supabase CLI di perangkat ini.${NC}"
        echo "Alternatif: gunakan proot-distro (Debian/Ubuntu) lalu jalankan skrip ini di dalamnya."
        return 1
    fi

    case "$metode" in
        chroot)      cmd_jalan='exec termux-chroot "$REAL" "$@"' ;;
        direct)      cmd_jalan='exec "$REAL" "$@"' ;;
        chroot-grun) cmd_jalan='exec termux-chroot grun "$REAL" "$@"' ;;
        grun)        cmd_jalan='exec grun "$REAL" "$@"' ;;
    esac
    {
        echo '#!/usr/bin/env bash'
        echo "REAL=\"$real\""
        echo "$cmd_jalan"
    } > "$LOCAL_CLI_DIR/bin/supabase"
    chmod +x "$LOCAL_CLI_DIR/bin/supabase"
    hash -r
    echo -e "${HIJAU}Selesai! Metode: $metode. Versi terinstal:${NC}"
    supabase --version
}


# ---------------------------------------------------------------------
# Konfigurasi akun & database (disimpan di ~/.supabase-manager, izin 600)
#   accounts.conf        : nama|access_token|tanggal_verifikasi
#   db_<akun>.conf       : alias|project_ref|database_uri
#   active_account       : nama akun aktif
#   activedb_<akun>      : alias database aktif untuk akun tersebut
# ---------------------------------------------------------------------
CONF_DIR="$HOME/.supabase-manager"
ACC_FILE="$CONF_DIR/accounts.conf"
ACTIVE_ACC_FILE="$CONF_DIR/active_account"
AKUN_AKTIF=""; TOKEN_AKTIF=""; AKUN_TGL=""
DB_ALIAS=""; DB_REF=""
CLI_VER=""

init_config() {
    mkdir -p "$CONF_DIR" && chmod 700 "$CONF_DIR"
    touch "$ACC_FILE" && chmod 600 "$ACC_FILE"
}

db_file()        { echo "$CONF_DIR/db_${AKUN_AKTIF}.conf"; }
active_db_file() { echo "$CONF_DIR/activedb_${AKUN_AKTIF}"; }

valid_label() { [[ "$1" =~ ^[A-Za-z0-9_-]{1,30}$ ]]; }

valid_uri() {
    if [[ "$1" != postgres://* && "$1" != postgresql://* ]]; then
        echo -e "${MERAH}URI tidak valid. Harus diawali postgresql:// atau postgres://${NC}"; return 1
    fi
    if [[ "$1" == *"[YOUR-PASSWORD]"* ]]; then
        echo -e "${MERAH}URI masih berisi [YOUR-PASSWORD]. Ganti dengan password asli.${NC}"; return 1
    fi
    if [[ "$1" == *"|"* ]]; then
        echo -e "${MERAH}URI tidak boleh mengandung karakter '|' (tulis sebagai %7C).${NC}"; return 1
    fi
    return 0
}

# URL-encode (byte per byte) agar password dengan karakter khusus aman di dalam URI
url_encode() {
    local LC_ALL=C
    local s="$1" out="" i c
    for ((i=0; i<${#s}; i++)); do
        c="${s:i:1}"
        case "$c" in
            [a-zA-Z0-9.~_-]) out+="$c" ;;
            *) out+="$(printf '%%%02X' "'$c")" ;;
        esac
    done
    printf '%s' "$out"
}

ekstrak_ref() {
    if [[ "$1" =~ postgres\.([a-z0-9]{20})[:@] ]]; then echo "${BASH_REMATCH[1]}"
    elif [[ "$1" =~ db\.([a-z0-9]{20})\.supabase\.co ]]; then echo "${BASH_REMATCH[1]}"
    fi
}

host_dari_uri() { local h="${1#*@}"; echo "${h%%[/?]*}"; }

# Host koneksi langsung Supabase (db.<ref>.supabase.co) hanya punya alamat IPv6
uri_langsung() { [[ "$(host_dari_uri "$1")" =~ ^db\.[a-z0-9]{20}\.supabase\.co(:[0-9]+)?$ ]]; }

# Saran bila URI memakai koneksi langsung (IPv6) -> pakai Session pooler (IPv4)
saran_ipv6() { # uri
    uri_langsung "$1" || return 0
    echo -e "${KUNING}Perhatian: URI ini memakai koneksi langsung (db.<ref>.supabase.co) yang HANYA IPv6.${NC}"
    echo "Jika jaringan Anda IPv4 (HP/Termux/seluler/banyak WiFi), koneksi akan gagal."
    echo "Solusi: Dashboard Supabase > Connect > Method: 'Session pooler' > salin URI-nya."
    echo "Bentuknya: postgresql://postgres.<ref>:PASSWORD@aws-0-<region>.pooler.supabase.com:5432/postgres"
    echo "Lalu perbarui lewat menu 3 > 6 > 2 (Ganti seluruh URI)."
}

segarkan_versi() {
    hash -r
    CLI_VER=""
    if ada supabase; then CLI_VER="$(supabase --version 2>/dev/null | head -n1)"; fi
}

hapus_baris() { # file kunci
    local tmp; tmp="$(mktemp)"
    awk -F'|' -v n="$2" '$1!=n' "$1" > "$tmp" && cat "$tmp" > "$1"
    rm -f "$tmp"
}

resolve_nama() { # file input(nomor atau nama)
    if [[ "$2" =~ ^[0-9]+$ ]]; then
        awk -F'|' -v k="$2" 'NF && NR==k{print $1; exit}' "$1"
    else
        awk -F'|' -v n="$2" '$1==n{print $1; exit}' "$1"
    fi
}

pilih_db() { # alias
    local baris
    baris="$(awk -F'|' -v n="$1" '$1==n{print; exit}' "$(db_file)")"
    [ -z "$baris" ] && return 1
    IFS='|' read -r DB_ALIAS DB_REF DB_URI <<< "$baris"
    echo "$DB_ALIAS" > "$(active_db_file)"
    return 0
}

muat_akun() { # nama
    local baris
    baris="$(awk -F'|' -v n="$1" '$1==n{print; exit}' "$ACC_FILE")"
    [ -z "$baris" ] && return 1
    AKUN_AKTIF="$1"
    IFS='|' read -r _ TOKEN_AKTIF AKUN_TGL <<< "$baris"
    export SUPABASE_ACCESS_TOKEN="$TOKEN_AKTIF"
    echo "$AKUN_AKTIF" > "$ACTIVE_ACC_FILE"
    DB_ALIAS=""; DB_REF=""; DB_URI=""
    if [ -f "$(active_db_file)" ]; then pilih_db "$(cat "$(active_db_file)")"; fi
    return 0
}

keluar_akun() {
    AKUN_AKTIF=""; TOKEN_AKTIF=""; AKUN_TGL=""
    DB_ALIAS=""; DB_REF=""; DB_URI=""
    unset SUPABASE_ACCESS_TOKEN
    rm -f "$ACTIVE_ACC_FILE"
}

# ---------------- Manajemen Akun ----------------
daftar_akun() {
    if [ ! -s "$ACC_FILE" ]; then echo "  (belum ada akun)"; return 1; fi
    local i=0 nama tok tgl mark jml
    while IFS='|' read -r nama tok tgl; do
        [ -z "$nama" ] && continue
        i=$((i+1))
        mark=" "; [ "$nama" = "$AKUN_AKTIF" ] && mark="*"
        jml=0
        [ -f "$CONF_DIR/db_${nama}.conf" ] && jml="$(grep -c . "$CONF_DIR/db_${nama}.conf" || true)"
        printf " %s[%d] %-10s ****%s db:%s %s\n" "$mark" "$i" "$nama" "${tok: -4}" "$jml" "$tgl"
    done < "$ACC_FILE"
}

tambah_akun() {
    butuh supabase || return 1
    echo "Buat Access Token di: https://supabase.com/dashboard/account/tokens"
    local nama token
    read -r -p "Nama label akun (contoh: pribadi, kantor): " nama
    if ! valid_label "$nama"; then
        echo -e "${MERAH}Label tidak valid (huruf/angka/-/_, maks 30 karakter).${NC}"; return 1
    fi
    if [ -n "$(awk -F'|' -v n="$nama" '$1==n{print 1}' "$ACC_FILE")" ]; then
        echo -e "${MERAH}Label '$nama' sudah dipakai.${NC}"; return 1
    fi
    read -r -s -p "Tempel Access Token (disembunyikan): " token; echo ""
    token="${token//[$'\r\n ']/}"
    if [[ ! "$token" =~ ^sbp_[A-Za-z0-9_]+$ ]]; then
        echo -e "${MERAH}Format token tidak valid (harus diawali sbp_).${NC}"; return 1
    fi
    echo "Memverifikasi token..."
    if ! SUPABASE_ACCESS_TOKEN="$token" supabase projects list >/dev/null 2>&1; then
        echo -e "${MERAH}Token ditolak atau tidak ada koneksi. Akun tidak disimpan.${NC}"; return 1
    fi
    echo "$nama|$token|$(date +%Y-%m-%d)" >> "$ACC_FILE"
    echo -e "${HIJAU}Akun '$nama' tersimpan.${NC}"
    read -r -p "Jadikan akun aktif sekarang? [Y/n]: " j
    [[ "$j" =~ ^[nN]$ ]] || { muat_akun "$nama" && echo -e "${HIJAU}Akun aktif: $nama${NC}"; }
}

ganti_akun() {
    daftar_akun || return 1
    local in nama
    read -r -p "Pilih akun (nomor/nama): " in
    nama="$(resolve_nama "$ACC_FILE" "$in")"
    if [ -z "$nama" ]; then echo -e "${MERAH}Akun tidak ditemukan.${NC}"; return 1; fi
    muat_akun "$nama" && echo -e "${HIJAU}Akun aktif: $nama${NC}"
    if [ -n "$DB_ALIAS" ]; then
        echo "Database aktif untuk akun ini: $DB_ALIAS"
    else
        echo "Akun ini belum punya database aktif (atur di menu 3)."
    fi
}

hapus_akun() {
    daftar_akun || return 1
    local in nama y
    read -r -p "Hapus akun (nomor/nama): " in
    nama="$(resolve_nama "$ACC_FILE" "$in")"
    if [ -z "$nama" ]; then echo -e "${MERAH}Akun tidak ditemukan.${NC}"; return 1; fi
    read -r -p "Hapus akun '$nama' beserta daftar databasenya? [y/N]: " y
    if [[ "$y" =~ ^[yY]$ ]]; then
        hapus_baris "$ACC_FILE" "$nama"
        rm -f "$CONF_DIR/db_${nama}.conf" "$CONF_DIR/activedb_${nama}"
        [ "$nama" = "$AKUN_AKTIF" ] && keluar_akun
        echo -e "${HIJAU}Akun '$nama' dihapus.${NC}"
    else
        echo "Dibatalkan."
    fi
}

verifikasi_aktif() {
    butuh supabase || return 1
    if [ -z "$AKUN_AKTIF" ]; then echo -e "${MERAH}Belum ada akun aktif.${NC}"; return 1; fi
    echo "Memverifikasi token akun '$AKUN_AKTIF'..."
    if supabase projects list; then
        local tmp; tmp="$(mktemp)"
        awk -F'|' -v OFS='|' -v n="$AKUN_AKTIF" -v d="$(date +%Y-%m-%d)" '$1==n{$3=d}1' "$ACC_FILE" > "$tmp" && cat "$tmp" > "$ACC_FILE"
        rm -f "$tmp"
        AKUN_TGL="$(date +%Y-%m-%d)"
        echo -e "${HIJAU}Token valid.${NC}"
    else
        echo -e "${MERAH}Token tidak valid/kedaluwarsa atau tidak ada koneksi.${NC}"
    fi
}

menu_akun() {
    local o
    clear
    while true; do
        judul_menu 2 noclear
        daftar_akun
        echo ""
        item 1 "Tambah akun (Access Token)"
        item 2 "Ganti akun aktif"
        item 3 "Hapus akun"
        item 4 "Verifikasi ulang akun aktif"
        item 0 "Kembali"
        read -r -p "Pilihan: " o || return 0
        case "$o" in
            1) tambah_akun ;;
            2) ganti_akun ;;
            3) hapus_akun ;;
            4) verifikasi_aktif ;;
            0) return 0 ;;
            *) echo -e "${MERAH}Pilihan tidak valid!${NC}" ;;
        esac
    done
}

# ---------------- Manajemen Database (per akun) ----------------
daftar_db() {
    local f; f="$(db_file)"
    if [ ! -s "$f" ]; then echo "  (belum ada database untuk akun ini)"; return 1; fi
    local i=0 alias ref uri mark
    while IFS='|' read -r alias ref uri; do
        [ -z "$alias" ] && continue
        i=$((i+1))
        mark=" "; [ "$alias" = "$DB_ALIAS" ] && mark="*"
        printf " %s[%d] %s\n      ref : %s\n      host: %s\n" "$mark" "$i" "$alias" "${ref:--}" "$(host_dari_uri "$uri")"
    done < "$f"
}

tambah_db() {
    local alias uri ref j
    read -r -p "Alias database (contoh: produksi, staging): " alias
    if ! valid_label "$alias"; then
        echo -e "${MERAH}Alias tidak valid (huruf/angka/-/_, maks 30 karakter).${NC}"; return 1
    fi
    if [ -n "$(awk -F'|' -v n="$alias" '$1==n{print 1}' "$(db_file)")" ]; then
        echo -e "${MERAH}Alias '$alias' sudah dipakai.${NC}"; return 1
    fi
    echo "Dashboard Supabase > Connect > Connection string (URI). Pakai 'Session pooler' bila hanya IPv4."
    echo "Ganti [YOUR-PASSWORD] dengan password database (karakter khusus harus di-URL-encode)."
    read -r -s -p "Database URI (disembunyikan): " uri; echo ""
    uri="${uri//[$'\r\n ']/}"
    valid_uri "$uri" || return 1
    saran_ipv6 "$uri"
    ref="$(ekstrak_ref "$uri")"
    if [ -z "$ref" ]; then
        read -r -p "Project Reference ID (opsional, Enter untuk lewati): " ref
        if [ -n "$ref" ] && ! valid_ref "$ref"; then
            echo -e "${MERAH}Project Reference ID tidak valid.${NC}"; return 1
        fi
    fi
    echo "$alias|$ref|$uri" >> "$(db_file)"
    echo -e "${HIJAU}Database '$alias' tersimpan${ref:+ (ref: $ref)}.${NC}"
    if [ -z "$DB_ALIAS" ]; then
        pilih_db "$alias" && echo "Otomatis dijadikan database aktif."
    else
        read -r -p "Jadikan database aktif sekarang? [Y/n]: " j
        [[ "$j" =~ ^[nN]$ ]] || { pilih_db "$alias" && echo -e "${HIJAU}Database aktif: $alias${NC}"; }
    fi
}

ganti_db() {
    daftar_db || return 1
    local in alias
    read -r -p "Pilih database (nomor/alias): " in
    alias="$(resolve_nama "$(db_file)" "$in")"
    if [ -z "$alias" ]; then echo -e "${MERAH}Database tidak ditemukan.${NC}"; return 1; fi
    pilih_db "$alias" && echo -e "${HIJAU}Database aktif: $alias ($(host_dari_uri "$DB_URI"))${NC}"
}

hapus_db() {
    daftar_db || return 1
    local in alias y
    read -r -p "Hapus database (nomor/alias): " in
    alias="$(resolve_nama "$(db_file)" "$in")"
    if [ -z "$alias" ]; then echo -e "${MERAH}Database tidak ditemukan.${NC}"; return 1; fi
    read -r -p "Hapus '$alias' dari daftar? (database di Supabase TIDAK dihapus) [y/N]: " y
    if [[ "$y" =~ ^[yY]$ ]]; then
        hapus_baris "$(db_file)" "$alias"
        if [ "$alias" = "$DB_ALIAS" ]; then
            DB_ALIAS=""; DB_REF=""; DB_URI=""; rm -f "$(active_db_file)"
        fi
        echo -e "${HIJAU}'$alias' dihapus dari daftar.${NC}"
    else
        echo "Dibatalkan."
    fi
}

ubah_db() {
    daftar_db || return 1
    local in alias baris ref uri rest hostpart userinfo user o pw tmp r j
    read -r -p "Pilih database yang diubah (nomor/alias): " in
    alias="$(resolve_nama "$(db_file)" "$in")"
    if [ -z "$alias" ]; then echo -e "${MERAH}Database tidak ditemukan.${NC}"; return 1; fi
    baris="$(awk -F'|' -v n="$alias" '$1==n{print; exit}' "$(db_file)")"
    IFS='|' read -r _ ref uri <<< "$baris"
    rest="${uri#*://}"; hostpart="${rest##*@}"; userinfo="${rest%@*}"; user="${userinfo%%:*}"
    echo -e "\\nDatabase : ${HIJAU}$alias${NC}"
    echo "User     : $user"
    echo "Host     : ${hostpart%%[/?]*}"
    echo "Ref      : ${ref:--}"
    echo ""
    item 1 "Ganti password (auto-encode)"
    item 2 "Ganti seluruh URI"
    item 3 "Ganti alias"
    item 4 "Ubah Project Ref"
    item 0 "Batal"
    read -r -p "Pilihan: " o
    local new_alias="$alias" new_ref="$ref" new_uri="$uri"
    case "$o" in
        1)
            read -r -s -p "Password baru (disembunyikan): " pw; echo ""
            if [ -z "$pw" ]; then echo -e "${MERAH}Password kosong. Dibatalkan.${NC}"; return 1; fi
            new_uri="${uri%%://*}://${user}:$(url_encode "$pw")@${hostpart}"
            ;;
        2)
            read -r -s -p "URI baru (disembunyikan): " new_uri; echo ""
            new_uri="${new_uri//[$'\r\n ']/}"
            valid_uri "$new_uri" || return 1
            saran_ipv6 "$new_uri"
            r="$(ekstrak_ref "$new_uri")"
            [ -n "$r" ] && new_ref="$r"
            ;;
        3)
            read -r -p "Alias baru: " new_alias
            if ! valid_label "$new_alias"; then
                echo -e "${MERAH}Alias tidak valid.${NC}"; return 1
            fi
            if [ "$new_alias" != "$alias" ] && [ -n "$(awk -F'|' -v n="$new_alias" '$1==n{print 1}' "$(db_file)")" ]; then
                echo -e "${MERAH}Alias '$new_alias' sudah dipakai.${NC}"; return 1
            fi
            ;;
        4)
            read -r -p "Project Reference ID baru (kosong = hapus): " new_ref
            if [ -n "$new_ref" ] && ! valid_ref "$new_ref"; then
                echo -e "${MERAH}Project Reference ID tidak valid.${NC}"; return 1
            fi
            ;;
        0) echo "Dibatalkan."; return 0 ;;
        *) echo -e "${MERAH}Pilihan tidak valid!${NC}"; return 1 ;;
    esac

    tmp="$(mktemp)"
    NEW_LINE="$new_alias|$new_ref|$new_uri" awk -F'|' -v n="$alias" \
        '$1==n{print ENVIRON["NEW_LINE"]; next} 1' "$(db_file)" > "$tmp" \
        && cat "$tmp" > "$(db_file)"
    rm -f "$tmp"
    if [ "$alias" = "$DB_ALIAS" ]; then pilih_db "$new_alias"; fi
    echo -e "${HIJAU}Database '$new_alias' diperbarui.${NC}"

    if [ "$o" = "1" ] || [ "$o" = "2" ]; then
        if ada psql; then
            read -r -p "Tes koneksi dengan kredensial baru? [Y/n]: " j
            if [[ ! "$j" =~ ^[nN]$ ]]; then
                if psql "$new_uri" -v ON_ERROR_STOP=1 -At -c "select 'Terhubung ke ' || current_database()"; then
                    echo -e "${HIJAU}Koneksi berhasil.${NC}"
                else
                    echo -e "${MERAH}Koneksi GAGAL. Periksa password/URI (tersimpan, bisa diubah lagi).${NC}"
                fi
            fi
        fi
    fi
}

tes_koneksi() {
    butuh psql || return 1
    if [ -z "$DB_ALIAS" ]; then echo -e "${MERAH}Belum ada database aktif.${NC}"; return 1; fi
    echo "Menguji koneksi ke '$DB_ALIAS'..."
    saran_ipv6 "$DB_URI"
    local out
    if out="$(psql "$DB_URI" -v ON_ERROR_STOP=1 -At -c "select 'Terhubung ke ' || current_database() || ' | ' || split_part(version(), ',', 1)" 2>&1)"; then
        echo "$out"
        echo -e "${HIJAU}Koneksi berhasil.${NC}"
    else
        echo "$out"
        echo -e "${MERAH}Koneksi GAGAL.${NC}"
        if [[ "$out" == *"Network is unreachable"* || "$out" == *"could not translate host name"* ]]; then
            if uri_langsung "$DB_URI"; then
                echo "Penyebab: host langsung hanya IPv6, jaringan Anda tidak mendukungnya. Pakai Session pooler (lihat saran di atas)."
            else
                echo "Penyebab: host tidak terjangkau. Periksa koneksi internet dan penulisan host pada URI."
            fi
        elif [[ "$out" == *"password authentication failed"* ]]; then
            echo "Penyebab: password salah. Perbarui lewat menu 3 > 6 > 1."
        elif [[ "$out" == *"Tenant or user not found"* ]]; then
            echo "Penyebab: user/ref pada URI pooler salah (harus postgres.<ref>) atau region host tidak sesuai."
        fi
    fi
}

link_db_aktif() {
    butuh supabase || return 1
    if [ -z "$DB_REF" ]; then
        echo -e "${MERAH}Database aktif tidak punya Project Ref. Tambahkan ulang dengan URI Supabase standar.${NC}"; return 1
    fi
    [ -d supabase ] || supabase init || return 1
    if supabase link --project-ref "$DB_REF"; then
        echo -e "${HIJAU}Folder ini terhubung ke proyek $DB_REF ($DB_ALIAS).${NC}"
    else
        echo -e "${MERAH}Link gagal. Pastikan token akun aktif punya akses ke proyek ini.${NC}"
    fi
}

menu_db() {
    if [ -z "$AKUN_AKTIF" ]; then
        echo -e "${MERAH}Belum ada akun aktif. Tambah/pilih akun di menu 2 dulu.${NC}"
        return 1
    fi
    touch "$(db_file)"; chmod 600 "$(db_file)"
    local o
    clear
    while true; do
        judul_menu 3 noclear
        daftar_db
        echo ""
        item 1 "Tambah database"
        item 2 "Ganti database aktif"
        item 3 "Hapus dari daftar"
        item 4 "Tes koneksi database aktif"
        item 5 "Link folder ke proyek aktif"
        item 6 "Ubah database (pass/URI/alias)"
        item 0 "Kembali"
        read -r -p "Pilihan: " o || return 0
        case "$o" in
            1) tambah_db ;;
            2) ganti_db ;;
            3) hapus_db ;;
            4) tes_koneksi ;;
            5) link_db_aktif ;;
            6) ubah_db ;;
            0) return 0 ;;
            *) echo -e "${MERAH}Pilihan tidak valid!${NC}" ;;
        esac
    done
}

# ---------------- Header ----------------
tampil_header() {
    local n_akun=0 n_db=0 ref_link st="" t
    [ -s "$ACC_FILE" ] && n_akun="$(grep -c . "$ACC_FILE" || true)"
    clear
    garis; tengah "SUPABASE MANAGER"; garis
    if [ -n "$AKUN_AKTIF" ]; then
        [ -s "$(db_file)" ] && n_db="$(grep -c . "$(db_file)" || true)"
        kv Akun "$AKUN_AKTIF (****${TOKEN_AKTIF: -4})"
        kv Daftar "$n_akun akun, $n_db database"
    else
        kv Akun "${TY}(belum ada) menu 2${TN}"
    fi
    if [ -n "$DB_ALIAS" ]; then
        kv DB "$DB_ALIAS"
        kv Ref "${DB_REF:--}"
        kv Host "$(host_dari_uri "$DB_URI")"
    elif [ -n "$DB_URI" ]; then
        kv DB "${TY}URI sesi${TN} ($(host_dari_uri "$DB_URI"))"
    else
        kv DB "${TY}(belum dipilih) menu 3${TN}"
    fi
    ref_link="$(ref_tertaut)"
    kv Folder "$(pendek "$PWD")"
    kv Link "${ref_link:-${TY}(belum)${TN}}"
    for t in psql pg_dump; do
        if ada "$t"; then st="$st $t:OK"; else st="$st $t:-"; fi
    done
    kv CLI "${CLI_VER:-${TR}belum terpasang (menu 1)${TN}}"
    kv Tools "${st# }"
    garis
}

# Argumen pg_dump untuk data Auth (users) & Storage (metadata bucket/objek).
# Tabel migrasi dikecualikan karena sudah terisi di proyek tujuan (bisa bentrok).
AUTH_STORAGE_ARGS=(--data-only --no-owner --schema=auth --schema=storage
                   --exclude-table=auth.schema_migrations --exclude-table=storage.migrations)

# Mengumpulkan semua database tersimpan dari SEMUA akun -> DB_LABEL[], DB_URIS[]
kumpul_db() {
    DB_LABEL=(); DB_URIS=()
    local f akun alias ref uri
    for f in "$CONF_DIR"/db_*.conf; do
        [ -f "$f" ] || continue
        akun="${f##*/db_}"; akun="${akun%.conf}"
        while IFS='|' read -r alias ref uri; do
            [ -z "$alias" ] && continue
            DB_LABEL+=("$akun/$alias"); DB_URIS+=("$uri")
        done < "$f"
    done
}

# Memilih database (tersimpan atau manual). Hasil: PILIH_LABEL, PILIH_URI
pilih_db_klon() { # teks judul
    kumpul_db
    PILIH_LABEL=""; PILIH_URI=""
    echo -e "\n${KUNING}$1${NC}"
    local i in uri
    for i in "${!DB_LABEL[@]}"; do
        printf "  [%d] %s\n      %s\n" $((i+1)) "${DB_LABEL[$i]}" "$(host_dari_uri "${DB_URIS[$i]}")"
    done
    item m "Masukkan URI manual"
    read -r -p "Pilih: " in || return 1
    if [[ "$in" =~ ^[mM]$ ]]; then
        read -r -s -p "Database URI (disembunyikan): " uri; echo ""
        uri="${uri//[$'\r\n ']/}"
        valid_uri "$uri" || return 1
        PILIH_LABEL="manual"; PILIH_URI="$uri"
    elif [[ "$in" =~ ^[0-9]+$ ]] && [ "$in" -ge 1 ] && [ "$in" -le "${#DB_LABEL[@]}" ]; then
        PILIH_LABEL="${DB_LABEL[$((in-1))]}"; PILIH_URI="${DB_URIS[$((in-1))]}"
    else
        echo -e "${MERAH}Pilihan tidak valid.${NC}"; return 1
    fi
    return 0
}

klon_database() {
    butuh pg_dump psql || return 1
    judul_menu 16
    pilih_db_klon "SUMBER (database yang disalin):" || return 1
    local src="$PILIH_URI" src_label="$PILIH_LABEL"
    pilih_db_klon "TUJUAN (akan diisi/ditambah datanya):" || return 1
    local tgt="$PILIH_URI" tgt_label="$PILIH_LABEL"
    if [ "$src" = "$tgt" ]; then
        echo -e "${MERAH}Sumber dan tujuan sama! Dibatalkan.${NC}"; return 1
    fi

    echo -e "\nCakupan yang disalin:"
    item 1 "Struktur + data (schema user)"
    item 2 "Struktur saja"
    item 3 "Struktur + data + Auth & Storage"
    local cak; read -r -p "Pilihan [1/2/3]: " cak
    local mode=()
    case "$cak" in
        1|3) ;;
        2)   mode=(--schema-only) ;;
        *)   echo -e "${MERAH}Pilihan tidak valid.${NC}"; return 1 ;;
    esac

    echo -e "\nRingkasan: ${HIJAU}$src_label${NC}  -->  ${MERAH}$tgt_label${NC}"
    echo -e "${MERAH}PERINGATAN:${NC} gunakan database tujuan yang KOSONG/baru. Objek/data yang sudah"
    echo "ada di tujuan bisa bentrok. Semua dijalankan dalam satu transaksi (gagal = rollback)."
    [ "$cak" = "3" ] && echo "Auth & Storage hanya menyalin DATA tabel (user & metadata); file fisik di bucket TIDAK ikut."
    local k; read -r -p "Ketik KLON untuk melanjutkan: " k
    if [ "$k" != "KLON" ]; then echo "Dibatalkan."; return 0; fi

    mkdir -p "$BACKUP_DIR"
    local stamp f_main f_auth excl s
    stamp="$(date +%Y%m%d_%H%M%S)"
    f_main="$BACKUP_DIR/clone_${stamp}.sql"
    f_auth="$BACKUP_DIR/auth_storage_clone_${stamp}.sql"
    excl=(); for s in "${SCHEMA_SISTEM[@]}"; do excl+=(--exclude-schema="$s"); done

    echo -e "\n[1/3] Mengambil dump dari sumber..."
    if ! pg_dump "$src" --no-owner "${excl[@]}" "${mode[@]}" -f "$f_main" || [ ! -s "$f_main" ]; then
        rm -f "$f_main"
        echo -e "${MERAH}Dump sumber GAGAL. Periksa URI/password/versi pg_dump.${NC}"; return 1
    fi
    local args=(-v ON_ERROR_STOP=1 --single-transaction -c "SET session_replication_role = replica" -f "$f_main")
    if [ "$cak" = "3" ]; then
        echo "[2/3] Mengambil data Auth & Storage..."
        if ! pg_dump "$src" "${AUTH_STORAGE_ARGS[@]}" -f "$f_auth" || [ ! -s "$f_auth" ]; then
            rm -f "$f_main" "$f_auth"
            echo -e "${MERAH}Dump Auth & Storage GAGAL.${NC}"; return 1
        fi
        args+=(-f "$f_auth")
    else
        echo "[2/3] (Auth & Storage dilewati)"
    fi
    echo "[3/3] Memuat ke tujuan..."
    if psql "$tgt" "${args[@]}"; then
        echo -e "${HIJAU}Clone selesai: $src_label -> $tgt_label${NC}"
        echo "File dump tersimpan di $BACKUP_DIR/ (bisa dihapus bila tidak diperlukan)."
    else
        echo -e "${MERAH}Clone GAGAL dan dibatalkan (rollback); tujuan tidak berubah. Lihat error di atas.${NC}"
        echo "Dump sumber tetap tersimpan: $f_main"
    fi
    rotasi_backup clone
    rotasi_backup auth_storage_clone
}

# ---------------------------------------------------------------------
# Pengaturan backup: kompresi (.sql.gz) & rotasi (simpan N terakhir per jenis)
# ---------------------------------------------------------------------
SETTING_FILE="$CONF_DIR/settings.conf"
KOMPRES="y"
SIMPAN_N="7"
JENIS_BACKUP=(schema data full_backup auth_storage_data roles clone auth_storage_clone)

muat_pengaturan() {
    KOMPRES="y"; SIMPAN_N="7"
    [ -f "$SETTING_FILE" ] || return 0
    local v
    v="$(grep -m1 '^KOMPRES=' "$SETTING_FILE" | cut -d= -f2)"
    [[ "$v" =~ ^[yn]$ ]] && KOMPRES="$v"
    v="$(grep -m1 '^SIMPAN_N=' "$SETTING_FILE" | cut -d= -f2)"
    [[ "$v" =~ ^[0-9]{1,4}$ ]] && SIMPAN_N="$v"
    return 0
}

simpan_pengaturan() {
    printf 'KOMPRES=%s\nSIMPAN_N=%s\n' "$KOMPRES" "$SIMPAN_N" > "$SETTING_FILE"
    chmod 600 "$SETTING_FILE"
}

# Menyisakan SIMPAN_N file terbaru untuk satu jenis backup (0 = tanpa batas)
rotasi_backup() { # prefix
    [[ "$SIMPAN_N" =~ ^[0-9]+$ ]] && [ "$SIMPAN_N" -gt 0 ] || return 0
    local files=() f total hapus i
    while IFS= read -r f; do files+=("$f"); done < <(
        ls -1 "$BACKUP_DIR" 2>/dev/null | grep -E "^${1}_[0-9]{8}_[0-9]{6}\.sql(\.gz)?$" | sort)
    total=${#files[@]}
    hapus=$(( total - SIMPAN_N ))
    if [ "$hapus" -gt 0 ]; then
        for ((i=0; i<hapus; i++)); do
            rm -f "$BACKUP_DIR/${files[$i]}"
            echo -e "${KUNING}Rotasi: backup lama dihapus -> ${files[$i]}${NC}"
        done
    fi
}

# Restore dari .sql atau .sql.gz. Argumen tambahan diteruskan ke psql.
jalankan_restore() { # file [arg psql...]
    local f="$1"; shift
    if [[ "$f" == *.gz ]]; then
        ada gzip || { echo -e "${MERAH}gzip tidak ditemukan.${NC}"; return 1; }
        if ! gzip -t "$f"; then
            echo -e "${MERAH}File .gz rusak atau tidak lengkap. Restore dibatalkan.${NC}"; return 1
        fi
        ( set -o pipefail; gzip -dc "$f" | psql "$DB_URI" -v ON_ERROR_STOP=1 --single-transaction "$@" -f - )
    else
        psql "$DB_URI" -v ON_ERROR_STOP=1 --single-transaction "$@" -f "$f"
    fi
}

daftar_file_backup() {
    ls -1 "$BACKUP_DIR" 2>/dev/null | grep -E '\.sql(\.gz)?$' | sort
}

menu_backup_setting() {
    local o j n y
    clear
    while true; do
        local jml=0 ukuran="0"
        jml="$(daftar_file_backup | grep -c . || true)"
        [ -d "$BACKUP_DIR" ] && ukuran="$(du -sh "$BACKUP_DIR" 2>/dev/null | cut -f1)"
        judul_menu 17 noclear
        kv Folder "$PWD/$BACKUP_DIR  ($jml file, $ukuran)"
        kv Kompres "$([ "$KOMPRES" = "y" ] && echo "AKTIF (.sql.gz)" || echo "MATI (.sql)")"
        kv Rotasi "$([ "$SIMPAN_N" -gt 0 ] && echo "simpan $SIMPAN_N terbaru per jenis" || echo "tanpa batas")"
        echo ""
        item 1 "Aktifkan/matikan kompresi"
        item 2 "Jumlah backup disimpan (0=bebas)"
        item 3 "Lihat daftar file backup"
        item 4 "Kompres semua .sql lama"
        item 5 "Terapkan rotasi (hapus yg lama)"
        item 6 "Hapus file backup tertentu"
        item 0 "Kembali"
        read -r -p "Pilihan: " o || return 0
        case "$o" in
            1)
                if [ "$KOMPRES" = "y" ]; then KOMPRES="n"; else KOMPRES="y"; fi
                simpan_pengaturan
                echo -e "${HIJAU}Kompresi: $KOMPRES${NC}"
                ;;
            2)
                read -r -p "Jumlah backup disimpan per jenis [0-9999]: " n
                if [[ "$n" =~ ^[0-9]{1,4}$ ]]; then
                    SIMPAN_N="$((10#$n))"; simpan_pengaturan
                    echo -e "${HIJAU}Tersimpan: $SIMPAN_N${NC}"
                else
                    echo -e "${MERAH}Masukkan angka 0-9999.${NC}"
                fi
                ;;
            3)
                if [ -d "$BACKUP_DIR" ] && [ "$jml" -gt 0 ]; then
                    ( cd "$BACKUP_DIR" && ls -lh --time-style=long-iso $(daftar_file_backup) 2>/dev/null | awk '{print $5"\t"$6" "$7"\t"$8}' )
                else
                    echo "(belum ada file backup)"
                fi
                ;;
            4)
                if ! ada gzip; then echo -e "${MERAH}gzip tidak ditemukan.${NC}"; continue; fi
                local f c=0
                for f in "$BACKUP_DIR"/*.sql; do
                    [ -f "$f" ] || continue
                    if gzip -f "$f" && gzip -t "$f.gz"; then c=$((c+1)); echo "Dikompres: $(basename "$f").gz"; fi
                done
                echo -e "${HIJAU}$c file dikompres.${NC}"
                ;;
            5)
                if [ "$SIMPAN_N" -eq 0 ]; then
                    echo "Rotasi nonaktif (batas 0). Atur jumlah di opsi 2."
                else
                    for j in "${JENIS_BACKUP[@]}"; do rotasi_backup "$j"; done
                    echo -e "${HIJAU}Rotasi selesai.${NC}"
                fi
                ;;
            6)
                local i=0 nama
                local list=()
                while IFS= read -r nama; do list+=("$nama"); done < <(daftar_file_backup)
                if [ "${#list[@]}" -eq 0 ]; then echo "(belum ada file backup)"; continue; fi
                for nama in "${list[@]}"; do i=$((i+1)); printf "  [%d] %s\n" "$i" "$nama"; done
                read -r -p "Nomor file yang dihapus: " n
                if [[ "$n" =~ ^[0-9]+$ ]] && [ "$n" -ge 1 ] && [ "$n" -le "${#list[@]}" ]; then
                    read -r -p "Hapus '${list[$((n-1))]}'? [y/N]: " y
                    if [[ "$y" =~ ^[yY]$ ]]; then
                        rm -f "$BACKUP_DIR/${list[$((n-1))]}"
                        echo -e "${HIJAU}Dihapus.${NC}"
                    else
                        echo "Dibatalkan."
                    fi
                else
                    echo -e "${MERAH}Nomor tidak valid.${NC}"
                fi
                ;;
            0) return 0 ;;
            *) echo -e "${MERAH}Pilihan tidak valid!${NC}" ;;
        esac
    done
}

# ---------------------------------------------------------------------
# Ekspor / Impor CSV (memakai psql \copy: sisi klien, tanpa hak superuser)
# ---------------------------------------------------------------------
CSV_DIR="exports"

# Mengisi TBL_LIST[] dengan nama tabel (sudah ter-quote oleh PostgreSQL) selain schema sistem
daftar_tabel() {
    TBL_LIST=()
    local excl="'pg_catalog','information_schema'" sc out l
    for sc in "${SCHEMA_SISTEM[@]}"; do excl+=",'$sc'"; done
    if ! out="$(psql "$DB_URI" -v ON_ERROR_STOP=1 -At \
        -c "select format('%I.%I', schemaname, tablename) from pg_tables where schemaname not in ($excl) order by 1" 2>&1)"; then
        echo -e "${MERAH}Gagal membaca daftar tabel:${NC}\n$out"
        return 1
    fi
    while IFS= read -r l; do [ -n "$l" ] && TBL_LIST+=("$l"); done <<< "$out"
    return 0
}

# Memilih tabel dari daftar atau ketik manual. Hasil: PILIH_TBL
pilih_tabel() { # judul
    PILIH_TBL=""
    daftar_tabel || return 1
    echo -e "\n${KUNING}$1${NC}"
    local i in
    for i in "${!TBL_LIST[@]}"; do printf "  [%d] %s\n" $((i+1)) "${TBL_LIST[$i]}"; done
    [ "${#TBL_LIST[@]}" -eq 0 ] && echo "  (tidak ada tabel di schema user)"
    item t "Ketik nama manual (schema.tabel)"
    read -r -p "Pilih: " in || return 1
    if [[ "$in" =~ ^[tT]$ ]]; then
        read -r -p "Nama tabel (huruf kecil, contoh public.profiles): " in
        if [[ ! "$in" =~ ^[A-Za-z_][A-Za-z0-9_]*(\.[A-Za-z_][A-Za-z0-9_]*)?$ ]]; then
            echo -e "${MERAH}Nama tidak valid. Pakai huruf/angka/_ saja (format schema.tabel).${NC}"
            return 1
        fi
        PILIH_TBL="$in"
    elif [[ "$in" =~ ^[0-9]+$ ]] && [ "$in" -ge 1 ] && [ "$in" -le "${#TBL_LIST[@]}" ]; then
        PILIH_TBL="${TBL_LIST[$((in-1))]}"
    else
        echo -e "${MERAH}Pilihan tidak valid.${NC}"; return 1
    fi
    if [[ "$PILIH_TBL" == auth.* ]]; then
        echo -e "${KUNING}Perhatian: schema auth berisi data sensitif (email, hash password, dll). Simpan file dengan aman.${NC}"
    fi
    return 0
}

nama_aman() { printf '%s' "$1" | tr -c 'A-Za-z0-9_.-' '_'; }

# Menjalankan ekspor read-only. Args: <ekspresi sumber: tabel atau (query)> <prefix file>
jalankan_ekspor() {
    local sumber="$1" prefix="$2"
    mkdir -p "$CSV_DIR"
    local file="$CSV_DIR/$(nama_aman "$prefix")_$(date +%Y%m%d_%H%M%S).csv"
    if psql "$DB_URI" -v ON_ERROR_STOP=1 \
        -c "BEGIN READ ONLY" \
        -c "\\copy $sumber to '$file' with (format csv, header true)" \
        -c "COMMIT" && [ -s "$file" ]; then
        chmod 600 "$file"
        echo -e "${HIJAU}Berhasil diekspor: $file ($(du -h "$file" | cut -f1))${NC}"
    else
        rm -f "$file"
        echo -e "${MERAH}Ekspor GAGAL. Lihat pesan error di atas.${NC}"
        return 1
    fi
}

ekspor_tabel() {
    pilih_tabel "TABEL yang diekspor:" || return 1
    local tbl="$PILIH_TBL" lim sumber
    read -r -p "Batasi jumlah baris (Enter = semua): " lim
    if [ -n "$lim" ] && [[ ! "$lim" =~ ^[0-9]+$ ]]; then
        echo -e "${MERAH}Jumlah baris harus angka.${NC}"; return 1
    fi
    if [ -n "$lim" ]; then sumber="(select * from $tbl limit $lim)"; else sumber="$tbl"; fi
    jalankan_ekspor "$sumber" "$tbl"
}

ekspor_query() {
    echo "Masukkan query SELECT satu baris (read-only, tanpa ';' di tengah)."
    local q
    read -r -p "SQL: " q
    q="${q%"${q##*[![:space:]]}"}"; q="${q%;}"
    if [[ ! "$q" =~ ^[[:space:]]*([Ss][Ee][Ll][Ee][Cc][Tt]|[Ww][Ii][Tt][Hh])[[:space:]] ]]; then
        echo -e "${MERAH}Hanya query SELECT/WITH yang diizinkan.${NC}"; return 1
    fi
    if [[ "$q" == *";"* ]]; then
        echo -e "${MERAH}Hanya satu pernyataan yang diizinkan.${NC}"; return 1
    fi
    jalankan_ekspor "($q)" "query"
}

impor_csv() {
    local file tbl
    echo -e "\nFile CSV yang tersedia:"
    local lst
    lst="$(ls -1 "$CSV_DIR"/*.csv ./*.csv 2>/dev/null)"
    if [ -n "$lst" ]; then echo "$lst"; else echo "(tidak ada file .csv)"; fi
    read -r -p "Nama/path file CSV: " file
    if [ ! -f "$file" ] && [ -f "$CSV_DIR/$file" ]; then file="$CSV_DIR/$file"; fi
    if [ ! -f "$file" ]; then echo -e "${MERAH}File '$file' tidak ditemukan.${NC}"; return 1; fi
    if [[ "$file" == *"'"* ]]; then echo -e "${MERAH}Path file tidak boleh mengandung tanda petik tunggal.${NC}"; return 1; fi
    if [ ! -s "$file" ]; then echo -e "${MERAH}File kosong.${NC}"; return 1; fi

    local dsel delim=","
    read -r -p "Pemisah kolom: 1=koma(,) 2=titik koma(;) 3=pipa(|) [1]: " dsel
    case "$dsel" in 2) delim=";" ;; 3) delim="|" ;; ""|1) delim="," ;; *) echo -e "${MERAH}Pilihan tidak valid.${NC}"; return 1 ;; esac

    local hflag="true" h
    read -r -p "Baris pertama adalah header? [Y/n]: " h
    [[ "$h" =~ ^[nN]$ ]] && hflag="false"

    pilih_tabel "TABEL tujuan impor:" || return 1
    tbl="$PILIH_TBL"

    local colspec="" hdr c cols=() out=() mode
    if [ "$hflag" = "true" ]; then
        echo "Pemetaan kolom:"
        item 1 "Ikuti nama kolom header CSV"
        item 2 "Semua kolom tabel (urut)"
        read -r -p "Pilihan [1/2]: " mode
        if [ "$mode" = "1" ]; then
            hdr="$(head -n1 "$file" | tr -d '\r' | sed '1s/^\xEF\xBB\xBF//')"
            IFS="$delim" read -r -a cols <<< "$hdr"
            for c in "${cols[@]}"; do
                c="${c#"${c%%[![:space:]]*}"}"; c="${c%"${c##*[![:space:]]}"}"
                c="${c#\"}"; c="${c%\"}"
                if [[ ! "$c" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]]; then
                    echo -e "${MERAH}Nama kolom header '$c' tidak valid untuk pemetaan otomatis. Gunakan opsi 2.${NC}"
                    return 1
                fi
                out+=("\"$c\"")
            done
            colspec=" ($(IFS=,; echo "${out[*]}"))"
        elif [ "$mode" != "2" ]; then
            echo -e "${MERAH}Pilihan tidak valid.${NC}"; return 1
        fi
    fi

    local total
    total="$(wc -l < "$file" | tr -d ' ')"
    [ "$hflag" = "true" ] && total=$((total-1))
    echo -e "\nPratinjau (3 baris pertama):"
    head -n 3 "$file" | cut -c1-120
    echo -e "\nTarget : ${HIJAU}${DB_ALIAS:-database sesi}${NC} ($(host_dari_uri "$DB_URI"))"
    echo "Tabel  : $tbl${colspec}"
    echo "Baris  : sekitar $total (data ditambahkan/append, tabel TIDAK dikosongkan)"
    echo "Impor berjalan sebagai satu operasi: jika ada baris yang salah, tidak ada data yang masuk."
    local y
    read -r -p "Lanjutkan impor? [y/N]: " y
    if [[ ! "$y" =~ ^[yY]$ ]]; then echo "Dibatalkan."; return 0; fi

    if psql "$DB_URI" -v ON_ERROR_STOP=1 \
        -c "\\copy ${tbl}${colspec} from '$file' with (format csv, header $hflag, delimiter '$delim')"; then
        echo -e "${HIJAU}Impor selesai.${NC}"
    else
        echo -e "${MERAH}Impor GAGAL; tidak ada data yang masuk. Periksa tipe data, jumlah kolom, dan pemisah.${NC}"
        return 1
    fi
}

menu_csv() {
    butuh psql || return 1
    ambil_uri || return 1
    local o
    clear
    while true; do
        judul_menu 18 noclear
        item 1 "Ekspor tabel ke CSV"
        item 2 "Ekspor hasil query ke CSV"
        item 3 "Impor CSV ke tabel"
        item 4 "Lihat daftar file CSV"
        item 0 "Kembali"
        read -r -p "Pilihan: " o || return 0
        case "$o" in
            1) ekspor_tabel ;;
            2) ekspor_query ;;
            3) impor_csv ;;
            4) ls -lh "$CSV_DIR"/*.csv 2>/dev/null || echo "(belum ada file CSV di $CSV_DIR/)" ;;
            0) return 0 ;;
            *) echo -e "${MERAH}Pilihan tidak valid!${NC}" ;;
        esac
    done
}

init_config
muat_pengaturan
segarkan_versi
if [ -s "$ACTIVE_ACC_FILE" ]; then muat_akun "$(cat "$ACTIVE_ACC_FILE")" || true; fi

# ---------------------------------------------------------------------
# Loop menu utama
# ---------------------------------------------------------------------
while true; do
    tampil_header
    printf ' %sAlur:%s 2 akun > 3 database > menu\n' "$TB" "$TN"
    printf ' %sKetik ?N untuk cara pakai menu N%s\n' "$TD" "$TN"
    garis
    kategori "SETUP & AKUN"
    item 1 "Install CLI & Tools"
    item 2 "Manajemen Akun"
    item 3 "Manajemen Database"
    item 4 "Init & Link Proyek"
    item 5 "Daftar Proyek"
    kategori "BACKUP & RESTORE"
    item 6 "Backup Struktur"
    item 7 "Backup Data"
    item 8 "Backup Full (+Auth/Storage)"
    item 9 "Backup Roles"
    item 10 "Restore File SQL"
    item 11 "Push Migrasi"
    kategori "QUERY & DEV TOOLS"
    item 12 "Query SQL"
    item 13 "Generate Types TS"
    item 14 "Edge Functions"
    item 15 "Secrets / Env"
    kategori "MIGRASI & LAINNYA"
    item 16 "Clone Database"
    item 17 "Pengaturan Backup"
    item 18 "Ekspor / Impor CSV"
    item 19 "Logout Akun"
    item 0 "Keluar"
    garis
    keys "angka=pilih" "?N=cara pakai"
    read -r -p "Pilih menu: " menu || { echo ""; exit 0; }
    if [[ "$menu" =~ ^\?([0-9]+)$ ]]; then
        if [ -n "$(nama_menu "${BASH_REMATCH[1]}")" ]; then
            judul_menu "${BASH_REMATCH[1]}"
        else
            echo -e "${MERAH}Menu tidak ada.${NC}"
        fi
        pause
        continue
    fi

    case "$menu" in
        1)
            judul_menu 1
            if [ "$ES_TERMUX" = "1" ]; then
                pasang_cli_termux
            elif ada apt-get; then
                echo "Terdeteksi lingkungan Debian/Ubuntu."
                SUDO=""
                [ "$(id -u)" -ne 0 ] && ada sudo && SUDO="sudo"
                $SUDO apt-get update && $SUDO apt-get install -y nodejs npm git curl postgresql-client
            else
                echo "Pastikan Node.js (npm) dan PostgreSQL client (psql, pg_dump, pg_dumpall) sudah terinstal."
            fi
            if [ "$ES_TERMUX" != "1" ]; then
                if ! ada npm; then
                    echo -e "${MERAH}npm tidak ditemukan. Instal Node.js terlebih dahulu.${NC}"
                else
                    # 'npm install -g supabase' tidak didukung, jadi dipasang lokal
                    mkdir -p "$LOCAL_CLI_DIR"
                    if npm install --prefix "$LOCAL_CLI_DIR" supabase; then
                        echo -e "${HIJAU}Selesai! Versi terinstal:${NC}"
                        supabase --version
                    else
                        echo -e "${MERAH}Instalasi Supabase CLI gagal.${NC}"
                    fi
                fi
            fi
            segarkan_versi
            for t in psql pg_dump pg_dumpall; do
                ada "$t" || echo -e "${MERAH}Peringatan: '$t' belum tersedia.${NC}"
            done
            pause
            ;;

        2)
            menu_akun
            ;;

        3)
            menu_db || pause
            ;;

        4)
            butuh supabase || { pause; continue; }
            judul_menu 4
            if [ ! -d "supabase" ]; then
                supabase init || { echo -e "${MERAH}Init gagal.${NC}"; pause; continue; }
            fi
            if [ -n "$DB_REF" ]; then
                read -r -p "Project Reference ID [Enter = $DB_REF ($DB_ALIAS)]: " ref_id
                ref_id="${ref_id:-$DB_REF}"
            else
                read -r -p "Masukkan Project Reference ID (contoh: abcdefghijklmnopqrst): " ref_id
            fi
            if ! valid_ref "$ref_id"; then
                echo -e "${MERAH}Project Reference ID tidak valid (harus 15-25 huruf kecil/angka).${NC}"
            elif supabase link --project-ref "$ref_id"; then
                echo -e "${HIJAU}Proyek berhasil dihubungkan.${NC}"
            else
                echo -e "${MERAH}Link gagal. Pastikan sudah login (menu 2) dan ID benar.${NC}"
            fi
            pause
            ;;

        5)
            butuh supabase || { pause; continue; }
            judul_menu 5
            supabase projects list || echo -e "${MERAH}Gagal. Pastikan sudah login (menu 2).${NC}"
            pause
            ;;

        6)
            judul_menu 6
            butuh pg_dump || { pause; continue; }
            ambil_uri || { pause; continue; }
            jalankan_dump "schema" pg_dump "$DB_URI" --schema-only --schema=public --no-owner
            pause
            ;;

        7)
            judul_menu 7
            butuh pg_dump || { pause; continue; }
            ambil_uri || { pause; continue; }
            jalankan_dump "data" pg_dump "$DB_URI" --data-only --schema=public --no-owner
            pause
            ;;

        8)
            judul_menu 8
            butuh pg_dump || { pause; continue; }
            ambil_uri || { pause; continue; }
            excl=()
            for s in "${SCHEMA_SISTEM[@]}"; do excl+=(--exclude-schema="$s"); done
            jalankan_dump "full_backup" pg_dump "$DB_URI" --no-owner "${excl[@]}"
            read -r -p "Sertakan juga data Auth (users) & Storage (metadata bucket/objek)? [y/N]: " inc
            if [[ "$inc" =~ ^[yY]$ ]]; then
                echo "Catatan: hanya DATA tabel; file fisik di bucket Storage TIDAK ikut ter-backup."
                jalankan_dump "auth_storage_data" pg_dump "$DB_URI" "${AUTH_STORAGE_ARGS[@]}"
            fi
            pause
            ;;

        9)
            judul_menu 9
            butuh pg_dumpall || { pause; continue; }
            ambil_uri || { pause; continue; }
            echo "Catatan: password role tidak ikut ter-dump (dibatasi Supabase)."
            jalankan_dump "roles" pg_dumpall -d "$DB_URI" --roles-only --no-role-passwords
            pause
            ;;

        10)
            judul_menu 10
            butuh psql || { pause; continue; }
            ambil_uri || { pause; continue; }
            echo -e "\nDaftar file .sql yang tersedia:"
            lst_sql="$(ls -1 "$BACKUP_DIR"/*.sql "$BACKUP_DIR"/*.sql.gz ./*.sql ./*.sql.gz 2>/dev/null)"
            if [ -n "$lst_sql" ]; then echo "$lst_sql"; else echo "(tidak ada file .sql / .sql.gz)"; fi
            echo ""
            read -r -p "Masukkan nama/path file (.sql / .sql.gz) yang akan di-restore: " file_sql
            if [ ! -f "$file_sql" ] && [ -f "$BACKUP_DIR/$file_sql" ]; then
                file_sql="$BACKUP_DIR/$file_sql"
            fi
            if [ ! -f "$file_sql" ]; then
                echo -e "${MERAH}File '$file_sql' tidak ditemukan!${NC}"
            else
                echo -e "${MERAH}PERINGATAN:${NC} restore akan menimpa/menambah data di database tujuan."
                echo "Gunakan database KOSONG/proyek baru. Restore berjalan dalam satu transaksi:"
                echo "bila ada error, seluruh perubahan dibatalkan."
                read -r -p "Lanjutkan restore '$file_sql'? [y/N]: " yakin
                if [[ "$yakin" =~ ^[yY]$ ]]; then
                    rs_extra=()
                    if [[ "$(basename "$file_sql")" == auth_storage* ]]; then
                        echo "File Auth & Storage terdeteksi: memakai session_replication_role=replica."
                        echo "Pastikan tabel auth/storage di tujuan masih kosong (proyek baru)."
                        rs_extra=(-c "SET session_replication_role = replica")
                    fi
                    if jalankan_restore "$file_sql" "${rs_extra[@]}"; then
                        echo -e "${HIJAU}Proses restore selesai!${NC}"
                    else
                        echo -e "${MERAH}Restore GAGAL dan dibatalkan (rollback). Lihat error di atas.${NC}"
                        saran_ipv6 "$DB_URI"
                    fi
                else
                    echo "Dibatalkan."
                fi
            fi
            pause
            ;;

        11)
            judul_menu 11
            butuh supabase || { pause; continue; }
            if ! ls supabase/migrations/*.sql >/dev/null 2>&1; then
                echo -e "${MERAH}Tidak ada file migrasi di supabase/migrations/.${NC}"
                echo "Buat dengan: supabase migration new nama_migrasi"
            elif [ -z "$DB_ALIAS" ] && ! sudah_link; then
                echo -e "${MERAH}Pilih database aktif (menu 3) atau hubungkan proyek (menu 4) dulu.${NC}"
            else
                push_args=()
                if [ -n "$DB_ALIAS" ]; then
                    push_args=(--db-url "$DB_URI")
                    echo -e "Target: database aktif ${HIJAU}$DB_ALIAS${NC} ($(host_dari_uri "$DB_URI"))"
                else
                    echo "Target: proyek yang ter-link di folder ini ($(ref_tertaut))"
                fi
                read -r -p "Dry run dulu (hanya simulasi)? [Y/n]: " dr
                if [[ "$dr" =~ ^[nN]$ ]]; then
                    supabase db push "${push_args[@]}"
                else
                    supabase db push --dry-run "${push_args[@]}"
                fi
            fi
            pause
            ;;

        12)
            judul_menu 12
            butuh psql || { pause; continue; }
            ambil_uri || { pause; continue; }
            echo "Pilih mode:"
            item 1 "Jalankan satu perintah query"
            item 2 'Terminal psql (keluar: \q)'
            read -r -p "Pilihan [1/2]: " mode_sql
            case "$mode_sql" in
                1)
                    read -r -p "Masukkan Query SQL: " query_sql
                    if [ -z "$query_sql" ]; then
                        echo -e "${MERAH}Query kosong.${NC}"
                    else
                        psql "$DB_URI" -c "$query_sql"
                    fi
                    ;;
                2) psql "$DB_URI" ;;
                *) echo -e "${MERAH}Pilihan tidak valid!${NC}" ;;
            esac
            pause
            ;;

        13)
            judul_menu 13
            butuh supabase || { pause; continue; }
            default_ref="${DB_REF:-$(ref_tertaut)}"
            if [ -n "$default_ref" ]; then
                read -r -p "Project Reference ID [Enter = $default_ref]: " ref_id
                ref_id="${ref_id:-$default_ref}"
            else
                read -r -p "Masukkan Project Reference ID: " ref_id
            fi
            if ! valid_ref "$ref_id"; then
                echo -e "${MERAH}Project Reference ID tidak valid.${NC}"
            else
                tmp_file="$(mktemp)"
                if supabase gen types typescript --project-id "$ref_id" --schema public > "$tmp_file" && [ -s "$tmp_file" ]; then
                    mv "$tmp_file" database.types.ts
                    echo -e "${HIJAU}Tipe data berhasil disimpan ke: database.types.ts${NC}"
                else
                    rm -f "$tmp_file"
                    echo -e "${MERAH}Gagal generate tipe. Pastikan sudah login (menu 2) dan ID benar.${NC}"
                fi
            fi
            pause
            ;;

        14)
            judul_menu 14
            butuh supabase || { pause; continue; }
            item 1 "Buat Edge Function baru"
            item 2 "Deploy Edge Function ke Cloud"
            item 3 "Lihat daftar function di Cloud"
            read -r -p "Pilihan [1/2/3]: " opsi_fn
            case "$opsi_fn" in
                1)
                    read -r -p "Masukkan nama function: " nama_fn
                    if ! valid_nama "$nama_fn"; then
                        echo -e "${MERAH}Nama tidak valid (huruf di awal; huruf/angka/-/_).${NC}"
                    else
                        [ -d supabase ] || supabase init
                        supabase functions new "$nama_fn"
                    fi
                    ;;
                2)
                    read -r -p "Masukkan nama function: " nama_fn
                    if ! valid_nama "$nama_fn"; then
                        echo -e "${MERAH}Nama tidak valid.${NC}"
                    elif [ ! -d "supabase/functions/$nama_fn" ]; then
                        echo -e "${MERAH}Folder supabase/functions/$nama_fn tidak ada. Buat dulu (opsi 1).${NC}"
                    elif siapkan_ref; then
                        # --use-api: bundling di server, tidak perlu Docker
                        supabase functions deploy "$nama_fn" --use-api "${REF_ARGS[@]}" \
                            || supabase functions deploy "$nama_fn" "${REF_ARGS[@]}"
                    fi
                    ;;
                3)
                    siapkan_ref && supabase functions list "${REF_ARGS[@]}"
                    ;;
                *) echo -e "${MERAH}Pilihan tidak valid!${NC}" ;;
            esac
            pause
            ;;

        15)
            judul_menu 15
            butuh supabase || { pause; continue; }
            item 1 "Lihat semua Secrets"
            item 2 "Tambah/Ubah Secret"
            item 3 "Hapus Secret"
            read -r -p "Pilihan [1/2/3]: " opsi_sec
            case "$opsi_sec" in
                1)
                    siapkan_ref && supabase secrets list "${REF_ARGS[@]}"
                    ;;
                2)
                    read -r -p "Masukkan format KEY=VALUE: " kv_sec
                    if [[ ! "$kv_sec" =~ ^[A-Za-z_][A-Za-z0-9_]*=.+$ ]]; then
                        echo -e "${MERAH}Format salah. Contoh: API_KEY=rahasia123${NC}"
                    elif [[ "$kv_sec" == SUPABASE_* ]]; then
                        echo -e "${MERAH}Nama berawalan SUPABASE_ dicadangkan oleh Supabase.${NC}"
                    else
                        siapkan_ref && supabase secrets set "$kv_sec" "${REF_ARGS[@]}"
                    fi
                    ;;
                3)
                    read -r -p "Masukkan nama KEY yang akan dihapus: " key_sec
                    if [[ ! "$key_sec" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]]; then
                        echo -e "${MERAH}Nama KEY tidak valid.${NC}"
                    else
                        siapkan_ref && supabase secrets unset "$key_sec" "${REF_ARGS[@]}"
                    fi
                    ;;
                *) echo -e "${MERAH}Pilihan tidak valid!${NC}" ;;
            esac
            pause
            ;;

        16)
            klon_database
            pause
            ;;

        17)
            menu_backup_setting
            ;;

        18)
            menu_csv
            ;;

        19)
            judul_menu 19
            if [ -z "$AKUN_AKTIF" ]; then
                echo -e "${KUNING}Tidak ada akun aktif.${NC}"
            else
                read -r -p "Nonaktifkan akun '$AKUN_AKTIF'? (token tetap tersimpan, bisa diaktifkan lagi di menu 2) [y/N]: " y
                if [[ "$y" =~ ^[yY]$ ]]; then
                    keluar_akun
                    echo -e "${HIJAU}Akun dinonaktifkan.${NC}"
                else
                    echo "Dibatalkan."
                fi
            fi
            pause
            ;;

        0)
            echo -e "${HIJAU}Keluar dari program.${NC}"
            exit 0
            ;;

        *)
            echo -e "${MERAH}Pilihan tidak valid!${NC}"
            sleep 1
            ;;
    esac
done
