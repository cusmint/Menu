#!/bin/bash

# ====================================================
# VOID 0: AUTO-BRIDGE TERMUX TO PROOT DEBIAN
# ====================================================
if [ ! -f /etc/debian_version ]; then
    echo -e "\033[0;36m[+] Mendeteksi lingkungan Native Termux...\033[0m"
    echo -e "\033[0;32m[+] Otomatis berpindah dan mengeksekusi di PRoot Debian...\033[0m\n"

    # Ambil lokasi absolut berkas script ini
    SCRIPT_PATH="$(readlink -f "$0")"

    # Jalankan ulang script ini secara otomatis di dalam PRoot Debian
    exec proot-distro login debian -- bash "$SCRIPT_PATH" "$@"
    exit 0
fi

# ====================================================
# VOID 1: INISIALISASI & DEPENDENCY CHECK (DI DEBIAN)
# ====================================================
GREEN='\033[0;32m'
CYAN='\033[0;36m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m'

clear
echo -e "${CYAN}====================================================${NC}"
echo -e "${GREEN}  PDF TO DOCX (WORD) EDITABLE - TUAN MUDA           ${NC}"
echo -e "${GREEN}  (teks, tabel, gambar & posisi tetap bisa disunting)${NC}"
echo -e "${CYAN}====================================================${NC}"

# python3 + pip
NEED_APT=0
command -v python3 &> /dev/null || NEED_APT=1
python3 -m pip --version &> /dev/null || NEED_APT=1

if [ "$NEED_APT" -eq 1 ]; then
    echo -e "${YELLOW}[+] Memasang python3 & pip di Debian...${NC}"
    apt update && apt install -y python3 python3-pip
fi

# pdf2docx (membawa PyMuPDF + python-docx + opencv)
if ! python3 -W ignore -c "import pdf2docx, docx, pymupdf" &> /dev/null; then
    echo -e "${YELLOW}[+] Memasang pdf2docx, PyMuPDF & python-docx (sekali saja, agak lama)...${NC}"
    pip3 install --break-system-packages pdf2docx 2> /dev/null || pip3 install pdf2docx
    if ! python3 -W ignore -c "import pdf2docx, docx, pymupdf" &> /dev/null; then
        echo -e "${RED}[ERROR] pdf2docx gagal dipasang. Cek koneksi internet lalu jalankan ulang.${NC}"
        exit 1
    fi
fi

# ====================================================
# VOID 2: PENGATURAN TERSIMPAN (DEFAULT + LOAD/SAVE)
# ====================================================
CONF_FILE="${HOME:-/root}/.pdf2docx.conf"

DEFAULT_DIR="/sdcard/Download"
[ -d "$DEFAULT_DIR" ] || DEFAULT_DIR="$(pwd)"

TARGET_DIR="$DEFAULT_DIR"
STREAM_TABLE=1        # 1 = deteksi tabel tanpa garis juga
EDIT_MODE=1           # 1 = mode edit: teks mengalir (reflow) seperti docx asli
OCR_MODE=0            # 0 = tanya jika PDF hasil scan, 1 = selalu OCR otomatis
OCR_LANG="ind+eng"

# muat pengaturan tersimpan (jika ada)
[ -f "$CONF_FILE" ] && . "$CONF_FILE" 2> /dev/null

# validasi nilai hasil load
case "$STREAM_TABLE" in 0|1) ;; *) STREAM_TABLE=1 ;; esac
case "$OCR_MODE" in 0|1) ;; *) OCR_MODE=0 ;; esac
case "$EDIT_MODE" in 0|1) ;; *) EDIT_MODE=1 ;; esac
[[ "$OCR_LANG" =~ ^[a-z_]+(\+[a-z_]+)*$ ]] || OCR_LANG="ind+eng"
[ -n "$TARGET_DIR" ] || TARGET_DIR="$DEFAULT_DIR"

save_conf() {
    {
        printf 'TARGET_DIR=%q\n' "$TARGET_DIR"
        printf 'STREAM_TABLE=%q\n' "$STREAM_TABLE"
        printf 'OCR_MODE=%q\n' "$OCR_MODE"
        printf 'EDIT_MODE=%q\n' "$EDIT_MODE"
        printf 'OCR_LANG=%q\n' "$OCR_LANG"
    } > "$CONF_FILE"
}

onoff() { [ "$1" = "1" ] && echo "AKTIF" || echo "MATI"; }

pause() { echo; read -rp "Tekan Enter untuk kembali ke menu..." _; }

# ====================================================
# VOID 3: MENU UTAMA
# ====================================================
show_menu() {
    clear
    local dir_note=""
    [ -d "$TARGET_DIR" ] || dir_note=" ${RED}(tidak ditemukan!)${NC}"
    local ocr_txt="Tanya dulu jika PDF scan"
    [ "$OCR_MODE" = "1" ] && ocr_txt="Otomatis (bahasa: $OCR_LANG)"

    echo -e "${CYAN}====================================================${NC}"
    echo -e "${GREEN}  PDF TO DOCX (WORD) EDITABLE - TUAN MUDA           ${NC}"
    echo -e "${CYAN}====================================================${NC}"
    echo -e "${YELLOW} PENGATURAN TERSIMPAN${NC}"
    echo -e "  Direktori     : ${GREEN}${TARGET_DIR}${NC}${dir_note}"
    echo -e "  Tabel tanpa garis : ${GREEN}$(onoff "$STREAM_TABLE")${NC}"
    echo -e "  Mode edit (reflow): ${GREEN}$(onoff "$EDIT_MODE")${NC}"
    echo -e "  OCR (PDF scan): ${GREEN}${ocr_txt}${NC}"
    echo -e "${CYAN}----------------------------------------------------${NC}"
    echo -e " ${GREEN}[1]${NC} Pilih direktori"
    echo -e " ${GREEN}[2]${NC} Deteksi tabel tanpa garis (aktif/mati)"
    echo -e " ${GREEN}[3]${NC} Pengaturan OCR untuk PDF hasil scan"
    echo -e " ${GREEN}[4]${NC} Convert 1 file PDF ke DOCX"
    echo -e " ${GREEN}[5]${NC} Convert SEMUA PDF di direktori ke DOCX"
    echo -e " ${GREEN}[6]${NC} Mode edit / reflow (aktif/mati)"
    echo -e " ${GREEN}[0]${NC} Keluar"
    echo -e "${CYAN}====================================================${NC}"
    echo -ne "${YELLOW}Pilih menu: ${NC}"
}

menu_direktori() {
    echo -e "\n${CYAN}--- PILIH DIREKTORI ---${NC}"
    echo -e "${YELLOW}Masukkan path direktori (Enter = tetap: $TARGET_DIR):${NC}"
    read -r new_dir
    [ -z "$new_dir" ] && return
    new_dir="${new_dir/#\~/$HOME}"
    if [ ! -d "$new_dir" ]; then
        echo -e "${RED}[ERROR] Direktori '$new_dir' tidak ditemukan! Pengaturan tidak diubah.${NC}"
        pause; return
    fi
    TARGET_DIR="$(cd "$new_dir" && pwd)"
    save_conf
    echo -e "${GREEN}[OK] Direktori disimpan: $TARGET_DIR${NC}"
    pause
}

menu_stream() {
    if [ "$STREAM_TABLE" = "1" ]; then STREAM_TABLE=0; else STREAM_TABLE=1; fi
    save_conf
    echo -e "\n${GREEN}[OK] Deteksi tabel tanpa garis: $(onoff "$STREAM_TABLE")${NC}"
    echo -e "${YELLOW}Tips: matikan jika teks biasa salah dikira tabel.${NC}"
    pause
}

menu_edit() {
    if [ "$EDIT_MODE" = "1" ]; then EDIT_MODE=0; else EDIT_MODE=1; fi
    save_conf
    echo -e "\n${GREEN}[OK] Mode edit (reflow): $(onoff "$EDIT_MODE")${NC}"
    echo -e "${YELLOW}AKTIF : teks menyambung otomatis saat disunting (seperti docx asli), posisi bisa bergeser sedikit.${NC}"
    echo -e "${YELLOW}MATI  : paling mirip PDF, tetapi baris kaku seperti PDF.${NC}"
    pause
}

menu_ocr() {
    echo -e "\n${CYAN}--- OCR UNTUK PDF HASIL SCAN ---${NC}"
    echo -e " ${GREEN}[1]${NC} Tanya dulu jika PDF terdeteksi scan"
    echo -e " ${GREEN}[2]${NC} Selalu OCR otomatis jika PDF scan"
    echo -e " ${GREEN}[3]${NC} Ganti bahasa OCR (sekarang: $OCR_LANG)"
    echo -e "${YELLOW}Pilih (Enter = tetap):${NC}"
    read -r choice
    case "$choice" in
        1) OCR_MODE=0 ;;
        2) OCR_MODE=1 ;;
        3)
            echo -e "${YELLOW}Kode bahasa tesseract, pisahkan dengan + (contoh: ind+eng):${NC}"
            read -r lang
            if [[ "$lang" =~ ^[a-z_]+(\+[a-z_]+)*$ ]]; then
                OCR_LANG="$lang"
            else
                echo -e "${RED}[!] Format tidak valid, bahasa tidak diubah.${NC}"
                pause; return
            fi
            ;;
        *) return ;;
    esac
    save_conf
    echo -e "${GREEN}[OK] Pengaturan OCR disimpan.${NC}"
    pause
}

# ====================================================
# VOID 4: OCR OPSIONAL (HANYA UNTUK PDF SCAN)
# ====================================================
ensure_ocr_tools() {
    if command -v ocrmypdf &> /dev/null && command -v tesseract &> /dev/null; then
        return 0
    fi
    echo -e "${YELLOW}[+] Memasang ocrmypdf & tesseract (sekali saja)...${NC}"
    apt update && apt install -y ocrmypdf tesseract-ocr tesseract-ocr-eng tesseract-ocr-ind
    command -v ocrmypdf &> /dev/null
}

# keluaran: "total_halaman halaman_tanpa_teks" atau "ERR:pesan"
scan_check() {
    python3 - "$1" << 'EOF'
import sys
try:
    try:
        import pymupdf as fitz
    except ImportError:
        import fitz
    d = fitz.open(sys.argv[1])
    if d.needs_pass:
        print("ERR:PDF terkunci sandi"); sys.exit(0)
    total = len(d); notext = 0
    for p in d:
        if len(p.get_text("text").strip()) < 5:
            notext += 1
    print("%d %d" % (total, notext))
except Exception as e:
    print("ERR:%s" % (str(e) or type(e).__name__))
EOF
}

# ====================================================
# VOID 5: CONVERT SATU FILE PDF -> DOCX
# ====================================================
# $1 = path PDF, $2 = rentang halaman ("" = semua, "3" atau "2-5")
convert_one() {
    local SRC="$1" RANGE="$2"
    local FILE_DIR FILE_NAME BASE_NAME OUTPUT_DOCX WORK_PDF TMP_OCR=""
    FILE_DIR=$(dirname "$SRC")
    FILE_NAME=$(basename "$SRC")
    BASE_NAME="${FILE_NAME%.*}"
    OUTPUT_DOCX="$FILE_DIR/${BASE_NAME}.docx"
    WORK_PDF="$SRC"

    echo -e "\n${CYAN}[+] File: $FILE_NAME${NC}"

    if [ ! -s "$SRC" ]; then
        echo -e "${RED}[ERROR] File '$FILE_NAME' kosong (0 byte). Unduh atau salin ulang file PDF-nya.${NC}"
        return 1
    fi

    # --- cek PDF scan ---
    local chk total notext
    chk=$(scan_check "$SRC")
    if [[ "$chk" == ERR:* ]]; then
        echo -e "${RED}[ERROR] PDF tidak bisa dibuka: ${chk#ERR:}${NC}"
        return 1
    fi
    total=${chk% *}; notext=${chk#* }

    if [ "$total" -gt 0 ] && [ "$notext" -ge $(( (total + 1) / 2 )) ]; then
        echo -e "${YELLOW}[!] $notext dari $total halaman tidak punya teks (kemungkinan hasil scan/gambar).${NC}"
        echo -e "${YELLOW}    Tanpa OCR, isinya akan jadi gambar dan TIDAK bisa disunting.${NC}"
        local do_ocr="n"
        if [ "$OCR_MODE" = "1" ]; then
            do_ocr="y"
        else
            echo -ne "${YELLOW}Jalankan OCR agar teks bisa disunting? (y/N): ${NC}"
            read -r do_ocr
        fi
        if [[ "$do_ocr" =~ ^[yY]$ ]]; then
            if ensure_ocr_tools; then
                TMP_OCR="$(mktemp /tmp/pdf2docx_ocr_XXXXXX.pdf)"
                echo -e "${CYAN}[+] Menjalankan OCR (bahasa: $OCR_LANG), mohon tunggu...${NC}"
                if ocrmypdf --skip-text --deskew --output-type pdf -l "$OCR_LANG" "$SRC" "$TMP_OCR" > /tmp/pdf2docx_ocr.log 2>&1; then
                    WORK_PDF="$TMP_OCR"
                    echo -e "${GREEN}[OK] OCR selesai.${NC}"
                else
                    echo -e "${RED}[!] OCR gagal (lihat /tmp/pdf2docx_ocr.log). Lanjut tanpa OCR.${NC}"
                    rm -f "$TMP_OCR"; TMP_OCR=""
                fi
            else
                echo -e "${RED}[!] ocrmypdf tidak bisa dipasang. Lanjut tanpa OCR.${NC}"
            fi
        fi
    fi

    echo -e "${CYAN}[+] Membaca struktur PDF & menyusun DOCX (teks, tabel, gambar)...${NC}"
    rm -f "$OUTPUT_DOCX"   # hapus hasil lama agar status sukses tidak palsu

python3 - "$WORK_PDF" "$OUTPUT_DOCX" "$RANGE" "$STREAM_TABLE" "$BASE_NAME" "$EDIT_MODE" << 'EOF'
import sys, os, warnings
warnings.filterwarnings("ignore")

pdf_path, docx_path, rng, stream, title, edit = sys.argv[1:7]

_real_err = sys.stderr
sys.stderr = open(os.devnull, "w")   # sembunyikan FutureWarning dari dalam library
try:
    try:
        import pymupdf as fitz
    except ImportError:
        import fitz
    from pdf2docx import Converter
except Exception as e:
    sys.stderr = _real_err
    print("[ERROR] Library belum lengkap: %s" % e)
    sys.exit(1)
sys.stderr = _real_err

# --- rentang halaman (input 1-based, pdf2docx 0-based & end eksklusif)
try:
    d = fitz.open(pdf_path)
    n = len(d)
    d.close()
except Exception as e:
    print("[ERROR] PDF tidak bisa dibuka: %s" % (str(e) or type(e).__name__))
    sys.exit(1)
if n == 0:
    print("[ERROR] PDF ini tidak memiliki halaman.")
    sys.exit(1)

start, end = 0, n
rng = rng.strip()
if rng:
    try:
        if "-" in rng:
            a, b = rng.split("-", 1)
            a = int(a) if a.strip() else 1
            b = int(b) if b.strip() else n
        else:
            a = b = int(rng)
        a = max(1, min(a, n)); b = max(a, min(b, n))
        start, end = a - 1, b
    except ValueError:
        print("[!] Rentang halaman tidak valid, memakai semua halaman.")

settings = dict(
    ignore_page_error=True,          # halaman bermasalah dilewati, bukan menggagalkan semua
    parse_lattice_table=True,        # tabel bergaris -> tabel Word asli
    parse_stream_table=(stream == "1"),  # tabel tanpa garis -> tabel Word
    clip_image_res_ratio=4.0,        # resolusi gambar tinggi agar tidak pecah
    delete_end_line_hyphen=False,
)

cv = None
try:
    cv = Converter(pdf_path)
    try:
        cv.convert(docx_path, start=start, end=end, multi_processing=False, **settings)
    except TypeError:
        # versi pdf2docx lama: tidak mengenal sebagian opsi
        cv.convert(docx_path, start=start, end=end)
except Exception as e:
    print("[ERROR] Gagal konversi: %s: %s" % (type(e).__name__, e))
    sys.exit(1)
finally:
    if cv is not None:
        try: cv.close()
        except Exception: pass

if not os.path.isfile(docx_path) or os.path.getsize(docx_path) == 0:
    print("[ERROR] File DOCX tidak terbentuk.")
    sys.exit(1)

def reflow(doc):
    """Ubah hasil layout-kaku jadi teks yang mengalir seperti docx asli."""
    from docx.oxml.ns import qn
    from docx.oxml import OxmlElement
    body = doc.element.body
    n_sp = 0
    for sp in body.iter(qn("w:spacing")):
        # jarak baris 'exact' membuat teks terpotong/kaku saat disunting
        if sp.get(qn("w:lineRule")) == "exact":
            sp.set(qn("w:lineRule"), "atLeast")
            n_sp += 1
    n_br = 0
    for p in list(body.iter(qn("w:p"))):
        nodes = [e for e in p.iter() if e.tag in (qn("w:t"), qn("w:br"))]
        total = "".join((e.text or "") for e in nodes if e.tag == qn("w:t"))
        if len(total) < 100:       # judul/alamat pendek: biarkan apa adanya
            continue
        last = ""
        for e in nodes:
            if e.tag == qn("w:t"):
                if e.text and e.text.strip():
                    last = e.text
                continue
            if e.get(qn("w:type")) not in (None, "textWrapping"):
                continue           # page/column break dibiarkan
            if last.rstrip().endswith((".", ":", ";", "!", "?")):
                continue           # akhir kalimat: pertahankan baris baru
            t = OxmlElement("w:t")
            t.set("{http://www.w3.org/XML/1998/namespace}space", "preserve")
            t.text = " "
            e.getparent().replace(e, t)
            n_br += 1
    return n_sp, n_br

# --- verifikasi & rapikan properti dokumen
try:
    import docx
    doc = docx.Document(docx_path)
    doc.core_properties.title = title
    if edit == "1":
        try:
            n_sp, n_br = reflow(doc)
            print("mode edit: %d jarak baris dilonggarkan, %d pemenggalan baris disambung" % (n_sp, n_br))
        except Exception as e:
            print("[!] Mode edit dilewati: %s" % e)
    doc.save(docx_path)
    paras = sum(1 for p in doc.paragraphs if p.text.strip())
    tables = len(doc.tables)
    imgs = len(doc.inline_shapes)
    print("halaman: %d | paragraf: %d | tabel: %d | gambar inline: %d" % (end - start, paras, tables, imgs))
except Exception as e:
    print("[!] DOCX terbentuk tetapi verifikasi gagal: %s" % e)
EOF

    [ -n "$TMP_OCR" ] && rm -f "$TMP_OCR"

    if [ -s "$OUTPUT_DOCX" ]; then
        echo -e "${GREEN}[SUCCESS] Konversi berhasil!${NC}"
        echo -e "${CYAN}File DOCX disimpan di: $OUTPUT_DOCX${NC}"
        return 0
    else
        echo -e "${RED}[ERROR] Gagal membuat file DOCX.${NC}"
        return 1
    fi
}

# ====================================================
# VOID 6: DAFTAR FILE & PEMILIHAN
# ====================================================
list_pdfs() {
    if [ ! -d "$TARGET_DIR" ]; then
        echo -e "${RED}[ERROR] Direktori '$TARGET_DIR' tidak ditemukan! Pilih lewat menu 1.${NC}"
        return 1
    fi

    shopt -s nullglob nocaseglob
    PDF_FILES=("$TARGET_DIR"/*.pdf)
    shopt -u nullglob nocaseglob

    if [ ${#PDF_FILES[@]} -eq 0 ]; then
        echo -e "${RED}[!] Tidak ditemukan file .pdf di direktori tersebut.${NC}"
        return 1
    fi
    return 0
}

do_convert_single() {
    list_pdfs || return 1
    echo -e "\n${CYAN}--- DAFTAR FILE PDF DI: $TARGET_DIR ---${NC}"
    local count=1 file
    for file in "${PDF_FILES[@]}"; do
        echo -e " ${GREEN}[$count]${NC} $(basename "$file")"
        ((count++))
    done

    echo -e "\n${YELLOW}Pilih nomor file PDF (1-${#PDF_FILES[@]}, Enter = batal):${NC}"
    read -r FILE_INDEX
    [ -z "$FILE_INDEX" ] && return 0

    if ! [[ "$FILE_INDEX" =~ ^[0-9]+$ ]] || [ "$FILE_INDEX" -lt 1 ] || [ "$FILE_INDEX" -gt "${#PDF_FILES[@]}" ]; then
        echo -e "${RED}[ERROR] Pilihan nomor tidak valid!${NC}"
        return 1
    fi

    echo -e "${YELLOW}Rentang halaman (contoh: 3 atau 2-5, Enter = semua halaman):${NC}"
    read -r PAGE_RANGE

    convert_one "${PDF_FILES[$((FILE_INDEX-1))]}" "$PAGE_RANGE"
}

do_convert_all() {
    list_pdfs || return 1
    echo -e "\n${CYAN}--- Ditemukan ${#PDF_FILES[@]} file PDF di: $TARGET_DIR ---${NC}"
    echo -ne "${YELLOW}Convert semuanya ke DOCX? File .docx lama bernama sama akan ditimpa. (y/N): ${NC}"
    read -r yn
    [[ "$yn" =~ ^[yY]$ ]] || return 0

    local ok=0 fail=0 file
    for file in "${PDF_FILES[@]}"; do
        if convert_one "$file" ""; then ((ok++)); else ((fail++)); fi
    done
    echo -e "\n${CYAN}====== RINGKASAN ======${NC}"
    echo -e "${GREEN}Berhasil: $ok${NC} | ${RED}Gagal: $fail${NC}"
}

# ====================================================
# VOID 7: LOOP MENU
# ====================================================
while true; do
    show_menu
    read -r MENU_CHOICE
    case "$MENU_CHOICE" in
        1) menu_direktori ;;
        2) menu_stream ;;
        3) menu_ocr ;;
        4) do_convert_single; pause ;;
        5) do_convert_all; pause ;;
        6) menu_edit ;;
        0|q|Q) echo -e "\n${GREEN}Sampai jumpa, Tuan Muda.${NC}"; exit 0 ;;
        *) echo -e "${RED}[!] Pilihan tidak valid.${NC}"; sleep 1 ;;
    esac
done
