import 'package:flutter/foundation.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/app_localizations.dart';
import '../../../log_render/log_message.dart';
import '../../../log_render/log_model.dart';
import '../../../log_render/log_tex.dart';
import '../../../log_render/log_viewer_controller.dart';
import '../../../theme/app_tokens.dart';
import '../../../widgets/chat_message_content.dart';
import '../../../widgets/v2_ui.dart';
import '../../extensions/template_preview.dart';
import 'log_avatar.dart';

/// A character's colour, lighter in the dark theme so that it stays readable.
Color _tint(BuildContext context, Color color) =>
    Theme.of(context).brightness == Brightness.dark
    ? Color.lerp(color, Colors.white, 0.35)!
    : color;

/// One line of the Preview: `time <name>：message`, in the character's colour.
class LogPreviewRow extends StatelessWidget {
  const LogPreviewRow({
    super.key,
    required this.log,
    required this.row,
    required this.width,
  });

  final LogViewerController log;
  final LogRow row;

  /// Width of the list.
  final double width;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final options = log.store.options;
    final who = row.who;
    final style = TextStyle(
      fontSize: 13.5,
      height: 1.55,
      color: _tint(context, log.colorOf(who.key)),
    );
    final time = options.contains(LogOption.timeHide)
        ? ''
        : formatLogTime(
            row.item,
            log.offsetMinutes,
            options.contains(LogOption.yearHide)
                ? LogTimeStyle.clock
                : LogTimeStyle.full,
          );
    final account = options.contains(LogOption.userIdHide) || who.account == ''
        ? ''
        : '(${who.account})';
    final lead = [
      if (time.isNotEmpty)
        TextSpan(
          text: '$time ',
          style: TextStyle(
            color: tokens.mutedForeground,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      TextSpan(text: '<${who.name}$account>：'),
    ];
    final body = [
      for (final part in splitLogImages(row.text))
        if (part.text case final text?)
          TextSpan(text: text)
        else
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: _LogImage(log: log, url: part.image, style: style),
          ),
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
      child: options.contains(LogOption.textIndent) && width >= 560
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: width * 0.45),
                  child: Text.rich(TextSpan(children: lead), style: style),
                ),
                Expanded(
                  child: Text.rich(TextSpan(children: body), style: style),
                ),
              ],
            )
          : Text.rich(TextSpan(children: [...lead, ...body]), style: style),
    );
  }
}

/// Messages of one person within this many seconds form a group.
const _groupSeconds = 5 * 60;

enum LogMessageAction { edit, delete }

/// One message of the Chat view, laid out like a group chat with the dice bot
/// on the right.
class LogChatRow extends StatefulWidget {
  const LogChatRow({
    super.key,
    required this.log,
    required this.row,
    required this.before,
    required this.width,
    required this.onAction,
  });

  final LogViewerController log;
  final LogRow row;
  final LogRow? before;
  final double width;
  final void Function(LogMessageAction action, LogItem item) onAction;

  @override
  State<LogChatRow> createState() => _LogChatRowState();
}

class _LogChatRowState extends State<LogChatRow> {
  bool _hover = false;

  Future<void> _openMenu(BuildContext anchor) async {
    final action = await showStudioPopoverMenu<LogMessageAction>(
      context: anchor,
      entries: [
        StudioPopoverItem(
          value: LogMessageAction.edit,
          label: context.tr('log_viewer.edit_message'),
          icon: LucideIcons.pencil,
        ),
        StudioPopoverItem(
          value: LogMessageAction.delete,
          label: context.tr('log_viewer.delete_message'),
          icon: LucideIcons.trash2,
          destructive: true,
        ),
      ],
    );
    if (action != null && mounted) widget.onAction(action, widget.row.item);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final log = widget.log;
    final row = widget.row;
    final before = widget.before;
    final who = row.who;
    final options = log.store.options;
    final color = log.colorOf(who.key);
    final day = formatLogTime(row.item, log.offsetMinutes, LogTimeStyle.date);
    final newDay =
        day.isNotEmpty &&
        (before == null ||
            day !=
                formatLogTime(
                  before.item,
                  log.offsetMinutes,
                  LogTimeStyle.date,
                ));
    final gap = before == null ? -1 : row.item.time - before.item.time;
    final continued =
        !newDay &&
        before?.who.key == who.key &&
        before?.dice == row.dice &&
        gap >= 0 &&
        gap < _groupSeconds;
    final time = options.contains(LogOption.timeHide)
        ? ''
        : formatLogTime(row.item, log.offsetMinutes, LogTimeStyle.clock);
    final quiet = TextStyle(fontSize: 12, color: tokens.mutedForeground);
    final style = TextStyle(
      fontSize: 13.5,
      height: 1.45,
      color: tokens.foreground,
    );
    final touch =
        defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS;

    final heading = Wrap(
      spacing: 8,
      runSpacing: 2,
      alignment: row.dice ? WrapAlignment.end : WrapAlignment.start,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          who.name,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w500,
            color: _tint(context, color),
          ),
        ),
        if (who.role == LogRole.host)
          V2Badge(label: context.tr('log_viewer.role_host')),
        if (!options.contains(LogOption.userIdHide) && who.account.isNotEmpty)
          Text(who.account, style: quiet),
        if (time.isNotEmpty) Text(time, style: quiet),
      ],
    );
    // Pictures stand on their own lines here.
    final parts = [
      for (final part in splitLogImages(row.text))
        if (part.text?.trim() != '') part,
    ];
    final bubble = Flexible(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: row.dice
              ? tokens.primary.withValues(alpha: 0.1)
              : tokens.foreground.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(tokens.r(12)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final part in parts)
              if (part.text case final text?)
                _RichText(parts.length == 1 ? text : text.trim())
              else
                _LogImage(log: log, url: part.image, style: style),
          ],
        ),
      ),
    );
    final menu = SelectionContainer.disabled(
      child: Visibility.maintain(
        visible: touch || _hover,
        child: Builder(
          builder: (anchor) => IconButton(
            tooltip: context.tr('common.more_actions'),
            visualDensity: VisualDensity.compact,
            iconSize: 16,
            color: tokens.mutedForeground,
            onPressed: () => _openMenu(anchor),
            icon: const Icon(LucideIcons.ellipsis),
          ),
        ),
      ),
    );
    final columns = [
      if (continued)
        const SizedBox(width: 36)
      else
        LogAvatar(
          name: who.name,
          account: who.account,
          color: color,
          uploaded: log.store.avatars[who.account],
        ),
      const SizedBox(width: 10),
      ConstrainedBox(
        constraints: BoxConstraints(maxWidth: (widget.width - 78) * 0.88),
        child: Column(
          crossAxisAlignment: row.dice
              ? CrossAxisAlignment.end
              : CrossAxisAlignment.start,
          children: [
            if (!continued) ...[heading, const SizedBox(height: 4)],
            Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: row.dice ? [menu, bubble] : [bubble, menu],
            ),
          ],
        ),
      ),
    ];
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, continued ? 4 : 14, 16, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (newDay)
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: Text(
                  MaterialLocalizations.of(
                    context,
                  ).formatFullDate(logWallClock(row.item, log.offsetMinutes)),
                  textAlign: TextAlign.center,
                  style: quiet,
                ),
              ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: row.dice
                  ? MainAxisAlignment.end
                  : MainAxisAlignment.start,
              children: row.dice ? columns.reversed.toList() : columns,
            ),
          ],
        ),
      ),
    );
  }
}

class _LogImage extends StatelessWidget {
  const _LogImage({required this.log, required this.url, required this.style});

  final LogViewerController log;
  final String? url;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final label = '[${context.tr('log_viewer.image')}]';
    final muted = style.copyWith(color: AppTokens.of(context).mutedForeground);
    final address = url;
    if (address == null) return Text(label, style: muted);
    final source = withLogImageKey(address, log.imageKeys);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: ChatImage(
        key: ValueKey(source),
        source: source,
        label: label,
        style: muted,
      ),
    );
  }
}

/// Markdown and formulas. A formula on its own line is set as a block, others
/// go through Markdown with the text around them.
class _RichText extends StatelessWidget {
  const _RichText(this.text);

  final String text;

  static final _dollar = RegExp(r'(\\.)|\$');

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final parts = <Widget>[];
    var pending = '';
    // Dollars outside formulas are shown as written.
    void plain(int from, int to) => pending += text
        .substring(from, to)
        .replaceAllMapped(_dollar, (match) => match[1] ?? r'\$');
    void flush() {
      if (pending.trim().isNotEmpty) {
        parts.add(
          MarkdownPreview(text: pending.replaceAll(RegExp(r'^\n|\n$'), '')),
        );
      }
      pending = '';
    }

    var last = 0;
    for (final math in findMath(text)) {
      plain(last, math.start);
      final tex = keepWordSpaces(math.tex);
      if (math.display) {
        flush();
        parts.add(
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Math.tex(
              tex,
              settings: const TexParserSettings(maxExpand: 100),
              textStyle: TextStyle(fontSize: 15, color: tokens.foreground),
              onErrorFallback: (_) => Text(
                texToText(math.tex),
                style: TextStyle(fontSize: 13.5, color: tokens.foreground),
              ),
            ),
          ),
        );
      } else {
        pending += '\$$tex\$';
      }
      last = math.end;
    }
    plain(last, text.length);
    flush();
    return parts.length == 1
        ? parts.single
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: parts,
          );
  }
}
