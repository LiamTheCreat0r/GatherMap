import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:gathermap/data/supabase/realtime_signals.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// A channel without a socket: [changes] and [statuses] are driven by hand,
/// and joining and closing are recorded.
class _FakeChannel {
  final changes = [StreamController<Object?>(), StreamController<Object?>()];
  final statuses = StreamController<RealtimeSubscribeStatusChange>.broadcast();
  int opened = 0;
  int subscribed = 0;
  int closed = 0;

  SignalChannel open() {
    opened++;
    return (
      changes: [for (final change in changes) change.stream],
      statuses: statuses.stream,
      subscribe: () => subscribed++,
      close: () async => closed++,
    );
  }

  void status(RealtimeSubscribeStatus status, [Object? error]) =>
      statuses.add(RealtimeSubscribeStatusChange(status, error));
}

void main() {
  test('opens the channel only when listened to, and joins it', () async {
    final channel = _FakeChannel();
    final signals = channelSignals(channel.open);
    expect(channel.opened, 0);

    final subscription = signals.listen((_) {});
    addTearDown(subscription.cancel);

    expect(channel.opened, 1);
    expect(channel.subscribed, 1);
  });

  test('every change of every table is a signal', () async {
    final channel = _FakeChannel();
    var count = 0;
    final subscription = channelSignals(channel.open).listen((_) => count++);
    addTearDown(subscription.cancel);

    channel.changes[0].add({'id': 1});
    channel.changes[1].add({'id': 2});
    channel.changes[0].add({'id': 3});
    await pumpEventQueue();

    expect(count, 3);
  });

  test('cancelling closes the channel and its streams', () async {
    final channel = _FakeChannel();
    final subscription = channelSignals(channel.open).listen((_) {});

    await subscription.cancel();

    expect(channel.closed, 1);
    expect(channel.changes.every((change) => !change.hasListener), isTrue);
    expect(channel.statuses.hasListener, isFalse);
  });

  test('the first join is silent, a rejoin signals', () async {
    final channel = _FakeChannel();
    var count = 0;
    final subscription = channelSignals(
      channel.open,
    ).listen((_) => count++, onError: (Object _) {});
    addTearDown(subscription.cancel);

    channel.status(RealtimeSubscribeStatus.subscribed);
    await pumpEventQueue();
    expect(count, 0);

    // The connection dropped and came back: changes may have been missed.
    channel.status(RealtimeSubscribeStatus.channelError, 'socket closed');
    channel.status(RealtimeSubscribeStatus.subscribed);
    await pumpEventQueue();
    expect(count, 1);
  });

  test('a join that succeeds after failing signals', () async {
    final channel = _FakeChannel();
    var count = 0;
    final subscription = channelSignals(
      channel.open,
    ).listen((_) => count++, onError: (Object _) {});
    addTearDown(subscription.cancel);

    channel.status(RealtimeSubscribeStatus.timedOut);
    channel.status(RealtimeSubscribeStatus.subscribed);
    await pumpEventQueue();

    expect(count, 1);
  });

  test('a failed join is an error, and the stream stays open', () async {
    final channel = _FakeChannel();
    final errors = <Object>[];
    var count = 0;
    final subscription = channelSignals(
      channel.open,
    ).listen((_) => count++, onError: errors.add);
    addTearDown(subscription.cancel);

    channel.status(RealtimeSubscribeStatus.channelError, 'refused');
    channel.status(RealtimeSubscribeStatus.timedOut);
    channel.status(RealtimeSubscribeStatus.closed);
    await pumpEventQueue();

    expect(errors, hasLength(2));
    final first = errors.first as RealtimeChannelFailure;
    expect(first.status, RealtimeSubscribeStatus.channelError);
    expect(first.cause, 'refused');
    expect(
      (errors.last as RealtimeChannelFailure).status,
      RealtimeSubscribeStatus.timedOut,
    );

    channel.changes[0].add(null);
    await pumpEventQueue();
    expect(count, 1);
  });
}
