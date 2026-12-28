// Whether reminders may show as notifications of the phone or the browser.
import 'package:flutter/foundation.dart';

import 'browser_notices.dart';
import 'channel.dart';

enum NoticeState { on, canAsk, blocked }

Future<NoticeState> readNoticeState() async {
  if (kIsWeb) return _readBrowserState();
  if (!onAndroid) return NoticeState.blocked;
  final state = await platformChannel.invokeMethod<String>('noticeState');
  return NoticeState.values.byName(state!);
}

NoticeState _readBrowserState() => switch (browserNoticePermission) {
  'granted' => NoticeState.on,
  'denied' => NoticeState.blocked,
  _ => NoticeState.canAsk,
};

/// Asks the person. Android opens its own settings when they said no before.
Future<void> askForNotices() async {
  if (kIsWeb) return askForBrowserNotices();
  if (onAndroid) await platformChannel.invokeMethod<void>('askForNotices');
}

/// Shows a notice, so that the person sees what a reminder looks like. Returns
/// false when notices are off.
Future<bool> sendTestNotice() async {
  if (await readNoticeState() != NoticeState.on) return false;
  if (kIsWeb) return showBrowserNotice(_testTitle, _testText, 'test');
  await platformChannel.invokeMethod<void>('showTestNotice', {
    'title': _testTitle,
    'text': _testText,
  });
  return true;
}

const _testTitle = 'A test reminder';
const _testText = 'Your reminders look like this.';
