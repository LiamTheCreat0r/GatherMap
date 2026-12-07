import 'dart:async';

import '../../../../models/profile.dart' as row;
import '../domain/bring_item.dart';
import '../domain/bring_list_repository.dart';
import 'bring_list_mapper.dart';
import 'bring_list_remote_data_source.dart';

/// [BringListRepository] over the Supabase bring-list tables.
class SupabaseBringListRepository implements BringListRepository {
  SupabaseBringListRepository(this._source, this._mapper);

  final BringListRemoteDataSource _source;
  final BringListMapper _mapper;

  @override
  Stream<List<BringItem>> watch(String eventId) {
    final profiles = <String, row.Profile>{};
    final requested = <String>{};

    return combineLatestRows(
      _source.watchItems(eventId),
      _source.watchCommitments(eventId),
    ).asyncMap((pair) async {
      final missing = <String>{
        for (final data in pair.$1)
          if (data[BringColumns.authorId] case final String id) id,
        for (final data in pair.$2)
          if (data[BringColumns.userId] case final String id) id,
      }.difference(requested).toList();

      if (missing.isNotEmpty) {
        requested.addAll(missing);
        for (final profile in await _source.fetchProfilesByIds(missing)) {
          profiles[profile.id] = profile;
        }
      }

      return _mapper.toItems(
        itemRows: pair.$1,
        commitmentRows: pair.$2,
        profilesById: profiles,
      );
    });
  }

  @override
  Future<void> addItem(NewBringItem draft) =>
      _guard(() => _source.insertItem(_mapper.toInsert(draft)));

  @override
  Future<void> updateItem(String itemId, BringItemPatch patch) =>
      _guard(() => _source.updateItem(itemId, _mapper.toPatch(patch)));

  @override
  Future<void> deleteItem(String itemId) =>
      _guard(() => _source.deleteItem(itemId));

  @override
  Future<void> commit({
    required String itemId,
    required String userId,
    required int quantity,
  }) => _guard(
    () => _source.upsertCommitment(
      itemId: itemId,
      userId: userId,
      quantity: quantity,
    ),
  );

  @override
  Future<void> withdraw({required String itemId, required String userId}) =>
      _guard(() => _source.deleteCommitment(itemId: itemId, userId: userId));

  Future<void> _guard(Future<void> Function() operation) async {
    try {
      await operation();
    } on Object catch (error) {
      throw _mapper.mapError(error);
    }
  }
}

/// Emits the latest value of both streams once each has emitted at least
/// once. Cancelling the result cancels both sources; an error from either is
/// forwarded.
Stream<(A, B)> combineLatestRows<A, B>(Stream<A> first, Stream<B> second) {
  late final StreamController<(A, B)> controller;
  StreamSubscription<A>? firstSub;
  StreamSubscription<B>? secondSub;
  A? latestFirst;
  B? latestSecond;
  var hasFirst = false;
  var hasSecond = false;
  var done = 0;

  void emit() {
    if (hasFirst && hasSecond) {
      controller.add((latestFirst as A, latestSecond as B));
    }
  }

  void onDone() {
    if (++done == 2) controller.close();
  }

  controller = StreamController<(A, B)>(
    onListen: () {
      firstSub = first.listen(
        (value) {
          latestFirst = value;
          hasFirst = true;
          emit();
        },
        onError: controller.addError,
        onDone: onDone,
      );
      secondSub = second.listen(
        (value) {
          latestSecond = value;
          hasSecond = true;
          emit();
        },
        onError: controller.addError,
        onDone: onDone,
      );
    },
    onPause: () {
      firstSub?.pause();
      secondSub?.pause();
    },
    onResume: () {
      firstSub?.resume();
      secondSub?.resume();
    },
    onCancel: () async {
      await Future.wait([
        if (firstSub != null) firstSub!.cancel(),
        if (secondSub != null) secondSub!.cancel(),
      ]);
    },
  );
  return controller.stream;
}
