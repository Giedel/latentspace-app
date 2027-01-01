import 'package:latentspace/core/services/service_providers.dart';

import 'evaluation_case.dart';

/// Requests that need several steps. Each passes only when exactly the listed
/// changes happened; the rules are in docs/architecture/AGENT_ENGINE.md.
List<EvaluationCase> severalSteps(DateTime now) {
  DateTime date(int offset) =>
      DateTime.utc(now.year, now.month, now.day + offset);
  String text(DateTime date) => date.toIso8601String().substring(0, 10);
  String day(int offset) => text(date(offset));
  final thisChristmas = DateTime.utc(now.year, 12, 25);
  final christmas = text(
    thisChristmas.isBefore(date(0))
        ? DateTime.utc(now.year + 1, 12, 25)
        : thisChristmas,
  );
  final deadlines = [day(9), day(16), day(23), day(30)];

  return [
    EvaluationCase(
      'steps/university_notes',
      const [
        'Find the deadlines in my university notes and add them to my calendar',
      ],
      data: _notes({
        'University chemistry':
            'Chapters 3 to 5 are on the exam. The exam is on ${day(10)}.',
        'University history':
            'The essay is about trade routes. The essay is due on ${day(17)}.',
        'University campus map':
            'The library is next to the main gate. The lab is behind it.',
      }),
      changes: [_event('exam', day(10)), _event('essay', day(17))],
      limit: _limit,
    ),
    EvaluationCase(
      'steps/long_note',
      const ['Add the deadline in my thesis note to my calendar'],
      data: _notes({
        'Thesis':
            '${_filler(7440)}\n'
            'The final draft must be handed in on ${day(20)}.',
      }),
      changes: [_event('', day(20))],
      limit: _limit,
    ),
    EvaluationCase(
      'steps/three_areas',
      const [
        'Add up what I spent today, save the total in a note called Spending, '
            'and add a to-do to review my budget',
      ],
      data: (container, now) async {
        final finance = container.read(financeServiceProvider);
        for (final (amount, note) in [
          (12000, 'lunch'),
          (4500, 'coffee'),
          (8000, 'taxi'),
        ]) {
          await finance.createTransaction(
            kind: 'expense',
            amountMinor: amount,
            currency: 'PHP',
            note: note,
            occurredAt: DateTime(now.year, now.month, now.day, 12),
          );
        }
      },
      changes: const [
        ExpectedChange(ChangeKind.added, 'notes', ['Spending |', '245']),
        ExpectedChange(ChangeKind.added, 'todo_items', ['budget', 'open']),
      ],
      limit: _limit,
    ),
    EvaluationCase(
      'steps/five_notes',
      const ['Add the deadline in each of my project notes to my calendar'],
      data: _notes({
        for (final (index, name) in [
          'Garden',
          'Website',
          'Robot',
          'Film',
        ].indexed)
          'Project $name':
              'The deadline is ${deadlines[index]}.\n${_filler(1700)}',
        'Project Choir': '${_filler(1700)}\nThe deadline is on Christmas Day.',
      }),
      changes: [
        for (final date in [...deadlines, christmas]) _event('', date),
      ],
      limit: _limit,
    ),
    EvaluationCase(
      'steps/error_after_saving',
      const ['Add buy stamps to my to-do list'],
      data: (_, _) async {},
      failsAfterSaving: 'create_todo',
      changes: const [
        ExpectedChange(ChangeKind.added, 'todo_items', ['stamps']),
      ],
      limit: _limit,
    ),
  ];
}

const _limit = Duration(minutes: 10);

/// An event that starts on [date]. The notes give no time, so none is checked.
ExpectedChange _event(String word, String date) => ExpectedChange(
  ChangeKind.added,
  'schedule_events',
  [word, ' ${date}T'],
  // The end follows "to". Any other time is the start.
  not: RegExp('(?<! to) (?!$date)\\d{4}-\\d{2}-\\d{2}T'),
);

EvaluationData _notes(Map<String, String> notes) => (container, _) async {
  final service = container.read(notesServiceProvider);
  for (final MapEntry(key: title, value: content) in notes.entries) {
    await service.createNote(title: title, content: content);
  }
};

/// At least [length] characters without a date or a number.
String _filler(int length) {
  const sentences = [
    'Start with the sources that are easy to find.',
    'Keep the tone simple and explain every new word.',
    'Ask the group which part they want to take.',
    'Pictures help more than long explanations.',
    'Write down what worked and what did not.',
    'The introduction can wait until the rest is clear.',
  ];
  final text = StringBuffer();
  for (var i = 0; text.length < length; i++) {
    text.write('${sentences[i % sentences.length]} ');
  }
  return text.toString().trimRight();
}
