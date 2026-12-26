import 'dart:convert';
import 'dart:typed_data';

import 'package:dostr_bip340/dostr_bip340.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart'
    show FlutterSecureStorage;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/l10n/app_localizations_en.dart';
import 'package:peridot/routes/app_routes.dart';
import 'package:peridot/screens/settings/controllers/settings_controller.dart';
import 'package:peridot/services/notification_service.dart';
import 'package:peridot/storage/sqlite_app_storage.dart';

import '../helpers/fixtures.dart';

final l10n = AppLocalizationsEn();

/// Keeps the saved file in memory, for the user to pick.
class FakeFilePicker extends FilePickerPlatform {
  Uint8List? file;
  bool givesUp = false;
  bool fails = false;

  @override
  Future<Uri?> saveFile({
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
    String? dialogTitle,
    String? initialDirectory,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileSaving,
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    if (fails) throw StateError('no dialog');
    if (givesUp) return null;
    file = bytes;
    return Uri.file('/$fileName');
  }

  @override
  Future<PlatformFile?> pickFile({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async => file == null ? null : FakeFile(file!);
}

final class FakeFile extends PlatformFile {
  final Uint8List bytes;

  FakeFile(this.bytes);

  @override
  String get name => 'peridot.json';

  @override
  Uri get uri => Uri.file('/peridot.json');

  @override
  get xFile => throw UnimplementedError();

  @override
  int? lengthSync() => bytes.length;

  @override
  Future<int?> length() async => bytes.length;

  @override
  Future<Uint8List> readAsBytes() async => bytes;

  @override
  Stream<Uint8List> readAsByteStream() => Stream.value(bytes);
}

void main() {
  final account = Bip340.generateKeyPair();
  final bunkerKey = Bip340.generateKeyPair();
  late FakeFilePicker picker;
  late GoRouter router;

  setUpAll(() {
    SettingsController.to = SettingsController(testRepository());
    NotificationService.to = NotificationService();
  });

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    FilePickerPlatform.instance = picker = FakeFilePicker();
  });

  Future<Repository> newRepository(WidgetTester tester) async {
    final repository = testRepository();
    await tester.runAsync(() => repository.open(SqliteAppStorage.inMemory()));
    return repository;
  }

  Future<Repository> usedRepository(WidgetTester tester) async {
    final repository = await newRepository(tester);
    await tester.runAsync(() => repository.addAccount(account.privateKey));
    await repository.renameAccount(account.publicKey, 'Work');
    repository.bunker.addAll(
      privateKeys: [bunkerKey.privateKey],
      apps: [
        app(
          appPubkey: Bip340.generateKeyPair().publicKey,
          bunkerPubkey: bunkerKey.publicKey,
          userPubkey: account.publicKey,
          name: 'Alpha',
        ),
      ],
    );
    return repository;
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> show(
    WidgetTester tester,
    Repository repository,
    String location,
  ) async {
    tester.view.physicalSize = const Size(500, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    router = AppRoutes.createRouter(repository)..go(location);
    await tester.pumpWidget(
      RepositoryScope(
        key: UniqueKey(),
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

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.tap(find.text(text).last);
    await settle(tester);
  }

  /// Taps a button that encrypts or decrypts, outside of the fake clock.
  Future<void> tapAndWait(WidgetTester tester, String text) async {
    await tester.tap(find.text(text).last);
    await tester.pump();
    while (find.byType(LinearProgressIndicator).evaluate().isNotEmpty) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
    }
    await settle(tester);
  }

  // The profile widgets query metadata, which keeps timers.
  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 6));
  }

  Future<void> save(WidgetTester tester, {String password = 'right'}) async {
    await tester.enterText(find.byType(TextField).first, password);
    await tester.enterText(find.byType(TextField).last, password);
    await tester.pump();
    await tapAndWait(tester, l10n.saveBackup);
  }

  testWidgets('a new Peridot restores the backup of another', (tester) async {
    await show(tester, await usedRepository(tester), AppRoutes.settings);
    await tap(tester, l10n.backUpPeridot);
    await save(tester);
    expect(find.text(l10n.backupSaved), findsOneWidget);
    await unmount(tester);

    final repository = await newRepository(tester);
    await show(tester, repository, AppRoutes.applications);
    expect(router.state.uri.path, AppRoutes.addPrivkey);
    await tap(tester, l10n.restore);
    await tap(tester, l10n.chooseFile);
    expect(find.text('peridot.json'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'wrong');
    await tester.pump();
    await tapAndWait(tester, l10n.openBackup);
    expect(find.text(l10n.wrongPassword), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'right');
    await tester.pump();
    expect(find.text(l10n.wrongPassword), findsNothing);
    await tapAndWait(tester, l10n.openBackup);
    expect(find.text('Alpha'), findsOneWidget);
    expect(find.text('Work'), findsOneWidget);
    expect(find.text(l10n.restoreAppsWarning), findsOneWidget);
    expect(repository.usersPubkeys, isEmpty);

    await tapAndWait(tester, l10n.restore);
    expect(repository.usersPubkeys, {account.publicKey});
    expect(repository.accountNames, {account.publicKey: 'Work'});
    expect(repository.bunker.apps.single.name, 'Alpha');
    expect(router.state.uri.path, AppRoutes.applications);
    await unmount(tester);
  });

  testWidgets('a backup with nothing new has nothing to restore', (
    tester,
  ) async {
    final repository = await usedRepository(tester);
    await show(tester, repository, AppRoutes.backup);
    await save(tester);

    router.go(AppRoutes.restoreBackup);
    await settle(tester);
    await tap(tester, l10n.chooseFile);
    await tester.enterText(find.byType(TextField), 'right');
    await tester.pump();
    await tapAndWait(tester, l10n.openBackup);

    expect(find.text(l10n.nothingToRestore), findsOneWidget);
    expect(find.text(l10n.restore), findsNothing);
    await unmount(tester);
  });

  testWidgets('different passwords save nothing', (tester) async {
    await show(tester, await usedRepository(tester), AppRoutes.backup);
    await tester.enterText(find.byType(TextField).first, 'right');
    await tester.enterText(find.byType(TextField).last, 'rigth');
    await tester.pump();
    await tapAndWait(tester, l10n.saveBackup);

    expect(find.text(l10n.passwordsDiffer), findsOneWidget);
    expect(picker.file, isNull);
    await unmount(tester);
  });

  testWidgets('a backup that is not saved does not look saved', (tester) async {
    await show(tester, await usedRepository(tester), AppRoutes.backup);
    picker.givesUp = true;
    await save(tester);
    expect(find.text(l10n.backupSaved), findsNothing);
    expect(find.text(l10n.fileError), findsNothing);

    picker.fails = true;
    await save(tester);
    expect(find.text(l10n.backupSaved), findsNothing);
    expect(find.text(l10n.fileError), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('another file is refused', (tester) async {
    await show(tester, await usedRepository(tester), AppRoutes.restoreBackup);
    picker.file = utf8.encode('hello');
    await tap(tester, l10n.chooseFile);

    expect(find.text(l10n.notABackup), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    await unmount(tester);
  });
}
