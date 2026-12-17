import 'dart:async';
import 'dart:collection';
import 'dart:math';

import '../../../../core/error/describe_error.dart';
import '../../../../core/logging/logs.dart';
import '../../../../core/state/base_controller.dart';
import '../domain/event_photo.dart';
import '../domain/event_photo_repository.dart';

/// A photo on its way up, shown as a tile in the grid until it is stored.
class PendingUpload {
  PendingUpload._(this.id, this.eventId, this.photo);

  /// Local id, for keys.
  final int id;
  final String eventId;
  final PickedPhoto photo;

  /// `null` while uploading, the French reason once it failed.
  String? get failure => _failure;
  String? _failure;

  bool get isUploading => _failure == null;
}

/// How a save to the gallery went.
class PhotoSaveResult {
  const PhotoSaveResult({required this.saved, this.failed = 0, this.error});

  final int saved;
  final int failed;

  /// Why the saving stopped or failed, when it did.
  final String? error;
}

/// The photos of the event open in the detail sheet: loading, live updates,
/// uploads and saving them to the device.
///
/// Shared like [EventGuestController]: the sheet calls [loadFor] when it
/// opens and [stopFollowing] when it closes. Files are private, so each photo
/// is shown through a signed URL ([urlFor]), renewed on a reload once it is
/// close to expiring.
class EventPhotoController extends BaseController {
  EventPhotoController(
    this._repository, {
    required PhotoPicker picker,
    required PhotoSaver saver,
    this.refreshDelay = const Duration(milliseconds: 300),
    DateTime Function()? clock,
  }) : _picker = picker,
       _saver = saver,
       _clock = clock ?? DateTime.now;

  final EventPhotoRepository _repository;
  final PhotoPicker _picker;
  final PhotoSaver _saver;
  final DateTime Function() _clock;

  /// How long to wait after a realtime change before reloading.
  final Duration refreshDelay;

  /// A signed URL is renewed once it is this old (they last an hour).
  static const urlRenewAfter = Duration(minutes: 45);

  String? _eventId;
  List<EventPhoto> _photos = const [];
  bool _hasLoaded = false;
  int _loadToken = 0;

  final Map<String, String> _urls = {};
  final Map<String, DateTime> _signedAt = {};

  final List<PendingUpload> _uploads = [];
  int _uploadSerial = 0;

  String? _followedId;
  StreamSubscription<void>? _changes;
  Timer? _refresh;

  final Set<String> _deleting = {};
  (int, int)? _saveProgress;

  /// The event whose photos are loaded, if any.
  String? get eventId => _eventId;

  /// The loaded photos, newest first.
  List<EventPhoto> get photos => _photos;

  /// Whether a load of [eventId] has finished, so an empty [photos] means
  /// there are none.
  bool get hasLoaded => _hasLoaded;

  /// The uploads of the loaded event still running or failed, oldest first.
  List<PendingUpload> get uploads => [
    for (final upload in _uploads)
      if (upload.eventId == _eventId) upload,
  ];

  /// Whether realtime changes of the loaded event are being followed.
  bool get isFollowing => _changes != null;

  /// The URL [photo] is shown from, or `null` while it is not signed.
  String? urlFor(EventPhoto photo) => _urls[photo.path];

  /// Whether [photo] is being deleted.
  bool isDeleting(EventPhoto photo) => _deleting.contains(photo.id);

  /// `(saved, total)` while photos are being saved to the device.
  (int, int)? get saveProgress => _saveProgress;

  bool get isSaving => _saveProgress != null;

  /// Loads [eventId]'s photos and follows their changes.
  ///
  /// Opening a different event drops the previous one's photos at once.
  Future<void> loadFor(String eventId) {
    if (_eventId != eventId) {
      _eventId = eventId;
      _photos = const [];
      _hasLoaded = false;
    }
    _follow(eventId);
    return _load(eventId);
  }

  /// Reloads in the background, after a realtime change, an upload or a
  /// return to the foreground. Quiet: a failure keeps the photos on screen,
  /// a success clears a previous load error. Does nothing once the sheet has
  /// closed.
  Future<void> refresh() async {
    final eventId = _eventId;
    if (!isFollowing || eventId == null) return;
    _refresh?.cancel();
    if (isLoading) return _load(eventId);

    final token = ++_loadToken;
    try {
      final loaded = await _fetch(eventId);
      if (token != _loadToken) return;
      _photos = loaded;
      _hasLoaded = true;
      clearError();
      notifySafely();
    } on Object catch (error) {
      Logs.warning('Could not reload the photos of $eventId', error);
    }
  }

  /// Stops following the loaded event's changes. Never notifies, so it is
  /// safe from a widget's `dispose`. Uploads in progress carry on.
  void stopFollowing() {
    _refresh?.cancel();
    _refresh = null;
    unawaited(_changes?.cancel());
    _changes = null;
    _followedId = null;
  }

  /// Lets the user pick photos from [source], then uploads them to the
  /// loaded event as [uploaderId].
  ///
  /// Returns the French reason the picking or the first failed upload
  /// failed, or `null`. Failed uploads stay as tiles to retry.
  Future<String?> addFrom(
    PhotoSource source, {
    required String uploaderId,
  }) async {
    final eventId = _eventId;
    if (eventId == null) return null;
    final List<PickedPhoto> picked;
    try {
      picked = await _picker.pick(source);
    } on Object catch (error) {
      return describeError(error);
    }
    if (picked.isEmpty) return null;

    final batch = [
      for (final photo in picked)
        PendingUpload._(_uploadSerial++, eventId, photo),
    ];
    _uploads.addAll(batch);
    notifySafely();
    return _runUploads(batch, uploaderId);
  }

  /// Tries a failed [upload] again.
  Future<String?> retry(PendingUpload upload, {required String uploaderId}) {
    if (upload.isUploading || !_uploads.contains(upload)) {
      return Future.value();
    }
    upload._failure = null;
    notifySafely();
    return _runUploads([upload], uploaderId);
  }

  /// Gives up on a failed [upload].
  void dismiss(PendingUpload upload) {
    if (upload.isUploading) return;
    if (_uploads.remove(upload)) notifySafely();
  }

  /// Deletes [photo]. Returns the French reason of a refusal, or `null`.
  Future<String?> delete(EventPhoto photo) async {
    if (!_deleting.add(photo.id)) return null;
    notifySafely();
    String? failure;
    try {
      await _repository.delete(photo);
      // Invalidates a load in flight, which could bring the photo back.
      _loadToken++;
      _photos = [
        for (final kept in _photos)
          if (kept.id != photo.id) kept,
      ];
    } on Object catch (error) {
      failure = describeError(error);
    } finally {
      _deleting.remove(photo.id);
      notifySafely();
    }
    if (failure == null) unawaited(refresh());
    return failure;
  }

  /// Saves every loaded photo [viewerId] did not post (they already have
  /// their own) to the device, in the [album] album, showing [saveProgress]
  /// meanwhile. A photo that fails is skipped; a refusal of the gallery or a
  /// full device stops the saving.
  Future<PhotoSaveResult> saveOthers({
    required String? viewerId,
    required String album,
  }) =>
      _save(PhotoRules.splitForViewer(_photos, viewerId).others, album: album);

  /// Saves [photo] to the device, in the [album] album.
  Future<PhotoSaveResult> saveOne(EventPhoto photo, {required String album}) =>
      _save([photo], album: album);

  Future<PhotoSaveResult> _save(
    List<EventPhoto> photos, {
    required String album,
  }) async {
    if (isSaving || photos.isEmpty) return const PhotoSaveResult(saved: 0);
    _saveProgress = (0, photos.length);
    notifySafely();

    var saved = 0;
    var failed = 0;
    String? error;
    try {
      if (!await _saver.requestAccess()) {
        return const PhotoSaveResult(
          saved: 0,
          error:
              'L’accès à la galerie a été refusé. Autorisez-le dans les '
              'réglages.',
        );
      }
      for (final photo in photos) {
        try {
          final bytes = await _repository.download(photo.path);
          await _saver.save(bytes, fileName: photo.fileName, album: album);
          saved++;
        } on EventPhotoException catch (refusal) {
          failed++;
          error = refusal.message;
          // Nothing more would get through.
          if (refusal.kind == EventPhotoErrorKind.galleryDenied ||
              refusal.kind == EventPhotoErrorKind.noSpace) {
            failed = photos.length - saved;
            break;
          }
        } on Object catch (failure) {
          failed++;
          error ??= describeError(failure);
        }
        _saveProgress = (saved + failed, photos.length);
        notifySafely();
      }
      return PhotoSaveResult(saved: saved, failed: failed, error: error);
    } on Object catch (failure) {
      return PhotoSaveResult(
        saved: saved,
        failed: photos.length - saved,
        error: describeError(failure),
      );
    } finally {
      _saveProgress = null;
      notifySafely();
    }
  }

  /// Drops the loaded photos and stops following their changes.
  void clear() {
    stopFollowing();
    _loadToken++;
    _eventId = null;
    _photos = const [];
    _hasLoaded = false;
    notifySafely();
  }

  @override
  void dispose() {
    stopFollowing();
    super.dispose();
  }

  Future<String?> _runUploads(
    List<PendingUpload> batch,
    String uploaderId,
  ) async {
    final queue = Queue.of(batch);
    String? firstFailure;
    var anyStored = false;

    Future<void> worker() async {
      while (queue.isNotEmpty) {
        final upload = queue.removeFirst();
        try {
          await _repository.upload(
            upload.eventId,
            uploaderId: uploaderId,
            photo: upload.photo,
          );
          _uploads.remove(upload);
          anyStored = true;
        } on Object catch (error) {
          upload._failure = describeError(error);
          firstFailure ??= upload._failure;
        }
        notifySafely();
      }
    }

    await Future.wait([
      for (var i = 0; i < min(PhotoRules.parallelUploads, batch.length); i++)
        worker(),
    ]);

    if (anyStored && batch.first.eventId == _eventId) {
      // The new rows have to be read back (ids, dates, signed URLs). Not
      // through [refresh], which stays quiet once the sheet has closed.
      final eventId = batch.first.eventId;
      final token = ++_loadToken;
      try {
        final loaded = await _fetch(eventId);
        if (token == _loadToken) {
          _photos = loaded;
          _hasLoaded = true;
          notifySafely();
        }
      } on Object catch (error) {
        Logs.warning('Could not reload the photos of $eventId', error);
      }
    }
    return firstFailure;
  }

  void _follow(String eventId) {
    if (_followedId == eventId && _changes != null) return;
    stopFollowing();
    _followedId = eventId;
    _changes = _repository
        .watchChanges(eventId)
        .listen(
          (_) => _scheduleRefresh(),
          onError: (Object error) =>
              Logs.warning('Realtime unavailable for photos', error),
        );
  }

  void _scheduleRefresh() {
    _refresh?.cancel();
    _refresh = Timer(refreshDelay, () => unawaited(refresh()));
  }

  Future<void> _load(String eventId) {
    final token = ++_loadToken;
    return runAction(() async {
      final loaded = await _fetch(eventId);
      if (token != _loadToken) return;
      _photos = loaded;
      _hasLoaded = true;
    });
  }

  /// The event's photos, with the URLs they still need signed.
  Future<List<EventPhoto>> _fetch(String eventId) async {
    final loaded = await _repository.fetchForEvent(eventId);
    final now = _clock();
    final stale = [
      for (final photo in loaded)
        if (_signedAt[photo.path] case final signed
            when signed == null || now.difference(signed) >= urlRenewAfter)
          photo.path,
    ];
    if (stale.isNotEmpty) {
      final signed = await _repository.signedUrls(stale);
      for (final MapEntry(:key, :value) in signed.entries) {
        _urls[key] = value;
        _signedAt[key] = now;
      }
    }
    return loaded;
  }
}
