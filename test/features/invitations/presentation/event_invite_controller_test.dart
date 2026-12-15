import 'package:flutter_test/flutter_test.dart';
import 'package:gathermap/core/state/base_controller.dart';
import 'package:gathermap/features/invitations/domain/invite_options.dart';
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

  group('edit mode', () {
    test(
      'pre-ticks stored invitations that are still in the options',
      () async {
        final repository = FakeEventInviteRepository(
          options: sampleInviteOptions,
          selection: const InviteSelection(
            friendIds: {'lea', 'ghost'},
            circleIds: {'coloc', 'gone'},
          ),
        );
        final controller = EventInviteController(repository);
        addTearDown(controller.dispose);

        await controller.loadForEdit(userId: 'owner-1', eventId: 'event-1');

        expect(repository.loadedFor, 'owner-1');
        expect(repository.selectionLoadedFor, 'event-1');
        expect(controller.isEditing, isTrue);
        expect(controller.isFriendSelected('lea'), isTrue);
        expect(controller.isFriendSelected('tom'), isFalse);
        expect(controller.isCircleSelected('coloc'), isTrue);
        expect(controller.isCircleSelected('unnamed'), isFalse);
        // Stored rows not offered by the options are left alone.
        expect(controller.hasChanges, isFalse);
        expect(controller.selectionCount, 2);
      },
    );

    test('save sends the difference and resets the baseline', () async {
      final repository = FakeEventInviteRepository(
        options: sampleInviteOptions,
        selection: const InviteSelection(
          friendIds: {'lea'},
          circleIds: {'coloc'},
        ),
      );
      final controller = EventInviteController(repository);
      addTearDown(controller.dispose);
      await controller.loadForEdit(userId: 'owner-1', eventId: 'event-1');

      controller
        ..toggleFriend('lea')
        ..toggleFriend('tom')
        ..toggleCircle('coloc')
        ..toggleCircle('unnamed');
      expect(controller.changeCount, 4);

      expect(await controller.save('event-1'), isTrue);

      final call = repository.saved.single;
      expect(call.eventId, 'event-1');
      expect(call.initial.friendIds, {'lea'});
      expect(call.initial.circleIds, {'coloc'});
      expect(call.next.friendIds, {'tom'});
      expect(call.next.circleIds, {'unnamed'});
      expect(controller.hasChanges, isFalse);
    });

    test('save without changes does nothing', () async {
      final repository = FakeEventInviteRepository(
        options: sampleInviteOptions,
      );
      final controller = EventInviteController(repository);
      addTearDown(controller.dispose);
      await controller.loadForEdit(userId: 'owner-1', eventId: 'event-1');

      expect(await controller.save('event-1'), isTrue);
      expect(repository.saved, isEmpty);
    });

    test('a failed save keeps the changes and records the error', () async {
      final repository = FakeEventInviteRepository(
        options: sampleInviteOptions,
        sendFailure: StateError('offline'),
      );
      final controller = EventInviteController(repository);
      addTearDown(controller.dispose);
      await controller.loadForEdit(userId: 'owner-1', eventId: 'event-1');

      controller.toggleFriend('lea');
      expect(await controller.save('event-1'), isFalse);

      expect(controller.error, contains('offline'));
      expect(controller.hasChanges, isTrue);
      expect(controller.isFriendSelected('lea'), isTrue);
    });

    test(
      'a failed save re-reads what landed so a retry sends the rest',
      () async {
        final repository = FakeEventInviteRepository(
          options: sampleInviteOptions,
          selection: const InviteSelection(friendIds: {'lea'}),
        );
        final controller = EventInviteController(repository);
        addTearDown(controller.dispose);
        await controller.loadForEdit(userId: 'owner-1', eventId: 'event-1');

        controller
          ..toggleFriend('lea')
          ..toggleFriend('tom');
        expect(controller.removalCount, 1);

        // Tom's invitation was stored before a later write failed.
        repository
          ..selection = const InviteSelection(friendIds: {'lea', 'tom'})
          ..sendFailure = StateError('offline');
        expect(await controller.save('event-1'), isFalse);

        expect(controller.error, contains('offline'));
        expect(controller.isFriendSelected('tom'), isTrue);
        expect(controller.isFriendSelected('lea'), isFalse);
        expect(controller.changeCount, 1);
        expect(controller.removalCount, 1);

        repository.sendFailure = null;
        expect(await controller.save('event-1'), isTrue);
        final call = repository.saved.single;
        expect(call.initial.friendIds, {'lea', 'tom'});
        expect(call.next.friendIds, {'tom'});
      },
    );
  });
}
