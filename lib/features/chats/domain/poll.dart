/// One answer a poll offers.
class PollOption {
  const PollOption({required this.id, required this.label});

  final String id;
  final String label;
}

/// A poll posted in a conversation (`supabase/migrations/
/// 20261216120000_chat_polls_and_gifs.sql`).
///
/// Its author chose at creation whether a person picks one option or
/// several ([allowsMultiple]); anyone in the conversation may change their
/// answer until the author closes it.
class Poll {
  const Poll({
    required this.id,
    required this.messageId,
    required this.chatId,
    required this.authorId,
    required this.question,
    required this.options,
    this.allowsMultiple = false,
    this.closedAt,
    this.votes = const {},
  });

  final String id;

  /// The message that shows it in the thread.
  final String messageId;
  final String chatId;
  final String authorId;
  final String question;

  /// In the order the author wrote them.
  final List<PollOption> options;
  final bool allowsMultiple;
  final DateTime? closedAt;

  /// Option id → who picked it.
  final Map<String, Set<String>> votes;

  bool get isClosed => closedAt != null;

  bool isAuthor(String? userId) => userId != null && authorId == userId;

  /// How many people picked [optionId].
  int votesFor(String optionId) => votes[optionId]?.length ?? 0;

  /// How many people answered, whatever they picked.
  int get voterCount => {for (final voters in votes.values) ...voters}.length;

  /// The options [userId] picked.
  Set<String> choicesOf(String userId) => {
    for (final entry in votes.entries)
      if (entry.value.contains(userId)) entry.key,
  };

  /// What [userId]'s answer becomes when they tap [optionId]: a single-choice
  /// poll moves to it (or withdraws it when it was already picked), a
  /// multiple-choice one toggles it.
  Set<String> toggled(String userId, String optionId) {
    final current = choicesOf(userId);
    if (current.contains(optionId)) return current..remove(optionId);
    if (!allowsMultiple) return {optionId};
    return current..add(optionId);
  }

  /// This poll with [userId]'s answer replaced by [choices].
  Poll withChoices(String userId, Set<String> choices) => copyWith(
    votes: {
      for (final option in options)
        option.id: {
          for (final voter in votes[option.id] ?? const <String>{})
            if (voter != userId) voter,
          if (choices.contains(option.id)) userId,
        },
    },
  );

  Poll copyWith({DateTime? closedAt, Map<String, Set<String>>? votes}) => Poll(
    id: id,
    messageId: messageId,
    chatId: chatId,
    authorId: authorId,
    question: question,
    options: options,
    allowsMultiple: allowsMultiple,
    closedAt: closedAt ?? this.closedAt,
    votes: votes ?? this.votes,
  );
}

/// A poll being written, before it is posted.
class PollDraft {
  const PollDraft({
    required this.question,
    required this.options,
    this.allowsMultiple = false,
  });

  final String question;
  final List<String> options;
  final bool allowsMultiple;

  /// The question, trimmed.
  String get cleanQuestion => question.trim();

  /// The options trimmed, blank ones left out.
  List<String> get cleanOptions => [
    for (final option in options)
      if (option.trim().isNotEmpty) option.trim(),
  ];

  /// Why it cannot be posted yet, or `null` when it can.
  String? get problem => PollRules.problemWith(this);
}

/// The limits the database enforces on polls (`create_poll`).
abstract final class PollRules {
  static const int minOptions = 2;
  static const int maxOptions = 10;
  static const int maxQuestionLength = 200;
  static const int maxOptionLength = 80;

  static String? problemWith(PollDraft draft) {
    if (draft.cleanQuestion.isEmpty) return 'Posez une question.';
    if (draft.cleanQuestion.length > maxQuestionLength) {
      return 'La question fait plus de $maxQuestionLength caractères.';
    }
    final options = draft.cleanOptions;
    if (options.length < minOptions) {
      return 'Proposez au moins $minOptions réponses.';
    }
    if (options.length > maxOptions) {
      return 'Pas plus de $maxOptions réponses.';
    }
    if (options.any((option) => option.length > maxOptionLength)) {
      return 'Une réponse fait plus de $maxOptionLength caractères.';
    }
    final distinct = {for (final option in options) option.toLowerCase()};
    if (distinct.length != options.length) {
      return 'Deux réponses sont identiques.';
    }
    return null;
  }
}
