import 'package:erc20/erc20.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frankencoin_wallet/src/entities/crypto_currency.dart';
import 'package:frankencoin_wallet/src/utils/ensure_positive_amount.dart';
import 'package:frankencoin_wallet/src/wallet/create_transaction.dart';
import 'package:frankencoin_wallet/src/wallet/erc20_extension.dart';
import 'package:frankencoin_wallet/src/wallet/transaction_priority.dart';
import 'package:web3dart/web3dart.dart';

import '../helpers/fake_wallet_environment.dart';

void main() {
  // The guards under test are plain runtime checks. This flag only documents
  // in which mode the run happened: flutter test always enables asserts; the
  // same functions were also run with `dart --no-enable-asserts`.
  var assertsEnabled = false;
  assert(assertsEnabled = true);

  late FakeNetwork network;
  late Web3Client client;

  setUp(() {
    network = FakeNetwork();
    client = network.web3Client();
  });

  test('ensurePositiveAmount accepts a positive amount', () {
    ensurePositiveAmount(BigInt.one);
    expect(isPositiveAmount(BigInt.one), isTrue);
    expect(NonPositiveAmountException(BigInt.zero).toString(),
        'Invalid amount: the amount must be greater than zero');
  });

  group(
      'transaction boundary rejects non-positive amounts '
      '(asserts ${assertsEnabled ? 'enabled' : 'disabled'})', () {
    const asset = CryptoCurrency.polZCHF;

    for (final amount in [zchfUnits('-16'), BigInt.zero]) {
      test('ensurePositiveAmount throws for $amount', () {
        expect(() => ensurePositiveAmount(amount),
            throwsA(isA<NonPositiveAmountException>()));
      });

      test('prepareERC20Transaction rejects $amount before signing', () async {
        await expectLater(
          prepareERC20Transaction(
            client,
            currentAccount: testCredentials,
            receiveAddress: receiverAddress,
            amount: amount,
            contractAddress: asset.address,
            chainId: asset.chainId,
            gasPrice: BigInt.one,
          ),
          throwsA(isA<NonPositiveAmountException>()),
        );
        expect(network.requestCount, 0);
      });

      test('createERC20Transaction rejects $amount before signing', () async {
        await expectLater(
          createERC20Transaction(
            client,
            currentAccount: testCredentials,
            receiveAddress: receiverAddress,
            amount: amount,
            contractAddress: asset.address,
            chainId: asset.chainId,
            priority: TransactionPriority.medium,
          ),
          throwsA(isA<NonPositiveAmountException>()),
        );
        expect(network.requestCount, 0);
      });

      test('createNativeTransaction rejects $amount before signing', () async {
        await expectLater(
          createNativeTransaction(
            client,
            currentAccount: testCredentials,
            receiveAddress: receiverAddress,
            amount: amount,
            contractAddress: '',
            chainId: asset.chainId,
            priority: TransactionPriority.medium,
          ),
          throwsA(isA<NonPositiveAmountException>()),
        );
        expect(network.requestCount, 0);
      });

      test('ERC20.prepareTransfer rejects $amount before encoding', () async {
        final erc20 = ERC20(
          client: client,
          address: EthereumAddress.fromHex(asset.address),
          chainId: asset.chainId,
        );

        await expectLater(
          erc20.prepareTransfer(
            EthereumAddress.fromHex(receiverAddress),
            amount,
            credentials: testCredentials,
          ),
          throwsA(isA<NonPositiveAmountException>()),
        );
        expect(network.requestCount, 0);
      });
    }
  });

  group('transaction boundary signs positive amounts', () {
    final amount = zchfUnits('16');

    for (final chainId in [1, 137]) {
      test('createNativeTransaction signs and sends on chain $chainId',
          () async {
        final send = await createNativeTransaction(
          client,
          currentAccount: testCredentials,
          receiveAddress: receiverAddress,
          amount: amount,
          contractAddress: '',
          chainId: chainId,
          priority: TransactionPriority.medium,
        );

        expect(network.rpcMethods, isNot(contains('eth_sendRawTransaction')));
        expect(await send!(), sentTxHash);
        expect(network.rpcMethods, contains('eth_sendRawTransaction'));
      });
    }

    for (final asset in [CryptoCurrency.zchf, CryptoCurrency.polZCHF]) {
      test('createERC20Transaction transfers on chain ${asset.chainId}',
          () async {
        final send = await createERC20Transaction(
          client,
          currentAccount: testCredentials,
          receiveAddress: receiverAddress,
          amount: amount,
          contractAddress: asset.address,
          chainId: asset.chainId,
          priority: TransactionPriority.medium,
        );

        expect(network.requestCount, 0);
        expect(await send!(), sentTxHash);
        expect(network.rpcMethods, contains('eth_sendRawTransaction'));
      });
    }

    final prepareCases = [
      (CryptoCurrency.polZCHF, null, BigInt.one, false),
      (CryptoCurrency.zchf, TransactionPriority.fast, null, true),
      (CryptoCurrency.zchf, null, null, false),
    ];
    for (final (asset, priority, gasPrice, isEIP1559) in prepareCases) {
      test(
          'prepareERC20Transaction signs without sending '
          '(chain ${asset.chainId}, priority $priority, gas price $gasPrice)',
          () async {
        final signed = await prepareERC20Transaction(
          client,
          currentAccount: testCredentials,
          receiveAddress: receiverAddress,
          amount: amount,
          contractAddress: asset.address,
          chainId: asset.chainId,
          priority: priority,
          gasPrice: gasPrice,
        );

        expect(signed, matches(RegExp(r'^[0-9a-f]+$')));
        expect(signed.startsWith('02'), isEIP1559);
        // The transfer call data with the encoded positive amount
        expect(signed, contains('a9059cbb'));
        expect(signed, contains(amount.toRadixString(16).padLeft(64, '0')));
        expect(network.rpcMethods, isNot(contains('eth_sendRawTransaction')));
      });
    }

    test('ERC20.prepareTransfer signs without a base transaction', () async {
      final erc20 = ERC20(
        client: client,
        address: EthereumAddress.fromHex(CryptoCurrency.polZCHF.address),
        chainId: CryptoCurrency.polZCHF.chainId,
      );

      final signed = await erc20.prepareTransfer(
        EthereumAddress.fromHex(receiverAddress),
        amount,
        credentials: testCredentials,
      );

      expect(signed, contains(amount.toRadixString(16).padLeft(64, '0')));
    });
  });
}
