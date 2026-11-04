#!/bin/bash

# Deklarasi Warna ANSI
RED='\033[1;31m'
GREEN='\033[1;32m'
YELLOW='\033[1;33m'
BLUE='\033[1;34m'
CYAN='\033[1;36m'
NC='\033[0m' # No Color

# 1. AUTO ROOT
if [ "$(whoami)" != "root" ]; then
    echo -e "${YELLOW}[*] Meminta akses root otomatis...${NC}"
    su -c "/data/data/com.termux/files/usr/bin/bash '$(realpath "$0")'"
    exit 0
fi

# 2. FUNGSI BANTU

# Bersihkan layar + scrollback agar hasil menu sebelumnya tidak menumpuk
bersih_layar() {
    clear
    printf '\033[3J\033[H\033[2J'
}

jeda() {
    echo ""
    read -r -p "$(echo -e "${CYAN}Tekan Enter untuk kembali...${NC}")"
}

# Ubah KB menjadi KB / MB / GB yang mudah dibaca
format_ukuran() {
    local kb=$1
    if [ "$kb" -ge 1048576 ]; then
        printf "%d.%02d GB" $((kb / 1048576)) $(((kb % 1048576) * 100 / 1048576))
    elif [ "$kb" -ge 1024 ]; then
        printf "%d.%d MB" $((kb / 1024)) $(((kb % 1024) * 10 / 1024))
    else
        printf "%d KB" "$kb"
    fi
}

# Hapus satu item dengan pengaman path.
# $1 = path, $2 = mode ("hapus" = hapus item itu sendiri, "isi" = kosongkan isi folder)
hapus_item() {
    local path="$1" mode="$2"

    # Pengaman: hanya lokasi yang diizinkan, tanpa ".."
    case "$path" in
        */../*|*/..) return 1 ;;
        /sdcard/*|/storage/*/*|/data/data/*|/data/user/*|/data/local/tmp/*) ;;
        /data/local/tmp) [ "$2" = "isi" ] || return 1 ;;
        *) return 1 ;;
    esac

    if [ "$mode" = "isi" ]; then
        [ -d "$path" ] || return 1
        find "$path" -mindepth 1 -maxdepth 1 -exec rm -rf {} \; 2>/dev/null
        [ -z "$(ls -A "$path" 2>/dev/null)" ]
    else
        rm -rf "$path" 2>/dev/null
        [ ! -e "$path" ]
    fi
}

# 3. FUNGSI PEMINDAI (output: "ukuran_KB path", SEMUA hasil, tanpa batas 10)

scan_temp() {
    local d
    for d in /sdcard/DCIM/.thumbnails /sdcard/Pictures/.thumbnails /data/local/tmp; do
        if [ -d "$d" ]; then
            du -sk "$d" 2>/dev/null
        fi
    done
}

# Daftar akar penyimpanan: internal + SD card eksternal (jika ada).
# Memakai path asli karena /sdcard adalah symlink dan tidak diikuti oleh find.
akar_penyimpanan() {
    local d
    if [ -d /storage/emulated/0 ]; then
        echo "/storage/emulated/0"
    elif [ -d /sdcard/ ]; then
        echo "/sdcard/"
    fi
    # SD card eksternal biasanya bernama seperti /storage/1234-ABCD
    for d in /storage/*-*; do
        [ -d "$d" ] && echo "$d"
    done
}

# 20 file terbesar di atas 20MB (40960 blok x 512 byte) di internal & eksternal
scan_file_besar() {
    local d
    while IFS= read -r d; do
        find "$d" -type f -size +40960 -exec du -sk {} \; 2>/dev/null
    done < <(akar_penyimpanan) | sort -rn | head -n 20
}

scan_cache() {
    find /data/data /sdcard/Android/data -type d -name "cache" -prune -exec du -sk {} \; 2>/dev/null
}

# 4. FUNGSI DAFTAR + HAPUS PER NOMOR
# $1 = judul, $2 = mode (hapus/isi), $3 = nama fungsi pemindai
kelola_daftar() {
    local judul="$1" mode="$2" scan="$3"
    local DAFTAR=()

    while true; do
        bersih_layar
        echo -e "${BLUE}==========================================${NC}"
        echo -e "${GREEN} $judul${NC}"
        echo -e "${BLUE}==========================================${NC}"
        echo -e "${CYAN}[*] Memindai seluruh data, mohon tunggu...${NC}"

        mapfile -t DAFTAR < <($scan | sed '/^[[:space:]]*$/d' | sort -rn)
        local total=${#DAFTAR[@]}

        if [ "$total" -eq 0 ]; then
            echo -e "${GREEN}[v] Tidak ada item ditemukan.${NC}"
            jeda
            return
        fi

        # Tampilkan daftar bernomor
        local i kb path jumlah_kb=0
        echo ""
        for ((i = 0; i < total; i++)); do
            read -r kb path <<< "${DAFTAR[$i]}"
            jumlah_kb=$((jumlah_kb + kb))
            printf " ${YELLOW}%3d)${NC} %10s  %s\n" $((i + 1)) "$(format_ukuran "$kb")" "$path"
        done

        echo -e "${BLUE}------------------------------------------${NC}"
        echo " Total: $total item ($(format_ukuran "$jumlah_kb"))"
        echo " Masukkan nomor untuk menghapus."
        echo " Beberapa nomor pisahkan dengan koma, contoh: 1,3,5"
        echo -e "  ${RED}[D]${NC} Hapus SEMUA     ${CYAN}[0]${NC} Kembali"
        read -r -p "Pilihan: " input
        input="${input//[[:space:]]/}"

        # Tentukan item terpilih (indeks array, mulai dari 0)
        local terpilih=() semua=0
        case "$input" in
            "")
                continue
                ;;
            0)
                return
                ;;
            [dD])
                semua=1
                for ((i = 0; i < total; i++)); do terpilih+=("$i"); done
                ;;
            *)
                local -A dipilih=()
                local bagian=() n salah=""
                IFS=',' read -ra bagian <<< "$input"
                for n in "${bagian[@]}"; do
                    [ -z "$n" ] && continue
                    if [[ "$n" =~ ^[0-9]+$ ]] && [ "${#n}" -le 9 ] \
                        && [ $((10#$n)) -ge 1 ] && [ $((10#$n)) -le "$total" ]; then
                        n=$((10#$n))
                        if [ -z "${dipilih[$n]}" ]; then
                            dipilih[$n]=1
                            terpilih+=("$((n - 1))")
                        fi
                    else
                        salah="$salah [$n]"
                    fi
                done
                if [ -n "$salah" ]; then
                    echo -e "${RED}[!] Nomor tidak valid:${salah}${NC}"
                    echo -e "${RED}    Gunakan angka 1-$total, D, atau 0.${NC}"
                    sleep 2
                    continue
                fi
                if [ "${#terpilih[@]}" -eq 0 ]; then
                    continue
                fi
                mapfile -t terpilih < <(printf '%s\n' "${terpilih[@]}" | sort -n)
                ;;
        esac

        # Peringatan + konfirmasi Y/N
        local idx kb_hapus=0
        echo ""
        echo -e "${YELLOW}==========================================${NC}"
        if [ "$mode" = "isi" ]; then
            echo -e "${RED} PERINGATAN! Isi folder berikut akan DIKOSONGKAN permanen:${NC}"
        else
            echo -e "${RED} PERINGATAN! Item berikut akan DIHAPUS permanen:${NC}"
        fi
        echo -e "${YELLOW}==========================================${NC}"

        for idx in "${terpilih[@]}"; do
            read -r kb path <<< "${DAFTAR[$idx]}"
            kb_hapus=$((kb_hapus + kb))
            if [ "$semua" -eq 0 ]; then
                printf " %3d) %10s  %s\n" $((idx + 1)) "$(format_ukuran "$kb")" "$path"
            fi
        done
        if [ "$semua" -eq 1 ]; then
            echo " SEMUA item pada daftar di atas."
        fi
        echo -e "${BLUE}------------------------------------------${NC}"
        echo " Jumlah: ${#terpilih[@]} item ($(format_ukuran "$kb_hapus"))"
        echo -e "${RED} Tindakan ini TIDAK bisa dibatalkan!${NC}"

        read -r -p "Yakin ingin melanjutkan? (Y/N): " konfirmasi
        if [[ "$konfirmasi" == [yY] ]]; then
            local ok=0 gagal=0
            echo ""
            for idx in "${terpilih[@]}"; do
                read -r kb path <<< "${DAFTAR[$idx]}"
                if hapus_item "$path" "$mode"; then
                    ok=$((ok + 1))
                    echo -e "${GREEN}[v]${NC} $path"
                else
                    gagal=$((gagal + 1))
                    echo -e "${RED}[x] Gagal:${NC} $path"
                fi
            done
            echo ""
            echo -e "${GREEN}[v] Selesai: $ok berhasil${NC}, ${RED}$gagal gagal.${NC}"
        else
            echo -e "${RED}[!] Penghapusan dibatalkan.${NC}"
        fi
        jeda
        # Kembali ke atas loop: daftar dipindai ulang dengan nomor terbaru
    done
}

# 5. LOOP MENU UTAMA
while true; do
    bersih_layar
    echo -e "${BLUE}==========================================${NC}"
    echo -e "${GREEN}       ANDROID SYSTEM OPTIMIZER (ROOT)    ${NC}"
    echo -e "${BLUE}==========================================${NC}"
    echo -e "${YELLOW} Menu Periksa:${NC}"
    echo "  [1] Periksa Semua Folder (Internal) - Hanya Cek"
    echo "  [2] Periksa & Hapus Folder Temp & Thumbnails"
    echo "  [3] Periksa & Hapus File Besar (>20MB, 20 Terbesar)"
    echo "  [4] Periksa & Hapus Folder Cache"
    echo -e "${BLUE}------------------------------------------${NC}"
    echo -e "${RED} Menu Pembersihan:${NC}"
    echo "  [D] Hapus FULL Cache Semua Aplikasi & Temp"
    echo -e "${BLUE}------------------------------------------${NC}"
    echo "  [0] Keluar"
    echo -e "${BLUE}==========================================${NC}"

    read -r -p "Pilih menu (1/2/3/4/D/0): " pilihan

    case $pilihan in
        1)
            echo ""
            echo -e "${CYAN}[*] Memindai SEMUA folder/file di memori internal...${NC}"
            du -sk /sdcard/* /sdcard/.[!.]* 2>/dev/null | sort -rn | while read -r kb path; do
                printf " %10s  %s\n" "$(format_ukuran "$kb")" "$path"
            done
            jeda
            ;;
        2)
            # Mode "isi": folder dikosongkan, foldernya tetap ada (aman untuk /data/local/tmp)
            kelola_daftar "FOLDER TEMP & THUMBNAILS" "isi" scan_temp
            ;;
        3)
            kelola_daftar "20 FILE TERBESAR (>20MB)" "hapus" scan_file_besar
            ;;
        4)
            # Mode "isi": folder cache dikosongkan, folder cache-nya tetap ada
            kelola_daftar "FOLDER CACHE APLIKASI" "isi" scan_cache
            ;;
        [dD])
            echo ""
            echo -e "${YELLOW}==========================================${NC}"
            echo -e "${RED} Target Pembersihan FULL:${NC}"
            echo " - Cache SEMUA Aplikasi (/data/data/*/cache/)"
            echo " - Folder Temp (/data/local/tmp)"
            echo -e "${YELLOW}==========================================${NC}"
            read -r -p "Apakah Anda YAKIN ingin menyapu bersih semua cache? (Y/N): " konfirmasi

            if [[ "$konfirmasi" == [yY] ]]; then
                echo -e "${CYAN}[*] Memulai pembersihan penuh...${NC}"

                rm -rf /data/data/*/cache/* 2>/dev/null
                rm -rf /data/local/tmp/* 2>/dev/null

                echo -e "${GREEN}[v] Pembersihan selesai! HP kembali segar.${NC}"
            else
                echo -e "${RED}[!] Pembersihan dibatalkan.${NC}"
            fi
            jeda
            ;;
        0)
            echo ""
            echo -e "${GREEN}Keluar dari program. Selamat ngoding!${NC}"
            exit 0
            ;;
        *)
            echo -e "${RED}[!] Opsi tidak valid! Silakan pilih menu yang tersedia.${NC}"
            sleep 1
            ;;
    esac
done
