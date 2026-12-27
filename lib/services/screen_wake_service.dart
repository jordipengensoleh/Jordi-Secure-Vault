import 'package:flutter/services.dart';

typedef ScreenWakeHandler = Future<void> Function(bool enabled);

/// Controls Android's `WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON` so
/// long-running gallery backups (e.g., 1,000+ encrypted files) do not sleep
/// mid-transfer.
class ScreenWakeService {
  static const String channelName = 'com.kursconverter.app/screen_awake';

  final MethodChannel _channel;
  final ScreenWakeHandler? customHandler;

  bool _isKeepingAwake = false;
  final List<bool> _history = <bool>[];

  ScreenWakeService({
    MethodChannel? channel,
    this.customHandler,
  }) : _channel = channel ?? const MethodChannel(channelName);

  factory ScreenWakeService.inMemory() {
    return ScreenWakeService(customHandler: (_) async {});
  }

  bool get isKeepingAwake => _isKeepingAwake;

  List<bool> get history => List<bool>.unmodifiable(_history);

  Future<void> setKeepScreenOn(bool enabled) async {
    _isKeepingAwake = enabled;
    _history.add(enabled);

    final handler = customHandler;
    if (handler != null) {
      await handler(enabled);
      return;
    }

    try {
      await _channel.invokeMethod<bool>(
        'setKeepScreenOn',
        <String, Object?>{'enabled': enabled},
      );
    } on MissingPluginException {
      // Safe no-op on platforms without the Android channel.
    } on PlatformException {
      // Do not fail backup if OS rejects wake flag.
    }
  }
}
