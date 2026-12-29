import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:stablelink_vpn/core/engine/sing_box_config_builder.dart';
import 'package:stablelink_vpn/core/models/vless_profile.dart';

void main() {
  const builder = SingBoxConfigBuilder();

  const profile = VlessProfile(
    server: 'example.invalid',
    serverPort: 443,
    uuid: '123e4567-e89b-42d3-a456-426614174000',
    serverName: 'example.invalid',
    security: VlessSecurity.tls,
  );

  group('SingBoxConfigBuilder', () {
    test('builds VLESS and direct outbounds with proxy as final route', () {
      final config = builder.build(profile);

      final outbounds = config['outbounds'] as List;
      final proxy = outbounds[0] as Map;
      final direct = outbounds[1] as Map;
      final route = config['route'] as Map;

      expect(outbounds, hasLength(2));
      expect(proxy['type'], 'vless');
      expect(proxy['tag'], 'proxy');
      expect(direct['type'], 'direct');
      expect(direct['tag'], 'direct');
      expect(route['final'], 'proxy');
      expect(route['auto_detect_interface'], isTrue);
      final inbounds = config['inbounds'] as List;
      expect(inbounds, hasLength(1));
      final tun = inbounds.single as Map;
      expect(tun['type'], 'tun');
      expect(tun['tag'], 'tun-in');
      expect(tun['address'], <String>['172.19.0.1/30']);
      expect(tun['auto_route'], isTrue);
      expect(tun['strict_route'], isFalse);
    });

    test('supports custom unique outbound tags', () {
      final config = builder.build(
        profile,
        proxyTag: 'secure-proxy',
        directTag: 'fallback',
      );

      final outbounds = config['outbounds'] as List;
      final route = config['route'] as Map;

      expect((outbounds[0] as Map)['tag'], 'secure-proxy');
      expect((outbounds[1] as Map)['tag'], 'fallback');
      expect(route['final'], 'secure-proxy');
    });

    test('rejects invalid proxy tag', () {
      expect(
        () => builder.build(profile, proxyTag: 'bad tag'),
        throwsFormatException,
      );
    });

    test('rejects invalid direct tag', () {
      expect(
        () => builder.build(profile, directTag: 'bad/tag'),
        throwsFormatException,
      );
    });

    test('rejects duplicate tags', () {
      expect(
        () => builder.build(profile, proxyTag: 'same', directTag: 'same'),
        throwsFormatException,
      );
    });

    test('rejects invalid VLESS profile', () {
      const invalidProfile = VlessProfile(
        server: '',
        serverPort: 443,
        uuid: 'invalid',
        serverName: 'example.invalid',
        security: VlessSecurity.tls,
      );

      expect(() => builder.build(invalidProfile), throwsFormatException);
    });

    test('encodes a valid JSON configuration', () {
      final json = builder.encode(profile);
      final decoded = jsonDecode(json) as Map<String, dynamic>;

      expect(decoded['route']['final'], 'proxy');
      expect(decoded['inbounds'], hasLength(1));
      expect(decoded['outbounds'], hasLength(2));
    });
  });
}
