import 'package:flutter/widgets.dart';
import 'package:peridot/controllers/controller.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/services/app_lock.dart';
import 'package:peridot/utils/backup_file.dart';

class BackupController extends Controller {
  final Repository repository;
  final passwordFieldController = TextEditingController();
  final repeatFieldController = TextEditingController();

  bool passwordsDiffer = false;
  bool isSaving = false;
  bool isSaved = false;
  bool hasFailed = false;

  BackupController(this.repository) {
    passwordFieldController.addListener(_onPasswordChanged);
    repeatFieldController.addListener(_onPasswordChanged);
  }

  // as the password is read to restore the backup
  String get _password => passwordFieldController.text.trim();
  String get _repeated => repeatFieldController.text.trim();

  bool get canSave => !isSaving && _password.isNotEmpty && _repeated.isNotEmpty;

  void _onPasswordChanged() {
    passwordsDiffer = false;
    update();
  }

  Future<void> save({required String dialogTitle}) async {
    if (!canSave) return;
    passwordsDiffer = _password != _repeated;
    if (passwordsDiffer) return update();

    final password = _password;
    isSaving = true;
    hasFailed = false;
    update();
    try {
      if (!(await AppLock.to?.confirmUser() ?? true)) return;
      final backup = repository.createBackup();
      isSaved = await saveBackupFile(
        await backup.encrypt(password),
        date: backup.createdAt,
        dialogTitle: dialogTitle,
      );
    } catch (_) {
      hasFailed = true;
    } finally {
      isSaving = false;
      update();
    }
  }

  @override
  void dispose() {
    passwordFieldController.dispose();
    repeatFieldController.dispose();
    super.dispose();
  }
}
