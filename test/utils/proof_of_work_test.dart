import 'package:flutter_test/flutter_test.dart';
import 'package:peridot/utils/proof_of_work.dart';

void main() {
  test('The difficulty counts the leading zero bits of the id', () {
    // NIP-13 example: 36 bits
    expect(
      leadingZeroBits(
        '000000000e9d97a1ab09fc381030b346cdd7a142ad57e6df0b46dc9bef6c7e2d',
      ),
      36,
    );
    expect(leadingZeroBits('002f'), 10);
    expect(leadingZeroBits('8000'), 0);
    expect(leadingZeroBits('1000'), 3);
    expect(leadingZeroBits('0000'), 16);
  });
}
