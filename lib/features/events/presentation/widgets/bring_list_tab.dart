import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../../core/theme/app_themes.dart';
import '../../../../core/widgets/loading_dots.dart';
import '../../domain/bring_access.dart';
import '../../domain/bring_item.dart';
import '../../domain/event.dart';
import '../bring_list_controller.dart';
import 'bring_commit_sheet.dart';
import 'bring_item_form_sheet.dart';
import 'bring_item_tile.dart';

/// The "APPORTER" tab of the event detail sheet: who brings what.
///
/// Follows the event's list while mounted. [viewerId] / [viewerAccepted]
/// decide which controls appear (see [BringAccess]); the server enforces the
/// same rules.
class BringListTab extends StatefulWidget {
  const BringListTab({
    super.key,
    required this.event,
    required this.viewerId,
    required this.viewerAccepted,
    this.now,
  });

  final Event event;
  final String? viewerId;
  final bool viewerAccepted;

  /// Clock override for tests.
  final DateTime? now;

  @override
  State<BringListTab> createState() => _BringListTabState();
}

class _BringListTabState extends State<BringListTab> {
  BringListController? _controller;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _controller ??= context.read<BringListController>();
  }

  @override
  void initState() {
    super.initState();
    // Deferred: opening notifies, which must not happen during this build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _controller?.open(widget.event.id);
    });
  }

  @override
  void didUpdateWidget(BringListTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.event.id != widget.event.id) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _controller?.open(widget.event.id);
      });
    }
  }

  @override
  void dispose() {
    _controller?.close();
    super.dispose();
  }

  Future<void> _add(BringListController controller) async {
    final viewerId = widget.viewerId;
    if (viewerId == null) return;
    final result = await showBringItemFormSheet(
      context,
      existing: controller.items,
    );
    if (result is BringItemSaved) {
      await controller.addItem(
        NewBringItem(
          eventId: widget.event.id,
          authorId: viewerId,
          name: result.name,
          quantity: result.quantity,
          note: result.note,
        ),
      );
    }
  }

  Future<void> _edit(BringListController controller, BringItem item) async {
    final result = await showBringItemFormSheet(
      context,
      existing: controller.items,
      editing: item,
    );
    switch (result) {
      case BringItemSaved(:final name, :final quantity, :final note):
        await controller.updateItem(
          item.id,
          BringItemPatch(
            name: name,
            quantity: quantity,
            note: note,
            clearNote: note == null,
          ),
        );
      case BringItemDeleted():
        await controller.deleteItem(item.id);
      case null:
        break;
    }
  }

  Future<void> _commit(BringListController controller, BringItem item) async {
    final viewerId = widget.viewerId;
    if (viewerId == null) return;
    final choice = await showBringCommitSheet(
      context,
      item: item,
      viewerId: viewerId,
    );
    switch (choice) {
      case BringCommitQuantity(:final quantity):
        await controller.commit(
          itemId: item.id,
          userId: viewerId,
          quantity: quantity,
        );
      case BringCommitWithdraw():
        await controller.withdraw(itemId: item.id, userId: viewerId);
      case null:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textStyles = context.textStyles;
    final controller = context.watch<BringListController>();
    final access = BringAccess.forViewer(
      event: widget.event,
      viewerId: widget.viewerId,
      viewerAccepted: widget.viewerAccepted,
      now: widget.now,
    );
    final items = controller.eventId == widget.event.id
        ? controller.items
        : const <BringItem>[];
    final error = controller.hasError ? controller.error : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (access.isReadOnly)
          _Banner(
            key: const ValueKey('bring-read-only'),
            icon: Icons.lock_outline,
            message: 'Liste figée : l’événement a commencé.',
            color: colors.secondaryTextColor,
          ),
        if (error != null)
          _Banner(
            key: const ValueKey('bring-error'),
            icon: Icons.error_outline,
            message: error,
            color: colors.dangerColor,
            onDismiss: controller.clearError,
          ),
        if (!controller.hasLoaded && error == null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 26),
            child: Center(child: LoadingDots(color: colors.accentColor)),
          )
        else if (items.isEmpty)
          _EmptyState(canAdd: access.canAdd)
        else
          for (final item in items) ...[
            BringItemTile(
              item: item,
              viewerId: widget.viewerId,
              onCommit: access.canCommit(item)
                  ? () => _commit(controller, item)
                  : null,
              onEdit: access.canEdit(item)
                  ? () => _edit(controller, item)
                  : null,
            ),
            const SizedBox(height: 8),
          ],
        if (access.canAdd) ...[
          const SizedBox(height: 4),
          OutlinedButton.icon(
            key: const ValueKey('bring-add'),
            onPressed: () => _add(controller),
            icon: const Icon(Icons.add),
            label: Text(
              'Ajouter',
              style: textStyles.actionStyle.copyWith(color: colors.accentColor),
            ),
            style: OutlinedButton.styleFrom(
              foregroundColor: colors.accentColor,
              side: BorderSide(color: colors.accentColor),
              padding: const EdgeInsets.symmetric(vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.canAdd});

  final bool canAdd;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textStyles = context.textStyles;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
      decoration: BoxDecoration(
        color: colors.secondarySurfaceColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.borderColor),
      ),
      child: Column(
        children: [
          Icon(
            Icons.shopping_bag_outlined,
            size: 32,
            color: colors.accentColor,
          ),
          const SizedBox(height: 10),
          Text(
            'Rien n’est encore prévu',
            style: textStyles.subTitleStyle.copyWith(
              color: colors.primaryTextColor,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            canAdd
                ? 'Ajoute le premier élément à apporter.'
                : 'Les participants n’ont encore rien listé.',
            textAlign: TextAlign.center,
            style: textStyles.bodyTextStyle.copyWith(
              color: colors.secondaryTextColor,
            ),
          ),
        ],
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({
    super.key,
    required this.icon,
    required this.message,
    required this.color,
    this.onDismiss,
  });

  final IconData icon;
  final String message;
  final Color color;
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: context.textStyles.bodyTextStyle.copyWith(color: color),
            ),
          ),
          if (onDismiss != null)
            IconButton(
              tooltip: 'Fermer',
              onPressed: onDismiss,
              icon: Icon(Icons.close, size: 18, color: color),
            )
          else
            const SizedBox(width: 8),
        ],
      ),
    );
  }
}
