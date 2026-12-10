// The state of one voice call about a questions gig, with no sound code in it.
//
// The sound lives behind [VoiceSession] (the ElevenLabs agent in eleven_session.dart); tests swap
// in a fake. The agent drives the screen with two client tools:
//   show_question(id)          -> [showQuestion]: the card scrolls into view and lights up
//   record_answer(id, answer)  -> [recordAnswer]: the card shows the spoken answer
// When Kostis taps an option during the call, [tapped] tells the agent so it does not ask again.
// When the call ends, [finish] hands the spoken answers back as thread lines (once).

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../questions.dart';
import 'audio_output.dart';
import 'platform.dart' show createCallAudio;
import 'transcript.dart';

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
  VoiceEvents({
    required this.onSpeaking,
    required this.onDisconnect,
    required this.onError,
    this.onVad,
    this.onAgentText,
    this.onUserText,
  });

  /// What Claude said, as it comes ([isFinal] false while it is still being built) and what the
  /// person said, live or final. These become the captions on the call screen.
  final void Function(String text, bool isFinal)? onAgentText;
  final void Function(String text, bool isFinal)? onUserText;

  final void Function(bool agentSpeaking) onSpeaking;

  /// The platform's voice activity score for the person, 0 to 1 (a second signal for the wave).
  final void Function(double score)? onVad;

  /// The line closed. [reason] is what the SDK says, when it says anything.
  final void Function([String? reason]) onDisconnect;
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

/// Writes the lines a call leaves behind into the thread: the spoken answers of a questions call, or
/// the transcript block of an open conversation.
typedef WriteAnswers = Future<void> Function(List<String> lines);

/// One line of the live captions: Claude's words or the person's.
class Caption {
  Caption(this.fromClaude, this.text, {this.live = false});

  final bool fromClaude;
  String text;

  /// Still being built (a streaming transcript). A final line that arrives whole is revealed word
  /// by word at speaking pace by the screen.
  bool live;
}

class VoiceCallController extends ChangeNotifier {
  VoiceCallController({
    required this.questions,
    required VoiceSessionFactory sessionFactory,
    required WriteAnswers writeAnswers,
    CallAudio? audio,
    this.callerName = 'Caller',
  })  : _factory = sessionFactory,
        _write = writeAnswers,
        audio = audio ?? createCallAudio();

  /// How the person is named in the transcript of an open conversation.
  final String callerName;

  /// A call with no question cards: an open conversation. The captions are the whole screen and the
  /// transcript goes into the thread when it ends.
  bool get isOpen => questions.items.isEmpty;

  /// The browser's audio: unlocked inside the Start tap, checked while the call runs.
  final CallAudio audio;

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

  /// The captions of this call, oldest first (the last 40, for the screen).
  final List<Caption> captions = [];

  /// Every line of this call, oldest first, with no cap: what the transcript is made from.
  final List<Caption> _heard = [];

  /// Whether the agent's voice is playing. [audioBlocked] turns true when the browser keeps it paused
  /// for two checks in a row: then the screen shows "Tap to hear Claude".
  AgentAudio agentAudio = AgentAudio.none;
  bool get audioBlocked => _blockedChecks >= 2;
  int _blockedChecks = 0;
  Timer? _audioTimer;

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
    // First thing, with no await before it: this runs inside the tap, which is what lets the browser
    // play sound for this page.
    audio.unlock();
    _finished = false;
    _agentHeard = false;
    _hangingUp = false;
    _problem = null;
    failReason = null;
    captions.clear();
    _heard.clear();
    _blockedChecks = 0;
    agentAudio = AgentAudio.none;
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
          onSpeaking: (s) {
            if (s) _agentHeard = true;
            _set(() => agentSpeaking = s);
          },
          onDisconnect: ([reason]) => _ended(reason: reason),
          onError: (m) {
            _problem = m;
            _set(() => error = m);
          },
          onAgentText: (t, f) => _caption(true, t, f),
          onUserText: (t, f) => _caption(false, t, f),
          onVad: (v) {
            _vad = v;
            _vadAt = DateTime.now();
          },
        ),
      );
      _session = session;
      await session.start(agendaVariables(questions));
      if (phase == CallPhase.connecting) _set(() => phase = CallPhase.live);
      unawaited(audio.startMeters());
      unawaited(audio.playAgentAudio());
      _audioTimer?.cancel();
      _audioTimer = Timer.periodic(const Duration(milliseconds: 600), (_) => _checkAudio());
    } catch (e) {
      _session = null;
      _stopAudio();
      _fail(e.toString(), fallback: _reason(e));
    }
  }

  void _checkAudio() {
    if (!live) return;
    audio.applyOutput();
    final now = audio.agentAudio();
    final blocked = now == AgentAudio.blocked ? _blockedChecks + 1 : 0;
    if (now != agentAudio || (blocked >= 2) != (_blockedChecks >= 2)) {
      _blockedChecks = blocked;
      _set(() => agentAudio = now);
    } else {
      _blockedChecks = blocked;
    }
  }

  /// "Tap to hear Claude": plays the agent's voice from inside a tap.
  Future<void> hearClaude() async {
    final now = await audio.playAgentAudio();
    _blockedChecks = 0;
    _set(() => agentAudio = now);
  }

  Future<AudioRoutes> audioRoutes() => audio.routes();

  Future<void> selectAudioRoute(String id) async {
    await audio.selectRoute(id);
    _set(() {});
  }

  /// Levels for the wave, 0 to 1. The person's only counts while the microphone is on.
  double get micLevel {
    if (!live || muted) return 0;
    final age = DateTime.now().difference(_vadAt).inMilliseconds;
    final vad = age > 500 ? 0.0 : _vad * (1 - age / 500);
    final mic = audio.micLevel();
    return mic > vad ? mic : vad;
  }

  double _vad = 0;
  DateTime _vadAt = DateTime.fromMillisecondsSinceEpoch(0);
  double get agentLevel => live ? audio.agentLevel() : 0;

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

  void _caption(bool claude, String text, bool isFinal) {
    final t = text.trim();
    if (t.isEmpty) return;
    if (claude) _agentHeard = true;
    _set(() {
      final last = captions.isEmpty ? null : captions.last;
      if (last != null && last.fromClaude == claude && last.live) {
        last.text = t;
        last.live = !isFinal;
      } else if (last != null && last.fromClaude == claude && isFinal && last.text == t) {
        // The same final line again (two events carry it): nothing new to show.
      } else {
        final line = Caption(claude, t, live: !isFinal);
        captions.add(line);
        _heard.add(line);
      }
      if (captions.length > 40) captions.removeAt(0);
    });
  }

  Future<void> hangUp() async {
    final s = _session;
    if (s == null) return;
    _hangingUp = true;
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
    _agentHeard = true; // the agent is on the line and working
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
    _agentHeard = true; // the agent is on the line and working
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

  void _stopAudio() {
    _audioTimer?.cancel();
    _audioTimer = null;
    audio.stopMeters();
  }

  /// The call never started: the line closed (or failed) before Claude said or did anything, and the
  /// person did not hang up. Says so, with the reason the SDK gave.
  void _fail(String raw, {String? fallback}) {
    final text = raw.trim();
    final limit = RegExp(r'daily limit|call limit|limit|quota|\b4300\b|too many', caseSensitive: false).hasMatch(text);
    _set(() {
      phase = CallPhase.failed;
      agentSpeaking = false;
      if (limit) {
        error = "Today's call limit is used up. It resets at 02:00 Athens time.";
        failReason = null;
      } else {
        error = fallback ?? "The call didn't start.";
        failReason = text.isEmpty || text == error ? null : (text.length > 300 ? text.substring(0, 300) : text);
      }
    });
  }

  /// The most recent problem the SDK reported on the line, raw.
  String? _problem;
  bool _agentHeard = false;
  bool _hangingUp = false;

  /// For a call that never started: the SDK's own words, for small text under the message.
  String? failReason;

  Future<void> _ended({String? reason}) async {
    _stopAudio();
    if (!_agentHeard && !_hangingUp && phase != CallPhase.failed && phase != CallPhase.ended) {
      _fail([?reason, ?_problem].join(' ').trim(), fallback: "The call didn't start.");
    }
    if (phase != CallPhase.failed) _set(() => phase = CallPhase.ended);
    _set(() => agentSpeaking = false);
    await finish();
  }

  /// Writes what the call left behind into the thread, once per call: the spoken answers of a
  /// questions call, or the whole spoken exchange of an open conversation as one transcript block.
  Future<void> finish() async {
    if (_finished) return;
    _finished = true;
    _session = null;
    final List<String> lines;
    if (isOpen) {
      final block = transcriptBlock([for (final c in _heard) (fromClaude: c.fromClaude, text: c.text)], callerName);
      if (block == null) return;
      lines = [block];
    } else {
      if (spoken.isEmpty) return;
      lines = [for (final e in spoken.entries) answerLine(e.key, e.value, spoken: true)];
    }
    try {
      await _write(lines);
    } catch (e) {
      _set(() => error = isOpen
          ? 'The call could not be saved in the conversation.'
          : 'The spoken answers could not be saved. Tap them on the cards instead.');
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _stopAudio();
    final s = _session;
    if (s != null) {
      // Leaving the screen hangs up and still saves what was said.
      s.end().catchError((Object _) {});
      finish();
    }
    super.dispose();
  }
}
