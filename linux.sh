#!/bin/bash
# ==========================================
# 🐧 LINUX TOOLS (proot-distro Debian + Aider Gemini)
# 🙏 EDIT BY MARNEZ - script mandiri
#
# Bisa dijalankan sendiri : bash linux.sh
# Atau lewat menu.sh      : taruh di ~/MenuTx/linux.sh
# Tidak butuh menu.sh sama sekali.
# ==========================================

# Daftar model kustom (dipakai bersama menu lain, format 1 model per baris)
CUSTOM_MODELS_FILE="${CUSTOM_MODELS_FILE:-$HOME/.gemini_custom_models}"

# -------------------------
# Helper umum
# -------------------------
err()   { echo -e "\e[31m❌ $*\e[0m"; }
ok()    { echo -e "\e[32m✅ $*\e[0m"; }
warn()  { echo -e "\e[33m⚠️  $*\e[0m"; }
pause() { read -r -p "${1:-ENTER...}" _ || true; }
# Input aman: jika stdin ditutup (EOF/Ctrl+D) keluar bersih, bukan loop tanpa henti
ask()   { read -r -p "$1" "$2" || { echo; exit 0; }; }
is_num(){ [[ "$1" =~ ^[0-9]{1,6}$ ]]; }
trim()  { local s="$1"; s="${s#"${s%%[![:space:]]*}"}"; s="${s%"${s##*[![:space:]]}"}"; printf '%s' "$s"; }
header() {
  echo -e "\e[1;36m======================================\e[0m"
  echo -e "\e[1;33m$1\e[0m"
  echo -e "\e[1;36m======================================\e[0m"
}

# Tulis stdin ke file secara atomik (file lama tidak rusak bila proses terhenti)
atomic_write() {
  local target="$1" tmp
  tmp=$(mktemp "${target}.XXXXXX") || return 1
  if cat > "$tmp"; then mv -f "$tmp" "$target"; else rm -f "$tmp"; return 1; fi
}

# proot-distro wajib ada
need_proot() {
  command -v proot-distro >/dev/null 2>&1 && return 0
  err "proot-distro belum terpasang. Install dulu: pkg install proot-distro"
  return 1
}

touch "$CUSTOM_MODELS_FILE" 2>/dev/null || { err "Gagal akses $CUSTOM_MODELS_FILE"; exit 1; }
shopt -s nullglob

# -------------------------
# Model kustom (Gemini)
# -------------------------
load_custom_models() {
  CUSTOM_MODELS=()
  local line
  while IFS= read -r line; do
    [ -n "$line" ] && CUSTOM_MODELS+=("$line")
  done < "$CUSTOM_MODELS_FILE"
}

save_custom_models() {
  local m
  for m in "${CUSTOM_MODELS[@]}"; do printf '%s\n' "$m"; done | atomic_write "$CUSTOM_MODELS_FILE"
}

add_custom_model() {
  echo; echo -e "\e[1;33m[ Tambah Model Kustom ]\e[0m"
  echo -e "\e[33mContoh: openrouter/nvidia/nemotron-3-ultra-550b-a55b:free\e[0m"
  local model_name model
  ask "🌐 Masukkan nama model: " model_name
  model_name="$(trim "$model_name")"
  [ -z "$model_name" ] && { err "Nama model tidak boleh kosong."; pause; return; }
  for model in "${CUSTOM_MODELS[@]}"; do
    [ "$model" = "$model_name" ] && { warn "Model sudah ada."; pause; return; }
  done
  CUSTOM_MODELS+=("$model_name")
  save_custom_models
  ok "Model kustom ditambahkan: $model_name"
  pause "ENTER untuk kembali..."
}

delete_custom_model() {
  local n=${#CUSTOM_MODELS[@]} i del_num idx deleted
  [ "$n" -eq 0 ] && { warn "Tidak ada model kustom."; pause; return; }
  echo; echo -e "\e[1;31m🗑️  HAPUS MODEL KUSTOM\e[0m"; echo
  for i in "${!CUSTOM_MODELS[@]}"; do
    echo -e "  \e[36m[$((9+i))]\e[0m ${CUSTOM_MODELS[$i]}"
  done
  echo
  ask "Pilih nomor (9-$((n+8))) (0 batal): " del_num
  [ "$del_num" = "0" ] && { warn "Batal."; pause; return; }
  if ! is_num "$del_num" || [ "$((10#$del_num))" -lt 9 ] || [ "$((10#$del_num))" -gt $((n+8)) ]; then
    err "Pilihan tidak valid."; pause; return
  fi
  idx=$((10#$del_num - 9))
  deleted="${CUSTOM_MODELS[$idx]}"
  unset 'CUSTOM_MODELS[idx]'
  CUSTOM_MODELS=("${CUSTOM_MODELS[@]}")
  save_custom_models
  ok "Model dihapus: $deleted"
  pause
}

# -------------------------
# Gemini & Coding (Aider)
# -------------------------
select_gemini_model() {
  local proj_dir="$1" m_choice model_name i max_opt
  load_custom_models
  while true; do
    clear
    header "          PILIH MODEL GEMINI          "
    echo -e "Project Directory: \e[32m$proj_dir\e[0m"
    echo -e "--------------------------------------"
    echo -e "  \e[36m[1]\e[0m Gemini 3.6 Flash (gemini/gemini-3.6-flash)"
    echo -e "  \e[36m[2]\e[0m Gemini 2.5 Flash (gemini/gemini-2.5-flash)"
    echo -e "  \e[36m[3]\e[0m Gemini 2.5 Pro   (gemini/gemini-2.5-pro)"
    echo -e "  \e[36m[4]\e[0m Gemini 1.5 Flash (gemini/gemini-1.5-flash)"
    echo -e "  \e[36m[5]\e[0m Gemini 1.5 Pro   (gemini/gemini-1.5-pro)"
    echo -e "  \e[36m[6]\e[0m Input Custom Model (Sekali Pakai)"
    echo -e "  \e[36m[7]\e[0m Tambah Model Kustom (Tersimpan)"
    echo -e "  \e[36m[8]\e[0m Hapus Model Kustom"
    if [ ${#CUSTOM_MODELS[@]} -gt 0 ]; then
      echo -e "--------------------------------------"
      echo -e "\e[33mModel Kustom Tersimpan:\e[0m"
      for i in "${!CUSTOM_MODELS[@]}"; do
        echo -e "  \e[32m[$((9+i))]\e[0m ${CUSTOM_MODELS[$i]}"
      done
    fi
    echo -e "--------------------------------------"
    max_opt=$((8+${#CUSTOM_MODELS[@]}))
    ask "Pilih model Gemini [1-$max_opt] (ENTER = default): " m_choice
    is_num "$m_choice" && m_choice=$((10#$m_choice))

    model_name=""
    case "$m_choice" in
      1) model_name="gemini/gemini-3.6-flash" ;;
      2) model_name="gemini/gemini-2.5-flash" ;;
      3) model_name="gemini/gemini-2.5-pro" ;;
      4) model_name="gemini/gemini-1.5-flash" ;;
      5) model_name="gemini/gemini-1.5-pro" ;;
      6) ask "Masukkan nama model custom: " model_name; model_name="$(trim "$model_name")" ;;
      7) add_custom_model; continue ;;
      8) delete_custom_model; continue ;;
      "") ;;
      *)
        if is_num "$m_choice" && [ "$m_choice" -ge 9 ] && [ "$m_choice" -le "$max_opt" ]; then
          model_name="${CUSTOM_MODELS[$((m_choice-9))]}"
        else
          err "Pilihan tidak valid!"; sleep 1; continue
        fi
        ;;
    esac
    if [ -z "$model_name" ]; then
      model_name="gemini/gemini-3.6-flash"
      echo -e "\e[33mDefault: $model_name\e[0m"; sleep 1
    fi

    need_proot || { pause; break; }
    echo -e "\e[36m--------------------------------------\e[0m"
    echo -e "\e[32m🚀 Menjalankan Aider di Proot Debian...\e[0m"
    echo -e "Directory : $proj_dir"
    echo -e "Model     : $model_name"
    echo -e "Perintah  : aider --model $model_name --no-stream"
    echo -e "\e[36m--------------------------------------\e[0m"
    # Folder & model dikirim sebagai argumen ($1, $2) -> aman dari karakter kutip/spasi
    proot-distro login debian --work-dir "$proj_dir" -- bash -l -c '
source /root/aider/.venv/bin/activate
cd "$1" 2>/dev/null
export PATH=$PATH:$HOME/.local/bin:/root/.local/bin:/usr/local/bin
aider --model "$2" --no-stream
' aider-launcher "$proj_dir" "$model_name"
    pause "ENTER untuk kembali..."
    break
  done
}

coding_menu() {
  local current_dir="/data/data/com.termux/files/home/storage/shared"
  [ -d "$current_dir" ] || current_dir="$HOME"
  local selected_project_dir="" subdirs d idx input_choice chosen_folder confirm_choice
  while true; do
    clear
    header "          PILIH FOLDER PROJECT        "
    echo -e "Lokasi saat ini: \e[32m$current_dir\e[0m"
    echo -e "--------------------------------------"
    subdirs=(); idx=1
    for d in "$current_dir"/*/; do
      [ -d "$d" ] || continue
      subdirs+=("$d")
      echo -e "  \e[36m[$idx]\e[0m $(basename "$d")"
      ((idx++))
    done
    [ ${#subdirs[@]} -eq 0 ] && echo -e "\e[33m(Tidak ada sub-folder)\e[0m"
    echo -e "--------------------------------------"
    echo -e "Ketik nomor, 'y' pilih ini, 'u' naik satu folder, 'b' kembali."
    ask "Pilihan: " input_choice
    if [[ "$input_choice" =~ ^[Yy]$ ]]; then
      selected_project_dir="$current_dir"; break
    elif [[ "$input_choice" =~ ^[Bb]$ ]]; then
      return
    elif [[ "$input_choice" =~ ^[Uu]$ ]]; then
      current_dir="$(dirname "$current_dir")"
    elif is_num "$input_choice" && [ "$((10#$input_choice))" -ge 1 ] && [ "$((10#$input_choice))" -le ${#subdirs[@]} ]; then
      chosen_folder="${subdirs[$((10#$input_choice - 1))]%/}"
      echo -e "Folder: \e[32m$(basename "$chosen_folder")\e[0m"
      ask "Buka folder (n) atau jadikan project (y)? [n/y]: " confirm_choice
      if [[ "$confirm_choice" =~ ^[Yy]$ ]]; then
        selected_project_dir="$chosen_folder"; break
      else
        current_dir="$chosen_folder"
      fi
    else
      err "Pilihan tidak valid!"; sleep 1
    fi
  done
  select_gemini_model "$selected_project_dir"
}

linux_menu() {
  local opt_linux
  while true; do
    clear
    header "              MENU LINUX              "
    echo -e "  \e[36m[1]\e[0m Buka Linux (proot-distro login debian)"
    echo -e "  \e[36m[2]\e[0m Coding (Aider Gemini)"
    echo -e "  \e[36m[3]\e[0m Kembali / Keluar"
    echo -e "======================================"
    ask "Pilih [1-3]: " opt_linux
    case "$opt_linux" in
      1) need_proot || { pause; continue; }
         echo -e "\e[32m🚀 Membuka proot-distro login debian...\e[0m"; proot-distro login debian; pause ;;
      2) coding_menu ;;
      3) return ;;
      *) err "Pilihan tidak valid!"; sleep 1 ;;
    esac
  done
}

# ==========================================
# JALANKAN
# ==========================================
linux_menu
