#!/usr/bin/env bash
# impark2pdf.sh — .impark (SquashFS içinde book.zip -> assets/<id>/pages|thumbs) paketlerinden PDF üretir.
# Girdi: .impark, açılmış klasör (örn. "impark_test"), arşiv veya joker kalıp.
# Dosya türleri uzantıya değil içeriğe göre (file + 7z) algılanır.
#
# Kullanım:
#   ./impark2pdf.sh                        # etkileşimli (yolları sorar, TAB ile tamamlar)
#   ./impark2pdf.sh dosya.impark klasor/   # argümanla
#   ./impark2pdf.sh -c 1 *.impark          # menüyü atla (1=tam kalite, 2=küçük/thumbs, 3=ikisi)

set -uo pipefail

if (( BASH_VERSINFO[0] < 4 )); then
    echo "Hata: Bash 4.0 veya üzeri gerekli (mevcut: ${BASH_VERSION:-bilinmiyor})." >&2
    exit 1
fi

# ───────────── Renkler ─────────────
RED=$'\033[0;31m'; GREEN=$'\033[0;32m'; BLUE=$'\033[0;34m'; CYAN=$'\033[0;36m'
YELLOW=$'\033[1;33m'; PURPLE=$'\033[0;35m'; NC=$'\033[0m'
# readline için görünmez karakter işaretli renkler (satır kaydırma bozulmasın)
P_YELLOW=$'\001\033[1;33m\002'; P_CYAN=$'\001\033[0;36m\002'; P_NC=$'\001\033[0m\002'

info() { echo "${BLUE}[*] $*${NC}"; }
ok()   { echo "${GREEN}[✔] $*${NC}"; }
warn() { echo "${YELLOW}[!] $*${NC}"; }
err()  { echo "${RED}[!] $*${NC}"; }

# ───────────── Genel durum ─────────────
TEMP_DIRS=()
RESULTS=()
OK_COUNT=0
FAIL_COUNT=0
CHOICE=""
SEVENZ=""
PAGES_DIR=""
THUMBS_DIR=""
RESOLVED_FILES=()

cleanup() {
    local d
    for d in "${TEMP_DIRS[@]:-}"; do
        [[ -n "$d" && -d "$d" ]] && rm -rf "$d"
    done
}
trap cleanup EXIT
trap 'echo; warn "İptal edildi."; exit 130' INT TERM

banner() {
    clear 2>/dev/null || true
    echo "${CYAN}"
    cat << 'EOF'
  ╔══════════════════════════════════════╗
  ║   İMPARK  →  PDF   (SquashFS)        ║
  ╚══════════════════════════════════════╝
EOF
    echo "${NC}"
}

# ───────────── Bağımlılıklar ─────────────
find_7z() {
    local c
    SEVENZ=""
    for c in 7z 7zz 7za; do
        if command -v "$c" &>/dev/null; then SEVENZ="$c"; break; fi
    done
}

have_pdf_tool() {
    command -v img2pdf &>/dev/null || command -v magick &>/dev/null || command -v convert &>/dev/null
}

# Paket yöneticisini algıla: termux | apt | pacman | dnf | none
detect_pm() {
    if [[ -n "${TERMUX_VERSION:-}" || "${PREFIX:-}" == */com.termux/* ]] && command -v pkg &>/dev/null; then echo termux
    elif command -v apt-get &>/dev/null; then echo apt
    elif command -v pacman &>/dev/null; then echo pacman
    elif command -v dnf &>/dev/null; then echo dnf
    else echo none; fi
}

# sudo gerekiyorsa ekle (root veya Termux'ta gerekmez)
run_priv() {
    if [[ $EUID -eq 0 || -n "${TERMUX_VERSION:-}" ]] || ! command -v sudo &>/dev/null; then "$@"; else sudo "$@"; fi
}

pip_install() {
    local pkgs=("$@")
    command -v pip3 &>/dev/null || command -v pip &>/dev/null || return 1
    local pip; pip=$(command -v pip3 || command -v pip)
    "$pip" install "${pkgs[@]}" --break-system-packages 2>/dev/null || "$pip" install "${pkgs[@]}" 2>/dev/null
}

install_deps() {
    local pm="$1" need_file="$2" need_7z="$3" need_pdf="$4" need_py="$5"
    case "$pm" in
        termux)
            (( need_file )) && pkg install -y file
            (( need_7z ))   && pkg install -y p7zip
            (( need_py ))   && pkg install -y python
            if (( need_pdf )); then
                pkg install -y python python-pip python-pillow libjpeg-turbo libpng 2>/dev/null
                pip_install img2pdf || pkg install -y imagemagick
            fi ;;
        apt)
            run_priv apt-get update -qq
            (( need_file )) && run_priv apt-get install -y file
            (( need_7z ))   && { run_priv apt-get install -y p7zip-full || run_priv apt-get install -y 7zip; }
            (( need_py ))   && run_priv apt-get install -y python3
            if (( need_pdf )); then
                run_priv apt-get install -y img2pdf || { run_priv apt-get install -y python3-pip python3-pil && pip_install img2pdf; } \
                    || run_priv apt-get install -y imagemagick
            fi ;;
        pacman)
            (( need_file )) && run_priv pacman -S --noconfirm --needed file
            (( need_7z ))   && run_priv pacman -S --noconfirm --needed p7zip
            (( need_py ))   && run_priv pacman -S --noconfirm --needed python
            (( need_pdf ))  && { run_priv pacman -S --noconfirm --needed python-img2pdf || pip_install img2pdf; } ;;
        dnf)
            (( need_file )) && run_priv dnf install -y file
            (( need_7z ))   && run_priv dnf install -y p7zip p7zip-plugins
            (( need_py ))   && run_priv dnf install -y python3
            (( need_pdf ))  && { run_priv dnf install -y img2pdf || pip_install img2pdf; } ;;
        *) return 1 ;;
    esac
}

check_deps() {
    local need_file=0 need_7z=0 need_pdf=0 need_py=0 pm ans
    command -v file &>/dev/null || need_file=1
    find_7z; [[ -z "$SEVENZ" ]] && need_7z=1
    have_pdf_tool || need_pdf=1
    command -v python3 &>/dev/null || need_py=1

    if (( need_file + need_7z + need_pdf + need_py > 0 )); then
        pm=$(detect_pm)
        warn "Eksik bağımlılıklar:$( ((need_file)) && echo ' file')$( ((need_7z)) && echo ' 7z')$( ((need_pdf)) && echo ' img2pdf')$( ((need_py)) && echo ' python3')"
        if [[ "$pm" == none ]]; then
            err "Paket yöneticisi bulunamadı. Elle kur: file, p7zip, python3, img2pdf (pip install img2pdf)"
            (( need_file || need_7z )) && exit 1
            return 0
        fi
        read -r -p "${P_CYAN}Otomatik kurulsun mu? ($pm) [E/h]: ${P_NC}" ans
        if [[ "${ans:-E}" =~ ^[EeYy]$ ]]; then
            install_deps "$pm" "$need_file" "$need_7z" "$need_pdf" "$need_py" || warn "Kurulum sırasında hata oldu."
            hash -r
            find_7z
        fi
    fi

    local missing=0
    command -v file &>/dev/null || { err "'file' hâlâ yok (Kali: apt install file | Termux: pkg install file)"; missing=1; }
    [[ -n "$SEVENZ" ]] || { err "7z hâlâ yok (Kali: apt install p7zip-full | Termux: pkg install p7zip)"; missing=1; }
    command -v python3 &>/dev/null || warn "python3 yok: gizli/şifreli .impark görselleri onarılamaz."
    have_pdf_tool || warn "img2pdf/ImageMagick yok: görsellerden PDF üretilemez (pip install img2pdf)."
    (( missing )) && exit 1
    return 0
}

# ───────────── Tür algılama ─────────────
# Çıktı: dir | pdf | image | archive | unknown
# .impark = ELF/AppImage benzeri başlık + SquashFS (offset'li); `file` bunu ELF görür,
# bu yüzden 7z'nin arşiv olarak tanıyıp tanımadığına bakılır.
detect_type() {
    local f="$1" mime t

    [[ -d "$f" ]] && { echo dir; return; }

    mime=$(file -b --mime-type -- "$f" 2>/dev/null)
    case "$mime" in
        application/pdf) echo pdf; return ;;
        image/*)         echo image; return ;;
    esac

    t=$("$SEVENZ" l -slt -- "$f" 2>/dev/null | sed -n 's/^Type = //p' | head -n1)
    if [[ -n "$t" ]]; then echo archive; return; fi

    echo unknown
}

# ───────────── Yardımcılar ─────────────
sort_v() {
    local zero="${1:-}"
    if sort -V </dev/null &>/dev/null; then
        if [[ "$zero" == "-z" ]]; then sort -z -V; else sort -V; fi
    elif command -v gsort &>/dev/null; then
        if [[ "$zero" == "-z" ]]; then gsort -z -V; else gsort -V; fi
    else
        if [[ "$zero" == "-z" ]]; then sort -z; else sort; fi
    fi
}

unique_path() {
    local p="$1" base ext n=1
    [[ -e "$p" ]] || { echo "$p"; return; }
    base="${p%.*}"; ext="${p##*.}"
    while [[ -e "${base}_${n}.${ext}" ]]; do n=$((n + 1)); done
    echo "${base}_${n}.${ext}"
}

count_images() {
    find "$1" -maxdepth 1 -type f \( -iname '*.png' -o -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.webp' \) 2>/dev/null | wc -l
}

# 7z ile çıkar (uyarıyla non-zero dönse bile çıktı varsa başarılı say)
# sevenz_extract <arşiv> <hedef> [desen...]
sevenz_extract() {
    local src="$1" dest="$2"; shift 2
    mkdir -p "$dest"
    "$SEVENZ" x -y -bso0 -bsp0 -o"$dest" -- "$src" "$@" >/dev/null 2>&1
    [[ -n "$(ls -A "$dest" 2>/dev/null)" ]]
}

# ───────────── İçerik hazırlama ─────────────
# prepare_content <girdi> <tür> <WORK_ROOT>
# Sonuçta WORK_ROOT altında assets/*/pages ve assets/*/thumbs oluşturmayı hedefler.
prepare_content() {
    local entry="$1" type="$2" work="$3" outer z found=0
    local -a zips=() ordered=()

    if [[ "$type" == dir ]]; then
        outer="$entry"
    else
        outer="$work/outer"
        info "Paket açılıyor (book.zip çıkarılıyor)..."
        if ! sevenz_extract "$entry" "$outer" 'book.zip'; then
            warn "book.zip tek başına çıkmadı, tüm paket açılıyor (biraz sürebilir)..."
            sevenz_extract "$entry" "$outer" || { err "Paket açılamadı."; return 1; }
        fi
    fi

    # Zaten açılmış assets klasörü varsa doğrudan kullan
    if [[ -n "$(find "$outer" -type d -name pages -path '*/assets/*' -print -quit 2>/dev/null)" ]]; then
        PAGES_ROOT="$outer"; return 0
    fi

    # Zip adayları: book.zip önce, sonra diğerleri
    mapfile -d '' -t zips < <(find "$outer" -maxdepth 2 -type f -iname '*.zip' -print0 | sort_v -z)
    for z in "${zips[@]:-}"; do
        [[ -n "$z" && "$(basename "${z,,}")" == book.zip ]] && ordered+=("$z")
    done
    for z in "${zips[@]:-}"; do
        [[ -n "$z" && "$(basename "${z,,}")" != book.zip ]] && ordered+=("$z")
    done

    for z in "${ordered[@]:-}"; do
        [[ -n "$z" ]] || continue
        info "Sayfalar çıkarılıyor: ${z#"$outer"/}"
        if sevenz_extract "$z" "$work/book" 'assets/*/pages/*' 'assets/*/thumbs/*'; then
            found=1; break
        fi
    done

    (( found )) || { err "İçeride sayfa görselleri (assets/*/pages) bulunamadı."; return 1; }
    PAGES_ROOT="$work/book"
    return 0
}

# PAGES_DIR / THUMBS_DIR belirler (en çok görsel içeren pages / thumbs)
pick_image_dirs() {
    local root="$1" d n cnt bestp=0 bestt=0
    local -a dirs=()
    PAGES_DIR=""; THUMBS_DIR=""

    mapfile -d '' -t dirs < <(find "$root" -type d -print0)
    for d in "${dirs[@]:-}"; do
        [[ -n "$d" ]] || continue
        cnt=$(count_images "$d")
        (( cnt > 0 )) || continue
        n=$(basename "$d"); n="${n,,}"
        case "$n" in
            thumbs|thumbnails|thumb)
                (( cnt > bestt )) && { bestt=$cnt; THUMBS_DIR="$d"; } ;;
            *)
                (( cnt > bestp )) && { bestp=$cnt; PAGES_DIR="$d"; } ;;
        esac
    done
    # pages yoksa thumbs'ı tek kaynak olarak kullan
    if [[ -z "$PAGES_DIR" && -n "$THUMBS_DIR" ]]; then PAGES_DIR="$THUMBS_DIR"; THUMBS_DIR=""; fi
    return 0
}

# PNG / JPEG / WEBP / GIF imzası var mı?
valid_image_header() {
    local h
    h=$(head -c 12 -- "$1" 2>/dev/null | od -An -tx1 | tr -d ' \n')
    case "$h" in
        89504e47*|ffd8ff*|47494638*|52494646????????57454250) return 0 ;;
    esac
    return 1
}

# repair_images <hedef_klasör> <dosyalar...>
# Impark sayfaları gizlenmiş: dosyanın ilk N baytında her bayt b -> (256 - b) & 255.
# PNG'de N, parça CRC'leri ile kesin bulunur (PNG yapısı tam doğrulanır). Bulunan N,
# NEG_N'e yazılır ve JPEG thumbs için ipucu olur. Bulamazsa 1 döner.
NEG_N=""
repair_images() {
    local dest="$1"; shift
    if ! command -v python3 &>/dev/null; then
        err "Görsel onarımı için 'python3' gerekli."
        return 1
    fi
    mkdir -p "$dest"
    rm -f "$dest.neg_n"
    printf '%s\n' "$@" | IMPARK_N="$NEG_N" python3 -I -c '
import sys, os, io, zlib
dest = sys.argv[1]
paths = [l.rstrip("\n") for l in sys.stdin if l.strip()]
NEG = bytes((-i) & 255 for i in range(256))
PNG = b"\x89PNG\r\n\x1a\n"
SIGS = [PNG, b"\xff\xd8\xff", b"GIF8", b"RIFF"]
def neg(b): return b.translate(NEG)
def good(c):
    if not any(c.startswith(s) for s in SIGS):
        return False
    try:
        from PIL import Image
        im = Image.open(io.BytesIO(c)); im.load(); return True
    except ImportError:
        return c.endswith((b"IEND\xaeB`\x82", b"\xff\xd9")) or c.startswith(b"GIF8")
    except Exception:
        return False
def png_ok(buf):
    if bytes(buf[:8]) != PNG: return False
    pos, n = 8, len(buf)
    while pos + 12 <= n:
        ln = int.from_bytes(buf[pos:pos+4], "big")
        typ = bytes(buf[pos+4:pos+8])
        if not typ.isalpha() or pos + 12 + ln > n: return False
        if zlib.crc32(buf[pos+4:pos+8+ln]) != int.from_bytes(buf[pos+8+ln:pos+12+ln], "big"): return False
        pos += 12 + ln
        if typ == b"IEND": return pos == n
    return False
def find_png_n(first):
    negb = neg(first)
    if negb[:8] != PNG: return None
    buf = bytearray(first)
    for n in range(1, min(len(first), 300000) + 1):
        buf[n-1] = negb[n-1]
        if n >= 33 and png_ok(buf): return n
    return None
first = open(paths[0], "rb").read()
fn, name, n_found = None, "", None
hint = os.environ.get("IMPARK_N", "")
if hint.isdigit():
    k = int(hint); f = lambda b, k=k: neg(b[:k]) + b[k:]
    if good(f(first)): fn, name, n_found = f, "ipucu-negatif-%d" % k, k
if fn is None:
    k = find_png_n(first)
    if k:
        fn = lambda b, k=k: neg(b[:k]) + b[k:]; name, n_found = "png-crc-%d" % k, k
if fn is None:
    def gen():
        yield "tam-negatif", neg, None
        for k in list(range(16, 513, 1)) + [1024, 2048, 4096, 8192, 16384, 65536]:
            yield "kismi-negatif-%d" % k, (lambda b, k=k: neg(b[:k]) + b[k:]), k
        def off(b):
            for s in SIGS[:3]:
                i = b.find(s, 0, 4096)
                if i > 0: return b[i:]
            return b
        yield "ofset", off, None
        for key in range(1, 256):
            yield "xor-%d" % key, (lambda b, key=key: bytes(x ^ key for x in b)), None
    for nm, f, k in gen():
        if good(f(first)): fn, name, n_found = f, nm, k; break
if fn is None:
    sys.exit(1)
sys.stderr.write("Yontem: %s\n" % name)
if n_found: open(dest + ".neg_n", "w").write(str(n_found))
for p in paths:
    open(os.path.join(dest, os.path.basename(p)), "wb").write(fn(open(p, "rb").read()))
' "$dest"
    local rc=$?
    [[ -s "$dest.neg_n" ]] && NEG_N=$(<"$dest.neg_n")
    return $rc
}

# make_pdf <görsel_klasörü> <çıktı.pdf> <etiket>
make_pdf() {
    local src="$1" out="$2" label="$3" f built=0 im=""
    local -a imgs=()

    info "Resimler dönüştürülüyor ($label) -> $(basename "$out")"

    # Uzantıya göre seç (mime kontrolü bazı ortamlarda boş dönüyordu); boş dosyaları ele
    local empty=0
    while IFS= read -r f; do
        [[ -n "$f" ]] || continue
        if [[ -s "$f" ]]; then imgs+=("$f"); else empty=$((empty + 1)); fi
    done < <(find "$src" -maxdepth 1 -type f \( -iname '*.png' -o -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.webp' \) | sort_v)
    (( empty )) && warn "$empty boş görsel dosyası atlandı."

    if (( ${#imgs[@]} == 0 )); then
        err "'$label' için uygun görsel bulunamadı."
        f=$(find "$src" -maxdepth 1 -type f | head -n1)
        [[ -n "$f" ]] && warn "Örnek dosya: $f -> $(ls -l -- "$f" | awk '{print $5" bayt"}'), $(file -b -- "$f" | cut -c1-60)"
        FAIL_COUNT=$((FAIL_COUNT + 1)); return 1
    fi
    info "${#imgs[@]} sayfa bulundu."

    # Başlık doğrulaması: gerçek PNG/JPEG/WEBP değilse onarmayı dene
    if ! valid_image_header "${imgs[0]}"; then
        warn "Sayfa görselleri standart görsel başlığına sahip değil, onarım deneniyor..."
        local fixdir="${src%/}_fixed" probe
        if [[ -z "$NEG_N" && -n "$PAGES_DIR" && "$src" != "$PAGES_DIR" ]]; then
            probe=$(find "$PAGES_DIR" -maxdepth 1 -type f -iname '*.png' | sort_v | head -n1)
            [[ -n "$probe" ]] && repair_images "${src%/}_probe" "$probe" 2>/dev/null
        fi
        if repair_images "$fixdir" "${imgs[@]}"; then
            imgs=()
            while IFS= read -r f; do [[ -n "$f" ]] && imgs+=("$f"); done < <(find "$fixdir" -maxdepth 1 -type f | sort_v)
            ok "Onarıldı: ${#imgs[@]} sayfa"
        else
            err "Görseller okunamıyor; büyük olasılıkla şifreli/gizlenmiş. İlk baytlar:"
            echo "    $(head -c 32 -- "${imgs[0]}" | od -An -tx1 | tr -s ' ')"
            warn "Bu çıktıyı gönder: xxd -l 64 '${imgs[0]}'"
            FAIL_COUNT=$((FAIL_COUNT + 1)); return 1
        fi
    fi

    out=$(unique_path "$out")

    if command -v img2pdf &>/dev/null; then
        if img2pdf "${imgs[@]}" -o "$out" 2>"$src/.img2pdf.err"; then
            built=1
        else
            warn "img2pdf başarısız: $(tail -n1 "$src/.img2pdf.err" 2>/dev/null | cut -c1-100) — ImageMagick deneniyor..."
            rm -f "$out"
        fi
    fi
    if (( ! built )); then
        if command -v magick &>/dev/null; then im=magick
        elif command -v convert &>/dev/null; then im=convert; fi
        if [[ -n "$im" ]] && "$im" "${imgs[@]}" "$out" 2>/dev/null; then
            built=1
        fi
    fi

    if (( built )) && [[ -s "$out" ]]; then
        ok "Başarıyla oluşturuldu: $out ($(du -h "$out" | cut -f1))"
        RESULTS+=("$out"); OK_COUNT=$((OK_COUNT + 1))
    else
        err "PDF oluşturma başarısız. (img2pdf veya ImageMagick kurulu mu? ImageMagick policy.xml PDF'i engelliyor olabilir.)"
        rm -f "$out"; FAIL_COUNT=$((FAIL_COUNT + 1)); return 1
    fi
}

ask_choice() {
    [[ -n "$CHOICE" ]] && return
    echo
    echo "${PURPLE}--- DÖNÜŞTÜRME TERCİHİ SEÇİN ---${NC}"
    echo "${YELLOW}1)${NC} Tam kalite (pages — kayıpsız, büyük dosya)"
    echo "${YELLOW}2)${NC} Küçük boyut (thumbs — hızlı önizleme, düşük çözünürlük)"
    echo "${YELLOW}3)${NC} Her ikisi de (Ayrı ayrı iki PDF)"
    (( ${#RESOLVED_FILES[@]} > 1 )) && echo "${CYAN}(Seçim bu çalıştırmadaki tüm girdilere uygulanır)${NC}"
    read -r -p "${P_CYAN}Seçiminiz (1/2/3) [Varsayılan 1]: ${P_NC}" CHOICE
    CHOICE=${CHOICE:-1}
    case "$CHOICE" in 1|2|3) ;; *) warn "Geçersiz seçim, varsayılan: 1"; CHOICE=1 ;; esac
}

# ───────────── Tek girdi işleme ─────────────
process_input() {
    local entry="${1%/}" type base name out_dir TEMP_DIR WORK_ROOT
    PAGES_ROOT=""

    if [[ ! -e "$entry" ]]; then
        err "Atlanıyor: '$entry' bulunamadı!"; echo; FAIL_COUNT=$((FAIL_COUNT + 1)); return
    fi
    entry=$(realpath -- "$entry" 2>/dev/null || echo "$entry")
    type=$(detect_type "$entry")
    base=$(basename "$entry")
    out_dir=$(dirname "$entry")
    if [[ "$type" == dir ]]; then name="$base"; else name="${base%.*}"; fi

    echo "${GREEN}========================================${NC}"
    echo "${GREEN}[+] İşlem başlatıldı: $base${NC}"
    info "Algılanan tür: $type  ($(file -b -- "$entry" | cut -c1-60))"

    case "$type" in
        archive|dir) ;;
        pdf)   warn "Bu zaten bir PDF, atlanıyor."; echo; return ;;
        *)     err "Desteklenmeyen tür ($type). Desteklenen: .impark, arşiv, klasör."; echo
               FAIL_COUNT=$((FAIL_COUNT + 1)); return ;;
    esac

    TEMP_DIR=$(mktemp -d -p "$out_dir" .tmp_impark_XXXXXX 2>/dev/null || mktemp -d)
    TEMP_DIRS+=("$TEMP_DIR")
    WORK_ROOT="$TEMP_DIR/src"
    mkdir -p "$WORK_ROOT"

    if ! prepare_content "$entry" "$type" "$WORK_ROOT"; then
        FAIL_COUNT=$((FAIL_COUNT + 1)); rm -rf "$TEMP_DIR"; echo; return
    fi

    info "Görseller taranıyor..."
    pick_image_dirs "$PAGES_ROOT"
    if [[ -z "$PAGES_DIR" ]]; then
        err "Sayfa görseli bulunamadı."
        FAIL_COUNT=$((FAIL_COUNT + 1)); rm -rf "$TEMP_DIR"; echo; return
    fi
    info "Pages  : $(count_images "$PAGES_DIR") görsel"
    [[ -n "$THUMBS_DIR" ]] && info "Thumbs : $(count_images "$THUMBS_DIR") görsel"

    ask_choice

    case "$CHOICE" in
        1)
            make_pdf "$PAGES_DIR" "$out_dir/$name.pdf" "Tam kalite" ;;
        2)
            if [[ -n "$THUMBS_DIR" ]]; then
                make_pdf "$THUMBS_DIR" "$out_dir/${name}_Kucuk.pdf" "Küçük"
            else
                warn "thumbs klasörü yok; tam kalite görsellerden üretiliyor..."
                make_pdf "$PAGES_DIR" "$out_dir/$name.pdf" "Tam kalite"
            fi ;;
        3)
            make_pdf "$PAGES_DIR" "$out_dir/$name.pdf" "Tam kalite"
            if [[ -n "$THUMBS_DIR" ]]; then
                make_pdf "$THUMBS_DIR" "$out_dir/${name}_Kucuk.pdf" "Küçük"
            else
                warn "thumbs klasörü yok; ikinci PDF üretilmedi."
            fi ;;
    esac

    rm -rf "$TEMP_DIR"
    echo
}

# ───────────── Girdi toplama ─────────────
resolve_patterns() {
    local p clean last="" m
    for p in "$@"; do
        # baştaki/sondaki boşluk ve tırnakları temizle
        p="${p#"${p%%[![:space:]]*}"}"; p="${p%"${p##*[![:space:]]}"}"
        p="${p#[\'\"]}"; p="${p%[\'\"]}"
        [[ -z "$p" ]] && continue
        # kabuk kaçışlarını ("\ ", "\(") kaldır ve ~ aç
        clean=$(sed -E 's/\\(.)/\1/g' <<< "$p")
        clean="${clean/#\~/$HOME}"

        # Önceki girdinin klasörüne göre göreli yol çöz
        if [[ -n "$last" && "$clean" != /* && ! -e "$clean" ]]; then
            clean="$last/$clean"
        fi

        if [[ "$clean" == *[\*\?]* ]]; then
            local matched=0
            while IFS= read -r m; do
                [[ -n "$m" ]] || continue
                RESOLVED_FILES+=("$m"); last=$(dirname "$m"); matched=1
            done < <(compgen -G "$clean")
            (( matched )) || warn "Kalıpla eşleşen yok: $clean"
        else
            RESOLVED_FILES+=("$clean")
            [[ -e "$clean" ]] && last=$(dirname "$clean")
        fi
    done
}

main() {
    banner
    check_deps

    # -c N seçeneği
    local opt
    while getopts ":c:h" opt; do
        case "$opt" in
            c) case "$OPTARG" in 1|2|3) CHOICE="$OPTARG" ;; *) err "-c yalnızca 1, 2 veya 3 olabilir"; exit 1 ;; esac ;;
            h) sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
            *) err "Geçersiz seçenek: -$OPTARG"; exit 1 ;;
        esac
    done
    shift $((OPTIND - 1))

    if (( $# > 0 )); then
        resolve_patterns "$@"
    else
        local raw
        # read -e: readline → TAB ile dosya/klasör tamamlama, ok tuşları, geçmiş
        read -e -r -p "${P_YELLOW}Dosya/klasör yolları (virgülle ayır, * kullanılabilir, TAB tamamlar) ---> ${P_NC}" raw
        if [[ -z "$raw" ]]; then err "Hiçbir dosya veya yol girilmedi!"; exit 1; fi
        local -a parts=()
        # Tüm girdi tek bir mevcut yolsa (içinde virgül olsa bile) olduğu gibi kullan
        if [[ -e "$raw" ]]; then
            parts=("$raw")
        else
            IFS=',' read -ra parts <<< "$raw"
        fi
        resolve_patterns "${parts[@]}"
    fi

    if (( ${#RESOLVED_FILES[@]} == 0 )); then err "İşlenecek girdi bulunamadı."; exit 1; fi

    # Yinelenenleri ayıkla (sırayı koru)
    local -A uniq=(); local -a list=() e
    for e in "${RESOLVED_FILES[@]}"; do
        [[ -n "${uniq[$e]:-}" ]] && continue
        uniq[$e]=1; list+=("$e")
    done
    RESOLVED_FILES=("${list[@]}")

    for e in "${RESOLVED_FILES[@]}"; do
        process_input "$e"
    done

    echo "${CYAN}════════════ ÖZET ════════════${NC}"
    echo "${GREEN}Başarılı: $OK_COUNT${NC}   ${RED}Başarısız: $FAIL_COUNT${NC}"
    for e in "${RESULTS[@]:-}"; do [[ -n "$e" ]] && echo "  • $e"; done
    echo "${CYAN}[✔] Tüm işlemler tamamlandı!${NC}"
    (( FAIL_COUNT == 0 ))
}

main "$@"
