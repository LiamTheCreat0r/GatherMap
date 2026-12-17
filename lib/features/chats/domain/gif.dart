/// One GIF a search returned.
class Gif {
  const Gif({
    required this.id,
    required this.url,
    required this.previewUrl,
    this.title = '',
    this.width,
    this.height,
  });

  final String id;

  /// What is sent and shown in the thread.
  final String url;

  /// A lighter rendition for the picker grid.
  final String previewUrl;
  final String title;
  final int? width;
  final int? height;

  /// Width over height, when known.
  double? get aspectRatio {
    final w = width;
    final h = height;
    if (w == null || h == null || w <= 0 || h <= 0) return null;
    return w / h;
  }
}

/// Finds GIFs to send (KLIPY in the app).
abstract interface class GifSearch {
  /// What is popular right now, shown before anything is typed.
  Future<List<Gif>> trending({int limit});

  /// GIFs matching [query]; empty for a blank query.
  Future<List<Gif>> search(String query, {int limit});
}

/// Which GIF addresses a message may carry.
abstract final class GifRules {
  /// KLIPY's media host: the only one a new GIF may come from (the
  /// `message_kind_shape` check).
  static final RegExp _allowed = RegExp(r'^https://static\.klipy\.com/');

  /// GIPHY, the previous provider: its GIFs already sent are still shown.
  static final RegExp _legacy = RegExp(
    r'^https://(media[0-9]*|i)\.giphy\.com/',
  );

  static const int maxUrlLength = 500;

  /// Whether a GIF at [url] may be sent.
  static bool isAllowedUrl(String url) =>
      url.length <= maxUrlLength && _allowed.hasMatch(url);

  /// Whether a stored GIF at [url] is shown as a GIF (else as plain text).
  static bool isDisplayableUrl(String url) =>
      isAllowedUrl(url) ||
      (url.length <= maxUrlLength && _legacy.hasMatch(url));
}
