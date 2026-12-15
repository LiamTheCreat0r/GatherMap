import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

/// One kind of row change a [realtimeSignals] channel listens to.
typedef RealtimeTableChange = ({
  String table,
  PostgresChangeEvent event,
  PostgresChangeFilter? filter,
});

/// Opens one realtime channel listening to every change in [changes] (all in
/// the `public` schema) and forwards each one as a bare signal.
///
/// Callers reload what they show instead of applying the payload: a deleted
/// row only carries its primary key, and deletions reach every subscriber
/// whatever the row-level security says.
///
/// The client is resolved and the channel opened only when the stream is
/// listened to, and the channel is removed when the subscription is
/// cancelled. [name] prefixes the channel's topic, which is made unique so
/// two subscriptions never share a channel.
Stream<void> realtimeSignals(
  SupabaseClient Function() client, {
  required String name,
  required List<RealtimeTableChange> changes,
}) {
  SupabaseClient? opener;
  RealtimeChannel? channel;
  final subscriptions = <StreamSubscription<Object?>>[];
  late final StreamController<void> controller;

  controller = StreamController<void>(
    onListen: () {
      final supabase = opener = client();
      final opened = supabase.channel(
        '$name-${DateTime.now().microsecondsSinceEpoch}',
      );
      channel = opened;
      for (final change in changes) {
        subscriptions.add(
          opened
              .onPostgresChanges(
                event: change.event,
                schema: 'public',
                table: change.table,
                filter: change.filter,
              )
              .listen(
                (_) => controller.add(null),
                onError: controller.addError,
              ),
        );
      }
      opened.subscribe();
    },
    onCancel: () async {
      for (final subscription in subscriptions) {
        await subscription.cancel();
      }
      subscriptions.clear();
      final opened = channel;
      final supabase = opener;
      channel = null;
      if (opened != null && supabase != null) {
        await supabase.removeChannel(opened);
      }
    },
  );
  return controller.stream;
}
