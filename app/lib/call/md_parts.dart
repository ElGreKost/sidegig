// What Claude shows on the call screen while it speaks: its answer as parts (Kostis, 12 Dec 2026: one
// general way to send "multiple things", each part with its own way to be read, not a tool per widget).
//
//   show(parts: [{title: "Open PRs", markdown: "| PR | State |\n|---|---|\n| 1029 | review |",
//                 say: "One PR waits: 1029, in review."},
//                {title: "Next", markdown: "1. Merge 1029\n2. Deploy the app"}])
//
// A part's say is how Claude reads it out when the markdown would not sound right as is (a table, code,
// numbers); without one Claude reads the markdown as plain speech. The screen marks the part being said.
//
// A part's markdown becomes blocks the screen draws: headings, paragraphs, bullet and numbered lists,
// tables, code. Inline marks are kept as spans: **bold**, `code`, [text](link) shows its text.
// Pure Dart: odd input gives plain paragraphs, never an error.

import 'dart:convert';

import 'md_table.dart';

const maxParts = 8;
const _maxPartChars = 4000;
const _maxTitle = 80;

enum MdBlockKind { heading, paragraph, bullets, numbered, table, code }

class MdBlock {
  const MdBlock(this.kind, {this.text = '', this.items = const [], this.table});

  final MdBlockKind kind;

  /// A heading, a paragraph or the code.
  final String text;

  /// The items of a list.
  final List<String> items;

  final MdTable? table;
}

/// One part of an answer on screen: a short title, its markdown, and how it is said when that differs.
class CallPart {
  CallPart(String title, String markdown, {String say = ''})
      : title = _short(title),
        say = say.trim(),
        markdown = markdown.length > _maxPartChars ? '${markdown.substring(0, _maxPartChars)}...' : markdown {
    blocks = mdBlocks(this.markdown);
  }

  final String title;
  final String markdown;
  final String say;
  late final List<MdBlock> blocks;

  /// About how many words Claude says for this part: its say, else its text without the marks.
  int get spokenWords {
    final text = say.isNotEmpty
        ? say
        : [
            for (final b in blocks)
              ...switch (b.kind) {
                MdBlockKind.bullets || MdBlockKind.numbered => b.items,
                MdBlockKind.table => [...b.table!.header, for (final r in b.table!.rows) ...r],
                _ => [b.text],
              },
          ].map((t) => mdSpans(t).map((s) => s.text).join()).join(' ');
    return RegExp(r'\S+').allMatches(text).length;
  }

  bool get isEmpty => title.isEmpty && blocks.isEmpty;

  /// For the transcript in the thread.
  String toMarkdown() => [if (title.isNotEmpty) '**$title**', markdown.trim()].where((s) => s.isNotEmpty).join('\n');
}

String _short(String t) {
  final s = t.replaceAll(RegExp(r'\s+'), ' ').trim();
  return s.length > _maxTitle ? '${s.substring(0, _maxTitle)}...' : s;
}

/// The parts the agent sent: a list of {title, markdown}, the same list as a JSON string, or a single
/// {title, markdown} / {markdown}. Empty parts are dropped; at most [maxParts].
List<CallPart> partsFrom(Map<String, dynamic> params) {
  Object? raw = params['parts'];
  if (raw is String) {
    try {
      raw = jsonDecode(raw);
    } catch (_) {
      raw = [
        {'markdown': raw},
      ];
    }
  }
  if (raw == null && (params['markdown'] ?? '').toString().trim().isNotEmpty) {
    raw = [
      {'title': params['title'] ?? '', 'markdown': params['markdown']},
    ];
  }
  if (raw is Map) raw = [raw];
  final out = <CallPart>[];
  if (raw is List) {
    for (final p in raw) {
      final part = p is Map
          ? CallPart((p['title'] ?? '').toString(), (p['markdown'] ?? p['text'] ?? '').toString(),
              say: (p['say'] ?? '').toString())
          : CallPart('', (p ?? '').toString());
      if (!part.isEmpty) out.add(part);
      if (out.length == maxParts) break;
    }
  }
  return out;
}

final _heading = RegExp(r'^\s{0,3}#{1,6}\s+(.*)$');
final _bullet = RegExp(r'^\s*[-*+]\s+(.*)$');
final _numbered = RegExp(r'^\s*\d{1,3}[.)]\s+(.*)$');
final _fence = RegExp(r'^\s*(```|~~~)');
final _tableSep = RegExp(r'^\s*\|?\s*:?-{2,}:?\s*(\|\s*:?-{2,}:?\s*)*\|?\s*$');

/// The blocks of [markdown], in order.
List<MdBlock> mdBlocks(String markdown) {
  final lines = markdown.replaceAll('\r\n', '\n').split('\n');
  final out = <MdBlock>[];
  final para = <String>[];
  void flush() {
    final t = para.join(' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    if (t.isNotEmpty) out.add(MdBlock(MdBlockKind.paragraph, text: t));
    para.clear();
  }

  var i = 0;
  while (i < lines.length) {
    final line = lines[i];
    if (line.trim().isEmpty) {
      flush();
      i++;
      continue;
    }
    if (_fence.hasMatch(line)) {
      flush();
      final code = <String>[];
      var j = i + 1;
      while (j < lines.length && !_fence.hasMatch(lines[j])) {
        code.add(lines[j]);
        j++;
      }
      out.add(MdBlock(MdBlockKind.code, text: code.join('\n').trimRight()));
      i = j + 1;
      continue;
    }
    if (line.contains('|') && i + 1 < lines.length && _tableSep.hasMatch(lines[i + 1]) && lines[i + 1].contains('-')) {
      flush();
      var j = i + 2;
      while (j < lines.length && lines[j].contains('|') && lines[j].trim().isNotEmpty) {
        j++;
      }
      final table = parseMdTable(lines.sublist(i, j).join('\n'));
      if (table != null) {
        out.add(MdBlock(MdBlockKind.table, table: table));
      } else {
        para.addAll(lines.sublist(i, j));
      }
      i = j;
      continue;
    }
    final h = _heading.firstMatch(line);
    if (h != null) {
      flush();
      final t = h.group(1)!.replaceAll(RegExp(r'#+\s*$'), '').trim();
      if (t.isNotEmpty) out.add(MdBlock(MdBlockKind.heading, text: t));
      i++;
      continue;
    }
    final RegExp? list = _bullet.hasMatch(line) ? _bullet : (_numbered.hasMatch(line) ? _numbered : null);
    if (list != null) {
      flush();
      final items = <String>[];
      var j = i;
      while (j < lines.length && lines[j].trim().isNotEmpty) {
        final m = list.firstMatch(lines[j]);
        if (m != null) {
          items.add(m.group(1)!.trim());
        } else if (lines[j].startsWith(RegExp(r'\s{2,}'))) {
          items[items.length - 1] = '${items.last} ${lines[j].trim()}'; // a wrapped item
        } else {
          break;
        }
        j++;
      }
      out.add(MdBlock(list == _bullet ? MdBlockKind.bullets : MdBlockKind.numbered, items: items));
      i = j;
      continue;
    }
    para.add(line.replaceFirst(RegExp(r'^\s*>\s?'), ''));
    i++;
  }
  flush();
  return out;
}

/// A run of text and whether it is bold or code.
typedef MdSpan = ({String text, bool bold, bool code});

final _inline = RegExp(r'\*\*(.+?)\*\*|__(.+?)__|`([^`]+)`|\[([^\]]+)\]\(([^)\s]+)\)');

/// [text] as spans: **bold**, `code`, and a link as its text. Single * and _ are left as they are.
List<MdSpan> mdSpans(String text) {
  final out = <MdSpan>[];
  var at = 0;
  for (final m in _inline.allMatches(text)) {
    if (m.start > at) out.add((text: text.substring(at, m.start), bold: false, code: false));
    if (m.group(1) != null || m.group(2) != null) {
      out.add((text: (m.group(1) ?? m.group(2))!, bold: true, code: false));
    } else if (m.group(3) != null) {
      out.add((text: m.group(3)!, bold: false, code: true));
    } else {
      out.add((text: m.group(4)!, bold: false, code: false));
    }
    at = m.end;
  }
  if (at < text.length) out.add((text: text.substring(at), bold: false, code: false));
  return out;
}
