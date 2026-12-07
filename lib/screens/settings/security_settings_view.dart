import 'package:material_ui/material_ui.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/services/app_lock.dart';
import 'package:peridot/services/device_auth.dart';
import 'package:peridot/utils/describe_rule.dart';
import 'package:peridot/utils/toast_utils.dart';
import 'package:peridot/widgets/border_area_view.dart';

class SecuritySettingsView extends StatelessWidget {
  final AppLock lock;

  const SecuritySettingsView({super.key, required this.lock});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return BorderAreaView(
      padding: EdgeInsets.symmetric(vertical: 16),
      child: ListenableBuilder(
        listenable: lock,
        builder: (context, _) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                l10n.security,
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            SizedBox(height: 16),
            SwitchListTile(
              title: Text(l10n.appLock),
              subtitle: Text(l10n.appLockDescription),
              value: lock.isEnabled,
              onChanged: (value) => _change(context, lock.setEnabled(value)),
            ),
            if (lock.isEnabled) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Semantics(
                  header: true,
                  child: Text(
                    l10n.lockDelay,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
              ),
              RadioGroup<LockDelay>(
                groupValue: lock.delay,
                onChanged: (delay) => _change(context, lock.setDelay(delay!)),
                child: Column(
                  children: [
                    for (final delay in LockDelay.values)
                      RadioListTile(
                        value: delay,
                        title: Text(_describe(delay, l10n)),
                      ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  static String _describe(LockDelay delay, AppLocalizations l10n) =>
      delay == LockDelay.leaving
      ? l10n.lockWhenLeaving
      : l10n.lockAfterIdle(describeDuration(l10n, delay.duration));

  static Future<void> _change(
    BuildContext context,
    Future<DeviceAuthResult> change,
  ) async {
    if (await change != DeviceAuthResult.notSetUp || !context.mounted) return;
    showErrorToast(AppLocalizations.of(context)!.deviceAuthNotSetUp, context);
  }
}
