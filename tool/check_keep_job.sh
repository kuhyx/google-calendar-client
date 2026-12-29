#!/bin/bash
# Checks on a virtual phone that KeepJob comes to its end when an app keeps
# several events in a row (android/app/src/androidTest):
#
#     tool/check_keep_job.sh emulator-5556
#
# Only on a virtual phone without a Google account: there it reaches no
# calendar.
set -euo pipefail

[[ ${1:-} == emulator-* ]] || {
    echo "usage: $0 emulator-PORT" >&2
    exit 2
}
cd "$(dirname "$0")/.."
export ANDROID_HOME="${ANDROID_HOME:-$HOME/sdk/foss-android-sdk}"
readonly PACKAGE=com.kuhy.google_calendar_client
readonly APKS=build/app/outputs/apk

flutter build apk --debug --target-platform android-x64
(cd android && ./gradlew -q :app:assembleDebugAndroidTest -Ptarget-platform=android-x64)
adb -s "$1" install -r -t "$APKS/debug/app-debug.apk"
adb -s "$1" install -r -t "$APKS/androidTest/debug/app-debug-androidTest.apk"
said=$(adb -s "$1" shell am instrument -w "$PACKAGE.test/$PACKAGE.KeepJobCheck")
echo "$said"
[[ $said == *keepJob=OK* ]]
