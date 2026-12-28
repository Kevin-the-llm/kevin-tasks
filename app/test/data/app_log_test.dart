// The app's log: what it keeps, and what it leaves out.
import 'package:flutter_test/flutter_test.dart';
import 'package:kevintasks/data/app_log.dart';
import 'package:kevintasks/data/sealed_box.dart';

void main() {
  test('addresses and tokens are left out', () {
    const line = 'to dana@example.com at https://home.example.com/x with Bearer abc.def\nnext';

    expect(cleanLogLine(line), 'to [email] at [link] with Bearer [token] next');
    expect(cleanLogLine('x' * 400), hasLength(301));
  });

  test('a stack keeps its file names', () {
    const line = '#0 TaskDetails.build (package:kevintasks/ui/task_details.dart:171:7)';

    expect(cleanLogLine(line), line);
  });

  test('only the newest lines are kept', () {
    final log = AppLog();
    for (var number = 0; number <= AppLog.mostLines; number++) {
      log.add('line', {'number': number});
    }

    expect(log.lines, hasLength(AppLog.mostLines));
    expect(log.lines.first, endsWith('line number=1'));
  });

  test('the lines from before are there at the next start', () async {
    final box = MemorySealedBox();
    final log = AppLog();
    await log.keepIn(box);
    log.add('started');
    await log.addCrash('dart', 'StateError', ['#0 main']);

    final nextLog = AppLog();
    await nextLog.keepIn(box);

    expect(nextLog.hasNewCrash, isTrue);
    expect(nextLog.lines, hasLength(3));
    await nextLog.forgetCrash();
    final lastLog = AppLog();
    await lastLog.keepIn(box);
    expect(lastLog.hasNewCrash, isFalse);
  });
}
