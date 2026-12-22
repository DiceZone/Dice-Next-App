import 'package:flutter_math_fork/flutter_math.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:material_ui/material_ui.dart';

import '../../l10n/app_localizations.dart';
import '../../theme/app_tokens.dart';
import 'template_simulation.dart';

class TemplatePreview extends StatefulWidget {
  const TemplatePreview({super.key, required this.result});
  final TemplateSimulation result;
  @override
  State<TemplatePreview> createState() => _TemplatePreviewState();
}

class _TemplatePreviewState extends State<TemplatePreview> {
  bool payload = false;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final data = widget.result, scenario = data.scenario;
    final unresolved = scenario?['unresolved'];
    final issues = scenario?['issues'];
    final grade = scenario?['grade'];
    final gradeLabel = grade is String && grade.isNotEmpty
        ? ' · ${context.tr('outcome.grades.$grade')}'
        : '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          children: [
            for (final mode in [false, true])
              ChoiceChip(
                label: Text(
                  context.tr(
                    mode
                        ? 'commands.preview_payload'
                        : 'commands.preview_display',
                  ),
                ),
                selected: payload == mode,
                onSelected: (_) => setState(() => payload = mode),
              ),
          ],
        ),
        if (payload)
          SelectableText(
            data.payload,
            style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
          )
        else
          for (final msg in data.messages) ...[
            Container(
              margin: const EdgeInsets.symmetric(vertical: 5),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: tokens.card,
                borderRadius: BorderRadius.circular(tokens.r(8)),
                border: Border.all(color: tokens.border),
              ),
              child: msg['markdown'] == true
                  ? MarkdownPreview(text: msg['text'] as String)
                  : SelectableText(
                      msg['text'] as String,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.45,
                        color: tokens.foreground,
                      ),
                    ),
            ),
            if (msg['actions'] is List)
              Wrap(
                spacing: 6,
                children: [
                  for (final a in (msg['actions'] as List).whereType<Map>())
                    Chip(
                      label: Text("${a['label'] ?? ''} · ${a['text'] ?? ''}"),
                    ),
                ],
              ),
          ],
        if (scenario != null)
          Text(
            '${context.tr('commands.preview_scenario')}${scenario['command']}$gradeLabel',
            style: TextStyle(fontSize: 12, color: tokens.mutedForeground),
          )
        else
          Text(
            context.tr('commands.preview_backend_required'),
            style: TextStyle(fontSize: 12, color: tokens.mutedForeground),
          ),
        if (unresolved is List && unresolved.isNotEmpty)
          Text(
            context.tr('commands.preview_unresolved', {
              'vars': unresolved.map((v) => '{$v}').join(' '),
            }),
            style: TextStyle(color: tokens.warning, fontSize: 12),
          ),
        if (issues is List && issues.isNotEmpty)
          Text(
            context.tr('commands.preview_syntax') + issues.join(' · '),
            style: TextStyle(color: tokens.destructive, fontSize: 12),
          ),
      ],
    );
  }
}

class _FormulaSyntax extends md.InlineSyntax {
  _FormulaSyntax() : super(r'\$((?:\\.|[^$\\\n])+)\$');
  @override
  bool onMatch(md.InlineParser parser, Match match) {
    parser.addNode(md.Element.text('math', match[1]!));
    return true;
  }
}

/// Render a local preview only. Links and images are inert and never trigger
/// requests for untrusted URLs. Preserve unsupported formulas as source.
class MarkdownPreview extends StatelessWidget {
  const MarkdownPreview({super.key, required this.text});
  final String text;
  @override
  Widget build(BuildContext context) {
    final colors = AppTokens.of(context);
    final doc = md.Document(
      encodeHtml: false,
      extensionSet: md.ExtensionSet.gitHubFlavored,
      inlineSyntaxes: [_FormulaSyntax()],
    );
    final nodes = doc.parseLines(text.split(RegExp(r'\r?\n')));
    InlineSpan inline(md.Node n) {
      if (n is! md.Element) return TextSpan(text: n.textContent);
      if (n.tag == 'math') {
        final source = n.textContent;
        if (source.length > 2048) return TextSpan(text: source);
        return WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Math.tex(
              source,
              settings: const TexParserSettings(maxExpand: 100),
              textStyle: TextStyle(fontSize: 15, color: colors.foreground),
              onErrorFallback: (_) =>
                  Text(source, style: TextStyle(color: colors.destructive)),
            ),
          ),
        );
      }
      if (n.tag == 'img') {
        return TextSpan(text: n.attributes['alt'] ?? '[image]');
      }
      if (n.tag == 'br') return const TextSpan(text: '\n');
      final style = switch (n.tag) {
        'strong' || 'th' => const TextStyle(fontWeight: FontWeight.bold),
        'em' => const TextStyle(fontStyle: FontStyle.italic),
        'del' => const TextStyle(decoration: TextDecoration.lineThrough),
        'code' => TextStyle(
          fontFamily: 'monospace',
          backgroundColor: colors.muted,
        ),
        'a' => TextStyle(
          color: colors.primary,
          decoration: TextDecoration.underline,
        ),
        'blockquote' => TextStyle(color: colors.mutedForeground),
        'h1' ||
        'h2' ||
        'h3' ||
        'h4' ||
        'h5' ||
        'h6' => const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        _ => null,
      };
      return TextSpan(
        style: style,
        children: [
          if (n.tag == 'li') const TextSpan(text: '• '),
          for (final child in n.children ?? const <md.Node>[]) inline(child),
          if (n.tag == 'li') const TextSpan(text: '\n'),
        ],
      );
    }

    Widget block(md.Node n) {
      if (n is md.Element && n.tag == 'hr') return const Divider();
      if (n is md.Element && n.tag == 'blockquote') {
        return Container(
          padding: const EdgeInsets.only(left: 10),
          decoration: BoxDecoration(
            border: Border(left: BorderSide(color: colors.border, width: 2)),
          ),
          child: Text.rich(
            inline(n),
            style: const TextStyle(fontSize: 13, height: 1.45),
          ),
        );
      }
      if (n is md.Element && n.tag == 'table') {
        final rows = [
          for (final section in n.children!.whereType<md.Element>())
            for (final tr in section.children!.whereType<md.Element>())
              tr.children!.whereType<md.Element>().toList(),
        ];
        if (rows.isNotEmpty &&
            rows.first.isNotEmpty &&
            rows.every((r) => r.length == rows.first.length)) {
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Table(
              border: TableBorder.all(color: colors.border),
              defaultColumnWidth: const IntrinsicColumnWidth(),
              children: [
                for (final row in rows)
                  TableRow(
                    children: [
                      for (final cell in row)
                        Padding(
                          padding: const EdgeInsets.all(5),
                          child: Text.rich(inline(cell)),
                        ),
                    ],
                  ),
              ],
            ),
          );
        }
      }
      return Text.rich(
        inline(n),
        style: TextStyle(fontSize: 13, height: 1.45, color: colors.foreground),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [for (final n in nodes) block(n)],
    );
  }
}
