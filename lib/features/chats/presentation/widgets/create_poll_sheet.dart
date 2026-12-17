import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_themes.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_text_field.dart';
import '../../domain/poll.dart';

/// Opens the poll form; resolves to the draft to post, or `null` when it was
/// dismissed.
Future<PollDraft?> showCreatePollSheet(BuildContext context) {
  return showModalBottomSheet<PollDraft>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: context.colors.cardColor,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) => const CreatePollSheet(),
  );
}

/// A question, 2 to [PollRules.maxOptions] answers, and whether a person may
/// pick several of them.
class CreatePollSheet extends StatefulWidget {
  const CreatePollSheet({super.key});

  @override
  State<CreatePollSheet> createState() => _CreatePollSheetState();
}

class _CreatePollSheetState extends State<CreatePollSheet> {
  final _question = TextEditingController();
  final List<TextEditingController> _options = [
    for (var i = 0; i < PollRules.minOptions; i++) TextEditingController(),
  ];
  bool _allowsMultiple = false;
  String? _problem;

  @override
  void dispose() {
    _question.dispose();
    for (final option in _options) {
      option.dispose();
    }
    super.dispose();
  }

  void _addOption() {
    if (_options.length >= PollRules.maxOptions) return;
    setState(() => _options.add(TextEditingController()));
  }

  void _removeOption(int index) {
    if (_options.length <= PollRules.minOptions) return;
    final removed = _options.removeAt(index);
    setState(() {});
    // Its field still listens until the next frame drops it.
    WidgetsBinding.instance.addPostFrameCallback((_) => removed.dispose());
  }

  void _submit() {
    final draft = PollDraft(
      question: _question.text,
      options: [for (final option in _options) option.text],
      allowsMultiple: _allowsMultiple,
    );
    final problem = draft.problem;
    if (problem != null) {
      setState(() => _problem = problem);
      return;
    }
    Navigator.of(context).pop(draft);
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
              'Nouveau sondage',
              style: textStyles.mainTitleStyle.copyWith(
                color: colors.primaryTextColor,
              ),
            ),
            const SizedBox(height: 16),
            AppTextField(
              key: const ValueKey('poll-form-question'),
              controller: _question,
              label: 'Question',
              hint: 'On se retrouve où ?',
              textInputAction: TextInputAction.next,
            ),
            const SizedBox(height: 12),
            for (var i = 0; i < _options.length; i++)
              Padding(
                key: ObjectKey(_options[i]),
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: AppTextField(
                        key: ValueKey('poll-form-option-$i'),
                        controller: _options[i],
                        label: 'Réponse ${i + 1}',
                        textInputAction: TextInputAction.next,
                      ),
                    ),
                    if (_options.length > PollRules.minOptions)
                      IconButton(
                        key: ValueKey('poll-form-remove-$i'),
                        tooltip: 'Retirer la réponse',
                        icon: Icon(
                          Icons.close,
                          color: colors.secondaryTextColor,
                        ),
                        onPressed: () => _removeOption(i),
                      ),
                  ],
                ),
              ),
            if (_options.length < PollRules.maxOptions)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: const ValueKey('poll-form-add-option'),
                  onPressed: _addOption,
                  style: TextButton.styleFrom(
                    foregroundColor: colors.accentColor,
                  ),
                  icon: const Icon(Icons.add),
                  label: const Text('Ajouter une réponse'),
                ),
              ),
            SwitchListTile.adaptive(
              key: const ValueKey('poll-form-multiple'),
              contentPadding: EdgeInsets.zero,
              value: _allowsMultiple,
              activeTrackColor: colors.accentColor,
              onChanged: (value) => setState(() => _allowsMultiple = value),
              title: Text(
                'Plusieurs choix possibles',
                style: textStyles.bodyTextStyle.copyWith(
                  color: colors.primaryTextColor,
                ),
              ),
              subtitle: Text(
                _allowsMultiple
                    ? 'Chacun peut cocher plusieurs réponses.'
                    : 'Chacun choisit une seule réponse.',
                style: textStyles.labelStyle.copyWith(
                  color: colors.secondaryTextColor,
                ),
              ),
            ),
            if (_problem != null) ...[
              const SizedBox(height: 4),
              AppErrorText(message: _problem),
            ],
            const SizedBox(height: 12),
            AppPrimaryButton(
              key: const ValueKey('poll-form-submit'),
              label: 'Publier le sondage',
              onPressed: _submit,
            ),
          ],
        ),
      ),
    );
  }
}
