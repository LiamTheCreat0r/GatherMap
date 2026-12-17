import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'package:gathermap/core/theme/app_themes.dart';
import 'package:gathermap/features/events/domain/event.dart';
import 'package:gathermap/features/events/domain/event_guest.dart';
import 'package:gathermap/features/events/domain/event_guest_repository.dart';
import 'package:gathermap/features/events/presentation/event_guest_controller.dart';
import 'package:gathermap/features/events/presentation/event_photo_controller.dart';
import 'package:gathermap/features/events/presentation/widgets/event_detail_sheet.dart';
import 'package:gathermap/features/events/presentation/widgets/event_photos_tab.dart';

import '../../../support/fake_event_photo_repository.dart';

/// Started yesterday, so attendees may post.
Event _event() => Event(
  id: 'evt-1',
  ownerId: 'maya',
  scheduledAt: DateTime.now().subtract(const Duration(days: 1)),
  location: 'Rooftop',
  createdAt: DateTime(2026, 12, 1),
  name: 'Rooftop Party',
  emojiIcon: '🎉',
  color: '#FF5A1F',
  latitude: 43.6,
  longitude: 1.44,
);

class _Guests implements EventGuestRepository {
  @override
  Future<EventGuestBook> fetchForEvent(
    String eventId, {
    required String ownerId,
  }) async => const EventGuestBook(
    organizer: EventPerson(id: 'maya', displayName: 'Maya'),
    guests: [
      EventGuest(
        person: EventPerson(id: 'lea', displayName: 'Léa'),
        accepted: true,
      ),
    ],
  );

  @override
  Future<void> respond(String eventId, {required bool attending}) async {}

  @override
  Future<void> removeGuest(String eventId, String userId) async {}

  @override
  Stream<void> watchChanges(String eventId) => const Stream.empty();
}

void main() {
  testWidgets(
    'the sheet loads the photos, counts them on the tab and stops following '
    'when it closes',
    (tester) async {
      final repository = FakeEventPhotoRepository(
        signUrls: false,
        photos: [fakePhoto('p1'), fakePhoto('p2')],
      );
      final photos = EventPhotoController(
        repository,
        picker: FakePhotoPicker(),
        saver: FakePhotoSaver(),
      );
      final guests = EventGuestController(_Guests());
      addTearDown(photos.dispose);
      addTearDown(guests.dispose);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: guests),
            ChangeNotifierProvider.value(value: photos),
          ],
          child: MaterialApp(
            theme: AppThemes.darkTheme,
            home: Scaffold(
              body: SizedBox(
                width: 390,
                height: 700,
                child: EventDetailSheet(
                  event: _event(),
                  onClose: () {},
                  currentUserId: 'lea',
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('PHOTOS (2)'), findsOneWidget);
      expect(repository.changes.hasListener, isTrue);

      await tester.drag(
        find.byKey(const ValueKey('event-detail-handle')),
        const Offset(0, -600),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('PHOTOS (2)'));
      await tester.pumpAndSettle();

      final tab = tester.widget<EventPhotosTab>(find.byType(EventPhotosTab));
      // Léa answered « Je viens »: she may post.
      expect(tab.viewerAccepted, isTrue);
      expect(find.byKey(const ValueKey('event-photos-add')), findsOneWidget);
      expect(find.byKey(const ValueKey('event-photo-p1')), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      expect(repository.changes.hasListener, isFalse);
    },
  );
}
