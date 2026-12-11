import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/theme/app_themes.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/app_text_field.dart';
import '../../../core/widgets/loading_dots.dart';
import '../../../core/widgets/page_header.dart';
import '../../../core/widgets/section_title.dart';
import '../../auth/presentation/auth_controller.dart';
import '../domain/circle.dart';
import '../domain/circle_repository.dart';
import 'create_circle_controller.dart';
import 'widgets/selectable_person_tile.dart';

/// Creates a circle: a name (required) and any of the user's friends.
///
/// Pops with the new circle's id once it exists, or `null` when cancelled.
class CreateCirclePage extends StatefulWidget {
  const CreateCirclePage({super.key});

  @override
  State<CreateCirclePage> createState() => _CreateCirclePageState();
}

class _CreateCirclePageState extends State<CreateCirclePage> {
  CreateCircleController? _controller;
  final _name = TextEditingController();

  @override
  void initState() {
    super.initState();
    final ownerId = context.read<AuthController>().userId;
    if (ownerId == null) return;
    _controller = CreateCircleController(
      context.read<CircleRepository>(),
      ownerId: ownerId,
    )..load();
  }

  @override
  void dispose() {
    _controller?.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final circleId = await _controller?.submit();
    if (circleId != null && mounted) Navigator.of(context).pop(circleId);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final controller = _controller;

    return Scaffold(
      backgroundColor: colors.mainBackgroundColor,
      body: Column(
        children: [
          PageHeader(
            title: 'Nouveau cercle',
            leading: IconButton(
              key: const ValueKey('create-circle-close'),
              tooltip: 'Fermer',
              icon: const Icon(Icons.close, color: Colors.white),
              onPressed: () => Navigator.of(context).maybePop(),
            ),
          ),
          if (controller != null)
            Expanded(
              child: ListenableBuilder(
                listenable: controller,
                builder: (context, _) => Column(
                  children: [
                    Expanded(child: _form(controller)),
                    _footer(controller),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _form(CreateCircleController controller) {
    final colors = context.colors;
    final textStyles = context.textStyles;

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
      children: [
        AppTextField(
          key: const ValueKey('create-circle-name'),
          controller: _name,
          label: 'Nom du cercle',
          hint: 'Les copains du lycée',
          textInputAction: TextInputAction.done,
          onChanged: (value) => controller.name = value,
        ),
        // Nothing typed yet is not an error, only a disabled button.
        if (controller.name.isNotEmpty && controller.nameError != null) ...[
          const SizedBox(height: 6),
          AppErrorText(message: controller.nameError),
        ],
        const SizedBox(height: 24),
        SectionTitle(label: 'AMIS', textStyles: textStyles, colors: colors),
        const SizedBox(height: 4),
        Text(
          'Facultatif : vous pourrez en ajouter plus tard.',
          style: textStyles.labelStyle.copyWith(
            color: colors.secondaryTextColor,
          ),
        ),
        const SizedBox(height: 10),
        if (!controller.friendsLoaded && controller.isLoading)
          Padding(
            padding: const EdgeInsets.all(24),
            child: Center(child: LoadingDots(color: colors.accentColor)),
          )
        else if (!controller.friendsLoaded && controller.hasError)
          Column(
            children: [
              AppErrorText(message: controller.error),
              TextButton(
                onPressed: controller.load,
                child: const Text('Réessayer'),
              ),
            ],
          )
        else if (controller.friends.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Text(
              'Vous n’avez pas encore d’amis à ajouter. Le cercle peut '
              'commencer avec vous seul.',
              textAlign: TextAlign.center,
              style: textStyles.bodyTextStyle.copyWith(
                color: colors.secondaryTextColor,
              ),
            ),
          )
        else
          for (final CirclePerson friend in controller.friends)
            SelectablePersonTile(
              key: ValueKey('create-circle-friend-${friend.id}'),
              person: friend,
              selected: controller.isSelected(friend.id),
              onTap: controller.isSubmitting
                  ? null
                  : () => controller.toggle(friend.id),
            ),
      ],
    );
  }

  Widget _footer(CreateCircleController controller) {
    final colors = context.colors;
    final count = controller.selectionCount;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.cardColor,
        border: Border(top: BorderSide(color: colors.borderColor)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (controller.submitError != null) ...[
                AppErrorText(message: controller.submitError),
                const SizedBox(height: 8),
              ],
              AppPrimaryButton(
                key: const ValueKey('create-circle-submit'),
                label: switch (count) {
                  0 => 'Créer le cercle',
                  1 => 'Créer avec 1 ami',
                  _ => 'Créer avec $count amis',
                },
                isLoading: controller.isSubmitting,
                onPressed: controller.canSubmit ? _submit : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
