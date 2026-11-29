// The questions of a questions gig, one at a time.
//
//   choice   the options as full-width rows (a chevron on the right, thin dividers), the session's
//            pick tagged "my pick"; a tap records the answer and slides to the next question
//   text     one input with a send arrow
//   confirm  only "Confirm in Claude": it opens the asking session in a new tab, where the person
//            types the yes. Nothing in the app approves anything.
//
// Above each step: the question as a heading and "Step 2/4". A small Back control returns to the
// previous question. After the last step a summary lists the answers, each with "Change".
//
// A tap or a sent text calls [QuestionCards.onAnswer] and the answer line posted to the gig is the
// same as ever (`answer q1: ...`). The agent on a call moves the step with [highlightId].

import 'package:flutter/material.dart';

import 'dictation.dart';
import 'questions.dart';

/// The row that hands a question to the call instead of answering it.
const String askOnCallAnswer = 'Not sure, ask me on a call';

class QuestionCards extends StatefulWidget {
  const QuestionCards({
    super.key,
    required this.questions,
    required this.answers,
    required this.onAnswer,
    required this.onConfirmInClaude,
    this.enabled = true,
    this.highlightId,
    this.highlightTick = 0,
    this.showAskOnCall = false,
    this.showTitle = true,
    this.compact = false,
    this.dictate = true,
  });

  final QuestionSet questions;
  final Map<String, RecordedAnswer> answers;

  /// Sends one answer. Should throw when it fails; the step then stays and says so.
  final Future<void> Function(QuestionItem item, String answer) onAnswer;

  /// Opens the asking session (new tab).
  final void Function(Uri link) onConfirmInClaude;

  /// False when the gig is closed.
  final bool enabled;

  /// The question the call is on, and a counter that moves the step again each time it grows.
  final String? highlightId;
  final int highlightTick;

  /// Adds the last row "Not sure, ask me on a call" to choice and text steps.
  final bool showAskOnCall;

  /// The gig's title above the steps (the call screen has its own).
  final bool showTitle;

  /// Tighter rows and a smaller heading, for the sheet on the call screen.
  final bool compact;

  /// Shows the mic in the answer boxes (off during a live call, which owns the microphone).
  final bool dictate;

  @override
  State<QuestionCards> createState() => _QuestionCardsState();
}

class _QuestionCardsState extends State<QuestionCards> {
  late int _step;
  bool _forward = true;

  List<QuestionItem> get _items => widget.questions.items;

  @override
  void initState() {
    super.initState();
    _step = _firstOpen();
    final h = _indexOf(widget.highlightId);
    if (h != null) _step = h;
  }

  /// The first question still waiting for an answer, or the summary when every answerable one has one.
  int _firstOpen() {
    for (var i = 0; i < _items.length; i++) {
      final item = _items[i];
      if (!item.isConfirm && !widget.answers.containsKey(item.id)) return i;
    }
    return _items.length;
  }

  int? _indexOf(String? id) {
    if (id == null) return null;
    final i = _items.indexWhereId(id);
    return i < 0 ? null : i;
  }

  void _go(int step) {
    final next = step.clamp(0, _items.length);
    if (next == _step) return;
    setState(() {
      _forward = next > _step;
      _step = next;
    });
  }

  @override
  void didUpdateWidget(QuestionCards old) {
    super.didUpdateWidget(old);
    final h = _indexOf(widget.highlightId);
    if (h != null && (widget.highlightId != old.highlightId || widget.highlightTick != old.highlightTick)) {
      _go(h);
    }
    if (_step > _items.length) _step = _items.length;
  }

  Future<void> _answer(QuestionItem item, String answer) async {
    await widget.onAnswer(item, answer);
    if (!mounted) return;
    // Tapping the question the person is on moves them on; changing one from the summary comes back to it.
    final at = _items.indexOf(item);
    if (at == _step) _go(_step + 1);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final set = widget.questions;
    final summary = _step >= _items.length;
    final child = summary
        ? _Summary(
            key: const ValueKey('summary'),
            questions: set,
            answers: widget.answers,
            enabled: widget.enabled,
            onChange: _go,
            onConfirmInClaude: widget.onConfirmInClaude,
          )
        : _Step(
            key: ValueKey('step-$_step-${_items[_step].id}'),
            item: _items[_step],
            number: _step + 1,
            total: _items.length,
            answer: widget.answers[_items[_step].id],
            enabled: widget.enabled,
            sessionUri: set.sessionUri,
            showAskOnCall: widget.showAskOnCall,
            compact: widget.compact,
            dictate: widget.dictate,
            onAnswer: (a) => _answer(_items[_step], a),
            onConfirmInClaude: widget.onConfirmInClaude,
            onBack: _step > 0 ? () => _go(_step - 1) : null,
            onNext: () => _go(_step + 1),
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.showTitle && set.title.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(set.title, style: theme.textTheme.labelMedium?.copyWith(color: cs.onSurfaceVariant)),
          ),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 260),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          transitionBuilder: (w, anim) {
            final incoming = w.key == child.key;
            final dir = _forward ? 1.0 : -1.0;
            final offset = Tween<Offset>(begin: Offset(incoming ? dir * 0.25 : -dir * 0.25, 0), end: Offset.zero).animate(anim);
            return FadeTransition(opacity: anim, child: SlideTransition(position: offset, child: w));
          },
          layoutBuilder: (current, previous) => Stack(
            alignment: Alignment.topCenter,
            children: [...previous, ?current],
          ),
          child: child,
        ),
      ],
    );
  }
}

extension on List<QuestionItem> {
  int indexWhereId(String id) => indexWhere((i) => i.id == id);
}

class _Step extends StatefulWidget {
  const _Step({
    super.key,
    required this.item,
    required this.number,
    required this.total,
    required this.answer,
    required this.enabled,
    required this.sessionUri,
    required this.showAskOnCall,
    required this.compact,
    required this.dictate,
    required this.onAnswer,
    required this.onConfirmInClaude,
    required this.onBack,
    required this.onNext,
  });

  final QuestionItem item;
  final int number;
  final int total;
  final RecordedAnswer? answer;
  final bool enabled;
  final Uri? sessionUri;
  final bool showAskOnCall;
  final bool compact;
  final bool dictate;
  final Future<void> Function(String answer) onAnswer;
  final void Function(Uri link) onConfirmInClaude;
  final VoidCallback? onBack;
  final VoidCallback onNext;

  @override
  State<_Step> createState() => _StepState();
}

class _StepState extends State<_Step> {
  final _text = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _send(String answer) async {
    final a = answer.trim();
    if (a.isEmpty || _busy || !widget.enabled) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onAnswer(a);
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not send it. Try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final item = widget.item;
    final answer = widget.answer;
    final canAct = widget.enabled && !_busy;
    final answered = answer != null && !item.isConfirm;

    final body = <Widget>[];
    switch (item.kind) {
      case QuestionKind.choice:
        for (final o in item.options) {
          body.add(_OptionRow(
            label: o,
            tag: o == item.pick ? 'my pick' : null,
            compact: widget.compact,
            selected: answer?.text == o,
            onTap: canAct ? () => _send(o) : null,
          ));
        }
        if (widget.showAskOnCall) {
          body.add(_OptionRow(
            label: askOnCallAnswer,
            muted: true,
            icon: Icons.call_outlined,
            selected: answer?.text == askOnCallAnswer,
            onTap: canAct ? () => _send(askOnCallAnswer) : null,
          ));
        }
        // Your own answer, typed or spoken, when none of the options fits.
        body.add(const SizedBox(height: 14));
        body.add(_AnswerBox(
          controller: _text,
          hint: 'Or write your own',
          enabled: canAct,
          dictate: widget.dictate,
          onSend: () => _send(_text.text),
        ));
        if (item.defaultAnswer != null && !answered) body.add(_Hint('If you skip this: ${item.defaultAnswer}'));
      case QuestionKind.text:
        body.add(Padding(
          padding: const EdgeInsets.only(top: 8),
          child: _AnswerBox(
            controller: _text,
            hint: answered ? 'Type a new answer' : 'Type your answer',
            enabled: canAct,
            dictate: widget.dictate,
            onSend: () => _send(_text.text),
          ),
        ));
        if (widget.showAskOnCall) {
          body.add(const SizedBox(height: 14));
          body.add(_OptionRow(
            label: askOnCallAnswer,
            muted: true,
            icon: Icons.call_outlined,
            selected: answer?.text == askOnCallAnswer,
            onTap: canAct ? () => _send(askOnCallAnswer) : null,
          ));
        }
        if (item.defaultAnswer != null && !answered) body.add(_Hint('If you skip this: ${item.defaultAnswer}'));
      case QuestionKind.confirm:
        final link = widget.sessionUri;
        body.add(Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.tonalIcon(
              onPressed: link == null ? null : () => widget.onConfirmInClaude(link),
              icon: const Icon(Icons.open_in_new, size: 18),
              label: const Text('Confirm in Claude'),
            ),
          ),
        ));
        body.add(_Hint(link == null
            ? 'The session sent no link. Open it yourself and type your yes there.'
            : 'You type the yes in the Claude chat. Nothing is approved here.'));
    }

    if (answered && item.kind == QuestionKind.text) {
      body.add(Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Text(
          answer.spoken ? 'Your answer: ${answer.text} (said on the call)' : 'Your answer: ${answer.text}',
          style: theme.textTheme.bodyMedium?.copyWith(color: cs.primary, fontWeight: FontWeight.w600),
        ),
      ));
    } else if (answered && answer.spoken && item.kind == QuestionKind.choice) {
      body.add(_Hint('Said on the call: ${answer.text}'));
    }
    if (_error != null) {
      body.add(Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Text(_error!, style: theme.textTheme.bodySmall?.copyWith(color: cs.error)),
      ));
    }

    final hasNext = answered || item.isConfirm;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text(
                item.text,
                style: (widget.compact ? theme.textTheme.titleMedium : theme.textTheme.titleLarge)?.copyWith(fontWeight: FontWeight.w600, height: 1.25),
              ),
            ),
            const SizedBox(width: 12),
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                'Step ${widget.number}/${widget.total}',
                style: theme.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        ...body,
        if (widget.onBack != null || hasNext)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Row(
              children: [
                if (widget.onBack != null)
                  TextButton.icon(
                    onPressed: widget.onBack,
                    style: TextButton.styleFrom(foregroundColor: cs.onSurfaceVariant, visualDensity: VisualDensity.compact),
                    icon: const Icon(Icons.chevron_left, size: 20),
                    label: const Text('Back'),
                  ),
                const Spacer(),
                if (hasNext)
                  TextButton.icon(
                    onPressed: widget.onNext,
                    style: TextButton.styleFrom(foregroundColor: cs.onSurfaceVariant, visualDensity: VisualDensity.compact),
                    iconAlignment: IconAlignment.end,
                    icon: const Icon(Icons.chevron_right, size: 20),
                    label: const Text('Next'),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

/// One option as a full-width row: plain text, a chevron on the right, a thin divider under it.
class _OptionRow extends StatelessWidget {
  const _OptionRow({
    required this.label,
    required this.selected,
    required this.onTap,
    this.tag,
    this.muted = false,
    this.icon,
    this.compact = false,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final String? tag;
  final bool muted;
  final IconData? icon;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final color = selected ? cs.primary : (muted ? cs.onSurfaceVariant : cs.onSurface);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Divider(height: 1, thickness: 1, color: cs.outlineVariant),
        InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: compact ? 48 : 58),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 2, vertical: compact ? 6 : 10),
              child: Row(
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        if (icon != null) ...[Icon(icon, size: 18, color: color), const SizedBox(width: 10)],
                        Flexible(
                          child: Text(
                            label,
                            style: theme.textTheme.bodyLarge?.copyWith(
                              color: color,
                              fontSize: compact ? 16 : 17,
                              fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
                            ),
                          ),
                        ),
                        if (tag != null) ...[
                          const SizedBox(width: 10),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              border: Border.all(color: cs.outline),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(tag!, style: theme.textTheme.labelSmall?.copyWith(color: cs.onSurfaceVariant)),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(selected ? Icons.check : Icons.chevron_right, size: 22, color: selected ? cs.primary : cs.onSurfaceVariant),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// After the last step: every answer, with Change.
class _Summary extends StatelessWidget {
  const _Summary({
    super.key,
    required this.questions,
    required this.answers,
    required this.enabled,
    required this.onChange,
    required this.onConfirmInClaude,
  });

  final QuestionSet questions;
  final Map<String, RecordedAnswer> answers;
  final bool enabled;
  final void Function(int step) onChange;
  final void Function(Uri link) onConfirmInClaude;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final answerable = questions.answerable;
    final done = answerable.where((i) => answers.containsKey(i.id)).length;
    final link = questions.sessionUri;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: Text('Your answers', style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600))),
            Text('$done of ${answerable.length} answered', style: theme.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
          ],
        ),
        const SizedBox(height: 8),
        for (var i = 0; i < questions.items.length; i++) ...[
          Divider(height: 1, thickness: 1, color: cs.outlineVariant),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(questions.items[i].text, style: theme.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
                      const SizedBox(height: 2),
                      if (questions.items[i].isConfirm)
                        Text('Asked in the Claude chat', style: theme.textTheme.bodyLarge)
                      else if (answers[questions.items[i].id] case final a?)
                        Text(
                          a.spoken ? '${a.text} (said on the call)' : a.text,
                          style: theme.textTheme.bodyLarge?.copyWith(fontSize: 17, fontWeight: FontWeight.w600),
                        )
                      else
                        Text('Not answered', style: theme.textTheme.bodyLarge?.copyWith(color: cs.onSurfaceVariant)),
                    ],
                  ),
                ),
                if (questions.items[i].isConfirm)
                  OutlinedButton(
                    onPressed: link == null ? null : () => onConfirmInClaude(link),
                    child: const Text('Confirm in Claude'),
                  )
                else
                  TextButton(
                    onPressed: enabled ? () => onChange(i) : null,
                    child: Text(answers.containsKey(questions.items[i].id) ? 'Change' : 'Answer'),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _Hint extends StatelessWidget {
  const _Hint(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Text(text, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
    );
  }
}

/// The answer box: a rounded field with the EL/EN toggle, a mic and a send arrow. The mic fills the
/// box with what is said (partial words live, then final); the person can edit, then send. When speech
/// recognition cannot run here the mic and toggle are hidden and one line says what to do instead.
class _AnswerBox extends StatefulWidget {
  const _AnswerBox({
    required this.controller,
    required this.hint,
    required this.enabled,
    required this.dictate,
    required this.onSend,
  });

  final TextEditingController controller;
  final String hint;
  final bool enabled;
  final bool dictate;
  final VoidCallback onSend;

  @override
  State<_AnswerBox> createState() => _AnswerBoxState();
}

class _AnswerBoxState extends State<_AnswerBox> {
  String _base = '';
  bool _gone = false;

  Dictation get _d => Dictation.instance;

  @override
  void initState() {
    super.initState();
    _d.addListener(_changed);
    if (widget.dictate) _d.check();
  }

  @override
  void dispose() {
    _gone = true;
    _d.removeListener(_changed);
    if (_d.owner == this) _d.stop();
    super.dispose();
  }

  void _changed() {
    if (mounted && !_gone) setState(() {});
  }

  void _setText(String t) {
    widget.controller.value = TextEditingValue(text: t, selection: TextSelection.collapsed(offset: t.length));
  }

  Future<void> _mic() async {
    if (_d.owner == this) {
      await _d.stop();
      return;
    }
    _base = widget.controller.text.trimRight();
    await _d.start(this, (words, isFinal) {
      if (!mounted) return;
      final t = _base.isEmpty ? words : '$_base $words';
      _setText(t);
      if (isFinal) _base = t;
    }, _changed);
  }

  void _send() {
    if (_d.owner == this) _d.stop();
    widget.onSend();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final listening = _d.owner == this;
    final showMic = widget.dictate && _d.checked && _d.available;
    final noMic = widget.dictate && _d.checked && !_d.available;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(18, 4, 5, 4),
          decoration: BoxDecoration(
            color: cs.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(28),
            border: listening ? Border.all(color: cs.primary, width: 1.5) : null,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: TextField(
                  controller: widget.controller,
                  enabled: widget.enabled,
                  minLines: 1,
                  maxLines: 4,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _send(),
                  style: theme.textTheme.bodyLarge,
                  decoration: InputDecoration(
                    isCollapsed: true,
                    filled: false,
                    contentPadding: const EdgeInsets.symmetric(vertical: 12),
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    hintText: listening ? 'Listening...' : widget.hint,
                    hintStyle: theme.textTheme.bodyLarge?.copyWith(fontSize: 15, color: cs.onSurfaceVariant),
                  ),
                ),
              ),
              if (showMic) ...[
                _LangToggle(lang: _d.lang, onPick: widget.enabled ? _d.setLang : null),
                const SizedBox(width: 2),
                IconButton(
                  tooltip: listening ? 'Stop listening' : 'Talk to answer',
                  onPressed: widget.enabled ? _mic : null,
                  style: IconButton.styleFrom(
                    backgroundColor: listening ? cs.primary : Colors.transparent,
                    foregroundColor: listening ? cs.onPrimary : cs.onSurface,
                  ),
                  icon: Icon(listening ? Icons.mic : Icons.mic_none, size: 22),
                ),
              ],
              IconButton.filled(
                tooltip: 'Send',
                onPressed: widget.enabled ? _send : null,
                icon: const Icon(Icons.arrow_upward, size: 20),
              ),
            ],
          ),
        ),
        if (noMic)
          Padding(
            padding: const EdgeInsets.only(top: 6, left: 6),
            child: Text(
              'Use the mic on your keyboard to talk instead.',
              style: theme.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
            ),
          ),
      ],
    );
  }
}

/// A small EL | EN switch for the language that is listened for.
class _LangToggle extends StatelessWidget {
  const _LangToggle({required this.lang, required this.onPick});

  final String lang;
  final Future<void> Function(String lang)? onPick;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    Widget cell(String code, String label) {
      final on = lang == code;
      return InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onPick == null ? null : () => onPick!(code),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
          decoration: BoxDecoration(color: on ? cs.primary : Colors.transparent, borderRadius: BorderRadius.circular(14)),
          child: Text(
            label,
            style: theme.textTheme.labelMedium?.copyWith(
              color: on ? cs.onPrimary : cs.onSurfaceVariant,
              fontWeight: on ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ),
      );
    }

    return Semantics(
      label: 'Speech language',
      child: Container(
        decoration: BoxDecoration(border: Border.all(color: cs.outlineVariant), borderRadius: BorderRadius.circular(16)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [cell('el', 'EL'), cell('en', 'EN')]),
      ),
    );
  }
}
