import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/screens/home/home_shell.dart';
import 'package:peridot/utils/describe_rule.dart';
import 'package:peridot/utils/translate_permission.dart';
import 'package:peridot/widgets/profile.dart';
import 'package:peridot/widgets/rule_details.dart';

/// When a rule ends: [duration] from now, never without one, or with
/// [keepsEnd] the end the edited rule has.
typedef _End = ({Duration? duration, bool keepsEnd});

/// Edits [rule]: the user picks the action and the conditions to keep. Full
/// screen on a narrow window, where a dialog leaves too little width.
class RuleDialog extends StatefulWidget {
  /// Holds every condition the user can keep, such as the narrowest rule of
  /// a request, see [Rule.forRequest].
  final Rule rule;

  /// A new rule starts with the conditions that a later request is likely
  /// to share: the kind, the `d` tag of an addressable event, the relay and
  /// the content of an authentication and the other party. An edited rule
  /// starts with all of its own.
  final bool isNew;

  /// The app of [rule], which names it and whose account is yourself.
  final App? app;

  const RuleDialog({
    super.key,
    required this.rule,
    required this.isNew,
    required this.app,
  });

  /// Pops the edited rule, or null when cancelled.
  static Future<Rule?> show(
    BuildContext context, {
    required Rule rule,
    required bool isNew,
    required App? app,
  }) => showDialog<Rule>(
    context: context,
    // the full screen variant draws behind the system bars
    useSafeArea: false,
    builder: (_) => RuleDialog(rule: rule, isNew: isNew, app: app),
  );

  @override
  State<RuleDialog> createState() => _RuleDialogState();
}

class _RuleDialogState extends State<RuleDialog> {
  static const _durations = [
    Duration(minutes: 15),
    Duration(hours: 1),
    Duration(days: 1),
    Duration(days: 7),
  ];

  late var _action = widget.rule.action;

  late _End _end = (duration: null, keepsEnd: widget.rule.expiresAt != null);

  late var _limits = widget.rule.quota != null;
  late var _period = widget.rule.quota?.period ?? QuotaPeriod.hour;
  late final _count = TextEditingController(
    text: '${widget.rule.quota?.count ?? 20}',
  );
  var _keepsKind = true;
  late final _keptTags = [
    for (final tag in widget.rule.tags) !widget.isNew || _keptByDefault(tag),
  ];
  late var _keepsContent = !widget.isNew || _isAuthentication;
  var _keepsPubkey = true;

  /// A NIP-42 authentication, whose content is always empty.
  bool get _isAuthentication => widget.rule.kind == 22242;

  bool _keptByDefault(List<String> tag) =>
      tag.first == 'd' || (_isAuthentication && tag.first == 'relay');

  /// The most requests the rule allows in [_period], null when not a whole
  /// number above 0.
  int? get _quotaCount => switch (int.tryParse(_count.text)) {
    final count? when count > 0 => count,
    _ => null,
  };

  bool get _hasQuota => _action == RuleAction.allow && _limits;

  bool get _canConfirm => !_hasQuota || _quotaCount != null;

  @override
  void dispose() {
    _count.dispose();
    super.dispose();
  }

  Rule get _edited {
    final rule = widget.rule;
    return Rule(
      action: _action,
      method: rule.method,
      kind: _keepsKind ? rule.kind : null,
      tags: [
        for (final (i, tag) in rule.tags.indexed)
          if (_keptTags[i]) tag,
      ],
      content: _keepsContent ? rule.content : null,
      pubkey: _keepsPubkey ? rule.pubkey : null,
      expiresAt: switch (_end) {
        (keepsEnd: true, duration: _) => rule.expiresAt,
        (duration: final duration?, keepsEnd: false) => DateTime.now().add(
          duration,
        ),
        (duration: null, keepsEnd: false) => null,
      },
      quota: _hasQuota && _quotaCount != null
          ? (count: _quotaCount!, period: _period)
          : null,
    );
  }

  /// When the rule ends and what decides its requests then, null for a rule
  /// without an end.
  String? _endSummary(BuildContext context, Rule rule) {
    final l10n = AppLocalizations.of(context)!;
    final end = switch (_end) {
      (keepsEnd: true, duration: _) => l10n.ruleUntil(
        formatRuleEnd(context, widget.rule.expiresAt!),
      ),
      (duration: final duration?, keepsEnd: false) => l10n.ruleFor(
        describeDuration(l10n, duration),
      ),
      (duration: null, keepsEnd: false) => null,
    };
    final app = widget.app;
    final expiresAt = rule.expiresAt;
    if (end == null || expiresAt == null) return null;
    final after = app
        ?.copyWith(
          rules: app.rulesWith(
            rule,
            replacing: widget.isNew ? null : widget.rule,
          ),
        )
        .decidingRuleFor(rule, time: expiresAt);
    return describeEnd(context, end, after);
  }

  /// Warns of an allowing rule that leaves nothing out.
  String? _warning(AppLocalizations l10n, Rule rule) {
    if (rule.action != RuleAction.allow) return null;
    return switch (rule) {
      Rule(method: 'sign_event', kind: null, content: null)
          when rule.tags.isEmpty =>
        l10n.ruleAllowsAnyEvent,
      Rule(method: 'nip04_decrypt' || 'nip44_decrypt', pubkey: null) =>
        l10n.ruleAllowsAnyMessage,
      _ => null,
    };
  }

  /// What [rule] matches, condition by condition, such as `Allowed without
  /// asking: Reaction (kind 7), any tags, any content.` Null for a method
  /// without conditions.
  Widget? _summary(BuildContext context, Rule rule) {
    final l10n = AppLocalizations.of(context)!;
    Widget summary(List<String> conditions) {
      final list = conditions.join(l10n.ruleConditionSeparator);
      return Text(switch (rule.action) {
        RuleAction.allow => l10n.ruleSummaryAllow(list),
        RuleAction.reject => l10n.ruleSummaryReject(list),
        RuleAction.ask => l10n.ruleSummaryAsk(list),
      });
    }

    switch (rule) {
      case Rule(method: 'sign_event'):
        return summary([
          if (rule.kind case final kind?)
            describeKind(context, kind)
          else
            l10n.ruleAnyKind,
          if (rule.tags.isEmpty)
            l10n.ruleAnyTags
          else
            l10n.ruleSomeTags(rule.tags.length),
          if (rule.content == null)
            l10n.ruleAnyContent
          else
            l10n.ruleThisContent,
        ]);
      case Rule(
        method: 'nip04_encrypt' ||
            'nip04_decrypt' ||
            'nip44_encrypt' ||
            'nip44_decrypt',
      ):
        final pubkey = rule.pubkey;
        final encrypts = isEncryption(rule.method);
        if (pubkey == null) {
          return summary([
            encrypts ? l10n.ruleAnyRecipient : l10n.ruleAnyPubkey,
          ]);
        }
        if (pubkey == widget.app?.userPubkey) {
          return summary([
            encrypts
                ? l10n.ruleYourselfAsRecipient
                : l10n.ruleYourselfAsOtherParty,
          ]);
        }
        return ProfileBuilder(
          pubkey: pubkey,
          builder: (context, profile) {
            final name = profile?.name ?? shortNpub(pubkey);
            return summary([
              encrypts ? l10n.ruleOneRecipient(name) : l10n.ruleOnePubkey(name),
            ]);
          },
        );
      default:
        return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final rule = widget.rule;
    final kind = rule.kind;
    final content = rule.content;
    final pubkey = rule.pubkey;
    final edited = _edited;
    final warning = _warning(l10n, edited);
    final endSummary = _endSummary(context, edited);
    final fullscreen = !isWideLayout(context);
    final actionColor = actionColors(theme.colorScheme, _action);

    final margin = fullscreen ? 16.0 : 24.0;
    final padding = EdgeInsets.symmetric(horizontal: margin);
    // The checkbox sits 11 pixels inside its tap target: this lines it up
    // with the margin.
    final conditionPadding = EdgeInsetsDirectional.only(
      start: margin,
      end: margin - 11,
    );
    // a follow list has hundreds of tags to leave out at once
    final groupsTags = rule.tags.length > 5;
    final tagPadding = groupsTags
        ? conditionPadding.copyWith(start: margin + 16)
        : conditionPadding;

    final title = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(widget.isNew ? l10n.newRule : l10n.editRule),
        SizedBox(height: 4),
        Text(
          l10n.ruleSubject(
            translatePermission(context, rule.method),
            widget.app?.name ?? l10n.unnamedApp,
          ),
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );

    final fields = [
      Padding(
        padding: padding,
        child: SegmentedButton<RuleAction>(
          segments: [
            ButtonSegment(value: RuleAction.allow, label: Text(l10n.allow)),
            ButtonSegment(value: RuleAction.reject, label: Text(l10n.reject)),
            ButtonSegment(value: RuleAction.ask, label: Text(l10n.ruleAsk)),
          ],
          selected: {_action},
          // the check mark wraps the labels on a 360dp wide phone
          showSelectedIcon: false,
          onSelectionChanged: (selected) =>
              setState(() => _action = selected.single),
          style: SegmentedButton.styleFrom(
            selectedBackgroundColor: actionColor.color,
            selectedForegroundColor: actionColor.onColor,
          ),
        ),
      ),
      if (RuleDetails.hasDetails(rule) || kind != null) ...[
        SizedBox(height: 16),
        Padding(
          padding: padding,
          child: Semantics(
            header: true,
            child: Text(l10n.ruleConditions, style: theme.textTheme.titleSmall),
          ),
        ),
      ],
      if (kind != null)
        CheckboxListTile(
          contentPadding: conditionPadding,
          value: _keepsKind,
          onChanged: (value) => setState(() => _keepsKind = value!),
          title: Text(l10n.ruleKind),
          subtitle: Text(describeKind(context, kind)),
        ),
      if (groupsTags)
        CheckboxListTile(
          contentPadding: conditionPadding,
          tristate: true,
          value: _keptTags.every((kept) => kept)
              ? true
              : _keptTags.any((kept) => kept)
              ? null
              : false,
          onChanged: (_) => setState(() {
            final keepsAll = !_keptTags.every((kept) => kept);
            _keptTags.fillRange(0, _keptTags.length, keepsAll);
          }),
          title: Text(l10n.tags),
          subtitle: Text(
            l10n.ruleTagsKept(
              _keptTags.where((kept) => kept).length,
              _keptTags.length,
            ),
          ),
        ),
      for (final (i, tag) in rule.tags.indexed)
        CheckboxListTile(
          contentPadding: tagPadding,
          value: _keptTags[i],
          onChanged: (value) => setState(() => _keptTags[i] = value!),
          title: Text(l10n.ruleTag(tag.first)),
          // whole, as the user decides on it, but a zap receipt's description holds a JSON event
          subtitle: TagValues(tag: tag, maxLines: 6),
        ),
      if (content != null)
        CheckboxListTile(
          contentPadding: conditionPadding,
          value: _keepsContent,
          onChanged: (value) => setState(() => _keepsContent = value!),
          title: Text(l10n.content),
          subtitle: Text(
            content.isEmpty ? l10n.ruleEmptyContent : content,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      if (pubkey != null)
        CheckboxListTile(
          contentPadding: conditionPadding,
          value: _keepsPubkey,
          onChanged: (value) => setState(() => _keepsPubkey = value!),
          title: Text(otherPartyLabel(l10n, rule.method)),
          subtitle: OtherPartyName(
            pubkey: pubkey,
            userPubkey: widget.app?.userPubkey,
          ),
        ),
      SizedBox(height: 16),
      Padding(
        padding: padding,
        child: Semantics(
          header: true,
          child: Text(l10n.ruleDuration, style: theme.textTheme.titleSmall),
        ),
      ),
      SizedBox(height: 8),
      Padding(
        padding: padding,
        child: DropdownMenu<_End>(
          initialSelection: _end,
          expandedInsets: EdgeInsets.zero,
          requestFocusOnTap: false,
          onSelected: (end) {
            if (end != null) setState(() => _end = end);
          },
          dropdownMenuEntries: [
            DropdownMenuEntry(
              value: (duration: null, keepsEnd: false),
              label: l10n.rulePermanent,
            ),
            for (final duration in _durations)
              DropdownMenuEntry(
                value: (duration: duration, keepsEnd: false),
                label: describeDuration(l10n, duration),
              ),
            if (rule.expiresAt case final end?)
              DropdownMenuEntry(
                value: (duration: null, keepsEnd: true),
                label: l10n.ruleUntil(formatRuleEnd(context, end)),
              ),
          ],
        ),
      ),
      if (_action == RuleAction.allow) ...[
        SizedBox(height: 16),
        Padding(
          padding: padding,
          child: Semantics(
            header: true,
            child: Text(l10n.ruleLimit, style: theme.textTheme.titleSmall),
          ),
        ),
        CheckboxListTile(
          contentPadding: conditionPadding,
          value: _limits,
          onChanged: (value) => setState(() => _limits = value!),
          title: Text(l10n.ruleQuota),
          subtitle: Text(l10n.ruleQuotaHint),
        ),
        if (_limits)
          Padding(
            padding: padding.copyWith(top: 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 12,
              children: [
                Expanded(
                  child: TextField(
                    controller: _count,
                    keyboardType: TextInputType.number,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(6),
                    ],
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      labelText: l10n.ruleQuotaCount,
                      errorText: _quotaCount == null
                          ? l10n.ruleQuotaInvalid
                          : null,
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                Expanded(
                  child: DropdownMenu<QuotaPeriod>(
                    initialSelection: _period,
                    label: Text(l10n.ruleQuotaPeriod),
                    expandedInsets: EdgeInsets.zero,
                    requestFocusOnTap: false,
                    onSelected: (period) {
                      if (period != null) setState(() => _period = period);
                    },
                    dropdownMenuEntries: [
                      for (final period in QuotaPeriod.values)
                        DropdownMenuEntry(
                          value: period,
                          label: l10n.quotaPeriod(period.name),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
      SizedBox(height: 16),
      Padding(
        padding: padding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            ?_summary(context, edited),
            if (endSummary != null) Text(endSummary),
            if (edited.quota case final quota?)
              Text(l10n.ruleQuotaSummary(quota.count, quota.period.name)),
            // an ask rule leaves the pending requests to the user
            if (widget.app case final app? when _action != RuleAction.ask)
              _AnsweredRequests(
                app: app,
                rule: edited,
                replacing: widget.isNew ? null : rule,
              ),
            if (warning != null)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 8,
                children: [
                  Icon(
                    Icons.warning_amber,
                    size: 18,
                    color: theme.colorScheme.error,
                  ),
                  Expanded(
                    child: Text(
                      warning,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.error,
                      ),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    ];

    final confirm = _canConfirm ? () => Navigator.pop(context, _edited) : null;
    final confirmLabel = Text(widget.isNew ? l10n.create : l10n.save);

    if (fullscreen) {
      return Dialog.fullscreen(
        child: Scaffold(
          appBar: AppBar(
            leading: CloseButton(),
            title: title,
            actions: [TextButton(onPressed: confirm, child: confirmLabel)],
            // lines the label up with the margin
            actionsPadding: EdgeInsetsDirectional.only(end: 4),
          ),
          body: ListView(
            padding: EdgeInsets.only(
              top: 16,
              bottom: 24 + MediaQuery.paddingOf(context).bottom,
            ),
            children: fields,
          ),
        ),
      );
    }

    return SafeArea(
      child: AlertDialog(
        title: title,
        scrollable: true,
        // the conditions span the whole width, like a list in a dialog
        contentPadding: EdgeInsets.only(top: 16, bottom: 24),
        content: SizedBox(
          width: 488,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: fields,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(l10n.cancel),
          ),
          FilledButton(onPressed: confirm, child: confirmLabel),
        ],
      ),
    );
  }
}

/// Says how many pending requests [rule] would answer, see
/// [Repository.countAnswerable], as the user edits it and requests come.
class _AnsweredRequests extends StatefulWidget {
  final App app;
  final Rule rule;
  final Rule? replacing;

  const _AnsweredRequests({
    required this.app,
    required this.rule,
    required this.replacing,
  });

  @override
  State<_AnsweredRequests> createState() => _AnsweredRequestsState();
}

class _AnsweredRequestsState extends State<_AnsweredRequests> {
  late final Repository _repository;
  int? _count;
  var _isCounting = false;
  var _isOutdated = false;

  @override
  void initState() {
    super.initState();
    _repository = Repository.of(context);
    _repository.requestLog.addListener(_recount);
    _recount();
  }

  @override
  void didUpdateWidget(_AnsweredRequests oldWidget) {
    super.didUpdateWidget(oldWidget);
    _recount();
  }

  @override
  void dispose() {
    _repository.requestLog.removeListener(_recount);
    super.dispose();
  }

  /// Counts once more after the current count, however many requests came
  /// during it.
  Future<void> _recount() async {
    _isOutdated = true;
    if (_isCounting) return;
    _isCounting = true;
    while (_isOutdated && mounted) {
      _isOutdated = false;
      final count = await _repository.countAnswerable(
        widget.app,
        widget.rule,
        replacing: widget.replacing,
      );
      if (mounted) setState(() => _count = count);
    }
    _isCounting = false;
  }

  @override
  Widget build(BuildContext context) => switch (_count) {
    final count? => Text(
      AppLocalizations.of(context)!.ruleAnswersPending(count),
    ),
    null => const SizedBox.shrink(),
  };
}
