import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import '../domain/push_message.dart';
import '../domain/push_messaging.dart';

/// [PushMessaging] over Firebase Cloud Messaging, Android only for now.
///
/// Firebase only delivers: Supabase stores the tokens and decides who gets
/// what (`supabase/migrations/20261217180000_push_notifications.sql`, the
/// `send-push` Edge Function). The config is compile-time, like Supabase's:
/// `FIREBASE_API_KEY`, `FIREBASE_APP_ID`, `FIREBASE_MESSAGING_SENDER_ID` and
/// `FIREBASE_PROJECT_ID` in `.env`, so there is no `google-services.json`.
///
/// Nothing touches Firebase at construction: it is initialised on the first
/// call.
class FirebasePushMessaging implements PushMessaging {
  FirebasePushMessaging(this._options);

  static const String _apiKey = String.fromEnvironment('FIREBASE_API_KEY');
  static const String _appId = String.fromEnvironment('FIREBASE_APP_ID');
  static const String _senderId = String.fromEnvironment(
    'FIREBASE_MESSAGING_SENDER_ID',
  );
  static const String _projectId = String.fromEnvironment(
    'FIREBASE_PROJECT_ID',
  );

  /// Push for this build: FCM on Android when the four `FIREBASE_*` defines
  /// are set, [NoPushMessaging] otherwise (tests, web, iOS, local builds
  /// without the keys).
  static PushMessaging fromEnvironment() {
    final configured = [
      _apiKey,
      _appId,
      _senderId,
      _projectId,
    ].every((value) => value.isNotEmpty);
    final android = !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
    if (!configured || !android) return const NoPushMessaging();
    return FirebasePushMessaging(
      const FirebaseOptions(
        apiKey: _apiKey,
        appId: _appId,
        messagingSenderId: _senderId,
        projectId: _projectId,
      ),
    );
  }

  final FirebaseOptions _options;
  Future<FirebaseMessaging>? _ready;

  Future<FirebaseMessaging> get _messaging => _ready ??= () async {
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp(options: _options);
    }
    return FirebaseMessaging.instance;
  }();

  @override
  bool get isAvailable => true;

  @override
  String get platform => 'android';

  @override
  Future<PushPermission> permission() async {
    final settings = await (await _messaging).getNotificationSettings();
    return _permissionOf(settings.authorizationStatus);
  }

  @override
  Future<PushPermission> requestPermission() async {
    final settings = await (await _messaging).requestPermission();
    return _permissionOf(settings.authorizationStatus);
  }

  // The registration-token API, which `send-push` addresses through FCM v1's
  // `message.token`. firebase_messaging 17 deprecates it in favour of
  // registration by installation id (`register()`/`onRegistered`), which is
  // opt-in and turns this API off; tokens keep working.
  @override
  // ignore: deprecated_member_use
  Future<String?> token() async => (await _messaging).getToken();

  @override
  Stream<String> get tokenRefreshes async* {
    // ignore: deprecated_member_use
    yield* (await _messaging).onTokenRefresh;
  }

  @override
  Stream<PushMessage> get foregroundMessages async* {
    await _messaging;
    yield* FirebaseMessaging.onMessage
        .map(_toMessage)
        .where((message) => message != null)
        .cast<PushMessage>();
  }

  @override
  Stream<PushMessage> get openedMessages async* {
    await _messaging;
    yield* FirebaseMessaging.onMessageOpenedApp
        .map(_toMessage)
        .where((message) => message != null)
        .cast<PushMessage>();
  }

  @override
  Future<PushMessage?> initialMessage() async {
    final message = await (await _messaging).getInitialMessage();
    return message == null ? null : _toMessage(message);
  }

  static PushMessage? _toMessage(RemoteMessage message) => PushMessage.fromData(
    message.data,
    title: message.notification?.title,
    body: message.notification?.body,
  );

  static PushPermission _permissionOf(AuthorizationStatus status) =>
      switch (status) {
        AuthorizationStatus.authorized ||
        AuthorizationStatus.provisional => PushPermission.granted,
        AuthorizationStatus.denied ||
        AuthorizationStatus.deniedPermanently => PushPermission.denied,
        AuthorizationStatus.notDetermined => PushPermission.notDetermined,
      };
}
