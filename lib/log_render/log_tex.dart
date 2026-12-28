/// LaTeX formulas in dice replies: where they are, and how they read as plain
/// text.
///
/// Ported from TRPG-LogColorizer `src/utils/texMath.ts` (MIT) by way of
/// Dice-Next-WebUI `src/lib/log-render/tex.ts`; keep the copies in step.
library;

class MathSegment {
  const MathSegment(this.tex, this.start, this.end, {required this.display});

  /// The formula without its delimiters.
  final String tex;

  /// Position in the text, delimiters included.
  final int start;
  final int end;

  /// On its own line(s): `$$…$$`, `\[…\]`, or a line with just `\boxed{…}`.
  final bool display;
}

final _space = RegExp(r'\s');
final _digit = RegExp(r'\d');
final _outerSpace = RegExp(r'^\s|\s$');

bool _isSpace(String text, int index) =>
    index < text.length && _space.hasMatch(text[index]);

bool _balanced(String text) {
  var depth = 0;
  for (var i = 0; i < text.length; i++) {
    final c = text[i];
    if (c == r'\') {
      i++;
    } else if (c == '{') {
      depth++;
    } else if (c == '}' && --depth < 0) {
      return false;
    }
  }
  return depth == 0;
}

/// The next [token] from [from] on that no backslash escapes, or -1.
int _findClose(String text, String token, int from) {
  for (var i = from; i <= text.length - token.length; i++) {
    if (text[i] == r'\' && !token.startsWith(r'\')) {
      i++;
    } else if (text.startsWith(token, i)) {
      return i;
    }
  }
  return -1;
}

/// A line of its own starting with `\command{`; some dice bots send formulas
/// without `$`.
final _bareLine = RegExp(
  r'^[ \t]*(\\[A-Za-z]+[ \t]*[{[][^\r\n]*?)[ \t]*\r?$',
  multiLine: true,
);

/// All formulas in [text], in order and without overlap.
List<MathSegment> findMath(String text) {
  final found = <MathSegment>[];
  var i = 0;
  while (i < text.length) {
    final next = i + 1 < text.length ? text[i + 1] : '';
    if (text[i] == r'\') {
      if (next == '[' || next == '(') {
        final close = _findClose(text, next == '[' ? r'\]' : r'\)', i + 2);
        if (close > 0) {
          found.add(
            MathSegment(
              text.substring(i + 2, close),
              i,
              close + 2,
              display: next == '[',
            ),
          );
          i = close + 2;
          continue;
        }
      }
      i += 2;
      continue;
    }
    if (text[i] == r'$') {
      if (next == r'$') {
        final close = _findClose(text, r'$$', i + 2);
        if (close > i + 2) {
          found.add(
            MathSegment(
              text.substring(i + 2, close),
              i,
              close + 2,
              display: true,
            ),
          );
          i = close + 2;
          continue;
        }
      } else {
        // No space inside the dollars and no digit after them, so that
        // "$5 和 $10" is not a formula.
        final close = _findClose(text, r'$', i + 1);
        final tex = close > 0 ? text.substring(i + 1, close) : '';
        if (tex.isNotEmpty &&
            !tex.contains('\n') &&
            !_outerSpace.hasMatch(tex) &&
            !(close + 1 < text.length && _digit.hasMatch(text[close + 1]))) {
          found.add(MathSegment(tex, i, close + 1, display: false));
          i = close + 1;
          continue;
        }
      }
    }
    i++;
  }

  final delimited = found.length;
  for (final match in _bareLine.allMatches(text)) {
    final tex = match[1]!;
    final start = match.start + match[0]!.indexOf(tex);
    final end = start + tex.length;
    if (!_balanced(tex)) continue;
    if (found
        .take(delimited)
        .any((seg) => start < seg.end && end > seg.start)) {
      continue;
    }
    found.add(MathSegment(tex, start, end, display: true));
  }
  return found..sort((a, b) => a.start - b.start);
}

/// Commands that only set size, font or colour.
const _switches = {
  'tiny', 'scriptsize', 'footnotesize', 'small', 'normalsize', 'large', //
  'Large', 'LARGE', 'huge', 'Huge', 'bf', 'sf', 'it', 'rm', 'tt', 'sl', 'sc',
  'em', 'cal', 'frak', 'Bbb', 'boldsymbol', 'displaystyle', 'textstyle',
  'scriptstyle', 'scriptscriptstyle', 'left', 'right', 'big', 'Big', 'bigg',
  'Bigg', 'bigl', 'bigr', 'Bigl', 'Bigr', 'middle', 'limits', 'nolimits',
  'notag', 'nonumber', 'hline', 'phantom', 'strut',
};

/// Commands whose first arguments are settings, and how many of them.
const _skipArgs = {
  'color': 1, 'textcolor': 1, 'colorbox': 1, 'fcolorbox': 2, 'hspace': 1, //
  'vspace': 1, 'kern': 0, 'rule': 2, 'begin': 1, 'end': 1, 'label': 1,
  'tag': 0, 'href': 1,
};

const _symbols = {
  'times': '×', 'div': '÷', 'pm': '±', 'mp': '∓', 'cdot': '·', 'ast': '*', //
  'star': '☆', 'circ': '∘', 'bullet': '•', 'le': '≤', 'leq': '≤', 'ge': '≥',
  'geq': '≥', 'ne': '≠', 'neq': '≠', 'approx': '≈', 'equiv': '≡', 'sim': '~',
  'll': '≪', 'gg': '≫', 'propto': '∝', 'infty': '∞', 'partial': '∂',
  'nabla': '∇', 'degree': '°', 'to': '→', 'rightarrow': '→',
  'Rightarrow': '⇒', 'leftarrow': '←', 'Leftarrow': '⇐', 'gets': '←',
  'leftrightarrow': '↔', 'Leftrightarrow': '⇔', 'uparrow': '↑',
  'downarrow': '↓', 'mapsto': '↦', 'longrightarrow': '⟶', 'implies': '⟹',
  'iff': '⟺', 'sum': '∑', 'prod': '∏', 'int': '∫', 'in': '∈', 'notin': '∉',
  'subset': '⊂', 'supset': '⊃', 'cup': '∪', 'cap': '∩', 'forall': '∀',
  'exists': '∃', 'neg': '¬', 'land': '∧', 'lor': '∨', 'emptyset': '∅',
  'varnothing': '∅', 'ldots': '…', 'cdots': '⋯', 'dots': '…', 'vdots': '⋮',
  'prime': '′', 'checkmark': '✓', 'alpha': 'α', 'beta': 'β', 'gamma': 'γ',
  'delta': 'δ', 'epsilon': 'ε', 'varepsilon': 'ε', 'zeta': 'ζ', 'eta': 'η',
  'theta': 'θ', 'iota': 'ι', 'kappa': 'κ', 'lambda': 'λ', 'mu': 'μ',
  'nu': 'ν', 'xi': 'ξ', 'pi': 'π', 'rho': 'ρ', 'sigma': 'σ', 'tau': 'τ',
  'upsilon': 'υ', 'phi': 'φ', 'varphi': 'φ', 'chi': 'χ', 'psi': 'ψ',
  'omega': 'ω', 'Gamma': 'Γ', 'Delta': 'Δ', 'Theta': 'Θ', 'Lambda': 'Λ',
  'Xi': 'Ξ', 'Pi': 'Π', 'Sigma': 'Σ', 'Phi': 'Φ', 'Psi': 'Ψ', 'Omega': 'Ω',
  'quad': ' ', 'qquad': ' ', 'enspace': ' ', 'space': ' ', 'lbrace': '{',
  'rbrace': '}', 'langle': '⟨', 'rangle': '⟩', 'vert': '|', 'Vert': '‖',
  'mid': '|', 'backslash': r'\', 'S': '§', 'P': '¶', 'dag': '†',
  'ddag': '‡', 'textbackslash': r'\', 'LaTeX': 'LaTeX', 'TeX': 'TeX',
};

/// Commands whose content keeps its spaces.
const _textMode = {
  'text', 'textrm', 'textsf', 'texttt', 'textbf', 'textit', 'textnormal', //
  'mbox', 'hbox', 'textup', 'emph',
};

/// Letters and digits of any script: a space between two of them separates
/// words.
final _word = RegExp(r'[\p{L}\p{N}]', unicode: true);

bool _wordAt(String text, int index) =>
    index >= 0 && index < text.length && _word.hasMatch(text[index]);

final _commandName = RegExp('[A-Za-z]+');

class _TexReader {
  _TexReader(this.src);

  final String src;
  int i = 0;

  /// Reads up to [stop], or to the end.
  String read(bool textMode, [String? stop]) {
    var out = '';
    while (i < src.length) {
      final c = src[i];
      if (c == stop) return out;
      if (c == r'\') {
        out += command(textMode);
        continue;
      }
      i++;
      if (c == '{') {
        out += read(textMode, '}');
        i++;
      } else if (c == '^' || c == '_') {
        out += arg(textMode);
      } else if (c == '~' || c == '&') {
        out += ' ';
      } else if (_space.hasMatch(c)) {
        // Spaces do not count in formulas, but dice bots often set a whole
        // sentence in one, so those between words stay.
        if (out.endsWith(' ')) continue;
        if (textMode) {
          out += ' ';
        } else {
          var next = i;
          while (_isSpace(src, next)) {
            next++;
          }
          if (_wordAt(out, out.length - 1) && _wordAt(src, next)) out += ' ';
        }
      } else {
        out += c;
      }
    }
    return out;
  }

  /// One argument: `{…}`, a single character or a command.
  String arg(bool textMode) {
    skipSpace();
    if (i >= src.length) return '';
    final c = src[i];
    if (c == r'\') return command(textMode);
    i++;
    if (c != '{') return c;
    final out = read(textMode, '}');
    i++;
    return out;
  }

  /// Skips one `[optional argument]`.
  void optional() {
    skipSpace();
    if (i >= src.length || src[i] != '[') return;
    final close = src.indexOf(']', i);
    i = close < 0 ? src.length : close + 1;
  }

  void skipSpace() {
    while (_isSpace(src, i)) {
      i++;
    }
  }

  bool hasGroup() {
    var next = i;
    while (_isSpace(src, next)) {
      next++;
    }
    return next < src.length && src[next] == '{';
  }

  String command(bool textMode) {
    i++; // the backslash
    final name = _commandName.matchAsPrefix(src, i)?[0];
    if (name == null) {
      final c = i < src.length ? src[i] : '';
      i++;
      return switch (c) {
        r'\' => '\n',
        ',' || ';' || ':' || ' ' || '>' => ' ',
        '!' => '',
        _ => c,
      };
    }
    i += name.length;

    if (_switches.contains(name)) return '';
    if (_textMode.contains(name)) return arg(true);
    if (_skipArgs[name] case final count?) {
      for (var n = 0; n < count; n++) {
        arg(textMode);
      }
      const settingsOnly = {'color', 'begin', 'end', 'label'};
      return !settingsOnly.contains(name) && hasGroup() ? arg(textMode) : '';
    }
    switch (name) {
      case 'frac' || 'dfrac' || 'tfrac' || 'cfrac':
        final top = arg(textMode);
        return '$top/${arg(textMode)}';
      case 'binom':
        final n = arg(textMode);
        return 'C($n,${arg(textMode)})';
      case 'sqrt':
        optional();
        return '√${arg(textMode)}';
      case 'overset' || 'stackrel':
        final over = arg(textMode).trim();
        final base = arg(textMode).trim();
        return [over, base].where((part) => part.isNotEmpty).join(' ');
      case 'underset':
        final under = arg(textMode).trim();
        final base = arg(textMode).trim();
        return [base, under].where((part) => part.isNotEmpty).join(' ');
      case 'xrightarrow' || 'xleftarrow':
        optional();
        final arrow = name == 'xrightarrow' ? '→' : '←';
        return '$arrow${arg(textMode)}$arrow';
    }
    if (_symbols[name] case final symbol?) return symbol;
    // Others, such as \boxed and \mathbf: only the text in their arguments.
    var out = '';
    while (hasGroup()) {
      out += arg(textMode);
    }
    return out;
  }
}

/// Formulas drop all spaces; writes those between words as `\ ` so that
/// `\mathfrak{Hastur is watching you.}` keeps them.
String keepWordSpaces(String tex) {
  final out = StringBuffer();
  var before = '';
  void add(String text) {
    out.write(text);
    if (text.isNotEmpty) before = text[text.length - 1];
  }

  var i = 0;
  while (i < tex.length) {
    if (tex[i] == r'\') {
      final name = _commandName.matchAsPrefix(tex, i + 1);
      var end = name?.end ?? (i + 2).clamp(0, tex.length);
      // The spaces that end a command name.
      if (name != null) {
        while (_isSpace(tex, end)) {
          end++;
        }
      }
      add(tex.substring(i, end));
      i = end;
    } else if (_isSpace(tex, i)) {
      var end = i;
      while (_isSpace(tex, end)) {
        end++;
      }
      add(
        _word.hasMatch(before) && _wordAt(tex, end)
            ? r'\ '
            : tex.substring(i, end),
      );
      i = end;
    } else {
      add(tex[i++]);
    }
  }
  return out.toString();
}

final _blanks = RegExp(r'[ \t]+');

/// A formula as plain text, without colours, sizes and boxes.
String texToText(String tex) =>
    _TexReader(tex)
        .read(false)
        .split('\n')
        .map((line) => line.replaceAll(_blanks, ' ').trim())
        .join('\n')
        .trim();

/// Replaces the formulas in [text] with plain text.
String stripMath(String text) {
  final out = StringBuffer();
  var last = 0;
  for (final seg in findMath(text)) {
    out
      ..write(text.substring(last, seg.start))
      ..write(texToText(seg.tex));
    last = seg.end;
  }
  return '$out${text.substring(last)}';
}
