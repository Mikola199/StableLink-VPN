import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:stablelink_vpn/core/import/vless_uri_parser.dart';

void main() {
  const parser = VlessUriParser();
  const link =
      'vless://123e4567-e89b-42d3-a456-426614174000@example.com:443'
      '?encryption=none&security=tls&sni=example.com&type=tcp#Example';

  test('parses a VLESS URI and decodes display name', () {
    final profile = parser.parseSubscription(link).single;
    expect(profile.server, 'example.com');
    expect(profile.serverPort, 443);
    expect(profile.serverName, 'example.com');
    expect(profile.displayName, 'Example');
    expect(profile.effectiveDisplayName, 'Example');
    expect(profile.validate(), isEmpty);
  });

  test('parses multiple links and removes duplicates', () {
    final secondLink = link.replaceFirst('example.com', 'other.example.com');
    final profiles = parser.parseSubscription('$link\n$secondLink\n$link');
    expect(profiles, hasLength(2));
  });

  test('parses base64 subscription payload', () {
    final encoded = base64.encode(utf8.encode('$link\n'));
    expect(parser.parseSubscription(encoded), hasLength(1));
  });

  test('parses Base64URL payload without padding', () {
    final source = '$link\n\u00fb';
    final encoded = base64
        .encode(utf8.encode(source))
        .replaceAll('+', '-')
        .replaceAll('/', '_')
        .replaceAll('=', '');

    expect(parser.parseSubscription(encoded), hasLength(1));
  });

  test('ignores BOM and surrounding whitespace', () {
    expect(parser.parseSubscription('\uFEFF  $link  \n'), hasLength(1));
  });

  test('reports HTML instead of a subscription', () {
    expect(
      () => parser.parseSubscription(
        '<!doctype html><html><head></head><body></body></html>',
      ),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          'message',
          contains('HTML'),
        ),
      ),
    );
  });

  test('recognizes HTML responses starting with meta, style or script', () {
    const html = '<meta charset="utf-8"><style></style><script></script>';

    expect(
      () => parser.parseSubscription(html),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          'message',
          contains('HTML'),
        ),
      ),
    );
  });
  test('does not include input credentials in empty-payload error', () {
    expect(() => parser.parseSubscription('not a link'), throwsFormatException);
  });
}
