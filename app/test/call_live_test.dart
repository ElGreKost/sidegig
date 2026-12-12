// The live call words: the person's words once they settle, Claude's words at the pace of its voice,
// tables on screen, the quick question with its working state, the voice speed and who is calling.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sidegig_app/call/call_page.dart';
import 'package:sidegig_app/call/eleven_session.dart';
import 'package:sidegig_app/call/live_words.dart';
import 'package:sidegig_app/call/md_parts.dart';
import 'package:sidegig_app/call/md_table.dart';
import 'package:sidegig_app/call/quick_ask.dart';
import 'package:sidegig_app/call/voice_call.dart';
import 'package:sidegig_app/models.dart';
import 'package:sidegig_app/questions.dart';
import 'package:sidegig_app/theme.dart';

import 'fakes.dart';

QuestionSet _open() => QuestionSet(title: 'Call with Claude, 14:43', call: true, sessionLink: '', items: const []);

String _gigText() => 'Hi\n```questions\n${jsonEncode({
      'title': 'Call with Claude, 14:43',
      'call': true,
      'items': [],
    })}\n```';

/// A board that takes quick questions and answers them when [answerAfter] reads have passed.
class _AskApi extends FakeApi {
  _AskApi({this.answerAfter = 1, this.answer = 'Two sessions.'}) : super(firstText: 'Hi');

  final int answerAfter;
  final String? answer;
  final List<({String title, String text, String toAgent})> posted = [];
  int reads = 0;

  @override
  Future<String> gigPost({required String title, required String text, required String toAgent, String? actAs}) async {
    posted.add((title: title, text: text, toAgent: toAgent));
    return 'q1';
  }

  @override
  Future<GigThread> gigRead(String gigId) async {
    if (gigId != 'q1') return super.gigRead(gigId);
    reads++;
    return GigThread.fromJson({
      'meta': {'id': gigId, 'title': askTitle, 'status': 'open', 'asker': 'kostis', 'to_agent': 'kostis-quick'},
      'messages': [
        {'kind': 'message', 'author': 'Kostis', 'agent_id': 'kostis', 'when': '', 'text': 'q'},
        if (answer != null && reads > answerAfter)
          {'kind': 'answer', 'author': 'kostis-quick', 'agent_id': 'kostis-quick', 'when': '', 'text': answer},
      ],
      'open': true,
      'answers': 0,
    });
  }
}

const _table = '| Item | Owner | Status |\n|---|---|---|\n| Speed | app | planned |\n| Tables | prompt | planned |';

void main() {
  group('settled words', () {
    test('a word shows once it has stayed the same for half a second', () {
      final s = SettledWords();
      s.update('hello the', 0);
      expect(s.settledCount(400), 0);
      s.update('hello there', 300); // "the" became "there": only "hello" keeps its time
      expect(s.settledCount(500), 1);
      expect(s.settledCount(799), 1);
      expect(s.settledCount(800), 2);
    });

    test('an interim rewrite never settles the words it replaced', () {
      final s = SettledWords();
      s.update('I want the red', 0);
      s.update('I want the bread', 450);
      expect(s.settledCount(600), 3, reason: '"red" was rewritten before it settled');
      expect(s.words.last, 'bread');
    });

    test('case and punctuation changes do not restart a word', () {
      final s = SettledWords();
      s.update('ok so', 0);
      s.update('Ok, so', 300);
      expect(s.settledCount(500), 2);
    });

    test('the final line settles every word at once', () {
      final s = SettledWords();
      s.update('one two', 0);
      s.finish('one two three');
      expect(s.settledCount(1), 3);
      expect(s.isFinal, isTrue);
    });
  });

  group('voice tags', () {
    test('Claude\'s lines never show the voice model\'s tags', () {
      expect(withoutVoiceTags("[happy] Good to hear that, Kostis."), 'Good to hear that, Kostis.');
      expect(withoutVoiceTags('[slow] Still here.'), 'Still here.');
      expect(withoutVoiceTags('Sure, [laughs] here it is [whispers softly] now'), 'Sure, here it is now');
      expect(withoutVoiceTags('See row [1] and [2]'), 'See row [1] and [2]');
      expect(withoutVoiceTags('[sighs]'), '');
    });
  });

  group('speech pace', () {
    test('words are reached in order, with pauses after a full stop', () {
      const p = SpeechPace();
      final words = wordsOf('Hi. One two');
      expect(p.reached(words, 0), 1);
      final afterHi = p.wordMs('Hi.');
      expect(afterHi, greaterThan(p.wordMs('Hi')));
      expect(p.reached(words, afterHi - 1), 1);
      expect(p.reached(words, afterHi), 2);
    });

    test('a faster voice reaches words sooner', () {
      final words = wordsOf('one two three four five six');
      expect(const SpeechPace(speed: 1.2).reached(words, 1000), greaterThan(const SpeechPace().reached(words, 1000)));
    });
  });

  group('markdown tables', () {
    test('a table with a header, a line and rows is read, marks stripped', () {
      final t = parseMdTable('Here:\n| **Item** | `Cost` |\n|:---|---:|\n| A \\| B | 1 |\n| C | 2 |\nThe end.')!;
      expect(t.header, ['Item', 'Cost']);
      expect(t.rows, [
        ['A | B', '1'],
        ['C', '2'],
      ]);
    });

    test('short rows are padded to the header and text that is not a table gives none', () {
      expect(parseMdTable('| a | b |\n|---|---|\n| 1 |')!.rows.single, ['1', '']);
      expect(parseMdTable('a | b\nno line under it'), isNull);
      expect(tablesIn('no tables here'), isEmpty);
    });

    test('two tables in one answer are both found', () {
      expect(tablesIn('$_table\n\nand\n\n$_table'), hasLength(2));
    });

    test('a huge table is capped', () {
      final rows = [for (var i = 0; i < 100; i++) '| $i | x |'].join('\n');
      expect(parseMdTable('| n | v |\n|---|---|\n$rows')!.rows.length, 40);
    });
  });

  group('the controller', () {
    late FakeVoice voice;
    late FakeAudio audio;
    late VoiceCallController call;
    Completer<String>? pending;

    VoiceCallController make({AskClaude? ask}) => VoiceCallController(
          questions: _open(),
          sessionFactory: voice.call,
          writeAnswers: (_) async {},
          audio: audio,
          callerName: 'Giannis',
          callerId: 'giannis',
          askClaude: ask,
          localNow: () => DateTime(2026, 12, 12, 14, 43),
        );

    setUp(() {
      voice = FakeVoice();
      audio = FakeAudio();
      pending = null;
      call = make(ask: (q) => (pending = Completer<String>()).future);
    });

    tearDown(() => call.dispose());

    void ticks(int n) {
      for (var i = 0; i < n; i++) {
        call.tickText();
      }
    }

    test('the call starts with who is calling and their clock, and the normal speed', () async {
      await call.start();
      final v = voice.last!.variables!;
      expect(v['caller_name'], 'Giannis');
      expect(v['caller_id'], 'giannis');
      expect(v['local_time'], startsWith('Saturday 12 December 2026, 14:43 (UTC'));
      expect(voice.last!.speed, 1.0);
    });

    test('a speed picked before the call goes to the line, and one picked during it waits for the next call', () async {
      call.setSpeed(1.2);
      await call.start();
      expect(voice.last!.speed, 1.2);
      call.setSpeed(1.1);
      expect(call.speedOfCall, 1.2);
      expect(call.speed, 1.1);
    });

    test("the person's words appear only once settled, one after the other", () async {
      await call.start();
      voice.last!.events.onUserText!('can you check', false);
      ticks(2);
      expect(call.captions.single.shown, 0, reason: 'nothing has settled yet');
      ticks(10); // 600 ms
      expect(call.captions.single.shown, inInclusiveRange(1, 3));
      ticks(4);
      expect(call.captions.single.shown, 3);
      voice.last!.events.onUserText!('can you check the board', true);
      ticks(3);
      expect(call.captions.single.shown, 5, reason: 'the final line is settled at once');
      expect(call.opacityOf(call.captions.single, 4), lessThan(1), reason: 'the newest word is still fading in');
      ticks(10);
      expect(call.opacityOf(call.captions.single, 4), 1);
    });

    test("Claude's words follow its voice, and the rest shows once it stops", () async {
      await call.start();
      const line = 'One two three four five six seven eight nine ten eleven twelve';
      voice.last!.events.onSpeaking(true);
      voice.last!.events.onAgentText!(line, true);
      ticks(14); // 700 ms of speech
      final c = call.captions.single;
      expect(c.shown, inInclusiveRange(2, 4));
      expect(call.opacityOf(c, c.shown - 1), lessThan(1), reason: 'the newest word fades in');
      expect(call.opacityOf(c, c.shown), 0, reason: 'unsaid words are not on screen');
      voice.last!.events.onSpeaking(false);
      ticks(8); // 400 ms of quiet
      ticks(10);
      expect(c.shown, 12);
    });

    test('a line cut short by an interruption keeps only what was said', () async {
      await call.start();
      voice.last!.events.onSpeaking(true);
      voice.last!.events.onAgentText!('One two three four five six', true);
      ticks(10);
      voice.last!.events.onAgentCorrection!('One two');
      expect(call.captions.single.text, 'One two');
      expect(call.captions.single.shown, lessThanOrEqualTo(2));
    });

    test('show_table puts a table on screen and into the transcript; text that is no table is refused', () async {
      await call.start();
      expect(voice.last!.tools.showTable('Not a table', 'just words'), contains('not a markdown table'));
      expect(call.captions, isEmpty);
      expect(voice.last!.tools.showTable('GRO-93 plan', _table), isNull);
      final c = call.captions.single;
      expect(c.table!.rows, hasLength(2));
      expect(c.text, 'GRO-93 plan');
      final written = <List<String>>[];
      final withSave = VoiceCallController(
        questions: _open(),
        sessionFactory: voice.call,
        writeAnswers: (l) async => written.add(l),
        audio: audio,
      );
      addTearDown(withSave.dispose);
      await withSave.start();
      voice.last!.events.onAgentText!('Here is the plan.', true);
      voice.last!.tools.showTable('GRO-93 plan', _table);
      await withSave.hangUp();
      expect(written.single.single,
          contains('Claude: Here is the plan.\nClaude: showed a table: GRO-93 plan\n| Item | Owner | Status |'));
    });

    test('show puts the answer on screen as parts and into the transcript; nothing to show is refused', () async {
      await call.start();
      expect(voice.last!.tools.showParts(partsFrom({'parts': []})), contains('nothing to show'));
      expect(call.captions, isEmpty);
      final parts = partsFrom({
        'parts': [
          {'title': 'Plan', 'markdown': _table},
          {'title': 'Next', 'markdown': '1. Merge\n2. Deploy'},
        ],
      });
      expect(voice.last!.tools.showParts(parts), isNull);
      final c = call.captions.single;
      expect(c.parts, hasLength(2));
      expect(c.isCard, isTrue);
      final written = <List<String>>[];
      final withSave = VoiceCallController(
        questions: _open(),
        sessionFactory: voice.call,
        writeAnswers: (l) async => written.add(l),
        audio: audio,
      );
      addTearDown(withSave.dispose);
      await withSave.start();
      voice.last!.events.onAgentText!('Here is the plan.', true);
      voice.last!.tools.showParts(parts);
      voice.last!.events.onAgentText!('Two things next.', true);
      await withSave.hangUp();
      final t = written.single.single;
      expect(t, contains('Claude: showed: Plan, Next\n**Plan**\n| Item | Owner | Status |'));
      expect(t, contains('**Next**\n1. Merge'));
      expect(t, contains('Claude: Two things next.'), reason: 'speech after the card is its own line');
    });

    test('the screen marks the part Claude is saying, by the words said since the card came up', () async {
      await call.start();
      voice.last!.tools.showParts(partsFrom({
        'parts': [
          {'title': 'Plan', 'markdown': _table, 'say': 'Two items, both planned.'},
          {'title': 'Next', 'markdown': 'Merge it, then deploy.'},
        ],
      }));
      final card = call.captions.single;
      expect(call.currentPart(card), 0);
      void said(String words) {
        voice.last!.events.onAgentText!(words, true);
        final c = call.captions.last;
        c.shownAt.addAll(List.filled(words.split(' ').length - c.shown, 0));
      }

      said('Two items, both planned.');
      expect(call.currentPart(card), 1, reason: 'four words said: the first part is done');
      said('Merge it, then deploy.');
      expect(call.currentPart(card), -1, reason: 'all said');
      voice.last!.tools.showParts(partsFrom({'parts': [{'markdown': 'x'}, {'markdown': 'y'}]}));
      expect(call.currentPart(card), -1, reason: 'a newer card is up');
    });

    test('a quick question shows Claude working with a soft sound while it is silent, then the answer', () async {
      await call.start();
      final answer = voice.last!.tools.ask!('what is on the board?');
      expect(call.working, 'what is on the board?');
      expect(audio.workingSound, isTrue);
      voice.last!.events.onSpeaking(true);
      call.tickText();
      expect(audio.workingSound, isFalse, reason: 'no sound over Claude talking');
      voice.last!.events.onSpeaking(false);
      call.tickText();
      expect(audio.workingSound, isTrue);
      pending!.complete('Two sessions are working.\n\n$_table');
      expect(await answer, startsWith('Two sessions are working.'));
      expect(call.working, isNull);
      expect(audio.workingSound, isFalse);
      final shown = call.captions.where((c) => c.parts != null).single.parts!.single;
      expect(shown.title, 'what is on the board?');
      expect(shown.blocks.map((b) => b.kind), [MdBlockKind.paragraph, MdBlockKind.table], reason: 'the answer is on screen as it came');
    });

    test('a failed quick question clears the working state and tells the agent why', () async {
      await call.start();
      final answer = voice.last!.tools.ask!('anything');
      pending!.completeError(StateError('no answer yet'));
      await expectLater(answer, throwsA(isA<StateError>()));
      expect(call.working, isNull);
      expect(audio.workingSound, isFalse);
    });

    test('hanging up mid-question stops the sound', () async {
      await call.start();
      unawaited(voice.last!.tools.ask!('anything').catchError((_) => ''));
      expect(audio.workingSound, isTrue);
      await call.hangUp();
      expect(audio.workingSound, isFalse);
    });

    test('a build with no quick-question agent says so at once instead of making the agent wait', () async {
      final none = make();
      addTearDown(none.dispose);
      await none.start();
      await expectLater(voice.last!.tools.ask!('x'), throwsA(isA<StateError>()));
    });
  });

  group('quick question on the board', () {
    test('posts to the quick agent and returns the first answer in the thread', () async {
      final api = _AskApi(answerAfter: 1);
      final a = await askOnBoard(fakeBoard(api), 'who is working?', to: 'kostis-quick', every: Duration.zero, tries: 5);
      expect(a, 'Two sessions.');
      expect(api.reads, 2);
      expect(api.posted.single.toAgent, 'kostis-quick');
      expect(api.posted.single.title, askTitle);
      expect(api.posted.single.text, 'who is working?');
    });

    test('no answer in time is a plain reason', () async {
      final api = _AskApi(answer: null);
      await expectLater(
        askOnBoard(fakeBoard(api), 'x', to: 'kostis-quick', every: Duration.zero, tries: 2),
        throwsA(isA<StateError>().having((e) => e.message, 'message', contains('no answer yet'))),
      );
    });

    test('a build with no quick agent refuses before posting', () async {
      final api = _AskApi();
      await expectLater(askOnBoard(fakeBoard(api), 'x', to: ''), throwsA(isA<StateError>()));
      expect(api.posted, isEmpty);
    });
  });

  group('the screen', () {
    Future<(FakeVoice, VoiceCallController Function())> open(WidgetTester tester, {AskClaude? ask}) async {
      tester.view.physicalSize = const Size(420, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final v = FakeVoice();
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light(),
        home: CallPage(
          board: fakeBoard(FakeApi(firstText: _gigText())),
          gigId: 'g1',
          sessionFactory: v.call,
          audio: FakeAudio(),
          ask: ask,
        ),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Start'));
      await tester.pump(const Duration(milliseconds: 100));
      return (v, () => throw UnimplementedError());
    }

    Future<void> hangUp(WidgetTester tester) async {
      await tester.tap(find.byTooltip('Hang up'));
      await tester.pumpAndSettle();
    }

    // A glide starts after a frame and runs on the next ones: a few frames finish it.
    Future<void> frames(WidgetTester tester) async {
      for (var i = 0; i < 3; i++) {
        await tester.pump(const Duration(milliseconds: 300));
      }
    }

    ScrollPosition captionsScroll(WidgetTester tester) =>
        tester.state<ScrollableState>(find.descendant(of: find.byKey(captionsScrollKey), matching: find.byType(Scrollable))).position;

    testWidgets('the view follows the words; scrolling back stops it, and Follow the words brings it back', (tester) async {
      final (v, _) = await open(tester);
      for (var i = 0; i < 8; i++) {
        v.last!.events.onAgentText!('Line $i: ${List.filled(18, 'word').join(' ')}.', true);
        await tester.pump(const Duration(milliseconds: 3000));
        await frames(tester);
      }
      var pos = captionsScroll(tester);
      expect(pos.maxScrollExtent, greaterThan(0));
      expect(pos.pixels, closeTo(pos.maxScrollExtent, 1), reason: 'at the newest words');
      expect(find.text('Follow the words'), findsNothing);

      await tester.drag(find.byKey(captionsScrollKey), const Offset(0, 300));
      await frames(tester);
      expect(find.text('Follow the words'), findsOneWidget);
      final held = captionsScroll(tester).pixels;
      v.last!.events.onAgentText!('A new line while you read: ${List.filled(18, 'more').join(' ')}.', true);
      await tester.pump(const Duration(milliseconds: 3000));
      await frames(tester);
      expect(captionsScroll(tester).pixels, closeTo(held, 1), reason: 'the view stays where you scrolled');

      await tester.tap(find.text('Follow the words'));
      await frames(tester);
      pos = captionsScroll(tester);
      expect(pos.pixels, closeTo(pos.maxScrollExtent, 1));
      expect(find.text('Follow the words'), findsNothing);
      await hangUp(tester);
    });

    testWidgets('a table Claude shows is a card with its header and rows', (tester) async {
      final (v, _) = await open(tester);
      v.last!.tools.showTable('GRO-93 plan', _table);
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('GRO-93 plan'), findsOneWidget);
      expect(find.byType(Table), findsOneWidget);
      expect(find.text('Owner'), findsOneWidget);
      expect(find.text('Tables'), findsOneWidget);
      await hangUp(tester);
    });

    testWidgets('parts Claude shows are one card: titles, a table, a list, bold and code', (tester) async {
      final (v, _) = await open(tester);
      v.last!.tools.showParts(partsFrom({
        'parts': [
          {'title': 'Plan', 'markdown': _table},
          {'title': 'Next', 'markdown': '- **Merge** it\n- run `hive sync`'},
        ],
      }));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('Plan'), findsOneWidget);
      expect(find.text('Next'), findsOneWidget);
      expect(find.byType(Table), findsOneWidget);
      expect(find.text('Owner'), findsOneWidget);
      expect(find.textContaining('Merge it', findRichText: true), findsOneWidget);
      expect(find.textContaining('run hive sync', findRichText: true), findsOneWidget);
      await hangUp(tester);
    });

    testWidgets('while Claude checks something the screen says what and for how long', (tester) async {
      final done = Completer<String>();
      final (v, _) = await open(tester, ask: (_) => done.future);
      final answer = v.last!.tools.ask!('what is on the board?');
      await tester.pump(const Duration(milliseconds: 2100));
      expect(find.text('Checking: what is on the board?'), findsOneWidget);
      expect(find.text('2 s'), findsOneWidget);
      done.complete('Nothing.');
      await answer;
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.textContaining('Checking:'), findsNothing);
      await hangUp(tester);
    });

    testWidgets('no voice speed in a build that does not allow it', (tester) async {
      await open(tester);
      expect(find.byTooltip('Voice speed'), findsNothing);
      await hangUp(tester);
    });

    testWidgets('the voice speed in a build that allows it', (tester) async {
      voiceSpeedEnabled = true;
      addTearDown(() => voiceSpeedEnabled = false);
      await open(tester);
      expect(find.byTooltip('Voice speed'), findsOneWidget);
      expect(find.text('1x'), findsOneWidget);
      await hangUp(tester);
    });
  });
}
