# Jordi Secure Vault (Kurs Converter)

> **Bilingual / Dwibahasa:** [English](#-english) | [Bahasa Indonesia](#-bahasa-indonesia)

A privacy-first Android application built with Flutter that works as a **real live currency converter** (`Kurs Converter`) on the surface while protecting an **AES-256 encrypted private photo/video vault & hidden apps manager** behind a secret numeric PIN.

---

## 🇬🇧 English

### ✨ Features

- **Real Live Currency Converter (Decoy Front-End)**
  - Fetches live HTTPS exchange rates (`open.er-api.com` with automatic fallback to `api.frankfurter.app` / ECB) for 12 currencies (`USD`, `IDR`, `EUR`, `SGD`, `GBP`, `JPY`, `AUD`, `MYR`, `CNY`, `KRW`, `THB`, `SAR`).
  - Automatic local JSON caching and seamless offline fallback rates, with status badge (`Live Rates` / `Cached Rates` / `Offline Rates`), last-updated timestamp, and pull-to-refresh.
  - Zero vault or PIN hints anywhere on the public screen.
- **Secret PIN Entry & Instant Auto-Lock**
  - Default PIN: `123456` (type it into the currency amount field and tap **Convert** — change it anytime inside Vault Settings).
  - Entering any other number behaves 100% like a normal currency conversion with no error message.
  - Automatically locks and switches back to the converter screen whenever the app goes inactive or to the background (`paused` / `inactive`).
  - Android `FLAG_SECURE` blocks screenshots, screen recordings, and blanks Recent Apps previews.
- **Samsung Secure Folder-Style Vault Home Hub**
  - Unlocking opens a sleek 2×2 **Secure Vault Hub** with encrypted storage overview and four dedicated modules: **Gallery**, **Documents**, **Folders**, and **Hidden Apps**.
- **Encrypted Photo & Video Gallery (`Personal`, `Other`, `All Media` + Custom Albums)**
  - **AES-256-CTR** encryption with a random 256-bit master key stored in Android Keystore (`flutter_secure_storage`) and a fresh 128-bit IV per file.
  - Encrypted metadata index (`vault/index.dat`) and `.nomedia` isolation inside private app storage (`allowBackup="false"`).
  - **Zero plaintext disk cache:** photos decrypt strictly in RAM (`PhotoViewGallery` pinch-to-zoom) and videos stream on-the-fly over a local `127.0.0.1` loopback HTTP server with full `206 Partial Content` Range seeking (`Chewie` / `video_player`).
  - Unified **`+` FAB action sheet** (Import Photos/Videos, 1-Tap Backup Gallery Album, Create Custom Vault Album), **Select All / Deselect All**, **Keep Screen Awake** (`FLAG_KEEP_SCREEN_ON`) & safe mid-backup **Stop**, **Automatic Duplicate Detection**, universal **Filter (All / Photos / Videos) & Sort (Date, Size, Type, Name)**, and chunked restore back to `Pictures/Restored` or `Movies/Restored`.
- **Encrypted Documents Vault (`Documents`)**
  - Encrypt PDF, DOC/DOCX, XLS/XLSX, PPT/PPTX, TXT, CSV, ZIP and other files via Android SAF into AES-256 `vault/documents/`.
  - Format filter chips (`All`, `PDF`, `DOC`, `XLS`, `PPT`, `Other`), universal sorting (`Newest`, `Oldest`, `Largest`, `Smallest`, `File Type`, `Name A–Z`), search, duplicate warning, built-in **native PDF page viewer (`PdfRenderer`) & text viewer**, and restore to `Documents/Restored`.
- **Encrypted Private Folders (`Folders`)**
  - **Hide entire phone folders** via Android SAF (`ACTION_OPEN_DOCUMENT_TREE`): recursively encrypts all files inside (preserving subfolder paths) with Keep Screen Awake & duplicate check, plus optional 1-tap removal of the original folder from device File Manager.
  - Create custom encrypted folders, filter & sort files inside, and restore individual files or entire folders to `Documents/Restored/<FolderName>`.
- **Hidden Apps Manager & Dedicated In-App Guide (`Apps`)**
  - Dedicated in-app **Setup Guide & How-To** screen covering Standard/OEM mode, Device Owner ADB setup (with copyable commands), 2FA safety tips, and safe uninstall instructions.
  - Stores your private app list & icons inside encrypted `vault/hidden_apps.dat`.
  - **Standard Mode (No Root, No Setup):** Keep a private encrypted app list, launch apps from inside the vault, or jump directly to your phone's built-in OEM Hide Apps / App Info settings.
  - **Full System Hide Mode (Device Owner via 1 ADB Command — No Root Needed):** Uses Android's official `DevicePolicyManager.setApplicationHidden` (`VaultDeviceAdminReceiver`) to **genuinely hide selected apps (such as banking or e-wallet apps) from the Home Screen and App Drawer without rooting**, keeping banking root-detection safe! Launching from the vault temporarily unhides the app and can automatically re-hide it when you return.
- **Full Bilingual Support (English & Bahasa Indonesia)**
  - Instant 1-tap `ID` / `EN` language switch in the converter AppBar and inside Vault Settings, persisted across restarts.

### 📱 Enabling Full System Hide (Device Owner — No Root)

Standard Android apps are sandboxed and cannot remove other apps from the Home Screen on their own. To unlock true OS-level hiding without rooting your device:

1. Install the app on your Android phone and enable **USB Debugging** in **Developer Options**.
2. Temporarily remove accounts in Android **Settings → Accounts** (Google, Samsung, Mi, etc. — Android enforces this once to verify physical device ownership; you can sign back in right after).
3. Connect your phone via USB and run:
   ```bash
   adb shell dpm set-device-owner com.kursconverter.app/.VaultDeviceAdminReceiver
   ```
4. Re-open the **Hidden Apps** tab inside the vault — the status banner automatically upgrades to **Full System Hide Active (Device Owner)**.

To disable Device Owner later (unhide all hidden apps first!):
```bash
adb shell dpm remove-active-admin com.kursconverter.app/.VaultDeviceAdminReceiver
```

### 🏗️ Architecture Overview

```text
lib/
├── app.dart                         # Root widget, EN/ID locale scope, lifecycle auto-lock & auto-rehide
├── main.dart                        # Service initialization entrypoint
├── l10n/app_localizations.dart      # Complete English & Bahasa Indonesia string catalog
├── models/
│   ├── currency_models.dart         # 12 currencies, conversion engine & locale-aware formatting
│   ├── vault_item.dart              # Encrypted media item & storage stats models
│   └── hidden_app_item.dart         # Installed app, encrypted entry & hider capability models
├── services/
│   ├── crypto_service.dart          # AES-256-CTR streaming encryption & random-access seekable decryption
│   ├── exchange_rate_service.dart   # Live HTTPS rate fetcher (ExchangeRate-API + Frankfurter) + JSON cache
│   ├── hidden_apps_service.dart     # Encrypted hidden_apps.dat + MethodChannel/DevicePolicyManager bridge
│   ├── local_video_server.dart      # Ephemeral 127.0.0.1 HTTP Range 206 streaming server
│   ├── locale_service.dart          # Persisted EN/ID language state
│   ├── pin_service.dart             # Constant-time PIN verification & validation
│   ├── vault_storage_service.dart   # Encrypted index, streaming import/export & .nomedia isolation
│   └── auto_lock_service.dart       # Lifecycle lock state + re-entrant dialog suppression
├── screens/                         # Converter, Vault (3 tabs), Settings, Media/App Pickers, Photo/Video Viewers
└── widgets/                         # HiddenAppsTab, VaultMediaTile, VaultItemActionsSheet
```

### 🛠️ Build & Run from Source

**Prerequisites:** Flutter `3.x` (stable), Android SDK (`compileSdk 36`, `minSdk 24`, `targetSdk 35`), JDK `17`.

```bash
# 1. Install dependencies
flutter pub get

# 2. Run static analysis & automated tests
flutter analyze
flutter test

# 3. Build a debug APK
flutter build apk --debug
```

**Building a signed release APK:**
1. Generate a keystore (never commit `.jks` or `key.properties`):
   ```bash
   keytool -genkey -v -keystore android/app/kurs-release-key.jks -keyalg RSA -keysize 2048 -validity 10000 -alias kurs-release
   ```
2. Copy [`android/key.properties.example`](android/key.properties.example) to `android/key.properties` and update your passwords.
3. Build:
   ```bash
   flutter build apk --release
   ```

---

## 🇮🇩 Bahasa Indonesia

### ✨ Fitur Utama

- **Konverter Kurs Asli & Live (Tampilan Depan)**
  - Mengambil kurs mata uang secara langsung via HTTPS (`open.er-api.com` dengan cadangan otomatis `api.frankfurter.app` / ECB) untuk 12 mata uang (`USD`, `IDR`, `EUR`, `SGD`, `GBP`, `JPY`, `AUD`, `MYR`, `CNY`, `KRW`, `THB`, `SAR`).
  - Dilengkapi cache JSON lokal dan fallback kurs offline otomatis, indikator status (`Kurs Live` / `Kurs Tersimpan` / `Kurs Offline`), waktu pembaruan terakhir, serta tarik-untuk-segarkan (*pull-to-refresh*).
  - Tidak ada petunjuk brankas atau PIN sama sekali di layar utama.
- **Pintu Masuk PIN Rahasia & Kunci Otomatis**
  - PIN default: `123456` (ketik di kolom nominal lalu tekan **Konversi** — ubah kapan saja di Pengaturan Brankas).
  - Angka selain PIN akan dihitung normal sebagai konversi mata uang tanpa pesan error.
  - Otomatis mengunci dan kembali ke layar Kurs Converter saat aplikasi keluar/berpindah (*background* / *Recent Apps*).
  - Perlindungan `FLAG_SECURE` mencegah *screenshot*, rekaman layar, dan mengosongkan pratinjau di *Recent Apps*.
- **Beranda Brankas ala Samsung Secure Folder**
  - Setelah memasukkan PIN rahasia, aplikasi membuka **Beranda Brankas** bergaya 2×2 berisi 4 modul terenkripsi lengkap: **Galeri**, **Dokumen**, **Folder**, dan **Aplikasi**.
- **Galeri Foto & Video Terenkripsi (Tab `Pribadi`, `Other`, `Semua Media` + Album Kustom)**
  - Enkripsi **AES-256-CTR** dengan kunci master 256-bit acak di Android Keystore (`flutter_secure_storage`) dan IV 128-bit unik untuk setiap file.
  - Indeks terenkripsi (`vault/index.dat`) dan isolasi `.nomedia` di penyimpanan privat aplikasi (`allowBackup="false"`).
  - **Tanpa cache plaintext di disk:** foto didekripsi langsung di RAM (*pinch-to-zoom* dengan `PhotoViewGallery`) dan video diputar langsung via server lokal `127.0.0.1` dengan dukungan HTTP Range `206` (*seek* lancar).
  - Menu **`+` terpadu** (Impor Foto/Video, Backup Album Galeri 1-ketuk, Buat Album Brankas), **Pilih Semua / Batal Pilih**, **Biarkan layar tetap menyala** (`FLAG_KEEP_SCREEN_ON`) & **Hentikan** aman, **Deteksi File Duplikat**, **Filter & Urutkan** (Tanggal Terbaru/Terlama, Ukuran, Jenis File, Nama), serta kembalikan file ke `Pictures/Restored` atau `Movies/Restored`.
- **Brankas Dokumen Terenkripsi (`Dokumen`)**
  - Enkripsi file PDF, Word (DOC/DOCX), Excel (XLS/XLSX), PowerPoint (PPT/PPTX), TXT, ZIP, dll. ke `vault/documents/`.
  - Filter format (`Semua`, `PDF`, `DOC`, `XLS`, `PPT`, `Lainnya`), urutkan menurut tanggal/ukuran/jenis file/nama, pencarian, deteksi duplikat, **pratinjau PDF & teks bawaan di dalam aplikasi**, serta kembalikan ke `Documents/Restored`.
- **Brankas Folder Privat (`Folder`)**
  - **Sembunyikan folder langsung dari HP** via Android SAF: mengenkripsi seluruh isi folder secara rekursif (lengkap dengan `Keep Screen Awake` & deteksi duplikat) serta opsi 1-ketuk menghapus folder asli dari File Manager HP.
  - Buat folder privat baru, filter & urutkan file di dalam folder, dan kembalikan file satuan atau seluruh folder ke `Documents/Restored/<NamaFolder>`.
- **Menu Aplikasi Tersembunyi & Panduan Khusus di Dalam Aplikasi (`Aplikasi`)**
  - Dilengkapi halaman **Panduan & Cara Pakai** tersendiri di dalam aplikasi (perbandingan Mode Standar/OEM vs Device Owner ADB tanpa root, peringatan keamanan 2FA, tombol salin perintah ADB, dan panduan uninstall aman).
  - Daftar dan ikon aplikasi tersimpan terenkripsi di `vault/hidden_apps.dat`.
  - **Mode Standar (Tanpa Root, Langsung Pakai):** Menyimpan daftar aplikasi privat, membuka aplikasi langsung dari brankas, dan pintasan ke pengaturan Sembunyikan Aplikasi bawaan HP.
  - **Mode Sembunyi Penuh (Device Owner via 1 Perintah ADB — Tanpa Root):** Menggunakan API resmi Android `DevicePolicyManager.setApplicationHidden` (`VaultDeviceAdminReceiver`) agar aplikasi pilihan (seperti m-banking atau e-wallet) **benar-benar hilang dari Home Screen & App Drawer tanpa perlu root** sehingga deteksi root aplikasi perbankan tetap aman! Saat dibuka dari brankas, aplikasi sementara ditampilkan lalu otomatis disembunyikan kembali saat Anda kembali ke Kurs Converter.
- **Dukungan 2 Bahasa (Bahasa Indonesia & English)**
  - Tombol ganti bahasa instan `ID` / `EN` di AppBar layar utama maupun di Pengaturan Brankas, tersimpan otomatis.

### 📱 Cara Mengaktifkan Sembunyi Penuh (Device Owner — Tanpa Root)

Secara default, aturan keamanan Android tidak mengizinkan aplikasi biasa menyembunyikan ikon aplikasi lain di Home Screen. Untuk mengaktifkan penyembunyian tingkat sistem tanpa root:

1. Pasang aplikasi di HP Android dan aktifkan **USB Debugging** di **Opsi Pengembang**.
2. Hapus sementara akun di **Pengaturan HP → Akun** (Google, Samsung, Mi, dll. — syarat resmi Android sekali saja saat aktivasi Device Owner; akun bisa langsung login kembali setelahnya).
3. Hubungkan HP ke komputer lalu jalankan:
   ```bash
   adb shell dpm set-device-owner com.kursconverter.app/.VaultDeviceAdminReceiver
   ```
4. Buka kembali tab **Aplikasi** di dalam brankas — status otomatis berubah menjadi **Mode Sembunyi Penuh Aktif (Device Owner)**.

Untuk menonaktifkan Device Owner (pastikan semua aplikasi sudah ditampilkan kembali terlebih dahulu):
```bash
adb shell dpm remove-active-admin com.kursconverter.app/.VaultDeviceAdminReceiver
```

---

## ⚠️ Security & Privacy Notice / Catatan Keamanan

- All encryption keys and vault files remain **100% on-device**; no personal media or hidden-app lists are ever uploaded anywhere.
- The only external network requests are anonymous HTTPS currency exchange-rate lookups (`open.er-api.com` / `api.frankfurter.app`).
- Because `allowBackup="false"` is enforced for privacy, uninstalling the app permanently removes encrypted vault files stored inside private app storage. Always restore important media and unhide any Device-Owner-hidden apps before uninstalling.

## 📄 License

Released under the [MIT License](LICENSE).
