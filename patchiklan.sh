#!/bin/bash
# ==========================================
#  PATCH IKLAN (butuh ROOT) - 3 cara, semuanya bisa dipulihkan:
#   1. Matikan komponen SDK iklan per app (APK tidak diubah)
#   2. Blokir internet per app (iptables)
#   3. Blokir domain iklan seluruh sistem (hosts, bind mount)
#
#   Menu 9: hapus banner iklan di layar chat (deteksi app + SDK + domain)
#
#  Setelah reboot, blokir internet & domain hilang -> menu 7 atau:
#      bash patch.sh --reapply
#
#  Cara 1 membaca AndroidManifest app terpilih lalu menonaktifkan komponen
#  SDK iklan (AdMob, Meta, Unity, AppLovin, dst) via 'cmd package disable'.
#  Banner yang tertanam di layar bukan komponen, jadi pakai cara 2 / 3.
#  Semua perubahan dicatat di ~/.patchads_cache/state -> menu 5 memulihkan.
# ==========================================

RED=$'\033[0;31m'; GREEN=$'\033[0;32m'; YELLOW=$'\033[1;33m'; BLUE=$'\033[0;34m'; NC=$'\033[0m'

CACHEDIR="$HOME/.patchads_cache"
STATEDIR="$CACHEDIR/state"       # daftar komponen yang dimatikan per app (untuk pemulihan)
WORKDIR="${TMPDIR:-$HOME}/.patchads_work"
NETSTATE="$STATEDIR/_net.state"    # baris: <paket> <uid>
HOSTFLAG="$STATEDIR/_hosts.active"
CUSTOM_DOMAINS="$CACHEDIR/domains_custom.txt"
HOSTS_SYS="${PATCHADS_HOSTS:-/system/etc/hosts}"
ROOT_TMP="${PATCHADS_ROOT_TMP:-/data/local/tmp}"
NET_CHAIN="PATCHADS_OUT"
MARK_B="# PATCHADS-BEGIN"; MARK_E="# PATCHADS-END"
LABEL_BATCH=20     # jumlah 'pm dump' paralel saat ambil label
mkdir -p "$CACHEDIR" "$STATEDIR" "$WORKDIR"

declare -A LABEL=() DISABLED=()
PKGS=(); LIST_PKGS=(); SHOWN=(); PICKED=()
SU=(); ROOT=0
LIST_TITLE=""; LIST_TAG=""
FOUND=()

# Awalan paket/kelas SDK iklan yang dikenal
AD_RE='^(com\.google\.android\.gms\.ads|com\.google\.ads|com\.google\.android\.ads|com\.facebook\.ads|com\.unity3d\.ads|com\.unity3d\.services\.ads|com\.applovin|com\.ironsource|com\.vungle|com\.chartboost|com\.mbridge|com\.bytedance\.sdk\.openadsdk|com\.pgl\.ssdk|com\.inmobi|com\.startapp|com\.mopub|com\.adcolony|com\.jirbo\.adcolony|com\.fyber|com\.smaato|com\.pubmatic|net\.pubnative|com\.my\.target|com\.yandex\.mobile\.ads|com\.tapjoy|com\.appodeal|com\.amazon\.device\.ads|com\.kidoz|com\.ogury|io\.bidmachine|org\.prebid|com\.moloco|com\.liftoff|com\.iab\.omid)(\.|$)'
# Pola longgar: paket bernama ads/admob/advert di tengah nama kelas
AD_LOOSE_RE='(^|\.)(ads|admob|adsdk|advert|advertising)\.'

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


## --- Catatan state (untuk pemulihan) --- ##

state_pkgs() { local f; for f in "$STATEDIR"/*.list; do [[ -s "$f" ]] && basename "$f" .list; done; }

net_state_pkgs() { [[ -s "$NETSTATE" ]] && awk '{print $1}' "$NETSTATE"; }

net_state_set() {   # $1=pkg $2=uid
   touch "$NETSTATE"
   { grep -v "^$1 " "$NETSTATE"; echo "$1 $2"; } > "$NETSTATE.tmp"; mv -f "$NETSTATE.tmp" "$NETSTATE"
}
net_state_del() {
   touch "$NETSTATE"
   grep -v "^$1 " "$NETSTATE" > "$NETSTATE.tmp"; mv -f "$NETSTATE.tmp" "$NETSTATE"
   [[ -s "$NETSTATE" ]] || rm -f "$NETSTATE"
}

# Label untuk LIST_PKGS dari cache (tanpa pm dump ulang bila sudah ada)
prep_labels() {
   local f l p missing=()
   LABEL=()
   for f in 3 s; do
       [[ -f "$CACHEDIR/label_$f.cache" ]] || continue
       while IFS= read -r l; do LABEL["${l%%|*}"]="${l#*|}"; done < "$CACHEDIR/label_$f.cache"
   done
   for p in "${LIST_PKGS[@]}"; do [[ -z "${LABEL[$p]+x}" ]] && missing+=("$p"); done
   (( ${#missing[@]} > 0 )) && fetch_labels "${missing[@]}"
   return 0
}

is_installed() { [[ -n "$(rsh "pm path $1 2>/dev/null")" ]]; }

## =====================================================
##  CARA 1 - Komponen SDK iklan
## =====================================================

AAPT=""
find_aapt() {
   AAPT="$(command -v aapt 2>/dev/null || command -v aapt2 2>/dev/null)"
   [[ -n "$AAPT" ]]
}

ensure_aapt() {
   find_aapt && return 0
   echo -e "${YELLOW}'aapt' belum ada. Dibutuhkan untuk membaca semua komponen app dengan akurat.${NC}"
   local k; ask "Pasang sekarang (pkg install aapt)? (y/N) " k
   if [[ "${k,,}" == y ]]; then
       apt-get install -y aapt && find_aapt && return 0
       echo -e "${RED}Gagal memasang aapt.${NC}"
   fi
   echo -e "${YELLOW}Lanjut mode cadangan (hanya komponen ber-intent-filter, kurang lengkap).${NC}"
   return 1
}

# Salin base APK ke folder kerja Termux (butuh root karena /data/app)
fetch_apk() {   # $1=pkg -> cetak path file, return 1 bila gagal
   local pkg="$1" apk out="$WORKDIR/$1.apk" paths
   paths=$(rsh "pm path $pkg" | sed -n 's/^package://p')
   apk=$(grep -m1 'base\.apk' <<< "$paths"); [[ -z "$apk" ]] && apk=$(head -n1 <<< "$paths")
   apk="${apk%$'\r'}"
   [[ -n "$apk" ]] || return 1
   rsh "cat '$apk'" > "$out" 2>/dev/null
   [[ -s "$out" && "$(head -c2 "$out")" == "PK" ]] || { rm -f "$out"; return 1; }
   printf '%s' "$out"
}

# Nama kelas komponen dari AndroidManifest (komponen android:enabled=false dilewati)
manifest_components() {   # $1=apk $2=pkg
   local apk="$1" pkg="$2"
   { "$AAPT" dump xmltree "$apk" AndroidManifest.xml 2>/dev/null \
       || "$AAPT" dump xmltree --file AndroidManifest.xml "$apk" 2>/dev/null; } |
   awk -v pkg="$pkg" '
       function flush() { if (nm != "" && en != 0) print nm; nm = ""; en = 1 }
       BEGIN { en = 1; cur = 0 }
       /^[ ]*E: / {
           flush()
           cur = ($2=="activity" || $2=="activity-alias" || $2=="service" || $2=="receiver" || $2=="provider") ? 1 : 0
           next
       }
       cur && /^[ ]*A: / {
           if (match($0, /name\(0x01010003\)="[^"]*"/)) {
               n = substr($0, RSTART, RLENGTH); sub(/^name\(0x01010003\)="/, "", n); sub(/"$/, "", n)
               if (substr(n,1,1)==".") n = pkg n
               else if (index(n,".")==0) n = pkg "." n
               nm = n
           } else if ($0 ~ /enabled\(0x0101000e\)=/ && ($0 ~ /0x0$/ || $0 ~ /=false/)) en = 0
       }
       END { flush() }'
}

# Cadangan tanpa aapt (hanya yang punya intent-filter)
dumpsys_components() {   # $1=pkg
   local pkg="$1" c
   rsh "dumpsys package $pkg" 2>/dev/null | grep -oE "$pkg/[A-Za-z0-9._\$]+" | sort -u |
   while IFS= read -r c; do
       c="${c#*/}"; [[ "$c" == .* ]] && c="$pkg$c"
       printf '%s\n' "$c"
   done
}

# Komponen app yang SEKARANG nonaktif (user 0), dibaca dari dumpsys
disabled_now() {   # $1=pkg
   rsh "dumpsys package $1" 2>/dev/null | awk -v pkg="$1" '
       /^[ ]*disabledComponents:/ { f = 1; next }
       f && /^[ ]*[A-Za-z]+:/ { f = 0 }
       f { gsub(/^[ \t]+|[ \t\r]+$/, ""); if ($0 != "") { if (substr($0,1,1)==".") $0 = pkg $0; print } }'
}

# Isi FOUND dengan kelas komponen iklan milik app
scan_ads() {   # $1=pkg
   local pkg="$1" apk c list
   FOUND=()
   if [[ -n "$AAPT" ]] && apk=$(fetch_apk "$pkg"); then
       list=$(manifest_components "$apk" "$pkg"); rm -f "$apk"
   else
       list=$(dumpsys_components "$pkg")
   fi
   while IFS= read -r c; do
       [[ -z "$c" ]] && continue
       if [[ "$c" =~ $AD_RE || "$c" =~ $AD_LOOSE_RE ]]; then FOUND+=("$c"); fi
   done <<< "$list"
   if (( ${#FOUND[@]} > 0 )); then
       mapfile -t FOUND < <(printf '%s\n' "${FOUND[@]}" | LC_ALL=C sort -u)
   fi
}

# "cmd package <aksi> --user 0 pkg/kelas" untuk tiap komponen; cetak "OK kelas" / "FAIL kelas"
component_each() {   # $1=disable|enable $2=pkg  sisanya=kelas
   local act="$1" pkg="$2" c batch=""; shift 2
   for c in "$@"; do
       batch+="if cmd package $act --user 0 '$pkg/$c' >/dev/null 2>&1; then echo \"OK $c\"; else echo \"FAIL $c\"; fi; "
   done
   rsh "$batch"
}

patch_apps() {   # PICKED = daftar paket
   local p c st total=0 napps=0 k pre ok fail ver
   local -A found_map=() skip=()
   echo
   (( ${#PICKED[@]} > 0 )) || return
   ensure_aapt >/dev/null || true
   echo -e "${BLUE}Memindai komponen iklan...${NC}"
   for p in "${PICKED[@]}"; do
       scan_ads "$p"
       # lewati komponen yang SUDAH nonaktif sebelum patch (supaya pemulihan tidak mengubah kondisi asli)
       skip=(); while IFS= read -r pre; do [[ -n "$pre" ]] && skip["$pre"]=1; done < <(disabled_now "$p")
       local keep=()
       for c in "${FOUND[@]}"; do [[ -z "${skip[$c]:-}" ]] && keep+=("$c"); done
       FOUND=("${keep[@]}")
       if (( ${#FOUND[@]} == 0 )); then
           echo -e "  ${YELLOW}${LABEL[$p]:-$p}${NC}: tidak ada komponen iklan baru"
           continue
       fi
       found_map[$p]="${FOUND[*]}"
       napps=$((napps+1)); total=$((total+${#FOUND[@]}))
       echo -e "  ${GREEN}${LABEL[$p]:-$p}${NC}: ${#FOUND[@]} komponen"
       for c in "${FOUND[@]}"; do echo "      - ${c#"$p".}"; done
   done
   if (( total == 0 )); then
       echo -e "${RED}Tidak ada yang bisa dipatch.${NC}"
       echo -e "${YELLOW}App mungkin tidak memakai SDK iklan yang dikenal. Coba menu 3 / 4.${NC}"
       pause; return
   fi
   echo
   ask "Matikan $total komponen di $napps app? (y/N) " k
   [[ "${k,,}" == y ]] || { echo "Batal."; pause; return; }
   echo
   for p in "${!found_map[@]}"; do
       read -ra FOUND <<< "${found_map[$p]}"
       ok=0; fail=0
       while read -r st c; do
           if [[ "$st" == OK ]]; then ok=$((ok+1)); printf '%s\n' "$c" >> "$STATEDIR/$p.list"; else fail=$((fail+1)); fi
       done < <(component_each disable "$p" "${FOUND[@]}")
       [[ -f "$STATEDIR/$p.list" ]] && sort -u -o "$STATEDIR/$p.list" "$STATEDIR/$p.list"
       # verifikasi dari sistem
       ver="tidak terverifikasi"
       local now; now="$(disabled_now "$p")"
       if [[ -n "$now" ]]; then
           ver="terverifikasi"
           for c in "${FOUND[@]}"; do grep -qxF "$c" <<< "$now" || { ver="BELUM tampil nonaktif di sistem"; break; }; done
       fi
       rsh "am force-stop $p" >/dev/null 2>&1
       if (( fail == 0 )); then echo -e "${GREEN}Dipatch → ${LABEL[$p]:-$p} ($ok komponen, $ver)${NC}"
       else echo -e "${YELLOW}Sebagian → ${LABEL[$p]:-$p} (berhasil $ok, gagal $fail)${NC}"; fi
   done
   echo -e "\n${YELLOW}Buka ulang app-nya. Jika error/crash, pulihkan lewat menu 5.${NC}"
   pause
}

patch_menu() {
   local sys=$1 filter="-3" title="Non-System"
   if (( sys == 1 )); then filter="-s"; title="SYSTEM"; fi
   check_root || { pause; return; }
   echo -e "${BLUE}Membaca daftar aplikasi...${NC}"
   if ! fetch_packages "$filter" nodis; then
       echo -e "${RED}Tidak ada aplikasi terdata.${NC}"
       echo -e "${YELLOW}Cek: izin root untuk Termux aktif? Coba menu 8 (Refresh).${NC}"
       pause; return
   fi
   load_labels "$filter"
   LIST_PKGS=("${PKGS[@]}")
   LIST_TITLE="${BLUE}=== Hapus Iklan (SDK): ${title} Apps ===${NC}"
   LIST_TAG=""
   pick_from_list 1 "Pilih app: " || return
   patch_apps
}

# Pulihkan komponen. Hanya dianggap berhasil bila sistem benar-benar menunjukkan komponen aktif lagi.
restore_components() {   # PICKED = daftar paket
   local p c st ok fail still now comps=()
   for p in "${PICKED[@]}"; do
       [[ -s "$STATEDIR/$p.list" ]] || continue
       mapfile -t comps < "$STATEDIR/$p.list"
       ok=0; fail=0; still=0
       if ! is_installed "$p"; then
           rm -f "$STATEDIR/$p.list"
           echo -e "${YELLOW}Dilewati → ${LABEL[$p]:-$p} (app sudah tidak terpasang, catatan dibersihkan)${NC}"
           continue
       fi
       while read -r st c; do
           if [[ "$st" == OK ]]; then ok=$((ok+1)); else fail=$((fail+1)); fi
       done < <(component_each enable "$p" "${comps[@]}")
       now="$(disabled_now "$p")"
       for c in "${comps[@]}"; do grep -qxF "$c" <<< "$now" && still=$((still+1)); done
       if (( fail == 0 && still == 0 )); then
           rm -f "$STATEDIR/$p.list"
           echo -e "${GREEN}Dipulihkan → ${LABEL[$p]:-$p} ($ok komponen aktif lagi)${NC}"
       else
           echo -e "${RED}Belum pulih → ${LABEL[$p]:-$p} (gagal $fail, masih nonaktif $still). Catatan disimpan, coba lagi.${NC}"
       fi
       rsh "am force-stop $p" >/dev/null 2>&1
   done
}

## =====================================================
##  CARA 2 - Blokir internet per app (iptables)
## =====================================================

# Jalankan di shell root. Rantai khusus PATCHADS_OUT agar pemulihan bersih.
NET_PRE='for T in iptables ip6tables; do
  $T -w -N PATCHADS_OUT 2>/dev/null && $T -w -A PATCHADS_OUT -o lo -j RETURN 2>/dev/null
  $T -w -C OUTPUT -j PATCHADS_OUT 2>/dev/null || $T -w -I OUTPUT 1 -j PATCHADS_OUT 2>/dev/null
done; '

net_block_cmd() {   # $1=uid
   local u="$1"
   printf '%s' "${NET_PRE}for T in iptables ip6tables; do \$T -w -C $NET_CHAIN -m owner --uid-owner $u -j REJECT 2>/dev/null || \$T -w -A $NET_CHAIN -m owner --uid-owner $u -j REJECT 2>/dev/null; done; "
   printf '%s' "if iptables -w -C $NET_CHAIN -m owner --uid-owner $u -j REJECT 2>/dev/null; then echo OK; else echo FAIL; fi"
}

net_unblock_cmd() {   # $1=uid
   local u="$1"
   printf '%s' "for T in iptables ip6tables; do while \$T -w -D $NET_CHAIN -m owner --uid-owner $u -j REJECT 2>/dev/null; do :; done; done; "
   printf '%s' "for T in iptables ip6tables; do n=\$(\$T -w -S $NET_CHAIN 2>/dev/null | grep -c -- '--uid-owner'); if [ \"\$n\" = 0 ]; then while \$T -w -D OUTPUT -j $NET_CHAIN 2>/dev/null; do :; done; \$T -w -F $NET_CHAIN 2>/dev/null; \$T -w -X $NET_CHAIN 2>/dev/null; fi; done; "
   printf '%s' "if iptables -w -C $NET_CHAIN -m owner --uid-owner $u -j REJECT 2>/dev/null; then echo FAIL; else echo OK; fi"
}

get_uid() {   # $1=pkg
   local u
   u=$(rsh "pm list packages -U $1 2>/dev/null" | awk -v p="package:$1" '$1==p { for (i=2;i<=NF;i++) if ($i ~ /^uid:/) { sub(/^uid:/,"",$i); sub(/,.*/,"",$i); print $i; exit } }')
   [[ "$u" =~ ^[0-9]+$ ]] || u=$(rsh "stat -c %u /data/data/$1 2>/dev/null")
   u="${u//[$'\r\n ']/}"
   [[ "$u" =~ ^[0-9]+$ ]] && printf '%s' "$u"
}

net_block_apps() {   # PICKED
   local p uid out
   echo
   for p in "${PICKED[@]}"; do
       uid=$(get_uid "$p") || { echo -e "${RED}Gagal → ${LABEL[$p]:-$p} (UID tidak ditemukan)${NC}"; continue; }
       out=$(rsh "$(net_block_cmd "$uid")" | tail -n1)
       if [[ "${out%$'\r'}" == OK ]]; then
           net_state_set "$p" "$uid"
           rsh "am force-stop $p" >/dev/null 2>&1
           echo -e "${GREEN}Internet diblokir → ${LABEL[$p]:-$p} (uid $uid)${NC}"
       else
           echo -e "${RED}Gagal memblokir → ${LABEL[$p]:-$p} (iptables ditolak sistem?)${NC}"
       fi
   done
}

net_unblock_apps() {   # PICKED (paket yang tercatat di NETSTATE)
   local p uid out
   echo
   for p in "${PICKED[@]}"; do
       uid=$(awk -v p="$p" '$1==p {print $2; exit}' "$NETSTATE" 2>/dev/null)
       [[ -n "$uid" ]] || continue
       out=$(rsh "$(net_unblock_cmd "$uid")" | tail -n1)
       if [[ "${out%$'\r'}" == OK ]]; then
           net_state_del "$p"
           echo -e "${GREEN}Internet dibuka → ${LABEL[$p]:-$p}${NC}"
       else
           echo -e "${RED}Belum terbuka → ${LABEL[$p]:-$p} (aturan masih ada, coba lagi)${NC}"
       fi
   done
}

net_menu() {
   check_root || { pause; return; }
   local p
   echo -e "${BLUE}Membaca daftar aplikasi...${NC}"
   if ! fetch_packages "-3" nodis; then
       echo -e "${RED}Tidak ada aplikasi terdata.${NC}"; pause; return
   fi
   load_labels "-3"
   LIST_PKGS=()
   for p in "${PKGS[@]}"; do [[ "$p" == com.termux* ]] || LIST_PKGS+=("$p"); done
   LIST_TITLE="${BLUE}=== Blokir Internet per App ===${NC}\n${YELLOW}(Semua fitur online app ikut mati. Hilang saat reboot -> menu 7)${NC}"
   LIST_TAG=""
   pick_from_list 0 "Pilih app: " || return
   net_block_apps
   pause
}

## =====================================================
##  CARA 3 - Blokir domain iklan (hosts, seluruh sistem)
## =====================================================

builtin_domains() {
   cat <<'DOM'
doubleclick.net
ad.doubleclick.net
googleads.g.doubleclick.net
pubads.g.doubleclick.net
securepubads.g.doubleclick.net
static.doubleclick.net
m.doubleclick.net
pagead2.googlesyndication.com
tpc.googlesyndication.com
afs.googlesyndication.com
adservice.google.com
googleadservices.com
www.googleadservices.com
partner.googleadservices.com
mobileads.google.com
media.admob.com
an.facebook.com
unityads.unity3d.com
config.unityads.unity3d.com
auction.unityads.unity3d.com
webview.unityads.unity3d.com
adserver.unityads.unity3d.com
a.applovin.com
d.applovin.com
rt.applovin.com
ms.applovin.com
prod-a.applovin.com
ads.api.vungle.com
api.vungle.com
config.ads.vungle.com
live.chartboost.com
da.chartboost.com
ads.chartboost.com
infoevent.startappservice.com
trackingevent.startappservice.com
req.startappservice.com
adc3-launch.adcolony.com
ads30.adcolony.com
wd.adcolony.com
ws.tapjoyads.com
connect.tapjoy.com
rpc.tapjoy.com
cdn-adn.rayjump.com
hb.rayjump.com
net.rayjump.com
ads.mopub.com
outcome-ssp.supersonicads.com
init.supersonicads.com
a.supersonicads.com
soma.smaato.net
aax-us-east.amazon-adsystem.com
c.amazon-adsystem.com
s.amazon-adsystem.com
ib.adnxs.com
DOM
}

all_domains() {
   { builtin_domains; banner_domains; [[ -f "$CUSTOM_DOMAINS" ]] && cat "$CUSTOM_DOMAINS"; } | LC_ALL=C sort -u
}

# Impor daftar: file lokal atau URL; format hosts ("0.0.0.0 domain") atau 1 domain per baris
import_domains() {
   local src dl="$WORKDIR/dl.txt" n
   echo -e "${BLUE}Impor daftar domain iklan${NC}"
   echo "Contoh URL: https://adaway.org/hosts.txt"
   ask "File/URL (kosong = batal): " src
   src="$(trim "$src")"; [[ -z "$src" ]] && return
   if [[ "$src" =~ ^https?:// ]]; then
       command -v curl >/dev/null 2>&1 || { echo -e "${RED}curl belum ada (pkg install curl).${NC}"; pause; return; }
       curl -fsSL --max-time 60 "$src" -o "$dl" || { echo -e "${RED}Gagal mengunduh.${NC}"; pause; return; }
   elif [[ -f "$src" ]]; then
       cp "$src" "$dl"
   else
       echo -e "${RED}File tidak ditemukan.${NC}"; pause; return
   fi
   tr -d '\r' < "$dl" | sed 's/#.*//' | awk '
       { d = ($1 ~ /^(0\.0\.0\.0|127\.0\.0\.1|::1?)$/) ? $2 : $1
         if (d ~ /^[A-Za-z0-9._-]+\.[A-Za-z]+$/ && d != "localhost") print tolower(d) }' |
       LC_ALL=C sort -u > "$CUSTOM_DOMAINS.tmp"
   n=$(wc -l < "$CUSTOM_DOMAINS.tmp")
   if (( n == 0 )); then
       rm -f "$CUSTOM_DOMAINS.tmp"; echo -e "${RED}Tidak ada domain valid di sumber itu.${NC}"; pause; return
   fi
   mv -f "$CUSTOM_DOMAINS.tmp" "$CUSTOM_DOMAINS"; rm -f "$dl"
   echo -e "${GREEN}$n domain tersimpan. Pilih 'Aktifkan' untuk menerapkan.${NC}"
   pause
}

# Lepas bind mount HANYA bila isi hosts yang aktif memuat penanda kita (mount milik modul lain tidak disentuh)
UNMOUNT_OURS='i=0; while grep -q "# PATCHADS-BEGIN" "$H" 2>/dev/null && [ $i -lt 8 ]; do umount "$H" 2>/dev/null || break; i=$((i+1)); done; '

hosts_state() {   # cetak ACTIVE / CLEAN
   if [[ "$(rsh "H='$HOSTS_SYS'; if grep -q '# PATCHADS-BEGIN' \"\$H\" 2>/dev/null; then echo ACTIVE; else echo CLEAN; fi" | tail -n1)" == ACTIVE* ]]; then
       echo ACTIVE
   else
       echo CLEAN
   fi
}

hosts_apply() {
   local base n out
   rsh "H='$HOSTS_SYS'; $UNMOUNT_OURS" >/dev/null 2>&1
   base=$(rsh "cat '$HOSTS_SYS' 2>/dev/null" | tr -d '\r' | sed '/# PATCHADS-BEGIN/,/# PATCHADS-END/d')
   [[ -n "$base" ]] || base=$'127.0.0.1 localhost\n::1 ip6-localhost'
   {
       printf '%s\n' "$base"
       echo "$MARK_B"
       all_domains | awk '{ print "0.0.0.0 " $1; print ":: " $1 }'
       echo "$MARK_E"
   } > "$WORKDIR/hosts.new"
   n=$(all_domains | wc -l)
   out=$(rsh "cp '$WORKDIR/hosts.new' '$ROOT_TMP/patchads_hosts' && chmod 644 '$ROOT_TMP/patchads_hosts' && { chcon u:object_r:system_file:s0 '$ROOT_TMP/patchads_hosts' 2>/dev/null; true; } && mount -o bind '$ROOT_TMP/patchads_hosts' '$HOSTS_SYS' && echo MOUNTED || echo MOUNTFAIL" | tail -n1)
   if [[ "${out%$'\r'}" == MOUNTED && "$(hosts_state)" == ACTIVE ]]; then
       touch "$HOSTFLAG"
       rsh "ndc resolver flushdefaultif >/dev/null 2>&1; true" >/dev/null 2>&1
       echo -e "${GREEN}Blokir domain AKTIF ($n domain). Buka ulang app agar cache DNS-nya bersih.${NC}"
       return 0
   fi
   echo -e "${RED}Gagal menerapkan hosts (mount ditolak). Cek: root pakai 'su -mm' / Magisk, atau /system/etc/hosts tidak ada.${NC}"
   rsh "H='$HOSTS_SYS'; $UNMOUNT_OURS" >/dev/null 2>&1
   return 1
}

hosts_restore() {
   rsh "H='$HOSTS_SYS'; $UNMOUNT_OURS rm -f '$ROOT_TMP/patchads_hosts'" >/dev/null 2>&1
   if [[ "$(hosts_state)" == CLEAN ]]; then
       rm -f "$HOSTFLAG"
       echo -e "${GREEN}Blokir domain dilepas, hosts kembali ke asli.${NC}"
       return 0
   fi
   echo -e "${RED}hosts masih memuat penanda patch (umount ditolak). Reboot HP akan membersihkannya.${NC}"
   return 1
}

domain_menu() {
   check_root || { pause; return; }
   local sub nb nc
   while :; do
       nb=$(builtin_domains | wc -l); nc=0; [[ -f "$CUSTOM_DOMAINS" ]] && nc=$(wc -l < "$CUSTOM_DOMAINS")
       clear
       echo -e "${BLUE}=== Blokir Domain Iklan (seluruh sistem) ===${NC}"
       echo -e " Status : $([[ "$(hosts_state)" == ACTIVE ]] && echo -e "${GREEN}AKTIF${NC}" || echo -e "${RED}mati${NC}")"
       echo -e " Daftar : $nb bawaan + $nc impor\n"
       echo " 1. Aktifkan / perbarui blokir"
       echo " 2. Impor daftar domain (file / URL)"
       echo -e " ${GREEN}3. Lepas blokir (pulihkan hosts asli)${NC}"
       echo " 0. Kembali"
       ask "Pilih: " sub
       case "$(trim "$sub")" in
           1) hosts_apply; pause ;;
           2) import_domains ;;
           3) hosts_restore; pause ;;
           0) return ;;
           *) echo -e "${RED}Salah!${NC}"; sleep 1 ;;
       esac
   done
}

## =====================================================
##  Pulihkan / Status / Terapkan ulang
## =====================================================

restore_all() {
   local k pkgs=()
   mapfile -t pkgs < <(state_pkgs)
   LIST_PKGS=("${pkgs[@]}"); mapfile -t pkgs < <(net_state_pkgs); LIST_PKGS+=("${pkgs[@]}")
   prep_labels
   echo
   mapfile -t PICKED < <(state_pkgs); (( ${#PICKED[@]} > 0 )) && restore_components
   mapfile -t PICKED < <(net_state_pkgs); (( ${#PICKED[@]} > 0 )) && net_unblock_apps
   if [[ -f "$HOSTFLAG" || "$(hosts_state)" == ACTIVE ]]; then hosts_restore; fi
}

restore_menu() {
   check_root || { pause; return; }
   local sub pkgs=()
   while :; do
       clear
       echo -e "${YELLOW}=== Pulihkan (batalkan patch) ===${NC}"
       echo " 1. Komponen SDK iklan (pilih app)"
       echo " 2. Buka blokir internet (pilih app)"
       echo " 3. Lepas blokir domain"
       echo -e " ${GREEN}4. PULIHKAN SEMUA${NC}"
       echo " 0. Kembali"
       ask "Pilih: " sub
       case "$(trim "$sub")" in
           1) mapfile -t LIST_PKGS < <(state_pkgs)
              if (( ${#LIST_PKGS[@]} == 0 )); then echo -e "${GREEN}Belum ada app yang dipatch.${NC}"; sleep 1.5; continue; fi
              prep_labels
              LIST_TITLE="${YELLOW}=== Pulihkan Komponen Iklan ===${NC}"; LIST_TAG="${RED}[PATCH]${NC}"
              pick_from_list 1 "Pilih: " || continue
              echo; restore_components; pause ;;
           2) mapfile -t LIST_PKGS < <(net_state_pkgs)
              if (( ${#LIST_PKGS[@]} == 0 )); then echo -e "${GREEN}Tidak ada app yang diblokir.${NC}"; sleep 1.5; continue; fi
              prep_labels
              LIST_TITLE="${YELLOW}=== Buka Blokir Internet ===${NC}"; LIST_TAG="${RED}[BLOK]${NC}"
              pick_from_list 1 "Pilih: " || continue
              net_unblock_apps; pause ;;
           3) hosts_restore; pause ;;
           4) local k; ask "Pulihkan SEMUA patch (komponen, internet, domain)? (y/N) " k
              [[ "${k,,}" == y ]] && { restore_all; pause; } ;;
           0) return ;;
           *) echo -e "${RED}Salah!${NC}"; sleep 1 ;;
       esac
   done
}

status_menu() {
   check_root || { pause; return; }
   local p uid live pkgs=() n=0
   LIST_PKGS=(); mapfile -t pkgs < <(state_pkgs); LIST_PKGS+=("${pkgs[@]}")
   mapfile -t pkgs < <(net_state_pkgs); LIST_PKGS+=("${pkgs[@]}")
   prep_labels
   echo -e "${BLUE}=== Status Patch ===${NC}\n"
   echo -e "${YELLOW}Komponen SDK iklan dimatikan:${NC}"
   for p in $(state_pkgs); do n=$((n+1)); echo "  - ${LABEL[$p]:-$p}: $(wc -l < "$STATEDIR/$p.list") komponen"; done
   (( n == 0 )) && echo "  (tidak ada)"
   echo -e "\n${YELLOW}Internet diblokir:${NC}"
   live=$(rsh "iptables -w -S $NET_CHAIN 2>/dev/null" | grep -o -- '--uid-owner [0-9]*' | awk '{print $2}')
   n=0
   while read -r p uid; do
       [[ -z "$p" ]] && continue; n=$((n+1))
       if grep -qx "$uid" <<< "$live"; then echo -e "  - ${LABEL[$p]:-$p}  ${GREEN}[AKTIF]${NC}"
       else echo -e "  - ${LABEL[$p]:-$p}  ${RED}[HILANG - jalankan menu 7]${NC}"; fi
   done < <([[ -f "$NETSTATE" ]] && cat "$NETSTATE")
   (( n == 0 )) && echo "  (tidak ada)"
   echo -e "\n${YELLOW}Blokir domain:${NC} $([[ "$(hosts_state)" == ACTIVE ]] && echo -e "${GREEN}AKTIF${NC}" || { [[ -f "$HOSTFLAG" ]] && echo -e "${RED}HILANG - jalankan menu 7${NC}" || echo "mati"; })"
   pause
}

# Pasang ulang blokir yang tercatat (iptables & hosts hilang saat reboot)
reapply_all() {
   local p uid out
   echo -e "${BLUE}Menerapkan ulang blokir yang tercatat...${NC}"
   if [[ -f "$NETSTATE" ]]; then
       while read -r p uid; do
           [[ -z "$p" ]] && continue
           out=$(rsh "$(net_block_cmd "$uid")" | tail -n1)
           [[ "${out%$'\r'}" == OK ]] && echo -e "${GREEN}Internet diblokir → $p${NC}" || echo -e "${RED}Gagal → $p${NC}"
       done < "$NETSTATE"
   fi
   [[ -f "$HOSTFLAG" ]] && hosts_apply
   return 0
}

manual_refresh() {
   check_root || { pause; return; }
   local f
   echo -e "${BLUE}Memuat ulang nama aplikasi...${NC}"
   SECONDS=0
   for f in -3 -s; do
       rm -f "$CACHEDIR/label_${f//-/}.cache"
       fetch_packages "$f" nodis && load_labels "$f"
   done
   echo -e "${GREEN}Selesai (${SECONDS} detik).${NC}"
   pause
}

## =====================================================
##  MENU 9 - Hapus Banner Iklan (yang menutupi kolom chat)
## =====================================================
#  Banner di layar chat bukan komponen manifest, jadi dipakai kombinasi:
#   a. Deteksi app yang sedang tampil (atau pilih manual)
#   b. Pindai layar (uiautomator) -> tampilkan view banner iklan yang ditemukan
#   c. Matikan komponen SDK iklan app tsb (bisa dipulihkan, menu 5)
#   d. Blokir domain penyedia banner (hosts) -> banner gagal dimuat & biasanya menciut
#  Semua langkah memakai state yang sama, jadi menu 5 / 6 / 7 tetap berlaku.

# Domain tambahan khusus banner / jaringan iklan & survei (ikut aktif di menu 4)
banner_domains() {
   cat <<'DOM'
metroopinion.com
www.metroopinion.com
googleads4.g.doubleclick.net
googletagservices.com
www.googletagservices.com
adservice.google.co.id
ads.google.com
pagead2.googleadservices.com
adsafeprotected.com
moatads.com
criteo.com
criteo.net
taboola.com
outbrain.com
adform.net
rubiconproject.com
pubmatic.com
openx.net
casalemedia.com
smartadserver.com
ads.inmobi.com
i.l.inmobicdn.net
ads.pubmatic.com
bid.g.doubleclick.net
DOM
}

# Paket app yang sedang tampil di layar (bukan Termux)
foreground_pkg() {
   local out p
   out=$(rsh "dumpsys window 2>/dev/null | grep -E 'mCurrentFocus|mFocusedApp|topResumedActivity' | head -n5" | tr -d '\r')
   while IFS= read -r p; do
       p="${p%/}"
       [[ -z "$p" || "$p" == com.termux* || "$p" == android || "$p" == com.android.systemui ]] && continue
       printf '%s' "$p"; return 0
   done < <(grep -oE '[A-Za-z][A-Za-z0-9_]*(\.[A-Za-z0-9_]+)+/' <<< "$out")
   return 1
}

# Pindai layar: cetak view yang tampak seperti banner iklan (id / class / posisi)
banner_scan_ui() {
   local f="$ROOT_TMP/patchads_ui.xml" xml="$WORKDIR/ui.xml" n
   rsh "uiautomator dump '$f' >/dev/null 2>&1; cat '$f' 2>/dev/null; rm -f '$f'" 2>/dev/null | tr -d '\r' > "$xml"
   if ! grep -q '<node' "$xml"; then
       echo -e "  ${YELLOW}Layar tidak bisa dipindai (uiautomator gagal / app memblokir). Lanjut tanpa deteksi layar.${NC}"
       return 1
   fi
   n=0
   while IFS= read -r line; do
       [[ -z "$line" ]] && continue
       n=$((n+1))
       local rid cls bnd
       rid=$(sed -n 's/.*resource-id="\([^"]*\)".*/\1/p' <<< "$line")
       cls=$(sed -n 's/.* class="\([^"]*\)".*/\1/p' <<< "$line")
       bnd=$(sed -n 's/.*bounds="\([^"]*\)".*/\1/p' <<< "$line")
       echo -e "  ${GREEN}•${NC} ${rid:-(tanpa id)}  [${cls##*.}]  $bnd"
   done < <(grep -oE '<node [^>]*>' "$xml" | grep -iE 'resource-id="[^"]*(banner|adview|ad_|_ad[s_"]|ads?_container|advert)[^"]*"|class="[^"]*(AdView|AdManagerAdView|BannerView)[^"]*"' | head -n 8)
   (( n == 0 )) && echo -e "  ${YELLOW}Tidak ada view bertanda 'ad/banner' (iklan mungkin berupa WebView). Domain & SDK tetap bisa diblokir.${NC}"
   rm -f "$xml"
   return 0
}

banner_remove() {   # $1=pkg
   local pkg="$1" k
   LIST_PKGS=("$pkg"); prep_labels
   echo -e "\n${BLUE}App: ${YELLOW}${LABEL[$pkg]:-$pkg}${NC} ($pkg)"
   echo -e "${BLUE}[1/3] Memindai banner di layar...${NC}"
   banner_scan_ui || true
   echo -e "\n${BLUE}[2/3] Matikan komponen SDK iklan app ini${NC}"
   PICKED=("$pkg"); patch_apps          # konfirmasi & pencatatan state ada di dalam patch_apps
   echo -e "\n${BLUE}[3/3] Blokir domain penyedia banner (seluruh sistem)${NC}"
   ask "Aktifkan blokir domain sekarang? (Y/n) " k
   if [[ "${k,,}" != n ]]; then hosts_apply; fi
   rsh "am force-stop $pkg" >/dev/null 2>&1
   echo -e "\n${GREEN}Selesai. Buka ulang ${LABEL[$pkg]:-$pkg}.${NC}"
   echo -e "${YELLOW}Catatan: bila banner sudah hilang tapi masih ada ruang kosong, itu bawaan layout app (tidak bisa dibuang tanpa mengubah APK).${NC}"
   echo -e "${YELLOW}Batalkan lewat menu 5. Setelah reboot jalankan menu 7.${NC}"
   pause
}

banner_menu() {
   check_root || { pause; return; }
   local sub pkg s
   while :; do
       clear
       echo -e "${BLUE}=== Hapus Banner Iklan (menghalangi chat) ===${NC}\n"
       echo " 1. Deteksi otomatis app yang sedang tampil"
       echo " 2. Pilih app manual dari daftar"
       echo " 3. Hanya blokir domain banner (tanpa ubah app)"
       echo " 0. Kembali"
       ask "Pilih: " sub
       case "$(trim "$sub")" in
           1) echo -e "\n${YELLOW}Buka app chat sampai banner iklan terlihat.${NC}"
              echo -e "${YELLOW}Pindai dalam 8 detik (pakai split-screen / floating Termux, atau pindah app).${NC}"
              for s in 8 7 6 5 4 3 2 1; do printf '\r  %s... ' "$s"; sleep 1; done; echo
              pkg=$(foreground_pkg)
              if [[ -z "$pkg" ]]; then
                  echo -e "${RED}Gagal mendeteksi app di layar. Pakai menu 2.${NC}"; pause; continue
              fi
              ask "Terdeteksi: $pkg — lanjut? (Y/n) " s
              [[ "${s,,}" == n ]] && continue
              is_installed "$pkg" || { echo -e "${RED}Paket tidak ditemukan.${NC}"; pause; continue; }
              banner_remove "$pkg" ;;
           2) echo -e "${BLUE}Membaca daftar aplikasi...${NC}"
              if ! fetch_packages -3 nodis; then
                  echo -e "${RED}Tidak ada aplikasi terdata.${NC}"; pause; continue
              fi
              load_labels -3
              LIST_PKGS=("${PKGS[@]}")
              LIST_TITLE="${BLUE}=== Pilih app yang bannernya mau dihapus ===${NC}"; LIST_TAG=""
              pick_from_list 0 "Pilih app: " || continue
              banner_remove "${PICKED[0]}" ;;
           3) hosts_apply; pause ;;
           0) return ;;
           *) echo -e "${RED}Salah!${NC}"; sleep 1 ;;
       esac
   done
}

## --- Eksekusi Utama --- ##

main() {
   if [[ "${1:-}" == --reapply ]]; then
       detect_root || { echo "Root tidak terdeteksi."; exit 1; }
       reapply_all; exit 0
   fi
   if ! detect_root; then
       echo -e "${YELLOW}Root tidak terdeteksi. Semua fitur butuh su.${NC}"
       sleep 1.5
   fi
   find_aapt || true
   while :; do
       clear
       echo -e "${YELLOW}╔══════════════════════════════════════╗${NC}"
       echo -e "${GREEN}           PATCH IKLAN APP            ${NC}"
       echo -e "${YELLOW}╚══════════════════════════════════════╝${NC}\n"
       echo " 1. Hapus Iklan (SDK) - App Non-System"
       echo -e " 2. Hapus Iklan (SDK) - App ${YELLOW}SYSTEM${NC}"
       echo " 3. Blokir Internet per App"
       echo " 4. Blokir Domain Iklan (seluruh sistem)"
       echo -e " ${GREEN}5. Pulihkan (batalkan patch)${NC}"
       echo " 6. Status patch"
       echo " 7. Terapkan ulang blokir (setelah reboot)"
       echo " 8. Refresh Label"
       echo -e " ${GREEN}9. Hapus Banner Iklan (menghalangi chat)${NC}"
       echo -e " 0. ${RED}KELUAR${NC}"
       echo
       ask "Pilih: " pil
       case "$(trim "$pil")" in
           1) patch_menu 0 ;;
           2) patch_menu 1 ;;
           3) net_menu ;;
           4) domain_menu ;;
           5) restore_menu ;;
           6) status_menu ;;
           7) check_root && { reapply_all; pause; } || pause ;;
           8) manual_refresh ;;
           9) banner_menu ;;
           0) exit 0 ;;
           *) echo -e "${RED}Salah!${NC}"; sleep 1 ;;
       esac
   done
}

# Jalan hanya bila dieksekusi langsung (bukan di-source untuk pengujian)
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then main "$@"; fi
