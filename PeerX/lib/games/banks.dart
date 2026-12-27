// The question and word lists, read once when first needed. All of it is in
// the app; nothing is fetched.
import 'cities.dart';
import 'trivia_a.dart';
import 'trivia_b.dart';
import 'words_data.dart';

const triviaTopics = ['General', 'History', 'Science', 'Geography', 'Tech', 'AI', 'Movies and music', 'Sports'];
const _banks = [triviaGeneral, triviaHistory, triviaScience, triviaGeography, triviaTech, triviaAi, triviaFilm, triviaSport];

typedef TriviaLine = (String ask, String right, List<String> wrong);

List<TriviaLine> _read(String text) => [
      for (final line in text.trim().split('\n'))
        if (line.split('|') case [final q, final a, final b, final c, final d]) (q, a, [b, c, d]),
    ];

final List<List<TriviaLine>> triviaByTopic = [for (final b in _banks) _read(b)];

/// One topic's questions, or everything for -1.
List<TriviaLine> triviaFor(int topic) => topic >= 0 && topic < triviaByTopic.length ? triviaByTopic[topic] : [for (final t in triviaByTopic) ...t];

final List<(String, String)> cityClues = [
  for (final line in cityList.trim().split('\n'))
    if (line.split('|') case [final city, final clue]) (city, clue),
];

final List<String> answers = answerWords.trim().split(RegExp(r'\s+'));
final Set<String> _words = fiveLetterWords.trim().split(RegExp(r'\s+')).toSet();

/// Whether [w] (capitals) is a five-letter English word.
bool isWord(String w) => _words.contains(w);
