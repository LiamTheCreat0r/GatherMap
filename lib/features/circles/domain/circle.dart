/// Someone the circles feature shows: a member, or a friend who can be added.
class CirclePerson {
  const CirclePerson({
    required this.id,
    required this.displayName,
    this.username = '',
  });

  /// Profile id.
  final String id;

  /// "Prénom Nom", falling back to the handle.
  final String displayName;

  /// Handle without the `@`; empty when not chosen yet.
  final String username;
}

/// A circle with its members, as the info page shows it.
class CircleDetails {
  const CircleDetails({
    required this.id,
    required this.name,
    required this.ownerId,
    this.members = const [],
  });

  final String id;

  /// As stored; empty for a circle created before names were required.
  final String name;

  /// Who created it, and the only one who can manage it.
  final String ownerId;

  /// Everyone in the circle, its owner included, owner first then by name.
  final List<CirclePerson> members;

  bool isOwner(String? userId) => userId != null && userId == ownerId;

  bool hasMember(String userId) => members.any((m) => m.id == userId);

  /// [name], or for an unnamed circle its members seen by [viewerId].
  String displayNameFor(String? viewerId) {
    final trimmed = name.trim();
    if (trimmed.isNotEmpty) return trimmed;
    final others = [
      for (final member in members)
        if (member.id != viewerId) member.displayName,
    ];
    if (others.isEmpty) return 'Cercle sans nom';
    final shown = others.take(2).join(', ');
    final rest = others.length - 2;
    return rest > 0 ? '$shown +$rest' : shown;
  }
}

/// Rules shared by the create form and the rename dialog (the
/// `circle_name_length` check enforces the same).
abstract final class CircleRules {
  static const int maxNameLength = 60;

  /// Why [name] cannot be used, or `null` when it can.
  static String? nameError(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return 'Donnez un nom au cercle.';
    if (trimmed.length > maxNameLength) {
      return 'Le nom ne peut pas dépasser $maxNameLength caractères.';
    }
    return null;
  }
}

/// A circle write the database refused for a reason the user can act on.
/// [toString] is the message, so `describeError` shows it as is.
class CircleException implements Exception {
  const CircleException(this.message);

  final String message;

  @override
  String toString() => message;
}
