// Signing out: what waits is mentioned, and nothing stays on the device.
import 'package:flutter_test/flutter_test.dart';
import 'package:kevintasks/data/fake_tasks_api.dart';
import 'package:kevintasks/data/sealed_box.dart';
import 'package:kevintasks/data/tasks_cache.dart';
import 'package:kevintasks/data/tasks_data.dart';
import 'package:kevintasks/ui/app.dart';

import 'app_for_tests.dart';

void main() {
  test('the sign-in knows how many changes wait, and deletes what is kept', () async {
    final box = MemorySealedBox();
    final cache = TasksCache(box);
    final settings = makeSignInSettings(cache);
    final home = FakeTasksApi(now: testNow);
    final data = TasksData(home, now: testNow, cache: cache);
    await data.start();
    expect(await settings.countWaitingChanges(), 0);

    home.isAway = true;
    data.setStarred(data.findTask('demo-form')!, true);
    await data.refresh();
    expect(await settings.countWaitingChanges(), 1);

    data.dispose();
    await settings.deleteKept();
    expect(box.files, isEmpty);
    expect(await settings.countWaitingChanges(), 0);
  });
}
