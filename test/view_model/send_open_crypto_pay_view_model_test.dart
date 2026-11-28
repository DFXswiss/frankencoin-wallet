import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:frankencoin_wallet/generated/i18n.dart';
import 'package:frankencoin_wallet/src/core/open_crypto_pay/models.dart';
import 'package:frankencoin_wallet/src/core/open_crypto_pay/open_crypto_pay_service.dart';
import 'package:frankencoin_wallet/src/entities/blockchain.dart';
import 'package:frankencoin_wallet/src/entities/crypto_currency.dart';
import 'package:frankencoin_wallet/src/stores/app_store.dart';
import 'package:frankencoin_wallet/src/stores/balance_store.dart';
import 'package:frankencoin_wallet/src/view_model/send_open_crypto_pay_view_model.dart';
import 'package:frankencoin_wallet/src/view_model/send_view_model.dart';
import 'package:frankencoin_wallet/src/wallet/wallet.dart';
import 'package:web3dart/web3dart.dart' hide Wallet;

const _mnemonic = 'test test test test test test test test test test test junk';
const _payeeAddress = '0x1111111111111111111111111111111111111111';

final _networkGasPrice = BigInt.from(1000000000); // 1 gwei
final _gasLimit = BigInt.from(52391);

/// Node client that reports a fixed gas price and gas limit and records every
/// transaction it is asked to sign.
class _FakeWeb3Client implements Web3Client {
  final signedTransactions = <Transaction>[];
  final estimateGasCalls = <Map<Symbol, dynamic>>[];

  /// Called while a transaction is being signed.
  void Function()? onSign;

  /// Gas price the node reports.
  BigInt gasPrice = _networkGasPrice;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    switch (invocation.memberName) {
      case #getGasPrice:
        return Future<EtherAmount>.value(EtherAmount.inWei(gasPrice));
      case #estimateGas:
        estimateGasCalls.add(invocation.namedArguments);
        return Future<BigInt>.value(_gasLimit);
      case #signTransaction:
        signedTransactions
            .add(invocation.positionalArguments[1] as Transaction);
        onSign?.call();
        return Future<Uint8List>.value(Uint8List.fromList([0xc0, 0xff, 0xee]));
    }
    return super.noSuchMethod(invocation);
  }
}

class _FakeAppStore implements AppStore {
  _FakeAppStore(this.client, this.wallet);

  final _FakeWeb3Client client;

  @override
  Wallet? wallet;

  @override
  Web3Client getClient(int chainId) => client;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeBalanceStore implements BalanceStore {
  @override
  BigInt getBalance(CryptoCurrency currency) =>
      BigInt.parse('1000000000000000000000');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Payment provider that returns a fixed receive address and records every
/// signed transaction sent to the payee.
class _FakeOpenCryptoPayService implements OpenCryptoPayService {
  final committedTransactions = <String>[];
  final committedBlockchains = <String>[];

  /// Number of upcoming commits that fail (e.g. a lost response).
  int failingCommits = 0;

  @override
  Future<String> getOpenCryptoPayAddress(
          String quoteId, String callbackUrl, CryptoCurrency asset) async =>
      _payeeAddress;

  @override
  Future<String> commitOpenCryptoPayRequest(String txHex,
      {required String callbackUrl,
      required String blockchain,
      required String quote,
      required String asset}) async {
    committedTransactions.add(txHex);
    committedBlockchains.add(blockchain);
    if (failingCommits > 0) {
      failingCommits--;
      throw Exception('connection lost');
    }
    return '0xtxid';
  }

  @override
  Future<void> cancelOpenCryptoPayRequest(OpenCryptoPayRequest request) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

OpenCryptoPayRequest _request(Map<Blockchain, int> minFees) =>
    OpenCryptoPayRequest(
      address: '',
      amount: BigInt.from(4900000000000000000),
      receiverName: 'Test Merchant',
      expiry: 300,
      callbackUrl: 'https://payee.example/v1/lnurlp/cb/pl_test',
      quote: 'quote-id',
      gasFees: minFees,
    );

void main() {
  late Wallet wallet;

  setUpAll(() {
    S.current = const S();
    wallet = Wallet(_mnemonic);
  });

  late _FakeWeb3Client client;
  late _FakeOpenCryptoPayService service;

  SendOpenCryptoPayViewModel createViewModel(
      CryptoCurrency currency, Map<Blockchain, int> minFees) {
    final request = _request(minFees);
    final viewModel = SendOpenCryptoPayViewModel(
        _FakeAppStore(client, wallet), service, _FakeBalanceStore(),
        request: request);
    viewModel.cryptoAmount = request.amount;
    viewModel.spendCurrency = currency;
    return viewModel;
  }

  setUp(() {
    client = _FakeWeb3Client();
    service = _FakeOpenCryptoPayService();
  });

  const currencies = [
    CryptoCurrency.zchf,
    CryptoCurrency.polZCHF,
    CryptoCurrency.baseZCHF,
    CryptoCurrency.opZCHF,
    CryptoCurrency.arbZCHF,
  ];

  for (final currency in currencies) {
    group('${currency.blockchain.name}:', () {
      test('payee minimum within bound: signed fee equals displayed fee',
          () async {
        const payeeMinFee = 1500000000; // 1.5x the network gas price
        final viewModel =
            createViewModel(currency, {currency.blockchain: payeeMinFee});

        await viewModel.createTransaction();

        expect(viewModel.state, isA<AwaitingConfirmationExecutionState>());
        expect(client.signedTransactions, hasLength(1));

        final signed = client.signedTransactions.single;
        expect(signed.gasPrice!.getInWei, BigInt.from(payeeMinFee));
        expect(signed.maxGas, _gasLimit.toInt());
        expect(signed.maxFeePerGas, isNull);
        expect(signed.maxPriorityFeePerGas, isNull);

        final signedFee =
            signed.gasPrice!.getInWei * BigInt.from(signed.maxGas!);
        expect(viewModel.gasPrice, signed.gasPrice!.getInWei);
        expect(viewModel.networkFee, signedFee);
        expect(viewModel.signedNetworkFee, signedFee);
        expect(viewModel.signedReceiveAddress, _payeeAddress);
        expect(viewModel.signedCurrency, currency);

        // The gas limit is estimated for the actual transfer to the payee.
        expect(signed.to, EthereumAddress.fromHex(currency.address));
        expect(client.estimateGasCalls.map((call) => call[#data]),
            contains(equals(signed.data)));

        // Nothing is sent to the payee before the user confirms.
        expect(service.committedTransactions, isEmpty);

        await viewModel.commitTransaction(viewModel.request);

        expect(service.committedTransactions, ['c0ffee']);
        expect(service.committedBlockchains, [currency.blockchain.name]);
        expect(viewModel.state, isA<ExecutedSuccessfullyState>());
      });

      test('payee minimum below network price: network price is signed',
          () async {
        final viewModel = createViewModel(currency, {currency.blockchain: 100});

        await viewModel.createTransaction();

        final signed = client.signedTransactions.single;
        expect(signed.gasPrice!.getInWei, _networkGasPrice);
        expect(viewModel.signedNetworkFee, _networkGasPrice * _gasLimit);
        expect(viewModel.networkFee, _networkGasPrice * _gasLimit);
      });

      test('payee minimum above bound: nothing is signed or sent', () async {
        final viewModel =
            createViewModel(currency, {currency.blockchain: 37000000000000});

        await viewModel.createTransaction();

        expect(viewModel.state, isA<FailureState>());
        expect((viewModel.state as FailureState).error,
            S.current.open_crypto_pay_fee_too_high);
        expect(viewModel.isFeeTooHigh, isTrue);
        expect(client.signedTransactions, isEmpty);
        expect(service.committedTransactions, isEmpty);
        await expectLater(
            viewModel.commitTransaction(viewModel.request), throwsException);
        expect(service.committedTransactions, isEmpty);
      });

      test('blockchain changed while signing: nothing is offered or sent',
          () async {
        final viewModel =
            createViewModel(currency, {currency.blockchain: 1500000000});
        final otherCurrency = currencies.firstWhere((c) => c != currency);
        client.onSign = () => viewModel.spendCurrency = otherCurrency;

        await viewModel.createTransaction();

        expect(client.signedTransactions, hasLength(1));
        expect(
            viewModel.state, isNot(isA<AwaitingConfirmationExecutionState>()));
        expect(viewModel.state, isA<InitialExecutionState>());
        expect(viewModel.signedCurrency, isNull);
        expect(viewModel.signedNetworkFee, isNull);
        await expectLater(
            viewModel.commitTransaction(viewModel.request), throwsException);
        expect(service.committedTransactions, isEmpty);
      });

      test('failed send: the same signed transaction is offered again',
          () async {
        final viewModel =
            createViewModel(currency, {currency.blockchain: 1500000000});
        service.failingCommits = 1;

        await viewModel.createTransaction();
        final signedFee = viewModel.signedNetworkFee;
        await viewModel.commitTransaction(viewModel.request);

        expect(viewModel.state, isA<FailureState>());
        expect(viewModel.isBlockchainLocked, isTrue);

        // The node price drops so that the payee's minimum is above the bound;
        // the fee of the failed payment stays the signed one.
        client.gasPrice = BigInt.from(500000000);
        await viewModel.updateGasPrice();
        await viewModel.estimateGas();
        await viewModel.syncFee();
        viewModel.stopTimers();

        expect(viewModel.isFeeTooHigh, isFalse);
        expect(viewModel.networkFee, signedFee);

        await viewModel.createTransaction();

        // No second transaction is signed; the first one is offered again.
        expect(client.signedTransactions, hasLength(1));
        expect(viewModel.state, isA<AwaitingConfirmationExecutionState>());
        expect(viewModel.signedCurrency, currency);
        expect(viewModel.signedNetworkFee, signedFee);
        expect(viewModel.signedReceiveAddress, _payeeAddress);

        await viewModel.commitTransaction(viewModel.request);

        expect(service.committedTransactions, ['c0ffee', 'c0ffee']);
        expect(viewModel.state, isA<ExecutedSuccessfullyState>());
        expect(viewModel.isBlockchainLocked, isFalse);
      });

      test('a second call cannot sign or send a second payment', () async {
        final viewModel =
            createViewModel(currency, {currency.blockchain: 1500000000});

        // Two calls before the first one has finished (e.g. a double tap).
        await Future.wait(
            [viewModel.createTransaction(), viewModel.createTransaction()]);

        expect(client.signedTransactions, hasLength(1));
        expect(viewModel.state, isA<AwaitingConfirmationExecutionState>());

        await viewModel.commitTransaction(viewModel.request);
        expect(viewModel.state, isA<ExecutedSuccessfullyState>());

        // Once paid, a further call does nothing.
        await viewModel.createTransaction();

        expect(client.signedTransactions, hasLength(1));
        expect(viewModel.state, isA<ExecutedSuccessfullyState>());
        expect(service.committedTransactions, ['c0ffee']);
      });

      test('declined payment is never sent', () async {
        final viewModel =
            createViewModel(currency, {currency.blockchain: 1500000000});

        await viewModel.createTransaction();
        expect(viewModel.state, isA<AwaitingConfirmationExecutionState>());

        viewModel.declineTransaction();

        expect(viewModel.state, isA<InitialExecutionState>());
        expect(viewModel.signedNetworkFee, isNull);
        await expectLater(
            viewModel.commitTransaction(viewModel.request), throwsException);
        expect(service.committedTransactions, isEmpty);
      });
    });
  }
}
