// Markdown tables, so a table Claude makes on a call can be shown on the screen while it is spoken.
//
//   | Feature | Status |
//   |---|---|
//   | Live transcript | planned |
//
// Pure Dart: text that is not a table gives nothing, never an error.

const _maxRows = 40;
const _maxColumns = 8;
const _maxCell = 200;

class MdTable {
  const MdTable(this.header, this.rows);

  final List<String> header;
  final List<List<String>> rows;

  /// The table again as markdown, one line a row (for the transcript in the thread).
  String toMarkdown() {
    String line(List<String> cells) => '| ${cells.map((c) => c.replaceAll('|', '/')).join(' | ')} |';
    return [line(header), '|${List.filled(header.length, '---').join('|')}|', for (final r in rows) line(r)].join('\n');
  }
}

final _separator = RegExp(r'^\s*\|?\s*:?-{2,}:?\s*(\|\s*:?-{2,}:?\s*)*\|?\s*$');

bool _looksLikeRow(String line) => line.contains('|') && line.trim().isNotEmpty;

List<String> _cells(String line) {
  var t = line.trim();
  if (t.startsWith('|')) t = t.substring(1);
  if (t.endsWith('|') && !t.endsWith(r'\|')) t = t.substring(0, t.length - 1);
  final out = <String>[];
  final cur = StringBuffer();
  for (var i = 0; i < t.length; i++) {
    final ch = t[i];
    if (ch == r'\' && i + 1 < t.length && t[i + 1] == '|') {
      cur.write('|');
      i++;
    } else if (ch == '|') {
      out.add(cur.toString());
      cur.clear();
    } else {
      cur.write(ch);
    }
  }
  out.add(cur.toString());
  return [for (final c in out) _clean(c)];
}

/// A cell as plain words: no bold, italics or code marks, one line, not endless.
String _clean(String cell) {
  final t = cell.replaceAll(RegExp(r'\*\*|__|`'), '').replaceAll(RegExp(r'\s+'), ' ').trim();
  return t.length > _maxCell ? '${t.substring(0, _maxCell)}...' : t;
}

/// Every markdown table in [text], in order.
List<MdTable> tablesIn(String text) {
  final lines = text.replaceAll('\r\n', '\n').split('\n');
  final out = <MdTable>[];
  var i = 0;
  while (i + 1 < lines.length) {
    if (_looksLikeRow(lines[i]) && _separator.hasMatch(lines[i + 1]) && lines[i + 1].contains('-')) {
      final header = _cells(lines[i]);
      final width = header.length.clamp(1, _maxColumns);
      final rows = <List<String>>[];
      var j = i + 2;
      while (j < lines.length && _looksLikeRow(lines[j]) && !_separator.hasMatch(lines[j])) {
        if (rows.length < _maxRows) {
          final cells = _cells(lines[j]);
          rows.add([for (var k = 0; k < width; k++) k < cells.length ? cells[k] : '']);
        }
        j++;
      }
      if (header.any((h) => h.isNotEmpty) && rows.isNotEmpty) out.add(MdTable(header.take(width).toList(), rows));
      i = j;
    } else {
      i++;
    }
  }
  return out;
}

/// The first markdown table in [text], or null when there is none.
MdTable? parseMdTable(String text) {
  final all = tablesIn(text);
  return all.isEmpty ? null : all.first;
}
