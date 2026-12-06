import 'package:material_ui/material_ui.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/screens/add_application/account_picker.dart';
import 'package:peridot/screens/add_application/requested_permissions_view.dart';
import 'package:peridot/screens/android_app/android_login_controller.dart';
import 'package:peridot/services/android_signer.dart';
import 'package:peridot/services/request_window.dart';
import 'package:peridot/widgets/border_area_view.dart';
import 'package:peridot/widgets/page_section.dart';
import 'package:peridot/widgets/profile.dart';

/// Connects an Android app that opened Peridot to an account.
class AndroidLoginPage extends StatefulWidget {
  final AndroidSigner signer;
  final AndroidCall call;

  const AndroidLoginPage({super.key, required this.signer, required this.call});

  @override
  State<AndroidLoginPage> createState() => _AndroidLoginPageState();
}

class _AndroidLoginPageState extends State<AndroidLoginPage> {
  late final c = AndroidLoginController(widget.signer, widget.call);

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        if (c.isLoading) return Scaffold();

        final info = c.info;
        final package = widget.call.request.connection.package;
        return Scaffold(
          appBar: AppBar(title: Text(l10n.connectAnApp)),
          bottomNavigationBar: _Answers(controller: c),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 600),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ListTile(
                        leading: info == null
                            ? null
                            : CirclePicture(
                                image: MemoryImage(info.icon),
                                placeholder: SizedBox(),
                              ),
                        title: Text(info?.name ?? l10n.unnamedApp),
                        // any app can take the name and the icon of another one
                        subtitle: Text(package),
                      ),
                      PageSection(
                        title: l10n.account,
                        child: BorderAreaView(
                          child: AccountPicker(
                            pubkeys: c.accounts,
                            selected: c.selectedPubkey,
                            onSelected: c.selectAccount,
                          ),
                        ),
                      ),
                      RequestedPermissionsView(
                        rules: c.rules,
                        onActionChanged: c.setRuleAction,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Stays in view while the permissions scroll, which can be a long list.
class _Answers extends StatelessWidget {
  final AndroidLoginController controller;

  const _Answers({required this.controller});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Divider(height: 1),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Center(
              heightFactor: 1,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 600),
                child: ValueListenableBuilder(
                  valueListenable: RequestWindow.answersLocked,
                  builder: (context, isLocked, _) => Row(
                    spacing: 8,
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: isLocked ? null : controller.refuse,
                          child: Text(l10n.reject),
                        ),
                      ),
                      Expanded(
                        child: FilledButton(
                          onPressed: isLocked ? null : controller.connect,
                          child: Text(l10n.connect),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
