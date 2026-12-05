import 'package:material_ui/material_ui.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/utils/describe_rule.dart';
import 'package:peridot/utils/translate_permission.dart';
import 'package:peridot/widgets/border_area_view.dart';

/// A rule that the user allows or rejects, such as a permission a new app
/// asks for.
class RuleSwitchTile extends StatelessWidget {
  final Rule rule;
  final VoidCallback onToggle;

  const RuleSwitchTile({super.key, required this.rule, required this.onToggle});

  @override
  Widget build(BuildContext context) {
    final description = describePermission(context, rule.method);
    return SwitchListTile(
      shape: borderAreaTileShape,
      title: Text(ruleTitle(context, rule)),
      subtitle: description == null ? null : Text(description),
      value: rule.action == RuleAction.allow,
      onChanged: (_) => onToggle(),
    );
  }
}
