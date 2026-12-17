import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gathermap/features/events/domain/event_photo.dart';

import '../../../support/fake_event_photo_repository.dart';

void main() {
  final start = DateTime(2026, 12, 20, 20);

  group('PhotoRules.canUpload', () {
    test('an attendee may post once the event has started', () {
      expect(
        PhotoRules.canUpload(
          isAttendee: true,
          scheduledAt: start,
          now: start.add(const Duration(hours: 3)),
        ),
        isTrue,
      );
    });

    test('exactly at the start time counts as started', () {
      expect(
        PhotoRules.canUpload(isAttendee: true, scheduledAt: start, now: start),
        isTrue,
      );
    });

    test('nobody posts before the start', () {
      expect(
        PhotoRules.canUpload(
          isAttendee: true,
          scheduledAt: start,
          now: start.subtract(const Duration(minutes: 1)),
        ),
        isFalse,
      );
    });

    test('someone not coming never posts', () {
      expect(
        PhotoRules.canUpload(
          isAttendee: false,
          scheduledAt: start,
          now: start.add(const Duration(days: 2)),
        ),
        isFalse,
      );
    });
  });

  group('PhotoRules.canDelete', () {
    final photo = fakePhoto('p1', uploaderId: 'lea');

    test('the uploader and the organiser may delete', () {
      expect(
        PhotoRules.canDelete(viewerId: 'lea', photo: photo, ownerId: 'maya'),
        isTrue,
      );
      expect(
        PhotoRules.canDelete(viewerId: 'maya', photo: photo, ownerId: 'maya'),
        isTrue,
      );
    });

    test('another guest or nobody may not', () {
      expect(
        PhotoRules.canDelete(viewerId: 'tom', photo: photo, ownerId: 'maya'),
        isFalse,
      );
      expect(
        PhotoRules.canDelete(viewerId: null, photo: photo, ownerId: 'maya'),
        isFalse,
      );
    });
  });

  test('sortForDisplay puts the newest first, ties by id', () {
    final sorted = PhotoRules.sortForDisplay([
      fakePhoto('b', createdAt: DateTime(2026, 12, 1)),
      fakePhoto('c', createdAt: DateTime(2026, 12, 3)),
      fakePhoto('a', createdAt: DateTime(2026, 12, 1)),
    ]);
    expect(sorted.map((photo) => photo.id), ['c', 'a', 'b']);
  });

  test('splitForViewer keeps the viewer\'s photos apart, in order', () {
    final photos = [
      fakePhoto('a', uploaderId: 'tom'),
      fakePhoto('b', uploaderId: 'lea'),
      fakePhoto('c', uploaderId: 'maya'),
      fakePhoto('d', uploaderId: 'lea'),
    ];

    final split = PhotoRules.splitForViewer(photos, 'lea');
    expect(split.mine.map((photo) => photo.id), ['b', 'd']);
    expect(split.others.map((photo) => photo.id), ['a', 'c']);
    expect(PhotoRules.displayOrder(photos, 'lea').map((photo) => photo.id), [
      'b',
      'd',
      'a',
      'c',
    ]);

    final signedOut = PhotoRules.splitForViewer(photos, null);
    expect(signedOut.mine, isEmpty);
    expect(signedOut.others, hasLength(4));
  });

  test('albumName drops what file systems refuse', () {
    expect(PhotoRules.albumName('Anniv: Léa / 30 ans'), 'Anniv Léa 30 ans');
    expect(PhotoRules.albumName('  ???  '), 'GatherMap');
  });

  test('a picked photo keeps the extension of its type', () {
    PickedPhoto picked(String type) =>
        PickedPhoto(bytes: Uint8List(0), name: 'x', mimeType: type);
    expect(picked('image/jpeg').extension, 'jpg');
    expect(picked('image/png').extension, 'png');
    expect(picked('image/heic').extension, 'heic');
    expect(picked('application/octet-stream').extension, 'jpg');
  });

  test('a photo is saved under its file name', () {
    expect(fakePhoto('p1').fileName, 'p1.jpg');
  });
}
