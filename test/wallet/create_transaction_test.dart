import 'package:erc20/erc20.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frankencoin_wallet/src/entities/crypto_currency.dart';
import 'package:frankencoin_wallet/src/utils/ensure_positive_amount.dart';
import 'package:frankencoin_wallet/src/wallet/create_transaction.dart';
import 'package:frankencoin_wallet/src/wallet/erc20_extension.dart';
import 'package:frankencoin_wallet/src/wallet/transaction_priority.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:web3dart/web3dart.dart';

void main() {
  // The guards under test are plain runtime checks. This flag only documents
  // in which mode the run happened (flutter test enables asserts by default,
  // `flutter test --no-enable-asserts` would not).
  var assertsEnabled = false;
  assert(assertsEnabled = true);

  group('transaction boundary rejects non-positive amounts', () {
    const receiveAddress = '0xCf99569890771d869BfC28C776D07F59b0636D72';
    const asset = CryptoCurrency.polZCHF;
    final credentials = EthPrivateKey.fromHex(
        '0x1111111111111111111111111111111111111111111111111111111111111111');
    final negativeAmount = BigInt.parse('-16000000000000000000');

    late int requests;
    late Web3Client client;

    setUp(() {
      requests = 0;
      client = Web3Client(
        'https://rpc.example.invalid',
        MockClient((request) async {
          requests += 1;
          return http.Response('{}', 500);
        }),
      );
    });

    test('runs with asserts ${assertsEnabled ? 'enabled' : 'disabled'}', () {
      expect(isPositiveAmount(BigInt.one), isTrue);
    });

    for (final amount in [negativeAmount, BigInt.zero]) {
      test('ensurePositiveAmount throws for $amount', () {
        expect(() => ensurePositiveAmount(amount),
            throwsA(isA<NonPositiveAmountException>()));
      });

      test('prepareERC20Transaction rejects $amount before signing', () async {
        await expectLater(
          prepareERC20Transaction(
            client,
            currentAccount: credentials,
            receiveAddress: receiveAddress,
            amount: amount,
            contractAddress: asset.address,
            chainId: asset.chainId,
            gasPrice: 1,
          ),
          throwsA(isA<NonPositiveAmountException>()),
        );
        expect(requests, 0);
      });

      test('createERC20Transaction rejects $amount before signing', () async {
        await expectLater(
          createERC20Transaction(
            client,
            currentAccount: credentials,
            receiveAddress: receiveAddress,
            amount: amount,
            contractAddress: asset.address,
            chainId: asset.chainId,
            priority: TransactionPriority.medium,
          ),
          throwsA(isA<NonPositiveAmountException>()),
        );
        expect(requests, 0);
      });

      test('createNativeTransaction rejects $amount before signing', () async {
        await expectLater(
          createNativeTransaction(
            client,
            currentAccount: credentials,
            receiveAddress: receiveAddress,
            amount: amount,
            contractAddress: '',
            chainId: asset.chainId,
            priority: TransactionPriority.medium,
          ),
          throwsA(isA<NonPositiveAmountException>()),
        );
        expect(requests, 0);
      });

      test('ERC20.prepareTransfer rejects $amount before encoding', () async {
        final erc20 = ERC20(
          client: client,
          address: EthereumAddress.fromHex(asset.address),
          chainId: asset.chainId,
        );

        await expectLater(
          erc20.prepareTransfer(
            EthereumAddress.fromHex(receiveAddress),
            amount,
            credentials: credentials,
          ),
          throwsA(isA<NonPositiveAmountException>()),
        );
        expect(requests, 0);
      });
    }

    test('prepareERC20Transaction lets a positive amount reach the client',
        () async {
      await expectLater(
        prepareERC20Transaction(
          client,
          currentAccount: credentials,
          receiveAddress: receiveAddress,
          amount: BigInt.parse('16000000000000000000'),
          contractAddress: asset.address,
          chainId: asset.chainId,
          gasPrice: 1,
        ),
        throwsA(isNot(isA<NonPositiveAmountException>())),
      );
      expect(requests, greaterThan(0));
    });
  });
}
