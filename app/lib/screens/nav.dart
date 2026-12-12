// The three places of the app: Activity, Chat, Groups, and the account button at the end. A slim icon rail on wide screens and a
// bottom tab bar on phones, both built from the same item. A count badge marks what needs the person.

import 'package:flutter/material.dart';

import '../board.dart';
import '../theme.dart';
import '../widgets.dart';

enum HomeTab { activity, chat, groups }

extension HomeTabLook on HomeTab {
  String get label => switch (this) {
        HomeTab.activity => 'Activity',
        HomeTab.chat => 'Chat',
        HomeTab.groups => 'Groups',
      };

  IconData get icon => switch (this) {
        HomeTab.activity => Icons.notifications_none,
        HomeTab.chat => Icons.chat_bubble_outline,
        HomeTab.groups => Icons.groups_outlined,
      };

  IconData get activeIcon => switch (this) {
        HomeTab.activity => Icons.notifications,
        HomeTab.chat => Icons.chat_bubble,
        HomeTab.groups => Icons.groups,
      };
}

/// The rail on wide screens, on the dark shell ground.
class NavRail extends StatelessWidget {
  const NavRail({super.key, required this.tab, required this.onTab, required this.badges, required this.live, this.account});

  final HomeTab tab;
  final ValueChanged<HomeTab> onTab;

  /// The count to show on each tab (absent or 0: none).
  final Map<HomeTab, int> badges;
  final LiveState live;

  /// The account button, at the bottom left as in GrowApps.
  final Widget? account;

  @override
  Widget build(BuildContext context) {
    final shell = Shell.of(context);
    return Container(
      width: 76,
      color: shell.sidebar,
      child: SafeArea(
        right: false,
        child: Column(
          children: [
            const SizedBox(height: 18),
            BrandMark(size: 28, color: AppTheme.accent(Theme.of(context).colorScheme)),
            const SizedBox(height: 22),
            for (final t in HomeTab.values)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: _NavItem(tab: t, selected: t == tab, badge: badges[t] ?? 0, onTap: () => onTab(t), rail: true),
              ),
            const Expanded(child: SizedBox.shrink()),
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: LiveIndicator(live, compact: true),
            ),
            if (account != null) Padding(padding: const EdgeInsets.only(bottom: 14), child: account),
          ],
        ),
      ),
    );
  }
}

/// The tab bar on phones.
class NavBar extends StatelessWidget {
  const NavBar({super.key, required this.tab, required this.onTab, required this.badges, this.account});

  final HomeTab tab;
  final ValueChanged<HomeTab> onTab;
  final Map<HomeTab, int> badges;

  /// The account button, after the tabs.
  final Widget? account;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(color: Shell.of(context).sidebar, border: Border(top: BorderSide(color: cs.outlineVariant))),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
          child: Row(
            children: [
              for (final t in HomeTab.values)
                Expanded(
                  child: _NavItem(tab: t, selected: t == tab, badge: badges[t] ?? 0, onTap: () => onTab(t), rail: false),
                ),
              if (account != null) Expanded(child: Center(heightFactor: 1, child: account)),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatefulWidget {
  const _NavItem({required this.tab, required this.selected, required this.badge, required this.onTap, required this.rail});

  final HomeTab tab;
  final bool selected;
  final int badge;
  final VoidCallback onTap;
  final bool rail;

  @override
  State<_NavItem> createState() => _NavItemState();
}

class _NavItemState extends State<_NavItem> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final shell = Shell.of(context);
    final sel = widget.selected;
    final rail = widget.rail;
    final fg = rail ? (sel ? shell.sidebarSelectedText : shell.sidebarText) : (sel ? cs.primary : cs.onSurfaceVariant);
    final tile = rail
        ? (sel ? shell.sidebarSelected : (_hover ? shell.sidebarHover : Colors.transparent))
        : (_hover && !sel ? shell.hover : Colors.transparent);

    final icon = Stack(
      clipBehavior: Clip.none,
      children: [
        Icon(sel ? widget.tab.activeIcon : widget.tab.icon, size: 22, color: fg),
        if (widget.badge > 0)
          Positioned(
            left: 13,
            top: -7,
            child: Container(
              constraints: const BoxConstraints(minWidth: 16),
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
              decoration: BoxDecoration(
                color: shell.badge,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: shell.sidebar, width: 1.5),
              ),
              child: Text(
                '${widget.badge}',
                textAlign: TextAlign.center,
                style: theme.textTheme.labelSmall?.copyWith(color: Colors.white, fontSize: 12, height: 1.1, fontWeight: FontWeight.w700),
              ),
            ),
          ),
      ],
    );

    final body = AnimatedContainer(
      duration: const Duration(milliseconds: 90),
      width: rail ? 60 : null,
      padding: const EdgeInsets.symmetric(vertical: 7),
      decoration: BoxDecoration(color: tile, borderRadius: BorderRadius.circular(10)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          icon,
          const SizedBox(height: 3),
          Text(widget.tab.label,
              style: theme.textTheme.labelSmall?.copyWith(color: fg, fontSize: 12, fontWeight: sel ? FontWeight.w700 : FontWeight.w600)),
        ],
      ),
    );

    return Semantics(
      button: true,
      selected: sel,
      label: widget.badge > 0 ? '${widget.tab.label}, ${widget.badge} waiting' : widget.tab.label,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: widget.onTap,
          behavior: HitTestBehavior.opaque,
          child: rail
              ? Stack(
                  alignment: Alignment.centerLeft,
                  children: [
                    Center(child: body),
                    if (sel)
                      Container(
                        width: 3,
                        height: 28,
                        decoration: BoxDecoration(
                          color: shell.sidebarSelectedText,
                          borderRadius: BorderRadius.only(topRight: Radius.circular(3), bottomRight: Radius.circular(3)),
                        ),
                      ),
                  ],
                )
              : body,
        ),
      ),
    );
  }
}
