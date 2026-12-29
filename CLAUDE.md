# CLAUDE.md

google-calendar-client: Google Calendar for Linux and Android, one Flutter
app. `README.md` says what it can do and how to register a build at Google.

## Commands

- run: `GCAL_SERVER=http://127.0.0.1:8099 GCAL_PROFILE=demo flutter run -d linux` (made-up Google: keep `dart run tool/demo.dart` running)
- test: `flutter test --reporter=failures-only`
- nightly: `tool/check.sh`
- test-changed: `scripts/test_changed.sh`
- lint: `flutter analyze`
- coverage: `flutter test --coverage --reporter=failures-only`
- coverage-gaps: `coverage-gaps coverage/lcov.info`
- check: `tool/check.sh` (what the night run does: format, lint, tests, 100 % coverage)
- deploy: `git -C ~/src/google-calendar-client pull --ff-only && bash ~/src/google-calendar-client/scripts/deploy.sh` (installs the app on this PC and starts it, then puts the phone app on the app store)
- site: `python3 ~/src/utils/site_app/publish.py --repo . --check` (the browser version; without `--check` it goes live)

## Layout

- `lib/core/`: events, repeat rules, views, text stores. No Flutter imports.
- `lib/google/`: sign-in in the browser (`oauth.dart`) and the calendar API.
- A phone without a browser signs in with the accounts of its settings: `PhoneAccounts.kt`, called
  by `lib/app/phone_accounts.dart`. What is kept then is `phone:` and the address, no token. It
  needs an OAuth client of the type "Android" for the package and the signing key. The owner's is
  in the project `kuhy-calendar`: `kuhy-syncs`, which has the desktop client, takes no more.
- `lib/sync/`: the local copy, the outbox of changes and the repository the
  screens talk to. What is shown is the local copy with the waiting changes
  laid over it.
- `lib/app/` and `lib/main.dart`: the screens. `device.dart` ties them to the
  keyring, the files and the browser of the device.
- Events other Android apps hand over: `AddEventsActivity.kt` turns the intent
  (`INSERT`, or `ADD_EVENTS` with a JSON list) into JSON for `MainActivity.kt`,
  `lib/core/handed.dart` reads it, and the home page opens `edit_page.dart` for one
  event or `add_all_page.dart` for more. OSM Transit (osm-transit-planner,
  `lib/core/calendar.dart`) sends its trips so, and every other app through the shared
  package `calendar_handoff` in `~/src/utils`: change them together.
- Events another of kuhy's apps keeps up to date without a tap (`keepInCalendar` of
  `calendar_handoff`): `KeepEventsProvider.kt` lets in only apps signed with the same key and
  stores what they say, and `KeepJob.kt` runs `lib/app/kept_inbox.dart` to take it once Google was
  read: in the screens if there are any, else without one (`keepJob` of `lib/main.dart`).
  `lib/sync/keep.dart` adds, changes and deletes until it is so. Such an event carries
  `keptBy` (the app) and `keptId` in Google's private `extendedProperties`.
  Android starts a new run of `KeepJob` before it stops the one it replaces, both on the same
  object. After a change there: `tool/check_keep_job.sh emulator-PORT`, on a virtual phone without
  a Google account.
- The way back: `lib/sync/shared_tasks.dart` writes those events, and the finance scripts' duties, to
  `tasks.json` at each save, and `KeepEventsProvider.kt` (`tasks`) gives it to the owner's other
  apps. The app in `app/` of universal-todo-lock reads it: change them together.
- The days he chooses there: `choose` of `KeepEventsProvider.kt` keeps them until `kept_inbox.dart`
  put them on the event (`choosing` in `lib/sync/keep.dart`) as `myStarts` and `myDeadline` in the
  private `extendedProperties`. The app that keeps the event does not know them and leaves them be.
- An event can be a trip of OSM Transit: `trip`, the link of a `TripRoute` (package `trip_map`
  in `~/src/utils`), kept in pieces `trip0`, `trip1`... of 1024 characters in Google's private
  `extendedProperties`, as Google cuts longer ones. `trip_view.dart` shows its map and opens it
  in Transit, or on a web page where that is missing.
- An event that Google Maps made of a trip has only words and a short link.
  `lib/google/maps_trip.dart` asks Google where that leads, reads the two places and the way to
  travel out of the address, and `FoundTrip` shows them as such a trip. It is not written to the
  event. Where links lead is kept in `maps-links.json`.
- `lib/cli/` and `bin/calendar.dart`: the command `calendar`, without Flutter. It
  reads the app's sign-ins from the keyring, sends changes straight to Google
  and never touches the app's files.
- `lib/site/`: the version for a web page (`SITE_APP`). `made_up_google.dart` is
  a Google in memory, also for the tests; `site.dart` keeps it in the browser.
- `test/support/`: `world.dart` is the app on the made-up Google without
  screens, `screen.dart` the app with them.
- `tool/demo.dart`: the same made-up Google over HTTP.
- `tool/demo_apk.sh PUBLISHED.apk DEMO.apk`: the published phone app, but on that made-up Google,
  to try it with Transit on a virtual phone (how: `CLAUDE.md` of osm-transit-planner).

## Rules

- Write the failing check first, then the code. Commit with a `Todo: 336802d9` trailer.
- Line coverage stays at 100 %. No ignore comments to get there.
- Every change in the app is saved on the device first and sent from the outbox.
- Tests never talk to Google. Set `GCAL_PROFILE` and `GCAL_SERVER` when you run
  the app yourself: without them you are in the owner's real calendars. The same goes
  for `calendar`.
- Material widgets come from `package:material_ui`, not `flutter/material.dart`.
- Never log or print tokens or the client secret.
