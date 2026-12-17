import 'dart:typed_data';

/// A photo picked on the device, waiting to be sent.
class ChatImage {
  const ChatImage({required this.bytes, required this.mimeType});

  /// Builds one from a file [name] when the platform gave no MIME type.
  factory ChatImage.fromFile(
    Uint8List bytes, {
    required String name,
    String? mimeType,
  }) => ChatImage(
    bytes: bytes,
    mimeType: mimeType != null && mimeType.startsWith('image/')
        ? mimeType
        : mimeTypeFor(name),
  );

  final Uint8List bytes;

  /// `image/jpeg`, `image/png`, … as stored with the file.
  final String mimeType;

  /// File extension matching [mimeType], without the dot.
  String get extension => switch (mimeType) {
    'image/png' => 'png',
    'image/webp' => 'webp',
    'image/gif' => 'gif',
    'image/heic' => 'heic',
    'image/heif' => 'heif',
    _ => 'jpg',
  };

  /// The MIME type of a file called [name]; JPEG when it cannot tell.
  static String mimeTypeFor(String name) {
    final dot = name.lastIndexOf('.');
    final extension = dot < 0 ? '' : name.substring(dot + 1).toLowerCase();
    return switch (extension) {
      'png' => 'image/png',
      'webp' => 'image/webp',
      'gif' => 'image/gif',
      'heic' => 'image/heic',
      'heif' => 'image/heif',
      _ => 'image/jpeg',
    };
  }
}

/// Where the composer takes a photo from.
enum ChatImageSource { gallery, camera }
