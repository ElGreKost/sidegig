// Board state for one signed-in session.
//
// Holds the gig list, the inbox and the agent directory, and keeps them fresh
// with a long-poll loop on `/v1/events`. Screens listen to it and read
// [revisionOf] to know when an open thread should reload.

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'models.dart';

enum LiveState { connecting, live, retrying }

class Board extends ChangeNotifier {
  Board({required this.api, required Me me})
      : _me = me,
        _boot = me.boot,
        _next = me.seq;

  final ApiClient api;

  Me _me;
  Me get me => _me;

  List<Gig> gigs = const [];
  InboxData inbox = InboxData.empty;
  AgentDirectory directory = AgentDirectory.empty;

  bool loadingLists = true;
  String? listError;
  LiveState live = LiveState.connecting;

  String _boot;
  int _next;
  bool _running = false;
  bool _disposed = false;
  Timer? _clock;

  /// Bumped for every event that touches a gig; [_epoch] bumps for all.
  final Map<String, int> _revisions = {};
  int _epoch = 0;

  int revisionOf(String gigId) => _epoch + (_revisions[gigId] ?? 0);

  /// The change count of each gig when the person last had it open. A gig that changed since then is
  /// unread. Kept in memory: after a reload nothing is unread until the next change arrives.
  final Map<String, int> _seen = {};

  bool isUnread(String gigId) => (_revisions[gigId] ?? 0) > (_seen[gigId] ?? 0);

  /// Each gig's `updated` when the person last had it open, kept in this browser so a reload
  /// remembers it. A conversation that needs the person carries its count only while it has something
  /// they have not opened (Kostis, 12 Dec 2026: "opening a chat should mark it read").
  static const _readKey = 'sidegig.read';
  static const _readMax = 500;
  final Map<String, String> _read = {};

  /// Whether the person opened [g] since it last changed.
  bool openedSinceChange(Gig g) => g.updated.isNotEmpty && _read[g.id] == g.updated;

  Gig? _gigById(String id) {
    for (final list in [gigs, inbox.toAnswer, inbox.answered]) {
      for (final g in list) {
        if (g.id == id) return g;
      }
    }
    return null;
  }

  /// Called while a thread is on screen. Notifies only when the gig was unread or not opened yet.
  void markSeen(String gigId) {
    final rev = _revisions[gigId] ?? 0;
    final g = _gigById(gigId);
    final opened = g != null && g.updated.isNotEmpty && _read[gigId] != g.updated;
    if ((_seen[gigId] ?? 0) == rev && !opened) return;
    _seen[gigId] = rev;
    if (opened) {
      _read.remove(gigId); // re-added last, so the oldest go first when the map is full
      _read[gigId] = g.updated;
      while (_read.length > _readMax) {
        _read.remove(_read.keys.first);
      }
      _saveRead();
    }
    _notify();
  }

  Future<void> _saveRead() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_readKey, jsonEncode(_read));
    } catch (_) {
      // Kept for this run only.
    }
  }

  // ------------------------------------------------------------- account in use

  static const _viewAsKey = 'sidegig.view_as';
  String? _viewAs;

  /// The account the app is in: the person by default, or one of the agents they may act as. The
  /// lists show only that account's conversations and it is the one that writes (Kostis, 12 Dec
  /// 2026: "according to which account I'm in, see the according messages").
  String get viewAs {
    final v = _viewAs;
    return v != null && me.canActAs.contains(v) ? v : me.agent;
  }

  /// Reads the account and what was opened, saved in this browser. Without storage the app stays
  /// on the person and nothing counts as opened.
  Future<void> loadViewAs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final read = prefs.getString(_readKey);
      if (read != null) {
        final m = jsonDecode(read);
        if (m is Map) {
          for (final e in m.entries) {
            if (e.value is String) _read[e.key.toString()] = e.value as String;
          }
        }
      }
      final saved = prefs.getString(_viewAsKey);
      if (saved != null && saved != _viewAs) {
        _viewAs = saved;
        _notify();
      } else if (read != null) {
        _notify();
      }
    } catch (_) {
      // No storage here.
    }
  }

  Future<void> setViewAs(String id) async {
    if (!me.canActAs.contains(id) || id == viewAs) return;
    _viewAs = id;
    _epoch++;
    _notify();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_viewAsKey, id);
    } catch (_) {
      // Kept for this run only.
    }
  }

  /// Every agent id and group key a new conversation can be sent to.
  List<String> get recipients {
    final ids = <String>[for (final a in directory.agents) a.id];
    for (final g in directory.groups.keys) {
      if (!ids.contains(g)) ids.add(g);
    }
    return ids;
  }

  /// Agent ids that belong to group [key] (empty for a plain agent id).
  List<String> membersOf(String key) => directory.groups[key] ?? const [];

  Agent? agent(String id) {
    for (final a in directory.agents) {
      if (a.id == id) return a;
    }
    return null;
  }

  // ---------------------------------------------------------------- loading

  /// Loads the lists and starts the live loop. [me] was just fetched, so it
  /// is not fetched again here.
  void start() {
    _running = true;
    // Repaint once a minute so relative times ("5 min ago") stay true.
    _clock = Timer.periodic(const Duration(minutes: 1), (_) => _notify());
    unawaited(refreshLists());
    unawaited(refreshAgents());
    unawaited(_loop());
  }

  /// Reloads everything, including who the person is.
  Future<void> refreshAll() async {
    try {
      final me = await api.me();
      if (_disposed) return;
      _me = me;
    } catch (_) {
      // Keep the previous identity; the lists below report their own errors.
    }
    await Future.wait([refreshLists(), refreshAgents()]);
  }

  Future<void> refreshLists() async {
    try {
      final results = await Future.wait([api.gigList(limit: 200), api.inbox()]);
      if (_disposed) return;
      final list = results[0] as List<Gig>;
      list.sort(Gig.byNewest);
      gigs = list;
      inbox = results[1] as InboxData;
      listError = null;
    } catch (e) {
      listError = e is ApiException ? e.message : 'Could not load the board.';
    } finally {
      loadingLists = false;
      _notify();
    }
  }

  Future<void> refreshAgents() async {
    try {
      final dir = await api.agentList();
      if (_disposed) return;
      directory = dir;
      _notify();
    } catch (_) {
      // The agents screen shows whatever was loaded last.
    }
  }

  // ------------------------------------------------------------- live feed

  Future<void> _loop() async {
    var backoff = 2;
    var first = true;
    while (_running && !_disposed) {
      try {
        final batch = await api.events(after: _next, boot: _boot, wait: first ? 0 : 25);
        first = false;
        if (!_running || _disposed) return;
        backoff = 2;
        _setLive(LiveState.live);

        final bootChanged = batch.boot.isNotEmpty && _boot.isNotEmpty && batch.boot != _boot;
        if (batch.boot.isNotEmpty) _boot = batch.boot;
        if (batch.next != null) {
          _next = batch.next!;
        } else if (batch.events.isNotEmpty) {
          _next = batch.events.map((e) => e.seq).reduce(math.max);
        }

        if (batch.gap || bootChanged) {
          _epoch++;
          await refreshAll();
        } else if (batch.events.isNotEmpty) {
          for (final e in batch.events) {
            final id = e.gigId;
            if (id != null) _revisions[id] = (_revisions[id] ?? 0) + 1;
          }
          await refreshLists();
          if (batch.events.any((e) => e.type.startsWith('agent'))) await refreshAgents();
        }
      } catch (_) {
        if (!_running || _disposed) return;
        _setLive(LiveState.retrying);
        await Future<void>.delayed(Duration(seconds: backoff));
        backoff = math.min(backoff * 2, 30);
      }
    }
  }

  void _setLive(LiveState s) {
    if (live == s) return;
    live = s;
    _notify();
  }

  /// Marks a gig as changed by this client (after a send), so open threads
  /// reload without waiting for the event feed.
  void touch(String gigId) {
    _revisions[gigId] = (_revisions[gigId] ?? 0) + 1;
    unawaited(refreshLists());
  }

  void stop() {
    _running = false;
    _clock?.cancel();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _running = false;
    _disposed = true;
    _clock?.cancel();
    api.close();
    super.dispose();
  }
}
