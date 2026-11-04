#!/bin/bash

# File untuk menyimpan konfigurasi agar tidak hilang saat restart
CONFIG_FILE="$HOME/.config_esp.txt"

# Variabel Global
PROJECT_DIR=""
LIB_DIR=""
DEVICE_NAME=""
FQBN=""
UPLOAD_OPTIONS="wipe=none"
ESP_IP=""
ESP_IP_LABEL=""
UPLOAD_METODE="1"

# Fungsi untuk memuat konfigurasi yang pernah tersimpan
muat_konfigurasi() {
    if [ -f "$CONFIG_FILE" ]; then
        source "$CONFIG_FILE"
    fi
}

# Fungsi untuk menyimpan konfigurasi saat ini ke file
simpan_konfigurasi() {
    cat << EOF > "$CONFIG_FILE"
PROJECT_DIR="$PROJECT_DIR"
LIB_DIR="$LIB_DIR"
DEVICE_NAME="$DEVICE_NAME"
FQBN="$FQBN"
UPLOAD_OPTIONS="$UPLOAD_OPTIONS"
ESP_IP="$ESP_IP"
ESP_IP_LABEL="$ESP_IP_LABEL"
UPLOAD_METODE="$UPLOAD_METODE"
EOF
}

# Muat konfigurasi saat script pertama kali dibuka
muat_konfigurasi

# Fungsi bersama: deteksi IP ESP dari tabel ARP/neighbor, fallback ke default AP
deteksi_ip_default() {
    local hasil=""
    if command -v ip >/dev/null 2>&1; then
        hasil=$(ip neigh show 2>/dev/null | awk '/REACHABLE|STALE|DELAY/ {print $1; exit}')
    fi
    echo "${hasil:-192.168.4.1}"
}

# Fungsi bersama: cek koneksi ke IP tujuan via ping sebelum upload (informatif saja)
cek_koneksi_ip() {
    local ip_target="$1"
    echo -e "\e[33mMengecek koneksi ke $ip_target ...\e[0m"
    if ping -c 1 -W 2 "$ip_target" &>/dev/null; then
        echo -e "\e[32m[+] $ip_target aktif/terjangkau.\e[0m"
        return 0
    else
        echo -e "\e[31m[-] $ip_target tidak merespon ping (bisa jadi ICMP diblokir, upload tetap dicoba).\e[0m"
        return 1
    fi
}

# Fungsi bersama: label tampilan IP aktif (pakai label jika ada)
label_ip_aktif() {
    if [ -z "$ESP_IP" ]; then
        echo "[Belum Dipilih]"
    elif [ -n "$ESP_IP_LABEL" ] && [ "$ESP_IP_LABEL" != "$ESP_IP" ]; then
        echo "$ESP_IP_LABEL ($ESP_IP)"
    else
        echo "$ESP_IP"
    fi
}

# Fungsi bersama: hitung nama cache = <nama_folder>_<hash_path>
# Hash ditambahkan agar 2 project dengan nama folder sama tapi lokasi
# berbeda tidak saling menimpa/bercampur cache build-nya.
dapatkan_cache_dir() {
    local proyek_dir="$1"
    local nama_proyek path_hash
    nama_proyek=$(basename "$proyek_dir")
    if command -v md5sum >/dev/null 2>&1; then
        path_hash=$(printf '%s' "$proyek_dir" | md5sum | cut -c1-8)
    else
        path_hash=$(printf '%s' "$proyek_dir" | cksum | cut -d' ' -f1)
    fi
    echo "/root/arduino_build_cache/${nama_proyek}_${path_hash}"
}

# ==========================================
# 1. FUNGSI PEMILIHAN PERANGKAT (SIMPLIFIED)
# ==========================================
pilih_perangkat() {
    clear
    echo -e "\e[1;36m=== PILIH PERANGKAT ===\e[0m"
    echo -e "  \e[36m[1]\e[0m Wemos D1 Mini"
    echo -e "  \e[36m[2]\e[0m ESP-01"
    echo -e "  \e[36m[0]\e[0m Kembali / Batal"
    echo -e "\e[1;36m-----------------------------------\e[0m"
    read -p "Pilih perangkat (0-2): " dev_pilihan
    
    if [ "$dev_pilihan" == "1" ]; then
        DEVICE_NAME="Wemos D1 Mini"
        FQBN_BASE="esp8266:esp8266:d1_mini"
    elif [ "$dev_pilihan" == "2" ]; then
        DEVICE_NAME="ESP-01"
        FQBN_BASE="esp8266:esp8266:generic"
    elif [ "$dev_pilihan" == "0" ]; then
        return
    else
        echo -e "\e[31mPilihan tidak valid!\e[0m"
        read -p "Tekan Enter..."
        return
    fi
    
    # Hardcode opsi board
    UPLOAD_OPTIONS="wipe=none"
    FQBN="${FQBN_BASE}:${UPLOAD_OPTIONS}"
    
    simpan_konfigurasi
    
    echo -e "\n\e[32mKonfigurasi berhasil disimpan permanen!\e[0m"
    echo -e "Metode: \e[33mOTA / Export .bin (Hardcoded)\e[0m"
    echo -e "Opsi Memori: \e[33mWipe None (Hardcoded)\e[0m"
    read -p "Tekan Enter untuk kembali..."
}

# ==========================================
# 2. FUNGSI BROWSER FOLDER PROYEK
# ==========================================
pilih_folder() {
    local current_dir="/sdcard"
    
    while true; do
        clear
        echo -e "\e[1;36m=== BROWSER FOLDER PROYEK ===\e[0m"
        echo -e "Lokasi saat ini: \e[32m$current_dir\e[0m"
        echo -e "\e[1;36m-----------------------------------\e[0m"
        
        shopt -s dotglob nullglob
        folders=()
        for dir in "$current_dir"/*/; do
            folders+=("$dir")
        done
        shopt -u dotglob nullglob
        
        for i in "${!folders[@]}"; do
            nama_folder=$(basename "${folders[$i]}")
            echo -e "  \e[36m[$((i+1))]\e[0m $nama_folder"
        done
        echo -e "\e[1;36m-----------------------------------\e[0m"
        echo -e "  \e[33m[y]\e[0m Jadikan ini sebagai Folder Proyek"
        echo -e "  \e[36m[b]\e[0m Kembali ke folder sebelumnya (Up/Back)"
        echo -e "  \e[31m[c]\e[0m Batal (Cancel)"
        read -p "Masukkan angka/huruf: " input_navigasi
        
        if [[ "$input_navigasi" == "y" || "$input_navigasi" == "Y" ]]; then
            PROJECT_DIR="$current_dir"
            simpan_konfigurasi
            echo -e "\e[32mFolder proyek berhasil diatur & disimpan: $PROJECT_DIR\e[0m"
            read -p "Tekan Enter untuk kembali ke menu..."
            break
        elif [[ "$input_navigasi" == "b" || "$input_navigasi" == "B" ]]; then
            current_dir=$(dirname "$current_dir")
        elif [[ "$input_navigasi" == "c" || "$input_navigasi" == "C" ]]; then
            break
        else
            if [[ $input_navigasi =~ ^[0-9]+$ ]]; then
                idx=$((input_navigasi-1))
                if [ $idx -ge 0 ] && [ $idx -lt ${#folders[@]} ]; then
                    current_dir="${folders[$idx]}"
                    current_dir=${current_dir%/}
                else
                    echo -e "\e[31mNomor tidak valid!\e[0m"
                    sleep 1
                fi
            fi
        fi
    done
}

# ==========================================
# 2b. FUNGSI MULTI-PROJECT FAVORIT
# ==========================================
PROJECT_LIST_FILE="$HOME/.esp_project_list.txt"

muat_daftar_project() {
    touch "$PROJECT_LIST_FILE" 2>/dev/null
    local IFS_bak="$IFS"
    IFS=$'\n'
    daftar_project=($(grep -v '^[[:space:]]*$' "$PROJECT_LIST_FILE" 2>/dev/null))
    IFS="$IFS_bak"
}

simpan_daftar_project() {
    printf '%s\n' "${daftar_project[@]}" > "$PROJECT_LIST_FILE"
}

# Menambahkan path ke daftar favorit jika belum ada (dipanggil otomatis setelah browse)
tambah_project_favorit() {
    local path_baru="$1"
    [ -z "$path_baru" ] && return
    muat_daftar_project
    local p
    for p in "${daftar_project[@]}"; do
        if [ "$p" == "$path_baru" ]; then
            return
        fi
    done
    daftar_project+=("$path_baru")
    simpan_daftar_project
}

# Menu kelola project favorit: daftar + kembali(0)
# Jika project dipilih: gunakan(Y) + hapus(D) + kembali(0)
kelola_project_favorit() {
    muat_daftar_project
    while true; do
        clear
        echo -e "\e[1;36m=== DAFTAR PROJECT FAVORIT ===\e[0m"
        echo -e "Folder Aktif: \e[1;32m${PROJECT_DIR:-[Belum Dipilih]}\e[0m"
        echo -e "\e[1;36m-----------------------------------\e[0m"
        if [ ${#daftar_project[@]} -eq 0 ]; then
            echo -e "\e[33m(Belum ada project favorit, browse folder baru dulu)\e[0m"
        else
            for i in "${!daftar_project[@]}"; do
                echo -e "  \e[36m[$((i+1))]\e[0m ${daftar_project[$i]}"
            done
        fi
        echo -e "\e[1;36m-----------------------------------\e[0m"
        echo -e "  \e[36m[0]\e[0m Kembali"
        read -p "Pilih: " pilih_proj

        if [ "$pilih_proj" == "0" ]; then
            break

        elif [[ "$pilih_proj" =~ ^[0-9]+$ ]]; then
            idx=$((pilih_proj-1))
            if [ $idx -ge 0 ] && [ $idx -lt ${#daftar_project[@]} ]; then
                proj_terpilih="${daftar_project[$idx]}"
                while true; do
                    clear
                    echo -e "\e[1;36m=== PROJECT: $proj_terpilih ===\e[0m"
                    echo -e "  \e[32m[Y]\e[0m Gunakan folder ini"
                    echo -e "  \e[31m[D]\e[0m Hapus dari favorit"
                    echo -e "  \e[36m[0]\e[0m Kembali ke daftar"
                    read -p "Pilih: " aksi_proj

                    if [[ "$aksi_proj" == "Y" || "$aksi_proj" == "y" ]]; then
                        if [ ! -d "$proj_terpilih" ]; then
                            echo -e "\e[31m[-] Folder tidak ditemukan (mungkin sudah dipindah/dihapus)!\e[0m"
                            read -p "Tekan Enter..."
                        else
                            PROJECT_DIR="$proj_terpilih"
                            simpan_konfigurasi
                            echo -e "\e[32m[+] Folder proyek aktif diatur ke: $PROJECT_DIR\e[0m"
                            read -p "Tekan Enter..."
                            break
                        fi

                    elif [[ "$aksi_proj" == "D" || "$aksi_proj" == "d" ]]; then
                        unset 'daftar_project[idx]'
                        daftar_project=("${daftar_project[@]}")
                        simpan_daftar_project
                        echo -e "\e[32m[+] Dihapus dari favorit.\e[0m"
                        read -p "Tekan Enter..."
                        break

                    elif [ "$aksi_proj" == "0" ]; then
                        break
                    else
                        echo -e "\e[31mPilihan tidak valid!\e[0m"
                        sleep 1
                    fi
                done
            else
                echo -e "\e[31mNomor tidak valid!\e[0m"
                sleep 1
            fi
        else
            echo -e "\e[31mPilihan tidak valid!\e[0m"
            sleep 1
        fi
    done
}

# Submenu Folder Proyek: pilih dari favorit ATAU browse folder baru
menu_folder_proyek() {
    while true; do
        clear
        echo -e "\e[1;36m=== FOLDER PROYEK ===\e[0m"
        echo -e "Folder Aktif: \e[1;32m${PROJECT_DIR:-[Belum Dipilih]}\e[0m"
        echo -e "\e[1;36m-----------------------------------\e[0m"
        echo -e "  \e[36m[1]\e[0m Pilih dari Favorit"
        echo -e "  \e[36m[2]\e[0m Browse Folder Baru"
        echo -e "  \e[36m[0]\e[0m Kembali"
        echo -e "\e[1;36m-----------------------------------\e[0m"
        read -p "Pilih menu (0-2): " menu_proj

        case $menu_proj in
            1) kelola_project_favorit ;;
            2)
                pilih_folder
                if [ -n "$PROJECT_DIR" ]; then
                    tambah_project_favorit "$PROJECT_DIR"
                fi
                ;;
            0) break ;;
            *) echo -e "\e[31mPilihan tidak valid!\e[0m"; sleep 1 ;;
        esac
    done
}

# ==========================================
# 3. FUNGSI BROWSER FOLDER LIBRARY KUSTOM
# ==========================================
pilih_library() {
    local current_dir="/sdcard"
    
    while true; do
        clear
        echo -e "\e[1;36m=== BROWSER FOLDER LIBRARY UTAMA ===\e[0m"
        echo -e "Lokasi saat ini: \e[32m$current_dir\e[0m"
        echo -e "\e[1;36m-----------------------------------\e[0m"
        
        shopt -s dotglob nullglob
        folders=()
        for dir in "$current_dir"/*/; do
            folders+=("$dir")
        done
        shopt -u dotglob nullglob
        
        for i in "${!folders[@]}"; do
            nama_folder=$(basename "${folders[$i]}")
            echo -e "  \e[36m[$((i+1))]\e[0m $nama_folder"
        done
        echo -e "\e[1;36m-----------------------------------\e[0m"
        echo -e "  \e[33m[y]\e[0m Jadikan Folder Library Utama"
        echo -e "  \e[36m[b]\e[0m Kembali"
        echo -e "  \e[31m[c]\e[0m Batal (Cancel)"
        read -p "Masukkan angka/huruf: " input_navigasi
        
        if [[ "$input_navigasi" == "y" || "$input_navigasi" == "Y" ]]; then
            LIB_DIR="$current_dir"
            simpan_konfigurasi
            echo -e "\e[32mFolder Library berhasil diatur & disimpan: $LIB_DIR\e[0m"
            
            proot-distro login debian -- bash -c "mkdir -p \"$LIB_DIR/libraries\""
            proot-distro login debian -- bash -c "arduino-cli config set directories.user \"$LIB_DIR\"" 2>/dev/null
            read -p "Tekan Enter untuk kembali ke menu..."
            break
        elif [[ "$input_navigasi" == "b" || "$input_navigasi" == "B" ]]; then
            current_dir=$(dirname "$current_dir")
        elif [[ "$input_navigasi" == "c" || "$input_navigasi" == "C" ]]; then
            break
        else
            if [[ $input_navigasi =~ ^[0-9]+$ ]]; then
                idx=$((input_navigasi-1))
                if [ $idx -ge 0 ] && [ $idx -lt ${#folders[@]} ]; then
                    current_dir="${folders[$idx]}"
                    current_dir=${current_dir%/}
                else
                    echo -e "\e[31mNomor tidak valid!\e[0m"
                    sleep 1
                fi
            fi
        fi
    done
}

# ==========================================
# 4. FUNGSI HELPER PARAMETER LIBRARY KUSTOM
# ==========================================
dapatkan_arg_library() {
    if [ -n "$LIB_DIR" ]; then
        echo "--libraries \"$LIB_DIR/libraries\""
    else
        echo ""
    fi
}

# ==========================================
# 4b. FUNGSI MANAJEMEN IP UPLOAD TERSIMPAN
# ==========================================
IP_LIST_FILE="$HOME/.esp_ip_list.txt"

# Memuat daftar IP tersimpan ke array global "daftar_ip"
muat_daftar_ip() {
    touch "$IP_LIST_FILE" 2>/dev/null
    local IFS_bak="$IFS"
    IFS=$'\n'
    daftar_ip=($(grep -v '^[[:space:]]*$' "$IP_LIST_FILE" 2>/dev/null))
    IFS="$IFS_bak"
}

# Menyimpan array global "daftar_ip" kembali ke file
simpan_daftar_ip() {
    printf '%s\n' "${daftar_ip[@]}" > "$IP_LIST_FILE"
}

# Fungsi generik: upload file (.bin/.gz) via Web Updater HTTP
# Jika gagal, akan menawarkan opsi coba lagi (Y) atau kembali (N)
upload_via_http() {
    local file_path="$1"
    local ip_tujuan="$2"
    local label="$3"

    while true; do
        echo -e "\e[33mMemulai proses upload $label via HTTP ke http://$ip_tujuan/update ...\e[0m"
        response=$(curl -s --connect-timeout 5 --max-time 60 -w "\nHTTP_STATUS:%{http_code}" -F "image=@$file_path" "http://$ip_tujuan/update")
        curl_exit=$?
        http_status=$(echo "$response" | grep "HTTP_STATUS" | cut -d':' -f2)

        if [ $curl_exit -ne 0 ]; then
            echo -e "\n\e[31m[-] Upload $label GAGAL. Tidak bisa terhubung ke $ip_tujuan (timeout/koneksi ditolak).\e[0m"
        elif [ "$http_status" == "200" ]; then
            echo -e "\n\e[32m[+] Upload $label BERHASIL! ESP sedang memproses dan reboot...\e[0m"
            return 0
        else
            echo -e "\n\e[31m[-] Upload $label GAGAL. HTTP Status: $http_status\e[0m"
        fi

        read -p "Coba lagi upload? [Y] Ya  [N] Kembali: " ulangi_upload
        if [[ "$ulangi_upload" == "Y" || "$ulangi_upload" == "y" ]]; then
            continue
        else
            return 1
        fi
    done
}

# Fungsi generik: upload file via Arduino OTA (espota.py). Retry manual Y/N.
upload_via_ota() {
    local file_path="$1"
    local ip_tujuan="$2"

    while true; do
        read -p "Masukkan Password OTA (Kosongkan jika tidak ada): " pass_esp
        local pass_arg=""
        if [ -n "$pass_esp" ]; then
            pass_arg="-a $pass_esp"
        fi

        echo -e "\e[33mMenyiapkan skrip OTA (espota.py) di Debian jika belum ada...\e[0m"
        proot-distro login debian -- bash -c "if [ ! -f /root/espota.py ]; then curl -sSL --connect-timeout 10 --max-time 30 https://raw.githubusercontent.com/esp8266/Arduino/master/tools/espota.py -o /root/espota.py; chmod +x /root/espota.py; fi"

        echo -e "\e[33mMemulai proses upload OTA ke $ip_tujuan Port 8266...\e[0m"
        proot-distro login debian -- bash -c "python3 /root/espota.py -i $ip_tujuan -p 8266 $pass_arg -f \"$file_path\""

        if [ $? -eq 0 ]; then
            echo -e "\n\e[32m[+] Upload OTA (Port 8266) BERHASIL!\e[0m"
            return 0
        else
            echo -e "\n\e[31m[-] Upload OTA GAGAL. Pastikan IP dan Password benar.\e[0m"
        fi

        read -p "Coba lagi upload? [Y] Ya  [N] Kembali: " ulangi_upload
        if [[ "$ulangi_upload" == "Y" || "$ulangi_upload" == "y" ]]; then
            continue
        else
            return 1
        fi
    done
}

# Format entri tersimpan: "label|ip". Data lama tanpa label tetap kompatibel.
ambil_label_entri() {
    local entri="$1"
    if [[ "$entri" == *"|"* ]]; then
        echo "${entri%%|*}"
    else
        echo "$entri"
    fi
}

ambil_ip_entri() {
    local entri="$1"
    if [[ "$entri" == *"|"* ]]; then
        echo "${entri##*|}"
    else
        echo "$entri"
    fi
}

# Menu kelola IP: daftar + tambah(A) + kembali(0)
# Jika sebuah IP dipilih: gunakan(Y) + hapus(D) + edit(E) + kembali(0)
kelola_ip_upload() {
    muat_daftar_ip
    while true; do
        clear
        echo -e "\e[1;36m=== DAFTAR IP TERSIMPAN ===\e[0m"
        echo -e "IP Aktif Sekarang: \e[1;32m$(label_ip_aktif)\e[0m"
        echo -e "\e[1;36m-----------------------------------\e[0m"
        if [ ${#daftar_ip[@]} -eq 0 ]; then
            echo -e "\e[33m(Belum ada IP tersimpan)\e[0m"
        else
            for i in "${!daftar_ip[@]}"; do
                lbl=$(ambil_label_entri "${daftar_ip[$i]}")
                alamat=$(ambil_ip_entri "${daftar_ip[$i]}")
                if [ "$lbl" != "$alamat" ]; then
                    echo -e "  \e[36m[$((i+1))]\e[0m $lbl ($alamat)"
                else
                    echo -e "  \e[36m[$((i+1))]\e[0m $alamat"
                fi
            done
        fi
        echo -e "\e[1;36m-----------------------------------\e[0m"
        echo -e "  \e[33m[A]\e[0m Tambah IP Baru"
        echo -e "  \e[36m[0]\e[0m Kembali"
        read -p "Pilih: " pilih_ip

        if [[ "$pilih_ip" == "A" || "$pilih_ip" == "a" ]]; then
            read -p "Masukkan label/nama (kosongkan = pakai IP sebagai nama): " label_baru
            read -p "Masukkan IP baru: " ip_baru
            if [ -n "$ip_baru" ]; then
                label_baru="${label_baru:-$ip_baru}"
                daftar_ip+=("${label_baru}|${ip_baru}")
                simpan_daftar_ip
                echo -e "\e[32m[+] IP '$label_baru ($ip_baru)' berhasil ditambahkan.\e[0m"
            fi
            read -p "Tekan Enter..."

        elif [ "$pilih_ip" == "0" ]; then
            break

        elif [[ "$pilih_ip" =~ ^[0-9]+$ ]]; then
            idx=$((pilih_ip-1))
            if [ $idx -ge 0 ] && [ $idx -lt ${#daftar_ip[@]} ]; then
                entri_terpilih="${daftar_ip[$idx]}"
                label_terpilih=$(ambil_label_entri "$entri_terpilih")
                ip_terpilih=$(ambil_ip_entri "$entri_terpilih")
                while true; do
                    clear
                    echo -e "\e[1;36m=== IP TERPILIH: $label_terpilih ($ip_terpilih) ===\e[0m"
                    echo -e "  \e[32m[Y]\e[0m Gunakan IP ini untuk upload"
                    echo -e "  \e[31m[D]\e[0m Hapus IP ini"
                    echo -e "  \e[33m[E]\e[0m Edit IP ini"
                    echo -e "  \e[36m[0]\e[0m Kembali ke daftar"
                    read -p "Pilih: " aksi_ip

                    if [[ "$aksi_ip" == "Y" || "$aksi_ip" == "y" ]]; then
                        ESP_IP="$ip_terpilih"
                        ESP_IP_LABEL="$label_terpilih"
                        simpan_konfigurasi
                        echo -e "\e[32m[+] IP aktif diatur ke: $(label_ip_aktif)\e[0m"
                        read -p "Tekan Enter..."
                        break

                    elif [[ "$aksi_ip" == "D" || "$aksi_ip" == "d" ]]; then
                        unset 'daftar_ip[idx]'
                        daftar_ip=("${daftar_ip[@]}")
                        simpan_daftar_ip
                        if [ "$ESP_IP" == "$ip_terpilih" ]; then
                            ESP_IP=""
                            ESP_IP_LABEL=""
                            simpan_konfigurasi
                        fi
                        echo -e "\e[32m[+] IP '$label_terpilih' dihapus.\e[0m"
                        read -p "Tekan Enter..."
                        break

                    elif [[ "$aksi_ip" == "E" || "$aksi_ip" == "e" ]]; then
                        read -p "Label baru (kosongkan agar tetap '$label_terpilih'): " label_edit
                        read -p "IP baru (kosongkan agar tetap '$ip_terpilih'): " ip_edit
                        label_edit="${label_edit:-$label_terpilih}"
                        ip_edit="${ip_edit:-$ip_terpilih}"

                        if [ "$ESP_IP" == "$ip_terpilih" ]; then
                            ESP_IP="$ip_edit"
                            ESP_IP_LABEL="$label_edit"
                            simpan_konfigurasi
                        fi
                        daftar_ip[$idx]="${label_edit}|${ip_edit}"
                        simpan_daftar_ip
                        label_terpilih="$label_edit"
                        ip_terpilih="$ip_edit"
                        echo -e "\e[32m[+] IP berhasil diubah menjadi: $label_terpilih ($ip_terpilih)\e[0m"
                        read -p "Tekan Enter..."

                    elif [ "$aksi_ip" == "0" ]; then
                        break
                    else
                        echo -e "\e[31mPilihan tidak valid!\e[0m"
                        sleep 1
                    fi
                done
            else
                echo -e "\e[31mNomor tidak valid!\e[0m"
                sleep 1
            fi
        else
            echo -e "\e[31mPilihan tidak valid!\e[0m"
            sleep 1
        fi
    done
}

# ==========================================
# 4c. FUNGSI METODE UPLOAD (HTTP / OTA)
# ==========================================
label_metode_upload() {
    if [ "$UPLOAD_METODE" == "2" ]; then
        echo "Arduino OTA (espota.py)"
    else
        echo "Web Updater (HTTP)"
    fi
}

pilih_metode_upload() {
    clear
    echo -e "\e[1;36m=== METODE UPLOAD ===\e[0m"
    echo -e "Metode Aktif: \e[1;32m$(label_metode_upload)\e[0m"
    echo -e "\e[1;36m-----------------------------------\e[0m"
    echo -e "  \e[36m[1]\e[0m Web Updater (HTTP via curl)"
    echo -e "  \e[36m[2]\e[0m Arduino OTA Asli (espota.py / Port 8266)"
    echo -e "  \e[36m[0]\e[0m Kembali"
    echo -e "\e[1;36m-----------------------------------\e[0m"
    read -p "Pilih metode (0-2): " pilih_metode

    if [ "$pilih_metode" == "1" ] || [ "$pilih_metode" == "2" ]; then
        UPLOAD_METODE="$pilih_metode"
        simpan_konfigurasi
        echo -e "\e[32m[+] Metode upload diatur ke: $(label_metode_upload)\e[0m"
        read -p "Tekan Enter..."
    elif [ "$pilih_metode" == "0" ]; then
        return
    else
        echo -e "\e[31mPilihan tidak valid!\e[0m"
        sleep 1
    fi
}

# ==========================================
# 4d. FUNGSI PENOMORAN COMPILE HARIAN
# ==========================================
# Menentukan urutan compile ke-berapa untuk hari ini (reset tiap ganti hari)
tentukan_urutan_compile() {
    local counter_file="$PROJECT_DIR/build_bin/.compile_counter"
    local tanggal_hari_ini
    tanggal_hari_ini=$(date +"%Y%m%d")
    local urutan=1

    if [ -f "$counter_file" ]; then
        local isi tgl_lama n_lama
        isi=$(cat "$counter_file" 2>/dev/null)
        tgl_lama="${isi%% *}"
        n_lama="${isi##* }"
        if [ "$tgl_lama" == "$tanggal_hari_ini" ] && [[ "$n_lama" =~ ^[0-9]+$ ]]; then
            urutan=$((n_lama + 1))
        fi
    fi

    mkdir -p "$PROJECT_DIR/build_bin" 2>/dev/null
    echo "$tanggal_hari_ini $urutan" > "$counter_file"
    echo "$urutan"
}

# ==========================================
# 5. FUNGSI COMPILE & EXPORT .BIN
# ==========================================
jalankan_arduino() {
    local mode_aksi=$1
    local mode_chain=$2

    if [ -z "$PROJECT_DIR" ]; then
        echo -e "\e[31m[!] Folder proyek belum dipilih! Atur di Menu 2.\e[0m"
        read -p "Tekan Enter..."
        return
    fi
    
    if [ -z "$FQBN" ]; then
        echo -e "\e[31m[!] Perangkat belum dipilih! Atur di Menu 1.\e[0m"
        read -p "Tekan Enter..."
        return
    fi
    
    clear
    echo -e "\e[1;36m=== MEMULAI PROSES: $mode_aksi ===\e[0m"
    echo -e "Folder : \e[32m$PROJECT_DIR\e[0m"
    echo -e "Library: \e[33m${LIB_DIR:-[Default System]}\e[0m"
    echo -e "Board  : \e[36m$DEVICE_NAME\e[0m"
    echo -e "\e[1;36m-----------------------------------\e[0m"
    
    LOG_FILE="/sdcard/arduino_error.log"
    rm -f "$LOG_FILE"
    
    CMD_LIB=$(dapatkan_arg_library)
    
    # --- CACHE DI ROOT DEBIAN, DIBEDAKAN PER-LOKASI (NAMA + HASH PATH) ---
    CACHE_DIR=$(dapatkan_cache_dir "$PROJECT_DIR")
    proot-distro login debian -- bash -c "mkdir -p \"$CACHE_DIR\""
    
    if [ "$mode_aksi" == "compile" ]; then
        echo -e "\e[33mMenjalankan kompilasi (Build Cache Aktif di $CACHE_DIR)...\e[0m"
        proot-distro login debian -- bash -c "cd \"$PROJECT_DIR\" && arduino-cli compile $CMD_LIB --build-cache-path \"$CACHE_DIR\" --fqbn $FQBN *.ino" 2> "$LOG_FILE"
        
    elif [ "$mode_aksi" == "export_bin" ]; then
        echo -e "\e[33mMengkompilasi dan mengekspor file .bin (Build Cache Aktif di $CACHE_DIR)...\e[0m"
        # Hapus dulu hasil .elf/.map lama saja (bukan .bin), agar kalau proses
        # tulis gagal diam-diam, sisa .elf/.map lama tidak membingungkan.
        rm -f "$PROJECT_DIR/build_bin/"*.elf
        rm -f "$PROJECT_DIR/build_bin/"*.map
        proot-distro login debian -- bash -c "cd \"$PROJECT_DIR\" && arduino-cli compile $CMD_LIB --build-cache-path \"$CACHE_DIR\" --output-dir ./build_bin --fqbn $FQBN *.ino" 2> "$LOG_FILE"
    fi
    
    STATUS=$?
    echo -e "\e[1;36m-----------------------------------\e[0m"
    if [ $STATUS -eq 0 ]; then
        echo -e "\e[1;32m[+] Proses BERHASIL!\e[0m"
        if [ "$mode_aksi" == "export_bin" ]; then
            echo -e "\e[32mFile .bin tersimpan di sub-folder 'build_bin' dalam folder proyek.\e[0m"

            # --- VALIDASI: PASTIKAN FILE .BIN HASIL COMPILE INI BENAR-BENAR ADA ---
            # Nama output default arduino-cli selalu "<namafolder>.ino.bin"
            nama_folder=$(basename "$PROJECT_DIR")
            bin_asli="$PROJECT_DIR/build_bin/${nama_folder}.ino.bin"

            if [ ! -f "$bin_asli" ]; then
                echo -e "\e[31m[!] PERINGATAN: Compile melaporkan sukses tapi file .bin TIDAK ditemukan!\e[0m"
                echo -e "\e[31m    Kemungkinan storage gagal menulis (SAF/FUSE) atau path output salah.\e[0m"
                STATUS=1
            else
                # --- BERI NAMA UNIK: <namafolder><tanggal><urutan_compile>.bin ---
                # Supaya tidak menimpa hasil compile sebelumnya (mis. main241, main242, ...)
                hari_ini=$(date +"%d")
                urutan_ke=$(tentukan_urutan_compile)
                bin_baru="$PROJECT_DIR/build_bin/${nama_folder}${hari_ini}${urutan_ke}.bin"
                mv -f "$bin_asli" "$bin_baru"
                bin_hasil=("$bin_baru")

                # --- HAPUS OTOMATIS FILE .ELF DAN .MAP ---
                echo -e "\e[33mMembersihkan file .elf dan .map...\e[0m"
                rm -f "$PROJECT_DIR/build_bin/"*.elf
                rm -f "$PROJECT_DIR/build_bin/"*.map
                echo -e "\e[32mSisa file: hanya .bin\e[0m"

                echo -e "\e[1;36m-----------------------------------\e[0m"
                for bf in "${bin_hasil[@]}"; do
                    ukuran=$(stat -c%s "$bf" 2>/dev/null || wc -c < "$bf")
                    waktu_file=$(stat -c%y "$bf" 2>/dev/null | cut -d'.' -f1)
                    md5_file=$(md5sum "$bf" 2>/dev/null | cut -d' ' -f1)
                    echo -e "\e[36m$(basename "$bf")\e[0m"
                    echo -e "  Ukuran : ${ukuran} bytes"
                    echo -e "  Waktu  : $waktu_file"
                    echo -e "  MD5    : $md5_file"
                done
                echo -e "\e[1;36m-----------------------------------\e[0m"
            fi
        fi
        # Saat dipanggil berantai (chain) untuk auto-upload, lewati jeda Enter
        if [ "$mode_chain" != "chain" ]; then
            read -p "Tekan Enter untuk kembali ke menu utama..."
        fi
    else
        echo -e "\e[1;31m[-] Proses GAGAL! Berikut log error-nya:\e[0m"
        echo -e "\e[1;36m-----------------------------------\e[0m"
        cat "$LOG_FILE"
        echo -e "\e[1;36m-----------------------------------\e[0m"
        read -p "Tekan Enter untuk kembali ke menu utama..."
    fi

    return $STATUS
}

# ==========================================
# 5b. FUNGSI: COMPILE -> LANGSUNG UPLOAD .BIN
# ==========================================
aksi_compile_upload_bin() {
    jalankan_arduino "export_bin" "chain"
    local status_compile=$?
    if [ $status_compile -ne 0 ]; then
        return
    fi

    local file_bin
    file_bin=$(ls -t "$PROJECT_DIR/build_bin/"*.bin 2>/dev/null | head -n1)

    if [ -z "$file_bin" ]; then
        echo -e "\e[31m[-] File .bin hasil compile tidak ditemukan!\e[0m"
        read -p "Tekan Enter..."
        return
    fi

    local ip_tujuan="${ESP_IP:-$(deteksi_ip_default)}"
    echo -e "\e[1;36m-----------------------------------\e[0m"
    echo -e "\e[32m[+] File terpilih: $(basename "$file_bin")\e[0m"
    echo -e "Metode Upload: \e[33m$(label_metode_upload)\e[0m"
    read -p "Masukkan IP Address ESP (Default: $ip_tujuan): " input_ip
    ip_tujuan=${input_ip:-$ip_tujuan}

    cek_koneksi_ip "$ip_tujuan"

    if [ "$UPLOAD_METODE" == "2" ]; then
        upload_via_ota "$file_bin" "$ip_tujuan"
    else
        upload_via_http "$file_bin" "$ip_tujuan" "BIN"
    fi
    read -p "Tekan Enter untuk kembali..."
}

# ==========================================
# 5c. FUNGSI: COMPILE -> COMPRESS -> UPLOAD .GZ
# ==========================================
aksi_compile_upload_gz() {
    jalankan_arduino "export_bin" "chain"
    local status_compile=$?
    if [ $status_compile -ne 0 ]; then
        return
    fi

    local file_bin
    file_bin=$(ls -t "$PROJECT_DIR/build_bin/"*.bin 2>/dev/null | head -n1)

    if [ -z "$file_bin" ]; then
        echo -e "\e[31m[-] File .bin hasil compile tidak ditemukan!\e[0m"
        read -p "Tekan Enter..."
        return
    fi

    echo -e "\e[33mMelakukan kompresi Zopfli tingkat ekstrem...\e[0m"
    if ! command -v zopfli &> /dev/null; then
        echo -e "\e[31m[-] Zopfli tidak ditemukan!\e[0m"
        echo -e "\e[33mKetik di tab Termux baru: pkg install zopfli\e[0m"
        read -p "Tekan Enter..."
        return
    fi

    local file_gz="${file_bin}.gz"
    zopfli -c "$file_bin" > "$file_gz"

    if [ ! -f "$file_gz" ]; then
        echo -e "\e[31m[-] Kompresi gagal!\e[0m"
        read -p "Tekan Enter..."
        return
    fi
    echo -e "\e[32m[+] Kompresi berhasil: $(basename "$file_gz")\e[0m"

    local ip_tujuan="${ESP_IP:-$(deteksi_ip_default)}"
    echo -e "\e[1;36m-----------------------------------\e[0m"
    read -p "Masukkan IP Address ESP (Default: $ip_tujuan): " input_ip
    ip_tujuan=${input_ip:-$ip_tujuan}

    cek_koneksi_ip "$ip_tujuan"

    upload_via_http "$file_gz" "$ip_tujuan" "GZIP"
    read -p "Tekan Enter untuk kembali..."
}

# ==========================================
# 5d. SUBMENU: COMPILE EXPORT .BIN + UPLOAD
# ==========================================
menu_export_bin() {
    while true; do
        clear
        echo -e "\e[1;36m======================================\e[0m"
        echo -e "\e[1;33m   COMPILE EXPORT FILE .BIN + UPLOAD  \e[0m"
        echo -e "\e[1;36m======================================\e[0m"
        echo -e "IP Upload Aktif : \e[1;32m$(label_ip_aktif)\e[0m"
        echo -e "Metode Upload   : \e[1;32m$(label_metode_upload)\e[0m"
        echo -e "\e[1;36m======================================\e[0m"
        echo -e "  \e[36m[1]\e[0m Tambah Edit IP"
        echo -e "  \e[36m[2]\e[0m Compile Bin"
        echo -e "  \e[36m[3]\e[0m Compile Upload Bin"
        echo -e "  \e[36m[4]\e[0m Compile Compress Upload Gz"
        echo -e "  \e[36m[5]\e[0m Metode Upload"
        echo -e "  \e[36m[0]\e[0m Kembali"
        echo -e "\e[1;36m======================================\e[0m"
        read -p "Pilih menu (0-5): " menu_export

        case $menu_export in
            1) kelola_ip_upload ;;
            2) jalankan_arduino "export_bin" ;;
            3) aksi_compile_upload_bin ;;
            4) aksi_compile_upload_gz ;;
            5) pilih_metode_upload ;;
            0) break ;;
            *) echo -e "\e[31mPilihan tidak valid!\e[0m"; sleep 1 ;;
        esac
    done
}

# ==========================================
# 6. MANAJEMEN LIBRARY
# ==========================================
kelola_library() {
    while true; do
        clear
        echo -e "\e[1;36m=== MANAJEMEN LIBRARY KUSTOM ===\e[0m"
        echo -e "Folder Target: \e[32m${LIB_DIR:-[Belum Ditentukan! Atur di Menu 3 dulu]}\e[0m"
        echo -e "\e[1;36m-----------------------------------\e[0m"
        echo -e "  \e[36m[1]\e[0m Pindah Library Global ke Folder Kustom"
        echo -e "  \e[36m[2]\e[0m Cari & Install Library Baru"
        echo -e "  \e[36m[3]\e[0m Install Library dari Link"
        echo -e "  \e[36m[0]\e[0m Kembali ke Menu Utama"
        echo -e "\e[1;36m-----------------------------------\e[0m"
        read -p "Pilih menu (0-3): " m_lib
        
        if [ "$m_lib" == "1" ]; then
            if [ -z "$LIB_DIR" ]; then
                echo -e "\e[31m[!] Tentukan Folder Library Utama (Menu 3) terlebih dahulu!\e[0m"
                read -p "Tekan Enter..."
                continue
            fi
            
            clear
            echo -e "\e[1;36m=== DAFTAR LIBRARY GLOBAL DEBIAN ===\e[0m"
            proot-distro login debian -- bash -c "mkdir -p /root/Arduino/libraries"
            local IFS_bak="$IFS"
            IFS=$'\n'
            global_libs=($(proot-distro login debian -- bash -c "ls -d /root/Arduino/libraries/*/ 2>/dev/null"))
            IFS="$IFS_bak"
            
            if [ ${#global_libs[@]} -eq 0 ]; then
                echo -e "\e[33mDirektori global Debian kosong / belum ada library.\e[0m"
                read -p "Tekan Enter untuk kembali..."
                continue
            fi
            
            for i in "${!global_libs[@]}"; do
                lib_name=$(basename "${global_libs[$i]}")
                echo -e "  \e[36m[$((i+1))]\e[0m $lib_name"
            done
            
            echo -e "\e[1;36m-----------------------------------\e[0m"
            read -p "Pilih nomor library yang ingin dipindahkan (atau 0 untuk batal): " pilih_glib
            
            if [[ "$pilih_glib" =~ ^[0-9]+$ ]] && [ "$pilih_glib" -gt 0 ]; then
                idx=$((pilih_glib-1))
                if [ $idx -ge 0 ] && [ $idx -lt ${#global_libs[@]} ]; then
                    target_lib="${global_libs[$idx]}"
                    lib_base_name=$(basename "$target_lib")
                    
                    echo -e "Pilih aksi untuk '\e[33m$lib_base_name\e[0m':"
                    echo -e "  \e[36m[1]\e[0m Copy (Salin)"
                    echo -e "  \e[36m[2]\e[0m Cut / Move (Pindahkan)"
                    read -p "Pilih (1-2): " aksi_pindah
                    
                    proot-distro login debian -- bash -c "mkdir -p \"$LIB_DIR/libraries\""
                    
                    if [ "$aksi_pindah" == "2" ]; then
                        proot-distro login debian -- bash -c "mv -f \"$target_lib\" \"$LIB_DIR/libraries/\""
                        echo -e "\e[32m[+] Berhasil di-cut!\e[0m"
                    else
                        proot-distro login debian -- bash -c "cp -rf \"$target_lib\" \"$LIB_DIR/libraries/\""
                        echo -e "\e[32m[+] Berhasil di-copy!\e[0m"
                    fi
                else
                    echo -e "\e[31mNomor tidak valid!\e[0m"
                fi
            fi
            read -p "Tekan Enter untuk melanjutkan..."
            
        elif [ "$m_lib" == "2" ]; then
            if [ -z "$LIB_DIR" ]; then
                echo -e "\e[31m[!] Tentukan Folder Library Utama (Menu 3) terlebih dahulu!\e[0m"
                read -p "Tekan Enter..."
                continue
            fi
            
            clear
            echo -e "\e[1;36m=== AUTO-INSTALL LIBRARY BARU ===\e[0m"
            read -p "Masukkan nama library yang ingin dicari (contoh: ArduinoJson): " lib_name
            
            if [ -n "$lib_name" ]; then
                echo -e "\e[33mMencari dan menginstal ke direktori kustom...\e[0m"
                proot-distro login debian -- bash -c "arduino-cli lib install \"$lib_name\""
                echo -e "\e[32m[+] Selesai! Library otomatis tersimpan di folder kustom kamu.\e[0m"
            fi
            read -p "Tekan Enter untuk melanjutkan..."
            
        elif [ "$m_lib" == "3" ]; then
            if [ -z "$LIB_DIR" ]; then
                echo -e "\e[31m[!] Tentukan Folder Library Utama (Menu 3) terlebih dahulu!\e[0m"
                read -p "Tekan Enter..."
                continue
            fi
            
            clear
            echo -e "\e[1;36m=== INSTALL LIBRARY DARI LINK (GITHUB/GIT) ===\e[0m"
            read -p "Masukkan link repository (contoh: https://github.com/dancol90/ESP8266Ping.git): " git_url
            
            if [ -n "$git_url" ]; then
                echo -e "\e[33mMengeksekusi Git Clone ke direktori kustom...\e[0m"
                proot-distro login debian -- bash -c "mkdir -p \"$LIB_DIR/libraries\" && cd \"$LIB_DIR/libraries\" && git clone \"$git_url\""
                
                if [ $? -eq 127 ]; then
                    echo -e "\e[31m[-] Git belum terinstall di Debian!\e[0m"
                    echo -e "\e[33mMencoba menginstal git secara otomatis...\e[0m"
                    proot-distro login debian -- bash -c "apt update && apt install -y git"
                    echo "Coba jalankan lagi Menu 3 setelah instalasi Git selesai."
                else
                    echo -e "\e[32m[+] Selesai! Library berhasil di-clone ke folder kustom kamu.\e[0m"
                fi
            fi
            read -p "Tekan Enter untuk melanjutkan..."
            
        elif [ "$m_lib" == "0" ]; then
            break
        fi
    done
}

# ==========================================
# 7. FUNGSI BARU: HAPUS CACHE BUILD
# ==========================================
hapus_cache() {
    clear
    echo -e "\e[1;36m=== HAPUS CACHE BUILD (ROOT DEBIAN) ===\e[0m"
    echo -e "\e[33mMencari cache di /root/arduino_build_cache/ ...\e[0m"
    
    # Listing direktori cache
    local IFS_bak="$IFS"
    IFS=$'\n'
    cache_dirs=($(proot-distro login debian -- bash -c "ls -d /root/arduino_build_cache/*/ 2>/dev/null"))
    IFS="$IFS_bak"
    
    if [ ${#cache_dirs[@]} -eq 0 ]; then
        echo -e "\e[33mTidak ada cache build yang ditemukan.\e[0m"
        read -p "Tekan Enter untuk kembali..."
        return
    fi
    
    echo -e "Daftar Cache Project:"
    for i in "${!cache_dirs[@]}"; do
        # Ambil nama folder saja (basename)
        nama_cache=$(basename "${cache_dirs[$i]}")
        echo -e "  \e[36m[$((i+1))]\e[0m $nama_cache"
    done
    echo -e "\e[1;36m-----------------------------------\e[0m"
    read -p "Pilih nomor cache yang ingin dihapus (0 untuk batal): " pilih_cache
    
    if [[ "$pilih_cache" =~ ^[0-9]+$ ]] && [ "$pilih_cache" -gt 0 ]; then
        idx=$((pilih_cache-1))
        if [ $idx -ge 0 ] && [ $idx -lt ${#cache_dirs[@]} ]; then
            nama_cache_terpilih=$(basename "${cache_dirs[$idx]}")
            
            echo -e "Anda akan menghapus cache untuk project: \e[33m$nama_cache_terpilih\e[0m"
            read -p "Yakin? (y/N): " konfirmasi
            
            if [[ "$konfirmasi" == "y" || "$konfirmasi" == "Y" ]]; then
                proot-distro login debian -- bash -c "rm -rf \"/root/arduino_build_cache/$nama_cache_terpilih\""
                echo -e "\e[32m[+] Cache '$nama_cache_terpilih' berhasil dihapus.\e[0m"
            else
                echo "Dibatalkan."
            fi
        else
            echo -e "\e[31mNomor tidak valid!\e[0m"
        fi
    fi
    read -p "Tekan Enter untuk kembali ke menu..."
}

# ==========================================
# 9. FUNGSI: COMPRESS & UPLOAD TERPADU
# ==========================================
upload_gzip_http() {
    if [ -z "$PROJECT_DIR" ]; then
        echo -e "\e[31m[!] Folder proyek belum dipilih! Atur di Menu 2.\e[0m"
        read -p "Tekan Enter..."
        return
    fi

    while true; do
        clear
        echo -e "\e[1;36m=== MENU UPLOAD ===\e[0m"
        echo -e "Folder  : \e[32m$PROJECT_DIR\e[0m"
        echo -e "IP Aktif: \e[1;32m$(label_ip_aktif)\e[0m"
        echo -e "Metode  : \e[1;32m$(label_metode_upload)\e[0m"
        echo -e "\e[1;36m-----------------------------------\e[0m"
        echo -e "  \e[36m[1]\e[0m Tambah Edit IP"
        echo -e "  \e[36m[2]\e[0m Compress .bin ke .GZ"
        echo -e "  \e[36m[3]\e[0m UPLOAD GZ"
        echo -e "  \e[36m[4]\e[0m Upload .BIN"
        echo -e "  \e[36m[5]\e[0m Metode Upload"
        echo -e "  \e[36m[0]\e[0m Kembali ke Menu Utama"
        echo -e "\e[1;36m-----------------------------------\e[0m"
        read -p "Pilih menu (0-5): " sub_gzip

        if [ "$sub_gzip" == "1" ]; then
            kelola_ip_upload
            continue
        fi

        if [ "$sub_gzip" == "5" ]; then
            pilih_metode_upload
            continue
        fi

        if [ "$sub_gzip" == "2" ]; then
            clear
            echo -e "\e[1;36m=== COMPRESS .BIN KE .GZ ===\e[0m"
            shopt -s nullglob
            bin_files=("$PROJECT_DIR/"*.bin "$PROJECT_DIR/build_bin/"*.bin)
            shopt -u nullglob

            if [ ${#bin_files[@]} -eq 0 ]; then
                echo -e "\e[31m[-] Tidak ada file .bin yang ditemukan!\e[0m"
                read -p "Tekan Enter untuk kembali..."
                continue
            fi

            for i in "${!bin_files[@]}"; do
                nama_file=$(basename "${bin_files[$i]}")
                echo -e "  \e[36m[$((i+1))]\e[0m $nama_file"
            done
            echo -e "\e[1;36m-----------------------------------\e[0m"
            echo -e "  \e[31m[c]\e[0m Batal (Cancel)"
            read -p "Pilih file .bin untuk dikompres: " input_bin

            if [[ "$input_bin" == "c" || "$input_bin" == "C" ]]; then
                continue
            fi

            if [[ $input_bin =~ ^[0-9]+$ ]]; then
                idx=$((input_bin-1))
                if [ $idx -ge 0 ] && [ $idx -lt ${#bin_files[@]} ]; then
                    file_terpilih="${bin_files[$idx]}"
                    file_gz="${file_terpilih}.gz"

                    echo -e "\e[32m[+] File terpilih: $file_terpilih\e[0m"
                    echo -e "\e[33mMelakukan kompresi Zopfli tingkat ekstrem di Termux...\e[0m"

                    if command -v zopfli &> /dev/null; then
                        zopfli -c "$file_terpilih" > "$file_gz"
                    else
                        echo -e "\e[31m[-] Zopfli tidak ditemukan!\e[0m"
                        echo -e "\e[33mKetik di tab Termux baru: pkg install zopfli\e[0m"
                        read -p "Tekan Enter..."
                        continue
                    fi

                    if [ -f "$file_gz" ]; then
                        echo -e "\e[32m[+] Kompresi berhasil: $(basename "$file_gz")\e[0m"
                    else
                        echo -e "\e[31m[-] Kompresi gagal!\e[0m"
                    fi
                else
                    echo -e "\e[31mNomor tidak valid!\e[0m"
                fi
            else
                echo -e "\e[31mInput tidak dikenali!\e[0m"
            fi
            read -p "Tekan Enter untuk melanjutkan..."

        elif [ "$sub_gzip" == "3" ]; then
            clear
            echo -e "\e[1;36m=== FLASH / UPLOAD FILE .GZ ===\e[0m"
            shopt -s nullglob
            gz_files=("$PROJECT_DIR/"*.gz "$PROJECT_DIR/build_bin/"*.gz)
            shopt -u nullglob

            if [ ${#gz_files[@]} -eq 0 ]; then
                echo -e "\e[31m[-] Tidak ada file .gz yang ditemukan!\e[0m"
                read -p "Tekan Enter untuk kembali..."
                continue
            fi

            for i in "${!gz_files[@]}"; do
                nama_file=$(basename "${gz_files[$i]}")
                echo -e "  \e[36m[$((i+1))]\e[0m $nama_file"
            done
            echo -e "\e[1;36m-----------------------------------\e[0m"
            echo -e "  \e[31m[c]\e[0m Batal (Cancel)"
            read -p "Pilih file .gz yang akan diupload: " input_gz

            if [[ "$input_gz" == "c" || "$input_gz" == "C" ]]; then
                continue
            fi

            if [[ $input_gz =~ ^[0-9]+$ ]]; then
                idx=$((input_gz-1))
                if [ $idx -ge 0 ] && [ $idx -lt ${#gz_files[@]} ]; then
                    file_terpilih="${gz_files[$idx]}"
                    
                    echo -e "\e[32m[+] File terpilih: $(basename "$file_terpilih")\e[0m"
                    echo -e "\e[1;36m-----------------------------------\e[0m"
                    
                    default_ip="${ESP_IP:-$(deteksi_ip_default)}"
                    
                    read -p "Masukkan IP Address ESP (Default: $default_ip): " ip_esp
                    ip_esp=${ip_esp:-$default_ip}

                    cek_koneksi_ip "$ip_esp"

                    upload_via_http "$file_terpilih" "$ip_esp" "GZIP"
                else
                    echo -e "\e[31mNomor file tidak valid!\e[0m"
                fi
            else
                echo -e "\e[31mInput tidak dikenali!\e[0m"
            fi
            read -p "Tekan Enter untuk melanjutkan..."

        elif [ "$sub_gzip" == "4" ]; then
            clear
            echo -e "\e[1;36m=== FLASH / UPLOAD FILE .BIN ===\e[0m"
            shopt -s nullglob
            bin_files=("$PROJECT_DIR/"*.bin "$PROJECT_DIR/build_bin/"*.bin)
            shopt -u nullglob

            if [ ${#bin_files[@]} -eq 0 ]; then
                echo -e "\e[31m[-] Tidak ada file .bin yang ditemukan!\e[0m"
                read -p "Tekan Enter untuk kembali..."
                continue
            fi

            for i in "${!bin_files[@]}"; do
                nama_file=$(basename "${bin_files[$i]}")
                echo -e "  \e[36m[$((i+1))]\e[0m $nama_file"
            done
            echo -e "\e[1;36m-----------------------------------\e[0m"
            echo -e "  \e[31m[c]\e[0m Batal (Cancel)"
            read -p "Pilih file .bin yang akan diupload: " input_bin

            if [[ "$input_bin" == "c" || "$input_bin" == "C" ]]; then
                continue
            fi

            if [[ $input_bin =~ ^[0-9]+$ ]]; then
                idx=$((input_bin-1))
                if [ $idx -ge 0 ] && [ $idx -lt ${#bin_files[@]} ]; then
                    file_terpilih="${bin_files[$idx]}"
                    
                    echo -e "\e[32m[+] File terpilih: $(basename "$file_terpilih")\e[0m"
                    echo -e "\e[1;36m-----------------------------------\e[0m"
                    echo -e "Metode Upload: \e[33m$(label_metode_upload)\e[0m"

                    default_ip="${ESP_IP:-$(deteksi_ip_default)}"
                    
                    echo -e "\e[1;36m-----------------------------------\e[0m"
                    read -p "Masukkan IP Address ESP (Default: $default_ip): " ip_esp
                    ip_esp=${ip_esp:-$default_ip}

                    cek_koneksi_ip "$ip_esp"

                    if [ "$UPLOAD_METODE" == "2" ]; then
                        upload_via_ota "$file_terpilih" "$ip_esp"
                    else
                        upload_via_http "$file_terpilih" "$ip_esp" "BIN"
                    fi
                else
                    echo -e "\e[31mNomor file tidak valid!\e[0m"
                fi
            else
                echo -e "\e[31mInput tidak dikenali!\e[0m"
            fi
            read -p "Tekan Enter untuk melanjutkan..."

        elif [ "$sub_gzip" == "0" ]; then
            break
        else
            echo -e "\e[31mPilihan tidak valid!\e[0m"
            sleep 1
        fi
    done
}

#=========================================
# MENU UTAMA (UI UPDATE)
#=========================================
while true; do
    clear
    echo -e "\e[1;36m======================================\e[0m"
    echo -e "\e[1;33m     TERMUX ESP8266 TOOLKIT PRO       \e[0m"
    echo -e "\e[1;36m======================================\e[0m"
    echo -e "Device  : \e[1;32m${DEVICE_NAME:-[Belum Dipilih]}\e[0m"
    echo -e "Folder  : \e[1;32m${PROJECT_DIR:-[Belum Dipilih]}\e[0m"
    echo -e "Library : \e[1;32m${LIB_DIR:-[Belum Ditentukan]}\e[0m"
    echo -e "\e[1;36m======================================\e[0m"
    echo -e "  \e[36m[1]\e[0m Perangkat"
    echo -e "  \e[36m[2]\e[0m Folder Proyek"
    echo -e "  \e[36m[3]\e[0m Folder Library Utama"
    echo -e "  \e[36m[4]\e[0m Compile Saja"
    echo -e "  \e[36m[5]\e[0m Compile Export Uplod"
    echo -e "  \e[36m[6]\e[0m Compress Upload"
    echo -e "  \e[36m[7]\e[0m Hapus Cache Build"
    echo -e "  \e[36m[8]\e[0m Manajemen Library"
    echo -e "  \e[36m[0]\e[0m Keluar"
    echo -e "\e[1;36m======================================\e[0m"
    read -p "Masukkan pilihan (0-8): " menu_utama
    
    case $menu_utama in
        1) pilih_perangkat ;;
        2) menu_folder_proyek ;;
        3) pilih_library ;;
        4) jalankan_arduino "compile" ;;
        5) menu_export_bin ;;
        6) upload_gzip_http ;;
        7) hapus_cache ;;
        8) kelola_library ;;
        0) clear; echo -e "\e[32mKeluar dari toolkit.\e[0m"; exit 0 ;;
        *) echo -e "\e[31mPilihan tidak valid!\e[0m"; sleep 1 ;;
    esac
done
