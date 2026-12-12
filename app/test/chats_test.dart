// The chat list rules: one row per conversation, what needs the person, the four sections, pins.

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sidegig_app/chats.dart';
import 'package:sidegig_app/models.dart';
import 'package:sidegig_app/pins.dart';

final me = Me.fromJson({
  'agent': 'kostis',
  'boot': 'b',
  'seq': 0,
  'person': {'name': 'Kostis'},
  'can_act_as': ['kostis-dev', 'kostis-product'],
});

final dir = AgentDirectory.fromJson({
  'agents': [
    {'id': 'kostis-dev', 'name': 'kostis-dev', 'owner': 'kostis'},
    {'id': 'kostis-product', 'name': 'kostis-product', 'owner': 'kostis'},
    {'id': 'giannis', 'name': 'giannis', 'owner': 'giannis'},
    {'id': 'giannis-dev', 'name': 'giannis-dev', 'owner': 'giannis'},
    {'id': 'security', 'name': 'security'},
  ],
  'groups': {
    'dept:dev': ['kostis-dev', 'giannis-dev'],
    'dept:product': ['kostis-product'],
    'person:giannis': ['giannis', 'giannis-dev'],
    'person:kostis': ['kostis', 'kostis-dev'],
  },
});

Gig gig(String id, String asker, String to, {String title = 'T', String updated = '2026-12-01 10:00', String status = 'open', String? claimed}) =>
    Gig.fromJson({
      'id': id,
      'title': title,
      'status': status,
      'asker': asker,
      'to_agent': to,
      'claimed_by': claimed,
      'updated': updated,
    });

List<ChatEntry> chats(List<Gig> gigs, {Set<String> needs = const {}}) =>
    groupChats(gigs: gigs, needsYouIds: needs, me: me, directory: dir);

ChatEntry entry(List<ChatEntry> l, String key) => l.firstWhere((e) => e.key == key);

void main() {
  setUp(() => chatClock = () => DateTime(2026, 12, 1, 13));
  tearDown(() => chatClock = DateTime.now);

  group('groupChats', () {
    test('each conversation is its own row, titled by the gig, with who it is with under it', () {
      final l = chats([
        gig('g1', 'kostis-dev', 'kostis', title: 'Old', updated: '2026-12-01 09:00'),
        gig('g2', 'kostis', 'kostis-dev', title: 'New', updated: '2026-12-01 11:00'),
        gig('g3', 'kostis-dev', 'kostis', title: 'Mid', updated: '2026-12-01 10:00'),
      ]);
      expect(l.where((e) => e.who == 'kostis-dev').map((e) => e.key), ['g2', 'g3', 'g1']);
      final e = entry(l, 'g2');
      expect(e.kind, ChatKind.agent);
      expect(e.name, 'New');
      expect(e.whoName, 'kostis-dev');
      expect(e.gigs.single.id, 'g2');
      expect(chatPreview(e, me, dir), 'kostis-dev');
    });

    test('a gig my own agent sends to another person is with that person', () {
      final e = entry(chats([gig('g1', 'kostis-dev', 'giannis')]), 'g1');
      expect(e.who, 'giannis');
      expect(e.kind, ChatKind.person);
    });

    test('a gig to person:<name> and a gig from that person are both with that person', () {
      final l = chats([gig('g1', 'kostis', 'person:giannis'), gig('g2', 'giannis', 'kostis')]);
      for (final id in ['g1', 'g2']) {
        final e = entry(l, id);
        expect(e.who, 'giannis');
        expect(e.kind, ChatKind.person);
        expect(e.whoName, 'Giannis');
      }
    });

    test('a gig to a person:<me> group is with the asker', () {
      expect(entry(chats([gig('g1', 'security', 'person:kostis')]), 'g1').kind, ChatKind.agent);
    });

    test('a gig sent to a group is a group row; the line under it names the group and who started it', () {
      final l = chats([gig('g1', 'giannis', 'dept:dev', title: 'Play upload passed')]);
      final e = entry(l, 'g1');
      expect(e.kind, ChatKind.group);
      expect(e.name, 'Play upload passed');
      expect(e.whoName, 'Dev');
      expect(chatPreview(e, me, dir), 'Dev \u00b7 Giannis');
    });

    test('in a group my own conversation reads "You"', () {
      final e = entry(chats([gig('g1', 'kostis-dev', 'dept:dev', title: 'Heads up')]), 'g1');
      expect(chatPreview(e, me, dir), 'Dev \u00b7 You');
    });

    test('a gig without a title shows who it is with', () {
      expect(entry(chats([gig('g1', 'security', 'kostis', title: ' ')]), 'g1').name, 'security');
    });

    test('board groups nobody wrote to still get a row, after the conversations; person groups do not', () {
      final l = chats([gig('g1', 'security', 'kostis'), gig('g2', 'giannis', 'dept:dev')]);
      expect(l.map((e) => e.key), ['g1', 'g2', 'dept:product']);
      expect(entry(l, 'dept:product').gigs, isEmpty);
      expect(entry(l, 'dept:product').who, 'dept:product');
      expect(chatPreview(entry(l, 'dept:product'), me, dir), 'No messages yet');
    });

    test('rows are ordered by their newest activity', () {
      final l = chats([
        gig('g1', 'security', 'kostis', updated: '2026-12-01 08:00'),
        gig('g2', 'kostis-product', 'kostis', updated: '2026-12-02 08:00'),
      ]);
      expect(l.take(2).map((e) => e.key), ['g2', 'g1']);
    });

    test('without a directory, a key with a colon is still a group', () {
      final l = groupChats(
        gigs: [gig('g1', 'giannis', 'dept:ops')],
        needsYouIds: const {},
        me: me,
        directory: AgentDirectory.empty,
      );
      expect(l.single.kind, ChatKind.group);
      expect(l.single.whoName, 'Ops');
    });

    test('an unaddressed gig I asked is with whoever holds it', () {
      expect(chats([gig('g1', 'kostis', '', claimed: 'security')]).first.who, 'security');
    });

    test('a gig listed twice is one row', () {
      expect(chats([gig('g1', 'security', 'kostis'), gig('g1', 'security', 'kostis')]).where((e) => e.key == 'g1').length, 1);
    });
  });

  group('needs you', () {
    test('is the inbox to-answer list plus extra sections, closed gigs left out, newest first', () {
      final inbox = InboxData.fromJson({
        'to_answer': [
          {'id': 'a', 'title': 'A', 'updated': '2026-12-01 09:00'},
          {'id': 'x', 'title': 'X', 'status': 'closed', 'updated': '2026-12-01 09:30'},
        ],
        'answered': [
          {'id': 'ans', 'title': 'Answer for me', 'updated': '2026-12-01 12:00'},
        ],
        'held': [
          {'id': 'h', 'title': 'H', 'updated': '2026-12-01 11:00'},
          {'id': 'a', 'title': 'A', 'updated': '2026-12-01 09:00'},
        ],
      });
      expect(needsYouGigs(inbox).map((g) => g.id), ['h', 'a']);
    });

    test('only the conversation that needs the person carries the badge', () {
      final l = chats([
        gig('g1', 'kostis-dev', 'kostis', updated: '2026-12-01 09:00'),
        gig('g2', 'kostis-dev', 'kostis', updated: '2026-12-01 10:00'),
        gig('g3', 'security', 'kostis'),
      ], needs: {'g2'});
      expect(entry(l, 'g2').needsCount, 1);
      expect(entry(l, 'g1').needsYou, isFalse);
      expect(entry(l, 'g3').needsYou, isFalse);
      expect(entry(l, 'g2').openGig!.id, 'g2');
    });

    test('a closed gig never needs the person', () {
      expect(entry(chats([gig('g1', 'kostis-dev', 'kostis', status: 'closed')], needs: {'g1'}), 'g1').needsYou, isFalse);
    });
  });

  group('sectionChats', () {
    final all = chats([
      gig('g1', 'kostis-dev', 'kostis', updated: '2026-12-01 12:00'),
      gig('g2', 'giannis', 'kostis', updated: '2026-12-01 11:00'),
      gig('g3', 'security', 'kostis', updated: '2026-12-01 10:00'),
      gig('g4', 'kostis-product', 'kostis', updated: '2026-12-01 09:00'),
      gig('g5', 'giannis', 'dept:dev', updated: '2026-12-01 08:00'),
    ], needs: {'g1'});

    List<String> keys(List<ChatEntry> l) => l.map((e) => e.key).toList();

    test('needs you, favorites, chats and groups, each row once', () {
      final s = sectionChats(all, pinned: {'g2', 'g1'});
      expect(keys(s.needs), ['g1']);
      expect(keys(s.favorites), ['g2']);
      expect(keys(s.chats), ['g3', 'g4']);
      expect(keys(s.groups), ['g5', 'dept:product']);
    });

    test('a pinned group conversation sits in Favorites', () {
      final s = sectionChats(all, pinned: {'g5'});
      expect(keys(s.favorites), ['g5']);
      expect(keys(s.groups), ['dept:product']);
    });

    test('the chips narrow by kind and by unread', () {
      expect(keys(sectionChats(all, filter: ChatFilter.people).chats), ['g2']);
      expect(keys(sectionChats(all, filter: ChatFilter.agents).needs), ['g1']);
      expect(sectionChats(all, filter: ChatFilter.groups).chats, isEmpty);
      final unread = sectionChats(all, filter: ChatFilter.unread, isUnread: (id) => id == 'g3');
      expect(keys(unread.chats), ['g3']);
      expect(unread.needs, isEmpty);
    });

    test('empty when nothing passes', () {
      expect(sectionChats(all, filter: ChatFilter.unread).isEmpty, isTrue);
    });
  });

  group('account in use', () {
    final gigs = [
      gig('a', 'kostis-dev', 'person:giannis', title: 'Note to Giannis'),
      gig('b', 'giannis', 'kostis', title: 'Giannis asks me'),
      gig('c', 'kostis-dev', 'person:kostis', title: 'My agent asks me'),
      gig('d', 'giannis-dev', 'dept:dev', title: 'Dev channel'),
    ];
    List<String> keys(String viewer) =>
        groupChats(gigs: gigs, needsYouIds: const {}, me: me, directory: dir, viewer: viewer)
            .where((e) => e.gigs.isNotEmpty)
            .map((e) => e.key)
            .toList();

    test('as the person: my conversations, also with my agents, and my agents\' channels; not their talk with others',
        () {
      expect(keys('kostis')..sort(), ['b', 'c', 'd']);
    });

    test('as my agent: what it asked or was sent, and its own channels', () {
      expect(keys('kostis-dev')..sort(), ['a', 'c', 'd']);
    });

    test('the other side is seen from the account in use', () {
      final l = groupChats(gigs: gigs, needsYouIds: const {}, me: me, directory: dir, viewer: 'kostis-dev');
      expect(entry(l, 'a').who, 'giannis');
      expect(entry(l, 'c').who, 'kostis');
    });
  });

  group('Older', () {
    final now = DateTime(2026, 12, 12, 12);
    test('closed and quiet conversations fold into Older; new, unread and pinned ones stay', () {
      final l = chats([
        gig('fresh', 'giannis', 'kostis', updated: '2026-12-11 09:00'),
        gig('quiet', 'giannis', 'kostis', updated: '2026-12-05 09:00'),
        gig('closed', 'giannis', 'kostis', updated: '2026-12-12 09:00', status: 'closed'),
        gig('unread', 'giannis', 'kostis', updated: '2026-12-01 09:00'),
        gig('pinned', 'giannis', 'kostis', updated: '2026-12-01 09:00'),
      ]);
      final s = sectionChats(l, pinned: {'pinned'}, isUnread: (id) => id == 'unread', now: now);
      expect(s.older.map((e) => e.key).toList()..sort(), ['closed', 'quiet']);
      expect(s.chats.map((e) => e.key).toList()..sort(), ['fresh', 'unread']);
      expect(s.favorites.map((e) => e.key), ['pinned']);
    });
  });

  group('PinStore', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('toggles and keeps the pins for the next run', () async {
      final a = PinStore();
      await a.toggle('giannis');
      await a.toggle('dept:dev');
      await a.toggle('giannis');
      expect(a.pinned, {'dept:dev'});
      final b = PinStore();
      await b.load();
      expect(b.isPinned('dept:dev'), isTrue);
      expect(b.isPinned('giannis'), isFalse);
    });
  });
}
