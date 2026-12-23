#!/bin/bash

# ============================================================================
# Sign in on a phone that has no browser, in the browser of this computer.
#
#   1. Connect the phone with USB debugging and press "Sign in with Google"
#      in the app.
#   2. scripts/sign_in_phone.sh [serial]
#
# Leads a port of this computer to the app, which waits there. Only Google's
# one-time code goes through; the sign-in itself is made and kept on the phone.
# ============================================================================

set -euo pipefail

# signInPort in lib/google/oauth.dart
readonly PORT=47821

main() {
    local serial="${1:-${ANDROID_SERIAL:-}}" tries
    if [[ -z $serial ]]; then
        serial="$(adb devices | awk '$2 == "device" && $1 !~ /^emulator-/ { print $1; exit }')"
    fi
    if [[ -z $serial ]]; then
        echo "No phone found: connect it and allow USB debugging." >&2
        exit 1
    fi
    adb -s "$serial" forward "tcp:$PORT" "tcp:$PORT" >/dev/null
    for ((tries = 0; tries < 60; tries++)); do
        # Any answer means that the app waits.
        if curl -s -o /dev/null --max-time 3 "http://127.0.0.1:$PORT/ready"; then
            xdg-open "http://127.0.0.1:$PORT/"
            echo "Go on in the browser of this computer."
            exit 0
        fi
        ((tries > 0)) || echo 'Press "Sign in with Google" in the app on the phone.'
        sleep 2
    done
    echo "The app does not wait for a sign-in." >&2
    exit 1
}

main "$@"
