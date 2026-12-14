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

  if (value == ".") throw Exception("missing value, value, $value");

  // Only digits and at most one decimal point: BigInt.parse would otherwise
  // accept a sign in the whole or the fractional part
  if (!_unsignedDecimal.hasMatch(value)) {
    throw Exception("invalid value, value, $value");
  }

// Split it into a whole and fractional part
  final comps = value.split(".");
  if (comps.length > 2) {
    throw Exception("too many decimal points, value, $value");
  }

  var whole = comps.isNotEmpty ? comps[0] : "0";
  var fraction = (comps.length == 2 ? comps[1] : "0").padRight(decimals, "0");

  // Check the fraction doesn't exceed our decimals size
  if (fraction.length > multiplier.length - 1) {
    throw Exception(
        "fractional component exceeds decimals, underflow, parseFixed");
  }

  final wholeValue = BigInt.parse(whole);
  final fractionValue = BigInt.parse(fraction);
  final multiplierValue = BigInt.parse(multiplier);

  return (wholeValue * multiplierValue) + fractionValue;
}

// Returns a string "1" followed by decimal "0"s
String getMultiplier(int decimals) => "1".padRight(decimals + 1, "0");
