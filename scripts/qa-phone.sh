#!/usr/bin/env bash
# Runs the QA test (app/integration_test/qa_test.dart) and the test of what
# only a phone has (phone_test.dart next to it) on a test phone: an Android emulator that
# this script makes, starts and stops. Needs Flutter, the Android SDK in
# ANDROID_HOME, and a machine with KVM (/dev/kvm).
#   scripts/qa-phone.sh
set -euo pipefail

phone_name="qa-phone"
# The emulator listens on the port in this name.
phone_serial="emulator-5554"
app_id="io.github.kevin_the_llm.kevintasks"
system_image="system-images;android-35;google_apis;x86_64"
sdk_tools="$ANDROID_HOME/cmdline-tools/latest/bin"
adb="$ANDROID_HOME/platform-tools/adb"
boot_timeout_seconds=600
# Without this, avdmanager and the emulator can look in different folders.
export ANDROID_AVD_HOME="$HOME/.android/avd"

download_phone_software() {
  # sdkmanager asks about each license. "yes" ends with an error once
  # sdkmanager stops reading, so pipefail must not see it.
  (yes || true) | "$sdk_tools/sdkmanager" --install emulator platform-tools "$system_image" > /dev/null
}

# Google's server sometimes cuts a download short.
install_phone_software() {
  local try
  for try in 1 2 3; do
    if download_phone_software; then
      return
    fi
    echo "Download $try of the test phone's software failed." >&2
    sleep 5
  done
  exit 1
}

make_phone() {
  mkdir -p "$ANDROID_AVD_HOME"
  # "no" answers its question about a custom hardware profile.
  echo no | "$sdk_tools/avdmanager" create avd --force \
    --name "$phone_name" --package "$system_image" --device pixel_6
}

start_phone() {
  # With the usual 2 GB, Android stops processes right after the start, and the
  # test then sometimes can't connect to the app.
  "$ANDROID_HOME/emulator/emulator" -avd "$phone_name" -port 5554 \
    -memory 4096 -no-window -no-audio -no-boot-anim -no-snapshot -gpu swiftshader_indirect &
  emulator_pid=$!
  trap stop_phone EXIT
}

stop_phone() {
  # The emulator may already be gone, which must not hide the test's result.
  kill "$emulator_pid" 2> /dev/null || true
}

wait_until_phone_is_ready() {
  local deadline=$((SECONDS + boot_timeout_seconds))
  local boot_completed=""
  while [ "$boot_completed" != "1" ]; do
    if ! kill -0 "$emulator_pid" 2> /dev/null; then
      echo "The test phone stopped while starting." >&2
      exit 1
    fi
    if [ "$SECONDS" -ge "$deadline" ]; then
      echo "The test phone did not start in $boot_timeout_seconds seconds." >&2
      exit 1
    fi
    sleep 2
    # adb fails until the phone answers.
    boot_completed=$("$adb" -s "$phone_serial" shell getprop sys.boot_completed 2> /dev/null || true)
  done
}

count_reminders() {
  # grep fails when it finds none, which is a good answer here.
  "$adb" -s "$phone_serial" shell dumpsys notification --noredact |
    grep --count "NotificationRecord.*pkg=$app_id " || true
}

wait_for_reminders() {
  local expected_count=$1
  local deadline=$((SECONDS + 300))
  while [ "$(count_reminders)" -lt "$expected_count" ]; do
    if [ "$SECONDS" -ge "$deadline" ]; then
      echo "The phone shows $(count_reminders) reminders and not $expected_count." >&2
      return 1
    fi
    sleep 5
  done
}

# Reminders ring with the app open, after a restart with the app closed, and
# at the new clock time when the time zone changes.
check_reminders() {
  "$adb" -s "$phone_serial" shell cmd alarm set-timezone Etc/UTC
  # With all permissions, so that it may show notifications.
  "$adb" -s "$phone_serial" install -g build/app/outputs/flutter-apk/app-debug.apk
  # The usual "flutter test" removes the app at the end, and its reminders.
  flutter drive --keep-app-running \
    --driver=test_driver/integration_test.dart \
    --target=integration_test/phone_test.dart \
    --device-id="$phone_serial" || return 1

  # Like a person's restart. "adb reboot" stops Android before it saves that the
  # app was opened, and an app that was never opened hears nothing of a restart.
  # The command itself is cut off by the restart.
  "$adb" -s "$phone_serial" shell svc power reboot || true
  "$adb" -s "$phone_serial" wait-for-disconnect
  wait_until_phone_is_ready
  echo "Waiting for the reminder after the restart."
  wait_for_reminders 1 || return 1
  echo "Waiting for the reminder in another time zone."
  # Four hours ahead, although its name has a minus.
  "$adb" -s "$phone_serial" shell cmd alarm set-timezone Etc/GMT-4
  wait_for_reminders 2
}

# Ticks a task in the widget, while no part of the app itself runs.
check_widget() {
  # After the restart the lock screen covers all apps.
  "$adb" -s "$phone_serial" shell input keyevent KEYCODE_WAKEUP
  "$adb" -s "$phone_serial" shell wm dismiss-keyguard
  "$adb" -s "$phone_serial" shell appwidget grantbind --package "$app_id" --user 0
  "$adb" -s "$phone_serial" shell am start -W \
    -n "$app_id/.WidgetHostActivity" --es list_id demo-tasks
  ../scripts/press_on_phone.py "$adb" "$phone_serial" "Complete Water the plants" || return 1
  ../scripts/press_on_phone.py --until-gone "$adb" "$phone_serial" "Complete Water the plants"
}

# Why Android ended the app, if it did. Flutter only says that the app is gone.
print_phone_log() {
  echo "The end of the test phone's log:"
  "$adb" -s "$phone_serial" logcat -d -b main,system,crash -s \
    ActivityManager:I AndroidRuntime:E DEBUG:F flutter:I lowmemorykiller:I |
    grep --invert-match "Slow operation" | tail -n 200 || true
}

main() {
  cd "$(dirname "$0")/.."
  if [ ! -f app/integration_test/qa_test.dart ]; then
    echo "No app/integration_test/qa_test.dart yet: nothing to test."
    exit 0
  fi
  install_phone_software
  make_phone

  cd app
  flutter pub get --enforce-lockfile
  # Built before the phone starts: the first Gradle build is slow, and the
  # test's own time limit would count it.
  flutter build apk --debug --target-platform android-x64

  start_phone
  wait_until_phone_is_ready
  if ! flutter test integration_test/qa_test.dart --device-id "$phone_serial"; then
    print_phone_log
    exit 1
  fi
  if ! check_reminders || ! check_widget; then
    print_phone_log
    exit 1
  fi
}

main "$@"
