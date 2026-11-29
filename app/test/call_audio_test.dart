// Audio on the call: unlocked inside the tap, the "Tap to hear Claude" button when the browser holds the
// voice back, the output picker, the wave, and the level signals.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sidegig_app/call/audio_output.dart';
import 'package:sidegig_app/call/call_page.dart';
import 'package:sidegig_app/call/voice_call.dart';
import 'package:sidegig_app/call/voice_glow.dart';
import 'package:sidegig_app/questions.dart';
import 'package:sidegig_app/theme.dart';

import 'fakes.dart';

QuestionSet _questions() => parseQuestionsJson(jsonEncode({
      'title': 'Launch details',
      'items': [
        {'id': 'q1', 'kind': 'text', 'text': 'Any words?'},
      ],
    }))!;

String _gigText() => 'Hi\n```questions\n${jsonEncode({
      'title': 'Launch details',
      'items': [
        {'id': 'q1', 'kind': 'text', 'text': 'Any words?'},
      ],
    })}\n```';

void main() {
  late FakeAudio audio;
  late FakeVoice voice;
  late VoiceCallController call;

  setUp(() {
    audio = FakeAudio();
    voice = FakeVoice();
    call = VoiceCallController(
      questions: _questions(),
      sessionFactory: voice.call,
      writeAnswers: (_) async {},
      audio: audio,
    );
  });

  tearDown(() => call.dispose());

  test('audio is unlocked first thing in Start, before the line is even built', () async {
    var unlockedWhenBuilt = false;
    final c = VoiceCallController(
      questions: _questions(),
      sessionFactory: (tools, events) {
        unlockedWhenBuilt = audio.calls.contains('unlock');
        return FakeSession(tools, events);
      },
      writeAnswers: (_) async {},
      audio: audio,
    );
    await c.start();
    expect(unlockedWhenBuilt, isTrue);
    expect(audio.calls.take(1), ['unlock']);
    expect(audio.calls, containsAll(['meters', 'play']));
    c.dispose();
  });

  test('a voice held back for two checks shows the tap button, and a tap plays it', () async {
    audio.state = AgentAudio.blocked;
    await call.start();
    expect(call.audioBlocked, isFalse);
    await Future<void>.delayed(const Duration(milliseconds: 1400));
    expect(call.audioBlocked, isTrue);
    audio.allowPlay = true;
    await call.hearClaude();
    expect(call.audioBlocked, isFalse);
    expect(call.agentAudio, AgentAudio.playing);
  });

  test('a voice that plays never shows the button', () async {
    await call.start();
    await Future<void>.delayed(const Duration(milliseconds: 1400));
    expect(call.audioBlocked, isFalse);
  });

  test('the mic level follows the microphone or the voice activity score, and is zero when muted', () async {
    await call.start();
    expect(call.micLevel, 0);
    audio.mic = 0.4;
    expect(call.micLevel, closeTo(0.4, 0.001));
    audio.mic = 0;
    voice.last!.events.onVad!(0.9);
    expect(call.micLevel, greaterThan(0.5));
    await call.toggleMute();
    expect(call.micLevel, 0);
    audio.agent = 0.3;
    expect(call.agentLevel, closeTo(0.3, 0.001));
  });

  test('hanging up stops the meters', () async {
    await call.start();
    await call.hangUp();
    expect(audio.calls.last, 'stop');
  });

  group('screen', () {
    Future<(FakeAudio, FakeVoice)> openCall(WidgetTester tester, {AudioRoutes? routes, AgentAudio state = AgentAudio.playing}) async {
      tester.view.physicalSize = const Size(900, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final a = FakeAudio()..state = state;
      if (routes != null) a.routesNow = routes;
      final v = FakeVoice();
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light(),
        home: CallPage(board: fakeBoard(FakeApi(firstText: _gigText())), gigId: 'g1', sessionFactory: v.call, audio: a),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Start'));
      // The glow breathes for as long as the call is live, so this never settles: pump by hand.
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      return (a, v);
    }

    Future<void> hangUp(WidgetTester tester) async {
      await tester.tap(find.byTooltip('Hang up'));
      await tester.pumpAndSettle();
    }

    testWidgets('the blocked voice shows a big Tap to hear Claude and it plays on tap', (tester) async {
      final (a, _) = await openCall(tester, state: AgentAudio.blocked);
      expect(find.text('Tap to hear Claude'), findsNothing, reason: 'not before two checks');
      await tester.pump(const Duration(milliseconds: 1400));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Tap to hear Claude'), findsOneWidget);
      expect(find.textContaining("holding Claude's voice back"), findsOneWidget);
      a.allowPlay = true;
      await tester.tap(find.text('Tap to hear Claude'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Tap to hear Claude'), findsNothing);
      await hangUp(tester);
    });

    testWidgets('the sound sheet lists only the routes that work, and choosing calls the audio layer', (tester) async {
      final (a, _) = await openCall(
        tester,
        routes: const AudioRoutes(
          canChoose: true,
          routes: [AudioRoute('speaker', 'Loudspeaker'), AudioRoute('earpiece', 'Earpiece'), AudioRoute('bluetooth', 'Bluetooth')],
          selectedId: 'speaker',
        ),
      );
      await tester.tap(find.byTooltip('Sound output'));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.textContaining("Claude's voice is on"), findsOneWidget);
      expect(find.text('Loudspeaker'), findsOneWidget);
      expect(find.text('Earpiece'), findsOneWidget);
      expect(find.text('Bluetooth'), findsOneWidget);
      await tester.tap(find.text('Earpiece'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(a.chosen, 'earpiece');
      await tester.tapAt(const Offset(10, 10)); // closes the sheet
      await tester.pump(const Duration(milliseconds: 500));
      await hangUp(tester);
    });

    testWidgets('when the browser cannot choose, the sheet says so in plain words and lists nothing', (tester) async {
      await openCall(tester, routes: const AudioRoutes(note: 'This browser does not let a web page choose where the sound plays.'));
      await tester.tap(find.byTooltip('Sound output'));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.textContaining('does not let a web page choose'), findsOneWidget);
      expect(find.text('Sound from'), findsNothing);
      await tester.tapAt(const Offset(10, 10));
      await tester.pump(const Duration(milliseconds: 500));
      await hangUp(tester);
    });

    testWidgets('captions: Claude as large text, what you said as a bubble, both from the line', (tester) async {
      final (_, v) = await openCall(tester);
      v.last!.events.onAgentText!("Hi Kostis, it's your Claude session.", true);
      v.last!.events.onUserText!('Now is fine', false);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Now is fine'), findsOneWidget);
      v.last!.events.onUserText!('Now is fine, go ahead', true);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Now is fine'), findsNothing, reason: 'the live line is replaced by the final one');
      expect(find.text('Now is fine, go ahead'), findsOneWidget);
      // Claude's whole line streams in at speaking pace: after enough time every word is there.
      await tester.pump(const Duration(milliseconds: 3000));
      // The part already said is the whole line, with nothing held back.
      final said = <String>[];
      void walk(InlineSpan span) {
        if (span is! TextSpan) return;
        final kids = span.children ?? const <InlineSpan>[];
        if (kids.length == 2) said.add('${kids[0].toPlainText()}|${kids[1].toPlainText()}');
        kids.forEach(walk);
      }

      for (final r in tester.widgetList<RichText>(find.byType(RichText))) {
        walk(r.text);
      }
      expect(said, ["Hi Kostis, it's your Claude session.|"]);
      await hangUp(tester);
    });
  });

  group('streaming reveal', () {
    testWidgets("Claude's newest line shows word by word, then all of it once Claude stops talking", (tester) async {
      tester.view.physicalSize = const Size(900, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final v = FakeVoice();
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light(),
        home: CallPage(board: fakeBoard(FakeApi(firstText: _gigText())), gigId: 'g1', sessionFactory: v.call, audio: FakeAudio()),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Start'));
      await tester.pump(const Duration(milliseconds: 100));
      const line = 'One two three four five six seven eight nine ten eleven twelve';
      v.last!.events.onSpeaking(true);
      v.last!.events.onAgentText!(line, true);
      List<String> said() {
        final out = <String>[];
        void walk(InlineSpan span) {
          if (span is! TextSpan) return;
          final kids = span.children ?? const <InlineSpan>[];
          if (kids.length == 2) out.add('${kids[0].toPlainText()}|${kids[1].toPlainText()}');
          kids.forEach(walk);
        }

        for (final r in tester.widgetList<RichText>(find.byType(RichText))) {
          walk(r.text);
        }
        return out;
      }

      await tester.pump(const Duration(milliseconds: 700));
      expect(said().single.split('|').first.split(' ').length, lessThan(12), reason: 'not all said yet');
      expect(said().single.split('|').last, isNotEmpty);
      // Claude stops: the rest is shown at once, with no new event needed to trigger it.
      v.last!.events.onSpeaking(false);
      await tester.pump(const Duration(milliseconds: 1500));
      await tester.pump(const Duration(milliseconds: 400));
      expect(said().single, '$line|');
      await tester.tap(find.byTooltip('Hang up'));
      await tester.pumpAndSettle();
    });
  });

  group('a call that never starts', () {
    test('a limit refusal before the first word says the limit, and resets at 02:00 Athens', () async {
      await call.start();
      voice.last!.events.onDisconnect('This AI agent has reached its daily limit. (code 4300)');
      await Future<void>.delayed(Duration.zero);
      expect(call.phase, CallPhase.failed);
      expect(call.error, "Today's call limit is used up. It resets at 02:00 Athens time.");
      expect(call.failReason, isNull);
    });

    test('any other early close is "did not start", with the SDK reason kept as small text', () async {
      await call.start();
      voice.last!.events.onError('The line had a problem. websocket closed');
      voice.last!.events.onDisconnect('agent closed the room');
      await Future<void>.delayed(Duration.zero);
      expect(call.phase, CallPhase.failed);
      expect(call.error, "The call didn't start.");
      expect(call.failReason, contains('agent closed the room'));
    });

    test('a close after Claude spoke is an ordinary end, and a hang-up before it is too', () async {
      await call.start();
      voice.last!.events.onAgentText!('Hi.', true);
      voice.last!.events.onDisconnect('done');
      await Future<void>.delayed(Duration.zero);
      expect(call.phase, CallPhase.ended);
      await call.start();
      await call.hangUp();
      expect(call.phase, CallPhase.ended);
      expect(call.error, isNull);
    });

    testWidgets('the screen says it did not start, keeps the questions, and never claims anything was saved', (tester) async {
      tester.view.physicalSize = const Size(900, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final v = FakeVoice();
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light(),
        home: CallPage(board: fakeBoard(FakeApi(firstText: _gigText())), gigId: 'g1', sessionFactory: v.call, audio: FakeAudio()),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Start'));
      await tester.pump(const Duration(milliseconds: 100));
      v.last!.events.onDisconnect('agent closed the room');
      await tester.pumpAndSettle();
      expect(find.text("The call didn't start."), findsWidgets);
      expect(find.text('agent closed the room'), findsOneWidget);
      expect(find.textContaining('What you said is saved'), findsNothing);
      expect(find.text('Any words?'), findsOneWidget, reason: 'the question is still there to answer by tapping');
      expect(find.text('Call again'), findsOneWidget);
    });

    testWidgets('a call that ended with nothing said does not say anything was saved', (tester) async {
      tester.view.physicalSize = const Size(900, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final v = FakeVoice();
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light(),
        home: CallPage(board: fakeBoard(FakeApi(firstText: _gigText())), gigId: 'g1', sessionFactory: v.call, audio: FakeAudio()),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Start'));
      await tester.pump(const Duration(milliseconds: 100));
      v.last!.events.onAgentText!('Hi.', true);
      v.last!.events.onDisconnect('done');
      await tester.pumpAndSettle();
      expect(find.text('The call ended.'), findsOneWidget);
      expect(find.textContaining('What you said is saved'), findsNothing);
    });
  });

  group('captions in the controller', () {
    test('a streaming line is replaced until it is final, and the same final twice shows once', () async {
      await call.start();
      voice.last!.events.onUserText!('hel', false);
      voice.last!.events.onUserText!('hello the', false);
      voice.last!.events.onUserText!('hello there', true);
      voice.last!.events.onUserText!('hello there', true);
      voice.last!.events.onAgentText!('Great.', true);
      expect(call.captions.map((c) => '${c.fromClaude ? 'C' : 'U'}:${c.text}:${c.live}'), ['U:hello there:false', 'C:Great.:false']);
    });

    test('a new call clears the old captions', () async {
      await call.start();
      voice.last!.events.onAgentText!('Hi.', true);
      await call.hangUp();
      await call.start();
      expect(call.captions, isEmpty);
    });
  });

  group('VoiceGlow', () {
    Widget glow({required double mic, required double agent, required bool speaking, bool muted = false, bool active = true}) => MaterialApp(
          theme: AppTheme.dark(),
          home: Scaffold(
            backgroundColor: Colors.black,
            body: Align(
              alignment: Alignment.bottomCenter,
              child: VoiceGlow(micLevel: () => mic, agentLevel: () => agent, agentSpeaking: speaking, muted: muted, active: active),
            ),
          ),
        );

    testWidgets('off the call the glow rests: no frames at all', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(glow(mic: 0, agent: 0, speaking: false, active: false));
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.hasRunningAnimations, isFalse);
      expect(find.bySemanticsLabel(RegExp('Not on a call')), findsOneWidget);
      handle.dispose();
    });

    testWidgets('on a quiet call it breathes, and says Quiet', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(glow(mic: 0, agent: 0, speaking: false));
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.hasRunningAnimations, isTrue);
      expect(find.bySemanticsLabel(RegExp('Quiet')), findsOneWidget);
      handle.dispose();
    });

    testWidgets('Claude speaking is announced, and the glow settles to rest after the call', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(glow(mic: 0, agent: 0, speaking: true));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.bySemanticsLabel(RegExp('Claude is speaking')), findsOneWidget);
      await tester.pumpWidget(glow(mic: 0, agent: 0, speaking: false, active: false));
      for (var i = 0; i < 80; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(tester.hasRunningAnimations, isFalse);
      handle.dispose();
    });

    testWidgets('the person speaking is announced, but not while muted', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(glow(mic: 0.6, agent: 0, speaking: false));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.bySemanticsLabel(RegExp('You are speaking')), findsOneWidget);
      await tester.pumpWidget(glow(mic: 0.6, agent: 0, speaking: false, muted: true));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.bySemanticsLabel(RegExp('Quiet')), findsOneWidget);
      handle.dispose();
    });

    test('you and Claude have different colours', () {
      expect(VoiceGlow.youColors.toSet().intersection(VoiceGlow.claudeColors.toSet()), isEmpty);
    });
  });
}
