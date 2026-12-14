import 'package:flutter_test/flutter_test.dart';
import 'package:frankencoin_wallet/src/entities/crypto_currency.dart';
import 'package:frankencoin_wallet/src/stores/app_store.dart';
import 'package:frankencoin_wallet/src/stores/balance_store.dart';
import 'package:frankencoin_wallet/src/view_model/send_view_model.dart';
import 'package:frankencoin_wallet/src/wallet/payment_uri.dart';
import 'package:frankencoin_wallet/src/wallet/wallet.dart';
import 'package:frankencoin_wallet/src/wallet/wallet_account.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:web3dart/web3dart.dart' show EthPrivateKey, Web3Client;

class _FakeAccount implements WalletAccount {
  @override
  final EthPrivateKey primaryAddress = EthPrivateKey.fromHex(
      '0x1111111111111111111111111111111111111111111111111111111111111111');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeWallet implements Wallet {
  @override
  final WalletAccount currentAccount = _FakeAccount();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeAppStore implements AppStore {
  _FakeAppStore(this.httpClient);

  @override
  final http.Client httpClient;

  @override
  Wallet? wallet = _FakeWallet();

  @override
  Web3Client getClient(int chainId) =>
      Web3Client('https://rpc.example.invalid', httpClient);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeBalanceStore implements BalanceStore {
  _FakeBalanceStore(this._balances);

  final Map<CryptoCurrency, BigInt> _balances;

  @override
  BigInt getBalance(CryptoCurrency currency) =>
      _balances[currency] ?? BigInt.zero;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  const receiveAddress = '0xCf99569890771d869BfC28C776D07F59b0636D72';
  const spendCurrency = CryptoCurrency.zchf;

  late List<Uri> requests;
  late SendViewModel vm;

  setUp(() {
    requests = [];
    final appStore = _FakeAppStore(MockClient((request) async {
      requests.add(request.url);
      return http.Response('{}', 500);
    }));
    vm = SendViewModel(
      _FakeBalanceStore({spendCurrency: BigInt.parse('100000000000000000000')}),
      appStore,
    );
    vm.spendCurrency = spendCurrency;
    vm.address = receiveAddress;
  });

  group('SendViewModel.createTransaction', () {
    test('prepares a transaction for a positive amount', () async {
      vm.rawCryptoAmount = '16';

      await vm.createTransaction();

      expect(vm.state, isA<AwaitingConfirmationExecutionState>());
    });

    for (final amount in ['-16', '0', '0.0', '0.-5']) {
      test('rejects the amount "$amount"', () async {
        vm.rawCryptoAmount = amount;

        await vm.createTransaction();

        expect(vm.state, isA<FailureState>());
        expect(requests, isEmpty);
      });
    }
  });

  group('ERC-681 send flow', () {
    test('a negative amount from a scanned URI never reaches the send form',
        () {
      expect(
        () => ERC681URI.fromString(
            'ethereum:${spendCurrency.address}@1/transfer?address=$receiveAddress&uint256=-16000000000000000000'),
        throwsA(isA<PaymentURIParseException>()),
      );
    });

    test('a negative amount typed into the send form is rejected', () async {
      final uri = ERC681URI.fromString('ethereum:$receiveAddress@1');
      vm.address = uri.address;
      vm.rawCryptoAmount = '-16';

      await vm.createTransaction();

      expect(vm.state, isA<FailureState>());
      expect(requests, isEmpty);
    });
  });
}
