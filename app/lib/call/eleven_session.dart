// The voice line: the official ElevenLabs agents SDK (package elevenlabs_agents, WebRTC through
// LiveKit, works in the browser). The agent id is not a secret and holds no key: the SDK fetches a
// one-call token for the public agent itself.
//
// The questions go in as dynamic variables (agenda_title, agenda) in the conversation start message,
// which needs no override switched on, and as a contextual update the agent's prompt knows about
// (call.py client-tools). The client tools are registered here: show_question and record_answer for
// question cards, show_table and ask_claude for every call.

import 'package:elevenlabs_agents/elevenlabs_agents.dart';

import '../questions.dart' show agendaNote, greeting;
import 'md_parts.dart' show partsFrom;
import 'voice_call.dart';

/// The agent to call, from the build (`--dart-define=SIDEGIG_VOICE_AGENT=<id>`, set by
/// build_app.sh from the voice-calls agent.json). Empty means this build has no voice.
const String voiceAgentId = String.fromEnvironment('SIDEGIG_VOICE_AGENT');

/// Whether this build can call. Tests may switch it.
bool voiceEnabled = voiceAgentId.isNotEmpty;

/// Whether the call screen offers a voice speed (`--dart-define=SIDEGIG_VOICE_SPEED=true`). Only for an
/// agent that allows the speed override and a voice model that supports speed: the platform fails a
/// call that overrides a field the agent does not allow. Tests may switch it.
bool voiceSpeedEnabled = const bool.fromEnvironment('SIDEGIG_VOICE_SPEED');

/// The voice speed as a call-start override. The SDK's [TtsOverrides] has no speed field.
class _SpeedOverride extends TtsOverrides {
  _SpeedOverride(this.speed);

  final double speed;

  @override
  Map<String, dynamic> toJson() => {...super.toJson(), 'speed': speed};
}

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

/// A tool that takes a while (ask_claude): its answer is the result the agent reads.
class _AskTool implements ClientTool {
  _AskTool(this._ask);

  final Future<String> Function(String question)? _ask;

  @override
  Future<ClientToolResult?> execute(Map<String, dynamic> parameters) async {
    final ask = _ask;
    if (ask == null) return ClientToolResult.failure('quick questions are not set up in this app');
    try {
      return ClientToolResult.success(await ask(_param(parameters, 'question')));
    } on StateError catch (e) {
      return ClientToolResult.failure(e.message);
    } catch (e) {
      return ClientToolResult.failure('no answer: ${e.toString().replaceFirst('Exception: ', '')}');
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
        'show': _Tool((p) => tools.showParts(partsFrom(p))),
        'show_table': _Tool((p) => tools.showTable(_param(p, 'title'), _param(p, 'markdown'))),
        'ask_claude': _AskTool(tools.ask),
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
        onAgentResponseCorrection: (c) {
          final e = c['agent_response_correction_event'];
          final text = e is Map ? e['corrected_agent_response'] : null;
          if (text is String && text.trim().isNotEmpty) events.onAgentCorrection?.call(text);
        },
        onDisconnect: (d) => events.onDisconnect(d.code == null ? d.reason : '${d.reason} (code ${d.code})'),
        onError: (message, [context]) => events.onError('The line had a problem. $message'),
      ),
    );
  }

  final String agentId;
  late final ConversationClient _client;

  @override
  Future<void> start(Map<String, String> dynamicVariables, {double speed = 1.0}) async {
    // The questions go in as dynamic variables (no override needed) and as a note the prompt knows
    // about: the agent's prompt does not name the variables, because the platform fails a call that
    // names a variable it was not given, and the older talk page link gives none.
    // The first message is overridden: the greeting names this gig's title, so it does not depend on
    // what an earlier session left in the agent. The voice speed only when it is not the normal one
    // and the build allows it (the agent must allow the tts speed override).
    final fast = voiceSpeedEnabled && (speed - 1.0).abs() > 0.01;
    // Only the variables the agent declares go to the platform; who is calling and their clock reach
    // the agent in the note below.
    await _client.startSession(
      agentId: agentId,
      dynamicVariables: {
        for (final k in const ['agenda_title', 'agenda'])
          if (dynamicVariables[k] != null) k: dynamicVariables[k],
      },
      overrides: ConversationOverrides(
        agent: AgentOverrides(
          firstMessage: greeting(
            dynamicVariables['agenda_title'] ?? '',
            caller: dynamicVariables['caller_name'] ?? '',
            open: (dynamicVariables['agenda'] ?? '').trim().isEmpty,
          ),
        ),
        tts: fast ? _SpeedOverride(speed.clamp(0.7, 1.2).toDouble()) : null,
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
