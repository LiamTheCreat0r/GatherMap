import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:gathermap/features/events/domain/event_photo.dart';
import 'package:gathermap/features/events/presentation/event_photo_controller.dart';

import '../../../support/fake_event_photo_repository.dart';

void main() {
  late FakeEventPhotoRepository repository;
  late FakePhotoPicker picker;
  late FakePhotoSaver saver;
  late DateTime now;
  late EventPhotoController controller;

  setUp(() {
    repository = FakeEventPhotoRepository(
      photos: [
        fakePhoto('old', createdAt: DateTime(2026, 12, 1)),
        fakePhoto('new', createdAt: DateTime(2026, 12, 2)),
        fakePhoto('other', eventId: 'evt-2'),
      ],
    );
    picker = FakePhotoPicker();
    saver = FakePhotoSaver();
    now = DateTime(2026, 12, 17, 12);
    controller = EventPhotoController(
      repository,
      picker: picker,
      saver: saver,
      refreshDelay: Duration.zero,
      clock: () => now,
    );
  });

  tearDown(() => controller.dispose());

  /// Lets the zero-length timers and the fake's futures run.
  Future<void> settle() async {
    for (var i = 0; i < 5; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  test(
    'loads the event photos newest first, signed, and follows them',
    () async {
      await controller.loadFor('evt-1');

      expect(controller.hasLoaded, isTrue);
      expect(controller.photos.map((photo) => photo.id), ['new', 'old']);
      expect(
        controller.urlFor(controller.photos.first),
        startsWith('https://'),
      );
      expect(
        repository.signed.single,
        unorderedEquals(['evt-1/new.jpg', 'evt-1/old.jpg']),
      );
      expect(controller.isFollowing, isTrue);
      expect(repository.changes.hasListener, isTrue);
    },
  );

  test('a realtime change reloads quietly', () async {
    await controller.loadFor('evt-1');
    repository.photos.add(
      fakePhoto('posted', createdAt: DateTime(2026, 12, 3), uploaderId: 'tom'),
    );
    final statuses = <bool>[];
    controller.addListener(() => statuses.add(controller.isLoading));

    repository.changes.add(null);
    await settle();

    expect(controller.photos.first.id, 'posted');
    expect(statuses, isNot(contains(true)));
    // Only the new photo needed a URL.
    expect(repository.signed.last, ['evt-1/posted.jpg']);
  });

  test('URLs are signed again once close to expiring', () async {
    await controller.loadFor('evt-1');
    now = now.add(const Duration(minutes: 10));
    await controller.refresh();
    expect(repository.signed, hasLength(1));

    now = now.add(EventPhotoController.urlRenewAfter);
    await controller.refresh();
    expect(repository.signed, hasLength(2));
    expect(repository.signed.last, hasLength(2));
  });

  test('opening another event drops the previous photos at once', () async {
    await controller.loadFor('evt-1');
    final load = controller.loadFor('evt-2');
    expect(controller.photos, isEmpty);
    expect(controller.hasLoaded, isFalse);
    await load;
    expect(controller.photos.map((photo) => photo.id), ['other']);
  });

  test(
    'stopFollowing closes the channel and refresh then does nothing',
    () async {
      await controller.loadFor('evt-1');
      controller.stopFollowing();
      expect(repository.changes.hasListener, isFalse);

      final before = repository.fetches;
      await controller.refresh();
      expect(repository.fetches, before);
    },
  );

  test('a failed load is reported, a later reload clears it', () async {
    repository.fetchError = StateError('offline');
    await controller.loadFor('evt-1');
    expect(controller.hasError, isTrue);
    expect(controller.hasLoaded, isFalse);

    repository.fetchError = null;
    await controller.refresh();
    expect(controller.hasError, isFalse);
    expect(controller.photos, hasLength(2));
  });

  group('uploads', () {
    test('picked photos are uploaded as the viewer, then read back', () async {
      await controller.loadFor('evt-1');
      picker.next = [fakePicked('a'), fakePicked('b')];

      final adding = controller.addFrom(PhotoSource.gallery, uploaderId: 'lea');
      await Future<void>.delayed(Duration.zero);
      expect(controller.uploads, hasLength(2));
      expect(controller.uploads.every((upload) => upload.isUploading), isTrue);

      expect(await adding, isNull);
      expect(picker.sources, [PhotoSource.gallery]);
      expect(repository.uploaded, [
        ('evt-1', 'lea', 'a.jpg'),
        ('evt-1', 'lea', 'b.jpg'),
      ]);
      expect(controller.uploads, isEmpty);
      expect(controller.photos, hasLength(4));
    });

    test('a cancelled picker uploads nothing', () async {
      await controller.loadFor('evt-1');
      expect(
        await controller.addFrom(PhotoSource.camera, uploaderId: 'lea'),
        isNull,
      );
      expect(repository.uploaded, isEmpty);
      expect(controller.uploads, isEmpty);
    });

    test('a picker refusal is returned in French', () async {
      await controller.loadFor('evt-1');
      picker.error = const EventPhotoException(
        EventPhotoErrorKind.cameraDenied,
      );
      expect(
        await controller.addFrom(PhotoSource.camera, uploaderId: 'lea'),
        contains('appareil photo'),
      );
    });

    test('a failed upload stays to retry or dismiss', () async {
      await controller.loadFor('evt-1');
      picker.next = [fakePicked('ok'), fakePicked('bad'), fakePicked('bad2')];
      repository.uploadError = (photo) => photo.name.startsWith('bad')
          ? const EventPhotoException(EventPhotoErrorKind.forbidden)
          : null;

      final failure = await controller.addFrom(
        PhotoSource.gallery,
        uploaderId: 'lea',
      );

      expect(failure, contains('participants'));
      expect(repository.uploaded.map((upload) => upload.$3), ['ok.jpg']);
      expect(controller.uploads, hasLength(2));
      expect(controller.uploads.first.failure, contains('participants'));
      expect(controller.photos, hasLength(3));

      repository.uploadError = null;
      expect(
        await controller.retry(controller.uploads.first, uploaderId: 'lea'),
        isNull,
      );
      expect(controller.uploads, hasLength(1));
      expect(controller.photos, hasLength(4));

      controller.dismiss(controller.uploads.single);
      expect(controller.uploads, isEmpty);
    });

    test('uploads belong to their event', () async {
      await controller.loadFor('evt-1');
      picker.next = [fakePicked('a')];
      repository.uploadError = (_) => StateError('offline');
      await controller.addFrom(PhotoSource.gallery, uploaderId: 'lea');
      expect(controller.uploads, hasLength(1));

      await controller.loadFor('evt-2');
      expect(controller.uploads, isEmpty);
      await controller.loadFor('evt-1');
      expect(controller.uploads, hasLength(1));
    });
  });

  group('delete', () {
    test('removes the photo', () async {
      await controller.loadFor('evt-1');
      final photo = controller.photos.first;

      expect(await controller.delete(photo), isNull);
      expect(repository.deleted, [photo.id]);
      expect(controller.photos.map((kept) => kept.id), ['old']);
    });

    test('a refusal keeps the photo and is returned', () async {
      await controller.loadFor('evt-1');
      repository.deleteError = const EventPhotoException(
        EventPhotoErrorKind.forbidden,
      );

      expect(await controller.delete(controller.photos.first), isNotNull);
      expect(controller.photos, hasLength(2));
      expect(controller.isDeleting(controller.photos.first), isFalse);
    });

    test('a reload started before cannot bring it back', () async {
      await controller.loadFor('evt-1');
      final hold = Completer<void>();
      repository.holdNextFetch = hold;
      final reload = controller.refresh();

      await controller.delete(controller.photos.first);
      hold.complete();
      await reload;
      await settle();

      expect(controller.photos.map((kept) => kept.id), ['old']);
    });
  });

  group('saving to the device', () {
    test('saves every photo into the album, with progress', () async {
      await controller.loadFor('evt-1');
      final progress = <(int, int)?>[];
      controller.addListener(() => progress.add(controller.saveProgress));

      final result = await controller.saveOthers(
        viewerId: 'ines',
        album: 'Rooftop Party',
      );

      expect(result.saved, 2);
      expect(result.failed, 0);
      expect(saver.saved, [
        ('new.jpg', 'Rooftop Party'),
        ('old.jpg', 'Rooftop Party'),
      ]);
      expect(progress, [(0, 2), (1, 2), (2, 2), null]);
      expect(controller.isSaving, isFalse);
    });

    test('skips the photos the viewer posted', () async {
      repository.photos.add(
        fakePhoto('toms', uploaderId: 'tom', createdAt: DateTime(2026, 12, 3)),
      );
      await controller.loadFor('evt-1');

      final result = await controller.saveOthers(
        viewerId: 'lea',
        album: 'Fête',
      );

      expect(result.saved, 1);
      expect(saver.saved, [('toms.jpg', 'Fête')]);
      expect(repository.downloaded, ['evt-1/toms.jpg']);
    });

    test('nothing to save when every photo is the viewer\'s', () async {
      await controller.loadFor('evt-1');

      final result = await controller.saveOthers(
        viewerId: 'lea',
        album: 'Fête',
      );

      expect(result.saved, 0);
      expect(saver.saved, isEmpty);
      expect(controller.isSaving, isFalse);
    });

    test('a photo that fails is skipped', () async {
      await controller.loadFor('evt-1');
      repository.downloadError = (path) =>
          path.endsWith('new.jpg') ? StateError('404') : null;

      final result = await controller.saveOthers(
        viewerId: 'ines',
        album: 'Fête',
      );

      expect(result.saved, 1);
      expect(result.failed, 1);
      expect(saver.saved.single.$1, 'old.jpg');
    });

    test('a refused gallery stops before downloading', () async {
      await controller.loadFor('evt-1');
      saver.granted = false;

      final result = await controller.saveOthers(
        viewerId: 'ines',
        album: 'Fête',
      );

      expect(result.saved, 0);
      expect(result.error, contains('galerie'));
      expect(repository.downloaded, isEmpty);
    });

    test('a full device stops the saving', () async {
      await controller.loadFor('evt-1');
      saver.saveError = (_) =>
          const EventPhotoException(EventPhotoErrorKind.noSpace);

      final result = await controller.saveOthers(
        viewerId: 'ines',
        album: 'Fête',
      );

      expect(result.saved, 0);
      expect(result.failed, 2);
      expect(result.error, contains('espace'));
      expect(repository.downloaded, hasLength(1));
    });

    test('saves a single photo', () async {
      await controller.loadFor('evt-1');
      final result = await controller.saveOne(
        controller.photos.last,
        album: 'Fête',
      );
      expect(result.saved, 1);
      expect(saver.saved, [('old.jpg', 'Fête')]);
    });
  });
}
