// The signed-in shell, laid out like Teams. Wide screens (900 px and up) show an icon rail (Activity,
// Chat, Groups, You), one list column and the open thread side by side. On phones the same four tabs sit
// in a bottom bar and a chat opens as a page. Ctrl+K (Cmd+K) or the search field opens the quick switcher.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../board.dart';
import '../call/audio_output.dart';
import '../call/call_page.dart';
import '../call/eleven_session.dart' show elevenSession;
import '../call/start_call.dart';
import '../call/voice_call.dart' show VoiceSessionFactory;
import '../chats.dart';
import '../deep_link.dart';
import '../models.dart';
import '../notify/push.dart';
import '../pins.dart';
import '../theme.dart';
import '../widgets.dart';
import 'activity.dart';
import 'chat_list.dart';
import 'chat_thread.dart';
import 'nav.dart';
import 'new_conversation.dart';
import 'account.dart';

const double _wideBreakpoint = 900;

class HomeShell extends StatefulWidget {
  const HomeShell({
    super.key,
    required this.board,
    this.onSignOut,
    this.sessionFactory = elevenSession,
    this.callAudio,
    this.pushBrowser,
  });

  final Board board;

  /// The sound layer of the calls this shell starts. Tests pass fakes.
  final VoiceSessionFactory sessionFactory;
  final CallAudio? callAudio;

  /// The browser's notifications. Tests pass a fake; null means this platform's own.
  final PushBrowser? pushBrowser;

  /// Null when the device itself is the sign-in (a trusted private network): nothing to sign out of.
  final VoidCallback? onSignOut;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  final _pins = PinStore();
  late final PushController _push;
  HomeTab _tab = HomeTab.chat;
  String? _selectedGigId;
  bool _wide = false;
  bool _callStarting = false;

  Board get board => widget.board;

  @override
  void initState() {
    super.initState();
    _pins.load();
    board.loadViewAs();
    board.addListener(_onAccount);
    _push = PushController(api: board.api, browser: widget.pushBrowser ?? createPushBrowser());
    // A tap on a notification while the app is open lands here; with the app closed it is a launch link.
    _push.browser.listen((gigId) {
      if (mounted) _open(gigId, toChat: true);
    });
    _push.load().then((_) => _askAboutNotifications());
    // A link to a gig (`#/gig/<id>`, `#/gig/<id>/call`) opens it once the first frame is up.
    final link = takeLaunchLink();
    if (link != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _open(link.gigId);
        if (link.call) {
          Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => CallPage(
                board: board,
                gigId: link.gigId,
                sessionFactory: widget.sessionFactory,
                audio: widget.callAudio,
              ),
            ),
          );
        }
      });
    }
  }

  String? _lastViewAs;

  /// Switching account closes a conversation the new one is not part of.
  void _onAccount() {
    final v = board.viewAs;
    if (_lastViewAs == null) {
      _lastViewAs = v;
      return;
    }
    if (v == _lastViewAs || !mounted) return;
    _lastViewAs = v;
    setState(() => _selectedGigId = null);
  }

  @override
  void dispose() {
    board.removeListener(_onAccount);
    _pins.dispose();
    _push.dispose();
    super.dispose();
  }

  /// Once per browser, after sign-in: offers notifications. The account menu offers it again while off.
  Future<void> _askAboutNotifications() async {
    if (!mounted || !await _push.shouldAsk() || !mounted) return;
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Turn on notifications?'),
        content: const Text(pushPitch),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Not now')),
          // The browser asks its own question only from a tap, so the tap itself starts it.
          FilledButton(
            onPressed: () {
              _push.enable();
              Navigator.of(context).pop(true);
            },
            child: const Text('Turn on'),
          ),
        ],
      ),
    );
  }

  /// Opens a gig's chat: beside the list on wide screens, as a page on phones. [toChat] also moves a
  /// wide layout from Activity to the Chat tab.
  void _open(String gigId, {bool toChat = false}) {
    if (_wide) {
      setState(() {
        _selectedGigId = gigId;
        if (toChat && _tab != HomeTab.groups) _tab = HomeTab.chat;
      });
    } else {
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ChatThreadPage(board: board, gigId: gigId),
        ),
      );
    }
  }

  void _openEntry(ChatEntry e) {
    final g = e.openGig;
    if (g != null) {
      _open(g.id);
    } else {
      // A group nobody has written to yet: the only thing to do is to start a message.
      _newConversation(e.who);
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
      id = await Navigator.of(context).push<String>(
        MaterialPageRoute(
          fullscreenDialog: true,
          builder: (_) => NewConversationScreen(board: board, initialTo: to),
        ),
      );
    }
    if (id != null && mounted) _open(id);
  }

  /// The Call Claude button: posts the call's gig, then opens the call screen on it.
  Future<void> _callClaude() async {
    if (_callStarting) return;
    setState(() => _callStarting = true);
    try {
      await startCall(context, board, sessionFactory: widget.sessionFactory, audio: widget.callAudio);
    } finally {
      if (mounted) setState(() => _callStarting = false);
    }
  }

  Future<void> _search() async {
    final id = await showDialog<String>(
      context: context,
      builder: (_) => QuickSwitcher(board: board),
    );
    if (id != null && mounted) _open(id);
  }

  Map<HomeTab, int> _badges() {
    final needs = newNeedsYouFor(board);
    final entries = chatsFor(board).where((e) => e.needing.any((g) => !board.openedSinceChange(g))).length;
    return {HomeTab.activity: needs.length, HomeTab.chat: entries};
  }

  Widget _pane(HomeTab t) => switch (t) {
    HomeTab.activity => ActivityPane(
      board: board,
      selectedGigId: _selectedGigId,
      onOpen: (id) => _open(id, toChat: true),
    ),
    HomeTab.chat || HomeTab.groups => ChatListPane(
      board: board,
      pins: _pins,
      selectedGigId: _selectedGigId,
      onlyGroups: t == HomeTab.groups,
      showShortcut: _wide,
      onOpen: _openEntry,
      onNew: _newConversation,
      onSearch: _search,
      onCall: _callClaude,
      callBusy: _callStarting,
    ),
  };

  Widget _account({required bool phone}) =>
      AccountButton(board: board, push: _push, onSignOut: widget.onSignOut, size: phone ? 28 : 36, showName: phone);

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyK, control: true): _search,
        const SingleActivator(LogicalKeyboardKey.keyK, meta: true): _search,
      },
      child: Focus(
        autofocus: true,
        child: LayoutBuilder(
          builder: (context, constraints) {
            _wide = constraints.maxWidth >= _wideBreakpoint;
            return _wide ? _buildWide(constraints.maxWidth) : _buildNarrow();
          },
        ),
      ),
    );
  }

  Widget _buildWide(double width) {
    final cs = Theme.of(context).colorScheme;
    final listWidth = width >= 1200 ? 380.0 : 340.0;
    final id = _selectedGigId;
    return Scaffold(
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListenableBuilder(
            listenable: board,
            builder: (context, _) =>
                NavRail(
                  tab: _tab,
                  onTab: (t) => setState(() => _tab = t),
                  badges: _badges(),
                  live: board.live,
                  account: _account(phone: false),
                ),
          ),
          ...[
            SizedBox(width: listWidth, child: _pane(_tab)),
            VerticalDivider(width: 1, color: cs.outlineVariant),
            Expanded(
              child: id == null
                  ? const EmptyState(
                      icon: Icons.forum_outlined,
                      title: 'Pick a conversation',
                      body: 'Choose one from the list to read it and join in, or start a new one with the pencil.',
                    )
                  : ChatThread(board: board, gigId: id),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildNarrow() {
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: IndexedStack(index: _tab.index, children: [for (final t in HomeTab.values) _pane(t)]),
      ),
      bottomNavigationBar: ListenableBuilder(
        listenable: board,
        builder: (context, _) => NavBar(
          tab: _tab,
          onTab: (t) => setState(() => _tab = t),
          badges: _badges(),
          account: _account(phone: true),
        ),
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
    final gigs = widget.board.gigs.where(
      (g) =>
          q.isEmpty ||
          g.title.toLowerCase().contains(q) ||
          g.asker.toLowerCase().contains(q) ||
          g.toAgent.toLowerCase().contains(q),
    );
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
                      child: Text(
                        'No conversation matches.',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
                      ),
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
                                        Text(
                                          g.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: theme.textTheme.titleSmall,
                                        ),
                                        RouteLine(
                                            from: nameOf(g.asker, widget.board.me, widget.board.directory),
                                            to: nameOf(g.toAgent, widget.board.me, widget.board.directory)),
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
              child: Text(
                '↑ ↓ to move  ·  Enter to open  ·  Esc to close',
                style: theme.textTheme.labelSmall?.copyWith(color: cs.onSurfaceVariant, fontWeight: FontWeight.w500),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
