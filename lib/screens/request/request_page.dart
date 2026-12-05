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
import 'package:peridot/utils/nostr_kinds.dart';
import 'package:peridot/utils/proof_of_work.dart';
import 'package:peridot/utils/toast_utils.dart';
import 'package:peridot/utils/translate_permission.dart';
import 'package:peridot/widgets/responsive_list_view.dart'
    show responsiveHorizontalPadding;
import 'package:peridot/widgets/not_found_page.dart';
import 'package:peridot/widgets/status_chip.dart';

class RequestPage extends StatefulWidget {
  final String requestId;

  const RequestPage({super.key, required this.requestId});

  @override
  State<RequestPage> createState() => _RequestPageState();
}

class _RequestPageState extends State<RequestPage> {
  late final c = RequestController(widget.requestId);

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
        final canAnswer = app != null && !c.isRequestProcessed;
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
                      padding: padding.copyWith(top: 8, bottom: 24),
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
                          _Section(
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
                  if (canAnswer)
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
    context.go(AppRoutes.manageApp(app.appPubkey));
  }
}

/// What the request asks, and for which account.
class _Summary extends StatelessWidget {
  final RequestController controller;

  const _Summary({required this.controller});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final request = controller.request!;
    final method = request.originalRequest.command.method;
    final kind = controller.eventKind;
    final app = controller.app;

    final String? details;
    if (kind != null) {
      final description = NostrKinds.getDescription(context, kind);
      details = description == l10n.unknownEventKind(kind)
          ? description
          : l10n.kindWithNumber(description, kind);
    } else {
      details = describePermission(context, method);
    }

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
          _Section(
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
          _Section(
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

/// When the request came, and when and under which id the event is signed.
class _Details extends StatelessWidget {
  final RequestController controller;

  const _Details({required this.controller});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final dateFormat = DateFormat.yMMMMd(l10n.localeName).add_Hms();
    final createdAt = controller.eventCreatedAt;
    final id = controller.eventId;
    final nonce = controller.eventTags
        .where((tag) => tag.first == 'nonce')
        .firstOrNull;
    // NIP-13: ["nonce", <nonce>, <target difficulty>]
    final target = nonce != null && nonce.length > 2
        ? int.tryParse(nonce[2])
        : null;

    TableRow row(String label, Widget value) => TableRow(
      children: [
        Padding(
          padding: const EdgeInsets.only(right: 16, bottom: 12),
          child: Text(
            label,
            style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
          ),
        ),
        Padding(padding: const EdgeInsets.only(bottom: 12), child: value),
      ],
    );

    return Padding(
      padding: const EdgeInsets.only(top: 24),
      child: BorderAreaView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
        child: Table(
          columnWidths: const {0: IntrinsicColumnWidth(), 1: FlexColumnWidth()},
          children: [
            row(
              l10n.receivedAt,
              Text(dateFormat.format(controller.request!.date)),
            ),
            if (createdAt != null)
              row(l10n.createdAt, Text(dateFormat.format(createdAt))),
            if (id != null)
              row(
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

class _Section extends StatelessWidget {
  final String title;
  final Widget child;

  const _Section({required this.title, required this.child});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleMedium),
          SizedBox(height: 8),
          child,
        ],
      ),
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
class _RawData extends StatefulWidget {
  final RequestController controller;

  const _RawData({required this.controller});

  @override
  State<_RawData> createState() => _RawDataState();
}

class _RawDataState extends State<_RawData> {
  bool _isExpanded = false;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final c = widget.controller;
    return Padding(
      padding: const EdgeInsets.only(top: 24),
      child: BorderAreaView(
        padding: EdgeInsets.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              expanded: _isExpanded,
              child: ListTile(
                title: Text(l10n.rawData),
                onTap: () => setState(() => _isExpanded = !_isExpanded),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: l10n.copyJson,
                      onPressed: () {
                        c.copyRaw();
                        announce(l10n.copied, context);
                      },
                      icon: Icon(c.isRawCopied ? Icons.check : Icons.copy),
                    ),
                    AnimatedRotation(
                      turns: _isExpanded ? 0.5 : 0,
                      duration: const Duration(milliseconds: 200),
                      child: Icon(Icons.expand_more),
                    ),
                  ],
                ),
              ),
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 200),
              alignment: Alignment.topCenter,
              child: _isExpanded
                  ? Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                      child: CodeLines(lines: c.rawLines!),
                    )
                  : const SizedBox(width: double.infinity),
            ),
          ],
        ),
      ),
    );
  }
}
