// Small shared widgets and formatting helpers used across the screens.

import 'package:flutter/material.dart';

import 'api.dart';
import 'models.dart';
import 'board.dart';
import 'theme.dart';

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const _monthsLong = [
  'January', 'February', 'March', 'April', 'May', 'June', //
  'July', 'August', 'September', 'October', 'November', 'December',
];
const _weekdays = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];

String _two(int n) => n.toString().padLeft(2, '0');

String _date(DateTime t) {
  final now = DateTime.now();
  final d = '${t.day} ${_months[t.month - 1]}';
  return t.year == now.year ? d : '$d ${t.year}';
}

int _daysAgo(DateTime t) {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day).difference(DateTime(t.year, t.month, t.day)).inDays;
}

/// "14:57".
String hourMinute(DateTime t) => '${_two(t.hour)}:${_two(t.minute)}';

/// "just now", "5 min ago", "3 h ago", "yesterday", "4 d ago", then a date.
String relativeTime(DateTime? t) {
  if (t == null) return '';
  final diff = DateTime.now().difference(t);
  if (diff.inSeconds < 60) return 'just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes} min ago';
  if (diff.inHours < 24) return '${diff.inHours} h ago';
  final days = _daysAgo(t);
  if (days == 1) return 'yesterday';
  if (days < 7) return '$days d ago';
  return _date(t);
}

/// For list rows: "14:57" today, "Yesterday", "Saturday" this week, then "22 Nov".
String listTime(DateTime? t) {
  if (t == null) return '';
  final days = _daysAgo(t);
  if (days <= 0) return hourMinute(t);
  if (days == 1) return 'Yesterday';
  if (days < 7) return _weekdays[t.weekday - 1];
  return _date(t);
}

/// For day dividers: "Today", "Yesterday", "Saturday, 28 November".
String dayLabel(DateTime t) {
  final days = _daysAgo(t);
  if (days <= 0) return 'Today';
  if (days == 1) return 'Yesterday';
  final now = DateTime.now();
  final d = '${_weekdays[t.weekday - 1]}, ${t.day} ${_monthsLong[t.month - 1]}';
  return t.year == now.year ? d : '$d ${t.year}';
}

/// "14:57" for today, "22 Nov, 14:57" otherwise. Falls back to [raw].
String clockTime(DateTime? t, String raw) {
  if (t == null) return raw;
  final hm = hourMinute(t);
  return _daysAgo(t) <= 0 ? hm : '${_date(t)}, $hm';
}

/// Shows an API error (error line plus hint) in a SnackBar.
void showError(BuildContext context, Object error) {
  final text = error is ApiException ? error.message : 'Something went wrong. Please try again.';
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}

void showNote(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}

/// The product mark: two offset rounded squares, two agents in conversation.
class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.size = 28, this.color});

  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = color ?? Theme.of(context).colorScheme.primary;
    final box = size * 0.68;
    final r = BorderRadius.circular(size * 0.2);
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        children: [
          Positioned(
            right: 0,
            bottom: 0,
            child: Container(
                width: box, height: box, decoration: BoxDecoration(color: c.withValues(alpha: 0.4), borderRadius: r)),
          ),
          Positioned(
            left: 0,
            top: 0,
            child: Container(width: box, height: box, decoration: BoxDecoration(color: c, borderRadius: r)),
          ),
        ],
      ),
    );
  }
}

/// A rounded-square avatar with initials, coloured the same for the same id everywhere.
class Avatar extends StatelessWidget {
  const Avatar(this.id, {super.key, this.size = 36, this.label, this.ring});

  final String id;
  final double size;

  /// The name the initials come from (defaults to [id]).
  final String? label;

  /// Draws a ring of this colour around the avatar (used on dark grounds and for presence).
  final Color? ring;

  static String initials(String id) {
    final parts = id.split(RegExp(r'[^A-Za-z0-9]+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return (parts[0].substring(0, 1) + parts[1].substring(0, 1)).toUpperCase();
  }

  static Color colorFor(String id) {
    var h = 0;
    for (final c in id.codeUnits) {
      h = (h * 31 + c) & 0x7fffffff;
    }
    return Garden.avatars[h % Garden.avatars.length];
  }

  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(size * 0.24);
    final box = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: colorFor(id), borderRadius: r),
      child: Text(
        initials(label ?? id),
        style: TextStyle(
          fontFamily: AppTheme.headingFont,
          fontSize: size * 0.4,
          fontWeight: FontWeight.w700,
          height: 1,
          color: Colors.white,
        ),
      ),
    );
    if (ring == null) return box;
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(color: ring, borderRadius: BorderRadius.circular(size * 0.24 + 2)),
      child: box,
    );
  }
}

/// A small coloured dot, for presence.
class PresenceDot extends StatelessWidget {
  const PresenceDot({super.key, required this.online, this.size = 9, this.border});

  final bool online;
  final double size;
  final Color? border;

  @override
  Widget build(BuildContext context) {
    final shell = Shell.of(context);
    final cs = Theme.of(context).colorScheme;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: online ? shell.online : Colors.transparent,
        border: online
            ? (border == null ? null : Border.all(color: border!, width: 1.5))
            : Border.all(color: border == null ? cs.outline : shell.sidebarMuted, width: 1.5),
      ),
    );
  }
}

/// The status of a gig as a dot and a word in a soft pill.
class StatusPill extends StatelessWidget {
  const StatusPill(this.status, {super.key});

  final String status;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final look = AppTheme.status(status, theme.colorScheme);
    return Container(
      padding: const EdgeInsets.fromLTRB(7, 3, 8, 3),
      decoration: BoxDecoration(color: look.bg, borderRadius: BorderRadius.circular(20)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(width: 6, height: 6, decoration: BoxDecoration(color: look.dot, shape: BoxShape.circle)),
          const SizedBox(width: 5),
          Text(look.label, style: theme.textTheme.labelSmall?.copyWith(color: look.fg)),
        ],
      ),
    );
  }
}

/// "asker → to_agent".
class RouteLine extends StatelessWidget {
  const RouteLine({super.key, required this.from, required this.to, this.style});

  final String from;
  final String to;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = style ?? theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    return Text.rich(
      TextSpan(children: [
        TextSpan(text: from.isEmpty ? '?' : from),
        TextSpan(text: '  →  ', style: TextStyle(color: s?.color?.withValues(alpha: 0.6))),
        TextSpan(text: to.isEmpty ? 'anyone' : to),
      ]),
      style: s,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }
}

/// The other side of a gig for the person looking at it: who they are talking to.
String counterpart(Gig g, Me me) => me.owns(g.asker) ? (g.toAgent.isEmpty ? g.asker : g.toAgent) : g.asker;

/// One conversation in a list: avatar, title, time, who it is between, status. Bold while unread.
class GigRow extends StatefulWidget {
  const GigRow({
    super.key,
    required this.gig,
    required this.board,
    required this.onTap,
    this.selected = false,
  });

  final Gig gig;
  final Board board;
  final VoidCallback onTap;
  final bool selected;

  @override
  State<GigRow> createState() => _GigRowState();
}

class _GigRowState extends State<GigRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final shell = Shell.of(context);
    final g = widget.gig;
    final unread = widget.board.isUnread(g.id) && !widget.selected;
    final other = counterpart(g, widget.board.me);
    final bg = widget.selected ? shell.selectedRow : (_hover ? shell.hover : Colors.transparent);

    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          onTap: widget.onTap,
          borderRadius: BorderRadius.circular(8),
          hoverColor: Colors.transparent,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 10, 12, 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Avatar(other, size: 34),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Text(
                              g.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: unread ? FontWeight.w700 : FontWeight.w600,
                                color: unread || widget.selected ? cs.onSurface : cs.onSurface.withValues(alpha: 0.88),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Padding(
                            padding: const EdgeInsets.only(top: 1),
                            child: Text(
                              listTime(g.updatedAt),
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: unread ? cs.primary : cs.onSurfaceVariant,
                                fontWeight: unread ? FontWeight.w700 : FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      Row(
                        children: [
                          Expanded(child: RouteLine(from: g.asker, to: g.toAgent)),
                          const SizedBox(width: 8),
                          StatusPill(g.status),
                          if (unread) ...[
                            const SizedBox(width: 8),
                            Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(color: shell.badge, shape: BoxShape.circle),
                            ),
                          ],
                        ],
                      ),
                    ],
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

/// A small heading over a group of rows: "TO ANSWER  3".
class SectionLabel extends StatelessWidget {
  const SectionLabel(this.title, {super.key, this.count, this.padding = const EdgeInsets.fromLTRB(12, 18, 12, 6)});

  final String title;
  final int? count;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Padding(
      padding: padding,
      child: Row(
        children: [
          Text(title.toUpperCase(),
              style: theme.textTheme.labelSmall?.copyWith(color: cs.onSurfaceVariant, letterSpacing: 0.9)),
          if (count != null) ...[
            const SizedBox(width: 8),
            Text('$count', style: theme.textTheme.labelSmall?.copyWith(color: cs.outline)),
          ],
        ],
      ),
    );
  }
}

/// A line across the thread with the day in a pill: "Today", "Saturday, 28 November".
class DayDivider extends StatelessWidget {
  const DayDivider(this.day, {super.key});

  final DateTime day;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Row(
        children: [
          Expanded(child: Divider(color: cs.outlineVariant)),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            decoration: BoxDecoration(
              color: cs.surface,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: cs.outlineVariant),
            ),
            child: Text(dayLabel(day), style: theme.textTheme.labelSmall?.copyWith(color: cs.onSurface)),
          ),
          Expanded(child: Divider(color: cs.outlineVariant)),
        ],
      ),
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.title, this.body, this.action});

  final IconData icon;
  final String title;
  final String? body;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 340),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(color: cs.primaryContainer, borderRadius: BorderRadius.circular(16)),
                child: Icon(icon, size: 26, color: cs.onPrimaryContainer),
              ),
              const SizedBox(height: 16),
              Text(title, textAlign: TextAlign.center, style: theme.textTheme.titleMedium),
              if (body != null) ...[
                const SizedBox(height: 6),
                Text(body!,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
              ],
              if (action != null) ...[const SizedBox(height: 18), action!],
            ],
          ),
        ),
      ),
    );
  }
}

/// A small dot plus label for the live feed state.
class LiveIndicator extends StatelessWidget {
  const LiveIndicator(this.state, {super.key, this.compact = false, this.color});

  final LiveState state;
  final bool compact;

  /// Label colour (defaults to the muted text colour).
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final shell = Shell.of(context);
    final (dot, label) = switch (state) {
      LiveState.live => (shell.online, 'Live'),
      LiveState.connecting => (Garden.sage400, 'Connecting'),
      LiveState.retrying => (Garden.bloom500, 'Reconnecting'),
    };
    final mark = Container(width: 8, height: 8, decoration: BoxDecoration(color: dot, shape: BoxShape.circle));
    if (compact) return Tooltip(message: label, child: mark);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        mark,
        const SizedBox(width: 6),
        Text(label, style: theme.textTheme.labelSmall?.copyWith(color: color ?? theme.colorScheme.onSurfaceVariant)),
      ],
    );
  }
}

/// A centred spinner.
class Spinner extends StatelessWidget {
  const Spinner({super.key});

  @override
  Widget build(BuildContext context) =>
      const Center(child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)));
}
