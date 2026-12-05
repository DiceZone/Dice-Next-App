import 'package:material_ui/material_ui.dart';

import '../utils/chat_image_io.dart';

class ChatComposerMedia {
  const ChatComposerMedia({
    required this.preview,
    this.code = '',
    this.attachment,
  });

  final WidgetBuilder preview;
  final String code;
  final ChatAttachment? attachment;
}

class ChatComposerDraft {
  const ChatComposerDraft(this.value, [this.media = const {}]);
  const ChatComposerDraft.empty() : this(TextEditingValue.empty);

  final TextEditingValue value;
  final Map<int, ChatComposerMedia> media;

  Iterable<Object> get parts sync* {
    var start = 0;
    final text = value.text;
    for (var i = 0; i < text.length; i++) {
      final item = media[text.codeUnitAt(i)];
      if (item == null) continue;
      if (start < i) yield text.substring(start, i);
      yield item;
      start = i + 1;
    }
    if (start < text.length) yield text.substring(start);
  }

  String plainText(String imageLabel) => parts
      .map(
        (part) => switch (part) {
          ChatComposerMedia(:final code) => code.isEmpty ? imageLabel : code,
          _ => part as String,
        },
      )
      .join();

  TextSpan span(
    BuildContext context,
    TextStyle? style, {
    bool composing = false,
  }) {
    final spans = <InlineSpan>[];
    var offset = 0;
    final range = composing && value.isComposingRangeValid
        ? value.composing
        : TextRange.empty;
    for (final part in parts) {
      if (part is ChatComposerMedia) {
        spans.add(
          WidgetSpan(
            alignment: part.attachment == null
                ? PlaceholderAlignment.middle
                : PlaceholderAlignment.aboveBaseline,
            baseline: part.attachment == null ? null : TextBaseline.alphabetic,
            child: IgnorePointer(child: part.preview(context)),
          ),
        );
        offset++;
        continue;
      }
      final text = part as String;
      final end = offset + text.length;
      if (!range.isValid || range.start >= end || range.end <= offset) {
        spans.add(TextSpan(text: text));
      } else {
        final start = (range.start - offset).clamp(0, text.length);
        final stop = (range.end - offset).clamp(0, text.length);
        spans.addAll([
          TextSpan(text: text.substring(0, start)),
          TextSpan(
            text: text.substring(start, stop),
            style: const TextStyle(decoration: TextDecoration.underline),
          ),
          TextSpan(text: text.substring(stop)),
        ]);
      }
      offset = end;
    }
    return TextSpan(style: style, children: spans);
  }
}

/// Each inline item occupies one UTF-16 code unit, just like its WidgetSpan.
class ChatComposerController extends TextEditingController {
  ChatComposerController(ChatComposerDraft draft)
    : _media = Map.of(draft.media),
      super.fromValue(draft.value);

  Map<int, ChatComposerMedia> _media;
  static int _nextToken = 0xe000;

  ChatComposerDraft get draft => ChatComposerDraft(
    value.copyWith(composing: TextRange.empty),
    {for (final unit in text.codeUnits) unit: ?_media[unit]},
  );

  void restore(ChatComposerDraft draft) {
    _media = Map.of(draft.media);
    if (value == draft.value) {
      notifyListeners();
    } else {
      value = draft.value;
    }
  }

  String register(ChatComposerMedia media) {
    final firstToken = _nextToken;
    do {
      final token = _nextToken;
      _nextToken = token == 0xf8ff ? 0xe000 : token + 1;
      final character = String.fromCharCode(token);
      if (!_media.containsKey(token) && !text.contains(character)) {
        _media[token] = media;
        return character;
      }
    } while (_nextToken != firstToken);
    throw StateError('Chat composer has no unused inline media tokens');
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) => ChatComposerDraft(
    value,
    _media,
  ).span(context, style, composing: withComposing);
}
