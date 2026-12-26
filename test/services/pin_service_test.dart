import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kurs_converter/services/pin_service.dart';
import 'package:kurs_converter/services/secure_key_value_store.dart';

void main() {
  group('PinService', () {
    test('initializes with default PIN 123456 when storage is empty', () async {
      final store = InMemorySecureKeyValueStore();
      final pinService = PinService(store: store);

      await pinService.ensureInitialized();

      expect(await pinService.verifyPin('123456'), isTrue);
      expect(await pinService.verifyPin(' 123456 '), isTrue);
      expect(await pinService.verifyPin('123455'), isFalse);
      expect(await pinService.verifyPin('1234567'), isFalse);
      expect(await pinService.verifyPin(''), isFalse);
      expect(await pinService.verifyPin('   '), isFalse);
    });

    test('inMemory factory supports custom initial PIN', () async {
      final pinService = PinService.inMemory(initialPin: '9988');

      expect(await pinService.verifyPin('9988'), isTrue);
      expect(await pinService.verifyPin(PinService.defaultPin), isFalse);
    });

    test('validateNewPin enforces 4-8 numeric digits and confirmation match', () {
      final pinService = PinService.inMemory();

      expect(pinService.validateNewPin('', '').isValid, isFalse);
      expect(pinService.validateNewPin('123', '123').isValid, isFalse);
      expect(
        pinService.validateNewPin('123456789', '123456789').isValid,
        isFalse,
      );
      expect(pinService.validateNewPin('12ab', '12ab').isValid, isFalse);
      expect(pinService.validateNewPin('1234 ', '1234 ').isValid, isFalse);
      expect(pinService.validateNewPin('1234', '4321').isValid, isFalse);

      expect(pinService.validateNewPin('0000', '0000').isValid, isTrue);
      expect(pinService.validateNewPin('246810', '246810').isValid, isTrue);
      expect(pinService.validateNewPin('87654321', '87654321').isValid, isTrue);
    });

    test('changePin verifies old PIN and persists new PIN', () async {
      final pinService = PinService.inMemory();

      final wrongOld = await pinService.changePin(
        oldPin: '000000',
        newPin: '2468',
        confirmPin: '2468',
      );
      expect(wrongOld.isValid, isFalse);
      expect(wrongOld.errorMessage, isNotNull);
      expect(await pinService.verifyPin('123456'), isTrue);

      final invalidNew = await pinService.changePin(
        oldPin: '123456',
        newPin: '12',
        confirmPin: '12',
      );
      expect(invalidNew.isValid, isFalse);
      expect(await pinService.verifyPin('123456'), isTrue);

      final ok = await pinService.changePin(
        oldPin: '123456',
        newPin: '246810',
        confirmPin: '246810',
      );
      expect(ok.isValid, isTrue);
      expect(ok.errorMessage, isNull);
      expect(await pinService.verifyPin('123456'), isFalse);
      expect(await pinService.verifyPin('246810'), isTrue);
    });

    test('works with FlutterSecureStorage mock platform', () async {
      FlutterSecureStorage.setMockInitialValues(<String, String>{});
      final pinService = PinService(
        storage: FlutterSecureKeyValueStore.defaultSecureStorage,
      );

      await pinService.ensureInitialized();
      expect(await pinService.verifyPin(PinService.defaultPin), isTrue);

      final changed = await pinService.changePin(
        oldPin: PinService.defaultPin,
        newPin: '7777',
        confirmPin: '7777',
      );
      expect(changed.isValid, isTrue);
      expect(await pinService.verifyPin('7777'), isTrue);
    });
  });
}
