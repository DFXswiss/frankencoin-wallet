import 'package:flutter_test/flutter_test.dart';
import 'package:frankencoin_wallet/src/core/open_crypto_pay/open_crypto_pay_fee.dart';

void main() {
  group('boundedOpenCryptoPayGasPrice', () {
    final networkGasPrice = BigInt.from(1000000000); // 1 gwei

    test('uses the network gas price without a payee minimum', () {
      expect(boundedOpenCryptoPayGasPrice(networkGasPrice: networkGasPrice),
          networkGasPrice);
    });

    test('uses the network gas price if the payee minimum is lower', () {
      expect(
          boundedOpenCryptoPayGasPrice(
              networkGasPrice: networkGasPrice, payeeMinFee: 500000000),
          networkGasPrice);
    });

    test('uses the payee minimum within the bound', () {
      expect(
          boundedOpenCryptoPayGasPrice(
              networkGasPrice: networkGasPrice, payeeMinFee: 1500000000),
          BigInt.from(1500000000));
    });

    test('accepts the payee minimum exactly at the bound', () {
      final atBound = networkGasPrice * BigInt.from(maxPayeeMinFeeMultiplier);
      expect(
          boundedOpenCryptoPayGasPrice(
              networkGasPrice: networkGasPrice, payeeMinFee: atBound.toInt()),
          atBound);
    });

    test('rejects a payee minimum above the bound', () {
      final aboveBound =
          networkGasPrice * BigInt.from(maxPayeeMinFeeMultiplier) + BigInt.one;
      expect(
          boundedOpenCryptoPayGasPrice(
              networkGasPrice: networkGasPrice,
              payeeMinFee: aboveBound.toInt()),
          isNull);
      expect(
          boundedOpenCryptoPayGasPrice(
              networkGasPrice: networkGasPrice, payeeMinFee: 37000000000000),
          isNull);
    });
  });
}
