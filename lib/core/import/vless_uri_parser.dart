import 'dart:convert';

import '../models/vless_profile.dart';

/// Parses VLESS links and plain/Base64 subscription payloads.
/// Credentials must never be written to logs.
class VlessUriParser {
  const VlessUriParser();

  List<VlessProfile> parseSubscription(String input) {
    final text = input.replaceFirst('\uFEFF', '').trim();

    if (text.isEmpty) {
      throw const FormatException('Вставьте ссылку или текст подписки.');
    }

    if (_looksLikeHtml(text)) {
      throw const FormatException(
        'Сервер вернул HTML вместо VLESS-подписки. '
        'Проверьте адрес подписки у провайдера.',
      );
    }

    var candidates = _extractLinks(text);

    if (candidates.isEmpty) {
      try {
        final decoded = _decodeBase64Payload(text);
        if (decoded != null) {
          if (_looksLikeHtml(decoded)) {
            throw const FormatException(
              'Сервер вернул HTML вместо VLESS-подписки. '
              'Проверьте адрес подписки у провайдера.',
            );
          }
          candidates = _extractLinks(decoded);
        }
      } on FormatException catch (error) {
        if (error.message.startsWith('Сервер вернул HTML')) {
          rethrow;
        }
      }
    }

    if (candidates.isEmpty) {
      throw const FormatException(
        'Не найдены ссылки VLESS. Поддерживаются vless:// и Base64-подписки.',
      );
    }

    final profiles = <VlessProfile>[];
    final seen = <String>{};

    for (final link in candidates) {
      final profile = parseUri(link);
      final key = '${profile.uuid}@${profile.server}:${profile.serverPort}';
      if (seen.add(key)) profiles.add(profile);
    }

    return List<VlessProfile>.unmodifiable(profiles);
  }

  String? _decodeBase64Payload(String text) {
    final compact = text.replaceAll(RegExp(r'\s'), '');
    if (compact.isEmpty || !RegExp(r'^[A-Za-z0-9_+/=-]+$').hasMatch(compact)) {
      return null;
    }

    var normalized = compact.replaceAll('-', '+').replaceAll('_', '/');

    final remainder = normalized.length % 4;
    if (remainder == 1) return null;

    if (remainder != 0) {
      normalized += '=' * (4 - remainder);
    }

    return utf8.decode(base64.decode(normalized));
  }

  bool _looksLikeHtml(String text) => RegExp(
    r'^\s*(?:<!doctype\s+html\b|<(?:html|head|body|meta|script|style|title|iframe)\b)',
    caseSensitive: false,
  ).hasMatch(text);

  List<String> _extractLinks(String text) =>
      RegExp(r'vless://[^\s]+', caseSensitive: false)
          .allMatches(text)
          .map((m) => m.group(0)!.replaceAll(RegExp(r'[,;]+$'), ''))
          .toList();

  VlessProfile parseUri(String value) {
    final uri = Uri.tryParse(value.trim());
    if (uri == null ||
        uri.scheme.toLowerCase() != 'vless' ||
        uri.host.isEmpty ||
        uri.port < 1 ||
        uri.userInfo.isEmpty) {
      throw const FormatException(
        'Некорректная VLESS-ссылка: проверьте адрес, порт и UUID.',
      );
    }

    final uuid = Uri.decodeComponent(uri.userInfo);
    final q = uri.queryParameters;

    final securityValue = (q['security'] ?? 'tls').toLowerCase();
    final security = switch (securityValue) {
      'tls' => VlessSecurity.tls,
      'reality' => VlessSecurity.reality,
      _ => throw const FormatException('Поддерживаются только TLS и Reality.'),
    };

    final type = (q['type'] ?? 'tcp').toLowerCase();
    final transport = switch (type) {
      'tcp' => VlessTransportType.tcp,
      'ws' => VlessTransportType.websocket,
      'grpc' => VlessTransportType.grpc,
      _ => throw const FormatException('Поддерживаются TCP, WebSocket и gRPC.'),
    };

    final fragment = uri.fragment.isEmpty
        ? ''
        : Uri.decodeComponent(uri.fragment);
    final sni = q['sni'] ?? q['servername'] ?? uri.host;

    final profile = VlessProfile(
      server: uri.host,
      serverPort: uri.port,
      uuid: uuid,
      serverName: sni,
      displayName: fragment.isEmpty ? uri.host : fragment,
      security: security,
      transport: transport,
      realityPublicKey: q['pbk'],
      realityShortId: q['sid'],
      websocketPath: q['path'] ?? '/',
      websocketHeaders: q['host'] == null ? const {} : {'Host': q['host']!},
      grpcServiceName: q['serviceName'] ?? q['service_name'],
      flow: q['flow'],
      alpn: (q['alpn'] ?? '').split(',').where((e) => e.isNotEmpty).toList(),
      allowInsecure: q['allowInsecure'] == '1' || q['insecure'] == '1',
    );

    final errors = profile.validate();
    if (errors.isNotEmpty) {
      throw FormatException(
        'Профиль ${fragment.isEmpty ? uri.host : fragment}: ${errors.join(' ')}',
      );
    }

    return profile;
  }
}
