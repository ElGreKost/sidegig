// The signed-in shell, laid out like a team chat. Wide screens (900 px and up) show the sidebar, the
// conversation list and the open thread side by side. On phones the sidebar is the home screen; a
// destination opens its list as a page, and a conversation opens as a page on top of that.
// Ctrl+K (Cmd+K) or the search button opens the quick switcher.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../board.dart';
import '../call/call_page.dart';
import '../deep_link.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets.dart';
import 'gig_list.dart';
import 'new_conversation.dart';
import 'sidebar.dart';
import 'thread.dart';

const double _wideBreakpoint = 900;

class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.board, this.onSignOut});

  final Board board;

  /// Null when the device itself is the sign-in (a trusted private network): nothing to sign out of.
  final VoidCallback? onSignOut;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  Dest _dest = Dest.all;
  String? _selectedGigId;
  bool _wide = false;

  Board get board => widget.board;

  @override
  void initState() {
    super.initState();
    // Open on what needs the person, when something does.
    if (board.inbox.toAnswer.isNotEmpty) _dest = Dest.needsYou;
    // A link to a gig (`#/gig/<id>`, `#/gig/<id>/call`) opens it once the first frame is up.
    final link = takeLaunchLink();
    if (link != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _open(link.gigId);
        if (link.call) {
          Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => CallPage(board: board, gigId: link.gigId),
          ));
        }
      });
    }
  }

  void _open(String gigId) {
    if (_wide) {
      setState(() => _selectedGigId = gigId);
    } else {
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ThreadPage(board: board, gigId: gigId)));
    }
  }

  void _go(Dest d) {
    if (_wide) {
      setState(() => _dest = d);
    } else {
      Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => _ListPage(board: board, dest: d, onNew: _newConversation),
      ));
    }
  }

  Future<void> _newConversation([String? to]) async {
    final String? id;
    if (_wide) {
      id = await showDialog<String>(
        context: context,
        builder: (_) => NewConversationScreen(board: board, asDialog: true, initialTo: to),
      );
    } else {
      id = await Navigator.of(context).push<String>(MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => NewConversationScreen(board: board, initialTo: to),
      ));
    }
    if (id != null && mounted) _open(id);
  }

  Future<void> _search() async {
    final id = await showDialog<String>(context: context, builder: (_) => QuickSwitcher(board: board));
    if (id != null && mounted) _open(id);
  }

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyK, control: true): _search,
        const SingleActivator(LogicalKeyboardKey.keyK, meta: true): _search,
      },
      child: Focus(
        autofocus: true,
        child: LayoutBuilder(builder: (context, constraints) {
          _wide = constraints.maxWidth >= _wideBreakpoint;
          return _wide ? _buildWide(constraints.maxWidth) : _buildNarrow();
        }),
      ),
    );
  }

  Widget _buildWide(double width) {
    final cs = Theme.of(context).colorScheme;
    final sidebarWidth = width >= 1200 ? 272.0 : 240.0;
    final listWidth = width >= 1200 ? 380.0 : 330.0;
    final id = _selectedGigId;
    return Scaffold(
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: sidebarWidth,
            child: Sidebar(
              board: board,
              dest: _dest,
              onDest: _go,
              onNew: _newConversation,
              onSearch: _search,
              onSignOut: widget.onSignOut,
            ),
          ),
          SizedBox(
            width: listWidth,
            child: GigListPane(
              board: board,
              dest: _dest,
              selectedId: id,
              onOpen: _open,
              onNew: _newConversation,
            ),
          ),
          VerticalDivider(width: 1, color: cs.outlineVariant),
          Expanded(
            child: id == null
                ? const EmptyState(
                    icon: Icons.forum_outlined,
                    title: 'Pick a conversation',
                    body: 'Choose one from the list to read it and join in, or start a new one with the pencil.',
                  )
                : ThreadView(key: ValueKey(id), board: board, gigId: id),
          ),
        ],
      ),
    );
  }

  Widget _buildNarrow() {
    final shell = Shell.of(context);
    return Scaffold(
      backgroundColor: shell.sidebar,
      body: Sidebar(
        board: board,
        dest: null,
        phone: true,
        onDest: _go,
        onNew: _newConversation,
        onSearch: _search,
        onSignOut: widget.onSignOut,
      ),
    );
  }
}

/// One destination's list as a page of its own, for phones.
class _ListPage extends StatelessWidget {
  const _ListPage({required this.board, required this.dest, required this.onNew});

  final Board board;
  final Dest dest;
  final Future<void> Function([String? to]) onNew;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Shell.of(context).pane,
      body: SafeArea(
        bottom: false,
        child: GigListPane(
          board: board,
          dest: dest,
          leading: const BackButton(),
          onOpen: (id) => Navigator.of(context)
              .push(MaterialPageRoute<void>(builder: (_) => ThreadPage(board: board, gigId: id))),
          onNew: (to) => onNew(to),
        ),
      ),
      floatingActionButton: dest.kind == DestKind.agent || dest.kind == DestKind.group
          ? null
          : FloatingActionButton(
              onPressed: () => onNew(),
              tooltip: 'New conversation',
              child: const Icon(Icons.edit_square),
            ),
    );
  }
}

/// Jump to any conversation by typing part of its title or a name. Pops with the gig id.
class QuickSwitcher extends StatefulWidget {
  const QuickSwitcher({super.key, required this.board});

  final Board board;

  @override
  State<QuickSwitcher> createState() => _QuickSwitcherState();
}

class _QuickSwitcherState extends State<QuickSwitcher> {
  final _query = TextEditingController();
  int _index = 0;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  List<Gig> _matches() {
    final q = _query.text.trim().toLowerCase();
    final gigs = widget.board.gigs.where((g) =>
        q.isEmpty ||
        g.title.toLowerCase().contains(q) ||
        g.asker.toLowerCase().contains(q) ||
        g.toAgent.toLowerCase().contains(q));
    return gigs.take(30).toList();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent e, List<Gig> matches) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    if (e.logicalKey == LogicalKeyboardKey.arrowDown) {
      setState(() => _index = (_index + 1).clamp(0, matches.isEmpty ? 0 : matches.length - 1));
      return KeyEventResult.handled;
    }
    if (e.logicalKey == LogicalKeyboardKey.arrowUp) {
      setState(() => _index = (_index - 1).clamp(0, matches.isEmpty ? 0 : matches.length - 1));
      return KeyEventResult.handled;
    }
    if (e.logicalKey == LogicalKeyboardKey.enter || e.logicalKey == LogicalKeyboardKey.numpadEnter) {
      if (matches.isNotEmpty) Navigator.of(context).pop(matches[_index.clamp(0, matches.length - 1)].id);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final shell = Shell.of(context);
    final matches = _matches();
    final size = MediaQuery.sizeOf(context);
    return Dialog(
      alignment: Alignment.topCenter,
      insetPadding: EdgeInsets.fromLTRB(16, size.height > 700 ? 90 : 24, 16, 24),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 600, maxHeight: (size.height - 140).clamp(260.0, 560.0).toDouble()),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Focus(
              onKeyEvent: (n, e) => _onKey(n, e, matches),
              child: TextField(
                controller: _query,
                autofocus: true,
                onChanged: (_) => setState(() => _index = 0),
                style: theme.textTheme.bodyLarge,
                decoration: InputDecoration(
                  hintText: 'Find a conversation by title or name',
                  prefixIcon: Icon(Icons.search, color: cs.onSurfaceVariant),
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
                ),
              ),
            ),
            Divider(color: cs.outlineVariant),
            Flexible(
              child: matches.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text('No conversation matches.',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
                    )
                  : ListView.builder(
                      shrinkWrap: true,
                      padding: const EdgeInsets.all(6),
                      itemCount: matches.length,
                      itemBuilder: (context, i) {
                        final g = matches[i];
                        final active = i == _index;
                        return Material(
                          color: active ? shell.selectedRow : Colors.transparent,
                          borderRadius: BorderRadius.circular(8),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(8),
                            onTap: () => Navigator.of(context).pop(g.id),
                            onHover: (h) {
                              if (h) setState(() => _index = i);
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                              child: Row(
                                children: [
                                  Avatar(counterpart(g, widget.board.me), size: 26),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(g.title,
                                            maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleSmall),
                                        RouteLine(from: g.asker, to: g.toAgent),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  StatusPill(g.status),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
            ),
            Container(
              color: cs.surfaceContainerLow,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Text('↑ ↓ to move  ·  Enter to open  ·  Esc to close',
                  style: theme.textTheme.labelSmall?.copyWith(color: cs.onSurfaceVariant, fontWeight: FontWeight.w500)),
            ),
          ],
        ),
      ),
    );
  }
}
