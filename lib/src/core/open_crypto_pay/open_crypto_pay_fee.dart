/// Largest multiple of the node's current gas price that is accepted as the
/// payee's minimum gas price (`minFee`) of an Open CryptoPay payment.
///
/// The payee asks for a minimum so that the transaction confirms in time; a
/// small headroom above the current network price covers price movement until
/// the transaction is broadcast. Anything above this bound is not signed.
const int maxPayeeMinFeeMultiplier = 2;

/// Returns the gas price (in wei) to sign for an Open CryptoPay payment, or
/// `null` if the payee's minimum gas price exceeds the accepted bound.
///
/// The result is never below the payee's minimum and never below the node's
/// current gas price.
BigInt? boundedOpenCryptoPayGasPrice({
  required BigInt networkGasPrice,
  int? payeeMinFee,
}) {
  if (payeeMinFee == null) return networkGasPrice;

  final minFee = BigInt.from(payeeMinFee);
  if (minFee <= networkGasPrice) return networkGasPrice;

  final maxAccepted = networkGasPrice * BigInt.from(maxPayeeMinFeeMultiplier);
  if (minFee > maxAccepted) return null;

  return minFee;
}
