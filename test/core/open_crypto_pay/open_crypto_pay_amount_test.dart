import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:frankencoin_wallet/generated/i18n.dart';
import 'package:frankencoin_wallet/src/core/open_crypto_pay/exceptions.dart';
import 'package:frankencoin_wallet/src/core/open_crypto_pay/lnurl.dart';
import 'package:frankencoin_wallet/src/core/open_crypto_pay/models.dart';
import 'package:frankencoin_wallet/src/core/open_crypto_pay/open_crypto_pay_service.dart';
import 'package:frankencoin_wallet/src/entities/blockchain.dart';
import 'package:frankencoin_wallet/src/entities/crypto_currency.dart';
import 'package:frankencoin_wallet/src/stores/open_crypto_pay_store.dart';
import 'package:frankencoin_wallet/src/view_model/send_open_crypto_pay_view_model.dart';
import 'package:frankencoin_wallet/src/view_model/send_view_model.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/fake_wallet_environment.dart';

const _payHost = 'pay.example.com';
const _invoicePath = '/v1/lnurlp/pl_test';
const _callbackUrl = 'https://$_payHost/v1/lnurlp/cb/pl_test';
const _merchantTxId = '0xmerchant_tx';

String _invoiceBody(String amount, {String method = 'Polygon'}) => jsonEncode({
      'callback': _callbackUrl,
      'displayName': 'Test Merchant',
      'quote': {'id': 'quote_test', 'expiration': '2099-01-01T00:00:00.000Z'},
      'transferAmounts': [
        {
          'method': method,
          'minFee': 0,
          'assets': [
            {'asset': 'ZCHF', 'amount': amount},
          ],
        },
      ],
    });

void main() {
  final lnUrl = encodeLNURL('https://$_payHost$_invoicePath');

  late FakeNetwork network;
  late String invoiceBody;
  late String paymentUri;
  late OpenCryptoPayService service;

  setUpAll(() => S.current = const S());

  setUp(() async {
    invoiceBody = _invoiceBody('16');
    paymentUri = 'ethereum:${CryptoCurrency.polZCHF.address}@137/transfer'
        '?address=$receiverAddress&uint256=${zchfUnits('16')}';

    network = FakeNetwork()
      ..onHttp = (request) async {
        switch (request.url.path) {
          case _invoicePath:
            return http.Response(invoiceBody, 200);
          case '/v1/lnurlp/cb/pl_test':
            return http.Response(
              jsonEncode({
                'expiryDate': '2099-01-01T00:00:00.000Z',
                'uri': paymentUri,
              }),
              200,
            );
          case '/v1/lnurlp/tx/pl_test':
            return http.Response(jsonEncode({'txId': _merchantTxId}), 200);
        }
        return http.Response('{}', 404);
      };

    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    service = OpenCryptoPayService(
      FakeAppStore(network, wallet: FakeWallet()),
      OpenCryptoPayStore(preferences),
    );
  });

  group('OpenCryptoPayService.getOpenCryptoPayInvoice', () {
    test('accepts a positive invoice amount', () async {
      final request = await service.getOpenCryptoPayInvoice(lnUrl);

      expect(request.amount, zchfUnits('16'));
      expect(request.callbackUrl, _callbackUrl);
      expect(network.httpRequests, hasLength(1));
    });

    test('accepts a payment link that carries the LNURL', () async {
      final request = await service.getOpenCryptoPayInvoice(
        'https://shop.example.com/?lightning=$lnUrl',
      );

      expect(request.amount, zchfUnits('16'));
    });

    test('rejects a payment link without an LNURL', () async {
      await expectLater(
        service.getOpenCryptoPayInvoice('https://shop.example.com/pay'),
        throwsA(isA<OpenCryptoPayNotSupportedException>()),
      );
      expect(network.requestCount, 0);
    });

    for (final amount in ['-16', '-0.01', '0', '0.0', '0.-5', 'abc', '']) {
      test('rejects the invoice amount "$amount"', () async {
        invoiceBody = _invoiceBody(amount);

        await expectLater(
          service.getOpenCryptoPayInvoice(lnUrl),
          throwsA(isA<OpenCryptoPayException>()),
        );
        expect(network.httpRequests, hasLength(1));
      });
    }

    test('rejects an invoice without a ZCHF amount on Polygon', () async {
      invoiceBody = _invoiceBody('16', method: 'Ethereum');

      await expectLater(
        service.getOpenCryptoPayInvoice(lnUrl),
        throwsA(isA<OpenCryptoPayException>()),
      );
    });
  });

  group('SendOpenCryptoPayViewModel', () {
    SendOpenCryptoPayViewModel viewModel(BigInt amount, {BigInt? balance}) {
      final vm = SendOpenCryptoPayViewModel(
        FakeAppStore(network, wallet: FakeWallet()),
        service,
        FakeBalanceStore({CryptoCurrency.polZCHF: balance ?? zchfUnits('100')}),
        request: OpenCryptoPayRequest(
          address: '',
          amount: amount,
          receiverName: 'Test Merchant',
          expiry: 60,
          callbackUrl: _callbackUrl,
          quote: 'quote_test',
          gasFees: {Blockchain.polygon: 0},
        ),
      );
      vm.cryptoAmount = amount;
      return vm;
    }

    // A change of spendCurrency starts a fee refresh in the background. Let it
    // finish and forget its requests, so that only the requests of the step
    // under test are counted.
    Future<void> settleFeeRefresh() async {
      await Future<void>.delayed(const Duration(milliseconds: 50));
      network.rpcMethods.clear();
      network.httpRequests.clear();
    }

    test('needsRefill selects the currency that covers the amount', () {
      final vm = viewModel(zchfUnits('16'));

      expect(vm.needsRefill(), isTrue);
      expect(vm.spendCurrency, CryptoCurrency.polZCHF);
    });

    test('needsRefill reports a refill when no balance covers the amount', () {
      final vm = viewModel(zchfUnits('16'), balance: zchfUnits('1'));

      expect(vm.needsRefill(), isFalse);
      expect(vm.spendCurrency, CryptoCurrency.zchf);
    });

    test(
      'pays a positive amount: signs, and hands the transaction over once '
      'confirmed',
      () async {
        final vm = viewModel(zchfUnits('16'))..needsRefill();

        await vm.createTransaction();

        expect(vm.state, isA<AwaitingConfirmationExecutionState>());
        expect(
          network.httpRequests.map((r) => r.url.path),
          isNot(contains('/v1/lnurlp/tx/pl_test')),
        );

        await vm.commitTransaction(vm.request);

        expect(vm.state, isA<ExecutedSuccessfullyState>());
        expect((vm.state as ExecutedSuccessfullyState).payload, _merchantTxId);
        final commit = network.httpRequests.last.url;
        expect(commit.path, '/v1/lnurlp/tx/pl_test');
        expect(
          commit.queryParameters['hex'],
          contains(zchfUnits('16').toRadixString(16).padLeft(64, '0')),
        );
      },
    );

    test('fails when the merchant returns an invalid receiver', () async {
      paymentUri = 'ethereum:${CryptoCurrency.polZCHF.address}@137/transfer'
          '?address=not_an_address&uint256=${zchfUnits('16')}';
      final vm = viewModel(zchfUnits('16'))..needsRefill();
      await settleFeeRefresh();

      await vm.createTransaction();

      expect(vm.state, isA<FailureState>());
      expect(network.rpcMethods, isEmpty);
    });

    test('fails when the balance does not cover the amount', () async {
      final vm = viewModel(zchfUnits('16'), balance: zchfUnits('1'))
        ..spendCurrency = CryptoCurrency.polZCHF;
      await settleFeeRefresh();

      await vm.createTransaction();

      expect(vm.state, isA<FailureState>());
      expect(network.rpcMethods, isEmpty);
    });

    test('fails when signing fails and hands nothing over', () async {
      network.failRpc = true;
      final vm = viewModel(zchfUnits('16'))..needsRefill();

      await vm.createTransaction();

      expect(vm.state, isA<FailureState>());
      expect(
        network.httpRequests.map((r) => r.url.path),
        isNot(contains('/v1/lnurlp/tx/pl_test')),
      );
    });

    for (final amount in [zchfUnits('-16'), BigInt.zero]) {
      test('selects no currency and starts no refill for $amount', () {
        final vm = viewModel(amount);

        expect(vm.needsRefill(), isTrue);
        expect(vm.spendCurrency, CryptoCurrency.zchf);
      });

      test('createTransaction fails for $amount without any request', () async {
        final vm = viewModel(amount)..spendCurrency = CryptoCurrency.polZCHF;
        await settleFeeRefresh();

        await vm.createTransaction();

        expect(vm.state, isA<FailureState>());
        expect(network.requestCount, 0);
      });
    }
  });
}
