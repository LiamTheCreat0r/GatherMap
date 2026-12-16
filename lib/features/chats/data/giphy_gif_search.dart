import 'dart:convert';

import 'package:http/http.dart' as http;

import '../domain/gif.dart';

/// Thrown when GIPHY answers with a non-200 status.
class GifSearchException implements Exception {
  const GifSearchException(this.statusCode);

  final int statusCode;

  @override
  String toString() => 'La recherche de GIFs a échoué ($statusCode).';
}

/// [GifSearch] over the GIPHY API (https://developers.giphy.com).
///
/// The key is compile-time, like the Supabase config: `GIPHY_API_KEY` in
/// `.env`, passed with `--dart-define-from-file=.env`. Without it the app
/// offers no GIFs ([fromEnvironment] returns `null`).
class GiphyGifSearch implements GifSearch {
  GiphyGifSearch({required String apiKey, http.Client? client})
    : _apiKey = apiKey,
      _client = client ?? http.Client();

  static const String environmentKey = String.fromEnvironment('GIPHY_API_KEY');

  /// The search configured by `GIPHY_API_KEY`, or `null` when it is unset.
  static GiphyGifSearch? fromEnvironment() =>
      environmentKey.isEmpty ? null : GiphyGifSearch(apiKey: environmentKey);

  static const String _endpoint = 'https://api.giphy.com/v1/gifs';

  final String _apiKey;
  final http.Client _client;

  @override
  Future<List<Gif>> trending({int limit = 24}) =>
      _get('trending', {'limit': '$limit'});

  @override
  Future<List<Gif>> search(String query, {int limit = 24}) {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return Future.value(const []);
    return _get('search', {'q': trimmed, 'limit': '$limit', 'lang': 'fr'});
  }

  Future<List<Gif>> _get(String path, Map<String, String> params) async {
    final uri = Uri.parse('$_endpoint/$path').replace(
      queryParameters: {
        'api_key': _apiKey,
        'rating': 'pg-13',
        'bundle': 'messaging_non_clips',
        ...params,
      },
    );
    final response = await _client.get(uri);
    if (response.statusCode != 200) {
      throw GifSearchException(response.statusCode);
    }
    final body = jsonDecode(response.body);
    final data = body is Map<String, dynamic> ? body['data'] : null;
    return [
      for (final item in data is List ? data : const [])
        if (item is Map<String, dynamic>) ?parseGif(item),
    ];
  }

  /// One item of a GIPHY response, or `null` when it has no usable rendition.
  static Gif? parseGif(Map<String, dynamic> item) {
    final images = item['images'];
    if (images is! Map<String, dynamic>) return null;
    final sent = _rendition(images, 'fixed_width');
    if (sent == null || !GifRules.isAllowedUrl(sent.url)) return null;
    final preview = _rendition(images, 'fixed_width_downsampled') ?? sent;
    return Gif(
      id: '${item['id'] ?? sent.url}',
      url: sent.url,
      previewUrl: preview.url,
      title: '${item['title'] ?? ''}'.trim(),
      width: sent.width,
      height: sent.height,
    );
  }

  static ({String url, int? width, int? height})? _rendition(
    Map<String, dynamic> images,
    String name,
  ) {
    final image = images[name];
    if (image is! Map<String, dynamic>) return null;
    final url = image['url'];
    if (url is! String || url.isEmpty) return null;
    return (
      url: url,
      width: int.tryParse('${image['width']}'),
      height: int.tryParse('${image['height']}'),
    );
  }
}
