enum VlessSecurity { tls, reality }

enum VlessTransportType { tcp, websocket, grpc }

/// A validated client-side VLESS profile.
///
/// This class contains client credentials. Never write its fields or the
/// generated outbound map to diagnostic logs.
class VlessProfile {
  const VlessProfile({
    required this.server,
    required this.serverPort,
    required this.uuid,
    required this.serverName,
    required this.security,
    this.displayName = '',
    this.transport = VlessTransportType.tcp,
    this.realityPublicKey,
    this.realityShortId,
    this.websocketPath = '/',
    this.websocketHeaders = const <String, String>{},
    this.grpcServiceName,
    this.flow,
    this.alpn = const <String>[],
    this.allowInsecure = false,
  });

  final String server;
  final int serverPort;
  final String uuid;
  final String serverName;

  /// Human-readable profile name, independent of TLS SNI.
  final String displayName;

  /// Falls back to the server address for legacy profiles.
  String get effectiveDisplayName => displayName.isEmpty ? server : displayName;

  final VlessSecurity security;
  final VlessTransportType transport;

  final String? realityPublicKey;
  final String? realityShortId;

  final String websocketPath;
  final Map<String, String> websocketHeaders;
  final String? grpcServiceName;

  final String? flow;
  final List<String> alpn;

  /// Certificate verification remains enabled unless explicitly overridden.
  final bool allowInsecure;

  List<String> validate() {
    final errors = <String>[];

    if (server.isEmpty ||
        server.trim() != server ||
        server.contains(RegExp(r'\s')) ||
        server.contains('://') ||
        server.contains('/')) {
      errors.add('Invalid server address.');
    }

    if (serverPort < 1 || serverPort > 65535) {
      errors.add('Server port must be between 1 and 65535.');
    }

    if (!RegExp(
      r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-8][0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$',
    ).hasMatch(uuid)) {
      errors.add('UUID must use canonical UUID format.');
    }

    if (serverName.isEmpty ||
        serverName.trim() != serverName ||
        serverName.contains(RegExp(r'\s')) ||
        serverName.contains('/') ||
        serverName.contains('://')) {
      errors.add('Invalid TLS server name.');
    }

    if (flow != null && flow != 'xtls-rprx-vision') {
      errors.add('Unsupported VLESS flow.');
    }

    if (flow != null && transport != VlessTransportType.tcp) {
      errors.add('VLESS Vision flow requires TCP transport.');
    }

    if (security == VlessSecurity.reality) {
      final key = realityPublicKey;
      final shortId = realityShortId;

      if (key == null || !RegExp(r'^[A-Za-z0-9_-]{43,44}$').hasMatch(key)) {
        errors.add('Reality public key must be a Base64URL key.');
      }

      if (shortId == null || !RegExp(r'^[0-9a-fA-F]{0,8}$').hasMatch(shortId)) {
        errors.add('Reality short ID must contain 0 to 8 hex characters.');
      }
    } else {
      if (realityPublicKey != null || realityShortId != null) {
        errors.add('Reality parameters cannot be used with ordinary TLS.');
      }
    }

    if (transport == VlessTransportType.websocket) {
      if (!websocketPath.startsWith('/')) {
        errors.add('WebSocket path must start with /.');
      }

      for (final entry in websocketHeaders.entries) {
        if (entry.key.isEmpty ||
            entry.key.contains('\r') ||
            entry.key.contains('\n') ||
            entry.value.contains('\r') ||
            entry.value.contains('\n')) {
          errors.add('Invalid WebSocket header.');
          break;
        }
      }
    }

    if (transport == VlessTransportType.grpc &&
        (grpcServiceName == null ||
            grpcServiceName!.isEmpty ||
            grpcServiceName!.trim() != grpcServiceName)) {
      errors.add('gRPC service name is required.');
    }

    final seenAlpn = <String>{};
    for (final protocol in alpn) {
      if (protocol.isEmpty ||
          protocol.trim() != protocol ||
          !seenAlpn.add(protocol)) {
        errors.add('ALPN values must be non-empty and unique.');
        break;
      }
    }

    return List<String>.unmodifiable(errors);
  }

  /// Builds a sing-box VLESS outbound object.
  ///
  /// Throws [FormatException] instead of generating an invalid configuration.
  Map<String, Object?> toOutboundMap({String tag = 'proxy'}) {
    final tagIsValid = RegExp(r'^[A-Za-z0-9._-]{1,64}$').hasMatch(tag);
    if (!tagIsValid) {
      throw const FormatException('Invalid outbound tag.');
    }

    final errors = validate();
    if (errors.isNotEmpty) {
      throw FormatException(errors.join(' '));
    }

    final tls = <String, Object?>{
      'enabled': true,
      'server_name': serverName,
      'insecure': allowInsecure,
    };

    if (alpn.isNotEmpty) {
      tls['alpn'] = List<String>.of(alpn);
    }

    if (security == VlessSecurity.reality) {
      tls['reality'] = <String, Object?>{
        'enabled': true,
        'public_key': realityPublicKey,
        'short_id': realityShortId,
      };
    }

    final outbound = <String, Object?>{
      'type': 'vless',
      'tag': tag,
      'server': server,
      'server_port': serverPort,
      'uuid': uuid,
      'tls': tls,
    };

    if (flow != null) {
      outbound['flow'] = flow;
    }

    switch (transport) {
      case VlessTransportType.tcp:
        // Native TCP is the default; no transport object is required.
        break;

      case VlessTransportType.websocket:
        outbound['transport'] = <String, Object?>{
          'type': 'ws',
          'path': websocketPath,
          if (websocketHeaders.isNotEmpty)
            'headers': Map<String, String>.of(websocketHeaders),
        };

      case VlessTransportType.grpc:
        outbound['transport'] = <String, Object?>{
          'type': 'grpc',
          'service_name': grpcServiceName,
        };
    }

    return outbound;
  }

  /// Safe summary for UI and diagnostics. Does not expose credentials.
  String get safeSummary =>
      '$server:$serverPort · ${security.name} · ${transport.name}';
}
