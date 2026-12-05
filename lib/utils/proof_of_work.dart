/// The NIP-13 difficulty of an event: the leading zero bits of its [id].
int leadingZeroBits(String id) {
  var bits = 0;
  for (final char in id.split('')) {
    final nibble = int.parse(char, radix: 16);
    if (nibble != 0) return bits + 4 - nibble.bitLength;
    bits += 4;
  }
  return bits;
}
