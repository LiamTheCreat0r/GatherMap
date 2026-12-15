import 'package:flutter_test/flutter_test.dart';
import 'package:gathermap/data/supabase/supabase_service.dart';
import 'package:gathermap/features/events/data/event_mapper.dart';
import 'package:gathermap/features/events/data/event_remote_data_source.dart';
import 'package:gathermap/features/events/data/event_repository_impl.dart';
import 'package:gathermap/features/events/domain/event_repository.dart';
import 'package:gathermap/models/event.dart' as row;

row.Event _row(String id, {String ownerId = 'owner-1'}) => row.Event(
  id: id,
  ownerId: ownerId,
  scheduledAt: DateTime.utc(2026, 12, 20, 18),
  location: 'Somewhere',
  createdAt: DateTime.utc(2026, 12, 1, 9),
  name: id,
  emojiIcon: '🎉',
  color: '#FF5A1F',
  latitude: null,
  longitude: null,
  description: '',
);

/// Serves canned rows and visibility ids without a Supabase client.
class _FakeDataSource extends EventRemoteDataSource {
  _FakeDataSource({
    this.userId = 'me',
    this.rows = const [],
    this.invitedEventIds = const {},
    this.circleEventIds = const {},
  }) : super(SupabaseService());

  String? userId;
  final List<row.Event> rows;
  final Set<String> invitedEventIds;
  final Set<String> circleEventIds;

  @override
  String? get currentUserId => userId;

  @override
  Future<({Set<String> invitedEventIds, Set<String> circleEventIds})>
  fetchVisibleEventIds(String userId) async =>
      (invitedEventIds: invitedEventIds, circleEventIds: circleEventIds);

  @override
  Future<List<row.Event>> fetchRows({
    EventScope scope = EventScope.all,
  }) async => rows;

  @override
  Future<List<row.Event>> fetchRowsById(String id) async => [
    for (final event in rows)
      if (event.id == id) event,
  ];
}

void main() {
  test('only returns owned, invited and circle-shared events', () async {
    final source = _FakeDataSource(
      rows: [
        _row('mine', ownerId: 'me'),
        _row('invited'),
        _row('shared'),
        _row('stranger'),
      ],
      invitedEventIds: {'invited'},
      circleEventIds: {'shared'},
    );
    final repository = SupabaseEventRepository(source, const EventMapper());

    final events = await repository.fetch();

    expect(events.map((event) => event.id), ['mine', 'invited', 'shared']);
  });

  test('returns nothing when signed out', () async {
    final source = _FakeDataSource(
      userId: null,
      rows: [_row('mine', ownerId: 'me')],
    );
    final repository = SupabaseEventRepository(source, const EventMapper());

    expect(await repository.fetch(), isEmpty);
    expect(await repository.fetchById('mine'), isNull);
  });

  test('fetchById hides an event the viewer cannot see', () async {
    final source = _FakeDataSource(rows: [_row('stranger', ownerId: 'other')]);
    final repository = SupabaseEventRepository(source, const EventMapper());

    expect(await repository.fetchById('stranger'), isNull);

    source.userId = 'other';
    final visible = await repository.fetchById('stranger');
    expect(visible?.id, 'stranger');
  });
}
