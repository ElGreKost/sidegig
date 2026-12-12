// What the call needs from the browser's audio: let the agent's voice play, say whether it does, and
// read how loud each side is for the wave. The web build has the real thing (platform_web.dart); tests
// and phone builds get [NoCallAudio].
//
// Why this exists (elevenlabs_agents 0.6.1 on livekit_client 2.14.0, web): the agent's voice is a WebRTC
// track that livekit_client plays in a hidden <audio autoplay> element. When the browser refuses
// play() (autoplay policy) the SDK only learns of it as a track event; its own recovery
// (Room.startAudio) runs with no tap behind it and fails the same way, so the call goes on in silence.
// Here the page unlocks audio inside the tap that starts the call, checks the elements, and shows a
// "Tap to hear Claude" button when one is still paused.

enum AgentAudio {
  /// No audio element yet: the agent's voice has not arrived.
  none,
  playing,

  /// An element exists but the browser holds it paused.
  blocked,
}

/// One place the sound can go (loudspeaker, earpiece, a Bluetooth device).
class AudioRoute {
  const AudioRoute(this.id, this.label);

  final String id;
  final String label;
}

/// What the person can choose from right now. When [canChoose] is false, [note] says why in plain words.
class AudioRoutes {
  const AudioRoutes({this.canChoose = false, this.routes = const [], this.selectedId, this.note = ''});

  final bool canChoose;
  final List<AudioRoute> routes;
  final String? selectedId;
  final String note;
}

abstract class CallAudio {
  /// Call synchronously inside the tap that starts the call: wakes the browser's audio.
  void unlock();

  /// Starts reading levels (asks nothing new: the microphone is already allowed by then).
  Future<void> startMeters();

  void stopMeters();

  AgentAudio agentAudio();

  /// Plays the agent's audio elements. Call it from a tap. Returns the state afterwards.
  Future<AgentAudio> playAgentAudio();

  /// Where the sound can go, and what is chosen. Only routes that really work are listed.
  Future<AudioRoutes> routes();

  Future<void> selectRoute(String id);

  /// Re-applies the chosen route to audio elements that arrived after the choice (web).
  void applyOutput();

  /// 0 to 1, how loud the person is (their microphone).
  double micLevel();

  /// 0 to 1, how loud the agent is (its voice track), or 0 when it cannot be read.
  double agentLevel();

  /// A soft, quiet pulse while Claude works on something and is not talking ([on] false stops it).
  void working(bool on);
}

class NoCallAudio implements CallAudio {
  @override
  void unlock() {}

  @override
  Future<void> startMeters() async {}

  @override
  void stopMeters() {}

  @override
  AgentAudio agentAudio() => AgentAudio.playing;

  @override
  Future<AgentAudio> playAgentAudio() async => AgentAudio.playing;

  @override
  Future<AudioRoutes> routes() async => const AudioRoutes();

  @override
  Future<void> selectRoute(String id) async {}

  @override
  void applyOutput() {}

  @override
  double micLevel() => 0;

  @override
  double agentLevel() => 0;

  @override
  void working(bool on) {}
}
