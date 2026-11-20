import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_themes.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_text_field.dart';
import '../../domain/bring_item.dart';
import 'bring_quantity_stepper.dart';

/// What the item form sheet hands back.
sealed class BringItemFormResult {
  const BringItemFormResult();
}

/// Fields to create, or to save onto the edited item.
class BringItemSaved extends BringItemFormResult {
  const BringItemSaved({
    required this.name,
    required this.quantity,
    required this.note,
  });

  final String name;
  final int quantity;

  /// Trimmed; `null` when left empty.
  final String? note;
}

/// The user confirmed deleting the edited item.
class BringItemDeleted extends BringItemFormResult {
  const BringItemDeleted();
}

/// Opens the add form, or the edit form when [editing] is set.
///
/// [existing] is the current list, used for the duplicate-name warning.
Future<BringItemFormResult?> showBringItemFormSheet(
  BuildContext context, {
  required List<BringItem> existing,
  BringItem? editing,
}) {
  return showModalBottomSheet<BringItemFormResult>(
    context: context,
    isScrollControlled: true,
    backgroundColor: context.colors.cardColor,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) => BringItemFormSheet(existing: existing, editing: editing),
  );
}

class BringItemFormSheet extends StatefulWidget {
  const BringItemFormSheet({super.key, required this.existing, this.editing});

  final List<BringItem> existing;
  final BringItem? editing;

  @override
  State<BringItemFormSheet> createState() => _BringItemFormSheetState();
}

class _BringItemFormSheetState extends State<BringItemFormSheet> {
  late final TextEditingController _name = TextEditingController(
    text: widget.editing?.name ?? '',
  );
  late final TextEditingController _note = TextEditingController(
    text: widget.editing?.note ?? '',
  );
  late int _quantity = widget.editing?.quantity ?? 1;
  String? _problem;

  bool get _isEditing => widget.editing != null;

  /// The target can't go below what is already committed (FR-011); the server
  /// enforces it too.
  int get _minQuantity => math.max(
    BringItemRules.minQuantity,
    widget.editing?.committed ?? BringItemRules.minQuantity,
  );

  @override
  void dispose() {
    _name.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final note = _note.text.trim();
    final problem = BringItemRules.validate(
      name: _name.text,
      quantity: _quantity,
      note: note,
    );
    if (problem != null) {
      setState(() => _problem = BringItemRules.describe(problem));
      return;
    }

    final name = _name.text.trim();
    final renamed =
        !_isEditing ||
        name.toLowerCase() != widget.editing!.name.trim().toLowerCase();
    if (renamed &&
        BringItemRules.isDuplicate(
          name,
          widget.existing,
          ignoreId: widget.editing?.id,
        )) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Déjà dans la liste'),
          content: Text(
            'Un élément « $name » existe déjà. L’ajouter quand même ?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Annuler'),
            ),
            TextButton(
              key: const ValueKey('bring-duplicate-confirm'),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Ajouter'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }

    Navigator.of(context).pop(
      BringItemSaved(
        name: name,
        quantity: _quantity,
        note: note.isEmpty ? null : note,
      ),
    );
  }

  Future<void> _delete() async {
    final item = widget.editing!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Supprimer ?'),
        content: Text('Supprimer « ${item.name} » et ses engagements ?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Annuler'),
          ),
          TextButton(
            key: const ValueKey('bring-delete-confirm'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Supprimer'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      Navigator.of(context).pop(const BringItemDeleted());
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textStyles = context.textStyles;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        18,
        20,
        16 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              _isEditing ? 'Modifier l’élément' : 'Ajouter à la liste',
              style: textStyles.mainTitleStyle.copyWith(
                color: colors.primaryTextColor,
              ),
            ),
            const SizedBox(height: 16),
            AppTextField(
              key: const ValueKey('bring-form-name'),
              controller: _name,
              label: 'Quoi ?',
              hint: 'Bières, chips, glaçons…',
              textInputAction: TextInputAction.next,
            ),
            const SizedBox(height: 12),
            AppTextField(
              key: const ValueKey('bring-form-note'),
              controller: _note,
              label: 'Précision (facultatif)',
              hint: 'bouteilles, paquets…',
              textInputAction: TextInputAction.done,
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Combien ?',
                    style: textStyles.subTitleStyle.copyWith(
                      color: colors.primaryTextColor,
                    ),
                  ),
                ),
                BringQuantityStepper(
                  value: _quantity,
                  min: _minQuantity,
                  max: BringItemRules.maxQuantity,
                  onChanged: (value) => setState(() => _quantity = value),
                ),
              ],
            ),
            if (_isEditing && _minQuantity > BringItemRules.minQuantity)
              Text(
                '$_minQuantity déjà promis.',
                style: textStyles.labelStyle.copyWith(
                  color: colors.secondaryTextColor,
                ),
              ),
            const SizedBox(height: 8),
            AppErrorText(message: _problem),
            const SizedBox(height: 8),
            AppPrimaryButton(
              key: const ValueKey('bring-form-submit'),
              label: _isEditing ? 'Enregistrer' : 'Ajouter',
              onPressed: _submit,
            ),
            if (_isEditing) ...[
              const SizedBox(height: 8),
              TextButton.icon(
                key: const ValueKey('bring-form-delete'),
                onPressed: _delete,
                icon: Icon(Icons.delete_outline, color: colors.dangerColor),
                label: Text(
                  'Supprimer',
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
