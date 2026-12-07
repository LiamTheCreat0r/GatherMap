import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_themes.dart';
import '../../../../core/widgets/app_button.dart';
import '../../domain/bring_item.dart';
import 'bring_quantity_stepper.dart';

/// What the commit sheet hands back.
sealed class BringCommitChoice {
  const BringCommitChoice();
}

/// Bring [quantity] (creates or replaces the viewer's commitment).
class BringCommitQuantity extends BringCommitChoice {
  const BringCommitQuantity(this.quantity);

  final int quantity;
}

/// Drop the viewer's commitment.
class BringCommitWithdraw extends BringCommitChoice {
  const BringCommitWithdraw();
}

/// Asks [viewerId] how much of [item] they bring, capped at
/// `item.maxFor(viewerId)`.
Future<BringCommitChoice?> showBringCommitSheet(
  BuildContext context, {
  required BringItem item,
  required String viewerId,
}) {
  return showModalBottomSheet<BringCommitChoice>(
    context: context,
    backgroundColor: context.colors.cardColor,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) => BringCommitSheet(item: item, viewerId: viewerId),
  );
}

class BringCommitSheet extends StatefulWidget {
  const BringCommitSheet({
    super.key,
    required this.item,
    required this.viewerId,
  });

  final BringItem item;
  final String viewerId;

  @override
  State<BringCommitSheet> createState() => _BringCommitSheetState();
}

class _BringCommitSheetState extends State<BringCommitSheet> {
  late final int _max = widget.item.maxFor(widget.viewerId).clamp(1, 999);
  late final int? _current = widget.item
      .commitmentOf(widget.viewerId)
      ?.quantity;

  /// Prefilled with what the viewer already brings, else everything left.
  late int _quantity = (_current ?? widget.item.remaining).clamp(1, _max);

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textStyles = context.textStyles;
    final item = widget.item;
    final note = item.note;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              item.name,
              style: textStyles.mainTitleStyle.copyWith(
                color: colors.primaryTextColor,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Il en manque ${item.remaining} sur ${item.quantity}'
              '${note == null ? '' : ' $note'}.',
              style: textStyles.bodyTextStyle.copyWith(
                color: colors.secondaryTextColor,
              ),
            ),
            const SizedBox(height: 16),
            Center(
              child: BringQuantityStepper(
                value: _quantity,
                min: 1,
                max: _max,
                onChanged: (value) => setState(() => _quantity = value),
              ),
            ),
            const SizedBox(height: 16),
            AppPrimaryButton(
              key: const ValueKey('bring-commit-confirm'),
              label: 'Je ramène $_quantity',
              onPressed: () =>
                  Navigator.of(context).pop(BringCommitQuantity(_quantity)),
            ),
            if (_current != null) ...[
              const SizedBox(height: 8),
              TextButton(
                key: const ValueKey('bring-commit-withdraw'),
                onPressed: () =>
                    Navigator.of(context).pop(const BringCommitWithdraw()),
                child: Text(
                  'Je ne ramène plus rien',
                  style: textStyles.actionStyle.copyWith(
                    color: colors.dangerColor,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
