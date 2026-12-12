// You: who the person is on the board, which of their agents they may speak as, the live state, and
// sign out, and the switch for notifications on this device.

import 'package:flutter/material.dart';

import '../board.dart';
import '../call/eleven_session.dart' show voiceEnabled;
import '../call/start_call.dart' show callLabel;
import '../notify/push.dart';
import '../theme.dart';
import '../widgets.dart';

class YouPane extends StatelessWidget {
  const YouPane({super.key, required this.board, this.onSignOut, this.onCall, this.callBusy = false, this.push});

  final Board board;

  /// Starts a voice call with Claude (shown only when this build has a voice line).
  final VoidCallback? onCall;
  final bool callBusy;

  /// Null when the device itself is the sign-in: nothing to sign out of.
  final VoidCallback? onSignOut;

  /// Notifications on this device. Null in screens that do not offer them.
  final PushController? push;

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
          final me = board.me;
          final who = me.name.isNotEmpty ? me.name : me.agent;
          final team = me.teamName.isNotEmpty ? me.teamName : me.team;
          final others = me.canActAs.where((a) => a != me.agent).toList();
          return SafeArea(
            bottom: false,
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(18, 16, 18, 32),
                  children: [
                    Text('You', style: theme.textTheme.titleLarge),
                    const SizedBox(height: 14),
                    _Card(
                      child: Row(
                        children: [
                          Avatar(me.agent, size: 56, label: who, round: true),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(who, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleMedium),
                                const SizedBox(height: 2),
                                Text(
                                  onSignOut == null ? 'Recognised by this device' : (me.email.isNotEmpty ? me.email : me.agent),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                                ),
                                if (team.isNotEmpty) ...[
                                  const SizedBox(height: 2),
                                  Text(team,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          LiveIndicator(board.live),
                        ],
                      ),
                    ),
                    if (push != null) ...[
                      const SizedBox(height: 12),
                      _Card(child: NotificationsCard(push: push!)),
                    ],
                    if (voiceEnabled && onCall != null) ...[
                      const SizedBox(height: 12),
                      _Card(
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('Talk to Claude', style: theme.textTheme.labelLarge),
                                  const SizedBox(height: 2),
                                  Text('Start a voice call. What is said is saved as a conversation.',
                                      style: theme.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
                                ],
                              ),
                            ),
                            const SizedBox(width: 12),
                            FilledButton.icon(
                              onPressed: callBusy ? null : onCall,
                              icon: const Icon(Icons.call, size: 18),
                              label: const Text(callLabel),
                            ),
                          ],
                        ),
                      ),
                    ],
                    if (others.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      _Card(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('You can speak as', style: theme.textTheme.labelLarge),
                            const SizedBox(height: 2),
                            Text('Choose one in the message box of a conversation.',
                                style: theme.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
                            const SizedBox(height: 10),
                            for (final a in me.canActAs)
                              Padding(
                                padding: const EdgeInsets.symmetric(vertical: 4),
                                child: Row(
                                  children: [
                                    Avatar(a, size: 28, round: a == me.agent),
                                    const SizedBox(width: 10),
                                    Expanded(child: Text(a, maxLines: 1, overflow: TextOverflow.ellipsis)),
                                    Text(a == me.agent ? 'you' : 'your agent',
                                        style: theme.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    if (onSignOut != null)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: OutlinedButton.icon(
                          onPressed: onSignOut,
                          icon: const Icon(Icons.logout, size: 18),
                          label: const Text('Sign out'),
                        ),
                      )
                    else
                      Text('This device is the sign-in, so there is nothing to sign out of.',
                          style: theme.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: cs.outlineVariant),
      ),
      child: child,
    );
  }
}

/// What the notifications card says in each state. One place, so the first-time question says the same.
const pushPitch = 'Get told at once when someone writes to you, also when sidegig is closed. '
    'The notification says who wrote, never what.';

String pushExplanation(PushController p) {
  if (!p.loaded) return 'Checking this device.';
  return switch (p.state) {
    PushState.insecure => 'Notifications need the https address. Open sidegig there and sign in with Google.',
    PushState.homeScreen => 'On iPhone and iPad: tap Share, then Add to Home Screen. Open sidegig from the Home Screen '
        'and turn notifications on here.',
    PushState.unsupported => 'Notifications are not available in this browser.',
    PushState.blocked => 'Notifications are blocked for this site. Allow them in the browser\'s site settings '
        '(the icon next to the address), then open sidegig again.',
    PushState.on => p.serverOn
        ? 'On for this device. It says who wrote, never what.'
        : 'Notifications are not set up on this server yet.',
    PushState.off => p.serverOn ? pushPitch : 'Notifications are not set up on this server yet.',
  };
}

class NotificationsCard extends StatelessWidget {
  const NotificationsCard({super.key, required this.push});

  final PushController push;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return ListenableBuilder(
      listenable: push,
      builder: (context, _) {
        final on = push.state == PushState.on && push.serverOn;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(on ? Icons.notifications_active_outlined : Icons.notifications_none, size: 20, color: on ? cs.primary : cs.onSurfaceVariant),
                const SizedBox(width: 8),
                Text('Notifications', style: theme.textTheme.labelLarge),
              ],
            ),
            const SizedBox(height: 4),
            Text(pushExplanation(push), style: theme.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
            if (push.note.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(push.note, style: theme.textTheme.bodySmall),
            ],
            if (push.canTurnOn || on) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                children: [
                  if (push.canTurnOn)
                    FilledButton.icon(
                      onPressed: push.busy ? null : push.enable,
                      icon: const Icon(Icons.notifications_active_outlined, size: 18),
                      label: const Text('Turn on notifications'),
                    ),
                  if (on) ...[
                    FilledButton.tonal(onPressed: push.busy ? null : push.test, child: const Text('Send a test')),
                    OutlinedButton(onPressed: push.busy ? null : push.disable, child: const Text('Turn off')),
                  ],
                ],
              ),
            ],
          ],
        );
      },
    );
  }
}
