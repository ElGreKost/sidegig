// The call controller with a fake line: tools, taps, hang-up and the lines written at the end.

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:sidegig_app/call/voice_call.dart';
import 'package:sidegig_app/questions.dart';

import 'fakes.dart';

QuestionSet questions() => parseQuestionsJson(jsonEncode({
      'title': 'Launch details',
      'items': [
        {'id': 'q1', 'kind': 'choice', 'text': 'Which day?', 'options': ['Mon', 'Tue']},
        {'id': 'q2', 'kind': 'text', 'text': 'Any words?'},
        {'id': 'q3', 'kind': 'confirm', 'text': 'Post it?'},
      ],
    }))!;

void main() {
  late FakeVoice voice;
  late List<List<String>> written;
  late VoiceCallController call;

  setUp(() {
    voice = FakeVoice();
    written = [];
    call = VoiceCallController(
      questions: questions(),
      sessionFactory: voice.call,
      writeAnswers: (lines) async => written.add(lines),
    );
  });

  test('nothing starts by itself', () {
    expect(call.phase, CallPhase.ready);
    expect(voice.last, isNull);
  });

  test('start passes the agenda and who is calling, and goes live', () async {
    await call.start();
    expect(call.phase, CallPhase.live);
    final v = voice.last!.variables!;
    // Only the two agenda values go to the agent as dynamic variables; the caller's go in the note.
    expect(v.keys, ['agenda_title', 'agenda', 'caller_name', 'caller_id', 'local_time']);
    expect(v['agenda_title'], 'Launch details');
    expect(v['agenda'], contains('q1 (choice): Which day?'));
  });

  test('show_question lights the card, an unknown id is refused', () async {
    await call.start();
    final tools = voice.last!.tools;
    expect(tools.showQuestion('q2'), isNull);
    expect(call.highlightId, 'q2');
    final tick = call.highlightTick;
    expect(tools.showQuestion('q2'), isNull);
    expect(call.highlightTick, tick + 1);
    expect(tools.showQuestion('nope'), isNotNull);
    expect(call.highlightId, 'q2');
  });

  test('record_answer keeps what was said, never for a confirm item', () async {
    await call.start();
    final tools = voice.last!.tools;
    expect(tools.recordAnswer('q1', 'Tue'), isNull);
    expect(tools.recordAnswer('q2', '  two\nlines '), isNull);
    expect(tools.recordAnswer('q3', 'yes'), contains('never answered'));
    expect(tools.recordAnswer('q9', 'x'), isNotNull);
    expect(tools.recordAnswer('q1', ''), isNotNull);
    expect(call.spoken, {'q1': 'Tue', 'q2': 'two lines'});
  });

  test('a tap during the call tells the agent and beats a spoken answer', () async {
    await call.start();
    voice.last!.tools.recordAnswer('q1', 'Mon');
    call.tapped('q1', 'Tue');
    expect(voice.last!.updates.single, startsWith('The caller picked Tue for q1 on screen.'));
    expect(call.spoken, isEmpty);
    await call.hangUp();
    expect(written, isEmpty);
  });

  test('hang up writes the spoken answers once, marked as said on the call', () async {
    await call.start();
    final tools = voice.last!.tools;
    tools.recordAnswer('q1', 'Tue');
    tools.recordAnswer('q2', 'keep it short');
    await call.hangUp();
    expect(call.phase, CallPhase.ended);
    expect(voice.last!.ended, isTrue);
    expect(written, [
      ['answer q1: Tue (said on the call)', 'answer q2: keep it short (said on the call)'],
    ]);
    await call.finish();
    expect(written.length, 1);
  });

  test('a line dropped by the other side also saves the answers', () async {
    await call.start();
    voice.last!.tools.recordAnswer('q2', 'hello');
    voice.last!.events.onDisconnect();
    await Future<void>.delayed(Duration.zero);
    expect(call.phase, CallPhase.ended);
    expect(written.single, ['answer q2: hello (said on the call)']);
  });

  test('leaving the screen hangs up and saves', () async {
    await call.start();
    voice.last!.tools.recordAnswer('q1', 'Mon');
    call.dispose();
    await Future<void>.delayed(Duration.zero);
    expect(voice.last!.ended, isTrue);
    expect(written.single, ['answer q1: Mon (said on the call)']);
  });

  test('mute goes to the line and back', () async {
    await call.start();
    await call.toggleMute();
    expect(call.muted, isTrue);
    expect(voice.last!.muted, isTrue);
    await call.toggleMute();
    expect(call.muted, isFalse);
  });

  test('a microphone refusal fails the call with a plain reason', () async {
    voice.failStart = Exception('NotAllowedError: Permission denied');
    await call.start();
    expect(call.phase, CallPhase.failed);
    expect(call.error, contains('microphone'));
    // Can try again.
    voice.failStart = null;
    await call.start();
    expect(call.phase, CallPhase.live);
  });

  test('no spoken answers means nothing is written', () async {
    await call.start();
    await call.hangUp();
    expect(written, isEmpty);
  });
}
