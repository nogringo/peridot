import 'dart:convert';

import 'package:dostr_bip340/dostr_bip340.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/l10n/app_localizations_en.dart';
import 'package:peridot/models/bunker_request.dart';
import 'package:peridot/routes/app_routes.dart';
import 'package:peridot/screens/add_privkey/add_privkey_page.dart';
import 'package:peridot/screens/android_app/android_login_page.dart';
import 'package:peridot/screens/request/request_page.dart';
import 'package:peridot/services/android_signer.dart';
import 'package:peridot/services/nostr_connect_links.dart';
import 'package:peridot/services/request_window.dart';
import 'package:peridot/storage/app_storage.dart';
import 'package:peridot/storage/sqlite_app_storage.dart';

import '../helpers/fixtures.dart';

const connection = Nip55Connection(
  package: 'com.example.app',
  certificate: 'c0ffee',
);
const channel = MethodChannel('peridot/nip55');
const codec = StandardMethodCodec();

final l10n = AppLocalizationsEn();
final transparentImage = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

String note([String content = 'hello']) => jsonEncode({
  'kind': 1,
  'content': content,
  'tags': [],
  'created_at': 1700000000,
});

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  late Repository repository;
  late AndroidSigner signer;
  late KeyPair user;

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => switch (call.method) {
        'app' => {
          'package': call.arguments,
          'name': 'Example',
          'icon': transparentImage,
        },
        _ => null,
      },
    );
    repository = testRepository();
    await repository.open(SqliteAppStorage.inMemory());
    repository.listenToBunker();
    user = Bip340.generateKeyPair();
    repository.usersPubkeys = {user.publicKey};
    repository.bunker.addPrivateKey(user.privateKey);
    signer = AndroidSigner(repository);
    await signer.listen();
  });

  tearDown(() {
    signer.dispose();
    repository.bunker.dispose();
  });

  App connect({List<Rule> rules = const []}) =>
      repository.bunker.connectAndroidApp(
        connection: connection,
        userPubkey: user.publicKey,
        rules: rules,
      );

  /// What Android sends, and gets back.
  Future<Map<Object?, Object?>?> send(
    String method, [
    Map<String, String?> arguments = const {},
  ]) async {
    final reply = await messenger.handlePlatformMessage(
      channel.name,
      codec.encodeMethodCall(
        MethodCall(method, {
          'package': connection.package,
          'certificate': connection.certificate,
          ...arguments,
        }),
      ),
      null,
    );
    return codec.decodeEnvelope(reply!) as Map<Object?, Object?>?;
  }

  Future<Map<Object?, Object?>?> sign(
    String event, {
    String method = 'open',
    String? currentUser,
  }) => send(method, {
    'type': 'sign_event',
    'payload': event,
    'currentUser': currentUser ?? user.publicKey,
  });

  Future<int> pendingCount(App app) => repository.requestLog.count(
    RequestQuery(appId: app.id, status: BunkerRequestStatus.pending),
  );

  test('tells each network that Android connects to', () async {
    var networks = 0;
    signer.networks.listen((_) => networks++);

    await send('connect');
    await send('connect');
    expect(networks, 2);
  });

  test('keeps the links that come before someone listens', () async {
    await send('link', {'link': 'nostrconnect://a'});
    final links = <String>[];
    signer.links.listen(links.add);
    await send('link', {'link': 'nostrconnect://b'});
    await pumpEventQueue();

    expect(links, ['nostrconnect://a', 'nostrconnect://b']);
  });

  group('the Content Resolver', () {
    test('gets what a rule allows, without opening Peridot', () async {
      connect(rules: [Rule(method: 'sign_event', kind: 1)]);

      final answer = (await sign(note(), method: 'query'))!;

      final event = jsonDecode(answer['event'] as String) as Map;
      expect(answer['result'], event['sig']);
      expect(answer['signature'], event['sig']);
      expect(signer.isOpen, isFalse);
    });

    test('gets a refusal when a rule rejects', () async {
      connect(
        rules: [Rule(method: 'sign_event', kind: 1, action: RuleAction.reject)],
      );
      expect(await sign(note(), method: 'query'), {'rejected': 'true'});
    });

    test('gets nothing when the user must decide', () async {
      connect();
      expect(await sign(note(), method: 'query'), isNull);
    });
  });

  test('answers a call that a rule allows without showing it', () async {
    connect(rules: [Rule(method: 'sign_event', kind: 1)]);

    final answer = sign(note());

    expect(signer.current, isNull);
    expect((await answer)!['result'], isNotNull);
  });

  test('shows the calls one by one, once in the log', () async {
    final app = connect();
    final answers = [sign(note('first')), sign(note('second'))];
    await pumpEventQueue();

    expect(await pendingCount(app), 2);
    for (final (index, content) in ['first', 'second'].indexed) {
      final call = signer.current!;
      final request = (await repository.requestLog.get(call.requestKey!))!;
      signer.hide(call);
      expect(signer.current, isNot(call));
      await repository.bunker.processRequest(
        request.originalRequest,
        decision: RequestDecision.user,
      );
      final event = (await answers[index])!['event'] as String;
      expect(jsonDecode(event)['content'], content);
    }
    expect(signer.current, isNull);
    // until the app covers it
    expect(signer.isOpen, isTrue);
  });

  test('connects an unknown app, then goes on with its call', () async {
    final answer = sign(note());
    expect(signer.current!.isLogin, isTrue);
    expect(signer.current!.account, user.publicKey);

    signer.connect(
      signer.current!,
      userPubkey: user.publicKey,
      rules: [Rule(method: 'sign_event', kind: 1)],
    );

    expect((await answer)!['result'], isNotNull);
  });

  test('refuses what it cannot run', () async {
    const rejected = {'rejected': 'true'};
    connect();

    expect(
      await sign(note(), currentUser: Bip340.generateKeyPair().publicKey),
      rejected,
    );
    expect(
      await send('open', {
        'type': 'decrypt_zap_event',
        'payload': note(),
        'currentUser': user.publicKey,
      }),
      rejected,
    );
    expect(await sign('not an event'), rejected);
    expect(signer.current, isNull);
  });

  test('forgets the calls once the app stops showing Peridot', () async {
    final app = connect();
    final answers = [
      sign(note()),
      send('open', {'type': 'get_public_key'}),
    ];
    await pumpEventQueue();
    expect(await pendingCount(app), 1);

    await send('close');
    await pumpEventQueue();

    expect(signer.isOpen, isFalse);
    expect(signer.current, isNull);
    expect(await Future.wait(answers), everyElement({'rejected': 'true'}));
    expect(await pendingCount(app), 0);
  });

  group('on screen', () {
    late GoRouter router;

    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 10; i++) {
        // the storage answers outside of the fake clock
        await tester.runAsync(() => pumpEventQueue());
        await tester.pump(const Duration(milliseconds: 150));
      }
    }

    Future<void> pumpRouter(WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      router = AppRoutes.createRouter(repository, androidSigner: signer);
      addTearDown(router.dispose);
      await tester.pumpWidget(
        RepositoryScope(
          repository: repository,
          child: MaterialApp.router(
            routerConfig: router,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
          ),
        ),
      );
      await settle(tester);
    }

    Future<void> unmount(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 6));
    }

    testWidgets('a login connects the app to the chosen account', (
      tester,
    ) async {
      final other = Bip340.generateKeyPair();
      repository.usersPubkeys.add(other.publicKey);
      repository.bunker.addPrivateKey(other.privateKey);
      await pumpRouter(tester);
      router.go(AppRoutes.logs);
      await settle(tester);

      final answer = send('open', {
        'type': 'get_public_key',
        'permissions': jsonEncode([
          {'type': 'sign_event', 'kind': 1},
          {'type': 'sign_event', 'kind': 1},
          {'type': 'sign_event', 'kind': 3},
          {'type': 'nip44_encrypt'},
          {'type': 'decrypt_zap_event'},
        ]),
      });
      await settle(tester);
      expect(find.byType(AndroidLoginPage), findsOneWidget);
      expect(find.text('Example'), findsOneWidget);
      expect(find.text(connection.package), findsOneWidget);

      // the app, then the accounts
      await tester.tap(find.byType(ListTile).at(2));
      await settle(tester);
      await tester.tap(find.widgetWithText(FilledButton, l10n.connect));
      await settle(tester);

      expect((await answer)!['result'], other.publicKey);
      final app = repository.bunker.apps.single;
      expect(app.userPubkey, other.publicKey);
      expect(app.name, 'Example');
      expect(
        [for (final rule in app.rules) (rule.method, rule.kind, rule.action)],
        [
          ('sign_event', 1, RuleAction.ask),
          ('sign_event', 3, RuleAction.ask),
          ('nip44_encrypt', null, RuleAction.allow),
        ],
      );
      expect(repository.appImages[app.id], transparentImage);

      expect(router.state.uri.path, AppRoutes.androidApp);
      await tester.runAsync(() => send('close'));
      await settle(tester);
      expect(router.state.uri.path, AppRoutes.logs);
      await unmount(tester);
    });

    testWidgets('goes back to the app of a nostrconnect:// link', (
      tester,
    ) async {
      await pumpRouter(tester);
      NostrConnectLinks(repository, router).open(
        'nostrconnect://${'a' * 64}?relay=wss://relay.example.com&secret=abc'
        '&name=linked',
      );
      await settle(tester);
      expect(find.text('linked'), findsOneWidget);

      final answer = send('open', {'type': 'get_public_key'});
      await settle(tester);
      expect(router.state.uri.path, AppRoutes.androidApp);
      await tester.runAsync(() => send('close'));
      await settle(tester);

      expect(await answer, {'rejected': 'true'});
      expect(router.state.uri.path, AppRoutes.addApplication);
      expect(find.text('linked'), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('a login keeps the rules the user already changed', (
      tester,
    ) async {
      connect(
        rules: [Rule(method: 'sign_event', kind: 1, action: RuleAction.reject)],
      );
      await pumpRouter(tester);

      final answer = send('open', {
        'type': 'get_public_key',
        'permissions': jsonEncode([
          {'type': 'sign_event', 'kind': 1},
          {'type': 'nip44_decrypt'},
        ]),
      });
      await settle(tester);
      await tester.tap(find.widgetWithText(FilledButton, l10n.connect));
      await settle(tester);

      expect((await answer)!['result'], user.publicKey);
      expect(
        {
          for (final rule in repository.bunker.apps.single.rules)
            rule.method: rule.action,
        },
        {'sign_event': RuleAction.reject, 'nip44_decrypt': RuleAction.ask},
      );
      await unmount(tester);
    });

    testWidgets('a login without any account adds one first', (tester) async {
      repository.usersPubkeys.clear();
      await pumpRouter(tester);

      final answer = send('open', {'type': 'get_public_key'});
      await settle(tester);
      expect(find.byType(AddPrivkeyPage), findsOneWidget);

      await tester.runAsync(() => repository.addAccount(user.privateKey));
      router.go(AppRoutes.applications);
      await settle(tester);
      await tester.tap(find.widgetWithText(OutlinedButton, l10n.reject));
      await settle(tester);

      expect(await answer, {'rejected': 'true'});
      expect(repository.bunker.apps, isEmpty);
      await unmount(tester);
    });

    testWidgets('a request is answered in place, locked at first', (
      tester,
    ) async {
      connect();
      await pumpRouter(tester);

      final answers = [sign(note('first')), sign(note('second'))];
      await tester.runAsync(() => pumpEventQueue());
      await tester.pump();
      await tester.runAsync(() => pumpEventQueue());
      await tester.pump();
      expect(RequestWindow.answersLocked.value, isTrue);

      await settle(tester);
      expect(find.byType(RequestPage), findsOneWidget);
      expect(find.byTooltip(l10n.manageApplication), findsNothing);
      await tester.tap(find.widgetWithText(FilledButton, l10n.allow));
      expect(RequestWindow.answersLocked.value, isTrue);

      await settle(tester);
      await tester.tap(find.widgetWithText(OutlinedButton, l10n.reject));
      await settle(tester);

      expect((await answers.first)!['result'], isNotNull);
      expect(await answers.last, {'rejected': 'true'});
      expect(find.byType(RequestPage), findsNothing);
      await unmount(tester);
    });
  });
}
