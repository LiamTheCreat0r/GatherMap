import 'package:image_picker/image_picker.dart';

import '../domain/chat_image.dart';

/// Takes a photo for the composer. A seam so widget tests never reach the
/// `image_picker` plugin.
abstract interface class ChatImagePicker {
  /// The photo picked from [source], or `null` when the user backed out.
  Future<ChatImage?> pick(ChatImageSource source);
}

/// [ChatImagePicker] on the device's gallery and camera. Photos are scaled
/// down and recompressed so they upload fast and stay under the bucket's
/// 5 MB limit.
class DeviceChatImagePicker implements ChatImagePicker {
  const DeviceChatImagePicker();

  /// Longest side of a sent photo, in pixels.
  static const double maxSide = 1600;

  @override
  Future<ChatImage?> pick(ChatImageSource source) async {
    final file = await ImagePicker().pickImage(
      source: switch (source) {
        ChatImageSource.gallery => ImageSource.gallery,
        ChatImageSource.camera => ImageSource.camera,
      },
      maxWidth: maxSide,
      maxHeight: maxSide,
      imageQuality: 80,
    );
    if (file == null) return null;
    return ChatImage.fromFile(
      await file.readAsBytes(),
      name: file.name,
      mimeType: file.mimeType,
    );
  }
}
