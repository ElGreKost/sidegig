// The chat list: one row per conversation (gig), the way a chat app lists its sessions, with the
// counterpart (a person, an agent or a group) under the title. Kostis, 12 Dec 2026: conversations
// stacked as chips above one counterpart's thread were hard to use. Pure functions over the existing
// models, so the rules are testable.
//
//   needs you   a gig the server's inbox lists for the person (sent to them or to a group they are
//               in, and waiting for an answer), plus every extra inbox section
//   counterpart who the person is talking to in a gig (see [chatOf])
//   sections    Favorites (pinned), Chats (what needs the person first), Groups, Older; each row sits in exactly one

import 'board.dart';
import 'models.dart';

enum ChatKind { person, agent, group }

/// Groups of the form `person:<name>` stand for one person's agents; they are people, not groups.
const personPrefix = 'person:';

/// One row of the chat list: one conversation, or a board group nobody has written to yet.
class ChatEntry {
  ChatEntry({
    required this.key,
    required this.kind,
    required this.name,
    required this.who,
    required this.whoName,
    required this.gigs,
    required this.needing,
  });

  /// The row's own key: the gig id, or the group key (`dept:dev`) for an empty group.
  final String key;

  /// What kind of counterpart the conversation is with.
  final ChatKind kind;

  /// What the row shows as its title: the conversation's title.
  final String name;

  /// The counterpart's id, or the group key: who a new message from this row goes to.
  final String who;

  /// The counterpart's name, shown under the title and in the avatar.
  final String whoName;

  /// The row's gig (one), or none for a group nobody has written to yet.
  final List<Gig> gigs;

  /// The gigs among [gigs] that need the person, newest first.
  final List<Gig> needing;

  Gig? get latest => gigs.isEmpty ? null : gigs.first;
  int get needsCount => needing.length;
  bool get needsYou => needing.isNotEmpty;

  /// The gig a tap opens: the newest one that needs the person, else the newest.
  Gig? get openGig => needing.isNotEmpty ? needing.first : latest;

  DateTime? get lastActivity => latest?.updatedAt;

  bool holds(String? gigId) => gigId != null && gigs.any((g) => g.id == gigId);

  bool hasUnread(bool Function(String gigId) isUnread) => gigs.any((g) => isUnread(g.id));
}

/// The gigs that need the person now: the inbox's "to answer" list and its extra sections.
List<Gig> needsYouGigs(InboxData inbox) {
  final seen = <String>{};
  final out = <Gig>[];
  for (final g in [...inbox.toAnswer, for (final l in inbox.other.values) ...l]) {
    if (!g.isClosed && seen.add(g.id)) out.add(g);
  }
  out.sort(Gig.byNewest);
  return out;
}

/// Whether [id] takes part in [g]: it asked, it was sent the gig (itself or its person: group), or
/// it holds it. A board group's conversation (a department channel) counts when [id] or one of
/// [alsoIn] is a member: the person sees the channels their agents are in.
bool inConversation(Gig g, String id, AgentDirectory dir, {Iterable<String> alsoIn = const []}) {
  if (id.isEmpty) return false;
  if (g.asker == id || g.toAgent == id || g.claimedBy == id) return true;
  if (g.toAgent == '$personPrefix$id') return true;
  if (!isGroupKey(g.toAgent, dir)) return false;
  final members = dir.groups[g.toAgent] ?? const [];
  return members.contains(id) || alsoIn.any(members.contains);
}

/// The person's own agents (kostis-dev, kostis-product): every account they may use but their own.
Set<String> ownAgents(Me me) => {for (final a in me.canActAs) if (a != me.agent) a};

/// Whether one of the person's own agents is a side of [g].
bool withOwnAgent(Gig g, Me me) {
  final own = ownAgents(me);
  return own.contains(g.asker) || own.contains(g.toAgent) || own.contains(g.claimedBy);
}

/// Whether [id] itself is a side of [g]: it asked, it was sent the gig (itself or its person: group),
/// or it holds it. Channels do not count here.
bool directlyIn(Gig g, String id) =>
    id.isNotEmpty && (g.asker == id || g.toAgent == id || g.claimedBy == id || g.toAgent == '$personPrefix$id');

/// Whether [g] belongs in the list of the account [viewer]. Kostis, 12 Dec 2026: a thread between him
/// and one of his agents is one thread both accounts have; what his agents say to anyone else (Giannis,
/// Giannis's agents, his other agents, a channel) shows only in that agent's account, whose avatar
/// carries a count of what waits there. So the person sees what they are a side of, and the channel
/// talk of others in the channels their agents are in; an agent sees its own.
bool inViewOf(Gig g, String viewer, Me me, AgentDirectory dir) {
  if (viewer != me.agent) return inConversation(g, viewer, dir);
  if (directlyIn(g, viewer)) return true;
  return inConversation(g, viewer, dir, alsoIn: me.canActAs) && !withOwnAgent(g, me);
}

/// The clock the Older fold reads (tests set it).
DateTime Function() chatClock = DateTime.now;

/// What needs the person in the account [as] (default: the one the app is in). For the person: the
/// server's inbox. For one of their agents: the questions it sent the person that still wait, and what
/// was sent to it or a group it is in (open, not asked by it, held by nobody else).
List<Gig> needsYouFor(Board board, {String? as}) {
  final me = board.me;
  final v = as ?? board.viewAs;
  final inbox = needsYouGigs(board.inbox);
  if (v == me.agent) return inbox;
  final dir = board.directory;
  final out = <Gig>[
    for (final g in inbox)
      if (g.asker == v) g,
    for (final g in board.gigs)
      if (g.asker != v &&
          !inbox.any((i) => i.id == g.id) &&
          (g.status == 'open' || (g.status == 'claimed' && g.claimedBy == v)) &&
          (g.toAgent == v || g.claimedBy == v || (isGroupKey(g.toAgent, dir) && (dir.groups[g.toAgent] ?? const []).contains(v))))
        g,
  ]..sort(Gig.byNewest);
  return out;
}

/// What needs the person ([needsYouFor]) and was not opened since it last changed: what the
/// counts on the tabs and the accounts show (Kostis, 12 Dec 2026: a count for things already read
/// "is off"). The Activity list itself still shows everything that waits.
List<Gig> newNeedsYouFor(Board board, {String? as}) =>
    needsYouFor(board, as: as).where((g) => !board.openedSinceChange(g)).toList();

bool isGroupKey(String key, AgentDirectory dir) =>
    !key.startsWith(personPrefix) && (dir.groups.containsKey(key) || key.contains(':'));

/// "dept:dev" -> "Dev", "dept:product_ops" -> "Product ops".
String groupLabel(String key) {
  final i = key.indexOf(':');
  final words = (i >= 0 ? key.substring(i + 1) : key).replaceAll('_', ' ').trim();
  return words.isEmpty ? key : words[0].toUpperCase() + words.substring(1);
}

/// Ids that are people, not agent sessions: the signed-in person, the owners of agents and the
/// names behind `person:` groups.
Set<String> peopleIds(Me me, AgentDirectory dir) => {
  if (me.agent.isNotEmpty) me.agent,
  for (final a in dir.agents)
    if (a.owner.isNotEmpty) a.owner,
  for (final k in dir.groups.keys)
    if (k.startsWith(personPrefix)) k.substring(personPrefix.length),
};

/// Who the person is talking to in [g]: a group when it is sent to one, else the other side.
/// A gig sent to the person, or to one of their agents by someone else, is with the asker; a gig
/// asked by the person or by one of their agents is with the one it was sent to.
({String key, ChatKind kind}) chatOf(Gig g, Me me, AgentDirectory dir, Set<String> people, {String? viewer}) {
  var to = g.toAgent;
  if (to.isNotEmpty && isGroupKey(to, dir)) return (key: to, kind: ChatKind.group);
  if (to.startsWith(personPrefix)) to = to.substring(personPrefix.length);
  final v = viewer ?? me.agent;
  final String other;
  if (to.isNotEmpty && to == v) {
    other = g.asker;
  } else if (viewer != null ? g.asker == v : me.owns(g.asker)) {
    other = to.isEmpty ? (g.claimedBy ?? g.asker) : to;
  } else {
    other = g.asker;
  }
  final key = other.isEmpty ? '?' : other;
  return (key: key, kind: people.contains(key) ? ChatKind.person : ChatKind.agent);
}

/// The name shown for any id in a header or a hint: a person by name, a group by its label
/// ("person:kostis" is "Kostis", "dept:dev" is "Dev"), an agent by its id.
String nameOf(String id, Me me, AgentDirectory dir) {
  if (id.isEmpty) return id;
  if (id.contains(':')) return groupLabel(id);
  return displayName(id, dir, kind: peopleIds(me, dir).contains(id) ? ChatKind.person : null);
}

/// The name a row or a message prefix shows for [id].
String displayName(String id, AgentDirectory dir, {ChatKind? kind}) {
  if (id.startsWith(personPrefix) || kind == ChatKind.group) return groupLabel(id);
  for (final a in dir.agents) {
    if (a.id == id && a.name.isNotEmpty) return kind == ChatKind.person ? _capital(a.name) : a.name;
  }
  return kind == ChatKind.person ? _capital(id) : id;
}

String _capital(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

/// One entry per conversation, newest activity first; board groups nobody wrote to yet come last, so
/// they can still be reached.
List<ChatEntry> groupChats({
  required List<Gig> gigs,
  required Set<String> needsYouIds,
  required Me me,
  required AgentDirectory directory,
  String? viewer,
}) {
  final people = peopleIds(me, directory);
  final out = <ChatEntry>[];
  final written = <String>{};
  final seen = <String>{};
  for (final g in gigs) {
    if (viewer != null &&
        !inViewOf(g, viewer, me, directory)) {
      continue;
    }
    if (!seen.add(g.id)) continue;
    final c = chatOf(g, me, directory, people, viewer: viewer);
    written.add(c.key);
    final whoName = displayName(c.key, directory, kind: c.kind);
    out.add(
      ChatEntry(
        key: g.id,
        kind: c.kind,
        name: g.title.trim().isEmpty ? whoName : g.title,
        who: c.key,
        whoName: whoName,
        gigs: [g],
        needing: needsYouIds.contains(g.id) && !g.isClosed ? [g] : const [],
      ),
    );
  }
  for (final k in directory.groups.keys) {
    if (k.startsWith(personPrefix) || written.contains(k)) continue;
    final label = displayName(k, directory, kind: ChatKind.group);
    out.add(
      ChatEntry(key: k, kind: ChatKind.group, name: label, who: k, whoName: label, gigs: const [], needing: const []),
    );
  }
  out.sort((a, b) {
    final ta = a.lastActivity, tb = b.lastActivity;
    if (ta != null && tb != null) return tb.compareTo(ta);
    if (ta != null) return -1;
    if (tb != null) return 1;
    return a.name.toLowerCase().compareTo(b.name.toLowerCase());
  });
  return out;
}

/// The board's gigs plus any inbox gig the capped list missed.
List<Gig> boardGigs(Board board) {
  final seen = {for (final g in board.gigs) g.id};
  return [
    ...board.gigs,
    for (final g in needsYouFor(board))
      if (seen.add(g.id)) g,
  ];
}

List<ChatEntry> chatsFor(Board board) => groupChats(
  gigs: boardGigs(board),
  needsYouIds: {for (final g in needsYouFor(board)) g.id},
  me: board.me,
  directory: board.directory,
  viewer: board.viewAs,
);

/// The entry that holds [gigId], or null.
ChatEntry? entryHolding(List<ChatEntry> entries, String? gigId) {
  for (final e in entries) {
    if (e.holds(gigId)) return e;
  }
  return null;
}

enum ChatFilter { unread, people, agents, groups }

/// The four sections of the chat list. A row is in exactly one: needing the person wins over
/// pinned, pinned wins over its kind.
class ChatSections {
  const ChatSections({
    this.favorites = const [],
    this.chats = const [],
    this.groups = const [],
    this.older = const [],
  });

  final List<ChatEntry> favorites;
  final List<ChatEntry> chats;
  final List<ChatEntry> groups;

  /// Closed conversations and those quiet for [quietAfter], folded at the bottom.
  final List<ChatEntry> older;

  bool get isEmpty => favorites.isEmpty && chats.isEmpty && groups.isEmpty && older.isEmpty;
}

/// A conversation with nothing new for this long leaves the main list for Older (Kostis, 12 Dec
/// 2026: the list of every conversation felt endless).
const quietAfter = Duration(days: 3);

/// Closed, or nothing new in [quietAfter]: the row belongs under Older.
bool isOlder(ChatEntry e, DateTime now) {
  if (e.gigs.isEmpty) return false; // a board group nobody wrote to
  if (e.gigs.every((g) => g.isClosed)) return true;
  final t = e.lastActivity;
  return t != null && now.difference(t) > quietAfter;
}

bool passesFilter(ChatEntry e, ChatFilter? f, bool Function(String gigId) isUnread) => switch (f) {
  null => true,
  ChatFilter.unread => e.hasUnread(isUnread),
  ChatFilter.people => e.kind == ChatKind.person,
  ChatFilter.agents => e.kind == ChatKind.agent,
  ChatFilter.groups => e.kind == ChatKind.group,
};

ChatSections sectionChats(
  List<ChatEntry> entries, {
  Set<String> pinned = const {},
  ChatFilter? filter,
  bool Function(String gigId)? isUnread,
  DateTime? now,
}) {
  final unread = isUnread ?? (_) => false;
  final at = now ?? chatClock();
  // One list (Kostis, 12 Dec 2026: "one list, not two"): what needs the person heads Chats, never
  // folds into Older, and is not repeated anywhere else.
  final needs = <ChatEntry>[], favorites = <ChatEntry>[], chats = <ChatEntry>[], groups = <ChatEntry>[];
  final older = <ChatEntry>[];
  for (final e in entries) {
    if (!passesFilter(e, filter, unread)) continue;
    if (e.needsYou) {
      needs.add(e);
    } else if (pinned.contains(e.key)) {
      favorites.add(e);
    } else if (!e.hasUnread(unread) && isOlder(e, at)) {
      older.add(e);
    } else if (e.kind == ChatKind.group) {
      groups.add(e);
    } else {
      chats.add(e);
    }
  }
  return ChatSections(favorites: favorites, chats: [...needs, ...chats], groups: groups, older: older);
}

/// One line under a name: the gig's title. In a group it starts with who wrote it ("Giannis: ..."),
/// "You: ..." when the person or one of their agents did.
String gigLine(Gig g, ChatKind kind, Me me, AgentDirectory dir) {
  if (kind != ChatKind.group || g.asker.isEmpty) return g.title;
  final isPerson = peopleIds(me, dir).contains(g.asker);
  final who = me.owns(g.asker) ? 'You' : displayName(g.asker, dir, kind: isPerson ? ChatKind.person : ChatKind.agent);
  return '$who: ${g.title}';
}

/// One line under a row's title: who the conversation is with. In a group it adds who started it
/// ("Dev · Giannis", "Dev · You").
String chatPreview(ChatEntry e, Me me, AgentDirectory dir) {
  final g = e.openGig;
  if (g == null) return e.kind == ChatKind.group ? 'No messages yet' : e.whoName;
  if (e.kind != ChatKind.group || g.asker.isEmpty) return e.whoName;
  final isPerson = peopleIds(me, dir).contains(g.asker);
  final by = me.owns(g.asker) ? 'You' : displayName(g.asker, dir, kind: isPerson ? ChatKind.person : ChatKind.agent);
  return '${e.whoName} \u00b7 $by';
}
