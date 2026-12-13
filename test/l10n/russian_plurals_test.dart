import 'package:flutter_test/flutter_test.dart';
import 'package:peridot/l10n/app_localizations_ru.dart';

void main() {
  // Russian counts 21 as it does 1, so the form they share must not say "1"
  test('the Russian counts of 1 and 21 say their number', () {
    final l10n = AppLocalizationsRu();
    for (final describe in [
      l10n.permissionCount,
      l10n.addingFollowsCount,
      l10n.removingFollowsCount,
      l10n.pendingRequestsCount,
      l10n.ruleAnswersPending,
      l10n.rejectExpiredRequests,
    ]) {
      expect(describe(21), describe(1).replaceFirst('1', '21'));
    }
  });
}
