import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_themes.dart';

/// − value + control used by the item form and the commit sheet.
class BringQuantityStepper extends StatelessWidget {
  const BringQuantityStepper({
    super.key,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
  });

  final int value;
  final int min;
  final int max;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textStyles = context.textStyles;

    Widget button(IconData icon, String key, int? next) =>
        IconButton.filledTonal(
          key: ValueKey(key),
          onPressed: next == null ? null : () => onChanged(next),
          icon: Icon(icon, size: 20),
        );

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        button(Icons.remove, 'stepper-minus', value > min ? value - 1 : null),
        SizedBox(
          width: 56,
          child: Text(
            '$value',
            key: const ValueKey('stepper-value'),
            textAlign: TextAlign.center,
            style: textStyles.mainTitleStyle.copyWith(
              color: colors.primaryTextColor,
            ),
          ),
        ),
        button(Icons.add, 'stepper-plus', value < max ? value + 1 : null),
      ],
    );
  }
}
