// The thread of a chat. When the counterpart holds several gigs, a slim strip above the thread lists
// them so the person can switch; the thread itself is the existing [ThreadView].

import 'package:flutter/material.dart';

import '../board.dart';
import '../chats.dart';
import '../models.dart';
import '../theme.dart';
import 'thread.dart';

class ChatThread extends StatelessWidget {
  const ChatThread({super.key, required this.board, required this.gigId, required this.onPick, this.leading});

  final Board board;
  final String gigId;

  /// Switches to another gig of the same counterpart.
  final ValueChanged<String> onPick;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Always the first slot, so the thread below keeps its state when the strip comes and goes.
        ListenableBuilder(
          listenable: board,
          builder: (context, _) {
            final holder = entryHolding(chatsFor(board), gigId);
            final gigs = holder?.gigs ?? const <Gig>[];
            if (gigs.length < 2) return const SizedBox.shrink();
            return GigStrip(gigs: gigs, selectedId: gigId, needing: {for (final g in holder!.needing) g.id}, onPick: onPick);
          },
        ),
        Expanded(child: ThreadView(key: ValueKey(gigId), board: board, gigId: gigId, leading: leading)),
      ],
    );
  }
}

/// A chat as a page of its own, for phones.
class ChatThreadPage extends StatefulWidget {
  const ChatThreadPage({super.key, required this.board, required this.gigId});

  final Board board;
  final String gigId;

  @override
  State<ChatThreadPage> createState() => _ChatThreadPageState();
}

class _ChatThreadPageState extends State<ChatThreadPage> {
  late String _id = widget.gigId;

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: ChatThread(
            board: widget.board,
            gigId: _id,
            onPick: (id) => setState(() => _id = id),
            leading: const BackButton(),
          ),
        ),
      );
}

/// The other conversations with the same counterpart, one chip each, newest first.
class GigStrip extends StatelessWidget {
  const GigStrip({super.key, required this.gigs, required this.selectedId, required this.needing, required this.onPick});

  final List<Gig> gigs;
  final String selectedId;

  /// Ids of the gigs that need the person.
  final Set<String> needing;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final shell = Shell.of(context);
    return Container(
      height: 44,
      decoration: BoxDecoration(color: shell.pane, border: Border(bottom: BorderSide(color: cs.outlineVariant))),
      child: Row(
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 16, right: 10),
            child: Text('${gigs.length} conversations',
                style: theme.textTheme.labelSmall?.copyWith(color: cs.onSurfaceVariant)),
          ),
          Expanded(
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(0, 7, 12, 7),
              itemCount: gigs.length,
              separatorBuilder: (_, _) => const SizedBox(width: 6),
              itemBuilder: (context, i) {
                final g = gigs[i];
                final sel = g.id == selectedId;
                final dot = AppTheme.status(g.status, cs).dot;
                return Tooltip(
                  message: g.title,
                  child: Material(
                    color: sel ? cs.primaryContainer : Colors.transparent,
                    borderRadius: BorderRadius.circular(14),
                    child: InkWell(
                      onTap: () => onPick(g.id),
                      borderRadius: BorderRadius.circular(14),
                      child: Container(
                        constraints: const BoxConstraints(maxWidth: 240),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: sel ? cs.primary : cs.outlineVariant),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(width: 6, height: 6, decoration: BoxDecoration(color: dot, shape: BoxShape.circle)),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                g.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.labelMedium?.copyWith(
                                  color: sel ? cs.onPrimaryContainer : cs.onSurfaceVariant,
                                  fontWeight: needing.contains(g.id) ? FontWeight.w700 : FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
