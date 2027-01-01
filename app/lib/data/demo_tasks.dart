// The demo's lists and tasks: two lists, a subtask, a repeating task, a deadline
// and a star.
import 'days.dart';
import 'google_import.dart';
import 'habitica.dart';
import 'habits.dart';
import 'models.dart';

const demoTimeZone = 'Europe/Paris';

const _tasks = 'demo-tasks';
const _groceries = 'demo-groceries';

const demoLists = [
  TaskList(id: _tasks, title: 'My Tasks', position: 1024, isDefault: true),
  TaskList(id: _groceries, title: 'Groceries', position: 2048),
];

/// The demo's account at Habitica.
Habitica demoHabitica(DateTime now) => Habitica(
  state: HabiticaState.on,
  username: 'alex',
  level: 14,
  health: 42,
  experience: 180,
  gold: 87,
  newTasksListId: _tasks,
  lastSyncAt: now.subtract(const Duration(minutes: 2)),
  notCopied: const [
    NotCopied(
      title: 'Stretch on the 1st and the 15th',
      reason: "It repeats on several days of the month, which isn't possible here.",
    ),
  ],
);

/// The demo's Habits: a good one, one with both sides, and one of a challenge.
const demoHabits = [
  Habit(id: 'demo-water', title: 'Drink a glass of water', plusCount: 3),
  Habit(
    id: 'demo-stairs',
    title: 'Take the stairs',
    notes: 'Minus for the lift',
    hasMinus: true,
    plusCount: 4,
    minusCount: 1,
    resets: HabitResets.weekly,
    difficulty: 'medium',
  ),
  Habit(
    id: 'demo-snacks',
    title: 'Snacks after dinner',
    hasPlus: false,
    hasMinus: true,
    isOwn: false,
  ),
];

/// The tasks around [today], the last one first, because a new one goes on top.
List<Map<String, Object?>> demoTasksAround(DateTime today) => [
  {'id': 'demo-butter', 'list_id': _groceries, 'title': 'Butter'},
  {'id': 'demo-apples', 'list_id': _groceries, 'title': 'Apples', 'notes': 'The sour ones'},
  {
    'id': 'demo-form',
    'list_id': _tasks,
    'title': 'Send the school form',
    'date': writeDay(addDays(today, -1)),
  },
  {
    'id': 'demo-trip',
    'list_id': _tasks,
    'title': 'Plan the trip to Lyon',
    'notes': 'Trains are cheaper before Friday.',
    'links': [
      {'url': 'https://example.com/trains', 'title': 'Trains'},
    ],
    'deadline': writeDay(addDays(today, 5)),
    'starred': true,
  },
  {'id': 'demo-hotel', 'list_id': _tasks, 'parent_id': 'demo-trip', 'title': 'Choose a hotel'},
  {'id': 'demo-tickets', 'list_id': _tasks, 'parent_id': 'demo-trip', 'title': 'Book the train'},
  {
    'id': 'demo-plants',
    'list_id': _tasks,
    'title': 'Water the plants',
    'date': writeDay(today),
    'time': '18:00',
    'rrule': 'FREQ=DAILY;INTERVAL=3',
  },
];

/// The lists that the demo finds at Google.
const demoGoogleLists = [
  GoogleList(googleId: 'demo-house', title: 'House'),
  GoogleList(googleId: 'demo-football', title: 'Football'),
];

/// The finished tasks of a demo list at Google that look like repeating ones.
List<RepeatingGuess> demoRepeatingAround(DateTime today, String googleListId) => [
  if (googleListId == 'demo-house')
    RepeatingGuess(
      listId: googleListId,
      title: 'Water the plants',
      notes: '',
      lastDate: addDays(today, -7),
      finishedCount: 4,
    ),
];

/// The tasks of a demo list at Google.
List<Map<String, Object?>> demoGoogleTasksAround(DateTime today, String googleListId) {
  if (googleListId == 'demo-football') {
    return [
      {'id': 'demo-shoes', 'list_id': googleListId, 'title': 'Buy new shoes'},
    ];
  }
  return [
    {'id': 'demo-lamp', 'list_id': googleListId, 'title': 'Fix the lamp'},
    {
      'id': 'demo-bins',
      'list_id': googleListId,
      'title': 'Put the bins out',
      'date': writeDay(today),
    },
  ];
}
