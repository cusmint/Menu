#!/data/data/com.termux/files/usr/bin/bash
# Menu Termux: upload & update proyek APK ke GitHub (tanpa perlu Android Studio / PC).
# Jalankan: bash spectro-menu.sh      (pengaturan tersimpan di ~/.spectro-gh.conf)

CONF="$HOME/.spectro-gh.conf"
REPO=""; BRANCH="main"; GHUSER=""; GHMAIL=""; TOKEN=""; PROJECT=""
MSG="Update proyek APK"; SYNC="1"
EXCL=".git .gradle build local.properties *.apk node_modules"
[ -f "$CONF" ] && . "$CONF"

B=$'\e[1m'; G=$'\e[32m'; R=$'\e[31m'; Y=$'\e[33m'; C=$'\e[36m'; N=$'\e[0m'

save_conf() {
  { for v in REPO BRANCH GHUSER GHMAIL TOKEN PROJECT MSG SYNC EXCL; do printf '%s=%q\n' "$v" "${!v}"; done; } > "$CONF"
  chmod 600 "$CONF"
}
pause() { echo; read -r -p "Tekan Enter untuk lanjut..." _; }
ask() { # ask "Label" "default" -> REPLY
  local d="$2" a
  if [ -n "$d" ]; then read -r -p "$1 [$d]: " a; REPLY="${a:-$d}"; else read -r -p "$1: " REPLY; fi
}
mask() { [ -n "$1" ] && echo "${1:0:4}****(${#1} karakter)" || echo "(kosong)"; }
need() { command -v "$1" >/dev/null 2>&1 || { echo "Memasang $1..."; pkg install -y "$2" >/dev/null 2>&1 || pkg install -y "$2"; }; }
need_cfg() {
  local miss=""
  [ -z "$PROJECT" ] && miss="$miss\n - folder proyek (menu 1)"
  [ -z "$REPO" ] && miss="$miss\n - repo (menu 2)"
  [ -z "$TOKEN" ] && miss="$miss\n - token (menu 2)"
  [ -z "$GHUSER" ] && miss="$miss\n - username (menu 2)"
  if [ -n "$miss" ]; then echo -e "${R}Belum lengkap:${N}$miss"; return 1; fi
  if [ ! -d "$PROJECT" ]; then echo -e "${R}Folder proyek tidak ada: $PROJECT${N}"; return 1; fi
  return 0
}
auth_url() { [ -n "$GH_TEST_URL" ] && { echo "$GH_TEST_URL"; return; }; echo "https://${GHUSER}:${TOKEN}@github.com/${REPO}.git"; }
clean_url() { [ -n "$GH_TEST_URL" ] && { echo "$GH_TEST_URL"; return; }; echo "https://github.com/${REPO}.git"; }
api() { curl -fsS -H "Authorization: Bearer $TOKEN" -H "Accept: application/vnd.github+json" "https://api.github.com$1"; }

header() {
  clear
  echo -e "${B}${C}=== SPECTRO ONLINE - GitHub Uploader ===${N}"
  echo -e "Proyek : ${PROJECT:-${Y}(belum dipilih)${N}}"
  echo -e "Repo   : ${REPO:-${Y}(belum diatur)${N}}  branch: $BRANCH"
  echo -e "Token  : $( [ -n "$TOKEN" ] && echo -e "${G}tersimpan${N}" || echo -e "${Y}belum ada${N}")"
  echo
}

# ---------------------------------------------------------------- 1. pilih direktori
pick_dir() {
  [ -d "$HOME/storage" ] || [ -d /sdcard ] || { echo "Menjalankan termux-setup-storage..."; termux-setup-storage; sleep 3; }
  local cur="${PROJECT:-$PWD}" page=0 per=30 i d
  [ -d "$cur" ] || cur="$HOME"
  while true; do
    clear
    echo -e "${B}${C}Pilih direktori proyek${N}"
    echo -e "Sekarang: ${B}$cur${N}"
    local files; files=$(find "$cur" -maxdepth 1 -type f 2>/dev/null | wc -l)
    local hint=""
    [ -d "$cur/app/src/main" ] && hint="${G}  <- terlihat proyek Android${N}"
    echo -e "($files file di sini)$hint"
    echo "----------------------------------------"
    local dirs=()
    while IFS= read -r d; do dirs+=("$d"); done < <(find "$cur" -mindepth 1 -maxdepth 1 -type d ! -name '.*' 2>/dev/null | sort)
    local total=${#dirs[@]} start=$((page*per))
    if [ "$total" -eq 0 ]; then echo "(tidak ada sub-folder)"; fi
    for ((i=start; i<total && i<start+per; i++)); do
      printf "%3d) %s/\n" $((i+1)) "$(basename "${dirs[$i]}")"
    done
    [ "$total" -gt $((start+per)) ] && echo "  + ) halaman berikutnya"
    [ "$page" -gt 0 ] && echo "  - ) halaman sebelumnya"
    echo "----------------------------------------"
    echo -e "angka=masuk folder | ${G}y${N}=pilih folder ini | ${R}n${N}=batal | ${Y}b${N}=kembali (naik)"
    echo "h=Home | s=/sdcard | g=ketik path manual"
    read -r -p "> " a
    case "${a,,}" in
      y) PROJECT="$cur"; save_conf; echo -e "${G}Proyek: $PROJECT${N}"; sleep 1; return ;;
      n) return ;;
      b) [ "$cur" != "/" ] && cur="$(dirname "$cur")"; page=0 ;;
      h) cur="$HOME"; page=0 ;;
      s) [ -d /sdcard ] && cur=/sdcard || echo "/sdcard tidak ada"; page=0 ;;
      g) read -r -p "Path: " p; p="${p/#\~/$HOME}"; [ -d "$p" ] && { cur="$(cd "$p" && pwd)"; page=0; } || { echo "Tidak ada folder itu"; sleep 1; } ;;
      +) [ "$total" -gt $((start+per)) ] && page=$((page+1)) ;;
      -) [ "$page" -gt 0 ] && page=$((page-1)) ;;
      ''|*[!0-9]*) ;;
      *) if [ "$a" -ge 1 ] && [ "$a" -le "$total" ]; then cur="${dirs[$((a-1))]}"; page=0; fi ;;
    esac
  done
}

# ---------------------------------------------------------------- 2. akun
account_menu() {
  while true; do
    header
    echo -e "${B}Pengaturan akun${N}"
    echo "1) Repo (pemilik/nama)   : ${REPO:-(kosong)}"
    echo "2) Branch                : $BRANCH"
    echo "3) Username GitHub       : ${GHUSER:-(kosong)}"
    echo "4) Email commit          : ${GHMAIL:-(kosong)}"
    echo "5) Token (PAT)           : $(mask "$TOKEN")"
    echo "6) Pesan commit bawaan   : $MSG"
    echo "7) Mode upload bawaan    : $([ "$SYNC" = 2 ] && echo 'sinkron penuh (hapus file yang tak ada di lokal)' || echo 'tambah/timpa saja (aman)')"
    echo "8) Tes koneksi & token"
    echo "9) Hapus token tersimpan"
    echo "0) Kembali"
    read -r -p "> " a
    case "$a" in
      1) ask "Repo, contoh marnezcr/SPECTROMETER" "$REPO"; REPO="${REPLY#https://github.com/}"; REPO="${REPO%.git}"
         [ -z "$GHUSER" ] && GHUSER="${REPO%%/*}"; save_conf ;;
      2) ask "Branch" "$BRANCH"; BRANCH="$REPLY"; save_conf ;;
      3) ask "Username" "$GHUSER"; GHUSER="$REPLY"; [ -z "$GHMAIL" ] && GHMAIL="${GHUSER}@users.noreply.github.com"; save_conf ;;
      4) ask "Email" "${GHMAIL:-${GHUSER}@users.noreply.github.com}"; GHMAIL="$REPLY"; save_conf ;;
      5) echo "Buat token: GitHub > Settings > Developer settings > Personal access tokens."
         echo "Izin: repo (classic) + workflow  /  fine-grained: Contents RW, Actions Read, Workflows RW."
         read -r -s -p "Tempel token (tidak terlihat): " t; echo
         [ -n "$t" ] && { TOKEN="$t"; save_conf; echo -e "${G}Token disimpan.${N}"; }; sleep 1 ;;
      6) ask "Pesan commit" "$MSG"; MSG="$REPLY"; save_conf ;;
      7) [ "$SYNC" = 2 ] && SYNC=1 || SYNC=2; save_conf ;;
      8) test_conn; pause ;;
      9) read -r -p "Hapus token? (y/N) " y; [ "${y,,}" = y ] && { TOKEN=""; save_conf; echo "Dihapus."; sleep 1; } ;;
      0) return ;;
    esac
  done
}
test_conn() {
  [ -z "$REPO" ] || [ -z "$TOKEN" ] && { echo -e "${R}Isi repo dan token dulu.${N}"; return; }
  need git git
  echo "Mengecek akses ke $REPO ..."
  if git ls-remote "$(auth_url)" >/dev/null 2>&1; then echo -e "${G}OK: repo bisa diakses.${N}"
  else echo -e "${R}Gagal: cek nama repo, username, atau token/izinnya.${N}"; fi
}

# ---------------------------------------------------------------- 3/4. upload
# upload [dry]  (dry = hanya tampilkan perubahan)
do_upload() {
  local dry="$1"
  need_cfg || return 1
  need git git; need tar tar
  local mode="$SYNC"
  if [ -z "$dry" ]; then
    echo "Mode: 1) tambah/timpa saja (aman)   2) sinkron penuh (hapus file repo yang tak ada di lokal)"
    ask "Pilih mode" "$mode"; mode="$REPLY"
  fi
  local W; W="$(mktemp -d "${TMPDIR:-$PREFIX/tmp}/ghup.XXXXXX")"
  echo "Mengambil repo..."
  if git clone -q --depth 1 --branch "$BRANCH" "$(auth_url)" "$W/r" 2>/dev/null; then :
  elif git ls-remote "$(auth_url)" >/dev/null 2>&1; then
    rm -rf "$W/r"
    if git clone -q --depth 1 "$(auth_url)" "$W/r" 2>/dev/null; then git -C "$W/r" checkout -q -b "$BRANCH"
    else mkdir -p "$W/r"; git -C "$W/r" init -q; git -C "$W/r" checkout -q -b "$BRANCH"; fi
    echo -e "${Y}Branch '$BRANCH' baru akan dibuat.${N}"
  else
    echo -e "${R}Tidak bisa mengakses repo. Cek menu 2 > 8 (tes koneksi).${N}"; rm -rf "$W"; return 1
  fi
  cd "$W/r" || return 1
  git remote remove origin 2>/dev/null; git remote add origin "$(clean_url)"
  if [ "$mode" = 2 ]; then find . -mindepth 1 -maxdepth 1 ! -name .git -exec rm -rf {} +; fi
  local ex=() e; for e in $EXCL; do ex+=("--exclude=$e"); done
  tar -C "$PROJECT" "${ex[@]}" -cf - . | tar -C "$W/r" -xf -
  git config user.name "$GHUSER"; git config user.email "${GHMAIL:-${GHUSER}@users.noreply.github.com}"
  git add -A
  if git diff --cached --quiet; then echo -e "${G}Tidak ada perubahan. Repo sudah sama dengan folder proyek.${N}"; cd "$HOME"; rm -rf "$W"; return 2; fi
  echo -e "${B}Perubahan:${N}"
  git --no-pager diff --cached --name-status | head -n 40
  local n; n=$(git diff --cached --name-only | wc -l); [ "$n" -gt 40 ] && echo "... dan $((n-40)) lainnya"
  echo "Total: $n file berubah"
  local big; big=$(find . -path ./.git -prune -o -type f -size +95M -print)
  if [ -n "$big" ]; then echo -e "${R}File >95MB (ditolak GitHub):${N}\n$big"; cd "$HOME"; rm -rf "$W"; return 1; fi
  if [ -n "$dry" ]; then cd "$HOME"; rm -rf "$W"; return 0; fi
  ask "Pesan commit" "$MSG"; local cm="$REPLY"
  read -r -p "Upload sekarang? (Y/n) " y
  if [ "${y,,}" = n ]; then echo "Dibatalkan."; cd "$HOME"; rm -rf "$W"; return 1; fi
  git commit -q -m "$cm" && echo "Mengunggah..."
  if git push -q "$(auth_url)" "HEAD:refs/heads/$BRANCH"; then
    echo -e "${G}Berhasil diunggah ke $REPO ($BRANCH).${N}"
    cd "$HOME"; rm -rf "$W"; return 0
  else
    echo -e "${R}Push gagal.${N} Penyebab umum: token tanpa izin repo/workflow, atau branch dilindungi."
    cd "$HOME"; rm -rf "$W"; return 1
  fi
}

# ---------------------------------------------------------------- build & unduh
latest_run() { # isi RUN_ID RUN_STATUS RUN_CONC RUN_URL
  local j; j=$(api "/repos/$REPO/actions/runs?per_page=1") || return 1
  RUN_ID=$(echo "$j" | grep -m1 -o '"id": *[0-9]*' | grep -o '[0-9]*')
  RUN_STATUS=$(echo "$j" | grep -m1 -o '"status": *"[^"]*"' | sed 's/.*: *"//;s/"$//')
  RUN_CONC=$(echo "$j" | grep -m1 -o '"conclusion": *[^,]*' | sed 's/.*: *//;s/"//g')
  RUN_URL=$(echo "$j" | grep -m1 -o '"html_url": *"[^"]*actions/runs[^"]*"' | sed 's/.*: *"//;s/"$//')
  [ -n "$RUN_ID" ]
}
show_run() {
  local c="$Y"; [ "$RUN_CONC" = success ] && c="$G"; [ "$RUN_CONC" = failure ] && c="$R"
  echo -e "Build #$RUN_ID  status: ${c}${RUN_STATUS}${N}  hasil: ${c}${RUN_CONC}${N}"
  echo "$RUN_URL"
}
build_status() { # build_status [watch]
  need_cfg || return 1; need curl curl
  latest_run || { echo -e "${R}Gagal membaca status (token perlu izin Actions: Read, atau belum ada build).${N}"; return 1; }
  if [ "$1" = watch ]; then
    while [ "$RUN_STATUS" != completed ]; do
      show_run; echo "Menunggu 15 detik... (Ctrl+C untuk berhenti)"; sleep 15; latest_run || break
    done
  fi
  show_run
  [ "$RUN_CONC" = success ]
}
download_apk() {
  need_cfg || return 1; need curl curl; need unzip unzip
  latest_run || { echo -e "${R}Tidak bisa membaca build terbaru.${N}"; return 1; }
  [ "$RUN_CONC" = success ] || { echo -e "${R}Build terakhir belum sukses.${N}"; show_run; return 1; }
  local u; u=$(api "/repos/$REPO/actions/runs/$RUN_ID/artifacts" | grep -m1 -o '"archive_download_url": *"[^"]*"' | sed 's/.*: *"//;s/"$//')
  [ -n "$u" ] || { echo -e "${R}Artifact tidak ditemukan.${N}"; return 1; }
  local out="/sdcard/Download"; [ -d "$out" ] || out="$HOME"
  local W; W="$(mktemp -d "${TMPDIR:-$PREFIX/tmp}/apk.XXXXXX")"
  echo "Mengunduh APK build #$RUN_ID ..."
  curl -fL -H "Authorization: Bearer $TOKEN" -o "$W/a.zip" "$u" || { echo -e "${R}Unduh gagal.${N}"; rm -rf "$W"; return 1; }
  unzip -qo "$W/a.zip" -d "$W/x" && cp "$W/x/app-debug.apk" "$out/SpectroOnline-$RUN_ID.apk" \
    && echo -e "${G}Tersimpan: $out/SpectroOnline-$RUN_ID.apk${N}" || echo -e "${R}Gagal mengekstrak.${N}"
  rm -rf "$W"
  command -v termux-open >/dev/null && { read -r -p "Buka/install sekarang? (y/N) " y; [ "${y,,}" = y ] && termux-open "$out/SpectroOnline-$RUN_ID.apk"; }
}
one_shot() {
  need_cfg || return 1; need curl curl
  local before=""; latest_run && before="$RUN_ID"
  do_upload; local r=$?
  [ $r -eq 0 ] || { [ $r -eq 2 ] && echo "Tidak ada perubahan, memakai build terakhir."; [ $r -ne 2 ] && return 1; }
  if [ $r -eq 0 ]; then
    echo "Menunggu build baru dimulai..."
    local t=0
    while [ $t -lt 12 ]; do sleep 5; latest_run && [ "$RUN_ID" != "$before" ] && break; t=$((t+1)); done
    [ "$RUN_ID" = "$before" ] && echo -e "${Y}Build baru belum terlihat (workflow hanya jalan untuk branch main/master).${N}"
  fi
  build_status watch && download_apk
}
history() {
  need_cfg || return 1; need curl curl
  api "/repos/$REPO/commits?sha=$BRANCH&per_page=10" | grep -o '"message": *"[^"]*"' | sed 's/"message": *"//;s/"$//' | nl -w2 -s') '
}
excl_menu() {
  while true; do
    header; echo -e "${B}Pengecualian (tidak diunggah)${N}"
    local i=0 e; for e in $EXCL; do i=$((i+1)); echo "$i) $e"; done
    echo "a) tambah  d) hapus nomor  r) reset bawaan  0) kembali"
    read -r -p "> " a
    case "$a" in
      a) read -r -p "Pola (contoh *.log atau folder): " p; [ -n "$p" ] && EXCL="$EXCL $p"; save_conf ;;
      d) read -r -p "Nomor: " k; local n=0 new=""; for e in $EXCL; do n=$((n+1)); [ "$n" != "$k" ] && new="$new $e"; done; EXCL="${new# }"; save_conf ;;
      r) EXCL=".git .gradle build local.properties *.apk node_modules"; save_conf ;;
      0) return ;;
    esac
  done
}

# ---------------------------------------------------------------- menu utama
while true; do
  header
  echo "1) Pilih direktori proyek"
  echo "2) Pengaturan akun (repo, token, dll)"
  echo "3) Upload & update"
  echo "4) Lihat perubahan (tanpa upload)"
  echo "5) Status build APK (pantau)"
  echo "6) Unduh APK hasil build"
  echo "7) Sekali jalan: upload -> build -> unduh APK"
  echo "8) Riwayat commit"
  echo "9) Pengecualian file"
  echo "0) Keluar"
  read -r -p "> " m
  case "$m" in
    1) pick_dir ;;
    2) account_menu ;;
    3) do_upload; pause ;;
    4) do_upload dry; pause ;;
    5) read -r -p "Pantau sampai selesai? (y/N) " y; if [ "${y,,}" = y ]; then build_status watch; else build_status; fi; pause ;;
    6) download_apk; pause ;;
    7) one_shot; pause ;;
    8) history; pause ;;
    9) excl_menu ;;
    0|q) exit 0 ;;
  esac
done
