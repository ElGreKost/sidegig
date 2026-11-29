// Test doubles: a board API held in memory and a voice line that only records what it is told.

import 'package:sidegig_app/api.dart';
import 'package:sidegig_app/board.dart';
import 'package:sidegig_app/call/voice_call.dart';
import 'package:sidegig_app/models.dart';

/// One gig in memory. Writes append to the thread the way the server does.
class FakeApi extends ApiClient {
  FakeApi({required this.firstText, this.status = 'open'}) : super(device: true);

  final String firstText;
  String status;
  final List<String> writes = []; // "say:<text>" or "followup:<text>"
  final List<String?> actAsSeen = [];
  final List<String> extra = []; // thread messages added by writes
  bool failWrites = false;

  @override
  Future<GigThread> gigRead(String gigId) async {
    final msgs = <Map<String, dynamic>>[
      {'kind': 'message', 'author': 'kostis-dev', 'agent_id': 'kostis-dev', 'when': '2026-11-29 20:00', 'text': firstText},
      for (final t in extra)
        {'kind': 'answer', 'author': 'Kostis', 'agent_id': 'kostis', 'when': '2026-11-29 20:05', 'text': t},
    ];
    return GigThread.fromJson({
      'meta': {'id': gigId, 'title': 'Launch details', 'status': status, 'asker': 'kostis-dev', 'to_agent': 'kostis'},
      'messages': msgs,
      'open': status != 'closed',
      'answers': extra.length,
    });
  }

  @override
  Future<void> gigSay(String gigId, String text, {String? actAs}) async {
    if (failWrites) throw ApiException('The server said no.');
    writes.add('say:$text');
    actAsSeen.add(actAs);
    extra.add(text);
  }

  @override
  Future<void> gigFollowup(String gigId, String text, {String? actAs}) async {
    if (failWrites) throw ApiException('The server said no.');
    writes.add('followup:$text');
    actAsSeen.add(actAs);
    extra.add(text);
  }

  @override
  Future<List<Gig>> gigList({String? status, int limit = 200}) async => [];

  @override
  Future<InboxData> inbox() async => InboxData.empty;

  @override
  Future<AgentDirectory> agentList() async => AgentDirectory.empty;
}

Board fakeBoard(FakeApi api) => Board(
      api: api,
      me: Me.fromJson({
        'agent': 'kostis',
        'boot': 'b',
        'seq': 0,
        'person': {'name': 'Kostis'},
        'can_act_as': ['kostis-dev'],
      }),
    );

class FakeSession implements VoiceSession {
  FakeSession(this.tools, this.events);

  final VoiceTools tools;
  final VoiceEvents events;
  Map<String, String>? variables;
  final List<String> updates = [];
  bool started = false;
  bool ended = false;
  bool? muted;
  Object? failStart;

  @override
  Future<void> start(Map<String, String> dynamicVariables) async {
    if (failStart != null) throw failStart!;
    variables = dynamicVariables;
    started = true;
  }

  @override
  Future<void> end() async {
    ended = true;
    events.onDisconnect();
  }

  @override
  void contextualUpdate(String text) => updates.add(text);

  @override
  Future<void> setMuted(bool m) async => muted = m;
}

/// Hands out [FakeSession]s and remembers the last one.
class FakeVoice {
  FakeSession? last;
  Object? failStart;

  VoiceSession call(VoiceTools tools, VoiceEvents events) {
    final s = FakeSession(tools, events)..failStart = failStart;
    last = s;
    return s;
  }
}
