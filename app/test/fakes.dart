// Test doubles: a board API held in memory and a voice line that only records what it is told.

import 'package:sidegig_app/api.dart';
import 'package:sidegig_app/board.dart';
import 'package:sidegig_app/call/audio_output.dart';
import 'package:sidegig_app/call/voice_call.dart';
import 'package:sidegig_app/models.dart';
import 'package:sidegig_app/notify/push.dart';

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

  // Notifications: what the server would hold.
  bool pushServerOn = true;
  final List<String> pushEndpoints = [];

  @override
  Future<PushInfo> pushInfo() async => PushInfo(enabled: pushServerOn, key: 'server-key', devices: pushEndpoints.length);

  @override
  Future<int> pushSubscribe(PushSubscription sub) async {
    if (!pushEndpoints.contains(sub.endpoint)) pushEndpoints.add(sub.endpoint);
    return pushEndpoints.length;
  }

  @override
  Future<void> pushUnsubscribe(String endpoint) async => pushEndpoints.remove(endpoint);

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
  double? speed;
  final List<String> updates = [];
  bool started = false;
  bool ended = false;
  bool? muted;
  Object? failStart;

  @override
  Future<void> start(Map<String, String> dynamicVariables, {double speed = 1.0}) async {
    if (failStart != null) throw failStart!;
    variables = dynamicVariables;
    this.speed = speed;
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

/// The browser's audio, by hand: set [state] to make the voice blocked, read what was asked of it.
class FakeAudio implements CallAudio {
  AgentAudio state = AgentAudio.playing;

  /// What the browser does with the next play(): true once a tap has unlocked it.
  bool allowPlay = false;
  final List<String> calls = [];
  double mic = 0;
  double agent = 0;
  AudioRoutes routesNow = const AudioRoutes();
  String? chosen;

  @override
  void unlock() => calls.add('unlock');

  @override
  Future<void> startMeters() async => calls.add('meters');

  @override
  void stopMeters() => calls.add('stop');

  @override
  AgentAudio agentAudio() => state;

  @override
  Future<AgentAudio> playAgentAudio() async {
    calls.add('play');
    if (allowPlay) state = AgentAudio.playing;
    return state;
  }

  @override
  Future<AudioRoutes> routes() async => routesNow;

  @override
  Future<void> selectRoute(String id) async => chosen = id;

  @override
  void applyOutput() {}

  @override
  double micLevel() => mic;

  @override
  double agentLevel() => agent;

  /// The working sound: true while it plays.
  bool workingSound = false;

  @override
  void working(bool on) {
    calls.add(on ? 'working' : 'quiet');
    workingSound = on;
  }
}

/// A browser's notifications by hand: [now] is what it reports, [grant] what the person answers.
class FakePushBrowser implements PushBrowser {
  FakePushBrowser([this.now = PushState.off]);

  PushState now;
  bool grant = true;
  String? keySeen;
  void Function(String gigId)? onGig;

  static const sub = PushSubscription(endpoint: 'https://push.example/device-1', p256dh: 'p', auth: 'a', label: 'Test browser');

  @override
  Future<PushState> state() async => now;

  @override
  Future<PushAnswer> enable(String serverKey) async {
    keySeen = serverKey;
    now = grant ? PushState.on : PushState.blocked;
    return PushAnswer(now, subscription: grant ? sub : null);
  }

  @override
  Future<PushAnswer> current() async => PushAnswer(now, subscription: now == PushState.on ? sub : null);

  @override
  Future<String> disable() async {
    final had = now == PushState.on;
    now = PushState.off;
    return had ? sub.endpoint : '';
  }

  @override
  void listen(void Function(String gigId) onGig) => this.onGig = onGig;
}
