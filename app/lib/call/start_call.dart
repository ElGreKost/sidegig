// "Call Claude": the button that starts a voice call with no questions gig behind it.
//
// A call needs a gig to live in (the transcript goes into its thread and the session watching the
// agent wakes on it), so pressing the button posts one, from the signed-in person, and opens the call
// screen for it. The post is the same board call the New conversation form makes.

import 'dart:async';

import 'package:flutter/material.dart';

import '../api.dart';
import '../board.dart';
import '../widgets.dart';
import 'audio_output.dart';
import 'call_page.dart';
import 'eleven_session.dart';
import 'voice_call.dart';

/// Who the call gig is sent to: the agent that listens for it. A build can name another one with
/// `--dart-define=SIDEGIG_CALL_TO=<agent id>`.
const String callTarget = String.fromEnvironment('SIDEGIG_CALL_TO', defaultValue: 'kostis-dev');

const String callLabel = 'Call Claude';
const String callIntro = 'Voice call started from SideGig';

/// "Call with Claude, 18:54", in the device's local time.
String callTitle(DateTime now) {
  String two(int n) => n.toString().padLeft(2, '0');
  return 'Call with Claude, ${two(now.hour)}:${two(now.minute)}';
}

/// Posts the gig the call lives in and returns its id. Throws [ApiException] when the server refuses.
Future<String> postCallGig(Board board, {DateTime? now}) async {
  final id = await board.api.gigPost(title: callTitle(now ?? DateTime.now()), text: callIntro, toAgent: callTarget);
  board.touch(id);
  return id;
}

/// Posts the gig, then opens the call screen on it. Shows the server's words when the post fails.
/// Returns once the screen is on its way (not when the call ends), true when it was opened.
Future<bool> startCall(
  BuildContext context,
  Board board, {
  VoiceSessionFactory sessionFactory = elevenSession,
  CallAudio? audio,
}) async {
  final String id;
  try {
    id = await postCallGig(board);
  } on ApiException catch (e) {
    if (context.mounted) showError(context, e);
    return false;
  }
  if (!context.mounted) return false;
  unawaited(
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CallPage(board: board, gigId: id, sessionFactory: sessionFactory, audio: audio),
      ),
    ),
  );
  return true;
}
