import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:frankencoin_wallet/src/core/open_crypto_pay/exceptions.dart';
import 'package:frankencoin_wallet/src/core/open_crypto_pay/lnurl.dart';
import 'package:frankencoin_wallet/src/core/open_crypto_pay/models.dart';
import 'package:frankencoin_wallet/src/core/open_crypto_pay/open_crypto_pay_service.dart';
import 'package:frankencoin_wallet/src/entities/blockchain.dart';
import 'package:frankencoin_wallet/src/entities/crypto_currency.dart';
import 'package:frankencoin_wallet/src/stores/app_store.dart';
import 'package:frankencoin_wallet/src/stores/balance_store.dart';
import 'package:frankencoin_wallet/src/stores/open_crypto_pay_store.dart';
import 'package:frankencoin_wallet/src/view_model/send_open_crypto_pay_view_model.dart';
import 'package:frankencoin_wallet/src/view_model/send_view_model.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeAppStore implements AppStore {
  _FakeAppStore(this.httpClient);

  @override
  final http.Client httpClient;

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

String _invoiceBody(String amount) => jsonEncode({
      'callback': 'https://pay.example.com/v1/lnurlp/cb/pl_test',
      'displayName': 'Test Merchant',
      'quote': {'id': 'quote_test', 'expiration': '2099-01-01T00:00:00.000Z'},
      'transferAmounts': [
        {
          'method': 'Polygon',
          'minFee': 0,
          'assets': [
            {'asset': 'ZCHF', 'amount': amount}
          ],
        }
      ],
    });

void main() {
  final lnUrl = encodeLNURL('https://pay.example.com/v1/lnurlp/pl_test');
  final hundredZchf = BigInt.parse('100000000000000000000');

  late List<Uri> requests;
  late String invoiceAmount;
  late OpenCryptoPayService service;
  late _FakeAppStore appStore;

  setUp(() async {
    requests = [];
    invoiceAmount = '16';
    appStore = _FakeAppStore(MockClient((request) async {
      requests.add(request.url);
      return http.Response(_invoiceBody(invoiceAmount), 200);
    }));

    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    service = OpenCryptoPayService(appStore, OpenCryptoPayStore(preferences));
  });

  group('OpenCryptoPayService.getOpenCryptoPayInvoice', () {
    test('accepts a positive invoice amount', () async {
      final request = await service.getOpenCryptoPayInvoice(lnUrl);

      expect(request.amount, BigInt.parse('16000000000000000000'));
      expect(requests, hasLength(1));
    });

    for (final amount in ['-16', '-0.01', '0', '0.0', '0.-5', 'abc']) {
      test('rejects the invoice amount "$amount"', () async {
        invoiceAmount = amount;

        await expectLater(service.getOpenCryptoPayInvoice(lnUrl),
            throwsA(isA<OpenCryptoPayException>()));
        expect(requests, hasLength(1));
      });
    }
  });

  group('SendOpenCryptoPayViewModel', () {
    OpenCryptoPayRequest request(BigInt amount) => OpenCryptoPayRequest(
          address: '',
          amount: amount,
          receiverName: 'Test Merchant',
          expiry: 60,
          callbackUrl: 'https://pay.example.com/v1/lnurlp/cb/pl_test',
          quote: 'quote_test',
          gasFees: {Blockchain.polygon: 0},
        );

    SendOpenCryptoPayViewModel viewModel(BigInt amount) {
      final vm = SendOpenCryptoPayViewModel(
        appStore,
        service,
        _FakeBalanceStore({CryptoCurrency.polZCHF: hundredZchf}),
        request: request(amount),
      );
      vm.cryptoAmount = amount;
      return vm;
    }

    test('selects a currency for a positive amount', () {
      final vm = viewModel(BigInt.parse('16000000000000000000'));

      expect(vm.needsRefill(), isTrue);
      expect(vm.spendCurrency, CryptoCurrency.polZCHF);
    });

    for (final amount in [BigInt.parse('-16000000000000000000'), BigInt.zero]) {
      test('does not select a currency for $amount', () {
        final vm = viewModel(amount);

        vm.needsRefill();
        expect(vm.spendCurrency, CryptoCurrency.zchf);
      });

      test('createTransaction fails for $amount without any request', () async {
        final vm = viewModel(amount);
        vm.spendCurrency = CryptoCurrency.polZCHF;

        await vm.createTransaction();

        expect(vm.state, isA<FailureState>());
        expect(requests, isEmpty);
      });
    }
  });
}
