import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:stablelink_vpn/core/models/vless_profile.dart';

const testUuid = 'bf000d23-0752-40b4-affe-68f7707a9661';
const testRealityKey = 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA';

VlessProfile makeProfile({
  VlessSecurity security = VlessSecurity.tls,
  VlessTransportType transport = VlessTransportType.tcp,
  String? publicKey,
  String? shortId,
  String? flow,
  String? grpcServiceName,
}) {
  return VlessProfile(
    server: 'vpn.example.com',
    serverPort: 443,
    uuid: testUuid,
    serverName: 'cdn.example.com',
    security: security,
    transport: transport,
    realityPublicKey: publicKey,
    realityShortId: shortId,
    flow: flow,
    grpcServiceName: grpcServiceName,
  );
}

void main() {
  group('VlessProfile validation', () {
    test('accepts a valid TLS profile', () {
      expect(makeProfile().validate(), isEmpty);
    });

    test('accepts a valid Reality profile', () {
      final profile = makeProfile(
        security: VlessSecurity.reality,
        publicKey: testRealityKey,
        shortId: '0123abcd',
      );

      expect(profile.validate(), isEmpty);
    });

    test('rejects invalid port', () {
      final profile = VlessProfile(
        server: 'vpn.example.com',
        serverPort: 70000,
        uuid: testUuid,
        serverName: 'cdn.example.com',
        security: VlessSecurity.tls,
      );

      expect(profile.validate(), isNotEmpty);
    });

    test('rejects malformed UUID', () {
      final profile = VlessProfile(
        server: 'vpn.example.com',
        serverPort: 443,
        uuid: 'not-a-uuid',
        serverName: 'cdn.example.com',
        security: VlessSecurity.tls,
      );

      expect(profile.validate(), isNotEmpty);
    });

    test('rejects Reality without public key', () {
      final profile = makeProfile(security: VlessSecurity.reality, shortId: '');

      expect(profile.validate(), isNotEmpty);
    });

    test('rejects Reality short ID longer than eight hex characters', () {
      final profile = makeProfile(
        security: VlessSecurity.reality,
        publicKey: testRealityKey,
        shortId: '0123456789',
      );

      expect(profile.validate(), isNotEmpty);
    });

    test('rejects Reality parameters in TLS profile', () {
      final profile = makeProfile(
        security: VlessSecurity.tls,
        publicKey: testRealityKey,
        shortId: '',
      );

      expect(profile.validate(), isNotEmpty);
    });

    test('rejects Vision flow with WebSocket', () {
      final profile = makeProfile(
        transport: VlessTransportType.websocket,
        flow: 'xtls-rprx-vision',
      );

      expect(profile.validate(), isNotEmpty);
    });
  });

  group('VlessProfile outbound generation', () {
    test('generates TLS outbound with certificate verification enabled', () {
      final outbound = makeProfile().toOutboundMap();

      expect(outbound['type'], 'vless');
      expect(outbound['server'], 'vpn.example.com');
      expect(outbound['server_port'], 443);
      expect(outbound['uuid'], testUuid);

      final tls = outbound['tls']! as Map<String, Object?>;
      expect(tls['enabled'], isTrue);
      expect(tls['server_name'], 'cdn.example.com');
      expect(tls['insecure'], isFalse);
      expect(tls.containsKey('reality'), isFalse);
    });

    test('generates Reality inside TLS object', () {
      final outbound = makeProfile(
        security: VlessSecurity.reality,
        publicKey: testRealityKey,
        shortId: '0123abcd',
      ).toOutboundMap();

      final tls = outbound['tls']! as Map<String, Object?>;
      final reality = tls['reality']! as Map<String, Object?>;

      expect(tls['enabled'], isTrue);
      expect(reality['enabled'], isTrue);
      expect(reality['public_key'], testRealityKey);
      expect(reality['short_id'], '0123abcd');
    });

    test('does not emit transport for native TCP', () {
      final outbound = makeProfile().toOutboundMap();

      expect(outbound.containsKey('transport'), isFalse);
    });

    test('generates WebSocket transport', () {
      final outbound = makeProfile(transport: VlessTransportType.websocket)
          .toOutboundMap();

      final transport = outbound['transport']! as Map<String, Object?>;
      expect(transport['type'], 'ws');
      expect(transport['path'], '/');
    });

    test('generates gRPC transport', () {
      final outbound = makeProfile(
        transport: VlessTransportType.grpc,
        grpcServiceName: 'TunnelService',
      ).toOutboundMap();

      final transport = outbound['transport']! as Map<String, Object?>;
      expect(transport['type'], 'grpc');
      expect(transport['service_name'], 'TunnelService');
    });

    test('rejects invalid outbound tag', () {
      expect(
        () => makeProfile().toOutboundMap(tag: 'bad tag'),
        throwsFormatException,
      );
    });

    test('rejects invalid profile instead of generating JSON', () {
      final profile = VlessProfile(
        server: 'vpn.example.com',
        serverPort: 0,
        uuid: testUuid,
        serverName: 'cdn.example.com',
        security: VlessSecurity.tls,
      );

      expect(profile.toOutboundMap, throwsFormatException);
    });

    test('safe summary does not contain UUID or Reality key', () {
      final profile = makeProfile(
        security: VlessSecurity.reality,
        publicKey: testRealityKey,
        shortId: '0123',
      );

      expect(profile.safeSummary, contains('vpn.example.com'));
      expect(profile.safeSummary, isNot(contains(testUuid)));
      expect(profile.safeSummary, isNot(contains(testRealityKey)));
    });

    test('outbound can be JSON encoded', () {
      final json = jsonEncode(makeProfile().toOutboundMap());

      expect(json, contains('"type":"vless"'));
      expect(json, contains('"insecure":false'));
    });
  });
}
