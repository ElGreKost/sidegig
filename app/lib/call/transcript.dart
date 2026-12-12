// The transcript of an open call (one with no question cards), as one message for the thread.
//
//   call transcript (said on the call)
//   Claude: ...
//   Kostis: ...
//
// Every spoken line is on one line, in the order it was said; a table Claude showed follows its line
// as markdown rows (each starting with |). The server holds 20 KB a message, and
// Greek takes two bytes a letter, so the budget is counted in bytes; when a long call does not fit,
// the oldest lines are left out and the block says so.

import 'dart:convert';

import '../questions.dart' show cleanAnswer;

/// The header of the block. A session reading the thread can tell it from a typed message.
const transcriptHeader = 'call transcript (said on the call)';
const transcriptCut = '(earlier lines left out, the call was long)';

const _byteBudget = 18000;

/// The block for [lines], or null when nobody said anything. [caller] names the person.
String? transcriptBlock(List<({bool fromClaude, String text, String? table})> lines, String caller) {
  final who = cleanAnswer(caller).isEmpty ? 'Caller' : cleanAnswer(caller).replaceAll(':', '');
  final out = <String>[];
  for (final l in lines) {
    final text = cleanAnswer(l.text);
    if (text.isEmpty) continue;
    final table = l.table?.trim() ?? '';
    out.add('${l.fromClaude ? 'Claude' : who}: $text${table.isEmpty ? '' : '\n$table'}');
  }
  if (out.isEmpty) return null;
  var used = utf8.encode(transcriptHeader).length + utf8.encode(transcriptCut).length + 2;
  var from = out.length;
  while (from > 0) {
    final n = utf8.encode(out[from - 1]).length + 1;
    if (used + n > _byteBudget) break;
    used += n;
    from--;
  }
  if (from == out.length) {
    // A single line longer than the budget: keep its start.
    out[out.length - 1] = out.last.substring(0, 4000);
    from = out.length - 1;
  }
  return [transcriptHeader, if (from > 0) transcriptCut, ...out.sublist(from)].join('\n');
}
