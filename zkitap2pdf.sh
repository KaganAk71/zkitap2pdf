#!/usr/bin/env bash
# zkitap2pdf.sh — Electron tabanlı Z-Kitap paketlerinden PDF üretir.
# Girdi: .exe, .asar, arşiv (7z/zip...), klasör (örn. "..._windows") veya joker kalıp.
# Dosya türleri uzantıya değil, `file` komutuna (+ asar için sihirli bayt kontrolüne) göre algılanır.
#
# Kullanım:
#   ./zkitap2pdf.sh                      # etkileşimli (yolları sorar)
#   ./zkitap2pdf.sh dosya.exe klasor/    # argümanla
#   ./zkitap2pdf.sh -c 1 *.asar          # menüyü atla (1=cevapsız, 2=cevaplı, 3=ikisi)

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
UNANSWERED_DIR=""
ANSWERED_DIR=""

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
  ║   Z-KİTAP  →  PDF   (Electron)       ║
  ╚══════════════════════════════════════╝
EOF
    echo "${NC}"
}

# ───────────── Bağımlılıklar ─────────────
check_deps() {
    local missing=0
    if ! command -v file &>/dev/null; then
        err "'file' bulunamadı (Kali: apt install file | Termux: pkg install file)"; missing=1
    fi
    for c in 7z 7zz 7za; do
        if command -v "$c" &>/dev/null; then SEVENZ="$c"; break; fi
    done
    if [[ -z "$SEVENZ" ]]; then
        err "7z bulunamadı (Kali: apt install p7zip-full | Termux: pkg install p7zip)"; missing=1
    fi
    command -v asar &>/dev/null || command -v npx &>/dev/null \
        || warn "asar veya npx bulunamadı: .asar dosyaları açılamaz (Node.js + @electron/asar kurun)."
    command -v img2pdf &>/dev/null || command -v magick &>/dev/null || command -v convert &>/dev/null \
        || warn "img2pdf/ImageMagick yok: görsellerden PDF üretilemez (pip install img2pdf)."
    (( missing )) && exit 1
}

# ───────────── Tür algılama (file komutu) ─────────────
# Çıktı: dir | pdf | exe | asar | archive | image | unknown
detect_type() {
    local f="$1" mime desc magic

    [[ -d "$f" ]] && { echo dir; return; }

    mime=$(file -b --mime-type -- "$f" 2>/dev/null)
    desc=$(file -b -- "$f" 2>/dev/null)

    case "$mime" in
        application/pdf) echo pdf; return ;;
        application/x-dosexec|application/vnd.microsoft.portable-executable|application/x-msdownload)
            echo exe; return ;;
        application/zip|application/x-7z-compressed|application/x-rar|application/vnd.rar|\
        application/x-tar|application/gzip|application/x-xz|application/x-bzip2)
            echo archive; return ;;
        image/*) echo image; return ;;
    esac

    # Bazı sürümler PE'yi sadece açıklamada belirtir
    if [[ "$desc" == *PE32* || "$desc" == *"MS-DOS executable"* ]]; then
        echo exe; return
    fi

    # Electron .asar: `file` bunu "data" olarak görür. İlk 4 bayt 04 00 00 00
    # ve başlıkta JSON '"files"' anahtarı olur.
    magic=$(head -c 4 -- "$f" 2>/dev/null | od -An -tx1 | tr -d ' \n')
    if [[ "$magic" == "04000000" ]] && head -c 96 -- "$f" 2>/dev/null | grep -aq '"files"'; then
        echo asar; return
    fi

    echo unknown
}

# ───────────── Çıkarma ─────────────
# extract_one <kaynak> <hedef_klasör>
extract_one() {
    local src="$1" dest="$2" type
    type=$(detect_type "$src")
    mkdir -p "$dest"
    case "$type" in
        exe|archive)
            "$SEVENZ" x "$src" -o"$dest" -y >/dev/null 2>&1
            # 7z bazen uyarıyla non-zero döner ama dosya çıkarır
            [[ -n "$(ls -A "$dest" 2>/dev/null)" ]] ;;
        asar)
            if command -v asar &>/dev/null; then
                asar extract "$src" "$dest" >/dev/null 2>&1 \
                    || { warn "asar açılamadı: $(basename "$src")"; return 1; }
            elif command -v npx &>/dev/null; then
                npx --yes @electron/asar extract "$src" "$dest" >/dev/null 2>&1 \
                    || { warn "asar açılamadı (Node.js/internet gerekebilir): $(basename "$src")"; return 1; }
            else
                warn "asar/npx yok, .asar açılamadı: $(basename "$src")"; return 1
            fi ;;
        *) return 1 ;;
    esac
}

# İç içe paketleri (NSIS -> app-64.7z -> app.asar gibi) en fazla 3 kademe açar.
expand_tree() {
    local root="$1" depth=0 changed f t
    local -A seen=()
    local -a cands=()
    while (( depth < 3 )); do
        changed=0
        cands=()
        mapfile -d '' -t cands < <(find "$root" -type f \( -iname '*.asar' -o -iname '*.7z' -o -iname '*.zip' \) -print0)
        for f in "${cands[@]:-}"; do
            [[ -z "$f" || -n "${seen[$f]:-}" ]] && continue
            seen[$f]=1
            t=$(detect_type "$f")
            if [[ "$t" == asar || "$t" == archive ]]; then
                info "İç paket açılıyor: ${f#"$root"/}"
                extract_one "$f" "${f}_x" && changed=1
            fi
        done
        (( changed )) || break
        depth=$((depth + 1))
    done
}

# Klasör girdisinde: önce .asar, yoksa .exe dosyalarını TEMP içine açar; yoksa klasörün kendisini kullanır.
# NOT: WORK_ROOT, çağıran fonksiyondaki (process_input) yerel değişkeni günceller.
prepare_from_dir() {
    local entry="$1" f i=0 found=0
    local -a asars=() exes=()

    mapfile -d '' -t asars < <(find "$entry" -type f -iname '*.asar' -print0)
    for f in "${asars[@]:-}"; do
        [[ -n "$f" && "$(detect_type "$f")" == asar ]] || continue
        info "asar bulundu: ${f#"$entry"/}"
        extract_one "$f" "$WORK_ROOT/asar_$i" && found=1
        i=$((i + 1))
    done

    if (( ! found )); then
        mapfile -d '' -t exes < <(find "$entry" -maxdepth 2 -type f -iname '*.exe' -print0)
        for f in "${exes[@]:-}"; do
            [[ -n "$f" && "$(detect_type "$f")" == exe ]] || continue
            info "exe açılıyor: ${f#"$entry"/}"
            extract_one "$f" "$WORK_ROOT/exe_$i" && found=1
            i=$((i + 1))
        done
    fi

    if (( found )); then
        expand_tree "$WORK_ROOT"
    else
        WORK_ROOT="$entry"   # zaten açılmış klasör olabilir
    fi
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

# UNANSWERED_DIR / ANSWERED_DIR belirler
pick_image_dirs() {
    local root="$1" d n cnt best=0 biggest=""
    local -a dirs=()
    UNANSWERED_DIR=""; ANSWERED_DIR=""

    mapfile -d '' -t dirs < <(find "$root" -type d -print0)
    for d in "${dirs[@]:-}"; do
        [[ -n "$d" ]] || continue
        cnt=$(count_images "$d")
        (( cnt > 0 )) || continue
        n=$(basename "$d"); n="${n,,}"
        case "$n" in
            *cevaps*z*|getimage|sorular)
                [[ -z "$UNANSWERED_DIR" ]] && UNANSWERED_DIR="$d" ;;
            *cevap*|*coz*|*çöz*|*ogretmen*|*öğretmen*)
                [[ -z "$ANSWERED_DIR" ]] && ANSWERED_DIR="$d" ;;
        esac
        if (( cnt > best )); then best=$cnt; biggest="$d"; fi
    done

    [[ -z "$UNANSWERED_DIR" ]] && UNANSWERED_DIR="$biggest"
    [[ -n "$ANSWERED_DIR" && "$ANSWERED_DIR" == "$UNANSWERED_DIR" ]] && ANSWERED_DIR=""
    return 0
}

# make_pdf <görsel_klasörü> <çıktı.pdf> <etiket>
make_pdf() {
    local src="$1" out="$2" label="$3" f built=0 im=""
    local -a imgs=()

    info "Resimler dönüştürülüyor ($label) -> $(basename "$out")"

    while IFS= read -r -d '' f; do
        [[ "$(file -b --mime-type -- "$f")" == image/* ]] && imgs+=("$f")
    done < <(find "$src" -maxdepth 1 -type f -print0 | sort_v -z)

    if (( ${#imgs[@]} == 0 )); then
        err "'$label' için uygun görsel bulunamadı."
        FAIL_COUNT=$((FAIL_COUNT + 1)); return 1
    fi
    info "${#imgs[@]} sayfa bulundu."

    out=$(unique_path "$out")

    if command -v img2pdf &>/dev/null; then
        if img2pdf "${imgs[@]}" -o "$out" 2>/dev/null; then
            built=1
        else
            warn "img2pdf başarısız (alfa kanalı olabilir), ImageMagick deneniyor..."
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
        ok "Başarıyla oluşturuldu: $out"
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
    echo "${YELLOW}1)${NC} Cevapsız (Öğrenci Nüshası)"
    echo "${YELLOW}2)${NC} Cevaplı (Öğretmen Nüshası / Çözümlü)"
    echo "${YELLOW}3)${NC} Her İkisi de (Ayrı ayrı iki PDF)"
    (( ${#RESOLVED_FILES[@]} > 1 )) && echo "${CYAN}(Seçim bu çalıştırmadaki tüm girdilere uygulanır)${NC}"
    read -r -p "${P_CYAN}Seçiminiz (1/2/3) [Varsayılan 1]: ${P_NC}" CHOICE
    CHOICE=${CHOICE:-1}
    case "$CHOICE" in 1|2|3) ;; *) warn "Geçersiz seçim, varsayılan: 1"; CHOICE=1 ;; esac
}

# ───────────── Tek girdi işleme ─────────────
process_input() {
    local entry="${1%/}" type base name out_dir TEMP_DIR WORK_ROOT f count
    local -a cands=() pdfs=()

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
        exe|asar|archive|dir) ;;
        pdf)   warn "Bu zaten bir PDF, atlanıyor."; echo; return ;;
        *)     err "Desteklenmeyen tür ($type). Desteklenen: exe, asar, arşiv, klasör."; echo
               FAIL_COUNT=$((FAIL_COUNT + 1)); return ;;
    esac

    TEMP_DIR=$(mktemp -d -p "$out_dir" .tmp_zkitap_XXXXXX 2>/dev/null || mktemp -d)
    TEMP_DIRS+=("$TEMP_DIR")
    WORK_ROOT="$TEMP_DIR/src"
    mkdir -p "$WORK_ROOT"

    # 1. Aşama: içerik çıkarma
    if [[ "$type" == dir ]]; then
        prepare_from_dir "$entry"
    else
        info "Paket açılıyor..."
        if ! extract_one "$entry" "$WORK_ROOT"; then
            err "Paket açılamadı."; echo; FAIL_COUNT=$((FAIL_COUNT + 1)); rm -rf "$TEMP_DIR"; return
        fi
        expand_tree "$WORK_ROOT"
    fi

    # 2. Aşama: hazır PDF (uzantıya değil file çıktısına göre)
    # Adaylar: .pdf uzantılılar + uzantısızlar; hepsi file ile doğrulanır
    mapfile -d '' -t cands < <(find "$WORK_ROOT" -type f -size +0 \( -iname '*.pdf' -o ! -name '*.*' \) -print0)
    for f in "${cands[@]:-}"; do
        [[ -n "$f" && "$(detect_type "$f")" == pdf ]] && pdfs+=("$f")
    done

    if (( ${#pdfs[@]} )); then
        ok "İçeride hazır PDF bulundu! (${#pdfs[@]} adet)"
        count=1
        for f in "${pdfs[@]}"; do
            local target
            if (( count == 1 )); then target="$out_dir/$name.pdf"; else target="$out_dir/${name}_$count.pdf"; fi
            target=$(unique_path "$target")
            cp -- "$f" "$target" && { ok "Oluşturuldu: $target"; RESULTS+=("$target"); OK_COUNT=$((OK_COUNT + 1)); }
            count=$((count + 1))
        done
        rm -rf "$TEMP_DIR"; echo; return
    fi

    # 3. Aşama: sayfa görsellerinden PDF
    info "Görseller taranıyor..."
    pick_image_dirs "$WORK_ROOT"
    if [[ -z "$UNANSWERED_DIR" ]]; then
        err "Hiç PDF veya sayfa görseli bulunamadı."
        FAIL_COUNT=$((FAIL_COUNT + 1)); rm -rf "$TEMP_DIR"; echo; return
    fi
    info "Cevapsız klasör: ${UNANSWERED_DIR#"$WORK_ROOT"/}"
    [[ -n "$ANSWERED_DIR" ]] && info "Cevaplı klasör : ${ANSWERED_DIR#"$WORK_ROOT"/}"

    ask_choice

    case "$CHOICE" in
        1)
            make_pdf "$UNANSWERED_DIR" "$out_dir/$name.pdf" "Cevapsız" ;;
        2)
            if [[ -n "$ANSWERED_DIR" ]]; then
                make_pdf "$ANSWERED_DIR" "$out_dir/${name}_Cevapli.pdf" "Cevaplı"
            else
                warn "Ayrı cevaplı klasör tespit edilemedi. Mevcut görsellerden oluşturuluyor..."
                make_pdf "$UNANSWERED_DIR" "$out_dir/${name}_Cevapli.pdf" "Cevaplı"
            fi ;;
        3)
            make_pdf "$UNANSWERED_DIR" "$out_dir/${name}_Cevapsiz.pdf" "Cevapsız"
            if [[ -n "$ANSWERED_DIR" ]]; then
                make_pdf "$ANSWERED_DIR" "$out_dir/${name}_Cevapli.pdf" "Cevaplı"
            else
                warn "Ayrı cevaplı klasör yok; aynı görsellerden ikinci PDF üretilmedi."
            fi ;;
    esac

    rm -rf "$TEMP_DIR"
    echo
}

# ───────────── Girdi toplama ─────────────
RESOLVED_FILES=()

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
        read -e -r -p "${P_YELLOW}Dosya/klasör yolları (virgülle ayır, * kullanılabilir) ---> ${P_NC}" raw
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

