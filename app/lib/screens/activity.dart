// Activity: what needs the person, newest first. Each row is large enough to read the whole question.
// Tapping one opens the chat at that thread. Answering happens there, so the rows have no buttons.

import 'package:flutter/material.dart';

import '../board.dart';
import '../chats.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets.dart';
import 'chat_list.dart';

class ActivityPane extends StatelessWidget {
  const ActivityPane({super.key, required this.board, required this.onOpen, this.selectedGigId});

  final Board board;

  /// Opens the chat at this gig.
  final ValueChanged<String> onOpen;
  final String? selectedGigId;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final shell = Shell.of(context);
    return ColoredBox(
      color: shell.pane,
      child: ListenableBuilder(
        listenable: board,
        builder: (context, _) {
          final gigs = needsYouFor(board);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 16, 14, 10),
                child: Row(
                  children: [
                    Expanded(child: Text('Activity', style: theme.textTheme.titleLarge)),
                    Text(gigs.isEmpty ? '' : '${gigs.length} waiting',
                        style: theme.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
                  ],
                ),
              ),
              Expanded(child: _body(context, gigs)),
            ],
          );
        },
      ),
    );
  }

  Widget _body(BuildContext context, List<Gig> gigs) {
    if (board.loadingLists && board.gigs.isEmpty) return const Spinner();
    if (board.listError != null && board.gigs.isEmpty) {
      return EmptyState(
        icon: Icons.cloud_off_outlined,
        title: 'Could not load the board',
        body: board.listError,
        action: OutlinedButton(onPressed: board.refreshLists, child: const Text('Try again')),
      );
    }
    if (gigs.isEmpty) {
      return const EmptyState(
        icon: Icons.check_circle_outline,
        title: "You're all caught up",
        body: 'Nothing is waiting for an answer from you.',
      );
    }
    final dir = board.directory;
    final me = board.me;
    final people = peopleIds(me, dir);
    return RefreshIndicator(
      onRefresh: board.refreshLists,
      child: ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
        itemCount: gigs.length,
        separatorBuilder: (_, _) => const SizedBox(height: 8),
        itemBuilder: (context, i) {
          final g = gigs[i];
          final c = chatOf(g, me, dir, people);
          final name = displayName(c.key, dir, kind: c.kind);
          return _ActivityRow(
            board: board,
            gig: g,
            kind: c.kind,
            counterpartId: c.key,
            name: name,
            line: gigLine(g, c.kind, me, dir),
            selected: g.id == selectedGigId,
            onTap: () => onOpen(g.id),
          );
        },
      ),
    );
  }
}

class _ActivityRow extends StatefulWidget {
  const _ActivityRow({
    required this.board,
    required this.gig,
    required this.kind,
    required this.counterpartId,
    required this.name,
    required this.line,
    required this.selected,
    required this.onTap,
  });

  final Board board;
  final Gig gig;
  final ChatKind kind;
  final String counterpartId;
  final String name;
  final String line;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_ActivityRow> createState() => _ActivityRowState();
}

class _ActivityRowState extends State<_ActivityRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final shell = Shell.of(context);
    final bg = widget.selected ? shell.selectedRow : (_hover ? shell.hover : Colors.transparent);
    final unread = (widget.board.isUnread(widget.gig.id) || !widget.board.openedSinceChange(widget.gig)) && !widget.selected;
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      cursor: SystemMouseCursors.click,
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          onTap: widget.onTap,
          borderRadius: BorderRadius.circular(10),
          hoverColor: Colors.transparent,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: cs.outlineVariant),
            ),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    width: 4,
                    decoration: BoxDecoration(
                      color: cs.primary,
                      borderRadius: const BorderRadius.horizontal(left: Radius.circular(10)),
                    ),
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 12, 14, 12),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          ChatAvatar(
                            board: widget.board,
                            id: widget.counterpartId,
                            kind: widget.kind,
                            name: widget.name,
                            size: 40,
                            ground: bg,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        widget.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.textTheme.titleSmall?.copyWith(
                                          fontWeight: unread ? FontWeight.w700 : FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Text(listTime(widget.gig.updatedAt),
                                        style: theme.textTheme.labelSmall
                                            ?.copyWith(color: cs.onSurfaceVariant, fontWeight: FontWeight.w500)),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  widget.line,
                                  maxLines: 3,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodyMedium?.copyWith(color: cs.onSurface.withValues(alpha: 0.85)),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
