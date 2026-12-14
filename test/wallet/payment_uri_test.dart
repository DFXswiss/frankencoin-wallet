import 'package:flutter_test/flutter_test.dart';
import 'package:frankencoin_wallet/src/entities/crypto_currency.dart';
import 'package:frankencoin_wallet/src/wallet/payment_uri.dart';

void main() {
  group('payment_uri', () {
    const receiverAddress = '0xCf99569890771d869BfC28C776D07F59b0636D72';
    const rawAmount = '1100000000000000000';
    const sendCurrency = CryptoCurrency.zchf;

    group('EthereumURI', () {});
    group('ERC681URI', () {
      test('Parse transfer with amount', () {
        final uri = ERC681URI
            .fromString('ethereum:$receiverAddress@1?value=$rawAmount');

        expect(uri.asset, null);
        expect(uri.address, receiverAddress);
        expect(uri.chainId, 1);
        expect(uri.amount, "1.1");
      });

      test('Parse transfer with amount and no chainId', () {
        final uri =
            ERC681URI.fromString('ethereum:$receiverAddress?value=$rawAmount');

        expect(uri.asset, null);
        expect(uri.address, receiverAddress);
        expect(uri.chainId, 1);
        expect(uri.amount, "1.1");
      });

      test('Parse transfer with no amount', () {
        final uri = ERC681URI.fromString('ethereum:$receiverAddress');

        expect(uri.asset, null);
        expect(uri.address, receiverAddress);
        expect(uri.chainId, 1);
        expect(uri.amount, "");
      });

      test('Parse transfer with no amount', () {
        final uri = ERC681URI.fromString(
            'ethereum:${sendCurrency.address}/transfer?address=$receiverAddress');

        expect(uri.asset, sendCurrency);
        expect(uri.address, receiverAddress);
        expect(uri.chainId, 1);
        expect(uri.amount, "");
      });

      test('Parse erc20-transfer with amount', () {
        final uri = ERC681URI.fromString(
            'ethereum:${sendCurrency.address}@1/transfer?address=$receiverAddress&uint256=$rawAmount');

        expect(uri.asset, sendCurrency);
        expect(uri.address, receiverAddress);
        expect(uri.chainId, 1);
        expect(uri.amount, "1.1");
      });

      test('Parse erc20-transfer with amount and no chainId', () {
        final uri = ERC681URI.fromString(
            'ethereum:${sendCurrency.address}/transfer?address=$receiverAddress&uint256=$rawAmount');

        expect(uri.asset, sendCurrency);
        expect(uri.address, receiverAddress);
        expect(uri.chainId, 1);
        expect(uri.amount, "1.1");
      });

      for (final raw in ['-$rawAmount', '0']) {
        test('Reject transfer with amount $raw', () {
          expect(
              () => ERC681URI
                  .fromString('ethereum:$receiverAddress@1?value=$raw'),
              throwsA(isA<PaymentURIParseException>()));
        });

        test('Reject erc20-transfer with amount $raw', () {
          expect(
              () => ERC681URI.fromString(
                  'ethereum:${sendCurrency.address}@1/transfer?address=$receiverAddress&uint256=$raw'),
              throwsA(isA<PaymentURIParseException>()));
        });
      }

      for (final raw in ['-16', '0', '0.0']) {
        test('Reject transfer with decimal amount $raw', () {
          expect(
              () => ERC681URI
                  .fromString('ethereum:$receiverAddress@1?amount=$raw'),
              throwsA(isA<PaymentURIParseException>()));
        });
      }

      test('Reject transfer with malformed decimal amount', () {
        expect(
            () =>
                ERC681URI.fromString('ethereum:$receiverAddress@1?amount=abc'),
            throwsA(isA<PaymentURIParseException>()));
      });

      test('Reject a URI with another scheme', () {
        expect(() => ERC681URI.fromString('bitcoin:$receiverAddress'),
            throwsA(isA<PaymentURIParseException>()));
      });

      test('Reject erc20-transfer without receiver', () {
        expect(
            () => ERC681URI.fromString(
                'ethereum:${sendCurrency.address}@1/transfer?uint256=$rawAmount'),
            throwsA(isA<PaymentURIParseException>()));
      });

      test('Parse erc20-transfer of an unknown token with 18 decimals', () {
        final uri = ERC681URI.fromString(
            'ethereum:0x1111111111111111111111111111111111111111@1/transfer?address=$receiverAddress&uint256=$rawAmount');

        expect(uri.asset, null);
        expect(uri.amount, "1.1");
      });

      test('Parse transfer with decimal amount', () {
        final uri =
            ERC681URI.fromString('ethereum:$receiverAddress@1?amount=1.1');

        expect(uri.amount, "1.1");
      });
    });
  });
}
