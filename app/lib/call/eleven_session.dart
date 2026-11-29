// The voice line: the official ElevenLabs agents SDK (package elevenlabs_agents, WebRTC through
// LiveKit, works in the browser). The agent id is not a secret and holds no key: the SDK fetches a
// one-call token for the public agent itself.
//
// The questions go in as dynamic variables (agenda_title, agenda) in the conversation start message,
// which needs no override switched on, and as a contextual update the agent's prompt knows about
// (call.py client-tools). The two client tools are registered here.

import 'package:elevenlabs_agents/elevenlabs_agents.dart';

import '../questions.dart' show agendaNote, greeting;
import 'voice_call.dart';

/// The agent to call, from the build (`--dart-define=SIDEGIG_VOICE_AGENT=<id>`, set by
/// build_app.sh from the voice-calls agent.json). Empty means this build has no voice.
const String voiceAgentId = String.fromEnvironment('SIDEGIG_VOICE_AGENT');

/// Whether this build can call. Tests may switch it.
bool voiceEnabled = voiceAgentId.isNotEmpty;

class _Tool implements ClientTool {
  _Tool(this._run);

  final String? Function(Map<String, dynamic> p) _run;

  @override
  Future<ClientToolResult?> execute(Map<String, dynamic> parameters) async {
    try {
      final problem = _run(parameters);
      return problem == null ? ClientToolResult.success('ok') : ClientToolResult.failure(problem);
    } catch (_) {
      return ClientToolResult.failure('the app could not use that');
    }
  }
}

String _param(Map<String, dynamic> p, String key) => (p[key] ?? '').toString();

class ElevenSession implements VoiceSession {
  ElevenSession({required this.agentId, required VoiceTools tools, required VoiceEvents events}) {
    _client = ConversationClient(
      clientTools: {
        'show_question': _Tool((p) => tools.showQuestion(_param(p, 'id'))),
        'record_answer': _Tool((p) => tools.recordAnswer(_param(p, 'id'), _param(p, 'answer'))),
      },
      callbacks: ConversationCallbacks(
        onModeChange: ({required mode}) => events.onSpeaking(mode == ConversationMode.speaking),
        onVadScore: ({required vadScore}) => events.onVad?.call(vadScore),
        // Captions: the final lines of both sides, and the live transcripts when the platform sends them.
        onMessage: ({required message, required source}) =>
            source == Role.ai ? events.onAgentText?.call(message, true) : events.onUserText?.call(message, true),
        onTentativeAgentResponse: ({required response}) => events.onAgentText?.call(response, false),
        onTentativeUserTranscript: ({required transcript, required eventId}) => events.onUserText?.call(transcript, false),
        onUserTranscript: ({required transcript, required eventId}) => events.onUserText?.call(transcript, true),
        onDisconnect: (d) => events.onDisconnect(d.code == null ? d.reason : '${d.reason} (code ${d.code})'),
        onError: (message, [context]) => events.onError('The line had a problem. $message'),
      ),
    );
  }

  final String agentId;
  late final ConversationClient _client;

  @override
  Future<void> start(Map<String, String> dynamicVariables) async {
    // The questions go in as dynamic variables (no override needed) and as a note the prompt knows
    // about: the agent's prompt does not name the variables, because the platform fails a call that
    // names a variable it was not given, and the older talk page link gives none.
    // Only the first message is overridden (the agent allows nothing else): the greeting names this
    // gig's title, so it does not depend on what an earlier session left in the agent.
    await _client.startSession(
      agentId: agentId,
      dynamicVariables: Map<String, dynamic>.from(dynamicVariables),
      overrides: ConversationOverrides(
        agent: AgentOverrides(firstMessage: greeting(dynamicVariables['agenda_title'] ?? '')),
      ),
    );
    _client.sendContextualUpdate(agendaNote(dynamicVariables));
  }

  @override
  Future<void> end() async {
    if (_closed) return;
    _closed = true;
    await _client.endSession();
    _client.dispose();
  }

  bool _closed = false;

  @override
  void contextualUpdate(String text) => _client.sendContextualUpdate(text);

  @override
  Future<void> setMuted(bool muted) => _client.setMicMuted(muted);
}

/// The real session factory for [VoiceCallController].
VoiceSession elevenSession(VoiceTools tools, VoiceEvents events) {
  if (voiceAgentId.isEmpty) throw StateError('no voice line in this build');
  return ElevenSession(agentId: voiceAgentId, tools: tools, events: events);
}
