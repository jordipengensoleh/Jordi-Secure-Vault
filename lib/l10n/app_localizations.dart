import 'package:material_ui/material_ui.dart';

import '../models/currency_models.dart';
import '../models/vault_item.dart';
import '../services/exchange_rate_service.dart';
import '../services/locale_service.dart';
import '../services/pin_service.dart';

class AppLocalizationsScope extends InheritedNotifier<LocaleService> {
  const AppLocalizationsScope({
    super.key,
    required LocaleService localeService,
    required super.child,
  }) : super(notifier: localeService);

  static LocaleService? maybeLocaleServiceOf(BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<AppLocalizationsScope>()
        ?.notifier;
  }

  static AppStrings of(BuildContext context) {
    final service = maybeLocaleServiceOf(context);
    return AppStrings(service?.language ?? AppLanguage.id);
  }
}

extension AppLocalizationsContext on BuildContext {
  AppStrings get s => AppLocalizationsScope.of(this);
  LocaleService? get localeService =>
      AppLocalizationsScope.maybeLocaleServiceOf(this);
}

class AppStrings {
  final AppLanguage language;

  const AppStrings(this.language);

  bool get isId => language == AppLanguage.id;
  bool get isEn => language == AppLanguage.en;

  // ---------------------------------------------------------------------------
  // Common
  // ---------------------------------------------------------------------------
  String get appName => 'Kurs Converter';
  String get cancel => isId ? 'Batal' : 'Cancel';
  String get close => isId ? 'Tutup' : 'Close';
  String get retry => isId ? 'Coba Lagi' : 'Retry';
  String get copy => isId ? 'Salin' : 'Copy';
  String get copiedToClipboard =>
      isId ? 'Disalin ke papan klip.' : 'Copied to clipboard.';
  String get switchLanguageTooltip => isId
      ? 'Ganti bahasa ke English'
      : 'Switch language to Bahasa Indonesia';
  String get backTooltip => isId ? 'Kembali' : 'Back';
  String get reloadButton => isId ? 'Muat Ulang' : 'Reload';
  String get resetButton => 'Reset';
  String get toIdrBadge => isId ? 'Ke IDR' : 'To IDR';
  String get storageTotalUsageLabel =>
      isId ? 'Total Penggunaan Brankas' : 'Total Vault Usage';
  String get categoryDistributionLabel =>
      isId ? 'Distribusi Kategori' : 'Category Breakdown';
  String get selectAllTooltip => isId ? 'Pilih Semua' : 'Select All';
  String get selectMultipleAction =>
      isId ? 'Pilih Beberapa' : 'Select Multiple';
  String get selectMultipleSubtitle => isId
      ? 'Tandai banyak item untuk aksi massal'
      : 'Mark multiple items for batch actions';
  String selectedCountTitle(int count) =>
      isId ? '$count dipilih' : '$count selected';
  String selectedFilesTitle(int count) => isId
      ? (count == 0 ? 'Pilih foto atau video' : '$count file dipilih')
      : (count == 0 ? 'Select photos or videos' : '$count files selected');
  String willEncryptToTab(VaultCategory category) => isId
      ? 'Akan dienkripsi ke tab ${categoryLabel(category)}'
      : 'Will be encrypted into ${categoryLabel(category)} tab';
  String get recentAlbumLabel => isId ? 'Terbaru' : 'Recent';
  String get filterAll => isId ? 'Semua' : 'All';
  String get filterPhotos => isId ? 'Foto' : 'Photos';
  String get filterVideos => isId ? 'Video' : 'Videos';
  String get noMediaInAlbum => isId
      ? 'Tidak ada foto atau video ditemukan di album ini.'
      : 'No photos or videos found in this album.';
  String get permissionDialogTitle =>
      isId ? 'Izin Galeri Diperlukan' : 'Gallery Permission Required';
  String get permissionDialogBody => isId
      ? 'Aplikasi memerlukan izin akses foto dan video untuk mengimpor media ke dalam brankas. Silakan aktifkan izin galeri di Pengaturan aplikasi.\n\nCatatan: Membuka pengaturan sistem dapat mengunci brankas secara otomatis.'
      : 'This app needs photo and video access to import media into the vault. Please enable gallery permissions in app settings.\n\nNote: Opening system settings may automatically lock the vault.';
  String get openSettingsButton =>
      isId ? 'Buka Pengaturan' : 'Open Settings';
  String get importingMediaTitle =>
      isId ? 'Mengimpor Media' : 'Importing Media';
  String encryptingProgressDetail(int done, int total) => isId
      ? 'Mengenkripsi & menyimpan $done/$total file...'
      : 'Encrypting & saving $done/$total files...';
  String get noFilesImported => isId
      ? 'Tidak ada file yang berhasil diimpor.'
      : 'No files were imported.';
  String importedWithFailures(
    int imported,
    VaultCategory category,
    int failed,
  ) =>
      isId
          ? '$imported file disimpan ke ${categoryLabel(category)} ($failed gagal).'
          : '$imported files saved to ${categoryLabel(category)} ($failed failed).';
  String importedToCategory(int imported, VaultCategory category) => isId
      ? '$imported file berhasil dienkripsi ke ${categoryLabel(category)}.'
      : '$imported files encrypted into ${categoryLabel(category)}.';
  String get originalsDeletedSuccess => isId
      ? 'File asli berhasil dihapus dari galeri publik.'
      : 'Original files removed from public gallery.';
  String get originalsDeleteCancelled => isId
      ? 'Penghapusan file asli dibatalkan atau ditolak oleh sistem.'
      : 'Original file deletion was cancelled or denied by the system.';
  String deleteOriginalsError(Object error) => isId
      ? 'Gagal menghapus file asli: $error'
      : 'Failed to delete original files: $error';
  String deleteMultiplePermanentBody(int count) => isId
      ? '$count file terpilih akan dihapus secara permanen dari brankas dan tidak dapat dipulihkan.'
      : '$count selected files will be permanently deleted from the vault and cannot be recovered.';
  String batchExportedResult(int success, int total, String dest) => isId
      ? '$success/$total file dikembalikan ke $dest'
      : '$success/$total files restored to $dest';
  String batchMovedResult(int success, int total, VaultCategory target) => isId
      ? '$success/$total file dipindahkan ke ${categoryLabel(target)}'
      : '$success/$total files moved to ${categoryLabel(target)}';
  String batchDeletedResult(int success, int total) => isId
      ? '$success/$total file dihapus permanen'
      : '$success/$total files permanently deleted';
  String get noPhotosToDisplay =>
      isId ? 'Tidak ada foto untuk ditampilkan' : 'No photos to display';
  String get failedToDisplayImage =>
      isId ? 'Gagal menampilkan gambar' : 'Failed to display image';
  String get videoOptionsTooltip => isId ? 'Opsi Video' : 'Video Options';
  String get leaveInGalleryButton =>
      isId ? 'Biarkan di Galeri' : 'Keep in Gallery';
  String get deleteOriginalDialogTitle => isId
      ? 'Hapus file asli dari galeri publik?'
      : 'Delete original files from public gallery?';
  String deleteOriginalDialogBody(int count) => isId
      ? '$count file sudah berhasil dienkripsi dan disimpan aman di dalam brankas. Hapus file aslinya dari galeri publik agar tidak lagi terlihat di galeri perangkat?'
      : '$count files have been encrypted and saved securely inside the vault. Delete the originals from the public gallery so they are no longer visible there?';
  String galleryPermissionError(Object error) => isId
      ? 'Gagal meminta izin galeri: $error'
      : 'Failed to request gallery permission: $error';
  String loadAlbumsError(Object error) => isId
      ? 'Gagal memuat daftar album galeri: $error'
      : 'Failed to load gallery albums: $error';
  String loadMediaError(Object error) => isId
      ? 'Gagal memuat media galeri: $error'
      : 'Failed to load gallery media: $error';
  String vaultLoadError(Object error) => isId
      ? 'Gagal memuat isi brankas: $error'
      : 'Failed to load vault contents: $error';
  String photoDecryptError(Object error) => isId
      ? 'Gagal mendekripsi foto: $error'
      : 'Failed to decrypt photo: $error';
  String videoPlayError(Object error) => isId
      ? 'Gagal memutar video: $error'
      : 'Failed to play video: $error';

  // ---------------------------------------------------------------------------
  // Decoy Converter Screen (ZERO vault / PIN terminology!)
  // ---------------------------------------------------------------------------
  String get converterHeaderTitle =>
      isId ? 'Konverter Mata Uang' : 'Currency Converter';
  String get converterHeaderSubtitle => isId
      ? 'Kurs langsung dengan dukungan mode offline'
      : 'Live exchange rates with offline fallback';
  String get amountInputLabel =>
      isId ? 'Masukkan nominal' : 'Enter amount';
  String get clearAmountTooltip => isId ? 'Hapus nominal' : 'Clear amount';
  String get fromCurrencyLabel => isId ? 'Dari' : 'From';
  String get toCurrencyLabel => isId ? 'Ke' : 'To';
  String get swapCurrenciesTooltip =>
      isId ? 'Tukar mata uang' : 'Swap currencies';
  String get convertButton => isId ? 'Konversi' : 'Convert';
  String get conversionResultLabel =>
      isId ? 'Hasil Konversi' : 'Conversion Result';
  String get popularRatesTitle =>
      isId ? 'Referensi Kurs Populer' : 'Popular Exchange Rates';
  String get refreshRatesTooltip =>
      isId ? 'Perbarui kurs terbaru' : 'Refresh live rates';
  String get updatingRatesLabel =>
      isId ? 'Memperbarui kurs...' : 'Updating rates...';
  String get liveRateBadge => isId ? 'Kurs Live' : 'Live Rates';
  String get cachedRateBadge => isId ? 'Kurs Tersimpan' : 'Cached Rates';
  String get offlineRateBadge => isId ? 'Kurs Offline' : 'Offline Rates';
  String get ratesUpdatedSuccess =>
      isId ? 'Kurs terbaru berhasil diperbarui.' : 'Exchange rates updated.';
  String get ratesUpdateFailed => isId
      ? 'Gagal mengambil kurs online. Menggunakan kurs terakhir yang tersedia.'
      : 'Could not reach live rates. Using the latest available rates.';
  String get invalidAmountHint => isId
      ? 'Masukkan angka nominal yang valid untuk dikonversi.'
      : 'Enter a valid numeric amount to convert.';

  String rateSourceLabel(ExchangeRateSource source) {
    switch (source) {
      case ExchangeRateSource.live:
        return liveRateBadge;
      case ExchangeRateSource.cached:
        return cachedRateBadge;
      case ExchangeRateSource.fallback:
        return offlineRateBadge;
    }
  }

  String lastUpdatedLabel(DateTime? utcTime, String? providerName) {
    if (utcTime == null) {
      return isId
          ? 'Tarik ke bawah untuk memuat kurs online'
          : 'Pull down to fetch live online rates';
    }
    final local = utcTime.toLocal();
    final day = local.day.toString().padLeft(2, '0');
    final month = local.month.toString().padLeft(2, '0');
    final year = local.year.toString();
    final hour = local.hour.toString().padLeft(2, '0');
    final minute = local.minute.toString().padLeft(2, '0');
    final stamp = '$day/$month/$year $hour:$minute';
    final sourceSuffix =
        providerName != null && providerName.isNotEmpty ? ' • $providerName' : '';
    return isId ? 'Diperbarui $stamp$sourceSuffix' : 'Updated $stamp$sourceSuffix';
  }

  String currencyName(CurrencyInfo info) => info.localizedName(language);

  // ---------------------------------------------------------------------------
  // Settings Screen
  // ---------------------------------------------------------------------------
  String get settingsTitle =>
      isId ? 'Pengaturan Brankas' : 'Vault Settings';
  String get languageCardTitle =>
      isId ? 'Bahasa Aplikasi' : 'App Language';
  String get languageCardSubtitle => isId
      ? 'Pilih bahasa tampilan untuk seluruh layar aplikasi.'
      : 'Choose the display language for all screens.';
  String get storageInfoTitle =>
      isId ? 'Info Penyimpanan' : 'Storage Info';
  String get refreshStorageTooltip =>
      isId ? 'Perbarui info penyimpanan' : 'Refresh storage info';
  String get totalSizeLabel => isId ? 'Total Ukuran' : 'Total Size';
  String get totalFilesLabel => isId ? 'Total File' : 'Total Files';
  String get photosLabel => isId ? 'Foto' : 'Photos';
  String get videosLabel => isId ? 'Video' : 'Videos';
  String get noEncryptedFilesYet => isId
      ? 'Belum ada file terenkripsi di brankas.'
      : 'No encrypted files in the vault yet.';
  String get failedToLoadStorage => isId
      ? 'Gagal memuat info penyimpanan.'
      : 'Failed to load storage info.';

  String categoryFileCount(VaultCategory category, int count) {
    final label = categoryLabel(category);
    if (isId) {
      return '$label ($count file)';
    }
    final noun = count == 1 ? 'file' : 'files';
    return '$label ($count $noun)';
  }

  String get changePinTitle =>
      isId ? 'Ubah PIN Rahasia' : 'Change Secret PIN';
  String get changePinSubtitle => isId
      ? 'Gunakan kombinasi 4–8 digit angka untuk membuka brankas dari layar Kurs Converter.'
      : 'Use a 4–8 digit numeric PIN to unlock the vault from the Kurs Converter screen.';
  String get oldPinLabel => isId ? 'PIN Lama' : 'Current PIN';
  String get newPinLabel => isId ? 'PIN Baru (4–8 digit)' : 'New PIN (4–8 digits)';
  String get confirmNewPinLabel =>
      isId ? 'Konfirmasi PIN Baru' : 'Confirm New PIN';
  String get showHidePinTooltip =>
      isId ? 'Tampilkan/sembunyikan PIN' : 'Show/hide PIN';
  String get saveNewPinButton =>
      isId ? 'Simpan PIN Baru' : 'Save New PIN';
  String get savingLabel => isId ? 'Menyimpan...' : 'Saving...';
  String get oldPinRequiredError =>
      isId ? 'PIN lama wajib diisi.' : 'Current PIN is required.';
  String get pinUpdatedSuccess => isId
      ? 'PIN rahasia berhasil diperbarui.'
      : 'Secret PIN updated successfully.';
  String get pinUpdateFailed => isId
      ? 'Gagal menyimpan PIN baru. Silakan coba lagi.'
      : 'Failed to save the new PIN. Please try again.';

  String pinErrorMessage(PinValidationResult result) {
    switch (result.errorCode) {
      case PinValidationErrorCode.wrongOldPin:
        return isId ? 'PIN lama tidak sesuai.' : 'Current PIN is incorrect.';
      case PinValidationErrorCode.emptyNewPin:
        return isId
            ? 'PIN baru tidak boleh kosong.'
            : 'New PIN cannot be empty.';
      case PinValidationErrorCode.nonNumeric:
        return isId
            ? 'PIN hanya boleh berisi angka (0-9).'
            : 'PIN must contain digits only (0-9).';
      case PinValidationErrorCode.invalidLength:
        return isId
            ? 'PIN harus terdiri dari 4 hingga 8 digit angka.'
            : 'PIN must be between 4 and 8 digits long.';
      case PinValidationErrorCode.mismatch:
        return isId
            ? 'Konfirmasi PIN baru tidak cocok.'
            : 'New PIN confirmation does not match.';
      case null:
        return result.errorMessage ??
            (isId ? 'PIN tidak valid.' : 'Invalid PIN.');
    }
  }

  // ---------------------------------------------------------------------------
  // Vault Screen & Media Tabs
  // ---------------------------------------------------------------------------
  String get vaultTitle => isId ? 'Brankas Galeri' : 'Private Vault';
  String get tabPribadi => isId ? 'Pribadi' : 'Personal';
  String get tabOther => 'Other';
  String get tabHiddenApps => isId ? 'Aplikasi' : 'Hidden Apps';
  String get settingsTooltip => isId ? 'Pengaturan' : 'Settings';
  String get quickLockTooltip => isId ? 'Kunci Brankas' : 'Lock Vault';
  String get importMediaTooltip =>
      isId ? 'Impor foto atau video' : 'Import photos or videos';
  String get addHiddenAppTooltip =>
      isId ? 'Tambah aplikasi tersembunyi' : 'Add hidden apps';

  String categoryLabel(VaultCategory category) {
    switch (category) {
      case VaultCategory.pribadi:
        return tabPribadi;
      case VaultCategory.other:
        return tabOther;
    }
  }

  String vaultEmptyPrompt(VaultCategory category) {
    final label = categoryLabel(category);
    return isId
        ? 'Belum ada foto atau video di tab $label. Ketuk tombol + untuk mengimpor.'
        : 'No photos or videos in $label yet. Tap the + button to import.';
  }

  String get vaultLoadFailed => isId
      ? 'Gagal memuat isi brankas.'
      : 'Failed to load vault items.';
  String get galleryPermissionDenied => isId
      ? 'Izin galeri ditolak. Aktifkan izin foto/video di Pengaturan untuk mengimpor.'
      : 'Gallery permission denied. Enable photo/video permission in Settings to import.';
  String get openSettingsAction => isId ? 'Pengaturan' : 'Settings';

  String importingProgressTitle(int processed, int total) => isId
      ? 'Mengimpor $processed dari $total item...'
      : 'Importing $processed of $total items...';
  String get encryptingAndSavingHint => isId
      ? 'Mengenkripsi file dan menyimpan ke brankas...'
      : 'Encrypting files and saving to the vault...';

  String deleteOriginalTitle(int count) => isId
      ? 'Hapus $count file asli dari galeri?'
      : 'Delete $count original files from gallery?';
  String deleteOriginalBody(int count) => isId
      ? '$count item telah berhasil dienkripsi dan disimpan di brankas. Apakah Anda ingin menghapus file aslinya dari galeri perangkat?'
      : '$count items have been encrypted and saved in the vault. Would you like to remove the originals from your device gallery?';
  String get keepOriginalsButton => isId ? 'Simpan Asli' : 'Keep Originals';
  String get deleteOriginalsButton => isId ? 'Hapus Asli' : 'Delete Originals';

  String importedAndDeletedOriginals(int imported, int deleted) => isId
      ? '$imported item diimpor & $deleted file asli dihapus dari galeri.'
      : '$imported items imported & $deleted originals removed from gallery.';
  String importedOriginalsKept(int imported) => isId
      ? '$imported item diimpor ke brankas. File asli tetap ada di galeri.'
      : '$imported items imported to the vault. Originals remain in gallery.';
  String importedCountMessage(int imported) => isId
      ? '$imported item berhasil diimpor ke brankas.'
      : '$imported items imported to the vault.';
  String get importFailedMessage => isId
      ? 'Gagal mengimpor media terpilih ke brankas.'
      : 'Failed to import the selected media into the vault.';
  String importErrorDetail(Object error) => isId
      ? 'Gagal mengimpor media: $error'
      : 'Failed to import media: $error';

  String movedToCategory(VaultCategory target) => isId
      ? 'Dipindahkan ke ${categoryLabel(target)}.'
      : 'Moved to ${categoryLabel(target)}.';
  String moveFailed(Object error) => isId
      ? 'Gagal memindahkan item: $error'
      : 'Failed to move item: $error';

  String get exportingToGallery => isId
      ? 'Mengembalikan file ke galeri...'
      : 'Restoring file to gallery...';
  String exportedToFolder(String folder) => isId
      ? 'File berhasil dikembalikan ke galeri ($folder).'
      : 'File restored to gallery ($folder).';
  String exportFailed(Object error) => isId
      ? 'Gagal mengembalikan file: $error'
      : 'Failed to restore file: $error';

  String get deletePermanentTitle =>
      isId ? 'Hapus Permanen?' : 'Delete Permanently?';
  String deletePermanentBody(String name) => isId
      ? 'Item "$name" akan dihapus secara permanen dari brankas dan tidak dapat dipulihkan.'
      : 'Item "$name" will be permanently deleted from the vault and cannot be recovered.';
  String get deletePermanentButton =>
      isId ? 'Hapus Permanen' : 'Delete Permanently';
  String get itemDeletedPermanently => isId
      ? 'Item dihapus permanen dari brankas.'
      : 'Item permanently deleted from vault.';
  String deleteFailed(Object error) => isId
      ? 'Gagal menghapus item: $error'
      : 'Failed to delete item: $error';

  // ---------------------------------------------------------------------------
  // Vault Item Actions Sheet & Viewers
  // ---------------------------------------------------------------------------
  String get mediaTypeVideo => 'Video';
  String get mediaTypePhoto => isId ? 'Foto' : 'Photo';
  String get restoreToGalleryAction =>
      isId ? 'Kembalikan ke Galeri' : 'Restore to Gallery';
  String restoreToGallerySubtitle(String folder) => isId
      ? 'Dekripsi dan simpan ke $folder'
      : 'Decrypt and save to $folder';
  String moveToCategoryAction(VaultCategory target) => isId
      ? 'Pindahkan ke ${categoryLabel(target)}'
      : 'Move to ${categoryLabel(target)}';
  String moveToCategorySubtitle(VaultCategory target) => isId
      ? 'Pindahkan item ke tab ${categoryLabel(target)}'
      : 'Move item to the ${categoryLabel(target)} tab';
  String get deletePermanentSubtitle => isId
      ? 'Hapus file terenkripsi dari brankas'
      : 'Remove encrypted file from vault';

  String get photoDecryptFailed => isId
      ? 'Gagal mendekripsi foto.'
      : 'Failed to decrypt photo.';
  String get videoStartFailed => isId
      ? 'Gagal memuat pemutar video terenkripsi.'
      : 'Failed to load encrypted video player.';
  String get loadingEncryptedVideo => isId
      ? 'Mempersiapkan streaming video terenkripsi...'
      : 'Preparing encrypted video stream...';
  String get videoRestoreTooltip =>
      isId ? 'Kembalikan ke Galeri' : 'Restore to Gallery';
  String videoMoveTooltip(VaultCategory target) =>
      moveToCategoryAction(target);
  String get videoDeleteTooltip =>
      isId ? 'Hapus Permanen' : 'Delete Permanently';

  // ---------------------------------------------------------------------------
  // Media Picker Screen
  // ---------------------------------------------------------------------------
  String mediaPickerTitle(VaultCategory category, int selectedCount) {
    if (selectedCount > 0) {
      return isId ? '$selectedCount dipilih' : '$selectedCount selected';
    }
    return isId
        ? 'Pilih Media (${categoryLabel(category)})'
        : 'Select Media (${categoryLabel(category)})';
  }

  String get clearSelectionTooltip =>
      isId ? 'Batalkan pilihan' : 'Clear selection';
  String get albumAll => isId ? 'Semua Media' : 'All Media';
  String get noMediaInGallery => isId
      ? 'Tidak ada foto atau video ditemukan di galeri.'
      : 'No photos or videos found in your gallery.';
  String get failedToLoadGallery => isId
      ? 'Gagal memuat galeri perangkat.'
      : 'Failed to load device gallery.';
  String importSelectedButton(int count) =>
      isId ? 'Impor ($count)' : 'Import ($count)';

  // ---------------------------------------------------------------------------
  // Hidden Apps Feature (Vault 3rd Tab & App Picker)
  // ---------------------------------------------------------------------------
  String get hiddenAppsDeviceOwnerActiveTitle => isId
      ? 'Mode Sembunyi Penuh Aktif (Device Owner)'
      : 'Full System Hide Active (Device Owner)';
  String get hiddenAppsDeviceOwnerActiveBody => isId
      ? 'Aplikasi yang disembunyikan di sini benar-benar hilang dari Home Screen & App Drawer tanpa root (aman untuk aplikasi perbankan). Ketuk Buka untuk menjalankan dari brankas.'
      : 'Apps hidden here are truly removed from the Home Screen & App Drawer without root (safe for banking apps). Tap Open to launch directly from the vault.';
  String get hiddenAppsStandardModeTitle => isId
      ? 'Mode Standar (Daftar Privat & Pintasan)'
      : 'Standard Mode (Private List & Shortcuts)';
  String get hiddenAppsStandardModeBody => isId
      ? 'Android tidak mengizinkan aplikasi biasa menyembunyikan ikon aplikasi lain di Home Screen. Anda tetap dapat menyimpan daftar & membuka aplikasi dari sini, gunakan fitur Sembunyikan Aplikasi bawaan HP, atau aktifkan Mode Device Owner via 1 perintah ADB tanpa root.'
      : 'Standard Android apps cannot hide other apps from the Home Screen due to OS security rules. You can keep a private encrypted list & launch apps here, open your phone\'s built-in Hide Apps settings, or enable Device Owner mode with 1 ADB command (no root needed).';
  String get adbSetupGuideButton =>
      isId ? 'Panduan ADB (Tanpa Root)' : 'ADB Setup Guide (No Root)';
  String get oemHideAppsSettingsButton =>
      isId ? 'Buka Pengaturan Sembunyi HP' : 'Open Phone Hide-Apps Settings';
  String get autoRehideOnLockLabel => isId
      ? 'Sembunyikan otomatis saat kembali ke aplikasi'
      : 'Auto re-hide when returning to app';
  String get autoRehideOnLockSubtitle => isId
      ? 'Aplikasi yang dibuka dari brankas akan disembunyikan kembali secara otomatis.'
      : 'Apps launched from the vault are automatically hidden again afterwards.';
  String get hideAllButton =>
      isId ? 'Sembunyikan Semua' : 'Hide All Now';
  String get hiddenAppsEmptyTitle => isId
      ? 'Belum ada aplikasi tersembunyi'
      : 'No hidden apps yet';
  String get hiddenAppsEmptyBody => isId
      ? 'Ketuk tombol + untuk memilih aplikasi (misalnya m-banking atau e-wallet) yang ingin Anda kelola dari brankas ini.'
      : 'Tap the + button to choose apps (such as banking or e-wallet apps) to manage privately inside this vault.';
  String get statusHiddenFromHome =>
      isId ? 'Tersembunyi dari Home Screen' : 'Hidden from Home Screen';
  String get statusVisibleOnHome =>
      isId ? 'Terlihat di Home Screen' : 'Visible on Home Screen';
  String get statusPrivateListOnly =>
      isId ? 'Tersimpan di daftar privat' : 'Saved in private vault list';
  String get launchAppButton => isId ? 'Buka' : 'Open';
  String get hideAppAction => isId ? 'Sembunyikan' : 'Hide';
  String get unhideAppAction => isId ? 'Tampilkan' : 'Unhide';
  String get appInfoAction => isId ? 'Info Aplikasi' : 'App Info';
  String get removeFromVaultAction =>
      isId ? 'Hapus dari Daftar' : 'Remove from Vault';
  String removeHiddenAppConfirmTitle(String appName) => isId
      ? 'Hapus "$appName" dari brankas?'
      : 'Remove "$appName" from vault?';
  String get removeHiddenAppConfirmBody => isId
      ? 'Jika aplikasi sedang disembunyikan di sistem, aplikasi akan ditampilkan kembali ke Home Screen.'
      : 'If the app is currently hidden at system level, it will be restored to your Home Screen.';
  String appHiddenSuccess(String appName) => isId
      ? '$appName disembunyikan dari Home Screen.'
      : '$appName hidden from Home Screen.';
  String appUnhiddenSuccess(String appName) => isId
      ? '$appName ditampilkan kembali di Home Screen.'
      : '$appName restored to Home Screen.';
  String appAddedToListOnly(int count) => isId
      ? '$count aplikasi ditambahkan ke brankas. Aktifkan Device Owner (ADB) atau pengaturan bawaan HP untuk menyembunyikan ikon di Home Screen.'
      : '$count apps added to vault. Enable Device Owner (ADB) or your phone\'s built-in settings to hide icons on the Home Screen.';
  String appHiddenBatchSuccess(int count) => isId
      ? '$count aplikasi berhasil disembunyikan dari Home Screen.'
      : '$count apps hidden from Home Screen.';
  String get appRemovedSuccess => isId
      ? 'Aplikasi dihapus dari daftar brankas.'
      : 'App removed from vault list.';
  String get launchAppFailed => isId
      ? 'Tidak dapat membuka aplikasi ini.'
      : 'Could not launch this app.';
  String get rehidAllSuccess => isId
      ? 'Semua aplikasi di brankas berhasil disembunyikan kembali.'
      : 'All vault apps have been hidden again.';
  String get oemSettingsUnavailable => isId
      ? 'Tidak dapat membuka pengaturan aplikasi perangkat.'
      : 'Could not open device app settings.';

  // App Picker Screen
  String get appPickerTitle =>
      isId ? 'Pilih Aplikasi' : 'Select Apps';
  String appPickerSelectedTitle(int count) =>
      isId ? '$count aplikasi dipilih' : '$count apps selected';
  String get searchAppsHint =>
      isId ? 'Cari nama aplikasi atau paket...' : 'Search app name or package...';
  String get loadingInstalledApps => isId
      ? 'Memuat daftar aplikasi terpasang...'
      : 'Loading installed apps...';
  String get noAppsFound => isId
      ? 'Tidak ada aplikasi yang cocok.'
      : 'No matching apps found.';
  String get alreadyInVaultTag => isId ? 'Di brankas' : 'In vault';
  String addSelectedAppsButton(int count) =>
      isId ? 'Tambahkan ($count)' : 'Add ($count)';

  // ADB Device Owner Guide Dialog
  String get adbGuideTitle => isId
      ? 'Aktifkan Sembunyi Penuh (Tanpa Root)'
      : 'Enable Full System Hide (No Root)';
  String get adbGuideIntro => isId
      ? 'Untuk benar-benar menghilangkan ikon aplikasi (seperti m-banking) dari Home Screen & App Drawer tanpa root (sehingga deteksi root banking tetap aman), aktifkan Kurs Converter sebagai Device Owner lewat PC/ADB:'
      : 'To truly hide app icons (such as banking apps) from the Home Screen & App Drawer without rooting (keeping banking root checks safe), grant Kurs Converter Device Owner via PC/ADB:';
  String get adbGuideSteps => isId
      ? '1. Aktifkan USB Debugging di Opsi Pengembang HP.\n'
        '2. Hapus sementara semua akun di Pengaturan HP (Google/Samsung/Mi) — ini syarat resmi Android untuk set-device-owner. Akun bisa login kembali setelahnya.\n'
        '3. Hubungkan HP ke komputer lalu jalankan perintah berikut:'
      : '1. Enable USB Debugging in Developer Options on your phone.\n'
        '2. Temporarily remove accounts in Android Settings (Google/OEM) — Android requires this once to assign Device Owner. You can sign back in right after.\n'
        '3. Connect via USB and run this command on your computer:';
  String get adbCommandLabel => isId ? 'Perintah Aktifkan:' : 'Enable Command:';
  String get adbRemoveLabel =>
      isId ? 'Perintah Nonaktifkan (opsional):' : 'Remove Command (optional):';
  String get adbGuideNote => isId
      ? 'Catatan: Pastikan semua aplikasi sudah ditampilkan kembali sebelum menonaktifkan Device Owner atau mencopot aplikasi ini.'
      : 'Note: Always unhide all hidden apps before removing Device Owner or uninstalling this app.';

  // ---------------------------------------------------------------------------
  // Vault Albums, Gallery Album Backup, Select All / Deselect All (v1.2.0)
  // ---------------------------------------------------------------------------
  String get albumsSectionTitle => isId ? 'Album Brankas' : 'Vault Albums';
  String get createAlbumButton => isId ? 'Buat Album' : 'New Album';
  String get backupGalleryAlbumButton =>
      isId ? 'Backup Album Galeri' : 'Backup Gallery Album';
  String get createAlbumDialogTitle =>
      isId ? 'Buat Album Baru' : 'Create New Album';
  String get renameAlbumDialogTitle => isId ? 'Ubah Nama Album' : 'Rename Album';
  String get albumNameLabel => isId ? 'Nama Album' : 'Album Name';
  String get albumNameHint =>
      isId ? 'Contoh: Dokumen, Liburan, Keluarga' : 'e.g. Documents, Trips, Family';
  String get albumNameEmptyError =>
      isId ? 'Nama album tidak boleh kosong.' : 'Album name cannot be empty.';
  String get saveButton => isId ? 'Simpan' : 'Save';
  String get createButton => isId ? 'Buat' : 'Create';
  String get renameAction => isId ? 'Ubah Nama' : 'Rename';
  String get deleteAlbumAction => isId ? 'Hapus Album' : 'Delete Album';
  String get deleteAlbumTitle => isId ? 'Hapus Album?' : 'Delete Album?';
  String deleteAlbumBody(String albumName, int count) => isId
      ? 'Album "$albumName" berisi $count item. Pilih apakah hanya menghapus albumnya saja (media tetap aman di brankas) atau ikut menghapus semua medianya permanen.'
      : 'Album "$albumName" contains $count items. Choose whether to delete only the album (keeping media safe in the vault) or permanently delete all media inside it.';
  String get deleteAlbumKeepMediaButton =>
      isId ? 'Hapus Album Saja' : 'Delete Album Only';
  String get deleteAlbumAndMediaButton =>
      isId ? 'Hapus Album & Media' : 'Delete Album & Media';
  String albumCreatedSuccess(String name) =>
      isId ? 'Album "$name" berhasil dibuat.' : 'Album "$name" created.';
  String albumRenamedSuccess(String name) => isId
      ? 'Nama album diubah menjadi "$name".'
      : 'Album renamed to "$name".';
  String get albumDeletedSuccess =>
      isId ? 'Album berhasil dihapus.' : 'Album deleted.';
  String albumItemCount(int count) =>
      isId ? '$count item' : (count == 1 ? '1 item' : '$count items');
  String get albumEmptyPrompt => isId
      ? 'Album ini masih kosong. Ketuk + untuk impor foto/video atau backup langsung dari album galeri.'
      : 'This album is empty. Tap + to import photos/videos or back up a gallery album.';

  // Move to Album
  String get moveToAlbumAction =>
      isId ? 'Pindahkan ke Album' : 'Move to Album';
  String get moveToAlbumSubtitle => isId
      ? 'Kelompokkan item ke dalam album brankas'
      : 'Organize item into a vault album';
  String get chooseAlbumTitle => isId ? 'Pilih Album Tujuan' : 'Choose Target Album';
  String get noAlbumOption =>
      isId ? 'Tanpa Album (Utama Tab)' : 'No Album (Main Tab)';
  String movedToAlbumSuccess(String albumName) => isId
      ? 'Dipindahkan ke album "$albumName".'
      : 'Moved to album "$albumName".';
  String get removedFromAlbumSuccess => isId
      ? 'Dikeluarkan dari album (tetap di tab utama).'
      : 'Removed from album (kept in main tab).';
  String batchMovedToAlbumResult(int success, int total, String albumName) =>
      isId
          ? '$success/$total file dipindahkan ke album "$albumName"'
          : '$success/$total files moved to album "$albumName"';
  String batchRemovedFromAlbumResult(int success, int total) => isId
      ? '$success/$total file dikeluarkan dari album'
      : '$success/$total files removed from album';

  // Media Picker: Select All / Deselect All & Gallery Album Backup
  String get selectAllButton => isId ? 'Pilih Semua' : 'Select All';
  String get deselectAllButton => isId ? 'Batal Pilih' : 'Deselect All';
  String get selectingAllProgress =>
      isId ? 'Memilih semua item di album...' : 'Selecting all items in album...';
  String get pickerModeMedia => isId ? 'Pilih Media' : 'Pick Media';
  String get pickerModeAlbums => isId ? 'Album Galeri' : 'Gallery Albums';
  String get backupAlbumShortButton => isId ? 'Backup' : 'Backup';
  String get browseAlbumTooltip => isId ? 'Lihat isi album' : 'Browse album';
  String get noGalleryAlbumsFound => isId
      ? 'Tidak ada album galeri ditemukan di perangkat.'
      : 'No gallery albums found on this device.';
  String saveAsVaultAlbumOption(String albumName) => isId
      ? 'Simpan ke album brankas "$albumName"'
      : 'Save into vault album "$albumName"';
  String backupAlbumConfirmTitle(String albumName) =>
      isId ? 'Backup Album "$albumName"?' : 'Backup Album "$albumName"?';
  String backupAlbumConfirmBody(String albumName, int count) => isId
      ? 'Seluruh $count foto/video di album galeri "$albumName" akan dienkripsi ke dalam brankas.'
      : 'All $count photos/videos in gallery album "$albumName" will be encrypted into your vault.';
  String get backupAlbumAutoCreateVaultAlbum => isId
      ? 'Buat / gunakan album brankas dengan nama yang sama'
      : 'Create / use a vault album with the same name';
  String get backupNowButton => isId ? 'Backup Sekarang' : 'Backup Now';
  String get preparingAlbumBackup => isId
      ? 'Menyiapkan seluruh media di album...'
      : 'Preparing all media in album...';
  String importedToAlbumSuccess(int count, String albumName) => isId
      ? '$count file berhasil dienkripsi ke album "$albumName".'
      : '$count files encrypted into album "$albumName".';
  String importedToAlbumWithFailures(
    int count,
    String albumName,
    int failed,
  ) =>
      isId
          ? '$count file disimpan ke album "$albumName" ($failed gagal).'
          : '$count files saved to album "$albumName" ($failed failed).';
  String get targetAlbumLockedPrefix => isId ? 'Album:' : 'Album:';

  // ---------------------------------------------------------------------------
  // Commercial Backup Hardening: Keep Screen Awake, Duplicates, Clean FAB (v1.3.0)
  // ---------------------------------------------------------------------------
  String get addToVaultSheetTitle =>
      isId ? 'Tambah ke Brankas' : 'Add to Vault';
  String get fabImportMediaTitle =>
      isId ? 'Impor Foto / Video' : 'Import Photos / Videos';
  String get fabImportMediaSubtitle => isId
      ? 'Pilih media satuan atau Pilih Semua dari galeri'
      : 'Pick individual media or Select All from gallery';
  String get fabBackupAlbumTitle =>
      isId ? 'Backup Album Galeri' : 'Backup Gallery Album';
  String get fabBackupAlbumSubtitle => isId
      ? 'Enkripsi satu album galeri penuh sekaligus'
      : 'Encrypt an entire gallery album in one tap';
  String get fabCreateAlbumTitle =>
      isId ? 'Buat Album Baru' : 'Create New Album';
  String get fabCreateAlbumSubtitle => isId
      ? 'Buat folder khusus untuk merapikan isi brankas'
      : 'Create a custom folder to organize vault items';

  String get keepScreenAwakeLabel =>
      isId ? 'Biarkan layar tetap menyala' : 'Keep screen awake';
  String get keepScreenAwakeSubtitle => isId
      ? 'Cegah layar mati otomatis selama proses backup'
      : 'Prevent screen timeout while backup is running';
  String get stopBackupButton => isId ? 'Hentikan' : 'Stop';
  String get stoppingBackupHint =>
      isId ? 'Menghentikan setelah file saat ini...' : 'Stopping after current file...';
  String backupStoppedSummary(int savedCount, int totalCount) => isId
      ? 'Backup dihentikan. $savedCount dari $totalCount file sudah aman tersimpan di brankas.'
      : 'Backup stopped. $savedCount of $totalCount files were safely saved to the vault.';

  String get checkingDuplicatesMessage => isId
      ? 'Memeriksa potensi file duplikat di brankas...'
      : 'Checking for duplicate files in the vault...';
  String get duplicateWarningTitle =>
      isId ? 'Terdeteksi File Duplikat' : 'Duplicate Files Detected';
  String duplicatePartialBody(int duplicateCount, int newCount) => isId
      ? 'Ditemukan $duplicateCount file yang sudah ada sebelumnya di dalam brankas, dan $newCount file baru yang belum di-backup.\n\nDisarankan lewati file yang sudah ada agar penyimpanan tidak ganda.'
      : 'Found $duplicateCount files that already exist inside the vault, plus $newCount new files not yet backed up.\n\nSkipping existing files is recommended to avoid duplicate storage.';
  String duplicateAllBody(int duplicateCount) => isId
      ? 'Seluruh $duplicateCount file yang dipilih sudah ada sebelumnya di dalam brankas.\n\nAnda dapat melewati semuanya, menghapus file aslinya yang masih tersisa di galeri, atau tetap mengimpor sebagai salinan.'
      : 'All $duplicateCount selected files already exist inside the vault.\n\nYou can skip them, delete the remaining originals from your gallery, or still import copies.';
  String skipExistingImportNewButton(int newCount) => isId
      ? 'Lewati yang Sudah Ada (Impor $newCount Baru)'
      : 'Skip Existing (Import $newCount New)';
  String get skipExistingCloseButton =>
      isId ? 'Lewati Semua' : 'Skip All';
  String importAllAnywayButton(int totalCount) => isId
      ? 'Tetap Impor Semua ($totalCount)'
      : 'Import All Anyway ($totalCount)';
  String deleteAlreadyBackedUpOriginalsButton(int count) => isId
      ? 'Hapus $count File Asli di Galeri'
      : 'Delete $count Originals in Gallery';
  String deleteOriginalWithSkippedBody(
    int newlyImported,
    int skippedExisting,
    int totalToDelete,
  ) =>
      isId
          ? '$newlyImported file baru berhasil dienkripsi dan $skippedExisting file lainnya sudah tersimpan di brankas (total $totalToDelete file aman di brankas).\n\nHapus $totalToDelete file aslinya dari galeri publik agar tidak lagi terlihat di galeri?'
          : '$newlyImported new files were encrypted and $skippedExisting others are already saved in the vault ($totalToDelete files safely backed up).\n\nDelete all $totalToDelete originals from the public gallery?';

  // ---------------------------------------------------------------------------
  // v2.0.0 Vault Home Hub (Samsung Secure Folder style), Universal Filter/Sort,
  // Documents Vault, Private Folders Vault, and Dedicated Hidden Apps Guide
  // ---------------------------------------------------------------------------
  String get vaultHubTitle => isId ? 'Brankas Aman' : 'Secure Vault';
  String get vaultHubSubtitle => isId
      ? 'Semua file dienkripsi AES-256 di penyimpanan privat perangkat'
      : 'All files encrypted with AES-256 in private on-device storage';
  String get vaultHubSummaryTitle =>
      isId ? 'Ringkasan Brankas' : 'Vault Overview';
  String get hubGalleryTitle => isId ? 'Galeri' : 'Gallery';
  String get hubGalleryDesc =>
      isId ? 'Foto, video & album privat' : 'Private photos, videos & albums';
  String get hubDocumentsTitle => isId ? 'Dokumen' : 'Documents';
  String get hubDocumentsDesc =>
      isId ? 'PDF, Word, Excel & arsip' : 'PDF, Word, Excel & archives';
  String get hubFoldersTitle => isId ? 'Folder' : 'Folders';
  String get hubFoldersDesc =>
      isId ? 'Sembunyikan folder dari HP' : 'Hide & encrypt phone folders';
  String get hubAppsTitle => isId ? 'Aplikasi' : 'Apps';
  String get hubAppsDesc =>
      isId ? 'Sembunyikan aplikasi & panduan' : 'Hide apps & setup guide';
  String get hubSecurityCardTitle =>
      isId ? 'Pengaturan & Keamanan' : 'Settings & Security';
  String get hubSecurityCardSubtitle => isId
      ? 'Ubah PIN, bahasa ID/EN & info penyimpanan'
      : 'Change PIN, ID/EN language & storage info';
  String get tabAllMedia => isId ? 'Semua Media' : 'All Media';
  String get allMediaEmptyPrompt => isId
      ? 'Belum ada foto atau video di brankas. Ketuk tombol + untuk mengimpor.'
      : 'No photos or videos in the vault yet. Tap + to import.';

  // Universal Filter & Sort Labels
  String get sortButtonLabel => isId ? 'Urutkan' : 'Sort';
  String get sortDateNewest => isId ? 'Tanggal Terbaru' : 'Newest First';
  String get sortDateOldest => isId ? 'Tanggal Terlama' : 'Oldest First';
  String get sortSizeLargest => isId ? 'Ukuran Terbesar' : 'Largest Size';
  String get sortSizeSmallest => isId ? 'Ukuran Terkecil' : 'Smallest Size';
  String get sortFileType => isId ? 'Jenis File' : 'File Type';
  String get sortNameAsc => isId ? 'Nama (A-Z)' : 'Name (A-Z)';
  String get filterOtherDocs => isId ? 'Lainnya' : 'Other';
  String get filterNoMatches => isId
      ? 'Tidak ada file yang cocok dengan filter ini.'
      : 'No files match the selected filter.';

  // Documents Vault
  String get documentsVaultTitle =>
      isId ? 'Dokumen Rahasia' : 'Private Documents';
  String get searchDocumentsHint =>
      isId ? 'Cari nama atau format dokumen...' : 'Search document name or type...';
  String get importDocumentsTooltip =>
      isId ? 'Impor dokumen rahasia' : 'Import private documents';
  String get documentsEmptyTitle =>
      isId ? 'Belum ada dokumen tersimpan' : 'No private documents yet';
  String get documentsEmptyBody => isId
      ? 'Ketuk tombol + untuk mengenkripsi file PDF, Word (DOC/DOCX), Excel (XLS/XLSX), PowerPoint, atau catatan penting lainnya.'
      : 'Tap the + button to encrypt PDF, Word (DOC/DOCX), Excel (XLS/XLSX), PowerPoint, or other sensitive files.';
  String documentsImportedSuccess(int count) => isId
      ? '$count dokumen berhasil dienkripsi ke brankas.'
      : '$count documents encrypted into the vault.';
  String get deleteOriginalDocsTitle => isId
      ? 'Hapus dokumen asli dari penyimpanan HP?'
      : 'Delete original documents from phone storage?';
  String deleteOriginalDocsBody(int count) => isId
      ? '$count dokumen sudah terenkripsi aman di brankas. Ingin menghapus file aslinya dari folder HP?'
      : '$count documents are safely encrypted in the vault. Delete the originals from device storage?';
  String get restoreDocumentAction =>
      isId ? 'Kembalikan ke Documents/Restored' : 'Restore to Documents/Restored';
  String documentRestoredSuccess(String dest) =>
      isId ? 'File berhasil dikembalikan ke $dest.' : 'File restored to $dest.';
  String get documentDeletedSuccess =>
      isId ? 'File dihapus permanen dari brankas.' : 'File permanently deleted.';
  String get openDocumentAction => isId ? 'Buka Pratinjau' : 'Open Preview';
  String pdfPageIndicator(int current, int total) =>
      isId ? 'Halaman $current dari $total' : 'Page $current of $total';
  String get previewNotSupportedTitle => isId
      ? 'Pratinjau langsung belum tersedia untuk format ini'
      : 'Inline preview is not available for this format';
  String get previewNotSupportedBody => isId
      ? 'File ini tetap terenkripsi aman dengan AES-256. Gunakan tombol di bawah untuk mengembalikan salinan ke Documents/Restored jika ingin membukanya dengan aplikasi Office.'
      : 'This file remains safely encrypted with AES-256. Tap below to restore a copy to Documents/Restored if you need to open it in an Office app.';
  String get loadingDocumentPreview =>
      isId ? 'Mendekripsi dokumen...' : 'Decrypting document...';
  String get documentPreviewError =>
      isId ? 'Gagal membuka pratinjau dokumen.' : 'Could not render document preview.';

  // Private Folders Vault
  String get foldersVaultTitle => isId ? 'Folder Rahasia' : 'Private Folders';
  String get hideDeviceFolderAction =>
      isId ? 'Sembunyikan Folder dari HP' : 'Hide Folder from Phone';
  String get hideDeviceFolderSubtitle => isId
      ? 'Pilih 1 folder di HP, enkripsi seluruh isinya, lalu hapus folder aslinya'
      : 'Pick a phone folder, encrypt all files inside, and optionally remove the original';
  String get createPrivateFolderAction =>
      isId ? 'Buat Folder Baru' : 'Create New Folder';
  String get createPrivateFolderSubtitle => isId
      ? 'Buat folder terenkripsi kosong lalu tambahkan file apa saja ke dalamnya'
      : 'Create an empty encrypted folder and add any files inside';
  String get createFolderDialogTitle =>
      isId ? 'Buat Folder Baru' : 'Create New Folder';
  String get renameFolderDialogTitle =>
      isId ? 'Ubah Nama Folder' : 'Rename Folder';
  String get folderNameLabel => isId ? 'Nama Folder' : 'Folder Name';
  String get folderNameHint => isId
      ? 'Contoh: Pajak 2026, Berkas Kerja, Bisnis'
      : 'e.g. Taxes 2026, Work Files, Business';
  String get folderNameEmptyError =>
      isId ? 'Nama folder tidak boleh kosong.' : 'Folder name cannot be empty.';
  String folderCreatedSuccess(String name) =>
      isId ? 'Folder "$name" berhasil dibuat.' : 'Folder "$name" created.';
  String folderRenamedSuccess(String name) =>
      isId ? 'Nama folder diubah menjadi "$name".' : 'Folder renamed to "$name".';
  String get deleteFolderTitle => isId ? 'Hapus Folder?' : 'Delete Folder?';
  String deleteFolderBody(String name, int count) => isId
      ? 'Folder "$name" dan seluruh $count file terenkripsi di dalamnya akan dihapus permanen.'
      : 'Folder "$name" and all $count encrypted files inside it will be permanently deleted.';
  String get folderDeletedSuccess =>
      isId ? 'Folder dan seluruh isinya dihapus permanen.' : 'Folder and its files deleted permanently.';
  String get foldersEmptyTitle =>
      isId ? 'Belum ada folder rahasia' : 'No private folders yet';
  String get foldersEmptyBody => isId
      ? 'Ketuk tombol + untuk menyembunyikan folder langsung dari penyimpanan HP atau membuat folder terenkripsi baru.'
      : 'Tap + to hide an entire folder from your phone storage or create a new encrypted folder.';
  String get folderFilesEmptyPrompt => isId
      ? 'Folder ini masih kosong. Ketuk + untuk menambahkan file dari HP.'
      : 'This folder is empty. Tap + to add encrypted files.';
  String get folderPickedEmptyMessage => isId
      ? 'Folder yang dipilih kosong atau tidak memiliki file yang bisa dibaca.'
      : 'The selected folder is empty or contains no readable files.';
  String deleteOriginalFolderTitle(String folderName) => isId
      ? 'Sembunyikan (hapus) folder asli "$folderName"?'
      : 'Hide (remove) original folder "$folderName"?';
  String deleteOriginalFolderBody(String folderName, int count) => isId
      ? 'Sebanyak $count file dari folder "$folderName" sudah terenkripsi aman di dalam brankas.\n\nHapus folder aslinya dari penyimpanan HP agar tidak lagi terlihat di File Manager?'
      : 'All $count files from "$folderName" are safely encrypted in the vault.\n\nDelete the original folder from device storage so it disappears from your File Manager?';
  String get keepOriginalFolderButton =>
      isId ? 'Biarkan di HP' : 'Keep on Phone';
  String get deleteOriginalFolderButton =>
      isId ? 'Hapus Folder Asli' : 'Remove Original Folder';
  String get originalFolderDeletedSuccess => isId
      ? 'Folder asli berhasil dihapus dari penyimpanan HP.'
      : 'Original folder removed from phone storage.';
  String get originalFolderDeleteFailed => isId
      ? 'File sudah aman di brankas, namun Android menolak menghapus folder asli secara otomatis. Anda dapat menghapusnya manual di File Manager.'
      : 'Files are safely encrypted, but Android blocked deleting the original folder automatically. You can remove it manually in your File Manager.';
  String get restoreWholeFolderAction =>
      isId ? 'Kembalikan Seluruh Folder' : 'Restore Entire Folder';
  String folderRestoredSuccess(int count, String folderName) => isId
      ? '$count file dikembalikan ke Documents/Restored/$folderName.'
      : '$count files restored to Documents/Restored/$folderName.';
  String get addFilesToFolderAction =>
      isId ? 'Tambah File ke Folder' : 'Add Files to Folder';
  String get searchFilesInFolderHint =>
      isId ? 'Cari file di folder ini...' : 'Search files in this folder...';
  String get fileVaultSectionLabel =>
      isId ? 'Dokumen & Folder' : 'Documents & Folders';

  // Dedicated Hidden Apps Screen & In-App Guide
  String get hiddenAppsScreenTitle =>
      isId ? 'Aplikasi Tersembunyi' : 'Hidden Apps';
  String get openHiddenAppsGuideButton =>
      isId ? 'Panduan & Cara Pakai' : 'Setup Guide & How-To';
  String get hiddenAppsGuideTitle =>
      isId ? 'Panduan Sembunyikan Aplikasi' : 'Hidden Apps Guide';
  String get guideOverviewTitle =>
      isId ? 'Bagaimana Cara Kerjanya di Android?' : 'How Does App Hiding Work on Android?';
  String get guideOverviewBody => isId
      ? 'Android melarang aplikasi biasa menyembunyikan ikon aplikasi lain di Home Screen demi mencegah malware. Karena itu, aplikasi ini menyediakan 2 mode resmi tanpa root agar aplikasi perbankan (m-banking) tetap aman dari deteksi root:'
      : 'Android prevents regular apps from removing other app icons from the Home Screen to stop malware. Therefore, this app offers 2 official no-root modes so banking apps stay safe from root checks:';
  String get guideMode1Title =>
      isId ? 'Mode 1 — Standar (Langsung Pakai, Tanpa PC)' : 'Mode 1 — Standard (Ready Immediately, No PC)';
  String get guideMode1Body => isId
      ? '• Simpan daftar aplikasi privat secara terenkripsi di dalam brankas.\n'
        '• Buka aplikasi langsung dari dalam brankas.\n'
        '• Gunakan tombol "Buka Pengaturan Sembunyi HP" untuk memanfaatkan fitur sembunyi bawaan Xiaomi/Samsung/OPPO/Vivo tanpa perlu logout akun Google.'
      : '• Keep an encrypted list of private apps inside the vault.\n'
        '• Launch apps directly from inside the vault.\n'
        '• Use "Open Phone Hide-Apps Settings" to jump to built-in Xiaomi/Samsung/OPPO/Vivo hiding without removing Google accounts.';
  String get guideMode2Title =>
      isId ? 'Mode 2 — Sembunyi Penuh / Device Owner (Tanpa Root)' : 'Mode 2 — Full System Hide / Device Owner (No Root)';
  String get guideMode2Body => isId
      ? '• Ikon aplikasi benar-benar hilang dari Home Screen & App Drawer (bukan masuk folder Hidden Apps bawaan HP yang mudah ketebak).\n'
        '• Tanpa root sehingga deteksi root m-banking tetap aman.\n'
        '• Otomatis sembunyi kembali saat Anda kembali ke Kurs Converter.'
      : '• App icons disappear completely from Home Screen & App Drawer (not placed in obvious OEM hidden folders).\n'
        '• No root required, keeping banking root-detection checks safe.\n'
        '• Automatically re-hides when you return to Kurs Converter.';
  String get guide2faWarningTitle =>
      isId ? 'Penting Sebelum Logout Akun Google (2FA)' : 'Important Before Removing Accounts (2FA)';
  String get guide2faWarningBody => isId
      ? 'Syarat resmi Android untuk perintah Device Owner (1x di awal) adalah menghapus sementara akun di Pengaturan HP → Akun. Jika akun Google Anda memakai 2FA, pastikan nomor HP aktif & Kode Cadangan (Backup Codes 8 digit) sudah disimpan sebelum logout sementara agar login ulang lancar.'
      : 'Android requires temporarily removing accounts in Settings → Accounts once to assign Device Owner. If your Google accounts use 2FA, make sure you have an active phone number and 8-digit Backup Codes saved before signing out.';
  String get guideStepByStepTitle =>
      isId ? 'Langkah Aktivasi Mode Sembunyi Penuh (ADB)' : 'Step-by-Step Full Hide Activation (ADB)';
  String get guideStepByStepBody => isId
      ? '1. Aktifkan Opsi Pengembang & USB Debugging di HP.\n'
        '2. Pastikan Dual Apps / Second Space / Work Profile tidak aktif.\n'
        '3. Hapus sementara akun di Pengaturan HP → Akun (data cloud aman, nanti login lagi).\n'
        '4. Sambungkan HP ke PC/Laptop, cek koneksi dengan perintah pertama, lalu jalankan perintah aktivasi:'
      : '1. Enable Developer Options & USB Debugging on your phone.\n'
        '2. Ensure Dual Apps / Second Space / Work Profile are disabled.\n'
        '3. Temporarily remove accounts in Android Settings → Accounts (cloud data stays safe).\n'
        '4. Connect your phone to a PC, verify connection with the first command, then run the activation command:';
  String get guideCheckDeviceCmdLabel =>
      isId ? '1. Cek Koneksi HP:' : '1. Verify Phone Connection:';
  String get guideActivateCmdLabel =>
      isId ? '2. Aktifkan Sembunyi Penuh:' : '2. Enable Full System Hide:';
  String get guideDeactivateCmdLabel =>
      isId ? '3. Nonaktifkan (sebelum uninstall):' : '3. Disable (before uninstalling):';
  String get guideUninstallTitle =>
      isId ? 'Cara Aman Menghapus / Uninstall Aplikasi' : 'How to Safely Uninstall';
  String get guideUninstallBody => isId
      ? '1. Buka tab Aplikasi Tersembunyi → pastikan semua aplikasi sudah ditampilkan kembali (Unhide).\n'
        '2. Jalankan perintah Nonaktifkan di atas lewat ADB.\n'
        '3. Setelah itu Kurs Converter bisa di-uninstall seperti aplikasi biasa.'
      : '1. Open Hidden Apps → unhide all hidden apps so they return to your Home Screen.\n'
        '2. Run the Disable ADB command above.\n'
        '3. You can then uninstall Kurs Converter normally.';
}
