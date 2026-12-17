import 'chat_summary.dart';

/// Rules of the Messages list and the message composer.
abstract final class ChatRules {
  /// How long after its start an event's chat stays in the Messages list.
  /// Past that, it is only reachable from the event itself.
  static const Duration eventChatWindow = Duration(hours: 12);

  /// Longest message accepted (the `message_content_length` check).
  static const int maxMessageLength = 2000;

  /// Event chats of events starting on or before this are hidden at [now].
  static DateTime eventCutoff(DateTime now) => now.subtract(eventChatWindow);

  /// Whether an event starting at [scheduledAt] still has its chat listed at
  /// [now]. Exactly [eventChatWindow] after the start counts as gone.
  static bool isEventChatListed(DateTime scheduledAt, DateTime now) =>
      scheduledAt.isAfter(eventCutoff(now));

  /// Largest photo accepted (the `chat-images` bucket's file size limit).
  static const int maxImageBytes = 5 * 1024 * 1024;

  /// The text to send for what was typed, or `null` when there is nothing
  /// to send.
  static String? sendable(String typed) {
    final text = typed.trim();
    if (text.isEmpty || text.length > maxMessageLength) return null;
    return text;
  }

  /// Whether a message can go out: some text, a photo, or both — never a
  /// text over [maxMessageLength].
  static bool canSend(String typed, {bool withImage = false}) {
    final text = typed.trim();
    if (text.length > maxMessageLength) return false;
    return text.isNotEmpty || withImage;
  }

  /// Whether a photo of [bytes] bytes fits under [maxImageBytes].
  static bool imageFits(int bytes) => bytes <= maxImageBytes;
}

/// The three sections of the Messages list, in display order.
class ChatSections {
  const ChatSections({
    this.events = const [],
    this.circles = const [],
    this.friends = const [],
  });

  final List<ChatSummary> events;
  final List<ChatSummary> circles;
  final List<ChatSummary> friends;

  bool get isEmpty => events.isEmpty && circles.isEmpty && friends.isEmpty;
}

/// Splits [chats] into sections, drops event chats outside the window at
/// [now], and orders each section: latest message first, then the silent
/// ones — events by start, circles and friends by name.
ChatSections sectionChats(List<ChatSummary> chats, DateTime now) {
  final events = <ChatSummary>[];
  final circles = <ChatSummary>[];
  final friends = <ChatSummary>[];

  for (final chat in chats) {
    switch (chat.kind) {
      case ChatKind.event:
        final start = chat.scheduledAt;
        if (start != null && ChatRules.isEventChatListed(start, now)) {
          events.add(chat);
        }
      case ChatKind.circle:
        circles.add(chat);
      case ChatKind.friend:
        friends.add(chat);
    }
  }

  return ChatSections(
    events: events..sort(compareChats),
    circles: circles..sort(compareChats),
    friends: friends..sort(compareChats),
  );
}

/// Latest activity first; chats without messages after those that have
/// some, events by start then everything by name.
int compareChats(ChatSummary a, ChatSummary b) {
  final aLast = a.lastActivity;
  final bLast = b.lastActivity;
  if (aLast != null && bLast != null) {
    final byActivity = bLast.compareTo(aLast);
    if (byActivity != 0) return byActivity;
  } else if (aLast != null) {
    return -1;
  } else if (bLast != null) {
    return 1;
  } else if (a.kind == ChatKind.event && b.kind == ChatKind.event) {
    final aStart = a.scheduledAt;
    final bStart = b.scheduledAt;
    if (aStart != null && bStart != null) {
      final byStart = aStart.compareTo(bStart);
      if (byStart != 0) return byStart;
    }
  }
  final byName = a.displayTitle.toLowerCase().compareTo(
    b.displayTitle.toLowerCase(),
  );
  return byName != 0 ? byName : a.id.compareTo(b.id);
}
