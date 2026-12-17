import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gathermap/features/chats/domain/chat_image.dart';
import 'package:gathermap/features/chats/domain/chat_list_rules.dart';
import 'package:gathermap/features/chats/domain/chat_message.dart';
import 'package:gathermap/features/chats/domain/gif.dart';
import 'package:gathermap/features/chats/domain/poll.dart';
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
    refreshDelay: Duration.zero,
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

  group('polls', () {
    ChatMessage pollMessage() => ChatMessage(
      id: 'm-poll',
      chatId: 'chat-1',
      senderId: 'lea',
      content: 'Où ?',
      sentAt: DateTime(2026, 12, 10, 9),
      kind: MessageKind.poll,
    );

    Poll poll({bool multiple = false, DateTime? closedAt}) => Poll(
      id: 'p1',
      messageId: 'm-poll',
      chatId: 'chat-1',
      authorId: 'lea',
      question: 'Où ?',
      allowsMultiple: multiple,
      closedAt: closedAt,
      options: const [
        PollOption(id: 'a', label: 'Plage'),
        PollOption(id: 'b', label: 'Parc'),
      ],
      votes: const {
        'a': {'lea'},
        'b': {},
      },
    );

    FakeChatRepository repositoryWith(Poll poll) => FakeChatRepository(
      messages: {
        'chat-1': [pollMessage()],
      },
      polls: {
        'chat-1': [poll],
      },
    );

    test('a poll message loads the polls of the chat', () async {
      final controller = _controller(repositoryWith(poll()));
      controller.open('chat-1');
      await _settle();

      expect(controller.pollFor('m-poll')?.votesFor('a'), 1);
    });

    test('voting moves a single choice and saves it', () async {
      final repository = repositoryWith(poll());
      final controller = _controller(repository);
      controller.open('chat-1');
      await _settle();

      expect(await controller.vote('p1', 'a'), isNull);
      expect(controller.pollFor('m-poll')!.choicesOf('me'), {'a'});
      expect(await controller.vote('p1', 'b'), isNull);
      await _settle();

      expect(controller.pollFor('m-poll')!.choicesOf('me'), {'b'});
      expect(repository.polls['chat-1']!.single.choicesOf('me'), {'b'});
      expect(controller.pollFor('m-poll')!.votesFor('a'), 1);
    });

    test('a multiple-choice poll keeps every pick', () async {
      final controller = _controller(repositoryWith(poll(multiple: true)));
      controller.open('chat-1');
      await _settle();

      await controller.vote('p1', 'a');
      await controller.vote('p1', 'b');
      await _settle();

      expect(controller.pollFor('m-poll')!.choicesOf('me'), {'a', 'b'});
    });

    test('a refused vote is rolled back and explained', () async {
      final repository = repositoryWith(poll());
      final controller = _controller(repository);
      controller.open('chat-1');
      await _settle();

      repository.failNext = const ChatException('Ce sondage est clos.');
      final failure = await controller.vote('p1', 'b');
      await _settle();

      expect(failure, 'Ce sondage est clos.');
      expect(controller.pollFor('m-poll')!.choicesOf('me'), isEmpty);
    });

    test('a closed poll takes no vote', () async {
      final repository = repositoryWith(poll(closedAt: DateTime(2026)));
      final controller = _controller(repository);
      controller.open('chat-1');
      await _settle();

      expect(await controller.vote('p1', 'a'), isNull);
      expect(controller.pollFor('m-poll')!.choicesOf('me'), isEmpty);
    });

    test('someone else\'s vote reloads the poll', () async {
      final repository = repositoryWith(poll());
      final controller = _controller(repository);
      controller.open('chat-1');
      await _settle();

      final list = repository.polls['chat-1']!;
      list[0] = list[0].withChoices('tom', {'b'});
      repository.pollChanges.add(null);
      await _settle();

      expect(controller.pollFor('m-poll')!.votesFor('b'), 1);
    });

    test('only the author closes; a refusal comes back as a message', () async {
      final repository = repositoryWith(poll());
      final controller = _controller(repository);
      controller.open('chat-1');
      await _settle();

      final failure = await controller.closePoll('p1');
      await _settle();

      expect(failure, contains('auteur'));
      expect(controller.pollFor('m-poll')!.isClosed, isFalse);
    });

    test('createPoll posts the poll into the thread', () async {
      final repository = FakeChatRepository();
      final controller = _controller(repository);
      controller.open('chat-1');
      await _settle();

      final posted = await controller.createPoll(
        const PollDraft(
          question: 'Pizza ?',
          options: ['Oui', 'Non'],
          allowsMultiple: true,
        ),
      );
      await _settle();

      expect(posted, isTrue);
      final message = controller.messages.single;
      expect(message.kind, MessageKind.poll);
      final created = controller.pollFor(message.id)!;
      expect(created.allowsMultiple, isTrue);
      expect(created.isAuthor('me'), isTrue);
      expect(await controller.closePoll(created.id), isNull);
      await _settle();
      expect(controller.pollFor(message.id)!.isClosed, isTrue);
    });

    test('an invalid draft is refused before reaching the server', () async {
      final repository = FakeChatRepository();
      final controller = _controller(repository);
      controller.open('chat-1');
      await _settle();

      final posted = await controller.createPoll(
        const PollDraft(question: 'Pizza ?', options: ['Oui']),
      );

      expect(posted, isFalse);
      expect(controller.sendError, contains('au moins'));
      expect(repository.polls, isEmpty);
    });
  });

  test('sendGif posts a GIF message', () async {
    final repository = FakeChatRepository();
    final controller = _controller(repository);
    controller.open('chat-1');
    await _settle();

    const gif = Gif(
      id: 'g',
      url: 'https://media.giphy.com/media/g/200w.gif',
      previewUrl: 'https://media.giphy.com/media/g/200w_d.gif',
    );
    expect(await controller.sendGif(gif), isTrue);
    await _settle();

    expect(repository.sentGifs.single.gif.url, gif.url);
    expect(controller.messages.single.kind, MessageKind.gif);
    expect(controller.messages.single.gifUrl, gif.url);
  });
}
