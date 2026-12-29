import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:stablelink_vpn/core/import/vless_subscription_importer.dart';

void main() {
  const link =
      'vless://123e4567-e89b-12d3-a456-426614174000@example.com:443?type=tcp&security=tls#Test';

  group('VlessSubscriptionImporter', () {
    test('imports direct VLESS without network access', () async {
      var fetchCalled = false;
      final importer = VlessSubscriptionImporter(
        fetcher: (_) async {
          fetchCalled = true;
          return link;
        },
      );

      final profiles = await importer.importInput(link);

      expect(profiles, hasLength(1));
      expect(fetchCalled, isFalse);
    });

    test('downloads and parses HTTPS subscription', () async {
      Uri? requestedUri;
      final importer = VlessSubscriptionImporter(
        fetcher: (uri) async {
          requestedUri = uri;
          return link;
        },
      );

      final profiles = await importer.importInput(
        'https://subscriptions.example.net/my-subscription',
      );

      expect(requestedUri?.scheme, 'https');
      expect(requestedUri?.host, 'subscriptions.example.net');
      expect(profiles, hasLength(1));
    });

    test('rejects plain HTTP', () async {
      const importer = VlessSubscriptionImporter();

      await expectLater(
        importer.importInput('http://example.net/subscription'),
        throwsA(isA<FormatException>()),
      );
    });

    test('rejects unsupported schemes', () async {
      const importer = VlessSubscriptionImporter();

      await expectLater(
        importer.importInput('ftp://example.net/subscription'),
        throwsA(isA<FormatException>()),
      );
    });

    test('downloads and parses Base64 HTTPS subscription', () async {
      final encoded = base64.encode(utf8.encode('$link\n'));
      final importer = VlessSubscriptionImporter(fetcher: (_) async => encoded);

      final profiles = await importer.importInput(
        'https://subscriptions.example.net/base64',
      );

      expect(profiles, hasLength(1));
    });

    test('downloads and parses Base64URL HTTPS subscription', () async {
      final source = '$link\n\u00fb';
      final encoded = base64
          .encode(utf8.encode(source))
          .replaceAll('+', '-')
          .replaceAll('/', '_')
          .replaceAll('=', '');

      final importer = VlessSubscriptionImporter(fetcher: (_) async => encoded);

      final profiles = await importer.importInput(
        'https://subscriptions.example.net/base64url',
      );

      expect(profiles, hasLength(1));
    });

    test('imports multiple profiles from HTTPS subscription', () async {
      final secondLink = link.replaceFirst('example.com', 'second.example.com');

      final importer = VlessSubscriptionImporter(
        fetcher: (_) async => '$link\n$secondLink',
      );

      final profiles = await importer.importInput(
        'https://subscriptions.example.net/multiple',
      );

      expect(profiles, hasLength(2));
    });

    test('reports HTML response instead of VLESS subscription', () async {
      final importer = VlessSubscriptionImporter(
        fetcher: (_) async =>
            '<meta charset="utf-8"><style></style><script></script>',
      );

      await expectLater(
        importer.importInput('https://subscriptions.example.net/html'),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains('HTML'),
          ),
        ),
      );
    });

    test('hides timeout exception details', () async {
      final importer = VlessSubscriptionImporter(
        fetcher: (_) async => throw TimeoutException('secret-token'),
      );

      await expectLater(
        importer.importInput('https://example.net/subscription'),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            isNot(contains('secret-token')),
          ),
        ),
      );
    });

    test('hides TLS handshake exception details', () async {
      final importer = VlessSubscriptionImporter(
        fetcher: (_) async => throw HandshakeException('secret-token'),
      );

      await expectLater(
        importer.importInput('https://example.net/subscription'),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            isNot(contains('secret-token')),
          ),
        ),
      );
    });

    test('hides HTTP exception details', () async {
      final importer = VlessSubscriptionImporter(
        fetcher: (_) async => throw const HttpException('secret-token'),
      );

      await expectLater(
        importer.importInput('https://example.net/subscription'),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            isNot(contains('secret-token')),
          ),
        ),
      );
    });
    test('does not expose network exception details', () async {
      final importer = VlessSubscriptionImporter(
        fetcher: (_) async => throw const SocketException('secret-token'),
      );

      await expectLater(
        importer.importInput('https://example.net/subscription'),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            isNot(contains('secret-token')),
          ),
        ),
      );
    });
  });
}
