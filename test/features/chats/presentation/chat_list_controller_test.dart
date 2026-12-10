import 'package:flutter_test/flutter_test.dart';
import 'package:gathermap/core/state/base_controller.dart';
import 'package:gathermap/features/chats/domain/chat_summary.dart';
import 'package:gathermap/features/chats/presentation/chat_list_controller.dart';

import '../../../support/fake_chat_repository.dart';

final _now = DateTime(2026, 12, 10, 18);

const _circle = ChatSummary(
  id: 'chat-circle',
  kind: ChatKind.circle,
  targetId: 'circle-1',
  title: 'Les Carmes',
  unreadCount: 2,
);

const _friend = ChatSummary(
  id: 'chat-friend',
  kind: ChatKind.friend,
  targetId: 'friendship-1',
  friendName: 'Camille',
);

ChatListController _controller(FakeChatRepository repository) {
  final controller = ChatListController(
    repository,
    clock: () => _now,
    refreshDelay: Duration.zero,
  );
  addTearDown(controller.dispose);
  return controller;
}

/// Lets the microtask of `syncSession` and the load it starts finish.
Future<void> _settle() async {
  for (var i = 0; i < 5; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  test('a sign-in loads the list with the 12-hour cutoff', () async {
    final repository = FakeChatRepository(summaries: [_circle, _friend]);
    final controller = _controller(repository);

    controller.syncSession('me');
    await _settle();

    expect(controller.hasLoaded, isTrue);
    expect(controller.status, ControllerStatus.ready);
    expect(controller.sections.circles.single.id, 'chat-circle');
    expect(controller.sections.friends.single.id, 'chat-friend');
    expect(repository.lastEventsSince, DateTime(2026, 12, 10, 6));
  });

  test('construction and a signed-out session never load', () async {
    final repository = FakeChatRepository(summaries: [_circle]);
    final controller = _controller(repository);

    controller.syncSession(null);
    await _settle();

    expect(repository.fetchCount, 0);
    expect(controller.chats, isEmpty);
  });

  test('a realtime change reloads the list', () async {
    final repository = FakeChatRepository(summaries: [_friend]);
    final controller = _controller(repository);
    controller.syncSession('me');
    await _settle();
    expect(repository.fetchCount, 1);

    repository.summaries.add(_circle);
    repository.changes.add(null);
    await _settle();

    expect(repository.fetchCount, 2);
    expect(controller.find('chat-circle'), isNotNull);
  });

  test('a sign-out clears the list and stops following changes', () async {
    final repository = FakeChatRepository(summaries: [_friend]);
    final controller = _controller(repository);
    controller.syncSession('me');
    await _settle();

    controller.syncSession(null);
    await _settle();
    repository.changes.add(null);
    await _settle();

    expect(controller.chats, isEmpty);
    expect(controller.hasLoaded, isFalse);
    expect(repository.fetchCount, 1);
  });

  test('markReadLocally drops the badge at once', () async {
    final repository = FakeChatRepository(summaries: [_circle]);
    final controller = _controller(repository);
    controller.syncSession('me');
    await _settle();

    controller.markReadLocally('chat-circle');

    expect(controller.find('chat-circle')?.unreadCount, 0);
  });

  test('forCircle finds a circle chat by circle id', () async {
    final repository = FakeChatRepository(summaries: [_circle, _friend]);
    final controller = _controller(repository);
    controller.syncSession('me');
    await _settle();

    expect(controller.forCircle('circle-1')?.id, 'chat-circle');
    expect(controller.forCircle('nope'), isNull);
  });

  test('a failed load keeps the list and reports the error', () async {
    final repository = FakeChatRepository(summaries: [_friend]);
    final controller = _controller(repository);
    controller.syncSession('me');
    await _settle();

    repository.failNext = StateError('offline');
    await controller.load();

    expect(controller.hasError, isTrue);
    expect(controller.chats, hasLength(1));
  });
}
