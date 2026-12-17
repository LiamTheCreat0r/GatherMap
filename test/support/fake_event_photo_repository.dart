import 'dart:async';
import 'dart:typed_data';

import 'package:gathermap/features/events/domain/event_guest.dart';
import 'package:gathermap/features/events/domain/event_photo.dart';
import 'package:gathermap/features/events/domain/event_photo_repository.dart';

/// A stored photo for the fakes.
EventPhoto fakePhoto(
  String id, {
  String eventId = 'evt-1',
  String uploaderId = 'lea',
  String uploaderName = 'Léa',
  DateTime? createdAt,
}) => EventPhoto(
  id: id,
  eventId: eventId,
  uploader: EventPerson(id: uploaderId, displayName: uploaderName),
  path: '$eventId/$id.jpg',
  createdAt: createdAt ?? DateTime(2026, 12, 1, 20),
);

/// A picked photo for the fakes.
PickedPhoto fakePicked(String name) => PickedPhoto(
  bytes: Uint8List.fromList(List.filled(8, 1)),
  name: '$name.jpg',
  mimeType: 'image/jpeg',
);

/// In-memory [EventPhotoRepository].
///
/// [signUrls] off leaves every photo unsigned, so widget tests never reach
/// for the network. [changes] fires realtime signals (`hasListener` tells
/// whether the controller follows the event).
class FakeEventPhotoRepository implements EventPhotoRepository {
  FakeEventPhotoRepository({
    List<EventPhoto> photos = const [],
    this.signUrls = true,
  }) : photos = List.of(photos);

  /// Every stored photo, of every event.
  final List<EventPhoto> photos;

  final bool signUrls;

  /// Paths passed to [signedUrls], one list per call.
  final List<List<String>> signed = [];

  /// `(eventId, uploaderId, file name)` per successful upload.
  final List<(String, String, String)> uploaded = [];

  final List<String> deleted = [];
  final List<String> downloaded = [];
  int fetches = 0;

  /// Thrown by [fetchForEvent] when set.
  Object? fetchError;

  /// Makes the next [fetchForEvent] wait for this completer, then return what
  /// was stored when it was called.
  Completer<void>? holdNextFetch;

  /// Decides whether an upload of the photo named this way fails.
  Object? Function(PickedPhoto photo)? uploadError;

  Object? deleteError;

  /// Decides whether downloading the file at a path fails.
  Object? Function(String path)? downloadError;

  final StreamController<void> changes = StreamController<void>.broadcast();

  int _serial = 0;

  @override
  Future<List<EventPhoto>> fetchForEvent(String eventId) async {
    fetches++;
    if (fetchError case final error?) throw error;
    final snapshot = PhotoRules.sortForDisplay(
      photos.where((photo) => photo.eventId == eventId),
    );
    final hold = holdNextFetch;
    if (hold != null) {
      holdNextFetch = null;
      await hold.future;
    }
    return snapshot;
  }

  @override
  Future<Map<String, String>> signedUrls(List<String> paths) async {
    signed.add(List.of(paths));
    if (!signUrls) return const {};
    return {
      for (final path in paths)
        path: 'https://storage.test/$path?v=${signed.length}',
    };
  }

  @override
  Future<void> upload(
    String eventId, {
    required String uploaderId,
    required PickedPhoto photo,
  }) async {
    await Future<void>.delayed(Duration.zero);
    if (uploadError?.call(photo) case final error?) throw error;
    uploaded.add((eventId, uploaderId, photo.name));
    photos.add(
      fakePhoto(
        'new-${_serial++}',
        eventId: eventId,
        uploaderId: uploaderId,
        createdAt: DateTime(2027, 1, 1).add(Duration(minutes: _serial)),
      ),
    );
  }

  @override
  Future<void> delete(EventPhoto photo) async {
    if (deleteError case final error?) throw error;
    deleted.add(photo.id);
    photos.removeWhere((stored) => stored.id == photo.id);
  }

  @override
  Future<Uint8List> download(String path) async {
    if (downloadError?.call(path) case final error?) throw error;
    downloaded.add(path);
    return Uint8List.fromList(path.codeUnits);
  }

  @override
  Stream<void> watchChanges(String eventId) => changes.stream;
}

/// [PhotoPicker] answering with [next] (or throwing [error]).
class FakePhotoPicker implements PhotoPicker {
  FakePhotoPicker({this.next = const []});

  List<PickedPhoto> next;
  Object? error;
  final List<PhotoSource> sources = [];

  @override
  Future<List<PickedPhoto>> pick(PhotoSource source) async {
    sources.add(source);
    if (error case final error?) throw error;
    return next;
  }
}

/// [PhotoSaver] recording what was saved.
class FakePhotoSaver implements PhotoSaver {
  bool granted = true;

  /// Decides whether saving the file named this way fails.
  Object? Function(String fileName)? saveError;

  /// `(fileName, album)` per saved photo.
  final List<(String, String)> saved = [];

  @override
  Future<bool> requestAccess() async => granted;

  @override
  Future<void> save(
    Uint8List bytes, {
    required String fileName,
    required String album,
  }) async {
    if (saveError?.call(fileName) case final error?) throw error;
    saved.add((fileName, album));
  }
}
