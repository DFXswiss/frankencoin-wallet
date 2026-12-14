import 'dart:convert';

import 'package:frankencoin_wallet/src/entities/crypto_currency.dart';
import 'package:frankencoin_wallet/src/entities/custom_erc20_token.dart';
import 'package:frankencoin_wallet/src/stores/app_store.dart';
import 'package:frankencoin_wallet/src/stores/balance_store.dart';
import 'package:frankencoin_wallet/src/wallet/wallet.dart';
import 'package:frankencoin_wallet/src/wallet/wallet_account.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:web3dart/web3dart.dart' show EthPrivateKey, Web3Client;

/// Test doubles for what lies outside the code under test: the HTTP services,
/// the blockchain node (JSON-RPC), the stores and the wallet keys. The code
/// under test (view models, services, transaction builders, web3dart signing
/// and ABI encoding) runs unchanged.

const rpcHost = 'rpc.example.invalid';
const receiverAddress = '0xCf99569890771d869BfC28C776D07F59b0636D72';
final sentTxHash = '0x${'ab' * 32}';

final testCredentials = EthPrivateKey.fromHex(
  '0x1111111111111111111111111111111111111111111111111111111111111111',
);

BigInt zchfUnits(String amount) =>
    BigInt.parse(amount) * BigInt.from(10).pow(18);

/// A fake network: a JSON-RPC node at [rpcHost] and an [onHttp] handler for
/// every other request. It records every request it receives.
class FakeNetwork {
  final List<String> rpcMethods = [];
  final List<http.Request> httpRequests = [];

  /// When true, the node answers every call with a JSON-RPC error.
  bool failRpc = false;

  Future<http.Response> Function(http.Request request)? onHttp;

  late final http.Client client = MockClient(_handle);

  int get requestCount => rpcMethods.length + httpRequests.length;

  Web3Client web3Client() => Web3Client('https://$rpcHost', client);

  Future<http.Response> _handle(http.Request request) async {
    if (request.url.host == rpcHost) {
      final call = jsonDecode(request.body) as Map<String, dynamic>;
      final method = call['method'] as String;
      rpcMethods.add(method);
      final answer = failRpc
          ? {
              'error': {'code': -32000, 'message': 'node failure'},
            }
          : {'result': _rpcResult(method)};
      return http.Response(
        jsonEncode({'jsonrpc': '2.0', 'id': call['id'], ...answer}),
        200,
      );
    }

    httpRequests.add(request);
    final handler = onHttp;
    if (handler == null) return http.Response('{}', 404);
    return handler(request);
  }

  static Object? _rpcResult(String method) {
    switch (method) {
      case 'eth_gasPrice':
        return '0x3b9aca00';
      case 'eth_getTransactionCount':
        return '0x0';
      case 'eth_estimateGas':
        return '0x5208';
      case 'eth_getBlockByNumber':
        return {'baseFeePerGas': '0x1', 'timestamp': '0x0'};
      case 'eth_sendRawTransaction':
        return sentTxHash;
      case 'net_version':
        return '137';
    }
    throw UnsupportedError('Unexpected RPC method $method');
  }
}

class FakeAccount implements WalletAccount {
  @override
  final EthPrivateKey primaryAddress = testCredentials;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeWallet implements Wallet {
  @override
  final WalletAccount currentAccount = FakeAccount();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeAppStore implements AppStore {
  FakeAppStore(this.network, {this.wallet});

  final FakeNetwork network;

  @override
  Wallet? wallet;

  @override
  http.Client get httpClient => network.client;

  @override
  Web3Client getClient(int chainId) => network.web3Client();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeBalanceStore implements BalanceStore {
  FakeBalanceStore(Map<CryptoCurrency, BigInt> balances)
      : _balances = {
          for (final entry in balances.entries)
            entry.key.balanceId: entry.value,
        };

  final Map<String, BigInt> _balances;

  @override
  BigInt getBalance(CryptoCurrency currency) =>
      _balances[currency.balanceId] ?? BigInt.zero;

  @override
  BigInt getCustomBalance(CustomErc20Token currency) =>
      _balances[currency.balanceId] ?? BigInt.zero;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Lets pending asynchronous work (for example MobX reactions) finish.
Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 50));
