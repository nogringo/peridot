import 'package:flutter/widgets.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/controllers/controller.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/models/backup.dart';
import 'package:peridot/services/notification_service.dart';
import 'package:peridot/utils/backup_file.dart';

class RestoreBackupController extends Controller {
  final Repository repository;
  final void Function() onRestored;
  final passwordFieldController = TextEditingController();

  bool isBusy = false;

  /// The system could not give the file.
  bool hasFileError = false;
  BackupError? error;

  ({String name, EncryptedBackup backup})? file;

  /// What [restore] adds, once [open] decrypted [file].
  ({Backup missing, bool hasOthers})? opened;

  RestoreBackupController(this.repository, {required this.onRestored}) {
    passwordFieldController.addListener(_onPasswordChanged);
  }

  // as the password is read to make the backup
  String get _password => passwordFieldController.text.trim();

  bool get canOpen => !isBusy && _password.isNotEmpty;

  bool get hasNip46Apps =>
      opened!.missing.apps.any((app) => app.connection is Nip46Connection);

  bool get canRestore =>
      opened!.missing.pubkeys.isNotEmpty || opened!.missing.apps.isNotEmpty;

  void _onPasswordChanged() {
    if (error == BackupError.wrongPassword) error = null;
    update();
  }

  Future<void> chooseFile({required String dialogTitle}) => _run(() async {
    file = await pickBackupFile(dialogTitle: dialogTitle) ?? file;
  });

  Future<void> open() async {
    if (!canOpen) return;
    await _run(() async {
      final backup = await file!.backup.decrypt(_password);
      opened = repository.compareBackup(backup);
    });
  }

  Future<void> restore() async {
    if (isBusy) return;
    isBusy = true;
    update();
    try {
      await repository.restoreBackup(opened!.missing);
    } finally {
      isBusy = false;
      update();
    }
    if (hasNip46Apps) {
      NotificationService.to.requestAndroidPermission().ignore();
    }
    onRestored();
  }

  Future<void> _run(Future<void> Function() action) async {
    if (isBusy) return;
    isBusy = true;
    hasFileError = false;
    error = null;
    update();
    try {
      await action();
    } on BackupException catch (e) {
      error = e.error;
      if (e.error != BackupError.wrongPassword) file = null;
    } catch (_) {
      hasFileError = true;
    } finally {
      isBusy = false;
      update();
    }
  }

  @override
  void dispose() {
    passwordFieldController.dispose();
    super.dispose();
  }
}
