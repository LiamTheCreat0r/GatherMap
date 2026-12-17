import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'package:gathermap/core/theme/app_themes.dart';
import 'package:gathermap/features/events/domain/event.dart';
import 'package:gathermap/features/events/domain/event_photo.dart';
import 'package:gathermap/features/events/presentation/event_photo_controller.dart';
import 'package:gathermap/features/events/presentation/widgets/event_photo_viewer.dart';
import 'package:gathermap/features/events/presentation/widgets/event_photos_tab.dart';

import '../../../support/fake_event_photo_repository.dart';

final _start = DateTime(2026, 12, 10, 20);
final _before = _start.subtract(const Duration(hours: 1));
final _after = _start.add(const Duration(hours: 2));

Event _event() => Event(
  id: 'evt-1',
  ownerId: 'maya',
  scheduledAt: _start,
  location: 'Rooftop',
  createdAt: DateTime(2026, 12, 1),
  name: 'Rooftop Party',
  emojiIcon: '🎉',
  color: '#FF5A1F',
  latitude: 43.6,
  longitude: 1.44,
);

void main() {
  late FakeEventPhotoRepository repository;
  late FakePhotoPicker picker;
  late FakePhotoSaver saver;
  late EventPhotoController controller;

  setUp(() {
    // Unsigned: tiles show their placeholder and never reach the network.
    repository = FakeEventPhotoRepository(
      signUrls: false,
      photos: [
        fakePhoto(
          'p1',
          uploaderId: 'lea',
          createdAt: DateTime(2026, 12, 10, 22),
        ),
        fakePhoto(
          'p2',
          uploaderId: 'tom',
          uploaderName: 'Tom',
          createdAt: DateTime(2026, 12, 10, 21),
        ),
      ],
    );
    picker = FakePhotoPicker();
    saver = FakePhotoSaver();
    controller = EventPhotoController(
      repository,
      picker: picker,
      saver: saver,
      refreshDelay: Duration.zero,
    );
  });

  tearDown(() => controller.dispose());

  Future<void> pumpTab(
    WidgetTester tester, {
    String? viewer = 'lea',
    bool accepted = true,
    DateTime? now,
    bool empty = false,
  }) async {
    if (empty) repository.photos.clear();
    controller.loadFor('evt-1');
    await tester.pumpWidget(
      ChangeNotifierProvider<EventPhotoController>.value(
        value: controller,
        child: MaterialApp(
          theme: AppThemes.darkTheme,
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: EventPhotosTab(
                event: _event(),
                viewerId: viewer,
                viewerAccepted: accepted,
                now: now ?? _after,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('before the start, a hint and no add button', (tester) async {
    await pumpTab(tester, now: _before, empty: true);

    expect(find.byKey(const ValueKey('event-photos-empty')), findsOneWidget);
    expect(
      find.text(
        'Les photos pourront être ajoutées dès le début de l’événement.',
      ),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('event-photos-add')), findsNothing);
    expect(find.byKey(const ValueKey('event-photos-save-all')), findsNothing);
  });

  testWidgets('a guest not coming views and saves but does not add', (
    tester,
  ) async {
    await pumpTab(tester, viewer: 'ines', accepted: false);

    expect(find.byKey(const ValueKey('event-photos-add')), findsNothing);
    expect(find.byKey(const ValueKey('event-photo-p1')), findsOneWidget);
    expect(find.byKey(const ValueKey('event-photo-p2')), findsOneWidget);
    // Nothing of theirs: only the others' section.
    expect(find.text('PHOTOS DES AUTRES · 2'), findsOneWidget);
    expect(find.byKey(const ValueKey('event-photos-mine-title')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('event-photos-save-all')));
    await tester.pump();
    await tester.pump();

    expect(saver.saved, [
      ('p1.jpg', 'Rooftop Party'),
      ('p2.jpg', 'Rooftop Party'),
    ]);
    expect(
      find.text('2 photos enregistrées dans « Rooftop Party ».'),
      findsOneWidget,
    );
  });

  testWidgets('own photos and the others\' come apart, and « Tout '
      'télécharger » saves only the others\'', (tester) async {
    await pumpTab(tester);

    expect(
      find.descendant(
        of: find.byKey(const ValueKey('event-photos-mine')),
        matching: find.byKey(const ValueKey('event-photo-p1')),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('event-photos-others')),
        matching: find.byKey(const ValueKey('event-photo-p2')),
      ),
      findsOneWidget,
    );
    expect(find.text('MES PHOTOS · 1'), findsOneWidget);
    expect(find.text('PHOTOS DES AUTRES · 1'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('event-photos-save-all')));
    await tester.pump();
    await tester.pump();

    expect(saver.saved, [('p2.jpg', 'Rooftop Party')]);
    expect(
      find.text('1 photo enregistrée dans « Rooftop Party ».'),
      findsOneWidget,
    );
  });

  testWidgets('no « Tout télécharger » when every photo is the viewer\'s', (
    tester,
  ) async {
    repository.photos.removeWhere((photo) => photo.id == 'p2');
    await pumpTab(tester);

    expect(find.text('MES PHOTOS · 1'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('event-photos-others-title')),
      findsNothing,
    );
    expect(find.byKey(const ValueKey('event-photos-save-all')), findsNothing);
  });

  testWidgets('an attendee adds photos from the gallery', (tester) async {
    await pumpTab(tester);
    picker.next = [fakePicked('a')];

    await tester.tap(find.byKey(const ValueKey('event-photos-add')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('event-photos-from-gallery')));
    await tester.pump();
    await tester.pump();

    // The upload shows as a tile while it runs.
    expect(find.byKey(const ValueKey('event-photo-uploading')), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 10));
    await tester.pump();

    expect(picker.sources, [PhotoSource.gallery]);
    expect(repository.uploaded.single, ('evt-1', 'lea', 'a.jpg'));
    expect(find.byKey(const ValueKey('event-photo-uploading')), findsNothing);
    expect(find.text('MES PHOTOS · 2'), findsOneWidget);
    expect(find.text('PHOTOS DES AUTRES · 1'), findsOneWidget);
  });

  testWidgets('the organiser adds a photo with the camera', (tester) async {
    await pumpTab(tester, viewer: 'maya', accepted: false, empty: true);
    expect(
      find.text('Ajoutez les premières photos de l’événement.'),
      findsOneWidget,
    );
    picker.next = [fakePicked('cam')];

    await tester.tap(find.byKey(const ValueKey('event-photos-add')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('event-photos-from-camera')));
    await tester.pump(const Duration(milliseconds: 10));
    await tester.pump();

    expect(picker.sources, [PhotoSource.camera]);
    expect(repository.uploaded.single.$2, 'maya');
    expect(find.text('MES PHOTOS · 1'), findsOneWidget);
  });

  testWidgets('a failed upload can be retried', (tester) async {
    await pumpTab(tester);
    picker.next = [fakePicked('a')];
    repository.uploadError = (_) =>
        const EventPhotoException(EventPhotoErrorKind.tooLarge);

    await tester.tap(find.byKey(const ValueKey('event-photos-add')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('event-photos-from-gallery')));
    await tester.pump(const Duration(milliseconds: 10));
    await tester.pump();

    expect(find.text('Cette photo dépasse 10 Mo.'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('event-photo-upload-retry')),
      findsOneWidget,
    );

    repository.uploadError = null;
    await tester.tap(find.byKey(const ValueKey('event-photo-upload-retry')));
    await tester.pump(const Duration(milliseconds: 10));
    await tester.pump();

    expect(
      find.byKey(const ValueKey('event-photo-upload-retry')),
      findsNothing,
    );
    expect(find.text('MES PHOTOS · 2'), findsOneWidget);
  });

  group('viewer', () {
    Future<void> open(WidgetTester tester, String id) async {
      await tester.tap(find.byKey(ValueKey('event-photo-$id')));
      // The page spinner never settles (unsigned photos): bounded pumps.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    testWidgets('shows who posted, and swipes to the next photo', (
      tester,
    ) async {
      await pumpTab(tester, viewer: 'ines', accepted: false);
      await open(tester, 'p1');

      expect(find.byType(EventPhotoViewer), findsOneWidget);
      expect(find.text('Léa'), findsOneWidget);
      // Neither the author nor the organiser.
      expect(
        find.byKey(const ValueKey('event-photo-viewer-delete')),
        findsNothing,
      );

      await tester.fling(
        find.byKey(const ValueKey('event-photo-viewer-pages')),
        const Offset(-300, 0),
        1000,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('Tom'), findsOneWidget);
    });

    testWidgets('the author deletes their photo after confirming', (
      tester,
    ) async {
      await pumpTab(tester);
      await open(tester, 'p1');

      await tester.tap(find.byKey(const ValueKey('event-photo-viewer-delete')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Supprimer cette photo ?'), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey('event-photo-delete-confirm')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(repository.deleted, ['p1']);
      // The viewer moves on to the photo that is left.
      expect(find.text('Tom'), findsOneWidget);
      // Tom's photo is neither hers nor her event.
      expect(
        find.byKey(const ValueKey('event-photo-viewer-delete')),
        findsNothing,
      );
    });

    testWidgets('the organiser deletes the last photo and the viewer closes', (
      tester,
    ) async {
      repository.photos.removeWhere((photo) => photo.id == 'p2');
      await pumpTab(tester, viewer: 'maya', accepted: false);
      await open(tester, 'p1');

      await tester.tap(find.byKey(const ValueKey('event-photo-viewer-delete')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(
        find.byKey(const ValueKey('event-photo-delete-confirm')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(repository.deleted, ['p1']);
      expect(find.byType(EventPhotoViewer), findsNothing);
      expect(find.byKey(const ValueKey('event-photos-empty')), findsOneWidget);
    });

    testWidgets('saves the photo on screen', (tester) async {
      await pumpTab(tester, viewer: 'ines', accepted: false);
      await open(tester, 'p2');

      await tester.tap(find.byKey(const ValueKey('event-photo-viewer-save')));
      await tester.pump();
      await tester.pump();

      expect(saver.saved, [('p2.jpg', 'Rooftop Party')]);
      expect(
        find.text('1 photo enregistrée dans « Rooftop Party ».'),
        findsOneWidget,
      );
    });
  });

  test('describePhotoSave words partial failures', () {
    expect(
      describePhotoSave(
        const PhotoSaveResult(saved: 3, failed: 1),
        album: 'Fête',
      ),
      '3 photos enregistrées, 1 en échec.',
    );
    expect(
      describePhotoSave(
        const PhotoSaveResult(saved: 0, failed: 2, error: 'Refusé.'),
        album: 'Fête',
      ),
      'Refusé.',
    );
  });
}
