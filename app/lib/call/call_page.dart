// The call screen, in the manner of a live voice assistant: black, almost no chrome.
//
//   top      back on the left; on the right the sound output and a menu
//   middle   live captions: Claude's words as large white text, fading in as the voice says them;
//            what you said as a rounded grey bubble on the right, word by word once each word
//            settles; tables Claude shows as cards; the view follows the words as they come and
//            stops following while you scroll back (Follow the words brings it back)
//   sheet    the question the call is on, one step, compact, above the glow
//   bottom   a soft glow that is the voice (breathes when idle, swells with Claude, turns blue and
//            tall when you speak), with mute on one side and hang up on the other
//
// Before the call, and after it, the middle holds the questions one at a time so they can be answered
// by tapping. The call starts only on the Start button (a browser wants a tap before it gives out the
// microphone and plays sound).

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api.dart';
import '../board.dart';
import '../gig_writer.dart';
import '../models.dart';
import '../question_cards.dart';
import '../questions.dart';
import '../theme.dart';
import '../thread_questions.dart';
import '../widgets.dart';
import 'audio_output.dart';
import 'eleven_session.dart';
import 'md_parts.dart';
import 'md_table.dart';
import 'platform.dart';
import 'quick_ask.dart';
import 'voice_call.dart';
import 'voice_glow.dart';

const _grey = Color(0xFF2B2D2E);
const _sheetGrey = Color(0xFF1A1B1C);
const _controlsHeight = 104.0;
const _speedKey = 'sidegig.call.speed';

/// The captions' scroll view, for tests.
const captionsScrollKey = ValueKey('call-captions-scroll');

/// "1.1x" for a speed.
String speedLabel(double s) => '${s == s.roundToDouble() ? s.toStringAsFixed(0) : s.toStringAsFixed(1)}x';

class CallPage extends StatefulWidget {
  const CallPage({
    super.key,
    required this.board,
    required this.gigId,
    this.sessionFactory = elevenSession,
    this.audio,
    this.ask,
  });

  final Board board;
  final String gigId;

  /// Quick questions from the call (ask_claude). Null: posted on the board to [askTarget].
  final AskClaude? ask;

  /// The sound layer. Tests pass a fake.
  final VoiceSessionFactory sessionFactory;

  /// The browser's audio. Tests pass a fake.
  final CallAudio? audio;

  @override
  State<CallPage> createState() => _CallPageState();
}

class _CallPageState extends State<CallPage> {
  GigThread? _thread;
  ApiException? _error;
  bool _loading = true;
  bool _inFlight = false;
  bool _reloadAgain = false;
  bool _sheetOpen = true;
  late int _seenRevision;
  VoiceCallController? _call;
  final Map<String, RecordedAnswer> _pending = {};

  Board get board => widget.board;

  double? _savedSpeed;

  @override
  void initState() {
    super.initState();
    _seenRevision = board.revisionOf(widget.gigId);
    board.addListener(_onBoardChanged);
    _load();
    if (voiceSpeedEnabled) unawaited(_loadSpeed());
  }

  Future<void> _loadSpeed() async {
    try {
      final v = (await SharedPreferences.getInstance()).getDouble(_speedKey);
      if (v == null || !mounted) return;
      _savedSpeed = v;
      _call?.setSpeed(v);
    } catch (_) {
      // Normal speed then.
    }
  }

  Future<void> _setSpeed(double v) async {
    _call?.setSpeed(v);
    _savedSpeed = v;
    try {
      await (await SharedPreferences.getInstance()).setDouble(_speedKey, v);
    } catch (_) {}
  }

  @override
  void dispose() {
    board.removeListener(_onBoardChanged);
    _call?.removeListener(_onCall);
    _call?.dispose();
    super.dispose();
  }

  void _onBoardChanged() {
    final rev = board.revisionOf(widget.gigId);
    if (rev != _seenRevision) {
      _seenRevision = rev;
      _load(quiet: true);
    }
  }

  void _onCall() {
    if (mounted) setState(() {});
  }

  Future<void> _load({bool quiet = false}) async {
    if (_inFlight) {
      _reloadAgain = true;
      return;
    }
    _inFlight = true;
    if (!quiet && mounted) setState(() => _loading = true);
    try {
      final t = await board.api.gigRead(widget.gigId);
      if (!mounted) return;
      setState(() {
        _thread = t;
        _error = null;
        final q = questionsOf(t);
        // No questions block: an open conversation, with the captions as the whole screen.
        _call ??= VoiceCallController(
          questions: q?.questions ?? QuestionSet(title: t.meta.title, call: true, sessionLink: '', items: const []),
          sessionFactory: widget.sessionFactory,
          writeAnswers: _writeSpoken,
          audio: widget.audio,
          callerName: board.me.name.isNotEmpty ? board.me.name : 'Caller',
          callerId: board.me.agent,
          askClaude: widget.ask ?? (q) => askOnBoard(board, q),
        )..addListener(_onCall);
        final saved = _savedSpeed;
        if (saved != null && _call!.phase == CallPhase.ready) _call!.setSpeed(saved);
        // What the server shows now covers what was only pending.
        _pending.removeWhere((id, a) => q?.answers[id] == a);
      });
    } on ApiException catch (e) {
      if (mounted && _thread == null) setState(() => _error = e);
    } finally {
      _inFlight = false;
      if (mounted && _loading) setState(() => _loading = false);
      if (_reloadAgain && mounted) {
        _reloadAgain = false;
        _load(quiet: true);
      }
    }
  }

  Future<void> _writeSpoken(List<String> lines) async {
    final t = _thread;
    if (t == null) throw ApiException('The conversation is not loaded.');
    await writeLine(board, t, lines.join('\n'), speaker: defaultSpeaker(board, t));
    if (mounted) await _load(quiet: true);
  }

  Future<void> _answer(QuestionItem item, String answer) async {
    final t = _thread;
    if (t == null) return;
    try {
      await writeLine(board, t, answerLine(item.id, answer), speaker: defaultSpeaker(board, t));
    } on ApiException catch (e) {
      if (mounted) showError(context, e);
      rethrow;
    }
    if (!mounted) return;
    setState(() => _pending[item.id] = RecordedAnswer(cleanAnswer(answer)));
    _call?.tapped(item.id, answer);
    unawaited(_load(quiet: true));
  }

  void _confirmInClaude(Uri link) => openInNewTab(link.toString());

  Map<String, RecordedAnswer> _answers(ThreadQuestions q) {
    final out = {...q.answers, ..._pending};
    final call = _call;
    if (call != null) {
      call.spoken.forEach((id, text) => out[id] = RecordedAnswer(text, spoken: true));
    }
    return out;
  }

  void _openOutput(VoiceCallController call) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: _sheetGrey,
      showDragHandle: true,
      builder: (_) => Theme(data: AppTheme.dark(), child: _OutputSheet(controller: call)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = _thread;
    final q = t == null ? null : questionsOf(t);
    final call = _call;
    return Theme(
      data: AppTheme.dark(),
      child: Builder(builder: (context) {
        final theme = Theme.of(context);
        return Scaffold(
          backgroundColor: Colors.black,
          body: () {
            if (t == null && _loading) return const SafeArea(child: Spinner());
            if (t == null) {
              return SafeArea(
                child: EmptyState(
                  icon: Icons.error_outline,
                  title: 'Could not open this conversation',
                  body: _error?.message,
                  action: OutlinedButton(onPressed: _load, child: const Text('Try again')),
                ),
              );
            }
            if (call == null) return const SafeArea(child: Spinner());
            final open = call.isOpen;
            final enabled = !t.meta.isClosed && writeModeFor(board, t, defaultSpeaker(board, t)) != WriteMode.none;
            Widget cardsFor({required bool compact}) => q == null
                ? const SizedBox.shrink()
                : QuestionCards(
                  questions: q.questions,
                  answers: _answers(q),
                  enabled: enabled,
                  highlightId: call.highlightId,
                  highlightTick: call.highlightTick,
                  showTitle: false,
                  compact: compact,
                  dictate: !call.busy,
                  onAnswer: _answer,
                  onConfirmInClaude: _confirmInClaude,
                );
            // An open call shows the captions from the start to after the end (they are what was said);
            // a questions call shows them only while it runs, and the cards the rest of the time.
            final showCaptions = call.busy || (open && call.captions.isNotEmpty);
            return Stack(
              children: [
                SafeArea(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 640),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _TopBar(
                            onBack: () => Navigator.of(context).maybePop(),
                            onOutput: call.busy ? () => _openOutput(call) : null,
                            speed: voiceSpeedEnabled ? _SpeedButton(speed: call.speed, onPick: _setSpeed) : null,
                            menu: _Menu(
                              call: call,
                              sheetOpen: _sheetOpen,
                              hasQuestions: !open,
                              onToggleSheet: () => setState(() => _sheetOpen = !_sheetOpen),
                            ),
                          ),
                          _StatusLines(controller: call),
                          Expanded(
                            child: showCaptions
                                ? Stack(
                                    children: [
                                      Positioned.fill(child: _Captions(controller: call)),
                                      Positioned(
                                        left: 20,
                                        right: 20,
                                        bottom: 8,
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          crossAxisAlignment: CrossAxisAlignment.stretch,
                                          children: [
                                            if (call.working != null && call.busy) _WorkingPill(controller: call),
                                            if (call.audioBlocked)
                                              FilledButton.icon(
                                                onPressed: call.hearClaude,
                                                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
                                                icon: const Icon(Icons.volume_up, size: 26),
                                                label: const Text('Tap to hear Claude', style: TextStyle(fontSize: 17)),
                                              ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  )
                                : open
                                    ? _OpenReady(title: t.meta.title)
                                    : SingleChildScrollView(
                                    padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.stretch,
                                      children: [
                                        Text(
                                          q!.questions.title.isNotEmpty ? q.questions.title : 'Talk it through',
                                          style: theme.textTheme.headlineMedium?.copyWith(color: Colors.white, fontWeight: FontWeight.w600),
                                        ),
                                        const SizedBox(height: 20),
                                        cardsFor(compact: false),
                                      ],
                                    ),
                                  ),
                          ),
                          if (call.busy && !open) _QuestionSheet(open: _sheetOpen, onToggle: () => setState(() => _sheetOpen = !_sheetOpen), child: cardsFor(compact: true)),
                          const SizedBox(height: _controlsHeight),
                        ],
                      ),
                    ),
                  ),
                ),
                // The glow is drawn over the sheet's lower edge (it cannot be tapped), the buttons over the glow.
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: VoiceGlow(
                    micLevel: () => call.micLevel,
                    agentLevel: () => call.agentLevel,
                    agentSpeaking: call.agentSpeaking,
                    muted: call.muted,
                    active: call.live,
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: SafeArea(
                    top: false,
                    child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 640), child: _Controls(controller: call))),
                  ),
                ),
              ],
            );
          }(),
        );
      }),
    );
  }
}

/// Before an open call: just who is on the other end and what to press. No cards.
class _OpenReady extends StatelessWidget {
  const _OpenReady({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.call, size: 40, color: Colors.white54),
            const SizedBox(height: 16),
            Text(
              title.isNotEmpty ? title : 'Talk it through',
              textAlign: TextAlign.center,
              style: theme.textTheme.headlineSmall?.copyWith(color: Colors.white, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Text('Press Start and talk. What is said is saved in this conversation when you hang up.',
                textAlign: TextAlign.center, style: theme.textTheme.bodyMedium?.copyWith(color: Colors.white60)),
          ],
        ),
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.onBack, this.onOutput, this.menu, this.speed});

  final VoidCallback onBack;
  final VoidCallback? onOutput;
  final Widget? menu;
  final Widget? speed;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
        child: Row(
          children: [
            IconButton(tooltip: 'Back', onPressed: onBack, icon: const Icon(Icons.arrow_back)),
            const Spacer(),
            ?speed,
            if (onOutput != null) IconButton(tooltip: 'Sound output', onPressed: onOutput, icon: const Icon(Icons.volume_up_outlined)),
            ?menu,
          ],
        ),
      );
}

class _Menu extends StatelessWidget {
  const _Menu({required this.call, required this.sheetOpen, required this.hasQuestions, required this.onToggleSheet});

  final VoiceCallController call;
  final bool sheetOpen;

  /// An open conversation has no question to show or hide.
  final bool hasQuestions;
  final VoidCallback onToggleSheet;

  @override
  Widget build(BuildContext context) => PopupMenuButton<String>(
        tooltip: 'More',
        icon: const Icon(Icons.more_vert),
        onSelected: (v) {
          if (v == 'hear') call.hearClaude();
          if (v == 'sheet') onToggleSheet();
        },
        itemBuilder: (_) => [
          if (call.live) const PopupMenuItem(value: 'hear', child: Text('Play Claude again')),
          if (call.busy && hasQuestions) PopupMenuItem(value: 'sheet', child: Text(sheetOpen ? 'Hide the question' : 'Show the question')),
          if (!call.busy) const PopupMenuItem(enabled: false, child: Text('Nothing to change before the call')),
        ],
      );
}

/// One calm line about the call, plus any error or warning. Anything longer lives in the sound sheet.
class _StatusLines extends StatelessWidget {
  const _StatusLines({required this.controller});

  final VoiceCallController controller;

  String get _status => switch (controller.phase) {
        CallPhase.ready => controller.isOpen ? 'Not started. Tap Start to talk to Claude.' : 'Not started. Tap Start to talk, or tap your answers.',
        CallPhase.connecting => 'Connecting...',
        CallPhase.live => controller.muted ? 'You are muted.' : 'On the call.',
        CallPhase.ended => (controller.isOpen ? controller.captions.isEmpty : controller.spoken.isEmpty)
            ? 'The call ended.'
            : controller.isOpen
                ? 'The call ended. What was said is saved in the conversation.'
                : 'The call ended. What you said is saved in the conversation.',
        CallPhase.failed => "The call didn't start.",
      };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = controller;
    final muted = theme.textTheme.bodySmall?.copyWith(color: Colors.white60);
    final lines = <Widget>[
      Text(_status, style: muted, textAlign: TextAlign.center),
      if (c.live && c.agentAudio == AgentAudio.none) Text("Waiting for Claude's voice.", style: muted, textAlign: TextAlign.center),
      if (c.busy && c.speedOfCall != null && (c.speedOfCall! - c.speed).abs() > 0.01)
        Text('Voice speed ${speedLabel(c.speed)} from the next call. A call keeps the speed it started with.',
            style: muted, textAlign: TextAlign.center),
      if (c.live && c.agentAudio == AgentAudio.blocked)
        Text("Your browser is holding Claude's voice back.", style: muted, textAlign: TextAlign.center),
      if (c.error != null)
        Text(c.error!, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error), textAlign: TextAlign.center),
      if (c.failReason != null) Text(c.failReason!, style: theme.textTheme.bodySmall?.copyWith(color: Colors.white38, fontSize: 11), textAlign: TextAlign.center),
      if (!isSecureContext && !c.busy)
        Text(
          c.isOpen
              ? 'This page is not on https, so the browser may refuse the microphone.'
              : 'This page is not on https, so the browser may refuse the microphone. Tapping your answers still works.',
          style: muted,
          textAlign: TextAlign.center,
        ),
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(children: [for (final l in lines) Padding(padding: const EdgeInsets.only(top: 2), child: l)]),
    );
  }
}

/// The question the call is on, compact and above the glow. A tap on the handle folds it.
class _QuestionSheet extends StatelessWidget {
  const _QuestionSheet({required this.open, required this.onToggle, required this.child});

  final bool open;
  final VoidCallback onToggle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final maxH = MediaQuery.sizeOf(context).height * 0.34;
    if (!open) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Center(
          child: ActionChip(
            avatar: const Icon(Icons.expand_less, size: 18),
            label: const Text('Show the question'),
            onPressed: onToggle,
          ),
        ),
      );
    }
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 4),
      decoration: BoxDecoration(color: _sheetGrey, borderRadius: BorderRadius.circular(26)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onToggle,
            child: const SizedBox(
              height: 24,
              width: double.infinity,
              child: Center(child: SizedBox(width: 36, height: 4, child: DecoratedBox(decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.all(Radius.circular(2)))))),
            ),
          ),
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxH),
            child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 16), child: child),
          ),
        ],
      ),
    );
  }
}

/// Mute on one side, hang up on the other, the glow between them. Before the call: Start.
class _Controls extends StatelessWidget {
  const _Controls({required this.controller});

  final VoiceCallController controller;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final c = controller;
    return SizedBox(
      height: _controlsHeight,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(28, 0, 28, 20),
        child: c.busy
            ? Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  IconButton(
                    tooltip: c.muted ? 'Unmute' : 'Mute',
                    onPressed: c.live ? c.toggleMute : null,
                    style: IconButton.styleFrom(
                      backgroundColor: c.muted ? Colors.white : _grey,
                      foregroundColor: c.muted ? Colors.black : Colors.white,
                      fixedSize: const Size(60, 60),
                    ),
                    icon: Icon(c.muted ? Icons.mic_off : Icons.mic, size: 26),
                  ),
                  IconButton(
                    tooltip: 'Hang up',
                    onPressed: c.hangUp,
                    style: IconButton.styleFrom(backgroundColor: cs.error, foregroundColor: Colors.black, fixedSize: const Size(60, 60)),
                    icon: const Icon(Icons.close, size: 28),
                  ),
                ],
              )
            : Center(
                child: FilledButton.icon(
                  onPressed: c.start,
                  style: FilledButton.styleFrom(minimumSize: const Size(180, 58), shape: const StadiumBorder()),
                  icon: const Icon(Icons.call),
                  label: Text(c.phase == CallPhase.ready ? 'Start' : 'Call again', style: const TextStyle(fontSize: 17)),
                ),
              ),
      ),
    );
  }
}

/// How fast Claude talks: 1x, 1.1x, 1.2x. The choice is kept on this device; a call uses the speed it
/// started with.
class _SpeedButton extends StatelessWidget {
  const _SpeedButton({required this.speed, required this.onPick});

  final double speed;
  final ValueChanged<double> onPick;

  @override
  Widget build(BuildContext context) => PopupMenuButton<double>(
        tooltip: 'Voice speed',
        initialValue: speed,
        onSelected: onPick,
        itemBuilder: (_) => [
          for (final v in voiceSpeeds) PopupMenuItem(value: v, child: Text(v == 1.0 ? 'Normal speed' : '${speedLabel(v)} faster')),
        ],
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.speed, size: 20, color: Colors.white70),
              const SizedBox(width: 4),
              Text(speedLabel(speed), style: const TextStyle(color: Colors.white70, fontSize: 14, fontWeight: FontWeight.w600)),
            ],
          ),
        ),
      );
}

/// Claude is checking something and not talking: what it asked, a spinner and the seconds so far.
class _WorkingPill extends StatelessWidget {
  const _WorkingPill({required this.controller});

  final VoiceCallController controller;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
        valueListenable: controller.textClock,
        builder: (context, now, _) {
          final q = controller.working ?? '';
          final secs = ((now - controller.workingSinceMs) / 1000).floor();
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(color: _sheetGrey, borderRadius: BorderRadius.circular(22)),
              child: Row(
                children: [
                  const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Garden.mint400)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Checking: $q',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontSize: 15, height: 1.3),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text('${secs < 0 ? 0 : secs} s', style: const TextStyle(color: Colors.white54, fontSize: 13)),
                ],
              ),
            ),
          );
        },
      );
}

/// The live captions. Only words already said are laid out, so the view never runs ahead of the
/// voice: while you are at the end it glides down with each new line, and while you scroll back it
/// stays where you are.
class _Captions extends StatefulWidget {
  const _Captions({required this.controller});

  final VoiceCallController controller;

  @override
  State<_Captions> createState() => _CaptionsState();
}

class _CaptionsState extends State<_Captions> {
  final _scroll = ScrollController();
  bool _follow = true;
  bool _touched = false;
  double? _gliding; // where the running glide goes; a rebuild on the way does not restart it

  static const _claudeStyle = TextStyle(color: Colors.white, fontSize: 27, height: 1.3, fontWeight: FontWeight.w500);
  static const _youStyle = TextStyle(color: Colors.white, fontSize: 18, height: 1.3);

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  bool _atEnd(ScrollMetrics m) => m.maxScrollExtent - m.pixels < 24;

  void _glide() {
    if (!mounted || !_follow || !_scroll.hasClients) return;
    final pos = _scroll.position;
    final end = pos.maxScrollExtent;
    if (end - pos.pixels <= 0.5) return;
    final going = _gliding;
    if (going != null && (going - end).abs() < 1) return;
    _gliding = end;
    _scroll.animateTo(end, duration: const Duration(milliseconds: 260), curve: Curves.easeOut).whenComplete(() {
      if (_gliding == end) _gliding = null;
    });
  }

  bool _onScroll(ScrollNotification n) {
    // Only the person's own scrolling changes whether the view follows the words.
    if (n is ScrollUpdateNotification && (n.dragDetails != null || _touched)) {
      final atEnd = _atEnd(n.metrics);
      if (atEnd != _follow) setState(() => _follow = atEnd);
    } else if (n is ScrollEndNotification && _touched) {
      _touched = false;
      if (_atEnd(n.metrics) && !_follow) setState(() => _follow = true);
    }
    return false;
  }

  void _followAgain() {
    setState(() => _follow = true);
    _gliding = null;
    _glide();
  }

  /// The words of [c] that are on screen, each faded in from when it appeared.
  TextSpan _words(Caption c, TextStyle style) {
    final words = c.words;
    final n = math.min(c.shown, words.length);
    final call = widget.controller;
    final spans = <TextSpan>[];
    final solid = StringBuffer();
    for (var i = 0; i < n; i++) {
      final text = i == 0 ? words[i] : ' ${words[i]}';
      final o = call.opacityOf(c, i);
      if (o >= 1) {
        solid.write(text);
        continue;
      }
      if (solid.isNotEmpty) {
        spans.add(TextSpan(text: solid.toString()));
        solid.clear();
      }
      spans.add(TextSpan(text: text, style: TextStyle(color: style.color!.withValues(alpha: o))));
    }
    if (solid.isNotEmpty) spans.add(TextSpan(text: solid.toString()));
    return TextSpan(children: spans, style: style);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = widget.controller;
    return ValueListenableBuilder<int>(
      valueListenable: c.textClock,
      builder: (context, _, _) {
        final caps = c.captions;
        final shown = [for (final cap in caps) if (cap.isCard || cap.shown > 0) cap];
        if (shown.isEmpty) {
          return Center(
            child: Text(c.live ? (caps.isEmpty ? 'Claude is joining.' : '') : '',
                style: theme.textTheme.bodyMedium?.copyWith(color: Colors.white54)),
          );
        }
        final items = <Widget>[];
        for (var i = 0; i < shown.length; i++) {
          final cap = shown[i];
          final age = shown.length - 1 - i;
          final dim = age <= 1 ? 1.0 : (age == 2 ? 0.75 : 0.55);
          final Widget line;
          if (cap.parts != null) {
            line = Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: _PartsCard(parts: cap.parts!, current: c.currentPart(cap)),
            );
          } else if (cap.table != null) {
            line = Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 8), child: _TableCard(title: cap.text, table: cap.table!));
          } else if (cap.fromClaude) {
            line = Padding(
              padding: const EdgeInsets.fromLTRB(24, 10, 24, 10),
              child: Text.rich(_words(cap, _claudeStyle)),
            );
          } else {
            line = Padding(
              padding: const EdgeInsets.fromLTRB(64, 10, 20, 10),
              child: Align(
                alignment: Alignment.centerRight,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                  decoration: BoxDecoration(color: _grey, borderRadius: BorderRadius.circular(24)),
                  child: Text.rich(_words(cap, _youStyle)),
                ),
              ),
            );
          }
          items.add(AnimatedOpacity(duration: const Duration(milliseconds: 400), opacity: _follow ? dim : 1.0, child: line));
        }
        WidgetsBinding.instance.addPostFrameCallback((_) => _glide());
        return Stack(
          children: [
            Positioned.fill(
              child: ShaderMask(
                blendMode: BlendMode.dstIn,
                shaderCallback: (r) => const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.transparent, Colors.white],
                  stops: [0, 0.16],
                ).createShader(r),
                child: Listener(
                  onPointerDown: (_) => _touched = true,
                  onPointerSignal: (_) => _touched = true,
                  child: NotificationListener<ScrollNotification>(
                    onNotification: _onScroll,
                    child: LayoutBuilder(
                      builder: (context, box) => SingleChildScrollView(
                        key: captionsScrollKey,
                        controller: _scroll,
                        padding: const EdgeInsets.only(top: 24, bottom: 72),
                        child: ConstrainedBox(
                          constraints: BoxConstraints(minHeight: math.max(0, box.maxHeight - 96)),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.end,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: items,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (!_follow)
              Positioned(
                right: 16,
                bottom: 80,
                child: ActionChip(
                  avatar: const Icon(Icons.arrow_downward, size: 18),
                  label: const Text('Follow the words'),
                  onPressed: _followAgain,
                ),
              ),
          ],
        );
      },
    );
  }
}

/// A table Claude put on screen while it speaks it: a header row and the rows, wide tables scroll
/// sideways.
class _TableCard extends StatelessWidget {
  const _TableCard({required this.title, required this.table});

  final String title;
  final MdTable table;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(4, 12, 4, 8),
      decoration: BoxDecoration(color: _sheetGrey, borderRadius: BorderRadius.circular(20)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
              child: Row(
                children: [
                  const Icon(Icons.table_chart_outlined, size: 16, color: Colors.white54),
                  const SizedBox(width: 6),
                  Expanded(child: Text(title, style: const TextStyle(color: Colors.white70, fontSize: 13))),
                ],
              ),
            ),
          _MdTableView(table: table),
        ],
      ),
    );
  }
}

/// A markdown table: a header row and the rows; wide tables scroll sideways.
class _MdTableView extends StatelessWidget {
  const _MdTableView({required this.table});

  final MdTable table;

  @override
  Widget build(BuildContext context) {
    const head = TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w700, height: 1.3);
    const cell = TextStyle(color: Colors.white, fontSize: 14, height: 1.3);
    Widget pad(String t, TextStyle st) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 220), child: Text(t, style: st)),
        );
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Table(
        defaultColumnWidth: const IntrinsicColumnWidth(),
        border: const TableBorder(horizontalInside: BorderSide(color: Colors.white12)),
        children: [
          TableRow(
            decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Colors.white30))),
            children: [for (final h in table.header) pad(h, head)],
          ),
          for (final r in table.rows) TableRow(children: [for (final v in r) pad(v, cell)]),
        ],
      ),
    );
  }
}

/// Claude's answer as parts while it speaks them: each part a small title and its markdown (headings,
/// paragraphs, lists, tables, code), one card for the whole answer; a green bar marks the part being said.
class _PartsCard extends StatelessWidget {
  const _PartsCard({required this.parts, this.current = -1});

  final List<CallPart> parts;

  /// The part Claude is saying now, or -1.
  final int current;

  static const _saying = Color(0xFF6FD49B);

  static const _body = TextStyle(color: Colors.white, fontSize: 15, height: 1.45);

  static TextSpan _spans(String text, TextStyle base) => TextSpan(style: base, children: [
        for (final s in mdSpans(text))
          TextSpan(
            text: s.text,
            style: s.code
                ? const TextStyle(fontFamily: 'monospace', fontSize: 13.5, backgroundColor: Color(0x1FFFFFFF))
                : (s.bold ? const TextStyle(fontWeight: FontWeight.w700) : null),
          ),
      ]);

  Widget _list(List<String> items, bool numbered) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < items.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 22,
                    child: Text(numbered ? '${i + 1}.' : '\u2022', style: _body.copyWith(color: Colors.white54)),
                  ),
                  Expanded(child: Text.rich(_spans(items[i], _body))),
                ],
              ),
            ),
        ],
      );

  Widget _block(MdBlock b) => switch (b.kind) {
        MdBlockKind.heading => Text.rich(_spans(b.text, _body.copyWith(fontWeight: FontWeight.w700, fontSize: 16))),
        MdBlockKind.paragraph => Text.rich(_spans(b.text, _body)),
        MdBlockKind.bullets => _list(b.items, false),
        MdBlockKind.numbered => _list(b.items, true),
        MdBlockKind.table => _MdTableView(table: b.table!),
        MdBlockKind.code => Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: Colors.black38, borderRadius: BorderRadius.circular(8)),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Text(b.text,
                  style: const TextStyle(color: Colors.white, fontFamily: 'monospace', fontSize: 13, height: 1.4)),
            ),
          ),
      };

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
      decoration: BoxDecoration(color: _sheetGrey, borderRadius: BorderRadius.circular(20)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < parts.length; i++) ...[
            if (i > 0) const Divider(color: Colors.white12, height: 24),
            AnimatedContainer(
              key: ValueKey('part-$i'),
              duration: const Duration(milliseconds: 200),
              padding: const EdgeInsets.only(left: 10),
              decoration: BoxDecoration(
                border: Border(left: BorderSide(color: i == current ? _saying : Colors.transparent, width: 3)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (parts[i].title.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Text(parts[i].title,
                          style: const TextStyle(color: Colors.white60, fontSize: 13, fontWeight: FontWeight.w600)),
                    ),
                  for (final b in parts[i].blocks)
                    Padding(padding: const EdgeInsets.only(bottom: 8), child: _block(b)),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Where the sound goes, and whether Claude's voice reaches the phone. Shows only choices that work
/// here; otherwise says plainly that the browser does not allow choosing.
class _OutputSheet extends StatefulWidget {
  const _OutputSheet({required this.controller});

  final VoiceCallController controller;

  @override
  State<_OutputSheet> createState() => _OutputSheetState();
}

class _OutputSheetState extends State<_OutputSheet> {
  AudioRoutes? _routes;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _refresh();
    // A Bluetooth device can join or leave during the call.
    _timer = Timer.periodic(const Duration(seconds: 3), (_) => _refresh());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    final r = await widget.controller.audioRoutes();
    if (mounted) setState(() => _routes = r);
  }

  Future<void> _pick(String id) async {
    await widget.controller.selectAudioRoute(id);
    await _refresh();
  }

  String get _audioLine => switch (widget.controller.agentAudio) {
        AgentAudio.none => "Waiting for Claude's voice.",
        AgentAudio.playing => "Claude's voice is on. If you hear nothing, turn up the phone volume.",
        AgentAudio.blocked => "Your browser is holding Claude's voice back.",
      };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final r = _routes;
    final muted = theme.textTheme.bodyMedium?.copyWith(color: Colors.white70);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Sound', style: theme.textTheme.titleMedium?.copyWith(color: Colors.white)),
            const SizedBox(height: 6),
            Text(_audioLine, style: muted),
            const SizedBox(height: 8),
            if (r == null)
              const SizedBox.shrink()
            else if (!r.canChoose)
              Text(r.note, style: muted)
            else ...[
              Text('Sound from', style: theme.textTheme.labelMedium?.copyWith(color: Colors.white54)),
              for (final route in r.routes)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(route.label, style: const TextStyle(color: Colors.white)),
                  trailing: route.id == r.selectedId ? const Icon(Icons.check, color: Garden.mint400) : null,
                  onTap: () => _pick(route.id),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
