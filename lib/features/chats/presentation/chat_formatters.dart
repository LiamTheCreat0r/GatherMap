/// Short time label for a message: `14:05` today, `Hier` yesterday, the
/// weekday within a week, `12/03` otherwise.
String formatChatListTime(DateTime sentAt, DateTime now) {
  final local = sentAt.toLocal();
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(local.year, local.month, local.day);
  final daysAgo = today.difference(day).inDays;

  if (daysAgo <= 0) return _hourMinute(local);
  if (daysAgo == 1) return 'Hier';
  if (daysAgo < 7) return _weekdays[local.weekday - 1];
  return '${_two(local.day)}/${_two(local.month)}';
}

/// Time under a bubble: `14:05` today, `12/03 14:05` before.
String formatMessageTime(DateTime sentAt, DateTime now) {
  final local = sentAt.toLocal();
  final sameDay =
      local.year == now.year &&
      local.month == now.month &&
      local.day == now.day;
  if (sameDay) return _hourMinute(local);
  return '${_two(local.day)}/${_two(local.month)} ${_hourMinute(local)}';
}

String _hourMinute(DateTime date) => '${_two(date.hour)}:${_two(date.minute)}';

String _two(int value) => value.toString().padLeft(2, '0');

const _weekdays = ['Lun.', 'Mar.', 'Mer.', 'Jeu.', 'Ven.', 'Sam.', 'Dim.'];
