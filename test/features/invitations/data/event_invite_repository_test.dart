import 'package:flutter_test/flutter_test.dart';
import 'package:gathermap/data/supabase/supabase_service.dart';
import 'package:gathermap/features/invitations/data/event_invite_mapper.dart';
import 'package:gathermap/features/invitations/data/event_invite_remote_data_source.dart';
import 'package:gathermap/features/invitations/data/event_invite_repository_impl.dart';
import 'package:gathermap/features/invitations/domain/invite_options.dart';
import 'package:gathermap/models/circle.dart';
import 'package:gathermap/models/circle_member.dart';
import 'package:gathermap/models/event_circle.dart';
import 'package:gathermap/models/event_invitation.dart';
import 'package:gathermap/models/friend.dart';
import 'package:gathermap/models/profile.dart';

final _at = DateTime(2026, 1, 1);

Profile _profile(String id, {String name = '', String? username}) => Profile(
  id: id,
  username: username,
  name: name,
  surname: '',
  onboardingCompleted: true,
  createdAt: _at,
);

Friend _friendship(String a, String b, {String status = 'accepted'}) => Friend(
  id: '$a-$b',
  friendsSince: _at,
  userId1: a,
  userId2: b,
  status: status,
);

Circle _circle(String id, {String owner = 'other', String name = ''}) =>
    Circle(id: id, createdAt: _at, ownerId: owner, name: name);

CircleMember _member(String circleId, String userId) =>
    CircleMember(id: '$circleId-$userId', userId: userId, circleId: circleId);

EventInvitation _invitation(String eventId, String userId) => EventInvitation(
  id: '$eventId-$userId',
  createdAt: _at,
  userId: userId,
  eventId: eventId,
);

EventCircle _eventCircle(String eventId, String circleId) => EventCircle(
  id: '$eventId-$circleId',
  createdAt: _at,
  eventId: eventId,
  circleId: circleId,
);

/// Serves canned rows and records the writes, without a Supabase client.
class _FakeDataSource extends EventInviteRemoteDataSource {
  _FakeDataSource({
    this.friendships = const [],
    this.owned = const [],
    this.memberships = const [],
    this.circles = const [],
    this.members = const [],
    this.profiles = const [],
    this.eventInvitations = const [],
    this.eventCircles = const [],
  }) : super(SupabaseService());

  final List<Friend> friendships;
  final List<Circle> owned;
  final List<CircleMember> memberships;

  /// Every circle, looked up by [fetchCircles].
  final List<Circle> circles;

  /// Every member row, looked up by [fetchMembersOf].
  final List<CircleMember> members;
  final List<Profile> profiles;
  final List<EventInvitation> eventInvitations;
  final List<EventCircle> eventCircles;

  List<String>? requestedCircles;
  List<String>? requestedProfiles;
  (String, List<String>)? invited;
  (String, List<String>)? shared;
  (String, List<String>)? deletedInvitations;
  (String, List<String>)? deletedEventCircles;

  @override
  Future<List<Friend>> fetchFriendships(String userId) async => friendships;

  @override
  Future<List<Circle>> fetchOwnedCircles(String userId) async => owned;

  @override
  Future<List<CircleMember>> fetchMemberships(String userId) async =>
      memberships;

  @override
  Future<List<Circle>> fetchCircles(List<String> ids) async {
    requestedCircles = ids;
    return [
      for (final circle in circles)
        if (ids.contains(circle.id)) circle,
    ];
  }

  @override
  Future<List<CircleMember>> fetchMembersOf(List<String> circleIds) async => [
    for (final member in members)
      if (circleIds.contains(member.circleId)) member,
  ];

  @override
  Future<List<Profile>> fetchProfiles(List<String> ids) async {
    requestedProfiles = ids;
    return [
      for (final profile in profiles)
        if (ids.contains(profile.id)) profile,
    ];
  }

  @override
  Future<List<EventInvitation>> fetchInvitations(String eventId) async => [
    for (final invitation in eventInvitations)
      if (invitation.eventId == eventId) invitation,
  ];

  @override
  Future<List<EventCircle>> fetchEventCircles(String eventId) async => [
    for (final circle in eventCircles)
      if (circle.eventId == eventId) circle,
  ];

  @override
  Future<void> insertInvitations(String eventId, List<String> userIds) async =>
      invited = (eventId, userIds);

  @override
  Future<void> deleteInvitations(String eventId, List<String> userIds) async =>
      deletedInvitations = (eventId, userIds);

  @override
  Future<void> insertEventCircles(
    String eventId,
    List<String> circleIds,
  ) async => shared = (eventId, circleIds);

  @override
  Future<void> deleteEventCircles(
    String eventId,
    List<String> circleIds,
  ) async => deletedEventCircles = (eventId, circleIds);
}

void main() {
  group('fetchOptions', () {
    test('lists the friends on either side of a friendship', () async {
      final source = _FakeDataSource(
        friendships: [_friendship('me', 'lea'), _friendship('tom', 'me')],
        profiles: [
          _profile('lea', name: 'Léa'),
          _profile('tom', username: 'tom_d'),
        ],
      );
      final repository = SupabaseEventInviteRepository(
        source,
        const EventInviteMapper(),
      );

      final options = await repository.fetchOptions('me');

      expect(options.friends.map((f) => f.id), ['lea', 'tom']);
      expect(options.friends.map((f) => f.displayName), ['Léa', 'tom_d']);
      expect(source.requestedProfiles, isNot(contains('me')));
    });

    test('includes circles owned and joined, without the organiser', () async {
      final source = _FakeDataSource(
        owned: [_circle('mine', owner: 'me', name: 'Zumba')],
        memberships: [_member('mine', 'me'), _member('joined', 'me')],
        circles: [_circle('joined', name: 'Coloc')],
        members: [
          _member('mine', 'me'),
          _member('mine', 'ines'),
          _member('joined', 'me'),
          _member('joined', 'lea'),
          _member('joined', 'tom'),
        ],
        profiles: [
          _profile('ines', name: 'Inès'),
          _profile('lea', name: 'Léa'),
          _profile('tom', name: 'Tom'),
        ],
      );
      final repository = SupabaseEventInviteRepository(
        source,
        const EventInviteMapper(),
      );

      final options = await repository.fetchOptions('me');

      // An owned circle is not fetched a second time.
      expect(source.requestedCircles, ['joined']);
      expect(options.circles.map((c) => c.displayName), ['Coloc', 'Zumba']);
      expect(options.circles.first.memberNames, ['Léa', 'Tom']);
      expect(options.circles.last.memberNames, ['Inès']);
    });
  });

  test(
    'invite stores one invitation per friend and one share per circle',
    () async {
      final source = _FakeDataSource();
      final repository = SupabaseEventInviteRepository(
        source,
        const EventInviteMapper(),
      );

      await repository.invite(
        eventId: 'event-1',
        friendIds: {'lea', 'tom'},
        circleIds: {'coloc'},
      );

      expect(source.invited?.$1, 'event-1');
      expect(source.invited?.$2, unorderedEquals(['lea', 'tom']));
      expect(source.shared?.$1, 'event-1');
      expect(source.shared?.$2, ['coloc']);
    },
  );

  test('fetchSelection returns stored invitations and circle shares', () async {
    final source = _FakeDataSource(
      eventInvitations: [
        _invitation('event-1', 'lea'),
        _invitation('event-1', 'tom'),
        _invitation('other', 'ines'),
      ],
      eventCircles: [_eventCircle('event-1', 'coloc')],
    );
    final repository = SupabaseEventInviteRepository(
      source,
      const EventInviteMapper(),
    );

    final selection = await repository.fetchSelection('event-1');

    expect(selection.friendIds, {'lea', 'tom'});
    expect(selection.circleIds, {'coloc'});
  });

  test('updateSelection adds and removes only the difference', () async {
    final source = _FakeDataSource();
    final repository = SupabaseEventInviteRepository(
      source,
      const EventInviteMapper(),
    );

    await repository.updateSelection(
      eventId: 'event-1',
      initial: const InviteSelection(
        friendIds: {'lea', 'tom'},
        circleIds: {'coloc', 'zumba'},
      ),
      next: const InviteSelection(
        friendIds: {'lea', 'ines'},
        circleIds: {'coloc'},
      ),
    );

    expect(source.invited?.$1, 'event-1');
    expect(source.invited?.$2, ['ines']);
    expect(source.deletedInvitations?.$1, 'event-1');
    expect(source.deletedInvitations?.$2, ['tom']);
    expect(source.shared?.$1, 'event-1');
    expect(source.shared?.$2, isEmpty);
    expect(source.deletedEventCircles?.$1, 'event-1');
    expect(source.deletedEventCircles?.$2, ['zumba']);
  });

  group('EventInviteMapper', () {
    const mapper = EventInviteMapper();

    test('a pending friend request is not a friend', () {
      final options = mapper.toOptions(
        userId: 'me',
        friendships: [
          _friendship('me', 'lea', status: 'pending'),
          _friendship('tom', 'me', status: 'pending'),
          _friendship('me', 'ines'),
        ],
        circles: const [],
        members: const [],
        profiles: [
          _profile('lea', name: 'Léa'),
          _profile('tom', name: 'Tom'),
          _profile('ines', name: 'Inès'),
        ],
      );

      expect(options.friends.map((f) => f.id), ['ines']);
    });

    test('drops a friend whose profile is not visible', () {
      final options = mapper.toOptions(
        userId: 'me',
        friendships: [_friendship('me', 'ghost')],
        circles: const [],
        members: const [],
        profiles: const [],
      );

      expect(options.friends, isEmpty);
    });

    test('an unnamed circle keeps an empty name for the page to fill', () {
      final options = mapper.toOptions(
        userId: 'me',
        friendships: const [],
        circles: [_circle('c')],
        members: [_member('c', 'lea')],
        profiles: [_profile('lea', name: 'Léa')],
      );

      expect(options.circles.single.name, '');
      expect(options.circles.single.displayName, 'Léa');
    });
  });
}
