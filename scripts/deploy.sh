#!/bin/bash

# ============================================================================
# Install google-calendar-client for real on this PC (app, launcher entry, the
# command `calendar`) and check that both start; put the phone app on kuhy's app store.
#
#   scripts/deploy.sh [pc|phone]      both when nothing is given
#
# Builds the checkout in GCAL_REPO (default ~/src/google-calendar-client); the
# deploy line in CLAUDE.md pulls it first. Idempotent. The sign-in lives in
# the keyring and the Android keystore, the local copy in the app's data
# folder: nothing here touches them. Exits non-zero unless every check passes.
#
# The Google registration is built in from the file of a "Desktop app" client
# (GCAL_CLIENT_FILE), by way of the file with the app store's build values.
# ============================================================================

set -euo pipefail

readonly REPO="${GCAL_REPO:-$HOME/src/google-calendar-client}"
readonly DATA="${XDG_DATA_HOME:-$HOME/.local/share}"
readonly BIN="$HOME/.local/bin"
readonly NAME=google-calendar-client
readonly PACKAGE=com.kuhy.google_calendar_client
readonly APP_DIR="$DATA/$NAME"
readonly CHECK_SECS=6
readonly CLIENT_FILE="${GCAL_CLIENT_FILE:-$HOME/.config/crdt-sync/desktop_client.json}"
readonly DEFINES="${APP_STORE_DEFINES:-$HOME/.config/app-store/defines}/$PACKAGE.env"
readonly SHARED_KEY="${SHARED_KEY_PROPS:-$HOME/.android/release/key.properties}"
export ANDROID_HOME="${ANDROID_HOME:-$HOME/sdk/foss-android-sdk}"

die() {
    echo "deploy: $1" >&2
    exit 1
}

# KEY=VALUE lines: what `flutter --dart-define-from-file` and the app store read.
write_defines() {
    [[ -f $CLIENT_FILE ]] || die "no Google registration at $CLIENT_FILE"
    mkdir -p "$(dirname "$DEFINES")"
    (
        umask 077
        jq -r '.installed | "GCAL_CLIENT_ID=\(.client_id)",
            "GCAL_CLIENT_SECRET=\(.client_secret)"' "$CLIENT_FILE" >"$DEFINES.new"
    )
    ! grep -q '=null$' "$DEFINES.new" || die "$CLIENT_FILE is no desktop client"
    mv "$DEFINES.new" "$DEFINES"
}

install_pc() {
    local size
    flutter build linux --release --dart-define-from-file="$DEFINES"
    dart build cli --target bin/calendar.dart --output build/cli
    mkdir -p "$APP_DIR" "$DATA/applications" "$BIN"
    # rsync replaces files by renaming, so a running app keeps its old ones.
    rsync -a --delete build/linux/x64/release/bundle/ "$APP_DIR/app/"
    rsync -a --delete build/cli/bundle/ "$APP_DIR/cli/"
    ln -sfn "$APP_DIR/cli/bin/calendar" "$BIN/calendar"
    for size in 16 24 32 48 64 128 256 512; do
        install -Dm644 "linux/icons/$size/$NAME.png" \
            "$DATA/icons/hicolor/${size}x${size}/apps/$NAME.png"
    done
    sed "s|@APP@|$APP_DIR/app/google_calendar_client|" "linux/$NAME.desktop" \
        >"$DATA/applications/$NAME.desktop"
    desktop-file-validate "$DATA/applications/$NAME.desktop"
}

# A profile and a screen of its own: the check neither shows up on the desktop
# nor opens the real calendars.
check_pc() {
    local code=0
    GCAL_PROFILE=deploy-check GDK_BACKEND=x11 LIBGL_ALWAYS_SOFTWARE=1 \
        xvfb-run -a timeout "$CHECK_SECS" "$APP_DIR/app/google_calendar_client" \
        >/dev/null 2>&1 || code=$?
    # 124: still running when the time was up.
    [[ $code -eq 124 ]] || die "the app stopped by itself (exit $code)"
    "$BIN/calendar" help >/dev/null || die "the command calendar does not start"
    echo "deploy: PC runs $(git rev-parse --short HEAD)"
}

# phone_deploy exits 0 only when the store serves the build. The phone installs
# it from there by itself, so no phone has to be attached.
deploy_phone() {
    if [[ ! -e android/key.properties ]]; then
        [[ -f $SHARED_KEY ]] || die "no signing key at $SHARED_KEY"
        ln -s "$SHARED_KEY" android/key.properties
    fi
    bash "$HOME/.claude/scripts/phone_deploy.sh" "$REPO" --release
    echo "deploy: the app store has $(git rev-parse --short HEAD)"
}

main() {
    local target="${1:-all}"
    [[ $target =~ ^(all|pc|phone)$ ]] || die "usage: deploy.sh [pc|phone]"
    cd "$REPO"
    write_defines
    if [[ $target != phone ]]; then
        install_pc
        check_pc
    fi
    if [[ $target != pc ]]; then deploy_phone; fi
}

main "$@"
