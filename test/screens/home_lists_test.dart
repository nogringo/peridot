import 'package:dostr_bip340/dostr_bip340.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/l10n/app_localizations_en.dart';
import 'package:peridot/models/bunker_request.dart';
import 'package:peridot/screens/home/destinations/logs_view.dart';
import 'package:peridot/screens/home/destinations/requests_view.dart';
import 'package:peridot/screens/home/home_controller.dart';
import 'package:peridot/storage/app_storage.dart';
import 'package:peridot/storage/sqlite_app_storage.dart';
import 'package:peridot/widgets/profile.dart';
import 'package:peridot/widgets/status_chip.dart';

import '../helpers/fixtures.dart';
import '../helpers/test_app.dart';

final l10n = AppLocalizationsEn();
final user = Bip340.generateKeyPair().publicKey;
final otherUser = Bip340.generateKeyPair().publicKey;

BunkerRequest request(
  String id, {
  DateTime? date,
  BunkerRequestStatus status = BunkerRequestStatus.processed,
}) => BunkerRequest(
  originalRequest: nip46Request(id: id, appPubkey: 'app1'),
  date: date,
  status: status,
);

Future<void> pumpLogs(
  WidgetTester tester,
  HomeController controller, {
  double width = 400,
}) async {
  tester.view.physicalSize = Size(width, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    testApp(
      Scaffold(
        appBar: AppBar(actions: [DeleteLogsButton(controller: controller)]),
        body: LogsView(controller: controller),
      ),
      repository: repository,
    ),
  );
}

late Repository repository;

void main() {
  setUp(() async {
    repository = testRepository();
    await repository.open(SqliteAppStorage.inMemory());
    repository.usersPubkeys = {user};
    setBunkerApps(repository, [
      app(
        appPubkey: 'app1',
        bunkerPubkey: 'bunker',
        userPubkey: user,
        name: 'Alpha',
      ),
    ]);
  });

  testWidgets('logs show their time under the header of their day', (
    tester,
  ) async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day, 9, 30, 15);
    final yesterday = DateTime(now.year, now.month, now.day - 1, 18, 7, 32);
    final older = DateTime(2020, 1, 2, 8);
    final controller = HomeController(repository)
      ..logs = [
        request('a', date: today),
        request('b', date: yesterday),
        request('c', date: older),
      ];
    await pumpLogs(tester, controller);

    expect(find.text(l10n.today), findsOneWidget);
    expect(find.text(l10n.yesterday), findsOneWidget);
    expect(find.text('January 2, 2020'), findsOneWidget);
    expect(find.text(DateFormat.Hms('en').format(today)), findsOneWidget);
    expect(find.text(DateFormat.Hms('en').format(yesterday)), findsOneWidget);
    await drainMetadataRequests(tester);
  });

  testWidgets('logs show their status as a labeled icon', (tester) async {
    final handle = tester.ensureSemantics();
    final controller = HomeController(
      repository,
    )..logs = [request('a'), request('b', status: BunkerRequestStatus.blocked)];
    await pumpLogs(tester, controller);

    expect(find.byType(StatusChip), findsNothing);
    // Each tile merges its parts into one label.
    expect(find.bySemanticsLabel(RegExp(l10n.allowed)), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp(l10n.blocked)), findsOneWidget);
    handle.dispose();
    await drainMetadataRequests(tester);
  });

  testWidgets('the avatar shows the app, and its account among several', (
    tester,
  ) async {
    final controller = HomeController(repository)..logs = [request('a')];
    await pumpLogs(tester, controller);
    expect(find.text('A'), findsOneWidget);
    expect(find.byType(ProfilePicture), findsNothing);

    repository.usersPubkeys = {user, otherUser};
    await pumpLogs(tester, HomeController(repository)..logs = [request('a')]);
    expect(find.byType(ProfilePicture), findsOneWidget);
    await drainMetadataRequests(tester);
  });

  testWidgets('an app with a blank name keeps a blank avatar', (tester) async {
    repository.bunker.updateApp(
      repository.bunker.apps.single.copyWith(name: ' '),
    );
    await pumpLogs(tester, HomeController(repository)..logs = [request('a')]);
    expect(tester.takeException(), isNull);
    await drainMetadataRequests(tester);
  });

  testWidgets('deleting the logs asks first', (tester) async {
    final logged = request('a');
    await tester.runAsync(() => repository.requestLog.put(logged));
    await pumpLogs(tester, HomeController(repository)..logs = [logged]);

    await tester.tap(find.byTooltip(l10n.deleteAll));
    await tester.pumpAndSettle();
    expect(find.text(l10n.deleteAllLogsConfirm), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, l10n.delete));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    final left = await tester.runAsync(
      () => repository.requestLog.find(const RequestQuery()),
    );
    expect(left, isEmpty);
    await drainMetadataRequests(tester);
  });

  testWidgets('the delete button hides without logs', (tester) async {
    await pumpLogs(tester, HomeController(repository));
    expect(find.text(l10n.noLogs), findsOneWidget);
    expect(find.byTooltip(l10n.deleteAll), findsNothing);
  });

  testWidgets('on a wide window the delete button heads the list', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controller = HomeController(repository)..logs = [request('a')];
    await tester.pumpWidget(
      testApp(
        Scaffold(body: LogsView(controller: controller)),
        repository: repository,
      ),
    );
    expect(find.byTooltip(l10n.deleteAll), findsOneWidget);
    await drainMetadataRequests(tester);
  });

  testWidgets('pending requests show no status', (tester) async {
    final controller = HomeController(repository)
      ..pendingRequests = [request('a', status: BunkerRequestStatus.pending)];
    await tester.pumpWidget(
      testApp(
        Scaffold(body: RequestsView(controller: controller)),
        repository: repository,
      ),
    );

    expect(find.text(l10n.today), findsOneWidget);
    expect(find.text('Alpha'), findsOneWidget);
    expect(find.byType(StatusIcon), findsNothing);
    await drainMetadataRequests(tester);
  });
}
