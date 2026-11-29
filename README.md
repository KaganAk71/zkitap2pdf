<div align="center">

# zkitap2pdf — Z-Kitap & İmpark to PDF

<p>
  <a href="#english">🇬🇧 English</a> •
  <a href="#türkçe">🇹🇷 Türkçe</a> •
  <a href="#tech-stack">🛠️ Tech Stack / Teknoloji Stack</a> •
  <a href="#star-history">📈 Star History</a>
</p>

<p>
  <img src="https://img.shields.io/github/stars/KaganAk71/zkitap2pdf?style=for-the-badge&color=ff0080" alt="GitHub Stars" />
  <img src="https://img.shields.io/github/forks/KaganAk71/zkitap2pdf?style=for-the-badge&color=00eaff" alt="GitHub Forks" />
  <img src="https://img.shields.io/github/issues/KaganAk71/zkitap2pdf?style=for-the-badge&color=ffe600" alt="GitHub Issues" />
  <img src="https://img.shields.io/github/license/KaganAk71/zkitap2pdf?style=for-the-badge&color=7CFF00" alt="License" />
</p>

<p>
  <em>A fast, zero-bloat Bash toolkit to convert Electron Z-Kitap & İmpark packages into clean PDFs.</em><br/>
  <em>Electron tabanlı Z-Kitap ve İmpark paketlerini temiz PDF dosyalarına dönüştüren hızlı ve hafif Bash araç seti.</em>
</p>

</div>

---

<h2 id="tech-stack">🛠️ Tech Stack / Teknoloji Stack</h2>

<div align="center">

![Bash](https://img.shields.io/badge/Bash_4+-4EAA25?style=for-the-badge&logo=gnubash&logoColor=white)
![Python](https://img.shields.io/badge/Python_3_+_Pillow-3776AB?style=for-the-badge&logo=python&logoColor=white)
![Node.js](https://img.shields.io/badge/Node.js_@electron/asar-339933?style=for-the-badge&logo=nodedotjs&logoColor=white)
![7-Zip](https://img.shields.io/badge/7--Zip_%26_file-111827?style=for-the-badge)
![img2pdf](https://img.shields.io/badge/img2pdf_/_ImageMagick-FF6F00?style=for-the-badge)

</div>

| Katman / Layer | Teknoloji / Technology | Açıklama / Description |
| :--- | :--- | :--- |
| **CLI Orchestration** | **GNU Bash 4+** | Etkileşimli menü, readline TAB tamamlama ve `-c` bayrağı desteği (`zkitap2pdf.sh`, `impark2pdf.sh`) |
| **Container Extraction** | **7-Zip (`7z`), `file` & `@electron/asar`** | Sihirli bayt (magic bytes) algılama, NSIS / SquashFS / `.zip` / `.7z` ve Electron `.asar` ayıklama |
| **Image De-obfuscation** | **Python 3 + Pillow** | Baytları terslenmiş/gizlenmiş PNG, JPEG, WEBP ve GIF görsellerinin CRC doğrulamalı onarımı |
| **PDF Assembly** | **`img2pdf` / ImageMagick** | Onarılan sayfa görsellerinden kayıpsız PDF üretimi |
| **Dependency Setup** | **Cross-Distro Installer (`install_deps.sh`)** | `apt`, `pacman`, `dnf`, `zypper`, `apk`, `pkg` (Termux) ve `brew` için `--dry-run` destekli kurulum |

---

<h2 id="english">🇬🇧 English Version</h2>

**zkitap2pdf** is a lightweight, terminal-first Bash toolkit for extracting and converting digital interactive books (`.exe`, `.asar`, archives, extracted folders, and `.impark` SquashFS packages) into portable, lossless PDF documents on Linux, Termux, and macOS.

### Features
- **Content-Based Detection:** Identifies `.exe`, `.asar`, `.impark`, archives, and embedded PDFs by file signatures/magic bytes rather than relying solely on file extensions.
- **Electron & Nested Archive Extraction:** Unpacks NSIS installers, `.zip`/`.7z` containers, and `.asar` packages up to 3 levels deep (`asar` offline or `npx @electron/asar`).
- **İmpark Image Repair:** Automatically detects and repairs obfuscated/byte-negated PNG, JPEG, WEBP, and GIF page assets using PNG chunk CRC verification.
- **Answered / Unanswered & Quality Modes:** Choose Student (unanswered), Teacher (answered/solutions), or both for Z-Kitap; Full Quality (`pages`), Compact (`thumbs`), or both for İmpark.
- **Safe Dependency Installer:** Includes `install_deps.sh` with `--dry-run` support for `apt`, `pacman`, `dnf`, `zypper`, `apk`, `pkg` (Termux), and `brew`.

### Verified Compatibility
- **Mozaik Yayınları:** Smart-board `.impark` (SquashFS + `book.zip` + byte-obfuscated page assets) packages.
- **Sınav Yayınları:** Digital books downloaded from [sinavdijital.com](https://sinavdijital.com/) (Electron `.exe` / `.asar` packages).

### ⚠️ Disclaimer & Legal Notice
This project is developed strictly for **personal use, accessibility, format portability, and offline archiving** of legally obtained digital books. It is **not** intended for piracy, unauthorized redistribution, or copyright infringement. All copyrights belong to their respective publishers; the user assumes full responsibility for complying with applicable copyright laws and terms of service.

### Installation
1. Clone the repository:
   ```bash
   git clone https://github.com/KaganAk71/zkitap2pdf.git
   cd zkitap2pdf
   ```
2. Install dependencies (preview with `./install_deps.sh -n`):
   ```bash
   ./install_deps.sh
   ```

### Usage
- **Z-Kitap (`.exe`, `.asar`, archive, folder):**
  ```bash
  ./zkitap2pdf.sh                      # interactive (TAB completion supported)
  ./zkitap2pdf.sh book.exe folder/     # pass files or directories directly
  ./zkitap2pdf.sh -c 1 *.asar          # skip menu (1=unanswered, 2=answered, 3=both)
  ```
- **İmpark (`.impark`, archive, folder):**
  ```bash
  ./impark2pdf.sh                      # interactive
  ./impark2pdf.sh book.impark          # direct file
  ./impark2pdf.sh -c 1 *.impark        # skip menu (1=full quality, 2=thumbs, 3=both)
  ```

### Roadmap
- [x] Electron `.exe` & `.asar` extraction (`zkitap2pdf.sh` v2)
- [x] `.impark` SquashFS extraction & obfuscated image repair (`impark2pdf.sh`)
- [x] Cross-distro dependency installer (`install_deps.sh`)
- [ ] Optional PDF metadata & bookmark/TOC generation
- [ ] Parallel batch processing mode

### 🤝 Contributing
Contributions are what make the open-source community such an amazing place to learn, inspire, and create. Any contributions you make are **greatly appreciated**.
1. Fork the Project
2. Create your Feature Branch (`git checkout -b feature/AmazingFeature`)
3. Commit your Changes (`git commit -m 'Add some AmazingFeature'`)
4. Push to the Branch (`git push origin feature/AmazingFeature`)
5. Open a Pull Request

---

<h2 id="türkçe">🇹🇷 Türkçe Versiyon</h2>

**zkitap2pdf**, Electron tabanlı Z-Kitap paketlerini (`.exe`, `.asar`, arşiv, açık klasör) ve `.impark` (SquashFS) kitaplarını Linux, Termux ve macOS üzerinde hızlıca taşınabilir PDF dosyalarına dönüştüren hafif bir Bash araç setidir.

### Özellikler
- **İçeriğe Göre Tür Algılama:** Dosya uzantısına değil, `file` komutu ve sihirli bayt (magic bytes) kontrolüne göre `.exe`, `.asar`, `.impark`, arşiv ve hazır PDF dosyalarını tanır.
- **İç İçe Paket Açma:** NSIS kurulumlarını, `.zip`/`.7z` arşivlerini ve `.asar` paketlerini 3 kademeye kadar otomatik açar (kuruluysa `asar` ile çevrimdışı, yoksa `npx @electron/asar` ile).
- **İmpark Görsel Onarımı:** Gizlenmiş/baytları terslenmiş PNG, JPEG, WEBP ve GIF sayfa görsellerini PNG parça CRC doğrulamasıyla otomatik tespit edip onarır.
- **Esnek Çıktı Seçenekleri:** Z-Kitap için Cevapsız (Öğrenci), Cevaplı (Öğretmen) veya ikisi birden; İmpark için Tam Kalite (`pages`), Küçük Boyut (`thumbs`) veya ikisi birden.
- **Güvenli Bağımlılık Kurulumu:** `install_deps.sh` ile `pkg` (Termux), `apt`, `pacman`, `dnf`, `zypper`, `apk` ve `brew` için `--dry-run` destekli kurulum.

### Doğrulanan Uyumluluk
- **Mozaik Yayınları:** Akıllı tahtalar için hazırlanmış `.impark` (SquashFS + `book.zip` + bayt gizlemeli görseller) paketleri.
- **Sınav Yayınları:** [sinavdijital.com](https://sinavdijital.com/) üzerinden indirilen dijital kitaplar (Electron `.exe` / `.asar` paketleri).

### ⚠️ Sorumluluk Reddi (Disclaimer)
Bu araç seti; yalnızca yasal olarak erişilen dijital kitapların **kişisel kullanım, erişilebilirlik ve çevrimdışı arşivleme** amacıyla PDF formatına dönüştürülmesi için geliştirilmiştir. Kitapların PDF'e çevrilip **korsan olarak yayınlanması, paylaşılması veya telif haklarını ihlal edecek şekilde kötüye kullanılması** kesinlikle amaçlanmamaktadır. Tüm telif hakları ilgili yayınevlerine aittir; kullanımından doğabilecek her türlü hukuki ve teknik sorumluluk tamamen kullanıcıya aittir.

### Kurulum
1. Repoyu klonlayın ve klasöre girin:
   ```bash
   git clone https://github.com/KaganAk71/zkitap2pdf.git
   cd zkitap2pdf
   ```
2. Bağımlılıkları kurun (önizleme için `./install_deps.sh -n`):
   ```bash
   ./install_deps.sh
   ```

### Kullanım & Örnek Komutlar
- **Z-Kitap (`.exe`, `.asar`, arşiv, klasör):**
  ```bash
  ./zkitap2pdf.sh                      # etkileşimli (TAB ile tamamlama)
  ./zkitap2pdf.sh dosya.exe klasor/    # doğrudan argümanla
  ./zkitap2pdf.sh -c 1 *.asar          # menüyü atla (1=cevapsız, 2=cevaplı, 3=ikisi)
  ```
- **İmpark (`.impark`, arşiv, klasör):**
  ```bash
  ./impark2pdf.sh                      # etkileşimli
  ./impark2pdf.sh kitap.impark         # doğrudan argümanla
  ./impark2pdf.sh -c 1 *.impark        # menüyü atla (1=tam kalite, 2=küçük, 3=ikisi)
  ```

### Yol Haritası (Roadmap)
- [x] Electron `.exe` & `.asar` ayıklama (`zkitap2pdf.sh` v2)
- [x] `.impark` SquashFS açma ve gizli görsel onarımı (`impark2pdf.sh`)
- [x] Çoklu paket yöneticisi destekli kurulum scripti (`install_deps.sh`)
- [ ] PDF üstverisi ve içindekiler (bookmark) desteği
- [ ] Paralel toplu dönüştürme modu

### 🤝 Nasıl Katkı Sağlanır?
Açık kaynak dünyasını yaşatan şey sizlerin katkılarıdır. İstediğiniz özelliği eklemekte özgürsünüz:
1. Projeyi Forklayın
2. Yeni bir dal (branch) açın (`git checkout -b ozellik/YeniOzellik`)
3. Yaptığınız değişiklikleri commit edin (`git commit -m 'Yeni bir özellik eklendi'`)
4. Dalınızı (branch) pushlayın (`git push origin ozellik/YeniOzellik`)
5. Bir **Pull Request (PR)** oluşturun.

---

<h2 id="star-history">📈 Star History</h2>

<a href="https://www.star-history.com/?repos=KaganAk71%2Fzkitap2pdf&type=date&legend=top-left">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://api.star-history.com/image?repos=KaganAk71/zkitap2pdf&type=date&theme=dark&legend=top-left" />
    <source media="(prefers-color-scheme: light)" srcset="https://api.star-history.com/image?repos=KaganAk71/zkitap2pdf&type=date&legend=top-left" />
    <img alt="Star History Chart" src="https://api.star-history.com/image?repos=KaganAk71/zkitap2pdf&type=date&legend=top-left" />
  </picture>
</a>

---

## Destek / Support

Eğer bu projeyi beğendiyseniz sağ üstten `☆ Star` vererek destek olabilirsiniz!  
If you like this project, please consider giving it a `☆ Star` on GitHub to show your support!

<p>
  <a href="https://github.com/KaganAk71/zkitap2pdf/stargazers">
    <img src="https://img.shields.io/github/stars/KaganAk71/zkitap2pdf?style=social" alt="Star on GitHub" />
  </a>
</p>
