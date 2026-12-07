import 'event_guest.dart';

/// One attendee's promise to bring [quantity] of an item.
class BringCommitment {
  const BringCommitment({
    required this.id,
    required this.itemId,
    required this.person,
    required this.quantity,
  });

  final String id;
  final String itemId;

  /// Who committed; `person.id` is their profile id.
  final EventPerson person;

  final int quantity;

  String get userId => person.id;
}

/// Something an event needs, with the commitments made against it.
///
/// Totals are derived from [commitments], so a realtime refresh of either
/// table is enough to keep "X / Y" correct.
class BringItem {
  const BringItem({
    required this.id,
    required this.eventId,
    required this.authorId,
    required this.name,
    required this.quantity,
    this.note,
    required this.createdAt,
    this.commitments = const [],
  });

  final String id;
  final String eventId;

  /// Who added the item; they (and the organiser) may edit or delete it.
  final String authorId;

  final String name;

  /// Target quantity.
  final int quantity;

  /// Optional unit or remark, e.g. "bouteilles".
  final String? note;

  final DateTime createdAt;
  final List<BringCommitment> commitments;

  /// Sum of every commitment's quantity.
  int get committed =>
      commitments.fold(0, (total, commitment) => total + commitment.quantity);

  /// How much is still needed; never negative.
  int get remaining {
    final left = quantity - committed;
    return left < 0 ? 0 : left;
  }

  bool get isCovered => remaining == 0;

  /// [userId]'s commitment on this item, if any.
  BringCommitment? commitmentOf(String? userId) {
    if (userId == null) return null;
    for (final commitment in commitments) {
      if (commitment.userId == userId) return commitment;
    }
    return null;
  }

  /// The most [userId] may commit: what is left plus what they already hold.
  int maxFor(String? userId) =>
      remaining + (commitmentOf(userId)?.quantity ?? 0);
}

/// An item that has not been inserted yet.
class NewBringItem {
  const NewBringItem({
    required this.eventId,
    required this.authorId,
    required this.name,
    this.quantity = 1,
    this.note,
  });

  final String eventId;
  final String authorId;
  final String name;
  final int quantity;
  final String? note;
}

/// The editable fields of an item; unset fields keep their stored value.
class BringItemPatch {
  const BringItemPatch({
    this.name,
    this.quantity,
    this.note,
    this.clearNote = false,
  });

  final String? name;
  final int? quantity;
  final String? note;

  /// Removes the note; takes precedence over [note].
  final bool clearNote;
}

/// Why an item's fields were rejected before reaching the server.
enum BringItemProblem {
  emptyName,
  nameTooLong,
  noteTooLong,
  quantityOutOfRange,
}

/// Validation shared by the add and edit forms. Mirrors the table's `check`
/// constraints so the common mistakes never make a round trip.
abstract final class BringItemRules {
  static const int nameMaxLength = 60;
  static const int noteMaxLength = 60;
  static const int minQuantity = 1;
  static const int maxQuantity = 999;

  /// The first problem with these fields, or `null` when they are valid.
  static BringItemProblem? validate({
    required String name,
    required int quantity,
    String? note,
  }) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return BringItemProblem.emptyName;
    if (trimmed.length > nameMaxLength) return BringItemProblem.nameTooLong;
    if (note != null && note.trim().length > noteMaxLength) {
      return BringItemProblem.noteTooLong;
    }
    if (quantity < minQuantity || quantity > maxQuantity) {
      return BringItemProblem.quantityOutOfRange;
    }
    return null;
  }

  /// Whether [name] already exists among [items] (trimmed, case-insensitive).
  ///
  /// [ignoreId] skips the item being edited.
  static bool isDuplicate(
    String name,
    Iterable<BringItem> items, {
    String? ignoreId,
  }) {
    final key = name.trim().toLowerCase();
    if (key.isEmpty) return false;
    return items.any(
      (item) => item.id != ignoreId && item.name.trim().toLowerCase() == key,
    );
  }

  /// French message for [problem], shown under the form.
  static String describe(BringItemProblem problem) => switch (problem) {
    BringItemProblem.emptyName => 'Donne un nom à cet élément.',
    BringItemProblem.nameTooLong =>
      'Le nom ne peut pas dépasser $nameMaxLength caractères.',
    BringItemProblem.noteTooLong =>
      'La précision ne peut pas dépasser $noteMaxLength caractères.',
    BringItemProblem.quantityOutOfRange =>
      'La quantité doit être entre $minQuantity et $maxQuantity.',
  };
}

/// Still-needed items first, then covered ones; oldest first in each group.
List<BringItem> sortForDisplay(Iterable<BringItem> items) {
  final sorted = items.toList()
    ..sort((a, b) {
      if (a.isCovered != b.isCovered) return a.isCovered ? 1 : -1;
      final byDate = a.createdAt.compareTo(b.createdAt);
      return byDate != 0 ? byDate : a.id.compareTo(b.id);
    });
  return sorted;
}

/// Why the server refused a bring-list write.
enum BringListErrorKind {
  overCommit,
  targetBelowCommitted,
  eventStarted,
  itemMissing,
  forbidden,
}

/// A bring-list rule enforced by the server, surfaced in the user's words.
///
/// [toString] is the message: `describeError` falls back to it, so controllers
/// show it without special casing.
class BringListException implements Exception {
  const BringListException(this.kind, {this.amount});

  final BringListErrorKind kind;

  /// The remaining quantity ([BringListErrorKind.overCommit]) or the committed
  /// quantity ([BringListErrorKind.targetBelowCommitted]).
  final int? amount;

  @override
  String toString() => switch (kind) {
    BringListErrorKind.overCommit =>
      amount == null || amount! <= 0
          ? 'Cet élément est déjà entièrement couvert.'
          : 'Il n’en manque plus que $amount.',
    BringListErrorKind.targetBelowCommitted =>
      '${amount ?? 'Des quantités'} sont déjà promis : impossible de descendre en dessous.',
    BringListErrorKind.eventStarted =>
      'L’événement a commencé : la liste est figée.',
    BringListErrorKind.itemMissing => 'Cet élément vient d’être supprimé.',
    BringListErrorKind.forbidden =>
      'Tu n’as pas le droit de modifier cette liste.',
  };
}
