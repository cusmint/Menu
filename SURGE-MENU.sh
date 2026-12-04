#!/data/data/com.termux/files/usr/bin/bash
# Menu Termux: deploy web statis ke surge.sh (install, login/daftar, pilih folder, publish).
# Jalankan: bash SURGE-MENU.sh      (pengaturan tersimpan di ~/.surge-menu.conf)
# Menu 9: build CSS Tailwind untuk proyek dengan package.json + skrip "build:css" (mis. Kas Perum).

CONF="$HOME/.surge-menu.conf"
PROJECT=""; SUBDIR=""; DOMAIN=""; EMAIL=""; SPA="1"; HIST=""; PROFIL=""; PROFIL_AKUN=""
ACC_FILE="$HOME/.surge-menu.accounts"
PROF_DIR="$HOME/.surge-menu.profiles"
NETRC="$HOME/.netrc"
EXCL=".git .gradle node_modules *.apk *.log .env"
[ -f "$CONF" ] && . "$CONF"

B=$'\e[1m'; G=$'\e[32m'; R=$'\e[31m'; Y=$'\e[33m'; C=$'\e[36m'; N=$'\e[0m'

# ---------------------------------------------------------------- tampilan ringkas
TD=$'\e[2m'
LB="$(tput cols 2>/dev/null)"
case "$LB" in ''|*[!0-9]*) LB=40 ;; esac
[ "$LB" -gt 40 ] && LB=40
[ "$LB" -lt 30 ] && LB=30

garis()  { local x; printf -v x '%*s' "$LB" ''; printf '%s\n' "${C}${x// /=}${N}"; }
tengah() { local t="$1" p; p=$(( (LB - ${#t}) / 2 )); [ "$p" -lt 0 ] && p=0; printf '%*s%s%s%s\n' "$p" '' "$B$Y" "$t" "$N"; }
kv()     { printf '%-7s : %s%s%s\n' "$1" "$G" "$2" "$N"; }
item() { # item NO "Label"  ->  "  [1] Label"
  local w=$((3-${#1})); [ "$w" -lt 1 ] && w=1
  printf '  %s[%s]%s%*s%s\n' "$C" "$1" "$N" "$w" '' "$2"
}
keys() { # keys "angka=pilih" "0=keluar"
  local k out=""
  for k in "$@"; do out+="${C}[${k%%=*}]${N} ${k#*=}   "; done
  printf '  %s\n' "$out"
}
kategori() { printf ' %s%s%s\n' "$B$Y" "[ $1 ]" "$N"; }
pendek()   { printf '%s' "${1/#$HOME/~}"; }
petunjuk() { # cetak teks bantuan (terlipat, redup)
  if command -v fold >/dev/null 2>&1; then
    printf '%s\n' "$1" | fold -s -w $((LB-2)) | sed "s/^/ ${TD}/; s/\$/${N}/"
  else printf ' %s%s%s\n' "$TD" "$1" "$N"; fi
}

nama_menu() {
  case "$1" in
    1) echo "Install & Update" ;;
    2) echo "Akun surge.sh" ;;
    3) echo "Profil Situs" ;;
    4) echo "Folder Proyek" ;;
    5) echo "Pengaturan Situs" ;;
    6) echo "Publish ke surge.sh" ;;
    7) echo "Sekali Jalan" ;;
    8) echo "Kelola Situs" ;;
    9) echo "Build CSS (Tailwind)" ;;
  esac
}
teks_menu() {
  case "$1" in
    1) echo "Pasang nodejs & surge (sekali di awal, butuh internet). Bila sudah terpasang, bisa update." ;;
    2) echo "Login/daftar akun surge.sh, simpan beberapa akun, lalu ganti akun kapan saja tanpa login ulang." ;;
    3) echo "Simpan folder + domain + pengaturan sebagai profil. Pilih profil untuk pindah situs, atau Publish cepat." ;;
    4) echo "Telusuri penyimpanan, masuk folder, lalu tekan y di folder yang berisi index.html." ;;
    5) echo "Atur domain, sub-folder, mode SPA, index contoh, riwayat domain, dan file yang dikecualikan." ;;
    6) echo "Kirim folder ke surge.sh. Diperiksa dulu (file rahasia, file besar, tautan rusak), lalu konfirmasi." ;;
    7) echo "Pemandu: install, login, folder, domain, publish. Cocok untuk pemula." ;;
    8) echo "Lihat daftar situs di akun ini, atau hapus situs (ketik HAPUS untuk konfirmasi)." ;;
    9) echo "Khusus proyek Tailwind: bangun css/app.css dan ganti Tailwind CDN di index.html." ;;
  esac
}

# Info yang di-cache agar layar tidak lambat (dipanggil setelah login/logout/install/ganti akun)
refresh_info() {
  AKUN_TXT="$(whoami_txt)"
  AKUN_LABEL=""
  case "$AKUN_TXT" in *@*) AKUN_LABEL="$(label_dari_email "$AKUN_TXT")" ;; esac
  NODE_V="$(node -v 2>/dev/null)"
  SURGE_V="$(surge --version 2>/dev/null | head -n1)"
}

status_ringkas() {
  case "$AKUN_TXT" in
    "("*) kv Akun "${Y}${AKUN_TXT}${N}" ;;
    *)    kv Akun "${AKUN_TXT}${AKUN_LABEL:+ [$AKUN_LABEL]}" ;;
  esac
  kv Profil "${PROFIL:-${Y}(tidak ada) menu 3${N}}"
  kv Domain "${DOMAIN:-${Y}(belum diatur) menu 5${N}}"
  if [ -n "$PROJECT" ]; then kv Folder "$(pendek "$(deploy_dir)")"
  else kv Folder "${Y}(belum dipilih) menu 4${N}"; fi
}

# Header tiap menu: judul + petunjuk singkat
judul_menu() { # nomor [noclear]
  [ "$2" = "noclear" ] || clear
  garis; tengah "$1. $(nama_menu "$1")"; garis
  petunjuk "$(teks_menu "$1")"
  garis
}
judul_sub() { # judul teks  (layar bagian dari menu lain)
  clear
  garis; tengah "$1"; garis
  petunjuk "$2"
  garis
}

save_conf() {
  { for v in PROJECT SUBDIR DOMAIN EMAIL SPA HIST EXCL PROFIL; do printf '%s=%q\n' "$v" "${!v}"; done; } > "$CONF"
  chmod 600 "$CONF"
}
pause() { echo; read -r -p "Tekan Enter untuk lanjut..." _; }
ask() { local d="$2" a
  if [ -n "$d" ]; then read -r -p "$1 [$d]: " a; REPLY="${a:-$d}"; else read -r -p "$1: " REPLY; fi; }
have() { command -v "$1" >/dev/null 2>&1; }
PKGOPT=(-y -o Dpkg::Options::=--force-confnew -o Dpkg::Options::=--force-confold)
# jalankan perintah dengan batas waktu ($1 detik); output tampil langsung
run_to() { local t="$1"; shift; if have timeout; then timeout "$t" "$@"; else "$@"; fi; }
need() { have "$1" && return 0
  echo -e "${C}Memasang $1 (progres tampil di bawah)...${N}"
  DEBIAN_FRONTEND=noninteractive run_to 900 pkg install "${PKGOPT[@]}" "$2"
  local rc=$?
  [ $rc -eq 124 ] && echo -e "${R}Timeout 15 menit saat memasang $2. Cek sinyal, atau ganti mirror: termux-change-repo${N}"
  have "$1"; }

# ---------------------------------------------------------------- helper
deploy_dir() { # folder yang benar-benar dipublish
  if [ -n "$SUBDIR" ]; then echo "$PROJECT/$SUBDIR"; else echo "$PROJECT"; fi
}
norm_domain() { # huruf kecil, hanya a-z 0-9 - ; tambah .surge.sh bila tanpa titik
  local d="${1,,}"; d="${d#http://}"; d="${d#https://}"; d="${d%%/*}"
  if [[ "$d" != *.* ]]; then d="$(echo "$d" | tr -c 'a-z0-9\n-' '-' | sed 's/^-*//;s/-*$//')"; d="$d.surge.sh"; fi
  echo "$d"
}
surge_ok() { have surge; }
logged_in() { surge_ok && surge whoami 2>/dev/null | grep -q '@'; }
whoami_txt() { if surge_ok; then surge whoami 2>/dev/null | grep -oEm1 '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+' || echo "(belum login)"; else echo "(surge belum terpasang)"; fi; }

header() {
  clear
  garis; tengah "SURGE MANAGER"; garis
  status_ringkas
  [ -n "$PROJECT" ] && is_build_project && kv Build "$(build_status_short)"
  garis
}

need_ready() {
  local miss=""
  surge_ok || miss="$miss\n - surge belum terpasang (menu 1)"
  [ -z "$PROJECT" ] && miss="$miss\n - folder proyek (menu 4)"
  [ -z "$DOMAIN" ] && miss="$miss\n - domain (menu 5)"
  if [ -n "$miss" ]; then echo -e "${R}Belum lengkap:${N}$miss"; return 1; fi
  [ -d "$(deploy_dir)" ] || { echo -e "${R}Folder tidak ada: $(deploy_dir)${N}"; return 1; }
  logged_in || { echo -e "${R}Belum login. Pakai menu 2.${N}"; return 1; }
  return 0
}

# ---------------------------------------------------------------- akun tersimpan (multi-akun)
# surge menyimpan login di ~/.netrc (machine surge.surge.sh). Ganti akun = menulis ulang entri itu.
# Daftar akun: ~/.surge-menu.accounts  (format: label|email|token, izin 600)
netrc_surge() { # cetak "email token" akun surge yang sedang login
  [ -f "$NETRC" ] || return 1
  awk '
    /^[[:space:]]*default/ { m=0 }
    /machine/ { m=0; for(i=1;i<=NF;i++) if($i=="machine" && $(i+1)=="surge.surge.sh") m=1 }
    m { for(i=1;i<=NF;i++){ if($i=="login") l=$(i+1); if($i=="password") p=$(i+1) } }
    END { if (l!="" && p!="") print l" "p }' "$NETRC"
}
tulis_netrc_surge() { # email token  (entri lain di ~/.netrc tidak disentuh)
  local tmp; tmp="$(mktemp)"
  if [ -f "$NETRC" ]; then
    [ -f "$NETRC.bak-surge-menu" ] || cp -p "$NETRC" "$NETRC.bak-surge-menu"
    awk '
      /^[[:space:]]*machine[[:space:]]+surge\.surge\.sh([[:space:]]|$)/ { skip=1; next }
      /^[[:space:]]*(machine|default)([[:space:]]|$)/ { skip=0 }
      !skip { print }' "$NETRC" > "$tmp"
  fi
  printf 'machine surge.surge.sh\n  login %s\n  password %s\n' "$1" "$2" >> "$tmp"
  cat "$tmp" > "$NETRC"; chmod 600 "$NETRC"; rm -f "$tmp"
}
label_dari_email() { awk -F'|' -v e="$1" '$2==e{print $1; exit}' "$ACC_FILE" 2>/dev/null; }
valid_label() { [[ "$1" =~ ^[A-Za-z0-9_-]{1,20}$ ]]; }
simpan_akun() { # label email token  (menimpa label/email yang sama)
  local tmp; tmp="$(mktemp)"
  [ -f "$ACC_FILE" ] && awk -F'|' -v l="$1" -v e="$2" '$1!=l && $2!=e' "$ACC_FILE" > "$tmp"
  printf '%s|%s|%s\n' "$1" "$2" "$3" >> "$tmp"
  cat "$tmp" > "$ACC_FILE"; chmod 600 "$ACC_FILE"; rm -f "$tmp"
}
tampil_akun() {
  if [ ! -s "$ACC_FILE" ]; then echo "  (belum ada akun tersimpan)"; return 1; fi
  local aktif i=0 lb em tk mark
  aktif="$(netrc_surge | cut -d' ' -f1)"
  while IFS='|' read -r lb em tk; do
    [ -z "$lb" ] && continue
    i=$((i+1)); mark=" "; [ "$em" = "$aktif" ] && mark="*"
    printf ' %s%s[%d]%s %s\n      %s\n' "$mark" "$C" "$i" "$N" "$lb" "$em"
  done < "$ACC_FILE"
  echo -e " ${TD}* = akun aktif${N}"
}
simpan_akun_aktif() {
  local ne em tk lb
  ne="$(netrc_surge)"
  if [ -z "$ne" ]; then echo -e "${R}Belum ada akun surge yang login (menu 2 > 1).${N}"; return 1; fi
  em="${ne% *}"; tk="${ne#* }"
  lb="$(label_dari_email "$em")"
  ask "Nama label akun" "${lb:-$(printf '%s' "${em%%@*}" | tr -c 'A-Za-z0-9_\n-' '_' | cut -c1-20)}"; lb="$REPLY"
  valid_label "$lb" || { echo -e "${R}Label tidak valid (huruf/angka/-/_, maks 20).${N}"; return 1; }
  simpan_akun "$lb" "$em" "$tk"
  echo -e "${G}Akun '$lb' ($em) tersimpan.${N}"
}
jaga_akun_aktif() { # tawarkan menyimpan akun aktif yang belum ada di daftar
  local ne em y
  ne="$(netrc_surge)"; [ -z "$ne" ] && return 0
  em="${ne% *}"
  [ -n "$(label_dari_email "$em")" ] && return 0
  echo -e "${Y}Akun aktif ($em) belum tersimpan di daftar.${N}"
  read -r -p "Simpan dulu agar tidak hilang saat ganti akun? (Y/n) " y
  [ "${y,,}" = n ] || simpan_akun_aktif
}
ganti_akun() { # ganti_akun [nomor]
  [ -s "$ACC_FILE" ] || { echo "Belum ada akun tersimpan. Login lalu simpan akun dulu."; return 1; }
  jaga_akun_aktif
  tampil_akun
  local k lb em tk
  read -r -p "Pilih akun (nomor): " k
  [[ "$k" =~ ^[0-9]+$ ]] || { echo -e "${R}Nomor tidak valid.${N}"; return 1; }
  IFS='|' read -r lb em tk <<< "$(sed -n "${k}p" "$ACC_FILE")"
  [ -n "$em" ] || { echo -e "${R}Nomor tidak ada.${N}"; return 1; }
  tulis_netrc_surge "$em" "$tk"
  refresh_info
  if [ "$AKUN_TXT" = "$em" ]; then echo -e "${G}Akun aktif: $lb ($em)${N}"
  else echo -e "${Y}Akun dialihkan, tetapi surge belum mengenalinya (token kedaluwarsa?). Login ulang di menu 2 > 1.${N}"; fi
}
hapus_akun() {
  [ -s "$ACC_FILE" ] || { echo "Belum ada akun tersimpan."; return 1; }
  tampil_akun
  local k y tmp
  read -r -p "Hapus akun nomor: " k
  [[ "$k" =~ ^[0-9]+$ ]] && [ -n "$(sed -n "${k}p" "$ACC_FILE")" ] || { echo -e "${R}Nomor tidak valid.${N}"; return 1; }
  read -r -p "Hapus dari daftar? (login surge tidak dilogout) (y/N) " y
  [ "${y,,}" = y ] || { echo "Dibatalkan."; return 0; }
  tmp="$(mktemp)"; awk -v k="$k" 'NR!=k' "$ACC_FILE" > "$tmp"; cat "$tmp" > "$ACC_FILE"; rm -f "$tmp"
  echo -e "${G}Dihapus dari daftar.${N}"
}
login_baru() {
  surge_ok || { echo -e "${R}Pasang surge dulu (menu 1).${N}"; return 1; }
  jaga_akun_aktif
  echo -e "${Y}Akun baru: masukkan email yang belum terdaftar + password pilihan Anda,"
  echo -e "akun otomatis dibuat. Akun lama: masukkan email & password yang sama.${N}"
  surge login
  if logged_in; then
    EMAIL="$(whoami_txt)"; save_conf
    echo -e "${G}Berhasil. Login sebagai $EMAIL${N}"
    local lb ne y; lb="$(label_dari_email "$EMAIL")"; ne="$(netrc_surge)"
    if [ -n "$lb" ] && [ -n "$ne" ]; then simpan_akun "$lb" "${ne% *}" "${ne#* }"   # segarkan token
    else read -r -p "Simpan akun ke daftar? (Y/n) " y; [ "${y,,}" = n ] || simpan_akun_aktif; fi
  else echo -e "${R}Login gagal / dibatalkan.${N}"; fi
  refresh_info
}

# ---------------------------------------------------------------- profil situs
# Satu profil = folder + sub-folder + domain + mode SPA + pengecualian + akun. Disimpan di ~/.surge-menu.profiles/
daftar_profil() {
  PROF_LIST=(); local f
  for f in "$PROF_DIR"/*.conf; do [ -f "$f" ] || continue; f="${f##*/}"; PROF_LIST+=("${f%.conf}"); done
}
tampil_profil() {
  daftar_profil
  if [ "${#PROF_LIST[@]}" -eq 0 ]; then echo "  (belum ada profil)"; return 1; fi
  local i p dom mark
  for i in "${!PROF_LIST[@]}"; do
    p="${PROF_LIST[$i]}"
    dom="$( . "$PROF_DIR/$p.conf" 2>/dev/null; echo "$DOMAIN" )"
    mark=" "; [ "$p" = "$PROFIL" ] && mark="*"
    printf ' %s%s[%d]%s %s\n      %s\n' "$mark" "$C" $((i+1)) "$N" "$p" "$dom"
  done
  echo -e " ${TD}* = profil aktif${N}"
}
pilih_profil() { # hasil: PICK
  daftar_profil
  [ "${#PROF_LIST[@]}" -gt 0 ] || { echo "Belum ada profil. Simpan dulu (pilihan 3)."; return 1; }
  local k; read -r -p "Nomor profil: " k
  [[ "$k" =~ ^[0-9]+$ ]] && [ "$k" -ge 1 ] && [ "$k" -le "${#PROF_LIST[@]}" ] || { echo -e "${R}Nomor tidak valid.${N}"; return 1; }
  PICK="${PROF_LIST[$((k-1))]}"
}
simpan_profil() {
  if [ -z "$PROJECT" ] || [ -z "$DOMAIN" ]; then
    echo -e "${R}Folder (menu 4) dan domain (menu 5) harus diisi dulu.${N}"; return 1
  fi
  ask "Nama profil" "${PROFIL:-${DOMAIN%%.*}}"; local nm="$REPLY" y
  valid_label "$nm" || { echo -e "${R}Nama tidak valid (huruf/angka/-/_, maks 20).${N}"; return 1; }
  if [ -f "$PROF_DIR/$nm.conf" ] && [ "$nm" != "$PROFIL" ]; then
    read -r -p "Profil '$nm' sudah ada. Timpa? (y/N) " y; [ "${y,,}" = y ] || { echo "Dibatalkan."; return 0; }
  fi
  local ne em lb v; ne="$(netrc_surge)"; em="${ne% *}"; lb=""
  [ -n "$em" ] && lb="$(label_dari_email "$em")"
  mkdir -p "$PROF_DIR"; chmod 700 "$PROF_DIR"
  { for v in PROJECT SUBDIR DOMAIN SPA EXCL; do printf '%s=%q\n' "$v" "${!v}"; done
    printf 'PROFIL_AKUN=%q\n' "$lb"; } > "$PROF_DIR/$nm.conf"
  chmod 600 "$PROF_DIR/$nm.conf"
  PROFIL="$nm"; save_conf
  echo -e "${G}Profil '$nm' tersimpan${lb:+ (akun: $lb)}.${N}"
}
muat_profil() { # nama
  [ -f "$PROF_DIR/$1.conf" ] || { echo -e "${R}Profil tidak ditemukan.${N}"; return 1; }
  PROFIL_AKUN=""
  . "$PROF_DIR/$1.conf"
  PROFIL="$1"; save_conf
  echo -e "${G}Profil aktif: $1  ->  $DOMAIN${N}"
  if [ -n "$PROFIL_AKUN" ]; then
    local row lb em tk aktif
    row="$(awk -F'|' -v l="$PROFIL_AKUN" '$1==l{print; exit}' "$ACC_FILE" 2>/dev/null)"
    if [ -z "$row" ]; then
      echo -e "${Y}Akun '$PROFIL_AKUN' milik profil ini tidak ada di daftar akun (menu 2).${N}"
    else
      IFS='|' read -r lb em tk <<< "$row"
      aktif="$(netrc_surge | cut -d' ' -f1)"
      if [ "$aktif" != "$em" ]; then
        jaga_akun_aktif
        tulis_netrc_surge "$em" "$tk"; refresh_info
        echo -e "${G}Akun dialihkan ke $lb ($em).${N}"
      fi
    fi
  fi
  [ -d "$(deploy_dir)" ] || echo -e "${Y}Peringatan: folder $(deploy_dir) tidak ditemukan.${N}"
}
hapus_profil() {
  pilih_profil || return 1
  local y; read -r -p "Hapus profil '$PICK'? (y/N) " y
  [ "${y,,}" = y ] || { echo "Dibatalkan."; return 0; }
  rm -f "$PROF_DIR/$PICK.conf"
  [ "$PICK" = "$PROFIL" ] && { PROFIL=""; save_conf; }
  echo -e "${G}Profil dihapus.${N}"
}
profil_menu() {
  local a
  while true; do
    judul_menu 3
    tampil_profil
    garis
    item 1 "Publish cepat (pilih profil)"
    item 2 "Pakai profil"
    item 3 "Simpan pengaturan saat ini"
    item 4 "Hapus profil"
    item 0 "Kembali"
    read -r -p "Pilihan: " a
    case "$a" in
      1) tampil_profil >/dev/null; pilih_profil && muat_profil "$PICK" && { echo; do_deploy; }; pause ;;
      2) pilih_profil && muat_profil "$PICK"; pause ;;
      3) simpan_profil; pause ;;
      4) hapus_profil; pause ;;
      0) return ;;
    esac
  done
}

# ---------------------------------------------------------------- pemeriksaan sebelum publish
PF_BAHAYA=(); PF_WARN=(); PF_NAMA=()
preflight() { # periksa isi $STAGE (persis yang akan dipublish)
  PF_BAHAYA=(); PF_WARN=(); PF_NAMA=()
  local f rel sz n ref p miss=0
  # 1. berkas kredensial / data sensitif menurut nama
  while IFS= read -r f; do
    PF_BAHAYA+=("Berkas sensitif: ${f#$STAGE/}"); PF_NAMA+=("$(basename "$f")")
  done < <(find "$STAGE" -type f \( -iname '.env*' -o -iname '*.pem' -o -iname '*.key' -o -iname 'id_rsa*' -o -iname 'id_ed25519*' \
      -o -iname '*.keystore' -o -iname '*.jks' -o -iname '.htpasswd' -o -iname '.npmrc' -o -iname '.netrc' \
      -o -iname 'credentials*' -o -iname 'secrets*' -o -iname '*.sqlite' -o -iname '*.sqlite3' -o -iname '*.db' -o -iname '*.sql' \) \
      ! -iname '.env.example' ! -iname '.env.sample' 2>/dev/null | head -n 20)
  if [ -d "$STAGE/.git" ]; then PF_BAHAYA+=("Folder .git (riwayat kode & kredensial)"); PF_NAMA+=(".git"); fi
  if [ -d "$STAGE/node_modules" ]; then PF_WARN+=("Folder node_modules ikut terkirim (besar)"); PF_NAMA+=("node_modules"); fi
  # 2. kunci rahasia di dalam isi file teks (< 2 MB)
  local pat='AKIA[0-9A-Z]{16}|-----BEGIN [A-Z ]*PRIVATE KEY-----|sbp_[A-Za-z0-9]{30,}|service_role|sk_live_[A-Za-z0-9]{10,}|ghp_[A-Za-z0-9]{30,}|github_pat_[A-Za-z0-9_]{30,}|xox[abprs]-[A-Za-z0-9-]{10,}'
  while IFS= read -r f; do
    PF_BAHAYA+=("Kunci rahasia terdeteksi di: ${f#$STAGE/}")
  done < <(find "$STAGE" -type f -size -2048k -print0 2>/dev/null | xargs -r -0 grep -IlE -e "$pat" 2>/dev/null | head -n 10)
  # 3. ukuran
  while IFS= read -r f; do
    sz="$(du -h "$f" 2>/dev/null | cut -f1)"; PF_WARN+=("File besar ($sz): ${f#$STAGE/}")
  done < <(find "$STAGE" -type f -size +5M 2>/dev/null | head -n 5)
  sz="$(du -sk "$STAGE" 2>/dev/null | cut -f1)"
  [ "${sz:-0}" -gt 51200 ] && PF_WARN+=("Total ukuran besar: $((sz/1024)) MB")
  n="$(find "$STAGE" -type f 2>/dev/null | wc -l)"
  [ "${n:-0}" -gt 2000 ] && PF_WARN+=("Jumlah file banyak: $n")
  # 4. tautan lokal rusak di index.html (hanya yang berekstensi file)
  if [ -f "$STAGE/index.html" ]; then
    while IFS= read -r ref; do
      case "$ref" in ''|http:*|https:*|//*|mailto:*|tel:*|data:*|'#'*|javascript:*|*'{'*|*'$'*) continue ;; esac
      p="${ref%%[?#]*}"; p="${p//%20/ }"; p="${p#./}"; p="${p#/}"
      [ -z "$p" ] && continue
      [[ "$p" == *.* ]] || continue
      if [ ! -e "$STAGE/$p" ]; then PF_WARN+=("Tautan rusak di index.html: $p"); miss=$((miss+1)); [ "$miss" -ge 5 ] && break; fi
    done < <(grep -oE "(src|href)=[\"'][^\"']+" "$STAGE/index.html" 2>/dev/null | sed -E "s/^(src|href)=[\"']//" | sort -u)
  fi
}
tampil_preflight() {
  echo -e "${B}Pemeriksaan sebelum publish${N}"
  if [ "${#PF_BAHAYA[@]}" -eq 0 ] && [ "${#PF_WARN[@]}" -eq 0 ]; then
    echo -e "  ${G}[OK]${N} tidak ada masalah ditemukan"; return
  fi
  local m
  for m in "${PF_BAHAYA[@]}"; do echo -e "  ${R}[!]${N} $m"; done
  for m in "${PF_WARN[@]}";   do echo -e "  ${Y}[~]${N} $m"; done
}

# ---------------------------------------------------------------- 1. install
install_all() {
  echo -e "${B}Memasang kebutuhan (Ctrl+C untuk berhenti kapan saja)${N}"
  echo -e "${Y}Normal memakan 3-10 menit di HP. Selama ada tulisan bergerak, tidak macet.${N}"; echo

  echo -e "${B}[1/4] Cek koneksi internet${N}"
  if have curl && ! curl -s -o /dev/null --max-time 10 https://registry.npmjs.org; then
    echo -e "${R}Tidak bisa menjangkau internet/npm. Periksa sinyal atau VPN, lalu ulangi.${N}"; return 1
  fi
  echo "OK"

  echo -e "${B}[2/4] Memperbarui daftar paket Termux${N}"
  if ! DEBIAN_FRONTEND=noninteractive run_to 600 pkg update "${PKGOPT[@]}"; then
    echo -e "${Y}pkg update gagal/timeout. Bila terus begini jalankan: termux-change-repo (pilih mirror terdekat).${N}"
    read -r -p "Lanjut tetap memasang? (y/N) " y; [ "${y,,}" = y ] || return 1
  fi

  echo -e "${B}[3/4] Memasang nodejs, curl, tar${N}"
  need node nodejs || { echo -e "${R}nodejs gagal terpasang.${N}"; return 1; }
  need curl curl; need tar tar
  echo "node: $(node -v 2>/dev/null)  npm: $(npm -v 2>/dev/null)"

  echo -e "${B}[4/4] Memasang surge${N}"
  if surge_ok; then echo -e "${G}surge sudah terpasang: $(surge --version 2>/dev/null)${N}"
  else
    local try
    for try in 1 2; do
      echo "Percobaan $try/2 (npm, bisa 1-5 menit)..."
      run_to 600 npm install -g surge --no-audit --no-fund --loglevel=http
      surge_ok && break
      echo -e "${Y}Belum berhasil.${N}"
    done
    if surge_ok; then echo -e "${G}surge terpasang: $(surge --version 2>/dev/null)${N}"
    else echo -e "${R}Gagal memasang surge. Lihat pesan error di atas (jaringan? ruang penyimpanan penuh?), lalu ulangi menu 1.${N}"; return 1; fi
  fi
  [ -d /storage/emulated/0 ] || [ -d /sdcard ] || { have termux-setup-storage && { echo "Meminta akses penyimpanan..."; termux-setup-storage; }; }
  echo -e "\n${G}Selesai. Lanjut ke menu 2 (login/daftar).${N}"
}
update_surge() { surge_ok || { echo "Pasang dulu (menu 1)."; return; }; run_to 300 npm update -g surge --no-audit --no-fund; echo "Versi: $(surge --version 2>/dev/null)"; }

# ---------------------------------------------------------------- 2. akun
account_menu() {
  local a
  while true; do
    judul_menu 2
    tampil_akun
    garis
    item 1 "Login / daftar akun baru"
    item 2 "Ganti akun"
    item 3 "Simpan akun aktif ke daftar"
    item 4 "Hapus dari daftar"
    item 5 "Logout"
    item 6 "Tampilkan token"
    item 0 "Kembali"
    read -r -p "Pilihan: " a
    case "$a" in
      1) login_baru; pause ;;
      2) ganti_akun; pause ;;
      3) simpan_akun_aktif; pause ;;
      4) hapus_akun; pause ;;
      5) surge_ok && surge logout; refresh_info; pause ;;
      6) surge_ok && { echo -e "${Y}Token = kunci akses akun. Jangan dibagikan.${N}"; surge token; }; pause ;;
      0) return ;;
    esac
  done
}

# ---------------------------------------------------------------- 3. pilih direktori
build_roots() {
  RP=(); RL=(); local d x
  if [ -d /storage/emulated/0 ]; then RP+=("/storage/emulated/0"); RL+=("Penyimpanan Internal")
  elif [ -d /sdcard ]; then RP+=("/sdcard"); RL+=("Penyimpanan Internal"); fi
  for d in /storage/*-* "$HOME"/storage/external-*; do
    [ -e "$d" ] || continue
    x="$(readlink -f "$d" 2>/dev/null)"; [ -d "$x" ] || continue
    case " ${RP[*]} " in *" $x "*) continue ;; esac
    RP+=("$x"); RL+=("SD Card ($(basename "$x"))")
  done
  RP+=("$HOME"); RL+=("Home Termux")
}
detect_subdir() { # cari folder hasil build bila index.html tidak ada di akar
  SUBDIR=""
  [ -f "$PROJECT/index.html" ] && return
  local s
  for s in dist build public www out docs; do
    [ -f "$PROJECT/$s/index.html" ] && { SUBDIR="$s"; echo -e "${G}Terdeteksi folder hasil build: $s/${N}"; sleep 1; return; }
  done
}
pick_dir() {
  [ -d /storage/emulated/0 ] || [ -d /sdcard ] || { have termux-setup-storage && { echo "Menjalankan termux-setup-storage..."; termux-setup-storage; sleep 3; }; }
  local cur="" page=0 per=30 i d a p
  while true; do
    clear
    garis; tengah "4. Folder Proyek"; garis
    if [ -z "$cur" ]; then
      build_roots
      petunjuk "$(teks_menu 4)"
      garis
      for ((i=0; i<${#RP[@]}; i++)); do printf "  %s[%d]%s %s\n      %s\n" "$C" $((i+1)) "$N" "${RL[$i]}" "${RP[$i]}"; done
      garis
      keys "angka=buka" "g=path manual" "n=batal"
      read -r -p "Pilihan: " a
      case "${a,,}" in
        n) return ;;
        g) read -r -p "Path: " p; p="${p/#\~/$HOME}"; [ -d "$p" ] && { cur="$(cd "$p" && pwd)"; page=0; } || { echo "Tidak ada folder itu"; sleep 1; } ;;
        ''|*[!0-9]*) ;;
        *) if [ "$a" -ge 1 ] && [ "$a" -le "${#RP[@]}" ]; then cur="${RP[$((a-1))]}"; page=0; fi ;;
      esac
      continue
    fi
    echo -e "Sekarang: ${B}$cur${N}"
    local files hint=""; files=$(find "$cur" -maxdepth 1 -type f 2>/dev/null | wc -l)
    [ -f "$cur/index.html" ] && hint="${G}  <- ada index.html (siap publish)${N}"
    echo -e "($files file di sini)$hint"
    garis
    local dirs=()
    while IFS= read -r d; do dirs+=("$d"); done < <(find "$cur" -mindepth 1 -maxdepth 1 -type d ! -name '.*' 2>/dev/null | sort)
    local total=${#dirs[@]} start=$((page*per))
    [ "$total" -eq 0 ] && echo "(tidak ada sub-folder)"
    for ((i=start; i<total && i<start+per; i++)); do printf "  %s[%d]%s %s/\n" "$C" $((i+1)) "$N" "$(basename "${dirs[$i]}")"; done
    [ "$total" -gt $((start+per)) ] && item + "halaman berikutnya"
    [ "$page" -gt 0 ] && item - "halaman sebelumnya"
    garis
    keys "angka=masuk" "y=pilih ini" "b=kembali" "n=batal"
    keys "s=penyimpanan" "h=home" "g=path manual"
    read -r -p "Pilihan: " a
    case "${a,,}" in
      y) PROJECT="$cur"; detect_subdir; save_conf; echo -e "${G}Proyek: $(deploy_dir)${N}"; sleep 1; return ;;
      n) return ;;
      b) build_roots; local top=0; for p in "${RP[@]}"; do [ "$p" = "$cur" ] && top=1; done
         if [ "$top" = 1 ] || [ "$cur" = "/" ]; then cur=""; else cur="$(dirname "$cur")"; fi; page=0 ;;
      s) cur=""; page=0 ;;
      h) cur="$HOME"; page=0 ;;
      g) read -r -p "Path: " p; p="${p/#\~/$HOME}"; [ -d "$p" ] && { cur="$(cd "$p" && pwd)"; page=0; } || { echo "Tidak ada folder itu"; sleep 1; } ;;
      +) [ "$total" -gt $((start+per)) ] && page=$((page+1)) ;;
      -) [ "$page" -gt 0 ] && page=$((page-1)) ;;
      ''|*[!0-9]*) ;;
      *) if [ "$a" -ge 1 ] && [ "$a" -le "$total" ]; then cur="${dirs[$((a-1))]}"; page=0; fi ;;
    esac
  done
}

# ---------------------------------------------------------------- 4. pengaturan situs
site_menu() {
  while true; do
    judul_menu 5
    item 1 "Domain: ${DOMAIN:-(kosong)}"
    item 2 "Buat domain acak"
    item 3 "Sub-folder: ${SUBDIR:-(akar proyek)}"
    item 4 "Mode SPA: $([ "$SPA" = 1 ] && echo aktif || echo mati)"
    item 5 "Buat index.html contoh"
    item 6 "Riwayat domain"
    item 7 "File yang dikecualikan"
    item 0 "Kembali"
    read -r -p "Pilihan: " a
    case "$a" in
      1) echo "Contoh: tokosaya  ->  tokosaya.surge.sh   (atau domain sendiri: www.contoh.com)"
         ask "Nama domain" "$DOMAIN"; [ -n "$REPLY" ] && { DOMAIN="$(norm_domain "$REPLY")"; save_conf; echo -e "${G}Domain: $DOMAIN${N}"; sleep 1; } ;;
      2) DOMAIN="situs-$(tr -dc 'a-z0-9' </dev/urandom | head -c 8).surge.sh"; save_conf; echo -e "${G}Domain: $DOMAIN${N}"; sleep 1 ;;
      3) [ -z "$PROJECT" ] && { echo "Pilih folder dulu (menu 4)."; sleep 1; continue; }
         ask "Sub-folder relatif (kosong = akar)" "$SUBDIR"; SUBDIR="${REPLY#/}"; SUBDIR="${SUBDIR%/}"
         [ "$REPLY" = "-" ] && SUBDIR=""; save_conf ;;
      4) [ "$SPA" = 1 ] && SPA=0 || SPA=1; save_conf ;;
      5) make_sample ;;
      6) history_menu; pause ;;
      7) excl_menu ;;
      0) return ;;
    esac
  done
}
make_sample() {
  [ -z "$PROJECT" ] && { echo "Pilih folder dulu."; sleep 1; return; }
  local f; f="$(deploy_dir)/index.html"
  [ -f "$f" ] && { echo "index.html sudah ada."; sleep 1; return; }
  cat > "$f" <<'HTML'
<!doctype html>
<html lang="id"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Situs Saya</title>
<style>body{font-family:system-ui,sans-serif;display:grid;place-items:center;min-height:100vh;margin:0;background:#0f172a;color:#e2e8f0}
main{text-align:center;padding:24px}h1{margin:0 0 8px}</style></head>
<body><main><h1>Situs sudah online 🎉</h1><p>Diterbitkan dari Termux lewat surge.sh</p></main></body></html>
HTML
  echo -e "${G}Dibuat: $f${N}"; sleep 1
}

# ---------------------------------------------------------------- 13. build CSS (Tailwind)
# Untuk proyek yang punya package.json dengan skrip "build:css" (mis. aplikasi Kas Perum).
# Build dijalankan di salinan kerja di Home Termux, BUKAN di penyimpanan HP: penyimpanan
# internal/SD tidak mendukung symlink sehingga "npm install" di sana sering gagal.
# Hasil (css/app.css) disalin balik ke folder proyek. node_modules disimpan di salinan kerja,
# jadi pemasangan hanya lama pada build pertama.
BUILD_HOME="$HOME/.surge-build"
is_build_project() { local s; s="$(deploy_dir)"; [ -f "$s/package.json" ] && grep -q '"build:css"' "$s/package.json" 2>/dev/null; }
build_work() { echo "$BUILD_HOME/$(basename "$(deploy_dir)" | tr -c 'A-Za-z0-9._\n-' '_')"; }
css_stale() { # true bila css/app.css belum ada atau lebih lama dari kode yang memakainya
  local s out; s="$(deploy_dir)"; out="$s/css/app.css"
  [ -s "$out" ] || return 0
  [ -n "$(find "$s/index.html" "$s/js" "$s/src" "$s/tailwind.config.js" -type f -newer "$out" -print -quit 2>/dev/null)" ]
}
build_status_short() {
  local s out; s="$(deploy_dir)"; out="$s/css/app.css"
  if [ ! -s "$out" ]; then echo -e "${Y}css/app.css belum dibangun (menu 9)${N}"
  elif css_stale; then echo -e "${Y}css/app.css usang, perlu build ulang (menu 9)${N}"
  else echo -e "${G}css/app.css terbaru ($(( $(wc -c < "$out") / 1024 )) KB)${N}"; fi
}
uses_cdn() { grep -q 'cdn.tailwindcss.com' "$(deploy_dir)/index.html" 2>/dev/null; }

check_css_classes() { # kelas di src/input.css yang tidak ikut ke hasil build (nama dibentuk dinamis, tidak terbaca pemindai)
  local s c; s="$(deploy_dir)"; MISSING=()
  [ -f "$s/src/input.css" ] && [ -s "$s/css/app.css" ] || return 0
  for c in $(grep -oE '^[[:space:]]*\.[A-Za-z0-9_-]+[[:space:]]*\{' "$s/src/input.css" | tr -d ' \t.{' | sort -u); do
    grep -qE "\.${c}([^A-Za-z0-9_-])" "$s/css/app.css" || MISSING+=("$c")
  done
}

build_css() { # build_css [retry]
  [ -n "$PROJECT" ] || { echo -e "${R}Pilih folder proyek dulu (menu 4).${N}"; return 1; }
  local src W out sum sz; src="$(deploy_dir)"; W="$(build_work)"; out="$src/css/app.css"
  [ -d "$src" ] || { echo -e "${R}Folder tidak ada: $src${N}"; return 1; }
  is_build_project || { echo -e "${R}Bukan proyek build: package.json dengan skrip \"build:css\" tidak ada di $src${N}"; return 1; }
  [ -f "$src/src/input.css" ] && [ -f "$src/tailwind.config.js" ] || { echo -e "${R}src/input.css atau tailwind.config.js tidak ada di $src${N}"; return 1; }
  need node nodejs || { echo -e "${R}nodejs belum terpasang (menu 1).${N}"; return 1; }
  need tar tar

  echo -e "${B}[1/4] Menyalin proyek ke ruang kerja${N}  ($W)"
  mkdir -p "$W" || { echo -e "${R}Tidak bisa membuat $W${N}"; return 1; }
  find "$W" -mindepth 1 -maxdepth 1 ! -name node_modules ! -name .pkg.md5 -exec rm -rf {} +
  tar -C "$src" --exclude=./node_modules --exclude=./css --exclude=./.git -cf - . | tar -C "$W" -xf - \
    || { echo -e "${R}Gagal menyalin proyek.${N}"; return 1; }

  echo -e "${B}[2/4] Dependensi (tailwindcss)${N}"
  sum="$(md5sum "$W/package.json" 2>/dev/null | cut -d' ' -f1)"
  if [ ! -x "$W/node_modules/.bin/tailwindcss" ] || [ "$sum" != "$(cat "$W/.pkg.md5" 2>/dev/null)" ]; then
    echo -e "${Y}Memasang tailwindcss (pertama kali 1-5 menit, berikutnya dilewati).${N}"
    ( cd "$W" && run_to 900 npm install --no-audit --no-fund --loglevel=http )
    [ -x "$W/node_modules/.bin/tailwindcss" ] || { echo -e "${R}npm install gagal. Periksa sinyal/penyimpanan lalu ulangi.${N}"; return 1; }
    printf '%s' "$sum" > "$W/.pkg.md5"
  else
    echo "Sudah terpasang."
  fi

  echo -e "${B}[3/4] Membangun CSS${N}"
  ( cd "$W" && mkdir -p css && rm -f css/app.css && run_to 300 npm run build:css )
  [ -s "$W/css/app.css" ] || { echo -e "${R}Build gagal: css/app.css tidak terbentuk. Lihat pesan di atas.${N}"; return 1; }

  echo -e "${B}[4/4] Menyimpan hasil${N}"
  mkdir -p "$src/css" && cp "$W/css/app.css" "$out" || { echo -e "${R}Gagal menyimpan ke $out${N}"; return 1; }
  sz=$(wc -c < "$out")
  echo -e "${G}Selesai: css/app.css ($((sz / 1024)) KB)${N}"
  [ "$sz" -lt 2000 ] && echo -e "${Y}Ukuran sangat kecil. Periksa 'content' di tailwind.config.js.${N}"

  check_css_classes
  if [ ${#MISSING[@]} -gt 0 ]; then
    echo -e "${Y}Kelas ini ada di src/input.css tetapi TIDAK ikut di hasil build (tampilan bisa polos):${N}"
    echo "  ${MISSING[*]}"
    if [ "$1" != retry ] && ! grep -q 'safelist' "$src/tailwind.config.js"; then
      read -r -p "Tambahkan ke safelist di tailwind.config.js lalu build ulang? (Y/n) " y
      if [ "${y,,}" != n ]; then
        local list; list="$(printf "'%s'," "${MISSING[@]}")"
        sed -i "0,/module.exports = {/s//module.exports = {\n  safelist: [${list%,}],/" "$src/tailwind.config.js"
        if grep -q 'safelist' "$src/tailwind.config.js"; then build_css retry; return $?
        else echo -e "${Y}Tidak bisa diubah otomatis. Tambahkan manual di tailwind.config.js: safelist: [${list%,}],${N}"; fi
      fi
    fi
  fi
  uses_cdn && echo -e "${Y}Catatan: index.html masih memakai Tailwind CDN, hasil build belum terpakai. Pakai menu 9 > 2.${N}"
  return 0
}

apply_css() { # ganti Tailwind CDN di index.html dengan css/app.css, daftarkan di sw.js
  local s f tmp bk; s="$(deploy_dir)"; f="$s/index.html"
  [ -s "$s/css/app.css" ] || { echo -e "${R}css/app.css belum ada. Build dulu (menu 9 > 1).${N}"; return 1; }
  [ -f "$f" ] || { echo -e "${R}index.html tidak ada di $s${N}"; return 1; }
  if uses_cdn; then
    bk="$BUILD_HOME/backup"; mkdir -p "$bk"; cp "$f" "$bk/index.html.$(date +%Y%m%d-%H%M%S)"
    tmp="$(mktemp)"
    awk '
      { line = $0
        if (held != "") {                       # baris <script> kosong yang tertahan: cek isi berikutnya
          if (line ~ /tailwind\.config/) { skip = "script"; held = ""; next }
          print held; held = ""
        }
        if (skip == "script") { if (line ~ /<\/script>/) skip = ""; next }
        if (skip == "style")  { if (line ~ /<\/style>/)  skip = ""; next }
        if (line ~ /cdn\.tailwindcss\.com/) { sub(/<script[^>]*><\/script>/, "<link rel=\"stylesheet\" href=\"css/app.css\">", line); print line; next }
        if (line ~ /<style type="text\/tailwindcss">/) { if (line !~ /<\/style>/) skip = "style"; next }
        if (line ~ /^[ \t]*<script>[ \t]*$/) { held = line; next }
        print line }
      END { if (held != "") print held }' "$f" > "$tmp"
    if grep -q 'css/app.css' "$tmp" && ! grep -q 'cdn.tailwindcss.com\|tailwind\.config\|text/tailwindcss' "$tmp"; then
      cp "$tmp" "$f"; echo -e "${G}index.html sekarang memakai css/app.css (cadangan lama: $bk)${N}"
    else
      echo -e "${R}Struktur index.html tidak dikenali, tidak diubah. Ganti manual: hapus 3 bagian Tailwind CDN, tambahkan <link rel=\"stylesheet\" href=\"css/app.css\">.${N}"
    fi
    rm -f "$tmp"
  else
    echo "index.html sudah tidak memakai Tailwind CDN."
  fi
  if [ -f "$s/sw.js" ] && ! grep -q 'css/app.css' "$s/sw.js"; then
    sed -i '0,/"index.html",/s//"index.html", "css\/app.css",/' "$s/sw.js"
    if grep -q 'css/app.css' "$s/sw.js"; then echo -e "${G}sw.js: css/app.css ditambahkan ke cache${N}"
    else echo -e "${Y}sw.js: tambahkan \"css/app.css\" ke daftar INTI secara manual.${N}"; fi
  fi
}

build_menu() {
  while true; do
    judul_menu 9
    if is_build_project; then
      kv Status "$(build_status_short)"
      uses_cdn && kv Index "${Y}masih Tailwind CDN${N}" || kv Index "memakai css/app.css"
      kv Kerja "$(pendek "$(build_work)")"
    else
      echo -e "${Y}Folder ini bukan proyek build (butuh package.json dengan skrip \"build:css\").${N}"
    fi
    garis
    item 1 "Build CSS sekarang"
    item 2 "Terapkan ke index.html + sw.js"
    item 3 "Pasang ulang dependensi"
    item 0 "Kembali"
    read -r -p "Pilihan: " a
    case "$a" in
      1) build_css; pause ;;
      2) apply_css; pause ;;
      3) rm -rf "$(build_work)" && echo "Ruang kerja dihapus. Build berikutnya memasang ulang tailwindcss."; pause ;;
      0) return ;;
    esac
  done
}

# ---------------------------------------------------------------- 5/6. deploy
stage_site() { # salin ke folder sementara (tanpa file yang dikecualikan), tambah 200.html / CNAME
  local src; src="$(deploy_dir)"
  STAGE="$(mktemp -d "${TMPDIR:-$PREFIX/tmp}/surge.XXXXXX")"
  local ex=() e; for e in $EXCL; do ex+=("--exclude=$e"); done
  tar -C "$src" "${ex[@]}" -cf - . | tar -C "$STAGE" -xf -
  [ "$SPA" = 1 ] && [ -f "$STAGE/index.html" ] && [ ! -f "$STAGE/200.html" ] && cp "$STAGE/index.html" "$STAGE/200.html"
  [ ! -f "$STAGE/404.html" ] && [ -f "$STAGE/index.html" ] && [ "$SPA" != 1 ] && cp "$STAGE/index.html" "$STAGE/404.html"
  # proyek build: file pembangun & skema SQL tidak ikut dipublish (SQL membuka struktur database ke publik)
  if [ -f "$STAGE/package.json" ] && grep -q '"build:css"' "$STAGE/package.json"; then
    rm -rf "$STAGE/src" "$STAGE/package.json" "$STAGE/package-lock.json" "$STAGE/tailwind.config.js" "$STAGE/postcss.config.js"
    find "$STAGE" -maxdepth 1 -type f -name '*.sql' -delete
  fi
  printf '%s\n' "$DOMAIN" > "$STAGE/CNAME"
}
do_deploy() { # do_deploy [dry]
  need_ready || return 1
  need curl curl; need tar tar
  local src; src="$(deploy_dir)"
  if [ ! -f "$src/index.html" ]; then
    echo -e "${Y}Peringatan: tidak ada index.html di $src${N}"
    read -r -p "Tetap lanjut? (y/N) " y; [ "${y,,}" = y ] || { echo "Dibatalkan."; return 1; }
  fi
  if is_build_project; then
    if [ -z "$1" ] && css_stale; then
      echo -e "${Y}css/app.css belum dibangun atau lebih lama dari kode proyek.${N}"
      read -r -p "Build CSS dulu? (Y/n) " y
      if [ "${y,,}" != n ]; then
        build_css || { read -r -p "Build gagal. Tetap publish? (y/N) " y; [ "${y,,}" = y ] || return 1; }
      fi
    fi
    if grep -q 'css/app.css' "$src/index.html" 2>/dev/null && [ ! -s "$src/css/app.css" ]; then
      echo -e "${R}index.html memakai css/app.css tetapi file itu belum ada. Situs akan tampil polos. Build dulu (menu 9).${N}"
      [ -n "$1" ] || return 1
    fi
  fi
  stage_site
  preflight; tampil_preflight
  if [ -z "$1" ] && [ "${#PF_NAMA[@]}" -gt 0 ]; then
    read -r -p "Kecualikan item bernama itu dari publish? (Y/n) " y
    if [ "${y,,}" != n ]; then
      local nm
      for nm in "${PF_NAMA[@]}"; do case " $EXCL " in *" $nm "*) ;; *) EXCL="$EXCL $nm" ;; esac; done
      EXCL="${EXCL# }"; save_conf
      rm -rf "$STAGE"; stage_site; echo; preflight; tampil_preflight
    fi
  fi
  if [ -z "$1" ] && [ "${#PF_BAHAYA[@]}" -gt 0 ]; then
    echo -e "${R}Masih ada temuan berbahaya (data rahasia akan menjadi publik).${N}"
    read -r -p "Ketik LANJUT untuk tetap publish: " y
    [ "$y" = LANJUT ] || { echo "Dibatalkan."; rm -rf "$STAGE"; return 1; }
  fi
  echo
  local n sz; n=$(find "$STAGE" -type f | wc -l); sz=$(du -sh "$STAGE" 2>/dev/null | cut -f1)
  echo -e "${B}Akan dipublish:${N} $n file, $sz  ->  ${C}https://$DOMAIN${N}"
  find "$STAGE" -type f | head -n 20 | sed "s|$STAGE/|  |"
  [ "$n" -gt 20 ] && echo "  ... dan $((n-20)) lainnya"
  if [ -n "$1" ]; then rm -rf "$STAGE"; return 0; fi
  read -r -p "Publish sekarang? (Y/n) " y
  [ "${y,,}" = n ] && { echo "Dibatalkan."; rm -rf "$STAGE"; return 1; }
  local log; log="$(mktemp)"
  surge "$STAGE" "$DOMAIN" 2>&1 | tee "$log"
  local rc=${PIPESTATUS[0]}
  rm -rf "$STAGE"
  if [ "$rc" -eq 0 ] && grep -qi 'Success' "$log"; then
    echo -e "${G}Berhasil dipublish!${N}"
    HIST="$(printf '%s\n%s' "$DOMAIN" "$HIST" | awk 'NF && !s[$0]++' | head -n 10)"; save_conf
    verify_live
    rm -f "$log"; return 0
  fi
  if grep -qi 'permission\|not authorized\|taken' "$log"; then
    echo -e "${R}Domain $DOMAIN sudah dipakai akun lain. Ganti nama di menu 5.${N}"
  elif grep -qi 'login\|auth' "$log"; then
    echo -e "${R}Masalah login. Coba menu 2 > login ulang.${N}"
  else echo -e "${R}Publish gagal. Periksa pesan di atas.${N}"; fi
  rm -f "$log"; return 1
}
verify_live() {
  echo "Mengecek situs..."
  local t=0 code
  while [ $t -lt 6 ]; do
    code=$(curl -s -o /dev/null -w '%{http_code}' --max-time 10 "https://$DOMAIN")
    [ "$code" = 200 ] && { echo -e "${G}Online (HTTP 200): https://$DOMAIN${N}"; offer_open; return 0; }
    sleep 3; t=$((t+1))
  done
  echo -e "${Y}Belum merespons (HTTP ${code:-?}). Tunggu sebentar lalu buka: https://$DOMAIN${N}"
  offer_open
}
offer_open() { have termux-open-url && { read -r -p "Buka di browser? (y/N) " y; [ "${y,,}" = y ] && termux-open-url "https://$DOMAIN"; }; }

# ---------------------------------------------------------------- kelola
list_sites() { surge_ok || { echo "Pasang surge dulu."; return; }; logged_in || { echo "Login dulu."; return; }; surge list; }
teardown_site() {
  surge_ok && logged_in || { echo "Login dulu (menu 2)."; return; }
  ask "Domain yang dihapus" "$DOMAIN"; local d; d="$(norm_domain "$REPLY")"
  read -r -p "Hapus $d dari surge.sh? Tidak bisa dibatalkan (ketik HAPUS): " k
  [ "$k" = HAPUS ] && surge teardown "$d" || echo "Dibatalkan."
}
history_menu() {
  judul_sub "Riwayat Domain" "Domain yang pernah dipublish. Pilih nomor untuk dijadikan domain aktif."
  [ -z "$HIST" ] && { echo "(belum ada)"; return; }
  local hi=0 hd; for hd in $HIST; do hi=$((hi+1)); item "$hi" "$hd"; done
  read -r -p "Pilih nomor untuk jadikan domain aktif (Enter=lewati): " k
  [[ "$k" =~ ^[0-9]+$ ]] && { DOMAIN="$(echo "$HIST" | sed -n "${k}p")"; [ -n "$DOMAIN" ] && { save_conf; echo "Domain aktif: $DOMAIN"; }; }
}
excl_menu() {
  while true; do
    judul_sub "Pengecualian File" "Atur file/folder yang TIDAK ikut dipublish (mis. .git, node_modules, .env, *.apk)."
    local i=0 e; for e in $EXCL; do i=$((i+1)); item "$i" "$e"; done
    [ "$i" -eq 0 ] && echo "  (kosong)"
    garis
    item a "Tambah pola"
    item d "Hapus nomor"
    item r "Reset bawaan"
    item 0 "Kembali"
    read -r -p "Pilihan: " a
    case "$a" in
      a) read -r -p "Pola (contoh *.bak atau folder): " p; [ -n "$p" ] && EXCL="$EXCL $p"; save_conf ;;
      d) read -r -p "Nomor: " k; local n=0 new=""; for e in $EXCL; do n=$((n+1)); [ "$n" != "$k" ] && new="$new $e"; done; EXCL="${new# }"; save_conf ;;
      r) EXCL=".git .gradle node_modules *.apk *.log .env"; save_conf ;;
      0) return ;;
    esac
  done
}

# ---------------------------------------------------------------- sekali jalan
one_shot() {
  echo -e "${B}Panduan sekali jalan: install -> login -> folder -> domain -> publish${N}"
  surge_ok || install_all
  surge_ok || return 1
  if ! logged_in; then echo -e "${Y}Belum login/daftar:${N}"; surge login; logged_in || { echo -e "${R}Login gagal.${N}"; return 1; }; EMAIL="$(whoami_txt)"; save_conf; fi
  [ -z "$PROJECT" ] && pick_dir
  [ -z "$PROJECT" ] && { echo "Folder belum dipilih."; return 1; }
  [ -z "$DOMAIN" ] && site_menu
  [ -z "$DOMAIN" ] && { echo "Domain belum diatur."; return 1; }
  [ -f "$(deploy_dir)/index.html" ] || { read -r -p "Tidak ada index.html. Buat contoh? (Y/n) " y; [ "${y,,}" = n ] || make_sample; }
  do_deploy
}

# ---------------------------------------------------------------- menu utama
menu_install() {
  judul_menu 1
  if surge_ok; then
    echo -e "${G}surge sudah terpasang: ${SURGE_V:-?}${N}  (node ${NODE_V:--})"
    read -r -p "Update ke versi terbaru? (y/N) " y
    [ "${y,,}" = y ] && update_surge
  else
    install_all
  fi
  refresh_info; pause
}

manage_menu() {
  local a
  while true; do
    judul_menu 8
    item 1 "Daftar situs saya"
    item 2 "Hapus situs"
    item 0 "Kembali"
    read -r -p "Pilihan: " a
    case "$a" in
      1) list_sites; pause ;;
      2) teardown_site; pause ;;
      0) return ;;
    esac
  done
}

refresh_info
while true; do
  header
  kategori "SETUP"
  item 1 "Install & Update"
  item 2 "Akun surge.sh"
  kategori "PROYEK"
  item 3 "Profil Situs"
  item 4 "Folder Proyek"
  item 5 "Pengaturan Situs"
  kategori "PUBLISH"
  item 6 "Publish ke surge.sh"
  item 7 "Sekali Jalan (pemandu)"
  kategori "LAINNYA"
  item 8 "Kelola Situs"
  item 9 "Build CSS (Tailwind)"
  item 0 "Keluar"
  garis
  keys "angka=pilih" "?N=cara pakai"
  read -r -p "Pilih menu: " m || { echo; exit 0; }
  if [[ "$m" =~ ^\?([0-9]+)$ ]]; then
    if [ -n "$(nama_menu "${BASH_REMATCH[1]}")" ]; then judul_menu "${BASH_REMATCH[1]}"
    else echo -e "${R}Menu tidak ada.${N}"; fi
    pause; continue
  fi
  case "$m" in
    1) menu_install ;;
    2) account_menu ;;
    3) profil_menu ;;
    4) pick_dir ;;
    5) site_menu ;;
    6) judul_menu 6; do_deploy; pause ;;
    7) judul_menu 7; one_shot; refresh_info; pause ;;
    8) manage_menu ;;
    9) build_menu ;;
    0|q) exit 0 ;;
  esac
done
