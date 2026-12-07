import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:peridot/models/backup.dart';

/// Far more than a backup takes, for a large file picked by mistake.
const _maxBytes = 32 * 1024 * 1024;

/// Asks the user where to save [content], made by [Backup.encrypt] at [date].
/// Returns false when they give up.
Future<bool> saveBackupFile(
  String content, {
  required DateTime date,
  required String dialogTitle,
}) async {
  final uri = await FilePicker.saveFile(
    fileName: 'peridot-${date.toIso8601String().substring(0, 10)}.json',
    bytes: utf8.encode(content),
    mimeType: 'application/json',
    dialogTitle: dialogTitle,
  );
  return uri != null;
}

/// Asks the user for a backup file. Null when they give up. Throws a
/// [BackupException] when it is not one, see [EncryptedBackup.parse].
Future<({String name, EncryptedBackup backup})?> pickBackupFile({
  required String dialogTitle,
}) async {
  // any type: Android filters none of them reliably
  final file = await FilePicker.pickFile(dialogTitle: dialogTitle);
  if (file == null) return null;

  final bytes = BytesBuilder(copy: false);
  await for (final chunk in file.readAsByteStream()) {
    bytes.add(chunk);
    if (bytes.length > _maxBytes) {
      throw const BackupException(BackupError.notABackup);
    }
  }
  final content = utf8.decode(bytes.takeBytes(), allowMalformed: true);
  return (name: file.name, backup: EncryptedBackup.parse(content));
}
