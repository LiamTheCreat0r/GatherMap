import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../data/supabase/realtime_signals.dart';
import '../../../../data/supabase/supabase_service.dart';
import '../../../../models/profile.dart' as row;
import '../../../../models/supadart_header.dart';
import 'event_photo_mapper.dart';

/// Raw access to `event_photos`, its uploaders' `profiles` and the
/// `event-photos` storage bucket.
class EventPhotoRemoteDataSource {
  EventPhotoRemoteDataSource(this._service);

  final SupabaseService _service;

  /// How long a signed URL stays valid.
  static const signedUrlLifetime = Duration(hours: 1);

  SupabaseClient get client => _service.client;

  SupabaseQueryBuilder get _rows => client.from(EventPhotoColumns.table);

  StorageFileApi get _bucket => client.storage.from(EventPhotoColumns.bucket);

  /// [eventId]'s rows, newest first.
  Future<List<Map<String, dynamic>>> fetchRows(String eventId) async {
    final rows = await _rows
        .select()
        .eq(EventPhotoColumns.eventId, eventId)
        .order(EventPhotoColumns.createdAt, ascending: false);
    return List<Map<String, dynamic>>.from(rows);
  }

  Future<void> insertRow(Map<String, dynamic> payload) async {
    await _rows.insert(payload);
  }

  Future<void> deleteRow(String id) async {
    await _rows.delete().eq(EventPhotoColumns.id, id);
  }

  /// Stores [bytes] at [path]; never overwrites.
  Future<void> uploadFile(
    String path,
    Uint8List bytes, {
    required String contentType,
  }) async {
    await _bucket.uploadBinary(
      path,
      bytes,
      fileOptions: FileOptions(contentType: contentType, upsert: false),
    );
  }

  Future<void> removeFile(String path) async {
    await _bucket.remove([path]);
  }

  Future<Uint8List> downloadFile(String path) => _bucket.download(path);

  /// Signed URLs for [paths], keyed by path; unsigned paths are left out.
  Future<Map<String, String>> signedUrls(List<String> paths) async {
    if (paths.isEmpty) return const {};
    final results = await _bucket.createSignedUrls(
      paths,
      signedUrlLifetime.inSeconds,
    );
    return {
      for (final result in results)
        if (result case SignedUrlSuccess(:final path, :final signedUrl))
          path: signedUrl,
    };
  }

  /// Profiles whose ids are in [ids]; empty input issues no query.
  Future<List<row.Profile>> fetchProfilesByIds(List<String> ids) async {
    if (ids.isEmpty) return const [];
    final rows = await client.profiles.select().inFilter(row.Profile.c_id, ids);
    return row.Profile.converter(rows);
  }

  /// A signal for every photo added to or removed from [eventId].
  ///
  /// Insertions are filtered on the event; deletions cannot be (they only
  /// carry the row's id), so every removed photo signals and the listener
  /// reloads. Rows are never updated.
  Stream<void> watchChanges(String eventId) => realtimeSignals(
    () => client,
    name: 'event-photos',
    changes: [
      (
        table: EventPhotoColumns.table,
        event: PostgresChangeEvent.insert,
        filter: PostgresChangeFilter(
          type: PostgresChangeFilterType.eq,
          column: EventPhotoColumns.eventId,
          value: eventId,
        ),
      ),
      (
        table: EventPhotoColumns.table,
        event: PostgresChangeEvent.delete,
        filter: null,
      ),
    ],
  );
}
