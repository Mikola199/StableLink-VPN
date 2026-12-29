// Imports direct VLESS links and HTTPS subscription documents.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../models/vless_profile.dart';
import 'vless_uri_parser.dart';

typedef SubscriptionFetcher = Future<String> Function(Uri uri);

class VlessSubscriptionImporter {
  const VlessSubscriptionImporter({
    VlessUriParser parser = const VlessUriParser(),
    SubscriptionFetcher? fetcher,
  }) : _parser = parser,
       _fetcher = fetcher;

  static const int _maxResponseBytes = 1024 * 1024;
  static const int _maxRedirects = 3;
  static const Duration _timeout = Duration(seconds: 20);

  final VlessUriParser _parser;
  final SubscriptionFetcher? _fetcher;

  Future<List<VlessProfile>> importInput(String input) async {
    final text = input.trim();
    if (text.isEmpty) {
      throw const FormatException('Вставьте ссылку или текст подписки.');
    }

    final match = RegExp(r'^([a-zA-Z][a-zA-Z0-9+.-]*):').firstMatch(text);
    final scheme = match?.group(1)?.toLowerCase();

    if (scheme == 'https') {
      final uri = Uri.tryParse(text);
      if (uri == null ||
          uri.scheme.toLowerCase() != 'https' ||
          uri.host.isEmpty ||
          uri.userInfo.isNotEmpty) {
        throw const FormatException('Некорректный HTTPS-адрес подписки.');
      }

      try {
        final payload = await (_fetcher ?? _fetchHttps)(uri).timeout(_timeout);
        return _parser.parseSubscription(payload);
      } on TimeoutException {
        throw const FormatException('Истекло время ожидания HTTPS-подписки.');
      } on HandshakeException {
        throw const FormatException(
          'Не удалось проверить TLS-сертификат сервера подписки.',
        );
      } on SocketException {
        throw const FormatException(
          'Не удалось подключиться к серверу подписки.',
        );
      } on HttpException {
        throw const FormatException('Ошибка HTTP при загрузке подписки.');
      }
    }

    if (scheme != null && scheme != 'vless') {
      throw const FormatException(
        'Поддерживаются только VLESS-ссылки и HTTPS-подписки.',
      );
    }

    return _parser.parseSubscription(text);
  }

  static Future<String> _fetchHttps(Uri initialUri) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10)
      ..idleTimeout = const Duration(seconds: 10)
      ..maxConnectionsPerHost = 2;

    try {
      var uri = initialUri;

      for (var redirects = 0; ; redirects++) {
        final request = await client.getUrl(uri).timeout(_timeout);
        request.followRedirects = false;

        final response = await request.close().timeout(_timeout);

        if ([301, 302, 303, 307, 308].contains(response.statusCode)) {
          final location = response.headers.value(HttpHeaders.locationHeader);

          if (location == null || redirects >= _maxRedirects) {
            throw const HttpException('Invalid subscription redirect.');
          }

          final nextUri = uri.resolve(location);
          if (nextUri.scheme.toLowerCase() != 'https' ||
              nextUri.host.isEmpty ||
              nextUri.userInfo.isNotEmpty) {
            throw const HttpException('Unsafe subscription redirect.');
          }

          final subscription = response.listen((_) {});
          await subscription.cancel();

          uri = nextUri;
          continue;
        }

        if (response.statusCode < 200 || response.statusCode >= 300) {
          throw HttpException(
            'Subscription HTTP status ${response.statusCode}.',
          );
        }

        if (response.contentLength > _maxResponseBytes) {
          throw const FormatException(
            'Подписка превышает допустимый размер 1 МиБ.',
          );
        }
        final bytes = await response
            .fold<List<int>>(<int>[], (collected, chunk) {
              if (collected.length + chunk.length > _maxResponseBytes) {
                throw const FormatException(
                  'Подписка превышает допустимый размер 1 МиБ.',
                );
              }
              collected.addAll(chunk);
              return collected;
            })
            .timeout(_timeout);

        try {
          return utf8.decode(bytes);
        } on FormatException {
          throw const HttpException('Subscription is not valid UTF-8.');
        }
      }
    } finally {
      client.close(force: true);
    }
  }
}
