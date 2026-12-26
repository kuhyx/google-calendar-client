#!/bin/bash
# Makes a published phone app talk to the made-up Google of tool/demo.dart, to
# try it on a virtual phone:
#
#     tool/demo_apk.sh published.apk demo.apk
#
# Only the Dart code is compiled again, from this checkout (so check out the
# commit of the release), with the address of that server in it. All other
# files are those that were published. The debug key signs it: it never
# installs over the real app.
set -euo pipefail

(($# == 2)) || {
    echo "usage: $0 published.apk demo.apk" >&2
    exit 2
}
published=$(realpath "$1")
demo=$(realpath -m "$2")
cd "$(dirname "$0")/.."

sdk=${ANDROID_SDK_ROOT:-$HOME/sdk/foss-android-sdk}
tools=$(printf '%s\n' "$sdk"/build-tools/* | sort -V | tail -1)
defines=$(for define in GCAL_SERVER=http://127.0.0.1:8099 GCAL_PROFILE=demo \
    GCAL_CLIENT_ID=demo GCAL_CLIENT_SECRET=demo; do
    printf %s "$define" | base64 -w0
    echo
done | paste -sd,)

flutter pub get --enforce-lockfile >/dev/null
flutter assemble --output=build/demo_apk -dTargetPlatform=android-arm64 \
    -dBuildMode=release -dTargetFile=lib/main.dart \
    --dart-define="$defines" android_aot_bundle_release_android-arm64

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
install -D build/demo_apk/arm64-v8a/app.so "$work/lib/arm64-v8a/libapp.so"
cp "$published" "$work/app.apk"
# Android maps the libraries right out of the file, so they are not packed.
(cd "$work" && zip -q -0 -X app.apk lib/arm64-v8a/libapp.so)
"$tools/zipalign" -f -P 16 4 "$work/app.apk" "$work/aligned.apk"
"$tools/apksigner" sign --ks "$HOME/.android/debug.keystore" \
    --ks-pass pass:android --out "$demo" "$work/aligned.apk"
