// Finds every core API call in lib/: the path template, the HTTP method when
// the call site shows it, and where it is. Used by the contract test and by
// generate.dart --scan.
import 'dart:io';

class ApiCall {
  ApiCall(this.method, this.path, this.file, this.line);

  /// GET/POST/PUT/PATCH/DELETE, or null when the call site does not show it.
  final String? method;

  /// Path with every interpolated segment written as `{}` and no query.
  final String path;
  final String file;
  final int line;

  @override
  String toString() => '${method ?? '*'} $path  ($file:$line)';
}

const _helperMethods = {
  'getJson': 'GET',
  'getJsonIfPresent': 'GET',
  'getBytes': 'GET',
  'getText': 'GET',
  'postJson': 'POST',
  'postBytes': 'POST',
  'postJsonForBytes': 'POST',
  'postMultipart': 'POST',
  'putJson': 'PUT',
  'patchJson': 'PATCH',
  'deleteJson': 'DELETE',
};

/// Normalises a path or contract template: `{name}` and `${x}` become `{}`.
String normalizeTemplate(String path) =>
    path.replaceAll(RegExp(r'\{[^}]*\}'), '{}');

List<ApiCall> scanApiCalls(Directory lib) {
  final calls = <ApiCall>[];
  final files = lib
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart') && !f.path.endsWith('.g.dart'))
      .toList()
    ..sort((a, b) => a.path.compareTo(b.path));
  for (final file in files) {
    final rel = file.absolute.path
        .substring(lib.absolute.parent.path.length + 1)
        .replaceAll(Platform.pathSeparator, '/');
    _scanSource(file.readAsStringSync(), rel, calls);
  }
  return calls;
}

void _scanSource(String src, String file, List<ApiCall> out) {
  var i = 0;
  while (i < src.length) {
    final c = src[i];
    if (c == '/' && i + 1 < src.length && src[i + 1] == '/') {
      i = src.indexOf('\n', i);
      if (i < 0) return;
      continue;
    }
    if (c == '/' && i + 1 < src.length && src[i + 1] == '*') {
      final end = src.indexOf('*/', i + 2);
      if (end < 0) return;
      i = end + 2;
      continue;
    }
    if (c == "'" || c == '"') {
      final raw = i > 0 && src[i - 1] == 'r';
      final lit = _readString(src, i, raw);
      final text = lit.text;
      if (text.startsWith('/api/')) {
        var path = text.split('?').first;
        // A literal ending in "/" is a prefix that code appends a segment to.
        if (path.endsWith('/') && path.length > 5) path = '$path{}';
        final method = _methodAt(src, i);
        if (path != '/api/' && path != '/api/{}') {
          out.add(ApiCall(method, path, file, _lineOf(src, i)));
        }
      }
      i = lit.end;
      continue;
    }
    i++;
  }
}

class _Lit {
  _Lit(this.text, this.end);
  final String text;
  final int end;
}

/// Reads a Dart string literal starting at [start]. Interpolations become `{}`.
_Lit _readString(String src, int start, bool raw) {
  final q = src[start];
  final triple = src.startsWith(q * 3, start);
  final close = triple ? q * 3 : q;
  var i = start + close.length;
  final buf = StringBuffer();
  while (i < src.length) {
    if (src.startsWith(close, i)) return _Lit(buf.toString(), i + close.length);
    final c = src[i];
    if (!raw && c == r'\') {
      if (i + 1 < src.length) buf.write(src[i + 1]);
      i += 2;
      continue;
    }
    if (!raw && c == r'$') {
      if (i + 1 < src.length && src[i + 1] == '{') {
        i = _skipInterpolation(src, i + 2);
        buf.write('{}');
        continue;
      }
      final m = RegExp(r'[A-Za-z_]\w*').matchAsPrefix(src, i + 1);
      if (m != null) {
        buf.write('{}');
        i = m.end;
        continue;
      }
    }
    if (!triple && c == '\n') return _Lit(buf.toString(), i);
    buf.write(c);
    i++;
  }
  return _Lit(buf.toString(), i);
}

/// Returns the index just after the `}` that closes an interpolation.
int _skipInterpolation(String src, int i) {
  var depth = 1;
  while (i < src.length) {
    final c = src[i];
    if (c == "'" || c == '"') {
      i = _readString(src, i, false).end;
      continue;
    }
    if (c == '{') depth++;
    if (c == '}' && --depth == 0) return i + 1;
    i++;
  }
  return i;
}

/// The method of the call the literal is the first argument of, if visible:
/// `api.getJson('/api/…')` or `_send('PUT', '/api/…')`.
String? _methodAt(String src, int litStart) {
  var j = litStart - 1;
  while (j >= 0 && _isSpace(src[j])) {
    j--;
  }
  if (j >= 0 && src[j] == ',') {
    // _send('PUT', '/api/…')
    final before = src.substring(0, j).trimRight();
    final m = RegExp(r"""_send\(\s*['"](GET|POST|PUT|PATCH|DELETE)['"]$""")
        .firstMatch(before);
    return m?.group(1);
  }
  if (j < 0 || src[j] != '(') return null;
  j--;
  while (j >= 0 && _isSpace(src[j])) {
    j--;
  }
  final end = j + 1;
  while (j >= 0 && RegExp(r'[\w<>]').hasMatch(src[j])) {
    j--;
  }
  final name = src.substring(j + 1, end).replaceAll(RegExp(r'<.*'), '');
  return _helperMethods[name];
}

bool _isSpace(String c) => c == ' ' || c == '\n' || c == '\r' || c == '\t';

int _lineOf(String src, int index) => '\n'.allMatches(src.substring(0, index)).length + 1;
