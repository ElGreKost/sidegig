// You: who the person is on the board, which of their agents they may speak as, the live state, and
// sign out. Everything here was in the old sidebar footer and the Speak as menu; nothing is new.

import 'package:flutter/material.dart';

import '../board.dart';
import '../call/eleven_session.dart' show voiceEnabled;
import '../call/start_call.dart' show callLabel;
import '../theme.dart';
import '../widgets.dart';

class YouPane extends StatelessWidget {
  const YouPane({super.key, required this.board, this.onSignOut, this.onCall, this.callBusy = false});

  final Board board;

  /// Starts a voice call with Claude (shown only when this build has a voice line).
  final VoidCallback? onCall;
  final bool callBusy;

  /// Null when the device itself is the sign-in: nothing to sign out of.
  final VoidCallback? onSignOut;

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
