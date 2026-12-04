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
echo -e "${GREEN}  PDF SPECTRO TO HTML INTERACTIVE - TUAN MUDA       ${NC}"
echo -e "${GREEN}  (mode presisi: baca garis, sel, warna & posisi)   ${NC}"
echo -e "${CYAN}====================================================${NC}"

# poppler-utils (pdftoppm, untuk logo) + python3 + pdfplumber (geometri PDF)
NEED_APT=0
command -v python3  &> /dev/null || NEED_APT=1
command -v pdftoppm &> /dev/null || NEED_APT=1
python3 -m pip --version &> /dev/null || NEED_APT=1

if [ "$NEED_APT" -eq 1 ]; then
    echo -e "${YELLOW}[+] Memasang python3, pip & poppler-utils di Debian...${NC}"
    apt update && apt install -y python3 python3-pip poppler-utils
fi

if ! python3 -c "import pdfplumber" &> /dev/null; then
    echo -e "${YELLOW}[+] Memasang pdfplumber (sekali saja)...${NC}"
    pip3 install --break-system-packages pdfplumber 2> /dev/null || pip3 install pdfplumber
    if ! python3 -c "import pdfplumber" &> /dev/null; then
        echo -e "${RED}[ERROR] pdfplumber gagal dipasang. Cek koneksi internet lalu jalankan ulang.${NC}"
        exit 1
    fi
fi

# ====================================================
# VOID 2: PENGATURAN TERSIMPAN (DEFAULT + LOAD/SAVE)
# ====================================================
CONF_FILE="${HOME:-/root}/.pdf2html.conf"

DEFAULT_DIR="/sdcard/Download"
[ -d "$DEFAULT_DIR" ] || DEFAULT_DIR="$(pwd)"

TARGET_DIR="$DEFAULT_DIR"
PAPER="A4"
MARGIN_MM=5
PADDING_MM=0

# muat pengaturan tersimpan (jika ada)
[ -f "$CONF_FILE" ] && . "$CONF_FILE" 2> /dev/null

is_num() { [[ "$1" =~ ^[0-9]+([.][0-9]+)?$ ]]; }

# validasi nilai hasil load
case "$PAPER" in A4|A3|ORI) ;; *) PAPER="A4" ;; esac
is_num "$MARGIN_MM"  || MARGIN_MM=5
is_num "$PADDING_MM" || PADDING_MM=0
[ -n "$TARGET_DIR" ] || TARGET_DIR="$DEFAULT_DIR"

save_conf() {
    {
        printf 'TARGET_DIR=%q\n' "$TARGET_DIR"
        printf 'PAPER=%q\n' "$PAPER"
        printf 'MARGIN_MM=%q\n' "$MARGIN_MM"
        printf 'PADDING_MM=%q\n' "$PADDING_MM"
    } > "$CONF_FILE"
}

paper_label() {
    case "$PAPER" in
        A3)  echo "A3 (297 x 420 mm)" ;;
        ORI) echo "Sesuai ukuran PDF asli" ;;
        *)   echo "A4 (210 x 297 mm)" ;;
    esac
}

pause() { echo; read -rp "Tekan Enter untuk kembali ke menu..." _; }

# ====================================================
# VOID 3: MENU UTAMA
# ====================================================
show_menu() {
    clear
    local dir_note=""
    [ -d "$TARGET_DIR" ] || dir_note=" ${RED}(tidak ditemukan!)${NC}"

    echo -e "${CYAN}====================================================${NC}"
    echo -e "${GREEN}  PDF SPECTRO TO HTML INTERACTIVE - TUAN MUDA       ${NC}"
    echo -e "${CYAN}====================================================${NC}"
    echo -e "${YELLOW} PENGATURAN TERSIMPAN${NC}"
    echo -e "  Direktori : ${GREEN}${TARGET_DIR}${NC}${dir_note}"
    echo -e "  Kertas    : ${GREEN}$(paper_label)${NC}"
    echo -e "  Margin    : ${GREEN}${MARGIN_MM} mm${NC}"
    echo -e "  Padding   : ${GREEN}${PADDING_MM} mm${NC}"
    echo -e "${CYAN}----------------------------------------------------${NC}"
    echo -e " ${GREEN}[1]${NC} Pilih direktori"
    echo -e " ${GREEN}[2]${NC} Ukuran kertas"
    echo -e " ${GREEN}[3]${NC} Padding & margin"
    echo -e " ${GREEN}[4]${NC} Convert PDF ke HTML"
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

menu_kertas() {
    echo -e "\n${CYAN}--- UKURAN KERTAS HASIL HTML ---${NC}"
    echo -e " ${GREEN}[1]${NC} A4  (210 x 297 mm)"
    echo -e " ${GREEN}[2]${NC} A3  (297 x 420 mm)"
    echo -e " ${GREEN}[3]${NC} Sesuai ukuran PDF asli"
    echo -e "${YELLOW}Pilih ukuran (Enter = tetap: $(paper_label)):${NC}"
    read -r choice
    case "$choice" in
        1) PAPER="A4" ;;
        2) PAPER="A3" ;;
        3) PAPER="ORI" ;;
        *) return ;;
    esac
    save_conf
    echo -e "${GREEN}[OK] Kertas disimpan: $(paper_label)${NC}"
    pause
}

menu_margin_padding() {
    echo -e "\n${CYAN}--- PADDING & MARGIN ---${NC}"
    echo -e "${YELLOW}Margin / jarak ke tepi kertas dalam mm (Enter = tetap: $MARGIN_MM):${NC}"
    read -r v
    if [ -n "$v" ]; then
        if is_num "$v"; then MARGIN_MM="$v"; else echo -e "${RED}[!] Bukan angka, margin tidak diubah.${NC}"; fi
    fi

    echo -e "${YELLOW}Padding / ruang tambahan di dalam margin dalam mm (Enter = tetap: $PADDING_MM):${NC}"
    read -r v
    if [ -n "$v" ]; then
        if is_num "$v"; then PADDING_MM="$v"; else echo -e "${RED}[!] Bukan angka, padding tidak diubah.${NC}"; fi
    fi

    save_conf
    echo -e "${GREEN}[OK] Disimpan -> Margin: ${MARGIN_MM} mm | Padding: ${PADDING_MM} mm${NC}"
    pause
}

# ====================================================
# VOID 4: CONVERT PDF -> HTML (PILIH FILE LALU PARSER)
# ====================================================
do_convert() {
    if [ ! -d "$TARGET_DIR" ]; then
        echo -e "${RED}[ERROR] Direktori '$TARGET_DIR' tidak ditemukan! Pilih lewat menu 1.${NC}"
        return 1
    fi

    echo -e "\n${CYAN}--- DAFTAR FILE PDF DI: $TARGET_DIR ---${NC}"

    shopt -s nullglob
    PDF_FILES=("$TARGET_DIR"/*.pdf "$TARGET_DIR"/*.PDF)
    shopt -u nullglob

    if [ ${#PDF_FILES[@]} -eq 0 ]; then
        echo -e "${RED}[!] Tidak ditemukan file .pdf di direktori tersebut.${NC}"
        return 1
    fi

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

    SELECTED_FILE="${PDF_FILES[$((FILE_INDEX-1))]}"
    FILE_DIR=$(dirname "$SELECTED_FILE")
    FILE_NAME=$(basename "$SELECTED_FILE")
    BASE_NAME="${FILE_NAME%.*}"
    OUTPUT_HTML="$FILE_DIR/${BASE_NAME}_interaktif.html"

    echo -e "${CYAN}[+] Kertas: $(paper_label) | Margin: ${MARGIN_MM} mm | Padding: ${PADDING_MM} mm${NC}"
    echo -e "\n${CYAN}[+] Membaca struktur PDF & menyusun HTML presisi...${NC}"

rm -f "$OUTPUT_HTML"   # hapus hasil lama agar status sukses tidak palsu
python3 - "$SELECTED_FILE" "$OUTPUT_HTML" "$BASE_NAME" "$PAPER" "$MARGIN_MM" "$PADDING_MM" << 'EOF'
import sys, os, html, base64, bisect, subprocess, tempfile, collections
import pdfplumber

pdf_path, html_path, base_name = sys.argv[1], sys.argv[2], sys.argv[3]
PAPER = sys.argv[4] if len(sys.argv) > 4 else 'ORI'
MARGIN_MM = float(sys.argv[5]) if len(sys.argv) > 5 else 0.0
PADDING_MM = float(sys.argv[6]) if len(sys.argv) > 6 else 0.0
PAPERS = {'A4': (595.276, 841.89), 'A3': (841.89, 1190.551)}
MM = 72.0 / 25.4

def target_page(PW, PH):
    """ukuran kertas tujuan + skala & posisi isi (orientasi mengikuti PDF)"""
    if PAPER in PAPERS:
        TW, TH = PAPERS[PAPER]
        if PW > PH:
            TW, TH = TH, TW
    else:
        TW, TH = PW, PH
    inset = (MARGIN_MM + PADDING_MM) * MM
    aw, ah = TW - 2 * inset, TH - 2 * inset
    if aw <= 10 or ah <= 10:
        inset, aw, ah = 0.0, TW, TH
    k = min(aw / PW, ah / PH)
    ox = inset + (aw - PW * k) / 2.0
    oy = inset
    return TW, TH, k, ox, oy
BASELINE = 0.84          # posisi baseline di dalam line-box (satuan em)
PAGE_SIZES = {}          # (lebar, tinggi kertas tujuan) -> nomor, untuk @page per ukuran


# ---------------------------------------------------------------- util
def fmt(v):
    s = ('%.2f' % v).rstrip('0').rstrip('.')
    return '0' if s in ('', '-0') else s

def esc(t):
    return html.escape(t, quote=False)

def col_tuple(c):
    if c is None:
        return None
    if isinstance(c, (int, float)):
        c = (c,)
    try:
        c = tuple(float(x) for x in c)
    except Exception:
        return None
    if len(c) == 1:
        return (c[0],) * 3
    if len(c) == 3:
        return c
    if len(c) == 4:
        C, M, Y, K = c
        return tuple((1 - x) * (1 - K) for x in (C, M, Y))
    return None

def to_hex(ct):
    return '#%02x%02x%02x' % tuple(max(0, min(255, int(round(x * 255)))) for x in ct)

def cluster(vals, tol):
    out = []
    for v in sorted(vals):
        if out and v - out[-1][-1] <= tol:
            out[-1].append(v)
        else:
            out.append([v])
    return [sum(g) / len(g) for g in out]

class DSU:
    def __init__(self, n):
        self.p = list(range(n))
    def f(self, a):
        while self.p[a] != a:
            self.p[a] = self.p[self.p[a]]
            a = self.p[a]
        return a
    def u(self, a, b):
        self.p[self.f(a)] = self.f(b)


# ---------------------------------------------------------------- tabel dari garis
def sbox(s):
    k, pos, lo, hi, _ = s
    return (lo, pos - 0.4, hi, pos + 0.4) if k == 'H' else (pos - 0.4, lo, pos + 0.4, hi)

def touch(p, q, t=1.0):
    return not (p[2] + t < q[0] or q[2] + t < p[0] or p[3] + t < q[1] or q[3] + t < p[1])

def cover(segs, pos, lo, hi, tol=1.0):
    ivs = sorted((max(s[2], lo), min(s[3], hi)) for s in segs
                 if abs(s[1] - pos) <= tol and s[3] > lo and s[2] < hi)
    cur, cov = lo, 0.0
    for a, b in ivs:
        a = max(a, cur)
        if b > a:
            cov += b - a
            cur = b
    return cov / (hi - lo) if hi > lo else 0.0

def make_table(H, V):
    xs = cluster([v[1] for v in V] + [h[2] for h in H] + [h[3] for h in H], 1.5)
    ys = cluster([h[1] for h in H] + [v[2] for v in V] + [v[3] for v in V], 1.5)
    nr, nc = len(ys) - 1, len(xs) - 1
    if nr < 1 or nc < 1:
        return None
    hl = [[cover(H, ys[r], xs[c], xs[c + 1]) >= 0.6 for c in range(nc)] for r in range(nr + 1)]
    vl = [[cover(V, xs[c], ys[r], ys[r + 1]) >= 0.6 for c in range(nc + 1)] for r in range(nr)]

    d = DSU(nr * nc)
    for r in range(nr):
        for c in range(nc):
            if c + 1 < nc and not vl[r][c + 1]:
                d.u(r * nc + c, r * nc + c + 1)
            if r + 1 < nr and not hl[r + 1][c]:
                d.u(r * nc + c, (r + 1) * nc + c)

    raw = collections.defaultdict(list)
    for r in range(nr):
        for c in range(nc):
            raw[d.f(r * nc + c)].append((r, c))

    groups, gid = [], [[None] * nc for _ in range(nr)]
    def add_group(cells):
        r0 = min(r for r, _ in cells); r1 = max(r for r, _ in cells)
        c0 = min(c for _, c in cells); c1 = max(c for _, c in cells)
        g = dict(r0=r0, r1=r1, c0=c0, c1=c1,
                 x0=xs[c0], x1=xs[c1 + 1], y0=ys[r0], y1=ys[r1 + 1],
                 up=[], rot=[], fills=[],
                 bt=sum(hl[r0][c] for c in range(c0, c1 + 1)) / (c1 - c0 + 1) >= 0.5,
                 bb=sum(hl[r1 + 1][c] for c in range(c0, c1 + 1)) / (c1 - c0 + 1) >= 0.5,
                 bl=sum(vl[r][c0] for r in range(r0, r1 + 1)) / (r1 - r0 + 1) >= 0.5,
                 br=sum(vl[r][c1 + 1] for r in range(r0, r1 + 1)) / (r1 - r0 + 1) >= 0.5)
        groups.append(g)
        for r, c in cells:
            gid[r][c] = len(groups) - 1
    for cells in raw.values():
        r0 = min(r for r, _ in cells); r1 = max(r for r, _ in cells)
        c0 = min(c for _, c in cells); c1 = max(c for _, c in cells)
        if len(cells) == (r1 - r0 + 1) * (c1 - c0 + 1):
            add_group(cells)
        else:                      # bentuk tidak persegi -> pecah per sel
            for cell in cells:
                add_group([cell])
    return dict(xs=xs, ys=ys, nr=nr, nc=nc, gid=gid, groups=groups,
                bbox=(xs[0], ys[0], xs[-1], ys[-1]))

def find_tables(page):
    segs = []
    for l in page.lines:
        w, h = l['x1'] - l['x0'], l['bottom'] - l['top']
        if h <= 0.6 and w >= 3:
            segs.append(('H', (l['top'] + l['bottom']) / 2, l['x0'], l['x1'], None))
        elif w <= 0.6 and h >= 3:
            segs.append(('V', (l['x0'] + l['x1']) / 2, l['top'], l['bottom'], None))
    for i, r in enumerate(page.rects):
        if not r.get('fill'):
            continue
        ct = col_tuple(r.get('non_stroking_color'))
        if ct is None or max(ct) > 0.25:
            continue
        w, h = r['x1'] - r['x0'], r['bottom'] - r['top']
        if h <= 1.3 and w >= 8:
            segs.append(('H', (r['top'] + r['bottom']) / 2, r['x0'], r['x1'], i))
        elif w <= 1.3 and h >= 8:
            segs.append(('V', (r['x0'] + r['x1']) / 2, r['top'], r['bottom'], i))

    n = len(segs)
    d = DSU(n)
    boxes = [sbox(s) for s in segs]
    for i in range(n):
        for j in range(i + 1, n):
            if touch(boxes[i], boxes[j]):
                d.u(i, j)
    comps = collections.defaultdict(list)
    for i in range(n):
        comps[d.f(i)].append(segs[i])

    tables, consumed = [], set()
    for cs in comps.values():
        H = [s for s in cs if s[0] == 'H']
        V = [s for s in cs if s[0] == 'V']
        if len(H) < 2 or len(V) < 2:
            continue
        tb = make_table(H, V)
        if tb:
            tables.append(tb)
            consumed |= {s[4] for s in cs if s[4] is not None}
    tables.sort(key=lambda t: (t['bbox'][1], t['bbox'][0]))
    return tables, consumed

def owner(tables, cx, cy):
    for tb in tables:
        b = tb['bbox']
        if b[0] - 0.3 <= cx <= b[2] + 0.3 and b[1] - 0.3 <= cy <= b[3] + 0.3:
            c = min(max(bisect.bisect_right(tb['xs'], cx) - 1, 0), tb['nc'] - 1)
            r = min(max(bisect.bisect_right(tb['ys'], cy) - 1, 0), tb['nr'] - 1)
            return tb, tb['groups'][tb['gid'][r][c]]
    return None, None


# ---------------------------------------------------------------- render halaman (untuk ukur gaya font & tebal garis)
RES_S = 4.0

def render_rgb(page):
    try:
        return page.to_image(resolution=int(72 * RES_S)).original.convert('RGB')
    except Exception:
        return None

def measure_fonts(page, img):
    """tebal/miring tiap font diukur dari hasil render (font Type3 tidak menyimpan namanya)"""
    px = img.load()
    W, H = img.size
    S = RES_S
    cnt = collections.Counter()
    shear = collections.defaultdict(list)
    dens = collections.defaultdict(lambda: collections.defaultdict(list))
    for c in page.chars:
        fn = c['fontname']
        cnt[fn] += 1
        if not c['upright'] or not c['text'].isalnum() or len(shear[fn]) >= 150:
            continue
        sz = c['bottom'] - c['top']
        if sz < 4:
            continue
        ct = col_tuple(c.get('non_stroking_color')) or (0, 0, 0)
        ch = [i for i in range(3) if ct[i] < 0.5]
        if not ch:
            continue
        x0, x1 = max(0, int(c['x0'] * S)), min(W, int(c['x1'] * S) + 1)
        y0, y1 = max(0, int(c['top'] * S)), min(H, int(c['bottom'] * S) + 1)
        if x1 - x0 < 3 or y1 - y0 < 3:
            continue
        rows, ink = [], 0
        for y in range(y0, y1):
            xs = [x for x in range(x0, x1) if all(px[x, y][i] < 110 for i in ch)]
            if xs:
                rows.append((y, sum(xs) / len(xs), len(xs)))
                ink += len(xs)
        if ink < 10 or len(rows) < 4:
            continue
        sw = sum(r[2] for r in rows)
        my = sum(r[0] * r[2] for r in rows) / sw
        mx = sum(r[1] * r[2] for r in rows) / sw
        den = sum(r[2] * (r[0] - my) ** 2 for r in rows)
        if not den:
            continue
        shear[fn].append(-sum(r[2] * (r[0] - my) * (r[1] - mx) for r in rows) / den)
        dens[fn][c['text']].append(ink / ((sz * S) ** 2))
    if not cnt:
        return {}
    body = cnt.most_common(1)[0][0]
    mean = lambda l: sum(l) / len(l)
    res = {}
    for fn in cnt:
        if not shear[fn]:
            continue
        ital = mean(shear[fn]) >= 0.05
        bold = False
        if fn != body:
            rs = [mean(dens[fn][t]) / mean(dens[body][t]) for t in dens[fn]
                  if t in dens[body] and mean(dens[body][t]) > 0]
            if len(rs) >= 3:
                bold = mean(rs) >= 1.25
            else:
                bold = True
        res[fn] = 'bi' if (bold and ital) else 'b' if bold else 'i' if ital else 'n'
    return res

def build_style_fn(page, img):
    cnt = collections.Counter()
    red = collections.defaultdict(lambda: [0, 0])
    for c in page.chars:
        if not c['text'].strip():
            continue
        fn = c['fontname']
        cnt[fn] += 1
        ct = col_tuple(c.get('non_stroking_color'))
        red[fn][1] += 1
        if ct and ct[0] > 0.7 and ct[1] < 0.3 and ct[2] < 0.3:
            red[fn][0] += 1
    body = cnt.most_common(1)[0][0] if cnt else ''
    measured = {}
    if img is not None:
        try:
            measured = measure_fonts(page, img)
        except Exception:
            measured = {}

    def cls(fn):
        if 'serif' in fn.lower():
            return 's'                       # serif biasa (blok TARGET)
        if fn in measured:
            return measured[fn]
        if fn == body:
            return 'n'
        r = red[fn]
        return 'bi' if (r[1] and r[0] == r[1]) else 'b'

    def style(fn, color):
        ct = col_tuple(color)
        hx = to_hex(ct) if ct else '#000000'
        return (cls(fn), '' if hx == '#000000' else hx)
    return style


# ---------------------------------------------------------------- segmen teks
def make_segments(ws):
    """kata tegak -> segmen (baris, dipisah jika jarak antar kata lebar)"""
    ws = sorted(ws, key=lambda w: (w['bottom'], w['x0']))
    lines = []
    for w in ws:
        for ln in lines:
            if abs(ln['base'] - w['bottom']) <= 0.35 * max(w['size'], ln['size']):
                ln['w'].append(w)
                break
        else:
            lines.append(dict(base=w['bottom'], size=w['size'], w=[w]))
    segs = []
    for ln in lines:
        cur = []
        for w in sorted(ln['w'], key=lambda w: w['x0']):
            if cur and w['x0'] - cur[-1]['x1'] > 0.8 * max(w['size'], cur[-1]['size']):
                segs.append(cur)
                cur = []
            cur.append(w)
        if cur:
            segs.append(cur)
    out = []
    for ws_ in segs:
        out.append(dict(rot=False,
                        x0=min(w['x0'] for w in ws_), x1=max(w['x1'] for w in ws_),
                        base=max(w['bottom'] for w in ws_),
                        fs=max(w['size'] for w in ws_),
                        parts=[(w['text'] + (' ' if i < len(ws_) - 1 else ''), w['st'])
                               for i, w in enumerate(ws_)]))
    return out

def make_rot_segments(chs):
    """karakter teks rotasi (baca bawah->atas) -> segmen"""
    out = []
    chs = sorted(chs, key=lambda c: c['x1'])
    lines, cur = [], []
    for c in chs:
        if cur and abs(c['x1'] - cur[-1]['x1']) > 0.4:
            lines.append(cur)
            cur = []
        cur.append(c)
    if cur:
        lines.append(cur)
    for ln in lines:
        ln.sort(key=lambda c: -c['bottom'])
        fs = max(0.5, sum(c['x1'] - c['x0'] for c in ln) / len(ln))
        seg, prev = [], None
        def flush():
            if not seg:
                return
            out.append(dict(rot=True,
                            x1=sum(c['x1'] for c in seg) / len(seg),
                            top=min(c['top'] for c in seg), bottom=max(c['bottom'] for c in seg),
                            fs=fs, parts=[(c['text'], c['st']) for c in seg]))
        for c in ln:
            gap = (prev['top'] - c['bottom']) if prev else 0
            if prev and gap > 1.0 * fs:
                flush()
                seg = []
            elif prev and gap > 0.22 * fs:
                seg.append(dict(text=' ', st=prev['st'], x1=prev['x1'], top=prev['top'], bottom=prev['top']))
            seg.append(c)
            prev = c
        flush()
    return out

def seg_html(sg, ox, oy):
    parts = sg['parts']
    base = parts[0][1]
    if all(p[1] == base for p in parts):
        inner = esc(''.join(t for t, _ in parts))
    else:
        inner = ''.join('<span class="f-%s"%s>%s</span>' % (
            st[0], (' style="color:%s"' % st[1]) if st[1] else '', esc(t)) for t, st in parts)
    fs = sg['fs']
    if sg['rot']:
        length = sg['bottom'] - sg['top']
        cx = sg['x1'] - (BASELINE - 0.5) * fs
        cy = (sg['top'] + sg['bottom']) / 2
        left, top, width, height = cx - length / 2 - ox, cy - fs / 2 - oy, length, fs
        cl = 't r f-%s' % base[0]
    else:
        width = sg['x1'] - sg['x0']
        left, top, width, height = sg['x0'] - ox, sg['base'] - BASELINE * fs - oy, width, fs
        cl = 't f-%s' % base[0]
    css = 'left:%spt;top:%spt;width:%spt;height:%spt;font-size:%spt;line-height:%spt;' % (
        fmt(left), fmt(top), fmt(width), fmt(height), fmt(fs), fmt(fs))
    if base[1]:
        css += 'color:%s;' % base[1]
    return '<div class="%s" contenteditable="true" data-w="%s" style="%s"><span class="in">%s</span></div>' % (
        cl, fmt(width), css, inner)


# ---------------------------------------------------------------- isi halaman
def crop_image(pageno, bbox):
    f = 300.0 / 72.0
    x, y = int(bbox[0] * f), int(bbox[1] * f)
    w, h = int((bbox[2] - bbox[0]) * f) + 1, int((bbox[3] - bbox[1]) * f) + 1
    tmp = tempfile.mkdtemp()
    prefix = os.path.join(tmp, 'c')
    try:
        subprocess.run(['pdftoppm', '-r', '300', '-f', str(pageno), '-l', str(pageno),
                        '-x', str(x), '-y', str(y), '-W', str(w), '-H', str(h),
                        '-png', '-singlefile', pdf_path, prefix],
                       check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        with open(prefix + '.png', 'rb') as fh:
            return base64.b64encode(fh.read()).decode()
    except Exception:
        return None

# ---------------------------------------------------------------- grafik vektor (garis, isian, kurva) -> SVG
def lum(ct):
    return 0.299 * ct[0] + 0.587 * ct[1] + 0.114 * ct[2]

def measure_width(img, samples, color, default):
    """tebal goresan diukur dari render: jumlah kegelapan sepanjang garis normal"""
    if img is None:
        return default
    ct = col_tuple(color) or (0, 0, 0)
    dc = 1.0 - lum(ct)
    if dc < 0.4:
        return default                  # garis pucat: tidak bisa diukur andal
    px = img.load()
    W, H = img.size
    S = RES_S
    vals = []
    n = int(6.0 * S / 0.5) + 1
    for (x, y, nx, ny) in samples:
        dk = []
        for i in range(n):
            k = (-3.0 * S) + i * 0.5
            xx, yy = int(x * S + nx * k), int(y * S + ny * k)
            if 0 <= xx < W and 0 <= yy < H:
                r, g, b = px[xx, yy]
                dk.append((255 - (0.299 * r + 0.587 * g + 0.114 * b)) / 255.0)
            else:
                dk.append(0.0)
        m = max(1, int(1.5 * S / 0.5))
        left = sorted(dk[:m])[m // 2]
        right = sorted(dk[-m:])[m // 2]
        half = n // 2
        exc = sum(max(0.0, d - (left if j < half else right)) for j, d in enumerate(dk))
        contrast = max(0.3, dc - (left + right) / 2.0)
        vals.append(exc * 0.5 / S / contrast)
    if not vals:
        return default
    vals.sort()
    w = vals[len(vals) // 2]
    return max(0.4, min(4.0, w))

def seg_samples(p0, p1, n=7):
    dx, dy = p1[0] - p0[0], p1[1] - p0[1]
    ln = (dx * dx + dy * dy) ** 0.5
    if ln < 1e-6:
        return []
    nx, ny = -dy / ln, dx / ln
    return [(p0[0] + dx * t, p0[1] + dy * t, nx, ny) for t in [0.15 + 0.7 * i / (n - 1) for i in range(n)]]

def path_d(path):
    d = []
    for op in path:
        k = op[0]
        if k == 'm':
            d.append('M%s %s' % (fmt(op[1][0]), fmt(op[1][1])))
        elif k == 'l':
            d.append('L%s %s' % (fmt(op[1][0]), fmt(op[1][1])))
        elif k == 'c':
            d.append('C%s %s %s %s %s %s' % tuple(fmt(v) for p in op[1:4] for v in p))
        elif k == 'h':
            d.append('Z')
    return ''.join(d)

def path_samples(path, maxn=14):
    segs, cur = [], None
    for op in path:
        k = op[0]
        if k == 'm':
            cur = op[1]
        elif k == 'l' and cur:
            segs.append((cur, op[1], op[1]))
            cur = op[1]
        elif k == 'c' and cur:
            segs.append((cur, op[1], op[2], op[3]))
            cur = op[3]
    if not segs:
        return []
    step = max(1, len(segs) // maxn)
    out = []
    for sg in segs[::step]:
        if len(sg) == 3:
            out += seg_samples(sg[0], sg[1], 3)[1:2]
        else:
            P0, P1, P2, P3 = sg
            mx = 0.125 * P0[0] + 0.375 * P1[0] + 0.375 * P2[0] + 0.125 * P3[0]
            my = 0.125 * P0[1] + 0.375 * P1[1] + 0.375 * P2[1] + 0.125 * P3[1]
            tx = 0.75 * (P1[0] - P0[0]) + 1.5 * (P2[0] - P1[0]) + 0.75 * (P3[0] - P2[0])
            ty = 0.75 * (P1[1] - P0[1]) + 1.5 * (P2[1] - P1[1]) + 0.75 * (P3[1] - P2[1])
            ln = (tx * tx + ty * ty) ** 0.5
            if ln > 1e-6:
                out.append((mx, my, -ty / ln, tx / ln))
    return out

def z_order(page):
    """urutan gambar objek vektor sesuai urutan di PDF (agar tumpukan sama persis)"""
    zs = {'LTRect': [], 'LTLine': [], 'LTCurve': []}
    n = [0]
    def walk(objs):
        for o in objs:
            nm = type(o).__name__
            if nm == 'LTFigure':
                walk(o)
            else:
                n[0] += 1
                if nm in zs:
                    zs[nm].append(n[0])
    try:
        walk(page.layout)
    except Exception:
        return None
    if len(zs['LTRect']) != len(page.rects) or len(zs['LTLine']) != len(page.lines) \
       or len(zs['LTCurve']) != len(page.curves):
        return None
    return zs

def build_vector_svg(page, img):
    PW, PH = page.width, page.height
    zs = z_order(page)
    zr = zs['LTRect'] if zs else list(range(len(page.rects)))
    zl = zs['LTLine'] if zs else [10 ** 6 + i for i in range(len(page.lines))]
    zc = zs['LTCurve'] if zs else [2 * 10 ** 6 + i for i in range(len(page.curves))]
    items = []                      # (z, seq, key, d)
    seq = [0]
    def add(z, key, d):
        seq[0] += 1
        items.append((z, seq[0], key, d))
    def rect_d(x0, y0, x1, y1):
        return 'M%s %sH%sV%sH%sZ' % (fmt(x0), fmt(y0), fmt(x1), fmt(y1), fmt(x0))

    dots = []
    for i, r in enumerate(page.rects):
        w, h = r['x1'] - r['x0'], r['bottom'] - r['top']
        fill = r.get('fill') and col_tuple(r.get('non_stroking_color'))
        if fill is not None and r.get('fill'):
            if w <= 1.0 and h <= 0.35 and max(fill) <= 0.25:
                dots.append((zr[i], r))
            else:
                add(zr[i], ('f', to_hex(fill), ''), rect_d(r['x0'], r['top'], r['x1'], r['bottom']))
        if r.get('stroke'):
            sc = col_tuple(r.get('stroking_color')) or (0, 0, 0)
            smp = []
            for (a, b) in (((r['x0'], r['top']), (r['x1'], r['top'])), ((r['x1'], r['top']), (r['x1'], r['bottom'])),
                           ((r['x1'], r['bottom']), (r['x0'], r['bottom'])), ((r['x0'], r['bottom']), (r['x0'], r['top']))):
                smp += seg_samples(a, b, 3)[1:2]
            sw = measure_width(img, smp, sc, 0.65)
            add(zr[i], ('s', to_hex(sc), fmt(sw)), rect_d(r['x0'], r['top'], r['x1'], r['bottom']))

    for i, l in enumerate(page.lines):
        pts = l.get('pts') or [(l['x0'], l['top']), (l['x1'], l['bottom'])]
        if len(pts) < 2:
            continue
        sc = col_tuple(l.get('stroking_color')) or (0, 0, 0)
        sw = measure_width(img, seg_samples(pts[0], pts[-1]), sc, 0.65)
        d = 'M%s %s' % (fmt(pts[0][0]), fmt(pts[0][1])) + ''.join('L%s %s' % (fmt(p[0]), fmt(p[1])) for p in pts[1:])
        add(zl[i], ('s', to_hex(sc), fmt(sw)), d)

    for i, c in enumerate(page.curves):
        path = c.get('path')
        if path:
            d = path_d(path)
        else:
            pts = c.get('pts') or []
            if len(pts) < 2:
                continue
            d = 'M%s %s' % (fmt(pts[0][0]), fmt(pts[0][1])) + ''.join('L%s %s' % (fmt(p[0]), fmt(p[1])) for p in pts[1:])
        if c.get('fill'):
            fc = col_tuple(c.get('non_stroking_color')) or (0, 0, 0)
            add(zc[i], ('f', to_hex(fc), ''), d)
        if c.get('stroke'):
            sc = col_tuple(c.get('stroking_color')) or (0, 0, 0)
            smp = path_samples(path) if path else []
            sw = measure_width(img, smp, sc, 1.2)
            add(zc[i], ('s', to_hex(sc), fmt(sw)), d)

    # garis titik-titik (ribuan kotak kecil) -> satu garis tipis
    ycl = cluster([r['top'] for _, r in dots], 0.15)
    rows = collections.defaultdict(list)
    for z, r in dots:
        k = min(range(len(ycl)), key=lambda j: abs(ycl[j] - r['top']))
        rows[k].append((z, r))
    for k, ds in rows.items():
        ds.sort(key=lambda t: t[1]['x0'])
        run = [ds[0]]
        def emit(run):
            if len(run) >= 8:
                add(min(t[0] for t in run), ('fo', '#000000', '.42'),
                    rect_d(run[0][1]['x0'], ycl[k], run[-1][1]['x1'], ycl[k] + 0.3))
        for t in ds[1:]:
            if t[1]['x0'] - run[-1][1]['x1'] > 2.0:
                emit(run)
                run = []
            run.append(t)
        emit(run)

    items.sort(key=lambda t: (t[0], t[1]))
    out, cur_key, cur_d = [], None, []
    def flush():
        if cur_key is None:
            return
        kind, col, extra = cur_key
        d = ''.join(cur_d)
        if kind == 'f':
            out.append('<path fill="%s" d="%s"/>' % (col, d))
        elif kind == 'fo':
            out.append('<path fill="%s" fill-opacity="%s" d="%s"/>' % (col, extra, d))
        else:
            out.append('<path fill="none" stroke="%s" stroke-width="%s" d="%s"/>' % (col, extra, d))
    for z, sq, key, d in items:
        if key != cur_key:
            flush()
            cur_key, cur_d = key, []
        cur_d.append(d)
    flush()
    return '<svg class="vec" xmlns="http://www.w3.org/2000/svg" viewBox="0 0 %s %s" style="left:0;top:0;width:%spt;height:%spt" shape-rendering="geometricPrecision">%s</svg>' % (
        fmt(PW), fmt(PH), fmt(PW), fmt(PH), ''.join(out))


def render_page(page, pageno):
    PW, PH = page.width, page.height
    img = render_rgb(page)
    style = build_style_fn(page, img)
    tables, consumed = find_tables(page)

    # --- kata & karakter rotasi
    words = []
    for w in page.extract_words(x_tolerance=2, y_tolerance=2, keep_blank_chars=False,
                                use_text_flow=False,
                                extra_attrs=['fontname', 'non_stroking_color', 'upright']):
        if not w['upright'] or not w['text'].strip():
            continue
        w['size'] = max(0.5, w['bottom'] - w['top'])
        w['st'] = style(w['fontname'], w['non_stroking_color'])
        words.append(w)
    rots = []
    for c in page.chars:
        if c['upright'] or not c['text'].strip():
            continue
        c = dict(c)
        c['st'] = style(c['fontname'], c.get('non_stroking_color'))
        rots.append(c)

    free_up, free_rot = [], []
    for w in words:
        tb, g = owner(tables, (w['x0'] + w['x1']) / 2, (w['top'] + w['bottom']) / 2)
        (g['up'] if g else free_up).append(w)
    for c in rots:
        tb, g = owner(tables, (c['x0'] + c['x1']) / 2, (c['top'] + c['bottom']) / 2)
        (g['rot'] if g else free_rot).append(c)

    out = []

    # gambar (logo) -> potong dari render PDF agar identik
    for im in page.images:
        bb = (im['x0'], im['top'], im['x1'], im['bottom'])
        if (bb[2] - bb[0]) * (bb[3] - bb[1]) > 0.8 * PW * PH:
            continue
        b64 = crop_image(pageno, bb)
        if b64:
            out.append('<img class="im" style="left:%spt;top:%spt;width:%spt;height:%spt" src="data:image/png;base64,%s">' % (
                fmt(bb[0]), fmt(bb[1]), fmt(bb[2] - bb[0]), fmt(bb[3] - bb[1]), b64))

    # semua garis, isian, dan kurva digambar sebagai SVG (urutan tumpukan sama dengan PDF)
    out.append(build_vector_svg(page, img))

    # tabel
    for tb in tables:
        bx0, by0, bx1, by1 = tb['bbox']
        t = ['<table class="g" style="left:%spt;top:%spt;width:%spt"><colgroup>' % (fmt(bx0), fmt(by0), fmt(bx1 - bx0))]
        for c in range(tb['nc']):
            t.append('<col style="width:%spt">' % fmt(tb['xs'][c + 1] - tb['xs'][c]))
        t.append('</colgroup>')
        for r in range(tb['nr']):
            t.append('<tr style="height:%spt">' % fmt(tb['ys'][r + 1] - tb['ys'][r]))
            for c in range(tb['nc']):
                g = tb['groups'][tb['gid'][r][c]]
                if g['r0'] != r or g['c0'] != c:
                    continue
                css = ''
                span = ''
                if g['r1'] > g['r0']:
                    span += ' rowspan="%d"' % (g['r1'] - g['r0'] + 1)
                if g['c1'] > g['c0']:
                    span += ' colspan="%d"' % (g['c1'] - g['c0'] + 1)
                inner = ''.join(seg_html(s, g['x0'], g['y0']) for s in make_segments(g['up'])) + \
                        ''.join(seg_html(s, g['x0'], g['y0']) for s in make_rot_segments(g['rot']))
                t.append('<td%s style="%s" contenteditable="true">%s</td>' % (span, css, inner))
            t.append('</tr>')
        t.append('</table>')
        out.append(''.join(t))

    # teks di luar tabel (judul, tanggal, nomor laporan, dll)
    for s in make_segments(free_up):
        out.append(seg_html(s, 0, 0))
    for s in make_rot_segments(free_rot):
        out.append(seg_html(s, 0, 0))

    TW, TH, k, ox, oy = target_page(PW, PH)
    sk = (fmt(TW), fmt(TH))
    if sk not in PAGE_SIZES:
        PAGE_SIZES[sk] = len(PAGE_SIZES)
    return ('<div class="wrap pg%d"><div class="sheet" style="width:%spt;height:%spt">'
            '<div class="inner" style="left:%spt;top:%spt;width:%spt;height:%spt;transform:scale(%s)">%s</div>'
            '</div></div>') % (PAGE_SIZES[sk], fmt(TW), fmt(TH), fmt(ox), fmt(oy), fmt(PW), fmt(PH), ('%.5f' % k), ''.join(out))


# ---------------------------------------------------------------- susun dokumen
TEMPLATE = r"""<!DOCTYPE html>
<html lang="id">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<title>__TITLE__</title>
<style>
* { box-sizing: border-box; margin: 0; padding: 0; }
html { -webkit-text-size-adjust: none; text-size-adjust: none; }
body { font-family: Roboto, "Segoe UI", Arial, Helvetica, sans-serif; background: #525659; color: #000;
       display: flex; flex-direction: column; align-items: center; padding-bottom: 30px; }
.toolbar { position: sticky; top: 0; left: 0; width: 100%; background: #fff; padding: 12px; display: flex;
           justify-content: center; gap: 15px; box-shadow: 0 2px 10px rgba(0,0,0,.3); z-index: 99999;
           border-bottom: 2px solid #206E3B; }
.btn-action { padding: 10px 24px; font-size: 14px; font-weight: bold; color: #fff; background: #206E3B; border: none;
              border-radius: 5px; cursor: pointer; box-shadow: 0 2px 5px rgba(0,0,0,.2); }
.btn-action:hover { background: #16522a; }
.btn-reset { background: #c0392b; }
.wrap { margin: 16px auto 0; position: relative; }
.sheet { position: relative; background: #fff; transform-origin: 0 0; box-shadow: 0 0 15px rgba(0,0,0,.4); overflow: hidden; }
.sheet > * { position: absolute; }
.inner { transform-origin: 0 0; }
.inner > * { position: absolute; }
table.g { table-layout: fixed; border-collapse: collapse; }
table.g td { position: relative; padding: 0; font-size: 0; line-height: 0; vertical-align: top; overflow: visible; }
.t { position: absolute; white-space: nowrap; text-align: center; overflow: visible; outline: none; }
.t.r { transform: rotate(-90deg); transform-origin: 50% 50%; }
.t .in { white-space: nowrap; }
.f-n { font-weight: 400; font-style: normal; font-family: Roboto, "Segoe UI", Arial, Helvetica, sans-serif; }
.f-b { font-weight: 700; font-style: normal; font-family: Roboto, "Segoe UI", Arial, Helvetica, sans-serif; }
.f-i { font-weight: 400; font-style: italic; font-family: Roboto, "Segoe UI", Arial, Helvetica, sans-serif; }
.f-bi { font-weight: 700; font-style: italic; font-family: Roboto, "Segoe UI", Arial, Helvetica, sans-serif; }
.f-s { font-weight: 400; font-style: normal; font-family: "Noto Serif", "Times New Roman", Georgia, serif; }
.im { position: absolute; }
svg.vec { pointer-events: none; overflow: visible; }
.t:focus, td:focus { background: #e8f4ec; box-shadow: inset 0 0 0 1px #206E3B; }
@media print {
  @page { size: __PW__pt __PH__pt; margin: 0; }
__PAGECSS__  body { background: #fff; padding: 0; display: block; }
  .toolbar { display: none !important; }
  .wrap { margin: 0 !important; width: auto !important; height: auto !important; page-break-after: always; }
  .sheet { transform: none !important; box-shadow: none; }
  * { -webkit-print-color-adjust: exact !important; print-color-adjust: exact !important; }
  .t:focus, td:focus { background: transparent; box-shadow: none; }
}
</style>
</head>
<body>
<div class="toolbar">
  <button class="btn-action" onclick="window.print()">PRINT / SIMPAN PDF</button>
  <button class="btn-action btn-reset" onclick="location.reload()">RESET DATA</button>
</div>
__SHEETS__
<script>
(function () {
  function tune(el) {
    var sp = el.firstElementChild, w = parseFloat(el.getAttribute('data-w'));
    if (!sp || !w || sp.className !== 'in') return;
    sp.style.transform = ''; sp.style.display = 'inline';
    var tw = sp.offsetWidth;
    if (!tw) return;
    var k = (w * 96 / 72) / tw;
    if (k > 0.7 && k < 1.3 && Math.abs(k - 1) > 0.015) {
      sp.style.display = 'inline-block';
      sp.style.transformOrigin = '50% 50%';
      sp.style.transform = 'scaleX(' + k.toFixed(4) + ')';
    }
  }
  function fit() {
    var avail = document.documentElement.clientWidth - 16;
    var wraps = document.querySelectorAll('.wrap');
    for (var i = 0; i < wraps.length; i++) {
      var s = wraps[i].firstElementChild, pw = s.offsetWidth, ph = s.offsetHeight;
      var k = Math.min(1.5, avail / pw);
      s.style.transform = 'scale(' + k + ')';
      wraps[i].style.width = (pw * k) + 'px';
      wraps[i].style.height = (ph * k) + 'px';
    }
  }
  function init() {
    var ts = document.querySelectorAll('.t');
    for (var i = 0; i < ts.length; i++) tune(ts[i]);
    fit();
  }
  window.addEventListener('load', init);
  window.addEventListener('resize', fit);
  if (document.fonts && document.fonts.ready) document.fonts.ready.then(init);
  document.addEventListener('keydown', function (e) {
    var t = e.target;
    if (t && t.getAttribute && t.getAttribute('contenteditable') === 'true' && e.key === 'Enter') {
      e.preventDefault(); t.blur();
    }
  });
  document.addEventListener('input', function (e) {
    var t = e.target && e.target.closest ? e.target.closest('.t') : null;
    if (t && t.firstElementChild && t.firstElementChild.className === 'in') {
      t.firstElementChild.style.transform = '';
    }
  });
})();
</script>
</body>
</html>
"""

try:
    pdf = pdfplumber.open(pdf_path)
except Exception as e:
    print('[ERROR] PDF tidak bisa dibuka (rusak, terkunci sandi, atau bukan PDF): %s' % (str(e) or type(e).__name__))
    sys.exit(1)

with pdf:
    if not pdf.pages:
        print('[ERROR] PDF ini tidak memiliki halaman.')
        sys.exit(1)
    try:
        sheets = [render_page(pg, i + 1) for i, pg in enumerate(pdf.pages)]
    except Exception as e:
        print('[ERROR] Gagal memproses halaman PDF: %s: %s' % (type(e).__name__, e))
        sys.exit(1)
    pw, ph = target_page(pdf.pages[0].width, pdf.pages[0].height)[:2]

# ukuran halaman campuran -> tiap ukuran punya @page sendiri agar cetak pas
pagecss = ''
if len(PAGE_SIZES) > 1:
    pagecss = ''.join('  @page sz%d { size: %spt %spt; margin: 0; }\n  .pg%d { page: sz%d; }\n' % (i, w, h, i, i)
                      for (w, h), i in PAGE_SIZES.items())

doc = (TEMPLATE.replace('__TITLE__', esc(base_name))
               .replace('__PW__', fmt(pw)).replace('__PH__', fmt(ph))
               .replace('__PAGECSS__', pagecss)
               .replace('__SHEETS__', '\n'.join(sheets)))
with open(html_path, 'w', encoding='utf-8') as f:
    f.write(doc)
print('halaman: %d' % len(sheets))
EOF

    if [ -f "$OUTPUT_HTML" ]; then
        echo -e "\n${GREEN}[SUCCESS] Konversi Berhasil!${NC}"
        echo -e "${CYAN}File HTML disimpan di: $OUTPUT_HTML${NC}"
    else
        echo -e "\n${RED}[ERROR] Gagal membuat file HTML interaktif.${NC}"
        return 1
    fi
}

# ====================================================
# VOID 5: LOOP MENU
# ====================================================
while true; do
    show_menu
    read -r MENU_CHOICE
    case "$MENU_CHOICE" in
        1) menu_direktori ;;
        2) menu_kertas ;;
        3) menu_margin_padding ;;
        4) do_convert; pause ;;
        0|q|Q) echo -e "\n${GREEN}Sampai jumpa, Tuan Muda.${NC}"; exit 0 ;;
        *) echo -e "${RED}[!] Pilihan tidak valid.${NC}"; sleep 1 ;;
    esac
done
