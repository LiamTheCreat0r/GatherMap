import 'dart:convert';

import 'package:http/http.dart' as http;

import '../domain/gif.dart';

/// Thrown when KLIPY answers with an error.
class GifSearchException implements Exception {
  const GifSearchException(this.statusCode);

  final int statusCode;

  @override
  String toString() => 'La recherche de GIFs a échoué ($statusCode).';
}

/// [GifSearch] over the KLIPY API (https://docs.klipy.com).
///
/// The key is compile-time, like the Supabase config: `KLIPY_API_KEY` in
/// `.env`, passed with `--dart-define-from-file=.env`. Without it the app
/// offers no GIFs ([fromEnvironment] returns `null`). No user identifier is
/// sent (`customer_id` is optional).
class KlipyGifSearch implements GifSearch {
  KlipyGifSearch({required String apiKey, http.Client? client})
    : _apiKey = apiKey,
      _client = client ?? http.Client();

  static const String environmentKey = String.fromEnvironment('KLIPY_API_KEY');

  /// The search configured by `KLIPY_API_KEY`, or `null` when it is unset.
  static KlipyGifSearch? fromEnvironment() =>
      environmentKey.isEmpty ? null : KlipyGifSearch(apiKey: environmentKey);

  static const String _host = 'api.klipy.com';

  final String _apiKey;
  final http.Client _client;

  @override
  Future<List<Gif>> trending({int limit = 24}) => _get('trending', limit, {});

  @override
  Future<List<Gif>> search(String query, {int limit = 24}) {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return Future.value(const []);
    return _get('search', limit, {'q': trimmed});
  }

  Future<List<Gif>> _get(
    String path,
    int limit,
    Map<String, String> params,
  ) async {
    final uri = Uri(
      scheme: 'https',
      host: _host,
      pathSegments: ['api', 'v1', _apiKey, 'gifs', path],
      queryParameters: {
        'page': '1',
        // KLIPY accepts 8 to 50 items per page.
        'per_page': '${limit.clamp(8, 50)}',
        'locale': 'fr',
        'content_filter': 'medium',
        'format_filter': 'gif',
        ...params,
      },
    );
    final response = await _client.get(uri);
    if (response.statusCode != 200) {
      throw GifSearchException(response.statusCode);
    }
    final body = jsonDecode(response.body);
    if (body is! Map<String, dynamic> || body['result'] == false) {
      throw GifSearchException(response.statusCode);
    }
    final page = body['data'];
    final items = page is Map<String, dynamic> ? page['data'] : null;
    return [
      for (final item in items is List ? items : const [])
        if (item is Map<String, dynamic>) ?parseGif(item),
    ];
  }

  /// One item of a KLIPY response, or `null` when it is not a GIF (KLIPY
  /// mixes in ads) or has no usable rendition.
  static Gif? parseGif(Map<String, dynamic> item) {
    final type = item['type'];
    if (type != null && type != 'gif') return null;
    final file = item['file'];
    if (file is! Map<String, dynamic>) return null;
    // `sm` (~200 px wide, a few hundred KB) is what the thread shows; `md`
    // and `hd` weigh megabytes.
    final sent = _rendition(file, 'sm') ?? _rendition(file, 'md');
    if (sent == null || !GifRules.isAllowedUrl(sent.url)) return null;
    final preview = _rendition(file, 'xs') ?? sent;
    return Gif(
      id: '${item['id'] ?? item['slug'] ?? sent.url}',
      url: sent.url,
      previewUrl: preview.url,
      title: '${item['title'] ?? ''}'.trim(),
      width: sent.width,
      height: sent.height,
    );
  }

  static ({String url, int? width, int? height})? _rendition(
    Map<String, dynamic> file,
    String size,
  ) {
    final formats = file[size];
    if (formats is! Map<String, dynamic>) return null;
    final gif = formats['gif'];
    if (gif is! Map<String, dynamic>) return null;
    final url = gif['url'];
    if (url is! String || url.isEmpty) return null;
    return (
      url: url,
      width: int.tryParse('${gif['width']}'),
      height: int.tryParse('${gif['height']}'),
    );
  }
}
