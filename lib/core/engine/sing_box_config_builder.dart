import 'dart:convert';

import '../models/vless_profile.dart';

/// Builds a Windows system-TUN configuration for sing-box 1.10+.
///
/// Building this map is side-effect free. It does not start sing-box, create
/// an interface, change routes, configure DNS, or request elevation.
class SingBoxConfigBuilder {
  const SingBoxConfigBuilder();

  static final RegExp _tagPattern = RegExp(r'^[A-Za-z0-9._-]{1,64}$');

  Map<String, Object?> build(
    VlessProfile profile, {
    String proxyTag = 'proxy',
    String directTag = 'direct',
  }) {
    if (!_tagPattern.hasMatch(proxyTag) || !_tagPattern.hasMatch(directTag)) {
      throw const FormatException('Invalid outbound tag.');
    }

    if (proxyTag == directTag) {
      throw const FormatException('Outbound tags must be unique.');
    }

    final proxy = profile.toOutboundMap(tag: proxyTag);

    return <String, Object?>{
      'inbounds': <Map<String, Object?>>[
        <String, Object?>{
          'type': 'tun',
          'tag': 'tun-in',
          'address': <String>['172.19.0.1/30'],
          'auto_route': true,
          // Keep strict routing disabled initially to avoid breaking unrelated
          // Windows applications. DNS leak protection requires a separately
          // verified DNS policy before strict_route can be enabled.
          'strict_route': false,
        },
      ],
      'outbounds': <Map<String, Object?>>[
        proxy,
        <String, Object?>{'type': 'direct', 'tag': directTag},
      ],
      'route': <String, Object?>{
        'auto_detect_interface': true,
        'final': proxyTag,
      },
    };
  }

  String encode(
    VlessProfile profile, {
    String proxyTag = 'proxy',
    String directTag = 'direct',
  }) {
    return jsonEncode(build(profile, proxyTag: proxyTag, directTag: directTag));
  }
}
