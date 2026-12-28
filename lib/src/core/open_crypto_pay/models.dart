import 'package:frankencoin_wallet/src/entities/blockchain.dart';

class OpenCryptoPayRequest {
  final String address;
  final BigInt amount;
  final String receiverName;
  final List<Blockchain> blockchains;

  /// Minimum gas price (in wei) the payee asks for, per blockchain. This is
  /// only a request: the gas price that is signed is the node's current gas
  /// price, or this minimum if it is at most `maxPayeeMinFeeMultiplier` times
  /// the node's price; above that, nothing is signed (see
  /// `boundedOpenCryptoPayGasPrice`).
  final Map<Blockchain, int> gasFees;
  final int expiry;
  final String callbackUrl;
  final String quote;

  OpenCryptoPayRequest({
    required this.address,
    required this.amount,
    required this.receiverName,
    required this.expiry,
    required this.callbackUrl,
    required this.quote,
    required this.gasFees,
    this.blockchains = Blockchain.values,
  });
}
