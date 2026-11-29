// The state of one voice call about a questions gig, with no sound code in it.
//
// The sound lives behind [VoiceSession] (the ElevenLabs agent in eleven_session.dart); tests swap
// in a fake. The agent drives the screen with two client tools:
//   show_question(id)          -> [showQuestion]: the card scrolls into view and lights up
//   record_answer(id, answer)  -> [recordAnswer]: the card shows the spoken answer
// When Kostis taps an option during the call, [tapped] tells the agent so it does not ask again.
// When the call ends, [finish] hands the spoken answers back as thread lines (once).

import 'package:flutter/foundation.dart';

import '../questions.dart';

enum CallPhase { ready, connecting, live, ended, failed }

/// What the call needs from the sound layer.
abstract class VoiceSession {
  Future<void> start(Map<String, String> dynamicVariables);
  Future<void> end();
  void contextualUpdate(String text);
  Future<void> setMuted(bool muted);
}

/// Callbacks a [VoiceSession] uses to report what happens on the line.
class VoiceEvents {
  VoiceEvents({required this.onSpeaking, required this.onDisconnect, required this.onError});

  final void Function(bool agentSpeaking) onSpeaking;
  final void Function() onDisconnect;
  final void Function(String message) onError;
}

typedef VoiceSessionFactory = VoiceSession Function(VoiceTools tools, VoiceEvents events);

/// The two client tools, as the sound layer calls them. Each returns null when it worked, else a
/// short reason the agent can read.
class VoiceTools {
  VoiceTools(this.showQuestion, this.recordAnswer);

  final String? Function(String id) showQuestion;
  final String? Function(String id, String answer) recordAnswer;
}

/// Writes the final answer lines of a call into the thread.
typedef WriteAnswers = Future<void> Function(List<String> lines);

class VoiceCallController extends ChangeNotifier {
  VoiceCallController({
    required this.questions,
    required VoiceSessionFactory sessionFactory,
    required WriteAnswers writeAnswers,
  })  : _factory = sessionFactory,
        _write = writeAnswers;

  final QuestionSet questions;
  final VoiceSessionFactory _factory;
  final WriteAnswers _write;

  CallPhase phase = CallPhase.ready;
  bool muted = false;
  bool agentSpeaking = false;
  String? error;

  /// The card the agent is on now, and a counter that grows with every show_question so the screen
  /// scrolls again even when the same card comes up twice.
  String? highlightId;
  int highlightTick = 0;

  /// Answers heard on the call, by question id, in the order they were given.
  final Map<String, String> spoken = {};

  VoiceSession? _session;
  bool _finished = false;
  bool _disposed = false;

  bool get live => phase == CallPhase.live;
  bool get busy => phase == CallPhase.connecting || phase == CallPhase.live;

  void _set(void Function() change) {
    change();
    if (!_disposed) notifyListeners();
  }

  /// Starts the call. Call it from a tap: the browser asks for the microphone here and nowhere else.
  Future<void> start() async {
    if (busy) return;
    _finished = false;
    _set(() {
      phase = CallPhase.connecting;
      error = null;
      muted = false;
      agentSpeaking = false;
    });
    try {
      final session = _factory(
        VoiceTools(showQuestion, recordAnswer),
        VoiceEvents(
          onSpeaking: (s) => _set(() => agentSpeaking = s),
          onDisconnect: () => _ended(),
          onError: (m) => _set(() => error = m),
        ),
      );
      _session = session;
      await session.start(agendaVariables(questions));
      if (phase == CallPhase.connecting) _set(() => phase = CallPhase.live);
    } catch (e) {
      _session = null;
      _set(() {
        phase = CallPhase.failed;
        error = _reason(e);
      });
    }
  }

  static String _reason(Object e) {
    final s = e.toString();
    if (s.contains('no voice line')) return 'This build has no voice line.';
    if (s.contains('NotAllowed') || s.contains('Permission') || s.contains('permission')) {
      return 'The microphone is blocked. Allow it for this page and try again.';
    }
    if (s.contains('mediaDevices') || s.contains('NotFound')) {
      return 'No microphone found, or this page is not allowed to use it.';
    }
    return 'Could not start the call. Try again.';
  }

  Future<void> hangUp() async {
    final s = _session;
    if (s == null) return;
    try {
      await s.end();
    } catch (_) {
      // The line is gone either way.
    }
    await _ended();
  }

  Future<void> toggleMute() async {
    final s = _session;
    if (s == null || !live) return;
    final next = !muted;
    _set(() => muted = next);
    try {
      await s.setMuted(next);
    } catch (_) {
      _set(() => muted = !next);
    }
  }

  // ------------------------------------------------------- client tools

  /// The agent is about to ask [id]. Null when fine, else why not.
  String? showQuestion(String id) {
    final item = questions.item(id);
    if (item == null) return 'no question $id';
    _set(() {
      highlightId = id;
      highlightTick++;
    });
    return null;
  }

  /// The agent heard [answer] for [id] and read it back. Confirm items never take one.
  String? recordAnswer(String id, String answer) {
    final item = questions.item(id);
    if (item == null) return 'no question $id';
    if (item.isConfirm) return 'confirm items are never answered on the call; the session asks in the Claude chat';
    final text = cleanAnswer(answer);
    if (text.isEmpty) return 'empty answer';
    _set(() {
      spoken.remove(id);
      spoken[id] = text;
      highlightId = id;
    });
    return null;
  }

  /// Kostis tapped [answer] for [id] while the call runs: the tap beats anything said before, and
  /// the agent is told so it does not ask again.
  void tapped(String id, String answer) {
    _set(() => spoken.remove(id));
    if (!live) return;
    try {
      _session?.contextualUpdate('Kostis picked ${cleanAnswer(answer)} for $id on screen. Do not ask $id again.');
    } catch (_) {
      // A dropped update only means the agent may ask again.
    }
  }

  // ------------------------------------------------------------- ending

  Future<void> _ended() async {
    if (phase != CallPhase.failed) _set(() => phase = CallPhase.ended);
    _set(() => agentSpeaking = false);
    await finish();
  }

  /// Writes the spoken answers into the thread, once per call.
  Future<void> finish() async {
    if (_finished) return;
    _finished = true;
    _session = null;
    if (spoken.isEmpty) return;
    final lines = [for (final e in spoken.entries) answerLine(e.key, e.value, spoken: true)];
    try {
      await _write(lines);
    } catch (e) {
      _set(() => error = 'The spoken answers could not be saved. Tap them on the cards instead.');
    }
  }

  @override
  void dispose() {
    _disposed = true;
    final s = _session;
    if (s != null) {
      // Leaving the screen hangs up and still saves what was said.
      s.end().catchError((Object _) {});
      finish();
    }
    super.dispose();
  }
}
