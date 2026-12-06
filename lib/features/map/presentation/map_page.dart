import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/theme/custom_colors.dart';
import '../../../core/widgets/page_header.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../events/domain/event.dart';
import '../../events/presentation/widgets/create_event_dialog.dart';
import '../../events/presentation/widgets/event_detail_sheet.dart';
import '../../invitations/presentation/event_invite_page.dart';
import 'map_focus.dart';
import 'widgets/map_widget.dart';
import 'widgets/visibility_toggle.dart';

/// Map tab: the orange [PageHeader] over the full-bleed [Map].
///
/// The header carries a [VisibilityToggle] that switches the map between
/// friends-only and public events, and a floating action button opens the
/// create-event window over the map. Colours come from the [CustomColors]
/// theme extension, so light and dark mode are handled by the active theme
/// with no branching here.
///
/// A [focusRequest] (an event tapped in the Events tab) opens that event's
/// sheet exactly like a pin tap, and the map moves its camera onto the pin.
/// A newly created event is opened the same way.
class MapPage extends StatefulWidget {
  const MapPage({
    super.key,
    this.focusRequest,
    this.createEvent = createAndInviteEvent,
  });

  /// Latest event to open, or `null`. A new request object reopens even an
  /// event that is already shown.
  final MapFocusRequest? focusRequest;

  /// Runs the create-event flow and resolves with the new event, or `null`
  /// when it was abandoned. Injectable so tests can skip the form.
  final Future<Event?> Function(BuildContext context) createEvent;

  @override
  State<MapPage> createState() => _MapPageState();
}

/// The create flow behind the map's button: the create-event form, then, once
/// the event exists, the page to invite friends and circles to it.
///
/// Resolves with the created event even when inviting was skipped, or `null`
/// when the form was abandoned.
Future<Event?> createAndInviteEvent(BuildContext context) async {
  final created = await showCreateEventDialog(context);
  if (created == null || !context.mounted) return created;
  await showEventInvitePage(context, created);
  return created;
}

class _MapPageState extends State<MapPage> {
  MapVisibility _visibility = MapVisibility.friends;

  /// Event currently shown in the detail sheet, if any.
  ///
  /// Owned here rather than inside [Map] so the sheet can be stacked over the
  /// whole page — including the header and the create-event button — and can
  /// expand to the full body height.
  Event? _selectedEvent;

  /// Latest event the map should move onto: from [MapPage.focusRequest], or
  /// one just created here.
  MapFocusRequest? _focus;

  @override
  void initState() {
    super.initState();
    _focus = widget.focusRequest;
    _selectedEvent = _focus?.event;
  }

  @override
  void didUpdateWidget(covariant MapPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final request = widget.focusRequest;
    if (request != null && !identical(request, oldWidget.focusRequest)) {
      _focus = request;
      _selectedEvent = request.event;
    }
  }

  /// Runs the create flow, then opens the new event: the camera moves onto
  /// its pin and its sheet opens, as if it had been tapped. The open sheet is
  /// the confirmation, so no snack bar covers it.
  Future<void> _createEvent() async {
    final created = await widget.createEvent(context);
    if (!mounted || created == null) return;
    setState(() {
      _focus = MapFocusRequest(created);
      _selectedEvent = created;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<CustomColors>()!;
    final topInset = MediaQuery.paddingOf(context).top;

    return Scaffold(
      backgroundColor: colors.mainBackgroundColor,
      body: LayoutBuilder(
        builder: (context, constraints) => Stack(
          children: [
            Column(
              children: [
                PageHeader(
                  title: 'Carte',
                  showLogo: true,
                  trailing: VisibilityToggle(
                    value: _visibility,
                    onChanged: (value) => setState(() => _visibility = value),
                  ),
                ),
                Expanded(
                  child: Map(
                    selectedEvent: _selectedEvent,
                    onSelectedEventChanged: (event) {
                      setState(() => _selectedEvent = event);
                    },
                    focusRequest: _focus,
                    // The sheet sits in a top-only SafeArea over the whole
                    // page and is bottom-aligned, so at its opening size it
                    // hides this much of the map's bottom edge.
                    obscuredBottom:
                        EventDetailSheet.compactSize *
                        (constraints.maxHeight - topInset),
                  ),
                ),
              ],
            ),
            // Kept inside the same stack as the detail sheet and placed before
            // it, so an open sheet always covers the button instead of floating
            // above the event details.
            Positioned(
              right: 16,
              bottom: 16,
              child: FloatingActionButton.extended(
                onPressed: _createEvent,
                backgroundColor: colors.accentColor,
                foregroundColor: Colors.white,
                icon: const Icon(Icons.add),
                label: const Text('Créer un événement'),
              ),
            ),
            if (_selectedEvent != null)
              Positioned.fill(
                child: SafeArea(
                  top: true,
                  bottom: false,
                  left: false,
                  right: false,
                  child: EventDetailSheet(
                    key: ValueKey('event-detail-${_selectedEvent!.id}'),
                    event: _selectedEvent!,
                    onClose: () => setState(() => _selectedEvent = null),
                    currentUserId: context.select<AuthController?, String?>(
                      (auth) => auth?.userId,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
