// The state of one voice call about a questions gig, with no sound code in it.
//
// The sound lives behind [VoiceSession] (the ElevenLabs agent in eleven_session.dart); tests swap
// in a fake. The agent drives the screen with two client tools:
//   show_question(id)          -> [showQuestion]: the card scrolls into view and lights up
//   record_answer(id, answer)  -> [recordAnswer]: the card shows the spoken answer
// When Kostis taps an option during the call, [tapped] tells the agent so it does not ask again.
// When the call ends, [finish] hands the spoken answers back as thread lines (once).
//
// Every call, questions or not, also has:
//   show(parts)                 -> [showParts]: Claude's answer appears as parts (each a title and its
//                                  markdown) while it speaks them its own way (md_parts.dart)
//   show_table(title, markdown) -> [showTable]: a table appears in the captions (agents set up before
//                                  show; kept so an older agent still works)
//   ask_claude(question)        -> [ask]: a quick question to a small agent posted as a gig (code,
//                                  skills, the board); while it works the screen says so and a soft
//                                  sound plays, until Claude talks again
// The captions are revealed word by word on the call's text clock (live_words.dart): the person's
// words once they settle, Claude's words as the voice reaches them.

import 'dart:async';

import 'package:flutter/animation.dart' show Curves;
import 'package:flutter/foundation.dart';

import '../questions.dart';
import 'audio_output.dart';
import 'live_words.dart';
import 'md_parts.dart';
import 'md_table.dart';
import 'platform.dart' show createCallAudio;
import 'transcript.dart';

enum CallPhase { ready, connecting, live, ended, failed }

/// What the call needs from the sound layer.
abstract class VoiceSession {
  /// [speed] is the voice speed for this call (1.0 is normal). The platform fixes it when the call
  /// connects: it cannot change during a call.
  Future<void> start(Map<String, String> dynamicVariables, {double speed = 1.0});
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
    this.onAgentCorrection,
  });

  /// Claude was cut off: [text] is the part of its last reply that was really said.
  final void Function(String text)? onAgentCorrection;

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

/// The client tools, as the sound layer calls them. The quick ones return null when they worked,
/// else a short reason the agent can read; [ask] returns the answer or throws with the reason.
class VoiceTools {
  VoiceTools(this.showQuestion, this.recordAnswer,
      {String? Function(String title, String markdown)? showTable, String? Function(List<CallPart> parts)? showParts, this.ask})
      : showTable = showTable ?? ((_, _) => 'tables are not shown on this screen'),
        showParts = showParts ?? ((_) => 'nothing is shown on this screen');

  final String? Function(String id) showQuestion;
  final String? Function(String id, String answer) recordAnswer;
  final String? Function(String title, String markdown) showTable;
  final String? Function(List<CallPart> parts) showParts;
  final Future<String> Function(String question)? ask;
}

/// Hands a quick question to the small agent on the box and returns its answer. Throws with a
/// reason the agent can say when there is none.
typedef AskClaude = Future<String> Function(String question);

/// Voice speeds the call screen offers. The platform allows 0.7 to 1.2.
const voiceSpeeds = [1.0, 1.1, 1.2];

/// Writes the lines a call leaves behind into the thread: the spoken answers of a questions call, or
/// the transcript block of an open conversation.
typedef WriteAnswers = Future<void> Function(List<String> lines);

/// One line of the live captions: Claude's words or the person's, or a card Claude put on screen (its
/// answer as parts, or a table).
class Caption {
  Caption(this.fromClaude, this.text, {this.live = false, this.arrivedMs = 0})
      : table = null,
        parts = null;

  /// A table: shown whole at once, [text] is its title.
  Caption.table(String title, MdTable this.table, {this.arrivedMs = 0})
      : fromClaude = true,
        text = title,
        parts = null,
        live = false;

  /// Claude's answer as parts: shown whole at once, [text] is the first part's title.
  Caption.parts(List<CallPart> this.parts, {this.arrivedMs = 0})
      : fromClaude = true,
        text = parts.first.title,
        table = null,
        live = false;

  final bool fromClaude;
  String text;
  final MdTable? table;
  final List<CallPart>? parts;

  /// A card (parts or a table), not a spoken line.
  bool get isCard => table != null || parts != null;

  /// Still being built (a streaming transcript).
  bool live;

  /// When the line arrived, on the call's text clock.
  final int arrivedMs;

  /// For each word on screen, when it appeared (text clock, ms): the screen fades it in from then.
  final List<int> shownAt = [];
  int get shown => shownAt.length;

  /// The person's words while they are still being rewritten.
  SettledWords? settle;

  /// How long the voice has been speaking this line (Claude's lines), and when it last spoke.
  double spokenMs = 0;
  int lastSpokeMs = -1;

  List<String> get words => wordsOf(text);

  /// Every word is on screen.
  bool get complete => table != null || shown >= words.length;
}

class VoiceCallController extends ChangeNotifier {
  VoiceCallController({
    required this.questions,
    required VoiceSessionFactory sessionFactory,
    required WriteAnswers writeAnswers,
    CallAudio? audio,
    this.callerName = 'Caller',
    this.callerId = '',
    this.askClaude,
    DateTime Function()? localNow,
  })  : _localNow = localNow ?? DateTime.now,
        _factory = sessionFactory,
        _write = writeAnswers,
        audio = audio ?? createCallAudio();

  /// Hands ask_claude's question to the small agent on the box. Null: this call has none.
  final AskClaude? askClaude;

  /// The voice speed for the next call (1.0 is normal). The platform fixes it when a call connects,
  /// so a change during a call counts from the next one; [speedOfCall] is the one this call has.
  double speed = 1.0;
  double? speedOfCall;

  /// A quick question the small agent is working on (null when none), and since when (text clock).
  String? working;
  int workingSinceMs = 0;
  bool _soundOn = false;

  /// How long the words fade in, in ms: Claude's softly, the person's quickly.
  static const agentFadeMs = 700;
  static const userFadeMs = 250;

  /// The text clock, in ms: words appear and fade on it. [textClock] tells the captions to redraw.
  int clockMs = 0;
  final ValueNotifier<int> textClock = ValueNotifier(0);
  static const textTickMs = 50;
  Timer? _textTimer;

  /// How the person is named in the transcript of an open conversation.
  final String callerName;

  /// The signed-in person's agent id (kostis, giannis), so the agent knows who is on the line.
  final String callerId;

  final DateTime Function() _localNow;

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

  /// Sets the voice speed (one of [voiceSpeeds]). During a call it counts from the next call.
  void setSpeed(double value) => _set(() => speed = value.clamp(0.7, 1.2).toDouble());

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
    working = null;
    _soundOn = false;
    speedOfCall = speed;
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
        VoiceTools(showQuestion, recordAnswer, showTable: showTable, showParts: showParts, ask: ask),
        VoiceEvents(
          onSpeaking: (s) {
            if (s) _agentHeard = true;
            _set(() => agentSpeaking = s);
            _syncSound();
          },
          onDisconnect: ([reason]) => _ended(reason: reason),
          onError: (m) {
            _problem = m;
            _set(() => error = m);
          },
          onAgentText: (t, f) => _caption(true, t, f),
          onUserText: (t, f) => _caption(false, t, f),
          onAgentCorrection: _corrected,
          onVad: (v) {
            _vad = v;
            _vadAt = DateTime.now();
          },
        ),
      );
      _session = session;
      _startTextClock();
      await session.start(
        {...agendaVariables(questions), ...callerVariables(callerName, callerId, _localNow())},
        speed: speed,
      );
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
    final t = claude ? withoutVoiceTags(text) : text.trim();
    if (t.isEmpty) return;
    if (claude) _agentHeard = true;
    _set(() {
      final last = captions.isEmpty ? null : captions.last;
      if (last != null && last.fromClaude == claude && last.live && !last.isCard) {
        last.text = t;
        last.live = !isFinal;
        _settle(last, t, isFinal);
      } else if (last != null && last.fromClaude == claude && isFinal && last.text == t) {
        // The same final line again (two events carry it): nothing new to show.
      } else {
        final line = Caption(claude, t, live: !isFinal, arrivedMs: clockMs);
        _settle(line, t, isFinal);
        _add(line);
      }
    });
    _wake();
  }

  /// The person's words go through the settle filter; Claude's are paced by the voice instead.
  void _settle(Caption line, String text, bool isFinal) {
    if (line.fromClaude) return;
    final s = line.settle ??= SettledWords();
    if (isFinal) {
      s.finish(text);
    } else {
      s.update(text, clockMs);
    }
  }

  void _add(Caption line) {
    // A new line: whatever an older line still holds back was said by now.
    for (final c in captions) {
      _revealAll(c, faded: false);
    }
    captions.add(line);
    _heard.add(line);
    if (captions.length > 40) captions.removeAt(0);
  }

  /// Claude was interrupted: keep only what was said of its last reply.
  void _corrected(String text) {
    final t = withoutVoiceTags(text);
    if (t.isEmpty) return;
    for (final c in captions.reversed) {
      if (!c.fromClaude || c.isCard) continue;
      _set(() {
        c.text = t;
        c.live = false;
        final n = c.words.length;
        if (c.shownAt.length > n) c.shownAt.removeRange(n, c.shownAt.length);
      });
      return;
    }
  }

  // ------------------------------------------------------- the text clock

  void _startTextClock() {
    _textTimer?.cancel();
    _textTimer = Timer.periodic(const Duration(milliseconds: textTickMs), (_) => tickText());
  }

  /// Starts the clock again after the call ended, while a word still has to appear or fade.
  void _wake() {
    if (_textTimer == null && !_disposed && captions.any((c) => !c.complete)) _startTextClock();
  }

  /// One step of the text clock: the voice's progress, the words that may appear, the working
  /// sound. Public for tests.
  void tickText() {
    clockMs += textTickMs;
    if (agentSpeaking) {
      final line = _speaking;
      if (line != null) {
        line.spokenMs += textTickMs;
        line.lastSpokeMs = clockMs;
      }
    }
    var moving = false;
    for (final c in captions) {
      if (!c.complete) {
        _reveal(c);
        moving = true;
      } else if (c.shown > 0 && clockMs - c.shownAt.last < agentFadeMs) {
        moving = true;
      }
    }
    _syncSound();
    if (_disposed) return;
    if (moving || working != null) {
      textClock.value = clockMs;
    } else if (!busy) {
      // The call is over and every word is in place: nothing left to move.
      _textTimer?.cancel();
      _textTimer = null;
    }
  }

  /// Claude's line the voice is on: the newest line of Claude's words.
  Caption? get _speaking {
    for (final c in captions.reversed) {
      if (c.fromClaude && !c.isCard) return c;
    }
    return null;
  }

  void _reveal(Caption c) {
    final words = c.words;
    int target;
    if (!busy) {
      target = words.length;
    } else if (!c.fromClaude) {
      target = c.settle?.settledCount(clockMs) ?? words.length;
    } else if (!identical(c, _speaking)) {
      target = words.length; // an older reply: said already
    } else {
      target = SpeechPace(speed: speedOfCall ?? speed).reached(words, c.spokenMs);
      final stoppedSpeaking = !agentSpeaking && c.lastSpokeMs >= 0 && clockMs - c.lastSpokeMs >= 400;
      final neverSpoke = c.lastSpokeMs < 0 && !agentSpeaking && clockMs - c.arrivedMs >= 2500;
      // The voice stopped (or no voice events came at all): the rest is said, unless still streaming.
      if (!c.live && (stoppedSpeaking || neverSpoke)) target = words.length;
    }
    if (target > words.length) target = words.length;
    final behind = target - c.shown;
    if (behind <= 0) return;
    // One word a step, faster when far behind, so words flow in instead of jumping.
    final step = behind > 8 ? 3 : (behind > 3 ? 2 : 1);
    for (var i = 0; i < step && c.shown < target; i++) {
      c.shownAt.add(clockMs);
    }
  }

  /// Puts every word of [c] on screen at once ([faded]: already fully visible).
  void _revealAll(Caption c, {bool faded = true}) {
    final n = c.words.length;
    while (c.shownAt.length < n) {
      c.shownAt.add(faded ? clockMs - agentFadeMs : clockMs);
    }
  }

  /// How visible word [i] of [c] is now, 0 to 1.
  double opacityOf(Caption c, int i) {
    if (i >= c.shownAt.length) return 0;
    final fade = c.fromClaude ? agentFadeMs : userFadeMs;
    final t = (clockMs - c.shownAt[i]) / fade;
    return t <= 0 ? 0.0 : (t >= 1 ? 1.0 : Curves.easeOut.transform(t));
  }

  void _syncSound() {
    final want = live && working != null && !agentSpeaking;
    if (want == _soundOn) return;
    _soundOn = want;
    try {
      audio.working(want);
    } catch (_) {
      // A sound that does not play is no reason to stop the call.
    }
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
      _session?.contextualUpdate('The caller picked ${cleanAnswer(answer)} for $id on screen. Do not ask $id again.');
    } catch (_) {
      // A dropped update only means the agent may ask again.
    }
  }

  /// Claude puts its answer on screen as parts while it speaks it. Null when shown, else why not.
  String? showParts(List<CallPart> parts) {
    if (parts.isEmpty) return 'nothing to show: send parts, each a short title and its markdown';
    _agentHeard = true;
    _set(() => _add(Caption.parts(parts, arrivedMs: clockMs)));
    return null;
  }

  /// Claude puts a table on screen while it speaks it. Null when shown, else why not.
  String? showTable(String title, String markdown) {
    final table = parseMdTable(markdown);
    if (table == null) return 'that is not a markdown table: send a header row, a |---| line and the rows';
    _agentHeard = true;
    _set(() => _add(Caption.table(cleanAnswer(title), table, arrivedMs: clockMs)));
    return null;
  }

  /// Which part of [card] Claude is saying now, from how many of its words came after the card: -1 for a
  /// card of one part, once all parts are said, or once a newer card is up.
  int currentPart(Caption card) {
    final parts = card.parts;
    if (parts == null || parts.length < 2) return -1;
    final at = captions.indexOf(card);
    if (at < 0) return -1;
    var heard = 0;
    for (final c in captions.skip(at + 1)) {
      if (c.isCard) return -1;
      if (c.fromClaude) heard += c.shown;
    }
    var upTo = 0;
    for (var i = 0; i < parts.length; i++) {
      upTo += parts[i].spokenWords;
      if (heard < upTo) return i;
    }
    return -1;
  }

  /// A quick question for the small agent on the box. While it works the screen says so and a soft
  /// sound plays. The answer appears on screen as it came, so Claude only says it. Returns the answer.
  Future<String> ask(String question) async {
    final q = cleanAnswer(question);
    if (q.isEmpty) throw StateError('the question is empty');
    final a = askClaude;
    if (a == null) throw StateError('quick questions are not set up in this app');
    _agentHeard = true;
    _set(() {
      working = q;
      workingSinceMs = clockMs;
    });
    _syncSound();
    try {
      final answer = (await a(q)).trim();
      if (answer.isEmpty) throw StateError('the answer came back empty');
      if (!_disposed && busy) {
        _set(() => _add(Caption.parts([CallPart(q, answer)], arrivedMs: clockMs)));
      }
      return answer.length > 6000 ? '${answer.substring(0, 6000)}...' : answer;
    } finally {
      if (!_disposed) _set(() => working = null);
      _syncSound();
    }
  }

  // ------------------------------------------------------------- ending

  void _stopAudio() {
    _audioTimer?.cancel();
    _audioTimer = null;
    audio.stopMeters();
    if (_soundOn) {
      _soundOn = false;
      try {
        audio.working(false);
      } catch (_) {}
    }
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
    _set(() {
      agentSpeaking = false;
      working = null;
      // The call is over: every word that was said is on screen.
      for (final c in captions) {
        _revealAll(c);
      }
    });
    clockMs++;
    if (!_disposed) textClock.value = clockMs;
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
      final block = transcriptBlock([
        for (final c in _heard)
          (
            fromClaude: c.fromClaude,
            text: c.parts != null
                ? 'showed: ${c.parts!.map((x) => x.title).where((t) => t.isNotEmpty).join(', ')}'
                : (c.table == null ? c.text : 'showed a table: ${c.text}'),
            table: c.parts != null ? c.parts!.map((x) => x.toMarkdown()).join('\n\n') : c.table?.toMarkdown(),
          ),
      ], callerName);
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
    _textTimer?.cancel();
    _textTimer = null;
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
