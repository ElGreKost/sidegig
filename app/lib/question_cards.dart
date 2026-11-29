// The question cards of a questions gig.
//
//   choice   option buttons, the session's pick marked "(my pick)"
//   text     a short input
//   confirm  only "Confirm in Claude": it opens the asking session in a new tab, where the person
//            types the yes. Nothing in the app approves anything.
//
// A tap or a sent text calls [QuestionCards.onAnswer]. An answered card shows the answer (and
// "said on the call" for a spoken one) and stays open to change: a new answer wins.

import 'package:flutter/material.dart';

import 'questions.dart';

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
  });

  final QuestionSet questions;
  final Map<String, RecordedAnswer> answers;

  /// Sends one answer. Should throw when it fails; the card then keeps what was typed.
  final Future<void> Function(QuestionItem item, String answer) onAnswer;

  /// Opens the asking session (new tab).
  final void Function(Uri link) onConfirmInClaude;

  /// False when the gig is closed.
  final bool enabled;

  /// The card to light up, and a counter that scrolls to it again each time it grows.
  final String? highlightId;
  final int highlightTick;

  @override
  State<QuestionCards> createState() => _QuestionCardsState();
}

class _QuestionCardsState extends State<QuestionCards> {
  final Map<String, GlobalKey> _keys = {};

  GlobalKey _key(String id) => _keys.putIfAbsent(id, GlobalKey.new);

  @override
  void didUpdateWidget(QuestionCards old) {
    super.didUpdateWidget(old);
    final id = widget.highlightId;
    if (id != null && (id != old.highlightId || widget.highlightTick != old.highlightTick)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final ctx = _keys[id]?.currentContext;
        if (ctx != null && ctx.mounted) {
          Scrollable.ensureVisible(ctx, duration: const Duration(milliseconds: 300), alignment: 0.15, curve: Curves.easeOut);
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final set = widget.questions;
    final answered = set.answerable.where((i) => widget.answers.containsKey(i.id)).length;
    final total = set.answerable.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(2, 4, 2, 8),
          child: Text(
            total == 0
                ? (set.title.isEmpty ? 'Questions' : set.title)
                : '${set.title.isEmpty ? 'Questions' : set.title}  ($answered of $total answered)',
            style: theme.textTheme.titleSmall?.copyWith(color: cs.onSurface),
          ),
        ),
        for (final item in set.items)
          Padding(
            key: _key(item.id),
            padding: const EdgeInsets.only(bottom: 10),
            child: QuestionCard(
              item: item,
              answer: widget.answers[item.id],
              enabled: widget.enabled,
              highlighted: widget.highlightId == item.id,
              sessionUri: set.sessionUri,
              onAnswer: (a) => widget.onAnswer(item, a),
              onConfirmInClaude: widget.onConfirmInClaude,
            ),
          ),
      ],
    );
  }
}

class QuestionCard extends StatefulWidget {
  const QuestionCard({
    super.key,
    required this.item,
    required this.answer,
    required this.enabled,
    required this.highlighted,
    required this.sessionUri,
    required this.onAnswer,
    required this.onConfirmInClaude,
  });

  final QuestionItem item;
  final RecordedAnswer? answer;
  final bool enabled;
  final bool highlighted;
  final Uri? sessionUri;
  final Future<void> Function(String answer) onAnswer;
  final void Function(Uri link) onConfirmInClaude;

  @override
  State<QuestionCard> createState() => _QuestionCardState();
}

class _QuestionCardState extends State<QuestionCard> {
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
    if (a.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onAnswer(a);
      if (mounted && widget.item.kind == QuestionKind.text) _text.clear();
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

    final children = <Widget>[
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
            margin: const EdgeInsets.only(right: 10, top: 1),
            decoration: BoxDecoration(color: cs.surfaceContainerHigh, borderRadius: BorderRadius.circular(5)),
            child: Text(item.id, style: theme.textTheme.labelSmall?.copyWith(color: cs.onSurfaceVariant)),
          ),
          Expanded(child: Text(item.text, style: theme.textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w600))),
          if (answer != null && !item.isConfirm) Icon(Icons.check_circle, size: 18, color: cs.primary),
        ],
      ),
      const SizedBox(height: 10),
    ];

    switch (item.kind) {
      case QuestionKind.choice:
        children.add(Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final o in item.options)
              _OptionButton(
                label: o == item.pick ? '$o (my pick)' : o,
                selected: answer?.text == o,
                onPressed: canAct ? () => _send(o) : null,
              ),
          ],
        ));
        if (item.defaultAnswer != null && answer == null) {
          children.add(_Hint('If you skip this: ${item.defaultAnswer}'));
        }
      case QuestionKind.text:
        children.add(Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: TextField(
                controller: _text,
                enabled: canAct,
                minLines: 1,
                maxLines: 3,
                textInputAction: TextInputAction.send,
                onSubmitted: _send,
                decoration: InputDecoration(
                  isDense: true,
                  hintText: answer == null ? 'Type your answer' : 'Type a new answer',
                ),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: canAct ? () => _send(_text.text) : null,
              style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
              child: const Text('Send'),
            ),
          ],
        ));
        if (item.defaultAnswer != null && answer == null) {
          children.add(_Hint('If you skip this: ${item.defaultAnswer}'));
        }
      case QuestionKind.confirm:
        final link = widget.sessionUri;
        children.add(Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.tonalIcon(
            onPressed: link == null ? null : () => widget.onConfirmInClaude(link),
            icon: const Icon(Icons.open_in_new, size: 18),
            label: const Text('Confirm in Claude'),
          ),
        ));
        children.add(_Hint(link == null
            ? 'The session sent no link. Open it yourself and type your yes there.'
            : 'You type the yes in the Claude chat. Nothing is approved here.'));
    }

    if (answer != null && !item.isConfirm) {
      children.add(Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Text(
          answer.spoken ? 'Answer: ${answer.text} (said on the call)' : 'Answer: ${answer.text}',
          style: theme.textTheme.bodyMedium?.copyWith(color: cs.primary, fontWeight: FontWeight.w600),
        ),
      ));
    }
    if (_error != null) {
      children.add(Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Text(_error!, style: theme.textTheme.bodySmall?.copyWith(color: cs.error)),
      ));
    }

    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: widget.highlighted ? cs.primaryContainer.withValues(alpha: 0.55) : cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: widget.highlighted ? cs.primary : cs.outlineVariant,
          width: widget.highlighted ? 2 : 1,
        ),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children),
    );
  }
}

class _OptionButton extends StatelessWidget {
  const _OptionButton({required this.label, required this.selected, required this.onPressed});

  final String label;
  final bool selected;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final style = ButtonStyle(minimumSize: WidgetStateProperty.all(const Size(0, 44)));
    return selected
        ? FilledButton(onPressed: onPressed, style: style, child: Text(label))
        : OutlinedButton(onPressed: onPressed, style: style, child: Text(label));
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
