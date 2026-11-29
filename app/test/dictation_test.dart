// Answering by speech: the mic in every answer box, the EL/EN toggle, and the fallback line.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sidegig_app/dictation.dart';
import 'package:sidegig_app/question_cards.dart';
import 'package:sidegig_app/questions.dart';
import 'package:sidegig_app/theme.dart';

import 'fake_dictation.dart';

final _json = {
  'title': 'Launch details',
  'items': [
    {'id': 'q1', 'kind': 'choice', 'text': 'Which day?', 'options': ['Mon', 'Tue', 'Wed'], 'pick': 'Tue'},
    {'id': 'q2', 'kind': 'text', 'text': 'Any extra words?'},
  ],
};

void main() {
  final set = parseQuestionsJson(jsonEncode(_json))!;
  final sent = <String>[];

  Widget cards({bool dictate = true}) => MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: QuestionCards(
              questions: set,
              answers: const {},
              enabled: true,
              dictate: dictate,
              onAnswer: (item, a) async => sent.add('${item.id}: $a'),
              onConfirmInClaude: (_) {},
            ),
          ),
        ),
      );

  setUp(sent.clear);

  Future<void> toTextStep(WidgetTester tester) async {
    await tester.tap(find.text('Mon'));
    await tester.pumpAndSettle();
  }

  group('mic in the answer box', () {
    testWidgets('a text question has a mic and the EL/EN toggle; tapping starts, partial words fill the box live, final stays editable', (tester) async {
      final d = FakeDictation();
      Dictation.instance = d;
      await tester.pumpWidget(cards());
      await toTextStep(tester);
      expect(find.byTooltip('Talk to answer'), findsOneWidget);
      expect(find.text('EL'), findsOneWidget);
      expect(find.text('EN'), findsOneWidget);

      await tester.tap(find.byTooltip('Talk to answer'));
      await tester.pump();
      expect(find.byTooltip('Stop listening'), findsOneWidget);
      expect(find.text('Listening...'), findsOneWidget);

      d.say('post it on');
      await tester.pump();
      expect(find.text('post it on'), findsOneWidget);
      d.say('post it on Friday', isFinal: true);
      await tester.pump();
      expect(find.text('post it on Friday'), findsOneWidget);

      // Tap again stops; the words stay and can be edited before sending.
      await tester.tap(find.byTooltip('Stop listening'));
      await tester.pump();
      expect(d.owner, isNull);
      await tester.enterText(find.byType(TextField), 'post it on Friday morning');
      await tester.tap(find.byTooltip('Send'));
      await tester.pumpAndSettle();
      expect(sent.last, 'q2: post it on Friday morning');
    });

    testWidgets('a second dictation adds to what is already in the box', (tester) async {
      final d = FakeDictation();
      Dictation.instance = d;
      await tester.pumpWidget(cards());
      await toTextStep(tester);
      await tester.enterText(find.byType(TextField), 'hello');
      await tester.tap(find.byTooltip('Talk to answer'));
      await tester.pump();
      d.say('there', isFinal: true);
      await tester.pump();
      expect(find.text('hello there'), findsOneWidget);
    });

    testWidgets('the choice question has its own box with a mic, and a spoken answer posts as typed', (tester) async {
      final d = FakeDictation();
      Dictation.instance = d;
      await tester.pumpWidget(cards());
      expect(find.text('Or write your own'), findsOneWidget);
      await tester.tap(find.byTooltip('Talk to answer'));
      await tester.pump();
      d.say('Saturday', isFinal: true);
      await tester.pump();
      await tester.tap(find.byTooltip('Send'));
      await tester.pumpAndSettle();
      expect(sent, ['q1: Saturday']);
      expect(d.owner, isNull);
    });

    testWidgets('sending while listening stops the listening', (tester) async {
      final d = FakeDictation();
      Dictation.instance = d;
      await tester.pumpWidget(cards());
      await toTextStep(tester);
      await tester.tap(find.byTooltip('Talk to answer'));
      await tester.pump();
      d.say('yes please', isFinal: true);
      await tester.pump();
      await tester.tap(find.byTooltip('Send'));
      await tester.pumpAndSettle();
      expect(d.owner, isNull);
      expect(sent.last, 'q2: yes please');
    });
  });

  group('language toggle', () {
    testWidgets('picking EL listens in Greek', (tester) async {
      final d = FakeDictation(startLang: 'en');
      Dictation.instance = d;
      await tester.pumpWidget(cards());
      await tester.tap(find.text('EL'));
      await tester.pump();
      expect(d.lang, 'el');
      await tester.tap(find.byTooltip('Talk to answer'));
      await tester.pump();
      expect(d.started, ['el']);
    });

    test('the tags the recognizer gets', () {
      expect(Dictation.localeFor('el'), 'el-GR');
      expect(Dictation.localeFor('en'), 'en-US');
    });

    test('the choice is remembered', () async {
      SharedPreferences.setMockInitialValues({});
      final a = SpeechDictation();
      await a.setLang('el');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('dictation_lang'), 'el');
      // A fresh start reads it back (no speech engine in tests, so only the language is checked).
      final b = SpeechDictation();
      await b.check();
      expect(b.lang, 'el');
      expect(b.available, isFalse);
    });

    test('with nothing remembered, Greek on a Greek device and English on any other', () {
      expect(Dictation.defaultLang(const Locale('el', 'GR')), 'el');
      expect(Dictation.defaultLang(const Locale('de', 'DE')), 'en');
      expect(Dictation.defaultLang(const Locale('en', 'US')), 'en');
    });
  });

  group('no speech recognition here', () {
    testWidgets('the mic and toggle are hidden and one line says what to do', (tester) async {
      Dictation.instance = FakeDictation(isAvailable: false);
      await tester.pumpWidget(cards());
      await toTextStep(tester);
      expect(find.byTooltip('Talk to answer'), findsNothing);
      expect(find.text('EL'), findsNothing);
      expect(find.text('Use the mic on your keyboard to talk instead.'), findsOneWidget);
      // Typing still works.
      await tester.enterText(find.byType(TextField), 'typed');
      await tester.tap(find.byTooltip('Send'));
      await tester.pumpAndSettle();
      expect(sent.last, 'q2: typed');
    });

    testWidgets('while a call has the microphone the cards show no mic and no line', (tester) async {
      Dictation.instance = FakeDictation();
      await tester.pumpWidget(cards(dictate: false));
      expect(find.byTooltip('Talk to answer'), findsNothing);
      expect(find.text('Use the mic on your keyboard to talk instead.'), findsNothing);
    });
  });
}
