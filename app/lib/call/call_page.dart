// The call screen, in the manner of a live voice assistant: black, almost no chrome.
//
//   top      back on the left; on the right the sound output and a menu
//   middle   live captions: Claude's words as large white text, what you said as a rounded grey
//            bubble on the right; older lines fade as they move up
//   sheet    the question the call is on, one step, compact, above the glow
//   bottom   a soft glow that is the voice (breathes when idle, swells with Claude, turns blue and
//            tall when you speak), with mute on one side and hang up on the other
//
// Before the call, and after it, the middle holds the questions one at a time so they can be answered
// by tapping. The call starts only on the Start button (a browser wants a tap before it gives out the
// microphone and plays sound).

import 'dart:async';

import 'package:flutter/material.dart';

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
import 'platform.dart';
import 'voice_call.dart';
import 'voice_glow.dart';

const _grey = Color(0xFF2B2D2E);
const _sheetGrey = Color(0xFF1A1B1C);
const _controlsHeight = 104.0;

class CallPage extends StatefulWidget {
  const CallPage({
    super.key,
    required this.board,
    required this.gigId,
    this.sessionFactory = elevenSession,
    this.audio,
  });

  final Board board;
  final String gigId;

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

  @override
  void initState() {
    super.initState();
    _seenRevision = board.revisionOf(widget.gigId);
    board.addListener(_onBoardChanged);
    _load();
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
        )..addListener(_onCall);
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
                                      if (call.audioBlocked)
                                        Positioned(
                                          left: 20,
                                          right: 20,
                                          bottom: 8,
                                          child: FilledButton.icon(
                                            onPressed: call.hearClaude,
                                            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
                                            icon: const Icon(Icons.volume_up, size: 26),
                                            label: const Text('Tap to hear Claude', style: TextStyle(fontSize: 17)),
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
  const _TopBar({required this.onBack, this.onOutput, this.menu});

  final VoidCallback onBack;
  final VoidCallback? onOutput;
  final Widget? menu;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
        child: Row(
          children: [
            IconButton(tooltip: 'Back', onPressed: onBack, icon: const Icon(Icons.arrow_back)),
            const Spacer(),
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

/// The live captions. Claude's last line streams in at speaking pace when it arrives whole.
class _Captions extends StatefulWidget {
  const _Captions({required this.controller});

  final VoiceCallController controller;

  @override
  State<_Captions> createState() => _CaptionsState();
}

class _CaptionsState extends State<_Captions> {
  Timer? _tick;

  static const _tickMs = 150;
  static const _msPerWord = 330; // about 180 words a minute, a natural speaking pace

  // The reveal is paced by this timer's own ticks (not the wall clock), so it behaves the same under
  // test time. [_following] is the line being revealed; [_ticks] counts ticks since it appeared.
  Caption? _following;
  int _ticks = 0;
  int _builtVisible = -1;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(milliseconds: _tickMs), (_) {
      // Rebuild whenever the number of words to show has changed since the last build (including the
      // step that shows the rest at once when Claude stops talking).
      final cs = widget.controller.captions;
      if (!mounted || cs.isEmpty || !cs.last.fromClaude || cs.last.live) return;
      if (identical(cs.last, _following)) _ticks++;
      if (_visibleWords(cs.last) != _builtVisible) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  int _visibleWords(Caption c) {
    if (!identical(c, _following)) {
      _following = c;
      _ticks = 0;
    }
    final words = c.text.split(' ').length;
    final ms = _ticks * _tickMs;
    // The call is over, or Claude has stopped talking: the rest is already said.
    if (!widget.controller.busy || (!widget.controller.agentSpeaking && ms > 1500)) return words;
    return (ms / _msPerWord).floor() + 1;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = widget.controller;
    final caps = c.captions;
    if (caps.isEmpty) {
      return Center(child: Text(c.live ? 'Claude is joining.' : '', style: theme.textTheme.bodyMedium?.copyWith(color: Colors.white54)));
    }
    final items = <Widget>[];
    for (var i = caps.length - 1, age = 0; i >= 0; i--, age++) {
      final cap = caps[i];
      final opacity = age == 0 ? 1.0 : (age == 1 ? 0.62 : (age == 2 ? 0.4 : 0.24));
      Widget line;
      if (cap.fromClaude) {
        final isLast = i == caps.length - 1;
        final words = cap.text.split(' ');
        final n = (isLast && !cap.live) ? _visibleWords(cap) : words.length;
        if (isLast && !cap.live) _builtVisible = n;
        final shown = words.take(n).join(' ');
        final rest = n >= words.length ? '' : ' ${words.skip(n).join(' ')}';
        const style = TextStyle(color: Colors.white, fontSize: 27, height: 1.3, fontWeight: FontWeight.w500);
        line = Padding(
          padding: const EdgeInsets.fromLTRB(24, 10, 24, 10),
          child: Text.rich(
            TextSpan(children: [
              TextSpan(text: shown),
              // The words not yet said take their room already, so the lines do not jump.
              TextSpan(text: rest, style: const TextStyle(color: Colors.transparent)),
            ]),
            style: style,
          ),
        );
      } else {
        line = Padding(
          padding: const EdgeInsets.fromLTRB(64, 10, 20, 10),
          child: Align(
            alignment: Alignment.centerRight,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
              decoration: BoxDecoration(color: _grey, borderRadius: BorderRadius.circular(24)),
              child: Text(cap.text, style: const TextStyle(color: Colors.white, fontSize: 18, height: 1.3)),
            ),
          ),
        );
      }
      items.add(AnimatedOpacity(duration: const Duration(milliseconds: 400), opacity: opacity, child: line));
    }
    return ShaderMask(
      blendMode: BlendMode.dstIn,
      shaderCallback: (r) => const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Colors.transparent, Colors.white],
        stops: [0, 0.16],
      ).createShader(r),
      child: ListView(reverse: true, padding: const EdgeInsets.only(top: 24, bottom: 64), children: items),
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
