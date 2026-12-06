import 'package:flutter_test/flutter_test.dart';
import 'package:gathermap/core/state/base_controller.dart';
import 'package:gathermap/features/invitations/presentation/event_invite_controller.dart';

import '../support/fake_event_invite_repository.dart';

void main() {
  test('load fetches the options for the organiser', () async {
    final repository = FakeEventInviteRepository(options: sampleInviteOptions);
    final controller = EventInviteController(repository);
    addTearDown(controller.dispose);

    await controller.load('owner-1');

    expect(repository.loadedFor, 'owner-1');
    expect(controller.options.friends, hasLength(2));
    expect(controller.options.circles, hasLength(2));
    expect(controller.status, ControllerStatus.ready);
  });

  test('a failed load records the error', () async {
    final controller = EventInviteController(
      FakeEventInviteRepository(loadFailure: StateError('offline')),
    );
    addTearDown(controller.dispose);

    await controller.load('owner-1');

    expect(controller.hasError, isTrue);
    expect(controller.error, contains('offline'));
    expect(controller.options.isEmpty, isTrue);
  });

  test('toggling ticks and unticks friends and circles', () {
    final controller = EventInviteController(FakeEventInviteRepository());
    addTearDown(controller.dispose);

    controller
      ..toggleFriend('lea')
      ..toggleCircle('coloc')
      ..toggleFriend('tom')
      ..toggleFriend('tom');

    expect(controller.isFriendSelected('lea'), isTrue);
    expect(controller.isFriendSelected('tom'), isFalse);
    expect(controller.isCircleSelected('coloc'), isTrue);
    expect(controller.selectionCount, 2);
  });

  test('send stores the ticked friends and circles', () async {
    final repository = FakeEventInviteRepository();
    final controller = EventInviteController(repository);
    addTearDown(controller.dispose);
    controller
      ..toggleFriend('lea')
      ..toggleCircle('coloc');

    final sent = await controller.send('event-1');

    expect(sent, isTrue);
    expect(repository.sent.single.eventId, 'event-1');
    expect(repository.sent.single.friendIds, {'lea'});
    expect(repository.sent.single.circleIds, {'coloc'});
  });

  test('send with nothing ticked succeeds without a request', () async {
    final repository = FakeEventInviteRepository();
    final controller = EventInviteController(repository);
    addTearDown(controller.dispose);

    expect(await controller.send('event-1'), isTrue);
    expect(repository.sent, isEmpty);
  });

  test('a failed send returns false and keeps the selection', () async {
    final controller = EventInviteController(
      FakeEventInviteRepository(sendFailure: StateError('offline')),
    );
    addTearDown(controller.dispose);
    controller.toggleFriend('lea');

    expect(await controller.send('event-1'), isFalse);
    expect(controller.error, contains('offline'));
    expect(controller.isFriendSelected('lea'), isTrue);
  });
}
