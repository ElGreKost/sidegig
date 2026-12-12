// The thread of one conversation: the existing [ThreadView]. Each conversation is its own row in the
// chat list, so there is no strip of other conversations above it (Kostis, 12 Dec 2026).

import 'package:flutter/material.dart';

import '../board.dart';
import 'thread.dart';

class ChatThread extends StatelessWidget {
  const ChatThread({super.key, required this.board, required this.gigId, this.leading});

  final Board board;
  final String gigId;
  final Widget? leading;

  @override
  Widget build(BuildContext context) => ThreadView(key: ValueKey(gigId), board: board, gigId: gigId, leading: leading);
}

/// A chat as a page of its own, for phones.
class ChatThreadPage extends StatelessWidget {
  const ChatThreadPage({super.key, required this.board, required this.gigId});

  final Board board;
  final String gigId;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: ChatThread(board: board, gigId: gigId, leading: const BackButton()),
    ),
  );
}
