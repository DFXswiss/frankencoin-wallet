class NonPositiveAmountException implements Exception {
  final BigInt amount;

  NonPositiveAmountException(this.amount);

  @override
  String toString() => 'Invalid amount: the amount must be greater than zero';
}

bool isPositiveAmount(BigInt amount) => amount > BigInt.zero;

/// Throws a [NonPositiveAmountException] if [amount] is zero or negative.
///
/// This is a runtime check on purpose: it must also hold in release builds,
/// where `assert` statements are not executed.
void ensurePositiveAmount(BigInt amount) {
  if (!isPositiveAmount(amount)) throw NonPositiveAmountException(amount);
}
