#!/bin/bash

# ==========================================
# VARIABEL GLOBAL & KONFIGURASI
# ==========================================
CONFIG_FILE="$HOME/.config_go_manager.txt"
PROJECT_DIR=""
GO_TAR_URL_1_20="https://go.dev/dl/go1.20.14.linux-arm64.tar.gz"
WORK_ROOT="/root/go_build_work"   # folder kerja NATIVE di dalam Debian

muat_konfigurasi() {
    # shellcheck disable=SC1090
    [ -f "$CONFIG_FILE" ] && source "$CONFIG_FILE"
}

simpan_konfigurasi() {
    printf 'PROJECT_DIR=%q\n' "$PROJECT_DIR" > "$CONFIG_FILE"
}

muat_konfigurasi

q() { printf '%q' "$1"; }
debian_run() { proot-distro login debian -- bash -c "$1"; }

# ==========================================
# 0. CEK DEPENDENSI (HOST TERMUX)
# ==========================================
cek_dependensi() {
    if ! command -v proot-distro >/dev/null 2>&1; then
        echo -e "\e[31m[-] proot-distro tidak ditemukan di Termux.\e[0m"
        echo -e "\e[33mJalankan: pkg install proot-distro\e[0m"
        exit 1
    fi
    if ! proot-distro login debian -- true >/dev/null 2>&1; then
        echo -e "\e[31m[-] Subsistem Debian belum terinstal atau tidak merespon.\e[0m"
        echo -e "\e[33mJalankan: proot-distro install debian\e[0m"
        exit 1
    fi
}

# Go hanya terpasang di dalam Debian, bukan di Termux
go_terpasang() {
    debian_run 'export PATH=/usr/local/go/bin:$PATH; command -v go >/dev/null 2>&1'
}

# Nama folder kerja = <nama_folder>_<hash_path>
dapatkan_work_dir() {
    local nama hash
    nama=$(basename "$1")
    hash=$(printf '%s' "$1" | md5sum | cut -c1-8)
    echo "$WORK_ROOT/${nama}_${hash}"
}

# ==========================================
# 1. FUNGSI CEK & INSTALL GO (EKSEKUSI DI DEBIAN)
# ==========================================
menu_go_version() {
    clear
    echo -e "\e[1;36m=== STATUS GOLANG (DI DALAM DEBIAN) ===\e[0m"

    if go_terpasang; then
        echo -e "\e[32m[+] Golang terinstal:\e[0m"
        debian_run 'export PATH=/usr/local/go/bin:$PATH; go version'
    else
        echo -e "\e[31m[-] Golang belum terinstal di Debian.\e[0m"
        echo -e "\e[1;36m-----------------------------------\e[0m"
        echo -e "  \e[36m[1]\e[0m Install Go 1.20.14 (ARM64 - Mendukung Build Windows 7)"
        echo -e "  \e[36m[0]\e[0m Batal / Kembali"
        read -rp "Pilih opsi (0-1): " opsi_go

        if [ "$opsi_go" == "1" ]; then
            echo -e "\e[33mMengeksekusi instalasi di dalam Debian...\e[0m"
            if debian_run "
                apt update -y && apt install -y wget tar ca-certificates && \
                wget $GO_TAR_URL_1_20 -O /root/go.tar.gz && \
                rm -rf /usr/local/go && \
                tar -C /usr/local -xzf /root/go.tar.gz && \
                (grep -q '/usr/local/go/bin' ~/.bashrc 2>/dev/null || echo 'export PATH=/usr/local/go/bin:\$PATH' >> ~/.bashrc) && \
                rm -f /root/go.tar.gz
            "; then
                echo -e "\e[32m[+] Instalasi selesai.\e[0m"
                debian_run 'export PATH=/usr/local/go/bin:$PATH; go version'
            else
                echo -e "\e[31m[-] Instalasi gagal. Periksa koneksi internet.\e[0m"
            fi
        fi
    fi
    read -rp "Tekan Enter untuk kembali..."
}

# ==========================================
# 2A. FUNGSI BROWSER FOLDER PROYEK (NATIVE TERMUX)
# ==========================================
pilih_folder() {
    local current_dir="/storage/emulated/0"
    [ -n "$PROJECT_DIR" ] && [ -d "$PROJECT_DIR" ] && current_dir=$(dirname "$PROJECT_DIR")
    [ ! -d "$current_dir" ] && current_dir="$HOME"
    local -a folders
    local dir i nama_folder input_nav idx

    while true; do
        clear
        echo -e "\e[1;36m=== BROWSER FOLDER PROYEK ===\e[0m"
        echo -e "Lokasi: \e[32m$current_dir\e[0m"
        echo -e "\e[1;36m-----------------------------------\e[0m"

        folders=()
        shopt -s dotglob nullglob
        for dir in "${current_dir%/}"/*/; do
            folders+=("${dir%/}")
        done
        shopt -u dotglob nullglob

        for i in "${!folders[@]}"; do
            nama_folder=$(basename "${folders[$i]}")
            echo -e "  \e[36m[$((i+1))]\e[0m $nama_folder"
        done
        echo -e "\e[1;36m-----------------------------------\e[0m"
        echo -e "  \e[33m[y]\e[0m Gunakan folder ini"
        echo -e "  \e[36m[b]\e[0m Kembali (Up)"
        echo -e "  \e[31m[c]\e[0m Batal"
        read -rp "Pilih (Angka/y/b/c): " input_nav

        if [[ "$input_nav" == "y" || "$input_nav" == "Y" ]]; then
            PROJECT_DIR="$current_dir"
            simpan_konfigurasi
            echo -e "\e[32m[+] Folder proyek disetel & disimpan: $PROJECT_DIR\e[0m"
            if [ ! -f "$PROJECT_DIR/go.mod" ] && ! compgen -G "$PROJECT_DIR/*.go" >/dev/null; then
                echo -e "\e[33m[!] Peringatan: tidak ada go.mod / file .go di folder ini.\e[0m"
            fi
            read -rp "Tekan Enter..."
            break
        elif [[ "$input_nav" == "b" || "$input_nav" == "B" ]]; then
            current_dir=$(dirname "$current_dir")
        elif [[ "$input_nav" == "c" || "$input_nav" == "C" ]]; then
            break
        elif [[ $input_nav =~ ^[0-9]+$ ]]; then
            idx=$((input_nav-1))
            if [ $idx -ge 0 ] && [ $idx -lt ${#folders[@]} ]; then
                current_dir="${folders[$idx]}"
            else
                echo -e "\e[31m[-] Nomor tidak valid!\e[0m"; sleep 1
            fi
        fi
    done
}

# ==========================================
# 2X. INTI PERBAIKAN: JALANKAN DI FOLDER KERJA NATIVE DEBIAN
# ==========================================
# Penyebab error "go: RLock .../go.mod: function not implemented":
# Go mengunci file (flock) go.mod/go.sum, sedangkan /storage/emulated/0 (FUSE)
# di dalam proot tidak mendukung penguncian. Solusi: salin proyek ke folder
# native Debian (/root/...), jalankan perintah di sana, lalu salin hasilnya
# (exe, go.sum, dll) kembali ke folder proyek.
#
# $1 = perintah yang dijalankan di dalam salinan proyek (sudah ter-quote)
jalankan_di_workdir() {
    local work cmd
    work=$(dapatkan_work_dir "$PROJECT_DIR")

    cmd="export PATH=/usr/local/go/bin:\$PATH
export GOFLAGS=-buildvcs=false
if ! command -v go >/dev/null 2>&1; then
    echo '[-] Go belum terpasang di Debian (pakai menu: Cek / Install Go Version).' >&2
    exit 127
fi
rm -rf $(q "$work") && mkdir -p $(q "$work") || exit 1
echo '[*] Menyalin proyek ke folder kerja Debian...'
(cd $(q "$PROJECT_DIR") && tar --exclude=./.git -cf - .) | tar -C $(q "$work") -xf - || exit 1
cd $(q "$work") || exit 1
$1
st=\$?
echo '[*] Menyalin hasil kembali ke folder proyek...'
cd /
cp -ru --preserve=timestamps $(q "$work")/. $(q "$PROJECT_DIR")/
rm -rf $(q "$work")
exit \$st"

    debian_run "$cmd"
}

# ==========================================
# 2B. FUNGSI BUILD DARI SKRIP .SH
# ==========================================
build_dari_sh() {
    if [ -z "$PROJECT_DIR" ] || [ ! -d "$PROJECT_DIR" ]; then
        echo -e "\e[31m[-] Folder proyek belum dipilih / tidak ditemukan.\e[0m"
        read -rp "Tekan Enter..."
        return
    fi

    clear
    echo -e "\e[1;36m=== EKSEKUSI BUILD (.SH) ===\e[0m"
    echo -e "Folder: \e[32m$PROJECT_DIR\e[0m"
    echo -e "\e[1;36m-----------------------------------\e[0m"

    local -a sh_files
    local i pil_sh idx nama_skrip status
    shopt -s nullglob
    sh_files=("$PROJECT_DIR"/*.sh)
    shopt -u nullglob

    if [ ${#sh_files[@]} -eq 0 ]; then
        echo -e "\e[31m[-] Tidak ada file .sh ditemukan.\e[0m"
    else
        for i in "${!sh_files[@]}"; do
            echo -e "  \e[36m[$((i+1))]\e[0m $(basename "${sh_files[$i]}")"
        done
        read -rp "Pilih skrip untuk dieksekusi (atau 'c' batal): " pil_sh
        if [[ $pil_sh =~ ^[0-9]+$ ]]; then
            idx=$((pil_sh-1))
            if [ $idx -ge 0 ] && [ $idx -lt ${#sh_files[@]} ]; then
                nama_skrip=$(basename "${sh_files[$idx]}")
                echo -e "\e[33mMengeksekusi $nama_skrip di dalam Debian (Go tersedia di sana)...\e[0m"
                echo -e "\e[1;36m-----------------------------------\e[0m"
                jalankan_di_workdir "bash ./$(q "$nama_skrip")"
                status=$?
                echo -e "\e[1;36m-----------------------------------\e[0m"
                if [ $status -eq 0 ]; then
                    echo -e "\e[32m[+] Skrip selesai tanpa error. Hasil sudah disalin ke folder proyek.\e[0m"
                elif [ $status -eq 127 ]; then
                    echo -e "\e[31m[-] Go belum terpasang di Debian. Pakai menu 1 (Cek / Install Go Version).\e[0m"
                else
                    echo -e "\e[31m[-] Skrip berakhir dengan error (kode $status).\e[0m"
                fi
            else
                echo -e "\e[31m[-] Nomor tidak valid!\e[0m"
            fi
        fi
    fi
    read -rp "Tekan Enter untuk kembali..."
}

# ==========================================
# 2C. FUNGSI BUILD LANGSUNG
# ==========================================
build_langsung() {
    if [ -z "$PROJECT_DIR" ] || [ ! -d "$PROJECT_DIR" ]; then
        echo -e "\e[31m[-] Folder proyek belum dipilih / tidak ditemukan.\e[0m"
        read -rp "Tekan Enter..."
        return
    fi

    clear
    echo -e "\e[1;36m=== BUILD LANGSUNG KE .EXE ===\e[0m"
    echo -e "Folder: \e[32m$PROJECT_DIR\e[0m"
    echo -e "\e[1;36m-----------------------------------\e[0m"
    local out_name status ukuran
    read -rp "Masukkan nama output (contoh: app.exe): " out_name

    [ -z "$out_name" ] && out_name="output.exe"
    out_name=$(basename "$out_name")
    [[ "$out_name" != *".exe" ]] && out_name="${out_name}.exe"

    echo -e "\e[33mMengirim perintah kompilasi ke subsistem Debian...\e[0m"
    echo -e "\e[1;36m-----------------------------------\e[0m"

    # Hapus exe lama agar hasil lama tidak dikira hasil build baru
    rm -f "$PROJECT_DIR/$out_name" 2>/dev/null

    jalankan_di_workdir "CGO_ENABLED=0 GOOS=windows GOARCH=amd64 go build -o $(q "$out_name")"
    status=$?
    echo -e "\e[1;36m-----------------------------------\e[0m"

    if [ $status -eq 0 ] && [ -f "$PROJECT_DIR/$out_name" ]; then
        ukuran=$(stat -c%s "$PROJECT_DIR/$out_name" 2>/dev/null)
        echo -e "\e[32m[+] Build BERHASIL! File tersimpan: $PROJECT_DIR/$out_name (${ukuran:-?} bytes)\e[0m"
    elif [ $status -eq 127 ]; then
        echo -e "\e[31m[-] Go belum terpasang di Debian. Pakai menu 1 (Cek / Install Go Version).\e[0m"
    else
        echo -e "\e[31m[-] Build GAGAL (kode $status). Lihat pesan error Go di atas.\e[0m"
    fi
    read -rp "Tekan Enter untuk kembali..."
}

# ==========================================
# 2. SUBMENU BUILD
# ==========================================
menu_build() {
    local opsi_b
    while true; do
        clear
        echo -e "\e[1;36m=== MENU BUILD EXE ===\e[0m"
        echo -e "Proyek Aktif: \e[32m${PROJECT_DIR:-[Belum Dipilih]}\e[0m"
        echo -e "\e[1;36m-----------------------------------\e[0m"
        echo -e "  \e[36m[1]\e[0m Pilih Folder Project"
        echo -e "  \e[36m[2]\e[0m Build dari file .sh"
        echo -e "  \e[36m[3]\e[0m Build langsung (.exe)"
        echo -e "  \e[36m[0]\e[0m Kembali"
        read -rp "Pilih (0-3): " opsi_b

        case $opsi_b in
            1) pilih_folder ;;
            2) build_dari_sh ;;
            3) build_langsung ;;
            0) break ;;
            *) echo -e "\e[31m[-] Pilihan tidak valid.\e[0m"; sleep 1 ;;
        esac
    done
}

# ==========================================
# FUNGSI UTAMA (MAIN LOOP)
# ==========================================
cek_dependensi
while true; do
    clear
    echo -e "\e[1;36m======================================\e[0m"
    echo -e "\e[1;33m    GO BUILD MANAGER (HOST TERMUX)    \e[0m"
    echo -e "\e[1;36m======================================\e[0m"
    echo -e "Proyek  : \e[1;32m${PROJECT_DIR:-[Belum Dipilih]}\e[0m"
    echo -e "\e[1;36m======================================\e[0m"
    echo -e "  \e[36m[1]\e[0m Cek / Install Go Version"
    echo -e "  \e[36m[2]\e[0m Build EXE"
    echo -e "  \e[36m[0]\e[0m Keluar"
    echo -e "\e[1;36m======================================\e[0m"
    read -rp "Pilih (0-2): " opsi_utama

    case $opsi_utama in
        1) menu_go_version ;;
        2) menu_build ;;
        0) clear; echo -e "\e[32mKeluar dari program.\e[0m"; exit 0 ;;
        *) echo -e "\e[31m[-] Pilihan tidak valid.\e[0m"; sleep 1 ;;
    esac
done
