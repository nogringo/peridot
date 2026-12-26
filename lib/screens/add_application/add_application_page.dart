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
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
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
            state: index == 0 && c.canChangeAccount
                ? StepState.editing
                : index < c.currentStep
                ? StepState.complete
                : StepState.disabled,
            stepStyle: index > c.currentStep ? upcomingStepStyle : null,
            // Only the tap is disabled, the title stays readable.
            title: DefaultTextStyle.merge(
              style: theme.textTheme.bodyLarge,
              child: title,
            ),
            content: Theme(
              data: theme,
              child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 600),
                  child: content,
                ),
              ),
            ),
          );
        }

        return Scaffold(
          appBar: AppBar(title: Text(l10n.addAnApp)),
          bottomNavigationBar: switch (c.currentStep) {
            0 => _BottomBar(
              label: l10n.continueButton,
              onPressed: c.chooseAccountStepDone,
            ),
            2 => _BottomBar(
              label: l10n.finish,
              onPressed: () => c.finish(context),
            ),
            _ => null,
          },
          body: LayoutBuilder(
            builder: (context, constraints) {
              // The horizontal Stepper overflows when the titles do not fit.
              final textScale = MediaQuery.textScalerOf(context).scale(16) / 16;
              final isWide = constraints.maxWidth > 600 * textScale;
              // The horizontal Stepper draws the hover as a circle that does not
              // match the step.
              return Theme(
                data: theme.copyWith(hoverColor: Colors.transparent),
                child: Stepper(
                  type: isWide ? StepperType.horizontal : StepperType.vertical,
                  elevation: 0,
                  currentStep: c.canChooseAccount
                      ? c.currentStep
                      : c.currentStep - 1,
                  onStepTapped: (index) {
                    if (index == 0) c.changeAccount();
                  },
                  steps: [
                    if (c.canChooseAccount)
                      step(
                        0,
                        title: isWide
                            ? Text(l10n.account)
                            : Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(l10n.account),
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
                      title: Text(l10n.connection),
                      content: ConnectAnAppView(controller: c),
                    ),
                    step(
                      2,
                      title: Text(l10n.permissions),
                      content: AppConfigurationView(controller: c),
                    ),
                  ],
                  controlsBuilder: (_, _) => Container(),
                ),
              );
            },
          ),
        );
      },
    );
  }
}

/// Stays in view while the step scrolls, which can be a long list.
class _BottomBar extends StatelessWidget {
  final String label;
  final VoidCallback onPressed;

  const _BottomBar({required this.label, required this.onPressed});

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
                  child: FilledButton(onPressed: onPressed, child: Text(label)),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
