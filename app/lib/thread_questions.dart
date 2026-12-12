// Finds the questions in a loaded thread, and the answers given so far.

import 'models.dart';
import 'questions.dart';

class ThreadQuestions {
  const ThreadQuestions({required this.messageIndex, required this.parsed, required this.answers});

  /// Index (in [GigThread.messages]) of the message that holds the questions block.
  final int messageIndex;
  final ParsedGigText parsed;

  /// The latest answer line per question id, from the messages after the block.
  final Map<String, RecordedAnswer> answers;

  QuestionSet get questions => parsed.questions!;
}

/// The board starts a gig's first message with its title, which the header already shows: next to
/// question cards that line only repeats it, so it is left out.
String withoutTitle(String text, String title) {
  final t = title.trim();
  if (t.isEmpty || !text.startsWith(t)) return text;
  return text.substring(t.length).trim();
}

/// The first message with a valid questions block, or null when the gig has none.
/// Answer lines count only in later messages (the asker's own text may show an example line).
ThreadQuestions? questionsOf(GigThread t) {
  for (var i = 0; i < t.messages.length; i++) {
    final m = t.messages[i];
    if (m.isStatus) continue;
    final parsed = parseGigText(m.text);
    final set = parsed.questions;
    if (set == null) continue;
    final later = [
      for (var j = i + 1; j < t.messages.length; j++)
        if (!t.messages[j].isStatus) t.messages[j].text,
    ];
    return ThreadQuestions(messageIndex: i, parsed: parsed, answers: parseAnswerLines(later, questions: set));
  }
  return null;
}
