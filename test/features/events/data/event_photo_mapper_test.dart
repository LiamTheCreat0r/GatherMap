import 'package:flutter_test/flutter_test.dart';
import 'package:gathermap/features/events/data/device_photo_picker.dart';
import 'package:gathermap/features/events/data/event_photo_mapper.dart';
import 'package:gathermap/features/events/domain/event_photo.dart';
import 'package:gathermap/models/profile.dart' as row;
import 'package:supabase_flutter/supabase_flutter.dart';

row.Profile _profile(String id, String name, String surname) => row.Profile(
  id: id,
  username: id,
  name: name,
  surname: surname,
  birthdate: DateTime.utc(2000),
  city: 'Toulouse',
  profilePicture: null,
  onboardingCompleted: true,
  createdAt: DateTime.utc(2026),
);

Map<String, dynamic> _row(String id, String profileId, String createdAt) => {
  'id': id,
  'event_id': 'evt-1',
  'profile_id': profileId,
  'path': 'evt-1/$id.jpg',
  'created_at': createdAt,
};

EventPhotoErrorKind? _kind(Object error) => switch (error) {
  EventPhotoException(:final kind) => kind,
  _ => null,
};

void main() {
  const mapper = EventPhotoMapper();

  test('joins rows with their uploaders, newest first', () {
    final photos = mapper.toPhotos(
      [
        _row('p1', 'lea', '2026-12-17T20:00:00+00:00'),
        _row('p2', 'gone', '2026-12-17T21:00:00+00:00'),
        {'id': 'broken'},
      ],
      {'lea': _profile('lea', 'Léa', 'Martin')},
    );

    expect(photos.map((photo) => photo.id), ['p2', 'p1']);
    expect(photos.last.uploader.displayName, 'Léa Martin');
    // A profile the viewer cannot read still gets a label.
    expect(photos.first.uploader.displayName, 'Invité');
    expect(photos.first.uploader.id, 'gone');
    expect(photos.last.path, 'evt-1/p1.jpg');
    expect(photos.last.createdAt, DateTime.utc(2026, 12, 17, 20).toLocal());
  });

  test('the insert payload names the event, the uploader and the file', () {
    expect(
      mapper.toInsert(eventId: 'evt-1', uploaderId: 'lea', path: 'evt-1/a.jpg'),
      {'event_id': 'evt-1', 'profile_id': 'lea', 'path': 'evt-1/a.jpg'},
    );
  });

  group('mapError', () {
    test('an RLS refusal of the row is forbidden', () {
      final error = mapper.mapError(
        const PostgrestApiException(
          message: 'new row violates row-level security policy',
          statusCode: 403,
          errorCode: '42501',
        ),
      );
      expect(_kind(error), EventPhotoErrorKind.forbidden);
    });

    test('storage refusals become French reasons', () {
      expect(
        _kind(
          mapper.mapError(
            const StorageApiException(
              'new row violates row-level security policy',
              statusCode: 400,
              errorCode: 'Unauthorized',
            ),
          ),
        ),
        EventPhotoErrorKind.forbidden,
      );
      expect(
        _kind(
          mapper.mapError(
            const StorageApiException(
              'The object exceeded the maximum allowed size',
              statusCode: 413,
              errorCode: 'EntityTooLarge',
            ),
          ),
        ),
        EventPhotoErrorKind.tooLarge,
      );
      expect(
        _kind(
          mapper.mapError(
            const StorageApiException(
              'mime type application/pdf is not supported',
              statusCode: 415,
              errorCode: 'InvalidMimeType',
            ),
          ),
        ),
        EventPhotoErrorKind.unsupportedFormat,
      );
    });

    test('anything else is passed through', () {
      final other = StateError('boom');
      expect(mapper.mapError(other), same(other));
      const server = PostgrestApiException(
        message: 'oops',
        statusCode: 500,
        errorCode: 'XX000',
      );
      expect(mapper.mapError(server), same(server));
    });
  });

  test('a file name gives its image type, JPEG when unknown', () {
    expect(DevicePhotoPicker.mimeTypeOf('IMG_1.PNG'), 'image/png');
    expect(DevicePhotoPicker.mimeTypeOf('a.heic'), 'image/heic');
    expect(DevicePhotoPicker.mimeTypeOf('a.jpeg'), 'image/jpeg');
    expect(DevicePhotoPicker.mimeTypeOf('noextension'), 'image/jpeg');
  });
}
