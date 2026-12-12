// The questions format: parsing, bad input, answer lines, deep links.

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:sidegig_app/deep_link.dart';
import 'package:sidegig_app/questions.dart';

String block(Object json) => '```questions\n${json is String ? json : jsonEncode(json)}\n```';

Map<String, Object?> sample() => {
      'title': 'Launch details',
      'call': true,
      'session_link': 'https://claude.ai/code/session_x',
      'items': [
        {
          'id': 'q1',
          'kind': 'choice',
          'text': 'Which day?',
          'options': ['Mon', 'Tue'],
          'pick': 'Tue',
          'default': 'Mon',
        },
        {'id': 'q2', 'kind': 'text', 'text': 'Any extra words?'},
        {'id': 'q3', 'kind': 'confirm', 'text': 'Post it on LinkedIn?'},
      ],
    };

void main() {
  group('parseGigText', () {
    test('reads the block and keeps the text around it', () {
      final p = parseGigText('Hi Kostis\n\n${block(sample())}\n\nThanks');
      expect(p.hasQuestions, isTrue);
      expect(p.before, 'Hi Kostis');
      expect(p.after, 'Thanks');
      final q = p.questions!;
      expect(q.title, 'Launch details');
      expect(q.call, isTrue);
      expect(q.sessionUri.toString(), 'https://claude.ai/code/session_x');
      expect(q.items.map((i) => i.id), ['q1', 'q2', 'q3']);
      expect(q.items[0].kind, QuestionKind.choice);
      expect(q.items[0].pick, 'Tue');
      expect(q.items[0].defaultAnswer, 'Mon');
      expect(q.items[2].isConfirm, isTrue);
      expect(q.answerable.map((i) => i.id), ['q1', 'q2']);
    });

    test('a gig with no block is plain text', () {
      final p = parseGigText('Just a question about the deck.');
      expect(p.hasQuestions, isFalse);
      expect(p.before, 'Just a question about the deck.');
    });

    test('bad JSON never throws and the whole text comes back', () {
      for (final bad in ['{not json', '', '[1,2]', '"x"', 'null', '{"items": "no"}', '{"items": []}']) {
        final text = 'Hello\n${block(bad)}\nBye';
        final p = parseGigText(text);
        expect(p.hasQuestions, isFalse, reason: bad);
        expect(p.before, text.trim(), reason: bad);
      }
    });

    test('an item that breaks the format drops the whole block', () {
      Map<String, Object?> with_(Map<String, Object?> item) => {
            'items': [item]
          };
      final bads = <Map<String, Object?>>[
        {'id': 'q 1', 'kind': 'text', 'text': 'x'}, // id with a space
        {'id': '', 'kind': 'text', 'text': 'x'},
        {'id': 'q1', 'kind': 'text', 'text': ''},
        {'id': 'q1', 'kind': 'maybe', 'text': 'x'},
        {'id': 'q1', 'kind': 'choice', 'text': 'x'}, // no options
        {'id': 'q1', 'kind': 'choice', 'text': 'x', 'options': <String>[]},
        {'id': 'q1', 'kind': 'choice', 'text': 'x', 'options': ['a', 'a']},
        {'id': 'q1', 'kind': 'choice', 'text': 'x', 'options': ['']},
      ];
      for (final b in bads) {
        expect(parseGigText(block(with_(b))).hasQuestions, isFalse, reason: '$b');
      }
      // Two items with the same id.
      expect(
        parseGigText(block({
          'items': [
            {'id': 'q1', 'kind': 'text', 'text': 'a'},
            {'id': 'q1', 'kind': 'text', 'text': 'b'},
          ]
        })).hasQuestions,
        isFalse,
      );
    });

    test('a pick that is not an option is dropped, a confirm never has one', () {
      final p = parseGigText(block({
        'items': [
          {'id': 'a', 'kind': 'choice', 'text': 'x', 'options': ['A', 'B'], 'pick': 'C'},
          {'id': 'b', 'kind': 'confirm', 'text': 'y', 'pick': 'yes'},
        ]
      }));
      expect(p.questions!.items[0].pick, isNull);
      expect(p.questions!.items[1].pick, isNull);
    });

    test('numbers and nulls where text is expected do not crash', () {
      final p = parseGigText(block({
        'title': 5,
        'call': 'yes',
        'session_link': null,
        'items': [
          {'id': 'q1', 'kind': 'text', 'text': 'x', 'default': 7},
        ]
      }));
      expect(p.hasQuestions, isTrue);
      expect(p.questions!.call, isFalse);
      expect(p.questions!.sessionUri, isNull);
      expect(p.questions!.items.single.defaultAnswer, '7');
    });

    test('only http and https session links open', () {
      for (final link in ['javascript:alert(1)', 'file:///etc/passwd', 'claude.ai/x', '']) {
        final p = parseGigText(block({
          'session_link': link,
          'items': [
            {'id': 'q1', 'kind': 'confirm', 'text': 'x'}
          ]
        }));
        expect(p.questions!.sessionUri, isNull, reason: link);
      }
    });

    test('a block fenced with another word is not a questions block', () {
      expect(parseGigText('```json\n${jsonEncode(sample())}\n```').hasQuestions, isFalse);
    });
  });

  group('answer lines', () {
    test('writes one machine-readable line', () {
      expect(answerLine('q1', 'Tue'), 'answer q1: Tue');
      expect(answerLine('q2', 'two\nlines  here', spoken: true), 'answer q2: two lines here (said on the call)');
      // A typed "said on the call" cannot pass for a spoken answer.
      expect(answerLine('q2', 'ok (said on the call)'), 'answer q2: ok');
    });

    test('reads lines back, the last one per id winning', () {
      final set = parseQuestionsJson(jsonEncode(sample()))!;
      final a = parseAnswerLines([
        'answer q1: Mon',
        'thanks!\nanswer q2: first (said on the call)',
        'answer q1: Tue\nanswer q2: second',
      ], questions: set);
      expect(a['q1'], const RecordedAnswer('Tue'));
      expect(a['q2'], const RecordedAnswer('second'));
      final b = parseAnswerLines(['answer q2: hello world (said on the call)'], questions: set);
      expect(b['q2'], const RecordedAnswer('hello world', spoken: true));
    });

    test('confirm items and unknown ids are never answered', () {
      final set = parseQuestionsJson(jsonEncode(sample()))!;
      final a = parseAnswerLines(['answer q3: yes', 'answer zz: 1', 'answer q1: Mon'], questions: set);
      expect(a.keys, ['q1']);
      // Without the set, every well-formed line counts.
      expect(parseAnswerLines(['answer q3: yes']).keys, ['q3']);
    });

    test('lines that are not answers are ignored', () {
      expect(parseAnswerLines(['answer q1:', 'Answer q1: x', 'answer: q1', 'I answer q1: x']), isEmpty);
    });
  });

  test('agendaVariables lists every item and never approves confirms', () {
    final set = parseQuestionsJson(jsonEncode(sample()))!;
    final v = agendaVariables(set);
    expect(v['agenda_title'], 'Launch details');
    expect(v['agenda'], contains('q1 (choice): Which day? Options: Mon / Tue. My pick: Tue.'));
    expect(v['agenda'], contains('q2 (text): Any extra words?'));
    expect(v['agenda'], contains('q3 (confirm): Post it on LinkedIn? Never approved on the call'));
  });

  test('agendaNote is what the agent is told when the call connects', () {
    final set = parseQuestionsJson(jsonEncode(sample()))!;
    final note = agendaNote(agendaVariables(set));
    expect(note, startsWith('Agenda from the SideGig app. Title: Launch details.\nItems:\nq1 (choice)'));
    expect(note, contains('q3 (confirm)'));
  });

  test('a call the person started greets them and asks what they want, with no agenda', () {
    expect(greeting('Call with Claude, 14:43', caller: 'Giannis', open: true),
        "Hi Giannis, it's Claude. What would you like to talk about?");
  });

  test('agendaNote starts with who is calling and their local time', () {
    final set = parseQuestionsJson(jsonEncode(sample()))!;
    final when = DateTime(2026, 12, 12, 14, 43);
    final note = agendaNote({...agendaVariables(set), ...callerVariables('Giannis', 'giannis', when)});
    final off = when.timeZoneOffset;
    final sign = off.isNegative ? '-' : '+';
    final hh = (off.inMinutes.abs() ~/ 60).toString().padLeft(2, '0');
    final mm = (off.inMinutes.abs() % 60).toString().padLeft(2, '0');
    expect(note, startsWith('Caller: Giannis (id giannis), signed in to the SideGig app.\n'
        'Their local time when the call started: Saturday 12 December 2026, 14:43 (UTC$sign$hh:$mm).\n'
        'Agenda from the SideGig app. Title: Launch details.'));
  });

  test('agendaNote for a call with no items says it is an open conversation', () {
    final note = agendaNote({'agenda_title': 'Call with Claude, 18:54', 'agenda': ''});
    expect(note, contains('Open conversation'));
    expect(note, contains('Call with Claude, 18:54'));
    expect(note, contains('There are no questions'));
    expect(note, isNot(contains('Items:')));
  });

  test('greeting names the caller and the gig title and never lets a brace through', () {
    expect(greeting('Launch details', caller: 'Kostis'),
        "Hi Kostis, it's your Claude session. I'm calling about: Launch details. Is now a good time?");
    expect(greeting('Launch details', caller: 'Giannis Papadopoulos'), startsWith("Hi Giannis, it's your Claude session."));
    expect(greeting('Launch details'), startsWith("Hi, it's your Claude session."));
    expect(greeting('x', caller: '{{system__x}}'), isNot(contains('{')));
    expect(greeting(''), contains('I have a few questions.'));
    expect(greeting('Use {{name}} now'), isNot(contains('{')));
    expect(greeting('x' * 300).length, lessThan(260));
  });

  group('deep links', () {
    test('open a gig, with or without the call screen', () {
      expect(parseDeepLink('#/gig/2026-11-29-launch-ab12'), const DeepLink(gigId: '2026-11-29-launch-ab12'));
      expect(parseDeepLink('/gig/abc/call'), const DeepLink(gigId: 'abc', call: true));
      expect(parseDeepLink('gig/abc/'), const DeepLink(gigId: 'abc'));
      expect(parseDeepLink('#/gig/abc/call/'), const DeepLink(gigId: 'abc', call: true));
    });

    test('anything else is no link', () {
      for (final bad in [null, '', '#', '#/', '/gig/', '/gig//call', '/gig/a b', '/gig/a/b', '/gig/abc/other', '/agents/x', '#/gig/../x/call', '/gig/..']) {
        expect(parseDeepLink(bad), isNull, reason: '$bad');
      }
    });
  });
}
