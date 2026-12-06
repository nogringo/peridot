import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:peridot/config.dart';
import 'package:peridot/storage/app_storage.dart';
import 'package:peridot/storage/sembast_import.dart';
import 'package:peridot/storage/sqlite_app_storage.dart';

Future<AppStorage> openAppStorage() async {
  final documents = await getApplicationDocumentsDirectory();
  return openAppStorageIn(Directory(p.join(documents.path, 'Peridot')));
}

/// Opens the database in [directory], which the first time gets what the
/// sembast database of Peridot 1.6 and older holds there, then deletes it.
Future<AppStorage> openAppStorageIn(Directory directory) async {
  await directory.create(recursive: true);
  final sembastFile = File(p.join(directory.path, '$sembastDatabaseName.db'));
  final storage = await SqliteAppStorage.open(
    p.join(directory.path, '$storageName.sqlite'),
    initialData: () async =>
        dataFromSembast(await _readSembastRows(sembastFile)),
  );
  await _deleteImported(sembastFile);
  return storage;
}

Future<void> _deleteImported(File file) async {
  try {
    if (await file.exists()) await file.delete();
  } on FileSystemException {
    // the next launch tries again, such as once Windows no longer locks it
  }
}

Future<List<Object?>> _readSembastRows(File file) async {
  if (!await file.exists()) return const [];

  final rows = <Object?>[];
  final lines = file
      .openRead()
      .transform(utf8.decoder)
      .transform(const LineSplitter());
  await for (final line in lines) {
    try {
      rows.add(jsonDecode(line));
    } on FormatException {
      continue;
    }
  }
  return rows;
}
