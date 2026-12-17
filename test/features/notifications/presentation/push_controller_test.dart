import 'package:flutter_test/flutter_test.dart';
import 'package:gathermap/features/notifications/domain/push_message.dart';
import 'package:gathermap/features/notifications/domain/push_messaging.dart';
import 'package:gathermap/features/notifications/presentation/push_controller.dart';

import '../../../support/fake_push.dart';

/// Lets the microtasks queued by the controller run.
Future<void> settle() => Future<void>.delayed(Duration.zero);

void main() {
  late FakePushMessaging messaging;
  late FakeDeviceTokenRepository tokens;
  late FakePushPromptStore prompts;
  late String signedIn;

  PushController controller() {
    final push = PushController(messaging, tokens, prompts);
    addTearDown(push.dispose);
    return push;
  }

  setUp(() {
    messaging = FakePushMessaging();
    signedIn = 'me';
    tokens = FakeDeviceTokenRepository(userId: () => signedIn);
    prompts = FakePushPromptStore();
  });

  group('on sign-in', () {
    test('registers the device when notifications are allowed', () async {
      messaging.current = PushPermission.granted;
      final push = controller()..syncSession('me');
      await settle();

      expect(push.isEnabled, isTrue);
      expect(tokens.owners, {'token-1': 'me'});
      expect(push.registeredToken, 'token-1');
      expect(messaging.requests, 0, reason: 'never prompts by itself');
    });

    test('registers nothing before the permission is given', () async {
      final push = controller()..syncSession('me');
      await settle();

      expect(push.permission, PushPermission.notDetermined);
      expect(tokens.owners, isEmpty);
    });

    test('does nothing without push on this build', () async {
      final push = PushController(const NoPushMessaging(), tokens, prompts)
        ..syncSession('me');
      addTearDown(push.dispose);
      await settle();
      await push.askOnce();

      expect(push.isAvailable, isFalse);
      expect(push.permission, isNull);
      expect(tokens.owners, isEmpty);
      expect(prompts.asked, isFalse);
    });

    test('a registration failure is only logged', () async {
      messaging.current = PushPermission.granted;
      tokens.error = Exception('offline');
      final push = controller()..syncSession('me');
      await settle();

      expect(push.registeredToken, isNull);
      expect(push.error, isNull);
    });
  });

  group('askOnce', () {
    test('asks the first time, then never again', () async {
      final push = controller()..syncSession('me');
      await settle();

      await push.askOnce();
      expect(messaging.requests, 1);
      expect(prompts.asked, isTrue);
      expect(push.isEnabled, isTrue);
      expect(tokens.owners, {'token-1': 'me'});

      await push.askOnce();
      expect(messaging.requests, 1);
    });

    test('a refusal registers nothing', () async {
      messaging.answer = PushPermission.denied;
      final push = controller()..syncSession('me');
      await settle();

      await push.askOnce();
      expect(push.permission, PushPermission.denied);
      expect(tokens.owners, isEmpty);
    });

    test('does not ask when this install already asked', () async {
      prompts.asked = true;
      final push = controller()..syncSession('me');
      await settle();

      await push.askOnce();
      expect(messaging.requests, 0);
    });

    test('does not ask while signed out', () async {
      final push = controller();
      await push.askOnce();
      expect(messaging.requests, 0);
      expect(prompts.asked, isFalse);
    });
  });

  test('enable asks again and registers on a yes', () async {
    final push = controller()..syncSession('me');
    await settle();

    expect(await push.enable(), PushPermission.granted);
    expect(tokens.owners, {'token-1': 'me'});
  });

  test('a rotated token is registered again', () async {
    messaging.current = PushPermission.granted;
    controller().syncSession('me');
    await settle();

    messaging.refreshes.add('token-2');
    await settle();

    expect(tokens.owners, {'token-1': 'me', 'token-2': 'me'});
  });

  group('signing out', () {
    test('unregister removes the device from the account', () async {
      messaging.current = PushPermission.granted;
      final push = controller()..syncSession('me');
      await settle();

      await push.unregister();
      expect(tokens.owners, isEmpty);
      expect(push.registeredToken, isNull);

      // Nothing left to remove.
      await push.unregister();
    });

    test('a failed unregister never throws', () async {
      messaging.current = PushPermission.granted;
      final push = controller()..syncSession('me');
      await settle();
      tokens.error = Exception('offline');

      await push.unregister();
      expect(push.registeredToken, isNull);
    });

    test('the next account takes the device over', () async {
      messaging.current = PushPermission.granted;
      final push = controller()..syncSession('me');
      await settle();

      await push.unregister();
      push.syncSession(null);
      signedIn = 'other';
      push.syncSession('other');
      await settle();

      expect(tokens.owners, {'token-1': 'other'});
    });
  });

  group('received notifications', () {
    test('only the signed-in account’s taps come out', () async {
      final push = controller()..syncSession('me');
      await settle();
      final targets = <PushTarget>[];
      push.openedTargets.listen(targets.add);

      messaging.opened
        ..add(pushFor('me', eventId: 'e1'))
        ..add(pushFor('someone-else'))
        ..add(pushFor('me'));
      await settle();

      expect(targets, [const OpenEvent('e1'), const OpenFriends()]);
    });

    test('foreground notifications for someone else are dropped', () async {
      final push = controller()..syncSession('me');
      await settle();
      final received = <PushMessage>[];
      push.foregroundMessages.listen(received.add);

      messaging.foreground
        ..add(pushFor('someone-else'))
        ..add(pushFor('me'));
      await settle();

      expect(received.map((message) => message.recipientId), ['me']);
    });

    test('the launching notification answers once', () async {
      messaging.initial = pushFor('me', eventId: 'e1');
      final push = controller()..syncSession('me');
      await settle();

      expect(await push.takeInitialTarget(), const OpenEvent('e1'));
      expect(await push.takeInitialTarget(), isNull);
    });

    test('a launching notification for someone else is ignored', () async {
      messaging.initial = pushFor('someone-else', eventId: 'e1');
      final push = controller()..syncSession('me');
      await settle();

      expect(await push.takeInitialTarget(), isNull);
    });
  });
}
