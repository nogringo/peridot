import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:peridot/config.dart';
import 'package:peridot/models/bunker_request.dart';
import 'package:peridot/storage/app_storage.dart';
import 'package:peridot/storage/open_app_storage_io.dart';
import 'package:peridot/storage/sembast_import.dart';
import 'package:peridot/storage/setting_keys.dart';

import 'app_storage_contract.dart';

const _app1 = {'appPubkey': 'app1', 'bunkerPubkey': 'bunker1'};
const _app2 = {'appPubkey': 'app2', 'bunkerPubkey': 'bunker2'};
final _pending = request('req1', minute: 1).toJson();
final _blocked = request(
  'req2',
  minute: 2,
  status: BunkerRequestStatus.blocked,
).toJson();
final _processed = request(
  'req2',
  minute: 3,
  status: BunkerRequestStatus.processed,
).toJson();

/// What the sembast io file of Peridot 1.6 looks like: a header, then one row
/// per write, the main store without a `store` field.
final _sembastLines = [
  {'version': 1, 'sembast': 1},
  {
    'key': 'default_bunker_relays',
    'value': ['wss://relay.example.com'],
  },
  {
    'key': 'user_pubkeys',
    'value': ['user1'],
  },
  {
    'key': 'app_last_used',
    'value': {'app1': 1700000000000},
  },
  {'key': 'bunker1', 'store': 'apps', 'value': _app1},
  {'key': 'bunker2', 'store': 'apps', 'value': _app2},
  {'key': 'bunker2', 'store': 'apps', 'deleted': true},
  {'key': 'req1', 'store': 'requests', 'value': _pending},
  {'key': 'req2', 'store': 'requests', 'value': _blocked},
  {'key': 'req2', 'store': 'requests', 'value': _processed},
  {'key': 'old', 'store': 'requests', 'value': _pending},
  {'key': 'old', 'store': 'requests', 'deleted': true},
  {'key': 1, 'store': 'authorized_apps', 'value': {}},
];

const _expectedSettings = {
  SettingKeys.defaultBunkerRelays: ['wss://relay.example.com'],
  SettingKeys.usersPubkeys: ['user1'],
  SettingKeys.appLastUsed: {'app1': 1700000000000},
  SettingKeys.apps: [_app1],
};

void main() {
  test('replays the rows into the settings and requests', () {
    final data = dataFromSembast(_sembastLines);

    expect(data.settings, _expectedSettings);
    expect(data.requests, [_pending, _processed]);
  });

  test('reads the deletions of sembast_web, marked with 1', () {
    final data = dataFromSembast([
      {'store': 'requests', 'key': 'req1', 'value': _pending},
      {'store': 'requests', 'key': 'req1', 'deleted': 1},
      {'store': '_main', 'key': 'user_pubkeys', 'value': []},
    ]);

    expect(data.settings, {SettingKeys.usersPubkeys: []});
    expect(data.requests, isEmpty);
  });

  test('an empty database gives nothing, not even empty apps', () {
    final data = dataFromSembast(const []);

    expect(data.settings, isEmpty);
    expect(data.requests, isEmpty);
  });

  group('first launch on desktop', () {
    late Directory directory;

    setUp(() async {
      directory = await Directory.systemTemp.createTemp('peridot_import_');
    });

    tearDown(() => directory.delete(recursive: true));

    File sembastFile() => File('${directory.path}/$sembastDatabaseName.db');

    test('imports the sembast database, then deletes it', () async {
      await sembastFile().writeAsString(
        '${_sembastLines.map(jsonEncode).join('\n')}\n',
      );

      final storage = await openAppStorageIn(directory);
      expect(await storage.readSettings(), _expectedSettings);
      final requests = await storage.findRequests(const RequestQuery());
      expect(idsOf(requests), ['req2', 'req1']);
      expect(requests.first.status, BunkerRequestStatus.processed);

      expect(await sembastFile().exists(), isFalse);

      await storage.deleteRequests([requests.last.key]);
      await storage.close();

      final reopened = await openAppStorageIn(directory);
      expect(idsOf(await reopened.findRequests(const RequestQuery())), [
        'req2',
      ]);
      await reopened.close();
    });

    test('keeps a sembast database it fails to import', () async {
      await sembastFile().writeAsBytes([0xff]);

      await expectLater(openAppStorageIn(directory), throwsFormatException);

      expect(await sembastFile().exists(), isTrue);
    });

    test('starts empty without a sembast database', () async {
      final storage = await openAppStorageIn(directory);

      expect(await storage.readSettings(), isEmpty);
      expect(await storage.countRequests(const RequestQuery()), 0);
      await storage.close();
    });
  });
}
