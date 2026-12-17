import 'dart:math';
import 'dart:typed_data';

import '../../../../models/profile.dart' as row;
import '../domain/event_photo.dart';
import '../domain/event_photo_repository.dart';
import 'event_photo_mapper.dart';
import 'event_photo_remote_data_source.dart';

/// [EventPhotoRepository] over `event_photos` and the `event-photos` bucket.
class SupabaseEventPhotoRepository implements EventPhotoRepository {
  SupabaseEventPhotoRepository(this._source, this._mapper, {Random? random})
    : _random = random ?? Random.secure();

  final EventPhotoRemoteDataSource _source;
  final EventPhotoMapper _mapper;
  final Random _random;

  @override
  Future<List<EventPhoto>> fetchForEvent(String eventId) async {
    final rows = await _source.fetchRows(eventId);
    final ids = {
      for (final data in rows)
        if (data[EventPhotoColumns.profileId] case final String id) id,
    }.toList();
    final profiles = <String, row.Profile>{
      for (final profile in await _source.fetchProfilesByIds(ids))
        profile.id: profile,
    };
    return _mapper.toPhotos(rows, profiles);
  }

  @override
  Future<Map<String, String>> signedUrls(List<String> paths) =>
      _source.signedUrls(paths);

  @override
  Future<void> upload(
    String eventId, {
    required String uploaderId,
    required PickedPhoto photo,
  }) async {
    if (photo.bytes.length > PhotoRules.maxBytes) {
      throw const EventPhotoException(EventPhotoErrorKind.tooLarge);
    }
    final path = '$eventId/${_randomName()}.${photo.extension}';
    try {
      await _source.uploadFile(path, photo.bytes, contentType: photo.mimeType);
      // A file whose row never lands cannot be read by anyone (the storage
      // policy needs the row), and cannot be removed either for the same
      // reason, so a failure here leaves it behind unreachable.
      await _source.insertRow(
        _mapper.toInsert(eventId: eventId, uploaderId: uploaderId, path: path),
      );
    } on Object catch (error) {
      throw _mapper.mapError(error);
    }
  }

  @override
  Future<void> delete(EventPhoto photo) async {
    try {
      // The file first: removing it goes through the storage read policy,
      // which needs the row.
      await _source.removeFile(photo.path);
      await _source.deleteRow(photo.id);
    } on Object catch (error) {
      throw _mapper.mapError(error);
    }
  }

  @override
  Future<Uint8List> download(String path) => _source.downloadFile(path);

  @override
  Stream<void> watchChanges(String eventId) => _source.watchChanges(eventId);

  /// 128 random bits in hex: unguessable and never reused.
  String _randomName() => [
    for (var i = 0; i < 16; i++)
      _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ].join();
}
