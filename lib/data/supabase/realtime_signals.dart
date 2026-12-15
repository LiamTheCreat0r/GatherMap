import 'dart:async';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:supabase_flutter/supabase_flutter.dart';

/// One kind of row change a [realtimeSignals] channel listens to.
typedef RealtimeTableChange = ({
  String table,
  PostgresChangeEvent event,
  PostgresChangeFilter? filter,
});

/// Raised on a [realtimeSignals] stream when its channel could not be joined
/// (refused, timed out, or the connection failed). The stream stays open: the
/// client keeps retrying, and a successful rejoin emits a signal.
class RealtimeChannelFailure implements Exception {
  const RealtimeChannelFailure(this.status, [this.cause]);

  /// The status the channel reported.
  final RealtimeSubscribeStatus status;

  /// The error the client attached to it, if any.
  final Object? cause;

  @override
  String toString() =>
      'RealtimeChannelFailure(${status.name}${cause == null ? '' : ': $cause'})';
}

/// What [channelSignals] needs from an opened channel: one stream per
/// followed change, the channel's status changes, and how to join and close
/// it. A seam so the signal logic is testable without a socket.
@visibleForTesting
typedef SignalChannel = ({
  List<Stream<Object?>> changes,
  Stream<RealtimeSubscribeStatusChange> statuses,
  void Function() subscribe,
  Future<void> Function() close,
});

/// Makes every channel topic unique, even when two are opened within the same
/// clock tick (the web clock only has millisecond precision). Two channels on
/// one topic would kick each other out: joining one leaves the other.
int _topicSerial = 0;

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
/// two subscriptions never share a channel. See [channelSignals] for how
/// reconnections and failures are reported.
Stream<void> realtimeSignals(
  SupabaseClient Function() client, {
  required String name,
  required List<RealtimeTableChange> changes,
}) => channelSignals(() {
  final supabase = client();
  final channel = supabase.channel(
    '$name-${DateTime.now().microsecondsSinceEpoch}-${_topicSerial++}',
  );
  return (
    changes: [
      for (final change in changes)
        channel.onPostgresChanges(
          event: change.event,
          schema: 'public',
          table: change.table,
          filter: change.filter,
        ),
    ],
    statuses: channel.onStatusChange,
    subscribe: () => channel.subscribe(),
    close: () => supabase.removeChannel(channel),
  );
});

/// The signal stream behind [realtimeSignals], over a channel made by [open]
/// when the stream is listened to and closed when it is cancelled.
///
/// Besides one signal per change, it emits a signal whenever the channel is
/// joined again after its first status — a reconnection, or a join that
/// succeeds after failing — since changes made while it was down were never
/// sent. A failed join ([RealtimeSubscribeStatus.channelError] or
/// [RealtimeSubscribeStatus.timedOut]) arrives as a [RealtimeChannelFailure]
/// error without closing the stream.
@visibleForTesting
Stream<void> channelSignals(SignalChannel Function() open) {
  SignalChannel? channel;
  final subscriptions = <StreamSubscription<Object?>>[];
  late final StreamController<void> controller;

  controller = StreamController<void>(
    onListen: () {
      final opened = channel = open();
      for (final changes in opened.changes) {
        subscriptions.add(
          changes.listen(
            (_) => controller.add(null),
            onError: controller.addError,
          ),
        );
      }
      var settled = false;
      subscriptions.add(
        opened.statuses.listen((change) {
          final first = !settled;
          settled = true;
          switch (change.status) {
            case RealtimeSubscribeStatus.subscribed:
              if (!first) controller.add(null);
            case RealtimeSubscribeStatus.channelError:
            case RealtimeSubscribeStatus.timedOut:
              controller.addError(
                RealtimeChannelFailure(change.status, change.error),
              );
            case RealtimeSubscribeStatus.closed:
              break;
          }
        }),
      );
      opened.subscribe();
    },
    onCancel: () async {
      for (final subscription in subscriptions) {
        await subscription.cancel();
      }
      subscriptions.clear();
      final opened = channel;
      channel = null;
      if (opened != null) await opened.close();
    },
  );
  return controller.stream;
}
