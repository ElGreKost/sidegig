// The chat list rules: grouping by counterpart, what needs the person, the four sections, pins.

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
  group('groupChats', () {
    test('several gigs with one agent are one row, newest first, whoever asked', () {
      final l = chats([
        gig('g1', 'kostis-dev', 'kostis', updated: '2026-12-01 09:00'),
        gig('g2', 'kostis', 'kostis-dev', updated: '2026-12-01 11:00'),
        gig('g3', 'kostis-dev', 'kostis', updated: '2026-12-01 10:00'),
      ]);
      expect(l.where((e) => e.key == 'kostis-dev').length, 1);
      final e = entry(l, 'kostis-dev');
      expect(e.kind, ChatKind.agent);
      expect(e.gigs.map((g) => g.id), ['g2', 'g3', 'g1']);
      expect(e.latest!.id, 'g2');
    });

    test('a gig my own agent sends to another person is with that person', () {
      final l = chats([gig('g1', 'kostis-dev', 'giannis')]);
      expect(l.map((e) => e.key), contains('giannis'));
      expect(entry(l, 'giannis').kind, ChatKind.person);
      expect(l.map((e) => e.key), isNot(contains('kostis-dev')));
    });

    test('a gig to person:<name> and a gig from that person share one person row', () {
      final l = chats([gig('g1', 'kostis', 'person:giannis'), gig('g2', 'giannis', 'kostis')]);
      final e = entry(l, 'giannis');
      expect(e.kind, ChatKind.person);
      expect(e.name, 'Giannis');
      expect(e.gigs.length, 2);
    });

    test('a gig to a person:<me> group is with the asker', () {
      final l = chats([gig('g1', 'security', 'person:kostis')]);
      expect(entry(l, 'security').kind, ChatKind.agent);
    });

    test('a gig sent to a group is a group row, labelled without the prefix', () {
      final l = chats([gig('g1', 'giannis', 'dept:dev', title: 'Play upload passed')]);
      final e = entry(l, 'dept:dev');
      expect(e.kind, ChatKind.group);
      expect(e.name, 'Dev');
      expect(chatPreview(e, me, dir), 'Giannis: Play upload passed');
    });

    test('in a group my own post reads "You: "', () {
      final e = entry(chats([gig('g1', 'kostis-dev', 'dept:dev', title: 'Heads up')]), 'dept:dev');
      expect(chatPreview(e, me, dir), 'You: Heads up');
    });

    test('board groups without gigs still get a row, after the active ones; person groups do not', () {
      final l = chats([gig('g1', 'security', 'kostis')]);
      expect(l.map((e) => e.key), ['security', 'dept:dev', 'dept:product']);
      expect(entry(l, 'dept:product').gigs, isEmpty);
      expect(chatPreview(entry(l, 'dept:product'), me, dir), 'No messages yet');
    });

    test('rows are ordered by their newest activity', () {
      final l = chats([
        gig('g1', 'security', 'kostis', updated: '2026-12-01 08:00'),
        gig('g2', 'kostis-product', 'kostis', updated: '2026-12-02 08:00'),
      ]);
      expect(l.take(2).map((e) => e.key), ['kostis-product', 'security']);
    });

    test('without a directory, a key with a colon is still a group', () {
      final l = groupChats(
        gigs: [gig('g1', 'giannis', 'dept:ops')],
        needsYouIds: const {},
        me: me,
        directory: AgentDirectory.empty,
      );
      expect(l.single.kind, ChatKind.group);
      expect(l.single.name, 'Ops');
    });

    test('an unaddressed gig I asked is with whoever holds it', () {
      final l = chats([gig('g1', 'kostis', '', claimed: 'security')]);
      expect(l.first.key, 'security');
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

    test('a row counts only its own gigs that need the person and opens the newest of them', () {
      final l = chats([
        gig('g1', 'kostis-dev', 'kostis', updated: '2026-12-01 09:00'),
        gig('g2', 'kostis-dev', 'kostis', updated: '2026-12-01 10:00'),
        gig('g3', 'kostis-dev', 'kostis', updated: '2026-12-01 11:00'),
        gig('g4', 'security', 'kostis'),
      ], needs: {'g1', 'g2'});
      final e = entry(l, 'kostis-dev');
      expect(e.needsCount, 2);
      expect(e.openGig!.id, 'g2');
      expect(e.latest!.id, 'g3');
      expect(entry(l, 'security').needsYou, isFalse);
      expect(entry(l, 'security').openGig!.id, 'g4');
    });

    test('a closed gig never needs the person', () {
      final l = chats([gig('g1', 'kostis-dev', 'kostis', status: 'closed')], needs: {'g1'});
      expect(entry(l, 'kostis-dev').needsYou, isFalse);
    });

    test('the session shows by its name and the gig title is the preview', () {
      final l = chats([gig('g1', 'kostis-dev', 'kostis', title: 'PR 1230 is ready, merge or wait?')], needs: {'g1'});
      final e = entry(l, 'kostis-dev');
      expect(e.name, 'kostis-dev');
      expect(chatPreview(e, me, dir), 'PR 1230 is ready, merge or wait?');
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
      final s = sectionChats(all, pinned: {'giannis', 'kostis-dev'});
      expect(keys(s.needs), ['kostis-dev']);
      expect(keys(s.favorites), ['giannis']);
      expect(keys(s.chats), ['security', 'kostis-product']);
      expect(keys(s.groups), ['dept:dev', 'dept:product']);
    });

    test('a pinned group sits in Favorites', () {
      final s = sectionChats(all, pinned: {'dept:dev'});
      expect(keys(s.favorites), ['dept:dev']);
      expect(keys(s.groups), ['dept:product']);
    });

    test('the chips narrow by kind and by unread', () {
      expect(keys(sectionChats(all, filter: ChatFilter.people).chats), ['giannis']);
      expect(keys(sectionChats(all, filter: ChatFilter.agents).needs), ['kostis-dev']);
      expect(sectionChats(all, filter: ChatFilter.groups).chats, isEmpty);
      final unread = sectionChats(all, filter: ChatFilter.unread, isUnread: (id) => id == 'g3');
      expect(keys(unread.chats), ['security']);
      expect(unread.needs, isEmpty);
    });

    test('empty when nothing passes', () {
      expect(sectionChats(all, filter: ChatFilter.unread).isEmpty, isTrue);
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
