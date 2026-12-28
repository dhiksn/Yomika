# Yomika

Aplikasi pembaca komik/manga Android berbasis **Flutter** dan **Material 3**, dirancang bebas iklan dengan pengalaman baca yang halus, sinkronisasi lintas perangkat, dan pembaruan langsung dari GitHub Releases. Terinspirasi oleh **Kotatsu Redo**.

> Versi saat ini: **1.4.23** (`org.dhiksn.yomika`)

---

## Fitur Utama

### Pembaca Komik (`Reader`)
- Menggunakan engine [`manga_page_view`](packages/manga_page_view/) untuk scrolling dan pagination yang stabil.
- **4 mode baca**:
  - Webtoon (scroll vertikal kontinu)
  - Paged LTR (kiri ke kanan)
  - Paged RTL (kanan ke kiri)
  - Vertical Pager (halaman per layar vertikal)
- **Kontrol modern**: Top/Bottom bar transparan dengan auto-hide, slider halaman M3, daftar bab (*bottom sheet*), toast perpindahan bab di bagian bawah, dan HUD minimalis (bab, halaman, persentase, baterai, dan jam).
- **Navigasi & gestur**: Tap 3 zona (sebelumnya / kontrol / selanjutnya), *pull-to-chapter* untuk pindah bab, dan ketuk 2x untuk *zoom in/out*.
- **Simpan & lanjutkan posisi baca** akurat untuk mode webtoon maupun paged.
- **Pilihan server gambar** untuk sumber yang mendukung (mis. Komiku: Utama, Cadangan 1, Super Kencang).
- **Fitur utilitas**: Mode imersif penuh, layar tetap menyala (*keep screen on*), simpan halaman ke galeri, bagikan halaman, prefetch gambar ke depan, dan tombol coba lagi per halaman saat gagal memuat.

### Jelajah & Multi-Sumber
- Mendukung puluhan sumber komik (seperti Komiku, Softkomik, Shinigami, Kiryuu, Westmanga, BacaKomik, KomikIndo, Ikiru, MangaPill, Fanfox, dan lainnya).
- Pencarian, filter urutan (*sort*), genre, tipe komik (Manga/Manhwa/Manhua), serta filter kategori khusus (mis. *Normal* / *Sensitive & NSFW* / *Semua* pada Softkomik).
- Pemisahan mode konten (**Normal** & **Restricted**).

### Riwayat, Favorit & Umpan (*Feed*)
- **Riwayat baca** dengan indikator persentase progres dan tombol *Lanjut* cepat.
- **Favorit** dengan dukungan refresh manual dari menu Riwayat untuk mengecek bab baru komik favorit yang sudah ada di riwayat.
- **Umpan (*Feed*)** otomatis menampilkan bab terbaru yang belum dibaca.
- **Pemeriksaan latar belakang** menggunakan `workmanager` dan notifikasi lokal lengkap dengan cover komik serta *badge* aplikasi.

### Sinkronisasi Akun & Cadangan
- Login & sinkronisasi riwayat/favorit per mode konten secara terpisah.
- Notifikasi progres sinkronisasi dan ringkasan hasil sinkronisasi.
- Ekspor & impor cadangan data lokal.

### Fitur Tambahan
- **Terjemahan gambar** terintegrasi langsung dari halaman reader dengan pilihan engine terjemahan.
- **Keamanan aplikasi** menggunakan kunci biometrik/perangkat (`local_auth`).
- **Splash screen animasi** berbasis **Rive** (`assets/rive/yomika_splash.riv`).
- **Pembaruan dalam aplikasi (*in-app update*)** lewat GitHub Releases lengkap dengan progres unduh, pembatalan unduhan, pemilihan APK sesuai ABI perangkat, dan instalasi otomatis melalui `FileProvider`.

---

## Teknologi Utama

| Komponen | Library / Tools |
| --- | --- |
| Framework | Flutter (`material_ui`, `cupertino_ui`) |
| State Management | `flutter_riverpod` |
| Reader Engine | [`manga_page_view`](https://github.com/amuhaimin02/manga_page_view) (lokal di `packages/manga_page_view`) |
| Networking | `dio` |
| Penyimpanan Lokal | `hive`, `hive_flutter`, `shared_preferences` |
| Image Caching | `cached_network_image`, `flutter_cache_manager`, `extended_image` |
| Animasi & UI | `rive`, `shimmer`, `flutter_staggered_grid_view`, `super_sliver_list`, `google_fonts` |
| Background & Notif | `workmanager`, `flutter_local_notifications`, `app_badge_plus` |
| Keamanan & Sistem | `local_auth`, `url_launcher`, `share_plus`, `file_picker`, `path_provider` |

---

## Struktur Proyek

```text
lib/
├── core/
│   ├── network/        # Konfigurasi HTTP / API client
│   ├── providers/      # Global Riverpod providers
│   ├── services/       # Sync, updater GitHub, notifikasi, dsb.
│   ├── storage/        # LocalStorage (Hive) & cover cache manager
│   └── theme/          # Tema aplikasi (Material 3)
├── features/
│   ├── auth/           # Login & manajemen akun sync
│   ├── content_mode/   # Pengaturan mode konten (Normal / Restricted)
│   ├── details/        # Detail manga & daftar chapter
│   ├── explore/        # Daftar sumber & tampilan jelajah
│   ├── favorites/      # Daftar komik favorit
│   ├── feed/           # Umpan bab baru
│   ├── history/        # Riwayat baca
│   ├── main/           # Navigasi utama
│   ├── reader/         # Engine & UI pembaca komik
│   ├── security/       # Kunci aplikasi / biometrik
│   ├── settings/       # Pengaturan (termasuk Tentang & Update GitHub)
│   ├── setup/          # Setup awal
│   ├── splash/         # Splash screen Rive
│   ├── translator/     # Penerjemah halaman komik
│   └── webview/        # WebView pendukung
└── shared/
    ├── models/         # Model MangaSource, Chapter, ChapterPages, dll.
    ├── utils/          # Utilitas bersama
    └── widgets/        # Widget bersama (CachedCover, ErrorView, dll.)
packages/
└── manga_page_view/    # Engine tampilan halaman reader
```

---

## Memulai (Development)

### Prasyarat
- **Flutter SDK** dengan **Dart SDK `^3.13.5`**
- **Android SDK** & JDK yang kompatibel dengan Gradle proyek

### Menjalankan Secara Lokal

```bash
# 1. Clone repositori
git clone https://github.com/dhiksn/Yomika.git
cd Yomika

# 2. Pasang dependensi
flutter pub get

# 3. Jalankan di perangkat/emulator Android
flutter run
```

### Build APK Release

```bash
flutter build apk --split-per-abi --release
```

Output APK akan tersedia di `build/app/outputs/flutter-apk/`.

### Pemeriksaan Kode

```bash
flutter analyze
```

---

## Rilis & Pembaruan Otomatis (GitHub)

Fitur **Pengaturan → Tentang → Periksa Pembaruan** memeriksa endpoint:

```text
https://api.github.com/repos/dhiksn/Yomika/releases/latest
```

Agar pembaruan terdeteksi dengan benar:
1. Perbarui `version` di `pubspec.yaml` (mis. `1.4.1`).
2. Buat rilis baru di GitHub dengan tag yang sesuai (mis. `v1.4.1`).
3. Lampirkan file `.apk` pada aset rilis (mendukung APK *split-per-abi* seperti `arm64-v8a`, `armeabi-v7a`, `x86_64`, maupun APK *universal*).

---

## Kredit

- [manga_page_view](https://github.com/amuhaimin02/manga_page_view) oleh Akmal Muhaimin (MIT)

---
