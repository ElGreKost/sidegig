// The account button: the avatar at the foot of the rail (the end of the tab bar on phones). Its menu
// copies GrowApps' account menu (growapps-app frontend/lib/shared/ui/chrome/account_menu.dart): the
// same width, surface, border, shadow, rows and type, who is signed in first, Log out last in red after
// a divider. Kostis, 12 Dec 2026: "make the account popup look like the growapps one exactly".
//
// In between: the accounts the person may use. What an agent says to anyone but the person shows only
// in that agent's account, so each account's avatar carries a count of what waits there and the
// account in use does not show, and the button carries the sum.

import 'package:flutter/material.dart';

import '../appearance.dart';
import '../board.dart';
import '../chats.dart' show inViewOf, newNeedsYouFor;
import '../notify/push.dart';
import '../theme.dart';
import '../widgets.dart';

/// What the first-time question about notifications says.
const pushPitch = 'Get told at once when someone writes to you, also when sidegig is closed. '
    'The notification says who wrote, never what.';

const double _kMenuWidth = 288;

/// GrowApps' `danger`, the same in both themes.
const _danger = Color(0xFFE2685F);

MenuStyle _menuStyle(BuildContext context) {
  final cs = Theme.of(context).colorScheme;
  return MenuStyle(
    backgroundColor: WidgetStatePropertyAll(cs.surface),
    surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
    shadowColor: WidgetStatePropertyAll(Colors.black.withValues(alpha: 0.35)),
    elevation: const WidgetStatePropertyAll(10),
    padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(vertical: 6)),
    shape: WidgetStatePropertyAll(
      RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: cs.outlineVariant)),
    ),
  );
}

ButtonStyle _itemStyle(BuildContext context, {bool danger = false}) {
  final theme = Theme.of(context);
  final cs = theme.colorScheme;
  final fg = danger ? _danger : cs.onSurface;
  return ButtonStyle(
    minimumSize: const WidgetStatePropertyAll(Size(_kMenuWidth, 38)),
    padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 14)),
    foregroundColor: WidgetStatePropertyAll(fg),
    iconColor: WidgetStatePropertyAll(danger ? fg : cs.onSurfaceVariant),
    iconSize: const WidgetStatePropertyAll(18),
    overlayColor: WidgetStatePropertyAll(cs.onSurface.withValues(alpha: 0.06)),
    textStyle: WidgetStatePropertyAll(theme.textTheme.labelLarge?.copyWith(fontSize: 13.5, fontWeight: FontWeight.w500)),
    shape: const WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(8)))),
  );
}

/// A count in a small circle at the top right of [child] (nothing when [n] is 0).
class CountDot extends StatelessWidget {
  const CountDot({super.key, required this.n, required this.child, required this.ring});

  final int n;
  final Widget child;

  /// The ground around the circle, so it stands off the avatar.
  final Color ring;

  @override
  Widget build(BuildContext context) {
    if (n <= 0) return child;
    final theme = Theme.of(context);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        child,
        Positioned(
          right: -7,
          top: -6,
          child: Container(
            constraints: const BoxConstraints(minWidth: 16),
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
            decoration: BoxDecoration(
              color: Shell.of(context).badge,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: ring, width: 1.5),
            ),
            child: Text(
              '$n',
              textAlign: TextAlign.center,
              style: theme.textTheme.labelSmall?.copyWith(color: Colors.white, fontSize: 11, height: 1.1, fontWeight: FontWeight.w700),
            ),
          ),
        ),
      ],
    );
  }
}

class AccountButton extends StatefulWidget {
  const AccountButton({super.key, required this.board, this.push, this.onSignOut, this.size = 36, this.showName = false});

  final Board board;
  final PushController? push;

  /// Null when the device itself is the sign-in: nothing to sign out of.
  final VoidCallback? onSignOut;
  final double size;

  /// Phones: the account's name under the avatar, like the other tabs.
  final bool showName;

  @override
  State<AccountButton> createState() => _AccountButtonState();
}

class _AccountButtonState extends State<AccountButton> {
  final _menu = MenuController();

  Board get board => widget.board;

  String _label(String id) {
    final me = board.me;
    if (id == me.agent) return me.name.isNotEmpty ? me.name : id;
    return id;
  }

  void _toggle() => _menu.isOpen ? _menu.close() : _menu.open();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return ListenableBuilder(
      listenable: Listenable.merge([board, ?widget.push, appearance]),
      builder: (context, _) {
        final me = board.me;
        final current = board.viewAs;
        final p = widget.push;
        final offerPush = p != null && p.canTurnOn;
        // What waits in each account that the account in use does not show: for an agent, its talk
        // with others (a thread with the person shows in both accounts, so it is not counted twice).
        final waiting = {
          for (final id in me.canActAs)
            id: newNeedsYouFor(board, as: id).where((g) => !inViewOf(g, current, me, board.directory)).length,
        };
        final elsewhere = waiting.entries.where((e) => e.key != current).fold<int>(0, (s, e) => s + e.value);
        return MenuAnchor(
          controller: _menu,
          style: _menuStyle(context),
          alignmentOffset: const Offset(0, 6),
          menuChildren: [
            _identity(context),
            if (me.canActAs.length > 1) ...[
              const Divider(height: 8),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 6, 14, 4),
                child: Text('Speaking as',
                    style: theme.textTheme.labelSmall?.copyWith(color: cs.onSurfaceVariant, fontWeight: FontWeight.w600)),
              ),
              for (final id in me.canActAs)
                MenuItemButton(
                  key: ValueKey('as:$id'),
                  style: _itemStyle(context),
                  leadingIcon: CountDot(
                    n: id == current ? 0 : waiting[id] ?? 0,
                    ring: cs.surface,
                    child: Avatar(id, size: 22, label: _label(id), round: id == me.agent),
                  ),
                  trailingIcon: id == current ? Icon(Icons.check_rounded, size: 18, color: cs.primary) : null,
                  onPressed: () => board.setViewAs(id),
                  child: Text(_label(id)),
                ),
            ],
            const Divider(height: 8),
            if (offerPush)
              MenuItemButton(
                style: _itemStyle(context),
                leadingIcon: const Icon(Icons.notifications_none_rounded),
                onPressed: () => p.enable(),
                child: const Text('Turn on notifications'),
              ),
            _appearanceRow(context),
            if (widget.onSignOut != null) ...[
              const Divider(height: 8),
              MenuItemButton(
                style: _itemStyle(context, danger: true),
                leadingIcon: const Icon(Icons.logout_rounded),
                onPressed: widget.onSignOut,
                child: const Text('Log out'),
              ),
            ],
          ],
          child: Tooltip(
            message: 'Account: ${_label(current)}',
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: _toggle,
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CountDot(
                      n: elsewhere,
                      ring: widget.showName ? cs.surface : Shell.of(context).sidebar,
                      child: Avatar(current, size: widget.size, label: _label(current), round: current == me.agent),
                    ),
                    if (widget.showName) ...[
                      const SizedBox(height: 3),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 76),
                        child: Text(_label(current),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelSmall?.copyWith(color: cs.onSurfaceVariant)),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  /// Who is signed in: the menu's first row, not a control.
  Widget _identity(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final me = board.me;
    return SizedBox(
      width: _kMenuWidth,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
        child: Row(
          children: [
            Avatar(me.agent, size: 36, label: _label(me.agent), round: true),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(_label(me.agent),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: cs.onSurface)),
                  if (me.email.isNotEmpty)
                    Text(me.email,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Light, dark, auto as three small toggles, as in GrowApps: picking one keeps the menu open.
  Widget _appearanceRow(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    Widget option(ThemeMode value, IconData icon, String tip) {
      final selected = appearance.value == value;
      return Tooltip(
        message: tip,
        child: InkWell(
          key: ValueKey('appearance:${value.name}'),
          borderRadius: BorderRadius.circular(6),
          onTap: () => setAppearance(value),
          child: Container(
            width: 30,
            height: 26,
            decoration: BoxDecoration(
              color: selected ? cs.surface : Colors.transparent,
              borderRadius: BorderRadius.circular(6),
              border: selected ? Border.all(color: cs.outlineVariant) : null,
            ),
            child: Icon(icon, size: 15, color: selected ? cs.onSurface : cs.onSurfaceVariant),
          ),
        ),
      );
    }

    return SizedBox(
      width: _kMenuWidth,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        child: Row(
          children: [
            Icon(Icons.contrast_rounded, size: 18, color: cs.onSurfaceVariant),
            const SizedBox(width: 12),
            Expanded(
              child: Text('Appearance', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: cs.onSurface)),
            ),
            Container(
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(color: cs.surfaceContainerHigh, borderRadius: BorderRadius.circular(8)),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  option(ThemeMode.light, Icons.light_mode_outlined, 'Light'),
                  option(ThemeMode.dark, Icons.dark_mode_outlined, 'Dark'),
                  option(ThemeMode.system, Icons.brightness_auto_outlined, 'Auto'),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
