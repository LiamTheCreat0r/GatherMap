import 'dart:async';

import '../../../core/logging/logs.dart';
import '../../../core/state/base_controller.dart';
import '../domain/chat_list_rules.dart';
import '../domain/chat_repository.dart';
import '../domain/chat_summary.dart';

/// The Messages list: every conversation of the signed-in user, kept live.
///
/// Follows the session like `FriendController`: [syncSession] is called from
/// the provider scope on every auth change, loads the summaries and starts
/// listening to [ChatRepository.watchChanges]. Bursts of changes are folded
/// into one reload after [refreshDelay].
class ChatListController extends BaseController {
  ChatListController(
    this._repository, {
    DateTime Function()? clock,
    this.refreshDelay = const Duration(milliseconds: 300),
  }) : _clock = clock ?? DateTime.now;

  final ChatRepository _repository;
  final DateTime Function() _clock;

  /// How long to wait after a realtime change before reloading.
  final Duration refreshDelay;

  String? _userId;
  List<ChatSummary> _chats = const [];
  bool _hasLoaded = false;
  int _loadToken = 0;
  StreamSubscription<void>? _changes;
  Timer? _refresh;

  /// The signed-in user the list belongs to, or `null` when signed out.
  String? get userId => _userId;

  /// Every loaded conversation, unsorted.
  List<ChatSummary> get chats => List.unmodifiable(_chats);

  /// Whether the summaries have been received at least once.
  bool get hasLoaded => _hasLoaded;

  /// The list as shown now: sectioned, ordered, past event chats dropped.
  ChatSections get sections => sectionChats(_chats, _clock());

  /// The loaded summary of [chatId], if any.
  ChatSummary? find(String chatId) {
    for (final chat in _chats) {
      if (chat.id == chatId) return chat;
    }
    return null;
  }

  /// The loaded summary of the circle [circleId]'s chat, if any.
  ChatSummary? forCircle(String circleId) {
    for (final chat in _chats) {
      if (chat.circleId == circleId) return chat;
    }
    return null;
  }

  /// Points the controller at a new signed-in user.
  ///
  /// Called from a provider `update`, i.e. during a build, so the work starts
  /// from a microtask.
  void syncSession(String? userId) {
    if (userId == _userId) return;
    _userId = userId;
    _chats = const [];
    _hasLoaded = false;
    _loadToken++;
    _stopFollowing();

    scheduleMicrotask(() {
      if (_userId != userId) return;
      clearError();
      notifySafely();
      if (userId != null) {
        _follow();
        unawaited(load());
      }
    });
  }

  /// Reloads the summaries.
  Future<void> load() {
    if (_userId == null) return Future.value();
    final token = ++_loadToken;
    return runAction(() async {
      final loaded = await _repository.fetchSummaries(
        eventsSince: ChatRules.eventCutoff(_clock()),
      );
      if (token != _loadToken) return;
      _chats = loaded;
      _hasLoaded = true;
    });
  }

  /// Clears [chatId]'s unread badge without waiting for a reload; the
  /// conversation has just been read.
  void markReadLocally(String chatId) {
    final index = _chats.indexWhere(
      (chat) => chat.id == chatId && chat.unreadCount != 0,
    );
    if (index < 0) return;
    _chats = [..._chats]..[index] = _chats[index].copyWith(unreadCount: 0);
    notifySafely();
  }

  void _follow() {
    _changes = _repository.watchChanges().listen(
      (_) => _scheduleRefresh(),
      // The list still works without realtime; it refreshes on pull, on
      // resume and once the channel is joined again.
      onError: (Object error) =>
          Logs.warning('Realtime unavailable for chats', error),
    );
  }

  void _scheduleRefresh() {
    _refresh?.cancel();
    _refresh = Timer(refreshDelay, () => unawaited(load()));
  }

  void _stopFollowing() {
    _refresh?.cancel();
    _refresh = null;
    unawaited(_changes?.cancel());
    _changes = null;
  }

  @override
  void dispose() {
    _stopFollowing();
    super.dispose();
  }
}
