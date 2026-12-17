import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gathermap/features/chats/data/chat_mapper.dart';
import 'package:gathermap/features/chats/domain/chat_image.dart';
import 'package:gathermap/features/chats/domain/chat_message.dart';
import 'package:gathermap/features/chats/domain/chat_summary.dart';
import 'package:gathermap/features/chats/domain/gif.dart';
import 'package:gathermap/features/chats/domain/poll.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  const mapper = ChatMapper();

  group('toSummary', () {
    test('reads an event row of chat_summaries()', () {
      final summary = mapper.toSummary({
        'chat_id': 'chat-1',
        'kind': 'event',
        'target_id': 'evt-1',
        'title': 'Pique-nique',
        'emoji': '🧺',
        'scheduled_at': '2026-12-12T10:00:00+00:00',
        'friend_id': null,
        'friend_name': null,
        'friend_surname': null,
        'friend_username': null,
        'member_names': <dynamic>[],
        'last_message': 'J’apporte le pain',
        'last_sender_id': 'u-2',
        'last_sender_name': 'Sarah',
        'last_message_at': '2026-12-10T08:30:00+00:00',
        'unread_count': 3,
      });

      expect(summary.id, 'chat-1');
      expect(summary.kind, ChatKind.event);
      expect(summary.eventId, 'evt-1');
      expect(summary.emoji, '🧺');
      expect(summary.scheduledAt?.toUtc(), DateTime.utc(2026, 12, 12, 10));
      expect(summary.lastMessage?.content, 'J’apporte le pain');
      expect(summary.lastMessage?.senderName, 'Sarah');
      expect(
        summary.lastMessage?.sentAt.toUtc(),
        DateTime.utc(2026, 12, 10, 8, 30),
      );
      expect(summary.unreadCount, 3);
    });

    test('a friend row is named after the friend', () {
      final summary = mapper.toSummary({
        'chat_id': 'chat-2',
        'kind': 'friend',
        'target_id': 'friendship-1',
        'title': '',
        'friend_id': 'u-3',
        'friend_name': 'Camille',
        'friend_surname': 'Martin',
        'friend_username': 'cam',
        'member_names': null,
        'unread_count': 0,
      });

      expect(summary.kind, ChatKind.friend);
      expect(summary.friendId, 'u-3');
      expect(summary.displayTitle, 'Camille Martin');
      expect(summary.lastMessage, isNull);
    });

    test('a friend without a name falls back to the handle', () {
      final summary = mapper.toSummary({
        'chat_id': 'chat-3',
        'kind': 'friend',
        'target_id': 'friendship-2',
        'friend_name': ' ',
        'friend_surname': '',
        'friend_username': 'theo',
      });
      expect(summary.displayTitle, 'theo');
    });

    test('a circle row keeps its members and survives a string count', () {
      final summary = mapper.toSummary({
        'chat_id': 'chat-4',
        'kind': 'circle',
        'target_id': 'circle-1',
        'title': '',
        'member_names': ['Léa', 'Tom'],
        'unread_count': '12',
      });

      expect(summary.circleId, 'circle-1');
      expect(summary.memberNames, ['Léa', 'Tom']);
      expect(summary.displayTitle, 'Léa, Tom');
      expect(summary.unreadCount, 12);
    });
  });

  test('toMessage names the sender when known', () {
    final message = mapper.toMessage(
      {
        'id': 'm-1',
        'chat_id': 'chat-1',
        'sender_id': 'u-2',
        'content': 'Salut',
        'created_at': '2026-12-10T08:30:00Z',
      },
      names: {'u-2': 'Sarah'},
    );

    expect(message.senderName, 'Sarah');
    expect(message.sentAt.toUtc(), DateTime.utc(2026, 12, 10, 8, 30));
    expect(message.isFrom('u-2'), isTrue);
    expect(message.isFrom(null), isFalse);
  });

  test('toMessageInsert sends only the columns the client owns', () {
    expect(mapper.toMessageInsert(chatId: 'c', senderId: 'u', content: 'hey'), {
      'chat_id': 'c',
      'sender_id': 'u',
      'content': 'hey',
    });
  });

  group('message kinds', () {
    test('a row without a kind is text', () {
      final message = mapper.toMessage({'id': 'm', 'content': 'Salut'});
      expect(message.kind, MessageKind.text);
      expect(message.gifUrl, isNull);
    });

    test('a GIF row carries its KLIPY address', () {
      final message = mapper.toMessage({
        'id': 'm',
        'kind': 'gif',
        'image': 'https://static.klipy.com/ii/abc/sm.gif',
      });
      expect(message.kind, MessageKind.gif);
      expect(message.gifUrl, 'https://static.klipy.com/ii/abc/sm.gif');
    });

    test('a GIPHY GIF sent before KLIPY is still a GIF', () {
      final message = mapper.toMessage({
        'id': 'm',
        'kind': 'gif',
        'image': 'https://media1.giphy.com/media/abc/200w.gif',
      });
      expect(message.kind, MessageKind.gif);
      expect(message.gifUrl, 'https://media1.giphy.com/media/abc/200w.gif');
      // Its address is not a storage path: never signed, never a photo.
      expect(message.hasImage, isFalse);
      expect(
        mapper.imagePathOf({
          'kind': 'gif',
          'image': 'https://media1.giphy.com/media/abc/200w.gif',
        }),
        isNull,
      );
    });

    test('a text row with an image is a photo', () {
      final message = mapper.toMessage({
        'id': 'm',
        'kind': 'text',
        'image': 'c/u-1.jpg',
      });
      expect(message.kind, MessageKind.text);
      expect(message.hasImage, isTrue);
      expect(message.gifUrl, isNull);
    });

    test('a GIF from anywhere else is shown as plain text', () {
      final message = mapper.toMessage({
        'id': 'm',
        'kind': 'gif',
        'image': 'https://tracker.example/pixel.gif',
      });
      expect(message.kind, MessageKind.text);
      expect(message.gifUrl, isNull);
    });

    test('a poll row keeps its question as content', () {
      final message = mapper.toMessage({
        'id': 'm',
        'kind': 'poll',
        'content': 'Pizza ?',
      });
      expect(message.kind, MessageKind.poll);
      expect(message.content, 'Pizza ?');
    });

    test('toGifInsert sends the kind and the address, no text', () {
      expect(
        mapper.toGifInsert(
          chatId: 'c',
          senderId: 'u',
          gif: const Gif(
            id: 'g',
            url: 'https://static.klipy.com/a.gif',
            previewUrl: 'https://static.klipy.com/b.gif',
          ),
        ),
        {
          'chat_id': 'c',
          'sender_id': 'u',
          'kind': 'gif',
          'image': 'https://static.klipy.com/a.gif',
        },
      );
    });
  });

  group('polls', () {
    test('toPolls puts options in order and counts votes per option', () {
      final polls = mapper.toPolls(
        polls: [
          {
            'id': 'p1',
            'message_id': 'm1',
            'chat_id': 'c',
            'author_id': 'lea',
            'question': 'Quand ?',
            'allows_multiple': true,
            'closed_at': null,
          },
        ],
        options: [
          {'id': 'o2', 'poll_id': 'p1', 'position': 1, 'label': 'Dimanche'},
          {'id': 'o1', 'poll_id': 'p1', 'position': 0, 'label': 'Samedi'},
          {'id': 'x', 'poll_id': 'unknown', 'position': 0, 'label': 'Ignoré'},
        ],
        votes: [
          {'option_id': 'o1', 'user_id': 'me'},
          {'option_id': 'o1', 'user_id': 'lea'},
          {'option_id': 'o2', 'user_id': 'me'},
        ],
      );

      final poll = polls.single;
      expect(poll.messageId, 'm1');
      expect(poll.allowsMultiple, isTrue);
      expect(poll.isClosed, isFalse);
      expect(poll.options.map((o) => o.label), ['Samedi', 'Dimanche']);
      expect(poll.votesFor('o1'), 2);
      expect(poll.votesFor('o2'), 1);
      expect(poll.voterCount, 2);
      expect(poll.choicesOf('me'), {'o1', 'o2'});
    });

    test('toCreatePollParams sends the cleaned draft', () {
      expect(
        mapper.toCreatePollParams(
          chatId: 'c',
          draft: const PollDraft(
            question: ' Pizza ? ',
            options: [' Oui ', '', 'Non'],
          ),
        ),
        {
          'target_chat': 'c',
          'question': 'Pizza ?',
          'options': ['Oui', 'Non'],
          'allows_multiple': false,
        },
      );
    });
  });

  group('photos', () {
    test('a photo row carries its signed URL', () {
      final message = mapper.toMessage(
        {
          'id': 'm-2',
          'chat_id': 'chat-1',
          'sender_id': 'u-2',
          'content': null,
          'image': 'chat-1/u-2-1.jpg',
          'created_at': '2026-12-10T08:30:00Z',
        },
        imageUrls: {'chat-1/u-2-1.jpg': 'https://signed/1'},
      );

      expect(message.hasImage, isTrue);
      expect(message.imageUrl, 'https://signed/1');
      expect(message.content, isEmpty);
    });

    test('a photo not signed yet has no URL', () {
      final message = mapper.toMessage({
        'id': 'm-3',
        'sender_id': 'u-2',
        'image': 'chat-1/u-2-2.png',
      });
      expect(message.hasImage, isTrue);
      expect(message.imageUrl, isNull);
    });

    test('a text row has no photo', () {
      final message = mapper.toMessage({'id': 'm-4', 'content': 'Salut'});
      expect(message.hasImage, isFalse);
      expect(mapper.imagePathOf({'image': ' '}), isNull);
    });

    test('the photo goes in its chat folder', () {
      expect(
        mapper.imagePath(
          chatId: 'chat-1',
          senderId: 'u-2',
          stamp: '42-x',
          extension: 'png',
        ),
        'chat-1/u-2-42-x.png',
      );
    });

    test('a photo alone is inserted without content', () {
      expect(
        mapper.toMessageInsert(
          chatId: 'c',
          senderId: 'u',
          content: '  ',
          imagePath: 'c/u-1.jpg',
        ),
        {'chat_id': 'c', 'sender_id': 'u', 'image': 'c/u-1.jpg'},
      );
    });

    test('a photo with a caption keeps both', () {
      expect(
        mapper.toMessageInsert(
          chatId: 'c',
          senderId: 'u',
          content: ' Vue du sommet ',
          imagePath: 'c/u-1.jpg',
        ),
        {
          'chat_id': 'c',
          'sender_id': 'u',
          'content': 'Vue du sommet',
          'image': 'c/u-1.jpg',
        },
      );
    });

    test('a last message without text previews as a photo', () {
      final summary = mapper.toSummary({
        'chat_id': 'chat-5',
        'kind': 'friend',
        'target_id': 'friendship-3',
        'last_message': null,
        'last_sender_id': 'u-2',
        'last_message_at': '2026-12-10T08:30:00Z',
      });

      expect(summary.lastMessage?.isPhoto, isTrue);
      expect(summary.lastMessage?.content, isEmpty);
    });

    test('storage refusals become French messages', () {
      ChatException map(int status, String? code) =>
          mapper.mapError(
                StorageApiException(
                  'refused',
                  statusCode: status,
                  errorCode: code,
                ),
              )
              as ChatException;

      expect(map(413, 'EntityTooLarge').message, contains('5 Mo'));
      expect(map(415, 'InvalidMimeType').message, contains('format'));
      expect(map(404, 'NoSuchBucket').message, contains('serveur'));
      expect(map(403, 'AccessDenied').message, contains('ne participez plus'));
    });

    test('ChatImage guesses its type from the file name', () {
      final bytes = Uint8List(1);
      expect(
        ChatImage.fromFile(bytes, name: 'IMG_1.PNG').mimeType,
        'image/png',
      );
      expect(ChatImage.fromFile(bytes, name: 'photo').extension, 'jpg');
      expect(
        ChatImage.fromFile(
          bytes,
          name: 'x.bin',
          mimeType: 'image/webp',
        ).extension,
        'webp',
      );
    });
  });

  group('mapError', () {
    for (final (key, words) in [
      ('poll_closed', 'clos'),
      ('poll_single_choice', 'une seule'),
      ('poll_not_author', 'auteur'),
    ]) {
      test('$key becomes a French message', () {
        final mapped = mapper.mapError(
          PostgrestApiException(
            message: key,
            statusCode: 400,
            errorCode: 'P0001',
          ),
        );
        expect(mapped, isA<ChatException>());
        expect(mapped.toString(), contains(words));
      });
    }

    test('an RLS refusal becomes a French message', () {
      final mapped = mapper.mapError(
        const PostgrestApiException(
          message: 'denied',
          statusCode: 403,
          errorCode: '42501',
        ),
      );
      expect(mapped, isA<ChatException>());
      expect(mapped.toString(), contains('ne participez plus'));
    });

    test('a refused GIF address is not reported as a length problem', () {
      final mapped = mapper.mapError(
        const PostgrestApiException(
          message:
              'new row for relation "message" violates check constraint '
              '"message_kind_shape"',
          statusCode: 400,
          errorCode: '23514',
        ),
      );
      expect(mapped, isA<ChatException>());
      expect(mapped.toString(), contains('GIF'));
    });

    test('a text over the limit is a length problem', () {
      final mapped = mapper.mapError(
        const PostgrestApiException(
          message:
              'new row for relation "message" violates check constraint '
              '"message_content_length"',
          statusCode: 400,
          errorCode: '23514',
        ),
      );
      expect(mapped.toString(), contains('2000'));
    });

    test('a missing function says the server is not ready', () {
      final mapped = mapper.mapError(
        const PostgrestApiException(
          message: 'missing',
          statusCode: 404,
          errorCode: 'PGRST202',
        ),
      );
      expect(mapped, isA<ChatException>());
    });

    test('anything else passes through', () {
      final error = StateError('boom');
      expect(mapper.mapError(error), same(error));
    });
  });
}
