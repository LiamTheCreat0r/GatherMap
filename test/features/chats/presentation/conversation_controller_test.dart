import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gathermap/features/chats/domain/chat_image.dart';
import 'package:gathermap/features/chats/domain/chat_list_rules.dart';
import 'package:gathermap/features/chats/domain/chat_message.dart';
import 'package:gathermap/features/chats/presentation/conversation_controller.dart';

import '../../../support/fake_chat_repository.dart';

ChatMessage _message(String id, String sender, String content) => ChatMessage(
  id: id,
  chatId: 'chat-1',
  senderId: sender,
  content: content,
  sentAt: DateTime(2026, 12, 10, 9),
);

ConversationController _controller(
  FakeChatRepository repository, {
  void Function(String)? onRead,
}) {
  final controller = ConversationController(
    repository,
    userId: 'me',
    onRead: onRead,
  );
  addTearDown(controller.dispose);
  return controller;
}

Future<void> _settle() async {
  for (var i = 0; i < 5; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  test('open streams the thread and marks it read', () async {
    final repository = FakeChatRepository(
      messages: {
        'chat-1': [_message('m1', 'lea', 'Salut !')],
      },
    );
    final read = <String>[];
    final controller = _controller(repository, onRead: read.add);

    controller.open('chat-1');
    await _settle();

    expect(controller.hasLoaded, isTrue);
    expect(controller.messages.single.content, 'Salut !');
    expect(repository.readChats, ['chat-1']);
    expect(read, ['chat-1']);
  });

  test('send trims, stores and streams the new message back', () async {
    final repository = FakeChatRepository();
    final controller = _controller(repository);
    controller.open('chat-1');
    await _settle();

    final sent = await controller.send('  On se voit à 18h ?  ');
    await _settle();

    expect(sent, isTrue);
    expect(repository.sent.single.content, 'On se voit à 18h ?');
    expect(repository.sent.single.senderId, 'me');
    expect(controller.messages.single.isFrom('me'), isTrue);
  });

  test('blank text is not sent', () async {
    final repository = FakeChatRepository();
    final controller = _controller(repository);
    controller.open('chat-1');
    await _settle();

    expect(await controller.send('   '), isFalse);
    expect(repository.sent, isEmpty);
  });

  test('a photo goes out alone, without text', () async {
    final repository = FakeChatRepository();
    final controller = _controller(repository);
    controller.open('chat-1');
    await _settle();

    final photo = ChatImage(bytes: Uint8List(10), mimeType: 'image/jpeg');
    final sent = await controller.send('  ', image: photo);
    await _settle();

    expect(sent, isTrue);
    expect(repository.sent.single.image, same(photo));
    expect(repository.sent.single.content, isEmpty);
    expect(controller.messages.single.hasImage, isTrue);
  });

  test('a photo keeps its caption', () async {
    final repository = FakeChatRepository();
    final controller = _controller(repository);
    controller.open('chat-1');
    await _settle();

    await controller.send(
      ' Vue du sommet ',
      image: ChatImage(bytes: Uint8List(10), mimeType: 'image/png'),
    );

    expect(repository.sent.single.content, 'Vue du sommet');
    expect(repository.sent.single.image, isNotNull);
  });

  test('a photo over 5 MB is refused before the upload', () async {
    final repository = FakeChatRepository();
    final controller = _controller(repository);
    controller.open('chat-1');
    await _settle();

    final sent = await controller.send(
      '',
      image: ChatImage(
        bytes: Uint8List(ChatRules.maxImageBytes + 1),
        mimeType: 'image/jpeg',
      ),
    );

    expect(sent, isFalse);
    expect(repository.sent, isEmpty);
    expect(controller.sendError, contains('5 Mo'));
  });

  test('a failed send keeps the thread and reports why', () async {
    final repository = FakeChatRepository(
      messages: {
        'chat-1': [_message('m1', 'lea', 'Salut !')],
      },
    );
    final controller = _controller(repository);
    controller.open('chat-1');
    await _settle();

    repository.failNext = StateError('offline');
    final sent = await controller.send('hello');

    expect(sent, isFalse);
    expect(controller.sendError, contains('offline'));
    expect(controller.messages, hasLength(1));
    expect(controller.isSending, isFalse);
  });

  test('openEvent follows the event chat', () async {
    final repository = FakeChatRepository(
      eventChats: {'evt-1': 'chat-1'},
      messages: {
        'chat-1': [_message('m1', 'lea', 'Je ramène le pain')],
      },
    );
    final controller = _controller(repository);

    await controller.openEvent('evt-1');
    await _settle();

    expect(controller.chatId, 'chat-1');
    expect(controller.messages.single.content, 'Je ramène le pain');
  });

  test('openEvent without a visible chat says so', () async {
    final controller = _controller(FakeChatRepository());

    await controller.openEvent('evt-unknown');

    expect(controller.isMissing, isTrue);
    expect(controller.chatId, isNull);
  });
}
