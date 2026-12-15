import 'package:gathermap/features/invitations/domain/event_invite_repository.dart';
import 'package:gathermap/features/invitations/domain/invite_options.dart';

/// In-memory [EventInviteRepository] that records what it is asked to send.
class FakeEventInviteRepository implements EventInviteRepository {
  FakeEventInviteRepository({
    this.options = const InviteOptions(),
    this.loadFailure,
    this.sendFailure,
    this.selection = const InviteSelection(),
    this.selectionFailure,
  });

  InviteOptions options;

  /// Selection already stored for the event being edited.
  InviteSelection selection;

  /// When set, [fetchOptions] throws it.
  Object? loadFailure;

  /// When set, [invite] or [updateSelection] throws it.
  Object? sendFailure;

  /// When set, [fetchSelection] throws it.
  Object? selectionFailure;

  String? loadedFor;
  String? selectionLoadedFor;

  /// One entry per [invite] call.
  final List<({String eventId, Set<String> friendIds, Set<String> circleIds})>
  sent = [];

  /// One entry per [updateSelection] call.
  final List<({String eventId, InviteSelection initial, InviteSelection next})>
  saved = [];

  @override
  Future<InviteOptions> fetchOptions(String userId) async {
    loadedFor = userId;
    if (loadFailure != null) throw loadFailure!;
    return options;
  }

  @override
  Future<void> invite({
    required String eventId,
    Set<String> friendIds = const {},
    Set<String> circleIds = const {},
  }) async {
    if (sendFailure != null) throw sendFailure!;
    sent.add((eventId: eventId, friendIds: friendIds, circleIds: circleIds));
  }

  @override
  Future<InviteSelection> fetchSelection(String eventId) async {
    selectionLoadedFor = eventId;
    if (selectionFailure != null) throw selectionFailure!;
    return selection;
  }

  @override
  Future<void> updateSelection({
    required String eventId,
    required InviteSelection initial,
    required InviteSelection next,
  }) async {
    if (sendFailure != null) throw sendFailure!;
    saved.add((eventId: eventId, initial: initial, next: next));
    selection = next;
  }
}

const sampleInviteOptions = InviteOptions(
  friends: [
    InviteFriend(id: 'lea', displayName: 'Léa Martin', username: 'lea'),
    InviteFriend(id: 'tom', displayName: 'Tom Durand'),
  ],
  circles: [
    InviteCircle(
      id: 'coloc',
      name: 'Coloc',
      memberNames: ['Léa Martin', 'Inès'],
    ),
    InviteCircle(id: 'unnamed', name: '', memberNames: ['Marc']),
  ],
);
