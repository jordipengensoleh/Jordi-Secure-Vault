import 'dart:convert';
import 'dart:typed_data';

class AppHiderCapabilities {
  final bool isDeviceOwner;
  final String manufacturer;
  final String model;
  final int sdkInt;
  final String adminComponent;

  const AppHiderCapabilities({
    required this.isDeviceOwner,
    this.manufacturer = '',
    this.model = '',
    this.sdkInt = 0,
    this.adminComponent =
        'com.kursconverter.app/.VaultDeviceAdminReceiver',
  });

  String get adbSetDeviceOwnerCommand =>
      'adb shell dpm set-device-owner $adminComponent';

  String get adbRemoveDeviceOwnerCommand =>
      'adb shell dpm remove-active-admin $adminComponent';

  factory AppHiderCapabilities.fromPlatformMap(Map<Object?, Object?>? map) {
    if (map == null) {
      return const AppHiderCapabilities(isDeviceOwner: false);
    }
    return AppHiderCapabilities(
      isDeviceOwner: map['isDeviceOwner'] == true,
      manufacturer: (map['manufacturer'] as String?) ?? '',
      model: (map['model'] as String?) ?? '',
      sdkInt: (map['sdkInt'] as num?)?.toInt() ?? 0,
      adminComponent: (map['adminComponent'] as String?) ??
          'com.kursconverter.app/.VaultDeviceAdminReceiver',
    );
  }
}

class InstalledAppInfo {
  final String packageName;
  final String appName;
  final Uint8List? iconBytes;
  final bool isSystemHidden;
  final bool isSystemApp;

  const InstalledAppInfo({
    required this.packageName,
    required this.appName,
    this.iconBytes,
    this.isSystemHidden = false,
    this.isSystemApp = false,
  });

  factory InstalledAppInfo.fromPlatformMap(Map<Object?, Object?> map) {
    final rawIcon = map['iconBytes'];
    Uint8List? icon;
    if (rawIcon is Uint8List && rawIcon.isNotEmpty) {
      icon = rawIcon;
    } else if (rawIcon is List<int> && rawIcon.isNotEmpty) {
      icon = Uint8List.fromList(rawIcon);
    }

    return InstalledAppInfo(
      packageName: (map['packageName'] as String?) ?? '',
      appName: (map['appName'] as String?) ?? '',
      iconBytes: icon,
      isSystemHidden: map['isSystemHidden'] == true,
      isSystemApp: map['isSystemApp'] == true,
    );
  }
}

class HiddenAppEntry {
  final String packageName;
  final String appName;
  final DateTime addedAt;
  final bool isSystemHidden;
  final Uint8List? iconBytes;

  const HiddenAppEntry({
    required this.packageName,
    required this.appName,
    required this.addedAt,
    this.isSystemHidden = false,
    this.iconBytes,
  });

  HiddenAppEntry copyWith({
    String? appName,
    DateTime? addedAt,
    bool? isSystemHidden,
    Uint8List? iconBytes,
  }) {
    return HiddenAppEntry(
      packageName: packageName,
      appName: appName ?? this.appName,
      addedAt: addedAt ?? this.addedAt,
      isSystemHidden: isSystemHidden ?? this.isSystemHidden,
      iconBytes: iconBytes ?? this.iconBytes,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'packageName': packageName,
        'appName': appName,
        'addedAt': addedAt.toUtc().toIso8601String(),
        'isSystemHidden': isSystemHidden,
        if (iconBytes != null && iconBytes!.isNotEmpty)
          'iconPngBase64': base64Encode(iconBytes!),
      };

  factory HiddenAppEntry.fromJson(Map<String, dynamic> json) {
    Uint8List? decodedIcon;
    final rawBase64 = json['iconPngBase64'];
    if (rawBase64 is String && rawBase64.isNotEmpty) {
      try {
        decodedIcon = base64Decode(rawBase64);
      } on FormatException {
        decodedIcon = null;
      }
    }

    final parsedDate = DateTime.tryParse((json['addedAt'] as String?) ?? '');
    return HiddenAppEntry(
      packageName: (json['packageName'] as String?) ?? '',
      appName: (json['appName'] as String?) ?? '',
      addedAt: parsedDate?.toUtc() ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      isSystemHidden: json['isSystemHidden'] == true,
      iconBytes: decodedIcon,
    );
  }
}

class SetAppHiddenResult {
  final bool success;
  final bool requiresDeviceOwner;
  final bool isSystemHidden;

  const SetAppHiddenResult({
    required this.success,
    required this.requiresDeviceOwner,
    required this.isSystemHidden,
  });

  factory SetAppHiddenResult.fromPlatformMap(Map<Object?, Object?>? map) {
    if (map == null) {
      return const SetAppHiddenResult(
        success: false,
        requiresDeviceOwner: true,
        isSystemHidden: false,
      );
    }
    return SetAppHiddenResult(
      success: map['success'] == true,
      requiresDeviceOwner: map['requiresDeviceOwner'] == true,
      isSystemHidden: map['isSystemHidden'] == true,
    );
  }
}

class LaunchAppResult {
  final bool launched;
  final bool wasUnhidden;
  final String? error;

  const LaunchAppResult({
    required this.launched,
    required this.wasUnhidden,
    this.error,
  });

  factory LaunchAppResult.fromPlatformMap(Map<Object?, Object?>? map) {
    if (map == null) {
      return const LaunchAppResult(
        launched: false,
        wasUnhidden: false,
        error: 'NO_RESPONSE',
      );
    }
    return LaunchAppResult(
      launched: map['launched'] == true,
      wasUnhidden: map['wasUnhidden'] == true,
      error: map['error'] as String?,
    );
  }
}
