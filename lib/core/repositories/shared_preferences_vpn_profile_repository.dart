import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/vless_profile.dart';

class StoredVlessProfile {
  const StoredVlessProfile({
    required this.id,
    required this.name,
    required this.profile,
  });
  final String id;
  final String name;
  final VlessProfile profile;
}

class SharedPreferencesVpnProfileRepository {
  SharedPreferencesVpnProfileRepository(this._preferences);
  static const _key = 'stablelink.vless.profiles.v1';
  final SharedPreferences _preferences;

  List<StoredVlessProfile> loadAll() {
    final raw = _preferences.getString(_key);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw) as List<dynamic>;
      return decoded
          .map((item) {
            final map = item as Map<String, dynamic>;
            return StoredVlessProfile(
              id: map['id'] as String,
              name: map['name'] as String,
              profile: _profileFromMap(map['profile'] as Map<String, dynamic>),
            );
          })
          .toList(growable: false);
    } catch (_) {
      // Corrupt local data must not prevent application startup.
      return const [];
    }
  }

  Future<void> saveAll(List<StoredVlessProfile> profiles) async {
    final data = profiles
        .map(
          (entry) => {
            'id': entry.id,
            'name': entry.name,
            'profile': _profileToMap(entry.profile),
          },
        )
        .toList();
    await _preferences.setString(_key, jsonEncode(data));
  }

  Map<String, dynamic> _profileToMap(VlessProfile p) => {
    'server': p.server,
    'port': p.serverPort,
    'uuid': p.uuid,
    'serverName': p.serverName,
    'displayName': p.displayName,
    'security': p.security.name,
    'transport': p.transport.name,
    'publicKey': p.realityPublicKey,
    'shortId': p.realityShortId,
    'wsPath': p.websocketPath,
    'wsHeaders': p.websocketHeaders,
    'grpc': p.grpcServiceName,
    'flow': p.flow,
    'alpn': p.alpn,
    'insecure': p.allowInsecure,
  };

  VlessProfile _profileFromMap(Map<String, dynamic> m) => VlessProfile(
    server: m['server'] as String,
    serverPort: m['port'] as int,
    uuid: m['uuid'] as String,
    serverName: m['serverName'] as String,
    displayName: m['displayName'] as String? ?? '',
    security: VlessSecurity.values.byName(m['security'] as String),
    transport: VlessTransportType.values.byName(m['transport'] as String),
    realityPublicKey: m['publicKey'] as String?,
    realityShortId: m['shortId'] as String?,
    websocketPath: m['wsPath'] as String? ?? '/',
    websocketHeaders: Map<String, String>.from(m['wsHeaders'] as Map? ?? {}),
    grpcServiceName: m['grpc'] as String?,
    flow: m['flow'] as String?,
    alpn: List<String>.from(m['alpn'] as List? ?? const []),
    allowInsecure: m['insecure'] as bool? ?? false,
  );
}
