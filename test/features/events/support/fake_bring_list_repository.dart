import 'dart:async';

import 'package:gathermap/features/events/domain/bring_item.dart';
import 'package:gathermap/features/events/domain/bring_list_repository.dart';

/// Hand-written [BringListRepository] for controller and widget tests.
///
/// [emit] pushes a list to whoever watches, every write is recorded in
/// [calls], and [failWith] makes the next writes throw.
class FakeBringListRepository implements BringListRepository {
  final StreamController<List<BringItem>> _controller =
      StreamController<List<BringItem>>.broadcast();

  final List<String> watchedEventIds = [];
  final List<(String, Object)> calls = [];

  /// Thrown by every write while set.
  Object? failWith;

  bool get hasListener => _controller.hasListener;

  void emit(List<BringItem> items) => _controller.add(items);

  void emitError(Object error) => _controller.addError(error);

  Future<void> dispose() => _controller.close();

  @override
  Stream<List<BringItem>> watch(String eventId) {
    watchedEventIds.add(eventId);
    return _controller.stream;
  }

  Future<void> _record(String name, Object args) async {
    calls.add((name, args));
    final error = failWith;
    if (error != null) throw error;
  }

  @override
  Future<void> addItem(NewBringItem draft) => _record('add', draft);

  @override
  Future<void> updateItem(String itemId, BringItemPatch patch) =>
      _record('update', (itemId, patch));

  @override
  Future<void> deleteItem(String itemId) => _record('delete', itemId);

  @override
  Future<void> commit({
    required String itemId,
    required String userId,
    required int quantity,
  }) => _record('commit', (itemId, userId, quantity));

  @override
  Future<void> withdraw({required String itemId, required String userId}) =>
      _record('withdraw', (itemId, userId));
}
