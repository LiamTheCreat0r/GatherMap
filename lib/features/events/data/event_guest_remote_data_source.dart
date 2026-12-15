import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../data/supabase/realtime_signals.dart';
import '../../../../data/supabase/supabase_service.dart';
import '../../../../models/event_invitation.dart' as invitation;
import '../../../../models/profile.dart' as row;
import '../../../../models/supadart_header.dart';

/// Raw `event_invitation` + `profiles` access for the event detail sheet.
///
/// Two queries rather than an embedded select: the invitation table and the
/// profile table are joined in [EventGuestMapper], so the generated row classes
/// never leave this layer.
class EventGuestRemoteDataSource {
  EventGuestRemoteDataSource(this._service);

  final SupabaseService _service;

  /// The Supabase client every query runs against.
  SupabaseClient get client => _service.client;

  /// Invitations addressed to [eventId], oldest first.
  Future<List<invitation.EventInvitation>> fetchInvitations(
    String eventId,
  ) async {
    final rows = await client.event_invitation
        .select()
        .eq(invitation.EventInvitation.c_eventId, eventId)
        .order(invitation.EventInvitation.c_createdAt);
    return invitation.EventInvitation.converter(rows);
  }

  /// The `respond_to_event` function: the signed-in user's answer to
  /// [eventId].
  Future<void> respond(String eventId, {required bool attending}) async {
    await client.rpc(
      'respond_to_event',
      params: {'target_event': eventId, 'attending': attending},
    );
  }

  /// Deletes [userId]'s invitation to [eventId].
  Future<void> deleteInvitation(String eventId, String userId) async {
    await client.event_invitation
        .delete()
        .eq(invitation.EventInvitation.c_eventId, eventId)
        .eq(invitation.EventInvitation.c_userId, userId);
  }

  /// A signal for every invitation added to, answered in or removed from
  /// [eventId].
  ///
  /// Insertions and updates are filtered on the event. Deletions cannot be
  /// (they only carry the row's id), so every removed invitation signals and
  /// the listener reloads to find out whether it was one of [eventId]'s.
  Stream<void> watchChanges(String eventId) => realtimeSignals(
    () => client,
    name: 'event-guests',
    changes: [
      for (final event in [
        PostgresChangeEvent.insert,
        PostgresChangeEvent.update,
      ])
        (
          table: invitation.EventInvitation.table_name,
          event: event,
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: invitation.EventInvitation.c_eventId,
            value: eventId,
          ),
        ),
      (
        table: invitation.EventInvitation.table_name,
        event: PostgresChangeEvent.delete,
        filter: null,
      ),
    ],
  );

  /// Profiles whose ids are in [ids]. Returns an empty list for an empty input
  /// instead of issuing a query with an invalid `in` filter.
  Future<List<row.Profile>> fetchProfilesByIds(List<String> ids) async {
    if (ids.isEmpty) return const [];
    final rows = await client.profiles.select().inFilter(row.Profile.c_id, ids);
    return row.Profile.converter(rows);
  }
}
