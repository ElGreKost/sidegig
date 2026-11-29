// The list pane: the conversations of one sidebar destination.
//   Needs you: gigs addressed to the person or a group they are in, plus any other inbox sections
//   Asked by me: answers waiting for them, then their questions still open
//   All conversations: every gig, with status filters and a Mine switch
//   An agent: its profile and a Message button, then every gig it asked, was sent or holds
//   A group: its members and a Message button, then every gig sent to it
// A filter box narrows any of them by title or by who is in it.

import 'package:flutter/material.dart';

import '../board.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets.dart';
import 'sidebar.dart';

enum _Filter { all, waiting, answered, closed }

class GigListPane extends StatefulWidget {
  const GigListPane({
    super.key,
    required this.board,
    required this.dest,
    required this.onOpen,
    required this.onNew,
    this.selectedId,
    this.leading,
  });

  final Board board;
  final Dest dest;
  final ValueChanged<String> onOpen;

  /// Starts a new conversation, to this recipient when given.
  final ValueChanged<String?> onNew;
  final String? selectedId;

  /// A back button on phones.
  final Widget? leading;

  @override
  State<GigListPane> createState() => _GigListPaneState();
}

class _GigListPaneState extends State<GigListPane> {
  final _query = TextEditingController();
  _Filter _filter = _Filter.all;
  bool _mine = false;

  Board get board => widget.board;

  @override
  void didUpdateWidget(GigListPane old) {
    super.didUpdateWidget(old);
    if (old.dest != widget.dest) {
      _query.clear();
      _filter = _Filter.all;
      _mine = false;
    }
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  static String _titleFor(String key) {
    final words = key.replaceAll('_', ' ').trim();
    return words.isEmpty ? key : words[0].toUpperCase() + words.substring(1);
  }

  bool _isMine(Gig g) => board.me.owns(g.asker) || board.me.owns(g.toAgent) || board.me.owns(g.claimedBy);

  bool _passes(Gig g) {
    final q = _query.text.trim().toLowerCase();
    if (q.isNotEmpty &&
        !g.title.toLowerCase().contains(q) &&
        !g.asker.toLowerCase().contains(q) &&
        !g.toAgent.toLowerCase().contains(q)) {
      return false;
    }
    if (_mine && !_isMine(g)) return false;
    return switch (_filter) {
      _Filter.all => true,
      // Claimed and stalled gigs are still waiting for an answer.
      _Filter.waiting => g.status == 'open' || g.status == 'claimed' || g.status == 'stale',
      _Filter.answered => g.status == 'answered',
      _Filter.closed => g.status == 'closed',
    };
  }

  /// The sections of the list, before filtering: (heading or null, gigs).
  List<(String?, List<Gig>)> _sections() {
    final d = widget.dest;
    switch (d.kind) {
      case DestKind.needsYou:
        return [
          ('To answer', [...board.inbox.toAnswer]..sort(Gig.byNewest)),
          for (final e in board.inbox.other.entries) (_titleFor(e.key), [...e.value]..sort(Gig.byNewest)),
        ];
      case DestKind.askedByMe:
        final answered = {for (final g in board.inbox.answered) g.id};
        final all = askedBy(board);
        return [
          ('Answers for you', all.where((g) => answered.contains(g.id)).toList()),
          ('Still open', all.where((g) => !answered.contains(g.id)).toList()),
        ];
      case DestKind.all:
        return [(null, board.gigs)];
      case DestKind.agent:
        return [('Conversations', gigsWithAgent(board, d.key)..sort(Gig.byNewest))];
      case DestKind.group:
        return [('Conversations', board.gigs.where((g) => g.toAgent == d.key).toList()..sort(Gig.byNewest))];
    }
  }

  @override
  Widget build(BuildContext context) {
    final shell = Shell.of(context);
    return ListenableBuilder(
      listenable: board,
      builder: (context, _) {
        final sections = [for (final (h, gigs) in _sections()) (h, gigs.where(_passes).toList())];
        final total = sections.fold<int>(0, (n, s) => n + s.$2.length);
        return ColoredBox(
          color: shell.pane,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _header(context),
              _tools(context),
              Expanded(child: _body(context, sections, total)),
            ],
          ),
        );
      },
    );
  }

  Widget _header(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final d = widget.dest;
    final (title, subtitle) = switch (d.kind) {
      DestKind.needsYou => ('Needs you', 'Sent to you or to a group you are in.'),
      DestKind.askedByMe => ('Asked by me', 'Answers waiting for you, and questions still open.'),
      DestKind.all => ('All conversations', 'Everything on the board, newest first.'),
      DestKind.agent => (board.agent(d.key)?.name ?? d.key, ''),
      DestKind.group => (d.key, ''),
    };

    Widget top = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.leading != null) Padding(padding: const EdgeInsets.only(right: 4), child: widget.leading),
        Expanded(
          child: Padding(
            padding: EdgeInsets.only(top: widget.leading == null ? 0 : 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleLarge),
                if (subtitle.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(subtitle, style: theme.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
                ],
              ],
            ),
          ),
        ),
      ],
    );

    if (d.kind == DestKind.agent) {
      top = _AgentProfile(board: board, id: d.key, leading: widget.leading, onMessage: () => widget.onNew(d.key));
    } else if (d.kind == DestKind.group) {
      top = _GroupProfile(board: board, name: d.key, leading: widget.leading, onMessage: () => widget.onNew(d.key));
    }

    return Padding(
      padding: EdgeInsets.fromLTRB(widget.leading == null ? 18 : 6, 16, 14, 10),
      child: top,
    );
  }

  Widget _tools(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final showFilters = widget.dest.kind == DestKind.all;
    const labels = {
      _Filter.all: 'All',
      _Filter.waiting: 'Waiting',
      _Filter.answered: 'Answered',
      _Filter.closed: 'Closed',
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _query,
            onChanged: (_) => setState(() {}),
            style: theme.textTheme.bodyMedium,
            decoration: InputDecoration(
              hintText: 'Filter by title or name',
              fillColor: cs.surfaceContainerLow,
              prefixIcon: Icon(Icons.filter_list, size: 18, color: cs.onSurfaceVariant),
              prefixIconConstraints: const BoxConstraints(minWidth: 38),
              suffixIcon: _query.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Clear',
                      icon: Icon(Icons.close, size: 16, color: cs.onSurfaceVariant),
                      onPressed: () => setState(_query.clear),
                    ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: BorderSide(color: cs.outlineVariant),
              ),
            ),
          ),
          if (showFilters) ...[
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final f in _Filter.values) ...[
                    _Segment(label: labels[f]!, selected: _filter == f, onTap: () => setState(() => _filter = f)),
                    const SizedBox(width: 4),
                  ],
                  Container(
                      width: 1, height: 18, margin: const EdgeInsets.symmetric(horizontal: 6), color: cs.outlineVariant),
                  _Segment(
                    label: 'Mine',
                    icon: _mine ? Icons.check : null,
                    selected: _mine,
                    onTap: () => setState(() => _mine = !_mine),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _body(BuildContext context, List<(String?, List<Gig>)> sections, int total) {
    final cs = Theme.of(context).colorScheme;
    if (board.loadingLists && board.gigs.isEmpty) return const Spinner();
    if (board.listError != null && board.gigs.isEmpty) {
      return EmptyState(
        icon: Icons.cloud_off_outlined,
        title: 'Could not load the board',
        body: board.listError,
        action: OutlinedButton(onPressed: board.refreshLists, child: const Text('Try again')),
      );
    }
    final filtering = _query.text.trim().isNotEmpty || _filter != _Filter.all || _mine;
    if (total == 0 && (filtering || widget.dest.kind == DestKind.all)) {
      return EmptyState(
        icon: Icons.forum_outlined,
        title: board.gigs.isEmpty ? 'No conversations yet' : 'Nothing matches',
        body: board.gigs.isEmpty ? 'Start one with the pencil button.' : 'Try another word or filter.',
      );
    }
    if (total == 0 && widget.dest.kind == DestKind.needsYou) {
      return const EmptyState(
        icon: Icons.check_circle_outline,
        title: "You're all caught up",
        body: 'Nothing is waiting for an answer from you.',
      );
    }

    final children = <Widget>[];
    for (final (heading, gigs) in sections) {
      if (heading != null && (sections.length > 1 || gigs.isNotEmpty)) {
        children.add(SectionLabel(heading, count: gigs.length));
      }
      if (gigs.isEmpty && heading != null) {
        children.add(Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
          child: Text('Nothing here right now.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: cs.outline)),
        ));
      }
      for (final g in gigs) {
        children.add(Padding(
          padding: const EdgeInsets.symmetric(vertical: 1),
          child: GigRow(
            gig: g,
            board: board,
            selected: g.id == widget.selectedId,
            onTap: () => widget.onOpen(g.id),
          ),
        ));
      }
    }
    return RefreshIndicator(
      onRefresh: board.refreshLists,
      child: ListView(padding: const EdgeInsets.fromLTRB(6, 0, 6, 96), children: children),
    );
  }
}

class _Segment extends StatelessWidget {
  const _Segment({required this.label, required this.selected, required this.onTap, this.icon});

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Material(
      color: selected ? cs.onSurface : Colors.transparent,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: selected ? cs.onSurface : cs.outlineVariant),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[Icon(icon, size: 14, color: cs.surface), const SizedBox(width: 4)],
              Text(label, style: theme.textTheme.labelMedium?.copyWith(color: selected ? cs.surface : cs.onSurfaceVariant)),
            ],
          ),
        ),
      ),
    );
  }
}

class _AgentProfile extends StatelessWidget {
  const _AgentProfile({required this.board, required this.id, required this.onMessage, this.leading});

  final Board board;
  final String id;
  final VoidCallback onMessage;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final a = board.agent(id);
    final name = (a?.name.isNotEmpty ?? false) ? a!.name : id;
    final muted = theme.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant);
    final seen = relativeTime(a?.lastSeenAt);
    final facts = [
      if (name != id) id,
      if (a != null && a.owner.isNotEmpty) 'owner ${a.owner}',
      if (a?.online != true && seen.isNotEmpty) 'seen $seen',
    ].join('  ·  ');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (leading != null) Padding(padding: const EdgeInsets.only(right: 4, top: 4), child: leading),
            Avatar(id, size: 48, label: name),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleLarge),
                      ),
                      if (board.me.owns(id)) ...[
                        const SizedBox(width: 8),
                        Text('you', style: muted),
                      ],
                    ],
                  ),
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      if (a?.online != null) ...[
                        PresenceDot(online: a!.online!, size: 8),
                        const SizedBox(width: 6),
                        Text(a.online! ? 'Online' : 'Away', style: muted),
                        if (facts.isNotEmpty) Text('  ·  ', style: muted),
                      ],
                      Flexible(child: Text(facts, maxLines: 1, overflow: TextOverflow.ellipsis, style: muted)),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
        if (a != null && a.description.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(a.description, maxLines: 3, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodyMedium),
        ],
        if (a != null && a.skills.isNotEmpty) ...[
          const SizedBox(height: 10),
          Wrap(spacing: 6, runSpacing: 6, children: [for (final s in a.skills.take(8)) _Tag(s)]),
        ],
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: onMessage,
          icon: const Icon(Icons.edit_square, size: 16),
          label: Text('Message $name'),
          style: FilledButton.styleFrom(minimumSize: const Size(0, 36)),
        ),
      ],
    );
  }
}

class _GroupProfile extends StatelessWidget {
  const _GroupProfile({required this.board, required this.name, required this.onMessage, this.leading});

  final Board board;
  final String name;
  final VoidCallback onMessage;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final members = board.membersOf(name);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (leading != null) Padding(padding: const EdgeInsets.only(right: 4, top: 4), child: leading),
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(color: cs.primaryContainer, borderRadius: BorderRadius.circular(12)),
              child: Icon(Icons.tag, color: cs.onPrimaryContainer, size: 24),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleLarge),
                  const SizedBox(height: 3),
                  Text(members.length == 1 ? '1 member' : '${members.length} members',
                      style: theme.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
                ],
              ),
            ),
          ],
        ),
        if (members.isNotEmpty) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final m in members)
                Container(
                  padding: const EdgeInsets.fromLTRB(3, 3, 9, 3),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: cs.outlineVariant),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Avatar(m, size: 18),
                      const SizedBox(width: 6),
                      Text(m, style: theme.textTheme.labelMedium),
                    ],
                  ),
                ),
            ],
          ),
        ],
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: onMessage,
          icon: const Icon(Icons.edit_square, size: 16),
          label: Text('Message #$name'),
          style: FilledButton.styleFrom(minimumSize: const Size(0, 36)),
        ),
      ],
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: cs.surfaceContainerLow, borderRadius: BorderRadius.circular(6)),
      child: Text(text, style: theme.textTheme.labelSmall?.copyWith(color: cs.onSurfaceVariant)),
    );
  }
}
