#!/bin/bash
# ==========================================
# 🌟 TERMUX MENU BY CORRODEDVOMIT
# 🙏 EDIT BY MARNEZ (Versi Custom Request)
# ==========================================
#
# Menu launcher. Semua tool berdiri sendiri sebagai script .sh terpisah
# (ram.sh, adb.sh, linux.sh, dst). Taruh di ~/MenuTx lalu daftarkan lewat
# menu [e] -> [s] (tambah semua). Folder Python yang punya main.py tampil otomatis.

REPO_LIST="$HOME/.termux_repos"
CUSTOM_TOOLS_FILE="$HOME/.termux_custom_tools"
MENU_TX_DIR="$HOME/MenuTx"

# -------------------------
# Helper umum
# -------------------------
err()   { echo -e "\e[31m❌ $*\e[0m"; }
ok()    { echo -e "\e[32m✅ $*\e[0m"; }
warn()  { echo -e "\e[33m⚠️  $*\e[0m"; }
pause() { read -r -p "${1:-ENTER...}" _ || true; }
# Input aman:
#  - Ctrl+C di prompt  -> dianggap input kosong (menu tidak mati)
#  - EOF / Ctrl+D      -> keluar bersih (bukan loop tanpa henti)
ask() {
  local _rc
  read -r -p "$1" "$2"; _rc=$?
  if [ "$_rc" -gt 128 ]; then printf -v "$2" ''; echo
  elif [ "$_rc" -ne 0 ]; then echo; exit 0; fi
  return 0
}
is_num() { [[ "$1" =~ ^[0-9]{1,6}$ ]]; }
trim()   { local s="$1"; s="${s#"${s%%[![:space:]]*}"}"; s="${s%"${s##*[![:space:]]}"}"; printf '%s' "$s"; }
# Nama folder aman untuk dipakai di path (cegah '..', '/', karakter aneh)
valid_folder() { [[ "$1" =~ ^[A-Za-z0-9_][A-Za-z0-9._-]*$ ]]; }
# Label menu: trim, '|' diganti '-' (pemisah file config), kosong -> default
clean_label() { local l; l="$(trim "$1")"; l="${l//|/-}"; printf '%s' "${l:-$2}"; }

# Tulis stdin ke file secara atomik (file lama tidak rusak bila proses terhenti)
atomic_write() {
  local target="$1" tmp
  tmp=$(mktemp "${target}.XXXXXX") || return 1
  if cat > "$tmp"; then mv -f "$tmp" "$target"; else rm -f "$tmp"; return 1; fi
}

# Pastikan file-file config ada
for f in "$REPO_LIST" "$CUSTOM_TOOLS_FILE"; do
  touch "$f" 2>/dev/null || { err "Gagal akses $f"; exit 1; }
done
unset f

# Aktifkan nullglob
shopt -s nullglob

# parse_selection "<input>" <jumlah>
# Isi SEL = indeks 0-based unik terurut, SEL_BAD = token tak valid.
# Format: "1 3 4" / "1,3,4" ; "s" / "semua" / "all" / "*" = semua.
parse_selection() {
  local input="${1//,/ }" max="$2" tok i toks=()
  local -A seen=()
  SEL=(); SEL_BAD=()
  case "${input,,}" in
    s|semua|all|\*) for ((i=0; i<max; i++)); do SEL+=("$i"); done; return 0 ;;
  esac
  read -ra toks <<< "$input"      # tanpa globbing
  for tok in "${toks[@]}"; do
    if is_num "$tok" && [ "$((10#$tok))" -ge 1 ] && [ "$((10#$tok))" -le "$max" ]; then
      i=$((10#$tok - 1))
      [ -n "${seen[$i]:-}" ] && continue
      seen[$i]=1; SEL+=("$i")
    else
      SEL_BAD+=("$tok")
    fi
  done
  [ ${#SEL[@]} -gt 1 ] && mapfile -t SEL < <(printf '%s\n' "${SEL[@]}" | sort -n)
  return 0
}

# -------------------------
# Helper daftar repo (REPO_LIST: folder|url)
# -------------------------
repo_list_has()    { T="$1" awk -F'|' '$1==ENVIRON["T"]{f=1} END{exit !f}' "$REPO_LIST"; }
repo_list_remove() { T="$1" awk -F'|' '$1!=ENVIRON["T"]' "$REPO_LIST" | atomic_write "$REPO_LIST"; }

# Scan folder di $HOME yang punya main.py -> PY_TOOLS_FOLDERS
scan_py_tools() {
  PY_TOOLS_FOLDERS=()
  local d
  for d in "$HOME"/*/; do
    [ -f "${d}main.py" ] || continue
    d="${d%/}"
    PY_TOOLS_FOLDERS+=("${d##*/}")
  done
}

# -------------------------
# Custom Tools (.sh)
# -------------------------
# Semua entri dimuat, termasuk yang file-nya hilang (ditandai di menu), supaya
# daftar tidak terhapus permanen hanya karena storage sementara tidak terbaca.
load_custom_tools() {
  CUSTOM_TOOLS_LABELS=()
  CUSTOM_TOOLS_PATHS=()
  local label path
  while IFS='|' read -r label path; do
    [ -z "$label" ] && continue
    [ -z "$path" ] && continue
    CUSTOM_TOOLS_LABELS+=("$label")
    CUSTOM_TOOLS_PATHS+=("$path")
  done < "$CUSTOM_TOOLS_FILE"
}

save_custom_tools() {
  local i
  for i in "${!CUSTOM_TOOLS_LABELS[@]}"; do
    printf '%s|%s\n' "${CUSTOM_TOOLS_LABELS[$i]}" "${CUSTOM_TOOLS_PATHS[$i]}"
  done | atomic_write "$CUSTOM_TOOLS_FILE"
}

tool_mark() { [ -f "${CUSTOM_TOOLS_PATHS[$1]}" ] || printf ' ⚠️ (file hilang)'; }

list_tools() {
  local i
  for i in "${!CUSTOM_TOOLS_LABELS[@]}"; do
    echo -e "  \e[36m[$((i+1))]\e[0m ${CUSTOM_TOOLS_LABELS[$i]} (\e[90m${CUSTOM_TOOLS_PATHS[$i]}\e[0m)$(tool_mark "$i")"
  done
}

# Menu e
add_custom_tool() {
  echo
  echo -e "\e[1;33m[ Tambah Script .sh ke Tools ]\e[0m"

  local EXCLUDE=("menu.sh")   # menu ini sendiri jangan ditawarkan
  local sh_files=() f fname p ex skip choice manual_path selected_file default_label label n

  if [ -d "$MENU_TX_DIR" ]; then
    echo -e "Scanning \e[32m$MENU_TX_DIR\e[0m untuk file .sh ..."
    echo
    for f in "$MENU_TX_DIR"/*.sh; do
      [ -f "$f" ] || continue
      fname="${f##*/}"

      skip=false
      for ex in "${EXCLUDE[@]}"; do
        [ "$fname" = "$ex" ] && { skip=true; break; }
      done
      $skip && continue

      # Sudah terdaftar -> tampil abu-abu TANPA nomor
      for p in "${CUSTOM_TOOLS_PATHS[@]}"; do
        [ "$p" = "$f" ] && { skip=true; break; }
      done
      if $skip; then
        echo -e "      \e[90m$fname (sudah terdaftar)\e[0m"
        continue
      fi

      sh_files+=("$f")
      echo -e "  \e[36m[${#sh_files[@]}]\e[0m $fname"
    done
  else
    warn "Direktori $MENU_TX_DIR tidak ditemukan."
  fi

  [ ${#sh_files[@]} -eq 0 ] && warn "Tidak ada file .sh baru di MenuTx."

  echo
  echo -e "  \e[36m[nomor]\e[0m satu/lebih, contoh: 1 3    \e[36m[s]\e[0m semua"
  echo -e "  \e[36m[p]\e[0m path manual                    \e[36m[0]\e[0m batal"
  echo
  ask "Pilih: " choice
  choice="$(trim "$choice")"

  if [[ "$choice" =~ ^[Pp]$ ]]; then
    read -r -e -p "Path file .sh: " manual_path || return
    manual_path="${manual_path/#\~/$HOME}"
    if [ ! -f "$manual_path" ]; then
      err "File tidak ditemukan: $manual_path"; pause; return
    fi
    case "$manual_path" in
      *.sh) ;;
      *) err "File harus berekstensi .sh"; pause; return ;;
    esac
    selected_file="$(cd "$(dirname "$manual_path")" && pwd)/$(basename "$manual_path")"
    for p in "${CUSTOM_TOOLS_PATHS[@]}"; do
      if [ "$p" = "$selected_file" ]; then
        warn "Script ini sudah terdaftar."; pause; return
      fi
    done
    default_label="$(basename "$selected_file" .sh)"
    ask "Label menu (default: $default_label): " label
    CUSTOM_TOOLS_LABELS+=("$(clean_label "$label" "$default_label")")
    CUSTOM_TOOLS_PATHS+=("$selected_file")
    save_custom_tools
    ok "Ditambahkan: ${CUSTOM_TOOLS_LABELS[-1]} -> $selected_file"
    pause; return
  fi

  if [ -z "$choice" ] || [ "$choice" = "0" ] || [ ${#sh_files[@]} -eq 0 ]; then
    echo "Batal."; pause; return
  fi

  parse_selection "$choice" "${#sh_files[@]}"
  [ ${#SEL_BAD[@]} -gt 0 ] && warn "Diabaikan (tidak valid): ${SEL_BAD[*]}"
  if [ ${#SEL[@]} -eq 0 ]; then
    echo "Batal atau pilihan tidak valid."; pause; return
  fi

  if [ ${#SEL[@]} -eq 1 ]; then
    selected_file="${sh_files[${SEL[0]}]}"
    default_label="$(basename "$selected_file" .sh)"
    ask "Label menu (default: $default_label): " label
    CUSTOM_TOOLS_LABELS+=("$(clean_label "$label" "$default_label")")
    CUSTOM_TOOLS_PATHS+=("$selected_file")
    ok "Ditambahkan: ${CUSTOM_TOOLS_LABELS[-1]} -> $selected_file"
  else
    for n in "${SEL[@]}"; do
      selected_file="${sh_files[$n]}"
      CUSTOM_TOOLS_LABELS+=("$(basename "$selected_file" .sh)")
      CUSTOM_TOOLS_PATHS+=("$selected_file")
      ok "Ditambahkan: ${CUSTOM_TOOLS_LABELS[-1]}"
    done
    echo -e "\e[90m(label bisa diubah lewat menu [g])\e[0m"
  fi
  save_custom_tools
  pause
}

# Menu f
delete_custom_tool() {
  if [ ${#CUSTOM_TOOLS_LABELS[@]} -eq 0 ]; then
    warn "Tidak ada custom tools untuk dihapus."; pause; return
  fi

  echo
  echo -e "\e[1;31m🗑️  HAPUS CUSTOM TOOLS\e[0m"
  echo
  list_tools
  echo
  local choice konf i n
  local -A del=()
  local new_labels=() new_paths=() names=()
  ask "Pilih nomor (contoh: 1 3, s = semua, 0 = batal): " choice
  choice="$(trim "$choice")"
  if [ -z "$choice" ] || [ "$choice" = "0" ]; then echo "Batal."; pause; return; fi

  parse_selection "$choice" "${#CUSTOM_TOOLS_LABELS[@]}"
  [ ${#SEL_BAD[@]} -gt 0 ] && warn "Diabaikan (tidak valid): ${SEL_BAD[*]}"
  if [ ${#SEL[@]} -eq 0 ]; then echo "Batal."; pause; return; fi

  for n in "${SEL[@]}"; do del[$n]=1; names+=("${CUSTOM_TOOLS_LABELS[$n]}"); done
  if [ ${#SEL[@]} -gt 1 ]; then
    ask "Hapus ${#SEL[@]} tools dari menu? (file aslinya TIDAK dihapus) (y/n): " konf
    [[ "$konf" =~ ^[Yy]$ ]] || { echo "Batal."; pause; return; }
  fi

  for i in "${!CUSTOM_TOOLS_LABELS[@]}"; do
    [ -n "${del[$i]:-}" ] && continue
    new_labels+=("${CUSTOM_TOOLS_LABELS[$i]}")
    new_paths+=("${CUSTOM_TOOLS_PATHS[$i]}")
  done
  CUSTOM_TOOLS_LABELS=("${new_labels[@]}")
  CUSTOM_TOOLS_PATHS=("${new_paths[@]}")
  save_custom_tools
  ok "Dihapus dari menu: ${names[*]}"
  pause
}

# Menu g
rename_custom_tool() {
  if [ ${#CUSTOM_TOOLS_LABELS[@]} -eq 0 ]; then
    warn "Belum ada custom tools."; pause; return
  fi
  echo
  echo -e "\e[1;33m✏️  UBAH LABEL TOOLS\e[0m"
  echo
  list_tools
  echo
  local choice new idx
  ask "Pilih nomor (0 batal): " choice
  if ! is_num "$choice" || [ "$((10#$choice))" -lt 1 ] || [ "$((10#$choice))" -gt ${#CUSTOM_TOOLS_LABELS[@]} ]; then
    echo "Batal."; pause; return
  fi
  idx=$((10#$choice - 1))
  ask "Label baru untuk '${CUSTOM_TOOLS_LABELS[$idx]}' (ENTER = tetap): " new
  new="$(clean_label "$new" "${CUSTOM_TOOLS_LABELS[$idx]}")"
  CUSTOM_TOOLS_LABELS[$idx]="$new"
  save_custom_tools
  ok "Label diubah: $new"
  pause
}

run_custom_tool() {
  local script_path="$1" label="$2"
  echo -e "\e[90m🚀 Menjalankan $label...\e[0m"
  if [ -f "$script_path" ]; then
    bash "$script_path"
  else
    err "File tidak ditemukan: $script_path"
  fi
  pause
}

# -------------------------
# Python Tool (jalan di subshell -> folder aktif menu tidak berubah)
# -------------------------
do_python_tool() {
  local folder="$1" py=python
  if [ -z "$folder" ] || [ ! -d "$HOME/$folder" ]; then
    err "Folder tidak ditemukan."; pause; return
  fi
  command -v python >/dev/null 2>&1 || py=python3
  echo -e "\e[90m🚀 Menjalankan $folder (main.py)...\e[0m"
  ( cd "$HOME/$folder" && "$py" main.py )
  pause
}

# -------------------------
# Repo (menu a, b, c, d)
# -------------------------
add_new_repo() {
  echo
  echo -e "\e[1;33m[ Tambah Repo Baru ]\e[0m"
  local repo_raw repo folder yn tmp
  ask "🌐 Masukkan URL Git repo: " repo_raw
  repo="$(trim "$repo_raw")"
  repo="${repo#git clone }"
  repo="${repo#git clone}"
  repo="${repo#git }"
  repo="$(trim "$repo")"
  repo="${repo%\"}"; repo="${repo#\"}"
  repo="${repo%\'}"; repo="${repo#\'}"
  repo="${repo%/}"
  if [[ -z "$repo" ]] || ! [[ "$repo" =~ ^(https?://|git@) ]]; then
    err "URL repo tidak valid."; pause; return
  fi

  folder="${repo##*[/:]}"
  folder="${folder%.git}"
  if ! valid_folder "$folder"; then
    err "Nama folder dari URL tidak valid: '$folder'"; pause; return
  fi

  if [ -d "$HOME/$folder" ]; then
    ask "Folder $folder sudah ada. Hapus dan timpa? (y/n): " yn
    [[ "$yn" =~ ^[Yy]$ ]] || return
  fi

  echo -e "\e[33m🔍 Meng-clone '$folder'...\e[0m"
  # Clone ke folder sementara dulu: folder lama baru diganti kalau clone berhasil
  tmp="$HOME/.${folder}.clone.$$"
  rm -rf "$tmp"
  if ! git clone "$repo" "$tmp"; then
    rm -rf "$tmp"; err "Gagal clone."; pause; return
  fi
  rm -rf "$HOME/$folder"
  mv "$tmp" "$HOME/$folder"

  if [ -f "$HOME/$folder/setup.sh" ]; then
    ask "🛠 Ada setup.sh di repo ini. Jalankan sekarang? (Y/n): " yn
    if [[ ! "$yn" =~ ^[Nn]$ ]]; then
      echo -e "\e[36m🛠 Menjalankan setup.sh...\e[0m"
      ( cd "$HOME/$folder" && bash setup.sh )
    fi
  fi

  repo_list_remove "$folder"
  printf '%s|%s\n' "$folder" "$repo" >> "$REPO_LIST"
  ok "Berhasil ditambahkan!"
  pause "ENTER untuk kembali..."
}

add_manual_repo() {
  echo
  echo -e "\e[1;33m[ Tambah Repo Manual (Folder Lokal) ]\e[0m"
  local input folder
  ask "📁 Masukkan nama folder di home: " input
  [ -z "$input" ] && return
  if [[ "$input" = /* ]]; then folder="$(basename "$input")"; else folder="$input"; fi
  if [[ -z "$folder" || "$folder" = "." || "$folder" = ".." || "$folder" = */* ]]; then
    err "Nama folder tidak valid."; pause; return
  fi
  if [ ! -d "$HOME/$folder" ]; then
    err "Folder '$folder' tidak ditemukan di $HOME."; pause; return
  fi
  if repo_list_has "$folder"; then
    warn "Folder sudah terdaftar."
  else
    printf '%s|manual\n' "$folder" >> "$REPO_LIST"
    ok "Folder '$folder' didaftarkan."
    [ -f "$HOME/$folder/main.py" ] || warn "Folder ini belum punya main.py, belum tampil di menu."
  fi
  pause "ENTER untuk kembali..."
}

delete_repo() {
  echo
  echo -e "\e[1;31m🗑️  HAPUS REPO DARI MENU\e[0m"
  scan_py_tools
  if [ ${#PY_TOOLS_FOLDERS[@]} -eq 0 ]; then
    echo "Tidak ada folder dengan main.py untuk dihapus."; pause; return
  fi
  local i num konf target
  for i in "${!PY_TOOLS_FOLDERS[@]}"; do echo "  [$((i+1))] ${PY_TOOLS_FOLDERS[$i]}"; done
  echo
  ask "Pilih nomor yang akan dihapus (0 batal): " num
  if ! is_num "$num" || [ "$((10#$num))" -lt 1 ] || [ "$((10#$num))" -gt ${#PY_TOOLS_FOLDERS[@]} ]; then
    echo "Batal atau pilihan tidak valid."; pause; return
  fi
  target="${PY_TOOLS_FOLDERS[$((10#$num - 1))]}"
  ask "⚠️ Hapus folder '$target' dan datanya? (y/n): " konf
  if [[ "$konf" =~ ^[Yy]$ ]]; then
    if [ -n "$target" ] && [ -d "$HOME/$target" ]; then
      rm -rf -- "${HOME:?}/$target"
    fi
    repo_list_remove "$target"
    ok "Terhapus."
  else
    echo "Batal."
  fi
  pause
}

update_repo() {
  echo
  echo -e "\e[36m🔄 Update Repo\e[0m"
  echo
  local repos=() d i choice n
  for d in "$HOME"/*/; do
    [ -d "${d}.git" ] && repos+=("${d%/}")
  done
  if [ ${#repos[@]} -eq 0 ]; then
    warn "Tidak ada repo git di $HOME."; pause; return
  fi
  for i in "${!repos[@]}"; do echo -e "  \e[36m[$((i+1))]\e[0m ${repos[$i]##*/}"; done
  echo
  ask "Pilih nomor (contoh: 1 3, ENTER = semua, 0 = batal): " choice
  choice="$(trim "$choice")"
  [ "$choice" = "0" ] && { echo "Batal."; pause; return; }
  [ -z "$choice" ] && choice="s"

  parse_selection "$choice" "${#repos[@]}"
  [ ${#SEL_BAD[@]} -gt 0 ] && warn "Diabaikan (tidak valid): ${SEL_BAD[*]}"
  if [ ${#SEL[@]} -eq 0 ]; then echo "Batal atau pilihan tidak valid."; pause; return; fi

  for n in "${SEL[@]}"; do
    echo -e "\e[33m📦 Updating ${repos[$n]##*/}...\e[0m"
    ( cd "${repos[$n]}" && git pull --ff-only )
  done
  ok "Selesai."
  pause
}

# ==========================================
# MENU UTAMA
# ==========================================
# Menu disimpan sebagai array: label, nama fungsi, argumen 1-2.
# Dijalankan langsung (TANPA eval) -> aman untuk label/path apa pun.
menu_add() { MENU_LABELS+=("$1"); MENU_FN+=("$2"); MENU_A1+=("$3"); MENU_A2+=("$4"); }

build_menu() {
  MENU_LABELS=(); MENU_FN=(); MENU_A1=(); MENU_A2=()
  load_custom_tools
  scan_py_tools

  local i f
  for i in "${!CUSTOM_TOOLS_LABELS[@]}"; do
    menu_add "${CUSTOM_TOOLS_LABELS[$i]}$(tool_mark "$i")" run_custom_tool "${CUSTOM_TOOLS_PATHS[$i]}" "${CUSTOM_TOOLS_LABELS[$i]}"
  done
  for f in "${PY_TOOLS_FOLDERS[@]}"; do
    menu_add "$f (Python)" do_python_tool "$f" ""
  done
}

# Ctrl+C menghentikan tool yang sedang jalan, tapi menu tetap hidup
trap 'echo' INT

while true; do
  build_menu

  clear
  echo -e "\e[1;36m╔═══════════════════════════════════════════╗\e[0m"
  echo -e "\e[1;36m║\e[0m             🔥 \e[1;33mMARNEZ TOOLS\e[0m 🔥            \e[1;36m║\e[0m"
  echo -e "\e[1;36m╚═══════════════════════════════════════════╝\e[0m"

  echo -e "\e[1;33m# TOOLS MCR & PYTHON\e[0m"
  if [ ${#MENU_LABELS[@]} -eq 0 ]; then
    echo -e "  \e[90m(belum ada tool - tekan [e] lalu [s] untuk menambah semua .sh dari MenuTx)\e[0m"
  fi
  for i in "${!MENU_LABELS[@]}"; do
    printf "  \e[32m[%d]\e[0m ➤ %s\n" "$((i+1))" "${MENU_LABELS[$i]}"
  done
  max_option=${#MENU_LABELS[@]}

  echo
  echo -e "  \e[36m----------------------------------------\e[0m"
  echo -e "  \e[33m[a]\e[0m Repo baru      \e[33m[e]\e[0m Tambah .sh ke Tools"
  echo -e "  \e[33m[b]\e[0m Repo manual    \e[33m[f]\e[0m Hapus .sh dari Tools"
  echo -e "  \e[33m[c]\e[0m Hapus repo     \e[33m[g]\e[0m Ubah label Tools"
  echo -e "  \e[33m[d]\e[0m Update repo    \e[36m[x]\e[0m KELUAR MENU"
  echo -e "                     \e[36m[q]\e[0m KELUAR TERMUX"
  echo -e "  \e[36m----------------------------------------\e[0m"

  ask "Masukkan pilihan: " pilih
  pilih="$(trim "$pilih")"

  case "$pilih" in
    "") continue ;;
    a|A) add_new_repo ;;
    b|B) add_manual_repo ;;
    c|C) delete_repo ;;
    d|D) update_repo ;;
    e|E) add_custom_tool ;;
    f|F) delete_custom_tool ;;
    g|G) rename_custom_tool ;;
    x|X) echo -e "\e[36mKeluar menu...\e[0m"; trap - INT; break ;;
    q|Q) echo -e "\e[31mBye bye!\e[0m"; exit 0 ;;
    *)
      if is_num "$pilih" && [ "$((10#$pilih))" -ge 1 ] && [ "$((10#$pilih))" -le "$max_option" ]; then
        n=$((10#$pilih - 1))
        "${MENU_FN[$n]}" "${MENU_A1[$n]}" "${MENU_A2[$n]}"
      else
        err "Pilihan tidak ada."
        pause
      fi
      ;;
  esac
done
