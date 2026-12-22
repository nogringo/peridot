import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:peridot/config.dart';
import 'package:peridot/storage/secure_storage.dart';
import 'package:peridot/utils/fetch_bytes.dart';

/// Looks for a newer version of Peridot: the latest release on GitHub or, on
/// the web, the version that the site now serves.
class UpdateChecker {
  /// Null until the interface starts.
  static UpdateChecker? to;

  static const _enabledKey = 'check_for_updates';
  static const _maxBytes = 1024 * 1024;

  static final _source = kIsWeb
      ? Uri.base.resolve('version.json')
      : Uri.parse(latestReleaseApiUrl);

  final String? currentVersion;
  final Future<Uint8List?> Function(Uri uri, {required int maxBytes}) _fetch;
  final DateTime Function() _now;

  final isEnabled = ValueNotifier(true);

  /// Null while no newer version is known.
  final newVersion = ValueNotifier<String?>(null);

  DateTime? _nextCheck;
  late final AppLifecycleListener _lifecycle;

  UpdateChecker({
    this.currentVersion = appBuildName,
    this._fetch = fetchBytes,
    this._now = DateTime.now,
  });

  Future<UpdateChecker> init() async {
    isEnabled.value = await secureStorage.read(key: _enabledKey) != 'false';
    // Rather than a timer, so that Peridot asks nothing while nobody looks.
    _lifecycle = AppLifecycleListener(onResume: check);
    unawaited(check());
    return this;
  }

  Future<void> setEnabled(bool enabled) async {
    isEnabled.value = enabled;
    newVersion.value = null;
    _nextCheck = null;
    unawaited(check());
    await secureStorage.write(key: _enabledKey, value: '$enabled');
  }

  /// Does nothing when the last check is recent.
  Future<void> check() async {
    final now = _now();
    if (!isEnabled.value || (_nextCheck?.isAfter(now) ?? false)) return;
    _nextCheck = now.add(const Duration(hours: 1));

    final latest = await _fetchLatestVersion();
    if (latest == null || !isEnabled.value) return;
    _nextCheck = now.add(const Duration(days: 1));
    newVersion.value = _isNewer(latest) ? latest.join('.') : null;
  }

  Future<List<int>?> _fetchLatestVersion() async {
    try {
      final bytes = await _fetch(
        _source,
        maxBytes: _maxBytes,
      ).timeout(const Duration(seconds: 30));
      if (bytes == null) return null;
      return switch (jsonDecode(utf8.decode(bytes))) {
        {'tag_name': final String version} ||
        {'version': final String version} => _parse(version),
        _ => null,
      };
    } catch (_) {
      return null;
    }
  }

  bool _isNewer(List<int> version) {
    final current = _parse(currentVersion ?? '');
    if (current == null) return false;
    for (final (i, number) in version.indexed) {
      if (number != current[i]) return number > current[i];
    }
    return false;
  }

  static List<int>? _parse(String version) {
    final match = RegExp(r'^v?(\d+)\.(\d+)\.(\d+)$').firstMatch(version);
    return match
        ?.groups([1, 2, 3])
        .map((number) => int.parse(number!))
        .toList();
  }

  void dispose() => _lifecycle.dispose();
}
