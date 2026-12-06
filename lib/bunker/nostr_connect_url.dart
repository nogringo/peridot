import 'package:dostr_core/dostr_core.dart';

class NostrConnectUrl {
  final String clientPubkey;
  final String secret;
  final List<String> relays;

  /// What the app asks for, such as `sign_event:1`. None is granted: give the
  /// accepted ones to `connectApp`.
  final List<String> requestedPermissions;
  final String? name;
  final String? url;
  final String? image;

  NostrConnectUrl({
    required this.clientPubkey,
    required this.secret,
    required this.relays,
    required this.requestedPermissions,
    this.name,
    this.url,
    this.image,
  });

  static NostrConnectUrl? tryParse(String url) {
    try {
      return NostrConnectUrl.fromUrl(url);
    } catch (_) {
      return null;
    }
  }

  factory NostrConnectUrl.fromUrl(String url) {
    // Parse nostrconnect URL according to NIP-46
    // Format: nostrconnect://<client-pubkey>?relay=<relay>&secret=<secret>&perms=<perms>&name=<name>&url=<url>&image=<image>

    if (!url.startsWith('nostrconnect://')) {
      throw FormatException('URL must start with nostrconnect://');
    }

    final uri = Uri.parse(url);
    final clientPubkey = uri.host;

    if (clientPubkey.isEmpty || clientPubkey.length != 64) {
      throw FormatException('Invalid client pubkey in URL');
    }

    // Extract relay parameters - handle both standard and concatenated formats
    final relayParams = <String>[];
    final relayValues = uri.queryParametersAll['relay'] ?? [];

    for (final relayValue in relayValues) {
      // Check if this relay value contains multiple relays concatenated with &relay=
      // This handles malformed URLs where all relays are in a single parameter
      if (relayValue.contains('&relay=')) {
        // Split by &relay= to get individual relays
        final relays = relayValue.split('&relay=');
        relayParams.addAll(relays);
      } else {
        // Standard format: each relay is a separate parameter
        relayParams.add(relayValue);
      }
    }

    final relays = <String>[...relayParams.map(RelayUrl.tryParse).nonNulls];
    if (relays.isEmpty) {
      throw FormatException('Missing required relay parameter');
    }

    // Extract required secret parameter
    final secret = uri.queryParameters['secret'];
    if (secret == null || secret.isEmpty) {
      throw FormatException('Missing required secret parameter');
    }

    final requestedPermissions = [
      for (final permission in (uri.queryParameters['perms'] ?? '').split(','))
        if (permission.trim().isNotEmpty) permission.trim(),
    ];

    String? optional(String key) {
      final value = uri.queryParameters[key]?.trim();
      return value == null || value.isEmpty ? null : value;
    }

    return NostrConnectUrl(
      clientPubkey: clientPubkey,
      secret: secret,
      relays: relays,
      requestedPermissions: requestedPermissions,
      name: optional('name'),
      url: optional('url'),
      image: optional('image'),
    );
  }
}
