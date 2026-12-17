import '../../../../models/event.dart' as row;
import '../domain/event.dart';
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
    return _withAttendees(await _source.fetchRows(scope: scope));
  }

  Future<List<Event>> _withAttendees(List<row.Event> rows) async {
    final names = await _source.attendeeNames(rows);
    return [
      for (final row in rows)
        _mapper.toEntity(row, attendeeNames: names[row.id] ?? const []),
    ];
  }

  @override
  Future<Event?> fetchById(String id) async {
    final rows = await _source.fetchRowsById(id);
    return rows.isEmpty ? null : _mapper.toEntity(rows.first);
  }

  @override
  Future<Event> create(NewEvent draft) async {
    final rows = await _source.insertRows(_mapper.toInsert(draft));
    return (await _withAttendees(rows)).first;
  }

  @override
  Future<Event?> update(String id, EventPatch patch) async {
    final rows = await _source.updateRows(id, _mapper.toUpdate(patch));
    return (await _withAttendees(rows)).firstOrNull;
  }

  @override
  Future<void> delete(String id) => _source.deleteRow(id);

  @override
  Stream<void> watchChanges(String userId) => _source.watchChanges(userId);
}
