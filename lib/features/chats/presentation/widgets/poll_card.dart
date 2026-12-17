import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_themes.dart';
import '../../domain/poll.dart';

/// A poll in a conversation: its question, one row per option with its
/// share of the votes, and who may still answer.
///
/// Tapping an option answers through [onVote] (see [Poll.toggled]); the
/// author of an open poll also gets « Clore le sondage » ([onClose]).
/// [poll] is `null` until the poll is loaded: [question] alone shows then.
class PollCard extends StatelessWidget {
  const PollCard({
    super.key,
    required this.question,
    required this.poll,
    required this.viewerId,
    this.busy = false,
    this.onVote,
    this.onClose,
  });

  final String question;
  final Poll? poll;
  final String viewerId;

  /// True while an answer or the closing is being saved.
  final bool busy;
  final void Function(String optionId)? onVote;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textStyles = context.textStyles;
    final poll = this.poll;

    final header = Row(
      children: [
        Icon(Icons.poll_outlined, size: 16, color: colors.accentColor),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            switch (poll) {
              null => 'SONDAGE',
              Poll(isClosed: true) => 'SONDAGE CLOS',
              Poll(allowsMultiple: true) => 'SONDAGE · PLUSIEURS CHOIX',
              _ => 'SONDAGE · UN SEUL CHOIX',
            },
            style: textStyles.labelStyle.copyWith(
              color: colors.accentColor,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.4,
            ),
          ),
        ),
      ],
    );

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
      decoration: BoxDecoration(
        color: colors.cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          header,
          const SizedBox(height: 6),
          Text(
            poll?.question ?? question,
            style: textStyles.bodyTextStyle.copyWith(
              color: colors.primaryTextColor,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          if (poll == null)
            Text(
              'Chargement du sondage…',
              style: textStyles.labelStyle.copyWith(
                color: colors.secondaryTextColor,
              ),
            )
          else ...[
            for (final option in poll.options)
              _OptionRow(
                key: ValueKey('poll-option-${option.id}'),
                poll: poll,
                option: option,
                picked: poll.votes[option.id]?.contains(viewerId) ?? false,
                onTap: poll.isClosed || busy || onVote == null
                    ? null
                    : () => onVote!(option.id),
              ),
            const SizedBox(height: 4),
            Row(
              children: [
                Expanded(
                  child: Text(
                    switch (poll.voterCount) {
                      0 => 'Aucun vote',
                      1 => '1 votant',
                      final n => '$n votants',
                    },
                    style: textStyles.labelStyle.copyWith(
                      color: colors.secondaryTextColor,
                    ),
                  ),
                ),
                if (!poll.isClosed &&
                    poll.isAuthor(viewerId) &&
                    onClose != null)
                  TextButton(
                    key: ValueKey('poll-close-${poll.id}'),
                    onPressed: busy ? null : onClose,
                    style: TextButton.styleFrom(
                      foregroundColor: colors.accentColor,
                      visualDensity: VisualDensity.compact,
                    ),
                    child: const Text('Clore le sondage'),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _OptionRow extends StatelessWidget {
  const _OptionRow({
    super.key,
    required this.poll,
    required this.option,
    required this.picked,
    required this.onTap,
  });

  final Poll poll;
  final PollOption option;
  final bool picked;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textStyles = context.textStyles;
    final count = poll.votesFor(option.id);
    final voters = poll.voterCount;
    final share = voters == 0 ? 0.0 : count / voters;

    final icon = poll.allowsMultiple
        ? (picked ? Icons.check_box : Icons.check_box_outline_blank)
        : (picked ? Icons.radio_button_checked : Icons.radio_button_unchecked);

    return Semantics(
      selected: picked,
      button: onTap != null,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(
            children: [
              Icon(
                icon,
                size: 20,
                color: picked ? colors.accentColor : colors.secondaryTextColor,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            option.label,
                            style: textStyles.bodyTextStyle.copyWith(
                              color: colors.primaryTextColor,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '$count',
                          style: textStyles.labelStyle.copyWith(
                            color: colors.secondaryTextColor,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: share,
                        minHeight: 5,
                        backgroundColor: colors.borderColor,
                        color: colors.accentColor,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
