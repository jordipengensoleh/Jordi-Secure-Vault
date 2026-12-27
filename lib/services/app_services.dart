import 'dart:io';

import 'auto_lock_service.dart';
import 'crypto_service.dart';
import 'exchange_rate_service.dart';
import 'file_vault_service.dart';
import 'hidden_apps_service.dart';
import 'local_video_server.dart';
import 'locale_service.dart';
import 'pin_service.dart';
import 'screen_wake_service.dart';
import 'secure_key_value_store.dart';
import 'vault_storage_service.dart';

class AppServices {
  final PinService pinService;
  final CryptoService cryptoService;
  final LocalVideoServer localVideoServer;
  final VaultStorageService vaultStorageService;
  final FileVaultService fileVaultService;
  final AutoLockService autoLockService;
  final LocaleService localeService;
  final ExchangeRateService exchangeRateService;
  final HiddenAppsService hiddenAppsService;
  final ScreenWakeService screenWakeService;

  const AppServices({
    required this.pinService,
    required this.cryptoService,
    required this.localVideoServer,
    required this.vaultStorageService,
    required this.fileVaultService,
    required this.autoLockService,
    required this.localeService,
    required this.exchangeRateService,
    required this.hiddenAppsService,
    required this.screenWakeService,
  });

  static AppServices createDefault() {
    const secureStorage = FlutterSecureKeyValueStore.defaultSecureStorage;
    final pinService = PinService(storage: secureStorage);
    final cryptoService = CryptoService(storage: secureStorage);
    final localVideoServer = LocalVideoServer(cryptoService: cryptoService);
    final vaultStorageService = VaultStorageService(
      cryptoService: cryptoService,
      localVideoServer: localVideoServer,
    );
    final fileVaultService = FileVaultService(cryptoService: cryptoService);
    final autoLockService = AutoLockService();
    final localeService = LocaleService(storage: secureStorage);
    final exchangeRateService = ExchangeRateService();
    final hiddenAppsService = HiddenAppsService(
      cryptoService: cryptoService,
    );
    final screenWakeService = ScreenWakeService();

    return AppServices(
      pinService: pinService,
      cryptoService: cryptoService,
      localVideoServer: localVideoServer,
      vaultStorageService: vaultStorageService,
      fileVaultService: fileVaultService,
      autoLockService: autoLockService,
      localeService: localeService,
      exchangeRateService: exchangeRateService,
      hiddenAppsService: hiddenAppsService,
      screenWakeService: screenWakeService,
    );
  }

  static AppServices createForTesting({
    required Directory baseDirectory,
    String initialPin = PinService.defaultPin,
    AppLanguage initialLanguage = AppLanguage.id,
    MediaExportHandler? exportHandler,
    OriginalAssetDeleter? originalAssetDeleter,
    ExchangeRateHttpFetcher? exchangeRateHttpFetcher,
    bool autoFetchRatesOnLaunch = false,
    AppHiderPlatformAdapter? appHiderPlatform,
    FileVaultPlatformAdapter? fileVaultPlatform,
    ScreenWakeService? screenWakeService,
  }) {
    final pinService = PinService.inMemory(initialPin: initialPin);
    final cryptoService = CryptoService.inMemory();
    final localVideoServer = LocalVideoServer(cryptoService: cryptoService);
    final vaultStorageService = VaultStorageService(
      cryptoService: cryptoService,
      localVideoServer: localVideoServer,
      baseDirectory: baseDirectory,
      exportHandler: exportHandler,
      originalAssetDeleter: originalAssetDeleter,
    );
    final fileVaultService = FileVaultService(
      cryptoService: cryptoService,
      baseDirectory: baseDirectory,
      platform: fileVaultPlatform ?? FakeFileVaultPlatformAdapter(),
    );
    final autoLockService = AutoLockService();
    final localeService = LocaleService.inMemory(
      initialLanguage: initialLanguage,
    );
    final exchangeRateService = ExchangeRateService(
      baseDirectory: baseDirectory,
      httpFetcher: exchangeRateHttpFetcher ??
          (_) => Future<String>.error(
                const SocketException('Network disabled in test'),
              ),
      autoFetchOnLaunch: autoFetchRatesOnLaunch,
    );
    final hiddenAppsService = HiddenAppsService(
      cryptoService: cryptoService,
      baseDirectory: baseDirectory,
      platform: appHiderPlatform ?? FakeAppHiderPlatformAdapter(),
    );

    return AppServices(
      pinService: pinService,
      cryptoService: cryptoService,
      localVideoServer: localVideoServer,
      vaultStorageService: vaultStorageService,
      fileVaultService: fileVaultService,
      autoLockService: autoLockService,
      localeService: localeService,
      exchangeRateService: exchangeRateService,
      hiddenAppsService: hiddenAppsService,
      screenWakeService: screenWakeService ?? ScreenWakeService.inMemory(),
    );
  }
}
