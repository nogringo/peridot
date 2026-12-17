import 'package:material_ui/material_ui.dart';
import 'package:peridot/widgets/profile.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/screens/add_application/add_application_controller.dart';
import 'package:peridot/screens/add_application/app_configuration_view.dart';
import 'package:peridot/screens/add_application/choose_account_view.dart';
import 'package:peridot/screens/add_application/connect_an_app_view.dart';
import 'package:peridot/controllers/repository.dart';

class AddApplicationPage extends StatefulWidget {
  /// The nostrconnect:// link that opened the page, if any.
  final String? link;

  const AddApplicationPage({super.key, this.link});

  @override
  State<AddApplicationPage> createState() => _AddApplicationPageState();
}

class _AddApplicationPageState extends State<AddApplicationPage> {
  late final c = AddApplicationController(
    Repository.of(context),
    link: widget.link,
  );

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colorScheme = Theme.of(context).colorScheme;
    // Material's grey circle under a white number is too faint to read.
    final upcomingStepStyle = StepStyle(
      color: colorScheme.surfaceContainerHighest,
      indexStyle: TextStyle(fontSize: 12, color: colorScheme.onSurfaceVariant),
    );
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        Step step(int index, {required Widget title, required Widget content}) {
          return Step(
            isActive: index <= c.currentStep,
            state: index < c.currentStep
                ? StepState.complete
                : StepState.indexed,
            stepStyle: index > c.currentStep ? upcomingStepStyle : null,
            title: title,
            content: content,
          );
        }

        return Scaffold(
          appBar: AppBar(title: Text(l10n.addAnApp)),
          bottomNavigationBar: c.currentStep == 2
              ? _FinishBar(onFinish: () => c.finish(context))
              : null,
          body: LayoutBuilder(
            builder: (context, constraints) {
              final isWide = constraints.maxWidth > 500;
              return Stepper(
                type: isWide ? StepperType.horizontal : StepperType.vertical,
                elevation: 0,
                currentStep: c.canChooseAccount
                    ? c.currentStep
                    : c.currentStep - 1,
                steps: [
                  if (c.canChooseAccount)
                    step(
                      0,
                      title: isWide
                          ? Text(l10n.chooseTheAccount)
                          : Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(l10n.chooseTheAccount),
                                Builder(
                                  builder: (context) {
                                    if (c.currentStep == 0) {
                                      return Container();
                                    }

                                    return ProfilePicture(
                                      pubkey: c.selectedPubkey,
                                      radius: 14,
                                    );
                                  },
                                ),
                              ],
                            ),
                      content: ChooseAccountView(controller: c),
                    ),
                  step(
                    1,
                    title: Text(l10n.connectAnApp),
                    content: ConnectAnAppView(controller: c),
                  ),
                  step(
                    2,
                    title: Text(l10n.configureTheApp),
                    content: AppConfigurationView(controller: c),
                  ),
                ],
                controlsBuilder: (_, _) => Container(),
              );
            },
          ),
        );
      },
    );
  }
}

/// Stays in view while the permissions scroll, which can be a long list.
class _FinishBar extends StatelessWidget {
  final VoidCallback onFinish;

  const _FinishBar({required this.onFinish});

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Divider(height: 1),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 600),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: onFinish,
                    child: Text(AppLocalizations.of(context)!.finish),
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
