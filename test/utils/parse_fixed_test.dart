import 'package:flutter_test/flutter_test.dart';
import 'package:frankencoin_wallet/src/utils/parse_fixed.dart';

void main() {
  group('parseFixed', () {
    group('parseFixed with 18 decimals', () {
      test('Parse 1', () {
        final value = parseFixed("1", 18);
        expect(value, BigInt.parse("1000000000000000000"));
      });

      test('Parse 1.0', () {
        final value = parseFixed("1.0", 18);
        expect(value, BigInt.parse("1000000000000000000"));
      });

      test('Parse 0.1', () {
        final value = parseFixed("0.1", 18);
        expect(value, BigInt.parse("100000000000000000"));
      });

      test('Parse 0.000000000000000001', () {
        final value = parseFixed("0.000000000000000001", 18);
        expect(value, BigInt.parse("1"));
      });

      test('Parse 0.0000000000000000001', () {
        expect(() => parseFixed("0.0000000000000000001", 18),
            throwsA(isA<Exception>()));
      });
    });

    group('parseFixed with 8 decimals', () {
      test('Parse 1', () {
        final value = parseFixed("1", 8);
        expect(value, BigInt.parse("100000000"));
      });

      test('Parse 1.0', () {
        final value = parseFixed("1.0", 8);
        expect(value, BigInt.parse("100000000"));
      });

      test('Parse 0.1', () {
        final value = parseFixed("0.1", 8);
        expect(value, BigInt.parse("10000000"));
      });

      test('Parse 0.000000000000000001', () {
        final value = parseFixed("0.00000001", 8);
        expect(value, BigInt.parse("1"));
      });

      test('Parse 0.0000000000000000001', () {
        expect(() => parseFixed("0.0000000000000000001", 8),
            throwsA(isA<Exception>()));
      });
    });

    group('parseFixed rejects negative and signed values', () {
      for (final value in ['-16', '-0.5', '-0', '0.-5', '1.-5', '+1', '--5']) {
        test('Parse $value', () {
          expect(() => parseFixed(value, 18), throwsA(isA<Exception>()));
        });
      }

      test('Parse 0', () {
        expect(parseFixed("0", 18), BigInt.zero);
      });
    });

    group('parseFixed rejects malformed values', () {
      for (final value in ['', '.', '1.2.3', '1e18', '1 ', 'abc']) {
        test('Parse "$value"', () {
          expect(() => parseFixed(value, 18), throwsA(isA<Exception>()));
        });
      }
    });

    group('parseFixed without decimals', () {
      test('Parse 16 with null decimals', () {
        expect(parseFixed("16", null), BigInt.from(16));
      });

      test('Parse 16 with 0 decimals', () {
        expect(parseFixed("16", 0), BigInt.from(16));
      });

      test('Parse 1.5 with 0 decimals', () {
        expect(() => parseFixed("1.5", 0), throwsA(isA<Exception>()));
      });
    });

    test('Parse 1. with 18 decimals', () {
      expect(parseFixed("1.", 18), BigInt.parse("1000000000000000000"));
    });

    test('Parse .5 with 18 decimals', () {
      expect(parseFixed(".5", 18), BigInt.parse("500000000000000000"));
    });
  });
}
