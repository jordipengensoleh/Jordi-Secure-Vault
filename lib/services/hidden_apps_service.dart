import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/hidden_app_item.dart';
import 'crypto_service.dart';

abstract class AppHiderPlatformAdapter {
  Future<AppHiderCapabilities> getCapabilities();
  Future<List<InstalledAppInfo>> getInstalledApps({
    required List<String> knownHiddenPackages,
  });
  Future<SetAppHiddenResult> setAppHidden({
    required String packageName,
    required bool hidden,
  });
  Future<LaunchAppResult> launchApp({
    required String packageName,
    bool autoUnhideIfNeeded = true,
  });
  Future<bool> openAppSettings(String packageName);
  Future<bool> openOemHiddenAppsSettings();
}

class MethodChannelAppHiderAdapter implements AppHiderPlatformAdapter {
  static const MethodChannel _channel =
      MethodChannel('com.kursconverter.app/app_hider');

  const MethodChannelAppHiderAdapter();

  @override
  Future<AppHiderCapabilities> getCapabilities() async {
    try {
      final result = await _channel.invokeMethod<Map<Object?, Object?>>(
        'getHiderCapabilities',
      );
      return AppHiderCapabilities.fromPlatformMap(result);
    } on MissingPluginException {
      return const AppHiderCapabilities(isDeviceOwner: false);
    } on PlatformException {
      return const AppHiderCapabilities(isDeviceOwner: false);
    }
  }

  @override
  Future<List<InstalledAppInfo>> getInstalledApps({
    required List<String> knownHiddenPackages,
  }) async {
    try {
      final rawList = await _channel.invokeMethod<List<Object?>>(
        'getInstalledApps',
        <String, Object?>{'knownHiddenPackages': knownHiddenPackages},
      );
      if (rawList == null) {
        return const <InstalledAppInfo>[];
      }
      final apps = <InstalledAppInfo>[];
      for (final item in rawList) {
        if (item is Map<Object?, Object?>) {
          final parsed = InstalledAppInfo.fromPlatformMap(item);
          if (parsed.packageName.isNotEmpty) {
            apps.add(parsed);
          }
        }
      }
      return apps;
    } on MissingPluginException {
      return const <InstalledAppInfo>[];
    }
  }

  @override
  Future<SetAppHiddenResult> setAppHidden({
    required String packageName,
    required bool hidden,
  }) async {
    try {
      final map = await _channel.invokeMethod<Map<Object?, Object?>>(
        'setAppHidden',
        <String, Object?>{
          'packageName': packageName,
          'hidden': hidden,
        },
      );
      return SetAppHiddenResult.fromPlatformMap(map);
    } on MissingPluginException {
      return const SetAppHiddenResult(
        success: false,
        requiresDeviceOwner: true,
        isSystemHidden: false,
      );
    }
  }

  @override
  Future<LaunchAppResult> launchApp({
    required String packageName,
    bool autoUnhideIfNeeded = true,
  }) async {
    try {
      final map = await _channel.invokeMethod<Map<Object?, Object?>>(
        'launchApp',
        <String, Object?>{
          'packageName': packageName,
          'autoUnhideIfNeeded': autoUnhideIfNeeded,
        },
      );
      return LaunchAppResult.fromPlatformMap(map);
    } on MissingPluginException {
      return const LaunchAppResult(
        launched: false,
        wasUnhidden: false,
        error: 'MISSING_PLUGIN',
      );
    }
  }

  @override
  Future<bool> openAppSettings(String packageName) async {
    try {
      final opened = await _channel.invokeMethod<bool>(
        'openAppSettings',
        <String, Object?>{'packageName': packageName},
      );
      return opened == true;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<bool> openOemHiddenAppsSettings() async {
    try {
      final opened = await _channel.invokeMethod<bool>(
        'openOemHiddenAppsSettings',
      );
      return opened == true;
    } on MissingPluginException {
      return false;
    }
  }
}

/// In-memory fake adapter used by tests so Hidden Apps UI and services can be
/// thoroughly tested in both Standard and Device Owner modes without Android.
class FakeAppHiderPlatformAdapter implements AppHiderPlatformAdapter {
  bool isDeviceOwner;
  final List<InstalledAppInfo> installedApps;
  final Set<String> systemHiddenPackages;
  final List<String> launchedPackages = <String>[];
  final List<String> openedAppSettingsPackages = <String>[];
  int oemSettingsOpenCount = 0;

  FakeAppHiderPlatformAdapter({
    this.isDeviceOwner = false,
    List<InstalledAppInfo>? installedApps,
    Set<String>? systemHiddenPackages,
  })  : installedApps = List<InstalledAppInfo>.from(
          installedApps ?? const <InstalledAppInfo>[],
        ),
        systemHiddenPackages = Set<String>.from(
          systemHiddenPackages ?? const <String>{},
        );

  @override
  Future<AppHiderCapabilities> getCapabilities() async {
    return AppHiderCapabilities(
      isDeviceOwner: isDeviceOwner,
      manufacturer: 'TestOEM',
      model: 'TestDevice',
      sdkInt: 35,
    );
  }

  @override
  Future<List<InstalledAppInfo>> getInstalledApps({
    required List<String> knownHiddenPackages,
  }) async {
    return installedApps
        .map(
          (app) => InstalledAppInfo(
            packageName: app.packageName,
            appName: app.appName,
            iconBytes: app.iconBytes,
            isSystemHidden: systemHiddenPackages.contains(app.packageName),
            isSystemApp: app.isSystemApp,
          ),
        )
        .toList(growable: false);
  }

  @override
  Future<SetAppHiddenResult> setAppHidden({
    required String packageName,
    required bool hidden,
  }) async {
    if (!isDeviceOwner) {
      return const SetAppHiddenResult(
        success: false,
        requiresDeviceOwner: true,
        isSystemHidden: false,
      );
    }
    if (hidden) {
      systemHiddenPackages.add(packageName);
    } else {
      systemHiddenPackages.remove(packageName);
    }
    return SetAppHiddenResult(
      success: true,
      requiresDeviceOwner: false,
      isSystemHidden: hidden,
    );
  }

  @override
  Future<LaunchAppResult> launchApp({
    required String packageName,
    bool autoUnhideIfNeeded = true,
  }) async {
    var wasUnhidden = false;
    if (autoUnhideIfNeeded &&
        isDeviceOwner &&
        systemHiddenPackages.contains(packageName)) {
      systemHiddenPackages.remove(packageName);
      wasUnhidden = true;
    }
    launchedPackages.add(packageName);
    return LaunchAppResult(launched: true, wasUnhidden: wasUnhidden);
  }

  @override
  Future<bool> openAppSettings(String packageName) async {
    openedAppSettingsPackages.add(packageName);
    return true;
  }

  @override
  Future<bool> openOemHiddenAppsSettings() async {
    oemSettingsOpenCount++;
    return true;
  }
}

/// Manages the Vault's encrypted Hidden Apps list (`vault/hidden_apps.dat`)
/// and coordinates Device Owner system hiding + safe launch/auto-rehide.
class HiddenAppsService extends ChangeNotifier {
  static const String _vaultDirName = 'vault';
  static const String _dataFileName = 'hidden_apps.dat';

  final CryptoService cryptoService;
  final Directory? baseDirectory;
  final AppHiderPlatformAdapter _platform;

  final List<HiddenAppEntry> _entries = <HiddenAppEntry>[];
  AppHiderCapabilities _capabilities =
      const AppHiderCapabilities(isDeviceOwner: false);
  bool _autoRehideOnLock = true;
  bool _initialized = false;

  // Coordinates launching an unhidden app without immediately re-hiding it
  // during the Android pause/inactive transition triggered by startActivity().
  final Set<String> _temporarilyUnhiddenPackages = <String>{};
  String? _launchingPackageGuard;
  bool _pausedWhileAppLaunched = false;
  Future<void>? _saveQueue;
  int _saveCounter = 0;

  HiddenAppsService({
    required this.cryptoService,
    this.baseDirectory,
    AppHiderPlatformAdapter? platform,
  }) : _platform = platform ?? const MethodChannelAppHiderAdapter();

  List<HiddenAppEntry> get entries =>
      List<HiddenAppEntry>.unmodifiable(_entries);

  AppHiderCapabilities get capabilities => _capabilities;

  bool get isDeviceOwner => _capabilities.isDeviceOwner;

  bool get autoRehideOnLock => _autoRehideOnLock;

  bool get isInitialized => _initialized;

  Future<void> init() async {
    await cryptoService.ensureInitialized();
    await _loadFromDisk();
    await refreshCapabilities();
    _initialized = true;
    notifyListeners();
  }

  Future<AppHiderCapabilities> refreshCapabilities() async {
    _capabilities = await _platform.getCapabilities();
    notifyListeners();
    return _capabilities;
  }

  /// Fetches installed launchable apps + synchronizes any known hidden apps.
  Future<List<InstalledAppInfo>> listInstalledApps() async {
    final known = _entries.map((e) => e.packageName).toList(growable: false);
    final installed = await _platform.getInstalledApps(
      knownHiddenPackages: known,
    );

    if (installed.isNotEmpty && _entries.isNotEmpty) {
      final byPkg = <String, InstalledAppInfo>{
        for (final app in installed) app.packageName: app,
      };
      var dirty = false;
      for (var i = 0; i < _entries.length; i++) {
        final current = _entries[i];
        final fresh = byPkg[current.packageName];
        if (fresh != null) {
          final updated = current.copyWith(
            appName: fresh.appName.isNotEmpty ? fresh.appName : current.appName,
            isSystemHidden: fresh.isSystemHidden,
            iconBytes: fresh.iconBytes ?? current.iconBytes,
          );
          if (updated.appName != current.appName ||
              updated.isSystemHidden != current.isSystemHidden ||
              (current.iconBytes == null && fresh.iconBytes != null)) {
            _entries[i] = updated;
            dirty = true;
          }
        }
      }
      if (dirty) {
        await _saveToDisk();
        notifyListeners();
      }
    }

    return installed;
  }

  /// Adds one or more apps to the encrypted vault list and hides them at system
  /// level when Device Owner is active.
  Future<({int addedCount, int systemHiddenCount})> addApps(
    List<InstalledAppInfo> selectedApps,
  ) async {
    await refreshCapabilities();
    var addedCount = 0;
    var systemHiddenCount = 0;

    for (final app in selectedApps) {
      if (app.packageName.isEmpty) continue;

      var isHiddenNow = app.isSystemHidden;
      if (_capabilities.isDeviceOwner) {
        final res = await _platform.setAppHidden(
          packageName: app.packageName,
          hidden: true,
        );
        isHiddenNow = res.isSystemHidden;
        if (isHiddenNow) {
          systemHiddenCount++;
        }
      }

      final existingIndex =
          _entries.indexWhere((e) => e.packageName == app.packageName);
      if (existingIndex >= 0) {
        _entries[existingIndex] = _entries[existingIndex].copyWith(
          appName: app.appName,
          isSystemHidden: isHiddenNow,
          iconBytes: app.iconBytes ?? _entries[existingIndex].iconBytes,
        );
      } else {
        _entries.add(
          HiddenAppEntry(
            packageName: app.packageName,
            appName: app.appName,
            addedAt: DateTime.now().toUtc(),
            isSystemHidden: isHiddenNow,
            iconBytes: app.iconBytes,
          ),
        );
        addedCount++;
      }
    }

    _entries.sort(
      (a, b) => a.appName.toLowerCase().compareTo(b.appName.toLowerCase()),
    );
    await _saveToDisk();
    notifyListeners();
    return (addedCount: addedCount, systemHiddenCount: systemHiddenCount);
  }

  Future<SetAppHiddenResult> setAppHidden(
    String packageName, {
    required bool hidden,
  }) async {
    final result = await _platform.setAppHidden(
      packageName: packageName,
      hidden: hidden,
    );
    if (!result.requiresDeviceOwner) {
      final index = _entries.indexWhere((e) => e.packageName == packageName);
      if (index >= 0) {
        _entries[index] = _entries[index].copyWith(
          isSystemHidden: result.isSystemHidden,
        );
        if (result.isSystemHidden) {
          _temporarilyUnhiddenPackages.remove(packageName);
        }
        await _saveToDisk();
        notifyListeners();
      }
    }
    return result;
  }

  Future<void> removeApp(String packageName) async {
    final index = _entries.indexWhere((e) => e.packageName == packageName);
    if (index < 0) return;

    if (_capabilities.isDeviceOwner) {
      await _platform.setAppHidden(packageName: packageName, hidden: false);
    }
    _temporarilyUnhiddenPackages.remove(packageName);
    _entries.removeAt(index);
    await _saveToDisk();
    notifyListeners();
  }

  /// Launches a vault-managed app. In Device Owner mode, temporarily unhides
  /// the package first and guards against immediate re-hide during the Android
  /// activity transition.
  Future<LaunchAppResult> launchApp(String packageName) async {
    _launchingPackageGuard = packageName;
    _pausedWhileAppLaunched = false;

    final result = await _platform.launchApp(
      packageName: packageName,
      autoUnhideIfNeeded: true,
    );

    if (result.launched && result.wasUnhidden) {
      _temporarilyUnhiddenPackages.add(packageName);
      final index = _entries.indexWhere((e) => e.packageName == packageName);
      if (index >= 0) {
        _entries[index] = _entries[index].copyWith(isSystemHidden: false);
        await _saveToDisk();
        notifyListeners();
      }
    } else if (!result.launched) {
      _launchingPackageGuard = null;
    }

    return result;
  }

  /// Called by the app lifecycle observer when the app pauses/auto-locks.
  Future<void> handleAppPaused() async {
    if (_launchingPackageGuard != null) {
      // Android is pausing Kurs Converter to bring the launched banking/hidden
      // app to the foreground. Keep it visible while the user uses it.
      _pausedWhileAppLaunched = true;
      _launchingPackageGuard = null;
      return;
    }

    if (_autoRehideOnLock &&
        _capabilities.isDeviceOwner &&
        _temporarilyUnhiddenPackages.isNotEmpty) {
      await rehideTemporarilyUnhiddenApps();
    }
  }

  /// Called when the user returns to Kurs Converter after using a launched
  /// hidden app: automatically re-hides it if auto-rehide is enabled.
  Future<void> handleAppResumed() async {
    if (!_pausedWhileAppLaunched) return;
    _pausedWhileAppLaunched = false;

    if (_autoRehideOnLock &&
        _capabilities.isDeviceOwner &&
        _temporarilyUnhiddenPackages.isNotEmpty) {
      await rehideTemporarilyUnhiddenApps();
    }
  }

  Future<int> rehideTemporarilyUnhiddenApps() async {
    if (!_capabilities.isDeviceOwner || _temporarilyUnhiddenPackages.isEmpty) {
      return 0;
    }
    final targets = List<String>.from(_temporarilyUnhiddenPackages);
    var count = 0;
    for (final pkg in targets) {
      final res = await _platform.setAppHidden(packageName: pkg, hidden: true);
      if (res.isSystemHidden) {
        _temporarilyUnhiddenPackages.remove(pkg);
        final index = _entries.indexWhere((e) => e.packageName == pkg);
        if (index >= 0) {
          _entries[index] = _entries[index].copyWith(isSystemHidden: true);
        }
        count++;
      }
    }
    if (count > 0) {
      await _saveToDisk();
      notifyListeners();
    }
    return count;
  }

  Future<int> rehideAllApps() async {
    if (!_capabilities.isDeviceOwner) {
      return 0;
    }
    var hiddenCount = 0;
    for (var i = 0; i < _entries.length; i++) {
      final entry = _entries[i];
      final res = await _platform.setAppHidden(
        packageName: entry.packageName,
        hidden: true,
      );
      if (res.isSystemHidden) {
        _entries[i] = entry.copyWith(isSystemHidden: true);
        _temporarilyUnhiddenPackages.remove(entry.packageName);
        hiddenCount++;
      }
    }
    await _saveToDisk();
    notifyListeners();
    return hiddenCount;
  }

  Future<void> setAutoRehideOnLock(bool enabled) async {
    if (_autoRehideOnLock == enabled) return;
    _autoRehideOnLock = enabled;
    await _saveToDisk();
    notifyListeners();
  }

  Future<bool> openAppSettings(String packageName) =>
      _platform.openAppSettings(packageName);

  Future<bool> openOemHiddenAppsSettings() =>
      _platform.openOemHiddenAppsSettings();

  Future<File> _resolveDataFile() async {
    final baseDir = baseDirectory ?? await getApplicationDocumentsDirectory();
    final vaultDir = Directory(p.join(baseDir.path, _vaultDirName));
    if (!await vaultDir.exists()) {
      await vaultDir.create(recursive: true);
    }
    return File(p.join(vaultDir.path, _dataFileName));
  }

  Future<void> _loadFromDisk() async {
    final file = await _resolveDataFile();
    if (!await file.exists()) {
      return;
    }
    try {
      final encrypted = await file.readAsBytes();
      if (encrypted.isEmpty) return;
      final plainBytes =
          await cryptoService.decryptBytesWithIvPrefix(encrypted);
      final dynamic decoded = jsonDecode(utf8.decode(plainBytes));
      if (decoded is! Map<String, dynamic>) return;

      _autoRehideOnLock = decoded['autoRehideOnLock'] != false;
      final rawEntries = decoded['entries'];
      _entries.clear();
      if (rawEntries is List) {
        for (final raw in rawEntries) {
          if (raw is Map<String, dynamic>) {
            final parsed = HiddenAppEntry.fromJson(raw);
            if (parsed.packageName.isNotEmpty) {
              _entries.add(parsed);
            }
          }
        }
      }
      _entries.sort(
        (a, b) => a.appName.toLowerCase().compareTo(b.appName.toLowerCase()),
      );
    } catch (_) {
      // Keep empty list if encrypted payload cannot be read.
    }
  }

  Future<void> _saveToDisk() {
    final snapshotPayload = jsonEncode(<String, Object?>{
      'version': 1,
      'autoRehideOnLock': _autoRehideOnLock,
      'entries': _entries.map((e) => e.toJson()).toList(growable: false),
    });
    final writeId = ++_saveCounter;
    Future<void> writeTask() async {
      final file = await _resolveDataFile();
      final plainBytes = Uint8List.fromList(utf8.encode(snapshotPayload));
      final encrypted =
          await cryptoService.encryptBytesWithIvPrefix(plainBytes);
      final tmpFile = File('${file.path}.$writeId.tmp');
      await tmpFile.writeAsBytes(encrypted, flush: true);
      if (await file.exists()) {
        await file.delete();
      }
      await tmpFile.rename(file.path);
    }

    final previous = _saveQueue;
    final next = previous == null ? writeTask() : previous.then((_) => writeTask());
    final tracked = next.catchError((Object _) {});
    _saveQueue = tracked;
    tracked.whenComplete(() {
      if (identical(_saveQueue, tracked)) {
        _saveQueue = null;
      }
    });
    return next;
  }
}
