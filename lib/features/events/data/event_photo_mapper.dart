import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../models/profile.dart' as row;
import '../domain/event_guest.dart';
import '../domain/event_photo.dart';
import 'event_guest_mapper.dart';

/// Column names of `event_photos`, read as raw maps (the generated row class
/// predates the table's current shape; see the migration
/// `20261217100000_event_photos.sql`).
abstract final class EventPhotoColumns {
  static const table = 'event_photos';
  static const bucket = 'event-photos';

  static const id = 'id';
  static const eventId = 'event_id';
  static const profileId = 'profile_id';
  static const path = 'path';
  static const createdAt = 'created_at';
}

/// Turns `event_photos` rows and storage failures into domain values.
class EventPhotoMapper {
  const EventPhotoMapper({EventGuestMapper people = const EventGuestMapper()})
    : _people = people;

  final EventGuestMapper _people;

  /// [rows] joined with their uploaders' [profiles], newest first. A profile
  /// the caller cannot read still gives a photo with a generic label.
  List<EventPhoto> toPhotos(
    List<Map<String, dynamic>> rows,
    Map<String, row.Profile> profiles,
  ) => PhotoRules.sortForDisplay([
    for (final data in rows) ?toPhoto(data, profiles),
  ]);

  /// One row, or `null` when a required column is missing.
  EventPhoto? toPhoto(
    Map<String, dynamic> data,
    Map<String, row.Profile> profiles,
  ) {
    final id = data[EventPhotoColumns.id];
    final eventId = data[EventPhotoColumns.eventId];
    final profileId = data[EventPhotoColumns.profileId];
    final path = data[EventPhotoColumns.path];
    if (id is! String ||
        eventId is! String ||
        profileId is! String ||
        path is! String) {
      return null;
    }
    final created = data[EventPhotoColumns.createdAt];
    return EventPhoto(
      id: id,
      eventId: eventId,
      uploader:
          _people.toPerson(profiles[profileId]) ??
          EventPerson(id: profileId, displayName: 'Invité'),
      path: path,
      createdAt:
          (created is String ? DateTime.tryParse(created)?.toLocal() : null) ??
          DateTime.fromMillisecondsSinceEpoch(0),
    );
  }

  /// The insert payload for a new photo row.
  Map<String, dynamic> toInsert({
    required String eventId,
    required String uploaderId,
    required String path,
  }) => {
    EventPhotoColumns.eventId: eventId,
    EventPhotoColumns.profileId: uploaderId,
    EventPhotoColumns.path: path,
  };

  /// Turns a refusal into an [EventPhotoException]; anything else is returned
  /// unchanged.
  Object mapError(Object error) {
    if (error is PostgrestApiException) {
      return error.errorCode == '42501'
          ? const EventPhotoException(EventPhotoErrorKind.forbidden)
          : error;
    }
    if (error is StorageApiException) {
      final code = (error.errorCode ?? '').toLowerCase();
      final message = error.message.toLowerCase();
      if (error.statusCode == 413 ||
          code.contains('toolarge') ||
          message.contains('exceeded the maximum allowed size')) {
        return const EventPhotoException(EventPhotoErrorKind.tooLarge);
      }
      if (error.statusCode == 415 ||
          code.contains('mime') ||
          message.contains('mime type')) {
        return const EventPhotoException(EventPhotoErrorKind.unsupportedFormat);
      }
      if (error.statusCode == 403 ||
          code == 'unauthorized' ||
          code == 'accessdenied' ||
          message.contains('row-level security')) {
        return const EventPhotoException(EventPhotoErrorKind.forbidden);
      }
    }
    return error;
  }
}
