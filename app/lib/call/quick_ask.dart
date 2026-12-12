// ask_claude: a quick question from a call to a small, fast agent on the machine where the sessions
// run. It can read the code, the skills and the board of who is working on what, which the voice agent
// cannot. The question travels as a gig, like everything else on the board: posted from the signed-in
// person to [askTarget], and the call waits for the first answer in its thread.

import 'dart:async';

import '../api.dart';
import '../board.dart';

/// The agent that answers quick questions (`--dart-define=SIDEGIG_ASK_TO=<agent id>`). Empty: this
/// build has none, and ask_claude tells the voice agent so.
const String askTarget = String.fromEnvironment('SIDEGIG_ASK_TO');

const askTitle = 'Quick question from a call';

/// Posts [question] to [to] and returns the first answer in its thread. Gives up after [tries] reads,
/// [every] apart (75 seconds by default: the voice agent waits 90 for a tool).
Future<String> askOnBoard(
  Board board,
  String question, {
  String to = askTarget,
  Duration every = const Duration(milliseconds: 1500),
  int tries = 50,
}) async {
  if (to.isEmpty) throw StateError('quick questions are not set up in this app');
  final String id;
  try {
    id = await board.api.gigPost(title: askTitle, text: question, toAgent: to);
  } on ApiException catch (e) {
    throw StateError('the question could not be sent: ${e.message}');
  }
  board.touch(id);
  for (var i = 0; i < tries; i++) {
    await Future<void>.delayed(every);
    try {
      final t = await board.api.gigRead(id);
      for (final m in t.messages.reversed) {
        if (m.isAnswer && m.text.trim().isNotEmpty) return m.text.trim();
      }
    } on ApiException {
      // A missed read: try again on the next turn.
    }
  }
  throw StateError('no answer yet; it will be in the conversation "$askTitle" when it comes');
}
