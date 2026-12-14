import 'package:flutter_test/flutter_test.dart';
import 'package:frankencoin_wallet/generated/i18n.dart';
import 'package:frankencoin_wallet/src/core/alias_resolver/alias_resolver.dart';
import 'package:frankencoin_wallet/src/entities/crypto_currency.dart';
import 'package:frankencoin_wallet/src/view_model/send_asset_view_model.dart';
import 'package:frankencoin_wallet/src/view_model/send_view_model.dart';
import 'package:frankencoin_wallet/src/wallet/payment_uri.dart';

import '../helpers/fake_wallet_environment.dart';

const _nonPositiveOrInvalid = ['-16', '0', '0.0', '0.-5', '', 'abc'];

void main() {
  late FakeNetwork network;
  late FakeAppStore appStore;
  late FakeBalanceStore balanceStore;

  setUpAll(() => S.current = const S());

  setUp(() {
    network = FakeNetwork();
    appStore = FakeAppStore(network, wallet: FakeWallet());
    balanceStore = FakeBalanceStore({
      CryptoCurrency.zchf: zchfUnits('100'),
      CryptoCurrency.eth: zchfUnits('100'),
      CryptoCurrency.pol: zchfUnits('100'),
    });
  });

  group('SendViewModel.createTransaction', () {
    late SendViewModel vm;

    setUp(() {
      vm = SendViewModel(balanceStore, appStore)
        ..spendCurrency = CryptoCurrency.zchf
        ..address = receiverAddress;
    });

    test(
      'prepares and sends an ERC-20 transfer of a positive amount',
      () async {
        vm.rawCryptoAmount = '16';

        await vm.createTransaction();
        expect(vm.state, isA<AwaitingConfirmationExecutionState>());
        expect(network.rpcMethods, isEmpty);

        await vm.commitTransaction();
        expect(vm.state, isA<ExecutedSuccessfullyState>());
        expect((vm.state as ExecutedSuccessfullyState).payload, sentTxHash);
      },
    );

    test('accepts a comma as decimal separator', () async {
      vm.rawCryptoAmount = '1,5';

      await vm.createTransaction();

      expect(vm.state, isA<AwaitingConfirmationExecutionState>());
    });

    test('sends to a resolved alias', () async {
      vm
        ..address = 'unresolved'
        ..resolvedAlias = AliasRecord(
          address: receiverAddress,
          name: 'shop',
          description: '',
        )
        ..rawCryptoAmount = '16';

      await vm.createTransaction();

      expect(vm.state, isA<AwaitingConfirmationExecutionState>());
    });

    for (final native in [CryptoCurrency.eth, CryptoCurrency.pol]) {
      test(
        'signs a native ${native.symbol} transfer of a positive amount',
        () async {
          vm
            ..spendCurrency = native
            ..rawCryptoAmount = '16';
          await settle();

          await vm.createTransaction();
          expect(vm.state, isA<AwaitingConfirmationExecutionState>());

          await vm.commitTransaction();
          expect((vm.state as ExecutedSuccessfullyState).payload, sentTxHash);
        },
      );
    }

    test('fails when signing a native transfer fails', () async {
      vm
        ..spendCurrency = CryptoCurrency.eth
        ..rawCryptoAmount = '16';
      await settle();
      network.failRpc = true;

      await vm.createTransaction();

      expect(vm.state, isA<FailureState>());
    });

    test('fails for an invalid receiver', () async {
      vm
        ..address = 'not_an_address'
        ..rawCryptoAmount = '16';

      await vm.createTransaction();

      expect(vm.state, isA<FailureState>());
      expect(network.requestCount, 0);
    });

    test('fails when the balance does not cover the amount', () async {
      vm.rawCryptoAmount = '1000';

      await vm.createTransaction();

      expect(vm.state, isA<FailureState>());
      expect(network.requestCount, 0);
    });

    for (final amount in _nonPositiveOrInvalid) {
      test('rejects the amount "$amount" without any request', () async {
        vm.rawCryptoAmount = amount;

        await vm.createTransaction();

        expect(vm.state, isA<FailureState>());
        expect(network.requestCount, 0);
      });
    }
  });

  group('SendAssetViewModel.createTransaction', () {
    late SendAssetViewModel vm;

    setUp(() {
      vm = SendAssetViewModel(balanceStore, appStore)
        ..address = receiverAddress;
    });

    test('prepares and sends a transfer of a positive amount', () async {
      vm.rawCryptoAmount = '16';

      await vm.createTransaction();
      expect(vm.state, isA<AwaitingConfirmationExecutionState>());

      await vm.commitTransaction();
      expect((vm.state as ExecutedSuccessfullyState).payload, sentTxHash);
    });

    test('sends to a resolved alias', () async {
      vm
        ..address = 'unresolved'
        ..resolvedAlias = AliasRecord(
          address: receiverAddress,
          name: 'shop',
          description: '',
        )
        ..rawCryptoAmount = '16';

      await vm.createTransaction();

      expect(vm.state, isA<AwaitingConfirmationExecutionState>());
    });

    test('fails when the transaction cannot be created', () async {
      appStore.wallet = null;
      vm.rawCryptoAmount = '16';

      await vm.createTransaction();

      expect(vm.state, isA<FailureState>());
    });

    test('fails for an invalid receiver', () async {
      vm
        ..address = 'not_an_address'
        ..rawCryptoAmount = '16';

      await vm.createTransaction();

      expect(vm.state, isA<FailureState>());
    });

    test('fails when the balance does not cover the amount', () async {
      vm.rawCryptoAmount = '1000';

      await vm.createTransaction();

      expect(vm.state, isA<FailureState>());
    });

    for (final amount in _nonPositiveOrInvalid) {
      test('rejects the amount "$amount" without any request', () async {
        vm.rawCryptoAmount = amount;

        await vm.createTransaction();

        expect(vm.state, isA<FailureState>());
        expect(network.requestCount, 0);
      });
    }
  });

  group('ERC-681 send flow', () {
    test('a negative amount from a scanned URI never reaches the send form',
        () {
      expect(
        () => ERC681URI.fromString(
          'ethereum:${CryptoCurrency.zchf.address}@1/transfer?address=$receiverAddress&uint256=-16000000000000000000',
        ),
        throwsA(isA<PaymentURIParseException>()),
      );
    });

    test('the amount of a scanned URI is sent', () async {
      final uri = ERC681URI.fromString(
        'ethereum:${CryptoCurrency.zchf.address}@1/transfer?address=$receiverAddress&uint256=${zchfUnits('16')}',
      );
      final vm = SendViewModel(balanceStore, appStore)
        ..address = uri.address
        ..rawCryptoAmount = uri.amount;

      await vm.createTransaction();

      expect(vm.state, isA<AwaitingConfirmationExecutionState>());
    });

    test('a negative amount typed into the send form is rejected', () async {
      final uri = ERC681URI.fromString('ethereum:$receiverAddress@1');
      final vm = SendViewModel(balanceStore, appStore)
        ..address = uri.address
        ..rawCryptoAmount = '-16';

      await vm.createTransaction();

      expect(vm.state, isA<FailureState>());
      expect(network.requestCount, 0);
    });
  });
}
