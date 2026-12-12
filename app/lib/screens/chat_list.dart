// The chat list: one row per person, agent or group, in collapsible sections (Favorites, Chats with
// what needs the person on top, Groups, Older) with filter chips. A row opens the gig that needs the person, else the
// newest one. The Groups tab is the same list narrowed to groups.

import 'package:flutter/material.dart';

import '../board.dart';
import '../call/eleven_session.dart' show voiceEnabled;
import '../call/start_call.dart' show callLabel;
import '../chats.dart';
import '../pins.dart';
import '../theme.dart';
import '../widgets.dart';

class ChatListPane extends StatefulWidget {
  const ChatListPane({
    super.key,
    required this.board,
    required this.pins,
    required this.onOpen,
    required this.onNew,
    required this.onSearch,
    this.onCall,
    this.callBusy = false,
    this.selectedGigId,
    this.onlyGroups = false,
    this.showShortcut = true,
  });

  final Board board;
  final PinStore pins;

  /// A row was tapped.
  final ValueChanged<ChatEntry> onOpen;

  /// Starts a new conversation, to this recipient when given.
  final ValueChanged<String?> onNew;
  final VoidCallback onSearch;

  /// The Call Claude button in the top bar (shown only when this build has a voice line).
  final VoidCallback? onCall;

  /// The call gig is being posted: the button waits.
  final bool callBusy;
  final String? selectedGigId;

  /// The Groups tab: only the board's groups.
  final bool onlyGroups;

  /// Shows "Ctrl K" in the search field (not on phones).
  final bool showShortcut;

  @override
  State<ChatListPane> createState() => _ChatListPaneState();
}

class _ChatListPaneState extends State<ChatListPane> {
  ChatFilter? _filter;
  final _collapsed = <String>{'older'}; // Older starts folded

  Board get board => widget.board;

  List<ChatFilter> get _chips => widget.onlyGroups ? const [ChatFilter.unread] : ChatFilter.values;

  static String _chipLabel(ChatFilter f) => switch (f) {
    ChatFilter.unread => 'Unread',
    ChatFilter.people => 'People',
    ChatFilter.agents => 'Agents',
    ChatFilter.groups => 'Groups',
  };

  /// What a new message to this row is addressed to.
  String _target(ChatEntry e) {
    if (e.kind == ChatKind.person && !board.recipients.contains(e.who)) return '$personPrefix${e.who}';
    return e.who;
  }

  @override
  Widget build(BuildContext context) {
    final shell = Shell.of(context);
    return ColoredBox(
      color: shell.pane,
      child: ListenableBuilder(
        listenable: Listenable.merge([board, widget.pins]),
        builder: (context, _) {
          var entries = chatsFor(board);
          if (widget.onlyGroups) entries = entries.where((e) => e.kind == ChatKind.group).toList();
          final sections = sectionChats(entries, pinned: widget.pins.pinned, filter: _filter, isUnread: board.isUnread);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _header(context),
              _search(context),
              _chipsRow(context),
              Expanded(child: _body(context, sections, entries.isEmpty)),
            ],
          );
        },
      ),
    );
  }

  Widget _header(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 16, 10, 8),
      child: Row(
        children: [
          Expanded(child: Text(widget.onlyGroups ? 'Groups' : 'Chat', style: theme.textTheme.titleLarge)),
          if (voiceEnabled && widget.onCall != null)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: FilledButton.tonalIcon(
                onPressed: widget.callBusy ? null : widget.onCall,
                icon: widget.callBusy
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.call, size: 18),
                label: const Text(callLabel),
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                ),
              ),
            ),
          IconButton(
            tooltip: 'New conversation',
            onPressed: () => widget.onNew(null),
            icon: Icon(Icons.edit_square, size: 20, color: cs.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  Widget _search(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
      child: Material(
        color: cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          onTap: widget.onSearch,
          borderRadius: BorderRadius.circular(8),
          child: Container(
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: cs.outlineVariant),
            ),
            child: Row(
              children: [
                Icon(Icons.search, size: 18, color: cs.onSurfaceVariant),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Search people, agents and groups',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant, fontSize: 13),
                  ),
                ),
                if (widget.showShortcut)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(color: cs.outlineVariant),
                    ),
                    child: Text('Ctrl K', style: theme.textTheme.labelSmall?.copyWith(color: cs.onSurfaceVariant)),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _chipsRow(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Row(
          children: [
            for (final f in _chips) ...[
              _FilterChip(
                label: _chipLabel(f),
                selected: _filter == f,
                onTap: () => setState(() => _filter = _filter == f ? null : f),
              ),
              const SizedBox(width: 6),
            ],
          ],
        ),
      ),
    );
  }

  Widget _body(BuildContext context, ChatSections s, bool noEntries) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    if (board.loadingLists && board.gigs.isEmpty) return const Spinner();
    if (board.listError != null && board.gigs.isEmpty) {
      return EmptyState(
        icon: Icons.cloud_off_outlined,
        title: 'Could not load the board',
        body: board.listError,
        action: OutlinedButton(onPressed: board.refreshLists, child: const Text('Try again')),
      );
    }
    if (s.isEmpty) {
      return EmptyState(
        icon: widget.onlyGroups ? Icons.groups_outlined : Icons.forum_outlined,
        title: noEntries ? (widget.onlyGroups ? 'No groups yet' : 'No conversations yet') : 'Nothing matches',
        body: noEntries
            ? (widget.onlyGroups ? 'Groups appear here once the board has them.' : 'Start one with the pencil button.')
            : 'Try another filter.',
      );
    }

    final dir = board.directory;
    final me = board.me;
    final children = <Widget>[];
    void section(String id, String title, List<ChatEntry> rows, {bool highlight = false}) {
      if (rows.isEmpty) return;
      final open = !_collapsed.contains(id);
      children.add(
        _SectionHeader(
          title: title,
          count: rows.length,
          open: open,
          highlight: highlight,
          onTap: () => setState(() => open ? _collapsed.add(id) : _collapsed.remove(id)),
        ),
      );
      if (!open) return;
      for (final e in rows) {
        final pinned = widget.pins.isPinned(e.key);
        children.add(
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 1),
            child: ChatRow(
              entry: e,
              board: board,
              preview: chatPreview(e, me, dir),
              selected: e.holds(widget.selectedGigId),
              pinned: pinned,
              onTap: () => widget.onOpen(e),
              onTogglePin: () => widget.pins.toggle(e.key),
              onMessage: () => widget.onNew(_target(e)),
            ),
          ),
        );
      }
    }

    section('favorites', 'Favorites', s.favorites);
    if (widget.onlyGroups) {
      section('groups', 'Groups', [...s.chats, ...s.groups]);
    } else {
      section('chats', 'Chats', s.chats);
      section('groups', 'Groups', s.groups);
    }
    section('older', 'Older', s.older);

    return RefreshIndicator(
      onRefresh: board.refreshLists,
      color: cs.primary,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(6, 0, 6, 24),
        children: children,
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Material(
      color: selected ? cs.primaryContainer : Colors.transparent,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: selected ? cs.primary : cs.outlineVariant),
          ),
          child: Text(
            label,
            style: theme.textTheme.labelMedium?.copyWith(color: selected ? cs.onPrimaryContainer : cs.onSurfaceVariant),
          ),
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.title,
    required this.count,
    required this.open,
    required this.onTap,
    this.highlight = false,
  });

  final String title;
  final int count;
  final bool open;
  final bool highlight;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 6, 10, 6),
          child: Row(
            children: [
              Icon(open ? Icons.expand_more : Icons.chevron_right, size: 18, color: cs.onSurfaceVariant),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  title,
                  style: theme.textTheme.labelMedium?.copyWith(color: cs.onSurface, fontWeight: FontWeight.w700),
                ),
              ),
              if (highlight)
                Container(
                  constraints: const BoxConstraints(minWidth: 20),
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(color: cs.primary, borderRadius: BorderRadius.circular(10)),
                  child: Text(
                    '$count',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.labelSmall?.copyWith(color: cs.onPrimary, fontWeight: FontWeight.w700),
                  ),
                )
              else
                Text('$count', style: theme.textTheme.labelSmall?.copyWith(color: cs.outline)),
            ],
          ),
        ),
      ),
    );
  }
}

/// The avatar of a row: round for a person, rounded square for an agent, two circles for a group,
/// with a presence dot when the board reports one.
class ChatAvatar extends StatelessWidget {
  const ChatAvatar({
    super.key,
    required this.board,
    required this.id,
    required this.kind,
    required this.name,
    this.size = 40,
    this.ground,
  });

  final Board board;
  final String id;
  final ChatKind kind;
  final String name;
  final double size;
  final Color? ground;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final edge = ground ?? AppTheme.ground(cs);
    if (kind == ChatKind.group) return GroupAvatar(id, size: size, ground: edge);
    final online = board.agent(id)?.online;
    final avatar = Avatar(id, size: size, label: name, round: kind == ChatKind.person);
    if (online == null) return avatar;
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          avatar,
          Positioned(
            right: -3,
            bottom: -3,
            child: Container(
              padding: const EdgeInsets.all(1.5),
              decoration: BoxDecoration(color: edge, shape: BoxShape.circle),
              child: PresenceDot(online: online, size: 9, border: edge),
            ),
          ),
        ],
      ),
    );
  }
}

/// One chat: avatar, name, one-line preview, time, and a number badge only when it needs the person.
/// The name is bold while something in it is unread. A menu (hover button, long press or right click)
/// pins it to Favorites or starts a new message to it.
class ChatRow extends StatefulWidget {
  const ChatRow({
    super.key,
    required this.entry,
    required this.board,
    required this.preview,
    required this.selected,
    required this.pinned,
    required this.onTap,
    required this.onTogglePin,
    required this.onMessage,
  });

  final ChatEntry entry;
  final Board board;
  final String preview;
  final bool selected;
  final bool pinned;
  final VoidCallback onTap;
  final VoidCallback onTogglePin;
  final VoidCallback onMessage;

  @override
  State<ChatRow> createState() => _ChatRowState();
}

enum _RowAction { pin, message }

class _ChatRowState extends State<ChatRow> {
  bool _hover = false;

  List<PopupMenuEntry<_RowAction>> _items() => [
    PopupMenuItem(
      value: _RowAction.pin,
      child: _MenuLine(
        icon: widget.pinned ? Icons.push_pin : Icons.push_pin_outlined,
        text: widget.pinned ? 'Remove from Favorites' : 'Add to Favorites',
      ),
    ),
    PopupMenuItem(
      value: _RowAction.message,
      child: _MenuLine(icon: Icons.edit_square, text: 'New message to ${widget.entry.whoName}'),
    ),
  ];

  void _act(_RowAction? a) {
    switch (a) {
      case _RowAction.pin:
        widget.onTogglePin();
      case _RowAction.message:
        widget.onMessage();
      case null:
        break;
    }
  }

  Future<void> _menuAt(Offset global) async {
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final a = await showMenu<_RowAction>(
      context: context,
      position: RelativeRect.fromRect(global & const Size(1, 1), Offset.zero & overlay.size),
      items: _items(),
    );
    _act(a);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final shell = Shell.of(context);
    final e = widget.entry;
    final unread = e.hasUnread(widget.board.isUnread) && !widget.selected;
    // The count: what needs the person and was not opened since it changed. Opening it clears it.
    final fresh = widget.selected ? 0 : e.needing.where((g) => !widget.board.openedSinceChange(g)).length;
    final bg = widget.selected ? shell.selectedRow : (_hover ? shell.hover : Colors.transparent);
    final time = listTime(e.lastActivity);

    final Widget trailTop = _hover
        ? PopupMenuButton<_RowAction>(
            tooltip: 'More',
            padding: EdgeInsets.zero,
            iconSize: 18,
            constraints: const BoxConstraints(),
            icon: Icon(Icons.more_horiz, size: 18, color: cs.onSurfaceVariant),
            onSelected: _act,
            itemBuilder: (_) => _items(),
          )
        : Text(
            time,
            style: theme.textTheme.labelSmall?.copyWith(color: cs.onSurfaceVariant, fontWeight: FontWeight.w500),
          );

    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onSecondaryTapUp: (d) => _menuAt(d.globalPosition),
        onLongPressStart: (d) => _menuAt(d.globalPosition),
        child: Material(
          color: bg,
          borderRadius: BorderRadius.circular(8),
          child: InkWell(
            onTap: widget.onTap,
            borderRadius: BorderRadius.circular(8),
            hoverColor: Colors.transparent,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
              child: Row(
                children: [
                  ChatAvatar(
                    board: widget.board,
                    id: e.who,
                    kind: e.kind,
                    name: e.whoName,
                    ground: bg == Colors.transparent ? shell.pane : bg,
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                e.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.titleSmall?.copyWith(
                                  fontWeight: unread ? FontWeight.w700 : FontWeight.w400,
                                  color: cs.onSurface,
                                ),
                              ),
                            ),
                            if (widget.pinned) ...[
                              const SizedBox(width: 4),
                              Icon(Icons.push_pin, size: 12, color: cs.outline),
                            ],
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          widget.preview,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  SizedBox(
                    width: 52,
                    height: 40,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        SizedBox(
                          height: 20,
                          child: Align(alignment: Alignment.centerRight, child: trailTop),
                        ),
                        const SizedBox(height: 2),
                        if (fresh > 0) CountBadge(fresh) else const SizedBox(height: 18),
                      ],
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

class _MenuLine extends StatelessWidget {
  const _MenuLine({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Row(
      children: [
        Icon(icon, size: 18, color: cs.onSurfaceVariant),
        const SizedBox(width: 10),
        Expanded(child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis)),
      ],
    );
  }
}

/// The number on a row that needs the person.
class CountBadge extends StatelessWidget {
  const CountBadge(this.count, {super.key});

  final int count;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Container(
      constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
      padding: const EdgeInsets.symmetric(horizontal: 5),
      decoration: BoxDecoration(color: cs.primary, borderRadius: BorderRadius.circular(9)),
      // Center with factors of 1 keeps the badge as small as its number: an aligned Container fills the row.
      child: Center(
        widthFactor: 1,
        heightFactor: 1,
        child: Text(
          '$count',
          style: theme.textTheme.labelSmall?.copyWith(
            color: cs.onPrimary,
            fontWeight: FontWeight.w700,
            fontSize: 12,
            height: 1.1,
          ),
        ),
      ),
    );
  }
}
