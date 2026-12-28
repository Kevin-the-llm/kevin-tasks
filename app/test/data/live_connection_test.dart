// The connection that stays open, and what the app does when it speaks.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kevintasks/data/fake_tasks_api.dart';
import 'package:kevintasks/data/live_connection.dart';
import 'package:kevintasks/data/tasks_api.dart';
import 'package:kevintasks/data/tasks_data.dart';

DateTime _now() => DateTime.utc(2027, 1, 4, 12);

/// A home that tells when something changes.
class _TalkingHome extends FakeTasksApi {
  _TalkingHome() : super(now: _now);

  final openedFrom = <String?>[];
  late StreamController<String> lines;

  @override
  OpenLive get openLive => (lastId) async {
    openedFrom.add(lastId);
    if (isAway) throw const NotHome();
    final controller = lines = StreamController();
    return HomeStream(200, controller.stream, () => unawaited(controller.close()));
  };

  void tellOfChange() => ['id: 5', 'data: {}', ''].forEach(lines.add);
}

/// Long enough for the first try after a failure.
Future<void> _waitForRetry() => Future<void>.delayed(const Duration(milliseconds: 1100));

void main() {
  late _TalkingHome home;
  late TasksData data;

  setUp(() {
    home = _TalkingHome();
    data = TasksData(home, now: _now);
  });

  tearDown(() => data.dispose());

  test('a change on another device shows at once', () async {
    await data.start();
    await pumpEventQueue();
    home.book.changeTask('demo-form', {'title': 'Send both forms'}, _now());
    home.tellOfChange();
    await pumpEventQueue();
    expect(data.findTask('demo-form')!.title, 'Send both forms');
  });

  test('changes from away go out by themselves once home answers', () async {
    home.isAway = true;
    await data.start();
    home.isAway = false;
    await data.refresh();
    home.isAway = true;
    data.setStarred(data.findTask('demo-form')!, true);
    await data.refresh();
    expect(data.waitingCount, 1);

    home.isAway = false;
    await _waitForRetry();
    expect(data.waitingCount, 0);
    expect(home.book.findTask('demo-form')!.isStarred, isTrue);
  });

  test('nobody listens while the app is hidden', () async {
    await data.start(listens: false);
    expect(home.openedFrom, isEmpty);

    await data.resume();
    await pumpEventQueue();
    expect(home.openedFrom, ['0']);
    data.pause();
    expect(home.lines.isClosed, isTrue);

    home.book.changeTask('demo-form', {'title': 'Send both forms'}, _now());
    await data.resume();
    expect(data.findTask('demo-form')!.title, 'Send both forms');
  });

  test('an app that is hidden while it starts does not listen', () async {
    final starting = data.start();
    await pumpEventQueue(times: 1);
    data.pause();
    await starting;
    await pumpEventQueue();
    expect(home.openedFrom.length, lessThanOrEqualTo(1));
    if (home.openedFrom.isNotEmpty) expect(home.lines.isClosed, isTrue);
  });

  test('the connection goes on after a break, from the last change', () async {
    final openedFrom = <String?>[];
    var changeCount = 0;
    late StreamController<String> lines;
    final live = LiveConnection(
      open: (lastId) async {
        openedFrom.add(lastId);
        final controller = lines = StreamController();
        return HomeStream(200, controller.stream, () => unawaited(controller.close()));
      },
      onOpen: () {},
      onChange: () => changeCount++,
    );
    addTearDown(live.stop);
    live.start('4');
    await pumpEventQueue();
    for (final line in [': still here', '', 'id: 5', 'event: changed', 'data: {}', '']) {
      lines.add(line);
    }
    await pumpEventQueue();
    expect(changeCount, 1);

    await lines.close();
    await _waitForRetry();
    expect(openedFrom, ['4', '5']);
  });
}
