import 'dart:convert';

import 'package:dostr_fetchers/dostr_fetchers.dart';
import 'package:dostr_nip19/dostr_nip19.dart';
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
import 'package:peridot/screens/request/widgets/event_changes_view.dart';
import 'package:peridot/screens/request/widgets/warning_banner_view.dart';
import 'package:peridot/routes/app_routes.dart';
import 'package:peridot/utils/describe_rule.dart';
import 'package:peridot/utils/event_changes.dart';
import 'package:peridot/utils/proof_of_work.dart';
import 'package:peridot/utils/toast_utils.dart';
import 'package:peridot/utils/translate_permission.dart';
import 'package:peridot/widgets/responsive_list_view.dart'
    show responsiveHorizontalPadding;
import 'package:peridot/widgets/details_table.dart';
import 'package:peridot/widgets/folded_area.dart';
import 'package:peridot/widgets/not_found_page.dart';
import 'package:peridot/widgets/page_section.dart';
import 'package:peridot/widgets/request_date.dart';
import 'package:peridot/widgets/rule_details.dart';
import 'package:peridot/widgets/status_chip.dart';
import 'package:peridot/controllers/repository.dart';

class RequestPage extends StatefulWidget {
  final String requestKey;

  /// Called once the user answered, in place of going back. The page then
  /// leads nowhere else.
  final VoidCallback? onAnswered;

  const RequestPage({super.key, required this.requestKey, this.onAnswered});

  @override
  State<RequestPage> createState() => _RequestPageState();
}

class _RequestPageState extends State<RequestPage> {
  late final c = RequestController(
    Repository.of(context),
    widget.requestKey,
    onAnswered: widget.onAnswered,
  );

  // the settings of the app, such as App.removeClientTag, change what it shows
  late final listenable = Listenable.merge([c, c.repository]);

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return ListenableBuilder(
      listenable: listenable,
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
        final hasActions = app != null && (c.canAllow || c.canCreateRule);
        final kindWarning = switch (c.eventKind) {
          5 => (l10n.deletionWarning, l10n.deletionWarningMessage),
          62 => (l10n.vanishWarning, l10n.vanishWarningMessage),
          28936 => (l10n.leaveRelayWarning, l10n.leaveRelayWarningMessage),
          // NIP-C1
          30509 when c.eventTags.any((tag) => tag.first == 'revoked') => (
            l10n.proofRevocationWarning,
            l10n.proofRevocationWarningMessage,
          ),
          _ => null,
        };
        return Scaffold(
          appBar: AppBar(
            title: app == null || widget.onAnswered != null
                ? Text(
                    app == null ? l10n.deletedApp : app.name ?? l10n.unnamedApp,
                    overflow: TextOverflow.ellipsis,
                  )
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
                            Icon(Icons.chevron_right, size: 20),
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
                        if (request.origin case Nip46Origin(useNip44: false))
                          Padding(
                            padding: const EdgeInsets.only(bottom: 16),
                            child: WarningBannerView(
                              title: l10n.deprecatedEncryptionWarning,
                              subtitle: l10n.deprecatedEncryptionWarningMessage,
                            ),
                          ),
                        if (request.origin case Nip46Origin(:final bunkerPubkey)
                            when bunkerPubkey == app?.userPubkey)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 16),
                            child: WarningBannerView(
                              title: l10n.metadataLeakWarning,
                              subtitle: l10n.metadataLeakWarningMessage,
                            ),
                          ),
                        if (kindWarning case (final title, final message))
                          Padding(
                            padding: const EdgeInsets.only(bottom: 16),
                            child: WarningBannerView(
                              title: title,
                              subtitle: message,
                            ),
                          ),
                        if (c.reachedQuota case final quota?)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 16),
                            child: WarningBannerView(
                              title: l10n.quotaReachedTitle,
                              subtitle: l10n.quotaReachedMessage(
                                quota.count,
                                quota.period.name,
                              ),
                            ),
                          ),
                        _Summary(controller: c),
                        if (c.eventKind == 62) _VanishRelays(controller: c),
                        if (c.event != null)
                          _EventView(controller: c)
                        else if (c.otherParty != null)
                          _CipherTextView(controller: c)
                        else if (request.params.isNotEmpty)
                          PageSection(
                            title: l10n.params,
                            child: ValuesTable(
                              rows: [
                                for (final param in request.params)
                                  ValuesRow(null, [param]),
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

/// What the request asks, when it came, for which account and with whom.
class _Summary extends StatelessWidget {
  final RequestController controller;

  const _Summary({required this.controller});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final request = controller.request!;
    final method = request.originalRequest.command.method;
    final app = controller.app;
    final otherParty = controller.otherParty;
    final secondaryColor = theme.colorScheme.onSurfaceVariant;
    final description = _description(
      context,
      theme.textTheme.bodyLarge?.copyWith(color: secondaryColor),
    );

    final dateStyle = theme.textTheme.bodyMedium?.copyWith(
      color: secondaryColor,
    );

    return ExpiryBuilder.single(
      request: request,
      builder: (context, expired) => Column(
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
              if (!controller.isRequestPending || expired)
                StatusChip(status: request.status, expired: expired),
            ],
          ),
          if (description != null) ...[SizedBox(height: 4), description],
          SizedBox(height: 8),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: ReceivedDate(date: request.date, style: dateStyle),
          ),
          if (expired && app != null)
            Text(
              l10n.requestExpiredMessage(app.name ?? l10n.unnamedApp),
              style: dateStyle,
            ),
          if (app != null) ...[
            SizedBox(height: 16),
            BorderAreaView(
              child: Column(
                children: [
                  _PartyTile(pubkey: app.userPubkey, role: l10n.account),
                  // the description already says when it is the account itself
                  if (otherParty != null && otherParty != app.userPubkey)
                    _PartyTile(
                      pubkey: otherParty,
                      role: otherPartyLabel(l10n, method),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// Such as `Nmail wants to encrypt this text so only you can read it`, or
  /// else what the permission the request needs lets an app do.
  Widget? _description(BuildContext context, TextStyle? style) {
    final l10n = AppLocalizations.of(context)!;
    final app = controller.app;
    final otherParty = controller.otherParty;
    if (app != null && otherParty != null) {
      final appName = app.name ?? l10n.unnamedApp;
      final encrypts = controller.encrypts;
      if (otherParty == app.userPubkey) {
        return Text(
          encrypts
              ? l10n.requestEncryptForYourself(appName)
              : l10n.requestDecryptForYourself(appName),
          style: style,
        );
      }
      return ProfileBuilder(
        pubkey: otherParty,
        builder: (context, profile) {
          final name = profile?.name ?? shortNpub(otherParty);
          return Text(
            encrypts
                ? l10n.requestEncryptFor(appName, name)
                : l10n.requestDecryptWith(appName, name),
            style: style,
          );
        },
      );
    }

    final kind = controller.eventKind;
    final details = kind != null
        ? describeKind(context, kind)
        : describePermission(
            context,
            controller.request!.originalRequest.command.method,
          );
    return details == null ? null : Text(details, style: style);
  }
}

/// Someone a request involves, such as the account that signs.
class _PartyTile extends StatelessWidget {
  final String pubkey;
  final String role;

  const _PartyTile({required this.pubkey, required this.role});

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: ProfilePicture(pubkey: pubkey),
      title: ProfileName(pubkey: pubkey),
      subtitle: Text(
        Npub(pubkey).encode(),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: Text(role),
    );
  }
}

/// The text of an encryption, or the text a decryption gives the app.
class _CipherTextView extends StatelessWidget {
  final RequestController controller;

  const _CipherTextView({required this.controller});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final text = controller.cipherText;

    if (controller.encrypts) {
      if (!controller.canAllow) {
        return PageSection(
          title: l10n.textToEncrypt,
          child: Text(
            l10n.textNotKept,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        );
      }
      if (text.isEmpty) return const SizedBox.shrink();
      return _TextSection(title: l10n.textToEncrypt, text: text);
    }
    if (controller.cannotDecrypt) {
      return PageSection(
        title: l10n.decryptedText,
        child: Box(
          child: Text(
            l10n.cannotDecryptText,
            style: theme.textTheme.bodyLarge?.copyWith(
              color: theme.colorScheme.error,
            ),
          ),
        ),
      );
    }
    if (controller.plainText case final plainText?) {
      return _TextSection(title: l10n.decryptedText, text: plainText);
    }
    return PageSection(
      title: l10n.encryptedText,
      // Unreadable anyway: the raw data has it whole.
      child: Box(
        child: Text(
          text,
          style: monospace,
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    );
  }
}

/// A text an app encrypts or reads, as is, and when it is JSON as rows too,
/// such as the private tags of a NIP-51 list.
class _TextSection extends StatelessWidget {
  final String title;
  final String text;

  const _TextSection({required this.title, required this.text});

  @override
  Widget build(BuildContext context) {
    final json = _decodeJson(text);
    final (rows, valueStyle) = switch ((json, decodeJsonTags(text))) {
      (final Map fields, _) when fields.isNotEmpty => (
        _fieldRows(fields),
        null,
      ),
      (_, final tags?) when tags.isNotEmpty => (_tagRows(tags), monospace),
      _ => (null, null),
    };

    return PageSection(
      title: title,
      action: json == null ? null : const _JsonBadge(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          if (rows != null) ValuesTable(rows: rows, valueStyle: valueStyle),
          Box(
            child: SelectableText(
              text,
              style: json == null
                  ? Theme.of(context).textTheme.bodyLarge
                  : monospace,
            ),
          ),
        ],
      ),
    );
  }
}

class _JsonBadge extends StatelessWidget {
  const _JsonBadge();

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border.all(color: colorScheme.outline),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        child: Text(
          'JSON',
          style: monospace.copyWith(
            fontSize: 12,
            color: colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

/// A JSON object or array, or null for any other text.
Object? _decodeJson(String text) {
  final start = text.trimLeft();
  if (!start.startsWith('{') && !start.startsWith('[')) return null;
  try {
    return jsonDecode(text);
  } on FormatException {
    return null;
  }
}

List<ValuesRow> _fieldRows(Map fields) => [
  for (final MapEntry(:key, :value) in fields.entries)
    ValuesRow('$key', [fieldText(value)]),
];

List<ValuesRow> _tagRows(List<List<String>> tags) => [
  for (final tag in tags) ValuesRow(tag.first, tag.sublist(1)),
];

/// The relays a request to vanish erases the account from (NIP-62).
class _VanishRelays extends StatelessWidget {
  final RequestController controller;

  const _VanishRelays({required this.controller});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final relays = [
      for (final tag in controller.eventTags)
        if (tag case ['relay', final relay, ...])
          relay == 'ALL_RELAYS' ? l10n.allRelays : relay,
    ];
    if (relays.isEmpty) return const SizedBox.shrink();

    return PageSection(
      title: l10n.relays,
      child: ValuesTable(
        rows: [ValuesRow(null, relays)],
        valueStyle: Theme.of(context).textTheme.bodyLarge,
      ),
    );
  }
}

/// The content and the tags of the event to sign, and what they change in
/// the version a replaceable event replaces.
class _EventView extends StatelessWidget {
  final RequestController controller;

  const _EventView({required this.controller});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    if (!controller.comparesWithCurrent) {
      return _EventContents(controller: controller);
    }
    return switch ((controller.currentLookup, controller.currentVersion)) {
      (null, _) => const Padding(
        padding: EdgeInsets.symmetric(vertical: 24),
        child: Center(child: CircularProgressIndicator()),
      ),
      (final lookup, final current?) => _EventChanges(
        controller: controller,
        current: current,
        description: switch ((lookup, controller.isRequestPending)) {
          (EventNotFound(), true) => l10n.noCurrentVersion,
          (EventNotFound(), false) => l10n.noReplacedVersion,
          (_, true) => l10n.comparedWithCurrentVersion,
          (_, false) => l10n.comparedWithReplacedVersion,
        },
      ),
      _ => _EventContents(
        controller: controller,
        description: l10n.currentVersionNotLoaded,
      ),
    };
  }
}

/// The content and the tags of the event to sign, as they are.
class _EventContents extends StatelessWidget {
  final RequestController controller;
  final String? description;

  const _EventContents({required this.controller, this.description});

  @override
  Widget build(BuildContext context) {
    final content = controller.plainContent ?? controller.eventContent;
    final tags = [
      for (final tag in controller.eventTags)
        // _VanishRelays shows them
        if (!(controller.eventKind == 62 && tag.first == 'relay')) tag,
    ];

    return _EventSections(
      description: description,
      isContentDecrypted: controller.plainContent != null,
      content: content.isEmpty
          ? null
          : switch ((_decodeJson(content), decodeJsonTags(content))) {
              (final Map fields, _) when fields.isNotEmpty => ValuesTable(
                rows: _fieldRows(fields),
              ),
              (_, final tags?) when tags.isNotEmpty => ValuesTable(
                rows: _tagRows(tags),
                valueStyle: monospace,
              ),
              _ => Box(
                child: SelectableText(
                  content,
                  style: Theme.of(context).textTheme.bodyLarge,
                ),
              ),
            },
      tags: tags.isEmpty
          ? null
          : _TagsWithClientTagSwitch(
              controller: controller,
              child: ValuesTable(
                rows: [
                  for (final tag in tags)
                    if (controller.removesClientTag && isClientTag(tag))
                      ValuesRow(
                        tag.first,
                        tag.sublist(1),
                        isStruck: true,
                        note: AppLocalizations.of(context)!.clientTagRemoved,
                      )
                    else
                      ValuesRow(
                        tag.first,
                        tag.sublist(1),
                        note: tagNote(AppLocalizations.of(context)!, tag),
                      ),
                ],
                valueStyle: monospace,
              ),
            ),
    );
  }
}

/// What the content and the tags of the event to sign change in [current],
/// the version it replaces, under a warning when relays keep [current].
class _EventChanges extends StatelessWidget {
  final RequestController controller;
  final ({String content, List<List<String>> tags}) current;
  final String description;

  const _EventChanges({
    required this.controller,
    required this.current,
    required this.description,
  });

  @override
  Widget build(BuildContext context) {
    final (before, content, isDecrypted) = switch ((
      controller.currentPlainContent,
      controller.plainContent,
    )) {
      (final before?, final after?) => (before, after, true),
      _ => (current.content, controller.eventContent, false),
    };
    final tags = controller.eventTags;
    final keptVersionDate = controller.keptVersionDate;

    final sections = _EventSections(
      description: description,
      isContentDecrypted: isDecrypted,
      content: content.isEmpty && before.isEmpty
          ? null
          : ContentChangesView(before: before, after: content),
      tags: tags.isEmpty && current.tags.isEmpty
          ? null
          : _TagsWithClientTagSwitch(
              controller: controller,
              child: TagChangesView(
                changes: tagChanges(current.tags, tags),
                isFollowList: controller.eventKind == 3,
                removesClientTag: controller.removesClientTag,
              ),
            ),
    );
    if (keptVersionDate == null) return sections;

    final l10n = AppLocalizations.of(context)!;
    final dateFormat = DateFormat.yMMMMd(l10n.localeName).add_Hms();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 24),
          child: WarningBannerView(
            title: l10n.outdatedEventWarning,
            subtitle: l10n.outdatedEventWarningMessage(
              dateFormat.format(keptVersionDate),
            ),
          ),
        ),
        sections,
      ],
    );
  }
}

/// The content and the tags sections, [description] under the first one.
class _EventSections extends StatelessWidget {
  final Widget? content;
  final Widget? tags;
  final String? description;

  /// [content] shows the content decrypted, see
  /// [RequestController.plainContent].
  final bool isContentDecrypted;

  const _EventSections({
    this.content,
    this.tags,
    this.description,
    this.isContentDecrypted = false,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final content = this.content;
    final tags = this.tags;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (content != null)
          PageSection(
            title: isContentDecrypted ? l10n.decryptedContent : l10n.content,
            description: description,
            child: content,
          ),
        if (tags != null)
          PageSection(
            title: l10n.tags,
            description: content == null ? description : null,
            child: tags,
          ),
      ],
    );
  }
}

/// [child], the tags, then the switch that removes the client tag while the
/// request waits.
class _TagsWithClientTagSwitch extends StatelessWidget {
  final RequestController controller;
  final Widget child;

  const _TagsWithClientTagSwitch({
    required this.controller,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final app = controller.app;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        child,
        if (controller.canChangeClientTag && app != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: SwitchListTile(
              shape: borderAreaTileShape,
              title: Text(l10n.removeClientTag),
              subtitle: Text(
                l10n.removeClientTagForApp(app.name ?? l10n.unnamedApp),
              ),
              value: app.removeClientTag,
              onChanged: controller.removeClientTagChange,
            ),
          ),
      ],
    );
  }
}

/// When the request was answered and who answered it, and when and under
/// which id the event is signed.
class _Details extends StatelessWidget {
  final RequestController controller;

  const _Details({required this.controller});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dateFormat = DateFormat.yMMMMd(l10n.localeName).add_Hms();
    final request = controller.request!;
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

    final rows = [
      // an automatic answer comes in the same second
      if (answeredAt != null && answeredAt != dateFormat.format(request.date))
        (l10n.answeredAt, Text(answeredAt)),
      if (decision != null)
        (
          l10n.answeredBy,
          _DecisionView(
            decision: decision,
            userPubkey: controller.app?.userPubkey,
          ),
        ),
      if (request.error case final error?)
        (
          l10n.requestError,
          SelectableText(
            error,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ),
      if (createdAt != null)
        (
          l10n.createdAt,
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(dateFormat.format(createdAt)),
              if (controller.eventDateGap case final gap?)
                Text(
                  gap.isNegative
                      ? l10n.eventDatedBeforeRequest
                      : l10n.eventDatedAfterRequest,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
            ],
          ),
        ),
      if (id != null)
        (
          l10n.eventId,
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _EventId(controller: controller, id: id),
              if (nonce != null)
                _ProofOfWork(bits: leadingZeroBits(id), target: target),
            ],
          ),
        ),
    ];
    if (rows.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(top: 24),
      child: BorderAreaView(
        padding: const EdgeInsets.all(16),
        child: DetailsTable(rows: rows),
      ),
    );
  }
}

class _DecisionView extends StatelessWidget {
  final RequestDecision decision;
  final String? userPubkey;

  const _DecisionView({required this.decision, required this.userPubkey});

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
          RuleDetails(rule: rule, userPubkey: userPubkey),
      ],
    );
  }
}

/// The id of the event, cut in the middle, whole in its tooltip and when
/// copied.
class _EventId extends StatelessWidget {
  final RequestController controller;
  final String id;

  const _EventId({required this.controller, required this.id});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Row(
      children: [
        Flexible(
          child: Tooltip(
            message: id,
            child: Text(
              '${id.substring(0, 8)}...${id.substring(id.length - 8)}',
              style: monospace,
            ),
          ),
        ),
        SizedBox(width: 4),
        IconButton(
          visualDensity: VisualDensity.compact,
          iconSize: 18,
          tooltip: l10n.copyEventId,
          onPressed: () {
            controller.copyEventId();
            announce(l10n.copied, context);
          },
          icon: Icon(controller.isIdCopied ? Icons.check : Icons.copy),
        ),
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
