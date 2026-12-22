import 'dart:typed_data';

import 'package:convert/convert.dart';
import 'package:erc20/erc20.dart';
import 'package:frankencoin_wallet/src/utils/ensure_positive_amount.dart';
import 'package:web3dart/web3dart.dart';

extension PrepareTransaction on ERC20 {
  /// Call data of `transfer(recipient, amount)`, e.g. for gas estimation.
  Uint8List transferCallData(EthereumAddress recipient, BigInt amount) {
    final function = self.abi.functions[7];
    assert(checkSignature(function, 'a9059cbb'));
    return function.encodeCall([recipient, amount]);
  }

  /// The optional [transaction] parameter can be used to override parameters
  /// like the gas price, nonce and max gas. The `data` and `to` fields will be
  /// set by the contract.
  ///
  Future<String> prepareTransfer(
    EthereumAddress recipient,
    BigInt amount, {
    required Credentials credentials,
    Transaction? transaction,
  }) async {
    // Runtime check: the ABI encoder only rejects negative values with an
    // assert, which is not executed in release builds
    ensurePositiveAmount(amount);

    final function = self.abi.functions[7];
    assert(checkSignature(function, 'a9059cbb'));
    final params = [recipient, amount];
    return _prepareWrite(
      credentials,
      transaction,
      function,
      params,
    );
  }

  Future<String> _prepareWrite(
    Credentials credentials,
    Transaction? base,
    ContractFunction function,
    List<dynamic> parameters,
  ) {
    final transaction = base?.copyWith(
          data: function.encodeCall(parameters),
          to: self.address,
        ) ??
        Transaction.callContract(
          contract: self,
          function: function,
          parameters: parameters,
        );

    return _prepareTransaction(
      credentials,
      transaction,
      chainId: chainId,
      fetchChainIdFromNetworkId: chainId == null,
    );
  }

  Future<String> _prepareTransaction(
    Credentials credentials,
    Transaction transaction, {
    int? chainId = 1,
    bool fetchChainIdFromNetworkId = false,
  }) async {
    if (credentials is CustomTransactionSender) {
      return credentials.sendTransaction(transaction);
    }

    var signed = await client.signTransaction(
      credentials,
      transaction,
      chainId: chainId,
      fetchChainIdFromNetworkId: fetchChainIdFromNetworkId,
    );

    if (transaction.isEIP1559) {
      signed = prependTransactionType(0x02, signed);
    }

    return hex.encode(signed);
  }
}
