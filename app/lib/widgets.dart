// Small shared widgets and formatting helpers used across the screens.

import 'dart:async';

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
const _weekdaysShort = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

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

/// For list rows: "14:57" today, "Yesterday", "Sat" this week, then "22 Nov".
String listTime(DateTime? t) {
  if (t == null) return '';
  final days = _daysAgo(t);
  if (days <= 0) return hourMinute(t);
  if (days == 1) return 'Yesterday';
  if (days < 7) return _weekdaysShort[t.weekday - 1];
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

/// Shows an API error (error line plus hint) as a notice at the top centre.
void showError(BuildContext context, Object error) {
  final text = error is ApiException ? error.message : 'That did not go through. Try again.';
  _showNotice(context, text, error: true);
}

/// Shows a short note as a notice at the top centre.
void showNote(BuildContext context, String text) => _showNotice(context, text);

// The GrowApps design language has no SnackBar: feedback changes the thing itself where it can, and
// otherwise shows a notice at the top centre. One notice at a time; a new one replaces it.
OverlayEntry? _notice;

void _showNotice(BuildContext context, String text, {bool error = false}) {
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;
  _notice?.remove();
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (_) => _Notice(
      text: text,
      error: error,
      onGone: () {
        if (_notice == entry) _notice = null;
        if (entry.mounted) entry.remove();
      },
    ),
  );
  _notice = entry;
  overlay.insert(entry);
}

class _Notice extends StatefulWidget {
  const _Notice({required this.text, required this.error, required this.onGone});

  final String text;
  final bool error;
  final VoidCallback onGone;

  @override
  State<_Notice> createState() => _NoticeState();
}

class _NoticeState extends State<_Notice> with SingleTickerProviderStateMixin {
  // Enters in 200 ms on the enter curve, travels 8 px, leaves in 200 ms on the exit curve.
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 200),
    reverseDuration: const Duration(milliseconds: 200),
  )..forward();
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(Duration(seconds: widget.error ? 6 : 4), _leave);
  }

  Future<void> _leave() async {
    _timer?.cancel();
    if (!mounted) return;
    await _c.reverse();
    if (mounted) widget.onGone();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final dark = cs.brightness == Brightness.dark;
    final curve = CurvedAnimation(
      parent: _c,
      curve: const Cubic(0.05, 0.7, 0.1, 1),
      reverseCurve: const Cubic(0.3, 0, 0.8, 0.15),
    );
    return Positioned(
      top: MediaQuery.paddingOf(context).top + 16,
      left: 16,
      right: 16,
      child: Center(
        child: FadeTransition(
          opacity: curve,
          child: AnimatedBuilder(
            animation: curve,
            builder: (context, child) => Transform.translate(offset: Offset(0, -8 * (1 - curve.value)), child: child),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              // A floating layer: the one place a shadow is used, black at an alpha, never tinted.
              child: Material(
                color: cs.surface,
                surfaceTintColor: Colors.transparent,
                elevation: 6,
                shadowColor: Colors.black.withValues(alpha: dark ? 0.6 : 0.3),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: BorderSide(color: cs.outlineVariant),
                ),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: _leave,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 12, 16, 12),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          widget.error ? Icons.error_outline_rounded : Icons.info_outline_rounded,
                          size: 20,
                          color: widget.error ? cs.error : AppTheme.accent(cs),
                        ),
                        const SizedBox(width: 10),
                        Flexible(child: Text(widget.text, style: theme.textTheme.bodyMedium)),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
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
              width: box,
              height: box,
              decoration: BoxDecoration(color: c.withValues(alpha: 0.4), borderRadius: r),
            ),
          ),
          Positioned(
            left: 0,
            top: 0,
            child: Container(
              width: box,
              height: box,
              decoration: BoxDecoration(color: c, borderRadius: r),
            ),
          ),
        ],
      ),
    );
  }
}

/// A rounded-square avatar with initials, coloured the same for the same id everywhere. [round] makes
/// it a circle (people; agents stay rounded squares).
class Avatar extends StatelessWidget {
  const Avatar(this.id, {super.key, this.size = 36, this.label, this.ring, this.round = false});

  final String id;
  final double size;
  final bool round;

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
    final r = BorderRadius.circular(round ? size / 2 : size * 0.24);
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
      decoration: BoxDecoration(
        color: ring,
        borderRadius: BorderRadius.circular(round ? size / 2 + 2 : size * 0.24 + 2),
      ),
      child: box,
    );
  }
}

/// A group's avatar: two overlapping circles, in the group's colours.
class GroupAvatar extends StatelessWidget {
  const GroupAvatar(this.id, {super.key, this.size = 36, this.ground});

  final String id;
  final double size;

  /// The colour behind the avatar, so the circles keep a clean edge where they overlap.
  final Color? ground;

  @override
  Widget build(BuildContext context) {
    final edge = ground ?? AppTheme.ground(Theme.of(context).colorScheme);
    final d = size * 0.66;
    Widget dot(Color c) => Container(
      width: d,
      height: d,
      decoration: BoxDecoration(
        color: c,
        shape: BoxShape.circle,
        border: Border.all(color: edge, width: 1.5),
      ),
    );
    final base = Avatar.colorFor(id);
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        children: [
          Positioned(left: 0, top: 0, child: dot(base.withValues(alpha: 0.45))),
          Positioned(right: 0, bottom: 0, child: dot(base)),
        ],
      ),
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
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: look.dot, shape: BoxShape.circle),
          ),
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
      TextSpan(
        children: [
          TextSpan(text: from.isEmpty ? '?' : from),
          TextSpan(
            text: '  →  ',
            style: TextStyle(color: s?.color?.withValues(alpha: 0.6)),
          ),
          TextSpan(text: to.isEmpty ? 'anyone' : to),
        ],
      ),
      style: s,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }
}

/// The other side of a gig for the person looking at it: who they are talking to.
String counterpart(Gig g, Me me, [String? viewer]) {
  final mine = viewer == null ? me.owns(g.asker) : g.asker == viewer;
  return mine ? (g.toAgent.isEmpty ? g.asker : g.toAgent) : g.asker;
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
          Text(
            title.toUpperCase(),
            style: theme.textTheme.labelSmall?.copyWith(color: cs.onSurfaceVariant, letterSpacing: 0.9),
          ),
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
                Text(
                  body!,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
                ),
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
    final mark = Container(
      width: 8,
      height: 8,
      decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
    );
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
