import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/custom_colors.dart';
import '../../../../core/theme/custom_text_styles.dart';
import '../../domain/address_search.dart';

/// Rounded, filled input decoration shared by the event form fields: the
/// create dialog and the editors in the event sheet.
InputDecoration eventInputDecoration(CustomColors colors, String hint) {
  final border = OutlineInputBorder(
    borderRadius: BorderRadius.circular(12),
    borderSide: BorderSide(color: colors.borderColor, width: 1),
  );

  return InputDecoration(
    hintText: hint,
    hintStyle: TextStyle(color: colors.secondaryTextColor),
    filled: true,
    fillColor: colors.secondarySurfaceColor,
    isDense: true,
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
    enabledBorder: border,
    focusedBorder: border.copyWith(
      borderSide: BorderSide(color: colors.accentColor, width: 1.5),
    ),
  );
}

/// Address input with live autocomplete backed by an [AddressSearch].
///
/// Typing triggers a debounced geocoding lookup; tapping a suggestion fills the
/// field with its full label. Free text is still allowed if the user does not
/// pick a suggestion.
class AddressField extends StatefulWidget {
  const AddressField({
    super.key,
    required this.initialValue,
    required this.colors,
    required this.textStyles,
    required this.service,
    required this.onChanged,
    required this.onSuggestionSelected,
  });

  final String initialValue;

  /// Geocoder backing the suggestions; owned by the dialog, not this field.
  final AddressSearch service;
  final CustomColors colors;
  final CustomTextStyles textStyles;

  /// Fires on free typing, with just the raw text — no coordinates.
  final ValueChanged<String> onChanged;

  /// Fires when the user picks a geocoded suggestion, carrying its label and
  /// coordinates.
  final ValueChanged<AddressSuggestion> onSuggestionSelected;

  @override
  State<AddressField> createState() => _AddressFieldState();
}

class _AddressFieldState extends State<AddressField> {
  /// Incremented per keystroke; a lookup whose token is stale is discarded.
  int _queryToken = 0;

  Future<List<AddressSuggestion>> _search(String query) async {
    final token = ++_queryToken;

    // Debounce so a burst of keystrokes issues a single request.
    await Future<void>.delayed(const Duration(milliseconds: 300));
    if (token != _queryToken) return const [];

    try {
      return await widget.service.search(query);
    } on Object {
      // A failed lookup just shows no suggestions; the user can still type.
      return const [];
    }
  }

  @override
  Widget build(BuildContext context) {
    return Autocomplete<AddressSuggestion>(
      initialValue: TextEditingValue(text: widget.initialValue),
      optionsBuilder: (value) {
        final query = value.text.trim();
        if (query.length < 3) return const <AddressSuggestion>[];
        return _search(query);
      },
      displayStringForOption: (option) => option.placeName,
      onSelected: (option) {
        widget.onChanged(option.placeName);
        widget.onSuggestionSelected(option);
      },
      fieldViewBuilder: (context, controller, focusNode, onFieldSubmitted) {
        return TextField(
          controller: controller,
          focusNode: focusNode,
          textCapitalization: TextCapitalization.words,
          style: widget.textStyles.bodyTextStyle.copyWith(
            color: widget.colors.primaryTextColor,
          ),
          decoration: eventInputDecoration(widget.colors, 'Café de la Gare')
              .copyWith(
                prefixIcon: Icon(
                  Icons.search,
                  size: 18,
                  color: widget.colors.secondaryTextColor,
                ),
              ),
          onChanged: widget.onChanged,
          onSubmitted: (_) => onFieldSubmitted(),
        );
      },
      optionsViewBuilder: (context, onSelected, options) {
        return Align(
          alignment: Alignment.topLeft,
          child: Material(
            elevation: 4,
            color: widget.colors.cardColor,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: widget.colors.borderColor, width: 1),
            ),
            clipBehavior: Clip.antiAlias,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 220, maxWidth: 380),
              child: ListView.builder(
                padding: EdgeInsets.zero,
                shrinkWrap: true,
                itemCount: options.length,
                itemBuilder: (context, index) {
                  final option = options.elementAt(index);
                  return InkWell(
                    onTap: () => onSelected(option),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      child: Text(
                        option.placeName,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: widget.textStyles.bodyTextStyle.copyWith(
                          color: widget.colors.primaryTextColor,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }
}
