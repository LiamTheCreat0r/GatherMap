import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../../core/theme/app_themes.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/loading_dots.dart';
import '../../../../core/widgets/section_title.dart';
import '../../domain/friendship.dart';
import '../../domain/person.dart';
import '../friend_controller.dart';
import 'friend_action_button.dart';
import 'person_menu_button.dart';
import 'person_tile.dart';

/// Search people and add them as friends; below it, the requests waiting for
/// an answer, the friends (each with a menu to remove or block them) and the
/// people blocked.
///
/// Typing waits [debounce] before searching, so a word costs one query rather
/// than one per letter. While a query is active its results replace those
/// lists.
class FriendSearchSection extends StatefulWidget {
  const FriendSearchSection({super.key, required this.debounce});

  final Duration debounce;

  @override
  State<FriendSearchSection> createState() => _FriendSearchSectionState();
}

class _FriendSearchSectionState extends State<FriendSearchSection> {
  final TextEditingController _field = TextEditingController();
  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
    _field.dispose();
    super.dispose();
  }

  void _onChanged(String text) {
    _debounce?.cancel();
    setState(() {}); // the clear button follows the field
    final friends = context.read<FriendController>();
    if (text.trim().length < FriendController.minQueryLength) {
      // Nothing to wait for: drop the results straight away.
      unawaited(friends.search(text));
      return;
    }
    _debounce = Timer(widget.debounce, () => friends.search(text));
  }

  void _searchNow(String text) {
    _debounce?.cancel();
    unawaited(context.read<FriendController>().search(text));
  }

  void _clear() {
    _field.clear();
    _onChanged('');
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textStyles = context.textStyles;
    final friends = context.watch<FriendController>();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle(
          label: 'AJOUTER DES AMIS',
          textStyles: textStyles,
          colors: colors,
        ),
        const SizedBox(height: 8),
        _SearchField(
          controller: _field,
          onChanged: _onChanged,
          onSubmitted: _searchNow,
          onClear: _clear,
        ),
        AppErrorText(message: friends.error),
        const SizedBox(height: 8),
        if (friends.hasQuery)
          _Results(friends: friends)
        else ...[
          _Requests(friends: friends),
          _Friends(friends: friends),
          _Blocked(friends: friends),
        ],
      ],
    );
  }
}

class _SearchField extends StatelessWidget {
  const _SearchField({
    required this.controller,
    required this.onChanged,
    required this.onSubmitted,
    required this.onClear,
  });

  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final ValueChanged<String> onSubmitted;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textStyles = context.textStyles;

    OutlineInputBorder border(Color color, [double width = 1]) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: color, width: width),
        );

    return TextField(
      controller: controller,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      textInputAction: TextInputAction.search,
      autocorrect: false,
      style: textStyles.bodyTextStyle.copyWith(color: colors.primaryTextColor),
      cursorColor: colors.accentColor,
      decoration: InputDecoration(
        hintText: 'Rechercher par nom ou @pseudo',
        hintStyle: textStyles.bodyTextStyle.copyWith(
          color: colors.secondaryTextColor,
        ),
        prefixIcon: Icon(Icons.search, color: colors.secondaryTextColor),
        suffixIcon: controller.text.isEmpty
            ? null
            : IconButton(
                tooltip: 'Effacer',
                onPressed: onClear,
                icon: Icon(Icons.close, color: colors.secondaryTextColor),
              ),
        filled: true,
        fillColor: colors.cardColor,
        contentPadding: const EdgeInsets.symmetric(vertical: 14),
        border: border(colors.borderColor),
        enabledBorder: border(colors.borderColor),
        focusedBorder: border(colors.accentColor, 2),
      ),
    );
  }
}

class _Results extends StatelessWidget {
  const _Results({required this.friends});

  final FriendController friends;

  @override
  Widget build(BuildContext context) {
    final results = friends.results;

    if (results.isEmpty) {
      if (friends.isSearching) {
        return const Padding(
          padding: EdgeInsets.symmetric(vertical: 24),
          child: Center(child: LoadingDots()),
        );
      }
      if (friends.hasError) return const SizedBox.shrink();
      return _Hint('Aucun résultat pour « ${friends.query.trim()} »');
    }

    return Column(
      children: [
        for (final person in results)
          PersonTile(
            person: person,
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _actionFor(person),
                // A blocked person's only action is « Débloquer ».
                if (!friends.hasBlocked(person.id))
                  PersonMenuButton(person: person),
              ],
            ),
          ),
      ],
    );
  }

  Widget _actionFor(Person person) {
    Friendship? row() => friends.friendshipWith(person.id);
    return FriendActionButton(
      relation: friends.relationTo(person.id),
      busy: friends.isBusy(person.id),
      onAdd: () => friends.sendRequest(person),
      onCancel: () {
        final sent = row();
        if (sent != null) friends.remove(sent);
      },
      onAccept: () {
        final received = row();
        if (received != null) friends.accept(received);
      },
      onUnblock: () => friends.unblock(person),
    );
  }
}

class _Requests extends StatelessWidget {
  const _Requests({required this.friends});

  final FriendController friends;

  @override
  Widget build(BuildContext context) {
    final requests = friends.incomingRequests;
    if (requests.isEmpty) return const SizedBox.shrink();

    final colors = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 16),
        SectionTitle(
          label: 'DEMANDES D’AMIS (${requests.length})',
          textStyles: context.textStyles,
          colors: colors,
        ),
        const SizedBox(height: 4),
        for (final request in requests)
          PersonTile(
            person: request.from,
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: 'Refuser',
                  onPressed: friends.isBusy(request.from.id)
                      ? null
                      : () => friends.remove(request.friendship),
                  icon: Icon(Icons.close, color: colors.secondaryTextColor),
                ),
                CompactFilledButton(
                  label: 'Accepter',
                  icon: Icons.check,
                  onPressed: friends.isBusy(request.from.id)
                      ? null
                      : () => friends.accept(request.friendship),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// The accepted friends, each with the menu to remove or block them.
class _Friends extends StatelessWidget {
  const _Friends({required this.friends});

  final FriendController friends;

  @override
  Widget build(BuildContext context) {
    final people = friends.friends;
    if (people.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 16),
        SectionTitle(
          label: 'MES AMIS (${people.length})',
          textStyles: context.textStyles,
          colors: context.colors,
        ),
        const SizedBox(height: 4),
        for (final person in people)
          PersonTile(
            person: person,
            trailing: PersonMenuButton(person: person),
          ),
      ],
    );
  }
}

/// The people blocked, each with « Débloquer ».
class _Blocked extends StatelessWidget {
  const _Blocked({required this.friends});

  final FriendController friends;

  @override
  Widget build(BuildContext context) {
    final people = friends.blockedPeople;
    if (people.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 16),
        SectionTitle(
          label: 'BLOQUÉS (${people.length})',
          textStyles: context.textStyles,
          colors: context.colors,
        ),
        const SizedBox(height: 4),
        for (final person in people)
          PersonTile(
            person: person,
            trailing: CompactOutlinedButton(
              label: 'Débloquer',
              icon: Icons.block,
              onPressed: friends.isBusy(person.id)
                  ? null
                  : () => friends.unblock(person),
            ),
          ),
      ],
    );
  }
}

class _Hint extends StatelessWidget {
  const _Hint(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: context.textStyles.bodyTextStyle.copyWith(
          color: context.colors.secondaryTextColor,
        ),
      ),
    );
  }
}
