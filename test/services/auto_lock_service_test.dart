import 'package:flutter_test/flutter_test.dart';
import 'package:kurs_converter/services/auto_lock_service.dart';

void main() {
  group('AutoLockService', () {
    test('tracks unlock/lock transitions and notifies listeners only on state changes', () {
      final service = AutoLockService();
      var notifications = 0;
      service.addListener(() => notifications++);

      expect(service.isUnlocked, isFalse);
      expect(service.isSuppressed, isFalse);

      service.markLocked(); // already locked -> no-op
      expect(notifications, 0);

      service.markUnlocked();
      expect(service.isUnlocked, isTrue);
      expect(notifications, 1);

      service.markUnlocked(); // already unlocked -> no-op
      expect(notifications, 1);

      service.markLocked();
      expect(service.isUnlocked, isFalse);
      expect(notifications, 2);
    });

    test('runWithAutoLockSuppressed suppresses during action and restores afterward', () async {
      final service = AutoLockService();
      var observedDuringAction = false;

      final result = await service.runWithAutoLockSuppressed<String>(() async {
        observedDuringAction = service.isSuppressed;
        await Future<void>.delayed(const Duration(milliseconds: 5));
        return 'granted';
      });

      expect(result, 'granted');
      expect(observedDuringAction, isTrue);
      expect(service.isSuppressed, isFalse);
    });

    test('supports nested re-entrant suppression safely', () async {
      final service = AutoLockService();
      var innerSuppressed = false;
      var afterInnerStillSuppressed = false;

      await service.runWithAutoLockSuppressed<void>(() async {
        expect(service.isSuppressed, isTrue);

        await service.runWithAutoLockSuppressed<void>(() async {
          innerSuppressed = service.isSuppressed;
        });

        afterInnerStillSuppressed = service.isSuppressed;
      });

      expect(innerSuppressed, isTrue);
      expect(afterInnerStillSuppressed, isTrue);
      expect(service.isSuppressed, isFalse);
    });

    test('restores suppression depth even when exceptions are thrown', () async {
      final service = AutoLockService();

      await expectLater(
        () => service.runWithAutoLockSuppressed<void>(() async {
          expect(service.isSuppressed, isTrue);
          await service.runWithAutoLockSuppressed<void>(() async {
            expect(service.isSuppressed, isTrue);
            throw StateError('boom');
          });
        }),
        throwsStateError,
      );

      expect(service.isSuppressed, isFalse);
    });
  });
}
