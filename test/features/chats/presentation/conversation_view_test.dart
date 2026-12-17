import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:gathermap/core/theme/app_themes.dart';
import 'package:gathermap/features/chats/domain/chat_image.dart';
import 'package:gathermap/features/chats/domain/chat_message.dart';
import 'package:gathermap/features/chats/presentation/chat_image_picker.dart';
import 'package:gathermap/features/chats/presentation/conversation_controller.dart';
import 'package:gathermap/features/chats/presentation/widgets/chat_photo.dart';
import 'package:gathermap/features/chats/presentation/widgets/conversation_view.dart';

import '../../../support/fake_chat_repository.dart';

/// A 1×1 transparent PNG.
final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
);

/// Hands back [image] (or nothing) and records where it was asked from.
class _FakePicker implements ChatImagePicker {
  _FakePicker([this.image]);

  final ChatImage? image;
  final List<ChatImageSource> asked = [];
  Object? failure;

  @override
  Future<ChatImage?> pick(ChatImageSource source) async {
    asked.add(source);
    final error = failure;
    if (error != null) throw error;
    return image;
  }
}

Future<FakeChatRepository> _pump(
  WidgetTester tester, {
  required ChatImagePicker picker,
  List<ChatMessage> messages = const [],
}) async {
  final repository = FakeChatRepository(messages: {'chat-1': messages});
  final controller = ConversationController(repository, userId: 'me')
    ..open('chat-1');
  addTearDown(controller.dispose);

  await tester.pumpWidget(
    MaterialApp(
      theme: AppThemes.lightTheme,
      home: Scaffold(
        body: ConversationView(controller: controller, imagePicker: picker),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return repository;
}

Finder _composer() => find.descendant(
  of: find.byKey(const ValueKey('chat-composer-field')),
  matching: find.byType(EditableText),
);

IconButton _sendButton(WidgetTester tester) =>
    tester.widget<IconButton>(find.byKey(const ValueKey('chat-composer-send')));

Future<void> _attachFromGallery(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('chat-composer-photo')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('chat-photo-gallery')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a photo from the gallery is sent alone', (tester) async {
    final picker = _FakePicker(ChatImage(bytes: _png, mimeType: 'image/png'));
    final repository = await _pump(tester, picker: picker);
    expect(_sendButton(tester).onPressed, isNull);

    await _attachFromGallery(tester);

    expect(picker.asked, [ChatImageSource.gallery]);
    expect(
      find.byKey(const ValueKey('chat-composer-attached')),
      findsOneWidget,
    );
    expect(find.text('Ajouter une légende…'), findsOneWidget);
    expect(_sendButton(tester).onPressed, isNotNull);

    await tester.tap(find.byKey(const ValueKey('chat-composer-send')));
    await tester.pumpAndSettle();

    expect(repository.sent.single.image?.mimeType, 'image/png');
    expect(repository.sent.single.content, isEmpty);
    // The composer is cleared and the photo shows in the thread.
    expect(find.byKey(const ValueKey('chat-composer-attached')), findsNothing);
    expect(find.byType(ChatPhoto), findsOneWidget);
  });

  testWidgets('a caption goes out with the photo', (tester) async {
    final repository = await _pump(
      tester,
      picker: _FakePicker(ChatImage(bytes: _png, mimeType: 'image/png')),
    );

    await _attachFromGallery(tester);
    await tester.enterText(_composer(), 'Vue du sommet');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('chat-composer-send')));
    await tester.pumpAndSettle();

    expect(repository.sent.single.content, 'Vue du sommet');
    expect(repository.sent.single.image, isNotNull);
  });

  testWidgets('the attached photo can be taken off', (tester) async {
    await _pump(
      tester,
      picker: _FakePicker(ChatImage(bytes: _png, mimeType: 'image/png')),
    );

    await _attachFromGallery(tester);
    await tester.tap(find.byKey(const ValueKey('chat-composer-photo-remove')));
    await tester.pump();

    expect(find.byKey(const ValueKey('chat-composer-attached')), findsNothing);
    expect(_sendButton(tester).onPressed, isNull);
  });

  testWidgets('backing out of the picker attaches nothing', (tester) async {
    final picker = _FakePicker();
    await _pump(tester, picker: picker);

    await tester.tap(find.byKey(const ValueKey('chat-composer-photo')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-photo-camera')));
    await tester.pumpAndSettle();

    expect(picker.asked, [ChatImageSource.camera]);
    expect(find.byKey(const ValueKey('chat-composer-attached')), findsNothing);
  });

  testWidgets('a refused access says so', (tester) async {
    final picker = _FakePicker()..failure = StateError('denied');
    await _pump(tester, picker: picker);

    await _attachFromGallery(tester);

    expect(find.textContaining('Impossible d’accéder aux photos'), findsOne);
  });

  testWidgets('a photo message shows its photo and caption', (tester) async {
    await _pump(
      tester,
      picker: _FakePicker(),
      messages: [
        ChatMessage(
          id: 'm1',
          chatId: 'chat-1',
          senderId: 'lea',
          senderName: 'Léa',
          content: 'Regardez !',
          sentAt: DateTime.now(),
          hasImage: true,
        ),
      ],
    );

    expect(find.byKey(const ValueKey('chat-photo-m1')), findsOneWidget);
    expect(find.text('Regardez !'), findsOneWidget);
    // Not signed yet: a placeholder, nothing to open.
    expect(find.byIcon(Icons.image_outlined), findsOneWidget);
  });

  testWidgets('tapping a photo opens it full screen', (tester) async {
    await _pump(
      tester,
      picker: _FakePicker(),
      messages: [
        ChatMessage(
          id: 'm1',
          chatId: 'chat-1',
          senderId: 'lea',
          content: '',
          sentAt: DateTime.now(),
          hasImage: true,
          imageUrl: 'https://example.com/photo.jpg',
        ),
      ],
    );

    await tester.tap(find.byKey(const ValueKey('chat-photo-m1')));
    await tester.pumpAndSettle();
    expect(find.byType(ChatPhotoViewer), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('chat-photo-close')));
    await tester.pumpAndSettle();
    expect(find.byType(ChatPhotoViewer), findsNothing);
  });
}
