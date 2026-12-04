#!/data/data/com.termux/files/usr/bin/bash
# GitHub APK Uploader - Menu Termux universal: upload proyek ke GitHub, pantau build, unduh APK.
# Jalankan: bash GITACTION.sh
# Pengaturan: akun & token di ~/.spectro-gh.conf, pengaturan tiap proyek di ~/.spectro-gh.d/

CONF="$HOME/.spectro-gh.conf"      # umum: username, email, token, proyek terakhir
PDIR="$HOME/.spectro-gh.d"         # per proyek: repo, branch, pesan, mode, pengecualian, file data
PVARS="REPO BRANCH MSG SYNC EXCL SYNCREPO SYNCFILES"
GHUSER=""; GHMAIL=""; TOKEN=""; PROJECT=""
proj_defaults() {
  REPO=""; BRANCH="main"; MSG="Update proyek APK"; SYNC="1"
  EXCL=".git .gradle build local.properties *.apk node_modules"
  SYNCREPO=""; SYNCFILES=""
}
proj_defaults
[ -f "$CONF" ] && . "$CONF"

B=$'\e[1m'; D=$'\e[2m'; G=$'\e[32m'; R=$'\e[31m'; Y=$'\e[33m'; C=$'\e[36m'; N=$'\e[0m'
W=$(tput cols 2>/dev/null); W=${W:-44}
case "$W" in ''|*[!0-9]*) W=44 ;; esac
[ "$W" -gt 40 ] && W=40; [ "$W" -lt 30 ] && W=30

# ---------------------------------------------------------------- tampilan
line() { local s; printf -v s '%*s' "$W" ''; printf '%s\n' "${C}${s// /=}${N}"; }
ok()   { printf '%s\n' "${G}✔${N} $*"; }
err()  { printf '%s\n' "${R}✖${N} $*"; }
warn() { printf '%s\n' "${Y}!${N} $*"; }
info() { printf '%s\n' "${C}›${N} $*"; }
center() { local t="$1" p; p=$(( (W - ${#t}) / 2 )); [ "$p" -lt 0 ] && p=0; printf '%*s%s%s%s\n' "$p" '' "$B$Y" "$t" "$N"; }
kv()   { printf '%-7s : %s%s%s\n' "$1" "$G" "$2" "$N"; }        # baris "Label   : nilai"
item() { # item NO "Label" ["nilai"]  ->  "  [1] Label"
  local w=$((3-${#1})); [ "$w" -lt 1 ] && w=1
  if [ -n "$3" ]; then printf '  %s[%s]%s%*s%-13s %s%s%s\n' "$C" "$1" "$N" "$w" '' "$2" "$G" "$3" "$N"
  else printf '  %s[%s]%s%*s%s\n' "$C" "$1" "$N" "$w" '' "$2"; fi
}
keys() { # keys "y=pilih" "n=batal"  ->  "  [y] pilih   [n] batal"
  local k out=""; for k in "$@"; do out+="${C}[${k%%=*}]${N} ${k#*=}   "; done; printf '  %s\n' "$out"
}
short() { local h="~"; printf '%s' "${1/#$HOME/$h}"; }
title() { clear; line; center "$1"; line; }
pause() { echo; read -r -p "Tekan Enter untuk kembali... " _; }
ask() { # ask "Label" "default" -> REPLY
  local d="$2" a
  if [ -n "$d" ]; then read -r -p " $1 [$d]: " a; REPLY="${a:-$d}"; else read -r -p " $1: " REPLY; fi
}
mask() { [ -n "$1" ] && echo "${1:0:4}****(${#1} karakter)" || echo "(kosong)"; }
need() { command -v "$1" >/dev/null 2>&1 || { info "Memasang $1..."; pkg install -y "$2" >/dev/null 2>&1 || pkg install -y "$2"; }; }

proj_key() { printf '%s' "$PROJECT" | cksum | cut -d' ' -f1; }
detect_repo() { # isi REPO dari git remote "origin" milik folder proyek (jika ada)
  local u; command -v git >/dev/null 2>&1 || return 1
  u=$(git -C "$PROJECT" remote get-url origin 2>/dev/null) || return 1
  u="${u%.git}"; u="${u#git@github.com:}"; u="${u#https://github.com/}"
  case "$u" in https://*@github.com/*) u="${u#*@github.com/}" ;; esac
  case "$u" in */*) REPO="$u" ;; *) return 1 ;; esac
}
load_proj() { # muat pengaturan khusus proyek; "keep" = bila belum ada filenya, pertahankan nilai sekarang
  local f="$PDIR/$(proj_key).conf"
  if [ -f "$f" ]; then proj_defaults; . "$f"
  elif [ "$1" != keep ]; then proj_defaults; detect_repo; fi
}
save_conf() {
  local v
  { for v in GHUSER GHMAIL TOKEN PROJECT; do printf '%s=%q\n' "$v" "${!v}"; done; } > "$CONF"
  chmod 600 "$CONF"
  if [ -n "$PROJECT" ]; then
    mkdir -p "$PDIR"
    { printf '# %s\n' "$PROJECT"; for v in $PVARS; do printf '%s=%q\n' "$v" "${!v}"; done; } > "$PDIR/$(proj_key).conf"
  fi
}
[ -n "$PROJECT" ] && load_proj keep
need_cfg() {
  local miss=() m
  [ -z "$PROJECT" ] && miss+=("Folder proyek   (menu 1)")
  [ -z "$REPO" ]    && miss+=("Repo            (menu 2 > 1)")
  [ -z "$GHUSER" ]  && miss+=("Username        (menu 2 > 3)")
  [ -z "$TOKEN" ]   && miss+=("Token           (menu 2 > 5)")
  if [ ${#miss[@]} -gt 0 ]; then
    err "Pengaturan belum lengkap:"; for m in "${miss[@]}"; do printf '    - %s\n' "$m"; done; return 1
  fi
  [ -d "$PROJECT" ] || { err "Folder proyek tidak ada: $PROJECT"; return 1; }
  return 0
}
auth_url()  { [ -n "$GH_TEST_URL" ] && { echo "$GH_TEST_URL"; return; }; echo "https://${GHUSER}:${TOKEN}@github.com/${REPO}.git"; }
clean_url() { [ -n "$GH_TEST_URL" ] && { echo "$GH_TEST_URL"; return; }; echo "https://github.com/${REPO}.git"; }
api() { curl -fsS -H "Authorization: Bearer $TOKEN" -H "Accept: application/vnd.github+json" "https://api.github.com$1"; }

apk_dir() { # folder tujuan APK hasil unduhan
  if [ -d /storage/emulated/0/Download ] && [ -w /storage/emulated/0/Download ]; then echo /storage/emulated/0/Download
  elif [ -n "$PROJECT" ] && [ -w "$PROJECT" ]; then echo "$PROJECT"
  else echo "$HOME"; fi
}
header() {
  local em="$GHMAIL"
  [ -z "$em" ] && [ -n "$GHUSER" ] && em="${GHUSER}@users.noreply.github.com"
  clear; line; center "GITHUB APK UPLOADER"; line
  kv Folder "${PROJECT:-${Y}(belum dipilih)${N}}"
  kv Unduh  "$(apk_dir)"
  kv Repo   "${REPO:-${Y}(belum diatur)${N}}"
  kv Branch "$BRANCH"
  kv User   "${GHUSER:-${Y}(belum diatur)${N}}"
  kv Email  "${em:-${Y}(belum diatur)${N}}"
  if [ -n "$TOKEN" ]; then kv Token "$(mask "$TOKEN")"; else kv Token "${Y}(belum ada)${N}"; fi
  kv Mode   "$([ "$SYNC" = 2 ] && echo 'sinkron penuh' || echo 'tambah/timpa (aman)')"
  kv Pesan  "$MSG"
  kv Data   "${SYNCFILES:-(tidak dipakai)}"
  line
}

# ---------------------------------------------------------------- 1. pilih direktori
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
pick_dir() {
  [ -d /storage/emulated/0 ] || [ -d /sdcard ] || { command -v termux-setup-storage >/dev/null && { info "Meminta izin penyimpanan..."; termux-setup-storage; sleep 3; }; }
  local cur="" page=0 per=30 i d a p files hint total start top
  local dirs=()
  while true; do
    title "Pilih folder proyek"
    if [ -z "$cur" ]; then
      build_roots
      for ((i=0; i<${#RP[@]}; i++)); do
        item "$((i+1))" "${RL[$i]}  ${D}${RP[$i]}${N}"
      done
      line
      keys "angka=buka" "n=batal"
      keys "g=ketik path manual"
      read -r -p "Masukkan pilihan: " a
      case "${a,,}" in
        n) return ;;
        g) read -r -p " Path: " p; p="${p/#\~/$HOME}"; if [ -d "$p" ]; then cur="$(cd "$p" && pwd)"; page=0; else err "Folder tidak ada"; sleep 1; fi ;;
        ''|*[!0-9]*) ;;
        *) if [ "$a" -ge 1 ] && [ "$a" -le "${#RP[@]}" ]; then cur="${RP[$((a-1))]}"; page=0; fi ;;
      esac
      continue
    fi
    printf 'Folder  : %s%s%s\n' "$G" "$cur" "$N"
    files=$(find "$cur" -maxdepth 1 -type f 2>/dev/null | wc -l)
    hint=""; [ -d "$cur/app/src/main" ] && hint="  ${G}✔ proyek Android${N}"
    printf 'Isi     : %s%s file%s%s\n' "$G" "$files" "$N" "$hint"
    line
    dirs=()
    while IFS= read -r d; do dirs+=("$d"); done < <(find "$cur" -mindepth 1 -maxdepth 1 -type d ! -name '.*' 2>/dev/null | sort)
    total=${#dirs[@]}; start=$((page*per))
    [ "$total" -eq 0 ] && printf ' %s(tidak ada sub-folder)%s\n' "$D" "$N"
    for ((i=start; i<total && i<start+per; i++)); do item "$((i+1))" "$(basename "${dirs[$i]}")/"; done
    [ "$total" -gt $((start+per)) ] && printf ' %s  +  halaman berikutnya%s\n' "$D" "$N"
    [ "$page" -gt 0 ] && printf ' %s  -  halaman sebelumnya%s\n' "$D" "$N"
    line
    keys "angka=masuk" "y=pilih ini"
    keys "b=naik" "s=penyimpanan"
    keys "h=home" "g=path" "n=batal"
    read -r -p "Masukkan pilihan: " a
    case "${a,,}" in
      y) if [ "$cur" != "$PROJECT" ]; then PROJECT="$cur"; load_proj; fi
         save_conf; ok "Proyek: $(short "$PROJECT")"
         if [ -n "$REPO" ]; then info "Repo: $REPO"; else warn "Repo belum diatur (menu 2 > 1)."; fi
         sleep 1; return ;;
      n) return ;;
      b) build_roots; top=0; for p in "${RP[@]}"; do [ "$p" = "$cur" ] && top=1; done
         if [ "$top" = 1 ] || [ "$cur" = "/" ]; then cur=""; else cur="$(dirname "$cur")"; fi; page=0 ;;
      s) cur=""; page=0 ;;
      h) cur="$HOME"; page=0 ;;
      g) read -r -p " Path: " p; p="${p/#\~/$HOME}"; if [ -d "$p" ]; then cur="$(cd "$p" && pwd)"; page=0; else err "Folder tidak ada"; sleep 1; fi ;;
      +) [ "$total" -gt $((start+per)) ] && page=$((page+1)) ;;
      -) [ "$page" -gt 0 ] && page=$((page-1)) ;;
      ''|*[!0-9]*) ;;
      *) if [ "$a" -ge 1 ] && [ "$a" -le "$total" ]; then cur="${dirs[$((a-1))]}"; page=0; fi ;;
    esac
  done
}

# ---------------------------------------------------------------- 2. akun
account_menu() {
  local a t y
  while true; do
    header
    center "PENGATURAN AKUN"; line
    item 1 "Repo"
    item 2 "Branch"
    item 3 "Username"
    item 4 "Email Commit"
    item 5 "Token (PAT)"
    item 6 "Pesan Commit"
    item 7 "Ganti Mode Upload"
    item 8 "Tes Koneksi"
    item 9 "Hapus Token"
    item 10 "File Data Sinkron"
    item 0 "Kembali"
    line
    read -r -p "Masukkan pilihan (0-10): " a
    case "$a" in
      1) ask "Repo (contoh pemilik/nama-repo)" "$REPO";REPO="${REPLY#https://github.com/}"; REPO="${REPO%.git}"
         [ -z "$GHUSER" ] && GHUSER="${REPO%%/*}"; save_conf ;;
      2) ask "Branch" "$BRANCH"; BRANCH="$REPLY"; save_conf ;;
      3) ask "Username" "$GHUSER"; GHUSER="$REPLY"; [ -z "$GHMAIL" ] && GHMAIL="${GHUSER}@users.noreply.github.com"; save_conf ;;
      4) ask "Email" "${GHMAIL:-${GHUSER}@users.noreply.github.com}"; GHMAIL="$REPLY"; save_conf ;;
      5) echo
         info "Buat token: GitHub > Settings > Developer settings > Personal access tokens"
         info "Classic     : centang repo + workflow"
         info "Fine-grained: Contents RW, Actions Read, Workflows RW"
         read -r -s -p " Tempel token (tidak terlihat): " t; echo
         if [ -n "$t" ]; then TOKEN="$t"; save_conf; ok "Token disimpan."; fi; sleep 1 ;;
      6) ask "Pesan commit" "$MSG"; MSG="$REPLY"; save_conf ;;
      7) [ "$SYNC" = 2 ] && SYNC=1 || SYNC=2; save_conf ;;
      8) test_conn; pause ;;
      9) read -r -p " Hapus token? (y/N) " y; if [ "${y,,}" = y ]; then TOKEN=""; save_conf; ok "Token dihapus."; sleep 1; fi ;;
      10) echo
         info "File data = file (mis. data.json) yang diunduh"
         info "dari repo sumber ke folder proyek ini."
         info "Pisahkan nama dengan spasi. Ketik - untuk kosongkan."
         ask "Nama file" "$SYNCFILES"; SYNCFILES="$REPLY"; [ "$SYNCFILES" = "-" ] && SYNCFILES=""
         ask "Repo sumber, pemilik/repo[@branch] (kosong = repo proyek)" "$SYNCREPO"; SYNCREPO="$REPLY"; [ "$SYNCREPO" = "-" ] && SYNCREPO=""
         save_conf ;;
      0) return ;;
    esac
  done
}
test_conn() {
  echo
  if [ -z "$REPO" ] || [ -z "$TOKEN" ]; then err "Isi repo dan token dulu."; return; fi
  need git git
  info "Mengecek akses ke $REPO ..."
  if git ls-remote "$(auth_url)" >/dev/null 2>&1; then ok "Repo bisa diakses."
  else err "Gagal. Cek nama repo, username, atau izin token."; fi
}

# ---------------------------------------------------------------- file data (opsional, per proyek)
sync_json() { # unduh file data (SYNCFILES) dari repo sumber ke folder proyek
  need_cfg || return 1
  if [ -z "$SYNCFILES" ]; then
    warn "Belum ada file data yang diatur untuk proyek ini."
    info "Atur di menu 2 > 10 (File Data Sinkron)."; return 1
  fi
  need curl curl
  local dr="" db="" f tmp rt lt t y x o r cf="$PROJECT/apk.config.json"
  local dests=()
  if [ -n "$SYNCREPO" ]; then
    dr="${SYNCREPO%%@*}"; case "$SYNCREPO" in *@*) db="${SYNCREPO#*@}" ;; esac
  elif [ -f "$cf" ]; then
    x=$(grep -o 'raw.githubusercontent.com/[^/"]*/[^/"]*/[^/"]*' "$cf" | head -1)
    [ -n "$x" ] && { IFS=/ read -r _ o r db <<<"$x"; dr="$o/$r"; }
  fi
  dr="${dr:-$REPO}"; db="${db:-$BRANCH}"
  info "Sumber: $dr ($db)"
  for f in $SYNCFILES; do
    tmp="$(mktemp)"
    if curl -fsS -H "Authorization: Bearer $TOKEN" -H "Accept: application/vnd.github.raw" \
         "https://api.github.com/repos/$dr/contents/$f?ref=$db" -o "$tmp" 2>/dev/null; then
      rt=$(jts < "$tmp"); rt=${rt:-0}
      dests=()
      while IFS= read -r t; do [ -n "$t" ] && dests+=("$t"); done < <(find "$PROJECT" \( -name .git -o -name build -o -name node_modules \) -prune -o -type f -name "$(basename "$f")" -print 2>/dev/null)
      [ ${#dests[@]} -eq 0 ] && dests=("$PROJECT/$f")
      for t in "${dests[@]}"; do
        if [ ! -f "$t" ]; then
          mkdir -p "$(dirname "$t")"; cp "$tmp" "$t"; ok "$f dibuat: ${t#$PROJECT/}"
          continue
        fi
        lt=$(jts < "$t"); lt=${lt:-0}
        if [ "$rt" -gt 0 ] || [ "$lt" -gt 0 ]; then      # file punya penanda "ts": bandingkan versi
          if [ "$rt" -gt "$lt" ]; then cp "$tmp" "$t"; ok "$f diperbarui: ${t#$PROJECT/}  ${D}(ts $lt → $rt)${N}"
          else printf '  %s=%s %s sudah terbaru: %s\n' "$D" "$N" "$f" "${t#$PROJECT/}"; fi
        elif [ "$(cksum < "$tmp")" = "$(cksum < "$t")" ]; then
          printf '  %s=%s %s sama dengan repo: %s\n' "$D" "$N" "$f" "${t#$PROJECT/}"
        else
          warn "$f berbeda dari repo: ${t#$PROJECT/}"
          read -r -p " Timpa dengan versi repo? (y/N) " y
          if [ "${y,,}" = y ]; then cp "$tmp" "$t"; ok "$f diperbarui: ${t#$PROJECT/}"; fi
        fi
      done
    else
      err "$f gagal diambil dari $dr ($db). Cek nama file/repo dan izin token (Contents: Read)."
    fi
    rm -f "$tmp"
  done
}
jts() { grep -m1 -o '"ts": *[0-9]*' | grep -o '[0-9]*$'; }   # ambil nilai "ts" dari JSON (stdin)

# ---------------------------------------------------------------- 3/4. upload
show_changes() {
  local n
  git --no-pager diff --cached --name-status | head -n 40 | while IFS=$'\t' read -r s f; do
    case "$s" in
      A) t="${G}+ baru ${N}" ;;
      M) t="${Y}~ ubah ${N}" ;;
      D) t="${R}- hapus${N}" ;;
      *) t="${C}? ${s}${N}" ;;
    esac
    printf '  %s  %s\n' "$t" "$f"
  done
  n=$(git diff --cached --name-only | wc -l)
  [ "$n" -gt 40 ] && printf '  %s... dan %d lainnya%s\n' "$D" "$((n-40))" "$N"
  line
  info "Total: $n file berubah"
}
# do_upload [dry]  (dry = hanya tampilkan perubahan)
do_upload() {
  local dry="$1"
  echo
  need_cfg || return 1
  need git git; need tar tar
  local mode="$SYNC"
  if [ -z "$dry" ]; then
    printf ' %sMode upload%s\n' "$B" "$N"
    item 1 "tambah/timpa saja (aman)"
    item 2 "sinkron penuh (hapus file repo yang tak ada di lokal)"
    ask "Pilih mode" "$mode"; mode="$REPLY"
    echo
  fi
  local T; T="$(mktemp -d "${TMPDIR:-$PREFIX/tmp}/ghup.XXXXXX")"
  info "Mengambil repo..."
  if git clone -q --depth 1 --branch "$BRANCH" "$(auth_url)" "$T/r" 2>/dev/null; then :
  elif git ls-remote "$(auth_url)" >/dev/null 2>&1; then
    rm -rf "$T/r"
    if git clone -q --depth 1 "$(auth_url)" "$T/r" 2>/dev/null; then git -C "$T/r" checkout -q -b "$BRANCH"
    else mkdir -p "$T/r"; git -C "$T/r" init -q; git -C "$T/r" checkout -q -b "$BRANCH"; fi
    warn "Branch '$BRANCH' belum ada, akan dibuat."
  else
    err "Tidak bisa mengakses repo. Cek menu 2 > 8 (tes koneksi)."; rm -rf "$T"; return 1
  fi
  cd "$T/r" || return 1
  git remote remove origin 2>/dev/null; git remote add origin "$(clean_url)"
  if [ "$mode" = 2 ]; then find . -mindepth 1 -maxdepth 1 ! -name .git -exec rm -rf {} +; fi
  local ex=() e; for e in $EXCL; do ex+=("--exclude=$e"); done
  tar -C "$PROJECT" "${ex[@]}" -cf - . | tar -C "$T/r" -xf -
  git config user.name "$GHUSER"; git config user.email "${GHMAIL:-${GHUSER}@users.noreply.github.com}"
  # file data (SYNCFILES): jangan menimpa versi di repo yang "ts"-nya lebih baru dari salinan lokal
  local jf lt2 rt2 sf
  for sf in $SYNCFILES; do
    while IFS= read -r jf; do
      jf="${jf#./}"
      if [ -f "$jf" ] && git cat-file -e "HEAD:$jf" 2>/dev/null; then
        lt2=$(jts < "$jf"); rt2=$(git show "HEAD:$jf" | jts)
        if [ "${rt2:-0}" -gt "${lt2:-0}" ]; then git checkout -q HEAD -- "$jf"; warn "$jf di repo lebih baru, dipertahankan."; fi
      fi
    done < <(find . -path ./.git -prune -o -type f -name "$(basename "$sf")" -print)
  done
  git add -A
  if git diff --cached --quiet; then ok "Tidak ada perubahan. Repo sudah sama dengan folder proyek."; cd "$HOME"; rm -rf "$T"; return 2; fi
  printf ' %sPerubahan%s\n' "$B" "$N"
  show_changes
  local big; big=$(find . -path ./.git -prune -o -type f -size +95M -print)
  if [ -n "$big" ]; then err "File lebih dari 95MB (ditolak GitHub):"; echo "$big"; cd "$HOME"; rm -rf "$T"; return 1; fi
  if [ -n "$dry" ]; then cd "$HOME"; rm -rf "$T"; return 0; fi
  echo
  ask "Pesan commit" "$MSG"; local cm="$REPLY"
  read -r -p " Upload sekarang? (Y/n) " y
  if [ "${y,,}" = n ]; then warn "Dibatalkan."; cd "$HOME"; rm -rf "$T"; return 1; fi
  git commit -q -m "$cm" && info "Mengunggah..."
  if git push -q "$(auth_url)" "HEAD:refs/heads/$BRANCH"; then
    ok "Berhasil diunggah ke $REPO ($BRANCH)."
    cd "$HOME"; rm -rf "$T"; return 0
  else
    err "Push gagal. Penyebab umum: token tanpa izin repo/workflow, atau branch dilindungi."
    cd "$HOME"; rm -rf "$T"; return 1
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
  local c="$Y" st="$RUN_STATUS" cn="$RUN_CONC"
  case "$st" in queued) st="antre" ;; in_progress) st="berjalan" ;; completed) st="selesai" ;; esac
  case "$cn" in
    success) c="$G"; cn="sukses" ;;
    failure) c="$R"; cn="gagal" ;;
    cancelled) c="$R"; cn="dibatalkan" ;;
    null|"") cn="-" ;;
  esac
  kv Build "#$RUN_ID"
  kv Status "${c}${st}${N}"
  kv Hasil "${c}${cn}${N}"
  kv Link "$RUN_URL"
}
build_status() { # build_status [watch]
  echo
  need_cfg || return 1; need curl curl
  latest_run || { err "Gagal membaca status (token perlu izin Actions: Read, atau belum ada build)."; return 1; }
  if [ "$1" = watch ]; then
    info "Memantau build... (Ctrl+C untuk berhenti)"
    while [ "$RUN_STATUS" != completed ]; do
      printf '\r %sBuild #%s: %s   %s' "$D" "$RUN_ID" "$RUN_STATUS" "$N"
      sleep 15; latest_run || break
    done
    printf '\r%*s\r' "$W" ''
  fi
  show_run
  [ "$RUN_CONC" = success ]
}

# Ekstrak zip: unzip -> python3 -> bsdtar (unzip yang mengembalikan kode 1 = hanya peringatan, tetap dianggap OK)
unzip_any() { # unzip_any file.zip folder
  local rc; mkdir -p "$2"
  if command -v unzip >/dev/null 2>&1; then
    unzip -qo "$1" -d "$2" >/dev/null 2>&1; rc=$?
    [ "$rc" -le 1 ] && return 0
  fi
  if command -v python3 >/dev/null 2>&1; then
    python3 -c 'import sys,zipfile; zipfile.ZipFile(sys.argv[1]).extractall(sys.argv[2])' "$1" "$2" 2>/dev/null && return 0
  fi
  if command -v bsdtar >/dev/null 2>&1; then bsdtar -xf "$1" -C "$2" 2>/dev/null && return 0; fi
  return 1
}
# Pilih APK terbaik dari daftar (stdin): release (bertanda tangan) > bukan unsigned > sisanya
pick_apk() {
  local all; all=$(sort)
  printf '%s\n' "$all" | grep -iE 'release[^/]*\.apk$' | grep -vi 'unsigned' | head -n1 | grep . && return
  printf '%s\n' "$all" | grep -vi 'unsigned' | head -n1 | grep . && return
  printf '%s\n' "$all" | head -n1
}
# Periksa APK; cetak satu masalah per baris (kosong = tampak normal)
check_apk() { # check_apk file.apk
  local f="$1" lst sz
  sz=$(wc -c < "$f" 2>/dev/null); sz=${sz:-0}
  [ "$sz" -lt 100000 ] && echo "ukuran terlalu kecil ($sz byte), file kemungkinan rusak"
  if command -v unzip >/dev/null 2>&1; then
    unzip -tq "$f" >/dev/null 2>&1 || { echo "isi APK rusak (zip tidak valid)"; return; }
    lst=$(unzip -l "$f" 2>/dev/null)
    echo "$lst" | grep -q 'AndroidManifest.xml' || echo "tidak ada AndroidManifest.xml"
  fi
}
# Cari file .apk di folder hasil ekstrak (di subfolder mana pun; zip di dalam zip ikut dibuka)
find_apk() { # find_apk folder -> cetak path apk pertama
  local f zs z
  f=$(find "$1" -type f -iname '*.apk' 2>/dev/null | pick_apk)
  if [ -z "$f" ]; then
    zs=$(find "$1" -type f -iname '*.zip' 2>/dev/null)
    while IFS= read -r z; do [ -n "$z" ] && unzip_any "$z" "${z%.zip}_x"; done <<<"$zs"
    f=$(find "$1" -type f -iname '*.apk' 2>/dev/null | pick_apk)
  fi
  [ -n "$f" ] && printf '%s\n' "$f"
}
# Nama dasar file APK: nama artifact (mis. TOKO-BERAS-APK) > nama folder proyek > nama repo
proj_name() { # proj_name "nama-artifact"
  local n="$1"
  case "${n,,}" in apk|app|build|artifact|artifacts|android|app-debug|app-release) n="" ;; esac
  [ -z "$n" ] && [ -n "$PROJECT" ] && n="$(basename "$PROJECT")"
  [ -z "$n" ] && n="${REPO##*/}"
  n=$(printf '%s' "$n" | tr -c 'A-Za-z0-9._-' '-' | sed 's/^-*//;s/-*$//')
  printf '%s' "${n:-app}"
}
download_apk() {
  echo
  need_cfg || return 1; need curl curl; need unzip unzip
  latest_run || { err "Tidak bisa membaca build terakhir."; return 1; }
  if [ "$RUN_CONC" != success ]; then err "Build terakhir belum sukses."; show_run; return 1; fi
  info "Build #$RUN_ID: mengambil daftar artifact..."
  local list urls names aname u z x code apk n=0 out="$PROJECT" T
  list=$(api "/repos/$REPO/actions/runs/$RUN_ID/artifacts") || { err "Gagal membaca artifact (token perlu izin Actions: Read)."; return 1; }
  urls=$(printf '%s' "$list" | grep -o '"archive_download_url": *"[^"]*"' | sed 's/.*: *"//;s/"$//')
  names=$(printf '%s' "$list" | grep -o '"name": *"[^"]*"' | sed 's/.*: *"//;s/"$//')
  [ -n "$urls" ] || { err "Build ini tidak punya artifact (mungkin sudah kedaluwarsa)."; return 1; }
  [ -w "$out" ] || { warn "Folder proyek tidak bisa ditulis, APK disimpan di Home."; out="$HOME"; }
  T="$(mktemp -d "${TMPDIR:-$PREFIX/tmp}/apk.XXXXXX")"
  apk=""
  while IFS= read -r u; do
    [ -n "$u" ] || continue
    n=$((n+1)); z="$T/a$n.zip"; x="$T/x$n"
    info "Mengunduh artifact $n..."
    code=$(curl -sSL -w '%{http_code}' -H "Authorization: Bearer $TOKEN" -o "$z" "$u" 2>/dev/null)
    if [ "$code" != 200 ]; then
      case "$code" in
        401|403) warn "Ditolak ($code): token perlu izin Actions: Read." ;;
        404|410) warn "Artifact tidak ada / kedaluwarsa ($code). Jalankan build baru." ;;
        *)       warn "Unduh gagal (kode $code)." ;;
      esac
      continue
    fi
    if [ "$(head -c2 "$z" 2>/dev/null)" != "PK" ]; then
      warn "File bukan zip. Isi: $(head -c 120 "$z" | tr '\n' ' ')"; continue
    fi
    info "Mengekstrak..."
    unzip_any "$z" "$x" || { warn "Ekstrak gagal (zip rusak?)."; continue; }
    aname=$(printf '%s\n' "$names" | sed -n "${n}p")
    apk=$(find_apk "$x") && [ -n "$apk" ] && break
    warn "Tidak ada file .apk di artifact $n."
  done <<<"$urls"
  if [ -z "$apk" ]; then
    err "APK tidak ditemukan. Cek workflow: artifact harus berisi file .apk."
    rm -rf "$T"; return 1
  fi
  local cnt; cnt=$(find "$x" -type f -iname '*.apk' 2>/dev/null | wc -l)
  [ "$cnt" -gt 1 ] && info "Artifact berisi $cnt APK, dipakai: $(basename "$apk")"
  # simpan di folder Download (bisa dibaca installer Android); jika tidak ada, di folder proyek
  local base dir dest prob pl
  base=$(proj_name "$aname"); dir="$out"
  [ -d /storage/emulated/0/Download ] && [ -w /storage/emulated/0/Download ] && dir=/storage/emulated/0/Download
  dest="$dir/$base-$RUN_ID.apk"
  if ! cp "$apk" "$dest" 2>/dev/null; then
    warn "Tidak bisa menulis ke $(short "$dir"), disimpan di $(short "$out")."
    dest="$out/$base-$RUN_ID.apk"
    cp "$apk" "$dest" || { err "Gagal menyalin APK ke $out"; rm -rf "$T"; return 1; }
  fi
  chmod 644 "$dest" 2>/dev/null
  rm -rf "$T"   # hapus zip unduhan & hasil ekstrak sementara (APK di folder tujuan tetap ada)
  ok "APK terunduh"
  kv Nama "$(basename "$dest")"
  kv Lokasi "$(dirname "$dest")"
  kv Ukuran "$(du -h "$dest" | cut -f1)"
  prob=$(check_apk "$dest")
  if [ -n "$prob" ]; then
    echo; warn "Periksa file ini:"
    while IFS= read -r pl; do [ -n "$pl" ] && printf '    - %s\n' "$pl"; done <<<"$prob"
  fi
  return 0
}
one_shot() {
  echo
  need_cfg || return 1; need curl curl
  if [ -n "$SYNCFILES" ]; then sync_json; echo; fi
  local before="" r t=0
  latest_run && before="$RUN_ID"
  do_upload; r=$?
  if [ $r -eq 2 ]; then info "Tidak ada perubahan, memakai build terakhir."
  elif [ $r -ne 0 ]; then return 1
  else
    info "Menunggu build baru dimulai..."
    while [ $t -lt 12 ]; do sleep 5; latest_run && [ "$RUN_ID" != "$before" ] && break; t=$((t+1)); done
    [ "$RUN_ID" = "$before" ] && warn "Build baru belum terlihat (workflow hanya jalan untuk branch main/master)."
  fi
  build_status watch && download_apk
}
history() {
  echo
  need_cfg || return 1; need curl curl
  info "10 commit terakhir ($BRANCH)"; echo
  api "/repos/$REPO/commits?sha=$BRANCH&per_page=10" | grep -o '"message": *"[^"]*"' | sed 's/"message": *"//;s/"$//' | nl -w3 -s'  '
}
excl_menu() {
  local a i e p k n new
  while true; do
    header; center "PENGECUALIAN FILE"; line
    i=0; for e in $EXCL; do i=$((i+1)); item "$i" "$e"; done
    line
    keys "a=tambah" "d=hapus nomor"
    keys "r=reset" "0=kembali"
    read -r -p "Masukkan pilihan: " a
    case "$a" in
      a) read -r -p " Pola (contoh *.log atau nama folder): " p; [ -n "$p" ] && EXCL="$EXCL $p"; save_conf ;;
      d) read -r -p " Nomor: " k; n=0; new=""; for e in $EXCL; do n=$((n+1)); [ "$n" != "$k" ] && new="$new $e"; done; EXCL="${new# }"; save_conf ;;
      r) EXCL=".git .gradle build local.properties *.apk node_modules"; save_conf ;;
      0) return ;;
    esac
  done
}

# ---------------------------------------------------------------- menu utama
while true; do
  header
  item 1  "Folder Proyek"
  item 2  "Akun & Repo"
  item 3  "Upload & Update"
  item 4  "Lihat Perubahan"
  item 5  "Status Build"
  item 6  "Unduh APK"
  item 7  "Upload + Build + Unduh"
  item 8  "Riwayat Commit"
  item 9  "Pengecualian File"
  item 10 "Sinkron File Data"
  item 0  "Keluar"
  line
  read -r -p "Masukkan pilihan (0-10): " m
  case "$m" in
    1) pick_dir ;;
    2) account_menu ;;
    3) do_upload; pause ;;
    4) do_upload dry; pause ;;
    5) read -r -p " Pantau sampai selesai? (y/N) " y; if [ "${y,,}" = y ]; then build_status watch; else build_status; fi; pause ;;
    6) download_apk; pause ;;
    7) one_shot; pause ;;
    8) history; pause ;;
    9) excl_menu ;;
    10) title "SINKRON FILE DATA"
        info "Unduh file data dari repo sumber"
        info "ke folder proyek (jika lebih baru)."
        echo; sync_json; pause ;;
    0|q) exit 0 ;;
  esac
done
