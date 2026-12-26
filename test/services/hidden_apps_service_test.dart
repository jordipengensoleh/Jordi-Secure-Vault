import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kurs_converter/models/hidden_app_item.dart';
import 'package:kurs_converter/services/crypto_service.dart';
import 'package:kurs_converter/services/hidden_apps_service.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory tempDir;
  late CryptoService cryptoService;

  const brimo = InstalledAppInfo(
    packageName: 'id.co.bri.brimo',
    appName: 'BRImo',
  );
  const bca = InstalledAppInfo(
    packageName: 'com.bca',
    appName: 'BCA mobile',
  );

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('kurs_hidden_apps_test_');
    cryptoService = CryptoService.inMemory();
    await cryptoService.ensureInitialized();
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('HiddenAppsService', () {
    test('encrypts hidden_apps.dat on disk and restores entries across restarts', () async {
      final adapter = FakeAppHiderPlatformAdapter(
        isDeviceOwner: false,
        installedApps: const <InstalledAppInfo>[brimo, bca],
      );
      final service = HiddenAppsService(
        cryptoService: cryptoService,
        baseDirectory: tempDir,
        platform: adapter,
      );
      await service.init();

      final added = await service.addApps(const <InstalledAppInfo>[brimo, bca]);
      expect(added.addedCount, 2);
      expect(added.systemHiddenCount, 0);
      expect(service.entries, hasLength(2));

      // Verify disk file is encrypted (contains ZERO plaintext package names).
      final dataFile = File(p.join(tempDir.path, 'vault', 'hidden_apps.dat'));
      expect(await dataFile.exists(), isTrue);
      final rawBytes = await dataFile.readAsBytes();
      final latinText = latin1.decode(rawBytes, allowInvalid: true);
      expect(latinText.contains('id.co.bri.brimo'), isFalse);
      expect(latinText.contains('BRImo'), isFalse);
      expect(latinText.contains('com.bca'), isFalse);

      // Fresh instance with same crypto key decrypts cleanly.
      final reloaded = HiddenAppsService(
        cryptoService: cryptoService,
        baseDirectory: tempDir,
        platform: adapter,
      );
      await reloaded.init();
      expect(reloaded.entries.map((e) => e.packageName), <String>[
        'com.bca',
        'id.co.bri.brimo',
      ]);
    });

    test('Device Owner mode hides, launches safely across pause/resume, and unhides on remove', () async {
      final adapter = FakeAppHiderPlatformAdapter(
        isDeviceOwner: true,
        installedApps: const <InstalledAppInfo>[brimo, bca],
      );
      final service = HiddenAppsService(
        cryptoService: cryptoService,
        baseDirectory: tempDir,
        platform: adapter,
      );
      await service.init();
      expect(service.isDeviceOwner, isTrue);

      final result = await service.addApps(const <InstalledAppInfo>[brimo]);
      expect(result.addedCount, 1);
      expect(result.systemHiddenCount, 1);
      expect(adapter.systemHiddenPackages, contains('id.co.bri.brimo'));
      expect(service.entries.single.isSystemHidden, isTrue);

      // Launching temporarily unhides BRImo and must NOT immediately re-hide on pause.
      final launch = await service.launchApp('id.co.bri.brimo');
      expect(launch.launched, isTrue);
      expect(launch.wasUnhidden, isTrue);
      expect(adapter.systemHiddenPackages, isNot(contains('id.co.bri.brimo')));
      expect(adapter.launchedPackages, contains('id.co.bri.brimo'));

      // App pauses as Android brings BRImo to foreground -> BRImo stays visible.
      await service.handleAppPaused();
      expect(adapter.systemHiddenPackages, isNot(contains('id.co.bri.brimo')));

      // User returns to Kurs Converter -> BRImo automatically re-hides!
      await service.handleAppResumed();
      expect(adapter.systemHiddenPackages, contains('id.co.bri.brimo'));
      expect(service.entries.single.isSystemHidden, isTrue);

      // Removing un-hides the app at system level so it returns to Home Screen.
      await service.removeApp('id.co.bri.brimo');
      expect(service.entries, isEmpty);
      expect(adapter.systemHiddenPackages, isNot(contains('id.co.bri.brimo')));
    });

    test('Standard mode reports requiresDeviceOwner when attempting system hide', () async {
      final adapter = FakeAppHiderPlatformAdapter(
        isDeviceOwner: false,
        installedApps: const <InstalledAppInfo>[brimo],
      );
      final service = HiddenAppsService(
        cryptoService: cryptoService,
        baseDirectory: tempDir,
        platform: adapter,
      );
      await service.init();
      await service.addApps(const <InstalledAppInfo>[brimo]);

      final hideRes = await service.setAppHidden(
        'id.co.bri.brimo',
        hidden: true,
      );
      expect(hideRes.success, isFalse);
      expect(hideRes.requiresDeviceOwner, isTrue);
    });
  });
}
