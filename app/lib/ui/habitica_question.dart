// What the first screen says when Habitica needs the person.
import 'package:material_ui/material_ui.dart';

import '../data/habitica.dart';
import '../data/tasks_data.dart';
import 'habitica_screen.dart';
import 'habitica_words.dart';
import 'home_call.dart';
import 'look.dart';

/// Shows nothing while all is well.
class HabiticaBanner extends StatelessWidget {
  const HabiticaBanner({super.key, required this.data});

  final TasksData data;

  @override
  Widget build(BuildContext context) => switch (data.habitica.habitica?.state) {
    HabiticaState.refused => ColoredBox(
      color: context.palette.tint,
      child: _Question(
        words: 'Habitica no longer takes the API token.',
        answers: {'Open the settings': () => openHabitica(context, data)},
      ),
    ),
    HabiticaState.asks => ColoredBox(
      color: context.palette.tint,
      child: MissingQuestion(data: data),
    ),
    _ => const SizedBox.shrink(),
  };
}

/// Asks what to do with the tasks that disappeared from Habitica.
class MissingQuestion extends StatelessWidget {
  const MissingQuestion({super.key, required this.data});

  final TasksData data;

  Future<void> _answer(BuildContext context, MissingAnswer answer) =>
      askHome(context, () => data.habitica.answerMissing(answer));

  @override
  Widget build(BuildContext context) {
    final count = data.habitica.habitica?.missingCount ?? 0;
    return _Question(
      words: '${countWords(count, 'task')} disappeared from Habitica.',
      answers: {
        'Delete them here too': () => _answer(context, MissingAnswer.deleteHere),
        'Send them again': () => _answer(context, MissingAnswer.sendAgain),
      },
    );
  }
}

class _Question extends StatelessWidget {
  const _Question({required this.words, required this.answers});

  final String words;
  final Map<String, VoidCallback> answers;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 10, 8, 0),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(words, style: const TextStyle(fontWeight: FontWeight.w700)),
        Wrap(
          alignment: WrapAlignment.end,
          children: [
            for (final MapEntry(key: answer, value: onPressed) in answers.entries)
              TextButton(onPressed: onPressed, child: Text(answer)),
          ],
        ),
      ],
    ),
  );
}
