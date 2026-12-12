// The account button: the avatar at the bottom of the rail (the end of the tab bar on phones), as in
// GrowApps. It opens a small menu with who is signed in, the account the app is in, and sign out.
// Kostis, 12 Dec 2026: "just have there the sign in and out and the who you are speaking as". The
// test notification and the call button are gone from here; notifications only show as a way to turn
// them on, on a device where they are off.

import 'package:flutter/material.dart';

import '../board.dart';
import '../notify/push.dart';
import '../widgets.dart';

/// What the first-time question about notifications says.
const pushPitch = 'Get told at once when someone writes to you, also when sidegig is closed. '
    'The notification says who wrote, never what.';

class AccountButton extends StatelessWidget {
  const AccountButton({super.key, required this.board, this.push, this.onSignOut, this.size = 36, this.showName = false});

  final Board board;
  final PushController? push;

  /// Null when the device itself is the sign-in: nothing to sign out of.
  final VoidCallback? onSignOut;
  final double size;

  /// Phones: the account's name under the avatar, like the other tabs.
  final bool showName;

  String _label(String id) {
    final me = board.me;
    if (id == me.agent) return me.name.isNotEmpty ? me.name : id;
    return id;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return ListenableBuilder(
      listenable: Listenable.merge([board, ?push]),
      builder: (context, _) {
        final me = board.me;
        final current = board.viewAs;
        final p = push;
        final offerPush = p != null && p.canTurnOn;
        return PopupMenuButton<String>(
          tooltip: 'Account: ${_label(current)}',
          position: PopupMenuPosition.over,
          offset: showName ? const Offset(0, -8) : const Offset(64, 0),
          constraints: const BoxConstraints(minWidth: 260, maxWidth: 320),
          onSelected: (v) {
            if (v == 'out') {
              onSignOut?.call();
            } else if (v == 'push') {
              p?.enable();
            } else if (v.startsWith('as:')) {
              board.setViewAs(v.substring(3));
            }
          },
          itemBuilder: (context) => [
            PopupMenuItem<String>(
              enabled: false,
              height: 64,
              child: Row(
                children: [
                  Avatar(me.agent, size: 40, label: _label(me.agent), round: true),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_label(me.agent),
                            maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleSmall?.copyWith(color: cs.onSurface)),
                        if (me.email.isNotEmpty)
                          Text(me.email,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (me.canActAs.length > 1) ...[
              const PopupMenuDivider(),
              PopupMenuItem<String>(
                enabled: false,
                height: 28,
                child: Text('Speaking as', style: theme.textTheme.labelSmall?.copyWith(color: cs.onSurfaceVariant)),
              ),
              for (final id in me.canActAs)
                PopupMenuItem<String>(
                  value: 'as:$id',
                  height: 40,
                  child: Row(
                    children: [
                      Avatar(id, size: 24, label: _label(id), round: id == me.agent),
                      const SizedBox(width: 10),
                      Expanded(child: Text(_label(id), maxLines: 1, overflow: TextOverflow.ellipsis)),
                      if (id == current) Icon(Icons.check, size: 18, color: cs.primary),
                    ],
                  ),
                ),
            ],
            if (offerPush || onSignOut != null) const PopupMenuDivider(),
            if (offerPush)
              PopupMenuItem<String>(
                value: 'push',
                height: 40,
                child: Row(
                  children: [
                    Icon(Icons.notifications_none, size: 20, color: cs.onSurfaceVariant),
                    const SizedBox(width: 10),
                    const Expanded(child: Text('Turn on notifications', overflow: TextOverflow.ellipsis)),
                  ],
                ),
              ),
            if (onSignOut != null)
              PopupMenuItem<String>(
                value: 'out',
                height: 40,
                child: Row(
                  children: [
                    Icon(Icons.logout, size: 20, color: cs.onSurfaceVariant),
                    const SizedBox(width: 10),
                    const Expanded(child: Text('Sign out', overflow: TextOverflow.ellipsis)),
                  ],
                ),
              ),
          ],
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Avatar(current, size: size, label: _label(current), round: current == me.agent),
                if (showName) ...[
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
        );
      },
    );
  }
}
