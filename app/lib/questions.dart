// Questions gigs: a session asks Kostis several questions at once, as cards.
//
// A gig whose text holds a fenced block marked `questions` carries JSON:
//
//   {"title": str, "call": bool, "session_link": str,
//    "items": [{"id": "q1", "kind": "choice"|"text"|"confirm", "text": str,
//               "options": [str], "pick": str, "default": str}]}
//
// Answers travel as plain lines in the gig thread, so any session can read them:
//
//   answer q1: <option or text>
//   answer q1: <answer> (said on the call)
//
// A later line for the same id wins. Everything here is pure Dart: bad input never throws, the gig
// then simply shows as plain text. Items of kind `confirm` are never answered in the app or on a
// call (the person types the yes in the Claude session), so answer lines for them are ignored.

import 'dart:convert';

enum QuestionKind { choice, text, confirm }

const _maxItems = 40;
const _maxOptions = 12;
final _idPattern = RegExp(r'^[A-Za-z0-9_-]{1,32}$');

/// The suffix that marks an answer given by voice.
const spokenSuffix = ' (said on the call)';

class QuestionItem {
  const QuestionItem({
    required this.id,
    required this.kind,
    required this.text,
    this.options = const [],
    this.pick,
    this.defaultAnswer,
  });

  final String id;
  final QuestionKind kind;
  final String text;

  /// For `choice` items only.
  final List<String> options;

  /// The option the session would choose, one of [options]. Shown as "(my pick)".
  final String? pick;

  /// What the session assumes if the question stays open.
  final String? defaultAnswer;

  bool get isConfirm => kind == QuestionKind.confirm;
}

class QuestionSet {
  const QuestionSet({required this.title, required this.call, required this.sessionLink, required this.items});

  final String title;

  /// The session would like a voice call for these questions.
  final bool call;

  /// Where "Confirm in Claude" goes: the page of the session that asked.
  final String sessionLink;

  final List<QuestionItem> items;

  QuestionItem? item(String id) {
    for (final i in items) {
      if (i.id == id) return i;
    }
    return null;
  }

  /// Items the person can answer in the app or by voice.
  List<QuestionItem> get answerable => [for (final i in items) if (!i.isConfirm) i];

  /// The link as an http(s) address, or null when there is none worth opening.
  Uri? get sessionUri {
    final u = Uri.tryParse(sessionLink.trim());
    if (u == null || !(u.isScheme('https') || u.isScheme('http')) || u.host.isEmpty) return null;
    return u;
  }
}

/// A gig text split around its questions block.
class ParsedGigText {
  const ParsedGigText({required this.before, required this.after, this.questions});

  /// Text before and after the block. When there are no questions, [before] is the whole text.
  final String before;
  final String after;
  final QuestionSet? questions;

  bool get hasQuestions => questions != null;

  /// The text with the block taken out (what a plain message would show next to the cards).
  String get plain => [before, after].where((s) => s.isNotEmpty).join('\n\n');
}

final _blockRe = RegExp(r'^```questions[ \t]*\r?\n([\s\S]*?)\r?\n```[ \t]*$', multiLine: true);

/// Finds the first questions block in [text]. Anything wrong with it (no block, bad JSON, a missing
/// field, a duplicate id) gives no questions and the whole text back, never an exception.
ParsedGigText parseGigText(String text) {
  try {
    final m = _blockRe.firstMatch(text);
    if (m == null) return ParsedGigText(before: text.trim(), after: '');
    final set = parseQuestionsJson(m.group(1) ?? '');
    if (set == null) return ParsedGigText(before: text.trim(), after: '');
    return ParsedGigText(
      before: text.substring(0, m.start).trim(),
      after: text.substring(m.end).trim(),
      questions: set,
    );
  } catch (_) {
    return ParsedGigText(before: text.trim(), after: '');
  }
}

/// Parses the JSON of a questions block. Returns null when it is not a valid set.
QuestionSet? parseQuestionsJson(String source) {
  try {
    final j = jsonDecode(source);
    if (j is! Map) return null;
    final raw = j['items'];
    if (raw is! List || raw.isEmpty || raw.length > _maxItems) return null;
    final items = <QuestionItem>[];
    final seen = <String>{};
    for (final r in raw) {
      final item = _parseItem(r);
      if (item == null || !seen.add(item.id)) return null;
      items.add(item);
    }
    return QuestionSet(
      title: _s(j['title']).trim(),
      call: j['call'] == true,
      sessionLink: _s(j['session_link']).trim(),
      items: items,
    );
  } catch (_) {
    return null;
  }
}

String _s(Object? v) => v is String ? v : (v == null ? '' : v.toString());

QuestionItem? _parseItem(Object? r) {
  if (r is! Map) return null;
  final id = _s(r['id']).trim();
  final text = _s(r['text']).trim();
  if (!_idPattern.hasMatch(id) || text.isEmpty) return null;
  final kind = switch (r['kind']) {
    'choice' => QuestionKind.choice,
    'text' => QuestionKind.text,
    'confirm' => QuestionKind.confirm,
    _ => null,
  };
  if (kind == null) return null;

  var options = <String>[];
  if (kind == QuestionKind.choice) {
    final o = r['options'];
    if (o is! List || o.isEmpty || o.length > _maxOptions) return null;
    for (final e in o) {
      final s = _s(e).trim();
      if (s.isEmpty || options.contains(s)) return null;
      options.add(s);
    }
  }
  String? pick = _s(r['pick']).trim();
  if (pick.isEmpty || (kind == QuestionKind.choice && !options.contains(pick)) || kind == QuestionKind.confirm) {
    pick = null;
  }
  var def = _s(r['default']).trim();
  return QuestionItem(
    id: id,
    kind: kind,
    text: text,
    options: options,
    pick: pick,
    defaultAnswer: def.isEmpty ? null : def,
  );
}

// ------------------------------------------------------------------ answers

class RecordedAnswer {
  const RecordedAnswer(this.text, {this.spoken = false});

  final String text;

  /// Given by voice, on a call.
  final bool spoken;

  @override
  bool operator ==(Object other) => other is RecordedAnswer && other.text == text && other.spoken == spoken;

  @override
  int get hashCode => Object.hash(text, spoken);
}

/// One line of one answer, on a single line: newlines become spaces and a stray "said on the call"
/// marker cannot pass for a spoken answer.
String cleanAnswer(String answer) =>
    answer.replaceAll(RegExp(r'\s+'), ' ').replaceAll(spokenSuffix.trim(), '').trim();

/// The machine-readable line for one answer.
String answerLine(String id, String answer, {bool spoken = false}) =>
    'answer $id: ${cleanAnswer(answer)}${spoken ? spokenSuffix : ''}';

final _answerRe = RegExp(r'^answer ([A-Za-z0-9_-]{1,32}): (.+?)\s*$');

/// Reads answer lines out of thread messages, in order, the last line per id winning.
/// With [questions], lines for unknown ids and for confirm items are dropped.
Map<String, RecordedAnswer> parseAnswerLines(Iterable<String> messageTexts, {QuestionSet? questions}) {
  final out = <String, RecordedAnswer>{};
  for (final text in messageTexts) {
    for (final line in text.split(RegExp(r'\r?\n'))) {
      final m = _answerRe.firstMatch(line.trim());
      if (m == null) continue;
      final id = m.group(1)!;
      var body = m.group(2)!;
      final spoken = body.endsWith(spokenSuffix.trim()) && body.length > spokenSuffix.trim().length;
      if (spoken) body = body.substring(0, body.length - spokenSuffix.trim().length).trim();
      if (body.isEmpty) continue;
      if (questions != null) {
        final item = questions.item(id);
        if (item == null || item.isConfirm) continue;
      }
      out.remove(id); // keep the order of the latest line
      out[id] = RecordedAnswer(body, spoken: spoken);
    }
  }
  return out;
}

/// The agenda a voice call reads from, as the two dynamic variables the agent expects.
Map<String, String> agendaVariables(QuestionSet set) {
  final b = StringBuffer();
  for (final i in set.items) {
    b.write('${i.id} (${i.kind.name}): ${cleanAnswer(i.text)}');
    if (i.kind == QuestionKind.choice) {
      b.write(' Options: ${i.options.map(cleanAnswer).join(' / ')}.');
      if (i.pick != null) b.write(' My pick: ${cleanAnswer(i.pick!)}.');
    }
    if (i.kind == QuestionKind.text && i.defaultAnswer != null) {
      b.write(' Default: ${cleanAnswer(i.defaultAnswer!)}.');
    }
    if (i.isConfirm) b.write(' Never approved on the call: the session asks in the Claude chat.');
    b.write('\n');
  }
  var agenda = b.toString().trim();
  if (agenda.length > 4000) agenda = agenda.substring(0, 4000);
  return {
    'agenda_title': set.title.isEmpty ? 'a few questions' : cleanAnswer(set.title),
    'agenda': agenda,
  };
}

/// What the agent says first, with this gig's title. Braces would read as a dynamic variable to the
/// platform (and fail the call), so they never get in.
String greeting(String title, {String caller = '', bool open = false}) {
  final t = _noBraces(cleanAnswer(title));
  final short = t.length > 120 ? '${t.substring(0, 120).trim()}...' : t;
  final first = _noBraces(cleanAnswer(caller)).split(' ').first;
  final name = first.length > 40 ? first.substring(0, 40) : first;
  final hi = name.isEmpty ? 'Hi' : 'Hi $name';
  // The person started this call with the Call button: no agenda to announce, no "is now a good time".
  if (open) return "$hi, it's Claude. What would you like to talk about?";
  return "$hi, it's your Claude session. "
      "${short.isEmpty ? 'I have a few questions.' : 'I\'m calling about: $short.'} Is now a good time?";
}

/// The note the app sends the agent right after the call connects, so it knows who is calling, their
/// clock and the items. (The agent's prompt cannot read dynamic variables: the platform fails a call
/// that names one it was not given, and the talk page link gives none.)
String agendaNote(Map<String, String> variables) {
  final title = variables['agenda_title'] ?? '';
  final items = (variables['agenda'] ?? '').trim();
  final who = callerNote(variables);
  // No items: an open conversation that the person started with the Call Claude button.
  if (items.isEmpty) {
    return '${who}Open conversation from the SideGig app, started by the person with the Call button. Title: $title.\n'
        'There are no questions: listen to what they want to talk about.';
  }
  return '${who}Agenda from the SideGig app. Title: $title.\nItems:\n$items';
}

/// Who is on the line and their clock when the call starts, for [agendaNote].
Map<String, String> callerVariables(String name, String id, DateTime local) => {
      'caller_name': _noBraces(cleanAnswer(name)),
      'caller_id': _noBraces(cleanAnswer(id)),
      'local_time': localTimeText(local),
    };

/// The caller lines of [agendaNote], or nothing when the app did not say who is calling.
String callerNote(Map<String, String> v) {
  final name = (v['caller_name'] ?? '').trim();
  if (name.isEmpty) return '';
  final id = (v['caller_id'] ?? '').trim();
  final time = (v['local_time'] ?? '').trim();
  return 'Caller: $name${id.isEmpty ? '' : ' (id $id)'}, signed in to the SideGig app.\n'
      '${time.isEmpty ? '' : 'Their local time when the call started: $time.\n'}';
}

const _days = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
const _months = [
  'January', 'February', 'March', 'April', 'May', 'June', //
  'July', 'August', 'September', 'October', 'November', 'December',
];

/// "Saturday 12 December 2026, 14:43 (UTC+02:00)": the device's own clock and its offset.
String localTimeText(DateTime t) {
  String two(int n) => n.toString().padLeft(2, '0');
  final off = t.timeZoneOffset;
  final m = off.inMinutes.abs();
  final sign = off.isNegative ? '-' : '+';
  return '${_days[t.weekday - 1]} ${t.day} ${_months[t.month - 1]} ${t.year}, ${two(t.hour)}:${two(t.minute)} '
      '(UTC$sign${two(m ~/ 60)}:${two(m % 60)})';
}

String _noBraces(String s) => s.replaceAll('{', '(').replaceAll('}', ')');
