#!/data/data/com.termux/files/usr/bin/bash
# Menu Termux: Google Apps Script CLI (clasp) + Auto-Inject URL API ke index.html -> Siap Surge.sh
# Jalankan: bash clasp.sh      (pengaturan tersimpan di ~/.clasp-menu.conf)

CONF="$HOME/.clasp-menu.conf"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT=""; SCRIPT_ID=""; DEPLOY_ID=""; WEBAPP_URL=""; WEB_DIR=""; HIST=""
[ -f "$CONF" ] && . "$CONF"

B=$'\e[1m'; G=$'\e[32m'; R=$'\e[31m'; Y=$'\e[33m'; C=$'\e[36m'; N=$'\e[0m'

save_conf() {
  { for v in PROJECT SCRIPT_ID DEPLOY_ID WEBAPP_URL WEB_DIR HIST; do printf '%s=%q\n' "$v" "${!v}"; done; } > "$CONF"
  chmod 600 "$CONF"
}
pause() { echo; read -r -p "Tekan Enter untuk lanjut..." _; }
ask() { local d="$2" a
  if [ -n "$d" ]; then read -r -p "$1 [$d]: " a; REPLY="${a:-$d}"; else read -r -p "$1: " REPLY; fi; }
have() { command -v "$1" >/dev/null 2>&1; }
PKGOPT=(-y -o Dpkg::Options::=--force-confnew -o Dpkg::Options::=--force-confold)
run_to() { local t="$1"; shift; if have timeout; then timeout "$t" "$@"; else "$@"; fi; }
need() { have "$1" && return 0
  echo -e "${C}Memasang $1 (progres tampil di bawah)...${N}"
  DEBIAN_FRONTEND=noninteractive run_to 900 pkg install "${PKGOPT[@]}" "$2"
  local rc=$?
  [ $rc -eq 124 ] && echo -e "${R}Timeout 15 menit saat memasang $2. Cek sinyal atau ganti mirror: termux-change-repo${N}"
  have "$1"; }

# ---------------------------------------------------------------- helper
clasp_ok() { have clasp; }
logged_in() { clasp_ok && { [ -f "$HOME/.clasprc.json" ] || { [ -n "$PROJECT" ] && [ -f "$PROJECT/.clasprc.json" ]; }; }; }
status_login_txt() {
  if ! clasp_ok; then echo "${R}(clasp belum terpasang)${N}"
  elif logged_in; then echo "${G}Terhubung${N}"
  else echo "${Y}(belum login)${N}"; fi
}
read_script_id_from_dir() {
  local dir="${1:-$PROJECT}"
  if [ -f "$dir/.clasp.json" ]; then
    sed -n 's/.*"scriptId"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$dir/.clasp.json" | head -n1
  fi
}

write_webapp_manifest() {
  cat > "$PROJECT/appsscript.json" <<'JSON'
{
  "timeZone": "Asia/Jakarta",
  "dependencies": {},
  "exceptionLogging": "STACKDRIVER",
  "runtimeVersion": "V8",
  "webapp": {
    "executeAs": "USER_DEPLOYING",
    "access": "ANYONE_ANONYMOUS"
  }
}
JSON
}

prepare_project_files() {
  # 1. Pastikan appsscript.json punya izin WebApp ANYONE_ANONYMOUS (termasuk jika baru dibuat clasp create/clone)
  if [ ! -f "$PROJECT/appsscript.json" ] || ! grep -q '"ANYONE_ANONYMOUS"' "$PROJECT/appsscript.json" 2>/dev/null; then
    write_webapp_manifest
    echo -e "${G}Manifest appsscript.json disetel (Asia/Jakarta + Akses Publik WebApp).${N}"
  fi

  # 2. Cegah duplikasi fungsi jika ada Code.gs sekaligus Kode.js / Code.js bawaan kosong
  if [ -f "$PROJECT/Code.gs" ]; then
    local dup
    for dup in "$PROJECT/Code.js" "$PROJECT/Kode.js"; do
      if [ -f "$dup" ]; then
        if grep -q 'myFunction' "$dup" && [ "$(wc -l < "$dup")" -lt 10 ]; then
          rm -f "$dup"
          echo -e "${Y}Menghapus file kosong bawaan $(basename "$dup") agar tidak bentrok dengan Code.gs.${N}"
        else
          echo -e "${Y}Peringatan: Ditemukan $(basename "$dup") dan Code.gs di folder yang sama.${N}"
          read -r -p "Hapus $(basename "$dup") dan pakai Code.gs saja? (Y/n) " y
          [ "${y,,}" != n ] && rm -f "$dup"
        fi
      fi
    done
  fi

  # 3. Buat .claspignore agar file frontend Surge (index.html) & script bash tidak ikut ter-push ke GAS
  if [ ! -f "$PROJECT/.claspignore" ]; then
    cat > "$PROJECT/.claspignore" <<'IGNORE'
**/**
!Code.gs
!Code.js
!Kode.gs
!Kode.js
!appsscript.json
IGNORE
    # Jika bukan proyek Surge (tidak ada DEFAULT_API_URL di index.html), izinkan file .html ikut ter-push
    if [ -f "$PROJECT/index.html" ] && ! grep -q 'DEFAULT_API_URL' "$PROJECT/index.html"; then
      echo "!*.html" >> "$PROJECT/.claspignore"
    elif ls "$PROJECT"/*.html >/dev/null 2>&1 && ! grep -q 'DEFAULT_API_URL' "$PROJECT"/*.html 2>/dev/null; then
      echo "!*.html" >> "$PROJECT/.claspignore"
    fi
  fi
}

check_has_source_files() {
  if ! find "$PROJECT" -maxdepth 2 \( -name '*.gs' -o -name '*.js' \) ! -name '.*' | grep -q .; then
    echo -e "${R}Tidak ada file kode (.gs / .js) di dalam $PROJECT!${N}"
    echo -e "Salin dulu file ${C}Code.gs${N} ke folder tersebut sebelum push."
    return 1
  fi
  return 0
}

header() {
  clear
  echo -e "${B}${C}=== CLASP - Google Apps Script CLI (Termux) ===${N}"
  echo -e "Folder GAS : ${PROJECT:-${Y}(belum dipilih)${N}}"
  echo -e "Script ID  : ${SCRIPT_ID:-${Y}(belum ada)${N}}"
  echo -e "Deploy ID  : ${DEPLOY_ID:-${Y}(belum deploy)${N}}"
  echo -e "WebApp URL : ${WEBAPP_URL:-${Y}(belum tersedia)${N}}"
  echo -e "Akun Google: $(status_login_txt)"
  echo
}

need_ready_project() {
  local miss=""
  clasp_ok || miss="$miss\n - clasp belum terpasang (menu 1)"
  logged_in || miss="$miss\n - belum login Google (menu 2)"
  [ -z "$PROJECT" ] && miss="$miss\n - folder proyek Apps Script (menu 3)"
  if [ -n "$miss" ]; then echo -e "${R}Belum lengkap:${N}$miss"; return 1; fi
  [ -d "$PROJECT" ] || { echo -e "${R}Folder tidak ada: $PROJECT${N}"; return 1; }
  return 0
}

# ---------------------------------------------------------------- 1. install
install_all() {
  echo -e "${B}Memasang kebutuhan clasp (Ctrl+C untuk berhenti kapan saja)${N}"
  echo -e "${Y}Normal memakan 3-10 menit di HP. Selama ada tulisan bergerak, tidak macet.${N}"; echo

  echo -e "${B}[1/4] Cek koneksi internet${N}"
  if have curl && ! curl -s -o /dev/null --max-time 10 https://registry.npmjs.org; then
    echo -e "${R}Tidak bisa menjangkau internet/npm. Periksa sinyal atau VPN, lalu ulangi.${N}"; return 1
  fi
  echo "OK"

  echo -e "${B}[2/4] Memperbarui daftar paket Termux${N}"
  if ! DEBIAN_FRONTEND=noninteractive run_to 600 pkg update "${PKGOPT[@]}"; then
    echo -e "${Y}pkg update gagal/timeout. Bila terus begini jalankan: termux-change-repo${N}"
    read -r -p "Lanjut tetap memasang? (y/N) " y; [ "${y,,}" = y ] || return 1
  fi

  echo -e "${B}[3/4] Memasang nodejs & curl${N}"
  need node nodejs || { echo -e "${R}nodejs gagal terpasang.${N}"; return 1; }
  need curl curl
  echo "node: $(node -v 2>/dev/null)  npm: $(npm -v 2>/dev/null)"

  echo -e "${B}[4/4] Memasang @google/clasp${N}"
  if clasp_ok; then echo -e "${G}clasp sudah terpasang: $(clasp --version 2>/dev/null)${N}"
  else
    local try
    for try in 1 2; do
      echo "Percobaan $try/2 (npm, bisa 1-5 menit)..."
      run_to 600 npm install -g @google/clasp --no-audit --no-fund --loglevel=http
      clasp_ok && break
      echo -e "${Y}Belum berhasil.${N}"
    done
    if clasp_ok; then echo -e "${G}clasp terpasang: $(clasp --version 2>/dev/null)${N}"
    else echo -e "${R}Gagal memasang @google/clasp. Cek pesan error di atas, lalu ulangi menu 1.${N}"; return 1; fi
  fi
  [ -d /storage/emulated/0 ] || [ -d /sdcard ] || { have termux-setup-storage && { echo "Meminta akses penyimpanan..."; termux-setup-storage; }; }
  echo -e "\n${G}Selesai. Lanjut ke menu 2 (Login Akun Google).${N}"
}
update_clasp() {
  clasp_ok || { echo "Pasang dulu (menu 1)."; return; }
  run_to 300 npm update -g @google/clasp --no-audit --no-fund
  echo "Versi: $(clasp --version 2>/dev/null)"
}

# ---------------------------------------------------------------- 2. akun
account_menu() {
  while true; do
    header
    echo -e "${B}Akun Google Apps Script${N}"
    echo "1) Login Google (khusus Termux HP)"
    echo "2) Cek status login & panduan aktifkan Apps Script API"
    echo "3) Logout (hapus token ~/.clasprc.json)"
    echo "4) Buka halaman aktifkan Google Apps Script API di browser"
    echo "0) Kembali"
    read -r -p "> " a
    case "$a" in
      1) clasp_ok || { echo -e "${R}Pasang clasp dulu (menu 1).${N}"; pause; continue; }
         echo -e "${Y}PENTING:${N}"
         echo "1. Salin URL panjang yang muncul di bawah, lalu buka di Chrome HP."
         echo "2. Login & klik Allow/Izinkan."
         echo "3. Jika diminta kode verifikasi, tempel di Termux. Jika browser mengarah ke localhost error, salin URL address bar Chrome lalu jalankan curl di sesi lain."
         echo -e "4. Pastikan toggle API ON di: ${C}https://script.google.com/home/usersettings${N}\n"
         local lerr; lerr="$(mktemp)"
         if ! clasp login --no-localhost 2>"$lerr"; then
           if grep -qi 'unknown option\|deprecated' "$lerr"; then
             echo -e "${Y}Versi clasp baru terdeteksi, beralih ke 'clasp login' standar...${N}"
             clasp login
           else
             cat "$lerr"
           fi
         fi
         rm -f "$lerr"
         if logged_in; then echo -e "${G}Login berhasil!${N}"; else echo -e "${R}Login gagal / dibatalkan.${N}"; fi
         pause ;;
      2) echo "Status: $(status_login_txt)"
         echo -e "\n${Y}Wajib ON sekali seumur hidup agar clasp bisa create/push/deploy:${N}"
         echo -e "${C}https://script.google.com/home/usersettings${N} -> Google Apps Script API: ON"
         pause ;;
      3) clasp_ok && clasp logout 2>/dev/null; rm -f "$HOME/.clasprc.json" "${PROJECT:+$PROJECT/.clasprc.json}"; echo "Token dihapus."; pause ;;
      4) if have termux-open-url; then termux-open-url "https://script.google.com/home/usersettings"; else echo "Buka manual: https://script.google.com/home/usersettings"; fi; pause ;;
      0) return ;;
    esac
  done
}

# ---------------------------------------------------------------- 3. file explorer (pilih direktori)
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

pick_dir_generic() { # $1 = judul, hasil di PICKED_DIR
  PICKED_DIR=""
  [ -d /storage/emulated/0 ] || [ -d /sdcard ] || { have termux-setup-storage && { echo "Menjalankan termux-setup-storage..."; termux-setup-storage; sleep 3; }; }
  local cur="" page=0 per=30 i d a p
  while true; do
    clear
    echo -e "${B}${C}$1${N}"
    if [ -z "$cur" ]; then
      build_roots
      echo "----------------------------------------"
      for ((i=0; i<${#RP[@]}; i++)); do printf "%3d) %s  (%s)\n" $((i+1)) "${RL[$i]}" "${RP[$i]}"; done
      echo "----------------------------------------"
      echo -e "angka=buka | ${R}n${N}=batal | g=ketik path manual"
      read -r -p "> " a
      case "${a,,}" in
        n) return 1 ;;
        g) read -r -p "Path: " p; p="${p/#\~/$HOME}"; [ -d "$p" ] && { cur="$(cd "$p" && pwd)"; page=0; } || { echo "Tidak ada folder itu"; sleep 1; } ;;
        ''|*[!0-9]*) ;;
        *) if [ "$a" -ge 1 ] && [ "$a" -le "${#RP[@]}" ]; then cur="${RP[$((a-1))]}"; page=0; fi ;;
      esac
      continue
    fi
    echo -e "Sekarang: ${B}$cur${N}"
    local hint=""
    [ -f "$cur/.clasp.json" ] && hint="${G}  <- ada .clasp.json (proyek clasp)${N}"
    { [ -f "$cur/Code.gs" ] || [ -f "$cur/Code.js" ] || [ -f "$cur/Kode.js" ]; } && hint="$hint ${C}[ada Code.gs/js]${N}"
    [ -f "$cur/index.html" ] && hint="$hint ${Y}[ada index.html]${N}"
    echo -e "$hint"
    echo "----------------------------------------"
    local dirs=()
    while IFS= read -r d; do dirs+=("$d"); done < <(find "$cur" -mindepth 1 -maxdepth 1 -type d ! -name '.*' 2>/dev/null | sort)
    local total=${#dirs[@]} start=$((page*per))
    [ "$total" -eq 0 ] && echo "(tidak ada sub-folder)"
    for ((i=start; i<total && i<start+per; i++)); do printf "%3d) %s/\n" $((i+1)) "$(basename "${dirs[$i]}")"; done
    [ "$total" -gt $((start+per)) ] && echo "  + ) halaman berikutnya"
    [ "$page" -gt 0 ] && echo "  - ) halaman sebelumnya"
    echo "----------------------------------------"
    echo -e "angka=masuk | ${G}y${N}=pilih folder ini | ${C}c${N}=buat folder baru | ${R}n${N}=batal | ${Y}b${N}=kembali"
    echo "s=daftar penyimpanan | h=Home Termux | g=path manual"
    read -r -p "> " a
    case "${a,,}" in
      y) PICKED_DIR="$cur"; return 0 ;;
      c) read -r -p "Nama folder baru: " p
         if [ -n "$p" ]; then mkdir -p "$cur/$p" && cur="$cur/$p" && page=0; fi ;;
      n) return 1 ;;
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

select_project_dir() {
  if pick_dir_generic "Pilih Direktori Proyek Apps Script (Backend)"; then
    PROJECT="$PICKED_DIR"
    local sid; sid="$(read_script_id_from_dir "$PROJECT")"
    [ -n "$sid" ] && SCRIPT_ID="$sid"
    save_conf
    echo -e "${G}Folder Proyek: $PROJECT${N}"
    [ -n "$SCRIPT_ID" ] && echo -e "${G}Script ID terdeteksi: $SCRIPT_ID${N}"
    sleep 1
  fi
}

# ---------------------------------------------------------------- 4. init / clone / pull
project_setup_menu() {
  while true; do
    header
    echo -e "${B}Inisialisasi & Sinkronisasi Proyek Apps Script${N}"
    echo "1) Buat proyek BARU + otomatis buat Google Sheets (clasp create)"
    echo "2) Clone proyek LAMA dari Google Drive pakai Script ID (clasp clone)"
    echo "3) Tarik kode terbaru dari Google Cloud ke HP (clasp pull)"
    echo "4) Reset/Atur ulang appsscript.json (Timezone Asia/Jakarta + Publik WebApp)"
    echo "5) Lihat daftar proyek Apps Script di Google Drive (clasp list)"
    echo "0) Kembali"
    read -r -p "> " a
    case "$a" in
      1) need_ready_project || { pause; continue; }
         if [ -f "$PROJECT/.clasp.json" ]; then
           echo -e "${Y}Folder ini sudah punya .clasp.json (Script ID: $(read_script_id_from_dir "$PROJECT")).${N}"
           read -r -p "Timpa dengan proyek baru? (y/N) " y; [ "${y,,}" = y ] || continue
           rm -f "$PROJECT/.clasp.json"
         fi
         ask "Judul Spreadsheet & Project" "DB_TOKO_BERAS_MA_ENGGEU"
         local title="$REPLY"
         (cd "$PROJECT" && clasp create --type sheets --title "$title")
         SCRIPT_ID="$(read_script_id_from_dir "$PROJECT")"
         DEPLOY_ID=""; WEBAPP_URL=""
         if [ -n "$SCRIPT_ID" ]; then
           prepare_project_files
           HIST="$(printf '%s | %s\n%s' "$SCRIPT_ID" "$PROJECT" "$HIST" | awk 'NF && !s[$0]++' | head -n 10)"
           save_conf
           echo -e "${G}Berhasil dibuat! Script ID: $SCRIPT_ID${N}"
         else
           save_conf
         fi
         pause ;;
      2) need_ready_project || { pause; continue; }
         if [ -f "$PROJECT/.clasp.json" ]; then
           echo -e "${Y}Folder ini sudah terhubung ke Script ID: $(read_script_id_from_dir "$PROJECT").${N}"
           read -r -p "Timpa dengan clone baru? (y/N) " y; [ "${y,,}" = y ] || continue
           rm -f "$PROJECT/.clasp.json"
         fi
         echo "Cara ambil Script ID: Buka editor Apps Script -> Pengaturan Proyek (ikon gerigi) -> salin ID Skrip."
         ask "Masukkan Script ID" "$SCRIPT_ID"
         local sid="$REPLY"
         [ -z "$sid" ] && { echo "Script ID kosong."; pause; continue; }
         (cd "$PROJECT" && clasp clone "$sid")
         SCRIPT_ID="$(read_script_id_from_dir "$PROJECT")"
         if [ -n "$SCRIPT_ID" ]; then
           prepare_project_files
           save_conf
           echo -e "${G}Clone berhasil ke $PROJECT${N}"
         fi
         pause ;;
      3) need_ready_project || { pause; continue; }
         (cd "$PROJECT" && clasp pull)
         pause ;;
      4) need_ready_project || { pause; continue; }
         write_webapp_manifest
         echo -e "${G}Diperbarui: $PROJECT/appsscript.json (Timezone Asia/Jakarta, Akses: Siapa Saja)${N}"
         pause ;;
      5) clasp_ok && logged_in || { echo "Install & login dulu."; pause; continue; }
         clasp list; pause ;;
      0) return ;;
    esac
  done
}

# ---------------------------------------------------------------- 5 & 6. push & deploy
do_push() {
  need_ready_project || return 1
  if [ ! -f "$PROJECT/.clasp.json" ]; then
    echo -e "${R}Belum ada .clasp.json di $PROJECT. Jalankan menu 4 (create/clone) dulu.${N}"; return 1
  fi
  check_has_source_files || return 1
  prepare_project_files
  echo -e "${B}Mengunggah kode lokal ke Google Apps Script...${N}"
  (cd "$PROJECT" && clasp push -f)
}

do_deploy() {
  need_ready_project || return 1
  if [ ! -f "$PROJECT/.clasp.json" ]; then
    echo -e "${R}Belum ada .clasp.json di $PROJECT. Jalankan menu 4 dulu.${N}"; return 1
  fi
  check_has_source_files || return 1
  prepare_project_files

  echo -e "${B}[1/2] Push kode terbaru (clasp push -f)...${N}"
  (cd "$PROJECT" && clasp push -f) || { echo -e "${R}Push gagal! Periksa error kode di atas.${N}"; return 1; }

  echo -e "\n${B}[2/2] Deploy Web App API...${N}"
  ask "Deskripsi versi deployment" "API v$(date +%Y%m%d-%H%M)"
  local desc="$REPLY"
  local out

  if [ -n "$DEPLOY_ID" ]; then
    echo -e "Deployment lama terdeteksi: ${C}$DEPLOY_ID${N}"
    read -r -p "Update deployment lama agar URL /exec TIDAK BERUBAH? (Y/n) " y
    if [ "${y,,}" != n ]; then
      out=$(cd "$PROJECT" && clasp deploy -i "$DEPLOY_ID" -d "$desc" 2>&1)
    else
      out=$(cd "$PROJECT" && clasp deploy -d "$desc" 2>&1)
    fi
  else
    out=$(cd "$PROJECT" && clasp deploy -d "$desc" 2>&1)
  fi

  echo "$out"

  local new_did
  new_did=$(echo "$out" | grep -oE 'AKfycb[a-zA-Z0-9_-]+' | head -n1)
  if [ -n "$new_did" ]; then
    DEPLOY_ID="$new_did"
    WEBAPP_URL="https://script.google.com/macros/s/${DEPLOY_ID}/exec"
    save_conf
    echo -e "\n${G}========================================${N}"
    echo -e "${G}DEPLOY BERHASIL!${N}"
    echo -e "Deploy ID  : ${B}$DEPLOY_ID${N}"
    echo -e "URL API    : ${C}$WEBAPP_URL${N}"
    echo -e "${G}========================================${N}"
    echo -e "${Y}Catatan pertama kali deploy:${N} Jika saat dites muncul permintaan izin Google,"
    echo -e "buka editor sekali lewat menu 9 > opsi 5 lalu jalankan setupDatabaseAwal()."
  else
    echo -e "${R}Deployment ID tidak terbaca otomatis. Cek pesan output di atas.${N}"
    return 1
  fi
}

# ---------------------------------------------------------------- 7. Jembatan ke Surge.sh (Inject URL ke index.html)
find_surge_menu() {
  local p
  for p in "./SURGE-MENU.sh" "$SCRIPT_DIR/SURGE-MENU.sh" "${WEB_DIR:+$WEB_DIR/SURGE-MENU.sh}" "$HOME/SURGE-MENU.sh"; do
    [ -f "$p" ] && { echo "$p"; return 0; }
  done
  return 1
}

inject_to_surge_html() {
  if [ -z "$WEBAPP_URL" ]; then
    echo -e "${R}WEBAPP_URL masih kosong! Jalankan menu 6 (Push & Deploy) terlebih dahulu.${N}"
    return 1
  fi

  echo -e "${B}Suntikkan URL API ke index.html (Persiapan Upload Surge.sh)${N}"
  echo -e "URL API aktif: ${C}$WEBAPP_URL${N}\n"

  if [ -z "$WEB_DIR" ] || [ ! -f "$WEB_DIR/index.html" ]; then
    echo "Pilih folder tempat file index.html berada (folder yang akan di-upload ke surge.sh):"
    if pick_dir_generic "Pilih Folder Web (yang berisi index.html)"; then
      WEB_DIR="$PICKED_DIR"
      save_conf
    else
      return 1
    fi
  else
    echo -e "Folder Web tersimpan: ${B}$WEB_DIR${N}"
    read -r -p "Gunakan folder ini? (Y/n) " y
    if [ "${y,,}" = n ]; then
      pick_dir_generic "Pilih Folder Web (yang berisi index.html)" && { WEB_DIR="$PICKED_DIR"; save_conf; } || return 1
    fi
  fi

  local html="$WEB_DIR/index.html"
  if [ ! -f "$html" ]; then
    echo -e "${R}File $html tidak ditemukan!${N}"
    return 1
  fi

  cp "$html" "$html.bak"

  if grep -q "DEFAULT_API_URL" "$html"; then
    sed -i -E "s|const[[:space:]]+DEFAULT_API_URL[[:space:]]*=[[:space:]]*['\"][^'\"]*['\"][[:space:]]*;|const DEFAULT_API_URL = '$WEBAPP_URL';|g" "$html"
    if grep -qF "$WEBAPP_URL" "$html"; then
      echo -e "${G}Berhasil menanamkan URL API ke $html!${N}"
      echo -e "(Backup disimpan di $html.bak)"
    else
      echo -e "${R}Gagal memodifikasi baris DEFAULT_API_URL secara otomatis.${N}"
      echo -e "Tempel manual URL ini ke $html:\n${C}$WEBAPP_URL${N}"
    fi
  else
    echo -e "${Y}Variabel DEFAULT_API_URL tidak ditemukan di $html.${N}"
    echo -e "Tempel manual URL ini ke konfigurasi web Anda:\n${C}$WEBAPP_URL${N}"
  fi

  echo -e "\n${B}Langkah terakhir:${N} Web siap di-upload ke Surge.sh!"
  local surge_script
  if surge_script="$(find_surge_menu)"; then
    read -r -p "Langsung buka $surge_script sekarang untuk upload? (Y/n) " y
    if [ "${y,,}" != n ]; then
      exec bash "$surge_script"
    fi
  elif have surge; then
    read -r -p "Langsung jalankan perintah 'surge' pada folder $WEB_DIR sekarang? (y/N) " y
    if [ "${y,,}" = y ]; then
      surge "$WEB_DIR"
    fi
  else
    echo -e "Jalankan ${C}bash SURGE-MENU.sh${N} atau ${C}surge \"$WEB_DIR\"${N} untuk publish."
  fi
}

# ---------------------------------------------------------------- 8/9/10. kelola & sekali jalan
manage_deployments() {
  need_ready_project || return 1
  while true; do
    header
    echo -e "${B}Kelola Deployment & Logs${N}"
    echo "1) Lihat semua daftar deployment aktif (clasp deployments)"
    echo "2) Set Deployment ID aktif secara manual"
    echo "3) Tes ping endpoint GET API Web App (curl)"
    echo "4) Lihat log eksekusi server Google (clasp logs)"
    echo "5) Buka editor Apps Script di browser HP (clasp open)"
    echo "0) Kembali"
    read -r -p "> " a
    case "$a" in
      1) (cd "$PROJECT" && clasp deployments); pause ;;
      2) echo "Daftar deployment yang tersedia:"
         (cd "$PROJECT" && clasp deployments) 2>/dev/null || true
         echo
         ask "Masukkan Deployment ID (AKfycb...)" "$DEPLOY_ID"
         if [ -n "$REPLY" ]; then
           DEPLOY_ID="$REPLY"
           WEBAPP_URL="https://script.google.com/macros/s/${DEPLOY_ID}/exec"
           save_conf
           echo -e "${G}Disimpan: $WEBAPP_URL${N}"
         fi
         pause ;;
      3) if [ -z "$WEBAPP_URL" ]; then echo "Belum ada URL."; else
           echo "Menguji GET $WEBAPP_URL ..."
           curl -sL "$WEBAPP_URL" | head -c 500; echo
         fi
         pause ;;
      4) (cd "$PROJECT" && clasp logs); pause ;;
      5) (cd "$PROJECT" && clasp open); pause ;;
      0) return ;;
    esac
  done
}

one_shot() {
  echo -e "${B}Panduan Sekali Jalan: Install -> Login -> Folder -> Create/Clone -> Push & Deploy -> Inject ke Surge.sh${N}"
  clasp_ok || install_all
  clasp_ok || return 1
  if ! logged_in; then
    echo -e "${Y}Belum login Google:${N}"
    clasp login --no-localhost || clasp login
    logged_in || { echo -e "${R}Login gagal.${N}"; return 1; }
  fi
  [ -z "$PROJECT" ] && select_project_dir
  [ -z "$PROJECT" ] && { echo "Folder belum dipilih."; return 1; }
  if [ ! -f "$PROJECT/.clasp.json" ]; then
    echo "Folder ini belum terhubung ke proyek Apps Script."
    echo "1) Buat proyek & Spreadsheet baru (clasp create)"
    echo "2) Clone proyek yang sudah ada pakai Script ID (clasp clone)"
    read -r -p "> " c
    if [ "$c" = "1" ]; then
      ask "Judul Spreadsheet" "DB_TOKO_BERAS_MA_ENGGEU"
      (cd "$PROJECT" && clasp create --type sheets --title "$REPLY")
    else
      ask "Masukkan Script ID" ""
      (cd "$PROJECT" && clasp clone "$REPLY")
    fi
    SCRIPT_ID="$(read_script_id_from_dir "$PROJECT")"
    save_conf
  fi
  do_deploy || return 1
  echo
  read -r -p "Lanjut tanamkan URL API ke index.html untuk Surge.sh? (Y/n) " y
  [ "${y,,}" != n ] && inject_to_surge_html
}

# ---------------------------------------------------------------- menu utama
while true; do
  header
  echo "1) Install kebutuhan (nodejs + @google/clasp)"
  echo "2) Login / Akun Google Apps Script"
  echo "3) Pilih direktori proyek Apps Script (Backend)"
  echo "4) Buat baru / Clone / Pull proyek Apps Script"
  echo "5) Push kode lokal ke Google (clasp push -f)"
  echo "6) Push & Deploy jadi Web App API (dapat URL /exec)"
  echo "7) Tanamkan URL API ke index.html -> Siap upload Surge.sh"
  echo "8) Sekali jalan: Install -> Login -> Deploy -> Siap Surge.sh"
  echo "9) Kelola Deployment, Tes API & Logs"
  echo "10) Update @google/clasp"
  echo "0) Keluar"
  read -r -p "> " m
  case "$m" in
    1) install_all; pause ;;
    2) account_menu ;;
    3) select_project_dir ;;
    4) project_setup_menu ;;
    5) do_push; pause ;;
    6) do_deploy; pause ;;
    7) inject_to_surge_html; pause ;;
    8) one_shot; pause ;;
    9) manage_deployments ;;
    10) update_clasp; pause ;;
    0|q) exit 0 ;;
  esac
done
