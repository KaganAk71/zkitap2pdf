#!/usr/bin/env bash
# install_deps.sh — zkitap2pdf.sh ve impark2pdf.sh bağımlılıklarını güvenli biçimde kurar.
# Desteklenen paket yöneticileri: pkg (Termux), apt, pacman, dnf, zypper, apk, brew.
#
# Kullanım:
#   ./install_deps.sh              # etkileşimli (kurulacakları gösterir ve onay ister)
#   ./install_deps.sh -y           # onay sormadan kur
#   ./install_deps.sh -n           # yalnızca yapılacak işlemleri göster (dry-run)
#   ./install_deps.sh --no-node    # Node.js / @electron/asar kurulumunu atla

set -euo pipefail

RED='\033[0;31m'
GREEN='\033[0;32m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
YELLOW='\033[1;33m'
NC='\033[0m'

YES=0
DRY_RUN=0
WITH_NODE=1

info() { printf '%b\n' "${BLUE}[*] $*${NC}"; }
ok()   { printf '%b\n' "${GREEN}[✔] $*${NC}"; }
warn() { printf '%b\n' "${YELLOW}[!] $*${NC}"; }
err()  { printf '%b\n' "${RED}[!] $*${NC}" >&2; }

usage() {
    cat <<'EOF'
Kullanım: ./install_deps.sh [SEÇENEKLER]

Seçenekler:
  -y, --yes       Onay istemeden kurulumu başlat
  -n, --dry-run   Hiçbir değişiklik yapmadan çalışacak komutları yazdır
      --no-node   Node.js ve @electron/asar kurulumunu atla
  -h, --help      Bu yardım mesajını göster
EOF
}

while [ "$#" -gt 0 ]; do
    case "$1" in
        -y|--yes)     YES=1 ;;
        -n|--dry-run) DRY_RUN=1 ;;
        --no-node)    WITH_NODE=0 ;;
        -h|--help)    usage; exit 0 ;;
        *)            err "Bilinmeyen seçenek: $1"; usage; exit 1 ;;
    esac
    shift
done

run_cmd() {
    if [ "$DRY_RUN" -eq 1 ]; then
        printf '%b\n' "${CYAN}[dry-run]${NC} $*"
        return 0
    fi
    "$@"
}

run_priv() {
    if [ "$(id -u)" -eq 0 ] || [ -n "${TERMUX_VERSION:-}" ]; then
        run_cmd "$@"
    elif command -v sudo >/dev/null 2>&1; then
        run_cmd sudo "$@"
    else
        err "Root yetkisi veya 'sudo' gerekli: $*"
        return 1
    fi
}

detect_pm() {
    case "${TERMUX_VERSION:-}:${PREFIX:-}" in
        ?*:|*:*/com.termux/*)
            if command -v pkg >/dev/null 2>&1; then echo "termux"; return; fi ;;
    esac
    if   command -v apt-get >/dev/null 2>&1; then echo "apt"
    elif command -v pacman  >/dev/null 2>&1; then echo "pacman"
    elif command -v dnf     >/dev/null 2>&1; then echo "dnf"
    elif command -v zypper  >/dev/null 2>&1; then echo "zypper"
    elif command -v apk     >/dev/null 2>&1; then echo "apk"
    elif command -v brew    >/dev/null 2>&1; then echo "brew"
    else echo "none"
    fi
}

find_7z() {
    local c
    for c in 7z 7zz 7za; do
        if command -v "$c" >/dev/null 2>&1; then
            echo "$c"
            return 0
        fi
    done
    return 1
}

have_pdf_tool() {
    command -v img2pdf >/dev/null 2>&1 || command -v magick >/dev/null 2>&1 || command -v convert >/dev/null 2>&1
}

pip_install() {
    local pip_bin=""
    if command -v pip3 >/dev/null 2>&1; then
        pip_bin="pip3"
    elif command -v pip >/dev/null 2>&1; then
        pip_bin="pip"
    elif command -v python3 >/dev/null 2>&1 && python3 -m pip --version >/dev/null 2>&1; then
        pip_bin="python3 -m pip"
    else
        return 1
    fi

    if [ "$DRY_RUN" -eq 1 ]; then
        printf '%b\n' "${CYAN}[dry-run]${NC} $pip_bin install --user $*"
        return 0
    fi

    # Önce --user ile dene; PEP 668 ortamlarında gerekirse --break-system-packages kullan
    # shellcheck disable=SC2086
    $pip_bin install --user "$@" >/dev/null 2>&1 \
        || $pip_bin install --user --break-system-packages "$@" >/dev/null 2>&1 \
        || $pip_bin install --break-system-packages "$@" >/dev/null 2>&1 \
        || $pip_bin install "$@"
}

install_asar_global() {
    if [ "$DRY_RUN" -eq 1 ]; then
        printf '%b\n' "${CYAN}[dry-run]${NC} npm install -g @electron/asar"
        return 0
    fi
    if command -v asar >/dev/null 2>&1; then
        return 0
    fi
    if ! command -v npm >/dev/null 2>&1; then
        warn "npm bulunamadı, @electron/asar kurulamadı."
        return 1
    fi
    info "@electron/asar global olarak kuruluyor (çevrimdışı .asar açma için)..."
    if [ -n "${TERMUX_VERSION:-}" ] || [ "$(id -u)" -eq 0 ] || [ "$(detect_pm)" = "brew" ]; then
        run_cmd npm install -g @electron/asar || warn "@electron/asar kurulamadı."
    else
        run_priv npm install -g @electron/asar || {
            mkdir -p "$HOME/.npm-global"
            run_cmd npm install -g --prefix "$HOME/.npm-global" @electron/asar \
                && warn "asar '$HOME/.npm-global/bin' altına kuruldu; PATH'e eklemeyi unutmayın."
        }
    fi
}

install_for_pm() {
    local pm="$1"
    case "$pm" in
        termux)
            run_cmd pkg update -y
            run_cmd pkg install -y file p7zip python python-pip python-pillow libjpeg-turbo libpng
            pip_install img2pdf || run_cmd pkg install -y imagemagick
            if [ "$WITH_NODE" -eq 1 ]; then
                run_cmd pkg install -y nodejs
                install_asar_global
            fi
            ;;
        apt)
            run_priv apt-get update -qq
            run_priv apt-get install -y file python3
            run_priv apt-get install -y p7zip-full || run_priv apt-get install -y 7zip
            run_priv apt-get install -y img2pdf || {
                run_priv apt-get install -y python3-pip python3-pil
                pip_install img2pdf
            } || run_priv apt-get install -y imagemagick
            if [ "$WITH_NODE" -eq 1 ]; then
                run_priv apt-get install -y nodejs npm
                install_asar_global
            fi
            ;;
        pacman)
            run_priv pacman -Sy --noconfirm --needed file p7zip python python-pillow
            run_priv pacman -S --noconfirm --needed python-img2pdf || {
                run_priv pacman -S --noconfirm --needed python-pip
                pip_install img2pdf
            } || run_priv pacman -S --noconfirm --needed imagemagick
            if [ "$WITH_NODE" -eq 1 ]; then
                run_priv pacman -S --noconfirm --needed nodejs npm
                install_asar_global
            fi
            ;;
        dnf)
            run_priv dnf install -y file p7zip p7zip-plugins python3 python3-pillow
            run_priv dnf install -y img2pdf || {
                run_priv dnf install -y python3-pip
                pip_install img2pdf
            } || run_priv dnf install -y ImageMagick
            if [ "$WITH_NODE" -eq 1 ]; then
                run_priv dnf install -y nodejs npm
                install_asar_global
            fi
            ;;
        zypper)
            run_priv zypper --non-interactive install file p7zip python3 python3-Pillow
            run_priv zypper --non-interactive install python3-img2pdf || {
                run_priv zypper --non-interactive install python3-pip
                pip_install img2pdf
            } || run_priv zypper --non-interactive install ImageMagick
            if [ "$WITH_NODE" -eq 1 ]; then
                run_priv zypper --non-interactive install nodejs npm
                install_asar_global
            fi
            ;;
        apk)
            run_priv apk add --no-cache bash coreutils file p7zip python3 py3-pip py3-pillow
            pip_install img2pdf || run_priv apk add --no-cache imagemagick
            if [ "$WITH_NODE" -eq 1 ]; then
                run_priv apk add --no-cache nodejs npm
                install_asar_global
            fi
            ;;
        brew)
            run_cmd brew install bash coreutils file p7zip python img2pdf
            if [ "$WITH_NODE" -eq 1 ]; then
                run_cmd brew install node
                install_asar_global
            fi
            ;;
        *)
            err "Desteklenen bir paket yöneticisi bulunamadı."
            err "Lütfen elle kurun: bash (>=4), file, p7zip, python3, img2pdf, nodejs + @electron/asar"
            return 1
            ;;
    esac
}

verify_all() {
    local failed=0
    printf '\n%b\n' "${CYAN}─── Bağımlılık Kontrolü ───${NC}"

    if [ "${BASH_VERSINFO[0]:-0}" -ge 4 ]; then
        ok "bash: ${BASH_VERSION}"
    else
        warn "bash < 4 (${BASH_VERSION:-bilinmiyor}) — ana scriptler Bash 4+ gerektirir."
    fi

    if command -v file >/dev/null 2>&1; then ok "file: $(command -v file)"
    else err "file: EKSİK"; failed=1; fi

    if find_7z >/dev/null 2>&1; then ok "7z: $(find_7z)"
    else err "7z (p7zip): EKSİK"; failed=1; fi

    if command -v python3 >/dev/null 2>&1; then ok "python3: $(python3 --version 2>&1)"
    else warn "python3: EKSİK (gizli .impark görselleri onarılamaz)"; fi

    if have_pdf_tool; then
        if command -v img2pdf >/dev/null 2>&1; then ok "PDF aracı: img2pdf"
        elif command -v magick >/dev/null 2>&1; then ok "PDF aracı: magick (ImageMagick)"
        else ok "PDF aracı: convert (ImageMagick)"; fi
    else
        err "PDF aracı (img2pdf / ImageMagick): EKSİK"
        failed=1
    fi

    if [ "$WITH_NODE" -eq 1 ]; then
        if command -v asar >/dev/null 2>&1; then
            ok "asar (çevrimdışı): $(command -v asar)"
        elif command -v npx >/dev/null 2>&1; then
            warn "asar global yok, npx kullanılacak (ilk çalıştırmada internet gerekir)"
        else
            warn "asar / npx: EKSİK (.asar dosyaları açılamaz)"
        fi
    fi

    if sort -V </dev/null >/dev/null 2>&1 || command -v gsort >/dev/null 2>&1; then
        ok "Sürüm sıralama (sort -V / gsort): uygun"
    else
        warn "GNU sort -V / gsort yok: sayfa sıralaması alfabetik düşebilir."
    fi

    return "$failed"
}

main() {
    local pm ans
    pm=$(detect_pm)
    info "Algılanan paket yöneticisi: $pm"

    if [ "$pm" = "none" ]; then
        err "Paket yöneticisi bulunamadı."
        exit 1
    fi

    if [ "$DRY_RUN" -eq 0 ] && [ "$YES" -eq 0 ]; then
        printf '%b' "${YELLOW}Gerekli paketler ($pm) ile kurulacak. Devam edilsin mi? [E/h]: ${NC}"
        read -r ans
        case "${ans:-E}" in
            [EeYy]*) ;;
            *) info "İptal edildi."; exit 0 ;;
        esac
    fi

    install_for_pm "$pm"
    hash -r 2>/dev/null || true

    if [ "$DRY_RUN" -eq 0 ]; then
        verify_all
        ok "Kurulum tamamlandı!"
    fi
}

main
