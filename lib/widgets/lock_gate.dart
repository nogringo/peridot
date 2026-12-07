import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/services/app_lock.dart';
import 'package:peridot/widgets/empty_state_view.dart';

/// Covers [child], the pages of Peridot, while [lock] is locked. They keep
/// their state.
class LockGate extends StatelessWidget {
  final AppLock lock;

  /// The one of the router, whose pages must not get the back button.
  final BackButtonDispatcher backButtonDispatcher;
  final Widget child;

  const LockGate({
    super.key,
    required this.lock,
    required this.backButtonDispatcher,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: lock,
      builder: (context, child) {
        final isLocked = lock.isLocked;
        return Stack(
          fit: StackFit.expand,
          children: [
            Offstage(
              offstage: isLocked,
              child: TickerMode(
                enabled: !isLocked,
                child: ExcludeFocus(excluding: isLocked, child: child!),
              ),
            ),
            if (isLocked)
              _LockPage(lock: lock, backButtonDispatcher: backButtonDispatcher),
          ],
        );
      },
      child: child,
    );
  }
}

class _LockPage extends StatefulWidget {
  final AppLock lock;
  final BackButtonDispatcher backButtonDispatcher;

  const _LockPage({required this.lock, required this.backButtonDispatcher});

  @override
  State<_LockPage> createState() => _LockPageState();
}

class _LockPageState extends State<_LockPage> {
  late final ChildBackButtonDispatcher _backButton;

  @override
  void initState() {
    super.initState();
    _backButton = widget.backButtonDispatcher.createChildBackButtonDispatcher()
      ..addCallback(_leave)
      ..takePriority();
  }

  @override
  void dispose() {
    _backButton.removeCallback(_leave);
    super.dispose();
  }

  Future<bool> _leave() async {
    await SystemNavigator.pop();
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final lock = widget.lock;
    if (lock.isWaitingForCall) return const Scaffold();

    final l10n = AppLocalizations.of(context)!;
    return Scaffold(
      body: EmptyStateView(
        icon: Icons.lock_outline,
        title: l10n.appLocked,
        message: lock.isNotSetUp ? l10n.deviceAuthNotSetUp : null,
        action: FilledButton(onPressed: lock.unlock, child: Text(l10n.unlock)),
      ),
    );
  }
}
