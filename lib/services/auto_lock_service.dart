import 'package:flutter/foundation.dart';

class AutoLockService extends ChangeNotifier {
  bool _isUnlocked = false;
  int _suppressionDepth = 0;

  bool get isUnlocked => _isUnlocked;
  bool get isSuppressed => _suppressionDepth > 0;

  void markUnlocked() {
    if (_isUnlocked) {
      return;
    }
    _isUnlocked = true;
    notifyListeners();
  }

  void markLocked() {
    if (!_isUnlocked) {
      return;
    }
    _isUnlocked = false;
    notifyListeners();
  }

  Future<T> runWithAutoLockSuppressed<T>(Future<T> Function() action) async {
    final wasSuppressed = isSuppressed;
    _suppressionDepth++;
    if (!wasSuppressed) {
      notifyListeners();
    }
    try {
      return await action();
    } finally {
      _suppressionDepth--;
      if (_suppressionDepth < 0) {
        _suppressionDepth = 0;
      }
      if (!isSuppressed) {
        notifyListeners();
      }
    }
  }
}
