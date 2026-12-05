import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:peridot/widgets/border_area_view.dart';
import 'package:peridot/widgets/profile.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:intl/intl.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/screens/request/widgets/actions_buttons_view.dart';
import 'package:peridot/screens/request/widgets/code_lines.dart';
import 'package:peridot/screens/request/request_controller.dart';
import 'package:peridot/screens/request/widgets/values_table.dart';
import 'package:peridot/screens/request/widgets/kind_3_widget.dart';
import 'package:peridot/screens/request/widgets/warning_banner_view.dart';
import 'package:peridot/routes/app_routes.dart';
import 'package:peridot/utils/describe_rule.dart';
import 'package:peridot/utils/proof_of_work.dart';
import 'package:peridot/utils/toast_utils.dart';
import 'package:peridot/utils/translate_permission.dart';
import 'package:peridot/widgets/responsive_list_view.dart'
    show responsiveHorizontalPadding;
import 'package:peridot/widgets/details_table.dart';
import 'package:peridot/widgets/folded_area.dart';
import 'package:peridot/widgets/not_found_page.dart';
import 'package:peridot/widgets/page_section.dart';
import 'package:peridot/widgets/rule_details.dart';
import 'package:peridot/widgets/status_chip.dart';
import 'package:peridot/controllers/repository.dart';

class RequestPage extends StatefulWidget {
  final String requestKey;

  const RequestPage({super.key, required this.requestKey});

  @override
  State<RequestPage> createState() => _RequestPageState();
}

class _RequestPageState extends State<RequestPage> {
  late final c = RequestController(Repository.of(context), widget.requestKey);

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
        if (c.request == null) {
          return NotFoundPage(
            title: l10n.requestNotFound,
            message: l10n.requestNotFoundMessage,
          );
        }

        final app = c.app;
        final request = c.request!.originalRequest;
        // The bunker ignores the requests of a deleted app.
        final hasActions =
            app != null && (!c.isRequestProcessed || c.canCreateRule);
        return Scaffold(
          appBar: AppBar(
            title: app == null
                ? Text(l10n.deletedApp, overflow: TextOverflow.ellipsis)
                : Tooltip(
                    message: l10n.manageApplication,
                    child: Semantics(
                      button: true,
                      child: InkWell(
                        onTap: () => _navigateToApp(context, app),
                        borderRadius: BorderRadius.circular(8),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Text(
                                app.name ?? l10n.unnamedApp,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            SizedBox(width: 4),
                            Icon(Icons.open_in_new, size: 16),
                          ],
                        ),
                      ),
                    ),
                  ),
            actions: [
              if (!c.isRequestPending || app == null)
                IconButton(
                  tooltip: l10n.delete,
                  onPressed: () => c.deleteRequest(context),
                  icon: Icon(Icons.delete_outline),
                ),
              SizedBox(width: 12),
            ],
          ),
          body: LayoutBuilder(
            builder: (context, constraints) {
              final padding = EdgeInsets.symmetric(
                horizontal:
                    12 + responsiveHorizontalPadding(constraints.maxWidth),
              );
              return Column(
                children: [
                  Expanded(
                    child: ListView(
                      padding: padding.copyWith(
                        top: 8,
                        bottom: hasActions
                            ? 24
                            : 24 + MediaQuery.paddingOf(context).bottom,
                      ),
                      children: [
                        if (!request.useNip44)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 16),
                            child: WarningBannerView(
                              title: l10n.deprecatedEncryptionWarning,
                              subtitle: l10n.deprecatedEncryptionWarningMessage,
                            ),
                          ),
                        if (request.bunkerPubkey == app?.userPubkey)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 16),
                            child: WarningBannerView(
                              title: l10n.metadataLeakWarning,
                              subtitle: l10n.metadataLeakWarningMessage,
                            ),
                          ),
                        _Summary(controller: c),
                        if (app != null && c.eventKind == 3)
                          Kind3Widget(
                            eventJson: request.params.first,
                            userPubkey: app.userPubkey,
                          ),
                        if (c.event != null)
                          _EventView(controller: c)
                        else if (request.params.isNotEmpty)
                          PageSection(
                            title: l10n.params,
                            child: ValuesTable(
                              rows: [
                                for (final param in request.params)
                                  (null, [param]),
                              ],
                              valueStyle: monospace,
                            ),
                          ),
                        _Details(controller: c),
                        if (c.rawLines != null) _RawData(controller: c),
                      ],
                    ),
                  ),
                  if (hasActions)
                    DecoratedBox(
                      decoration: BoxDecoration(
                        border: Border(
                          top: BorderSide(
                            color: Theme.of(context).dividerColor,
                          ),
                        ),
                      ),
                      child: SafeArea(
                        top: false,
                        child: Padding(
                          padding: padding.copyWith(top: 8, bottom: 12),
                          child: ActionsButtonsView(controller: c),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        );
      },
    );
  }

  void _navigateToApp(BuildContext context, App app) {
    context.go(AppRoutes.manageApp(app.id));
  }
}

/// What the request asks, and for which account.
class _Summary extends StatelessWidget {
  final RequestController controller;

  const _Summary({required this.controller});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final request = controller.request!;
    final method = request.originalRequest.command.method;
    final kind = controller.eventKind;
    final app = controller.app;

    final details = kind != null
        ? describeKind(context, kind)
        : describePermission(context, method);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          spacing: 8,
          children: [
            Expanded(
              child: Text(
                translatePermission(context, method),
                style: theme.textTheme.headlineSmall,
              ),
            ),
            if (!controller.isRequestPending)
              StatusChip(status: request.status),
          ],
        ),
        if (details != null) ...[
          SizedBox(height: 4),
          Text(
            details,
            style: theme.textTheme.bodyLarge?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
        if (app != null) ...[
          SizedBox(height: 16),
          BorderAreaView(
            child: ListTile(
              leading: ProfilePicture(pubkey: app.userPubkey),
              title: ProfileName(pubkey: app.userPubkey),
            ),
          ),
        ],
      ],
    );
  }
}

/// The content and the tags of the event to sign.
class _EventView extends StatelessWidget {
  final RequestController controller;

  const _EventView({required this.controller});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final content = controller.eventContent;
    final contentFields = _decodeObject(content);
    final tags = [
      for (final tag in controller.eventTags)
        // Kind3Widget shows them as the follows added and removed.
        if (controller.eventKind != 3 || tag.first != 'p') tag,
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (content.isNotEmpty)
          PageSection(
            title: l10n.content,
            child: contentFields == null
                ? Box(
                    child: SelectableText(
                      content,
                      style: Theme.of(context).textTheme.bodyLarge,
                    ),
                  )
                : ValuesTable(
                    rows: [
                      for (final MapEntry(:key, :value)
                          in contentFields.entries)
                        ('$key', [value is String ? value : jsonEncode(value)]),
                    ],
                  ),
          ),
        if (tags.isNotEmpty)
          PageSection(
            title: l10n.tags,
            child: ValuesTable(
              rows: [for (final tag in tags) (tag.first, tag.sublist(1))],
              valueStyle: monospace,
            ),
          ),
      ],
    );
  }

  /// The fields of a JSON object content, such as the profile of a kind 0.
  static Map? _decodeObject(String content) {
    if (!content.trimLeft().startsWith('{')) return null;
    try {
      return switch (jsonDecode(content)) {
        final Map fields when fields.isNotEmpty => fields,
        _ => null,
      };
    } on FormatException {
      return null;
    }
  }
}

/// When the request came and was answered, who answered it, and when and
/// under which id the event is signed.
class _Details extends StatelessWidget {
  final RequestController controller;

  const _Details({required this.controller});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dateFormat = DateFormat.yMMMMd(l10n.localeName).add_Hms();
    final request = controller.request!;
    final receivedAt = dateFormat.format(request.date);
    final answeredAt = switch (request.answeredAt) {
      final date? => dateFormat.format(date),
      null => null,
    };
    final decision = request.decision;
    final createdAt = controller.eventCreatedAt;
    final id = controller.eventId;
    final nonce = controller.eventTags
        .where((tag) => tag.first == 'nonce')
        .firstOrNull;
    // NIP-13: ["nonce", <nonce>, <target difficulty>]
    final target = nonce != null && nonce.length > 2
        ? int.tryParse(nonce[2])
        : null;

    return Padding(
      padding: const EdgeInsets.only(top: 24),
      child: BorderAreaView(
        padding: const EdgeInsets.all(16),
        child: DetailsTable(
          rows: [
            (l10n.receivedAt, Text(receivedAt)),
            // an automatic answer comes in the same second
            if (answeredAt != null && answeredAt != receivedAt)
              (l10n.answeredAt, Text(answeredAt)),
            if (decision != null)
              (l10n.answeredBy, _DecisionView(decision: decision)),
            if (createdAt != null)
              (l10n.createdAt, Text(dateFormat.format(createdAt))),
            if (id != null)
              (
                l10n.eventId,
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SelectableText(id, style: monospace),
                    if (nonce != null)
                      _ProofOfWork(bits: leadingZeroBits(id), target: target),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _DecisionView extends StatelessWidget {
  final RequestDecision decision;

  const _DecisionView({required this.decision});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final reason = switch (decision.reason) {
      DecisionReason.user => null,
      DecisionReason.rule => l10n.decisionRule(
        ruleTitle(context, decision.rule!),
      ),
      DecisionReason.permission => l10n.decisionPermission(
        translatePermission(context, decision.permission!),
      ),
      DecisionReason.authorisationMode => l10n.decisionTrustLevel(
        switch (decision.authorisationMode!) {
          AuthorisationMode.alwaysAsk => l10n.alwaysAskPermission,
          AuthorisationMode.allowCommonRequests => l10n.smartMode,
          AuthorisationMode.fullyTrust => l10n.fullyTrust,
        },
      ),
      DecisionReason.noPermissionNeeded => l10n.decisionNoPermissionNeeded,
      DecisionReason.appDisabled => l10n.decisionAppDisabled,
    };
    if (reason == null) return Text(l10n.answeredByYou);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(l10n.appBrandName),
        Text(
          reason,
          style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
        ),
        if (decision.rule case final rule? when RuleDetails.hasDetails(rule))
          RuleDetails(rule: rule),
      ],
    );
  }
}

class _ProofOfWork extends StatelessWidget {
  final int bits;
  final int? target;

  const _ProofOfWork({required this.bits, required this.target});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colorScheme = Theme.of(context).colorScheme;
    final target = this.target;
    final isBelowTarget = target != null && bits < target;
    return Text(
      target == null
          ? l10n.proofOfWork(bits)
          : l10n.proofOfWorkTarget(bits, target),
      style: TextStyle(
        color: isBelowTarget ? colorScheme.error : colorScheme.onSurfaceVariant,
      ),
    );
  }
}

/// The message exactly as the app sent it, folded away.
class _RawData extends StatelessWidget {
  final RequestController controller;

  const _RawData({required this.controller});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final c = controller;
    return Padding(
      padding: const EdgeInsets.only(top: 24),
      child: FoldedArea(
        title: l10n.rawData,
        actions: [
          IconButton(
            tooltip: l10n.copyJson,
            onPressed: () {
              c.copyRaw();
              announce(l10n.copied, context);
            },
            icon: Icon(c.isRawCopied ? Icons.check : Icons.copy),
          ),
        ],
        child: CodeLines(lines: c.rawLines!),
      ),
    );
  }
}
