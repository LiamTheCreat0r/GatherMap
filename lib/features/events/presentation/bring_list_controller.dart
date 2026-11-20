import '../../../../core/state/base_controller.dart';
import '../domain/bring_item.dart';
import '../domain/bring_list_repository.dart';

/// Follows the bring-list of the event open in the detail sheet and runs the
/// writes made from it.
///
/// One controller is shared by the app: [open] switches it to another event.
/// Writes never touch [items] directly — the realtime watch brings the new
/// state back — so a failed write leaves the list exactly as it was.
class BringListController extends BaseController {
  BringListController(this._repository);

  final BringListRepository _repository;

  List<BringItem> _items = const [];
  String? _eventId;
  bool _hasLoaded = false;

  /// Items of the followed event, still-needed first.
  List<BringItem> get items => _items;

  /// The event currently followed, if any.
  String? get eventId => _eventId;

  /// Whether the list has been received at least once for [eventId].
  bool get hasLoaded => _hasLoaded;

  /// Starts following [eventId]'s list. A different event clears the old
  /// list immediately so its items never flash under the new event.
  void open(String eventId) {
    if (_eventId == eventId && isWatching) return;
    if (_eventId != eventId) {
      _eventId = eventId;
      _items = const [];
      _hasLoaded = false;
    }
    clearError();
    watchTable<List<BringItem>>(
      _repository.watch(eventId),
      onData: (items) {
        _items = sortForDisplay(items);
        _hasLoaded = true;
      },
    );
    notifySafely();
  }

  /// Stops following and forgets the list, e.g. when the sheet closes.
  void close() {
    stopWatch();
    _eventId = null;
    _items = const [];
    _hasLoaded = false;
    notifySafely();
  }

  Future<void> addItem(NewBringItem draft) =>
      runAction(() => _repository.addItem(draft));

  Future<void> updateItem(String itemId, BringItemPatch patch) =>
      runAction(() => _repository.updateItem(itemId, patch));

  Future<void> deleteItem(String itemId) =>
      runAction(() => _repository.deleteItem(itemId));

  Future<void> commit({
    required String itemId,
    required String userId,
    required int quantity,
  }) => runAction(
    () =>
        _repository.commit(itemId: itemId, userId: userId, quantity: quantity),
  );

  Future<void> withdraw({required String itemId, required String userId}) =>
      runAction(() => _repository.withdraw(itemId: itemId, userId: userId));
}
