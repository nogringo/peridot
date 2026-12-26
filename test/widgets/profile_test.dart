import 'package:dostr_core/dostr_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peridot/storage/sqlite_app_storage.dart';
import 'package:peridot/widgets/profile.dart';

import '../helpers/fixtures.dart';
import '../helpers/test_app.dart';

void main() {
  testWidgets('the name given to an account replaces the one of its profile', (
    tester,
  ) async {
    final user = 'a' * 64;
    final repository = testRepository(
      metadataFetcher: FakeFetcher({
        user: Nip01Event(
          pubkey: user,
          kind: 0,
          tags: const [],
          content: '{"name":"Alice"}',
        ),
      }),
    );
    await repository.open(SqliteAppStorage.inMemory());
    repository.usersPubkeys = {user};
    await tester.pumpWidget(
      testApp(
        Column(
          children: [
            ProfilePicture(pubkey: user),
            ProfileName(pubkey: user),
          ],
        ),
        repository: repository,
      ),
    );
    await tester.pump();
    expect(find.text('Alice'), findsOneWidget);
    expect(find.text('A'), findsOneWidget);

    await repository.renameAccount(user, 'Work');
    await tester.pump();
    expect(find.text('Work'), findsOneWidget);
    expect(find.text('W'), findsOneWidget);
    expect(find.text('Alice'), findsNothing);

    await repository.renameAccount(user, '');
    await tester.pump();
    expect(find.text('Alice'), findsOneWidget);
  });
}
