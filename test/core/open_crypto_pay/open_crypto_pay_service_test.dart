import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:frankencoin_wallet/src/core/open_crypto_pay/lnurl.dart';
import 'package:frankencoin_wallet/src/core/open_crypto_pay/open_crypto_pay_service.dart';
import 'package:frankencoin_wallet/src/entities/blockchain.dart';
import 'package:frankencoin_wallet/src/stores/app_store.dart';
import 'package:frankencoin_wallet/src/stores/open_crypto_pay_store.dart';
import 'package:http/http.dart';
import 'package:http/testing.dart';

class _FakeAppStore implements AppStore {
  _FakeAppStore(this.httpClient);

  @override
  final Client httpClient;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeOpenCryptoPayStore implements OpenCryptoPayStore {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Map<String, dynamic> _transferAmount(String method, Object? minFee) => {
      'method': method,
      if (minFee != null) 'minFee': minFee,
      'assets': [
        {'asset': 'ZCHF', 'amount': '4.9'}
      ],
    };

OpenCryptoPayService _service(List<Map<String, dynamic>> transferAmounts) {
  final client = MockClient((request) async => Response(
      jsonEncode({
        'callback': 'https://payee.example/v1/lnurlp/cb/pl_test',
        'displayName': 'Test Merchant',
        'transferAmounts': transferAmounts,
        'quote': {
          'id': 'quote-id',
          'expiration':
              DateTime.now().add(const Duration(minutes: 5)).toIso8601String(),
        },
      }),
      200));
  return OpenCryptoPayService(_FakeAppStore(client), _FakeOpenCryptoPayStore());
}

void main() {
  final lnurl = encodeLNURL('https://payee.example/v1/lnurlp/pl_test');

  group('OpenCryptoPayService minFee', () {
    test('is read for every supported method name, case-insensitively',
        () async {
      final request = await _service([
        _transferAmount('Ethereum', 1),
        _transferAmount('Polygon', 2),
        _transferAmount('Arbitrum', 3),
        _transferAmount('Optimism', 4),
        _transferAmount('base', 5),
      ]).getOpenCryptoPayInvoice(lnurl);

      expect(request.gasFees, {
        Blockchain.ethereum: 1,
        Blockchain.polygon: 2,
        Blockchain.arbitrum: 3,
        Blockchain.optimism: 4,
        Blockchain.base: 5,
      });
    });

    test('ignores a missing, negative or non-integer minFee', () async {
      final request = await _service([
        _transferAmount('Polygon', null),
        _transferAmount('Arbitrum', -1),
        _transferAmount('Base', '1000'),
        _transferAmount('Optimism', 1.5),
      ]).getOpenCryptoPayInvoice(lnurl);

      expect(request.gasFees, isEmpty);
    });
  });
}
