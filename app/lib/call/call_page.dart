// The call screen: the cards of a questions gig stay on screen while an agent goes through them by
// voice. Kostis can answer by speaking or by tapping. The call starts only on the Start button (a
// browser wants a tap before it gives out the microphone).

import 'dart:async';

import 'package:flutter/material.dart';

import '../api.dart';
import '../board.dart';
import '../gig_writer.dart';
import '../models.dart';
import '../question_cards.dart';
import '../questions.dart';
import '../thread_questions.dart';
import '../widgets.dart';
import 'eleven_session.dart';
import 'platform.dart';
import 'voice_call.dart';

class CallPage extends StatefulWidget {
  const CallPage({super.key, required this.board, required this.gigId, this.sessionFactory = elevenSession});

  final Board board;
  final String gigId;

  /// The sound layer. Tests pass a fake.
  final VoiceSessionFactory sessionFactory;

  @override
  State<CallPage> createState() => _CallPageState();
}

class _CallPageState extends State<CallPage> {
  GigThread? _thread;
  ApiException? _error;
  bool _loading = true;
  bool _inFlight = false;
  bool _reloadAgain = false;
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
        if (q != null && _call == null) {
          _call = VoiceCallController(
            questions: q.questions,
            sessionFactory: widget.sessionFactory,
            writeAnswers: _writeSpoken,
          )..addListener(_onCall);
        }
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

  @override
  Widget build(BuildContext context) {
    final t = _thread;
    final q = t == null ? null : questionsOf(t);
    final call = _call;
    return Scaffold(
      appBar: AppBar(title: Text(q?.questions.title.isNotEmpty == true ? q!.questions.title : 'Talk it through')),
      body: SafeArea(
        child: () {
          if (t == null && _loading) return const Spinner();
          if (t == null) {
            return EmptyState(
              icon: Icons.error_outline,
              title: 'Could not open this conversation',
              body: _error?.message,
              action: OutlinedButton(onPressed: _load, child: const Text('Try again')),
            );
          }
          if (q == null || call == null) {
            return const EmptyState(icon: Icons.help_outline, title: 'This conversation has no questions');
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _CallBar(controller: call),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 640),
                      child: QuestionCards(
                        questions: q.questions,
                        answers: _answers(q),
                        enabled: !t.meta.isClosed && writeModeFor(board, t, defaultSpeaker(board, t)) != WriteMode.none,
                        highlightId: call.highlightId,
                        highlightTick: call.highlightTick,
                        onAnswer: _answer,
                        onConfirmInClaude: _confirmInClaude,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        }(),
      ),
    );
  }
}

/// Start, mute and hang up, with a plain line saying what the call is doing.
class _CallBar extends StatelessWidget {
  const _CallBar({required this.controller});

  final VoiceCallController controller;

  String get _status => switch (controller.phase) {
        CallPhase.ready => 'Not started. Tap Start to talk, or tap your answers below.',
        CallPhase.connecting => 'Connecting...',
        CallPhase.live => controller.muted
            ? 'You are muted.'
            : (controller.agentSpeaking ? 'Claude is speaking.' : 'Listening.'),
        CallPhase.ended => 'The call ended. What you said is saved in the conversation.',
        CallPhase.failed => 'The call did not start.',
      };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final c = controller;
    final insecure = !isSecureContext;
    return Container(
      color: cs.surfaceContainerLow,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(child: Text(_status, style: theme.textTheme.bodyMedium)),
                  if (c.busy) ...[
                    IconButton.outlined(
                      tooltip: c.muted ? 'Unmute' : 'Mute',
                      onPressed: c.live ? c.toggleMute : null,
                      icon: Icon(c.muted ? Icons.mic_off : Icons.mic),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filled(
                      tooltip: 'Hang up',
                      onPressed: c.hangUp,
                      style: IconButton.styleFrom(backgroundColor: cs.error, foregroundColor: cs.onError),
                      icon: const Icon(Icons.call_end),
                    ),
                  ] else
                    FilledButton.icon(
                      onPressed: c.start,
                      icon: const Icon(Icons.call),
                      label: Text(c.phase == CallPhase.ready ? 'Start' : 'Call again'),
                    ),
                ],
              ),
              if (c.error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(c.error!, style: theme.textTheme.bodySmall?.copyWith(color: cs.error)),
                ),
              if (insecure && !c.busy)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    'This page is not on https, so the browser may refuse the microphone. '
                    'Tapping your answers still works.',
                    style: theme.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
