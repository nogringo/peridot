import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:peridot/l10n/app_localizations_en.dart';
import 'package:peridot/utils/describe_rule.dart';

void main() {
  final l10n = AppLocalizationsEn();

  setUpAll(() => initializeDateFormatting('en'));

  test('dates an expiry only when it is a timestamp in seconds', () {
    expect(tagNote(l10n, ['expiry', '1861444800']), contains('2028'));
    expect(tagNote(l10n, ['expiry', '3600']), isNull);
    expect(tagNote(l10n, ['expiry', '99999999999999999999']), isNull);
    expect(tagNote(l10n, ['expiry', 'never']), isNull);
    expect(tagNote(l10n, ['expiry']), isNull);
  });
}
