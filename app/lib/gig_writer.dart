// Who may write into a gig, and how a line gets there. The thread composer and the answer cards
// both use this, so a tap on a card is a message like any other: a follow-up when the speaker asked
// the gig, a reply when the speaker is the one it was sent to.

import 'api.dart';
import 'board.dart';
import 'models.dart';

enum WriteMode { asker, answerer, none }

WriteMode writeModeFor(Board board, GigThread t, String who) {
  final meta = t.meta;
  if (who == meta.asker) return WriteMode.asker;
  if (who == meta.toAgent ||
      who == t.lastAnswerer ||
      who == meta.claimedBy ||
      board.membersOf(meta.toAgent).contains(who)) {
    return WriteMode.answerer;
  }
  return WriteMode.none;
}

/// The person themselves when they may write here, else the first of their agents that may.
String defaultSpeaker(Board board, GigThread t) {
  final me = board.me;
  if (writeModeFor(board, t, me.agent) != WriteMode.none) return me.agent;
  for (final id in me.canActAs) {
    if (writeModeFor(board, t, id) != WriteMode.none) return id;
  }
  return me.agent;
}

/// Writes [text] into the gig as [speaker]. Throws [ApiException] when the server refuses.
Future<void> writeLine(Board board, GigThread t, String text, {required String speaker}) async {
  final mode = writeModeFor(board, t, speaker);
  if (mode == WriteMode.none) {
    throw ApiException('You cannot write in this conversation.', hint: 'Only the people in this conversation can write here.');
  }
  final actAs = speaker == board.me.agent ? null : speaker;
  final id = t.meta.id;
  if (mode == WriteMode.asker) {
    await board.api.gigFollowup(id, text, actAs: actAs);
  } else {
    await board.api.gigSay(id, text, actAs: actAs);
  }
  board.touch(id);
}
