import '../../../../models/event.dart' as row;
import '../domain/event.dart';
import '../domain/event_access.dart';
import '../domain/event_repository.dart';
import 'event_mapper.dart';
import 'event_remote_data_source.dart';

/// [EventRepository] backed by the Supabase `event` table.
///
/// Translates the domain contract into data-source calls and maps the rows
/// back through [EventMapper]. It never throws on its own: a failed query
/// surfaces as whatever the client raised, for the presentation layer to
/// turn into a message via `describeError`.
class SupabaseEventRepository implements EventRepository {
  SupabaseEventRepository(this._source, this._mapper);

  final EventRemoteDataSource _source;
  final EventMapper _mapper;

  @override
  Future<List<Event>> fetch({EventScope scope = EventScope.all}) async {
    final viewerId = _source.currentUserId;
    if (viewerId == null) return const [];
    final (rows, visibleIds) = await (
      _source.fetchRows(scope: scope),
      _source.fetchVisibleEventIds(viewerId),
    ).wait;
    final access = EventAccess(
      viewerId: viewerId,
      invitedEventIds: visibleIds.invitedEventIds,
      circleEventIds: visibleIds.circleEventIds,
    );
    return [
      for (final row in rows)
        if (_mapper.toEntity(row) case final event when access.canView(event))
          event,
    ];
  }

  @override
  Future<Event?> fetchById(String id) async {
    final viewerId = _source.currentUserId;
    if (viewerId == null) return null;
    final (rows, visibleIds) = await (
      _source.fetchRowsById(id),
      _source.fetchVisibleEventIds(viewerId),
    ).wait;
    if (rows.isEmpty) return null;
    final event = _mapper.toEntity(rows.first);
    final access = EventAccess(
      viewerId: viewerId,
      invitedEventIds: visibleIds.invitedEventIds,
      circleEventIds: visibleIds.circleEventIds,
    );
    return access.canView(event) ? event : null;
  }

  @override
  Future<Event> create(NewEvent draft) async {
    final rows = await _source.insertRows(_mapper.toInsert(draft));
    return _mapper.toEntity(rows.first);
  }

  @override
  Future<Event?> update(String id, EventPatch patch) async {
    final rows = await _source.updateRows(id, _mapper.toUpdate(patch));
    return rows.isEmpty ? null : _mapper.toEntity(rows.first);
  }

  @override
  Future<void> delete(String id) => _source.deleteRow(id);

  @override
  Stream<List<Event>> watch() async* {
    final viewerId = _source.currentUserId;
    if (viewerId == null) {
      yield const [];
      return;
    }
    final visibleIds = await _source.fetchVisibleEventIds(viewerId);
    final access = EventAccess(
      viewerId: viewerId,
      invitedEventIds: visibleIds.invitedEventIds,
      circleEventIds: visibleIds.circleEventIds,
    );
    await for (final rows in _source.watchRows()) {
      yield [
        for (final json in rows)
          if (_mapper.toEntity(row.Event.fromJson(json)) case final event
              when access.canView(event))
            event,
      ];
    }
  }
}
