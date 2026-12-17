import 'push_message.dart';

/// Whether the device lets the app show notifications.
enum PushPermission {
  /// Shown (Android 12 and older never ask, so they start here).
  granted,

  /// Refused, or turned off in the system settings.
  denied,

  /// Never asked yet.
  notDetermined,
}

/// The device's push channel (Firebase Cloud Messaging in the app).
///
/// A seam so tests never reach Firebase: `flutter test` uses fakes, and builds
/// without the Firebase config use [NoPushMessaging].
abstract interface class PushMessaging {
  /// False when push is not set up for this build or platform; nothing else
  /// is then called.
  bool get isAvailable;

  /// `android` or `ios`, as stored in `device_token.platform`.
  String get platform;

  Future<PushPermission> permission();

  /// Shows the system prompt when the user has not answered yet.
  Future<PushPermission> requestPermission();

  /// The device's registration token, or `null` when it has none.
  Future<String?> token();

  /// New tokens issued after [token] (FCM rotates them).
  Stream<String> get tokenRefreshes;

  /// Notifications received while the app is in the foreground, which the
  /// system does not show.
  Stream<PushMessage> get foregroundMessages;

  /// Notifications tapped while the app was running in the background.
  Stream<PushMessage> get openedMessages;

  /// The notification whose tap launched the app, if any. Answers once.
  Future<PushMessage?> initialMessage();
}

/// No push at all: tests, web, iOS for now, and builds without `FIREBASE_*`.
class NoPushMessaging implements PushMessaging {
  const NoPushMessaging();

  @override
  bool get isAvailable => false;

  @override
  String get platform => 'android';

  @override
  Future<PushPermission> permission() async => PushPermission.denied;

  @override
  Future<PushPermission> requestPermission() async => PushPermission.denied;

  @override
  Future<String?> token() async => null;

  @override
  Stream<String> get tokenRefreshes => const Stream.empty();

  @override
  Stream<PushMessage> get foregroundMessages => const Stream.empty();

  @override
  Stream<PushMessage> get openedMessages => const Stream.empty();

  @override
  Future<PushMessage?> initialMessage() async => null;
}
