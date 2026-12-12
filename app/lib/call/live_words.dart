// Live captions, word by word, with no sound code in it.
//
// The person's words: ElevenLabs sends a tentative transcript and keeps rewriting it while the person
// talks ("I want the" -> "I want to"). [SettledWords] lets a word through only once it has stayed the
// same for [settleMs] (half a second), so the bubble fills word by word, about half a second behind,
// and never shows a guess that is taken back.
//
// Claude's words: the text of a reply arrives before the voice says it, and faster. [SpeechPace]
// says how many words the voice has reached after so many milliseconds of speaking, so the screen
// shows each word as it is said instead of the whole reply at once.
//
// Both run on the call's own text clock (milliseconds, advanced by a timer), never the wall clock,
// so they behave the same under test time.

/// Claude's line as the screen shows it: the voice model's expressive tags ("[happy]", "[laughs]")
/// steer how the voice sounds and are never shown (Kostis, 12 Dec 2026).
String withoutVoiceTags(String text) => text
    .replaceAll(RegExp(r'\[[A-Za-z][A-Za-z -]{0,30}\][ \t]*'), '')
    .replaceAll(RegExp(r'[ \t]{2,}'), ' ')
    .trim();

/// The words of [text], split on any whitespace.
List<String> wordsOf(String text) {
  final t = text.trim();
  return t.isEmpty ? const [] : t.split(RegExp(r'\s+'));
}

/// A word as the transcript means it: case and punctuation do not count, so "staging" becoming
/// "staging," is the same word and does not hold it back again.
String _norm(String w) => w.toLowerCase().replaceAll(RegExp(r"[^\p{L}\p{N}']", unicode: true), '');

/// The settled part of a transcript that is still being rewritten.
class SettledWords {
  SettledWords({this.settleMs = 500});

  final int settleMs;

  List<String> _words = const [];

  /// For each word, the clock time since which it and every word before it stayed the same.
  final List<int> _since = [];
  bool _final = false;

  List<String> get words => _words;
  bool get isFinal => _final;

  /// A new tentative transcript at [nowMs]. Words that match the old ones keep their age; from the
  /// first difference on, the age starts again.
  void update(String text, int nowMs) {
    if (_final) return;
    final next = wordsOf(text);
    var same = 0;
    while (same < _words.length && same < next.length && _norm(_words[same]) == _norm(next[same])) {
      same++;
    }
    _since.removeRange(same, _since.length);
    for (var i = same; i < next.length; i++) {
      _since.add(nowMs);
    }
    _words = next;
  }

  /// The final transcript: every word of it counts as settled.
  void finish(String text) {
    _words = wordsOf(text);
    _since
      ..clear()
      ..addAll(List.filled(_words.length, -1 << 30));
    _final = true;
  }

  /// How many leading words are settled at [nowMs].
  int settledCount(int nowMs) {
    if (_final) return _words.length;
    var n = 0;
    while (n < _words.length && nowMs - _since[n] >= settleMs) {
      n++;
    }
    return n;
  }
}

/// How fast the voice gets through text. At speed 1.0 the agent's voice says about 16 characters a
/// second (about 170 words a minute), with short pauses after commas and sentence ends.
class SpeechPace {
  const SpeechPace({this.speed = 1.0});

  final double speed;

  static const _msPerChar = 62.0;
  static const _sentencePauseMs = 260.0;
  static const _commaPauseMs = 120.0;

  /// How long the voice takes over [word], its following space and any pause after it.
  double wordMs(String word) {
    var ms = (word.length + 1) * _msPerChar;
    if (RegExp(r'[.?!]["”)]?$').hasMatch(word)) {
      ms += _sentencePauseMs;
    } else if (RegExp(r'[,;:]$').hasMatch(word)) {
      ms += _commaPauseMs;
    }
    return ms / (speed <= 0 ? 1.0 : speed);
  }

  /// How many of [words] the voice has started after [spokenMs] of speaking. The first word starts
  /// at once.
  int reached(List<String> words, double spokenMs) {
    var start = 0.0;
    for (var i = 0; i < words.length; i++) {
      if (start > spokenMs) return i;
      start += wordMs(words[i]);
    }
    return words.length;
  }
}
