final _unsignedDecimal = RegExp(r'^[0-9]*\.?[0-9]*$');

/// Parses a non-negative decimal string into its integer representation with
/// [decimals] decimals. Negative values are rejected, because the result is
/// used for amounts to send, swap or pay.
BigInt parseFixed(String value, int? decimals) {
  decimals ??= 0;
  final multiplier = getMultiplier(decimals);

  if (value.startsWith("-")) {
    throw Exception("negative values are not supported, value, $value");
  }

  if (value.isEmpty || value == ".") {
    throw Exception("missing value, value, $value");
  }

  // Only digits and at most one decimal point: BigInt.parse would otherwise
  // accept a sign in the whole or the fractional part
  if (!_unsignedDecimal.hasMatch(value)) {
    throw Exception("invalid value, value, $value");
  }

// Split it into a whole and fractional part (the check above allows at most
// one decimal point)
  final comps = value.split(".");

  final whole = comps[0];
  final fraction = comps.length == 2 ? comps[1] : "";

  // Check the fraction doesn't exceed our decimals size
  if (fraction.length > decimals) {
    throw Exception(
        "fractional component exceeds decimals, underflow, parseFixed");
  }

  // ".5" has an empty whole part
  final wholeValue = whole.isEmpty ? BigInt.zero : BigInt.parse(whole);
  final fractionValue = fraction.isEmpty
      ? BigInt.zero
      : BigInt.parse(fraction.padRight(decimals, "0"));
  final multiplierValue = BigInt.parse(multiplier);

  return (wholeValue * multiplierValue) + fractionValue;
}

// Returns a string "1" followed by decimal "0"s
String getMultiplier(int decimals) => "1".padRight(decimals + 1, "0");
