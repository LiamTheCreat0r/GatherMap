import 'package:material_ui/material_ui.dart';

import '../theme/app_themes.dart';

/// Tappable field that opens a date picker, styled like `AppTextField`.
///
/// A form field would validate an empty string; a date is picked, not typed,
/// so the page holding it checks the value itself.
class AppDateField extends StatelessWidget {
  const AppDateField({
    super.key,
    required this.label,
    required this.value,
    required this.onTap,
    this.enabled = true,
  });

  final String label;
  final DateTime? value;
  final VoidCallback onTap;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textStyles = context.textStyles;
    final filled = value != null;

    return InkWell(
      onTap: enabled ? onTap : null,
      borderRadius: BorderRadius.circular(12),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          filled: true,
          fillColor: colors.cardColor,
          labelStyle: textStyles.bodyTextStyle.copyWith(
            color: colors.secondaryTextColor,
          ),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 16,
          ),
          border: _border(colors.borderColor),
          enabledBorder: _border(colors.borderColor),
          suffixIcon: Icon(
            Icons.calendar_today_outlined,
            size: 20,
            color: colors.secondaryTextColor,
          ),
        ),
        child: Text(
          filled ? formatDayMonthYear(value) : 'Choisir une date',
          style: textStyles.bodyTextStyle.copyWith(
            color: filled ? colors.primaryTextColor : colors.secondaryTextColor,
          ),
        ),
      ),
    );
  }

  static OutlineInputBorder _border(Color color) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(12),
    borderSide: BorderSide(color: color),
  );
}

/// `dd/mm/yyyy`, spelled out rather than pulled from `intl` so the app does not
/// need the French locale data loaded.
String formatDayMonthYear(DateTime? date) {
  if (date == null) return '—';
  final day = date.day.toString().padLeft(2, '0');
  final month = date.month.toString().padLeft(2, '0');
  return '$day/$month/${date.year}';
}

/// Opens the birth-date picker: up to today, as far back as 100 years,
/// starting from [initial] or twenty years ago.
Future<DateTime?> pickBirthdate(BuildContext context, {DateTime? initial}) {
  FocusScope.of(context).unfocus();
  final now = DateTime.now();
  return showDatePicker(
    context: context,
    initialDate: initial ?? DateTime(now.year - 20, now.month, now.day),
    firstDate: DateTime(now.year - 100),
    lastDate: now,
    helpText: 'Date de naissance',
  );
}
