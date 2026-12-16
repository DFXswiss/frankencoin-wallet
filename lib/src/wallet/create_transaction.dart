import 'package:erc20/erc20.dart';
import 'package:frankencoin_wallet/src/utils/ensure_positive_amount.dart';
import 'package:frankencoin_wallet/src/wallet/erc20_extension.dart';
import 'package:frankencoin_wallet/src/wallet/transaction_priority.dart';
import 'package:web3dart/web3dart.dart';

Future<Future<String> Function()?> createNativeTransaction(
  Web3Client client, {
  required Credentials currentAccount,
  required String receiveAddress,
  required BigInt amount,
  required String contractAddress,
  required int chainId,
  required TransactionPriority priority,
}) async {
  ensurePositiveAmount(amount);

  final transaction = Transaction(
    from: currentAccount.address,
    to: EthereumAddress.fromHex(receiveAddress),
    maxPriorityFeePerGas:
        chainId == 1 ? EtherAmount.fromInt(EtherUnit.gwei, priority.tip) : null,
    value: EtherAmount.inWei(amount),
  );

  var signedTransaction = await client
      .signTransaction(currentAccount, transaction, chainId: chainId);

  return () =>
      client.sendRawTransaction(prependTransactionType(2, signedTransaction));
}

Future<Future<String> Function()?> createERC20Transaction(
  Web3Client client, {
  required Credentials currentAccount,
  required String receiveAddress,
  required BigInt amount,
  required String contractAddress,
  required int chainId,
  required TransactionPriority priority,
}) async {
  ensurePositiveAmount(amount);

  final transaction = Transaction(
    from: currentAccount.address,
    to: EthereumAddress.fromHex(contractAddress),
    maxPriorityFeePerGas:
        chainId == 1 ? EtherAmount.fromInt(EtherUnit.gwei, priority.tip) : null,
    value: EtherAmount.zero(),
  );

  final erc20 = ERC20(
    client: client,
    address: EthereumAddress.fromHex(contractAddress),
    chainId: chainId,
  );

  return () => erc20.transfer(
        EthereumAddress.fromHex(receiveAddress),
        amount,
        credentials: currentAccount,
        transaction: transaction,
      );
}

Future<String> prepareERC20Transaction(
  Web3Client client, {
  required Credentials currentAccount,
  required String receiveAddress,
  required BigInt amount,
  required String contractAddress,
  required int chainId,
  TransactionPriority? priority,
  BigInt? gasPrice,
  int? maxGas,
}) async {
  ensurePositiveAmount(amount);

  final transaction = Transaction(
    from: currentAccount.address,
    to: EthereumAddress.fromHex(contractAddress),
    maxPriorityFeePerGas: chainId == 1 && priority != null
        ? EtherAmount.fromInt(EtherUnit.gwei, priority.tip)
        : null,
    value: EtherAmount.zero(),
    gasPrice: gasPrice != null ? EtherAmount.inWei(gasPrice) : null,
    maxGas: maxGas,
  );

  final erc20 = ERC20(
    client: client,
    address: EthereumAddress.fromHex(contractAddress),
    chainId: chainId,
  );

  return erc20.prepareTransfer(
    EthereumAddress.fromHex(receiveAddress),
    amount,
    credentials: currentAccount,
    transaction: transaction,
  );
}
