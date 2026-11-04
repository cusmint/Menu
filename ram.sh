#!/bin/bash
# ==========================================
#  RAM OPTIMIZER (BY MARNEZ) - versi cepat
#
#  Daftar aplikasi SELALU dibaca langsung dari sistem (1x su), jadi app baru
#  langsung muncul. Yang di-cache hanya label/nama app, dan hanya app baru
#  yang diambil labelnya (bukan semuanya lagi).
# ==========================================

RED=$'\033[0;31m'; GREEN=$'\033[0;32m'; YELLOW=$'\033[1;33m'; BLUE=$'\033[0;34m'; NC=$'\033[0m'

CACHEDIR="$HOME/.ramoptimizer_cache"
LABEL_BATCH=20     # jumlah 'pm dump' paralel saat ambil label
STOP_BATCH=16      # jumlah 'force-stop' paralel
mkdir -p "$CACHEDIR"

declare -A LABEL=() DISABLED=()
PKGS=(); LIST_PKGS=(); SHOWN=(); PICKED=()
SU=(); ROOT=0; PROTECT_DYN=""
LIST_TITLE=""; LIST_TAG=""

## --- Helper umum --- ##

pause() { read -r -p "${1:-Enter...}" _ || true; }
ask()   { read -r -p "$1" "$2" || { echo; exit 0; }; }
trim()  { local s="$1"; s="${s#"${s%%[![:space:]]*}"}"; s="${s%"${s##*[![:space:]]}"}"; printf '%s' "$s"; }

## --- Root (otomatis coba beberapa varian su) --- ##

detect_root() {
   command -v su >/dev/null 2>&1 || return 1
   local c out
   for c in "su -mm -c" "su -c" "su 0 -c"; do
       read -ra SU <<< "$c"
       out=$("${SU[@]}" id 2>/dev/null)
       if [[ "$out" == *uid=0* ]]; then ROOT=1; return 0; fi
   done
   SU=(); ROOT=0
   return 1
}

check_root() {
   (( ROOT )) && return 0
   detect_root && return 0
   echo -e "${RED}[!] Butuh ROOT! su tidak terdeteksi / izin root belum diberikan ke Termux.${NC}"
   return 1
}

# Jalankan satu perintah sebagai root
# LD_PRELOAD / LD_LIBRARY_PATH milik Termux membuat pm/cmd/dumpsys gagal di dalam su,
# sehingga daftar aplikasi kosong. Jadi env dibersihkan dulu + PATH sistem didahulukan.
RENV='exec </dev/null; unset LD_PRELOAD LD_LIBRARY_PATH; export PATH=/system/bin:/system/xbin:/product/bin:/apex/com.android.runtime/bin:$PATH; '
rsh() { "${SU[@]}" "${RENV}$1" </dev/null; }

# Jalankan "<cmd> <pkg>" untuk tiap paket dalam SATU sesi su.
# Output per baris: "OK <pkg>" atau "FAIL <pkg>"
root_each() {
   local cmd="$1"; shift
   rsh "for p in $*; do if $cmd \"\$p\" >/dev/null 2>&1; then echo \"OK \$p\"; else echo \"FAIL \$p\"; fi; done"
}

report() {   # $1=teks sukses  $2=teks gagal  $3=warna sukses  (stdin = output root_each)
   local st p
   while read -r st p; do
       if [[ "$st" == OK ]]; then printf '%s%s → %s%s\n' "$3" "$1" "${LABEL[$p]:-$p}" "$NC"
       else printf '%s%s → %s%s\n' "$RED" "$2" "${LABEL[$p]:-$p}" "$NC"; fi
   done
}

## --- Proteksi (tidak boleh di-stop/bekukan/hapus) --- ##

PROTECT_FIXED=" android com.android.systemui com.android.phone com.android.settings com.android.providers.settings com.topjohnwu.magisk me.weishu.kernelsu me.bmax.apatch "

is_protected() {
   local p="$1"
   [[ "$p" == com.termux* ]] && return 0      # Termux + semua add-on (api, boot, x11, ...)
   [[ "$PROTECT_FIXED $PROTECT_DYN " == *" $p "* ]]
}

# Keyboard aktif + launcher bawaan dilindungi otomatis (1x su)
detect_protected() {
   local raw kb home
   raw=$(rsh 'settings get secure default_input_method 2>/dev/null; echo ===; cmd package resolve-activity --brief -a android.intent.action.MAIN -c android.intent.category.HOME 2>/dev/null | tail -n1') || return 0
   kb="${raw%%===*}";  kb="${kb%%/*}";  kb="${kb//[$'\n\r ']/}"
   home="${raw#*===}"; home="${home%%/*}"; home="${home//[$'\n\r ']/}"
   [[ "$kb"   =~ ^[A-Za-z0-9._]+$ && "$kb"   != null ]] && PROTECT_DYN+=" $kb"
   [[ "$home" =~ ^[A-Za-z0-9._]+$ && "$home" != android ]] && PROTECT_DYN+=" $home"
   return 0
}

## --- Daftar paket (selalu fresh, 1x su) --- ##

# Fungsi L (jalan di shell root): daftar paket dengan 3 cadangan cara baca
ROOT_L='_ok() { if printf "%s\n" "$1" | grep -q "^package:"; then return 0; fi; [ -z "$1" ] && [ "$2" = 0 ]; }
L() {
  f=${TMPD:-/data/local/tmp}/.ramopt.$$
  o=$(cmd package list packages "$@" 2>&1); r=$?
  if _ok "$o" $r; then printf "%s\n" "$o"; return; fi
  cmd package list packages "$@" >"$f" 2>&1; r=$?; o=$(cat "$f" 2>&1); rm -f "$f"
  if _ok "$o" $r; then printf "%s\n" "$o"; return; fi
  o2=$(pm list packages "$@" 2>&1); r=$?
  if _ok "$o2" $r; then printf "%s\n" "$o2"; return; fi
  # cadangan terakhir TANPA cmd/pm: baca /data/system/packages.list (+ /data/app untuk non-system)
  DR=${DATAROOT:-/data}
  if [ -r "$DR/system/packages.list" ]; then
    cut -d" " -f1 "$DR/system/packages.list" | grep -v "^$" | sort -u > "$f.all"
    ls "$DR/app/" "$DR/app/"*/ 2>/dev/null | grep -v ":$" | grep -v "^$" | sed "s/-.*//" | sort -u > "$f.u0"
    grep -Fx -f "$f.u0" "$f.all" > "$f.u"
    case "$*" in
      *-d*) ;;
      *-3*) sed "s/^/package:/" "$f.u";;
      *-s*) grep -vFx -f "$f.u" "$f.all" | sed "s/^/package:/";;
      *) sed "s/^/package:/" "$f.all";;
    esac
    rm -f "$f.all" "$f.u0" "$f.u"
    return
  fi
  printf "%s\n" "$o"
};'

# Isi PKGS (terurut) dan DISABLED (assoc). Return 1 bila kosong.
fetch_packages() {
   local filter="$1" cache="$CACHEDIR/pkg_${1//-/}.cache" raw line p sec=0 errline=""
   PKGS=(); DISABLED=()
   # 3 cara baca (dijalankan di dalam su): tangkap ke variabel -> lewat file sementara -> pm.
   # "Failed transaction" muncul bila output cmd langsung dialirkan ke pipa/pty milik su.
   if [[ "${2:-}" == nodis ]]; then
       raw=$(rsh "$ROOT_L"" L $filter" 2>&1)
   else
       raw=$(rsh "$ROOT_L"" L $filter; echo ===; L -d" 2>&1)
   fi
   while IFS= read -r line; do
       line="${line%$'\r'}"
       [[ "$line" == "===" ]] && { sec=1; continue; }
       if [[ "$line" != package:* ]]; then
           [[ -z "$errline" && -n "$line" ]] && errline="$line"
           continue
       fi
       p="${line#package:}"
       p="${p%%[[:space:]]*}"                 # buang tambahan seperti " installer=..."
       [[ "$p" =~ ^[A-Za-z0-9._]+$ ]] || continue
       if (( sec )); then DISABLED["$p"]=1; else PKGS+=("$p"); fi
   done <<< "$raw"

   if [[ ${#PKGS[@]} -gt 0 ]]; then
       mapfile -t PKGS < <(printf '%s\n' "${PKGS[@]}" | LC_ALL=C sort -u)
       printf '%s\n' "${PKGS[@]}" > "$cache"
   elif [[ "$filter" != "-d" && -s "$cache" ]]; then
       echo -e "${YELLOW}Gagal membaca daftar dari sistem, memakai data lama...${NC}" >&2
       [[ -n "$errline" ]] && echo -e "${YELLOW}Pesan sistem: $errline${NC}" >&2
       mapfile -t PKGS < "$cache"
   elif [[ "$filter" != "-d" && -n "$errline" ]]; then
       echo -e "${RED}Pesan dari sistem: $errline${NC}" >&2
   fi
   [[ ${#PKGS[@]} -gt 0 ]]
}

## --- Label / nama aplikasi (cache inkremental) --- ##

_run_label_batch() {
   local out l p raw val
   out=$(rsh "$1 wait" 2>/dev/null)
   while IFS= read -r l; do
       p="${l%%|*}"
       [[ "$p" =~ ^[A-Za-z0-9._]+$ ]] || continue
       raw="${l#*|}"; val=""
       if [[ "$raw" == *label=* ]]; then
           val="${raw#*label=}"
           if [[ "$val" == \"* ]]; then val="${val#\"}"; val="${val%%\"*}"; else val="${val//\"/}"; fi
       fi
       val="${val%$'\r'}"
       LABEL["$p"]="${val:-$p}"
   done <<< "$out"
}

# Ambil label HANYA untuk paket yang diberikan, paralel dalam batch
fetch_labels() {
   local total=$# n=0 i=0 batch="" pkg
   echo -e "${YELLOW}Memuat label $total app (hanya yang baru, berikutnya cepat)...${NC}" >&2
   for pkg in "$@"; do
       batch+="( echo \"$pkg|\$(pm dump $pkg 2>/dev/null | grep -m1 'android:label')\" ) & "
       ((i++, n++))
       if (( i >= LABEL_BATCH )); then
           _run_label_batch "$batch"; batch=""; i=0
           echo -ne " Progress: $n / $total \r" >&2
       fi
   done
   [[ -n "$batch" ]] && _run_label_batch "$batch"
   echo -e " Progress: $total / $total   " >&2
}

# Isi LABEL untuk PKGS (hasil fetch_packages $1). Hanya app baru yang diambil.
load_labels() {
   local filter="$1" file="$CACHEDIR/label_${1//-/}.cache" l p missing=()
   local -A cur=()
   LABEL=()
   for p in "${PKGS[@]}"; do cur["$p"]=1; done
   if [[ -f "$file" ]]; then
       while IFS= read -r l; do
           p="${l%%|*}"
           [[ -n "${cur[$p]:-}" ]] && LABEL["$p"]="${l#*|}"
       done < "$file"
   fi
   for p in "${PKGS[@]}"; do [[ -z "${LABEL[$p]+x}" ]] && missing+=("$p"); done
   (( ${#missing[@]} > 0 )) && fetch_labels "${missing[@]}"
   # simpan: hanya paket yang masih terpasang (otomatis membuang yang sudah di-uninstall)
   for p in "${PKGS[@]}"; do
       if [[ -n "${LABEL[$p]+x}" ]]; then printf '%s|%s\n' "$p" "${LABEL[$p]}"; fi
   done > "$file.tmp"
   mv -f "$file.tmp" "$file"
}

## --- Pemilih dari daftar: nomor, rentang, cari teks --- ##
# Set: LIST_PKGS, LIST_TITLE, LIST_TAG. Hasil: PICKED. Return 1 = batal.
pick_from_list() {
   local allow_all="$1" prompt="$2" q="" input tok a b i p name
   local -A seen=()
   while :; do
       SHOWN=()
       for p in "${LIST_PKGS[@]}"; do
           name="${LABEL[$p]:-$p}"
           if [[ -z "$q" || "${name,,} ${p,,}" == *"${q,,}"* ]]; then SHOWN+=("$p"); fi
       done
       clear
       echo -e "$LIST_TITLE"
       [[ -n "$q" ]] && echo -e "${YELLOW}Filter: '$q'  (ketik * untuk hapus filter)${NC}"
       echo
       (( ${#SHOWN[@]} == 0 )) && echo -e "${RED}Tidak ada yang cocok.${NC}"
       for i in "${!SHOWN[@]}"; do
           p="${SHOWN[$i]}"; name="${LABEL[$p]:-$p}"
           printf ' %3d.%s%s%s%s\n' "$((i+1))" "$LIST_TAG" "$YELLOW" "$name" "$NC"
       done
       echo
       if [[ "$allow_all" == 1 ]]; then
           echo -e "${BLUE}Nomor (1,3,5-8) | teks = cari | a = semua | 0 = kembali${NC}"
       else
           echo -e "${BLUE}Nomor (1,3,5-8) | teks = cari | 0 = kembali${NC}"
       fi
       ask "$prompt" input
       input="$(trim "$input")"
       [[ "$input" == 0 ]] && return 1
       [[ -z "$input" ]] && continue
       [[ "$input" == "*" ]] && { q=""; continue; }
       if [[ "$allow_all" == 1 && "${input,,}" =~ ^(a|all|semua)$ ]]; then
           PICKED=("${SHOWN[@]}")
           (( ${#PICKED[@]} > 0 )) && return 0
           continue
       fi
       if [[ "$input" =~ ^[0-9,\ -]+$ ]]; then
           PICKED=(); seen=()
           for tok in ${input//,/ }; do
               if   [[ "$tok" =~ ^([0-9]{1,6})-([0-9]{1,6})$ ]]; then a=${BASH_REMATCH[1]}; b=${BASH_REMATCH[2]}
               elif [[ "$tok" =~ ^[0-9]{1,6}$ ]];               then a=$tok; b=$tok
               else continue; fi
               a=$((10#$a)); b=$((10#$b))
               (( a > b )) && { i=$a; a=$b; b=$i; }
               (( a < 1 )) && a=1
               (( b > ${#SHOWN[@]} )) && b=${#SHOWN[@]}
               for ((i=a; i<=b; i++)); do
                   [[ -n "${seen[$i]:-}" ]] && continue
                   seen[$i]=1; PICKED+=("${SHOWN[$((i-1))]}")
               done
           done
           (( ${#PICKED[@]} > 0 )) && return 0
           echo -e "${RED}Nomor tidak valid.${NC}"; sleep 1; continue
       fi
       q="$input"       # selain angka = kata pencarian
   done
}

## --- Fitur menu --- ##

# Force stop paralel dalam batch (1 sesi su per ~100 app)
force_stop_all() {
   local i=0 chunk=0 batch="" p
   for p in "$@"; do
       batch+="am force-stop $p >/dev/null 2>&1 & "
       ((i++, chunk++))
       (( i % STOP_BATCH == 0 )) && batch+="wait; "
       if (( chunk >= 100 )); then rsh "$batch wait"; batch=""; chunk=0; fi
   done
   [[ -n "$batch" ]] && rsh "$batch wait"
}

# 1 & 2. Force stop
stop_menu() {   # $@ = filter (-3 dan/atau -s)
   check_root || { pause; return; }
   local filter="$1" p targets=() skipped=0
   (( $# > 1 )) && filter=""            # -3 + -s = semua paket, cukup 1x baca
   SECONDS=0
   if fetch_packages "$filter" nodis; then
       for p in "${PKGS[@]}"; do
           if is_protected "$p"; then ((skipped++)); else targets+=("$p"); fi
       done
   fi
   if (( ${#targets[@]} == 0 )); then
       echo -e "${RED}Tidak ada aplikasi yang bisa di-stop.${NC}"; pause; return
   fi
   if [[ "$1" == "-s" || "$2" == "-s" ]]; then
       local k; ask "Stop ${#targets[@]} app termasuk SYSTEM? (y/N) " k
       [[ "${k,,}" == y ]] || return
   fi
   echo -e "${BLUE}Force stop ${#targets[@]} app...${NC}"
   force_stop_all "${targets[@]}"
   echo -e "${YELLOW}Selesai: ${#targets[@]} app di-stop, $skipped dilindungi (${SECONDS} detik).${NC}"
   pause
}

# 3 & 4. Bekukan (hanya yang aktif)
freeze_menu() {
   local sys=$1 filter="-3" title="Non-System" p
   if (( sys == 1 )); then filter="-s"; title="System"; fi
   check_root || { pause; return; }

   echo -e "${BLUE}Membaca daftar aplikasi...${NC}"
   if ! fetch_packages "$filter"; then
       echo -e "${RED}Tidak ada aplikasi terdata.${NC}"
       echo -e "${YELLOW}Cek: izin root untuk Termux aktif? Coba menu 8 (Refresh).${NC}"
       pause; return
   fi
   load_labels "$filter"

   LIST_PKGS=()
   for p in "${PKGS[@]}"; do
       [[ -n "${DISABLED[$p]:-}" ]] && continue     # sudah dibekukan
       is_protected "$p" && continue                # Termux/keyboard/launcher/dll
       LIST_PKGS+=("$p")
   done
   if (( ${#LIST_PKGS[@]} == 0 )); then
       echo -e "${GREEN}Tidak ada aplikasi aktif yang bisa dibekukan.${NC}"; pause; return
   fi

   LIST_TITLE="${BLUE}=== Bekukan ${title} Apps ===${NC}\n${YELLOW}(Aplikasi yang sedang AKTIF)${NC}"
   LIST_TAG="${GREEN}[ON]${NC}"
   pick_from_list 0 "Pilih: " || return
   echo
   root_each "cmd package disable-user --user 0" "${PICKED[@]}" | report "Dibekukan" "Gagal (Protected)" "$GREEN"
   pause "Enter untuk kembali..."
}

# 5. Aktifkan kembali
list_disabled() {
   check_root || { pause; return; }
   local f l p missing=()
   echo -e "${BLUE}Membaca daftar aplikasi nonaktif...${NC}"
   if ! fetch_packages "-d" nodis; then
       echo -e "${GREEN}Tidak ada yang dibekukan.${NC}"; pause; return
   fi
   LIST_PKGS=("${PKGS[@]}")

   # label dari cache non-system & system (tanpa pm dump ulang)
   LABEL=()
   for f in 3 s; do
       [[ -f "$CACHEDIR/label_$f.cache" ]] || continue
       while IFS= read -r l; do LABEL["${l%%|*}"]="${l#*|}"; done < "$CACHEDIR/label_$f.cache"
   done
   for p in "${LIST_PKGS[@]}"; do [[ -z "${LABEL[$p]+x}" ]] && missing+=("$p"); done
   (( ${#missing[@]} > 0 )) && fetch_labels "${missing[@]}"

   LIST_TITLE="  ${YELLOW}=== Aplikasi Nonaktif ===${NC}"
   LIST_TAG="${RED}[OFF]${NC}"
   pick_from_list 1 "Pilih: " || return
   echo
   root_each "cmd package enable" "${PICKED[@]}" | report "Diaktifkan" "Gagal aktifkan" "$GREEN"
   pause
}

# 6 & 7. Hapus app
uninstall_menu() {
   local sys=$1 filter="-3" title="Non-System" p k name
   if (( sys == 1 )); then filter="-s"; title="SYSTEM ${RED}(BAHAYA!)${NC}"; fi
   check_root || { pause; return; }

   echo -e "${BLUE}Membaca daftar aplikasi...${NC}"
   if ! fetch_packages "$filter"; then
       echo -e "${RED}Tidak ada data.${NC}"
       echo -e "${YELLOW}Cek: izin root untuk Termux aktif? Coba menu 8 (Refresh).${NC}"
       pause; return
   fi
   load_labels "$filter"

   LIST_PKGS=()
   for p in "${PKGS[@]}"; do is_protected "$p" || LIST_PKGS+=("$p"); done

   LIST_TITLE="${BLUE}=== Hapus ${title} ===${NC}"
   LIST_TAG=""
   pick_from_list 0 "Pilih HAPUS: " || return

   echo
   for p in "${PICKED[@]}"; do echo -e "  - ${YELLOW}${LABEL[$p]:-$p}${NC}"; done
   ask "Yakin hapus ${#PICKED[@]} app di atas? (y/N) " k
   [[ "${k,,}" == y ]] || { echo "Batal."; pause; return; }

   echo
   if (( sys == 1 )); then
       # System app: hapus untuk user 0, data disimpan (bisa dipulihkan: cmd package install-existing <pkg>)
       root_each "pm uninstall -k --user 0" "${PICKED[@]}" | report "Terhapus" "Gagal hapus" "$GREEN"
   else
       root_each "pm uninstall" "${PICKED[@]}" | report "Terhapus" "Gagal hapus" "$GREEN"
   fi
   pause
}

# 8. Refresh label (daftar app sendiri sudah selalu terbaru)
manual_refresh() {
   check_root || { pause; return; }
   local sub_pil f
   while :; do
       clear
       echo -e "${BLUE}=== Refresh Label Aplikasi ===${NC}"
       echo -e "Daftar aplikasi sudah selalu terbaru otomatis.\nMenu ini hanya memuat ulang NAMA/label app.\n"
       echo -e " 1. Label ${GREEN}Non-System${NC}"
       echo -e " 2. Label ${YELLOW}System${NC}"
       echo " 3. Label SEMUA"
       echo " 0. Kembali"
       ask "Pilih: " sub_pil
       case "$sub_pil" in
           1) set -- "-3" ;;
           2) set -- "-s" ;;
           3) set -- "-3" "-s" ;;
           0) return ;;
           *) echo -e "${RED}Salah!${NC}"; sleep 1; continue ;;
       esac
       SECONDS=0
       for f in "$@"; do
           rm -f "$CACHEDIR/label_${f//-/}.cache"
           fetch_packages "$f" && load_labels "$f"
       done
       echo -e "${GREEN}Label berhasil diperbarui! (${SECONDS} detik)${NC}"
       pause
   done
}

# 9. Optimasi RAM
meminfo_mb() {   # $1 = MemAvailable | MemTotal | SwapFree  -> nilai dalam MB
   local k v _
   while read -r k v _; do
       [[ "$k" == "$1:" ]] && { echo $((v / 1024)); return; }
   done < /proc/meminfo
   echo 0
}

ram_do() {   # $1 = kill | drop | both
   local mode="$1" before after cmds="" out diff
   before=$(meminfo_mb MemAvailable)
   [[ "$mode" != drop ]] && cmds+='cmd activity kill-all >/dev/null 2>&1; '
   [[ "$mode" != kill ]] && cmds+='sync; { echo 3 > /proc/sys/vm/drop_caches; } 2>/dev/null || echo DROP_GAGAL; '
   echo -e "${BLUE}Mengoptimalkan RAM...${NC}"
   out=$(rsh "$cmds")
   sleep 1.5                                  # beri waktu kernel melepas memori
   after=$(meminfo_mb MemAvailable)
   diff=$((after - before))
   [[ "$out" == *DROP_GAGAL* ]] && echo -e "${YELLOW}Bersihkan cache kernel ditolak sistem (SELinux/kernel).${NC}"
   echo -e "Sebelum : ${before} MB"
   echo -e "Sesudah : ${after} MB"
   if (( diff >= 0 )); then echo -e "${GREEN}Selisih : +${diff} MB${NC}"
   else echo -e "${YELLOW}Selisih : ${diff} MB (sistem memuat ulang proses lain, wajar)${NC}"; fi
   pause "Enter untuk kembali..."
}

ram_menu() {
   check_root || { pause; return; }
   local sub
   while :; do
       clear
       echo -e "${BLUE}=== Optimasi RAM ===${NC}"
       echo -e " RAM tersedia : ${GREEN}$(meminfo_mb MemAvailable) MB${NC} dari $(meminfo_mb MemTotal) MB"
       echo -e " Swap bebas   : $(meminfo_mb SwapFree) MB\n"
       echo " 1. Tutup proses cache/background (disarankan)"
       echo " 2. Bersihkan cache kernel (efek kecil, sementara)"
       echo " 3. Jalankan keduanya"
       echo " 0. Kembali"
       ask "Pilih: " sub
       case "$(trim "$sub")" in
           1) ram_do kill ;;
           2) ram_do drop ;;
           3) ram_do both ;;
           0) return ;;
           *) echo -e "${RED}Salah!${NC}"; sleep 1 ;;
       esac
   done
}

## --- Eksekusi Utama --- ##

if detect_root; then
   detect_protected
else
   echo -e "${YELLOW}Root tidak terdeteksi (Mode Non-Root). Semua fitur butuh su.${NC}"
   sleep 1.5
fi

while :; do
   clear
   echo -e "${YELLOW}╔══════════════════════════════════════╗${NC}"
   echo -e "${GREEN}       RAM OPTIMIZER (BY MARNEZ)     ${NC}"
   echo -e "${YELLOW}╚══════════════════════════════════════╝${NC}\n"

   echo " 1. Stop App Non-System "
   echo -e " 2. Stop App ${YELLOW}SYSTEM ${NC}"
   echo " 3. Bekukan App Non-System"
   echo -e " 4. Bekukan App ${YELLOW}SYSTEM ${NC}"
   echo -e " ${GREEN}5. Aktifkan App${NC}"
   echo " 6. Hapus App Non-System "
   echo -e " 7. Hapus App ${YELLOW}SYSTEM ${NC}"
   echo " 8. Refresh Label"
   echo -e " ${GREEN}9. Optimasi RAM${NC}"
   echo -e " 0. ${RED}KELUAR ${NC}"

   echo
   ask "Pilih: " pil
   case "$(trim "$pil")" in
       1) stop_menu "-3" ;;
       2) stop_menu "-3" "-s" ;;
       3) freeze_menu 0 ;;
       4) freeze_menu 1 ;;
       5) list_disabled ;;
       6) uninstall_menu 0 ;;
       7) uninstall_menu 1 ;;
       8) manual_refresh ;;
       9) ram_menu ;;
       0) exit 0 ;;
       "") ;;
       *) echo -e "${RED}Salah!${NC}"; sleep 1 ;;
   esac
done
