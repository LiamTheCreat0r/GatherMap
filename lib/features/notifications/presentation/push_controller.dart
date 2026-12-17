import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../core/logging/logs.dart';
import '../../../core/state/base_controller.dart';
import '../domain/device_token_repository.dart';
import '../domain/push_message.dart';
import '../domain/push_messaging.dart';

/// Push notifications for the signed-in user (issue #98).
///
/// Follows the session like `FriendController`: [syncSession] is called from
/// the provider scope on every auth change. While someone is signed in and the
/// device allows notifications, the device's token is registered for them
/// (and again whenever FCM rotates it); [unregister] runs before a sign-out,
/// through `AuthController.addSignOutHook`, so the device stops receiving the
/// previous account's notifications.
///
/// The permission is asked once per install, the first time the tabs are
/// shown ([askOnce], called by `NavBarShell`); the settings page can ask again
/// through [enable].
///
/// Tapped notifications come out of [openedTargets] (and [takeInitialTarget]
/// for the one that launched the app), notifications received in the
/// foreground out of [foregroundMessages]. Both only carry notifications sent
/// to the signed-in user. Nothing here ever throws: failures are logged, since
/// push is a convenience and must never block the app.
class PushController extends BaseController {
  PushController(this._messaging, this._tokens, this._prompts);

  final PushMessaging _messaging;
  final DeviceTokenRepository _tokens;
  final PushPromptStore _prompts;

  static final _log = Logs.forClass('PushController');

  String? _userId;
  PushPermission? _permission;

  /// The token registered for [_userId], which [unregister] removes.
  String? _registeredToken;

  bool _listening = false;
  bool _initialTaken = false;
  final List<StreamSubscription<Object?>> _subscriptions = [];
  final _opened = StreamController<PushTarget>.broadcast();
  final _foreground = StreamController<PushMessage>.broadcast();

  /// False when this build has no push (no Firebase config, web, iOS for now).
  bool get isAvailable => _messaging.isAvailable;

  /// The device's answer, once known; `null` before the first check.
  PushPermission? get permission => _permission;

  /// True when notifications reach this device.
  bool get isEnabled => _permission == PushPermission.granted;

  /// The token registered for the signed-in user, if any.
  @visibleForTesting
  String? get registeredToken => _registeredToken;

  /// Where tapped notifications lead, for the signed-in user only.
  Stream<PushTarget> get openedTargets => _opened.stream;

  /// Notifications received while the app is in the foreground (the system
  /// does not show those), for the signed-in user only.
  Stream<PushMessage> get foregroundMessages => _foreground.stream;

  /// Points the controller at a new signed-in user. Called from a provider
  /// `update`, i.e. during a build, so the work starts in a microtask.
  void syncSession(String? userId) {
    if (userId == _userId) return;
    _userId = userId;
    _registeredToken = null;
    if (userId == null || !isAvailable) return;
    scheduleMicrotask(() => _start(userId));
  }

  Future<void> _start(String userId) async {
    _listen();
    final permission = await _attempt(_messaging.permission);
    if (_userId != userId || permission == null) return;
    _setPermission(permission);
    if (permission == PushPermission.granted) await _register(userId);
  }

  /// Asks for the permission the first time it is called on this install,
  /// and registers the device when it is granted. Later calls do nothing.
  Future<void> askOnce() async {
    if (!isAvailable || _userId == null) return;
    final asked = await _attempt(_prompts.hasAsked);
    if (asked ?? true) return;
    await _attempt(_prompts.markAsked);
    await enable();
  }

  /// Asks for the permission (the system only prompts when the user has not
  /// refused for good) and registers the device when it is granted.
  Future<PushPermission> enable() async {
    if (!isAvailable) return PushPermission.denied;
    final userId = _userId;
    final permission =
        await _attempt(_messaging.requestPermission) ?? PushPermission.denied;
    _setPermission(permission);
    if (permission == PushPermission.granted && userId != null) {
      await _register(userId);
    }
    return permission;
  }

  /// The target of the notification whose tap launched the app, if it was
  /// sent to the signed-in user. Answers once per launch.
  Future<PushTarget?> takeInitialTarget() async {
    if (!isAvailable || _initialTaken) return null;
    _initialTaken = true;
    final message = await _attempt(_messaging.initialMessage);
    if (message == null || !message.isFor(_userId)) return null;
    return message.target;
  }

  /// Stops sending the signed-in user's notifications to this device. Runs
  /// before a sign-out, while the session still exists.
  Future<void> unregister() async {
    final token = _registeredToken;
    if (token == null) return;
    _registeredToken = null;
    await _attempt(() => _tokens.unregister(token));
  }

  Future<void> _register(String userId) async {
    final token = await _attempt(_messaging.token);
    if (token == null || _userId != userId) return;
    await _registerToken(userId, token);
  }

  Future<void> _registerToken(String userId, String token) async {
    final done = await _attempt(() async {
      await _tokens.register(token, platform: _messaging.platform);
      return true;
    });
    if (done == true && _userId == userId) _registeredToken = token;
  }

  void _listen() {
    if (_listening) return;
    _listening = true;
    _subscriptions
      ..add(
        _messaging.tokenRefreshes.listen((token) {
          final userId = _userId;
          if (userId == null || !isEnabled) return;
          unawaited(_registerToken(userId, token));
        }, onError: _logError),
      )
      ..add(
        _messaging.foregroundMessages.listen((message) {
          if (message.isFor(_userId)) _foreground.add(message);
        }, onError: _logError),
      )
      ..add(
        _messaging.openedMessages.listen((message) {
          if (message.isFor(_userId)) _opened.add(message.target);
        }, onError: _logError),
      );
  }

  void _setPermission(PushPermission permission) {
    if (_permission == permission) return;
    _permission = permission;
    notifySafely();
  }

  /// Runs [operation], logging a failure instead of throwing it.
  Future<T?> _attempt<T>(Future<T> Function() operation) async {
    try {
      return await operation();
    } on Object catch (error, stack) {
      _logError(error, stack);
      return null;
    }
  }

  void _logError(Object error, [StackTrace? stack]) =>
      _log.warning('Push notifications', error, stack);

  @override
  void dispose() {
    for (final subscription in _subscriptions) {
      subscription.cancel();
    }
    _opened.close();
    _foreground.close();
    super.dispose();
  }
}
