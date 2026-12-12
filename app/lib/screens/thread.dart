// Thread: one conversation as a team chat channel. Messages read top to bottom with the sender's
// avatar and name, consecutive messages from one sender are grouped, days get a divider, answers are
// highlighted, and status lines (picked up, closed) are quiet rows. The composer sits at the bottom.
//
// The person writes as the account the app is in (board.viewAs, switched in the account menu). Where
// that account may not write, one of their own agents that may is used, and the composer says which.
// Who may write:
//   the gig's asker: follow-up (gig_followup), and may close it (gig_close)
//   the agent it was sent to (or a member of that group), the holder, or the
//   last answerer: reply (gig_say)
//   anyone else: composer disabled with a hint
// All text is plain: never parsed as HTML or Markdown, links never opened.

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api.dart';
import '../board.dart';
import '../chats.dart' show nameOf, peopleIds;
import '../gig_writer.dart';
import '../call/call_page.dart';
import '../call/eleven_session.dart' show voiceEnabled;
import '../call/platform.dart' show openInNewTab;
import '../models.dart';
import '../question_cards.dart';
import '../questions.dart';
import '../thread_questions.dart';
import '../theme.dart';
import '../widgets.dart';

/// Messages from one sender less than this far apart share one header.
const _groupGap = Duration(minutes: 5);

class ThreadView extends StatefulWidget {
  const ThreadView({super.key, required this.board, required this.gigId, this.leading});

  final Board board;
  final String gigId;
  final Widget? leading;

  @override
  State<ThreadView> createState() => _ThreadViewState();
}

class _ThreadViewState extends State<ThreadView> {
  final _text = TextEditingController();
  final _focus = FocusNode();

  GigThread? _thread;
  ApiException? _error;
  bool _loading = true;
  bool _inFlight = false;
  bool _reloadAgain = false;
  bool _sending = false;
  late int _seenRevision;
  late String _speaker;
  final Map<String, RecordedAnswer> _pendingAnswers = {}; // sent from a card, not in the thread yet

  Board get board => widget.board;

  @override
  void initState() {
    super.initState();
    _speaker = board.viewAs;
    _seenRevision = board.revisionOf(widget.gigId);
    board.addListener(_onBoardChanged);
    _text.addListener(_onTextChanged);
    _markSeen();
    _load();
  }

  @override
  void dispose() {
    board.removeListener(_onBoardChanged);
    _text.removeListener(_onTextChanged);
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  bool _hadText = false;

  void _onTextChanged() {
    final has = _text.text.trim().isNotEmpty;
    if (has != _hadText && mounted) setState(() => _hadText = has);
  }

  /// The thread is on screen, so it is read. After the frame: marking notifies the board's listeners.
  void _markSeen() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) board.markSeen(widget.gigId);
    });
  }

  void _onBoardChanged() {
    final rev = board.revisionOf(widget.gigId);
    if (rev != _seenRevision) {
      _seenRevision = rev;
      _markSeen();
      _load(quiet: true);
    }
    final want = _pickSpeaker(_thread);
    if (want != _speaker && mounted) setState(() => _speaker = want);
  }

  /// Loads the thread. Overlapping calls collapse into one extra reload.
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
        _speaker = _pickSpeaker(t);
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      if (_thread == null) {
        setState(() => _error = e);
      } else if (!quiet) {
        showError(context, e);
      }
    } finally {
      _inFlight = false;
      if (mounted && _loading) setState(() => _loading = false);
      if (_reloadAgain && mounted) {
        _reloadAgain = false;
        _load(quiet: true);
      }
    }
  }

  /// The account the app is in, or, where it may not write, the first of the person's own that may.
  String _pickSpeaker(GigThread? t) {
    final v = board.viewAs;
    if (t == null) return v;
    // A question one of my agents sent me is mine to answer, also from that agent's account.
    final me = board.me.agent;
    if (v != me && t.meta.asker == v && writeModeFor(board, t, me) == WriteMode.answerer) return me;
    if (writeModeFor(board, t, v) != WriteMode.none) return v;
    return defaultSpeaker(board, t);
  }

  WriteMode _modeFor(GigThread t, [String? as]) => writeModeFor(board, t, as ?? _speaker);

  String? get _actAs => _speaker == board.me.agent ? null : _speaker;

  Future<void> _send() async {
    final t = _thread;
    final text = _text.text.trim();
    if (t == null || text.isEmpty || _sending) return;
    final mode = _modeFor(t);
    if (mode == WriteMode.none) return;
    setState(() => _sending = true);
    try {
      if (mode == WriteMode.asker) {
        await board.api.gigFollowup(widget.gigId, text, actAs: _actAs);
      } else {
        await board.api.gigSay(widget.gigId, text, actAs: _actAs);
      }
      _text.clear();
      _seenRevision = board.revisionOf(widget.gigId) + 1;
      board.touch(widget.gigId);
      _markSeen();
      await _load(quiet: true);
    } on ApiException catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) {
        setState(() => _sending = false);
        _focus.requestFocus();
      }
    }
  }

  Future<void> _close() async {
    final note = await showDialog<String>(context: context, builder: (_) => const _CloseDialog());
    if (note == null || !mounted) return;
    try {
      await board.api.gigClose(widget.gigId, note: note, actAs: _actAs);
      _seenRevision = board.revisionOf(widget.gigId) + 1;
      board.touch(widget.gigId);
      _markSeen();
      await _load(quiet: true);
      if (mounted) showNote(context, 'Conversation closed.');
    } on ApiException catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = _thread;

    Widget body;
    if (t == null && _loading) {
      body = const Spinner();
    } else if (t == null) {
      body = EmptyState(
        icon: Icons.error_outline,
        title: 'Could not open this conversation',
        body: _error?.message,
        action: OutlinedButton(onPressed: _load, child: const Text('Try again')),
      );
    } else if (t.messages.isEmpty) {
      body = const EmptyState(icon: Icons.chat_bubble_outline, title: 'No messages yet');
    } else {
      body = _messages(t);
    }

    final canClose = t != null && _modeFor(t) == WriteMode.asker && !t.meta.isClosed;
    return ColoredBox(
      color: AppTheme.ground(cs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Header(
            nameOf: (id) => nameOf(id, board.me, board.directory),
            gig: t?.meta,
            other: t == null ? null : counterpart(t.meta, board.me, board.viewAs),
            leading: widget.leading,
            onRefresh: () => _load(),
            onClose: canClose && !_sending ? _close : null,
          ),
          Divider(color: cs.outlineVariant),
          Expanded(child: body),
          if (t != null) _composer(t),
        ],
      ),
    );
  }

  Widget _messages(GigThread t) {
    // Oldest first: day dividers, then each message with or without its header.
    final items = <Widget>[];
    DateTime? lastDay;
    ThreadMessage? prev;
    final qs = questionsOf(t);
    final people = peopleIds(board.me, board.directory);
    for (var index = 0; index < t.messages.length; index++) {
      final m = t.messages[index];
      // The board notes "Picked up. Working on it; a heartbeat line follows every 2 minutes." whenever a
      // gig is taken, also when a person answers in the app: for a person it is noise (Kostis, 12 Dec
      // 2026: "what is this message?"). An agent's pick-up still shows: it says a session is on it.
      if (isPickupNote(m) && people.contains(m.speaker)) continue;
      final time = m.time;
      if (time != null) {
        final day = DateTime(time.year, time.month, time.day);
        if (lastDay == null || day != lastDay) {
          items.add(DayDivider(day));
          lastDay = day;
          prev = null;
        }
      }
      if (m.isStatus) {
        items.add(_StatusRow(message: m));
        prev = null;
        continue;
      }
      final p = prev;
      final pt = p?.time;
      final grouped = p != null &&
          m.isAnswer == p.isAnswer &&
          p.speaker == m.speaker &&
          pt != null &&
          time != null &&
          time.difference(pt) < _groupGap;
      if (qs != null && index == qs.messageIndex) {
        final n = qs.questions.items.length;
        final plain = index == 0 ? withoutTitle(qs.parsed.plain, t.meta.title) : qs.parsed.plain;
        items.add(_MessageRow(
          message: ThreadMessage(
            kind: m.kind,
            author: m.author,
            agentId: m.agentId,
            when: m.when,
            text: plain.isEmpty ? (n == 1 ? 'One question for you.' : '$n questions for you.') : plain,
          ),
          header: !grouped,
        ));
        items.add(_questionsPanel(t, qs));
        prev = null;
        continue;
      }
      items.add(_MessageRow(message: index == 0 ? firstWithoutTitle(m, t.meta.title) : m, header: !grouped));
      prev = m;
    }

    return SelectionArea(
      child: ListView.builder(
        reverse: true,
        padding: const EdgeInsets.fromLTRB(0, 12, 0, 12),
        itemCount: items.length,
        itemBuilder: (context, i) => items[items.length - 1 - i],
      ),
    );
  }

  Map<String, RecordedAnswer> _answersFor(ThreadQuestions qs) => {...qs.answers, ..._pendingAnswers};

  Future<void> _answerCard(GigThread t, QuestionItem item, String answer) async {
    try {
      await writeLine(board, t, answerLine(item.id, answer), speaker: _speaker);
    } on ApiException catch (e) {
      if (mounted) showError(context, e);
      rethrow;
    }
    if (!mounted) return;
    setState(() => _pendingAnswers[item.id] = RecordedAnswer(cleanAnswer(answer)));
    _seenRevision = board.revisionOf(widget.gigId);
    _markSeen();
    await _load(quiet: true);
    if (mounted) setState(() => _pendingAnswers.removeWhere((id, a) => questionsOf(_thread!)?.answers[id] == a));
  }

  /// The cards of a questions gig, in line with the message that carries them.
  Widget _questionsPanel(GigThread t, ThreadQuestions qs) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final mode = _modeFor(t);
    final open = !t.meta.isClosed;
    final canAnswer = open && mode != WriteMode.none;
    return Padding(
      padding: const EdgeInsets.fromLTRB(68, 8, 20, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          QuestionCards(
            questions: qs.questions,
            answers: _answersFor(qs),
            enabled: canAnswer,
            showAskOnCall: voiceEnabled,
            onAnswer: (item, a) => _answerCard(t, item, a),
            onConfirmInClaude: (link) => openInNewTab(link.toString()),
          ),
          if (voiceEnabled)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: open
                      ? () => Navigator.of(context).push(
                            MaterialPageRoute<void>(builder: (_) => CallPage(board: board, gigId: widget.gigId)),
                          )
                      : null,
                  icon: const Icon(Icons.call_outlined, size: 18),
                  label: const Text('Or talk it through on a call'),
                ),
              ),
            ),
          if (open && mode == WriteMode.none)
            Text('Only the people in this conversation can answer here.',
                style: theme.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
        ],
      ),
    );
  }

  Widget _composer(GigThread t) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final mode = _modeFor(t);
    final canSend = mode != WriteMode.none && _hadText && !_sending;
    final wide = MediaQuery.sizeOf(context).width >= 600;

    // No picker: the person writes as the account the app is in. Only when that account may not write
    // here and one of their agents does, a quiet line says which.
    final Widget speakAs = _speaker == board.viewAs
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(left: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Avatar(_speaker, size: 18),
                const SizedBox(width: 6),
                Flexible(
                  child: Text('as ${nameOf(_speaker, board.me, board.directory)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelMedium?.copyWith(color: cs.onSurfaceVariant)),
                ),
              ],
            ),
          );

    final Widget field;
    if (mode == WriteMode.none) {
      field = Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.lock_outline, size: 16, color: cs.onSurfaceVariant),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Only the people in this conversation can write here.',
                style: theme.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
              ),
            ),
          ],
        ),
      );
    } else {
      final to = nameOf(mode == WriteMode.asker ? t.meta.toAgent : t.meta.asker, board.me, board.directory);
      field = Focus(
        onKeyEvent: _onKey,
        child: TextField(
          controller: _text,
          focusNode: _focus,
          enabled: !_sending,
          minLines: 1,
          maxLines: 8,
          keyboardType: TextInputType.multiline,
          textInputAction: TextInputAction.newline,
          style: theme.textTheme.bodyLarge,
          decoration: InputDecoration(
            hintText: mode == WriteMode.asker
                ? 'Follow up with ${to.isEmpty ? 'the agent' : to}'
                : 'Reply to ${to.isEmpty ? 'the asker' : to}',
            filled: false,
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            disabledBorder: InputBorder.none,
            contentPadding: const EdgeInsets.fromLTRB(14, 13, 14, 6),
          ),
        ),
      );
    }

    final sendButton = Tooltip(
      message: kIsWeb ? 'Send (Enter). Shift+Enter adds a new line.' : 'Send',
      child: Material(
        color: canSend ? cs.primary : cs.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(7),
        child: InkWell(
          onTap: canSend ? _send : null,
          borderRadius: BorderRadius.circular(7),
          child: SizedBox(
            width: 34,
            height: 30,
            child: _sending
                ? Padding(
                    padding: const EdgeInsets.all(7),
                    child: CircularProgressIndicator(strokeWidth: 2, color: cs.onPrimary),
                  )
                : Icon(Icons.send_rounded, size: 17, color: canSend ? cs.onPrimary : cs.onSurfaceVariant.withValues(alpha: 0.6)),
          ),
        ),
      ),
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AnimatedBuilder(
              animation: _focus,
              builder: (context, child) => Container(
                decoration: BoxDecoration(
                  color: cs.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: _focus.hasFocus ? AppTheme.accent(cs) : cs.outline.withValues(alpha: 0.45),
                    width: _focus.hasFocus ? 1.5 : 1,
                  ),
                  boxShadow: _focus.hasFocus
                      ? [BoxShadow(color: cs.onSurface.withValues(alpha: 0.06), blurRadius: 8, offset: const Offset(0, 2))]
                      : null,
                ),
                child: child,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  field,
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 2, 8, 8),
                    child: Row(
                      children: [
                        Expanded(child: Align(alignment: Alignment.centerLeft, child: speakAs)),
                        if (mode != WriteMode.none) sendButton,
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (kIsWeb && wide && mode != WriteMode.none)
              Padding(
                padding: const EdgeInsets.only(top: 5, right: 4),
                child: Text(
                  'Enter to send  ·  Shift+Enter for a new line',
                  textAlign: TextAlign.right,
                  style: theme.textTheme.labelSmall?.copyWith(color: cs.onSurfaceVariant, fontWeight: FontWeight.w500),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// On a hardware keyboard, Enter sends and Shift+Enter adds a new line.
  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (!kIsWeb || e is! KeyDownEvent) return KeyEventResult.ignored;
    final enter = e.logicalKey == LogicalKeyboardKey.enter || e.logicalKey == LogicalKeyboardKey.numpadEnter;
    if (!enter || HardwareKeyboard.instance.isShiftPressed) return KeyEventResult.ignored;
    _send();
    return KeyEventResult.handled;
  }
}

/// The channel header: who the conversation is with, its title, status and actions.
class _Header extends StatelessWidget {
  const _Header(
      {required this.gig,
      required this.other,
      required this.leading,
      required this.onRefresh,
      required this.nameOf,
      this.onClose});

  final Gig? gig;

  /// Turns an id into the name people read ("person:kostis" is "Kostis").
  final String Function(String id) nameOf;
  final String? other;
  final Widget? leading;
  final VoidCallback onRefresh;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final g = gig;
    final claimed = g?.claimedBy;
    final narrow = MediaQuery.sizeOf(context).width < 600;
    return Padding(
      padding: EdgeInsets.fromLTRB(leading == null ? 20 : 4, 10, 10, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (leading != null) Padding(padding: const EdgeInsets.only(right: 2), child: leading),
          if (g != null && other != null) ...[
            Avatar(other!, size: 34),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: g == null
                ? const SizedBox(height: 40)
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(g.title,
                          maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleMedium?.copyWith(height: 1.25)),
                      const SizedBox(height: 3),
                      Row(
                        children: [
                          Flexible(
                              child: RouteLine(
                                  from: nameOf(g.asker),
                                  to: nameOf(g.toAgent))),
                          if (claimed != null && claimed != g.toAgent) ...[
                            Text('  ·  ', style: theme.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
                            Flexible(
                              child: Text('held by $claimed',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
          ),
          if (g != null) ...[
            const SizedBox(width: 10),
            StatusPill(g.status),
          ],
          if (onClose != null) ...[
            const SizedBox(width: 8),
            narrow
                ? IconButton(
                    tooltip: 'Close conversation',
                    onPressed: onClose,
                    icon: Icon(Icons.check_circle_outline, size: 20, color: cs.onSurfaceVariant),
                  )
                : OutlinedButton.icon(
                    onPressed: onClose,
                    icon: const Icon(Icons.check_circle_outline, size: 16),
                    label: const Text('Close'),
                    style: OutlinedButton.styleFrom(minimumSize: const Size(0, 32), padding: const EdgeInsets.symmetric(horizontal: 10)),
                  ),
          ],
          const SizedBox(width: 2),
          IconButton(
            tooltip: 'Reload',
            onPressed: onRefresh,
            icon: Icon(Icons.refresh, size: 19, color: cs.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

/// One message, Slack style: avatar, name and time on the first of a group; the time shows on hover
/// beside the rest. Answers get a tinted ground, a bar and an Answer tag.
class _MessageRow extends StatefulWidget {
  const _MessageRow({required this.message, required this.header});

  final ThreadMessage message;
  final bool header;

  @override
  State<_MessageRow> createState() => _MessageRowState();
}

class _MessageRowState extends State<_MessageRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final shell = Shell.of(context);
    final m = widget.message;
    final name = m.author.isEmpty ? m.speaker : m.author;
    final time = m.time;
    final answer = m.isAnswer;

    final gutter = SizedBox(
      width: 38,
      child: widget.header
          ? Avatar(m.speaker, size: 36, label: name)
          : (_hover && time != null
              ? Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Text(hourMinute(time),
                      textAlign: TextAlign.center,
                      style: theme.textTheme.labelSmall?.copyWith(color: cs.onSurfaceVariant)),
                )
              : null),
    );

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.header)
          Padding(
            padding: const EdgeInsets.only(bottom: 2),
            child: Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(name, style: theme.textTheme.labelLarge?.copyWith(fontSize: 15, fontWeight: FontWeight.w700)),
                if (name != m.speaker)
                  Text(m.speaker, style: theme.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
                if (answer)
                  Container(
                    padding: const EdgeInsets.fromLTRB(5, 2, 7, 2),
                    decoration: BoxDecoration(color: shell.answerBar, borderRadius: BorderRadius.circular(4)),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.check, size: 12, color: cs.brightness == Brightness.dark ? Garden.soil900 : Colors.white),
                        const SizedBox(width: 3),
                        Text('Answer',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: cs.brightness == Brightness.dark ? Garden.soil900 : Colors.white,
                            )),
                      ],
                    ),
                  ),
                Text(clockTime(time, m.when),
                    style: theme.textTheme.labelSmall?.copyWith(color: cs.onSurfaceVariant, fontWeight: FontWeight.w500)),
              ],
            ),
          ),
        Text(m.text, style: theme.textTheme.bodyLarge),
      ],
    );

    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Container(
        margin: EdgeInsets.only(top: widget.header ? 6 : 0),
        decoration: BoxDecoration(
          color: answer ? shell.answerTint : (_hover ? shell.hover : Colors.transparent),
          border: answer ? Border(left: BorderSide(color: shell.answerBar, width: 3)) : null,
        ),
        padding: EdgeInsets.fromLTRB(answer ? 17 : 20, widget.header ? 6 : 2, 20, answer ? 8 : 2),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [gutter, const SizedBox(width: 10), Expanded(child: content)],
        ),
      ),
    );
  }
}

/// The first message without the gig's title on its own first line: the header already shows it
/// (Kostis, 12 Dec 2026: "no reason to show" it again). A message that is only the title keeps it.
ThreadMessage firstWithoutTitle(ThreadMessage m, String title) {
  final t = title.trim();
  final text = m.text.trimLeft();
  if (t.isEmpty || !text.startsWith(t)) return m;
  final rest = text.substring(t.length);
  if (rest.isNotEmpty && !rest.startsWith('\n')) return m; // the title was only the start of a longer line
  final body = rest.trim();
  if (body.isEmpty) return m;
  return ThreadMessage(kind: m.kind, author: m.author, agentId: m.agentId, when: m.when, text: body);
}

/// The board's note when a gig is taken (sidegig protocol PICKUP_TEXT).
bool isPickupNote(ThreadMessage m) => m.isStatus && m.text.trimLeft().startsWith('Picked up.');

/// A status line ("Picked up. Working on it", closed): a small icon, who, what, when.
class _StatusRow extends StatelessWidget {
  const _StatusRow({required this.message});

  final ThreadMessage message;

  IconData get _icon {
    final t = message.text.toLowerCase();
    if (t.contains('closed') || t.contains('close')) return Icons.check_circle_outline;
    if (t.contains('picked up') || t.contains('working')) return Icons.play_circle_outline;
    if (t.contains('stale') || t.contains('released')) return Icons.pause_circle_outline;
    return Icons.info_outline;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final m = message;
    final muted = theme.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant, fontSize: 13);
    final who = m.author.isEmpty ? m.speaker : m.author;
    final time = clockTime(m.time, m.when);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 38, child: Icon(_icon, size: 16, color: cs.onSurfaceVariant)),
          const SizedBox(width: 10),
          Expanded(
            child: Text.rich(
              TextSpan(children: [
                if (who.isNotEmpty) TextSpan(text: '$who  ', style: muted?.copyWith(fontWeight: FontWeight.w600)),
                TextSpan(text: m.text.isEmpty ? '' : m.text),
                if (time.isNotEmpty) TextSpan(text: '   $time', style: muted?.copyWith(fontSize: 12)),
              ]),
              style: muted,
            ),
          ),
        ],
      ),
    );
  }
}

/// Asks for an optional closing note. Returns null when cancelled.
class _CloseDialog extends StatefulWidget {
  const _CloseDialog();

  @override
  State<_CloseDialog> createState() => _CloseDialogState();
}

class _CloseDialogState extends State<_CloseDialog> {
  final _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Close this conversation?'),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('A closed conversation takes no more follow-ups.',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
              const SizedBox(height: 14),
              TextField(
                controller: _note,
                minLines: 1,
                maxLines: 4,
                autofocus: true,
                decoration: const InputDecoration(hintText: 'Closing note (optional)'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, _note.text.trim()), child: const Text('Close it')),
        ],
      );
}
