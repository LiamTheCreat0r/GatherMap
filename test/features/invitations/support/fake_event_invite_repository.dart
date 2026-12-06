import 'package:gathermap/features/invitations/domain/event_invite_repository.dart';
import 'package:gathermap/features/invitations/domain/invite_options.dart';

/// In-memory [EventInviteRepository] that records what it is asked to send.
class FakeEventInviteRepository implements EventInviteRepository {
  FakeEventInviteRepository({
    this.options = const InviteOptions(),
    this.loadFailure,
    this.sendFailure,
  });

  InviteOptions options;

  /// When set, [fetchOptions] throws it.
  Object? loadFailure;

  /// When set, [invite] throws it.
  Object? sendFailure;

  String? loadedFor;

  /// One entry per [invite] call.
  final List<({String eventId, Set<String> friendIds, Set<String> circleIds})>
  sent = [];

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
