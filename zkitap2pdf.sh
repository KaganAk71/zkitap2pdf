#!/usr/bin/env bash

# Renk Tanımlamaları
RED='\033[0;31m'
GREEN='\033[0;32m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
YELLOW='\033[1;33m'
PURPLE='\033[0;35m'
NC='\033[0m'

# ASCII Art Logo
clear
echo -e "${CYAN}"
cat << "EOF"
  ______  _  2  _____   _____  ______ 
 |___  / | |/ /|_   _| |_   _||  ____|
    / /  | ' /   | |     | |  | |__   
   / /   |  <    | |     | |  |  __|  
  / /__  | . \  _| |_   _| |_ | |     
 /_____| |_|\_\|_____| |_____||_|     
                                      
  --- Electron Z-Kitap to PDF Extractor ---
EOF
echo -e "${NC}"

# Bağımlılık Kontrolü
check_dep() {
    if ! command -v "$1" &> /dev/null; then
        echo -e "${RED}[!] Hata: '$1' paketi bulunamadı. Lütfen sisteminize kurun.${NC}"
        exit 1
    fi
}

check_dep 7z
check_dep npx

# Tab Tuşu ve Virgül Tamamlama Ayarı
readline_completion() {
    bind 'set completion-ignore-case on' 2>/dev/null
    bind 'set show-all-if-ambiguous on' 2>/dev/null
    bind 'TAB: complete' 2>/dev/null
    export COMP_WORDBREAKS=$' \t\n"\'><=;|&:,'
}
readline_completion

# Dosya Yollarını Al
read -e -p "$(echo -e ${YELLOW}"Dosya konumları veya joker kalıbı (*.asar) ---> "${NC})" RAW_INPUT_LINE

if [[ -z "$RAW_INPUT_LINE" ]]; then
    echo -e "${RED}[!] Hata: Hiçbir dosya veya yol girilmedi!${NC}"
    exit 1
fi

# Virgülle ayrılmış girdileri ayıkla
IFS=',' read -ra INPUT_PATTERNS <<< "$RAW_INPUT_LINE"

LAST_WORKING_DIR=""
RESOLVED_FILES=()

# Yıldızlı (*.asar) ve Virgüllü Kalıpları Güvenli Çözümleme
for raw_pattern in "${INPUT_PATTERNS[@]}"; do
    raw_pattern=$(echo "$raw_pattern" | sed -e 's/^[ \t]*//' -e 's/[ \t]*$//')
    raw_pattern="${raw_pattern#\'}"
    raw_pattern="${raw_pattern%\'}"
    raw_pattern="${raw_pattern#\"}"
    raw_pattern="${raw_pattern%\"}"

    clean_pattern=$(printf '%b' "$raw_pattern")

    if [[ -n "$LAST_WORKING_DIR" && ! "$clean_pattern" =~ ^/ && ! "$clean_pattern" =~ ^~ && ! -e "$clean_pattern" ]]; then
        clean_pattern="$LAST_WORKING_DIR/$clean_pattern"
    fi

    if [[ "$clean_pattern" == *"*"* || "$clean_pattern" == *"?"* ]]; then
        shopt -s nullglob
        while IFS= read -r match; do
            if [[ -n "$match" ]]; then
                RESOLVED_FILES+=("$match")
                LAST_WORKING_DIR=$(dirname "$match")
            fi
        done < <(compgen -G "$clean_pattern")
        shopt -u nullglob
    else
        if [[ -f "$clean_pattern" ]]; then
            RESOLVED_FILES+=("$clean_pattern")
            LAST_WORKING_DIR=$(dirname "$clean_pattern")
        else
            RESOLVED_FILES+=("$clean_pattern")
        fi
    fi
done

# Tekil Görsel Dönüştürme Alt Fonksiyonu
convert_images_to_pdf() {
    local src_dir="$1"
    local output_pdf="$2"
    local mode_label="$3"

    echo -e "${BLUE}[*] Resimler dönüştürülüyor ($mode_label) -> $(basename "$output_pdf")${NC}"

    local IMAGE_LIST=()
    while IFS= read -r -d '' file; do
        IMAGE_LIST+=("$file")
    done < <(find "$src_dir" -maxdepth 1 -type f \( -iname "*.png" -o -iname "*.jpg" \) -print0 | sort -z -V)

    if [[ ${#IMAGE_LIST[@]} -eq 0 ]]; then
        echo -e "${RED}[!] '$mode_label' için uygun görsel bulunamadı.${NC}"
        return 1
    fi

    if command -v img2pdf &> /dev/null; then
        img2pdf "${IMAGE_LIST[@]}" -o "$output_pdf"
    elif command -v convert &> /dev/null; then
        convert "${IMAGE_LIST[@]}" "$output_pdf"
    else
        echo -e "${RED}[!] Hata: PDF dönüştürme için 'img2pdf' veya 'imagemagick' bulunamadı!${NC}"
        return 1
    fi

    if [[ -f "$output_pdf" ]]; then
        echo -e "${GREEN}[✔] Başarıyla oluşturuldu: $output_pdf${NC}"
    else
        echo -e "${RED}[!] PDF oluşturma başarısız oldu.${NC}"
    fi
}

# Tekil Dosya İşleme Fonksiyonu
process_file() {
    local FILE_PATH="$1"

    if [[ ! -f "$FILE_PATH" ]]; then
        echo -e "${RED}[!] Atlanıyor: '$FILE_PATH' geçerli bir dosya değil!${NC}\n"
        return
    fi

    local DIR_NAME=$(dirname "$FILE_PATH")
    local BASE_NAME=$(basename "$FILE_PATH")
    local FILENAME="${BASE_NAME%.*}"
    local EXT="${BASE_NAME##*.}"

    echo -e "${GREEN}========================================${NC}"
    echo -e "${GREEN}[+] İşlem başlatıldı: $BASE_NAME${NC}"

    # Geçici Klasör
    local TEMP_DIR=$(mktemp -d -p "$DIR_NAME" .tmp_zkitap_XXXXXX)

    cleanup_single() {
        rm -rf "$TEMP_DIR"
    }

    # 1. Aşama: Girdi Tipine Göre İçerik Çıkarma
    if [[ "${EXT,,}" == "exe" ]]; then
        echo -e "${BLUE}[*] .exe dosyası ayıklanıyor...${NC}"
        7z x "$FILE_PATH" -o"$TEMP_DIR/exe_out" -y > /dev/null 2>&1
        
        local ASAR_FILE=$(find "$TEMP_DIR/exe_out" -type f -name "app.asar" | head -n 1)
        if [[ -n "$ASAR_FILE" ]]; then
            echo -e "${BLUE}[*] Electron app.asar paketi tespit edildi, açılıyor...${NC}"
            npx @electron/asar extract "$ASAR_FILE" "$TEMP_DIR/asar_out" > /dev/null 2>&1
        fi
    elif [[ "${EXT,,}" == "asar" ]]; then
        echo -e "${BLUE}[*] .asar dosyası doğrudan açılıyor...${NC}"
        npx @electron/asar extract "$FILE_PATH" "$TEMP_DIR/asar_out" > /dev/null 2>&1
    else
        echo -e "${RED}[!] Desteklenmeyen uzantı: .$EXT (Sadece .exe ve .asar desteklenir)${NC}\n"
        cleanup_single
        return
    fi

    # 2. Aşama: Doğrudan PDF Arama
    local FOUND_PDFS=$(find "$TEMP_DIR" -type f -iname "*.pdf")

    if [[ -n "$FOUND_PDFS" ]]; then
        echo -e "${GREEN}[+] İçeride hazır PDF bulundu!${NC}"
        local COUNT=1
        echo "$FOUND_PDFS" | while read -r pdf; do
            local TARGET_PDF
            if [[ $COUNT -eq 1 ]]; then
                TARGET_PDF="$DIR_NAME/$FILENAME.pdf"
            else
                TARGET_PDF="$DIR_NAME/${FILENAME}_$COUNT.pdf"
            fi
            cp "$pdf" "$TARGET_PDF"
            echo -e "${GREEN}[✔] Oluşturuldu: $TARGET_PDF${NC}"
            ((COUNT++))
        done
        cleanup_single
        echo -e "\n"
        return
    fi

    # 3. Aşama: Sayfa Resimlerinden Cevaplı/Cevapsız Tespiti ve Seçim Menüsü
    echo -e "${BLUE}[*] Görseller taranıyor...${NC}"

    local UNANSWERED_DIR=""
    local ANSWERED_DIR=""

    local ROOT_SEARCH="$TEMP_DIR"
    if [[ -d "$TEMP_DIR/asar_out" ]]; then
        ROOT_SEARCH="$TEMP_DIR/asar_out"
    fi

    UNANSWERED_DIR=$(find "$ROOT_SEARCH" -type d \( -iname "GetImage" -o -iname "cevapsiz" -o -iname "sorular" \) | head -n 1)
    ANSWERED_DIR=$(find "$ROOT_SEARCH" -type d \( -iname "*cevap*" -o -iname "*cozum*" -o -iname "*ogretmen*" \) ! -iname "GetImage" | head -n 1)

    if [[ -z "$UNANSWERED_DIR" ]]; then
        UNANSWERED_DIR=$(find "$ROOT_SEARCH" -type f \( -iname "*.png" -o -iname "*.jpg" \) -exec dirname {} \; | sort | uniq -c | sort -nr | head -n 1 | awk '{$1=""; print $0}' | sed 's/^[ \t]*//')
    fi

    echo -e "\n${PURPLE}--- DÖNÜŞTÜRME TERCİHİ SEÇİN ---${NC}"
    echo -e "${YELLOW}1)${NC} Cevapsız (Öğrenci Nüshası)"
    echo -e "${YELLOW}2)${NC} Cevaplı (Öğretmen Nüshası / Çözümlü)"
    echo -e "${YELLOW}3)${NC} Her İkisi de (Ayrı ayrı iki PDF)"
    read -p "$(echo -e ${CYAN}"Seçiminiz (1/2/3) [Varsayılan 1]: "${NC})" CHOICE
    CHOICE=${CHOICE:-1}

    case "$CHOICE" in
        1)
            local OUT_PDF="$DIR_NAME/${FILENAME}.pdf"
            if [[ -n "$UNANSWERED_DIR" ]]; then
                convert_images_to_pdf "$UNANSWERED_DIR" "$OUT_PDF" "Cevapsız"
            else
                echo -e "${RED}[!] Cevapsız görsel klasörü bulunamadı.${NC}"
            fi
            ;;
        2)
            local OUT_PDF="$DIR_NAME/${FILENAME}_Cevapli.pdf"
            if [[ -n "$ANSWERED_DIR" ]]; then
                convert_images_to_pdf "$ANSWERED_DIR" "$OUT_PDF" "Cevaplı"
            else
                echo -e "${YELLOW}[!] Özel cevaplı klasörü tespit edilemedi. Mevcut görsellerden cevaplı oluşturuluyor...${NC}"
                convert_images_to_pdf "$UNANSWERED_DIR" "$OUT_PDF" "Cevaplı"
            fi
            ;;
        3)
            local OUT_PDF_1="$DIR_NAME/${FILENAME}_Cevapsiz.pdf"
            local OUT_PDF_2="$DIR_NAME/${FILENAME}_Cevapli.pdf"
            
            if [[ -n "$UNANSWERED_DIR" ]]; then
                convert_images_to_pdf "$UNANSWERED_DIR" "$OUT_PDF_1" "Cevapsız"
            fi
            
            if [[ -n "$ANSWERED_DIR" ]]; then
                convert_images_to_pdf "$ANSWERED_DIR" "$OUT_PDF_2" "Cevaplı"
            else
                echo -e "${YELLOW}[!] Ayrı cevaplı klasörü tespit edilemedi, ana klasör kullanılıyor...${NC}"
                convert_images_to_pdf "$UNANSWERED_DIR" "$OUT_PDF_2" "Cevaplı"
            fi
            ;;
        *)
            echo -e "${RED}[!] Geçersiz seçim. Varsayılan olarak Cevapsız aktarılıyor.${NC}"
            convert_images_to_pdf "$UNANSWERED_DIR" "$DIR_NAME/${FILENAME}.pdf" "Cevapsız"
            ;;
    esac

    cleanup_single
}

# Tüm çözümlenen dosyaları sırayla işle
for entry in "${RESOLVED_FILES[@]}"; do
    process_file "$entry"
done

echo -e "\n${CYAN}[✔] Tüm işlemler tamamlandı!${NC}"

