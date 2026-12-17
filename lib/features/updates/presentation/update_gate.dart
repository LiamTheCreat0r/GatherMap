import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'update_controller.dart';
import 'update_required_page.dart';

/// Blocks the whole app behind [UpdateRequiredPage] while a newer build
/// exists.
///
/// Mounted from `MaterialApp.builder`, above the navigator, so it covers every
/// route including the login screen. While an update is required the
/// navigator is not built at all: there is nothing to go back to.
///
/// Checks once on launch (after the first frame, since a check notifies) and
/// on every return to the app, at most once per `UpdateRules.checkInterval`.
class UpdateGate extends StatefulWidget {
  const UpdateGate({super.key, required this.child});

  /// The app: the navigator built by `MaterialApp`.
  final Widget child;

  @override
  State<UpdateGate> createState() => _UpdateGateState();
}

class _UpdateGateState extends State<UpdateGate> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _onResume);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(context.read<UpdateController>().check(force: true));
    });
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  void _onResume() {
    if (!mounted) return;
    final updates = context.read<UpdateController>();
    updates.returnedToApp();
    unawaited(updates.check());
  }

  @override
  Widget build(BuildContext context) {
    final required = context.select<UpdateController, bool>(
      (updates) => updates.isRequired,
    );
    return required ? const UpdateRequiredPage() : widget.child;
  }
}
