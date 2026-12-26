# Spesifikasi Proyek: Aplikasi Secure Gallery Vault (Kamuflase Konversi Mata Uang)

## 1. Ringkasan Proyek
- **Nama Aplikasi (Publik):** Kurs Converter
- **Platform Target:** Android (`.apk`)
- **Framework:** Flutter (Dart)
- **Tujuan Utama:** Menyimpan foto dan video sensitif (pribadi & dokumen kantor) secara terenkripsi/tersembunyi di penyimpanan internal aplikasi, dengan tampilan antarmuka depan yang disamarkan sepenuhnya sebagai aplikasi konversi mata uang sederhana.

---

## 2. Arsitektur Keamanan & Kamuflase

### A. Tampilan Depan (Mode Kamuflase)
- **Identitas Aplikasi:** Nama `Kurs Converter`, ikon bertema finansial/mata uang, dengan skema warna biru profesional (`#1565C0`) dan putih bersih.
- **Fungsionalitas Palsu (Decoy):**
  - Input field untuk memasukkan nominal angka (`TextField` tipe numerik).
  - Dropdown pemilihan mata uang sederhana (misal: `USD` ke `IDR`, `EUR` ke `IDR`, `SGD` ke `IDR`) menggunakan nilai tukar (*rate*) statis lokal (contoh: `1 USD = 16.000 IDR`) agar tetap terlihat berfungsi normal jika dibuka oleh orang lain.
  - Tombol utama bertuliskan **"Konversi"** yang menampilkan hasil perhitungan di kartu hasil di bawahnya.
- **Mekanisme Pintu Rahasia (Trigger):**
  - Default PIN rahasia: `123456` (disimpan secara aman menggunakan `flutter_secure_storage`).
  - **Logika Eksekusi:** Ketika pengguna mengetikkan kombinasi PIN rahasia pada kolom input nominal lalu menekan tombol **"Konversi"**, aplikasi **tidak** menampilkan hasil kurs, melainkan langsung menavigasi (`Navigator.pushReplacement`) ke halaman **Brankas Galeri**.
  - Jika angka yang dimasukkan bukan PIN rahasia, jalankan fungsi kalkulasi kurs palsu seperti biasa tanpa pesan error apa pun.

### B. Proteksi Sistem Android
- **Anti-Intip & Anti-Screenshot (`FLAG_SECURE`):** Wajib diaktifkan di level Native Android (`MainActivity.kt` / `MainActivity.java` dengan `window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)`). Layar harus otomatis menjadi hitam/blank saat aplikasi berada di menu *Recent Apps* dan memblokir tangkapan layar (*screenshot*) maupun perekaman layar.
- **Auto-Lock (Kunci Otomatis):** Menggunakan `WidgetsBindingObserver` untuk mendeteksi siklus hidup aplikasi (`AppLifecycleState.paused` atau `inactive`). Begitu pengguna menekan tombol *Home*, berpindah aplikasi, atau mematikan layar HP, sesi brankas langsung ditutup dan dikembalikan ke layar **Kurs Converter**.

---

## 3. Fitur Utama di Dalam Brankas Galeri

### A. Struktur Kategori (Album)
Brankas hanya memiliki **2 tab/kategori utama** di bagian atas (`TabBar`) atau bawah (`BottomNavigationBar`):
1. **Pribadi** (Untuk foto dan video personal)
2. **Other** (Untuk foto/video dokumen perusahaan atau kategori lain)

### B. Manajemen File & Penyimpanan Lokal
- **Import Media:**
  - Tombol aksi melayang (`FloatingActionButton` bertanda `+`) di masing-masing tab untuk memilih foto atau video dari galeri publik HP (mendukung pemilihan banyak file sekaligus / *multi-select*).
  - **Alur Pemindahan:**
    1. Salin file ke direktori internal privat aplikasi (`getApplicationDocumentsDirectory()`) dalam sub-folder terpisah (`vault/pribadi/` dan `vault/other/`).
    2. Ubah ekstensi/nama file menjadi format acak/terenkripsi (misal `.dat` atau enkripsi byte AES) serta buat file `.nomedia` di dalam direktori tersebut agar tidak pernah terindeks oleh aplikasi Galeri bawaan Xiaomi/MIUI/HyperOS maupun Google Photos.
    3. Setelah file berhasil disalin ke brankas, munculkan dialog konfirmasi atau otomatis hapus file aslinya dari galeri publik HP (dengan penanganan izin penyimpanan Android 11–15 / `MANAGE_EXTERNAL_STORAGE` atau `MediaStore` delete request).
- **Penampil & Pemutar Internal (In-App Viewer):**
  - **Foto:** Tampilan layar penuh (*fullscreen*) dengan fitur *pinch-to-zoom*.
  - **Video:** Pemutar video internal menggunakan package `video_player` / `chewie` lengkap dengan kontrol *play/pause*, *seekbar*, dan *mute*. **Dilarang keras** membuka file menggunakan aplikasi pemutar video eksternal agar tidak meninggalkan *cache* di luar brankas.
- **Aksi Pada Item Media:**
  - **Kembalikan ke Galeri (Export):** Mendekripsi/mengembalikan file ke folder publik `Pictures/Restored` atau `Movies/Restored` dan memicu *media scanner* agar muncul kembali di galeri utama.
  - **Pindahkan Kategori:** Memindahkan item dari tab *Pribadi* ke *Other* atau sebaliknya.
  - **Hapus Permanen:** Menghapus file secara permanen dari penyimpanan internal brankas.

### C. Pengaturan Brankas
- Ikon roda gigi (*Settings*) di pojok kanan atas halaman brankas untuk:
  - **Ubah PIN Rahasia:** Memasukkan PIN lama, PIN baru (minimal 4–8 digit angka), dan konfirmasi PIN baru.
  - **Info Penyimpanan:** Menampilkan total ukuran file yang tersimpan di dalam brankas.

---

## 4. Rekomendasi Dependencies (`pubspec.yaml`)
Gunakan package Flutter yang stabil dan kompatibel dengan SDK terbaru:
- `path_provider` (Akses direktori internal privat aplikasi)
- `flutter_secure_storage` (Menyimpan PIN rahasia secara terenkripsi)
- `image_picker` atau `file_picker` (Memilih foto dan video dari galeri)
- `photo_manager` (Untuk membaca dan menghapus file asli dari MediaStore Android dengan rapi)
- `video_player` & `chewie` (Pemutar video internal)
- `photo_view` (Penampil foto dengan fitur zoom)
- `encrypt` (Opsional: untuk enkripsi byte file AES-256)

---

## 5. Instruksi Eksekusi untuk AI (Antigravity)
1. Buat proyek Flutter baru atau inisialisasi struktur folder bersih di direktori kerja saat ini (`lib/screens/`, `lib/services/`, `lib/models/`, `lib/widgets/`).
2. Konfigurasikan `android/app/src/main/AndroidManifest.xml` untuk izin akses media (`READ_MEDIA_IMAGES`, `READ_MEDIA_VIDEO`, `READ_EXTERNAL_STORAGE`, `WRITE_EXTERNAL_STORAGE`) dan ubah label aplikasi menjadi `Kurs Converter`.
3. Tambahkan `FLAG_SECURE` di `MainActivity.kt`.
4. Implementasikan seluruh kode UI dan logika penyimpanan internal sesuai spesifikasi di atas tanpa menggunakan *placeholder* atau fungsi kosong.
5. Pastikan aplikasi siap di-*compile* menjadi APK rilis menggunakan perintah `flutter build apk --release`.
