import 'dart:async';

import 'package:gathermap/features/notifications/domain/device_token_repository.dart';
import 'package:gathermap/features/notifications/domain/push_message.dart';
import 'package:gathermap/features/notifications/domain/push_messaging.dart';

/// [PushMessaging] driven by the test: set [current] (the device's answer)
/// and [answer] (what the prompt returns), push messages through [opened],
/// [foreground] and [refreshes], and read [requests].
class FakePushMessaging implements PushMessaging {
  FakePushMessaging({
    this.current = PushPermission.notDetermined,
    this.answer = PushPermission.granted,
    this.deviceToken = 'token-1',
    this.initial,
  });

  PushPermission current;
  PushPermission answer;
  String? deviceToken;
  PushMessage? initial;

  /// How many times the system prompt was shown.
  int requests = 0;

  final refreshes = StreamController<String>.broadcast();
  final foreground = StreamController<PushMessage>.broadcast();
  final opened = StreamController<PushMessage>.broadcast();

  @override
  bool get isAvailable => true;

  @override
  String get platform => 'android';

  @override
  Future<PushPermission> permission() async => current;

  @override
  Future<PushPermission> requestPermission() async {
    requests++;
    if (current == PushPermission.notDetermined) current = answer;
    return current;
  }

  @override
  Future<String?> token() async => deviceToken;

  @override
  Stream<String> get tokenRefreshes => refreshes.stream;

  @override
  Stream<PushMessage> get foregroundMessages => foreground.stream;

  @override
  Stream<PushMessage> get openedMessages => opened.stream;

  @override
  Future<PushMessage?> initialMessage() async => initial;
}

/// In-memory `device_token`: token → user, like the database functions.
class FakeDeviceTokenRepository implements DeviceTokenRepository {
  FakeDeviceTokenRepository({String Function()? userId})
    : userId = userId ?? (() => 'me');

  /// Who `auth.uid()` is for the calls.
  String Function() userId;

  final Map<String, String> owners = {};

  /// Set to make the next calls fail.
  Object? error;

  @override
  Future<void> register(String token, {required String platform}) async {
    if (error case final error?) throw error;
    owners[token] = userId();
  }

  @override
  Future<void> unregister(String token) async {
    if (error case final error?) throw error;
    if (owners[token] == userId()) owners.remove(token);
  }
}

class FakePushPromptStore implements PushPromptStore {
  FakePushPromptStore({this.asked = false});

  bool asked;

  @override
  Future<bool> hasAsked() async => asked;

  @override
  Future<void> markAsked() async => asked = true;
}

/// A notification sent to [recipient] about [eventId] (an invitation) or,
/// without one, a friend request.
PushMessage pushFor(String recipient, {String? eventId}) => PushMessage(
  kind: eventId == null ? PushKind.friendRequest : PushKind.eventInvitation,
  target: eventId == null ? const OpenFriends() : OpenEvent(eventId),
  recipientId: recipient,
  title: eventId == null ? 'Demande d’ami' : 'Nouvelle invitation',
  body: eventId == null
      ? 'Camille veut vous ajouter en ami'
      : 'Camille vous invite à « Pique-nique »',
);
