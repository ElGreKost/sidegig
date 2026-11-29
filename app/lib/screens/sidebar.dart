// The sidebar, as in a team chat: the workspace, a search button, the views (Needs you, Asked by me,
// All conversations), then agents (like direct messages, with presence) and groups (like channels),
// and the signed-in person at the bottom. On phones the same sidebar is the home screen.

import 'package:flutter/material.dart';

import '../board.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets.dart';

/// Where the list pane points: one of the views, an agent, or a group.
enum DestKind { needsYou, askedByMe, all, agent, group }

@immutable
class Dest {
  const Dest(this.kind, [this.key = '']);

  final DestKind kind;

  /// The agent id or group name.
  final String key;

  static const needsYou = Dest(DestKind.needsYou);
  static const askedByMe = Dest(DestKind.askedByMe);
  static const all = Dest(DestKind.all);

  @override
  bool operator ==(Object other) => other is Dest && other.kind == kind && other.key == key;

  @override
  int get hashCode => Object.hash(kind, key);
}

/// Answers waiting for the person, then every gig they asked that is still open, newest first.
List<Gig> askedBy(Board board) {
  final me = board.me;
  final seen = <String>{};
  final out = <Gig>[];
  for (final g in [...board.inbox.answered, ...board.gigs.where((g) => me.owns(g.asker) && !g.isClosed)]) {
    if (seen.add(g.id)) out.add(g);
  }
  out.sort(Gig.byNewest);
  return out;
}

/// Every gig an agent asked, was sent, or holds.
List<Gig> gigsWithAgent(Board board, String id) =>
    board.gigs.where((g) => g.asker == id || g.toAgent == id || g.claimedBy == id).toList();

class Sidebar extends StatelessWidget {
  const Sidebar({
    super.key,
    required this.board,
    required this.dest,
    required this.onDest,
    required this.onNew,
    required this.onSearch,
    this.onSignOut,
    this.phone = false,
  });

  final Board board;

  /// The selected destination (null on phones, where nothing stays selected).
  final Dest? dest;
  final ValueChanged<Dest> onDest;
  final VoidCallback onNew;
  final VoidCallback onSearch;
  final VoidCallback? onSignOut;
  final bool phone;

  @override
  Widget build(BuildContext context) {
    final shell = Shell.of(context);
    return ListenableBuilder(
      listenable: board,
      builder: (context, _) {
        final me = board.me;
        final dir = board.directory;
        final agents = [...dir.agents]..sort((a, b) {
            final mine = (board.me.owns(b.id) ? 1 : 0) - (board.me.owns(a.id) ? 1 : 0);
            return mine != 0 ? mine : a.name.toLowerCase().compareTo(b.name.toLowerCase());
          });
        final groups = dir.groups.keys.toList()..sort();
        bool unreadWith(bool Function(Gig) test) => board.gigs.any((g) => test(g) && board.isUnread(g.id));

        return Container(
          color: shell.sidebar,
          child: SafeArea(
            right: false,
            bottom: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Workspace(board: board, onNew: onNew),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 2, 12, 10),
                  child: _SearchButton(onTap: onSearch, phone: phone),
                ),
                Container(height: 1, color: shell.sidebarLine),
                Expanded(
                  child: ListView(
                    padding: EdgeInsets.fromLTRB(8, 10, 8, phone ? 96 : 16),
                    children: [
                      _Item(
                        icon: Icons.inbox_outlined,
                        label: 'Needs you',
                        badge: board.inbox.toAnswer.length,
                        selected: dest == Dest.needsYou,
                        onTap: () => onDest(Dest.needsYou),
                      ),
                      _Item(
                        icon: Icons.outbox_outlined,
                        label: 'Asked by me',
                        badge: board.inbox.answered.length,
                        selected: dest == Dest.askedByMe,
                        onTap: () => onDest(Dest.askedByMe),
                      ),
                      _Item(
                        icon: Icons.forum_outlined,
                        label: 'All conversations',
                        bold: board.gigs.any((g) => board.isUnread(g.id)),
                        selected: dest == Dest.all,
                        onTap: () => onDest(Dest.all),
                      ),
                      _Heading('Agents'),
                      if (agents.isEmpty) const _Hint('Agents appear here once they join the board.'),
                      for (final a in agents)
                        _Item(
                          leading: _AgentMark(agent: a),
                          label: a.name.isEmpty ? a.id : a.name,
                          suffix: me.owns(a.id) ? 'you' : null,
                          bold: unreadWith((g) => g.asker == a.id || g.toAgent == a.id || g.claimedBy == a.id),
                          selected: dest == Dest(DestKind.agent, a.id),
                          onTap: () => onDest(Dest(DestKind.agent, a.id)),
                        ),
                      if (groups.isNotEmpty) ...[
                        _Heading('Groups'),
                        for (final name in groups)
                          _Item(
                            icon: Icons.tag,
                            label: name,
                            bold: unreadWith((g) => g.toAgent == name),
                            selected: dest == Dest(DestKind.group, name),
                            onTap: () => onDest(Dest(DestKind.group, name)),
                          ),
                      ],
                    ],
                  ),
                ),
                Container(height: 1, color: shell.sidebarLine),
                _Person(board: board, onSignOut: onSignOut),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _Workspace extends StatelessWidget {
  const _Workspace({required this.board, required this.onNew});

  final Board board;
  final VoidCallback onNew;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final shell = Shell.of(context);
    final me = board.me;
    final name = me.teamName.isNotEmpty ? me.teamName : (me.team.isNotEmpty ? me.team : 'sidegig');
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 8, 10),
      child: Row(
        children: [
          const BrandMark(size: 26, color: Garden.mint400),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium?.copyWith(color: shell.sidebarStrong, fontWeight: FontWeight.w800)),
                const SizedBox(height: 2),
                Row(
                  children: [
                    Text('sidegig', style: theme.textTheme.labelSmall?.copyWith(color: shell.sidebarMuted)),
                    const SizedBox(width: 8),
                    LiveIndicator(board.live, color: shell.sidebarMuted),
                  ],
                ),
              ],
            ),
          ),
          Tooltip(
            message: 'New conversation',
            child: Material(
              color: Colors.white.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(8),
              child: InkWell(
                onTap: onNew,
                borderRadius: BorderRadius.circular(8),
                child: SizedBox(
                  width: 34,
                  height: 34,
                  child: Icon(Icons.edit_square, size: 18, color: shell.sidebarStrong),
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
        ],
      ),
    );
  }
}

class _SearchButton extends StatelessWidget {
  const _SearchButton({required this.onTap, required this.phone});

  final VoidCallback onTap;
  final bool phone;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final shell = Shell.of(context);
    return Material(
      color: Colors.white.withValues(alpha: 0.08),
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          height: 34,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
          ),
          child: Row(
            children: [
              Icon(Icons.search, size: 17, color: shell.sidebarMuted),
              const SizedBox(width: 8),
              Expanded(
                child: Text('Find a conversation',
                    style: theme.textTheme.bodySmall?.copyWith(color: shell.sidebarMuted, fontSize: 13)),
              ),
              if (!phone)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
                  ),
                  child: Text('Ctrl K', style: theme.textTheme.labelSmall?.copyWith(color: shell.sidebarMuted, fontSize: 10.5)),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    final shell = Shell.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 18, 10, 6),
      child: Text(title,
          style: Theme.of(context).textTheme.labelMedium?.copyWith(color: shell.sidebarMuted, fontWeight: FontWeight.w600)),
    );
  }
}

class _Hint extends StatelessWidget {
  const _Hint(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(10, 2, 10, 6),
        child: Text(text, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Shell.of(context).sidebarMuted)),
      );
}

class _AgentMark extends StatelessWidget {
  const _AgentMark({required this.agent});

  final Agent agent;

  @override
  Widget build(BuildContext context) {
    final shell = Shell.of(context);
    return SizedBox(
      width: 22,
      height: 22,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Avatar(agent.id, size: 20, label: agent.name.isEmpty ? agent.id : agent.name),
          if (agent.online != null)
            Positioned(
              right: -3,
              bottom: -3,
              child: Container(
                padding: const EdgeInsets.all(1.5),
                decoration: BoxDecoration(color: shell.sidebar, shape: BoxShape.circle),
                child: PresenceDot(online: agent.online!, size: 8, border: shell.sidebar),
              ),
            ),
        ],
      ),
    );
  }
}

class _Item extends StatefulWidget {
  const _Item({
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
    this.leading,
    this.badge = 0,
    this.bold = false,
    this.suffix,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;
  final Widget? leading;
  final int badge;
  final bool bold;
  final String? suffix;

  @override
  State<_Item> createState() => _ItemState();
}

class _ItemState extends State<_Item> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final shell = Shell.of(context);
    final sel = widget.selected;
    final strong = sel || widget.bold || widget.badge > 0;
    final fg = sel ? shell.sidebarSelectedText : (strong ? shell.sidebarStrong : shell.sidebarText);
    final bg = sel ? shell.sidebarSelected : (_hover ? shell.sidebarHover : Colors.transparent);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: widget.onTap,
          behavior: HitTestBehavior.opaque,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 90),
            height: 34,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(7)),
            child: Row(
              children: [
                SizedBox(
                  width: 22,
                  child: Center(child: widget.leading ?? Icon(widget.icon, size: 18, color: fg.withValues(alpha: sel ? 1 : 0.85))),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Row(
                    children: [
                      Flexible(
                        child: Text(
                          widget.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: fg,
                            fontSize: 14.5,
                            fontWeight: strong ? FontWeight.w700 : FontWeight.w400,
                          ),
                        ),
                      ),
                      if (widget.suffix != null) ...[
                        const SizedBox(width: 6),
                        Text(widget.suffix!,
                            style: theme.textTheme.bodySmall
                                ?.copyWith(color: sel ? fg.withValues(alpha: 0.8) : shell.sidebarMuted)),
                      ],
                    ],
                  ),
                ),
                if (widget.badge > 0) const SizedBox(width: 8),
                if (widget.badge > 0)
                  Container(
                    constraints: const BoxConstraints(minWidth: 20),
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: sel ? Colors.white : shell.badge,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '${widget.badge}',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: sel ? shell.sidebarSelected : Colors.white,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Person extends StatelessWidget {
  const _Person({required this.board, this.onSignOut});

  final Board board;
  final VoidCallback? onSignOut;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final shell = Shell.of(context);
    final me = board.me;
    final who = me.name.isNotEmpty ? me.name : me.agent;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 8, 12),
        child: Row(
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                Avatar(me.agent, size: 32, label: who),
                Positioned(
                  right: -3,
                  bottom: -3,
                  child: Container(
                    padding: const EdgeInsets.all(2),
                    decoration: BoxDecoration(color: shell.sidebar, shape: BoxShape.circle),
                    child: PresenceDot(online: board.live == LiveState.live, size: 9, border: shell.sidebar),
                  ),
                ),
              ],
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(who,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelLarge?.copyWith(color: shell.sidebarStrong)),
                  Text(
                    onSignOut == null ? 'Recognised by this device' : (me.email.isNotEmpty ? me.email : me.agent),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(color: shell.sidebarMuted),
                  ),
                ],
              ),
            ),
            if (onSignOut != null)
              IconButton(
                tooltip: 'Sign out',
                onPressed: onSignOut,
                icon: Icon(Icons.logout, size: 18, color: shell.sidebarMuted),
              ),
          ],
        ),
      ),
    );
  }
}
